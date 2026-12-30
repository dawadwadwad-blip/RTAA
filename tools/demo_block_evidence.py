"""Build offline, attributed Mapillary evidence sheets for a selector packet.

Usage: python tools/demo_block_evidence.py --prepare or --packet PATH
Only already cached panorama JPEGs are read. No network access is used.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Geod

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/whole-neighborhood-facades"
MATCHES_PATH = OUT / "mapillary-matches.json"
METADATA_PATH = OUT / "mapillary-cache/metadata.json"
EVIDENCE_DIR = OUT / "demo-block/evidence"
PERSPECTIVE = ROOT / "outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py"
GEOD = Geod(ellps="WGS84")


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def date_ms(value):
    if not value:
        return "date unknown"
    try:
        return datetime.fromtimestamp(float(value) / 1000, timezone.utc).strftime("%Y-%m-%d")
    except (ValueError, TypeError, OverflowError):
        return str(value)


def candidate_key(building_id, wall_id):
    return str(building_id), str(wall_id)


def camera_coordinates(meta):
    geometry = meta.get("computed_geometry") or meta.get("geometry") or {}
    return geometry.get("coordinates")


def compact_wall_label(building_id, wall_id):
    building = str(building_id).rsplit("/", 1)[-1]
    edge = str(wall_id).rsplit("/", 1)[-1]
    return f"OSM {building} · {edge}"


def load_renderer():
    from facade_openfacades import module
    return module("demo_block_evidence_perspective", PERSPECTIVE).get_perspective


def load_cache(image_ids):
    metadata = read(METADATA_PATH)
    by_id = {str(row.get("id")): row for row in metadata.get("panos", [])}
    images = {}
    for folder in (OUT / "mapillary-cache/panos", ROOT / "outputs/facades/church_hill/lab/cache/panos"):
        if folder.is_dir():
            for image_id in sorted(image_ids - images.keys()):
                if image_id.isascii() and image_id.isdigit():
                    image = folder / f"{image_id}.jpg"
                    sidecar = image.with_suffix(image.suffix + ".sha256")
                    if not image.is_file() or not sidecar.is_file():
                        continue
                    expected = sidecar.read_text(encoding="utf-8").strip()
                    digest = hashlib.sha256(image.read_bytes()).hexdigest()
                    if expected.lower() == digest.lower():
                        images[image.stem] = image
    return by_id, images


def evidence_views(match, metadata, images, packet_image_ids):
    if not match:
        return [], "no compound-key match in mapillary-matches.json"
    options = []
    seen = set()
    candidates = [("best", match.get("best")), *(('alternate', row) for row in match.get("alternates", []))]
    candidate_ids = {str(row.get("image_id", "")) for _, row in candidates if row}
    if not (packet_image_ids & candidate_ids):
        return [], "no candidate image ID is authorized by the selector packet"
    cache_failures = []
    # The selector packet is the authority on which candidate IDs may be shown.
    for label, row in candidates:
        if not row:
            continue
        pid = str(row.get("image_id", ""))
        if pid not in packet_image_ids:
            continue
        if not pid or pid in seen:
            continue
        seen.add(pid)
        path = images.get(pid)
        if path is None:
            cache_failures.append(pid)
            continue
        options.append((label, row, metadata.get(pid, {}), path))
    if not options:
        return [], "packet-authorized candidate JPEGs are absent or failed SHA-256 verification: " + ", ".join(cache_failures)
    return options, None


def render_tile(get_perspective, building_id, wall_id, label, row, meta, path, detail_path=None):
    w, h = 380, 265
    tile = Image.new("RGB", (w, h), "#202328")
    draw = ImageDraw.Draw(tile)
    pid = str(row["image_id"])
    try:
        with Image.open(path) as src:
            raw = src.convert("RGB")
            actual_width, actual_height = raw.size
            bearing = float(row.get("target_bearing_deg", 0.0))
            heading = float(meta.get("computed_compass_angle") or meta.get("compass_angle") or 0.0)
            span = float(row.get("wall_span_deg", 65.0))
            fov = min(125.0, max(30.0, span * 1.24))
            # Existing project renderer consumes the full cached panorama, not a resized proxy.
            scale = 3 if detail_path else 1
            crop = get_perspective(np.asarray(raw), fov, bearing - heading, 5.0, 194 * scale, 372 * scale)
            crop = crop if isinstance(crop, Image.Image) else Image.fromarray(crop)
            crop = crop.convert("RGB")
            if detail_path:
                crop.save(detail_path, quality=94)
            crop = ImageOps.contain(crop, (372, 194))
            tile.paste(crop, (4, 4))
    except (OSError, ValueError) as exc:
        raise RuntimeError(f"Mapillary image {pid} at {path} could not be decoded: {exc}") from exc
    draw.text((6, 202), f"{label.upper()}  Mapillary {pid}", fill="white")
    creator = (meta.get("creator") or {}).get("username") or "creator unknown"
    attribution = f"© Mapillary · {creator} · {date_ms(meta.get('captured_at') or row.get('captured_at'))}"
    draw.text((6, 220), attribution[:59], fill="#c3d7cf")
    detail = f"{actual_width or '?'}x{actual_height or '?'} px · {row.get('distance_m', '?')} m · q={row.get('quality_score', '?')}"
    draw.text((6, 239), detail, fill="#b8bec8")
    draw.text((6, 252), f"{span:.1f}° estimated span · {compact_wall_label(building_id, wall_id)}"[:62], fill="#b8bec8")
    return tile, attribution, [actual_width, actual_height] if actual_width else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--packet", type=Path, help="Selected block packet JSON with a walls array")
    source.add_argument("--prepare", action="store_true", help="Select the playable East Main block and render its cached evidence")
    parser.add_argument("--wall-id", action="append", default=[],
                        help="With --packet, render just these wall IDs and save larger perspective crops in a separate folder")
    parser.add_argument("--candidate-extension", type=Path,
                        help="Optional offline report of extra per-wall Mapillary candidates to inspect")
    parser.add_argument("--candidate-limit", type=int, default=3,
                        help="Maximum extended candidates per wall to include (default: 3)")
    args = parser.parse_args()
    if args.prepare and args.wall_id:
        parser.error("--wall-id needs an existing --packet")
    packet_path = args.packet
    if args.prepare:
        from select_demo_facade_block import OUT as BLOCK_DIR, main as select_block
        select_block()
        packet_path = BLOCK_DIR / "packet.json"
    packet = read(packet_path)
    walls = packet.get("walls", [])
    if not isinstance(walls, list):
        raise SystemExit("packet.walls must be an array")
    output = EVIDENCE_DIR
    if args.wall_id:
        selected = set(args.wall_id)
        missing = selected - {str(row.get("wall_id")) for row in walls}
        if missing:
            parser.error("wall IDs absent from packet: " + ", ".join(sorted(missing)))
        walls = [row for row in walls if str(row.get("wall_id")) in selected]
        scope = json.dumps([str(packet_path.resolve()), sorted(selected)])
        output = EVIDENCE_DIR / "focused" / hashlib.sha256(scope.encode("utf-8")).hexdigest()[:12]
    matches_doc = read(MATCHES_PATH)
    matches = {candidate_key(row.get("building_id"), row.get("wall_id")): row
               for row in matches_doc.get("matches", [])}
    extension_by_key = {}
    if args.candidate_extension:
        extension = read(args.candidate_extension)
        for extended in extension.get("walls", []):
            key = candidate_key(extended.get("building_id"), extended.get("wall_id"))
            match = matches.get(key)
            if not match:
                continue
            extension_by_key[key] = extended
            match["alternates"] = [*match.get("alternates", []),
                                   *extended.get("new_distinct_candidates", [])[:max(0, args.candidate_limit)]]
    wanted_ids = {str(pid) for item in walls for pid in item.get("matched_image_ids", [])}
    for item in walls:
        key = candidate_key(item.get("building_id"), item.get("wall_id"))
        extended = extension_by_key.get(key, {})
        wanted_ids.update(str(candidate.get("image_id"))
                          for candidate in extended.get("new_distinct_candidates", [])[:max(0, args.candidate_limit)])
    metadata, images = load_cache(wanted_ids)
    renderer = load_renderer()
    output.mkdir(parents=True, exist_ok=True)
    index = {"schema": "rva-demo-block-wall-evidence/1",
             "packet": str(packet_path.resolve()),
             "packet_sha256": hashlib.sha256(packet_path.read_bytes()).hexdigest(),
             "source": "cached Mapillary panoramas; offline rendering only",
             "walls": {}}
    cards = []
    for item in walls:
        bid, wid = str(item.get("building_id", "")), str(item.get("wall_id", ""))
        key = f"{bid}|{wid}"
        match = matches.get((bid, wid))
        packet_image_ids = {str(pid) for pid in item.get("matched_image_ids", [])}
        packet_image_ids.update(str(candidate.get("image_id"))
                                for candidate in extension_by_key.get((bid, wid), {}).get("new_distinct_candidates", [])[:max(0, args.candidate_limit)])
        views, fallback = evidence_views(match, metadata, images, packet_image_ids)
        render_errors = []
        row = {"building_id": bid, "wall_id": wid, "match_status": match.get("match_status") if match else None,
               "source": "Mapillary" if views else None, "views": [], "fallback": fallback,
               "approximate_wall_endpoints_available": False,
               "packet_matched_image_ids": sorted(packet_image_ids),
               "packet_fallback": bool(item.get("fallback", False)), "render_errors": render_errors}
        if match:
            row["candidate_evidence"] = {"best": match.get("best"), "alternates": match.get("alternates", [])}
        for label, candidate, meta, path in views:
            detail_path = None
            if args.wall_id:
                wall_slug = hashlib.sha256(key.encode("utf-8")).hexdigest()[:12]
                detail_path = output / f"{wall_slug}-{candidate['image_id']}.jpg"
            try:
                tile, attribution, dimensions = render_tile(renderer, bid, wid, label, candidate, meta, path, detail_path)
            except (OSError, ValueError, RuntimeError, TypeError) as exc:
                render_errors.append({"image_id": str(candidate.get("image_id")), "error": str(exc)})
                continue
            sequence = candidate.get("sequence")
            primary = row["views"][0] if row["views"] else None
            if primary is None:
                sequence_relation = "first_view"
            elif not sequence or not primary["sequence"]:
                sequence_relation = "unknown"
            elif sequence == primary["sequence"]:
                sequence_relation = "same_sequence"
            else:
                sequence_relation = "different_sequence"
            camera_distance_m = None
            same_capture_nearby = False
            if primary is not None:
                current_coords = camera_coordinates(meta)
                primary_meta = metadata.get(primary["image_id"], {})
                primary_coords = camera_coordinates(primary_meta)
                if current_coords and primary_coords:
                    camera_distance_m = round(GEOD.inv(*primary_coords[:2], *current_coords[:2])[2], 2)
                    capture_time = meta.get("captured_at")
                    same_capture_nearby = bool(
                        camera_distance_m <= 0.5 and capture_time
                        and capture_time == primary_meta.get("captured_at")
                    )
            row["views"].append({"role": label, "image_id": str(candidate["image_id"]),
                                 "cached_image": str(path.resolve()), "dimensions_px": dimensions,
                                 "source_url": f"https://www.mapillary.com/app/?pKey={candidate['image_id']}",
                                 "attribution": attribution, "distance_m": candidate.get("distance_m"),
                                 "quality_score": candidate.get("quality_score"),
                                 "sequence": sequence,
                                 "sequence_relation": sequence_relation,
                                 "camera_distance_from_first_view_m": camera_distance_m,
                                 "same_capture_time_within_half_meter": same_capture_nearby,
                                 "captured_at": date_ms(meta.get("captured_at") or candidate.get("captured_at")),
                                 "approximate_wall_span_deg": candidate.get("wall_span_deg"),
                                 "approximate_target_bearing_deg": candidate.get("target_bearing_deg")})
            if detail_path:
                row["views"][-1]["perspective_crop"] = detail_path.name
            cards.append((key, tile))
        row["source"] = "Mapillary" if row["views"] else None
        if match and not row["views"]:
            if render_errors:
                row["fallback"] = "no candidate preview rendered; inspect render_errors"
            elif fallback is None:
                row["fallback"] = "all packet-authorized candidates are absent or lack a valid local checksum"
        if not row["views"]:
            tile = Image.new("RGB", (380, 265), "#202328")
            draw = ImageDraw.Draw(tile)
            draw.text((8, 10), compact_wall_label(bid, wid), fill="white")
            draw.text((8, 40), "No cached candidate view", fill="#ffd166")
            draw.text((8, 62), (row["fallback"] or "No source match")[:58], fill="#c3d7cf")
            cards.append((key, tile))
        index["walls"][key] = row
    # Fixed compact tiles, paged at 20; fallback walls receive explicit labeled cards.
    cols, per_page, cw, ch = 4, 20, 380, 265
    pages = []
    for page, start in enumerate(range(0, len(cards), per_page), 1):
        subset = cards[start:start + per_page]
        rows = (len(subset) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * cw, rows * ch), "#202328")
        for i, (key, tile) in enumerate(subset):
            if tile.getbbox() is None:
                d = ImageDraw.Draw(tile); d.text((10, 10), key, fill="white"); d.text((10, 42), "No cached match evidence", fill="#ffcc66")
            sheet.paste(tile, ((i % cols) * cw, (i // cols) * ch))
        name = f"contact-sheet-{page:02d}.jpg"
        sheet.save(output / name, quality=92)
        pages.append(name)
    index["contact_sheets"] = pages
    index["rendered_views"] = sum(len(row["views"]) for row in index["walls"].values())
    write_json(output / "index.json", index)
    print(json.dumps({"walls": len(walls), "walls_with_cached_views": sum(bool(v["views"]) for v in index["walls"].values()),
                      "rendered_views": index["rendered_views"], "contact_sheets": len(pages),
                      "output": str(output)}, indent=2))


if __name__ == "__main__":
    main()
