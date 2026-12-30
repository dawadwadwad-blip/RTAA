"""Find view-diverse cached Mapillary candidates for reviewed corridor walls.

This is an offline extension to the neighborhood matcher. It reuses the same
GIS footprint, distance, frontality, quality, pixel-density, and footprint
occlusion tests, but searches beyond the matcher’s three stored candidates.
It writes image IDs and camera metadata only; no signed URLs or image pixels.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from pyproj import Transformer
from scipy.spatial import cKDTree
from shapely.geometry import LineString, shape
from shapely.ops import transform
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/whole-neighborhood-facades"
GIS = ROOT / "outputs/rva_gis_neighborhoods"


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def building_key(properties):
    return f"osm/{properties.get('osm_type', 'way')}/{properties.get('osm_id')}"


def bearing_deg(dx: float, north_dz: float) -> float:
    return math.degrees(math.atan2(dx, -north_dz)) % 360.0


def camera_xy(row, project, east0, north0):
    geometry = row.get("computed_geometry") or row.get("geometry") or {}
    coords = geometry.get("coordinates")
    if not coords:
        return None
    east, north = project.transform(float(coords[0]), float(coords[1]))
    return east - east0, north0 - north


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--corridor-report", type=Path,
                        default=OUT / "block-review/corridor-completion-report.json")
    parser.add_argument("--output", type=Path,
                        default=OUT / "block-review/corridor-followup/expanded-alternates.json")
    parser.add_argument("--max-distance-m", type=float, default=75.0)
    parser.add_argument("--min-quality", type=float, default=0.40)
    parser.add_argument("--limit-per-wall", type=int, default=8)
    args = parser.parse_args()

    manifest = read(GIS / "rva_gis_manifest.json")
    east0, north0 = manifest["origin_grid_m_en"]
    project = Transformer.from_crs(4326, manifest.get("horizontal_epsg", 26918), always_xy=True)
    profiles = read(OUT / "profiles.json")
    report = read(args.corridor_report)
    held_ids = {row["wall_id"].replace("/ring/", "/part/0/ring/")
                for row in report.get("all_candidate_wall_ids", []) if row.get("status") == "held"}
    targets = [row for row in profiles if row.get("wall_id") in held_ids]
    if len(targets) != len(held_ids):
        found = {row.get("wall_id") for row in targets}
        raise RuntimeError("Could not resolve held corridor wall IDs: " + ", ".join(sorted(held_ids - found)))

    buildings = read(GIS / "rva_buildings.geojson")["features"]
    polygons, polygon_ids = [], []
    for feature in buildings:
        properties = feature.get("properties", {})
        if not properties.get("building") and not properties.get("osm_type"):
            continue
        polygon = transform(project.transform, shape(feature["geometry"]))
        local = transform(lambda e, n, z=None: (e - east0, north0 - n), polygon)
        if local.is_empty:
            continue
        polygons.append(local)
        polygon_ids.append(building_key(properties))
    tree = STRtree(polygons) if polygons else None
    metadata = read(OUT / "mapillary-cache/metadata.json")["panos"]
    cameras = []
    for pano in metadata:
        xy = camera_xy(pano, project, east0, north0)
        if xy is None or not pano.get("is_pano"):
            continue
        cameras.append({
            "id": str(pano["id"]), "xz": xy,
            "width": int(pano.get("width") or 2048),
            "quality": float(pano.get("quality_score") or 0.0),
            "heading_deg": float(pano.get("computed_compass_angle") or pano.get("compass_angle") or 0.0),
            "captured_at": pano.get("captured_at"), "sequence": pano.get("sequence"),
        })
    camera_tree = cKDTree([camera["xz"] for camera in cameras])
    matcher = read(OUT / "mapillary-matches.json")
    old_by_wall = {row["wall_id"]: row for row in matcher.get("matches", [])}
    output_rows = []
    for wall in targets:
        a, b = wall["wall_a_xz"], wall["wall_b_xz"]
        midpoint = ((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)
        normal = wall["outward_xz"]
        old = old_by_wall.get(wall["wall_id"], {})
        old_candidates = [old.get("best"), *old.get("alternates", [])]
        old_ids = {str(row.get("image_id")) for row in old_candidates if row}
        old_poses = []
        for item in old_candidates:
            if not item:
                continue
            candidate = next((camera for camera in cameras if camera["id"] == str(item["image_id"])), None)
            if candidate:
                old_poses.append((candidate["xz"], candidate.get("captured_at")))

        candidates = []
        for index in camera_tree.query_ball_point(midpoint, args.max_distance_m):
            camera = cameras[index]
            dx, dz = camera["xz"][0] - midpoint[0], camera["xz"][1] - midpoint[1]
            distance = math.hypot(dx, dz)
            if distance < 3.0 or distance > args.max_distance_m:
                continue
            frontality = (dx * normal[0] + dz * normal[1]) / distance
            if frontality < 0.35 or camera["quality"] < args.min_quality:
                continue
            ray = LineString([camera["xz"], (midpoint[0] + normal[0] * .35, midpoint[1] + normal[1] * .35)])
            occluders = []
            if tree:
                for polygon_index in tree.query(ray, predicate="intersects"):
                    polygon_index = int(polygon_index)
                    if polygon_ids[polygon_index] == wall["building_id"]:
                        continue
                    overlap = polygons[polygon_index].intersection(ray)
                    if not overlap.is_empty and getattr(overlap, "length", 0.0) > .50:
                        occluders.append(polygon_ids[polygon_index])
            if occluders:
                continue
            va = (a[0] - camera["xz"][0], a[1] - camera["xz"][1])
            vb = (b[0] - camera["xz"][0], b[1] - camera["xz"][1])
            angle = abs(math.degrees(math.atan2(abs(va[0] * vb[1] - va[1] * vb[0]), va[0] * vb[0] + va[1] * vb[1])))
            ppm = camera["width"] * angle / 360.0 / max(float(wall["wall_length_m"]), .1)
            if ppm < 4.0:
                continue
            new_distance = min((math.dist(camera["xz"], old_xy) for old_xy, _ in old_poses), default=None)
            same_date_nearby = any(
                old_time and camera.get("captured_at") == old_time and math.dist(camera["xz"], old_xy) <= .5
                for old_xy, old_time in old_poses
            )
            if camera["id"] in old_ids or same_date_nearby:
                continue
            score = camera["quality"] * frontality ** 2 * min(1.0, ppm / 16.0) / math.sqrt(max(1.0, distance / 12.0))
            candidates.append({
                "image_id": camera["id"], "sequence": camera.get("sequence"), "captured_at": camera.get("captured_at"),
                "distance_m": round(distance, 2), "quality_score": round(camera["quality"], 3),
                "frontality": round(frontality, 3), "estimated_pixels_per_m": round(ppm, 1),
                "wall_span_deg": round(angle, 2),
                "target_bearing_deg": round(bearing_deg(midpoint[0] - camera["xz"][0], midpoint[1] - camera["xz"][1]), 2),
                "geometry_rank_score": round(score, 5),
                "camera_separation_from_existing_m": round(new_distance, 2) if new_distance is not None else None,
            })
        candidates.sort(key=lambda row: (row["geometry_rank_score"], row["image_id"]), reverse=True)
        # Suppress near-duplicate captures from adjacent frames while preserving a few distinct viewpoints.
        diverse = []
        for candidate in candidates:
            coords = camera_xy(next(row for row in metadata if str(row["id"]) == candidate["image_id"]), project, east0, north0)
            if any(math.dist(coords, camera_xy(next(row for row in metadata if str(row["id"]) == prior["image_id"]), project, east0, north0)) < 2.0
                   and candidate.get("captured_at") == prior.get("captured_at") for prior in diverse):
                continue
            diverse.append(candidate)
            if len(diverse) >= args.limit_per_wall:
                break
        output_rows.append({"building_id": wall["building_id"], "wall_id": wall["wall_id"],
                            "address": wall.get("address", ""), "street": wall.get("street", ""),
                            "previous_candidate_ids": sorted(old_ids), "new_distinct_candidates": diverse})
    result = {"schema": "rva-corridor-expanded-mapillary-candidates/1",
              "source": "cached Mapillary metadata and GIS only; no API calls",
              "corridor_report": str(args.corridor_report), "held_wall_count": len(targets),
              "search_limits": {"max_distance_m": args.max_distance_m, "min_quality": args.min_quality,
                                "min_frontality": .35, "min_estimated_pixels_per_m": 4.0,
                                "osm_footprint_occlusion_m": .5, "same_capture_dedup_m": 2.0},
              "walls": output_rows}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "held_walls": len(targets),
                      "walls_with_new_distinct_candidates": sum(bool(row["new_distinct_candidates"]) for row in output_rows),
                      "new_candidate_images": len({candidate["image_id"] for row in output_rows for candidate in row["new_distinct_candidates"]}),
                      "candidates_per_wall": {row["wall_id"]: len(row["new_distinct_candidates"]) for row in output_rows}}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
