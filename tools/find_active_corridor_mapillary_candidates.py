"""Search cached Mapillary metadata against the active Free Drive corridor walls.

This is a local candidate-ranking stage. It does not download image pixels or
assert that a geometrically ranked panorama depicts the target façade.
"""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path
import sys

from pyproj import Transformer
from scipy.spatial import cKDTree
from shapely.geometry import LineString, shape
from shapely.ops import transform
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.facade_pilot import common

OUT = ROOT / "outputs/whole-neighborhood-facades"
CORRIDOR = OUT / "block-review/corridor-followup"
DEFAULT_REPORT = CORRIDOR / "active-corridor-coverage.json"
DEFAULT_OUTPUT = CORRIDOR / "active-corridor-expanded-candidates.json"


def local_camera(pano: dict, project: Transformer, east0: float, north0: float):
    geometry = pano.get("computed_geometry") or pano.get("geometry") or {}
    coordinates = geometry.get("coordinates")
    if not coordinates:
        return None
    east, north = project.transform(float(coordinates[0]), float(coordinates[1]))
    return east - east0, north0 - north


def camera_bearing(dx: float, dz: float) -> float:
    return math.degrees(math.atan2(dx, -dz)) % 360.0


def cached_ids(image_ids: set[str]) -> set[str]:
    result = set()
    for folder in (OUT / "mapillary-cache/panos", ROOT / "outputs/facades/church_hill/lab/cache/panos"):
        for image_id in image_ids - result:
            image = folder / f"{image_id}.jpg"
            sidecar = image.with_suffix(image.suffix + ".sha256")
            if not image.is_file() or not sidecar.is_file():
                continue
            digest = hashlib.sha256(image.read_bytes()).hexdigest()
            if digest.lower() == sidecar.read_text(encoding="utf-8").strip().lower():
                result.add(image_id)
    return result


