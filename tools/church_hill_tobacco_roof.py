"""Find independently scored roof patches for American Tobacco Center inspection."""

from collections import Counter

import numpy as np
from scipy.ndimage import gaussian_filter1d, label
from shapely import intersects_xy
from shapely.geometry import Polygon, shape

from church_hill_roof_residuals import DEST as AUDIT_DIR, INVENTORY, PLAN, residual_stats
from church_hill_school_roof import wall_frame
from facade_area import OUT
from world_pipeline_core import digest, fingerprint, read, write

BUILDING_ID = "osm/way/207771778"
DEST = OUT / "tobacco-roof"
STUDY = DEST / "study.json"
GRID_M = 1.0
HEIGHT_TOLERANCE_M = .60
MIN_RECT_M2 = 30
MAX_PATCHES = 20
CORNER_BUFFER_M = .35
COLORS = ("f2be6b", "8ad9d0", "d5a2dc", "e68c79", "accc83", "98b8e5")


def stable_heights(train_y, low_y, high_y):
    target = train_y[(train_y >= low_y) & (train_y <= high_y)]
    bins = np.arange(low_y, high_y + .1, .1)
    counts, _ = np.histogram(target, bins)
    smooth = gaussian_filter1d(counts.astype(float), 1.2)
    peaks = []
    while smooth.max(initial=0) > 12 and len(peaks) < len(COLORS):
        index = int(smooth.argmax())
        at = (bins[index] + bins[index + 1]) / 2
        accepted = target[abs(target - at) < .27]
        if len(accepted) >= 100:
            peaks.append(float(np.median(accepted)))
        smooth[abs(bins[:-1] + .05 - at) < .9] = 0
    return sorted(peaks)


def pop_rectangle(mask):
    """Find the largest solid grid rectangle with both spans at least 3 m."""
    best = None
    for lower in range(mask.shape[0]):
        present = mask[lower].copy()
        for upper in range(lower + 1, mask.shape[0]):
            present &= mask[upper]
            if not np.any(present):
                break
            if upper - lower < 2:
                continue
            edges = np.flatnonzero(np.diff(np.r_[False, present, False]))
            for left, right in edges.reshape(-1, 2):
                area = (right - left) * (upper - lower + 1)
                if right - left >= 3 and (best is None or area > best[0]):
                    best = int(area), int(left), int(right), lower, upper + 1
    if best is None or best[0] < MIN_RECT_M2:
        return None
    area, left, right, lower, upper = best
    mask[lower:upper, left:right] = False
    return area, left, right, lower, upper


def split_input(audit, building, corner):
    origin, basis = wall_frame(building, 10)
    footprint = shape(building["footprint_xz"])
    protected = Polygon(corner["boundary_xz"]).buffer(CORNER_BUFFER_M)
    core = np.asarray([sample[:3] for kind, points in audit["groups_xzy_residual_m"].items()
                       if kind != "edge" for sample in points], dtype=float)
    parity = np.floor(core[:, :2] / .5).astype(int).sum(axis=1) % 2
    exterior = ~intersects_xy(protected, core[:, 0], core[:, 1])
    local = np.c_[(core[:, :2] - origin) @ basis, core[:, 2]]
    return footprint, protected, origin, basis, local, parity, exterior


def hold_groups(points, indices, counts, threshold, reason, origin, basis, first):
    sample_mask = points[:, 2] < threshold if reason == "below_roof_envelope" else points[:, 2] > threshold
    bins = indices[sample_mask]
    density = np.zeros_like(counts)
    np.add.at(density, (bins[:, 1], bins[:, 0]), 1)
    components, size = label(density >= np.maximum(1, np.ceil(counts * .67)))
    values = components[indices[:, 1], indices[:, 0]]
    groups = []
    for index in range(1, size + 1):
        selection = (values == index) & sample_mask
        if selection.sum() < 20:
            continue
        rows, cols = np.nonzero(components == index)
        mid = (np.array([np.median(cols) + .5, np.median(rows) + .5]) + first) * GRID_M
        x, z = mid @ basis.T + origin
        groups.append({"reason": reason, "training_cells": int(selection.sum()), "grid_cells": len(rows),
                       "position_xyz": [round(float(x), 3), round(float(np.median(points[selection, 2])), 3), round(float(z), 3)]})
    return sorted(groups, key=lambda row: -row["training_cells"])[:6]


