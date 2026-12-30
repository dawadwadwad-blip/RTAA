"""Prepare offline block review cards and compile reviewed edits for Blender."""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import math
from pathlib import Path
from time import perf_counter

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer

from tools import build_richmond_facades as builder
from tools.facade_pilot import common
from tools.demo_block_evidence import (
    MATCHES_PATH, OUT, camera_coordinates, date_ms, load_cache, load_renderer,
)
from tools.review_facade_batch import image_points

OUTPUT = OUT / "block-review"
GEOMETRY_KEYS = ("wall_a_xz", "wall_b_xz", "outward_xz")
FRACTION_KEYS = ("left", "bottom", "width", "height")


def wall_key(wall_id):
    # The original inventory omits part 0. Keep IDs for other parts distinct.
    return wall_id.replace("/part/0/ring/", "/ring/")


def matched_candidates(row, matches, expanded):
    source = expanded.get(wall_key(row["wall_id"]))
    match = matches.get(wall_key(row["wall_id"]))
    if not source or not match or not all(
        math.dist(row[k], source[k]) < .05 for k in GEOMETRY_KEYS
    ):
        return []
    return [view for view in [match["best"], *match["alternates"]]
            if view["distance_m"] <= 35 and view["frontality"] >= .55
            and view["estimated_pixels_per_m"] >= 12]


def draft_openings(profile):
    width = profile["wall_length_m"]
    elevation = profile["roof_m"] - sum(profile["base_m"]) / 2
    return {
        f"{op['kind']}-{index:02d}": {
            "kind": op["kind"],
            "bounds_fraction": dict(zip(FRACTION_KEYS, [
                round(op["u_m"] / width, 5), round(op["v_m"] / elevation, 5),
                round(op["w_m"] / width, 5), round(op["h_m"] / elevation, 5),
            ])),
        } for index, op in enumerate(profile["openings"], 1)
    }


def make_draft(profile):
    return {**{k: profile[k] for k in (
        "wall_id", "building_id", "address", "wall_length_m", "base_m", "roof_m",
        "family", "finish", "side", *GEOMETRY_KEYS,
    )}, "openings": draft_openings(profile)}


def draw_draft(draft, size):
    image = Image.new("RGB", size, "#20252a")
    draw = ImageDraw.Draw(image)
    width, height = size
    wall_height = draft["roof_m"] - sum(draft["base_m"]) / 2
    wall_width = draft["wall_length_m"]
    scale = min((width - 60) / wall_width, (height - 55) / wall_height)
    x = (width - scale * wall_width) / 2
    y = (height + scale * wall_height) / 2 - 7
    draw.rectangle((x, y-scale*wall_height, x+scale*wall_width, y), fill=draft["finish"], outline="white")
    for name, opening in draft["openings"].items():
        u, v, w, h = (opening["bounds_fraction"][k] for k in FRACTION_KEYS)
        a, b = x + u*wall_width*scale, y - v*wall_height*scale
        right, top = a + w*wall_width*scale, b - h*wall_height*scale
        draw.rectangle((a, top, right, b), fill="#334a60", outline="white")
        draw.text(((a+right)/2, top-2), name, anchor="ms", fill="white", stroke_width=2, stroke_fill="#20252a")
    draw.text((x, y+7), "A (u=0)", fill="white")
    draw.text((x+wall_width*scale, y+7), "B (u=1)", anchor="ra", fill="white")
    return image


