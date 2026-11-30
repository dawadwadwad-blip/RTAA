"""Audit half-metre roof returns against the current playable roof plans."""

import argparse
from collections import Counter
import math
from pathlib import Path

import numpy as np
from pyproj import Transformer
from shapely import intersects_xy, union_all
from shapely.geometry import Polygon, box, shape
from shapely.ops import transform

from build_church_hill_roof_evidence import cells, decode, DEST as LIDAR
from facade_area import OUT, ROOT
from world_pipeline_core import digest, fingerprint, read, write

DEST = OUT / "roof-residuals"
SOURCE_LOCK = LIDAR / "source-lock.json"
SURVEY = LIDAR / "roof-report.json"
TERRAIN = ROOT / "outputs/rva_gis/rva_gis_manifest.json"
PLAN = ROOT / "godot/station_trial/assets/church_hill_facades/visual_roofs.json"
INVENTORY = OUT / "buildings.json"
CONTEXT = OUT / "context_buildings.json"
REGISTRY = OUT / "world-pipeline/registry.json"
GRID_M = 0.5
EDGE_M = 0.75
NEIGHBOR_M = 0.35
TOLERANCE_M = 0.60
MIN_PATCH_CELLS = 8
PREVIEW_LIMIT = 240
CLASSES = ("within", "above", "below", "edge")


def source_tiles(lock):
    tiles = lock["tiles"]
    names = [tile["file"] for tile in tiles]
    if not names or len(set(names)) != len(names) or any(Path(name).name != name for name in names):
        raise ValueError("Invalid roof tile names in the source lock")
    return [SOURCE_LOCK, *(LIDAR / "noaa" / name for name in names)]


def inside(geometry, xz):
    return intersects_xy(geometry, xz[:, 0], xz[:, 1])


def triangle_height(xz, face):
    vertices = np.asarray(face, dtype=float)
    a, b, c = vertices[:, [0, 2]]
    directions = np.column_stack((b - a, c - a))
    if abs(np.linalg.det(directions)) < 1e-8:
        raise ValueError("Degenerate playable roof triangle")
    uv = (xz - a) @ np.linalg.inv(directions).T
    covered = (uv >= -1e-7).all(axis=1) & (uv.sum(axis=1) <= 1 + 1e-7)
    return covered, vertices[0, 1] + uv @ (vertices[1:, 1] - vertices[0, 1])


def predicted_height(xz, baseline, addition=None, replacement=None, raised=None):
    if sum(item is not None for item in (addition, replacement, raised)) > 1:
        raise ValueError("Conflicting playable roof plans")
    surfaces = raised or (replacement or {}).get("segmented_roof")
    if surfaces:
        base_height = replacement["roof_m"] if replacement else baseline
        result = np.full(len(xz), float(base_height))
        for face in surfaces["roof_triangles_xyz"]:
            covered, height = triangle_height(xz, face)
            result[covered] = np.maximum(result[covered], height[covered])
        return result
    if replacement and "blue_surfaces" in replacement:
        result = np.full(len(xz), -np.inf)
        for region in replacement["blue_surfaces"]:
            for face in region["roof"]:
                covered, height = triangle_height(xz, face)
                result[covered] = np.maximum(result[covered], height[covered])
        if not np.isfinite(result).all():
            raise ValueError("Playable roof triangles do not cover sampled footprint")
        return result
    result = np.full(len(xz), float(replacement["roof_m"]) if replacement else float(baseline))
    if replacement and "high_boundary_xz" in replacement:
        result[inside(Polygon(replacement["high_boundary_xz"]), xz)] = replacement["high_roof_m"]
    elif addition:
        result[inside(Polygon(addition["boundary_xz"]), xz)] = addition["roof_m"]
    return result


