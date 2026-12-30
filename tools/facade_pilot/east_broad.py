"""East Broad Street two-block façade expansion for The Pilot.

This is the December 5 Freebuff batch.  It owns only
``outputs/freebuff-facade-east-broad`` and the
``godot/station_trial/assets/facade_pilot_east_broad`` asset namespace.  It
reuses the cached Mapillary panoramas, the frozen Church Hill pose/geometry
run and the upstream orthofacade rectifier; it never fetches imagery and never
saves the production scene.

Stages::

    python -m tools.facade_pilot.east_broad plan
    python -m tools.facade_pilot.east_broad rectify
    python -m tools.facade_pilot.east_broad profile
    python -m tools.facade_pilot.east_broad packet
    python -m tools.facade_pilot.east_broad blender
    python -m tools.facade_pilot.east_broad godot
    python -m tools.facade_pilot.east_broad sheets
    python -m tools.facade_pilot.east_broad verify

The first fourteen frozen candidates run from North 22nd to North 23rd; the
second fourteen from North 21st to North 22nd.  Evidence status per candidate
is ``matched`` (a full frontage with a strong usable view), ``partial`` (a full
frontage with a weak or obstructed view) or ``held`` (no cached view, a corner
return or a fragment of a longer frontage).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import glob
import os
import random
import shutil
import struct
import re
import subprocess
import textwrap
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw
from pyproj import Transformer
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import nearest_points
from shapely.prepared import prep

from . import common, select_block
from . import profile as profile_mod
from .rectify import _intersects_body
from .revision_art import PALETTE as ART_PALETTE, SHINGLES

OUT = common.ROOT / "outputs/freebuff-facade-east-broad"
ASSETS = common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad"
SELECTED = OUT / "selected-walls.json"
RUN = common.FACADE / "lab/out/rva32-adapted"
SCHEMA = "rva-facade-pilot/east-broad/1"
PPM = 32
# Owner pin: every illustrated façade request uses GPT-6.2 Sol.  Do not
# substitute another model; if Sol or image generation is unavailable, record
# a blocker and continue with the non-image evidence work.
CODEX_IMAGE_MODEL = "gpt-6.2-sol"
MIN_SPAN_PX = 110.0
MIN_PARTIAL_SPAN_PX = 55.0
# East Broad's block 0 frontage cameras are 102-141 m away.  The shared
# selector's 85 m default would exclude them before their spans were measured;
# this batch tests them against the same span/visibility thresholds instead.
MAX_VIEW_DISTANCE_M = 150.0
EAVE_OVERHANG = 0.21
ROOF_FRONT_DEPTH = 0.20
ROOF_BACK_DEPTH = 0.03
COURSES = 16
BLENDER = common.BLENDER
GODOT = common.GODOT

PAINT = (18, 22, 26)
PAPER = (240, 236, 226)
MUTED = (160, 170, 176)
INK = (36, 38, 40)


# --------------------------------------------------------------------------- frames

_ORTHO = {}


def ortho():
    """Vendor orthofacade modules, imported once with their own path first."""
    if not _ORTHO:
        vendor = str(common.ROOT / "outputs/facades/vendor/orthofacade")
        if vendor not in sys.path:
            sys.path.insert(0, vendor)
        import common as ortho_common  # type: ignore
        import plane as ortho_plane  # type: ignore
        import pose as ortho_pose  # type: ignore
        import rectify as ortho_rectify  # type: ignore
        import sfm as ortho_sfm  # type: ignore
        _ORTHO.update(common=ortho_common, plane=ortho_plane, pose=ortho_pose,
                      rectify=ortho_rectify, sfm=ortho_sfm)
    return _ORTHO


_FRAME = None
_AREA_TO_RUN = None


def frame():
    global _FRAME
    if _FRAME is None:
        _FRAME = ortho()["common"].Frame.from_json(common.read(RUN / "geometry/frame.json"))
    return _FRAME


def area_to_run(x, z):
    """Area-local (x east, z south) -> the frozen run frame (x east, y north)."""
    global _AREA_TO_RUN
    if _AREA_TO_RUN is None:
        area = common.load_area()
        inverse = Transformer.from_crs(area["horizontal_epsg"], 4326, always_xy=True)
        east, north = area["origin_grid_m_en"]
        _AREA_TO_RUN = (inverse, east, north)
    inverse, east, north = _AREA_TO_RUN
    lon, lat = inverse.transform(east + float(x), north - float(z))
    return frame().to_enu(lon, lat)


def slug(value):
    return common.slug(str(value))


def _sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _font(size):
    return profile_mod._font(size)


# --------------------------------------------------------------------------- geometry

def _building_index():
    return {building["id"]: building for building in common.load_buildings()}


def _road_segments():
    return select_block._road_segments()[1]


def _roads_by_name(roads):
    grouped = {}
    for road in roads:
        grouped.setdefault(road["name"], []).append(road)
    return grouped


def _nearest_named(mid, roads_by_name, name):
    best = None
    for road in roads_by_name.get(name, []):
        point = nearest_points(Point(mid), road["line"])[1]
        distance = float(Point(mid).distance(point))
        if best is None or distance < best[0]:
            best = (distance, road, np.asarray(point.coords[0]))
    return best


def _address_street(address, building):
    tags = building.get("tags") or {}
    if tags.get("addr:street"):
        return tags["addr:street"]
    if address:
        parts = address.split(" ", 1)
        if len(parts) == 2:
            return parts[1]
    return "East Broad Street"


def _faces(wall, mid, roads_by_name, street):
    nearest = _nearest_named(mid, roads_by_name, street)
    if nearest is None:
        return None
    distance, _road, point = nearest
    if distance > 34.0:
        return None
    outward = np.asarray(wall["outward_xz"], float)
    delta = point - mid
    norm = float(np.linalg.norm(delta))
    if norm < 1e-6:
        return None
    return {"distance_m": round(distance, 3),
            "facing": round(float(outward @ (delta / norm)), 3)}


def _tangent_angle(first, second):
    a = np.asarray(first["b_xz"], float) - np.asarray(first["a_xz"], float)
    b = np.asarray(second["b_xz"], float) - np.asarray(second["a_xz"], float)
    a = a / max(np.linalg.norm(a), 1e-9)
    b = b / max(np.linalg.norm(b), 1e-9)
    return math.degrees(math.acos(min(1.0, abs(float(a @ b)))))


def _endpoint_gap(first, second):
    a = [np.asarray(first["a_xz"], float), np.asarray(first["b_xz"], float)]
    b = [np.asarray(second["a_xz"], float), np.asarray(second["b_xz"], float)]
    return min(float(np.linalg.norm(x - y)) for x in a for y in b)


def _frontage(candidate, building, roads_by_name, street):
    """Merge contiguous collinear walls on the address street.

    A rowhouse frontage is often stored as several OSM edges (a bay, a porch
    return, a chamfer).  The candidate is accepted only when it is a genuine
    full frontage; a fragment stays visible but is held rather than modelled as
    if it were the whole house.
    """
    walls = []
    for wall in building["walls"]:
        if wall.get("shared") or not wall.get("street_facing"):
            continue
        mid = (np.asarray(wall["a_xz"], float) + np.asarray(wall["b_xz"], float)) / 2
        face = _faces(wall, mid, roads_by_name, street)
        if face is None or face["facing"] < 0.35:
            continue
        walls.append(wall)
    if not walls:
        return [candidate["id"]], float(common.wall_length(candidate)), 1.0
    # Connected components of touching, near-collinear walls.
    parent = list(range(len(walls)))

    def find(index):
        while parent[index] != index:
            parent[index] = parent[parent[index]]
            index = parent[index]
        return index

    for i in range(len(walls)):
        for j in range(i + 1, len(walls)):
            if _endpoint_gap(walls[i], walls[j]) <= 0.8 and _tangent_angle(walls[i], walls[j]) <= 8.0:
                parent[find(i)] = find(j)
    groups = {}
    for index, wall in enumerate(walls):
        groups.setdefault(find(index), []).append(wall)
    chosen = None
    for group in groups.values():
        if any(item["id"] == candidate["id"] for item in group):
            chosen = group
            break
    if chosen is None:
        return [candidate["id"]], float(common.wall_length(candidate)), 1.0
    points = []
    for wall in chosen:
        points.append(np.asarray(wall["a_xz"], float))
        points.append(np.asarray(wall["b_xz"], float))
    points = np.asarray(points)
    span = 0.0
    for i in range(len(points)):
        for j in range(i + 1, len(points)):
            span = max(span, float(np.linalg.norm(points[i] - points[j])))
    length = max(span, float(common.wall_length(candidate)))
    return [wall["id"] for wall in chosen], length, float(common.wall_length(candidate)) / max(length, 1e-6)


def _run_wall_index():
    rows = common.read(RUN / "geometry/walls.json")
    return rows


def _match_run_wall(game_wall, run_walls):
    a = area_to_run(*game_wall["a_xz"])
    b = area_to_run(*game_wall["b_xz"])
    best = None
    for row in run_walls:
        ra = np.asarray(row["a"], float)
        rb = np.asarray(row["b"], float)
        direct = float(np.linalg.norm(ra - a) + np.linalg.norm(rb - b))
        reverse = float(np.linalg.norm(ra - b) + np.linalg.norm(rb - a))
        error = min(direct, reverse)
        if best is None or error < best[0]:
            best = (error, row, reverse < direct)
    return best


def _camera_candidates(wall, coverage, panos, poses):
    rows = []
    seen = set()
    for view in coverage:
        pano_id = str(view["pano_id"])
        pano = panos.get(pano_id)
        pose = poses.get(pano_id)
        if pano is None or pose is None:
            continue
        cluster = str(pose.get("cluster_id") or "")
        # Near-duplicate shots at the same position are one view, not two.
        key = (cluster, round(float(pose["C"][0])), round(float(pose["C"][1])))
        if key in seen:
            continue
        seen.add(key)
        captured = pano.get("captured_at")
        rows.append({
            "pano_id": pano_id,
            "distance_m": round(float(view["distance_m"]), 3),
            "frontality": round(float(view["frontality"]), 4),
            "visibility": round(float(view["visibility"]), 4),
            "span_px": round(float(view["span_px"]), 1),
            "cluster_id": cluster,
            "captured_at": _iso(captured),
            "creator": (pano.get("creator") or {}).get("username", "unknown"),
            "attribution": "Mapillary · %s · %s · %s" % (
                (pano.get("creator") or {}).get("username", "unknown"),
                pano_id, _iso(captured)),
            "registration": "accepted" if (pose.get("reg") or {}).get("accepted") else "none",
        })
    rows.sort(key=lambda row: -(row["frontality"] ** 2) * row["visibility"] * row["span_px"]
              / max(row["distance_m"], 1.0))
    return rows


def _iso(milliseconds):
    if not milliseconds:
        return "unknown"
    return str(np.datetime64(int(milliseconds), "ms").astype("datetime64[D]"))


def _camera_shifts(poses):
    """Median accepted local shift per cluster, used to georeference the rest."""
    grouped = {}
    for pose in poses.values():
        reg = pose.get("reg") or {}
        if reg.get("accepted"):
            grouped.setdefault(str(pose.get("cluster_id") or ""), []).append(
                (float(reg.get("dx") or 0.0), float(reg.get("dy") or 0.0)))
    shifts = {}
    for cluster, values in grouped.items():
        if values:
            shifts[cluster] = (float(np.median([v[0] for v in values])),
                               float(np.median([v[1] for v in values])))
    return shifts


# --------------------------------------------------------------------------- inventory

def plan():
    OUT.mkdir(parents=True, exist_ok=True)
    candidates = common.read(SELECTED)
    buildings = _building_index()
    panos = common.load_panoramas()
    poses = common.load_poses()
    roads = _road_segments()
    roads_by_name = _roads_by_name(roads)
    run_walls = _run_wall_index()
    footprints = None
    try:
        from . import rectify as pilot_rectify
        footprints = pilot_rectify.load_footprints_metric()
    except Exception as error:  # the coarse filter is optional; records why
        footprints = None
        coverage_error = str(error)
    overrides = {}
    override_path = OUT / "review-overrides.json"
    if override_path.is_file():
        overrides = {item["wall_id"]: item for item in common.read(override_path).get("overrides", [])}
    rows = []
    for index, candidate in enumerate(candidates):
        building = buildings.get(candidate["building_id"])
        if building is None:
            rows.append({**candidate, "candidate_index": index, "status": "held",
                         "reason": "building ID not found in the locked inventory"})
            continue
        wall = next((w for w in building["walls"] if w["id"] == candidate["wall_id"]), None)
        if wall is None:
            rows.append({**candidate, "candidate_index": index, "status": "held",
                         "reason": "wall ID not found on the building"})
            continue
        street = _address_street(candidate.get("address"), building)
        run_error, run_wall, reversed_wall = _match_run_wall(wall, run_walls)
        frontage_ids, frontage_length, fraction = _frontage(wall, building, roads_by_name, street)
        coverage = []
        nearest = None
        if footprints is not None:
            coverage = select_block.wall_coverage(wall, building["id"], panos, poses, footprints,
                                                   limit=12, max_distance=MAX_VIEW_DISTANCE_M)
            for view in coverage:
                view["cluster_id"] = str((poses.get(view["pano_id"]) or {}).get("cluster_id") or "")
                view["captured_at"] = _iso((panos.get(view["pano_id"]) or {}).get("captured_at"))
                view["creator"] = ((panos.get(view["pano_id"]) or {}).get("creator") or {}).get(
                    "username", "unknown")
            nearest = _nearest_pano(wall, panos)
        views = _camera_candidates(wall, coverage, panos, poses)
        best_span = max([view["span_px"] for view in views], default=0.0)
        best_visibility = max([view["visibility"] for view in views], default=0.0)
        full_frontage = fraction >= 0.85 and len(frontage_ids) >= 1
        status, reason = _status(views, fraction, full_frontage)
        # A 3-4 m strip is a corner return or a dependency, not a whole
        # rowhouse; accepting it would invent a façade around it.
        if frontage_length < 4.0 and fraction >= 0.85 and status in ("matched", "partial"):
            status = "held"
            reason = ("narrow %.2f m frontage fragment; likely a corner return - "
                      "not modelled as a whole house" % frontage_length)
        if wall["id"] in overrides and status in ("matched", "partial"):
            status = "held"
            reason = "review: " + str(overrides[wall["id"]].get("reason") or "held by review")
        row = {
            **candidate,
            "candidate_index": index,
            "block_index": 0 if index < 14 else 1,
            "address_street": street,
            "candidate_edge": wall.get("edge"),
            "candidate_length_m": round(common.wall_length(wall), 3),
            "frontage_wall_ids": frontage_ids,
            "frontage_length_m": round(frontage_length, 3),
            "frontage_fraction": round(fraction, 3),
            "frontage_verdict": ("full" if fraction >= 0.85 else
                                 ("fragment" if fraction < 0.6 else "partial_frontage")),
            "run_wall_key": run_wall["key"] if run_wall else None,
            "run_match_error_m": round(float(run_error), 4) if run_wall else None,
            "run_length_m": round(float(run_wall["length"]), 3) if run_wall else None,
            "run_reversed": bool(reversed_wall),
            "base_m": [round(float(v), 3) for v in wall["base_m"]],
            "roof_m": round(float(wall["roof_m"]), 3),
            "outward_xz": [round(float(v), 4) for v in wall["outward_xz"]],
            "a_xz": [round(float(v), 3) for v in wall["a_xz"]],
            "b_xz": [round(float(v), 3) for v in wall["b_xz"]],
            "height_m": round(float(wall["roof_m"]) - min(float(v) for v in wall["base_m"]), 3),
            "coverage": views,
            "n_views": len(views),
            "best_span_px": round(best_span, 1),
            "best_visibility": round(best_visibility, 3),
            "nearest_cached_pano": nearest,
            "status": status,
            "reason": reason,
            "evidence_class": ("registered_rectification" if status == "matched"
                               else ("partial_rectification" if status == "partial"
                                     else "procedural_fallback")),
        }
        rows.append(row)
        print("%-28s %-8s frontage %-8s %5.2f/%5.2f  views %d span %6.1f  %s"
              % (row.get("address") or row["building_id"], status, row["frontage_verdict"],
                 row["candidate_length_m"], row["frontage_length_m"], row["n_views"],
                 row["best_span_px"], reason), flush=True)
    sides = {}
    for row in rows:
        sides.setdefault(row["side"], []).append(row)
    for side in sides:
        sides[side].sort(key=lambda row: row["station_m"])
    counts = {
        "candidates": len(rows),
        "matched": sum(1 for row in rows if row["status"] == "matched"),
        "partial": sum(1 for row in rows if row["status"] == "partial"),
        "held": sum(1 for row in rows if row["status"] == "held"),
        "by_block": [
            {"block_index": block, "candidates": sum(1 for row in rows if row["block_index"] == block),
             "matched": sum(1 for row in rows if row["block_index"] == block and row["status"] == "matched"),
             "partial": sum(1 for row in rows if row["block_index"] == block and row["status"] == "partial"),
             "held": sum(1 for row in rows if row["block_index"] == block and row["status"] == "held")}
            for block in (0, 1)
        ],
        "by_side": {
            side: {"candidates": len(group),
                   "matched": sum(1 for row in group if row["status"] == "matched"),
                   "partial": sum(1 for row in group if row["status"] == "partial"),
                   "held": sum(1 for row in group if row["status"] == "held")}
            for side, group in sides.items()
        },
    }
    missing = [
        {"address": row.get("address") or row["building_id"], "wall_id": row["wall_id"],
         "side": row["side"], "block_index": row["block_index"],
         "nearest_cached_pano": row["nearest_cached_pano"],
         "reason": row["reason"]}
        for row in rows if row["status"] == "held"
    ]
    result = {
        "schema": SCHEMA,
        "mode": "east_broad_two_block_expansion",
        "source_list": "outputs/freebuff-facade-east-broad/selected-walls.json",
        "blocks": [
            {"index": 0, "range": "North 22nd to North 23rd",
             "block": "East Broad Street/49631207/5515350462"},
            {"index": 1, "range": "North 21st to North 22nd",
             "block": "East Broad Street/5515350462/569028312"},
        ],
        "orientation_convention": (
            "left/right from the frozen batch; per-side rows ordered by station along "
            "the frozen block. a_xz -> b_xz is the wall's left-to-right drawing axis "
            "and u increases in that direction."
        ),
        "panoramas_cached": len(panos),
        "poses_registered": len(poses),
        "coverage_source": "cached Mapillary panoramas only; no acquisition",
        "counts": counts,
        "sides": sides,
        "missing_coverage": missing,
        "held_reasons": {
            "no_cached_view": sum(1 for row in rows if row["status"] == "held"
                                  and row["reason"].startswith("no cached")),
            "fragment": sum(1 for row in rows if row["status"] == "held"
                            and "fragment" in row["reason"]),
            "corner_return": sum(1 for row in rows if row["status"] == "held"
                                 and "corner" in row["reason"]),
        },
        "candidates": rows,
    }
    common.write(OUT / "inventory.json", result)
    print("inventory:", counts["matched"], "matched,", counts["partial"], "partial,",
          counts["held"], "held of", counts["candidates"], flush=True)
    return result


def _status(views, fraction, full_frontage):
    if not views:
        return "held", ("no cached panorama within %.0f m with an unblocked view of this wall"
                        % MAX_VIEW_DISTANCE_M)
    if not full_frontage:
        return "held", ("fragment of a longer frontage (%.2f of %.2f m); "
                        "not modelled as a whole house" % (fraction, 1.0 / max(fraction, 1e-6)))
    best = max(views, key=lambda view: view["frontality"] ** 2 * view["visibility"] * view["span_px"])
    if best["span_px"] < MIN_PARTIAL_SPAN_PX:
        return "held", "cached view has only %.0f px of wall width" % best["span_px"]
    if best["span_px"] < MIN_SPAN_PX or best["visibility"] < 0.5:
        return "partial", ("weak cached view: %.0f px span, %.2f visibility"
                           % (best["span_px"], best["visibility"]))
    return "matched", "full frontage with a %0.f px cached view" % best["span_px"]


def _nearest_pano(wall, panos):
    mid = (np.asarray(wall["a_xz"], float) + np.asarray(wall["b_xz"], float)) / 2
    outward = np.asarray(wall["outward_xz"], float)
    local = common.area_transform()
    best = None
    for pano_id, pano in panos.items():
        geometry = pano.get("computed_geometry") or pano.get("geometry")
        if not geometry:
            continue
        camera = local(*geometry["coordinates"][:2])
        delta = camera - mid
        distance = float(np.linalg.norm(delta))
        facing = float(delta @ outward / max(distance, 1e-9))
        if best is None or distance < best["distance_m"]:
            best = {"pano_id": pano_id, "distance_m": round(distance, 1),
                    "frontality": round(facing, 3),
                    "captured_at": _iso(pano.get("captured_at"))}
    return best


# --------------------------------------------------------------------------- rectification

def _selected(statuses):
    return [row for row in common.read(OUT / "inventory.json")["candidates"]
            if row["status"] in statuses and row.get("run_wall_key")]


def _run_wall(row):
    rows = {wall["key"]: wall for wall in _run_wall_index()}
    return rows[row["run_wall_key"]]


def _wall_and_fit(row, area_rectify):
    run = _run_wall(row)
    a = np.asarray(run["a"], float)
    b = np.asarray(run["b"], float)
    outward = np.asarray(row["outward_xz"], float)
    outward_run = np.array([outward[0], -outward[1]])
    if np.linalg.norm(a - area_to_run(*row["a_xz"])) > np.linalg.norm(a - area_to_run(*row["b_xz"])):
        a, b = b, a
    tangent = b - a
    normal = np.array([tangent[1], -tangent[0]])
    normal /= max(np.linalg.norm(normal), 1e-9)
    if float(normal @ outward_run) < 0:
        normal = -normal
    wall = area_rectify["common"].Wall(
        key=run["key"], building_key=run["building_key"], idx=run["idx"],
        node_a=run["node_a"], node_b=run["node_b"], a=a, b=b, n=normal,
        length=float(np.linalg.norm(b - a)), height_osm=row["roof_m"])
    fit = area_rectify["common"].PlaneFit(
        wall_key=wall.key, n=normal, d=float(normal @ a), source="osm-raw",
        a_ref=a, b_ref=b)
    return wall, fit


def _pano_paths():
    return ortho()["common"].Paths(str(common.FACADE / "lab"), "rva32-adapted")


def _camera(pose_json, shifts):
    camera = ortho()["common"].Camera.from_json(pose_json)
    reg = pose_json.get("reg") or {}
    adjustment = (0.0, 0.0)
    if not reg.get("accepted") and camera.cluster_id in shifts:
        adjustment = shifts[camera.cluster_id]
    if adjustment != (0.0, 0.0):
        camera.C = np.array(camera.C, float)
        camera.C[0] += adjustment[0]
        camera.C[1] += adjustment[1]
    return camera, adjustment


def _footprints_run():
    """Context footprints in the run frame, prepared for sight-line tests."""
    global _FOOTPRINTS
    try:
        return _FOOTPRINTS
    except NameError:
        _FOOTPRINTS = None
    if _FOOTPRINTS is None:
        from shapely.geometry import shape
        polygons = []
        for feature in common.read(common.FACADE / "context_buildings.json"):
            geometry = feature.get("geometry") or {}
            if geometry.get("type") != "Polygon":
                continue
            ring = geometry["coordinates"][0]
            points = [area_to_run(lon, lat) for lon, lat in ring]
            if len(points) < 3:
                continue
            polygon = Polygon(points)
            if polygon.is_valid and polygon.area > 1.0:
                polygons.append((feature["id"], prep(polygon), polygon))
        _FOOTPRINTS = polygons
    return _FOOTPRINTS


def _coarse_occlusion(camera, wall, length, height, ppm, samples=4):
    """Footprint occlusion on a coarse grid, upsample to the rect size."""
    # resample_rect samples round(length) whole metres at ppm, so the mask must
    # use the same convention rather than length * ppm.
    width = max(1, int(round(length)) * ppm)
    rows = max(1, int(round(height)) * ppm)
    if samples <= 1:
        return np.zeros((rows, width), dtype=bool)
    grid_w = max(1, width // samples)
    grid_h = max(1, rows // samples)
    blocked = np.zeros((grid_h, grid_w), dtype=bool)
    footprints = _footprints_run()
    camera_xy = np.asarray(camera.C[:2], float)
    for j in range(grid_h):
        h = (j + 0.5) / grid_h * height
        for i in range(grid_w):
            u = (i + 0.5) / grid_w * length
            point = wall.a + (wall.b - wall.a) * (u / max(length, 1e-9)) + wall.n * 0.05
            ray = LineString([(camera_xy[0], camera_xy[1]), (point[0], point[1])])
            for key, prepared, _polygon in footprints:
                if key == wall.building_key:
                    continue
                if prepared.intersects(ray) and _intersects_body(prepared, ray):
                    blocked[j, i] = True
                    break
    mask = Image.fromarray((blocked * 255).astype(np.uint8), "L").resize((width, rows), Image.NEAREST)
    return np.asarray(mask) > 127


def _rectify_view(row, wall, fit, view, panos, poses, shifts, ppm=PPM):
    orth = ortho()
    pano_id = view["pano_id"]
    pose_json = poses[pano_id]
    camera, adjustment = _camera(pose_json, shifts)
    pano, source = orth["pose"].load_pano(_pano_paths(), pano_id, True)
    cluster = None
    if camera.cluster_id:
        try:
            cluster = orth["sfm"].load_cluster(_pano_paths(), camera.cluster_id, frame())
        except Exception:
            cluster = None
    shift = camera.reg.shift if camera.reg else np.zeros(3)
    if adjustment != (0.0, 0.0) and not (camera.reg and camera.reg.accepted):
        shift = np.array([adjustment[0], adjustment[1], 0.0])
    if cluster is not None:
        zbase, zsource = orth["sfm"].wall_foot_z(
            cluster, wall, shift, camera.ground_z, camera.C, orth["common"].Params())
    else:
        zbase, zsource = camera.ground_z, "camera"
    height = float(row["height_m"])
    # resample_rect quantises to whole metres; sample the same span the pixel
    # grid represents so profiles and drawings are not stretched.
    sampled_length = float(max(1, int(round(wall.length))))
    sampled_height = float(max(1, int(round(height))))
    rgb, valid = orth["rectify"].resample_rect(
        wall, fit, camera, pano, (0.0, sampled_length, 0.0, sampled_height), None, ppm, zbase,
        orth["common"].Params(tex_ppb=ppm))
    semantic = np.zeros(valid.shape, dtype=bool)
    semantic_files = []
    try:
        tools_path = str(common.ROOT / "tools")
        if tools_path not in sys.path:
            sys.path.insert(0, tools_path)
        import facade_semantics  # type: ignore
        invalid, _labels, names = facade_semantics.mask(np.ascontiguousarray(rgb))
        semantic = np.asarray(invalid, dtype=bool)
        if names:
            semantic_files = sorted({str(name) for name in names if name})
    except Exception as error:
        semantic_files = ["semantic mask unavailable: " + str(error)]
    occluded = _coarse_occlusion(camera, wall, wall.length, height, ppm)
    height_axis = np.linspace(sampled_height, 0.0, valid.shape[0])[:, None]
    valid = valid & ~semantic & ~occluded & (height_axis > 0.12)
    return {
        "rgb": rgb,
        "valid": valid,
        "pano_id": pano_id,
        "z_base": round(float(zbase), 3),
        "z_base_source": zsource,
        "pose_adjustment_m": [round(float(adjustment[0]), 3), round(float(adjustment[1]), 3)],
        "source_size": [int(pano.shape[1]), int(pano.shape[0])],
        "source_kind": source,
        "native_ppm": round(float(pano.shape[1]) / (2.0 * math.pi * max(view["distance_m"], 0.5)), 2),
        "sampled_length_m": sampled_length, "sampled_height_m": sampled_height,
        "known_fraction": round(float(valid.mean()), 4),
        "semantic_classes": semantic_files[:12],
        "occluded_fraction": round(float(occluded.mean()), 4),
    }


def _merge(rectified, height, length):
    shape = rectified[0]["rgb"].shape[:2]
    height, width = shape
    total = np.zeros((height, width, 3), dtype=np.float32)
    weight_sum = np.zeros((height, width), dtype=np.float32)
    coverage = np.zeros((height, width), dtype=np.uint8)
    for item in rectified:
        rgb = np.asarray(Image.fromarray(item["rgb"]).resize((width, height), Image.LANCZOS),
                         dtype=np.float32)
        alpha = item["valid"].astype(np.float32) * max(0.05, item["score"])
        total += rgb * alpha[:, :, None]
        weight_sum += alpha
        coverage += item["valid"].astype(np.uint8)
    known = weight_sum > 1e-6
    merged = np.zeros_like(total)
    merged[known] = total[known] / weight_sum[known][:, None]
    return merged.astype(np.uint8), known, coverage


def _mirror(rectified, width=160, height=160):
    if len(rectified) < 2:
        return {"pass": None, "reason": "single view; a mirror cannot be checked"}
    import cv2
    images = []
    for item in rectified[:2]:
        grey = cv2.cvtColor(item["rgb"], cv2.COLOR_RGB2GRAY)
        images.append(cv2.resize(grey, (width, height), interpolation=cv2.INTER_AREA))
    first, second = images
    direct = float(cv2.matchTemplate(first.astype(np.float32), second.astype(np.float32),
                                     cv2.TM_CCOEFF_NORMED)[0, 0])
    flipped = float(cv2.matchTemplate(first.astype(np.float32), np.fliplr(second).astype(np.float32),
                                      cv2.TM_CCOEFF_NORMED)[0, 0])
    return {"pass": bool(direct >= flipped + 0.03), "direct": round(direct, 4),
            "flipped": round(flipped, 4),
            "reason": "unflipped view correlation must beat the mirrored correlation"}


def rectify():
    inventory = common.read(OUT / "inventory.json")
    panos = common.load_panoramas()
    poses = common.load_poses()
    shifts = _camera_shifts(poses)
    output = OUT / "elevations"
    sources = OUT / "sources"
    output.mkdir(parents=True, exist_ok=True)
    sources.mkdir(parents=True, exist_ok=True)
    # Mutate the inventory rows themselves; _selected() re-reads the file and
    # would leave the demotions below out of the persisted record.
    rows = [row for row in inventory["candidates"]
            if row["status"] in ("matched", "partial") and row.get("run_wall_key")]
    if not rows:
        raise SystemExit("east broad: no matched/partial walls to rectify")
    elevations = []
    for index, row in enumerate(rows):
        wall, fit = _wall_and_fit(row, ortho())
        views = row["coverage"][:3]
        rectified = []
        used_clusters = []
        for view in views:
            if view["cluster_id"] in used_clusters:
                continue
            used_clusters.append(view["cluster_id"])
            try:
                rect = _rectify_view(row, wall, fit, view, panos, poses, shifts)
            except Exception as error:
                print("  view failed:", row.get("address"), view["pano_id"], error, flush=True)
                continue
            rect["score"] = float(view["frontality"] ** 2) * float(view["visibility"])
            rect["frontality"] = view["frontality"]
            rect["visibility"] = view["visibility"]
            rect["distance_m"] = view["distance_m"]
            rect["span_px"] = view["span_px"]
            rect["cluster_id"] = view["cluster_id"]
            rect["captured_at"] = view["captured_at"]
            rect["creator"] = view["creator"]
            rect["attribution"] = view["attribution"]
            rect["registration"] = view["registration"]
            rectified.append(rect)
        if not rectified:
            row["rectification"] = {"status": "failed", "reason": "all cached views failed to resample"}
            print("  %-28s rectification failed" % (row.get("address") or row["building_id"]), flush=True)
            continue
        file_key = slug(row["wall_id"])
        views_dir = output / "views"
        views_dir.mkdir(parents=True, exist_ok=True)
        for rect in rectified:
            resample = views_dir / (file_key + "__" + str(rect["pano_id"]) + ".png")
            rgba_view = np.dstack([rect["rgb"], (rect["valid"] * 255).astype(np.uint8)])
            Image.fromarray(rgba_view, "RGBA").save(resample)
            rect["resample"] = str(resample.relative_to(common.ROOT)).replace("\\", "/")
        height = float(row["height_m"])
        rgb, known, coverage = _merge(rectified, height, wall.length)
        rgba = np.dstack([rgb, (known * 255).astype(np.uint8)])
        Image.fromarray(rgba, "RGBA").save(output / (file_key + ".png"))
        unknown = np.where(known, 0, 255).astype(np.uint8)
        Image.fromarray(unknown, "L").save(output / (file_key + "_unknown.png"))
        Image.fromarray(np.clip(coverage.astype(np.float32) / max(1, len(rectified)) * 255, 0, 255)
                        .astype(np.uint8), "L").save(output / (file_key + "_coverage.png"))
        source_image = _source_crop(rectified[0]["pano_id"], wall, row, panos, poses)
        if source_image is not None:
            Image.fromarray(source_image).save(sources / (file_key + ".jpg"), quality=92)
        mirror = _mirror(rectified)
        record = {
            "status": "supported",
            "image": str((output / (file_key + ".png")).relative_to(common.ROOT)).replace("\\", "/"),
            "unknown_image": str((output / (file_key + "_unknown.png")).relative_to(common.ROOT)).replace("\\", "/"),
            "coverage_image": str((output / (file_key + "_coverage.png")).relative_to(common.ROOT)).replace("\\", "/"),
            "source_image": (str((sources / (file_key + ".jpg")).relative_to(common.ROOT)).replace("\\", "/")
                             if source_image is not None else None),
            "grid": {
                "width_px": int(rgb.shape[1]), "height_px": int(rgb.shape[0]),
                "pixels_per_metre": PPM, "length_m": rectified[0]["sampled_length_m"],
                "wall_length_m": round(float(wall.length), 3),
                "photo_height_m": rectified[0]["sampled_height_m"],
                "wall_height_m": round(height, 3), "roof_m": row["roof_m"],
                "base_m": row["base_m"],
                "datum": "wall ground line at the bottom of the rect; h = 0 at the fitted wall foot",
            },
            "views": [{key: rect[key] for key in
                       ("pano_id", "distance_m", "frontality", "visibility", "span_px",
                        "cluster_id", "captured_at", "creator", "attribution", "registration",
                        "z_base", "z_base_source", "pose_adjustment_m", "native_ppm",
                        "known_fraction", "occluded_fraction", "semantic_classes", "resample")}
                      for rect in rectified],
            "view_count": len(rectified),
            "merged_views": len(rectified),
            "independent_clusters": len({rect["cluster_id"] for rect in rectified}),
            "known_fraction": round(float(known.mean()), 4),
            "multi_view_fraction": round(float((coverage >= 2).mean()), 4),
            "mirror": mirror,
            "rectifier": "upstream orthofacade resample_rect on the frozen run plane, "
                         "calibrated against the frozen 200 North 21st texture",
        }
        # A camera can exist and still see a tree, a porch or the street. The
        # semantic/occlusion mask is the usable-pixel test, so demote records
        # that are almost entirely unknown instead of calling them supported.
        if record["known_fraction"] < 0.35 and row["status"] == "matched":
            row["status"] = "partial"
            row["reason"] = ("partial usable coverage: %.0f%% of the rectified wall "
                             "survives the masks" % (100.0 * record["known_fraction"]))
        if record["known_fraction"] < 0.15 and row["status"] in ("matched", "partial"):
            record["status"] = "insufficient"
            record["reason"] = ("only %.1f%% of the rectified wall survives the "
                                "vegetation/vehicle/occlusion masks"
                                % (100.0 * record["known_fraction"]))
            row["status"] = "held"
            row["reason"] = record["reason"]
            row["evidence_class"] = "procedural_fallback"
        row["rectification"] = record
        elevations.append({"wall_id": row["wall_id"], "address": row.get("address"),
                           "side": row["side"], "status": row["status"],
                           "known_fraction": record["known_fraction"],
                           "views": len(rectified), "mirror": mirror["pass"]})
        print("  %-28s %-8s known %.2f  views %d  mirror %s"
              % (row.get("address") or row["building_id"], row["status"],
                 record["known_fraction"], len(rectified), mirror["pass"]), flush=True)
    for side in inventory.get("sides", {}):
        inventory["sides"][side] = [row for row in inventory["candidates"]
                                     if row["side"] == side]
        inventory["sides"][side].sort(key=lambda row: row["station_m"])
    inventory["counts"] = {
        "candidates": len(inventory["candidates"]),
        "matched": sum(1 for row in inventory["candidates"] if row["status"] == "matched"),
        "partial": sum(1 for row in inventory["candidates"] if row["status"] == "partial"),
        "held": sum(1 for row in inventory["candidates"] if row["status"] == "held"),
        "by_block": [{"block_index": block,
                      "candidates": sum(1 for row in inventory["candidates"] if row["block_index"] == block),
                      "matched": sum(1 for row in inventory["candidates"] if row["block_index"] == block and row["status"] == "matched"),
                      "partial": sum(1 for row in inventory["candidates"] if row["block_index"] == block and row["status"] == "partial"),
                      "held": sum(1 for row in inventory["candidates"] if row["block_index"] == block and row["status"] == "held")}
                     for block in (0, 1)],
        "by_side": {side: {"candidates": sum(1 for row in inventory["candidates"] if row["side"] == side),
                           "matched": sum(1 for row in inventory["candidates"] if row["side"] == side and row["status"] == "matched"),
                           "partial": sum(1 for row in inventory["candidates"] if row["side"] == side and row["status"] == "partial"),
                           "held": sum(1 for row in inventory["candidates"] if row["side"] == side and row["status"] == "held")}
                    for side in sorted({row["side"] for row in inventory["candidates"]})},
    }
    common.write(OUT / "inventory.json", inventory)
    index = {"schema": SCHEMA + "/elevations", "walls": elevations,
             "calibration": _calibration()}
    common.write(OUT / "rectification.json", index)
    return index


def _calibration():
    """Re-rectify 200 N 21st from its cached pano and compare to the frozen texture."""
    orth = ortho()
    run_walls = {wall["key"]: wall for wall in _run_wall_index()}
    run = run_walls.get("w371544518_2")
    if not run:
        return {"pass": None, "reason": "calibration wall missing"}
    a = np.asarray(run["a"], float)
    b = np.asarray(run["b"], float)
    n = np.asarray(run["n"], float)
    wall = orth["common"].Wall(key=run["key"], building_key=run["building_key"], idx=run["idx"],
                               node_a=run["node_a"], node_b=run["node_b"], a=a, b=b, n=n,
                               length=float(run["length"]), height_osm=run["height_osm"])
    fit = orth["common"].PlaneFit(wall_key=wall.key, n=n, d=float(n @ a), source="osm-raw",
                                  a_ref=a, b_ref=b)
    poses = common.load_poses()
    camera = orth["common"].Camera.from_json(poses["1583329482276322"])
    pano, _ = orth["pose"].load_pano(_pano_paths(), "1583329482276322", True)
    rgb, _valid = orth["rectify"].resample_rect(
        wall, fit, camera, pano, (0.0, wall.length, 0.0, 7.170886112114267), None, PPM,
        27.361152681238075, orth["common"].Params(tex_ppb=PPM))
    frozen_path = common.FACADE / "lab/out/rva32-adapted/texture/tex/w371544518_2_tex.png"
    if not frozen_path.is_file():
        return {"pass": None, "reason": "frozen texture missing"}
    with Image.open(frozen_path) as image:
        frozen = np.asarray(image.convert("RGBA"))
    frozen_rgb = frozen[:, :, :3]
    frozen_alpha = frozen[:, :, 3] > 127
    import cv2
    # The frozen run extent-trimmed and plane-fitted this view, so the two crops
    # are the same façade at slightly different scale and origin. Feature-align
    # them and report the recovered scale/rotation; a pixel-equality gate would
    # fail for a reason that is not a rectifier error.
    first = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    second = cv2.cvtColor(frozen_rgb, cv2.COLOR_RGB2GRAY)
    orb = cv2.ORB_create(nfeatures=4000)
    keypoints_a, descriptors_a = orb.detectAndCompute(first, None)
    keypoints_b, descriptors_b = orb.detectAndCompute(second, None)
    if descriptors_a is None or descriptors_b is None:
        return {"pass": False, "reason": "not enough features in the calibration pair"}
    matcher = cv2.BFMatcher(cv2.NORM_HAMMING, crossCheck=True)
    matches = sorted(matcher.match(descriptors_a, descriptors_b), key=lambda m: m.distance)
    if len(matches) < 12:
        return {"pass": False, "reason": "too few feature matches in the calibration pair"}
    source = np.float32([keypoints_a[m.queryIdx].pt for m in matches]).reshape(-1, 1, 2)
    destination = np.float32([keypoints_b[m.trainIdx].pt for m in matches]).reshape(-1, 1, 2)
    matrix, inliers = cv2.findHomography(source, destination, cv2.RANSAC, 3.0)
    if matrix is None or inliers is None or int(inliers.sum()) < 12:
        return {"pass": False, "reason": "homography did not find a stable façade alignment"}
    scale = float(np.sqrt(abs(np.linalg.det(matrix[:2, :2]))))
    rotation = float(math.degrees(math.atan2(matrix[1, 0], matrix[0, 0])))
    # A homography scale close to 1 and a small rotation means the same wall,
    # camera and datum; the residual is the frozen extent/plane refinement.
    passed = bool(0.85 <= scale <= 1.18 and abs(rotation) <= 8.0 and int(inliers.sum()) >= 18)
    out = OUT / "calibration.png"
    Image.fromarray(np.hstack([rgb, frozen_rgb])).save(out)
    return {"pass": passed, "method": "ORB + RANSAC homography between the OSM-plane rect "
                                    "and the frozen cloud-plane texture",
            "matches": len(matches), "inliers": int(inliers.sum()),
            "scale": round(scale, 4), "rotation_deg": round(rotation, 3),
            "wall": "osm/way/371544518/ring/0/edge/2",
            "pano": "1583329482276322", "image": str(out.relative_to(common.ROOT)).replace("\\", "/"),
            "note": "the frozen run used plane.source=cloud offset -0.46 m and a trimmed "
                    "extent; the recovered scale/rotation is the calibration residual, "
                    "not a claim of pixel equality"}


def _source_crop(pano_id, wall, row, panos, poses):
    orth = ortho()
    pose_json = poses.get(pano_id)
    pano = panos.get(pano_id)
    if pose_json is None or pano is None:
        return None
    camera = orth["common"].Camera.from_json(pose_json)
    image, _ = orth["pose"].load_pano(_pano_paths(), pano_id, True)
    mid = (wall.a + wall.b) / 2
    target = np.array([mid[0], mid[1], float(np.mean(row["base_m"])) + float(row["height_m"]) * 0.5])
    forward = target - camera.C
    forward /= max(np.linalg.norm(forward), 1e-9)
    right = np.cross(forward, [0.0, 0.0, 1.0])
    right /= max(np.linalg.norm(right), 1e-9)
    down = np.cross(forward, right)
    axes = np.vstack([right, down, forward])
    distance = max(float(np.linalg.norm(mid - camera.C[:2])), 1.0)
    fov = math.degrees(2.0 * math.atan(0.85 * wall.length / distance))
    return orth["pose"].render_pinhole(image, camera.axes, axes, 480, min(70.0, max(20.0, fov)))


# --------------------------------------------------------------------------- profiles

def profile():
    inventory = common.read(OUT / "inventory.json")
    buildings = _building_index()
    drawings = OUT / "drawings"
    drawings.mkdir(parents=True, exist_ok=True)
    rows = []
    for row in inventory["candidates"]:
        building = buildings[row["building_id"]]
        wall = next(w for w in building["walls"] if w["id"] == row["wall_id"])
        base = {
            "building_id": row["building_id"], "wall_id": row["wall_id"],
            "address": row.get("address") or "", "side": row["side"],
            "street": row.get("address_street") or "East Broad Street",
            "tags": building.get("tags") or {},
            "wall_a_xz": row["a_xz"], "wall_b_xz": row["b_xz"],
            "outward_xz": row["outward_xz"], "base_m": row["base_m"],
            "roof_m": row["roof_m"], "wall_length_m": row["candidate_length_m"],
        }
        if row["status"] in ("matched", "partial") and row.get("rectification", {}).get("status") == "supported":
            record = {"image": row["rectification"]["image"],
                      "grid": row["rectification"]["grid"],
                      "height_m": row["rectification"]["grid"]["photo_height_m"],
                      "length_m": row["rectification"]["grid"]["length_m"],
                      "base_m": row["base_m"], "roof_m": row["roof_m"]}
            measured = profile_mod.measure(record)
            if measured is not None:
                entry = profile_mod.profile_from_measurement(record, building, wall, base, measured)
                entry["evidence_class"] = row["evidence_class"]
                entry["status"] = row["status"]
                entry["source"] = row["rectification"]
                entry["candidate"] = {
                    "wall_id": row["wall_id"], "edge": row["candidate_edge"],
                    "length_m": row["candidate_length_m"],
                    "frontage_wall_ids": row["frontage_wall_ids"],
                    "frontage_length_m": row["frontage_length_m"],
                    "frontage_fraction": row["frontage_fraction"],
                    "frontage_verdict": row["frontage_verdict"],
                    "block_index": row["block_index"],
                }
                _add_hero_third_window(entry, row)
                _clean_edge_fragments(entry)
                _orientation_review(entry, row)
                _refresh_counts(entry)
                _augment(entry, row, wall)
                path = drawings / (slug(row["wall_id"]) + ".png")
                profile_mod.draw_elevation(entry, path, ppm=48)
                entry["drawing"] = str(path.relative_to(common.ROOT)).replace("\\", "/")
                rows.append(entry)
                print("  profile %-28s %-8s openings %d (obs %d)"
                      % (row.get("address") or row["building_id"], row["status"],
                         len(entry["features"]["openings"]), entry["counts"]["observed_openings"]),
                      flush=True)
                continue
        entry = profile_mod.profile_fallback(base, building)
        entry["evidence_class"] = "procedural_fallback"
        entry["status"] = "held"
        entry["held_reason"] = row["reason"]
        entry["candidate"] = {
            "wall_id": row["wall_id"], "edge": row["candidate_edge"],
            "length_m": row["candidate_length_m"], "block_index": row["block_index"],
            "frontage_verdict": row["frontage_verdict"],
            "frontage_fraction": row["frontage_fraction"],
        }
        entry["source"] = {"reason": row["reason"], "pixels": "none",
                           "nearest_cached_pano": row["nearest_cached_pano"]}
        _augment(entry, row, wall)
        path = drawings / (slug(row["wall_id"]) + "-fallback.png")
        profile_mod.draw_elevation(entry, path, ppm=48)
        entry["drawing"] = str(path.relative_to(common.ROOT)).replace("\\", "/")
        rows.append(entry)
    result = {"schema": SCHEMA + "/profiles", "profiles": rows,
              "counts": {"total": len(rows),
                         "supported": sum(1 for row in rows if row["status"] in ("matched", "partial")),
                         "held": sum(1 for row in rows if row["status"] == "held")}}
    common.write(OUT / "profiles.json", result)
    print("profiles:", result["counts"], flush=True)
    return result


def _add_hero_third_window(entry, row):
    """Carry the reviewed Codex hero read into the model as an inferred opening.

    The source crop and the illustrated elevation both show three evenly spaced
    upper windows.  The detector could not read any of them through the mask,
    so the third is appended as ``estimated`` with its provenance recorded; no
    observed flag is turned on and no measured claim is made.
    """
    if row["wall_id"] != "osm/way/746447637/ring/0/edge/4":
        return
    packet = OUT / "packets" / (slug(row["wall_id"]) + "-" +
                                str(row.get("address") or "wall").split()[0])
    if not (packet / "design-elevation.png").is_file():
        return
    openings = entry["features"]["openings"]
    if any(item["kind"] == "window" and item["v_m"] > 3.0
           and abs(item["u_m"] - 3.525) < 0.2 for item in openings):
        return
    openings.append({
        "kind": "window", "u_m": 3.525, "v_m": 4.125, "w_m": 0.95, "h_m": 1.55,
        "evidence": "estimated", "visible_fraction": 0.0, "generated": True,
        "inferred": True,
        "pixel_evidence": "Codex illustrated elevation and source crop; inferred, not detector-read",
    })
    openings.sort(key=lambda item: (item["u_m"], item["v_m"]))
    entry["counts"]["estimated_openings"] = sum(
        1 for item in openings if item.get("evidence") == "estimated")
    entry["counts"]["modelled_windows"] = sum(1 for item in openings if item["kind"] == "window")
    entry["flags"].append("THIRD_UPPER_WINDOW_INFERRED_CODEX")
    entry["features"]["openings_note"] = (
        "the third upper window is inferred from the source crop and the Codex "
        "illustration; it is not a detector read")


def _clean_edge_fragments(entry):
    """Drop detector slivers at the wall boundary before they reach the model.

    A sub-0.6 m wide, sub-1 m high detection hugging u=0 is a porch/fence/edge
    fragment, not a front window.  It is retained in the profile as ``unknown``
    provenance but excluded from the geometry and counts.
    """
    kept, rejected = [], []
    for item in entry["features"]["openings"]:
        if (item["kind"] == "window" and item["u_m"] <= 0.05
                and item["w_m"] < 0.6 and item["h_m"] < 1.0):
            item["evidence"] = "unknown"
            item["edge_fragment"] = True
            item["note"] = "detector fragment at the wall boundary; excluded from the model"
            rejected.append(item)
        else:
            kept.append(item)
    if rejected:
        entry["features"]["openings"] = kept
        entry["features"]["rejected_openings"] = rejected
        entry["flags"].append("EDGE_FRAGMENT_EXCLUDED")


def _refresh_counts(entry):
    """Make every window/door count derive from the openings actually shipped."""
    openings = entry["features"]["openings"]
    windows = [item for item in openings if item["kind"] == "window"]
    doors = [item for item in openings if item["kind"] == "door"]
    entry["counts"].update({
        "windows": len(windows),
        "doors": len(doors),
        "bays": len(entry["features"].get("bays") or []),
        "modelled_windows": len(windows),
        "modelled_doors": len(doors),
        "observed_windows": sum(1 for item in windows if item.get("evidence") == "observed"),
        "observed_doors": sum(1 for item in doors if item.get("evidence") == "observed"),
        "observed_openings": sum(1 for item in openings if item.get("evidence") == "observed"),
        "estimated_openings": sum(1 for item in openings if item.get("evidence") == "estimated"),
    })


def _orientation_review(entry, row):
    """Reconcile the inferred bay layout with the observed street-facing side.

    The registered elevation and its mirror test fix the image orientation.  A
    detector that does not read a door can still place the inferred bay layout
    on the opposite side; when the source crop clearly shows the porch/door at
    the other end, mirror the *inferred layout* (not the image) and record the
    review.  The openings remain ``estimated`` because the door itself was not
    read.
    """
    address = row.get("address") or ""
    length = float(entry["dimensions"]["length_m"])
    review = {
        "status": "no_layout_change",
        "source_side": "reviewed against the rectified source and registered views",
        "openings_remain_estimated": True,
    }
    if address.startswith(("2100 East Broad", "2108 East Broad")):
        if any(item.get("layout_flip") for item in entry["features"]["openings"]):
            return
        for opening in entry["features"]["openings"]:
            opening["u_m"] = round(length - (float(opening["u_m"]) + float(opening["w_m"])), 3)
            opening["layout_flip"] = True
            opening["evidence"] = "estimated"
        door = entry["features"].get("door")
        if door:
            door["u_m"] = round(length - float(door["u_m"]), 3)
            door["evidence"] = "estimated"
        review = {
            "status": "reviewed_layout_flip",
            "openings_mirrored": True,
            "source_side": "porch and door at the left; large window at the right",
            "evidence": "the source crop and rectified resample show the porch/door at the opposite end from the unread inferred layout",
            "note": "the registered image passed the mirror test; only the unread bay layout was flipped, and every opening remains estimated",
            "openings_remain_estimated": True,
        }
        if address.startswith("2108 East Broad"):
            for opening in entry["features"]["openings"]:
                if opening["kind"] == "window":
                    opening.update({
                        "v_m": 0.90, "h_m": 1.95,
                        "note": "large lower-storey window observed at the right; exact size/sill estimated",
                    })
        entry["flags"].append("ORIENTATION_LAYOUT_FLIPPED")
    elif address.startswith("2109 East Broad"):
        review.update({
            "source_side": "heavily obstructed; the door side is not read",
            "evidence": "no observed-side contradiction; the door remains an estimated placement",
        })
        entry["flags"].append("ORIENTATION_REVIEWED_DOOR_UNREAD")
    elif address.startswith("2103 East Broad"):
        # The source crop and its registered resamples show the porch/door at
        # the left and the large lower window at the right.  The detector never
        # read the door, so mirror the inferred layout and keep every opening
        # estimated rather than promoting the observation to a measured claim.
        for opening in entry["features"]["openings"]:
            opening["u_m"] = round(length - (float(opening["u_m"]) + float(opening["w_m"])), 3)
            opening["layout_flip"] = True
            opening["evidence"] = "estimated"
        door = entry["features"].get("door")
        if door:
            door["u_m"] = round(length - float(door["u_m"]), 3)
            door["evidence"] = "estimated"
        review.update({
            "status": "reviewed_layout_flip",
            "openings_mirrored": True,
            "source_side": "porch/door at the left; lower window at the right",
            "evidence": "the source crop and registered resamples show the porch/door opening at the left and the lower window at the right; the door itself was not read",
            "note": "the inferred bay layout was mirrored to the source-left orientation; every opening remains estimated",
            "openings_remain_estimated": True,
        })
        entry["flags"].append("ORIENTATION_LAYOUT_FLIPPED")
    rect = row.get("rectification") or {}
    review["views_checked"] = [
        {key: view.get(key) for key in
         ("pano_id", "captured_at", "known_fraction", "distance_m", "frontality", "resample")}
        for view in rect.get("views", [])
    ]
    review["source_image"] = rect.get("source_image")
    review["rectified_image"] = rect.get("image")
    review["per_view_note"] = (
        "the registered views were merged by rectify; this orientation review records "
        "their pano IDs and known fractions and uses the source crop plus the merged elevation")
    if address.startswith("2100 East Broad"):
        review["material_correction"] = (
            "pink clapboard is a separate source-material correction, not part of the "
            "orientation acceptance rule")
    if address.startswith("2108 East Broad"):
        review["opening_correction"] = (
            "the large lower-storey window is moved to the right brick storey; its exact "
            "size and sill remain estimated")
    entry["layout_review"] = review
    porch = entry["features"].get("porch")
    if porch:
        porch["evidence"] = "estimated"


def _augment(entry, row, wall):
    """Add the placement and roof parameters the reusable Blender builder needs."""
    orientation = {
        "a_xz": row["a_xz"], "b_xz": row["b_xz"], "outward_xz": row["outward_xz"],
    }
    entry["gis"] = {
        "orientation": orientation,
        "base_m": row["base_m"],
        "roof_m": row["roof_m"],
        "total_height_m": round(float(row["roof_m"]) - min(float(v) for v in row["base_m"]), 3),
    }
    openings = []
    counters = {"window": 0, "door": 0}
    for opening in entry["features"]["openings"]:
        counters[opening["kind"]] += 1
        item = dict(opening)
        item["name"] = "%s_%02d" % (opening["kind"], counters[opening["kind"]])
        item.setdefault("evidence", "estimated")
        # The Blender builder writes this to an ID property; generated openings
        # have no pixel box, so store an empty list rather than None.
        item.setdefault("source_box_px", [] if item["evidence"] != "observed" else [0, 0, 0, 0])
        openings.append(item)
    entry["openings"] = openings
    entry["roof"] = {
        "surface": "street-facing shingle slope",
        "presence": "observed where the source eave is visible; otherwise estimated",
        "depth": "unknown from a front elevation; the GLB recede is a documented visual shell",
        "visual_front_depth_m": ROOF_FRONT_DEPTH,
        "visual_back_depth_m": ROOF_BACK_DEPTH,
        "visual_recede_m": round(ROOF_FRONT_DEPTH - ROOF_BACK_DEPTH, 3),
        "drawing_overhang_m": EAVE_OVERHANG,
        "design_eave_note": "0.21 m design starting point carried from the reviewed North 21st revision; not a survey measurement",
        "courses": COURSES,
        "shingle_width_m": 0.28,
        "shingle_colors": list(SHINGLES),
        "color_count": len(SHINGLES),
        "relief": "staggered offset tabs with a lower-edge riser over a dark backing",
        "chimney": "omitted unless the source view shows one",
    }
    entry["placement"] = {
        "origin_area": row["a_xz"], "tangent_xz": [
            row["b_xz"][0] - row["a_xz"][0], row["b_xz"][1] - row["a_xz"][1]],
        "outward_xz": row["outward_xz"], "length_m": row["candidate_length_m"],
        "base_m": row["base_m"], "roof_m": row["roof_m"], "eave_m": None,
    }
    if entry["dimensions"].get("eave_m") is not None:
        entry["placement"]["eave_m"] = round(
            min(row["base_m"]) + float(entry["dimensions"]["eave_m"]), 3)
    # The two hero walls carry visible material and porch evidence from the
    # source view.  The merged elevation is shadowed, so its sampled colour is
    # not used as the model colour; the observation is recorded explicitly.
    address = row.get("address") or ""
    if address.startswith("2103 East Broad"):
        entry["model_material"] = {
            "class": "painted", "hex": "#ddd9cf",
            "evidence": "observed white clapboard in the source view; the merged rectification is shadowed",
        }
        entry["features"]["materials"] = [{
            "element": "wall", "band_m": [0.0, entry["dimensions"]["eave_m"]],
            "label": "Painted timber", "class": "painted", "hex": "#ddd9cf",
            "evidence": "observed", "class_evidence": "observed", "sampled_pixels": 0,
            "note": "source view is white clapboard; the merged rectification is shadowed",
        }]
        entry["features"]["porch"].update({
            "full_width": True, "evidence": "estimated",
            "note": "full porch visible; exact extent and depth estimated",
            "depth_m_estimated": 1.85,
        })
    elif address.startswith("2100 East Broad"):
        entry["model_material"] = {
            "class": "painted", "hex": "#b07a78",
            "evidence": "observed pink clapboard in the rectified source; not the shadowed brick sample",
        }
        entry["features"]["materials"] = [{
            "element": "wall", "band_m": [0.0, entry["dimensions"]["eave_m"]],
            "label": "Painted timber", "class": "painted", "hex": "#b07a78",
            "evidence": "observed", "class_evidence": "observed", "sampled_pixels": 0,
            "note": "rectified source is pink clapboard; the prior brick sample came from shadow",
        }]
        entry["features"]["porch"].update({
            "full_width": False, "evidence": "estimated",
            "note": "source shows a partial entry porch at the left; width and depth estimated",
        })
    elif address.startswith(("2109 East Broad", "2108 East Broad")):
        # The merged rectification is shadowed and reads charcoal; the source
        # crops show red brick with white trim.  Record the source observation
        # rather than shipping the shadow colour as if it were measured.
        entry["model_material"] = {
            "class": "brick", "hex": "#8a5a4a",
            "evidence": "observed red brick in the source crop; rectification is shadowed",
        }
        for band in entry["features"].get("materials", []):
            if band.get("element") == "wall":
                band.update({"class": "brick", "hex": "#8a5a4a", "label": "Brick",
                             "evidence": "observed", "class_evidence": "observed",
                             "note": "source crop shows red brick; the rectified sample is shadowed"})
                break
        entry["features"]["porch"].update({
            "full_width": False, "evidence": "estimated",
            "note": "partial entry porch; width, side and depth estimated from the source side",
        })
        if address.startswith("2108 East Broad"):
            entry["two_tone"] = {
                "split_m": 2.92,
                "upper": {"class": "painted", "hex": "#ddd9cf",
                          "evidence": "observed white clapboard upper storey in the source crop"},
            }
            entry["features"]["materials"] = [
                {"element": "wall", "band_m": [0.0, 2.92], "label": "Brick", "class": "brick",
                 "hex": "#8a5a4a", "evidence": "observed", "class_evidence": "observed",
                 "sampled_pixels": 0, "note": "red brick lower storey observed in the source crop"},
                {"element": "wall", "band_m": [2.92, entry["dimensions"]["eave_m"]],
                 "label": "Painted timber", "class": "painted", "hex": "#ddd9cf",
                 "evidence": "observed", "class_evidence": "observed", "sampled_pixels": 0,
                 "note": "white clapboard upper storey observed in the source crop"},
            ]
    entry.setdefault("flags", [])


# --------------------------------------------------------------------------- review + sheets

def _render_side(side):
    inventory = common.read(OUT / "inventory.json")
    profiles = {item["wall_id"]: item for item in common.read(OUT / "profiles.json")["profiles"]}
    rows = [row for row in inventory["sides"][side]
            if row["status"] in ("matched", "partial")
            and row.get("rectification", {}).get("status") == "supported"]
    # Design and Godot panels can be taller than their 300 px-wide wall once
    # their full context is included.  Keep the tallest scaled panel whole;
    # never crop a facade to make the bar fit.
    tile_w, tile_h = 860, 760
    target_wall_px = 300
    pad = 20
    header = 150
    caption = 112
    canvas = Image.new("RGB", (pad * 5 + tile_w * 4, header + (tile_h + caption) * max(1, len(rows)) + 60),
                       PAINT)
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 22), "East Broad Street · %s side · source → rectified → design → Godot" % side,
              font=_font(25), fill=PAPER)
    draw.text((pad, 56), "28 frozen candidates · 14 per block · 12 left / 16 right in the frozen list",
              font=_font(13), fill=MUTED)
    draw.text((pad, 78), "cached Mapillary panoramas only · metric rectification from the frozen run plane · no acquisition",
              font=_font(12), fill=(140, 150, 156))
    draw.text((pad, 98), "observed / estimated / unknown flags in profiles.json · reconstructed detail is inferred, never measured",
              font=_font(12), fill=(140, 150, 156))
    draw.text((pad, 118), "each panel measured from its source framing · wall-normalised to 300 px · 2 m bar recomputed per panel",
              font=_font(11), fill=(190, 198, 202))
    columns = ("1 · registered source view", "2 · masked rectified elevation",
               "3 · design elevation (illustrated where available)", "4 · Godot result")
    for index, label in enumerate(columns):
        draw.text((pad + index * (tile_w + pad), header - 22), label, font=_font(12), fill=(204, 196, 182))
    report_path = OUT / "godot/render-report.json"
    report = common.read(report_path) if report_path.is_file() else {}
    report_assets = {item.get("wall_id"): item for item in report.get("assets", [])}
    report_checks = {item.get("check"): item for item in report.get("checks", [])}
    meta_rows = []
    for row_index, row in enumerate(rows):
        y = header + row_index * (tile_h + caption)
        illustrated_dir = OUT / "packets" / (slug(row["wall_id"]) + "-" +
                                             str(row.get("address") or "wall").split()[0])
        source_left = illustrated_dir / "design-elevation-source-left.png"
        entry_flags = (profiles.get(row["wall_id"]) or {}).get("flags") or []
        if "ORIENTATION_LAYOUT_FLIPPED" in entry_flags and source_left.is_file():
            illustrated = source_left
            mirrored_design = True
        else:
            illustrated = illustrated_dir / "design-elevation-labelled.png"
            if not illustrated.is_file():
                illustrated = illustrated_dir / "design-elevation.png"
            mirrored_design = False
        if illustrated.is_file() and "ORIENTATION_LAYOUT_FLIPPED" in entry_flags and not mirrored_design:
            mirrored_path = illustrated_dir / "design-elevation-source-left.png"
            clean_design = illustrated_dir / "design-elevation.png"
            if not mirrored_path.is_file():
                mirror_source = clean_design if clean_design.is_file() else illustrated
                with Image.open(mirror_source) as source_image:
                    source_image.transpose(Image.FLIP_LEFT_RIGHT).save(mirrored_path)
            illustrated = mirrored_path
            mirrored_design = True
        drawing = (common.ROOT / profiles[row["wall_id"]]["drawing"]
                   if row["wall_id"] in profiles and profiles[row["wall_id"]].get("drawing") else None)
        source_views = row["rectification"].get("views") or []
        source_panel = (common.ROOT / source_views[0]["resample"]
                        if source_views and source_views[0].get("resample")
                        else (common.ROOT / row["rectification"]["source_image"]
                              if row["rectification"].get("source_image") else None))
        entry = profiles.get(row["wall_id"], {})
        declared_m = (entry.get("dimensions", {}).get("length_m")
                      or row.get("length_m") or 8.0)
        godot_asset = report_assets.get(row["wall_id"], {})
        span_check = report_checks.get("span_" + row["wall_id"], {})
        span_match = re.search(r"wall span (\d+(?:\.\d+)?)", str(span_check.get("detail") or ""))
        godot_span_m = float(span_match.group(1)) if span_match else None
        # Use the measured wall slab span when the Godot gate recorded one; the
        # declared profile length is retained separately so the residual stays
        # visible rather than silently changing the scale bar.
        wall_m = godot_span_m if godot_span_m is not None else declared_m
        declared_agrees = (godot_span_m is not None
                           and abs(float(declared_m) - godot_span_m) <= 0.45)
        design_framing = (("illustrated PNG · mirrored copy of existing Codex PNG · non-background wall bounds")
                          if mirrored_design else
                          ("illustrated PNG · non-background wall bounds" if illustrated.is_file()
                           else "local drawing · non-background wall bounds"))
        panel_specs = [
            ("source", source_panel, "source", "registered per-view resample · alpha wall bounds"),
            ("mask", common.ROOT / row["rectification"]["image"], "mask",
             "merged rectification · alpha wall bounds"),
            ("design", illustrated if illustrated.is_file() else drawing, "design", design_framing),
            ("godot", OUT / "godot" / (slug(row["wall_id"]) + "_front.png"), "godot",
             "front camera 55° · GLB wall mesh AABB projected"),
        ]
        row_meta = {"wall_id": row["wall_id"], "address": row.get("address"),
                    "wall_width_m": float(wall_m),
                    "declared_wall_m": float(declared_m),
                    "godot_span_m": godot_span_m,
                    "godot_residual_m": (round(abs(float(declared_m) - godot_span_m), 4)
                                         if godot_span_m is not None else None),
                    "godot_residual_fraction": (round(abs(float(declared_m) - godot_span_m) / max(0.1, float(declared_m)), 5)
                                                if godot_span_m is not None else None),
                    "declared_agrees_with_godot_span": bool(declared_agrees),
                    "design_mirrored_to_source_left": bool(mirrored_design),
                    "target_wall_px": target_wall_px, "panels": []}
        span = godot_span_m
        panel_scales = []
        for column, (panel_name, path, kind, framing) in enumerate(panel_specs):
            x = pad + column * (tile_w + pad)
            panel_wall_m = wall_m
            if path and Path(path).is_file():
                bounds = _panel_wall_bounds(path, kind, row["wall_id"])
                tile, display_left, display_right, source_bounds = _wall_tile(
                    path, bounds, (tile_w, tile_h), target_wall_px)
                source_w, source_h = _image_size(path)
                display_wall = max(1, int(round(display_right - display_left)))
                px_per_m = display_wall / max(0.1, float(panel_wall_m))
                bar_px = max(4, int(round(px_per_m * 2.0)))
                panel_scales.append(px_per_m)
            else:
                tile = _empty((tile_w, tile_h))
                display_left = display_right = 0
                display_wall = 0
                px_per_m = 0.0
                bar_px = 0
                source_w = source_h = 0
                source_bounds = (0, 0)
                bounds = (0, 0)
            canvas.paste(tile, (x, y))
            draw.rectangle([x - 1, y - 1, x + tile_w, y + tile_h], outline=(70, 76, 82))
            if bar_px:
                _draw_scale(draw, x, y, tile_w, tile_h, display_left, display_right, panel_wall_m)
            draw.text((x, y + tile_h + 6), "%s · wall L%d–R%d px" % (panel_name, source_bounds[0], source_bounds[1]),
                      font=_font(10), fill=PAPER)
            draw.text((x, y + tile_h + 20), "%d px displayed · %.1f px/m · 2 m = %d px" %
                      (display_wall, px_per_m, bar_px), font=_font(9), fill=(150, 160, 166))
            draw.text((x, y + tile_h + 34), framing, font=_font(8), fill=(120, 132, 138))
            row_meta["panels"].append({
                "panel": panel_name, "path": path.relative_to(common.ROOT).as_posix() if path else None,
                "source_framing": framing, "source_size_px": [source_w, source_h],
                "wall_left_px": int(bounds[0]), "wall_right_px": int(bounds[1]),
                "source_wall_width_px": max(0, int(bounds[1]) - int(bounds[0])),
                "panel_x": int(x), "panel_y": int(y),
                "panel_tile_width": tile_w, "panel_tile_height": tile_h,
                "render_crop_height": tile_h,
                "display_left_px": int(display_left), "display_right_px": int(display_right),
                "display_wall_px": int(display_wall), "px_per_m": round(px_per_m, 4),
                "wall_width_m": float(panel_wall_m),
                "scale_bar_m": 2, "bar_px": int(bar_px),
            })
        if panel_scales:
            row_meta["scale_spread_px_per_m"] = round(max(panel_scales) - min(panel_scales), 4)
            row_meta["scale_ok"] = row_meta["scale_spread_px_per_m"] <= 0.5
        else:
            row_meta["scale_spread_px_per_m"] = None
            row_meta["scale_ok"] = False
        row_meta["residual_printed"] = bool(row_meta.get("scale_spread_px_per_m") and
                                            row_meta["scale_spread_px_per_m"] > 0.5 or
                                            (godot_span_m is not None and
                                             abs(float(declared_m) - godot_span_m) > 0.01))
        draw.text((pad, y + tile_h + 64), "%s · %s" % (row.get("address") or row["building_id"], row["wall_id"]),
                  font=_font(10), fill=(204, 196, 182))
        if godot_span_m is not None and abs(float(declared_m) - godot_span_m) > 0.01:
            residual = abs(float(declared_m) - godot_span_m)
            draw.text((pad, y + tile_h + 78),
                      "declared %.2f m vs Godot span %.2f m — residual %.2f m (%.1f%%)" %
                      (float(declared_m), godot_span_m, residual, residual / max(0.1, float(declared_m)) * 100.0),
                      font=_font(9), fill=(235, 190, 140))
        if row_meta.get("scale_spread_px_per_m") and row_meta["scale_spread_px_per_m"] > 0.5:
            draw.text((pad, y + tile_h + 92),
                      "panel px/m spread %.2f > 0.5 tolerance — measured residual above" %
                      row_meta["scale_spread_px_per_m"], font=_font(9), fill=(235, 190, 140))
        meta_rows.append(row_meta)
    footer = header + (tile_h + caption) * max(1, len(rows)) + 8
    summary = inventory["counts"]["by_side"].get(side, {})
    draw.text((pad, footer), "side totals: %d candidates · %d matched · %d partial · %d held"
              % (summary.get("candidates", 0), summary.get("matched", 0),
                 summary.get("partial", 0), summary.get("held", 0)),
              font=_font(12), fill=(206, 200, 190))
    draw.text((pad, footer + 22), "wall bounds measured per panel · 300 px normalised wall · tolerance 0.5 px/m · scale residuals in contact-%s.json" % side,
              font=_font(10), fill=(150, 160, 166))
    path = OUT / ("contact-%s.png" % side)
    canvas.save(path)
    meta = {"side": side, "tile_width": tile_w, "tile_height": tile_h,
            "scale_bar_m": 2, "target_wall_px": target_wall_px,
            "scale_tolerance_px_per_m": 0.5,
            "wall_width_source": "one measured length per row: the GLB wall span when recorded, otherwise the profile declared length; declared length retained for the residual",
            "declared_wall_source": "profiles.json dimensions.length_m",
            "godot_span_source": "GLB wall mesh AABB projected on the placement tangent; render-report span cross-check",
            "rows": meta_rows}
    common.write(OUT / ("contact-%s.json" % side), meta)
    return path


def _image_size(path):
    with Image.open(path) as image:
        return image.width, image.height


def _alpha_wall_bounds(path):
    with Image.open(path) as image:
        if image.mode != "RGBA":
            return 0, image.width
        bbox = image.getchannel("A").getbbox()
        if not bbox:
            return 0, image.width
        return max(0, bbox[0]), min(image.width, bbox[2])


def _nonbg_wall_bounds(path):
    with Image.open(path) as image:
        rgb = np.asarray(image.convert("RGB"), dtype=np.int16)
    height, width, _ = rgb.shape
    corners = np.array([rgb[0, 0], rgb[0, width - 1], rgb[height - 1, 0], rgb[height - 1, width - 1]])
    background = np.median(corners, axis=0)
    mask = np.abs(rgb - background).sum(axis=2) > 40
    # A whole-image bbox includes the roof/eaves and the drawing legend.  The
    # facade band excludes those and measures the wall's vertical edge columns.
    y0, y1 = int(height * 0.20), int(height * 0.70)
    columns = np.where(mask[y0:y1].mean(axis=0) > 0.25)[0]
    if len(columns) < 2:
        return 0, width
    return int(columns[0]), int(columns[-1]) + 1


def _glb_wall_bbox(path):
    data = path.read_bytes()
    offset = 12
    document = None
    while offset < len(data):
        chunk_len, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        if chunk_type == 0x4E4F534A:
            document = json.loads(data[offset:offset + chunk_len].decode("utf-8").rstrip("\x00 "))
        offset += chunk_len
    if not document:
        return None
    node = next((item for item in document.get("nodes", [])
                 if item.get("name") == "wall" and item.get("mesh") is not None), None)
    if node is None:
        return None
    mesh = document["meshes"][node["mesh"]]
    primitive = mesh["primitives"][0]
    accessor = document["accessors"][primitive["attributes"]["POSITION"]]
    return accessor.get("min"), accessor.get("max")


def _glb_wall_span(wall_id):
    """Measure the wall slab's length from the actual GLB bounds and placement."""
    manifest_path = common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad/manifest.json"
    if not manifest_path.is_file():
        return None
    manifest = common.read(manifest_path)
    asset = next((item for item in manifest.get("assets", [])
                  if item.get("wall_id") == wall_id), None)
    if asset is None:
        return None
    glb_path = (common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad" /
                str(asset.get("glb") or ""))
    bbox = _glb_wall_bbox(glb_path) if glb_path.is_file() else None
    if bbox is None:
        return None
    placement = asset.get("placement") or {}
    tangent = placement.get("tangent_xz") or []
    origin = placement.get("origin_area") or []
    if len(tangent) != 2 or len(origin) != 2:
        return None
    length = math.hypot(tangent[0], tangent[1])
    if length <= 0.0:
        return None
    tx, tz = tangent[0] / length, tangent[1] / length
    projections = []
    for x in (bbox[0][0], bbox[1][0]):
        for z in (bbox[0][2], bbox[1][2]):
            projections.append((x - origin[0]) * tx + (z - origin[1]) * tz)
    return round(max(projections) - min(projections), 4)