def fit(audit, building, corner):
    if (audit["building_id"] != BUILDING_ID or not audit["ground_stable"]
            or audit["footprint_signature"] != fingerprint(building["footprint_xz"])):
        raise ValueError("ATC study needs a current, terrain-registered target footprint")
    footprint, protected, origin, basis, local, parity, exterior = split_input(audit, building, corner)
    train, held = (local[(parity == k) & exterior] for k in (0, 1))
    low_y = building["roof_m"] - 1.2
    high_y = corner["roof_m"] + 4.0
    heights = stable_heights(train[:, 2], low_y, high_y)
    if not heights or len(train) < 1000 or len(held) < 1000:
        raise ValueError("ATC study lacks distinct modes or validation samples")
    buckets = np.floor(train[:, :2] / GRID_M).astype(int)
    first = buckets.min(axis=0)
    width, depth = buckets.max(axis=0) - first + 1
    indices = buckets - first
    counts = np.zeros((depth, width), dtype=int)
    np.add.at(counts, (indices[:, 1], indices[:, 0]), 1)
    scores = np.zeros((len(heights), depth, width), dtype=int)
    for n, height in enumerate(heights):
        present = indices[abs(train[:, 2] - height) <= HEIGHT_TOLERANCE_M]
        np.add.at(scores[n], (present[:, 1], present[:, 0]), 1)
    votes = scores.argmax(axis=0)
    accepted = scores.max(axis=0) >= np.maximum(1, np.ceil(counts * .67))

    def corners(left, right, lower, upper):
        return (np.array([[left, lower], [right, lower], [right, upper], [left, upper]]) * GRID_M + first) @ basis.T + origin

    # Reject cells that straddle the exact street corner or the outside outline.
    for row, col in zip(*np.nonzero(accepted), strict=True):
        grid_polygon = Polygon(corners(col, col + 1, row, row + 1))
        if not footprint.covers(grid_polygon) or protected.intersects(grid_polygon):
            accepted[row, col] = False

    def selected(points, bounds):
        x, z = points[:, :2].T
        return (x >= bounds[0]) & (x < bounds[1]) & (z >= bounds[2]) & (z < bounds[3])

    available = [accepted & (votes == n) for n in range(len(heights))]
    candidates = []
    rejected = Counter()
    for n, mask in enumerate(available):
        while (rectangle := pop_rectangle(mask)) is not None:
            area, left, right, lower, upper = rectangle
            bounds = [(left + first[0]) * GRID_M, (right + first[0]) * GRID_M,
                      (lower + first[1]) * GRID_M, (upper + first[1]) * GRID_M]
            training = train[selected(train, bounds), 2]
            evaluation = held[selected(held, bounds), 2]
            if len(training) < 24 or len(evaluation) < 24:
                rejected["sparse_split"] += 1
                continue
            height = float(np.median(training))
            error = residual_stats(evaluation - height)
            if error["p90_absolute_m"] > .65 or error["within_tolerance_fraction"] < .87:
                rejected["inconsistent_heldout"] += 1
                continue
            polygon = Polygon(corners(left, right, lower, upper))
            if not footprint.covers(polygon) or polygon.intersects(protected):
                rejected["outside_protected_extent"] += 1
                continue
            candidates.append({"area_m2": area * GRID_M**2, "roof_m": round(height, 3),
                               "outline_xz": np.round(np.array(polygon.exterior.coords)[:-1], 4).tolist(),
                               "station_bounds_m": bounds, "color": COLORS[n], "training_cells": len(training),
                               "held_out": error, "prior_error": residual_stats(evaluation - building["roof_m"])})
    candidates.sort(key=lambda r: (-r["area_m2"], r["roof_m"], r["outline_xz"]))
    kept = candidates[:MAX_PATCHES]
    for number, item in enumerate(kept, 1):
        item["id"] = number
    selected_cells = [held[selected(held, item["station_bounds_m"]), 2] for item in kept]
    old = np.concatenate([source - building["roof_m"] for source in selected_cells]) if kept else np.array([])
    new = np.concatenate([source - r["roof_m"] for source, r in zip(selected_cells, kept, strict=True)]) if kept else np.array([])
    holds = hold_groups(train, indices, counts, low_y, "below_roof_envelope", origin, basis, first)
    holds += hold_groups(train, indices, counts, high_y, "above_roof_envelope", origin, basis, first)
    return {"schema": "rva-tobacco-roof-study/1", "building_id": BUILDING_ID,
            "footprint_signature": audit["footprint_signature"], "protected_corner_signature": fingerprint(corner),
            "protected_corner_roof_m": corner["roof_m"], "stable_modes_m": heights, "grid_m": GRID_M,
            "corner_buffer_m": CORNER_BUFFER_M, "candidate_patches": kept, "rejected_rectangles": dict(rejected),
            "hold_groups": holds,
            "eligible_train": len(train), "eligible_held_out": len(held), "protected_core_cells": int((~exterior).sum()),
            "lower_cells_held": int((local[exterior, 2] < low_y).sum()),
            "upper_outliers_held": int((local[exterior, 2] > high_y).sum()),
            "patch_area_m2": round(sum(r["area_m2"] for r in kept), 2),
            "remaining_footprint_m2": round(footprint.difference(protected).area, 2),
            "baseline_in_proposed_patches": residual_stats(old), "fit_in_proposed_patches": residual_stats(new),
            "status": "review_only", "limits": "Held-out cells come from the same LiDAR survey. Open areas, rooftop equipment, exterior edges and façade joins require separate evidence."}


def run(audit_path=AUDIT_DIR / "audit.json", roof_path=PLAN, output=STUDY):
    measured = read(audit_path)
    roof = read(roof_path)
    if measured["source"]["plan_sha256"] != digest(roof_path) or measured["scope"] != roof["scope"]:
        raise ValueError("ATC study needs the current ten-building roof audit")
    building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
    corner, = [row for row in roof["additions"] if row["building_id"] == BUILDING_ID]
    audit, = [row for row in measured["buildings"] if row["building_id"] == BUILDING_ID]
    result = fit(audit, building, corner)
    result["roof_plan_sha256"] = digest(roof_path)
    result["audit_sha256"] = digest(audit_path)
    write(output, result)
    return result


if __name__ == "__main__":
    report = run()
    print(f"American Tobacco Center: {len(report['candidate_patches'])} review patches, {report['patch_area_m2']:.0f} m²")
