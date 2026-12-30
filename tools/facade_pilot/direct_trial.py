"""Direct photo-to-elevation trial for 200 North 21st Street.

This is deliberately a shortcut, not a new rectification stage: the visible
front-on source crop and one oblique crop are read directly, the wall width and
ground are anchored to the locked GIS, and the clean elevation is drawn from
wall-local measurements read from those crops.  No rectified panel, mask or
multi-view fusion is used.

    python -m tools.facade_pilot.direct_trial build
    python -m tools.facade_pilot.direct_trial contact

Outputs live beside, never inside, the baseline pilot evidence folder:
``outputs/freebuff-facade-direct-trial``.
"""
from __future__ import annotations

import json
import math
import random
import struct
from pathlib import Path

from PIL import Image, ImageDraw

from . import common
from .profile import _font

OUT = common.ROOT / "outputs/freebuff-facade-direct-trial"
ASSETS = common.ROOT / "godot/station_trial/assets/facade_pilot_direct"
ADDRESS = "200 North 21st Street"
WALL_ID = "osm/way/371544518/ring/0/edge/2"
FRONT_PANO = "1583329482276322"
OBLIQUE_PANO = "1085720859260273"
SCHEMA = "rva-facade-pilot/direct-trial/1"

# Pixel anchors are read from a plain crop of the original 11k x 5.5k street
# panorama, not from the registered/rectified texture and not from a generated
# elevation.  The crop is resized only; it is never warped.
SOURCE_SIZE = (800, 547)
SOURCE_CROP_SIZE = (1900, 1300)
RAW_PANOS = {
    FRONT_PANO: "outputs/facades/church_hill/lab/cache/panos/1583329482276322.jpg",
    OBLIQUE_PANO: "outputs/facades/church_hill/lab/cache/panos/1085720859260273.jpg",
}
CROP_BOXES = {
    FRONT_PANO: (7350, 1980, 9250, 3280),
    OBLIQUE_PANO: (6400, 2050, 8300, 3350),
}
WALL_PX = (155, 782)
GROUND_PX = 500
EAVE_PX = 239
TOP_PX = 74
OPENING_PX = {
    "window_01": (247, 323, 379, 390),
    "door_01": (438, 330, 522, 499),
    "window_02": (588, 346, 716, 407),
}

SHINGLE_COLORS = ("#7d7466", "#8a8172", "#6f675b", "#948a7b")
TRIM = "#eee3d1"
BRICK = "#b47c63"
GLASS = "#46565d"
DOOR = "#18211e"
INK = "#302c2a"
PAPER = "#f4efe4"


def _profile():
    profiles = common.read(common.OUT / "profiles.json")["profiles"]
    profile = next((item for item in profiles if item["wall_id"] == WALL_ID), None)
    if profile is None or profile["address"] != ADDRESS:
        raise SystemExit("direct trial: address/wall-id check failed")
    if profile["side"] != "left" or profile["status"] != "supported":
        raise SystemExit("direct trial: 200 N 21st is not the supported left sample")
    return profile


def _inventory_row():
    inventory = common.read(common.OUT / "inventory.json")
    row = next((item for item in inventory["inventory"] if item["wall_id"] == WALL_ID), None)
    if row is None or row["address"] != ADDRESS:
        raise SystemExit("direct trial: inventory address/wall-id check failed")
    return row


def _source(profile, pano):
    for view in profile["source"]["views"]:
        if view["pano_id"] == pano:
            path = common.ROOT / RAW_PANOS[pano]
            if not path.is_file():
                raise SystemExit("direct trial: original panorama missing: " + str(path))
            with Image.open(path) as image:
                if image.size != (11000, 5500):
                    raise SystemExit("direct trial: unexpected original panorama size %s; flagging for review"
                                     % (image.size,))
            return view, path
    raise SystemExit("direct trial: pano %s is not a registered view for the wall" % pano)


def _source_crop(source):
    """Return the declared raw-panorama crop at the delivered review size."""
    raw = common.ROOT / source["raw_pano"]
    with Image.open(raw) as image:
        crop = image.crop(tuple(source["crop_box_px"]))
    if crop.size != tuple(source["crop_source_size_px"]):
        raise SystemExit("direct trial: source crop box does not match its declared size")
    return crop.resize(tuple(source["crop_output_size_px"]), Image.LANCZOS).convert("RGB")


