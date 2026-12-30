"""Fit the measured roof surfaces of the 1912 Bellevue School."""

import math

import numpy as np
from shapely import constrained_delaunay_triangles, set_precision, union_all
from shapely.affinity import affine_transform
from shapely.geometry import box, shape

from build_church_hill_roof_evidence import decode
from church_hill_roof_residuals import INVENTORY, SOURCE_LOCK, audit_building, load_footprints, source_tiles
from facade_area import OUT, read
from world_pipeline_core import digest, fingerprint

BUILDING_ID = "osm/way/266890325"
EVIDENCE = OUT / "school-roof" / "fine-survey.json"
PRECISION = 0.00001


def survey(building, observation):
    lock = read(SOURCE_LOCK)
    tiles = source_tiles(lock)[1:]
    for file, tile in zip(tiles, lock["tiles"], strict=True):
        if file.stat().st_size != tile["bytes"] or digest(file) != tile["sha256"]:
            raise ValueError("Roof source tile differs from its lock")
    origin, footprints = load_footprints({row["id"]: row for row in read(INVENTORY)})
    footprint = footprints[building["id"]]
    neighbors = union_all([other for key, other in footprints.items()
                           if key != building["id"] and other.intersects(footprint.buffer(1))])
    cloud, _ = decode(tiles, footprint.buffer(1).bounds, origin)
    audit = audit_building(building, footprint, neighbors, cloud[6], observation)
    return {"building_id": building["id"], "footprint_signature": audit["footprint_signature"],
            "ground_stable": audit["ground_stable"], "ground_control": audit["ground_control"],
            "raw_returns": audit["raw_returns"], "excluded_edge_cells": audit["cell_counts"].get("edge", 0),
            "points_xzy": [point[:3] for label, points in audit["groups_xzy_residual_m"].items()
                           if label != "edge" for point in points],
            "source_tile_hashes": [row["sha256"] for row in lock["tiles"]]}


def wall_frame(building, edge):
    wall, = [row for row in building["walls"] if row["ring"] == 0 and row["edge"] == edge]
    origin = np.array(wall["a_xz"], dtype=float)
    axis = np.array(wall["b_xz"]) - origin
    axis /= np.linalg.norm(axis)
    return origin, np.stack((axis, [-axis[1], axis[0]]), axis=1)


def fit_pitch(points, x_band, depth_band):
    x, z, y = points.T
    selected = points[(x > x_band[0]) & (x < x_band[1]) & (z > depth_band[0]) & (z < depth_band[1])]
    if len(selected) < 60:
        raise ValueError("Insufficient school roof pitch samples")
    slope = 0.0
    offset = 0.0
    for _ in range(3):
        slope, offset = np.polyfit(selected[:, 0], selected[:, 2], 1)
        error = abs(selected[:, 2] - slope * selected[:, 0] - offset)
        selected = selected[error < max(.35, np.median(error) * 3)]
        if len(selected) < 45:
            raise ValueError("School roof pitch is unstable after outlier rejection")
    return float(slope), float(offset)


def roof_height(points, base, flat, pitches, ridge, bounds, pocket_boxes):
    x, z = points[:, :2].T
    top = np.full(len(points), flat)
    for a, b, c, d in pocket_boxes:
        top[(x >= a) & (x <= b) & (z >= c) & (z <= d)] = base
    a, b, c, d = bounds
    for index, (slope, offset) in enumerate(pitches):
        side = x < ridge if index == 0 else x >= ridge
        band = side & (x >= a) & (x <= b) & (z >= c) & (z <= d)
        top[band] = slope * x[band] + offset
    return top