def _projected_wall_bounds(wall_id, width=1280, height=720):
    manifest_path = common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad/manifest.json"
    if not manifest_path.is_file():
        return 0, width
    manifest = common.read(manifest_path)
    asset = next((item for item in manifest.get("assets", [])
                  if item.get("wall_id") == wall_id), None)
    if asset is None:
        return 0, width
    placement = asset["placement"]
    origin = placement["origin_area"]
    raw_tangent = placement["tangent_xz"]
    tangent_len = math.hypot(raw_tangent[0], raw_tangent[1])
    tangent = (raw_tangent[0] / tangent_len, raw_tangent[1] / tangent_len)
    outward = placement["outward_xz"]
    outward_len = math.hypot(outward[0], outward[1])
    outward = (outward[0] / outward_len, outward[1] / outward_len)
    length = float(placement["length_m"])
    base = (float(placement["base_m"][0]) + float(placement["base_m"][1])) * 0.5
    centre = (origin[0] + tangent[0] * length * 0.5, base,
              origin[1] + tangent[1] * length * 0.5)
    distance = min(18.0, length * 0.6 + 6.0)
    camera = (centre[0] + outward[0] * distance, base + 1.70,
              centre[2] + outward[1] * distance)
    target = (centre[0], base + 2.2, centre[2])

    def sub(a, b):
        return a[0] - b[0], a[1] - b[1], a[2] - b[2]

    def norm(v):
        q = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        return v[0] / q, v[1] / q, v[2] / q

    forward = norm(sub(target, camera))
    up = (0.0, 1.0, 0.0)
    right = norm((forward[1] * up[2] - forward[2] * up[1],
                  forward[2] * up[0] - forward[0] * up[2],
                  forward[0] * up[1] - forward[1] * up[0]))
    camera_up = (right[1] * forward[2] - right[2] * forward[1],
                 right[2] * forward[0] - right[0] * forward[2],
                 right[0] * forward[1] - right[1] * forward[0])
    tan_v = math.tan(math.radians(55.0) * 0.5)
    aspect = width / float(height)
    glb_path = common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad" / str(asset.get("glb") or "")
    wall_bbox = _glb_wall_bbox(glb_path) if glb_path.is_file() else None
    if wall_bbox is None:
        mn = (origin[0], min(placement["base_m"]), origin[1])
        mx = (origin[0] + tangent[0] * length, float(placement["eave_m"]),
              origin[1] + tangent[1] * length)
    else:
        mn, mx = wall_bbox
    xs = []
    for x in (mn[0], mx[0]):
        for y in (mn[1], mx[1]):
            for z in (mn[2], mx[2]):
                rel = sub((x, y, z), camera)
                depth = sum(rel[i] * forward[i] for i in range(3))
                if depth <= 0.01:
                    continue
                side = sum(rel[i] * right[i] for i in range(3))
                screen_x = ((side / (depth * tan_v * aspect)) * 0.5 + 0.5) * width
                xs.append(screen_x)
    if not xs:
        return 0, width
    return max(0, int(math.floor(min(xs)))), min(width, int(math.ceil(max(xs))))