def _build_model():
    profile = _profile()
    row = _inventory_row()
    front, front_path = _source(profile, FRONT_PANO)
    oblique, oblique_path = _source(profile, OBLIQUE_PANO)
    dimensions = profile["dimensions"]
    length = float(dimensions["length_m"])
    base_a, base_b = (float(value) for value in dimensions["base_m"])
    roof = float(dimensions["roof_m"])
    total = roof - base_a
    wall_px = WALL_PX[1] - WALL_PX[0]
    eave_ratio = (GROUND_PX - EAVE_PX) / float(GROUND_PX - TOP_PX)
    eave = total * eave_ratio
    eave_abs = base_a + eave
    rise = roof - eave_abs
    if not (0.5 < eave_ratio < 0.9) or rise <= 0.5:
        raise SystemExit("direct trial: source roof/eave anchors are implausible; flagging for review")
    grade = base_b - base_a
    scale_x = length / wall_px
    scale_y = eave / (GROUND_PX - EAVE_PX)
    openings = []
    for name, (x0, y0, x1, y1) in OPENING_PX.items():
        u = (x0 - WALL_PX[0]) * scale_x
        width = (x1 - x0) * scale_x
        v_abs = (GROUND_PX - y1) * scale_y
        # The source ground line is nearly level; clamp a door threshold to
        # local grade rather than carrying a negative offset below the wall.
        v = max(0.0, v_abs - grade * u / length)
        height = (y1 - y0) * scale_y
        openings.append({
            "name": name,
            "kind": "door" if name.startswith("door") else "window",
            "presence": "observed",
            "evidence": "estimated",
            "note": "presence/order read from source; dimensions estimated from source pixels",
            "source_box_px": [x0, y0, x1, y1],
            "u_m": round(u, 3),
            "v_m": round(v, 3),
            "w_m": round(width, 3),
            "h_m": round(height, 3),
        })
    door = next(opening for opening in openings if opening["kind"] == "door")
    window_boxes = [opening for opening in openings if opening["kind"] == "window"]
    model = {
        "schema": SCHEMA,
        "mode": "direct_photo_to_elevation",
        "address": ADDRESS,
        "wall_id": WALL_ID,
        "street": profile["street"],
        "side": profile["side"],
        "source": {
            "front": {
                "pano_id": FRONT_PANO,
                "texture": "outputs/freebuff-facade-direct-trial/source-front.png",
                "raw_pano": str(front_path.relative_to(common.ROOT)).replace("\\", "/"),
                "crop_box_px": list(CROP_BOXES[FRONT_PANO]),
                "crop_source_size_px": list(SOURCE_CROP_SIZE),
                "crop_output_size_px": list(SOURCE_SIZE),
                "attribution": front["image"]["attribution"],
                "creator": front["image"]["creator"],
                "captured_at": front["image"]["captured_at"],
                "distance_m": round(float(front["image"]["distance_m"]), 3),
                "incidence_deg": round(float(front["image"]["incidence_deg"]), 3),
                "score": front["score"],
                "role": "front-on crop of the original panorama; panel 1, no rectification",
            },
            "oblique": {
                "pano_id": OBLIQUE_PANO,
                "texture": "outputs/freebuff-facade-direct-trial/source-oblique.png",
                "raw_pano": str(oblique_path.relative_to(common.ROOT)).replace("\\", "/"),
                "crop_box_px": list(CROP_BOXES[OBLIQUE_PANO]),
                "crop_source_size_px": list(SOURCE_CROP_SIZE),
                "crop_output_size_px": list(SOURCE_SIZE),
                "attribution": oblique["image"]["attribution"],
                "creator": oblique["image"]["creator"],
                "captured_at": oblique["image"]["captured_at"],
                "incidence_deg": round(float(oblique["image"]["incidence_deg"]), 3),
                "score": oblique["score"],
                "role": "oblique crop of the original panorama; roof check only, no depth measurement",
            },
            "rectification_used": False,
            "masks_used": False,
            "multi_view_fusion_used": False,
        },
        "gis": {
            "length_m": length,
            "base_m": [base_a, base_b],
            "roof_m": roof,
            "total_height_m": round(total, 3),
            "orientation": profile["orientation"],
            "locked_source": "outputs/freebuff-facade-pilot/profiles.json + area/building GIS",
        },
        "calibration": {
            "source_size_px": list(SOURCE_SIZE),
            "wall_left_px": WALL_PX[0],
            "wall_right_px": WALL_PX[1],
            "ground_px": GROUND_PX,
            "eave_px": EAVE_PX,
            "roof_top_px": TOP_PX,
            "scale_x_m_per_px": round(scale_x, 5),
            "scale_y_m_per_px": round(scale_y, 5),
            "eave_ratio": round(eave_ratio, 4),
            "grade_rise_m": round(grade, 3),
            "note": "width anchored to GIS; ground anchored to GIS; eave and openings read from source pixels and marked estimated",
        },
        "dimensions": {
            "length_m": length,
            "eave_m": round(eave, 3),
            "eave_evidence": "estimated from the visible eave line as a ratio of the GIS total height",
            "roof_m": roof,
            "roof_rise_m": round(rise, 3),
            "roof_depth_m": "unknown",
            "pitch_deg": "unknown",
            "baseline_eave_m": float(dimensions["wall_height_m"]),
            "baseline_difference_m": round(eave - float(dimensions["wall_height_m"]), 3),
        },
        "openings": openings,
        "roof": {
            "surface": "street-facing shingle slope",
            "presence": "observed",
            "depth": "unknown from a front elevation; the GLB recede is a documented visual shell, not a measured roof depth",
            "visual_shell": "the production wall above the eave still exists, so the shingle face is held just in front of it to avoid a blank wall; the recede is visual, not measured",
            "visual_front_depth_m": 1.05,
            "visual_back_depth_m": 0.05,
            "visual_recede_m": 1.00,
            "drawing_overhang_m": 0.18,
            "courses": 16,
            "shingle_width_m": 0.28,
            "color_count": len(SHINGLE_COLORS),
            "shingle_colors": list(SHINGLE_COLORS),
            "relief": "each tab is a thin offset quad with a lower edge riser; staggered courses",
            "chimney": "not visible in either source crop; omitted rather than guessed",
            "ridge": "GIS roof height; rear form unknown",
        },
        "trim": [
            {"name": "eave_fascia", "evidence": "observed", "note": "pale fascia at the shingle base"},
            {"name": "gutter", "evidence": "observed", "note": "dark line at the eave"},
            {"name": "window_trim", "evidence": "observed"},
            {"name": "door_frame", "evidence": "observed"},
            {"name": "stoop", "evidence": "observed presence; depth estimated"},
            {"name": "rails", "evidence": "observed presence; height estimated"},
            {"name": "cornice", "evidence": "estimated", "note": "shallow band below the eave"},
        ],
        "unknown": [
            "roof depth and rear slope",
            "chimney (not visible)",
            "left/right returns and side walls",
            "exact opening dimensions (estimate from source pixels)",
        ],
        "baseline": {
            "profile": "outputs/freebuff-facade-pilot/profiles.json",
            "glb": "godot/station_trial/assets/facade_pilot/osm_way_371544518_ring_0_edge_2.glb",
            "render": "outputs/freebuff-facade-pilot/godot/osm_way_371544518_ring_0_edge_2_front.png",
        },
    }
    checks = [
        {"check": "address_wall_id", "pass": profile["address"] == ADDRESS and profile["wall_id"] == WALL_ID},
        {"check": "source_front_pano", "pass": front["pano_id"] == FRONT_PANO},
        {"check": "source_oblique_pano", "pass": oblique["pano_id"] == OBLIQUE_PANO},
        {"check": "width_gis", "pass": abs(length - row["wall_length_m"]) <= 0.02},
        {"check": "ground_gis", "pass": all(abs(value - float(locked)) <= 0.02
                                             for value, locked in zip((base_a, base_b), row["base_m"]))},
        {"check": "openings_in_wall", "pass": all(0 < opening["u_m"] < length
                                                    and 0 <= opening["v_m"] < eave
                                                    and 0 < opening["w_m"] < length
                                                    for opening in openings)},
        {"check": "door_between_windows", "pass": window_boxes[0]["u_m"] < door["u_m"] < window_boxes[-1]["u_m"]},
        {"check": "roof_rises_to_gis", "pass": roof > eave_abs},
        {"check": "no_rectified_panel", "pass": "texture/tex" not in str(front_path)
                                              and "rva32" not in str(front_path)},
        {"check": "source_is_raw_crop", "pass": front_path.name == FRONT_PANO + ".jpg"
                                                and "cache/panos" in str(front_path).replace("\\", "/")
                                                and front["pano_id"] == FRONT_PANO},
    ]
    model["checks"] = checks
    model["flags"] = ["SOURCE_DIMENSIONS_ESTIMATED", "ROOF_DEPTH_UNKNOWN",
                      "CHIMNEY_NOT_VISIBLE", "NO_RECTIFIED_PANEL"]
    if not all(check["pass"] for check in checks):
        raise SystemExit("direct trial checks failed: " + ", ".join(
            check["check"] for check in checks if not check["pass"]))
    return model