def residual_stats(residual):
    if not len(residual):
        return {"cells": 0, "median_m": None, "p90_absolute_m": None, "within_tolerance_fraction": None}
    return {"cells": len(residual), "median_m": round(float(np.median(residual)), 3),
            "p90_absolute_m": round(float(np.quantile(abs(residual), .9)), 3),
            "within_tolerance_fraction": round(float(np.mean(abs(residual) <= TOLERANCE_M)), 4)}


def patches(points, residual, kinds, stable_ground):
    """Group like residuals by four-neighbor continuity and measured height."""
    keys = np.floor(points[:, :2] / GRID_M).astype(int)
    lookup = {tuple(key): i for i, key in enumerate(keys) if kinds[i] in ("above", "below")}
    pending = set(lookup.values())
    components = []
    while pending:
        seed = min(pending)
        pending.remove(seed)
        component = [seed]
        for i in component:
            x, z = keys[i]
            for key in ((x - 1, z), (x + 1, z), (x, z - 1), (x, z + 1)):
                j = lookup.get(key)
                if (j in pending and kinds[j] == kinds[i]
                        and abs(points[i, 2] - points[j, 2]) <= .65):
                    pending.remove(j)
                    component.append(j)
        if len(component) < MIN_PATCH_CELLS:
            continue
        parity = keys[component].sum(axis=1) % 2
        split = [residual[np.array(component)[parity == p]] for p in (0, 1)]
        delta = round(abs(float(np.median(split[0]) - np.median(split[1]))), 3) if min(map(len, split)) >= 3 else None
        sample = points[component]
        components.append({"kind": kinds[seed], "cells": len(component),
                           "center_xzy_m": np.round(np.median(sample, axis=0), 3).tolist(),
                           "observed_y_range_m": [round(float(sample[:, 2].min()), 3), round(float(sample[:, 2].max()), 3)],
                           "residual": residual_stats(residual[component]), "split_cells": list(map(len, split)),
                           "split_delta_m": delta,
                           "status": "review" if stable_ground and delta is not None and delta <= .35 else "hold"})
    return sorted(components, key=lambda row: (-row["cells"], row["center_xzy_m"]))


