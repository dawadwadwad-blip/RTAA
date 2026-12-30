"""Project cached Mapillary panoramas onto active GIS walls for manual review."""

from __future__ import annotations

import argparse
import hashlib
import math

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer

from tools.build_rva_3d_blocks import Terrain
from tools.facade_pilot import common
from tools.prepare_richmond_free_drive import checked_file
from tools.active_facade_corridor_inventory import verified_cache_images


ROOT = common.ROOT
OUT = ROOT / "outputs/whole-neighborhood-facades"
REPORTS = OUT / "block-review/corridor-followup"


def elevation(wall, metadata, photograph, project, origin, terrain, *, above=0.12):
    """Use the panorama compass and GIS heights to estimate a frontal image."""
    position = metadata.get("computed_geometry") or metadata.get("geometry") or {}
    east, north = project.transform(*position["coordinates"][:2])
    ground = terrain.sample(*terrain.pixels(east, north))
    altitude = metadata.get("computed_altitude")
    if altitude is None or not .6 <= altitude - ground <= 3.5:
        altitude = ground + 2.0
    heading = metadata.get("computed_compass_angle")
    if heading is None:
        heading = metadata["compass_angle"]
    length = wall["wall_length_m"]
    base = min(wall["base_m"])
    roof = wall["roof_m"]
    wall_height = roof - base
    width = max(220, min(960, round(length * 45)))
    height = max(120, min(900, round(wall_height / length * width * (1.1 + above) / 1.22)))
    u = np.linspace(-.10, 1.10, width)
    v = np.linspace(1.0 + above, -.10, height)
    x, z = (np.asarray(wall["wall_a_xz"])[:, None] * (1 - u)
            + np.asarray(wall["wall_b_xz"])[:, None] * u)
    dx, dz = x - (east - origin[0]), z - (origin[1] - north)
    photo_height, photo_width = photograph.shape[:2]
    yaw = (np.arctan2(dx, -dz) - math.radians(heading)) / (2 * math.pi)
    sample_x = np.broadcast_to(((yaw + .5) % 1) * (photo_width - 1), (height, width))
    sample_y = (np.arctan2(altitude - (base + v[:, None] * wall_height),
                           np.hypot(dx, dz)) / math.pi + .5) * (photo_height - 1)
    rectified = cv2.remap(photograph, sample_x.astype("float32"), sample_y.astype("float32"),
                          cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)
    return Image.fromarray(rectified)


