"""Offline wall identity cards and render review for the Shockoe batch worker."""

import math
from pathlib import Path
from shutil import copyfile

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps
from pyproj import Transformer

from tools import build_richmond_facades as builder
from tools.active_facade_corridor_inventory import verified_cache_images
from tools.facade_pilot import common

SECONDARY_CHECKS = ("wide_frontage", "detail_connections")


def has_text(value):
    return isinstance(value, str) and bool(value.strip())


def feature_review_passes(check):
    features = check.get("features")
    if not isinstance(features, list):
        return False
    matched = False
    for feature in features:
        if not isinstance(feature, dict) or not all(has_text(feature.get(key)) for key in ("feature", "source")):
            return False
        if feature.get("verdict") == "obscured":
            continue
        if feature.get("verdict") != "matched" or not has_text(feature.get("render")):
            return False
        matched = True
    return matched


def incomplete_secondary_checks(entry):
    checks = entry.get("secondary_qa")
    checks = checks if isinstance(checks, dict) else {}
    incomplete = []
    for name in SECONDARY_CHECKS:
        check = checks.get(name)
        if not (isinstance(check, dict) and check.get("status") == "pass"
                and has_text(check.get("evidence"))
                and (name != "detail_connections" or feature_review_passes(check))):
            incomplete.append(name)
    return incomplete


def rank_views(wall, views, cameras, preferred):
    """Select a readable frontal view, then a second view from a different position."""
    midpoint = np.mean([wall["wall_a_xz"], wall["wall_b_xz"]], axis=0)
    ranked = []
    for source in views:
        camera = cameras.get(source["image_id"])
        score = 0
        if camera is not None:
            delta = camera - midpoint
            distance = max(1, np.linalg.norm(delta))
            cosine = max(0, np.dot(delta, wall["outward_xz"]) / distance)
            score = cosine * min(1, wall["wall_length_m"] / distance)
        ranked.append((source, score, camera))
    ranked.sort(key=lambda item: (item[0]["image_id"] in preferred, item[1]), reverse=True)
    first = ranked[0]
    def secondary(item):
        if first[2] is None or item[2] is None:
            return item[1] * .5
        separation = np.linalg.norm(first[2] - item[2])
        return item[1] * (.5 + .5 * min(1, separation / max(1, wall["wall_length_m"])))
    return [first[0], *(item[0] for item in sorted(ranked[1:], key=secondary, reverse=True))]


def camera_positions(manifest, metadata):
    project = Transformer.from_pipeline(manifest["source_projection"])
    origin_e, origin_n = manifest["origin_grid_m_en"]
    cameras = {}
    for item in metadata["panos"]:
        position = item.get("computed_geometry") or item.get("geometry")
        if position and position.get("coordinates"):
            east, north = project.transform(*position["coordinates"][:2])
            cameras[str(item["id"])] = np.array([east - origin_e, origin_n - north])
    return cameras


def context_view(pano, meta, manifest, project, wall, *, scale=1, guides=True):
    """Perspective view aimed at the wall. Mark the two GIS endpoint bearings."""
    position = meta.get("computed_geometry") or meta["geometry"]
    east, north = project.transform(*position["coordinates"][:2])
    origin_e, origin_n = manifest["origin_grid_m_en"]
    endpoints = np.array([wall["wall_a_xz"], wall["wall_b_xz"]])
    offsets = endpoints - [east - origin_e, origin_n - north]
    dx, dz = offsets.mean(axis=0)
    bearing = math.atan2(dx, -dz)
    heading = meta.get("computed_compass_angle")
    if heading is None:
        heading = meta["compass_angle"]
    x, y = np.meshgrid(((np.arange(720 * scale) + 0.5) / scale - 360) / 300,
                       ((np.arange(480 * scale) + 0.5) / scale - 240) / 300)
    # Tilt up slightly for the roof, keeping grade and adjacent buildings in view.
    tilt = math.radians(14)
    forward = math.cos(tilt) + y * math.sin(tilt)
    vertical = math.sin(tilt) - y * math.cos(tilt)
    yaw = bearing - math.radians(heading) + np.arctan2(x, forward)
    pitch = np.arctan2(vertical, np.hypot(x, forward))
    h, w = pano.shape[:2]
    u = ((.5 + yaw / (2 * math.pi)) % 1) * (w - 1)
    v = (.5 - pitch / math.pi) * (h - 1)
    interpolation = cv2.INTER_LINEAR if scale == 1 else cv2.INTER_CUBIC
    view = Image.fromarray(cv2.remap(pano, u.astype("float32"), v.astype("float32"),
                                     interpolation, borderMode=cv2.BORDER_WRAP))
    if guides:
        draw = ImageDraw.Draw(view)
        for label, (ex, ez) in zip("AB", offsets):
            angle = math.atan2(ex, -ez) - bearing
            if math.cos(angle) > 0:
                px = round((360 + 300 * math.tan(angle) / math.cos(tilt)) * scale - .5)
                horizon = round((240 + 300 * math.tan(tilt)) * scale - .5)
                draw.line((px, horizon - 10, px, horizon + 10), fill="cyan", width=2)
                draw.text((px + 3, horizon), label, fill="cyan")
    return view, f"GIS wall midpoint {math.hypot(dx, dz):.0f} m away, bearing {math.degrees(bearing) % 360:.0f} deg"