def make_card(renderer, raw, view, meta, draft, to_local):
    coords = camera_coordinates(meta)
    x, z = to_local(*coords[:2])
    a, b = draft["wall_a_xz"], draft["wall_b_xz"]
    y_a, y_b = draft["base_m"]
    roof = draft["roof_m"]
    assumed_camera_y = (y_a+y_b)/2 + 1.7
    bearing = view["target_bearing_deg"]
    heading = float(meta.get("computed_compass_angle") or meta.get("compass_angle") or 0)
    distance = max(1, view["distance_m"])
    pitch = math.degrees(math.atan2((max(y_a,y_b)+roof)/2-assumed_camera_y, distance))
    corners = [(a[0], y_a, a[1]), (a[0], roof, a[1]), (b[0], roof, b[1]), (b[0], y_b, b[1])]
    size = (640, 420)
    close = max(28, view["wall_span_deg"] * 1.35)
    # The horizontal FOV must leave enough vertical room for the complete wall.
    half_vertical = max(abs(math.degrees(math.atan2(y-assumed_camera_y, math.hypot(px-x, pz-z)))-pitch)
                        for px, y, pz in corners)
    full_height_fov = math.degrees(2 * math.atan(math.tan(math.radians(min(half_vertical+4, 70))) * size[0]/size[1]))
    close = min(120, max(close, full_height_fov))
    wide = min(148, max(48, close + 18))
    context = renderer(raw, wide, bearing-heading, pitch, size[1], size[0]).convert("RGB")
    detail = renderer(raw, close, bearing-heading, pitch, size[1], size[0]).convert("RGB")
    points = image_points(corners, (x, assumed_camera_y, z), bearing, wide, size, pitch_deg=pitch)
    if points and any(0 <= px < size[0] and 0 <= py < size[1] for px, py in points):
        mark = ImageDraw.Draw(context)
        outline = [tuple(point) for point in points]
        mark.line(outline + outline[:1], fill="#ffd84b", width=3)
        for label, point in zip(("A", "B"), (outline[0], outline[-1])):
            mark.text(point, label, fill="#ffd84b", stroke_width=2, stroke_fill="#20252a")
    else:
        points = None
    attribution = f"Mapillary / {(meta.get('creator') or {}).get('username', 'unknown')} / {date_ms(meta.get('captured_at'))}"
    card = Image.new("RGB", (size[0]*2, 2*size[1]+75), "#20252a")
    label = ImageDraw.Draw(card)
    label.text((12, 8), f"{draft['address'] or draft['building_id']} | {draft['wall_id']}", fill="white")
    for x0, title, photo in ((0, "Context / approximate GIS outline", context), (size[0], "Close view", detail)):
        label.text((x0+10, 28), title, fill="white")
        card.paste(photo, (x0, 49))
    label.text((10, size[1]+55), "Procedural draft / face the wall to read A to B", fill="white")
    card.paste(draw_draft(draft, size), (0, size[1]+73))
    note_x = size[0]+24
    for idx, line in enumerate((attribution, f"Image {view['image_id']}",
                                f"GIS width {draft['wall_length_m']:.2f} m / {draft['family']}",
                                "Use the surroundings to verify the wall.",
                                "Record only visible corrections and uncertainties.")):
        label.text((note_x, size[1]+95+24*idx), line, fill="white")
    return card, attribution, points