def draw_guides(image, wall, *, above=0.12):
    width, height = (size - 1 for size in image.size)
    x = lambda u: (u + .10) * width / 1.20
    y = lambda v: (1.0 + above - v) * height / (1.1 + above)
    base_m = min(wall["base_m"])
    span_m = wall["roof_m"] - base_m
    base = [(value - base_m) / span_m for value in wall["base_m"]]
    draw = ImageDraw.Draw(image)
    draw.line([(x(0), y(base[0])), (x(0), y(1)), (x(1), y(1)), (x(1), y(base[1])),
               (x(0), y(base[0]))], fill="#68efcb", width=2)
    for tenth in range(11):
        at = x(tenth / 10)
        draw.line((at, y(1), at, y(1) - 7), fill="#68efcb", width=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wall-id", action="append", default=[])
    parser.add_argument("--views", type=int, default=3)
    parser.add_argument("--above", type=float, default=0.12,
                        help="Fraction of the wall height to show above the GIS roof (0 to 1).")
    args = parser.parse_args()
    if not 0 <= args.above <= 1:
        parser.error("--above must be between 0 and 1.")
    coverage = common.read(REPORTS / "active-corridor-coverage.json")
    extension = common.read(REPORTS / "active-corridor-expanded-candidates.json")
    manifest_file = ROOT / coverage["active_manifest"]
    snapshot = common.sha(manifest_file)
    if snapshot != coverage["active_manifest_sha256"] or snapshot != extension["active_manifest_sha256"]:
        raise ValueError("Rebuild the corridor inventory and candidate search for the active GIS manifest.")
    manifest = common.read(manifest_file)
    grid = manifest["heightmap"]
    height_file = checked_file(manifest_file.parent, manifest, grid["raw_little_endian_uint16"])
    terrain = Terrain(grid, np.fromfile(height_file, dtype="<u2").reshape(grid["size_px"][::-1]), np)
    project = Transformer.from_pipeline(manifest["source_projection"])
    metadata = {str(item["id"]): item for item in common.read(OUT / "mapillary-cache/metadata.json")["panos"]}
    matches = {row["wall_id"]: row["new_distinct_candidates"] for row in extension["walls"]}
    selected = set(args.wall_id)
    out = REPORTS / "projected-evidence"
    if selected:
        missing = selected - {wall["wall_id"] for wall in coverage["wall_records"]}
        if missing:
            parser.error("Unknown wall IDs: " + ", ".join(sorted(missing)))
        selection_key = hashlib.sha256(repr((sorted(selected), args.above)).encode()).hexdigest()[:12]
        out = out / "focused" / selection_key
    out.mkdir(parents=True, exist_ok=True)
    rows = []
    for wall in coverage["wall_records"]:
        wall_id = wall["wall_id"]
        if selected and wall_id not in selected:
            continue
        if not selected and wall["photo_guided_profile_present"]:
            continue
        candidates = wall["candidate_image_ids"] + [
            item["image_id"] for item in matches.get(wall["candidate_wall_id"], [])]
        available = verified_cache_images(list(dict.fromkeys(candidates)))
        slug = wall_id.replace("/", "-")
        cards, captures, items, errors = [], set(), [], []
        for image_id, path in available.items():
            pano = metadata.get(image_id)
            if not pano or not (pano.get("computed_geometry") or pano.get("geometry")):
                continue
            capture = pano.get("captured_at") if pano.get("captured_at") else image_id
            if capture in captures:
                continue
            try:
                with Image.open(path) as image:
                    projected = elevation(wall, pano, np.asarray(image.convert("RGB")), project,
                                          manifest["origin_grid_m_en"], terrain, above=args.above)
            except (KeyError, OSError, ValueError, cv2.error) as error:
                errors.append({"image_id": image_id, "error": str(error)})
                continue
            captures.add(capture)
            name = f"{slug}-{image_id}.jpg"
            projected.save(out / name, quality=93)
            draw_guides(projected, wall, above=args.above)
            card = Image.new("RGB", (420, 226), "#202328")
            card.paste(ImageOps.contain(projected, (410, 198)), (4, 3))
            creator = (pano.get("creator") or {}).get("username") or "unknown"
            label = f"Mapillary {image_id} / {creator}"
            ImageDraw.Draw(card).text((5, 205), label[:67], fill="white")
            cards.append(card)
            items.append({"image_id": image_id, "creator": creator, "image": name})
            if len(cards) >= max(1, args.views):
                break
        if cards:
            sheet = Image.new("RGB", (420 * len(cards), 249), "#202328")
            label = f"{wall['address'] or wall['street']} | {wall_id} | {wall['wall_length_m']:.1f} m"
            ImageDraw.Draw(sheet).text((5, 5), label, fill="white")
            for column, card in enumerate(cards):
                sheet.paste(card, (420 * column, 23))
            sheet.save(out / f"{slug}.jpg", quality=93)
        rows.append({"wall_id": wall_id, "views": items, "errors": errors,
                     "contact_sheet": f"{slug}.jpg" if cards else None})
    summary = {"active_manifest_sha256": snapshot, "walls": rows, "above_roof_fraction": args.above,
               "method": "Panorama compass and GIS wall plane. Green boundary is the GIS shell. Pose is approximate."}
    common.write(out / "index.json", summary)
    print(f"{len(rows)} walls, {sum(bool(row['views']) for row in rows)} with projected views: {out}")


if __name__ == "__main__":
    main()
