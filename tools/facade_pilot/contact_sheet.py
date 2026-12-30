"""One contact sheet per street side: source view, masked elevation, drawing, game.

    python -m tools.facade_pilot.contact_sheet

Every sheet is review evidence only. The Mapillary crops stay in
``outputs/freebuff-facade-pilot``; the game asset never reads them.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

from . import common, report as report_module
from .profile import _font

TILE = (640, 452)
CAPTION = 58
PAD = 26


def _fit(image, size, background=(26, 30, 34)):
    tile = Image.new("RGB", size, background)
    copy = image.convert("RGB")
    scale = min(size[0] / copy.width, size[1] / copy.height)
    target = (max(1, int(copy.width * scale)), max(1, int(copy.height * scale)))
    copy = copy.resize(target, Image.LANCZOS)
    tile.paste(copy, ((size[0] - copy.width) // 2, (size[1] - copy.height) // 2))
    return tile


def _masked_elevation(profile):
    source = common.ROOT / profile["source"]["image"]
    with Image.open(source) as image:
        rgba = image.convert("RGBA")
    background = Image.new("RGBA", rgba.size, (58, 60, 64, 255))
    unknown_path = common.ROOT / profile["source"]["unknown_image"]
    if unknown_path.exists():
        with Image.open(unknown_path) as mask_image:
            mask = mask_image.convert("L").point(lambda value: 255 if value > 0 else 0)
        tint = Image.new("RGBA", rgba.size, (150, 120, 80, 150))
        background = Image.composite(tint, background, mask)
    background.alpha_composite(rgba)
    return background.convert("RGB")


def _source_view(profile):
    views = profile["source"].get("views") or []
    views = sorted(views, key=lambda view: -float(view["score"]))
    for view in views:
        path = common.ROOT / view["texture"]
        if path.exists():
            return Image.open(path).convert("RGB"), view
    return None, None


def sheet(profile, side_label, render_dir, checks):
    width = PAD * 3 + TILE[0] * 2
    height = 146 + PAD + (TILE[1] + CAPTION + PAD) * 2 + 150
    canvas = Image.new("RGB", (width, height), (18, 22, 26))
    draw = ImageDraw.Draw(canvas)
    draw.text((PAD, 26), "Church Hill facade pilot · %s side" % side_label, font=_font(30), fill=(240, 236, 226))
    draw.text((PAD, 70),
              "%s · %s · %s" % (profile["address"], profile["street"], profile["wall_id"]),
              font=_font(17), fill=(196, 200, 204))
    draw.text((PAD, 98),
              "block: North 21st Street, East Grace to East Broad · %s" % profile["evidence_class"].replace("_", " "),
              font=_font(15), fill=(150, 158, 164))

    tiles = []
    source, view = _source_view(profile)
    if source is not None:
        tiles.append((_fit(source, TILE), "1 · registered source view",
                      "%s · %s · %s" % (view["pano_id"], view["image"]["captured_at"], view["image"]["creator"])))
    else:
        tiles.append((_fit(Image.new("RGB", (400, 300), (70, 40, 40)), TILE), "1 · source view missing",
                      "no cached view texture for this wall"))
    tiles.append((_fit(_masked_elevation(profile), TILE), "2 · masked rectified elevation",
                  "known %.0f%% · %d views · disagreement p95 %.0f"
                  % (profile["source"]["known_fraction_after_semantics"] * 100,
                     profile["source"]["merged_views"], profile["source"]["disagreement_p95"])))
    with Image.open(common.ROOT / profile["drawing"]) as drawing:
        tiles.append((_fit(drawing, TILE), "3 · clean design elevation", "profile flags: " + ", ".join(profile["flags"])))
    slug = profile["wall_id"].replace("/", "_")
    front = render_dir / (slug + "_front.png")
    pedestrian = render_dir / (slug + "_pedestrian.png")
    oblique = render_dir / (slug + "_oblique.png")
    hero = pedestrian if pedestrian.exists() else front
    if hero.exists():
        tile = _fit(Image.open(hero).convert("RGB"), TILE)
        if oblique.exists():
            inset = Image.open(oblique).convert("RGB")
            inset.thumbnail((250, 160), Image.LANCZOS)
            tile.paste(inset, (TILE[0] - inset.width - 10, TILE[1] - inset.height - 10))
        before = render_dir / (slug + "_front_before.png")
        if before.exists():
            inset = Image.open(before).convert("RGB")
            inset.thumbnail((230, 140), Image.LANCZOS)
            tile.paste(inset, (10, TILE[1] - inset.height - 10))
        hero_label = "pedestrian" if pedestrian.exists() else "front; pedestrian render missing"
        tiles.append((tile, "4 · Godot result (%s, oblique and baseline insets)" % hero_label,
                      "preview overlay · production scene untouched"))
    else:
        tiles.append((_fit(Image.new("RGB", (400, 300), (70, 40, 40)), TILE), "4 · Godot render missing", str(front)))

    for index, (tile, title, caption) in enumerate(tiles):
        column, row = index % 2, index // 2
        x = PAD + column * (TILE[0] + PAD)
        y = 146 + PAD + row * (TILE[1] + CAPTION + PAD)
        canvas.paste(tile, (x, y))
        draw.rectangle([x - 1, y - 1, x + TILE[0], y + TILE[1]], outline=(64, 70, 76))
        draw.text((x, y + TILE[1] + 8), title, font=_font(18), fill=(240, 236, 226))
        text = caption if len(caption) <= 96 else caption[:93].rsplit(" ", 1)[0] + "..."
        draw.text((x, y + TILE[1] + 32), text, font=_font(13), fill=(150, 158, 164))

    # The footer prints what the delivered GLB contains, not what the profile
    # hopes it contains; a mismatch is a build error, not a caption.
    counts = report_module.inspect_glb(
        common.ROOT / "godot/station_trial/assets/facade_pilot"
        / (profile["wall_id"].replace("/", "_") + ".glb"), profile)
    if (counts["windows"] != profile["counts"]["windows"]
            or counts["doors"] != profile["counts"]["doors"]):
        raise SystemExit("contact sheet: GLB and profile disagree for " + profile["address"])
    fragments = sum(1 for opening in profile["features"]["openings"]
                    if opening.get("fragment"))
    footer_y = height - 112
    draw.line([(PAD, footer_y - 12), (width - PAD, footer_y - 12)], fill=(70, 76, 82), width=1)
    draw.text((PAD, footer_y),
              "windows %d (observed %d, modelled %d) · doors %d · bays %d · fragments %d · unknown %.0f%% · scene checks %d/%d · GLB totals verified"
              % (counts["windows"], profile["counts"]["observed_windows"],
                 profile["counts"]["modelled_windows"], counts["doors"],
                 profile["counts"]["bays"], fragments, profile["unknown_fraction"] * 100,
                 checks[0], checks[1]),
              font=_font(16), fill=(220, 224, 228))
    draw.text((PAD, footer_y + 28),
              "Estimated: unread openings, storeys without a second row, porch depth, cornice depth, chimney, roof change. "
              "Unknown: masked pixels and walls without a frozen registered rectification.",
              font=_font(13), fill=(150, 158, 164))
    draw.text((PAD, footer_y + 50),
              "Mapillary pixels are review evidence only and are not used in the game asset.",
              font=_font(13), fill=(150, 158, 164))
    draw.text((PAD, footer_y + 72),
              "COVERAGE_OBSERVED = at least 50 % known pixels, not an opening claim.",
              font=_font(12), fill=(130, 138, 146))
    return canvas


def build_all(render_dir=None):
    render_dir = Path(render_dir) if render_dir else common.OUT / "godot"
    profiles = common.read(common.OUT / "profiles.json")["profiles"]
    report_path = render_dir / "render-report.json"
    report = json.loads(report_path.read_text(encoding="utf-8")) if report_path.exists() else {"checks": []}
    passed = sum(1 for item in report["checks"] if item["pass"])
    total = len(report["checks"])
    output = common.OUT / "contact-sheets"
    output.mkdir(parents=True, exist_ok=True)
    written = []
    for side, label in (("left", "left"), ("right", "right")):
        wall_id = report_module.SAMPLE_WALLS.get(side)
        profile = next((item for item in profiles if item["wall_id"] == wall_id), None)
        if profile is None or profile["status"] != "supported":
            profile = next(
                (item for item in profiles if item["side"] == side and item["status"] == "supported"),
                next((item for item in profiles if item["side"] == side), None),
            )
        if profile is None:
            continue
        image = sheet(profile, label, render_dir, (passed, total))
        path = output / ("side-%s.png" % label)
        image.save(path)
        written.append(str(path.relative_to(common.ROOT)).replace("\\", "/"))
        print("wrote", written[-1], flush=True)
    written.extend(failed_plate(profiles, output))
    return written


def failed_plate(profiles, output):
    """Visual failed-match plate for every procedural-fallback frontage."""
    fallback = [profile for profile in profiles if profile["status"] != "supported"]
    if not fallback:
        return []
    inventory = common.read(common.OUT / "inventory.json")
    reasons = {}
    views = {}
    for side in ("left", "right"):
        for row in inventory.get("missing_coverage_by_side", {}).get(side, []):
            reasons[row.get("wall_id")] = row.get("reason", "no frozen registered rectification")
            supported = next((item for item in inventory.get("inventory", [])
                              if item.get("wall_id") == row.get("wall_id")), {})
            views[row.get("wall_id")] = supported.get("supported_views", [])
    panos = common.load_panoramas()
    tile = (640, 452)
    columns = 2
    rows = (len(fallback) + columns - 1) // columns
    width = PAD * (columns + 1) + tile[0] * columns
    height = 150 + (tile[1] + 78) * rows + PAD
    canvas = Image.new("RGB", (width, height), (18, 22, 26))
    draw = ImageDraw.Draw(canvas)
    draw.text((PAD, 28), "Church Hill facade pilot · failed matches / procedural fallback", font=_font(27), fill=(240, 236, 226))
    draw.text((PAD, 66),
              "Four frontages have no frozen registered rectification. They are kept as fallback geometry, not measured elevations.",
              font=_font(14), fill=(178, 184, 188))
    draw.text((PAD, 90),
              "Inset: cached panorama covering the wall, but no frozen registered rectification. No opening or material detail below is measured.",
              font=_font(13), fill=(150, 158, 164))
    for index, profile in enumerate(fallback):
        column, row = index % columns, index // columns
        x = PAD + column * (tile[0] + PAD)
        y = 136 + row * (tile[1] + 78)
        with Image.open(common.ROOT / profile["drawing"]) as drawing:
            canvas.paste(_fit(drawing, tile), (x, y))
        row_views = views.get(profile["wall_id"]) or []
        pano = panos.get(str(row_views[0]["pano_id"])) if row_views else None
        if pano and pano.get("image") and Path(pano["image"]).exists():
            source = Image.open(pano["image"]).convert("RGB")
            thumb = _fit(source, (230, 150))
            canvas.paste(thumb, (x + tile[0] - 238, y + 8))
            draw.rectangle([x + tile[0] - 239, y + 7, x + tile[0] - 8, y + 158], outline=(240, 236, 226), width=2)
            draw.rectangle([x + tile[0] - 239, y + 159, x + tile[0] - 8, y + 190], fill=(18, 22, 26))
            draw.text((x + tile[0] - 235, y + 162), "cached pano " + str(row_views[0]["pano_id"]),
                      font=_font(11), fill=(240, 236, 226))
            draw.text((x + tile[0] - 235, y + 176), "unregistered source view", font=_font(10), fill=(190, 196, 200))
        else:
            draw.text((x + tile[0] - 235, y + 162), "cached pano missing", font=_font(11), fill=(240, 160, 160))
        draw.rectangle([x - 1, y - 1, x + tile[0], y + tile[1]], outline=(64, 70, 76))
        draw.text((x, y + tile[1] + 8), "%s · %s side" % (profile["address"], profile["side"]),
                  font=_font(18), fill=(240, 236, 226))
        reason = reasons.get(profile["wall_id"], "no frozen registered rectification")
        caption = reason if len(reason) <= 100 else reason[:97].rsplit(" ", 1)[0] + "..."
        draw.text((x, y + tile[1] + 32), caption, font=_font(12), fill=(150, 158, 164))
        draw.text((x, y + tile[1] + 51), "procedural fallback; no measured opening claim", font=_font(12), fill=(190, 196, 200))
    path = output / "failed-matches.png"
    canvas.save(path)
    print("wrote", str(path.relative_to(common.ROOT)).replace("\\", "/"), flush=True)
    return [str(path.relative_to(common.ROOT)).replace("\\", "/")]


if __name__ == "__main__":
    build_all()
