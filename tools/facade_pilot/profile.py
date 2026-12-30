"""Measure elevations, write machine-readable profiles and clean drawings.

Every number carries an evidence flag:

* ``observed``  - measured on a registered rectification with usable pixels;
* ``estimated`` - inferred from the locked GIS, neighbours or the concept-art
  simplification, never presented as a photograph measurement;
* ``unknown``   - the pixels were masked or never covered.

Only openings that the detector actually read are marked observed. The rest of
the window grid comes from a periodic model anchored on those readings, and is
labelled estimated. The drawing is generated from the profile, not traced from
the photograph, so review compares a design elevation against the evidence
instead of a half-erased photo.
"""
from __future__ import annotations

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

from . import common

#: Concept-art simplification constants. They are estimates, never measurements.
ESTIMATES = {
    "story_height_m": 3.15,
    "bay_spacing_m": 3.40,
    "window_width_m": 0.95,
    "window_height_m": 1.55,
    "door_width_m": 1.05,
    "door_height_m": 2.15,
    "cornice_depth_m": 0.30,
    "cornice_height_m": 0.42,
    "porch_depth_m": 1.85,
    "porch_rise_m": 0.55,
    "bay_projection_m": 0.55,
    "chimney_height_m": 1.35,
    "chimney_width_m": 0.78,
}

MATERIAL_LABELS = {
    "brick": ("Brick", "brick_red"),
    "painted": ("Painted timber", "clapboard"),
    "render": ("Rendered masonry", "brick_buff"),
    "stone": ("Stone", "stone"),
}