def save_detail_reference(file, source, crop, wide):
    """Save bounded, inspection-only views without changing measurement inputs."""
    crop = ImageOps.contain(crop, (min(1440, 2 * crop.width), min(1100, 2 * crop.height)),
                            Image.Resampling.LANCZOS)
    panels = [("Enlarged rectified crop", crop)]
    if wide is not None:
        panels.insert(0, ("Wide view resampled directly from the cached panorama", wide))
    width = max(720, *(image.width for _, image in panels))
    sheet = Image.new("RGB", (width, 32 + sum(image.height + 25 for _, image in panels)), "#20262a")
    draw = ImageDraw.Draw(sheet)
    draw.text((8, 8), f"{source['attribution']} | {source['image_id']} | DETAIL REVIEW ONLY", fill="white")
    y = 32
    for label, image in panels:
        draw.text((8, y), label, fill="white")
        detail = image.filter(ImageFilter.UnsharpMask(radius=1.2, percent=55, threshold=4))
        sheet.paste(detail, ((width - image.width) // 2, y + 20))
        y += image.height + 25
    sheet.save(file, quality=91)


def cards(folder, packet, *, renders=None, reference_files=None):
    index_path = common.ROOT / packet["source_index"]
    index = common.read(index_path)
    manifest_path = common.ROOT / "outputs/rva_gis/rva_gis_manifest.json"
    if index["active_manifest_sha256"] != packet["snapshot"] or common.sha(manifest_path) != packet["snapshot"]:
        raise ValueError("Refresh the packet for the current GIS snapshot.")
    manifest = common.read(manifest_path)
    project = Transformer.from_pipeline(manifest["source_projection"])
    cache = common.ROOT / "outputs/whole-neighborhood-facades/mapillary-cache"
    metadata = {str(item["id"]): item for item in common.read(cache / "metadata.json")["panos"]}
    projected = {(wall["wall_id"], v["image_id"]): v["image"] for wall in index["walls"] for v in wall["views"]}
    ids = {s["image_id"] for wall in packet["walls"].values() for s in wall["source_views"]}
    originals = verified_cache_images(ids)
    files = {}
    for wid, wall in packet["walls"].items():
        if renders is not None and wid not in renders:
            continue
        sources = wall["source_views"]
        card = Image.new("RGB", (1800 if renders is not None else 1230, 40 + 520 * len(sources)), "#20262a")
        draw = ImageDraw.Draw(card)
        draw.text((8, 10), f"{wall['address'] or wall['building_id']} | {wid} | {wall['wall_length_m']:.1f} m", fill="white")
        for i, source in enumerate(sources):
            image_id = source["image_id"]
            y = 40 + 520 * i
            name = projected[wid, image_id]
            path = index_path.parent / Path(name).name
            if common.sha(path) != source["sha256"]:
                raise ValueError(f"Changed projection for {wid}, {image_id}. Refresh the packet.")
            caption = "Original panorama or camera metadata unavailable"
            wide_detail = None
            if image_id in originals and image_id in metadata:
                with Image.open(originals[image_id]) as im:
                    pano = np.asarray(im.convert("RGB"))
                view, caption = context_view(pano, metadata[image_id], manifest, project, wall)
                wide_detail, _ = context_view(pano, metadata[image_id], manifest, project, wall,
                                              scale=2, guides=False)
                card.paste(view, (4, y + 18))
            draw.text((5, y), f"{source['attribution']} | {image_id} | {caption}", fill="white")
            draw.text((730, y), "Rectified GIS wall and margins", fill="white")
            with Image.open(path) as im:
                crop = im.convert("RGB")
            card.paste(ImageOps.contain(crop, (495, 480)), (730, y + 18))
            detail = folder / f"detail-reference-{builder.key(wid)[:8]}-{image_id}.jpg"
            save_detail_reference(detail, source, crop, wide_detail)
            if reference_files is not None:
                measurement = folder / f"measurement-source-{builder.key(wid)[:8]}-{image_id}{path.suffix}"
                copyfile(path, measurement)
                reference_files.extend((measurement, detail))
        if renders is not None:
            draw.text((1234, 40), "Godot preview", fill="white")
            with Image.open(renders[wid]) as im:
                card.paste(ImageOps.contain(im.convert("RGB"), (565, 480)), (1234, 58))
        prefix = "comparison" if renders is not None else "identity"
        file = folder / f"{prefix}-{builder.key(wid)[:8]}.jpg"
        card.save(file, quality=92)
        files[wid] = file
    return files


def visual_review(folder, *, export=False):
    packet = common.read(folder / "packet.json")
    result = common.read(folder / "result.json")
    if result.get("status") != "preview_ready" or result["edits_sha256"] != common.sha(folder / "edits.json"):
        raise ValueError("Run this batch with the current edits before reviewing its renders.")
    observations = common.read(folder / "edits-observations.json")
    confirmed = {wid for wid, edit in common.read(folder / "edits.json")["walls"].items() if edit["status"] == "confirmed"}
    if set(observations["walls"]) != confirmed:
        raise ValueError("Compiled walls differ from the reviewed batch.")
    output = common.ROOT / result["preview"]
    renders = {wid: output / "renders" / f"wall-{builder.key(wid)[:8]}-after.png" for wid in confirmed}
    sheets = cards(folder, packet, renders=renders)
    review_file = folder / "visual-review.json"
    prior = common.read(review_file) if review_file.exists() else {}
    entries = {}
    accepted = {}
    for wid, sheet in sheets.items():
        fingerprint = builder.key([packet["packet_id"], result["edits_sha256"], common.sha(sheet),
                                   common.sha(renders[wid]), observations["walls"][wid]])
        entry = prior.get(wid, {})
        if entry.get("fingerprint") != fingerprint:
            entry = dict(fingerprint=fingerprint, card=sheet.name, identity="pending", resemblance="pending",
                         identity_evidence="", appearance_evidence="")
        secondary = entry.get("secondary_qa")
        if not isinstance(secondary, dict):
            secondary = entry["secondary_qa"] = {}
        for name in SECONDARY_CHECKS:
            secondary.setdefault(name, {"status": "pending", "evidence": ""})
        if isinstance(secondary["detail_connections"], dict):
            secondary["detail_connections"].setdefault("features", [])
        entries[wid] = entry
        if not incomplete_secondary_checks(entry) and all(
                entry.get(k) == "pass" for k in ("identity", "resemblance")) and all(
                str(entry.get(k) or "").strip() for k in ("identity_evidence", "appearance_evidence")):
            accepted[wid] = observations["walls"][wid]
    common.write(review_file, entries)
    # Always refresh the subset, including an empty set after a rejection or a changed render.
    approved_file = folder / "approved-observations.json"
    common.write(approved_file, dict(schema=observations["schema"], walls=accepted))
    if export and not accepted:
        raise ValueError("No walls passed identity, resemblance, and both secondary QA checks. "
                         "See visual-review.json and check detail_connections.features against the source and render.")
    return dict(review=str(review_file), approved=len(accepted), total=len(entries), approved_file=str(approved_file))
