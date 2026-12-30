"""Screen a larger Church Hill sample using the existing panorama cache."""

import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
from itertools import zip_longest

import numpy as np
from PIL import Image
from pyproj import Transformer
from shapely.geometry import shape
from shapely.ops import transform

from facade_area import OUT, ROOT, sha
from facade_batch_delivery import sheet
from facade_camera_fixture import rank_wall
from facade_openfacades import module
from world_pipeline_core import fingerprint, read, write


def spread(buildings):
    groups = defaultdict(list)
    for row in buildings:
        center = shape(row["footprint_xz"]).centroid
        group = (int(center.x // 80), int(center.y // 80), row["tags"].get("building", "unknown"))
        groups[group].append(row)
    for group in groups.values():
        group.sort(key=lambda row: fingerprint(row["id"]))
    return [row for wave in zip_longest(*(groups[key] for key in sorted(groups)))
            for row in wave if row is not None]


def main(previews=False):
    area = read(OUT / "area.json")
    limit = shape(area["target_region_xz"])
    eligible = [row for row in read(OUT / "buildings.json")
                if limit.covers(shape(row["footprint_xz"])) and any(
                    wall["street_facing"] and not wall["shared"] and wall["ring"] == 0 for wall in row["walls"])]
    batch = OUT / "ten-building-batch"
    known = {row["building_id"] for row in read(batch / "ledger.json")}
    unseen = spread(row for row in eligible if row["id"] not in known)
    holdout = unseen[:10]
    fit = [row for row in eligible if row["id"] in known] + unseen[10:]
    development = spread(fit)[:30]
    selected = [(row, "development") for row in development] + [(row, "holdout") for row in holdout]
    converter = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)
    east, north = area["origin_grid_m_en"]

    def local(lon, lat):
        easting, northing = converter.transform(lon, lat)
        return easting - east, north - northing

    footprints = [transform(local, shape(row["geometry"])) for row in read(OUT / "context_buildings.json")]
    camera_fixture = read(batch / "camera-fixture/fixture.json")
    rows = []
    for building, partition in selected:
        footprint = shape(building["footprint_xz"])
        nearby = [other for other in footprints if other.distance(footprint) < 103]
        walls = []
        for wall in building["walls"]:
            if wall["shared"] or wall["ring"] != 0 or not wall["street_facing"]:
                continue
            groups = rank_wall(wall, camera_fixture["cameras"], nearby)
            strongest = [view for view in groups if view["frontality"] >= .55
                         and view["span_px"] >= 160 and sum(view["visibility"]) >= 3]
            walls.append({"wall_id": wall["id"], "cached_camera_groups": len(groups),
                          "strong_geometry_groups": strongest[:3]})
        rows.append({"building_id": building["id"], "partition": partition,
                     "building_type": building["tags"].get("building"), "height_source": building["height_source"],
                     "footprint_sha256": fingerprint(building["footprint_xz"]), "walls": walls,
                     "geometric_candidate": any(wall["strong_geometry_groups"] for wall in walls)})
    counts = Counter((row["partition"], row["geometric_candidate"]) for row in rows)
    dest = OUT / "playable-slice"
    write(dest / "coverage-study.json", {
        "boundary_sha256": fingerprint(area["target_region_xz"]), "eligible_buildings": len(eligible),
        "cached_cameras": len(camera_fixture["cameras"]),
        "summary": {partition: {"sampled": counts[partition, True] + counts[partition, False],
                                "geometric_candidates": counts[partition, True]}
                    for partition in ("development", "holdout")},
        "buildings": rows, "limits": "Geometry screening does not measure occlusion by trees or identify photographed features. Holdouts were chosen before scoring the cached cameras."})
    print(dict(counts))
    if previews:
        render_candidates(rows, camera_fixture["cameras"], dest)


def render_candidates(rows, cameras, dest, partition="development", views_per_building=1):
    renderer = module("coverage_perspective",
                      ROOT / "outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py")
    cards = []
    rows_by_building = []
    for row in rows:
        if row["partition"] != partition or not row["geometric_candidate"]:
            continue
        matches = [candidate for wall in row["walls"] for candidate in wall["strong_geometry_groups"]]
        unique = {}
        for candidate in sorted(matches, key=lambda item: -item["rank_score"]):
            unique.setdefault(candidate["pid"], candidate)
        building_cards = []
        for candidate in list(unique.values())[:views_per_building]:
            pid = candidate["pid"]
            camera = cameras[pid]
            with Image.open(OUT / "lab/cache/panos" / f"{pid}.jpg") as original:
                original.thumbnail((3300, 1650))
                heading = (candidate["bearing"] + 180) % 360 - camera["compass"]
                fov = min(115, max(28, candidate["width_deg"] * 1.45))
                crop = renderer.get_perspective(np.array(original.convert("RGB")), fov, heading, 8, 240, 400)
            bid = row["building_id"].split("/")[-1]
            path = dest / f"coverage-{bid}-{pid}.jpg"
            crop.save(path, quality=92)
            creator = (camera.get("creator") or {}).get("username", "Mapillary")
            building_cards.append((f"{bid} · {pid} · {creator}", path))
        rows_by_building.append(building_cards)
        cards.extend(building_cards)
    if cards:
        rows_to_draw = [cards[i:i + 3] for i in range(0, len(cards), 3)] if partition == "development" else rows_by_building
        sheet(rows_to_draw, dest / f"{partition}-candidates.jpg")


def plan_holdout_acquisition(dest, *, relaxed=False):
    frontality, span_px, rays = (0.35, 100, 2) if relaxed else (0.55, 160, 3)
    output_name = "holdout-relaxed-acquisition-plan.json" if relaxed else "holdout-acquisition-plan.json"
    screen_path = dest / "coverage-study.json"
    holdouts = {row["building_id"] for row in read(screen_path)["buildings"]
                if row["partition"] == "holdout"}
    area = read(OUT / "area.json")
    converter = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)
    east, north = area["origin_grid_m_en"]

    def local(lon, lat):
        easting, northing = converter.transform(lon, lat)
        return easting - east, north - northing

    footprints = [transform(local, shape(row["geometry"])) for row in read(OUT / "context_buildings.json")]
    cache = OUT / "lab/cache"
    cameras = {}
    metadata = {}
    cached = set()
    for row in read(cache / "coverage.json"):
        geom = row.get("computed_geometry") or row.get("geometry")
        if not geom or not row.get("is_pano") or not row.get("width"):
            continue
        image_id = str(row["id"])
        if (cache / "panos" / f"{image_id}.jpg").is_file():
            cached.add(image_id)
        cameras[image_id] = {"xz": local(*geom["coordinates"][:2]), "width": row["width"]}
        metadata[image_id] = row
    buildings = []
    uncached = {pid: camera for pid, camera in cameras.items() if pid not in cached}
    selected = set()
    for building in read(OUT / "buildings.json"):
        if building["id"] not in holdouts:
            continue
        footprint = shape(building["footprint_xz"])
        nearby = [other for other in footprints if other.distance(footprint) < 103]
        walls = []
        for wall in building["walls"]:
            if wall["shared"] or wall["ring"] != 0 or not wall["street_facing"]:
                continue
            groups = rank_wall(wall, uncached, nearby)
            candidates = []
            for view in groups:
                if view["frontality"] < frontality or view["span_px"] < span_px or sum(view["visibility"]) < rays:
                    continue
                pid = view["pid"]
                source = metadata[pid]
                candidates.append({
                    "image_id": pid, "frontality": view["frontality"], "nominal_span_px": view["span_px"],
                    "visible_rays": sum(view["visibility"]), "sequence": source.get("sequence"),
                    "captured_date": datetime.fromtimestamp(source["captured_at"] / 1000, timezone.utc).date().isoformat()
                    if source.get("captured_at") else None,
                })
                selected.add(pid)
                if len(candidates) == 3:
                    break
            if candidates:
                walls.append({"wall_id": wall["id"], "candidates": candidates})
        buildings.append({"building_id": building["id"], "walls": walls})
    if {row["building_id"] for row in buildings} != holdouts:
        raise ValueError("Frozen holdout building IDs no longer match the area")
    write(dest / output_name, {
        "screen_sha256": sha(screen_path),
        "metadata_panoramas": len(cameras), "cached_panoramas": len(cached),
        "candidate_images": len(selected), "buildings_with_candidates": sum(bool(row["walls"]) for row in buildings),
        "buildings": buildings,
        **({"thresholds": {"frontality": frontality, "span_px": span_px, "visible_rays": rays}} if relaxed else {}),
        "limits": "Planning only. Nominal imagery width and footprint visibility do not account for foliage or camera errors.",
    })

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--previews", action="store_true")
    parser.add_argument("--holdout-previews", action="store_true", help="Review the frozen holdout without reranking it")
    parser.add_argument("--plan-holdout-acquisition", action="store_true", help="Screen discovery metadata for uncached views of the frozen holdout")
    parser.add_argument("--plan-relaxed-holdout-acquisition", action="store_true",
                        help="Write a separate exploratory acquisition plan without changing the frozen screen")
    args = parser.parse_args()
    if args.plan_relaxed_holdout_acquisition:
        plan_holdout_acquisition(OUT / "playable-slice", relaxed=True)
        raise SystemExit(0)
    if args.plan_holdout_acquisition:
        plan_holdout_acquisition(OUT / "playable-slice")
        raise SystemExit(0)
    if args.holdout_previews:
        dest = OUT / "playable-slice"
        fixture = read(OUT / "ten-building-batch/camera-fixture/fixture.json")
        render_candidates(read(dest / "coverage-study.json")["buildings"], fixture["cameras"], dest, "holdout", 3)
    else:
        main(args.previews)