def audit_building(building, footprint, neighbors, roof, survey, addition=None, replacement=None, raised=None):
    ground = survey["ground_control"]
    raw = roof[inside(footprint, roof[:, :2])]
    if ground is None:
        raise ValueError("Missing terrain registration for " + building["id"])
    points = cells(raw + np.array([0, 0, ground["dem_minus_lidar_m"]]), GRID_M)
    points = points[inside(footprint, points[:, :2])]
    stable = ground["cells"] >= 8 and ground["spread_m"] <= .90
    predicted = predicted_height(points[:, :2], building["roof_m"], addition, replacement, raised)
    residual = points[:, 2] - predicted
    near_neighbor = inside(neighbors.buffer(NEIGHBOR_M), points[:, :2])
    core = inside(footprint.buffer(-EDGE_M), points[:, :2]) & ~near_neighbor
    kind = np.where(~core, "edge", np.where(residual > TOLERANCE_M, "above",
                                           np.where(residual < -TOLERANCE_M, "below", "within")))
    vector = [[*np.round(row, 3).tolist(), round(float(error), 3)] for row, error in zip(points, residual, strict=True)]
    groups = {name: [value for k, value in zip(kind, vector, strict=True) if k == name] for name in CLASSES}
    preview = {name: values[::max(1, math.ceil(len(values) / (PREVIEW_LIMIT // len(CLASSES))))]
               for name, values in groups.items()}
    candidates = patches(points, residual, kind, stable)
    return {"building_id": building["id"], "raw_returns": len(raw), "cell_counts": dict(Counter(kind.tolist())),
            "footprint_signature": fingerprint(building["footprint_xz"]),
            "ground_stable": stable, "ground_control": ground, "neighbor_mask_cells": int(near_neighbor.sum()),
            "baseline": residual_stats(points[core, 2] - building["roof_m"]), "playable": residual_stats(residual[core]),
            "edge_residual": residual_stats(residual[~core]), "patches": candidates,
            "preview_xzy_residual_m": preview, "groups_xzy_residual_m": groups}


def load_footprints(inventory):
    footprints = {key: shape(row["footprint_xz"]) for key, row in inventory.items()}
    origin = read(OUT / "area.json")["origin_grid_m_en"]
    project = Transformer.from_pipeline(read(TERRAIN)["source_projection"])

    def local(lon, lat):
        e, n = project.transform(lon, lat, errcheck=True)
        return np.asarray(e) - origin[0], origin[1] - np.asarray(n)

    for feature in read(CONTEXT):
        if feature["id"] not in footprints:
            polygon = transform(local, shape(feature["geometry"]))
            if polygon.is_valid:
                footprints[feature["id"]] = polygon
    return origin, footprints


def run(output=DEST / "audit.json"):
    lock, survey, plan, registry = map(read, (SOURCE_LOCK, SURVEY, PLAN, REGISTRY))
    paths = source_tiles(lock)[1:]
    for path, tile in zip(paths, lock["tiles"], strict=True):
        if path.stat().st_size != tile["bytes"] or digest(path) != tile["sha256"]:
            raise ValueError("LiDAR tile differs from the saved source lock: " + path.name)
    scope = sorted(registry["scope_building_ids"])
    terrain = digest(TERRAIN)
    if (len(set(scope)) != 10 or len(scope) != 10 or sorted(plan["scope"]) != scope or survey["scope"] != scope
            or survey["terrain_manifest_sha256"] != terrain or plan["terrain_manifest_sha256"] != terrain):
        raise ValueError("Roof audit requires the frozen ten buildings and current terrain")
    inventory = {row["id"]: row for row in read(INVENTORY)}
    origin, footprints = load_footprints(inventory)
    observations = {row["building_id"]: row for row in survey["buildings"]}
    additions = {row["building_id"]: row for row in plan["additions"]}
    replacements = {row["building_id"]: row for row in plan["replacements"]}
    raised = {row["building_id"]: row for row in plan.get("raised_roofs", [])}
    extent = union_all([footprints[key] for key in scope]).buffer(1)
    cloud, headers = decode(paths, extent.bounds, origin)
    roof = cloud[6]
    buildings = []
    for key in scope:
        footprint = footprints[key]
        if not footprint.is_valid or observations[key]["footprint_signature"] != fingerprint(inventory[key]["footprint_xz"]):
            raise ValueError("Survey does not match the footprint for " + key)
        bounds = box(*footprint.buffer(NEIGHBOR_M).bounds)
        local_roof = roof[inside(bounds, roof[:, :2])]
        neighbors = union_all([item for other, item in footprints.items() if other != key and item.intersects(bounds)])
        buildings.append(audit_building(inventory[key], footprint, neighbors, local_roof,
                                        observations[key], additions.get(key), replacements.get(key), raised.get(key)))
    report = {"schema": "rva-roof-residuals/1", "scope": scope, "buildings": buildings,
              "cell_size_m": GRID_M, "edge_margin_m": EDGE_M, "neighbor_margin_m": NEIGHBOR_M,
              "tolerance_m": TOLERANCE_M, "minimum_patch_cells": MIN_PATCH_CELLS,
              "source": {"collection": lock["collection"], "tiles": lock["tiles"], "headers": headers,
                         "context_sha256": digest(CONTEXT), "neighbor_footprints": len(footprints) - len(scope),
                         "terrain_sha256": terrain, "plan_sha256": digest(PLAN), "survey_sha256": digest(SURVEY)},
              "limits": "Class-6 returns and plan elevations support a mismatch review. Ownership, chimneys and repeatable roof geometry require separate evidence."}
    write(output, report)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEST / "audit.json")
    audit = run(parser.parse_args().output)
    print(f"Audited {len(audit['buildings'])} roofs across {sum(sum(row['cell_counts'].values()) for row in audit['buildings'])} cells")