def _arrow(draw, start, end, fill=INK, width=1):
    draw.line([start, end], fill=fill, width=width)
    dx, dy = end[0] - start[0], end[1] - start[1]
    length = math.hypot(dx, dy) or 1.0
    ux, uy = dx / length, dy / length
    for sign in (-1, 1):
        draw.line([end, (end[0] - ux * 7 + sign * uy * 4, end[1] - uy * 7 - sign * ux * 4)], fill=fill, width=width)


def _source_panel(model):
    front = Image.open(common.ROOT / model["source"]["front"]["texture"]).convert("RGB")
    oblique = Image.open(common.ROOT / model["source"]["oblique"]["texture"]).convert("RGB")
    scale = 0.70
    front = front.resize((int(front.width * scale), int(front.height * scale)), Image.LANCZOS)
    oblique = oblique.resize((int(oblique.width * scale), int(oblique.height * scale)), Image.LANCZOS)
    canvas = Image.new("RGB", (1360, 610), (18, 22, 26))
    draw = ImageDraw.Draw(canvas)
    x0, y0 = 24, 64
    canvas.paste(front, (x0, y0))
    draw.text((24, 22), "1 · original source photo — raw panorama crop (no rectification)", font=_font(22), fill=PAPER)
    draw.text((24, 46), "%s · %s · %s · %s" % (model["source"]["front"]["pano_id"],
              model["source"]["front"]["captured_at"], model["source"]["front"]["creator"],
              model["source"]["front"]["attribution"]), font=_font(12), fill=(168, 176, 180))
    calibration = model["calibration"]
    left = calibration["wall_left_px"] * scale + x0
    right = calibration["wall_right_px"] * scale + x0
    ground = calibration["ground_px"] * scale + y0
    eave = calibration["eave_px"] * scale + y0
    top = calibration["roof_top_px"] * scale + y0
    draw.line([(left, y0), (left, ground)], fill=(80, 210, 140), width=2)
    draw.line([(right, y0), (right, ground)], fill=(80, 210, 140), width=2)
    for y in (ground, eave, top):
        draw.line([(x0, y), (x0 + front.width, y)], fill=(80, 210, 140), width=1)
    for opening in model["openings"]:
        bx = opening["source_box_px"]
        box = (bx[0] * scale + x0, bx[1] * scale + y0, bx[2] * scale + x0, bx[3] * scale + y0)
        draw.rectangle(box, outline=(70, 220, 235), width=2)
        draw.text((box[0] + 3, box[1] - 15), opening["name"], font=_font(12), fill=(70, 220, 235))
    draw.text((x0, y0 + front.height + 8),
              "anchors: wall edges/eave/grade; width & ground GIS; opening boxes read from raw crop",
              font=_font(12), fill=(176, 184, 188))
    draw.text((x0, y0 + front.height + 26),
              "depth and exact opening sizes estimated/unknown; no rectification, mask or fusion",
              font=_font(12), fill=(176, 184, 188))
    ox, oy = 704, 64
    canvas.paste(oblique, (ox, oy))
    draw.text((ox, oy - 22), "oblique check · raw panorama crop", font=_font(15), fill=PAPER)
    draw.text((ox, oy + oblique.height + 8),
              "%s · %s · %s" % (model["source"]["oblique"]["pano_id"],
                                model["source"]["oblique"]["captured_at"],
                                model["source"]["oblique"]["creator"]),
              font=_font(12), fill=(168, 176, 180))
    draw.text((ox, oy + oblique.height + 26), "used for presence/slope only; no depth measurement",
              font=_font(12), fill=(168, 176, 180))
    return canvas


