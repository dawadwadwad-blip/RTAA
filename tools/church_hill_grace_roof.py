"""Fit the main hipped roof at 2209 East Grace from the locked Church Hill survey."""

import numpy as np
from shapely import intersects_xy, set_precision, union_all
from shapely.affinity import affine_transform
from shapely.geometry import LineString, Polygon, box, shape

from church_hill_roof_residuals import GRID_M, residual_stats
from church_hill_school_roof import PRECISION, parts, region_mesh, wall_frame
from facade_area import OUT
from world_pipeline_core import fingerprint

BUILDING_ID = "osm/way/365615575"
EVIDENCE = OUT / "grace-roof" / "fine-survey.json"
SHARED_MARGIN_M = .35


def robust_fit(design, heights):
    keep = np.ones(len(heights), dtype=bool)
    for _ in range(4):
        if keep.sum() < 24:
            raise ValueError("Too few inliers for the roof plane")
        coefficients, _, rank, _ = np.linalg.lstsq(design[keep], heights[keep], rcond=None)
        if rank != design.shape[1]:
            raise ValueError("Roof plane samples are underdetermined")
        error = abs(design @ coefficients - heights)
        keep = error < max(.28, float(np.median(error)) * 2.8)
    return coefficients, float(np.median(error))


def envelope(points, planes):
    return np.min(np.column_stack([points @ np.array(plane[:2]) + plane[2] for plane in planes]), axis=1)


def fit_planes(train, prior, review):
    x, z, y = train.T
    x0, x1 = review["center_training_x_m"]
    z0, z1 = review["center_training_z_m"]
    core = (x > x0) & (x < x1) & (z > z0) & (z < z1) & (y > prior + 2)
    if core.sum() < 250:
        raise ValueError("Insufficient roof samples in the measured center")
    best = None
    for ridge in np.linspace(*review["ridge_search_m"], 33):
        design = np.c_[np.ones(core.sum()), x[core] - 20,
                       np.maximum(z[core] - ridge, 0), np.maximum(ridge - z[core], 0)]
        values, error = robust_fit(design, y[core])
        if best is None or error < best[0]:
            best = (error, float(ridge), values)
    _, ridge, (height, run, north, south) = best
    if not (-.8 < north < -.18 and -.8 < south < -.18 and abs(run) < .08):
        raise ValueError("Invalid opposing eave slopes")
    planes = [(float(run), float(north), float(height - run * 20 - north * ridge)),
              (float(run), float(-south), float(height - run * 20 + south * ridge))]
    difference = y - envelope(train[:, :2], planes)
    for index, (a, b) in enumerate(review["hip_training_x_m"]):
        lower, upper = review["hip_training_z_m"]
        keep = (x >= a) & (x < b) & (z >= lower) & (z <= upper) & (difference < -.18) & (y > prior + 2.2)
        (slope, intercept), _ = robust_fit(np.c_[x[keep], np.ones(keep.sum())], y[keep])
        if not .18 <= slope * (1 if index == 0 else -1) <= .85:
            raise ValueError("Invalid hip slope at the roof end")
        planes.append((float(slope), 0, float(intercept)))
    return planes, ridge, float(height)


def plane_clip(bounds, delta):
    """Clip a bounding polygon to locations where this roof plane is lowest."""
    x0, z0, x1, z1 = bounds
    domain = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    values = [delta[0] * x + delta[1] * z + delta[2] for x, z in domain]
    clipped = []
    for i, a in enumerate(domain):
        j = (i + 1) % len(domain)
        v, w = values[i], values[j]
        if v <= 0:
            clipped.append(a)
        if (v < 0 < w) or (w < 0 < v):
            b = domain[j]
            fraction = v / (v - w)
            clipped.append(tuple(p + fraction * (q - p) for p, q in zip(a, b, strict=True)))
    return Polygon(clipped) if len(clipped) >= 3 else Polygon()