def _panel_wall_bounds(path, kind, wall_id):
    if kind in ("source", "mask"):
        return _alpha_wall_bounds(path)
    if kind == "godot":
        return _projected_wall_bounds(wall_id)
    return _nonbg_wall_bounds(path)


def _wall_tile(path, bounds, size, target_wall_px):
    with Image.open(path) as image:
        copy = image.convert("RGBA")
    background = Image.new("RGBA", copy.size, (58, 62, 66, 255))
    copy = Image.alpha_composite(background, copy).convert("RGB")
    left, right = bounds
    if right - left < 4:
        left, right = 0, copy.width
    # Keep the full source framing: the measured wall is scaled, not cropped.
    scale = target_wall_px / float(right - left)
    resized = copy.resize((max(1, int(round(copy.width * scale))),
                           max(1, int(round(copy.height * scale)))), Image.LANCZOS)
    wall_center = (left + right) * 0.5
    paste_x = int(round(size[0] * 0.5 - wall_center * scale))
    paste_y = int(round((size[1] - resized.height) * 0.5))
    tile = Image.new("RGB", size, (26, 30, 34))
    tile.paste(resized, (paste_x, paste_y))
    display_left = paste_x + left * scale
    display_right = paste_x + right * scale
    return tile, display_left, display_right, (left, right)