def prepare(args):
    start = perf_counter()
    snapshot, buildings, blocks, registered, _, _ = builder.design(args.area)
    rows, _ = builder.inventory(buildings.values(), blocks, {args.street.casefold()} if args.street else set(),
                                check_sightlines=args.area == "shockoe_bottom")
    existing = builder.load_visual_observations()
    authored = common.read(builder.PROJECT/"tools/facade_opening_profiles.json")
    match_report = common.read(MATCHES_PATH)
    expanded_gis = common.ROOT/"outputs/rva_gis_neighborhoods"
    expanded_build = common.ROOT/"outputs/rva_gis_neighborhoods_build"
    if (match_report["source_snapshot"] != common.read(OUT/"manifest.json")["snapshot"]
            or match_report["source_snapshot"] != common.read(expanded_build/"streets.json")["snapshot_sha256"]):
        raise ValueError("Refresh the Mapillary matches for the current expanded inventory.")
    matches = {wall_key(m["wall_id"]): m for m in match_report["matches"]}
    expanded = {wall_key(row["wall_id"]): row for row in common.read(OUT/"profiles.json")}
    original = common.read(common.ROOT/"outputs/rva_gis/rva_gis_manifest.json")
    other = common.read(expanded_gis/"rva_gis_manifest.json")
    for key in ("horizontal_epsg", "origin_grid_m_en"):
        if original[key] != other[key]:
            raise ValueError(f"GIS reference frames differ at {key}.")
    transform = Transformer.from_crs(4326, original["horizontal_epsg"], always_xy=True)
    east, north = original["origin_grid_m_en"]

    def to_local(lon, lat):
        e, n = transform.transform(lon, lat)
        return e-east, north-n

    limits = common.read(builder.CONFIG)["quality"]
    scoped = []
    candidates = {}
    for row in rows:
        wid = row["wall_id"]
        if (args.block and row["block"] != args.block) or (args.side and row["side"] != args.side):
            continue
        if wid in existing or wid in registered or wid in authored:
            continue
        detail = builder.make_profile(row, buildings[row["building_id"]], None, limits)
        if args.area == "shockoe_bottom":
            detail, _ = builder.shockoe_facade_inventory.design_frontage(detail)
            if detail is None or detail["evidence"] == "historic_survey":
                continue
        scoped.append(detail)
        candidates[wid] = matched_candidates(row, matches, expanded)
    metadata, files = load_cache({str(v["image_id"]) for options in candidates.values() for v in options})
    selected = {}
    for wid, options in candidates.items():
        for view in options:
            pid = str(view["image_id"])
            if pid in files and camera_coordinates(metadata.get(pid, {})):
                selected[wid] = view
                break
    counts = Counter(row["block"] for row in scoped if row["wall_id"] in selected)
    if not counts:
        raise ValueError("No editable walls in scope have verified cached imagery and matching GIS endpoints.")
    wall_block = min(counts, key=lambda block: (-counts[block], block))
    on_block = [row for row in scoped if row["block"] == wall_block]
    chosen = [row for row in on_block if row["wall_id"] in selected][:args.limit]
    packet_id = builder.key([snapshot, wall_block, [
        [make_draft(row), selected[row["wall_id"]],
         files[str(selected[row["wall_id"]]["image_id"])].with_suffix(".jpg.sha256").read_text()]
        for row in chosen
    ]])[:12]
    out = args.output or OUTPUT / packet_id
    edits_path = out/"edits.json"
    if edits_path.is_file() and common.read(edits_path)["packet_id"] != packet_id:
        raise ValueError(f"{out} already contains edits for another packet. Use a new output folder.")
    out.mkdir(parents=True, exist_ok=True)
    renderer = load_renderer()
    by_photo = defaultdict(list)
    for row in chosen:
        by_photo[str(selected[row["wall_id"]]["image_id"])].append(row)
    drafts = {}
    for pid, walls in by_photo.items():
        # Decode the panorama once when it covers several walls.
        with Image.open(files[pid]) as image:
            raw = np.asarray(image.convert("RGB"))
        for row in walls:
            draft = make_draft(row)
            wid = row["wall_id"]
            card, attribution, outline = make_card(renderer, raw, selected[wid], metadata[pid], draft, to_local)
            filename = builder.key(wid)[:12] + ".jpg"
            card.save(out/filename, quality=91)
            drafts[wid] = {**draft, "card": filename, "image_id": pid, "attribution": attribution,
                           "approximate_outline_px": outline}
    card_size = (500, 357)
    sheet = Image.new("RGB", (2*card_size[0], card_size[1]*math.ceil(len(drafts)/2)), "#20252a")
    for index, wall in enumerate(drafts.values()):
        with Image.open(out/wall["card"]) as card:
            sheet.paste(ImageOps.contain(card, card_size), (index%2*card_size[0], index//2*card_size[1]))
    sheet.save(out/"contact-sheet.jpg", quality=90)
    packet = {"schema": "rva-facade-block-review/1", "snapshot": snapshot, "area": args.area,
              "block": wall_block, "packet_id": packet_id, "walls": drafts,
              "eligible_walls": len(on_block), "candidate_walls": counts[wall_block],
              "no_cached_match": [row["wall_id"] for row in on_block if row["wall_id"] not in selected],
              "unique_panoramas": len(by_photo), "prepare_seconds": round(perf_counter()-start, 2),
              "pose_limit": "Approximate A/B projection using mapped camera position, compass heading and assumed eye height."}
    common.write(out/"packet.json", packet)
    if not edits_path.is_file():
        common.write(edits_path, {"packet_id": packet_id, "walls": {
            wid: {"status": "pending", "keep": [], "add": [], "notes": []} for wid in drafts
        }})
    print(f"{out} | {len(drafts)} cards, {len(by_photo)} cached panoramas, {packet['prepare_seconds']} s")


def compile_edits(packet_path, edits_path):
    packet, edits = common.read(packet_path), common.read(edits_path)
    if packet.get("schema") != "rva-facade-block-review/1" or edits["packet_id"] != packet["packet_id"]:
        raise ValueError("Edits must refer to the matching block packet.")
    if packet["snapshot"] != common.sha(common.ROOT/"outputs/rva_gis/rva_gis_manifest.json"):
        raise ValueError("The block packet was made against a different playable GIS snapshot.")
    result = {}
    for wid, edit in edits["walls"].items():
        wall = packet["walls"][wid]
        if edit["status"] in ("pending", "hold"):
            continue
        if edit["status"] != "confirmed":
            raise ValueError(f"Unknown review status for {wid}.")
        openings = [wall["openings"][name] for name in dict.fromkeys(edit["keep"])] + edit["add"]
        height = wall["roof_m"] - sum(wall["base_m"]) / 2
        width = wall["wall_length_m"]
        for opening in openings:
            u, v, w, h = (opening["bounds_fraction"][k] for k in FRACTION_KEYS)
            if opening["kind"] not in {"window", "door", "display"} or not builder.valid_opening(
                {"u_m": round(u*width, 3), "v_m": round(v*height, 3),
                 "w_m": round(w*width, 3), "h_m": round(h*height, 3)}, wall
            ):
                raise ValueError(f"Opening outside the GIS wall or unknown kind for {wid}: {opening}")
        if not openings:
            raise ValueError(f"Confirmed wall needs at least one reviewed opening: {wid}")
        fill_openings = edit.get("fill_unobserved_openings", True)
        if not isinstance(fill_openings, bool):
            raise ValueError(f"fill_unobserved_openings must be true or false: {wid}")
        result[wid] = {
            "status": "reviewed", "wall_identity": "confirmed", "image_ids": [wall["image_id"]],
            "attribution": wall["attribution"], "family": edit.get("family", wall["family"]),
            "finish_hex": edit.get("finish_hex", wall["finish"]),
            "replace_procedural_openings": edit.get("complete_layout") is True or not fill_openings,
            "review_flags": edit["notes"], "openings": openings,
            **{k: edit[k] for k in ("cornice", "window_head", "wall_surface") if k in edit},
        }
        if not fill_openings:
            result[wid]["layout_coverage"] = "complete" if edit.get("complete_layout") is True else "partial"
    output = edits_path.with_name(f"{edits_path.stem}-observations.json")
    common.write(output, {"schema": "rva-facade-visual-observations/1", "walls": result})
    print(f"{output} | {len(result)} reviewed walls")
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    collect = sub.add_parser("prepare")
    collect.add_argument("--area", choices=("church_hill", "shockoe_bottom"), default="church_hill")
    collect.add_argument("--street")
    collect.add_argument("--block", help="Exact block ID, or omit to pick the best cached coverage in scope")
    collect.add_argument("--side", choices=("left", "right"))
    collect.add_argument("--limit", type=int, choices=range(1, 11), default=10)
    collect.add_argument("--output", type=Path)
    compile_command = sub.add_parser("compile")
    compile_command.add_argument("packet", type=Path)
    compile_command.add_argument("edits", type=Path)
    args = parser.parse_args()
    if args.command == "prepare":
        prepare(args)
    else:
        compile_edits(args.packet, args.edits)


if __name__ == "__main__":
    main()