def fit(local, eligible, outline, base, review):
    train, held = local[eligible == 0], local[eligible == 1]
    if min(len(train), len(held)) < 600:
        raise ValueError("Roof fit requires adequate alternating training and held-out cells")
    planes, ridge, ridge_height = fit_planes(train, base, review)
    training_height = envelope(train[:, :2], planes)
    bounds = [float(np.mean(pair)) for pair in review["extent_search_m"]]

    def mask(points, choices):
        left, right, south = choices
        region = outline.intersection(box(left, south, right, outline.bounds[3] + 1))
        return intersects_xy(region, points[:, 0], points[:, 1])

    def error(choices):
        modeled = np.where(mask(train, choices), training_height, base)
        return float(np.mean(np.minimum(abs(modeled - train[:, 2]), 2.5)))

    for _ in range(2):
        for axis, limits in enumerate(review["extent_search_m"]):
            bounds = min((bounds[:axis] + [float(v)] + bounds[axis + 1:] for v in np.linspace(*limits, 13)), key=error)
    selected = mask(held, bounds)
    if not .65 < np.mean(selected) < .94:
        raise ValueError("Main roof selection does not isolate the attached lower areas")
    model = np.where(selected, envelope(held[:, :2], planes), base)
    flat_elevation = float(np.median(train[mask(train, bounds), 2]))
    prior = residual_stats(held[:, 2] - base)
    flat = residual_stats(held[:, 2] - np.where(selected, flat_elevation, base))
    fitted = residual_stats(held[:, 2] - model)
    if (fitted["p90_absolute_m"] > 2.1 or fitted["p90_absolute_m"] >= prior["p90_absolute_m"] * .35
            or fitted["within_tolerance_fraction"] < flat["within_tolerance_fraction"] + .24):
        raise ValueError(f"Main roof failed held-out comparison: {prior}, {flat}, {fitted}")
    return {"planes": planes, "ridge_z_m": ridge, "mid_ridge_y_m": ridge_height,
            "extent_bounds_m": bounds, "flat_control_y_m": flat_elevation, "training_cells": len(train),
            "held_out_main_cells": int(selected.sum()), "prior": prior, "flat_control": flat, "fitted": fitted}


def plan(building, observation, survey, review):
    signature = fingerprint(building["footprint_xz"])
    if (building["id"] != BUILDING_ID or survey["building_id"] != BUILDING_ID or not survey["ground_stable"]
            or observation["footprint_signature"] != signature or survey["footprint_signature"] != signature):
        raise ValueError("East Grace roof evidence is stale or ground control is unstable")
    origin, basis = wall_frame(building, review["axis_edge"])
    rotation = basis.T
    matrix = [*rotation.ravel(), *(-rotation @ origin)]
    footprint = shape(building["footprint_xz"])
    mapped = set_precision(affine_transform(footprint, matrix), PRECISION)
    blocked = union_all([affine_transform(LineString([wall["a_xz"], wall["b_xz"]]), matrix).buffer(SHARED_MARGIN_M)
                         for wall in building["walls"] if wall["shared"]])
    usable = set_precision(mapped.difference(blocked), PRECISION)
    xyz = np.asarray(survey["points_xzy"], dtype=float)
    local_points = np.c_[(xyz[:, :2] - origin) @ basis, xyz[:, 2]]
    parity = np.floor(xyz[:, :2] / GRID_M).astype(int).sum(axis=1) % 2
    prior = building["roof_m"]
    support = fit(local_points, parity, usable, prior, review)
    left, right, south = support["extent_bounds_m"]
    main = set_precision(usable.intersection(box(left, south, right, mapped.bounds[3] + 1)), PRECISION)
    retained = mapped.difference(main)
    street, = [wall for wall in building["walls"] if wall["ring"] == 0 and wall["edge"] == review["continued_brick_edge"]]
    street_line = affine_transform(LineString([street["a_xz"], street["b_xz"]]), matrix)
    if not street["street_facing"] or street["shared"] or main.buffer(.04).intersection(street_line).length <= 10:
        raise ValueError("East Grace brick continuation must attach to a nonshared mapped street wall")
    regions = []
    for index, plane in enumerate(support["planes"]):
        region = main
        for j, other in enumerate(support["planes"]):
            if j != index:
                delta = [a - b for a, b in zip(plane, other, strict=True)]
                region = set_precision(region.intersection(plane_clip(main.bounds, delta)), PRECISION)
        regions.extend((polygon, plane) for polygon in parts(region, "Polygon"))
    if len(regions) < 4 or abs(sum(p.area for p, _ in regions) - main.area) > .004:
        raise ValueError("East Grace roof planes do not cover the measured main region")
    regions.extend((polygon, (0, 0, prior)) for polygon in parts(retained, "Polygon"))
    faces, closures = region_mesh(mapped, regions, origin, basis, prior)
    if not faces or not closures:
        raise ValueError("East Grace roof mesh is empty")
    roof_height = max(v[1] for face in faces for v in face)
    if not prior + 2 < roof_height < prior + 12 or any(v[1] < prior - .00001 for t in faces + closures for v in t):
        raise ValueError("East Grace roof geometry exceeds its allowed elevation")
    probe = np.array([20, support["ridge_z_m"]]) @ basis.T + origin
    return {"building_id": BUILDING_ID, "footprint_signature": signature, "prior_roof_m": prior, "roof_m": roof_height,
            "outline_xz": building["footprint_xz"]["coordinates"][0][:-1], "source_ids": review["source_ids"],
            "review_note": review["review_note"], "survey_hash": fingerprint(survey), "roof_triangles_xyz": faces,
            "closure_triangles_xyz": closures, "area_m2": round(main.area, 4), "retained_area_m2": round(retained.area, 4),
            "shared_clearance_m": SHARED_MARGIN_M, "continued_brick_wall_id": street["id"],
            "probe_xz": np.round(probe, 5).tolist(), "support": support}
