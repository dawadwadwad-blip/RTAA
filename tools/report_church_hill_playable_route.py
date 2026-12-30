"""Rank the frozen Church Hill walls using local route and photo evidence."""

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

from facade_area import OUT, ROOT
from facade_batch_delivery import sheet
from facade_route_views import prepare
from report_church_hill_school_roof import paired_frames
from world_pipeline_core import read, write

DEST = OUT / "playable-slice"
BATCH = OUT / "ten-building-batch"


def projected_width(wall, route, viewport=1280, fov=69):
    center = np.asarray(route["target"])[[0, 2]]
    start = np.asarray(route["samples"][len(route["samples"]) // 2])[[0, 2]]
    forward = center - start
    distance = np.linalg.norm(forward)
    if distance <= .001:
        return None
    forward /= distance
    offsets = np.array([wall["a_xz"], wall["b_xz"]]) - start
    depth = offsets @ forward
    if min(depth) <= 0:
        return None
    right = np.array([-forward[1], forward[0]])
    pixels = viewport * (0.5 + (offsets @ right) / depth / (2 * math.tan(math.radians(fov / 2))))
    return round(abs(np.diff(pixels.clip(0, viewport))[0]), 1)


def visible_sampling(wall, observation, crop, unobstructed):
    corners = observation.get("provisional_wall_outline_px")
    if not (observation.get("candidate_lists_wall") and observation["front_distance_m"] >= 1
            and not observation["footprint_midpoint_blockers"] and corners and unobstructed >= .15):
        return None
    # At mid-height, compare the crop's nominal horizontal wall sampling and
    # the portion of that segment inside the raster. Pose and masks remain approximate.
    ab = np.array(corners)
    left, right = (ab[0] + ab[1]) * .5, (ab[2] + ab[3]) * .5
    with Image.open(crop) as image:
        width, height = image.size
    if max(left[1], right[1]) >= height or min(left[1], right[1]) <= 0:
        return None
    span = abs(right[0] - left[0])
    pixel_interval = abs(np.clip(right[0], 0, width) - np.clip(left[0], 0, width))
    if span < 8 or pixel_interval < 8:
        return None
    density = span / wall["length_m"]
    return {"nominal_ppm_at_midheight": round(float(density), 1),
            "in_frame_midheight_interval_m": round(float(pixel_interval / density), 1)}


def main():
    ledger = {row["building_id"]: row for row in read(BATCH / "ledger.json")}
    fixtures = read(BATCH / "camera-fixture/fixture.json")
    aligned = {row["building_id"]: row for row in read(BATCH / "wall-alignment/report.json")["buildings"]}
    masks = {(row["wall_id"], row["source_id"]): row
             for row in read(BATCH / "obstruction-review/report.json")["views"]}
    panoramas = {str(row["id"]): row for row in read(OUT / "lab/cache/panos.json")["panos"]}
    quality = {row["source_id"]: row for row in read(ROOT / "outputs/automation/photo-quality.json")["photos"]}
    finishes = read(ROOT / "godot/station_trial/assets/church_hill_facades/finishes.json")
    if len(ledger) != 10 or set(ledger) != {row["building_id"] for row in fixtures["buildings"]}:
        raise ValueError("Route evidence must use the frozen ten-building ledger")
    routes = {row["name"]: row for row in read(prepare(building_ids=[bid.split("/")[-1] for bid in ledger],
                                                        output=DEST / "all-route-views.json"))}
    rows = []
    for building in fixtures["buildings"]:
        bid = building["building_id"]
        suffix = bid.split("/")[-1]
        item = ledger[bid]
        wall = next(row for row in building["walls"] if row["wall"]["id"] == item["camera_wall_id"])
        groups = {row["pid"]: row for row in wall["groups"]}
        source_views = {row["source_id"]: row for row in aligned.get(bid, {}).get("views", [])
                        if aligned[bid]["wall_id"] == item["camera_wall_id"]}
        approaches = []
        for mode in ("drive", "walk"):
            route = routes.get(f"{suffix}-{mode}")
            if route is None:
                continue
            score = float(route["visibility_score"])
            approaches.append({"mode": mode, "street": route["street"], "sightline_score": score,
                               "projected_width_px": projected_width(wall["wall"], route) if score > 0 else None})
        photos = []
        for crop in item["candidates"]:
            pid = crop["source_id"]
            observation = source_views.get(pid, {})
            metadata = panoramas.get(pid, {})
            mask = masks.get((item["camera_wall_id"], pid), {})
            group = groups.get(pid, {})
            visible = mask.get("projected_available_fraction")
            blocked = mask.get("union_bbox_fraction_of_available_pixels")
            span = group.get("span_px")
            usable = (visible or 0.0) * (1 - (blocked if blocked is not None else 1))
            photos.append({"id": pid, "crop": crop["crop"], "creator": observation.get("creator", metadata.get("creator")),
                           "license": observation.get("license"), "source": observation.get("source_url"),
                           "obstruction_proxy": blocked, "available_fraction": visible,
                           "panorama_px_per_m": round(span / wall["wall"]["length_m"], 1) if span else None,
                           "bearing_deg": group.get("bearing"), "near_duplicate_ids": group.get("near_duplicate_ids", []),
                           "xz": fixtures["cameras"].get(pid, {}).get("xz"), "sequence": metadata.get("sequence"),
                           "similar_crop": quality.get(pid, {}).get("possible_duplicate"),
                           "crop_wall_sampling": visible_sampling(wall["wall"], observation, ROOT/crop["crop"], usable),
                           "footprint_blockers": observation.get("footprint_midpoint_blockers")})
        priority = max((row["sightline_score"] for row in approaches), default=0)
        best_available = max(
            (row["available_fraction"] * (1 - row["obstruction_proxy"]) for row in photos
             if row["available_fraction"] is not None and row["obstruction_proxy"] is not None),
            default=None)
        hold = None
        if priority <= .01:
            hold = "Choose a different playable approach or a more visible wall."
        elif best_available is not None and best_available < .15:
            hold = "Find a same-wall view with less canopy or foreground obstruction."
        # Existing ledger decisions supply the degree of missing treatment.
        severity = {"fallback": 1.0, "partial_evidence": .85, "existing_partial": .65,
                    "prototype_inferred": .45}[item["status"]]
        value = priority * (best_available or 0.0) * severity
        best_sampling = max((photo for photo in photos if photo["crop_wall_sampling"] is not None),
                            key=lambda photo: photo["crop_wall_sampling"]["nominal_ppm_at_midheight"], default=None)
        rows.append({"building_id": bid, "wall_id": item["camera_wall_id"], "existing_decision": item["status"],
                     "reviewed_finish": finishes["decisions"].get(item["camera_wall_id"]),
                     "approaches": approaches, "photos": photos, "route_visibility_rank": priority,
                     "best_unobstructed_fraction_proxy": best_available, "hold": hold,
                     "missing_treatment_weight": severity, "review_priority": value,
                     "best_crop_sampling_source": best_sampling["id"] if best_sampling else None})
    rows.sort(key=lambda row: (-row["review_priority"], row["building_id"]))
    write(DEST / "route-evidence.json", {"buildings": rows,
          "limits": "Projected width assumes a level camera at the approach midpoint. Panorama sampling is an upper bound. Obstruction boxes are a proxy for visible wall coverage."})
    previews = []
    for row in rows:
        if row["photos"]:
            photo = row["photos"][0]
            creator = (photo["creator"] or {}).get("username", "see source report")
            label = f'{row["building_id"].split("/")[-1]} · {photo["id"]} · {creator}'
            previews.append((label + " · " + row["existing_decision"], ROOT / photo["crop"]))
    sheet([previews[i:i + 2] for i in range(0, len(previews), 2)], DEST / "route-evidence.jpg")


def cli():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compare", type=Path, nargs=4, metavar=("VIEWS", "BEFORE", "AFTER", "SHEET"),
                        help="Build a matched image sheet from two saved Godot runs")
    args = parser.parse_args()
    if args.compare is None:
        main()
        return
    views, before, after, output = args.compare
    rows, counters = paired_frames(before, after, views)
    output.parent.mkdir(parents=True, exist_ok=True)
    sheet(rows, output)
    write(output.with_suffix(".json"), {"views": counters})


if __name__ == "__main__":
    cli()
