"""Overlay mapped wall extents on the cached Church Hill crops."""
import argparse
import json
import math

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer
from shapely.geometry import LineString, shape
from shapely.ops import transform

from facade_area import OUT, ROOT, read, write


def image_points(points, camera, heading_deg, fov_deg, size, *, pitch_deg=5):
    heading = math.radians(heading_deg)
    pitch = math.radians(pitch_deg)
    forward = np.array([math.sin(heading), 0, -math.cos(heading)])
    right = np.array([math.cos(heading), 0, math.sin(heading)])
    up = np.array([0, 1, 0])
    vectors = np.asarray(points) - camera
    depth = vectors @ (forward * math.cos(pitch) + up * math.sin(pitch))
    if min(depth) <= 0.1:
        return None
    focal = size[0] / (2 * math.tan(math.radians(fov_deg / 2)))
    x = (size[0] - 1) / 2 + focal * (vectors @ right) / depth
    y = (size[1] - 1) / 2 - focal * (vectors @ (up * math.cos(pitch) - forward * math.sin(pitch))) / depth
    return np.column_stack((x, y)).tolist()


def review(wall_ids=(), *, destination=None):
    batch = OUT / "ten-building-batch"
    output = destination or batch / ("alternate-wall-alignment" if wall_ids else "wall-alignment")
    output.mkdir(parents=True, exist_ok=True)
    area = read(OUT / "area.json")
    origin_e, origin_n = area["origin_grid_m_en"]
    project = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)

    def to_world(lon, lat):
        east, north = project.transform(lon, lat)
        return east - origin_e, origin_n - north

    buildings = {row["id"]: row for row in read(OUT / "buildings.json")}
    context = [(row["id"], transform(to_world, shape(row["geometry"])))
               for row in read(OUT / "context_buildings.json")]
    reports = {row["building_id"]: row for row in read(OUT / "openfacades-report.json")["buildings"]}
    ledger = read(batch / "ledger.json")
    if wall_ids:
        eligible = {wall["id"]: item["building_id"] for item in ledger
                    for wall in buildings[item["building_id"]]["walls"] if not wall["shared"]}
        invalid = set(wall_ids) - eligible.keys()
        if invalid:
            raise ValueError(f"Walls must be unshared and inside the frozen batch: {sorted(invalid)}")
        ledger = [{"building_id": eligible[wall_id], "camera_wall_id": wall_id}
                  for wall_id in dict.fromkeys(wall_ids)]
    cards = []
    result = []
    for item in ledger:
        building_id = item["building_id"]
        wall = next(w for w in buildings[building_id]["walls"] if w["id"] == item["camera_wall_id"])
        ax, az = wall["a_xz"]
        bx, bz = wall["b_xz"]
        base_a, base_b = wall["base_m"]
        roof = wall["roof_m"]
        midpoint = ((ax + bx) / 2, (az + bz) / 2)
        corners = [(ax, base_a, az), (ax, roof, az), (bx, roof, bz), (bx, base_b, bz)]
        candidates = []
        for view in reports[building_id]["views"]:
            if not view["blur_pass"]:
                continue
            source = str(view["pid"])
            x, z = to_world(view["lng"], view["lat"])
            camera_height = (base_a + base_b) / 2 + 1.65
            front_distance = sum((position - center) * direction for position, center, direction
                                 in zip((x, z), midpoint, wall["outward_xz"]))
            ray = LineString([(x, z), midpoint])
            blockers = [key for key, polygon in context
                        if key != building_id and polygon.intersection(ray).length > 0.25]
            height_tests = []
            for u in (0.15, 0.5, 0.85):
                target = (ax + u * (bx - ax), az + u * (bz - az))
                sight = LineString([(x, z), target])
                if sight.length < 0.1:
                    continue
                for level in (0.3, 0.8):
                    base = base_a + u * (base_b - base_a)
                    target_y = base + level * (roof - base)
                    intersections = []
                    for other, polygon in context:
                        cut = polygon.intersection(sight)
                        if cut.length <= 0.25:
                            continue
                        hit = cut.representative_point()
                        hit_y = camera_height + (target_y - camera_height) * sight.project(hit, normalized=True)
                        shell = buildings.get(other)
                        limit = max(w["roof_m"] for w in shell["walls"]) if shell else None
                        intersections.append({"id":other,"ray_y_m":hit_y,"roof_m":limit,
                                              "height_result":"unknown" if limit is None else
                                              "blocked" if hit_y < limit-1 else "clear" if hit_y > limit+1 else "uncertain"})
                    height_tests.append({"u":u,"level":level,"intersections":intersections})
            rgb = Image.open(ROOT / view["path"]).convert("RGB")
            points = image_points(corners, (x, camera_height, z), view["crop_heading"], view["crop_fov"], rgb.size)
            sensitivity = {}
            if points:
                for label, height_offset, heading_offset in (
                    ("height_minus_0_5m", -0.5, 0), ("height_plus_0_5m", 0.5, 0),
                    ("heading_minus_2deg", 0, -2), ("heading_plus_2deg", 0, 2),
                ):
                    shifted = image_points(
                        corners, (x, camera_height + height_offset, z),
                        view["crop_heading"] + heading_offset, view["crop_fov"], rgb.size,
                    )
                    if shifted:
                        sensitivity[label] = np.round(
                            np.max(np.abs(np.asarray(shifted) - points), axis=0), 2
                        ).tolist()
            draw = ImageDraw.Draw(rgb)
            labeled = f"{wall['ring']}:{wall['edge']}" in json.loads(view["visible_sides"])
            if points:
                p = [tuple(point) for point in points]
                draw.line(p + p[:1], fill="#ffe250", width=4)
                for label, point in zip(("A base", "A roof", "B roof", "B base"), p):
                    draw.text(point, label, fill="#ffe250", stroke_fill="black", stroke_width=2)
            draw.rectangle((0, 0, rgb.width, 24), fill="black")
            draw.text((8, 6), f"{building_id} edge {wall['edge']}   Mapillary {source}", fill="white")
            path = output / f"{building_id.split('/')[-1]}-{wall['ring']}-{wall['edge']}-{source}.jpg"
            rgb.save(path, quality=92)
            cards.append(path)
            candidates.append({
                "source_id": source, "creator": view.get("creator"), "license": view["license"],
                "source_url": view["source_image_url"], "candidate_lists_wall": labeled,
                "front_distance_m": front_distance, "footprint_midpoint_blockers": blockers,
                "height_tests": height_tests,
                "provisional_wall_outline_px": points,
                "overlay": path.name if destination is not None else path.relative_to(batch).as_posix(),
                "max_corner_displacement_xy_px": sensitivity,
            })
        result.append({"building_id": building_id, "wall_id": wall["id"], "mapped_width_m": wall["length_m"],
                       "views": candidates})
    write(output / "report.json", {
        "limits": "Approximate source heading and pitch. Camera altitude is assumed from wall base. "
                  "Mapped roof heights are existing estimates. Footprint tests cannot see trees or fences.",
        "buildings": result,
    })
    sheet = Image.new("RGB", (1200, 300 * math.ceil(len(cards) / 3)), "#202328")
    for index, path in enumerate(cards):
        with Image.open(path) as card:
            sheet.paste(ImageOps.contain(card, (396, 296)), (400 * (index % 3), 300 * (index // 3)))
    sheet.save(output / "contact.jpg", quality=92)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wall", action="append", default=[], help="Review this mapped wall. Repeat for additional walls.")
    review(parser.parse_args().wall)