def _elevation(model):
    ppm = 82
    length = model["dimensions"]["length_m"]
    eave = model["dimensions"]["eave_m"]
    roof = model["dimensions"]["roof_m"] - model["gis"]["base_m"][0]
    width = int(length * ppm) + 380
    height = int(roof * ppm) + 330
    canvas = Image.new("RGB", (max(width, 980), max(height, 850)), PAPER)
    draw = ImageDraw.Draw(canvas)
    left = 100
    ground = canvas.height - 150
    wall_top = ground - int(eave * ppm)
    roof_top = ground - int(roof * ppm)
    right = left + int(length * ppm)
    draw.text((left, 26), "200 North 21st Street · direct photo-to-elevation trial", font=_font(28), fill=INK)
    draw.text((left, 62), "%.3f m GIS width · eave %.2f m estimated from source · %.2f m total GIS height · roof depth unknown"
              % (length, eave, roof), font=_font(14), fill=(92, 86, 80))
    draw.text((left, 84), "wall-local metres; front photo and oblique check only — no rectified panel, masks or fusion",
              font=_font(13), fill=(112, 104, 96))
    # eave shadow and shingle field, projected front-on.
    overhang = float(model["roof"].get("drawing_overhang_m", 0.18))
    x0, x1 = left - int(overhang * ppm), right + int(overhang * ppm)
    draw.rectangle([x0, roof_top, x1, wall_top], fill="#49443c")
    courses = model["roof"]["courses"]
    rise = roof - eave
    course_h = max(4, int(rise * ppm / courses))
    rng = random.Random(200)
    for row in range(courses):
        y_bottom = wall_top - row * course_h
        y_top = y_bottom - course_h + 1
        offset = 0.03 + rng.random() * 0.16
        row_colour = SHINGLE_COLORS[rng.randrange(len(SHINGLE_COLORS))]
        u = -overhang + offset
        while u < length + overhang:
            cell = min(0.28 + rng.random() * 0.14, length + overhang - u)
            if cell <= 0.02:
                break
            sx0 = left + int(u * ppm)
            sx1 = left + int((u + cell) * ppm) - 1
            colour = (row_colour if rng.random() > 0.35
                      else SHINGLE_COLORS[rng.randrange(len(SHINGLE_COLORS))])
            draw.rectangle([sx0, y_top + rng.randrange(0, 3), sx1, y_bottom], fill=colour)
            draw.line([(sx0 + 1, y_bottom - 1), (sx1 - 1, y_bottom - 1)], fill="#3c342c", width=2)
            if sx1 - sx0 >= 11:
                draw.line([(sx0 + 1, y_top + 1), (sx0 + 1, y_bottom - 2)], fill="#40382f", width=1)
            u += cell
    # The eave trim is drawn after the shingles, so the roof base is not a blank band.
    draw.rectangle([x0, wall_top - 4, x1, wall_top + 8], fill=TRIM, outline="#8b7a66")
    draw.rectangle([x0, wall_top + 9, x1, wall_top + 13], fill="#3b3935")
    # Wall and ground.
    draw.rectangle([left, wall_top, right, ground], fill=BRICK, outline="#6d4b3e")
    mortar = (157, 100, 80)
    brick_w = max(8, int(0.21 * ppm))
    for row in range(1, max(2, int((ground - wall_top) / max(4, int(0.075 * ppm))))):
        y = wall_top + int((ground - wall_top) * row / max(2, int((ground - wall_top) / max(4, int(0.075 * ppm)))))
        draw.line([(left, y), (right, y)], fill=mortar, width=1)
    y = wall_top + max(4, int(0.075 * ppm))
    row = 0
    while y < ground:
        offset = 0 if row % 2 == 0 else brick_w // 2
        for x in range(left + offset, right, brick_w):
            draw.line([(x, y), (x, min(y + max(4, int(0.075 * ppm)), ground))], fill=mortar, width=1)
        y += max(4, int(0.075 * ppm))
        row += 1
    draw.line([(left - 22, ground), (right + 22, ground)], fill=INK, width=3)
    # Openings, with visible order and approximate width/position from the photo.
    for opening in model["openings"]:
        x = left + int(opening["u_m"] * ppm)
        y = ground - int((opening["v_m"] + opening["h_m"]) * ppm)
        w = max(8, int(opening["w_m"] * ppm))
        h = max(8, int(opening["h_m"] * ppm))
        if opening["kind"] == "door":
            draw.rectangle([x - 7, y - 7, x + w + 7, ground + 2], fill=TRIM, outline="#6a5849")
            draw.rectangle([x, y, x + w, ground - int(opening["v_m"] * ppm)], fill=DOOR, outline="#151c1a")
            draw.line([(x + 5, y + int(h * 0.28)), (x + w - 5, y + int(h * 0.28))], fill=TRIM, width=2)
            draw.rectangle([x + 9, y + 10, x + w - 9, y + int(h * 0.25)], fill="#4f5b57")
            draw.text((x + w + 13, ground - 3), "door", font=_font(12), fill=INK)
        else:
            draw.rectangle([x - 6, y - 6, x + w + 6, y + h + 6], fill=TRIM, outline="#6a5849")
            draw.rectangle([x, y, x + w, y + h], fill=GLASS, outline="#2e393c")
            draw.line([(x + w // 2, y + 2), (x + w // 2, y + h - 2)], fill=TRIM, width=2)
            draw.line([(x + 2, y + h // 2), (x + w - 2, y + h // 2)], fill=TRIM, width=2)
            draw.rectangle([x - 10, y + h + 6, x + w + 10, y + h + 12], fill=TRIM, outline="#6a5849")
            draw.text((x, y + h + 17), opening["name"], font=_font(11), fill=INK)
    # Stoop/rails are visible source trim; depth is estimated in the GLB.
    door = next(opening for opening in model["openings"] if opening["kind"] == "door")
    dx = left + int(door["u_m"] * ppm)
    dw = max(12, int(door["w_m"] * ppm))
    draw.rectangle([dx - 14, ground - 9, dx + dw + 14, ground + 16], fill="#c9c1b3", outline="#756b60")
    draw.line([(dx - 12, ground + 13), (dx + dw + 12, ground + 13)], fill="#756b60", width=1)
    for rail_x in (dx - 7, dx + dw + 7):
        draw.line([(rail_x, ground - 2), (rail_x, ground - int(0.92 * ppm))], fill="#282e2b", width=3)
    draw.line([(dx - 7, ground - int(0.92 * ppm)), (dx + dw + 7, ground - int(0.92 * ppm))], fill="#282e2b", width=2)
    # Eave/cornice is a documented trim, not a guessed porch.
    draw.rectangle([left - 5, wall_top + 13, right + 5, wall_top + 22], fill="#cdbda8", outline="#806f5c")
    # Dimensions.
    dim_y = ground + 28
    draw.line([(left, dim_y), (right, dim_y)], fill=INK, width=1)
    _arrow(draw, (left + 30, dim_y), (left, dim_y))
    _arrow(draw, (right - 30, dim_y), (right, dim_y))
    draw.text(((left + right) // 2 - 42, dim_y + 6), "%.3f m (GIS)" % length, font=_font(14), fill=INK)
    vx = right + 54
    draw.line([(vx, wall_top), (vx, ground)], fill=INK, width=1)
    _arrow(draw, (vx, wall_top), (vx, wall_top + 24))
    _arrow(draw, (vx, ground), (vx, ground - 24))
    draw.text((vx + 8, (wall_top + ground) // 2 - 8), "eave %.2f m est." % eave, font=_font(12), fill=INK)
    draw.line([(vx + 130, roof_top), (vx + 130, ground)], fill=INK, width=1)
    _arrow(draw, (vx + 130, roof_top), (vx + 130, roof_top + 18))
    _arrow(draw, (vx + 130, ground), (vx + 130, ground - 18))
    draw.text((vx + 138, (roof_top + ground) // 2 - 8), "total %.2f m GIS" % roof, font=_font(12), fill=INK)
    draw.text((left, canvas.height - 74),
              "Observed: presence/order of two windows and door; eave, fascia, gutter, stoop and rail positions. Estimated: all opening sizes and eave height.",
              font=_font(12), fill=(101, 94, 86))
    draw.text((left, canvas.height - 54),
              "Unknown: roof depth, chimney, rear roof form, side returns. Baseline stays in outputs/freebuff-facade-pilot for comparison.",
              font=_font(12), fill=(101, 94, 86))
    draw.text((left, canvas.height - 94),
              "3D visual shell projects %.2f m at the eave / %.2f m at the ridge; this drawing uses a %.2f m eave overhang."
              % (model["roof"]["visual_front_depth_m"], model["roof"]["visual_back_depth_m"], overhang),
              font=_font(11), fill=(116, 108, 99))
    draw.text((left, canvas.height - 34),
              "Source: %s / %s · %s · %s" % (model["source"]["front"]["pano_id"],
              model["source"]["oblique"]["pano_id"], model["source"]["front"]["captured_at"],
              model["source"]["front"]["creator"]), font=_font(11), fill=(130, 120, 110))
    return canvas


def build():
    model = _build_model()
    OUT.mkdir(parents=True, exist_ok=True)
    for kind in ("front", "oblique"):
        source = model["source"][kind]
        _source_crop(source).save(OUT / ("source-" + kind + ".png"))
    source = _source_panel(model)
    source.save(OUT / "source-annotated.png")
    elevation = _elevation(model)
    elevation.save(OUT / "elevation.png")
    common.write(OUT / "direct-profile.json", model)
    print("wrote %s" % (OUT / "source-annotated.png").relative_to(common.ROOT))
    print("wrote %s" % (OUT / "elevation.png").relative_to(common.ROOT))
    print("wrote %s" % (OUT / "direct-profile.json").relative_to(common.ROOT))
    return 0


def _fit(image, size):
    tile = Image.new("RGB", size, (24, 28, 32))
    copy = image.convert("RGB")
    scale = min(size[0] / copy.width, size[1] / copy.height)
    copy = copy.resize((max(1, int(copy.width * scale)), max(1, int(copy.height * scale))), Image.LANCZOS)
    tile.paste(copy, ((size[0] - copy.width) // 2, (size[1] - copy.height) // 2))
    return tile


def contact():
    model = common.read(OUT / "direct-profile.json")
    render_dir = OUT / "godot"
    before = Image.open(render_dir / "pedestrian-before.png")
    after = Image.open(render_dir / "pedestrian-after.png")
    oblique = Image.open(render_dir / "oblique-after.png")
    source = Image.open(OUT / "source-front.png")
    elevation = Image.open(OUT / "elevation.png")
    canvas = Image.new("RGB", (1420, 1120), (18, 22, 26))
    draw = ImageDraw.Draw(canvas)
    draw.text((28, 24), "200 North 21st Street · direct photo → elevation → GLB → Godot", font=_font(28), fill=PAPER)
    draw.text((28, 60), "shortcut trial · source photo and one oblique check · width/ground GIS · no rectified panel, mask or fusion",
              font=_font(14), fill=(170, 178, 182))
    tiles = [
        (_fit(source, (660, 380)), "1 · original source photo", "raw front crop %s · oblique %s · annotated boxes in source-annotated.png" % (FRONT_PANO, OBLIQUE_PANO)),
        (_fit(elevation, (660, 380)), "2 · clean elevation (wall-local)", "%.3f m GIS · eave %.2f m est. · 3D shell overhang %.2f m vs %.2f m drawing" % (model["dimensions"]["length_m"], model["dimensions"]["eave_m"], model["roof"]["visual_front_depth_m"], model["roof"]["drawing_overhang_m"])),
        (_fit(before, (660, 380)), "3 · Godot pedestrian — baseline", "existing rectified/GLB result kept as comparison"),
        (_fit(after, (660, 380)), "4 · Godot pedestrian — direct trial", "shingle slope + eave/fascia + direct opening layout"),
    ]
    # The oblique inset makes the separate roof plane/rake readable at sheet size.
    inset = oblique.convert("RGB")
    inset.thumbnail((250, 150), Image.LANCZOS)
    tiles[3] = (tiles[3][0], tiles[3][1], tiles[3][2] + " · oblique inset")
    inset_x = 28 + 696 + 660 - inset.width - 10
    inset_y = 108 + 486 + 380 - inset.height - 10
    for index, (tile, title, caption) in enumerate(tiles):
        col, row = index % 2, index // 2
        x, y = 28 + col * 696, 108 + row * 486
        canvas.paste(tile, (x, y))
        draw.rectangle([x - 1, y - 1, x + 660, y + 380], outline=(68, 74, 80))
        draw.text((x, y + 390), title, font=_font(19), fill=PAPER)
        draw.text((x, y + 416), caption, font=_font(13), fill=(164, 172, 178))
    canvas.paste(inset, (inset_x, inset_y))
    draw.rectangle([inset_x - 1, inset_y - 1, inset_x + inset.width, inset_y + inset.height], outline=(190, 196, 200))
    report_path = render_dir / "direct-render-report.json"
    checks = "checks missing"
    if report_path.exists():
        report = json.loads(report_path.read_text(encoding="utf-8"))
        checks = "%d/%d checks · production scene saved: %s" % (
            sum(1 for item in report.get("checks", []) if item["pass"]),
            len(report.get("checks", [])), report.get("production_scene_saved"))
    draw.line([(28, 1068), (1392, 1068)], fill=(74, 80, 86), width=1)
    draw.text((28, 1078), "Address/wall ID checked · direct-trial checks: %s · baseline 3D assets untouched · Mapillary pixels are review-only" % checks,
              font=_font(13), fill=(190, 196, 200))
    draw.text((28, 1096), "Estimated: opening sizes, eave height. Unknown: roof depth, chimney, rear roof form, side returns.",
              font=_font(12), fill=(150, 158, 164))
    canvas.save(OUT / "contact-sheet.png")
    _write_handoff(model)
    print("wrote %s" % (OUT / "contact-sheet.png").relative_to(common.ROOT))
    return verify()


def _write_handoff(model):
    report_path = OUT / "godot/direct-render-report.json"
    checks = "pending (run the Godot preview)"
    if report_path.exists():
        report = json.loads(report_path.read_text(encoding="utf-8"))
        checks = "%d/%d" % (sum(1 for item in report.get("checks", []) if item["pass"]),
                             len(report.get("checks", [])))
    text = """# 200 North 21st Street — direct photo-to-elevation trial

This is an isolated shortcut test. It reads a plain crop of the original street
panorama and one oblique panorama crop, anchors width and ground to the locked GIS, and sketches the
elevation in wall-local metres. It does **not** use the rectified elevation
panel, masks or multi-view fusion. Existing pilot outputs remain the baseline.

## Result

- Address / wall ID: **{address}** / `{wall_id}`.
- Front source: raw crop of Mapillary `{front_pano}` · {front_creator} · {front_date}.
- Oblique check: raw crop of Mapillary `{oblique_pano}` · {oblique_creator} · {oblique_date}.
- Clean elevation: `outputs/freebuff-facade-direct-trial/elevation.png`.
- Original source crops: `source-front.png` and `source-oblique.png` (annotated panel:
  `source-annotated.png`).
- Direct GLB: `godot/station_trial/assets/facade_pilot_direct/{glb}` (`.blend` and
  `.json` beside it).
- Godot before/after: `outputs/freebuff-facade-direct-trial/godot/`; comparison:
  `contact-sheet.png`.

## What is claimed

- Width **{length:.3f} m** and ground heights **{base_a:.3f}/{base_b:.3f} m** are from the
  locked GIS. The eave is **{eave:.3f} m** estimated from the visible source eave line;
  the GIS total height is **{total:.3f} m**. The baseline profile eave is {baseline_eave:.3f} m,
  a **{difference:+.3f} m** difference retained as a trial finding, not silently overwritten.
- Two windows and one door are observed in the source, in that left-to-right order;
  their dimensions are estimated from source pixels. The read boxes are in
  `direct-profile.json` and shown on the annotated source panel.
- The street-facing shingle band is its own editable mesh: {courses} staggered courses,
  {colors} original shingle colours, offset tabs and dark underlay/riser relief. The eave
  fascia, gutter, window/door trim, stoop and rails are included. There is no chimney
  because neither source view shows one.
- The shingle face is held just in front of the existing production wall so the front
  does not read as a blank wall. The recede is a **visual shell**, not a measured roof
  depth; the source cannot measure depth from these views. The clean elevation uses a
  {drawing_overhang:.2f} m drawing overhang, while the 3D shell projects
  {front_depth:.2f} m at the eave; the difference is deliberate and labelled.

## Checks

- Direct profile checks: **{profile_checks}/{profile_checks}** (address/wall ID, both source panos, GIS width and ground,
  openings inside the wall, door between windows, roof above eave, raw crop provenance).
- Godot direct-preview checks: **{checks}**; production scene saved: **False**; baseline
  and direct GLBs are separate overlay nodes.
- No Mapillary pixels are used in the GLB. The only embedded image is the original
  project brick texture; the shingles are colour geometry, not source pixels.
- The direct trial writes only the direct namespace. The baseline 3D assets and rendered
  evidence are unchanged; the baseline reviewer text was regenerated by its own report
  command after its verifier was repaired.

## Repro

Run from `RTAA-EastMain`:

```bash
PY=outputs/facades/venv/Scripts/python.exe
$PY -m tools.facade_pilot.direct_trial build
../.tools/rva-mcp/blender-4.5.17-windows-x64/blender.exe -b -P tools/facade_pilot/blender_direct.py -- \\
  --trial outputs/freebuff-facade-direct-trial/direct-profile.json \\
  --out godot/station_trial/assets/facade_pilot_direct
APPDATA="$TEMP/rva-facade-direct-appdata" \\
RVA_DIRECT_ASSETS="$PWD/godot/station_trial/assets/facade_pilot_direct" \\
RVA_DIRECT_OUT="$PWD/outputs/freebuff-facade-direct-trial/godot" \\
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \\
  --resolution 1280x720 --rendering-method mobile --rendering-driver vulkan \\
  --script res://tools/facade_pilot_direct_preview.gd
$PY -m tools.facade_pilot.direct_trial contact
```

## Open questions / limits

1. Is the source-read eave ({eave:.3f} m) or the baseline profile eave
   ({baseline_eave:.3f} m) the better wall top for this frontage? The photo line was used.
2. The production wall above the eave is still present in the world. The visual shell
   covers it; a true 45-degree roof cannot be shown without removing that geometry.
3. Roof depth, rear slope, chimney and side returns are unknown. The visual recede is
   an estimate, not a measured depth.
4. This shortcut has been tested on one frontage only; do not apply it to the other rows
   without repeating the source/address check.
""".format(
        address=model["address"], wall_id=model["wall_id"],
        front_pano=model["source"]["front"]["pano_id"],
        front_creator=model["source"]["front"]["creator"],
        front_date=model["source"]["front"]["captured_at"],
        oblique_pano=model["source"]["oblique"]["pano_id"],
        oblique_creator=model["source"]["oblique"]["creator"],
        oblique_date=model["source"]["oblique"]["captured_at"],
        glb=model["wall_id"].replace("/", "_") + "_direct.glb",
        length=model["dimensions"]["length_m"],
        base_a=model["gis"]["base_m"][0], base_b=model["gis"]["base_m"][1],
        eave=model["dimensions"]["eave_m"],
        total=model["gis"]["total_height_m"],
        baseline_eave=model["dimensions"]["baseline_eave_m"],
        difference=model["dimensions"]["baseline_difference_m"],
        courses=model["roof"]["courses"], colors=model["roof"]["color_count"],
        drawing_overhang=model["roof"]["drawing_overhang_m"],
        front_depth=model["roof"]["visual_front_depth_m"],
        profile_checks=len(model["checks"]), checks=checks,
    )
    common.write_text(OUT / "handoff.md", text)


def verify():
    model = common.read(OUT / "direct-profile.json")
    manifest = common.read(ASSETS / "manifest.json")
    asset = manifest["assets"][0]
    problems = []
    if model["address"] != ADDRESS or model["wall_id"] != WALL_ID:
        problems.append("address/wall ID")
    if not all(check.get("pass") for check in model.get("checks", [])):
        problems.append("direct profile checks")
    if model["source"].get("rectification_used"):
        problems.append("direct profile says rectification was used")
    for name in ("source-front.png", "source-oblique.png", "source-annotated.png",
                 "elevation.png", "contact-sheet.png", "handoff.md"):
        if not (OUT / name).is_file():
            problems.append("missing " + name)
    for kind in ("front", "oblique"):
        source = model["source"][kind]
        if "texture/tex" in source["texture"] or "rva32" in source["texture"]:
            problems.append("source %s still points at a rectified texture" % kind)
        if not (common.ROOT / source["raw_pano"]).is_file():
            problems.append("source %s raw panorama missing" % kind)
        with Image.open(OUT / ("source-" + kind + ".png")) as image:
            actual = image.convert("RGB")
            if actual.size != SOURCE_SIZE:
                problems.append("source %s crop size %s" % (kind, actual.size))
            elif actual.tobytes() != _source_crop(source).tobytes():
                problems.append("source %s does not match its raw crop" % kind)
    glb = ASSETS / asset["glb"]
    if not glb.is_file():
        problems.append("missing direct GLB")
    else:
        data = glb.read_bytes()
        json_length, _ = struct.unpack_from("<II", data, 12)
        document = json.loads(data[20:20 + json_length].decode("utf-8"))
        names = [node.get("name", "") for node in document.get("nodes", [])]
        for required in ("shingle_roof", "roof_backing", "eave_fascia", "gutter",
                         "rake_left", "rake_right", "door_01_glass", "window_01_glass"):
            if required not in names:
                problems.append("direct GLB missing " + required)
        external = [image.get("uri") for image in document.get("images", []) if image.get("uri")]
        if external:
            problems.append("direct GLB has external images")
        if [image.get("name") for image in document.get("images", [])] != ["Bricks097_Color_pilot"]:
            problems.append("direct GLB image set is not the single pilot brick texture")
        if any(pano.encode() in data for pano in (FRONT_PANO, OBLIQUE_PANO)):
            problems.append("direct GLB contains a Mapillary pano identifier")
    baseline = common.OUT
    baseline_files = [path for path in baseline.rglob("*") if path.is_file()]
    if len(baseline_files) != 86:
        problems.append("baseline evidence folder has %d files, expected 86" % len(baseline_files))
    if not (common.ROOT / "godot/station_trial/assets/facade_pilot" / "manifest.json").is_file():
        problems.append("baseline asset manifest missing")
    render_path = OUT / "godot/direct-render-report.json"
    if not render_path.is_file():
        problems.append("direct render report missing")
    else:
        render = common.read(render_path)
        if not render.get("passed") or render.get("production_scene_saved"):
            problems.append("direct render report failed or saved the production scene")
        if not all(item.get("pass") for item in render.get("checks", [])):
            problems.append("direct render checks")
    if problems:
        print("direct trial verify: FAIL")
        for problem in problems:
            print("  " + problem)
        return 1
    print("direct trial verify: pass; %d baseline files; direct checks %d/%d"
          % (len([path for path in baseline.rglob("*") if path.is_file()]),
             sum(1 for item in render["checks"] if item["pass"]), len(render["checks"])))
    return 0


def main(argv):
    if not argv or argv[0] not in ("build", "contact", "verify"):
        raise SystemExit("usage: python -m tools.facade_pilot.direct_trial build|contact|verify")
    if argv[0] == "build":
        return build()
    return contact() if argv[0] == "contact" else verify()


if __name__ == "__main__":
    import sys
    sys.exit(main(sys.argv[1:]))