"""Fit the three measured roof levels of the Old Bellevue School footprint."""

import numpy as np
from shapely import set_precision
from shapely.affinity import affine_transform
from shapely.geometry import LineString, box, shape

from church_hill_roof_residuals import GRID_M, residual_stats
from church_hill_school_roof import PRECISION, parts, region_mesh, wall_frame
from facade_area import OUT
from world_pipeline_core import fingerprint

BUILDING_ID = "osm/way/746447569"
EVIDENCE = OUT / "old-bellevue-roof" / "fine-survey.json"


def section(points, cuts, join_z, *, use_return=True):
    x, z = points[:, :2].T
    upper, return_x, return_z = cuts
    high = (x >= upper) & (z >= join_z)
    low = (x >= return_x) & (z <= join_z) & (z >= return_z) & use_return
    return np.where(high, 2, np.where(low, 0, 1))


def fit(points, parity, join_z, baseline, search, *, use_return=True):
    train, hold = points[parity == 0], points[parity == 1]
    classes = (0, 1, 2) if use_return else (1, 2)
    cuts = [float(np.mean(pair)) for pair in search]

    def measure(candidate):
        by_level = section(train, candidate, join_z, use_return=use_return)
        heights = np.full(3, baseline)
        for index in classes:
            samples = train[by_level == index, 2]
            if len(samples) < 40:
                return float("inf"), heights
            heights[index] = np.median(samples)
        error = abs(train[:, 2] - heights[by_level])
        return float(np.mean(np.minimum(error, 2.0))), heights

    for _ in range(2):
        for i in range(3 if use_return else 1):
            cuts = min((cuts[:i] + [float(x)] + cuts[i + 1:] for x in np.linspace(*search[i], 13)),
                       key=lambda candidate: measure(candidate)[0])
    loss, heights = measure(cuts)
    if not np.isfinite(loss):
        raise ValueError("Too few training samples for a measured roof section")
    by_level = section(hold, cuts, join_z, use_return=use_return)
    counts = [int(np.count_nonzero(by_level == index)) for index in range(3)]
    if min(counts[index] for index in classes) < 40:
        raise ValueError("Too few held-out samples for a measured roof section")
    return cuts, heights.tolist(), counts, residual_stats(hold[:, 2] - heights[by_level])


def plan(building, observation, survey, review):
    signature = fingerprint(building["footprint_xz"])
    if (building["id"] != BUILDING_ID or survey["building_id"] != BUILDING_ID or not survey["ground_stable"]
            or observation["footprint_signature"] != signature or survey["footprint_signature"] != signature):
        raise ValueError("Old Bellevue evidence is stale or terrain registration is unstable")
    if any(wall["shared"] or wall["ring"] != 0 for wall in building["walls"]):
        raise ValueError("Measured stepped shell requires an independent outer footprint")
    origin, basis = wall_frame(building, review["axis_edge"])
    rotation = basis.T
    matrix = [*rotation.ravel(), *(-rotation @ origin)]
    outline = shape(building["footprint_xz"])
    local = set_precision(affine_transform(outline, matrix), PRECISION)
    far, = [wall for wall in building["walls"] if wall["edge"] == review["service_edge"]]
    # The end of the mapped service wing anchors one side of the roof seam.
    join_z = round(float(((np.array(far["a_xz"]) - origin) @ basis)[1]), 5)
    points = np.asarray(survey["points_xzy"])
    parity = np.floor(points[:, :2] / GRID_M).astype(int).sum(axis=1) % 2
    samples = np.c_[(points[:, :2] - origin) @ basis, points[:, 2]]
    baseline = building["roof_m"]
    cuts, heights, counts, scored = fit(samples, parity, join_z, baseline, review["cut_search_m"])
    _, _, _, dual = fit(samples, parity, join_z, baseline, review["cut_search_m"], use_return=False)
    original = residual_stats(samples[parity == 1, 2] - baseline)
    if not (scored["p90_absolute_m"] <= .90 and scored["p90_absolute_m"] < .78 * dual["p90_absolute_m"]
            and .9 <= heights[1] - heights[0] <= 2.8 and 2.2 <= heights[2] - heights[1] <= 4.2
            and 1.0 <= baseline - heights[0] <= 5.0):
        raise ValueError(f"Old Bellevue three-level fit failed its held-out or elevation gates: {scored}")
    x0, z0, x1, z1 = local.bounds
    high = local.intersection(box(cuts[0], join_z, x1 + 1, z1 + 1))
    low = local.intersection(box(cuts[1], cuts[2], x1 + 1, join_z)).difference(high)
    mid = local.difference(high.union(low))
    pieces = [low, mid, high]
    if min(piece.area for piece in pieces) < 18 or abs(sum(piece.area for piece in pieces) - local.area) > .004:
        raise ValueError("Old Bellevue section footprints do not partition the mapped outline")
    regions = [(part, (0, 0, elevation)) for polygon, elevation in zip(pieces, heights, strict=True)
               for part in parts(polygon, "Polygon")]
    faces, closures = region_mesh(local, regions, origin, basis, heights[0])
    if not faces or not closures or heights[0] < max(max(wall["base_m"]) for wall in building["walls"]) + 2.1:
        raise ValueError("Old Bellevue step geometry has no viable wall clearance")
    front, = [wall for wall in building["walls"] if wall["edge"] == review["frontage_edge"]]
    line = affine_transform(LineString([front["a_xz"], front["b_xz"]]), matrix)
    if not front["street_facing"] or not mid.buffer(.02).covers(line):
        raise ValueError("The reviewed frontage must belong to the main roof section")
    frontage_heights = {}
    for wall in building["walls"]:
        if wall["street_facing"] and (wall["length_m"] >= 3 or wall["id"] == front["id"]):
            line = affine_transform(LineString([wall["a_xz"], wall["b_xz"]]), matrix)
            covering = [index for index, piece in enumerate(pieces) if piece.buffer(.02).covers(line)]
            if len(covering) == 1:
                frontage_heights[wall["id"]] = heights[covering[0]]
    probe = np.asarray(mid.representative_point().coords[0]) @ basis.T + origin
    return {"building_id": BUILDING_ID, "footprint_signature": signature, "prior_roof_m": baseline,
            "roof_m": heights[0], "outline_xz": building["footprint_xz"]["coordinates"][0][:-1],
            "area_m2": round(outline.area, 4), "source_ids": review["source_ids"], "review_note": review["review_note"],
            "survey_hash": fingerprint(survey), "frontage_roofs_m": frontage_heights,
            "segmented_roof": {"roof_m": round(heights[2], 5), "area_m2": round(mid.area + high.area, 4),
                               "roof_triangles_xyz": faces, "closure_triangles_xyz": closures,
                               "probe_xz": np.round(probe, 5).tolist()},
            "support": {"roof_levels_m": heights, "areas_m2": [round(piece.area, 4) for piece in pieces],
                        "cuts_m": cuts, "service_join_z_m": join_z, "held_out_counts": counts,
                        "original": original, "two_level": dual, "three_level": scored}}