def _font(size):
    for name in ("seguisb.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def measure(record):
    """Detect dark openings and wall character on a merged metric elevation."""
    with Image.open(common.ROOT / record["image"]) as image:
        rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    rgb, alpha = rgba[:, :, :3], rgba[:, :, 3] > 127
    ppm = record["grid"]["pixels_per_metre"]
    height_m = record["grid"]["photo_height_m"]
    length_m = record["grid"]["length_m"]
    luminance = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    if alpha.sum() < 500:
        return None
    # Sample the wall above the porch/ground band. The bottom of a Richmond
    # rowhouse elevation is often a dark porch or fence; using it as the wall
    # reference makes every white window look bright and every brick window
    # look like wall, so nothing is read.
    band_top, band_bottom = int(luminance.shape[0] * 0.30), int(luminance.shape[0] * 0.70)
    band = luminance[band_top:band_bottom]
    band_alpha = alpha[band_top:band_bottom]
    if band_alpha.any():
        wall_luma = float(np.median(band[band_alpha]))
        wall_colour = np.median(rgb[band_top:band_bottom][band_alpha], axis=0)
    else:
        wall_luma = float(np.median(luminance[alpha]))
        wall_colour = np.median(rgb[alpha], axis=0)
    dark = ((luminance < wall_luma * 0.62) & alpha).astype(np.uint8)
    dark = cv2.morphologyEx(dark, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    openings = _components(dark, rgb, alpha, ppm, "dark")
    # Painted walls (2100 E Broad) have windows that are neither dark nor bright
    # enough for the luma test; they are, however, much less saturated than the
    # painted wall around them. The second pass only adds boxes that do not
    # duplicate a dark reading.
    openings += [
        item for item in _low_saturation_openings(rgb, alpha, ppm, height_m)
        if not any(_overlaps(item, existing) > 0.35 for existing in openings)
    ]
    openings.sort(key=lambda item: (-item["v_m"], item["u_m"]))
    return {
        "rgb": rgb,
        "known": alpha,
        "ppm": ppm,
        "length_m": length_m,
        "height_m": height_m,
        "wall_luma": wall_luma,
        "wall_colour": [int(v) for v in wall_colour],
        "openings": openings,
    }


def _components(mask, rgb, alpha, ppm, detector):
    """Connected components of an opening mask, in metres."""
    count, labels, stats, _centroids = cv2.connectedComponentsWithStats(mask, connectivity=8)
    openings = []
    for index in range(1, count):
        x, y, w, h, area = stats[index]
        width_m, height_m_px = w / ppm, h / ppm
        if not (0.35 <= width_m <= 2.8 and 0.45 <= height_m_px <= 3.2):
            continue
        if area / max(w * h, 1) < 0.45:
            continue
        patch = labels[y : y + h, x : x + w] == index
        visible = float((alpha[y : y + h, x : x + w] & patch).sum() / max(patch.sum(), 1))
        openings.append(
            {
                "u_m": round(x / ppm, 3),
                "v_m": round((rgb.shape[0] - y - h) / ppm, 3),
                "w_m": round(width_m, 3),
                "h_m": round(height_m_px, 3),
                "bottom_m": round((rgb.shape[0] - (y + h)) / ppm, 3),
                "visible": round(visible, 3),
                "detector": detector,
            }
        )
    return openings


def _low_saturation_openings(rgb, alpha, ppm, photo_height_m):
    """Windows that contrast by paint saturation rather than by darkness.

    The wall colour is sampled from the visible pixels, so a pale painted wall
    and a red brick wall both work. Boxes must sit above the ground line, stay
    below 90 % of the photo height, keep a window aspect and fill most of their
    bounding rectangle, which rejects paint patches and roof texture.
    """
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV)
    saturation = hsv[:, :, 1].astype(np.float32) / 255.0
    wall_saturation = float(np.median(saturation[alpha])) if alpha.any() else 0.3
    threshold = max(0.14, wall_saturation * 0.62)
    candidate = ((saturation < threshold) & alpha).astype(np.uint8)
    candidate = cv2.morphologyEx(candidate, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
    candidate = cv2.morphologyEx(candidate, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    openings = _components(candidate, rgb, alpha, ppm, "low_saturation")
    kept = []
    for item in openings:
        if item["v_m"] < 0.7 or item["v_m"] + item["h_m"] > 0.9 * photo_height_m:
            continue
        if not 0.65 <= item["w_m"] <= 2.4:
            continue
        if not 1.05 <= item["h_m"] <= 2.5:
            continue
        kept.append(item)
    # Keep one box per window: the largest survives an overlap.
    kept.sort(key=lambda item: -(item["w_m"] * item["h_m"]))
    unique = []
    for item in kept:
        if not any(_overlaps(item, other) > 0.35 for other in unique):
            unique.append(item)
    return unique


def _cluster(values, tolerance):
    groups = []
    for value in sorted(values):
        if groups and value - groups[-1][-1] <= tolerance:
            groups[-1].append(value)
        else:
            groups.append([value])
    return [float(np.mean(group)) for group in groups]


def _material_from_colour(colour):
    r, g, b = colour
    maximum, minimum = max(colour), min(colour)
    saturation = 0 if maximum == 0 else (maximum - minimum) / maximum
    if saturation > 0.18 and r > g > b and r > 110:
        return "brick"
    if saturation < 0.14 and maximum > 170:
        return "painted"
    if saturation < 0.2 and maximum > 120:
        return "render"
    return "painted"


def _overlaps(first, second, threshold=0.35):
    left = max(first["u_m"], second["u_m"])
    right = min(first["u_m"] + first["w_m"], second["u_m"] + second["w_m"])
    bottom = max(first["v_m"], second["v_m"])
    top = min(first["v_m"] + first["h_m"], second["v_m"] + second["h_m"])
    if right <= left or top <= bottom:
        return 0.0
    intersection = (right - left) * (top - bottom)
    return intersection / max(1e-6, min(first["w_m"] * first["h_m"], second["w_m"] * second["h_m"]))


def _plausible(openings, photo_height_m):
    """An opening must sit on the wall, not in a roof or sky, to count as read.

    A door is flush with the ground, so its box starts at v = 0; window-like
    boxes still have to clear the ground line to avoid kerbs and shadows.
    """
    kept = []
    for item in openings:
        # A door box includes its threshold and often a transom, so it may be
        # taller than a window; it still must be narrow.
        door_like = item["v_m"] < 0.05 and item["h_m"] >= 1.55 and 0.55 <= item["w_m"] <= 1.8
        if item["v_m"] < (-0.02 if door_like else 0.2):
            continue
        if item["v_m"] + item["h_m"] > (
                0.9 if item.get("detector") == "low_saturation" else 0.75) * photo_height_m:
            continue
        max_height = 3.0 if door_like else 2.6
        if not 0.45 <= item["h_m"] <= max_height or not 0.4 <= item["w_m"] <= 2.6:
            continue
        kept.append(item)
    return kept


def estimate_eave(measured, total_height_m):
    """The wall stops at the eave; the OSM/GIS height includes the roof.

    Three explicit estimates are compared and the winning rule is recorded, so
    the drawing never presents this line as a measured wall top:
    the highest detected opening plus a head margin, a 55 % floor, and a 62 %
    ratio when nothing was detected at all.
    """
    plausible = _plausible(measured["openings"], measured["height_m"])
    ratio = measured["height_m"] * 0.62
    floor = max(3.2, measured["height_m"] * 0.55)
    # A door's head is not a window head: only window-like boxes set the eave.
    windows_only = [item for item in plausible
                    if not (item["v_m"] < 0.05 and item["h_m"] >= 1.55)]
    top = (max(item["v_m"] + item["h_m"] for item in windows_only) + 0.9) if windows_only else 0.0
    if not windows_only:
        if total_height_m >= 6.0:
            estimate = 0.86 * total_height_m
            source = ("GIS total height; no opening read on this masked view, so the "
                      "lower-storey-only 0.62 rule would flatten a two-storey house")
        else:
            estimate, source = ratio, "0.62 x photo height; no window detected on the wall"
    elif top >= 0.72 * total_height_m:
        estimate, source = top, "top of the highest detected opening + 0.9 m head margin"
    elif total_height_m >= 6.0:
        # A two-storey frontage whose upper windows were masked or washed out
        # reads as a single low row. Trust the GIS height and put the eave just
        # under the roof rather than turning the porch roof into the wall top.
        estimate = 0.86 * total_height_m
        source = ("GIS total height; the highest detected row would give only %.2f m "
                  "and is treated as a lower-storey read" % top)
    elif top >= floor:
        estimate, source = top, "top of the highest detected opening + 0.9 m head margin"
    else:
        estimate = floor
        source = ("0.55 x photo height floor; the highest detected opening would give "
                  "%.2f m" % top)
    # A wall is rarely lower than 55 % of the building; a low read usually means
    # only ground-floor openings were detected.
    value = min(total_height_m, max(3.2, floor, estimate))
    if value < max(3.2, floor, estimate) - 1e-6:
        source += " (clipped to the GIS height %.2f m)" % total_height_m
    return round(value, 3), source, plausible


def _band_colour(measured, v0, v1):
    rgb, known, ppm = measured["rgb"], measured["known"], measured["ppm"]
    height = rgb.shape[0]
    top = max(0, min(height, int(round(height - v1 * ppm))))
    bottom = max(0, min(height, int(round(height - v0 * ppm))))
    if bottom - top < 4:
        return None, 0
    selection = known[top:bottom]
    if selection.sum() < 300:
        return None, int(selection.sum())
    return [int(value) for value in np.median(rgb[top:bottom][selection], axis=0)], int(selection.sum())


def _material_bands(measured, eave):
    """Split the wall where its colour actually changes, so a two-tone frontage stays two-tone."""
    def mean_colour(v0, v1):
        rgb, known, ppm = measured["rgb"], measured["known"], measured["ppm"]
        height = rgb.shape[0]
        top = max(0, min(height, int(round(height - v1 * ppm))))
        bottom = max(0, min(height, int(round(height - v0 * ppm))))
        if bottom - top < 4:
            return None, 0
        selection = known[top:bottom]
        if selection.sum() < 150:
            return None, int(selection.sum())
        return np.median(rgb[top:bottom][selection], axis=0), int(selection.sum())

    candidates = []
    split = 0.32 * eave
    while split <= 0.82 * eave:
        lower, lower_pixels = mean_colour(0.0, split)
        upper, upper_pixels = mean_colour(split, eave)
        if lower is not None and upper is not None:
            distance = float(np.max(np.abs(lower - upper)))
            candidates.append((distance, split, lower, upper, lower_pixels, upper_pixels))
        split = round(split + 0.08, 3)
    if not candidates:
        return []
    distance, split, lower, upper, lower_pixels, upper_pixels = max(candidates, key=lambda item: item[0])
    if distance <= 40:
        whole, pixels = mean_colour(0.0, eave)
        if whole is None:
            return []
        lower, upper, split, lower_pixels, upper_pixels = whole, None, eave, pixels, 0
    bands = [(0.0, split, [int(v) for v in lower], lower_pixels)]
    if upper is not None and distance > 40:
        bands.append((split, eave, [int(v) for v in upper], upper_pixels))
    materials = []
    for v0, v1, colour, pixels in bands:
        material = _material_from_colour(colour)
        materials.append({
            "element": "wall",
            "band_m": [v0, v1],
            "label": MATERIAL_LABELS[material][0],
            "class": material,
            "hex": "#%02x%02x%02x" % tuple(colour),
            "evidence": "observed" if pixels >= 500 else "estimated",
            "class_evidence": "estimated",
            "sampled_pixels": pixels,
        })
    return materials


def build_openings(measured, eave, plausible, stories, story_rows):
    """Detected openings plus a periodic model for the cells the detector missed."""
    detected = plausible
    length_m = measured["length_m"]
    doors = [item for item in detected if item["bottom_m"] < 0.5 and item["h_m"] >= 1.55]
    windows = [item for item in detected if item not in doors]
    bay_centres = _cluster([item["u_m"] + item["w_m"] / 2 for item in windows], 0.8) if windows else []
    count = min(6, max(1, round(length_m / ESTIMATES["bay_spacing_m"])))
    if len(bay_centres) >= 2:
        observed = sorted(bay_centres)
        observed_spacing = float(np.median(np.diff(observed)))
        spacing = observed_spacing
        if not 1.6 <= spacing <= 4.2:
            spacing = ESTIMATES["bay_spacing_m"]
        # When the read columns are widely spaced and cover little of the wall,
        # the blank margins are real: keep the read columns and model nothing
        # beyond them. A tight cluster of fragments (2101) still gets the grid.
        span = max(observed) - min(observed)
        if observed_spacing >= 1.8 and span <= 0.45 * length_m:
            bay_centres = observed
        else:
            anchor = min(bay_centres, key=lambda centre: abs(centre - length_m / 2))
            centres = [anchor]
            while centres[0] - spacing > 0.55:
                centres.insert(0, centres[0] - spacing)
            while centres[-1] + spacing < length_m - 0.55:
                centres.append(centres[-1] + spacing)
            bay_centres = centres[:6]
    else:
        bay_centres = [length_m * (index + 0.5) / count for index in range(count)]
    if story_rows:
        story_centres = sorted(story_rows)
    else:
        story_centres = [eave * (index + 0.55) / max(1, stories) for index in range(max(1, stories))]
    openings = []
    for item in detected:
        # A box smaller than a window, or clipped by the crop edge, marks an
        # opening but cannot measure its extent. Keep the station, call the
        # extent estimated so no fragment is presented as a measured window.
        fragment = bool(item["w_m"] < 0.7 or item["h_m"] < 1.0
                        or item["u_m"] < 0.2 or item["u_m"] + item["w_m"] > length_m - 0.2)
        openings.append({
            "kind": "door" if item in doors else "window",
            "u_m": item["u_m"],
            "v_m": item["v_m"],
            "w_m": item["w_m"],
            "h_m": item["h_m"],
            "evidence": "observed" if item["visible"] >= 0.55 and not fragment else "estimated",
            "visible_fraction": item["visible"],
            "fragment": fragment,
            "pixel_evidence": ("%s detector on the registered rectification"
                               % (item.get("detector") or "dark").replace("_", "-")),
            "generated": False,
        })
    if doors:
        door_centre = doors[0]["u_m"] + doors[0]["w_m"] / 2
        door_bay = int(np.argmin([abs(centre - door_centre) for centre in bay_centres]))
    else:
        # A modelled door claims its bay first, so no window is stacked on it.
        # Where a read ground-floor window occupies that bay, put the door in a
        # clear gap between read windows (or in a free bay) instead of on top.
        door_bay, bay_centres = _place_modelled_door(openings, bay_centres, length_m)
    for story_index, story_centre in enumerate(sorted(story_centres)):
        for bay_index, bay_centre in enumerate(bay_centres):
            if story_index == 0 and door_bay == bay_index:
                continue
            candidate = {
                "u_m": bay_centre - ESTIMATES["window_width_m"] / 2,
                "v_m": max(0.35, story_centre - ESTIMATES["window_height_m"] / 2),
                "w_m": ESTIMATES["window_width_m"],
                "h_m": ESTIMATES["window_height_m"],
            }
            if any(_overlaps(candidate, item) > 0.3 for item in openings):
                continue
            openings.append({
                "kind": "window",
                "u_m": round(candidate["u_m"], 3),
                "v_m": round(candidate["v_m"], 3),
                "w_m": ESTIMATES["window_width_m"],
                "h_m": ESTIMATES["window_height_m"],
                "evidence": "estimated",
                "visible_fraction": 0.0,
                "pixel_evidence": "periodic bay model anchored on detected openings",
                "generated": True,
            })
    if not doors:
        bay = bay_centres[door_bay]
        openings.append({
            "kind": "door",
            "u_m": round(bay - ESTIMATES["door_width_m"] / 2, 3),
            "v_m": 0.0,
            "w_m": ESTIMATES["door_width_m"],
            "h_m": ESTIMATES["door_height_m"],
            "evidence": "estimated",
            "visible_fraction": 0.0,
            "pixel_evidence": "no door read; centred on the bay grid",
            "generated": True,
        })
    openings.sort(key=lambda item: (-item["v_m"], item["u_m"]))
    return openings, doors, windows, bay_centres, story_centres


def _place_modelled_door(openings, bay_centres, length_m):
    """Choose a door station that no read opening occupies."""
    centres = list(bay_centres)
    half = ESTIMATES["door_width_m"] / 2

    def clear(centre):
        rect = {"u_m": centre - half, "v_m": 0.0,
                "w_m": ESTIMATES["door_width_m"], "h_m": ESTIMATES["door_height_m"]}
        return all(_overlaps(rect, item) < 0.05 for item in openings)

    ground = sorted(item["u_m"] + item["w_m"] / 2 for item in openings
                    if item.get("v_m", 99) < 2.2)
    if len(ground) >= 2:
        gaps = sorted(((a + b) / 2 for a, b in zip(ground, ground[1:])),
                      key=lambda centre: abs(centre - length_m / 2))
        for centre in gaps:
            if clear(centre):
                centres = sorted(centres + [centre])
                return centres.index(centre), centres

    index = len(centres) // 2
    if not clear(centres[index]):
        free = [i for i, centre in enumerate(centres) if clear(centre)]
        if free:
            index = min(free, key=lambda i: abs(centres[i] - length_m / 2))
    return index, centres


def profile_from_measurement(record, building, wall, row, measured):
    length_m = measured["length_m"]
    total_height_m = round(float(wall["roof_m"]) - min(float(v) for v in wall["base_m"]), 3)
    eave, eave_source, plausible = estimate_eave(measured, total_height_m)
    detected_rows = _cluster([item["v_m"] + item["h_m"] / 2 for item in plausible], 0.9)
    # A fragment marks a row but cannot measure it; only complete read boxes
    # support the observed storey claim.
    complete_rows = _cluster([
        item["v_m"] + item["h_m"] / 2 for item in plausible
        if not (item["w_m"] < 0.7 or item["h_m"] < 1.0
                or item["u_m"] < 0.2 or item["u_m"] + item["w_m"] > length_m - 0.2)
    ], 0.9)
    stories = max(len(detected_rows), max(1, int(round(eave / 3.2))))
    # The detector often reads only the ground floor. Complete the storey
    # rhythm up the wall so the design elevation has the right number of rows;
    # generated rows stay estimated and are flagged in counts/flags.
    story_rows = list(detected_rows)
    spacing = 3.3
    while len(story_rows) < stories:
        if story_rows and min(story_rows) - spacing > 0.9:
            story_rows.insert(0, round(min(story_rows) - spacing, 3))
        elif story_rows:
            story_rows.append(round(max(story_rows) + spacing, 3))
        else:
            story_rows.append(round(1.6 + spacing * len(story_rows), 3))
    story_rows = [row for row in story_rows if row < eave - 0.4][:max(1, stories)]
    openings, doors, windows, bays, story_centres = build_openings(
        measured, eave, plausible, stories, story_rows)
    observed_windows = sum(1 for item in openings
                           if item["kind"] == "window" and item["evidence"] == "observed")
    observed_doors = sum(1 for item in openings
                         if item["kind"] == "door" and item["evidence"] == "observed")
    observed_share = float(measured["known"].mean())
    door = next((item for item in openings if item["kind"] == "door" and not item["generated"]),
                next(item for item in openings if item["kind"] == "door"))
    # A two-tone wall is only split when the image actually shows more than one
    # storey row; otherwise the upper band would sample the roof.
    materials = _material_bands(measured, eave) if len(story_rows) >= 2 else []
    if not materials:
        colour = [int(v) for v in measured["wall_colour"]]
        material = _material_from_colour(colour)
        materials = [{
            "element": "wall", "band_m": [0.0, eave],
            "label": MATERIAL_LABELS[material][0], "class": material,
            "hex": "#%02x%02x%02x" % tuple(colour), "evidence": "estimated",
            "class_evidence": "estimated", "sampled_pixels": 0,
        }]
    features = {
        "stories": {
            "value": max(1, stories),
            "evidence": "observed" if len(complete_rows) >= 2 else "estimated",
            "detected_rows": len(detected_rows),
            "modelled_rows": max(0, stories - len(detected_rows)),
            "method": ("two complete read rows" if len(complete_rows) >= 2
                       else "detected rows completed to the GIS-height storey rhythm; "
                            "missing rows are estimated"),
        },
        "bays": [
            {"index": index, "centre_m": round(centre, 3),
             "evidence": "observed" if any(
                 abs(centre - (opening["u_m"] + opening["w_m"] / 2)) < 0.45
                 and opening["evidence"] == "observed" for opening in openings) else "estimated"}
            for index, centre in enumerate(bays, start=1)
        ],
        "openings": openings,
        "door": {
            "u_m": round(door["u_m"] + door["w_m"] / 2, 3),
            "w_m": round(door["w_m"], 3),
            "h_m": round(door["h_m"], 3),
            "evidence": door["evidence"],
        },
        "cornice": {
            "present": True,
            "evidence": "estimated",
            "height_m": ESTIMATES["cornice_height_m"],
            "depth_m_estimated": ESTIMATES["cornice_depth_m"],
            "note": "band at the wall head; presence and depth are the concept-art simplification",
        },
        "materials": materials,
        "porch": {
            "present": bool(door["kind"] == "door" and eave > 4.5),
            "depth_m_estimated": ESTIMATES["porch_depth_m"],
            "rise_m_estimated": ESTIMATES["porch_rise_m"],
            "evidence": "estimated",
            "note": "projecting porch/stoop; depth cannot be measured from a single elevation",
        },
        "bay_window": {
            "present": False,
            "projection_m_estimated": ESTIMATES["bay_projection_m"],
            "evidence": "unknown",
            "note": "a front-on elevation cannot distinguish a shallow bay from a flush window; no bay is modelled without a side view",
        },
        "chimneys": {
            "present": bool(total_height_m >= 6.0),
            "count": 1 if total_height_m >= 6.0 else 0,
            "height_m_estimated": ESTIMATES["chimney_height_m"],
            "evidence": "estimated",
            "note": "inferred from the row's existing chimney rhythm; no roof view measured",
        },
        "roof_change": {
            "relative_height_m": round(max(0.0, total_height_m - eave), 2),
            "eave_m": eave,
            "total_height_m": total_height_m,
            "eave_source": eave_source,
            "evidence": "estimated",
            "note": "wall stops at an estimated eave; the remaining GIS height is modelled as roof",
        },
    }
    unknown = 1.0 - observed_share
    quality_limits = common.read(common.ROOT / "data/facade_pilot.json")["quality"]
    budget = float(quality_limits["max_missing_fraction"])
    return {
        "schema": "rva-facade-pilot/profile/1",
        "building_id": row["building_id"],
        "wall_id": row["wall_id"],
        "address": row["address"],
        "side": row["side"],
        "street": row["street"],
        "street_number": row["tags"].get("addr:housenumber"),
        "evidence_class": "registered_rectification",
        "status": "supported",
        "source": record,
        "orientation": {
            "a_xz": row["wall_a_xz"],
            "b_xz": row["wall_b_xz"],
            "outward_xz": row["outward_xz"],
            "left_right": row["side"],
            "mirror_check": "u increases from a_xz to b_xz; outward normal points to the street",
        },
        "dimensions": {
            "length_m": round(length_m, 3),
            "photo_height_m": round(measured["height_m"], 3),
            "wall_height_m": eave,
            "eave_m": eave,
            "eave_source": eave_source,
            "total_height_m": total_height_m,
            "base_m": [round(float(v), 3) for v in wall["base_m"]],
            "roof_m": round(float(wall["roof_m"]), 3),
            "pixels_per_metre": measured["ppm"],
        },
        "features": features,
        "counts": {
            "windows": sum(1 for item in openings if item["kind"] == "window"),
            "doors": sum(1 for item in openings if item["kind"] == "door"),
            "bays": len(bays),
            "observed_windows": observed_windows,
            "observed_doors": observed_doors,
            # Everything not read is modelled: periodic cells, fragments snapped
            # to the bay, and the fallback rows. The two numbers always sum.
            "modelled_windows": sum(1 for item in openings if item["kind"] == "window") - observed_windows,
            "observed_openings": observed_windows + observed_doors,
            "estimated_openings": sum(1 for item in openings if item["evidence"] == "estimated"),
        },
        "unknown_fraction": round(unknown, 4),
        "quality": {
            "max_missing_fraction": budget,
            "missing_fraction": round(unknown, 4),
            "missing_fraction_pass": unknown <= budget,
            "min_effective_ppm": quality_limits["min_effective_ppm"],
            "effective_ppm": measured["ppm"],
            "effective_ppm_pass": measured["ppm"] >= quality_limits["min_effective_ppm"],
            "note": "Project thresholds from data/facade_pilot.json; geometric limits are recorded by the frozen rectification index.",
        },
        "flags": sorted(
            {"COVERAGE_OBSERVED" if observed_share >= 0.5 else "LOW_COVERAGE"}
            | ({"DOOR_NOT_READ"} if not doors else set())
            | ({"PARTIAL_MASK"} if unknown > 0.25 else set())
            | ({"OPENINGS_PARTLY_MODELLED"}
               if any(item["generated"] or item.get("fragment") for item in openings) else set())
            | ({"OVER_MASK_BUDGET"} if unknown > budget else set())
        ),
    }

def profile_fallback(row, building):
    """Data-driven fallback: dimensions from GIS, rhythm from the concept art."""
    length = float(row["wall_length_m"])
    height = float(building["height_m"])
    stories = max(1, min(4, round(height / ESTIMATES["story_height_m"])))
    bays = max(1, round(length / ESTIMATES["bay_spacing_m"]))
    openings = []
    door_bay = bays // 2
    for bay in range(bays):
        centre = length * (bay + 0.5) / bays
        for storey in range(stories):
            if storey == 0 and bay == door_bay:
                openings.append(
                    {
                        "kind": "door",
                        "u_m": round(centre - ESTIMATES["door_width_m"] / 2, 3),
                        "v_m": 0.0,
                        "w_m": ESTIMATES["door_width_m"],
                        "h_m": ESTIMATES["door_height_m"],
                        "evidence": "estimated",
                        "visible_fraction": 0.0,
                        "pixel_evidence": "none; generated from GIS width and concept-art rhythm",
                        "generated": True,
                    }
                )
            else:
                v = height * (storey + 0.55) / stories
                openings.append(
                    {
                        "kind": "window",
                        "u_m": round(centre - ESTIMATES["window_width_m"] / 2, 3),
                        "v_m": round(max(0.35, v - ESTIMATES["window_height_m"] / 2), 3),
                        "w_m": ESTIMATES["window_width_m"],
                        "h_m": ESTIMATES["window_height_m"],
                        "evidence": "estimated",
                        "visible_fraction": 0.0,
                        "pixel_evidence": "none; generated from GIS width and concept-art rhythm",
                        "generated": True,
                    }
                )
    material = "brick" if building["tags"].get("building:material") in (None, "brick") else "painted"
    return {
        "schema": "rva-facade-pilot/profile/1",
        "building_id": row["building_id"],
        "wall_id": row["wall_id"],
        "address": row["address"],
        "side": row["side"],
        "street": row["street"],
        "street_number": row["tags"].get("addr:housenumber"),
        "evidence_class": "procedural_fallback",
        "status": "fallback",
        "source": {"reason": row.get("evidence_class", "unsupported"), "pixels": "none"},
        "orientation": {
            "a_xz": row["wall_a_xz"],
            "b_xz": row["wall_b_xz"],
            "outward_xz": row["outward_xz"],
            "left_right": row["side"],
            "mirror_check": "u increases from a_xz to b_xz; outward normal points to the street",
        },
        "dimensions": {
            "length_m": round(length, 3),
            "photo_height_m": None,
            "wall_height_m": round(height, 3),
            "eave_m": round(height, 3),
            "eave_source": "no elevation; the whole GIS height is modelled as wall",
            "total_height_m": round(height, 3),
            "base_m": [round(float(v), 3) for v in row["base_m"]],
            "roof_m": round(float(row["roof_m"]), 3),
            "pixels_per_metre": None,
        },
        "features": {
            "stories": {"value": stories, "evidence": "estimated", "method": "height / 3.15 m"},
            "bays": [
                {"index": index + 1, "centre_m": round(length * (index + 0.5) / bays, 3),
                 "evidence": "estimated"}
                for index in range(bays)
            ],
            "openings": openings,
            "door": {
                "u_m": round(length * (door_bay + 0.5) / bays, 3),
                "w_m": ESTIMATES["door_width_m"],
                "h_m": ESTIMATES["door_height_m"],
                "evidence": "estimated",
                "reason": "no rectified elevation; centred on the GIS frontage",
            },
            "cornice": {
                "present": True,
                "evidence": "estimated",
                "height_m": ESTIMATES["cornice_height_m"],
                "depth_m_estimated": ESTIMATES["cornice_depth_m"],
                "note": "row rhythm from the concept art",
            },
            "materials": [
                {
                    "element": "wall",
                    "band_m": [0.0, round(height, 3)],
                    "label": MATERIAL_LABELS[material][0],
                    "class": material,
                    "hex": common.PALETTE["brick_red" if material == "brick" else "clapboard"],
                    "evidence": "estimated",
                    "class_evidence": "estimated",
                    "sampled_pixels": 0,
                }
            ],
            "porch": {
                "present": stories <= 3,
                "depth_m_estimated": ESTIMATES["porch_depth_m"],
                "rise_m_estimated": ESTIMATES["porch_rise_m"],
                "evidence": "estimated",
                "note": "fallback geometry; no elevation evidence",
            },
            "bay_window": {
                "present": False,
                "projection_m_estimated": ESTIMATES["bay_projection_m"],
                "evidence": "unknown",
                "note": "no elevation or side view; left flat rather than invented",
            },
            "chimneys": {
                "present": height >= 6.0,
                "count": 1 if height >= 6.0 else 0,
                "height_m_estimated": ESTIMATES["chimney_height_m"],
                "evidence": "estimated",
                "note": "fallback geometry; no roof view measured",
            },
            "roof_change": {
                "relative_height_m": round(height, 2),
                "evidence": "estimated",
                "note": "from the locked OSM/district height",
            },
        },
        "counts": {
            "windows": sum(1 for item in openings if item["kind"] == "window"),
            "doors": sum(1 for item in openings if item["kind"] == "door"),
            "bays": bays,
            "observed_windows": 0,
            "observed_doors": 0,
            "modelled_windows": sum(1 for item in openings if item["kind"] == "window"),
            "observed_openings": 0,
            "estimated_openings": len(openings),
        },
        "unknown_fraction": 1.0,
        "quality": {
            "max_missing_fraction": float(common.read(common.ROOT / "data/facade_pilot.json")["quality"]["max_missing_fraction"]),
            "missing_fraction": 1.0,
            "missing_fraction_pass": False,
            "note": "No elevation evidence, so no photo quality claim is made.",
        },
        "flags": ["NO_ELEVATION_EVIDENCE", "PROCEDURAL_FALLBACK"],
    }


def _unknown_mask(profile, width, height):
    """Unknown pixels of the source elevation, resized onto the drawing box."""
    source = (profile.get("source") or {}).get("unknown_image")
    if not source:
        return np.zeros((height, width), dtype=bool)
    path = common.ROOT / source
    if not path.exists():
        return np.zeros((height, width), dtype=bool)
    array = np.asarray(Image.open(path).convert("L"))
    resized = cv2.resize(array, (width, height), interpolation=cv2.INTER_NEAREST)
    return resized > 0


def draw_elevation(profile, path, ppm=48, margin=90):
    """Clean design elevation drawn from the profile, with a metric scale bar."""
    length = float(profile["dimensions"]["length_m"])
    height = float(profile["dimensions"]["wall_height_m"])
    width_px = int(length * ppm)
    height_px = int(height * ppm)
    # Fallback frontages can be only three metres wide; keep enough width for
    # the title, subtitle and evidence legend instead of clipping them.
    canvas_width = max(width_px + margin * 2, 620)
    canvas = Image.new("RGB", (canvas_width, height_px + margin * 2 + 110), common.PALETTE["paper"])
    draw = ImageDraw.Draw(canvas)
    left, top = margin, margin + 34
    ground = top + height_px
    features = profile["features"]
    palette_class = {"brick": "brick_red", "painted": "clapboard", "render": "brick_buff", "stone": "stone"}
    def colour(hex_value, fallback):
        try:
            return tuple(int(hex_value.lstrip("#")[index:index + 2], 16) for index in (0, 2, 4))
        except (ValueError, AttributeError):
            return tuple(int(round(channel * 255)) for channel in fallback[:3])

    wall = features["materials"][0]
    observed = profile.get("model_material") or {}
    wall_class = observed.get("class") or wall["class"]
    wall_hex = observed.get("hex") or wall.get("hex")
    wall_fill = colour(wall_hex, common.PALETTE[palette_class.get(wall_class, "brick_red")]) if wall_hex else common.PALETTE[palette_class.get(wall_class, "brick_red")]
    roof_fill = common.PALETTE["slate"]
    trim = common.PALETTE["trim_pale"]
    roof_cap = min(0.9, height * 0.16) * ppm

    def box(u, v, w, h, fill, outline=None, width=2):
        draw.rectangle(
            [left + u * ppm, ground - (v + h) * ppm, left + (u + w) * ppm, ground - v * ppm],
            fill=fill, outline=outline, width=width,
        )

    box(0, 0, length, height, wall_fill, common.PALETTE["ink"], 2)
    for band in features["materials"][1:]:
        v0, v1 = (float(v) for v in band.get("band_m", [0.0, height]))
        box(0, v0, length, max(0.05, v1 - v0),
            colour(band.get("hex"), common.PALETTE[palette_class.get(band["class"], "clapboard")]))
    draw.polygon(
        [(left, top), (left + width_px, top), (left + width_px, top - roof_cap * 0.6),
         (left, top + roof_cap * 0.35)],
        fill=roof_fill, outline=common.PALETTE["ink"],
    )
    draw.line([(left - 40, ground), (left + width_px + 40, ground)], fill=common.PALETTE["ink"], width=3)
    for opening in features["openings"]:
        observed = opening["evidence"] == "observed"
        box(opening["u_m"], opening["v_m"], opening["w_m"], opening["h_m"],
            trim, common.PALETTE["ink"], 2)
        inset = 0.07
        fill = common.PALETTE["glass"] if opening["kind"] == "window" else common.PALETTE["door_teal"]
        box(opening["u_m"] + inset, opening["v_m"] + inset,
            max(0.1, opening["w_m"] - 2 * inset), max(0.1, opening["h_m"] - 2 * inset), fill)
        if opening["kind"] == "window":
            box(opening["u_m"] + inset, opening["v_m"] + opening["h_m"] * 0.5 - 0.02,
                opening["w_m"] - 2 * inset, 0.05, trim)
            box(opening["u_m"] + opening["w_m"] * 0.5 - 0.025, opening["v_m"] + inset,
                0.05, opening["h_m"] - 2 * inset, trim)
        if not observed:
            # Estimated openings carry a dashed frame so the drawing is never
            # mistaken for a measured survey.
            for offset in range(0, int(max(2, opening["h_m"] * ppm)), 14):
                y = ground - (opening["v_m"] * ppm) - offset
                draw.line([(left + opening["u_m"] * ppm, y),
                           (left + opening["u_m"] * ppm + 5, y)], fill=common.PALETTE["estimated"], width=2)
    cornice = features["cornice"]
    box(-0.05, height - cornice["height_m"], length + 0.1, cornice["height_m"],
        trim, common.PALETTE["ink"], 2)
    if features["porch"]["present"]:
        # A stoop is drawn centred on the door, as separate geometry.
        width = max(1.4, min(2.2, length * 0.18))
        centre = float(features["door"]["u_m"])
        u0 = max(0.0, min(length - width, centre - width / 2))
        draw.rectangle([left + u0 * ppm, ground, left + (u0 + width) * ppm, ground + 16],
                       fill=common.PALETTE["stone"], outline=common.PALETTE["ink"])
        for column in (u0 + 0.06, u0 + width - 0.18):
            draw.rectangle([left + column * ppm, ground - 2.45 * ppm,
                            left + (column + 0.12) * ppm, ground],
                           fill=trim, outline=common.PALETTE["ink"])
        draw.rectangle([left + u0 * ppm, ground - 2.8 * ppm,
                        left + (u0 + width) * ppm, ground - 2.45 * ppm],
                       fill=trim, outline=common.PALETTE["ink"])
    if features["porch"].get("full_width"):
        # Full-width porch drawn as an open outline so the wall and openings
        # stay readable.  Presence is observed; depth is the documented estimate.
        deck_y = ground - 0.20 * ppm
        draw.line([(left, deck_y), (left + width_px, deck_y)], fill=common.PALETTE["ink"], width=3)
        draw.rectangle([left, ground - 3.02 * ppm, left + width_px, ground - 2.78 * ppm],
                       outline=common.PALETTE["estimated"], width=2)
        draw.line([(left, ground - 0.92 * ppm), (left + width_px, ground - 0.92 * ppm)],
                  fill=common.PALETTE["estimated"], width=2)
        for column in (0.30, length / 2, length - 0.30):
            draw.rectangle([left + (column - 0.06) * ppm, ground - 2.78 * ppm,
                            left + (column + 0.06) * ppm, deck_y],
                           fill=trim, outline=common.PALETTE["ink"])
        draw.text((left + 6, ground - 2.72 * ppm), "porch: observed, depth estimated",
                  fill=common.PALETTE["estimated"], font=_font(11))
    if features["chimneys"]["present"]:
        chimney_u = length * 0.78
        draw.rectangle(
            [left + chimney_u * ppm,
             top - roof_cap * 0.6 - features["chimneys"]["height_m_estimated"] * ppm * 0.35,
             left + (chimney_u + ESTIMATES["chimney_width_m"]) * ppm, top - roof_cap * 0.3],
            fill=common.PALETTE["brick_red"], outline=common.PALETTE["ink"],
        )
    if profile["status"] == "supported" and profile["unknown_fraction"] > 0.02:
        mask = _unknown_mask(profile, width_px, height_px)
        overlay = Image.new("RGBA", (width_px, height_px), (0, 0, 0, 0))
        overlay_draw = ImageDraw.Draw(overlay)
        for offset in range(-height_px, width_px, 12):
            overlay_draw.line([(offset, height_px), (offset + height_px, 0)], fill=(90, 90, 90, 255), width=2)
        alpha = Image.fromarray(np.where(mask, 70, 0).astype(np.uint8), "L")
        overlay.putalpha(alpha)
        canvas.paste(Image.alpha_composite(canvas.crop((left, top, left + width_px, top + height_px)).convert("RGBA"), overlay).convert("RGB"), (left, top))
        draw.text((left + 6, ground - 20),
                  "unknown {:.0f}% masked on source".format(profile["unknown_fraction"] * 100),
                  fill=common.PALETTE["ink"], font=_font(13))
    bar_y = ground + 42
    for index in range(int(length)):
        if index % 2 == 0:
            draw.rectangle([left + index * ppm, bar_y, left + (index + 1) * ppm, bar_y + 8],
                           fill=common.PALETTE["ink"])
    draw.text((left, bar_y + 12), "0", fill=common.PALETTE["ink"], font=_font(12))
    draw.text((left + width_px - 18, bar_y + 12), "{:.1f} m".format(length),
              fill=common.PALETTE["ink"], font=_font(12))
    draw.text((left + width_px / 2 - 60, bar_y + 12), "1 m segments", fill=common.PALETTE["ink"], font=_font(12))
    draw.text((margin, 16),
              "{} · {} · {} side".format(profile["address"], profile["wall_id"].rsplit("/", 1)[-1], profile["side"]),
              fill=common.PALETTE["ink"], font=_font(20))
    def wrap_text(text, font, max_width):
        lines, current = [], ""
        for word in text.split():
            candidate = (current + " " + word).strip()
            if current and draw.textlength(candidate, font=font) > max_width:
                lines.append(current)
                current = word
            else:
                current = candidate
        if current:
            lines.append(current)
        return lines

    subtitle_font = _font(13)
    subtitle = "{} · {:.2f} m x {:.2f} m to an estimated eave · design elevation".format(
        profile["evidence_class"].replace("_", " "),
        profile["dimensions"]["length_m"], profile["dimensions"]["wall_height_m"])
    for line_index, line in enumerate(wrap_text(subtitle, subtitle_font, canvas_width - margin * 2)[:3]):
        draw.text((margin, 44 + line_index * 16), line,
                  fill=common.PALETTE["ink"], font=subtitle_font)
    legend_y = ground + 66
    entries = [("observed", common.PALETTE["observed"]),
               ("estimated", common.PALETTE["estimated"]),
               ("unknown", common.PALETTE["unknown"])]
    x = left
    for label, colour in entries:
        draw.rectangle([x, legend_y, x + 14, legend_y + 14], fill=colour, outline=common.PALETTE["ink"])
        draw.text((x + 20, legend_y), label, fill=common.PALETTE["ink"], font=_font(12))
        x += 110
    flag_font = _font(12)
    for line_index, line in enumerate(wrap_text("flags: " + ", ".join(profile["flags"]),
                                                 flag_font, canvas_width - margin * 2)[:2]):
        draw.text((left, legend_y + 24 + line_index * 14), line,
                  fill=common.PALETTE["ink"], font=flag_font)
    canvas.save(path)
    return path


def build_all(ppm=48):
    index = common.read(common.OUT / "elevations" / "index.json")
    inventory = {row["wall_id"]: row for row in common.read(common.OUT / "inventory.json")["inventory"]}
    buildings = {b["id"]: b for b in common.load_buildings()}
    profiles = []
    drawings = common.OUT / "drawings"
    drawings.mkdir(parents=True, exist_ok=True)
    for entry in index["walls"]:
        row = inventory[entry["wall_id"]]
        building = buildings[entry["building_id"]]
        wall = next(item for item in building["walls"] if item["id"] == entry["wall_id"])
        profile = None
        if entry["status"] == "supported":
            measured = measure(entry)
            if measured is not None:
                profile = profile_from_measurement(entry, building, wall, row, measured)
                if not measured["openings"]:
                    profile["flags"] = sorted(set(profile["flags"]) | {"NO_OPENINGS_READ"})
        if profile is None:
            profile = profile_fallback(row, building)
        profile["drawing"] = str(
            (drawings / (common.slug(entry["wall_id"]) + ".png")).relative_to(common.ROOT)
        ).replace("\\", "/")
        draw_elevation(profile, common.ROOT / profile["drawing"], ppm)
        profiles.append(profile)
        print(profile["wall_id"].rsplit("/", 1)[-1], profile["status"],
              profile["counts"], profile["flags"], flush=True)
    common.write(common.OUT / "profiles.json", {"schema": "rva-facade-pilot/profiles/1", "profiles": profiles})
    return profiles


def main():
    profiles = build_all()
    print("review sheet is generated by tools.facade_pilot.report")
    supported = sum(1 for profile in profiles if profile["status"] == "supported")
    print("profiles %d, supported %d" % (len(profiles), supported))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