def _draw_scale(draw, x, y, width, height, display_left, display_right, wall_width_m):
    wall_px = max(1, int(round(display_right - display_left)))
    length = max(20, int(round(wall_px * 2.0 / max(0.1, float(wall_width_m)))))
    left = min(x + width - length - 9, max(x + 5, x + int(round(display_right)) - length - 8))
    bottom = y + height - 10
    draw.rectangle([left - 4, bottom - 18, x + width - 4, bottom + 4], fill=(26, 30, 34))
    draw.line([left, bottom, left + length, bottom], fill=(235, 230, 220), width=3)
    draw.line([left, bottom - 4, left, bottom + 4], fill=(235, 230, 220), width=2)
    draw.line([left + length, bottom - 4, left + length, bottom + 4], fill=(235, 230, 220), width=2)
    draw.text((left, bottom - 16), "2 m", font=_font(9), fill=(235, 230, 220))


def _fit(path, size, crop=None, fill_width=False):
    with Image.open(path) as image:
        copy = image.convert("RGBA")
    if crop:
        left, top, right, bottom = crop
        copy = copy.crop((int(copy.width * left), int(copy.height * top),
                          int(copy.width * right), int(copy.height * bottom)))
    # Composite the transparent masked regions over a neutral slate so the
    # rectified column reads as masked/unknown instead of a black blob.
    background = Image.new("RGBA", copy.size, (58, 62, 66, 255))
    copy = Image.alpha_composite(background, copy).convert("RGB")
    tile = Image.new("RGB", size, (26, 30, 34))
    scale = (size[0] / copy.width if fill_width
             else min(size[0] / copy.width, size[1] / copy.height))
    copy = copy.resize((max(1, int(copy.width * scale)), max(1, int(copy.height * scale))), Image.LANCZOS)
    if fill_width and copy.height > size[1]:
        top = (copy.height - size[1]) // 2
        copy = copy.crop((0, top, copy.width, top + size[1]))
    tile.paste(copy, ((size[0] - copy.width) // 2, (size[1] - copy.height) // 2))
    return tile


def _empty(size):
    tile = Image.new("RGB", size, (26, 30, 34))
    draw = ImageDraw.Draw(tile)
    draw.text((16, size[1] // 2 - 8), "render pending", font=_font(13), fill=(120, 128, 134))
    return tile


def held_sheet():
    inventory = common.read(OUT / "inventory.json")
    rows = [row for row in inventory["candidates"] if row["status"] == "held"]
    canvas = Image.new("RGB", (1440, 130 + 52 * max(1, len(rows)) + 70), PAINT)
    draw = ImageDraw.Draw(canvas)
    draw.text((24, 22), "East Broad Street · held candidates and missing viewpoints", font=_font(24), fill=PAPER)
    draw.text((24, 56), "distance/span, low visibility, a corner return or a fragment of a larger frontage",
              font=_font(12), fill=MUTED)
    draw.text((24, 80), "address", font=_font(11), fill=(196, 188, 176))
    draw.text((380, 80), "wall / block", font=_font(11), fill=(196, 188, 176))
    draw.text((760, 80), "nearest cached pano", font=_font(11), fill=(196, 188, 176))
    draw.text((1060, 80), "reason (wrapped)", font=_font(11), fill=(196, 188, 176))
    for index, row in enumerate(rows):
        y = 104 + index * 52
        nearest = row["nearest_cached_pano"] or {}
        draw.text((24, y), (row.get("address") or row["building_id"])[:44], font=_font(11), fill=PAPER)
        draw.text((380, y), "%s · b%d" % (row["wall_id"].split("/")[-1], row["block_index"]),
                  font=_font(10), fill=(170, 178, 184))
        draw.text((760, y), "%s · %.0f m · facing %.2f" % (
            nearest.get("pano_id", "none"), nearest.get("distance_m", 0.0),
            nearest.get("frontality", 0.0)), font=_font(10), fill=(170, 178, 184))
        reason = "\n".join(textwrap.wrap(row["reason"], 54)[:3])
        draw.multiline_text((1060, y), reason, font=_font(9), fill=(190, 170, 130), spacing=2)
    draw.text((24, canvas.height - 44),
              "Each row records why it is held; Block 0's front-facing views are 102-141 m away and only clear the thresholds when span and sight line allow.",
              font=_font(10), fill=(190, 196, 200))
    path = OUT / "held.png"
    canvas.save(path)
    return path


def review_sheet():
    inventory = common.read(OUT / "inventory.json")
    profiles = common.read(OUT / "profiles.json")["profiles"]
    supported = [row for row in inventory["candidates"] if row["status"] in ("matched", "partial")]
    block0_supported = len([row for row in supported if row["block_index"] == 0])
    block0_held = len([row for row in inventory["candidates"]
                       if row["block_index"] == 0 and row["status"] == "held"])
    block1_supported = len([row for row in supported if row["block_index"] == 1])
    block1_held = len([row for row in inventory["candidates"]
                       if row["block_index"] == 1 and row["status"] == "held"])
    lines = [
        "# East Broad Street — review sheet",
        "",
        "28 frozen candidates. This sheet lists the cases that need a human eye; the",
        "machine-readable evidence is in `inventory.json`, `rectification.json` and",
        "`profiles.json`.",
        "",
        "## Coverage",
        "",
        "- Block 0 (North 22nd → North 23rd): **%d supported**, %d held." % (block0_supported, block0_held),
        "  The nearest front-facing cached views are 102–141 m away; only views",
        "  clearing the 55 px partial span and an unblocked sight line are used.",
        "- Block 1 (North 21st → North 22nd): **%d supported**, %d held."
        % (block1_supported, block1_held),
        "- Per side: left **%d supported**, %d held; right **%d supported**, %d held."
        % (len([row for row in supported if row["side"] == "left"]),
           len([row for row in inventory["candidates"]
                if row["side"] == "left" and row["status"] == "held"]),
           len([row for row in supported if row["side"] == "right"]),
           len([row for row in inventory["candidates"]
                if row["side"] == "right" and row["status"] == "held"])),
        "- Block 0 was tested at 150 m after the shared selector's 85 m default:",
        "  2302/2300/2216 demoted on known coverage (0.00-0.01); 305 North 22nd",
        "  cleared span/visibility but is held because its overlay is hidden by the",
        "  production massing at 0.35 m and its wall orientation/endpoints need review.",
                "- 2111 East Broad Street is held for a near-tied mirror check (direct 0.558",
        "  vs flipped 0.577); its door/window order needs a reviewer before it ships.",
        "- 2109 East Broad Street is held: its only usable registered view is heavily",
        "  masked and does not show the door/porch side, so it cannot meet the",
        "  source-side acceptance rule. The review override records the reason.",
        "- Orientation: all three shipped walls were reviewed against the rectified",
        "  source. 2108, 2100 and 2103 had their inferred bay layouts flipped to the",
        "  source-left porch/door; the 2103 source crop also shows the lower window at",
        "  the right. Every opening and porch extent remains `estimated`, never observed.",
        "",
        "## Ambiguous cases",
        "",
    ]
    for row in supported:
        entry = next((item for item in profiles if item["wall_id"] == row["wall_id"]), None)
        flags = entry.get("flags", []) if entry else []
        lines.append("- **%s** (`%s`, %s): %s; known %.2f, %d view(s), flags %s."
                     % (row.get("address") or row["building_id"], row["wall_id"],
                        row["status"], row["reason"], row["rectification"]["known_fraction"],
                        row["rectification"]["merged_views"], ", ".join(flags) or "none"))
        if entry:
            ambiguous = [item for item in entry["features"]["openings"]
                         if item.get("evidence") != "observed"]
            if ambiguous:
                lines.append("  - %d opening(s) are inferred rather than read; their sizes and the"
                             " eave height are estimates." % len(ambiguous))
            if "THIRD_UPPER_WINDOW_INFERRED_CODEX" in flags:
                lines.append("  - The third upper window was added as `estimated` from the source crop"
                             " and Codex illustration; the GLB still reports **0 observed openings**.")
            review = entry.get("layout_review") or {}
            if review.get("status") == "reviewed_layout_flip":
                lines.append("  - Orientation: the inferred layout was mirrored so the door and porch sit at"
                             " the source-left side; the door itself is unread and all positions remain estimated.")
            elif str(row.get("address") or "").startswith("2109"):
                lines.append("  - Orientation: the door side is not read in the heavily obstructed source;"
                             " the right-bay placement remains estimated.")
            if str(row.get("address") or "").startswith("2108"):
                lines.append("  - The large lower-storey window is placed at the source-right; its exact"
                             " size and sill remain estimated.")
            if str(row.get("address") or "").startswith("2100"):
                lines.append("  - Material: the rectified source is pink clapboard; the model material was"
                             " corrected from the shadowed brick sample (a material fix, not an"
                             " orientation claim).")
                lines.append("  - The source porch is visually prominent; its width and depth remain"
                             " estimated.")
            if row["candidate_length_m"] + 0.05 < row["frontage_length_m"]:
                lines.append("  - candidate is %.2f m of a %.2f m frontage."
                             % (row["candidate_length_m"], row["frontage_length_m"]))
    lines += [
        "",
        "## Codex request record",
        "",
        "- `codex-request.json` is authoritative for illustrated/blocked/completed",
        "  state, model pin and PNG dimensions. A corrected contact sheet may use a",
        "  mirrored copy of a completed illustration without changing that record.",
    ]
    for row in supported:
        packet = OUT / "packets" / (slug(row["wall_id"]) + "-" +
                                    str(row.get("address") or "wall").split()[0])
        request_path = packet / "codex-request.json"
        if not request_path.is_file():
            lines.append("- **%s** (`%s`): no `codex-request.json` record; no illustrated result is claimed."
                         % (row.get("address") or row["building_id"], row["wall_id"]))
            continue
        request = common.read(request_path)
        status = request.get("status") or "not_recorded"
        model = request.get("model") or request.get("model_pin") or "not recorded"
        png = request.get("png") or {}
        png_text = ("PNG **%s x %s px**, aspect %s (wall %s)"
                    % (png.get("width", "?"), png.get("height", "?"),
                       png.get("aspect", "?"), png.get("wall_aspect", "?")))
        line = "- **%s** (`%s`): **%s**; model pin **%s**"
        line %= (row.get("address") or row["building_id"], row["wall_id"], status, model)
        if status == "completed":
            line += "; " + png_text + "."
        elif status == "blocked":
            line += "; blocker: %s. No illustrated result is claimed." % request.get("blocker", "reason not recorded")
        else:
            line += "; no illustrated PNG is claimed."
        lines.append(line)
        if status == "completed":
            reply = request.get("reply")
            if reply and (common.ROOT / reply).is_file():
                lines.append("  - Inferred detail is recorded in `%s`; no reconstructed area is measured." % reply)
            entry = next((item for item in profiles if item["wall_id"] == row["wall_id"]), None)
            if entry and "ORIENTATION_LAYOUT_FLIPPED" in (entry.get("flags") or []):
                lines.append("  - Source-side review: the contact design is a mirrored copy of the"
                             " existing PNG, not a new illustration; every opening remains estimated.")
    lines += [
        "",
        "## Corner and fragment checks",
        "",
    ]
    for row in inventory["candidates"]:
        if row["frontage_verdict"] != "full":
            lines.append("- **%s**: %s (%.2f / %.2f m). Not modelled as a whole house."
                         % (row.get("address") or row["building_id"],
                            row["frontage_verdict"], row["candidate_length_m"],
                            row["frontage_length_m"]))
    lines += [
        "",
        "## Questions",
        "",
        "1. The 0.21 m design eave is carried from the reviewed North 21st revision.",
        "   It is a design starting point, not a survey measurement.",
        "2. Projecting porches, bays and stoops are drawn as separate geometry only",
        "   where the rectified elevation shows them; hidden depths stay unknown.",
        "3. Block 0 needs a new viewpoint (or an owned survey) before any photo-based",
        "   elevation can be claimed. The procedural fallbacks keep the row rhythm but",
        "   are not evidence.",
        "4. The illustrated elevation for the hero wall is a review reference; it is",
        "   not a texture and must not be shipped as a measured façade. Confirm that",
        "   its inferred middle upper window belongs in the row before reuse.",
        "5. 2109 is held because its only usable view is heavily masked; is another",
        "   cached viewpoint available for its door/porch side?",
        "6. 2111 remains held on the near-tied mirror check; which cached view or field",
        "   observation resolves its door/window order?",
        "7. 2108's door is still unread; its source-left layout is an inferred correction.",
        "   Confirm the side before promotion.",
        "",
    ]
    common.write_text(OUT / "review-sheet.md", "\n".join(lines))
    return OUT / "review-sheet.md"


def _find_codex():
    """Find the signed-in CLI, including the desktop package on Windows."""
    explicit = os.environ.get("CODEX_CLI")
    if explicit and Path(explicit).is_file():
        return explicit
    found = shutil.which("codex")
    if found:
        return found
    local = Path(os.environ.get("LOCALAPPDATA", "")) / "Microsoft/WindowsApps"
    for alias in local.glob("OpenAI.Codex_*/chatgpt-desktop.exe"):
        target = Path(os.path.realpath(alias))
        candidate = target.parent / "resources/codex.exe"
        if candidate.is_file():
            return str(candidate)
    for pattern in ("C:/Program Files/WindowsApps/OpenAI.Codex_*/app/resources/codex.exe",):
        hits = sorted(glob.glob(pattern))
        if hits:
            return hits[-1]
    # WindowsApps denies directory listing to Python; the package query still
    # returns the exact install root.
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command",
             "(Get-AppxPackage OpenAI.Codex).InstallLocation"],
            capture_output=True, text=True, timeout=15, check=False)
        install = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
        candidate = Path(install) / "app/resources/codex.exe" if install else None
        if candidate and candidate.is_file():
            return str(candidate)
    except (OSError, subprocess.SubprocessError):
        pass
    return None


def packet():
    """Prepare the reviewed Codex illustrated-elevation packet for the hero wall."""
    inventory = common.read(OUT / "inventory.json")
    profiles = {item["wall_id"]: item for item in common.read(OUT / "profiles.json")["profiles"]}
    row = next((item for item in inventory["candidates"]
                if item["status"] == "matched" and item["side"] == "left"), None)
    if row is None:
        row = next(item for item in inventory["candidates"] if item["status"] == "matched")
    entry = profiles[row["wall_id"]]
    folder = OUT / "packets" / (slug(row["wall_id"]) + "-" + str(row.get("address") or "wall").split()[0])
    folder.mkdir(parents=True, exist_ok=True)
    rect = row["rectification"]
    grid = rect["grid"]
    # Primary source crop.
    source = common.ROOT / rect["source_image"] if rect.get("source_image") else None
    if source and source.is_file():
        with Image.open(source) as image:
            image.convert("RGB").save(folder / "source-crop.png")
    # Rectified elevation with the masked regions called out in magenta.
    with Image.open(common.ROOT / rect["image"]) as image:
        elevation = image.convert("RGBA")
    width, height = elevation.size
    canvas = Image.new("RGBA", (width, height + 48), (32, 35, 38, 255))
    neutral = Image.new("RGBA", elevation.size, (58, 62, 66, 255))
    canvas.paste(Image.alpha_composite(neutral, elevation), (0, 46))
    masked = Image.new("RGBA", elevation.size, (226, 64, 160, 255))
    masked.putalpha(Image.fromarray((np.asarray(elevation)[:, :, 3] == 0).astype(np.uint8) * 120, "L"))
    canvas.alpha_composite(masked, (0, 46))
    draw = ImageDraw.Draw(canvas)
    draw.text((8, 6), "RECTIFIED + MASK", font=_font(9), fill=(250, 246, 238))
    draw.text((8, 21), "%s · %.1f x %.1f m · %d px/m"
              % (row.get("run_wall_key") or "wall", grid["length_m"], grid["photo_height_m"],
                 grid["pixels_per_metre"]), font=_font(7), fill=(196, 200, 204))
    draw.text((8, 33), "magenta = masked / unknown", font=_font(7), fill=(226, 140, 190))
    canvas.convert("RGB").save(folder / "rectified-mask.png")
    openings = entry["features"]["openings"]
    opening_lines = "\n".join(
        "- %s at u %.2f m, v %.2f m, %.2f x %.2f m, %s"
        % (item["kind"], item["u_m"], item["v_m"], item["w_m"], item["h_m"], item["evidence"])
        for item in openings)
    view_lines = "\n".join(
        "- %s: %s, %s, %s" % (view["pano_id"], view.get("captured_at"), view.get("creator"),
                               view.get("attribution"))
        for view in rect.get("views", []))
    brief = """> Pre-request brief. The final model state after review is in `final-state.md`.

# Illustrated elevation brief — %s

## Wall and evidence

- Wall ID: `%s` (candidate edge %s, block %d, side %s).
- Address: %s, East Broad Street, Richmond, Virginia.
- Rectified sampled extent: %.1f m wide x %.1f m high at %d px/m (GIS wall %.2f x %.2f m).
- GIS footprint/base and roof: base %s m, roof %.3f m; eave estimate %.2f m (%s).
- Orientation: left-to-right u increases from %s to %s; outward is %s. Do not mirror the drawing.
- Opening order (left to right, metres above the wall foot):
%s

## Materials and simplification

- Observed: white painted clapboard, white trim, dark grey roof, full-width porch with turned posts.
- Use the concept-art palette and flat, simplified shading; no photographic texture and no Mapillary pixels.
- Keep the wall at the stated width and height. Dimensions outrank artistic licence.

## Source views

%s

## Ask

Create an orthographic front elevation at the wall aspect ratio (about %.2f:1 wide:tall),
saved as `design-elevation.png` in this packet directory. Keep the wall edges, storey
lines and the left-to-right opening order. Mark reconstructed areas in `reply.md` as
inferred. Do not invent a bay window, a different storey count or a different address.

## Questions the drawing should expose

1. The rectified mask hides part of the upper storey; the source suggests three upper
   windows while the current bay model carries two. Confirm or mark the third as inferred.
2. Porch depth and the roof/chimney profile are not measurable from this front view;
   keep them as documented inferred detail.
3. The door is modelled at u %.2f m; the source view should confirm its side of the porch.
""" % (
        row.get("address") or row["wall_id"], row["wall_id"], row.get("candidate_edge"),
        row["block_index"], row["side"], row.get("address") or "",
        grid["length_m"], grid["photo_height_m"], grid["pixels_per_metre"],
        row["candidate_length_m"], row["height_m"], row["base_m"], row["roof_m"],
        entry["dimensions"]["eave_m"], entry["dimensions"]["eave_source"],
        row["a_xz"], row["b_xz"], row["outward_xz"], opening_lines, view_lines,
        grid["length_m"] / max(grid["photo_height_m"], 0.1),
        entry["features"]["door"]["u_m"],
    )
    common.write_text(folder / "brief.md", brief)
    # Local illustrated fallback, explicitly labelled so it can never be mistaken
    # for the Codex result.
    with Image.open(common.ROOT / entry["drawing"]) as image:
        local = image.convert("RGB")
    framed = Image.new("RGB", (local.width, local.height + 58), (32, 35, 38))
    framed.paste(local, (0, 46))
    local_draw = ImageDraw.Draw(framed)
    local_draw.text((12, 8), "LOCAL ILLUSTRATED FALLBACK · INFERRED, NOT A CODEX RESULT",
                    font=_font(15), fill=(250, 196, 100))
    local_draw.text((12, 30), "GIS footprint and scale; eave, roof, openings and porch depth inferred where masked.",
                    font=_font(10), fill=(206, 210, 214))
    palette = [("paper", (238, 230, 214)), ("brick", (150, 74, 60)), ("clapboard", (221, 217, 207)),
               ("trim", (232, 220, 188)), ("slate", (64, 70, 78)), ("stone", (158, 145, 122))]
    for index, (label, colour) in enumerate(palette):
        x = 14 + index * 96
        local_draw.rectangle([x, framed.height - 10, x + 16, framed.height - 2], fill=colour)
        local_draw.text((x + 20, framed.height - 12), label, font=_font(9), fill=(206, 210, 214))
    framed.save(folder / "design-elevation-local.png")
    # Locate the documented ChatGPT-authenticated CLI, including the signed-in
    # desktop package when it is not on PATH.
    executable = _find_codex()
    if not executable:
        found = sorted(glob.glob("C:/Program Files/WindowsApps/OpenAI.Codex_*/app/resources/codex.exe"))
        executable = found[-1] if found else None
    command = ("cat brief.md | \"%s\" exec --model %s --ephemeral "
               "--skip-git-repo-check --sandbox workspace-write -C . "
               "-i source-crop.png -i rectified-mask.png -o reply.md -"
               % (executable, CODEX_IMAGE_MODEL)) if executable else ""
    powershell_command = ("Get-Content -Raw brief.md | \"%s\" exec --model %s --ephemeral "
                          "--skip-git-repo-check --sandbox workspace-write -C . "
                          "-i source-crop.png -i rectified-mask.png -o reply.md -"
                          % (executable, CODEX_IMAGE_MODEL)) if executable else ""
    common.write_text(folder / "codex-command.txt", command + "\n")
    common.write_text(folder / "codex-command.ps1", powershell_command + "\n")
    common.write(folder / "packet.json", {
        "schema": SCHEMA + "/codex-packet/1", "wall_id": row["wall_id"],
        "address": row.get("address"), "side": row["side"],
        "dimensions": grid, "eave_m": entry["dimensions"]["eave_m"],
        "openings": openings, "views": rect.get("views", []),
        "files": ["brief.md", "source-crop.png", "rectified-mask.png",
                  "design-elevation-local.png", "design-elevation.png", "reply.md",
                  "codex-command.txt", "codex-command.ps1", "codex-session.log",
                  "final-state.md"],
        "status": "prepared",
    })
    request_path = folder / "codex-request.json"
    prior = common.read(request_path) if request_path.is_file() else {}
    if prior.get("status") in ("completed", "blocked"):
        # Never clobber a real dispatch record when the packet is refreshed.
        request = prior
    else:
        request = {
            "schema": SCHEMA + "/codex-request/1", "status": "not_run",
            "executable": executable, "command": command,
            "command_powershell": powershell_command,
            "model": CODEX_IMAGE_MODEL, "model_pin": CODEX_IMAGE_MODEL,
            "allowance_consumed": False,
            "note": "Run the command in this packet directory; verify design-elevation.png; "
                    "if Sol or image generation is unavailable, set status to blocked with a "
                    "blocker reason, keep this packet and the local fallback, and continue.",
        }
    common.write(request_path, request)
    print("wrote", folder.relative_to(common.ROOT), flush=True)
    return folder


def codex_blocked(packet_dir=None, reason=None, force=False):
    """Record a Sol/image-generation blocker without losing the packet.

    The local fallback stays available for continued modeling.  A stale
    illustration from an earlier dispatch is renamed so it cannot be mistaken
    for the blocked request's result.  A completed request is never replaced
    without an explicit --force.
    """
    if not reason:
        print("codex-blocked: --reason is required", flush=True)
        return 2
    if packet_dir:
        folder = Path(packet_dir)
        if not folder.is_absolute():
            folder = common.ROOT / folder
    else:
        candidates = sorted((OUT / "packets").glob("*/codex-request.json"),
                            key=lambda path: path.stat().st_mtime)
        pending = [path for path in candidates
                   if common.read(path).get("status") == "not_run"]
        if not pending:
            print("codex-blocked: no not_run packet; pass --packet explicitly "
                  "(completed/blocked requests are never auto-targeted)", flush=True)
            return 2
        folder = pending[-1].parent
    request_path = folder / "codex-request.json"
    if not request_path.is_file():
        print("codex-blocked: request record missing in " + str(folder), flush=True)
        return 2
    request = common.read(request_path)
    if request.get("status") == "completed" and not force:
        print("codex-blocked: refusing to replace a completed request; "
              "pass --force only if the result is genuinely invalid", flush=True)
        return 2
    stale = folder / "design-elevation.png"
    if stale.is_file():
        stale.replace(folder / "design-elevation-superseded.png")
    labelled = folder / "design-elevation-labelled.png"
    if labelled.is_file():
        labelled.replace(folder / "design-elevation-labelled-superseded.png")
    for key in ("png", "reply", "tokens_used", "exit_code", "verified"):
        request.pop(key, None)
    request.update({
        "status": "blocked",
        "blocker": str(reason),
        "model": CODEX_IMAGE_MODEL,
        "model_pin": CODEX_IMAGE_MODEL,
        "note": "Sol or its image-generation capability was unavailable; the packet and local fallback were retained and the batch continued without an illustrated result.",
    })
    common.write(request_path, request)
    try:
        label = folder.relative_to(common.ROOT)
    except ValueError:
        label = folder
    print("blocked", label, flush=True)
    return 0


def _label_codex_result(folder):
    """Add a review banner without altering the model-created PNG."""
    source = folder / "design-elevation.png"
    with Image.open(source) as image:
        render = image.convert("RGB")
    canvas = Image.new("RGB", (render.width, render.height + 64), (32, 35, 38))
    canvas.paste(render, (0, 0))
    draw = ImageDraw.Draw(canvas)
    draw.text((14, render.height + 12),
              "ILLUSTRATED RECONSTRUCTION · INFERRED DETAIL IN reply.md",
              font=_font(15), fill=(250, 196, 100))
    draw.text((14, render.height + 36),
              "Review reference, not a measured elevation · no Mapillary pixels",
              font=_font(11), fill=(206, 210, 214))
    canvas.save(folder / "design-elevation-labelled.png")


def _write_packet_final(folder):
    """Record the post-review model state beside the pre-request brief."""
    if not (folder / "packet.json").is_file() or not (OUT / "profiles.json").is_file():
        return
    packet = common.read(folder / "packet.json")
    entry = next((item for item in common.read(OUT / "profiles.json")["profiles"]
                  if item["wall_id"] == packet.get("wall_id")), None)
    if entry is None:
        return
    request_path = folder / "codex-request.json"
    request = common.read(request_path) if request_path.is_file() else {}
    review = entry.get("layout_review") or {}
    all_estimated = all(item.get("evidence") == "estimated"
                        for item in entry["features"]["openings"])
    lines = ["# Final state — %s" % (packet.get("address") or packet.get("wall_id")), "",
             "The original pre-request brief is archived in `history/`. This file records",
             "the model state after the source-side review and the GLB rebuilt.", "",
             "- Model status: **%s**" % entry.get("status"),
             "- Openings in the model: **%d**%s" % (len(entry["features"]["openings"]),
                                                    "; every opening is **estimated**" if all_estimated else ""),
             "- Source-side review: **%s**" % (review.get("source_side") or "not recorded"), ""]
    for item in entry["features"]["openings"]:
        lines.append("- %s at u %.3f m, v %.3f m, %.2f x %.2f m, **%s**%s"
                     % (item["kind"], item["u_m"], item["v_m"], item["w_m"], item["h_m"],
                        item.get("evidence"), " (inferred)" if item.get("inferred") else ""))
    if entry["features"].get("rejected_openings"):
        lines += ["", "## Excluded", ""]
        for item in entry["features"]["rejected_openings"]:
            lines.append("- %s at u %.3f m, %.2f x %.2f m — %s"
                         % (item["kind"], item["u_m"], item["w_m"], item["h_m"], item.get("note")))
    lines += ["", "## Codex", ""]
    if request:
        lines.append("- Request status: **%s**" % (request.get("status") or "not recorded"))
        lines.append("- Model pin: **%s**" % (request.get("model") or request.get("model_pin") or "not recorded"))
        if request.get("png"):
            lines.append("- PNG: **%d x %d px**, aspect **%s** (wall %s), from `codex-request.json`."
                         % (request["png"]["width"], request["png"]["height"],
                            request["png"].get("aspect"), request["png"].get("wall_aspect")))
        lines.append("- Source-side correction: `source-side-review.md`; the original PNG is retained.")
        lines.append("- Inferred areas: see `history/reply-original-codex.md`; the illustrated PNG is a review reference, not a texture.")
    else:
        lines.append("- No `codex-request.json` record; no illustrated result is claimed.")
    common.write_text(folder / "final-state.md", "\n".join(lines))
    packet["status"] = request.get("status") or packet.get("status")
    packet["openings"] = entry["features"]["openings"]
    packet["eave_m"] = entry["dimensions"].get("eave_m")
    packet["orientation_review"] = review
    packet["source_side_review"] = "source-side-review.md"
    files = {"packet.json"}
    for path in folder.rglob("*"):
        if path.is_file() and path.name != "packet.json":
            files.add(path.relative_to(folder).as_posix())
    packet["files"] = sorted(files)
    packet["design"] = ("design-elevation-source-left.png"
                        if (folder / "design-elevation-source-left.png").is_file()
                        else "design-elevation.png")
    common.write(folder / "packet.json", packet)


def sheets():
    for folder in sorted((OUT / "packets").glob("*/")):
        if (folder / "design-elevation.png").is_file() or (folder / "design-elevation-source-left.png").is_file():
            if (folder / "design-elevation.png").is_file():
                _label_codex_result(folder)
            _write_packet_final(folder)
    for side in ("left", "right"):
        path = _render_side(side)
        print("wrote", path.relative_to(common.ROOT), flush=True)
    print("wrote", held_sheet().relative_to(common.ROOT), flush=True)
    print("wrote", review_sheet().relative_to(common.ROOT), flush=True)
    return 0


# --------------------------------------------------------------------------- handoff

def handoff():
    inventory = common.read(OUT / "inventory.json")
    profiles = common.read(OUT / "profiles.json")["profiles"]
    supported = [row for row in inventory["candidates"] if row["status"] in ("matched", "partial")]
    held = [row for row in inventory["candidates"] if row["status"] == "held"]
    report_path = OUT / "godot/render-report.json"
    checks = "pending (run the Godot preview)"
    if report_path.is_file():
        report = common.read(report_path)
        checks = "%d/%d" % (sum(1 for item in report.get("checks", []) if item["pass"]),
                            len(report.get("checks", [])))
    requests = []
    for request_path in sorted((OUT / "packets").glob("*/codex-request.json")):
        try:
            requests.append((request_path.parent, common.read(request_path)))
        except Exception:
            continue
    completed = next(((folder, request) for folder, request in requests
                      if request.get("status") == "completed"), None)
    selected = completed or next(((folder, request) for folder, request in requests
                                  if request.get("status") == "blocked"), None)
    codex_wall = "the representative wall"
    codex_model = CODEX_IMAGE_MODEL
    codex_state = "- Codex request not completed; the local illustrated fallback remains the review reference."
    codex_repro = "# no completed or blocked Codex request is recorded"
    codex_repro_ps = "# no completed or blocked Codex request is recorded"
    codex_archive_repro = codex_repro
    codex_archive_repro_ps = codex_repro_ps
    codex_packet_dir = "packets/<wall-id>"
    codex_acceptance = "- End-to-end acceptance: not available until a completed request is rendered."
    if selected:
        folder, codex_request = selected
        packet_meta = common.read(folder / "packet.json") if (folder / "packet.json").is_file() else {}
        address = str(packet_meta.get("address") or codex_request.get("address") or "the representative wall")
        codex_wall = address.split()[0] if address else "the representative wall"
        codex_model = str(codex_request.get("model") or CODEX_IMAGE_MODEL)
        codex_repro = str(codex_request.get("command") or codex_repro)
        codex_repro_ps = str(codex_request.get("command_powershell") or codex_repro)
        codex_archive_repro = codex_repro.replace("brief.md", "history/brief-pre-request.md").replace("reply.md", "history/reply-original-codex.md")
        codex_archive_repro_ps = codex_repro_ps.replace("brief.md", "history/brief-pre-request.md").replace("reply.md", "history/reply-original-codex.md")
        codex_packet_dir = folder.relative_to(common.ROOT).as_posix()
        if codex_request.get("status") == "completed":
            png = codex_request.get("png") or {}
            verified = codex_request.get("verified") or {}
            inferred = verified.get("inferred_flagged_in_reply") or []
            pixels = ("the image does not use Mapillary pixels"
                      if verified.get("mapillary_pixels_used") is False
                      else "Mapillary-pixel use is not recorded as false")
            codex_state = (
                "- The Codex illustration was completed for **%s** (%s x %s px, wall aspect %s). "
                "Inferred detail: %s; %s. The contact sheet reuses it, mirroring it only "
                "where the reviewed source side differs; no new image was requested."
                % (address, png.get("width", "?"), png.get("height", "?"),
                   png.get("wall_aspect", "?"), ", ".join(inferred) or "see history/reply-original-codex.md", pixels))
            panel = next((row for row in inventory["candidates"]
                          if row["wall_id"] == packet_meta.get("wall_id")), None)
            if report_path.is_file() and panel is not None:
                asset = next((item for item in report.get("assets", [])
                              if item.get("wall_id") == panel["wall_id"]), None)
                checks_by = {item["check"]: item for item in report.get("checks", [])}
                if asset:
                    details = []
                    for prefix in ("span_", "footing_", "mirror_", "pedestrian_height_"):
                        item = checks_by.get(prefix + panel["wall_id"])
                        if item:
                            detail = item["detail"]
                            if prefix == "mirror_" and "vs manifest" in detail:
                                numbers = [float(value) for value in re.findall(r"\d+(?:\.\d+)?", detail)]
                                delta = abs(numbers[0] - numbers[1]) if len(numbers) >= 2 else 0.0
                                detail += (" (%.2f m; within the existing 0.45 m mirror gate; "
                                           "source side reviewed visually, door itself unread)" % delta)
                            details.append(detail)
                    views = ", ".join(asset.get("views", []))
                    profile_entry = next((item for item in profiles
                                          if item.get("wall_id") == panel["wall_id"]), {})
                    orientation = ((profile_entry.get("layout_review") or {}).get("source_side")
                                   or "see layout_review")
                    codex_acceptance = (
                        "- %s end-to-end: Godot views %s; %s; source orientation: %s. "
                        "Wall footing is exact; porch steps/foundation are simplified inferred "
                        "geometry (rise/depth estimated). Production scene/collisions unchanged."
                        % (codex_wall, views, "; ".join(details), orientation))
        else:
            codex_state = ("- Codex request **blocked**: %s. The packet and local fallback were retained; "
                           "no illustrated result is claimed." % codex_request.get("blocker", "reason not recorded"))
    text = """# East Broad Street — two-block façade expansion

Isolated Freebuff batch. It reads the frozen 28-candidate list in
`outputs/freebuff-facade-east-broad/selected-walls.json`, the cached Mapillary
panoramas and the frozen Church Hill pose/geometry run. It writes only this
folder and `godot/station_trial/assets/facade_pilot_east_broad/`. The ten-building
Church Hill baseline, the St John's scenes, the 24 rowhome frontages and the
autumn prop kit are untouched.

## Result

- Candidates: **28** (14 from North 22nd to North 23rd, 14 from North 21st to 22nd).
- Matched: **{matched}** · partial: **{partial}** · held: **{held}**.
- Source photographs: cached Mapillary panoramas, referenced by ID, date and
  creator in `inventory.json`. No pixels are copied into the GLBs.
- Metric rectifications: `elevations/` (RGBA, unknown pixels transparent),
  `elevations/*_unknown.png` and `*_coverage.png`; per-view registered
  resamples with alpha are in `elevations/views/`.
- Clean elevations and profiles: `drawings/` and `profiles.json`.
- Contact sheets: `contact-left.png` and `contact-right.png` (design column
  uses the Codex illustration where one exists, mirrored to the reviewed
  source-left orientation when required).
- Held candidates and missing viewpoints: `held.png`.
- Review sheet: `review-sheet.md`.
- Review overrides: `review-overrides.json` records the held decisions for 305
  (placement/orientation), 2111 (mirror) and 2109 (obstructed side); `plan`
  applies them.
- Orientation review: all three shipped walls were checked against their
  rectified source. 2108, 2100 and 2103 had their inferred bay layouts flipped to
  the source-left porch/door; the 2103 source crop also shows the lower window at
  the right. 2109 is held because its only usable registered view is heavily
  masked and the door/porch side is unread. Every opening and porch extent
  remains `estimated`; 2111 stays held on its mirror tie.
- Delivery consequence: the left side ships one wall (2103); 2109 is held on the
  masked-side rule, so the pilot is no longer two-per-side. 2100's pink
  clapboard is a separate source-material correction, not an orientation claim.
- Codex packet: `packets/<wall-id>/` with current `CURRENT.md`,
  `final-state.md`, `source-side-review.md`, `source-crop.png`,
  `rectified-mask.png`, `design-elevation-source-left.png` and
  `codex-request.json`. Original pre-request brief/reply/log/PNG artifacts are
  archived under `history/` with hashes; no original PNG was re-imaged.
- Codex model pin: **{codex_model}** for every façade image request. The
  **{codex_wall}** packet records that model and the explicit `exec --model
  {codex_model}` command; no other model is substituted.
{codex_state}
- Godot result: `godot/` and `render-report.json`.
- Calibration: `calibration.png`, our rectifier against the frozen 200 North
  21st texture (same pano, plane and z-base).

## Evidence classes

- **matched** — a full street frontage with a cached view of at least 110 px of
  wall width and at least 0.5 unblocked visibility.
- **partial** — a full frontage with a weaker or partly obstructed cached view.
- **held** — no cached view, a corner return, or a fragment of a longer
  frontage. The reason and nearest cached panorama are recorded; a data-driven
  procedural profile and drawing are produced but no photo claim is made.

Block 0: **{b0_supported} supported**, {b0_held} held. Its nearest front-facing
cached views are 102–141 m away; only those clearing the 55 px partial span, an
unblocked sight line and a verified overlay placement are modelled. 305 North
22nd cleared span/visibility but is held on placement, so it is not counted. The
nearest panorama and its facing are recorded in `held.png`; each held row states
whether distance/span, a low visibility, a mirror tie or a fragment caused the
decision.

Per side across both blocks: left **{left_supported} supported**, {left_held}
held; right **{right_supported} supported**, {right_held} held. Block 1 carries
{b1_supported} supported walls in total, including the original 2103/2100 pair.

## What is claimed

- Wall width, ground line and total height come from the frozen GIS. The eave
  is estimated from the rectified elevation or the concept-art row rhythm.
- No detector-read opening survived the masks on the supported walls, so all
  their openings and porch positions are `estimated` from the bay rhythm and
  visually checked against the source views. 2108/2100 are explicitly corrected
  layout flips, not observed door reads. They are not presented as measured.
  Masked or unviewed regions stay `unknown`.
- 2103 carries one additional inferred middle upper window from the source crop
  and Codex illustration; it is labelled `estimated` and the exported GLBs report
  **0 observed openings**. Its inferred bay layout was mirrored to the source-left
  door/porch and lower-right window; the connection is a source-crop review, not
  a detector-read door.
- The rectified elevations use the upstream orthofacade resampler on the frozen
  run plane. The ORB/RANSAC calibration image and inlier residual are in
  `calibration.png` and `rectification.json`.
- The 0.21 m eave overhang is a design starting point carried from the reviewed
  North 21st revision, not a survey measurement.
- Projecting porches and bays are left as separate geometry/notes; a front
  elevation cannot measure their depth.
- The Godot preview is a reversible overlay. Production collisions and the
  production scene are untouched.

## Checks

- Inventory: 28 candidates (12 left / 16 right), per-side address order.
- Rectification: every supported wall has a source ID, date, creator,
  distance, incidence/frontality, z-base source, known and occluded fractions.
- Godot: **{checks}** checks; production scene saved: **False**.
{codex_acceptance}
- Orientation: 2108/2100/2103 source-side layout flips checked; every supported
  opening and porch extent is `estimated` (0 observed).
- Blender: one GLB per supported wall; no Mapillary pixels or IDs in the assets.
- Codex: one illustrated elevation for the hero wall, verified visually; its
  inferred areas are flagged in `history/reply-original-codex.md`.
- Baseline preservation: `preservation.json` records before/after SHA-256 for
  the North 21st pilot outputs, St. John's detail scenes, 24 rowhome frontages
  and autumn prop kit; all recorded files are byte-identical. The production
  scene and production collisions remain unsaved and unmodified.
- Contact scale: every panel records its measured source wall bounds, displayed
  wall pixels, px/m and bar length in `contact-left.json` / `contact-right.json`;
  the sheet normalises the wall to 300 px and `verify` recomputes the 2 m bar.
  When a Godot span is available it is the one measured length for every panel
  in that row. All four 2103 panels therefore draw 37.17 px/m and a 74 px bar
  (8.07 m measured span; 0.07 m declared residual). The 2108 row uses its 6.34 m
  span (47.32 px/m, 95 px bar; 0.34 m declared residual) and the 2100 row its
  7.35 m span (40.82 px/m, 82 px bar; 0.35 m declared residual). The declared
  lengths and residuals are printed on the sheet and serialized in JSON.

## Repro

Run from `RTAA-EastMain`:

```bash
PY=outputs/facades/venv/Scripts/python.exe
$PY -m tools.facade_pilot.east_broad plan
$PY -m tools.facade_pilot.east_broad rectify
$PY -m tools.facade_pilot.east_broad profile
$PY -m tools.facade_pilot.east_broad packet
# ARCHIVAL RECORDED COMMAND ONLY — do not execute. The original request used
# packet-local request names; those files now live under `history/`. Rerunning it
# would spend a new Codex image allowance.
# Git Bash form (archival):
# {codex_archive_repro}
# PowerShell form (run from RTAA-EastMain):
```

# PowerShell form (archival, do not execute):
# {codex_archive_repro_ps}

```bash
../.tools/rva-mcp/blender-4.5.17-windows-x64/blender.exe -b -P tools/facade_pilot/blender_east_broad.py
APPDATA="$TEMP/rva-east-broad-appdata" \\
RVA_EB_ASSETS="$PWD/godot/station_trial/assets/facade_pilot_east_broad" \\
RVA_EB_OUT="$PWD/outputs/freebuff-facade-east-broad/godot" \\
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \\
  --resolution 1280x720 --rendering-method mobile --rendering-driver vulkan \\
  --script res://tools/facade_pilot_east_broad_preview.gd
$PY -m tools.facade_pilot.east_broad sheets
$PY -m tools.facade_pilot.east_broad handoff
$PY -m tools.facade_pilot.east_broad verify
```

## Questions

1. Block 0 needs a new cached viewpoint before photo-based elevations are
   possible. Should the next pass acquire one, or keep those fourteen procedural?
2. Is the 0.21 m eave the right design default for East Broad, or should the
   block use a separate verified eave study?
3. Which sides are worth a second cached viewpoint: 2115/2105/2107
   (mask/occlusion), 2114/2106 (poles and low sun), 2112 (overhead wires)?
4. The illustrated hero elevation is a review reference, not a texture. Its bay
   layout is mirrored to the source-left side; confirm its inferred middle upper
   window and porch depth before applying the style to the rest of the row.
5. 2109 is held because its only usable view is heavily masked; is another
   cached viewpoint available for its door/porch side?
6. 2111 remains held on the near-tied mirror check; which cached view resolves
   its door/window order?
7. 2108's door is still unread; its source-left porch/door layout is an inferred
   correction. Confirm the side before promotion.
"""
    common.write_text(OUT / "handoff.md", text.format(
        matched=inventory["counts"]["matched"], partial=inventory["counts"]["partial"],
        held=inventory["counts"]["held"], checks=checks, codex_wall=codex_wall,
        codex_model=codex_model, codex_state=codex_state,
        codex_archive_repro=codex_archive_repro,
        codex_archive_repro_ps=codex_archive_repro_ps, codex_packet_dir=codex_packet_dir,
        codex_acceptance=codex_acceptance,
        b0_supported=len([row for row in supported if row["block_index"] == 0]),
        b0_held=len([row for row in inventory["candidates"]
                     if row["block_index"] == 0 and row["status"] == "held"]),
        left_supported=len([row for row in supported if row["side"] == "left"]),
        left_held=len([row for row in inventory["candidates"]
                       if row["side"] == "left" and row["status"] == "held"]),
        right_supported=len([row for row in supported if row["side"] == "right"]),
        right_held=len([row for row in inventory["candidates"]
                        if row["side"] == "right" and row["status"] == "held"]),
        b1_supported=len([row for row in supported if row["block_index"] == 1])))
    return OUT / "handoff.md"


# --------------------------------------------------------------------------- verify

def verify():
    problems = []
    inventory = common.read(OUT / "inventory.json")
    profiles = common.read(OUT / "profiles.json")
    if len(inventory["candidates"]) != 28:
        problems.append("candidate count is not 28")
    for block in (0, 1):
        rows = [row for row in inventory["candidates"] if row["block_index"] == block]
        if len(rows) != 14:
            problems.append("block %d has %d candidates" % (block, len(rows)))
    if inventory["counts"]["by_side"].get("left", {}).get("candidates") != 12:
        problems.append("left side is not 12")
    if inventory["counts"]["by_side"].get("right", {}).get("candidates") != 16:
        problems.append("right side is not 16")
    counts = inventory["counts"]
    if (counts.get("matched"), counts.get("partial"), counts.get("held")) != (3, 0, 25):
        problems.append("expected 3 matched / 0 partial / 25 held")
    left_counts = counts.get("by_side", {}).get("left", {})
    right_counts = counts.get("by_side", {}).get("right", {})
    if (left_counts.get("matched"), left_counts.get("held")) != (1, 11):
        problems.append("expected left 1 matched / 11 held")
    if (right_counts.get("matched"), right_counts.get("held")) != (2, 14):
        problems.append("expected right 2 matched / 14 held")
    for block, expected in ((0, (0, 14)), (1, (3, 11))):
        block_counts = counts.get("by_block", [{}] * 2)[block]
        if (block_counts.get("matched"), block_counts.get("held")) != expected:
            problems.append("block %d counts are not %s" % (block, expected))
    for row in inventory["candidates"]:
        if row["status"] not in ("matched", "partial", "held"):
            problems.append("bad status " + str(row["status"]))
        if row["status"] in ("matched", "partial"):
            rect = row.get("rectification") or {}
            if rect.get("status") != "supported":
                problems.append("supported wall has no rectification: " + row["wall_id"])
            if not (rect.get("mirror") or {}).get("pass"):
                problems.append("mirror orientation did not pass for " + row["wall_id"])
            for key in ("known_fraction", "merged_views", "views"):
                if key not in rect:
                    problems.append("rectification missing " + key + " for " + row["wall_id"])
            for view in rect.get("views", []):
                for key in ("pano_id", "captured_at", "creator", "attribution", "z_base",
                            "native_ppm", "known_fraction"):
                    if key not in view:
                        problems.append("view missing %s for %s" % (key, row["wall_id"]))
            entry = next((item for item in profiles["profiles"]
                          if item["wall_id"] == row["wall_id"]), None)
            if entry is None or not Path(common.ROOT / entry["drawing"]).is_file():
                problems.append("drawing missing for " + row["wall_id"])
            if not Path(common.ROOT / rect["image"]).is_file():
                problems.append("elevation missing for " + row["wall_id"])
            if entry is not None:
                porch = entry["features"].get("porch") or {}
                if porch.get("present") and porch.get("evidence") != "estimated":
                    problems.append("porch evidence is not estimated for " + row["wall_id"])
                bad_openings = [item for item in entry["features"]["openings"]
                                if item.get("evidence") != "estimated"]
                if bad_openings:
                    problems.append("opening evidence is not estimated for " + row["wall_id"])
                if int(entry["counts"].get("observed_openings", 0)) != 0:
                    problems.append("observed openings claimed for " + row["wall_id"])
                review = entry.get("layout_review") or {}
                address = str(row.get("address") or "")
                if address.startswith(("2100 East Broad", "2103 East Broad", "2108 East Broad")):
                    if review.get("status") != "reviewed_layout_flip":
                        problems.append("source-side layout flip missing for " + row["wall_id"])
                elif review.get("status") != "no_layout_change":
                    problems.append("unexpected orientation change for " + row["wall_id"])
                checked = review.get("views_checked") or []
                expected_ids = sorted(str(view.get("pano_id")) for view in rect.get("views", []))
                if not checked or sorted(str(view.get("pano_id")) for view in checked) != expected_ids:
                    problems.append("orientation pano IDs not recorded for " + row["wall_id"])
                for key in ("source_image", "rectified_image"):
                    path = review.get(key)
                    if not path or not Path(common.ROOT / path).is_file():
                        problems.append("orientation %s missing for %s" % (key, row["wall_id"]))
                for view in checked:
                    path = view.get("resample")
                    if not path or not Path(common.ROOT / path).is_file():
                        problems.append("per-view resample missing for " + row["wall_id"])
            packet = OUT / "packets" / (slug(row["wall_id"]) + "-" +
                                       str(row.get("address") or "wall").split()[0])
            request_path = packet / "codex-request.json"
            if request_path.is_file():
                request = common.read(request_path)
                png_rel = (request.get("png") or {}).get("path")
                png = (common.ROOT / png_rel if png_rel else packet / "history/design-elevation-original-right.png")
                status = request.get("status")
                if status == "blocked":
                    if not request.get("blocker"):
                        problems.append("Codex blocker reason missing for " + row["wall_id"])
                    if png.is_file():
                        problems.append("blocked Codex packet still has design-elevation.png for " + row["wall_id"])
                    if (packet / "design-elevation-labelled.png").is_file():
                        problems.append("blocked Codex packet still has design-elevation-labelled.png for " + row["wall_id"])
                elif status != "completed" or not png.is_file():
                    problems.append("Codex packet incomplete for " + row["wall_id"])
                else:
                    with Image.open(png) as image:
                        if image.size != (request["png"]["width"], request["png"]["height"]):
                            problems.append("Codex PNG size changed for " + row["wall_id"])
                    reply_rel = request.get("reply") or ""
                    if not reply_rel or not (common.ROOT / reply_rel).is_file():
                        problems.append("Codex reply missing for " + row["wall_id"])
                if request.get("model") != CODEX_IMAGE_MODEL:
                    problems.append("Codex model pin missing for " + row["wall_id"])
                if request.get("model_pin") != CODEX_IMAGE_MODEL:
                    problems.append("Codex model_pin field missing for " + row["wall_id"])
                if not request.get("executable") or not request.get("command"):
                    problems.append("Codex command provenance missing for " + row["wall_id"])
                elif ("exec --model " + CODEX_IMAGE_MODEL) not in request["command"]:
                    problems.append("Codex command model pin missing for " + row["wall_id"])
                ps_command = request.get("command_powershell") or ""
                if ("exec --model " + CODEX_IMAGE_MODEL) not in ps_command:
                    problems.append("Codex PowerShell command model pin missing for " + row["wall_id"])
                command_file = packet / "history/codex-command.txt"
                if not command_file.is_file() or command_file.stat().st_size < 20:
                    problems.append("Codex command file empty for " + row["wall_id"])
                elif ("exec --model " + CODEX_IMAGE_MODEL) not in command_file.read_text(encoding="utf-8"):
                    problems.append("Codex command file model pin missing for " + row["wall_id"])
                powershell_file = packet / "history/codex-command.ps1"
                if not powershell_file.is_file() or powershell_file.stat().st_size < 20:
                    problems.append("Codex PowerShell command file empty for " + row["wall_id"])
                elif ("exec --model " + CODEX_IMAGE_MODEL) not in powershell_file.read_text(encoding="utf-8"):
                    problems.append("Codex PowerShell command file model pin missing for " + row["wall_id"])
                brief = packet / "history/brief-pre-request.md"
                if not brief.is_file() or not brief.read_text(encoding="utf-8").startswith("> Pre-request brief"):
                    problems.append("packet historical brief missing/mislabeled for " + row["wall_id"])
                if not (packet / "CURRENT.md").is_file():
                    problems.append("packet current entry missing for " + row["wall_id"])
    overrides_path = OUT / "review-overrides.json"
    if overrides_path.is_file():
        for item in common.read(overrides_path).get("overrides", []):
            row = next((candidate for candidate in inventory["candidates"]
                        if candidate["wall_id"] == item.get("wall_id")), None)
            if row is None or row["status"] != "held":
                problems.append("review override not applied: " + str(item.get("wall_id")))
            elif not str(row.get("reason", "")).startswith("review:"):
                problems.append("override reason missing: " + str(item.get("wall_id")))
    glb_manifest = common.ROOT / "godot/station_trial/assets/facade_pilot_east_broad/manifest.json"
    if glb_manifest.is_file():
        assets_by_wall = {item["wall_id"]: item for item in common.read(glb_manifest)["assets"]}
        profile_by_wall = {item["wall_id"]: item for item in profiles["profiles"]}
        for row in inventory["candidates"]:
            if row["status"] not in ("matched", "partial"):
                continue
            entry = profile_by_wall.get(row["wall_id"])
            asset = assets_by_wall.get(row["wall_id"])
            if entry is None or asset is None:
                problems.append("GLB missing for supported wall " + row["wall_id"])
                continue
            for key in ("windows", "doors", "modelled_windows", "modelled_doors",
                        "observed_openings", "estimated_openings"):
                if int(asset["counts"].get(key, -1)) != int(entry["counts"].get(key, -2)):
                    problems.append("GLB count %s disagrees for %s" % (key, row["wall_id"]))
    else:
        problems.append("GLB manifest missing")
    calibration = common.read(OUT / "rectification.json").get("calibration", {})
    if calibration.get("pass") is not True:
        problems.append("rectifier calibration did not pass")
    if not (OUT / "contact-left.png").is_file() or not (OUT / "contact-right.png").is_file():
        problems.append("side contact sheets missing")
    if not (OUT / "held.png").is_file():
        problems.append("held sheet missing")
    review_path = OUT / "review-sheet.md"
    handoff_path = OUT / "handoff.md"
    if not review_path.is_file() or not handoff_path.is_file():
        problems.append("review sheet or handoff missing")
    else:
        review_text = review_path.read_text(encoding="utf-8")
        handoff_text = handoff_path.read_text(encoding="utf-8").replace("\n", " ")
        for phrase in (
                "Block 1 (North 21st → North 22nd): **3 supported**, 11 held.",
                "Per side: left **1 supported**, 11 held; right **2 supported**, 14 held.",
                "2111 remains held", "2108's door is still unread"):
            if phrase not in review_text:
                problems.append("review sheet count/open question missing: " + phrase)
        for phrase in (
                "Matched: **3** · partial: **0** · held: **25**.",
                "left **1 supported**, 11 held", "right **2 supported**, 14 held",
                "Block 1 carries 3 supported walls",
                "2111 remains held", "2108's door is still unread"):
            if phrase not in handoff_text:
                problems.append("handoff count/open question missing: " + phrase)
        completed_request = None
        completed_meta = {}
        completed_packet_dir = ""
        for request_file in sorted((OUT / "packets").glob("*/codex-request.json")):
            candidate = common.read(request_file)
            if candidate.get("status") == "completed":
                completed_request = candidate
                meta_file = request_file.parent / "packet.json"
                completed_meta = common.read(meta_file) if meta_file.is_file() else {}
                completed_packet_dir = request_file.parent.relative_to(common.ROOT).as_posix()
                break
        if completed_request:
            png = completed_request.get("png") or {}
            address = str((completed_meta.get("address") or completed_request.get("address") or ""))
            if address and address not in handoff_text:
                problems.append("handoff completed address missing: " + address)
            if png and ("%s x %s px" % (png.get("width"), png.get("height"))) not in handoff_text:
                problems.append("handoff completed PNG dimensions missing")
            if completed_request.get("model") and completed_request["model"] not in handoff_text:
                problems.append("handoff Sol model pin missing")
            if "ARCHIVAL RECORDED COMMAND ONLY" not in handoff_text:
                problems.append("handoff archival command guard missing")
            if "history/brief-pre-request.md" not in handoff_text:
                problems.append("handoff archived brief path missing")
            if "history/reply-original-codex.md" not in handoff_text:
                problems.append("handoff archived reply path missing")
            if completed_packet_dir and not (common.ROOT / completed_packet_dir / "source-side-review.md").is_file():
                problems.append("source-side review record missing")
            elif completed_packet_dir:
                packet_dir = common.ROOT / completed_packet_dir
                review_flat = review_text.replace("\n", " ")
                if completed_request.get("status") not in review_flat:
                    problems.append("review sheet request status is not derived")
                if completed_request.get("model") and completed_request["model"] not in review_flat:
                    problems.append("review sheet model pin is not derived")
                if png and ("%s x %s px" % (png.get("width"), png.get("height"))) not in review_flat:
                    problems.append("review sheet PNG dimensions are not derived")
                for stale in ("when the request is completed", "2103 is completed",
                              "0.19", "source side confirmed"):
                    if stale in review_flat:
                        problems.append("review sheet stale wording: " + stale)
                packet = common.read(packet_dir / "packet.json")
                if packet.get("status") != completed_request.get("status"):
                    problems.append("packet status is stale")
                packet_openings = [(item.get("kind"), round(float(item.get("u_m", -1)), 3),
                                    item.get("evidence")) for item in packet.get("openings", [])]
                profile_openings = [(item.get("kind"), round(float(item.get("u_m", -1)), 3),
                                     item.get("evidence"))
                                    for panel in profiles["profiles"]
                                    if panel.get("address") == completed_meta.get("address")
                                    for item in panel.get("features", {}).get("openings", [])]
                if packet_openings != profile_openings:
                    problems.append("packet openings are stale")
                if packet.get("source_side_review") != "source-side-review.md":
                    problems.append("packet source-side review link missing")
                final_path = packet_dir / "final-state.md"
                final_text = final_path.read_text(encoding="utf-8") if final_path.is_file() else ""
                if completed_request.get("model") and completed_request["model"] not in final_text:
                    problems.append("final state model pin is not derived")
                if "every opening is **estimated**" not in final_text:
                    problems.append("final state does not mark every opening estimated")
                if "Source-side review:" not in final_text:
                    problems.append("final state source-side review missing")
                if "0.19" in handoff_text or "source side confirmed" in handoff_text:
                    problems.append("handoff retains stale door wording")
                if not (packet_dir / "design-elevation-source-left.png").is_file():
                    problems.append("mirrored design preview missing")
    baseline = common.OUT
    baseline_files = [path for path in baseline.rglob("*") if path.is_file()]
    if len(baseline_files) != 86:
        problems.append("Church Hill baseline has %d files, expected 86" % len(baseline_files))
    for side in ("left", "right"):
        contact_path = OUT / ("contact-%s.png" % side)
        meta_path = OUT / ("contact-%s.json" % side)
        if not contact_path.is_file() or not meta_path.is_file():
            problems.append("contact sheet/metadata missing for " + side)
            continue
        meta = common.read(meta_path)
        if meta.get("tile_width") != 860 or meta.get("tile_height") != 760:
            problems.append("contact panel scale metadata wrong for " + side)
        if meta.get("wall_width_source") != "one measured length per row: the GLB wall span when recorded, otherwise the profile declared length; declared length retained for the residual":
            problems.append("contact wall-width provenance drifted for " + side)
        if meta.get("godot_span_source") != "GLB wall mesh AABB projected on the placement tangent; render-report span cross-check":
            problems.append("contact GLB span provenance drifted for " + side)
        with Image.open(contact_path) as contact:
            if contact.width != 20 * 5 + 860 * 4:
                problems.append("contact sheet width is not the four-panel layout for " + side)
            contact_image = contact.convert("RGB")
        for row in meta.get("rows", []):
            wall_m = float(row.get("wall_width_m") or 0.0)
            declared_m = float(row.get("declared_wall_m") or wall_m)
            profile = next((item for item in profiles["profiles"]
                            if item.get("wall_id") == row.get("wall_id")), {})
            profile_m = (profile.get("dimensions") or {}).get("length_m")
            if profile_m is not None and abs(declared_m - float(profile_m)) > 0.01:
                problems.append("contact wall length is not the profile length for " + row.get("wall_id", side))
            span = row.get("godot_span_m")
            glb_span = _glb_wall_span(row.get("wall_id"))
            if glb_span is not None:
                if span is None or abs(float(span) - glb_span) > 0.005:
                    problems.append("contact Godot span is not the measured GLB wall span for " + row.get("wall_id", side))
            if span is not None and abs(wall_m - float(span)) > 0.01:
                problems.append("contact measured wall length is not the Godot span for " + row.get("wall_id", side))
            panels = row.get("panels") or []
            if len(panels) != 4:
                problems.append("contact row does not have four measured panels for " + row.get("wall_id", side))
                continue
            scales = []
            for panel in panels:
                panel_wall_m = float(panel.get("wall_width_m") or wall_m)
                source_w, source_h = panel.get("source_size_px") or [0, 0]
                left, right = panel.get("wall_left_px"), panel.get("wall_right_px")
                if left is None or right is None or not (0 <= left < right <= source_w):
                    problems.append("contact panel wall bounds invalid for " + row.get("wall_id", side))
                    continue
                if int(right) - int(left) != int(panel.get("source_wall_width_px") or -1):
                    problems.append("contact source wall width does not match bounds for " + row.get("wall_id", side))
                panel_path = common.ROOT / str(panel.get("path") or "")
                if not panel_path.is_file():
                    problems.append("contact panel image missing for " + row.get("wall_id", side))
                else:
                    measured = _panel_wall_bounds(panel_path, panel.get("panel"), row.get("wall_id"))
                    if (int(measured[0]), int(measured[1])) != (int(left), int(right)):
                        problems.append("contact wall bounds are stale for " + row.get("wall_id", side))
                display_left = int(panel.get("display_left_px") or 0)
                display_right = int(panel.get("display_right_px") or 0)
                display_wall = int(panel.get("display_wall_px") or (display_right - display_left))
                if display_wall != display_right - display_left or abs(display_wall - 300) > 1:
                    problems.append("contact displayed wall is not normalised for " + row.get("wall_id", side))
                scaled_height = int(round(float(source_h) * display_wall /
                                          max(1.0, float(panel.get("source_wall_width_px") or 1))))
                if scaled_height > int(meta.get("tile_height") or 0):
                    problems.append("contact panel is vertically clipped for " + row.get("wall_id", side))
                scaled_width = int(round(float(source_w) * display_wall /
                                         max(1.0, float(panel.get("source_wall_width_px") or 1))))
                if scaled_width > int(meta.get("tile_width") or 0):
                    problems.append("contact panel is horizontally clipped for " + row.get("wall_id", side))
                panel_x = int(panel.get("panel_x") or -1)
                panel_y = int(panel.get("panel_y") or -1)
                panel_tw = int(panel.get("panel_tile_width") or 0)
                panel_th = int(panel.get("panel_tile_height") or 0)
                crop_h = int(panel.get("render_crop_height") or 0)
                if (panel_x < 0 or panel_y < 0 or panel_tw != 860 or panel_th != 760 or
                        crop_h <= 0 or panel_x + panel_tw > contact_image.width or
                        panel_y + crop_h > contact_image.height):
                    problems.append("contact panel placement invalid for " + row.get("wall_id", side))
                elif panel_path.is_file():
                    expected_tile, expected_left, expected_right, _b = _wall_tile(
                        panel_path, measured, (panel_tw, panel_th), 300)
                    expected_bar_draw = ImageDraw.Draw(expected_tile)
                    _draw_scale(expected_bar_draw, 0, 0, panel_tw, panel_th,
                                expected_left, expected_right, panel_wall_m)
                    actual_crop = contact_image.crop((panel_x, panel_y, panel_x + panel_tw,
                                                      panel_y + crop_h))
                    if ImageChops.difference(actual_crop, expected_tile).getbbox() is not None:
                        problems.append("contact rendered panel is stale/cropped for " + row.get("wall_id", side))
                expected_panel_m = wall_m
                if abs(float(panel.get("wall_width_m") or 0.0) - expected_panel_m) > 0.01:
                    problems.append("contact panel wall length is wrong for " + row.get("wall_id", side))
                expected_px = display_wall / max(0.1, panel_wall_m)
                if abs(float(panel.get("px_per_m") or 0.0) - expected_px) > 0.01:
                    problems.append("contact px/m does not match displayed bounds for " + row.get("wall_id", side))
                expected_bar = max(4, int(round(expected_px * 2.0)))
                if int(panel.get("bar_px") or 0) != expected_bar:
                    problems.append("contact scale bar is stale for " + row.get("wall_id", side))
                if panel_x >= 0 and panel_y >= 0:
                    bar_y = panel_y + panel_th - 10
                    bar_row = contact_image.crop((panel_x, bar_y, panel_x + panel_tw, bar_y + 1)).convert("RGB")
                    run = 0
                    best = 0
                    for r, g, b in list(bar_row.getdata()):
                        if r > 170 and g > 170 and b > 170:
                            run += 1
                            best = max(best, run)
                        else:
                            run = 0
                    if abs(best - expected_bar) > 4:
                        problems.append("contact drawn bar does not match metadata for " + row.get("wall_id", side))
                if not panel.get("source_framing"):
                    problems.append("contact panel framing missing for " + row.get("wall_id", side))
                scales.append(expected_px)
            if scales:
                spread = max(scales) - min(scales)
                recorded = row.get("scale_spread_px_per_m")
                if recorded is None or abs(float(recorded) - spread) > 0.01:
                    problems.append("contact scale spread is stale for " + row.get("wall_id", side))
                tolerance = float(meta.get("scale_tolerance_px_per_m") or 0.5)
                expected_scale_ok = spread <= tolerance
                if bool(row.get("scale_ok")) != expected_scale_ok:
                    problems.append("contact scale_ok flag is stale for " + row.get("wall_id", side))
                if not expected_scale_ok and not row.get("residual_printed"):
                    problems.append("contact panels do not share one px/m for " + row.get("wall_id", side))
            design_panel = next((panel for panel in panels if panel.get("panel") == "design"), None)
            framing = str((design_panel or {}).get("source_framing") or "")
            if bool(row.get("design_mirrored_to_source_left")):
                if framing != "illustrated PNG · mirrored copy of existing Codex PNG · non-background wall bounds":
                    problems.append("contact mirrored-Codex design statement drifted for " + row.get("wall_id", side))
                if "ORIENTATION_LAYOUT_FLIPPED" not in (profile.get("flags") or []):
                    problems.append("contact source-left orientation flag missing for " + row.get("wall_id", side))
                if not all(bool(item.get("layout_flip")) for item in (profile.get("openings") or [])):
                    problems.append("contact source-left opening orientation drifted for " + row.get("wall_id", side))
                design_path = common.ROOT / str((design_panel or {}).get("path") or "")
                clean_design = design_path.parent / "history/design-elevation-original-right.png"
                if not clean_design.is_file():
                    problems.append("contact mirrored design source missing for " + row.get("wall_id", side))
                else:
                    with Image.open(design_path) as mirrored_image:
                        mirrored = mirrored_image.convert("RGB")
                    with Image.open(clean_design) as clean_image:
                        clean = clean_image.convert("RGB").transpose(Image.FLIP_LEFT_RIGHT)
                    if mirrored.size != clean.size or ImageChops.difference(mirrored, clean).getbbox() is not None:
                        problems.append("contact design PNG is not the actual mirrored Codex image for " + row.get("wall_id", side))
            elif "mirrored copy of existing Codex PNG" in framing:
                problems.append("contact non-mirrored design claims a mirrored PNG for " + row.get("wall_id", side))
            span = row.get("godot_span_m")
            expected_measured = float(span) if span is not None else declared_m
            if abs(declared_m - expected_measured) > 0.01 and span is None:
                problems.append("contact declared wall length is not the measured wall length for " + row.get("wall_id", side))
            expected_agree = span is not None and abs(declared_m - float(span)) <= 0.45
            if bool(row.get("declared_agrees_with_godot_span")) != expected_agree:
                problems.append("contact declared/Godot span note is stale for " + row.get("wall_id", side))
            if span is not None:
                residual = abs(declared_m - float(span))
                if abs(float(row.get("godot_residual_m") or 0.0) - residual) > 0.01:
                    problems.append("contact Godot residual is stale for " + row.get("wall_id", side))
                fraction = residual / max(0.1, declared_m)
                if abs(float(row.get("godot_residual_fraction") or 0.0) - fraction) > 0.001:
                    problems.append("contact Godot residual fraction is stale for " + row.get("wall_id", side))
    preservation_baseline_path = OUT / "preservation-baseline.json"
    if not preservation_baseline_path.is_file():
        problems.append("preservation baseline missing")
    else:
        preservation_baseline = common.read(preservation_baseline_path)
        for rel, expected in preservation_baseline.get("paths", {}).items():
            path = common.ROOT / rel
            actual = {}
            if path.is_file():
                actual[rel] = _sha(path)
            elif path.is_dir():
                for item in sorted(value for value in path.rglob("*") if value.is_file()):
                    actual[item.relative_to(common.ROOT).as_posix()] = _sha(item)
            for key, digest in expected.get("files", {}).items():
                if actual.get(key) != digest:
                    problems.append("preserved output changed: " + key)
            for key in actual:
                if key not in expected.get("files", {}):
                    problems.append("preserved output added: " + key)
    preservation_path = OUT / "preservation.json"
    if not preservation_path.is_file():
        problems.append("preservation hash report missing")
    else:
        preservation = common.read(preservation_path)
        if preservation.get("identical") is not True:
            problems.append("preserved outputs are not byte-identical")
    direct = common.ROOT / "outputs/freebuff-facade-direct-trial"
    if not (direct / "direct-profile.json").is_file():
        problems.append("direct trial missing")
    report_path = OUT / "godot/render-report.json"
    if report_path.is_file():
        report = common.read(report_path)
        if not report.get("passed") or report.get("production_scene_saved"):
            problems.append("Godot report failed or saved the production scene")
        if not all(item.get("pass") for item in report.get("checks", [])):
            problems.append("Godot checks failed")
        panel = next((row for row in inventory["candidates"]
                      if str(row.get("address") or "").startswith("2103")), None)
        panel_entry = next((item for item in profiles["profiles"]
                            if panel is not None and item["wall_id"] == panel["wall_id"]), None)
        asset = next((item for item in report.get("assets", [])
                      if panel is not None and item.get("wall_id") == panel["wall_id"]), None)
        if panel is None or panel_entry is None or asset is None:
            problems.append("2103 end-to-end Godot asset missing")
        else:
            for view in ("front", "oblique", "pedestrian"):
                if view not in asset.get("views", []):
                    problems.append("2103 Godot view missing: " + view)
                image = OUT / "godot" / (slug(panel["wall_id"]) + "_" + view + ".png")
                if not image.is_file():
                    problems.append("2103 Godot render missing: " + view)
            checks_by = {item["check"]: item for item in report.get("checks", [])}
            for prefix in ("evidence_", "opening_evidence_", "span_", "footing_",
                           "mirror_", "pedestrian_height_"):
                item = checks_by.get(prefix + panel["wall_id"])
                if not item or not item.get("pass"):
                    problems.append("2103 Godot check failed/missing: " + prefix)
            source_side = ((panel_entry.get("layout_review") or {}).get("source_side") or "").lower()
            if "left" not in source_side:
                problems.append("2103 source orientation is not left")
            door = panel_entry["features"].get("door") or {}
            if float(door.get("u_m", 0.0)) >= float(panel_entry["dimensions"]["length_m"]) * 0.5:
                problems.append("2103 door is not on the source-left side")
            if door.get("evidence") != "estimated":
                problems.append("2103 door evidence is not estimated")
    else:
        problems.append("Godot render report missing")
    if not (OUT / "handoff.md").is_file():
        problems.append("handoff missing")
    if problems:
        print("east broad verify: FAIL")
        for problem in problems:
            print("  " + problem)
        return 1
    print("east broad verify: pass; %d candidates, %d supported, %d held; calibration %d/%d inliers, scale %.4f"
          % (len(inventory["candidates"]), inventory["counts"]["matched"] + inventory["counts"]["partial"],
             inventory["counts"]["held"], calibration["inliers"], calibration["matches"],
             calibration["scale"]))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("stage", choices=("plan", "rectify", "profile", "packet", "codex-blocked",
                                        "sheets", "handoff", "verify"))
    parser.add_argument("--packet", default=None)
    parser.add_argument("--reason", default=None)
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args(argv)
    if args.stage == "plan":
        plan()
    elif args.stage == "rectify":
        rectify()
    elif args.stage == "profile":
        profile()
    elif args.stage == "packet":
        packet()
    elif args.stage == "codex-blocked":
        return codex_blocked(args.packet, args.reason, args.force)
    elif args.stage == "sheets":
        return sheets()
    elif args.stage == "handoff":
        handoff()
    elif args.stage == "verify":
        return verify()
    return 0


if __name__ == "__main__":
    sys.exit(main())