def fit(points, prior, review):
    # Alternating cells are prediction controls from the same survey.
    parity = np.floor(points[:, :2] / .5).astype(int).sum(axis=1) % 2
    bounds = [float(np.mean(window)) for window in review["boundary_search_m"]]
    pockets = review["retained_pockets_m"]
    train = points[parity == 0]
    held = points[parity == 1]
    if min(len(train), len(held)) < 1000:
        raise ValueError("Expected dense training and held-out school samples")
    pitches = [fit_pitch(train, band, review["pitch_training_depth_m"]) for band in review["pitch_training_x_m"]]
    (left, a), (right, b) = pitches
    if not (.12 <= left <= .8 and -.8 <= right <= -.12):
        raise ValueError("School roof pitch directions or magnitudes disagree")
    ridge = (b - a) / (left - right)
    if not review["pitch_training_x_m"][0][1] < ridge < review["pitch_training_x_m"][1][0]:
        raise ValueError("Estimated school ridge misses the observed middle")
    x, z, y = train.T
    apron = (z > review["boundary_search_m"][3][1] + 1) | (x < bounds[0] - 1) | (x > bounds[1] + 1)
    flat = float(np.median(y[apron & (y > prior + 2)]))
    if not prior + 1 < flat < prior + 9:
        raise ValueError("Invalid measured school roof apron")
    for x0, x1, z0, z1 in pockets:
        band = (x >= x0) & (x <= x1) & (z >= z0) & (z <= z1)
        if (band & (y < prior + .4)).sum() < 20:
            raise ValueError("Proposed retained pocket lacks low roof evidence")

    def cost(candidate):
        err = abs(y - roof_height(train, prior, flat, pitches, ridge, candidate, pockets))
        return float(np.mean(np.minimum(err, 2.0)))

    for _ in range(2):
        for axis, (start, end) in enumerate(review["boundary_search_m"]):
            variants = [bounds[:axis] + [float(cut)] + bounds[axis + 1:] for cut in np.linspace(start, end, 13)]
            bounds = min(variants, key=cost)
    predicted = roof_height(held, prior, flat, pitches, ridge, bounds, pockets)
    measured = held[:, 2]
    p90 = lambda error: float(np.quantile(abs(error), .9))
    before, flat_only, fitted = (p90(measured - value) for value in (prior, flat, predicted))
    if fitted > 1.1 or fitted >= min(before * .30, flat_only * .9):
        raise ValueError(f"School roof failed the held-out gate: {before:.3f}, {flat_only:.3f}, {fitted:.3f}")
    return {"flat_m": flat, "pitches": pitches, "ridge_m": ridge, "ridge_y_m": left * ridge + a,
            "bounds_m": bounds, "pockets_m": pockets, "training_cells": len(train), "held_out_cells": len(held),
            "p90_original_m": before, "p90_flat_only_m": flat_only, "p90_fitted_m": fitted,
            "within_060_fraction": float(np.mean(abs(measured - predicted) <= .6))}


def parts(value, wanted):
    if value.is_empty:
        return
    if value.geom_type == wanted:
        yield value
    elif hasattr(value, "geoms"):
        for part in value.geoms:
            yield from parts(part, wanted)


def geometry(footprint, origin, basis, prior, fitted):
    rotation = basis.T
    local = set_precision(affine_transform(footprint, [*rotation.ravel(), *(-rotation @ origin)]), PRECISION)
    left, right, back, front = fitted["bounds_m"]
    ridge = fitted["ridge_m"]
    masks = [local.intersection(box(left, back, ridge, front)), local.intersection(box(ridge, back, right, front))]
    # Pocket bounds are ordered as x min/max, then z min/max.
    pockets = [local.intersection(box(x0, z0, x1, z1)) for x0, x1, z0, z1 in fitted["pockets_m"]]
    center = union_all(masks)
    retained = union_all(pockets).difference(center)
    flat = local.difference(center.union(retained))
    regions = [(polygon, plane) for area, plane in [
        (flat, (0, fitted["flat_m"])), *zip(masks, fitted["pitches"], strict=True), (retained, (0, prior)),
    ] for polygon in parts(area, "Polygon")]
    if abs(sum(p.area for p, _ in regions) - local.area) > .003:
        raise ValueError("School roof sections do not partition the mapped outline")
    faces, closures = region_mesh(local, [(polygon, (slope, 0, offset)) for polygon, (slope, offset) in regions],
                                  origin, basis, prior)
    return faces, closures, float(local.area - retained.area), float(retained.area)