def main() -> None:
    report = common.read(DEFAULT_REPORT)
    manifest = common.read(ROOT / report["active_manifest"])
    east0, north0 = manifest["origin_grid_m_en"]
    horizontal_epsg = manifest.get("horizontal_epsg", 26918)
    project = Transformer.from_crs(4326, horizontal_epsg, always_xy=True)
    geo = common.read(ROOT / "outputs/rva_gis/rva_buildings.geojson")
    polygons, polygon_ids = [], []
    for feature in geo["features"]:
        geometry = shape(feature["geometry"])
        projected = transform(project.transform, geometry)
        local = transform(lambda east, north, z=None: (east - east0, north0 - north), projected)
        if local.is_empty:
            continue
        polygons.append(local)
        polygon_ids.append(feature["id"])
    tree = STRtree(polygons) if polygons else None

    metadata = common.read(OUT / "mapillary-cache/metadata.json")["panos"]
    cameras = []
    for pano in metadata:
        if not pano.get("is_pano"):
            continue
        xz = local_camera(pano, project, east0, north0)
        if xz is None:
            continue
        cameras.append({"id": str(pano["id"]), "xz": xz,
                        "width": int(pano.get("width") or 2048),
                        "quality": float(pano.get("quality_score") or 0.0),
                        "heading": float(pano.get("computed_compass_angle") or pano.get("compass_angle") or 0.0),
                        "captured_at": pano.get("captured_at"), "sequence": pano.get("sequence")})
    camera_tree = cKDTree([camera["xz"] for camera in cameras])
    previous = common.read(OUT / "mapillary-matches.json")
    old_by_wall = {item["wall_id"]: item for item in previous.get("matches", [])}
    target_walls = [wall for wall in report["wall_records"] if not wall["photo_guided_profile_present"]]
    output_walls = []
    for wall in target_walls:
        a, b = wall["wall_a_xz"], wall["wall_b_xz"]
        midpoint = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        normal = wall["outward_xz"]
        old = old_by_wall.get(wall["candidate_wall_id"], {})
        old_candidates = [old.get("best"), *old.get("alternates", [])]
        old_ids = {str(item["image_id"]) for item in old_candidates if item}
        old_poses = []
        for candidate in old_candidates:
            if not candidate:
                continue
            for camera in cameras:
                if camera["id"] == str(candidate["image_id"]):
                    old_poses.append(camera)
                    break
        candidates = []
        for index in camera_tree.query_ball_point(midpoint, 75.0):
            camera = cameras[index]
            dx, dz = camera["xz"][0] - midpoint[0], camera["xz"][1] - midpoint[1]
            distance = math.hypot(dx, dz)
            if distance < 3 or distance > 75:
                continue
            frontality = (dx * normal[0] + dz * normal[1]) / distance
            if frontality < 0.35 or camera["quality"] < 0.40:
                continue
            sightline = LineString([camera["xz"], (midpoint[0] + normal[0] * 0.35,
                                                    midpoint[1] + normal[1] * 0.35)])
            if tree is not None:
                obstructed = False
                for polygon_index in tree.query(sightline, predicate="intersects"):
                    polygon_index = int(polygon_index)
                    if polygon_ids[polygon_index] == wall["building_id"]:
                        continue
                    overlap = polygons[polygon_index].intersection(sightline)
                    if not overlap.is_empty and getattr(overlap, "length", 0.0) > 0.5:
                        obstructed = True
                        break
                if obstructed:
                    continue
            va = (a[0] - camera["xz"][0], a[1] - camera["xz"][1])
            vb = (b[0] - camera["xz"][0], b[1] - camera["xz"][1])
            span = abs(math.degrees(math.atan2(abs(va[0] * vb[1] - va[1] * vb[0]),
                                               va[0] * vb[0] + va[1] * vb[1])))
            ppm = camera["width"] * span / 360 / max(wall["wall_length_m"], 0.1)
            if ppm < 4:
                continue
            if camera["id"] in old_ids:
                continue
            if any(camera["captured_at"] == old_camera["captured_at"]
                   and math.dist(camera["xz"], old_camera["xz"]) < 2.0 for old_camera in old_poses):
                continue
            score = camera["quality"] * frontality ** 2 * min(1.0, ppm / 16.0) / math.sqrt(max(1.0, distance / 12.0))
            candidates.append({"image_id": camera["id"], "sequence": camera["sequence"],
                               "captured_at": camera["captured_at"], "distance_m": round(distance, 2),
                               "quality_score": round(camera["quality"], 3), "frontality": round(frontality, 3),
                               "estimated_pixels_per_m": round(ppm, 1), "wall_span_deg": round(span, 2),
                               "target_bearing_deg": round(camera_bearing(-dx, -dz), 2),
                               "geometry_rank_score": round(score, 5)})
        candidates.sort(key=lambda item: (item["geometry_rank_score"], item["image_id"]), reverse=True)
        diverse = []
        for candidate in candidates:
            camera = next(item for item in cameras if item["id"] == candidate["image_id"])
            if any(candidate["captured_at"] == prior["captured_at"]
                   and math.dist(camera["xz"], prior["_xz"]) < 2 for prior in diverse):
                continue
            diverse.append({**candidate, "_xz": camera["xz"]})
            if len(diverse) == 8:
                break
        for candidate in diverse:
            candidate.pop("_xz", None)
        output_walls.append({"building_id": wall["building_id"],
                             "wall_id": wall["candidate_wall_id"], "source_wall_id": wall["wall_id"],
                             "street": wall["street"], "wall_length_m": wall["wall_length_m"],
                             "existing_candidate_ids": wall["candidate_image_ids"],
                             "new_distinct_candidates": diverse})

    ids = {candidate["image_id"] for wall in output_walls for candidate in wall["new_distinct_candidates"]}
    cached = cached_ids(ids)
    for wall in output_walls:
        for candidate in wall["new_distinct_candidates"]:
            candidate["image_cached_sha256_verified"] = candidate["image_id"] in cached
    result = {"schema": "rva-active-scene-mapillary-candidate-search/1",
              "source": "active-scene GIS and cached Mapillary panorama metadata; no network calls",
              "active_manifest_sha256": report["active_manifest_sha256"],
              "targets": len(target_walls), "walls_with_new_candidates": sum(bool(w["new_distinct_candidates"]) for w in output_walls),
              "new_candidate_images": len(ids), "new_cached_verified_images": len(ids & cached),
              "warning": "Ranking is geometric only. Review each panorama for identity, visibility, angle, and façade obstruction before use.",
              "thresholds": {"distance_m": [3, 75], "minimum_quality": 0.40,
                             "minimum_frontality": 0.35, "minimum_pixels_per_m": 4,
                             "reject_other_building_sightline_m": 0.5},
              "walls": output_walls}
    DEFAULT_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    DEFAULT_OUTPUT.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({key: value for key, value in result.items() if key != "walls"}, indent=2))


if __name__ == "__main__":
    main()
