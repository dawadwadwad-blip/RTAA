"""Check a photo-supported gable hypothesis against cached Shockoe LiDAR cells."""

import argparse

import numpy as np
from shapely.geometry import shape

from tools.build_richmond_facades import SHOCKOE_ROOF_SURVEY, design, fingerprint
from tools.facade_pilot import common


def design_matrix(local, ridge):
    along, across = local.T
    return np.column_stack((np.ones(len(local)), along,
                            np.maximum(ridge - across, 0), np.maximum(across - ridge, 0)))


def fit_fold(local, heights, candidates):
    best = None
    for ridge in candidates:
        sides = local[:, 1] < ridge
        if min(sides.sum(), (~sides).sum()) < 12:
            continue
        matrix = design_matrix(local, ridge)
        # Downweight edge returns and small features without discarding validation cells.
        weights = np.ones(len(heights))
        for _ in range(5):
            coeff, _, rank, _ = np.linalg.lstsq(matrix * weights[:, None], heights * weights, rcond=None)
            residual = abs(matrix @ coeff - heights)
            weights = np.sqrt(np.minimum(1, .3 / np.maximum(residual, 1e-9)))
        if rank != 4 or abs(coeff[1]) > .12 or not all(-1.4 <= s <= -.12 for s in coeff[2:]):
            continue
        score = float(np.mean(np.minimum(residual, 1.0)))
        if best is None or score < best[0]:
            best = score, float(ridge), coeff
    if best is None:
        raise ValueError("No opposing roof planes with enough measured support.")
    return best[1:]


def error_stats(residual):
    return {"median_abs_m": round(float(np.median(abs(residual))), 3),
            "p90_abs_m": round(float(np.quantile(abs(residual), .9)), 3)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("building_id", help="Building where the reference suggests a gabled main roof")
    args = parser.parse_args()
    snapshot, buildings, *_ = design("shockoe_bottom")
    survey = common.read(SHOCKOE_ROOF_SURVEY)
    if survey["active_manifest_sha256"] != snapshot:
        parser.error("Refresh the Shockoe roof survey for this GIS snapshot.")
    record = next((r for r in survey["buildings"] if r["building_id"] == args.building_id), None)
    building = buildings.get(args.building_id)
    if not record or not building:
        parser.error("The building needs an active footprint and cached roof survey.")
    outline = building["footprint_xz"]
    if fingerprint(outline) != record["footprint_signature"]:
        parser.error("The survey footprint differs from the current footprint.")
    xzy = np.asarray(record["registered_cells_xzy_m"], dtype=float)
    if xzy.ndim != 2 or xzy.shape[1] != 3 or not np.isfinite(xzy).all():
        parser.error("No finite roof samples for the selected building.")
    footprint = shape(outline)
    center = np.array(footprint.centroid.coords[0])
    rectangle = np.asarray(footprint.minimum_rotated_rectangle.exterior.coords)
    edges = np.diff(rectangle, axis=0)
    lengths = np.linalg.norm(edges, axis=1)
    if max(lengths) < 1.25 * min(lengths):
        parser.error("A clear long footprint axis is required for this fit.")
    along = edges[lengths.argmax()] / max(lengths)
    across = np.array([-along[1], along[0]])
    frame = np.column_stack((along, across))
    local = (xzy[:, :2] - center) @ frame
    heights = xzy[:, 2]
    corners = (rectangle - center) @ frame
    low, high = corners[:, 1].min(), corners[:, 1].max()
    candidates = np.linspace(low + .25 * (high - low), high - .25 * (high - low), 41)
    parity = np.floor(xzy[:, :2] / 2).astype(int).sum(axis=1) % 2
    gable_residual = np.empty(len(xzy))
    flat_residual = np.empty(len(xzy))
    try:
        for side in (0, 1):
            held = parity == side
            ridge, coeff = fit_fold(local[~held], heights[~held], candidates)
            gable_residual[held] = design_matrix(local[held], ridge) @ coeff - heights[held]
            flat_residual[held] = np.median(heights[~held]) - heights[held]
        ridge, coeff = fit_fold(local, heights, candidates)
    except ValueError as error:
        parser.error(str(error))
    fitted_errors = error_stats(gable_residual)
    flat_errors = error_stats(flat_residual)
    report = {
        "building_id": args.building_id, "address": record["address"],
        "snapshot": snapshot, "footprint_signature": record["footprint_signature"],
        "roof_survey_sha256": common.sha(SHOCKOE_ROOF_SURVEY),
        "registered_cells": len(xzy), "shell_height_source": record["baseline_height_source"],
        "absolute_elevation_m": {
            "current_cap": record["baseline_roof_m"], "lidar_median": record["registered_median_roof_m"],
            "fitted_ridge_at_center": round(float(coeff[0]), 3),
        },
        "held_out_errors": {"current_cap": error_stats(record["baseline_roof_m"] - heights),
                            "flat_lidar_fit": flat_errors, "gable_fit": fitted_errors},
        "gable_improves_on_flat": all(fitted_errors[k] < flat_errors[k] for k in fitted_errors),
        "fit": {"origin_xz": center.tolist(), "along_xz": along.tolist(), "across_xz": across.tolist(),
                "ridge_across_m": ridge, "height_and_slopes": coeff.tolist()},
        "status": "review_only",
        "limitations": ["Fits the main roof along the long footprint axis.",
                        "Does not fit the front gable face, dormers, chimneys or wall corners."],
    }
    path = SHOCKOE_ROOF_SURVEY.parent / f"gable-{args.building_id.replace('/', '-')}.json"
    common.write(path, report)
    print(path)


if __name__ == "__main__":
    main()