def region_mesh(local, regions, origin, basis, prior):
    """Triangulate bounded planes and close their exterior and shared height steps."""
    def point(xz, height):
        x, z = np.asarray(xz) @ basis.T + origin
        return [round(float(x), 5), round(float(height), 5), round(float(z), 5)]

    def y_at(xz, plane):
        return plane[0] * xz[0] + plane[1] * xz[1] + plane[2]

    faces = []
    closures = []
    baseline = (0, 0, prior)
    for polygon, plane in regions:
        if plane == baseline:
            continue
        for triangle in constrained_delaunay_triangles(polygon).geoms:
            vertices = list(triangle.exterior.coords)[:3]
            faces.append([point(xz, y_at(xz, plane)) for xz in vertices])

    def join(seam, plane_a, plane_b):
        for line in parts(seam, "LineString"):
            for a, b in zip(line.coords, list(line.coords)[1:]):
                delta = tuple(i - j for i, j in zip(plane_a, plane_b, strict=True))
                start, end = y_at(a, delta), y_at(b, delta)
                if max(abs(start), abs(end)) < .0001:
                    continue
                marks = [a, b]
                if start * end < 0:
                    between = start / (start - end)
                    marks.insert(1, tuple(np.asarray(a) + between * (np.asarray(b) - a)))
                for p, q in zip(marks, marks[1:]):
                    mid = ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
                    low, high = ((plane_b, plane_a) if y_at(mid, delta) > 0 else (plane_a, plane_b))
                    ring = [point(v, y_at(v, w)) for v, w in ((p, low), (p, high), (q, high), (q, low))]
                    for i, j, k in ((0, 1, 2), (0, 2, 3)):
                        if len({tuple(ring[v]) for v in (i, j, k)}) == 3:
                            closures.append([ring[i], ring[j], ring[k]])

    for index, (polygon, plane) in enumerate(regions):
        join(polygon.boundary.intersection(local.boundary), plane, baseline)
        for other, lower in regions[:index]:
            join(polygon.boundary.intersection(other.boundary), plane, lower)
    return faces, closures


def plan(building, observation, sample, review):
    footprint_signature = fingerprint(building["footprint_xz"])
    if (sample["building_id"] != BUILDING_ID or sample["footprint_signature"] != footprint_signature
            or observation["footprint_signature"] != footprint_signature or not sample["ground_stable"]):
        raise ValueError("School roof evidence is stale or ground control is unstable")
    origin, basis = wall_frame(building, review["axis_edge"])
    xyz = np.asarray(sample["points_xzy"], dtype=float)
    points = np.c_[(xyz[:, :2] - origin) @ basis, xyz[:, 2]]
    base = building["roof_m"]
    fitted = fit(points, base, review)
    faces, closures, area, retained = geometry(shape(building["footprint_xz"]), origin, basis, base, fitted)
    top = max(vertex[1] for face in faces for vertex in face)
    if (not faces or not closures or not math.isfinite(top) or not base + 2 < top <= base + 12
            or any(vertex[1] < base - .00002 for face in faces + closures for vertex in face)):
        raise ValueError("School roof geometry falls outside the supported vertical envelope")
    ridge_probe = np.array([fitted["ridge_m"], np.mean(fitted["bounds_m"][2:])]) @ basis.T + origin
    eligible = {wall["edge"]: wall["id"] for wall in building["walls"]
                if not wall["shared"] and wall["ring"] == 0 and not wall["street_facing"]}
    masonry_edges = review.get("masonry_base_edges", [])
    if len(masonry_edges) != len(set(masonry_edges)) or not set(masonry_edges) <= eligible.keys():
        raise ValueError("School masonry base edges must be distinct exterior return walls")
    return {"building_id": building["id"], "footprint_signature": footprint_signature,
            "outline_xz": building["footprint_xz"]["coordinates"][0][:-1], "prior_roof_m": base, "roof_m": top,
            "source_ids": review["source_ids"], "review_note": review["review_note"],
            "survey_hash": fingerprint(sample), "roof_triangles_xyz": faces, "closure_triangles_xyz": closures,
            **({"masonry_base_wall_ids": [eligible[edge] for edge in masonry_edges]} if masonry_edges else {}),
            "area_m2": round(area, 4), "retained_area_m2": round(retained, 4),
            "probe_xz": np.round(ridge_probe, 5).tolist(), "support": fitted}
