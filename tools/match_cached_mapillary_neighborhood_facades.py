"""Match already cached Mapillary panoramas to the expanded RVA wall inventory.

This is an offline candidate matcher: it ranks camera position, wall normal,
image resolution, and footprint line-of-sight. It does not claim visual
identity or produce a rectified façade texture.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer
from scipy.spatial import cKDTree
from shapely.geometry import LineString, shape
from shapely.ops import transform
from shapely.strtree import STRtree
from facade_openfacades import module

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/whole-neighborhood-facades"
GIS = ROOT / "outputs/rva_gis_neighborhoods"
CACHE = ROOT / "outputs/facades/church_hill/lab/cache"


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def osm_key(properties):
    return f"osm/{properties.get('osm_type', 'way')}/{properties.get('osm_id')}"


def bearing_deg(dx, north_dz):
    # Local Z points south, so negate dz to obtain a north-positive bearing.
    return math.degrees(math.atan2(dx, -north_dz)) % 360.0


def render_contact(matches, panos, output):
    """Render the best distinct candidates through the project's pano viewer."""
    by_id = {str(p.get("id")): p for p in panos}
    best_by_image = {}
    for match in matches:
        candidate = match["best"]
        if not candidate.get("image"):
            continue
        current = best_by_image.get(candidate["image_id"])
        if current is None or candidate["geometry_rank_score"] > current[1]["geometry_rank_score"]:
            best_by_image[candidate["image_id"]] = (match, candidate)
    selected = sorted(best_by_image.values(), key=lambda item: item[1]["geometry_rank_score"], reverse=True)[:24]
    renderer = module("cached_match_pano2pers", ROOT / "outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py")
    cols, cell_w, cell_h = 4, 400, 205
    sheet = Image.new("RGB", (cols * cell_w, max(cell_h, math.ceil(len(selected) / cols) * cell_h)), "#202328")
    draw = ImageDraw.Draw(sheet)
    for i, (match, candidate) in enumerate(selected):
        pano = by_id[candidate["image_id"]]
        path = ROOT / candidate["image"]
        with Image.open(path) as im:
            raw = np.asarray(im.convert("RGB"))
            compass = float(pano.get("computed_compass_angle") or pano.get("compass_angle") or 0.0)
            fov = min(115.0, max(28.0, candidate["wall_span_deg"] * 1.45))
            crop = renderer.get_perspective(raw, fov, candidate["target_bearing_deg"] - compass, 8, 240, 400)
            crop_image = crop if isinstance(crop, Image.Image) else Image.fromarray(crop)
            thumb = ImageOps.contain(crop_image, (cell_w - 8, 150))
        x, y = (i % cols) * cell_w, (i // cols) * cell_h
        sheet.paste(thumb, (x + 4, y + 3))
        label = f"{match['neighborhood']} | {match['street']} | OSM {match['building_id'].split('/')[-1]}"
        details = f"Mapillary {candidate['image_id']} | {candidate['distance_m']:.1f} m | q={candidate['quality_score']:.2f} | geometric candidate"
        draw.text((x + 5, y + 156), label[:62], fill="white")
        draw.text((x + 5, y + 174), details, fill="#c3d7cf")
    sheet.save(output, quality=91)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--max-distance-m", type=float, default=75.0)
    parser.add_argument("--min-quality", type=float, default=0.40)
    parser.add_argument("--output", type=Path, default=OUT / "mapillary-matches.json")
    args = parser.parse_args()

    manifest = read(GIS / "rva_gis_manifest.json")
    local = read(OUT / "manifest.json")
    if local.get("snapshot") != read(ROOT / "outputs/rva_gis_neighborhoods_build/streets.json").get("snapshot_sha256"):
        raise RuntimeError("Facade assets and expanded street graph use different GIS snapshots.")
    east0, north0 = manifest["origin_grid_m_en"]
    project = Transformer.from_crs(4326, manifest.get("horizontal_epsg", 26918), always_xy=True)
    rows = read(OUT / "profiles.json")

    geo = read(GIS / "rva_buildings.geojson")
    polygons, polygon_ids = [], []
    for feature in geo["features"]:
        props = feature.get("properties", {})
        if not props.get("building") and not props.get("osm_type"):
            continue
        geom = shape(feature["geometry"])
        projected = transform(project.transform, geom)
        local_geom = transform(lambda e, n, z=None: (e - east0, north0 - n), projected)
        if local_geom.is_empty:
            continue
        polygons.append(local_geom)
        polygon_ids.append(osm_key(props))
    tree = STRtree(polygons) if polygons else None
    by_id = {}
    for key, polygon in zip(polygon_ids, polygons):
        by_id.setdefault(key, []).append(polygon)

    expanded_path = OUT / "mapillary-cache/metadata.json"
    metadata_path = expanded_path if expanded_path.is_file() else CACHE / "panos.json"
    panorama_doc = read(metadata_path)
    panorama_rows = panorama_doc.get("panos", [])
    cached_photo_hashes = {}
    cached_photo_paths = {}
    for photo_dir in (CACHE / "panos", OUT / "mapillary-cache/panos"):
        for image_path in photo_dir.glob("*.jpg"):
            sidecar = image_path.with_suffix(image_path.suffix + ".sha256")
            if not sidecar.is_file():
                continue
            digest = hashlib.sha256(image_path.read_bytes()).hexdigest()
            if digest == sidecar.read_text(encoding="utf-8").strip():
                cached_photo_hashes[image_path.stem] = digest
                cached_photo_paths[image_path.stem] = image_path
    cameras = []
    for pano in panorama_rows:
        pid = str(pano.get("id", ""))
        coords = pano.get("computed_geometry", {}).get("coordinates") or pano.get("geometry", {}).get("coordinates")
        if not coords:
            continue
        east, north = project.transform(float(coords[0]), float(coords[1]))
        cameras.append({
            "id": pid, "xz": (east - east0, north0 - north),
            "width": int(pano.get("width") or 2048),
            "quality": float(pano.get("quality_score") or 0.0),
            "heading_deg": float(pano.get("computed_compass_angle") or pano.get("compass_angle") or 0.0),
            "captured_at": pano.get("captured_at"), "sequence": pano.get("sequence"),
            "source": "Mapillary",
            "image": str(cached_photo_paths[pid].relative_to(ROOT).as_posix()) if pid in cached_photo_paths else None,
            "sha256": cached_photo_hashes.get(pid),
        })

    camera_xy = np.asarray([cam["xz"] for cam in cameras], dtype=float)
    camera_tree = cKDTree(camera_xy) if len(camera_xy) else None

    matches, unmatched = [], []
    for wall in rows:
        a, b = wall["wall_a_xz"], wall["wall_b_xz"]
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        normal = wall["outward_xz"]
        candidates = []
        camera_indexes = camera_tree.query_ball_point(mid, args.max_distance_m) if camera_tree is not None else []
        for camera_index in camera_indexes:
            cam = cameras[camera_index]
            dx, dz = cam["xz"][0] - mid[0], cam["xz"][1] - mid[1]
            distance = math.hypot(dx, dz)
            if distance < 3.0 or distance > args.max_distance_m:
                continue
            frontality = (dx * normal[0] + dz * normal[1]) / distance
            if frontality < 0.35 or cam["quality"] < args.min_quality:
                continue
            ray = LineString([cam["xz"], (mid[0] + normal[0] * 0.35, mid[1] + normal[1] * 0.35)])
            occluders = []
            if tree is not None:
                for idx in tree.query(ray, predicate="intersects"):
                    idx = int(idx)
                    if polygon_ids[idx] == wall["building_id"]:
                        continue
                    overlap = polygons[idx].intersection(ray)
                    if not overlap.is_empty and getattr(overlap, "length", 0.0) > 0.50:
                        occluders.append(polygon_ids[idx])
            if occluders:
                continue
            va = (a[0] - cam["xz"][0], a[1] - cam["xz"][1])
            vb = (b[0] - cam["xz"][0], b[1] - cam["xz"][1])
            cross = abs(va[0] * vb[1] - va[1] * vb[0])
            dot = va[0] * vb[0] + va[1] * vb[1]
            angle = abs(math.degrees(math.atan2(cross, dot)))
            span_px = cam["width"] * angle / 360.0
            ppm = span_px / max(float(wall["wall_length_m"]), 0.1)
            if ppm < 4.0:
                continue
            target_bearing = bearing_deg(mid[0] - cam["xz"][0], mid[1] - cam["xz"][1])
            panorama_x = ((target_bearing - cam["heading_deg"]) % 360.0) / 360.0 * cam["width"]
            score = cam["quality"] * (frontality ** 2) * min(1.0, ppm / 16.0) / math.sqrt(max(1.0, distance / 12.0))
            candidates.append({
                "image_id": cam["id"], "image": cam["image"], "image_available": cam["image"] is not None,
                "sequence": cam["sequence"],
                "captured_at": cam["captured_at"], "distance_m": round(distance, 2),
                "quality_score": round(cam["quality"], 3), "frontality": round(frontality, 3),
                "wall_span_deg": round(angle, 2), "estimated_pixels_per_m": round(ppm, 1),
                "target_bearing_deg": round(target_bearing, 2),
                "approx_panorama_center_px": round(panorama_x, 1),
                "geometry_rank_score": round(score, 5),
            })
        candidates.sort(key=lambda c: (c["geometry_rank_score"], c["image_id"]), reverse=True)
        if not candidates:
            unmatched.append({"building_id": wall["building_id"], "wall_id": wall["wall_id"],
                              "neighborhood": wall["neighborhood"], "street": wall["street"],
                              "reason": "no_panorama_metadata_passed_distance_frontality_visibility_resolution_gates"})
            continue
        matches.append({"building_id": wall["building_id"], "wall_id": wall["wall_id"],
                        "neighborhood": wall["neighborhood"], "street": wall["street"],
                        "address": wall.get("address", ""), "match_status": "geometric_candidate_needs_visual_identity_review",
                        "best": candidates[0], "alternates": candidates[1:3]})

    area_report = {}
    for name in sorted({w["neighborhood"] for w in rows}):
        denominator = sum(w["neighborhood"] == name for w in rows)
        selected = [m for m in matches if m["neighborhood"] == name]
        area_report[name] = {"street_facing_walls": denominator,
                             "walls_with_geometric_candidates": len(selected),
                             "candidate_coverage_pct": round(100 * len(selected) / max(1, denominator), 2),
                             "unique_images": len({m["best"]["image_id"] for m in selected})}
    result = {
        "schema": "rva-mapillary-wall-candidates/2",
        "source_snapshot": local["snapshot"],
        "matcher": "offline geometry ranking; distance/frontality/occlusion/source-resolution gates",
        "photo_identity_review": "not performed; candidate matches are not confirmed building identities",
        "cache": {"metadata_file": str(metadata_path.relative_to(ROOT).as_posix()),
                  "metadata_panorama_count": len(panorama_rows),
                  "geolocated_panorama_count": len(cameras),
                  "cached_panorama_images": len(cached_photo_paths),
                  "cached_bbox_wsen": panorama_doc.get("bbox_wsen") or
                                      ([panorama_doc["bbox"][1], panorama_doc["bbox"][0],
                                        panorama_doc["bbox"][3], panorama_doc["bbox"][2]]
                                       if len(panorama_doc.get("bbox", [])) == 4 else None),
                  "sha256_verified_images": len(cached_photo_hashes),
                  "api_expansion": "metadata-only snapshot; photo acquisition is a later byte-capped stage"},
        "thresholds": {"max_distance_m": args.max_distance_m, "min_quality": args.min_quality,
                       "min_estimated_pixels_per_m": 4.0, "min_frontality": 0.35,
                       "line_of_sight": "reject if another OSM footprint overlaps the camera-to-wall-midpoint ray by >0.5 m"},
        "neighborhoods": area_report,
        "totals": {"walls": len(rows), "matched_candidates": len(matches), "unmatched": len(unmatched),
                   "matched_candidate_pct": round(100 * len(matches) / max(1, len(rows)), 2),
                   "unique_candidate_images": len({m["best"]["image_id"] for m in matches})},
        "matches": matches,
        "unmatched": unmatched,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    contact_path = args.output.with_name("mapillary-match-contact.jpg")
    render_contact(matches, panorama_rows, contact_path)
    # Keep signed CDN URLs out of the download plan and reports.
    image_rank, image_wall_counts = {}, {}
    for match in matches:
        best = match["best"]
        image_rank[best["image_id"]] = max(image_rank.get(best["image_id"], 0.0), best["geometry_rank_score"])
        image_wall_counts[best["image_id"]] = image_wall_counts.get(best["image_id"], 0) + 1
    image_rows = {str(row.get("id")): row for row in panorama_rows}
    planned = sorted((pid for pid in image_rank if pid not in cached_photo_paths),
                     key=lambda pid: (image_wall_counts[pid], image_rank[pid], pid), reverse=True)
    plan_path = args.output.with_name("mapillary-download-plan.json")
    plan = {"schema": "rva-mapillary-download-plan/1", "source_report": args.output.name,
            "selection": "unique best-ranked panorama per wall; uncached image IDs only",
            "photo_budget_bytes": 1_500_000_000,
            "existing_cache_bytes": sum(p.stat().st_size for d in (CACHE / "panos", OUT / "mapillary-cache/panos") for p in d.glob("*.jpg")),
            "planned_images": [{"image_id": pid, "wall_count": image_wall_counts[pid],
                                "rank_score": round(image_rank[pid], 6),
                                "width": int(image_rows[pid].get("width") or 0),
                                "height": int(image_rows[pid].get("height") or 0)} for pid in planned]}
    plan_path.write_text(json.dumps(plan, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "metadata_panoramas": len(panorama_rows),
                      "cached_images": len(cached_photo_paths), **result["totals"],
                      "contact_sheet": str(contact_path), "download_plan": str(plan_path),
                      "planned_images": len(planned), "neighborhoods": area_report}, indent=2))


if __name__ == "__main__":
    main()
