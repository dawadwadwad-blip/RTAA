"""Compare fixed Godot cameras and report changes worth a visual review."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

import numpy as np
from PIL import Image

from atomic_output import write_json
from build_facades import capture
from index_richmond_assets import asset_index, signature, PROJECT
from facade_area import OUT, ROOT


CONFIG = ROOT / "data/visual_regression.json"
OUTPUT = ROOT / "outputs/automation/visual-regression.json"

# S2-652: bound review volume by emitting the views that need attention first.
# Group 0 = changed (review/incomparable), group 1 = control, group 2 = unchanged.
# Ordering is stable within a group; nothing is dropped.
CONTROL_KEY = "control"


def read(path):
    return json.loads(path.read_bytes())


def pixels(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGB"),dtype=np.int16)


def compatible_camera(first, second, view):
    for field in ("position","target"):
        if not np.allclose(first[field],second[field],atol=.0001,rtol=0):
            return False
        if not np.allclose(first[field],view[field],atol=.0001,rtol=0):
            return False
    return first.get("light_from")==second.get("light_from")==view.get("light_from")


def review_order(row):
    changed = row["status"] != "within_threshold"
    is_control = bool(row.get("is_control"))
    group = 0 if changed else (1 if is_control else 2)
    return group


def compare(baseline, candidate, views, rules):
    base = {item["view"]:item for item in read(baseline/"render-report.json")}
    current = {item["view"]:item for item in read(candidate/"render-report.json")}
    report=[]
    for view in views:
        name = view["name"]
        left = base.get(name)
        right = current.get(name)
        a,b = baseline/(name+".png"),candidate/(name+".png")
        is_control = bool(view.get(CONTROL_KEY, False))
        row = {"view":name,"baseline":str(a),"candidate":str(b),"is_control":is_control}
        if left is None or right is None or not a.is_file() or not b.is_file():
            report.append(row | {"status":"incomparable","reasons":["missing_capture"]})
            continue
        if not compatible_camera(left,right,view):
            report.append(row | {"status":"incomparable","reasons":["camera_or_light_changed"]})
            continue
        older,newer = pixels(a),pixels(b)
        if older.shape!=newer.shape:
            report.append(row | {"status":"incomparable","reasons":["viewport_changed"]})
            continue
        diff = abs(older-newer)
        fraction = float(np.mean(diff.max(axis=2)>=rules["pixel_threshold"]))
        draws = right["draw_calls"]-left["draw_calls"]
        memory = right["video_memory_bytes"]-left["video_memory_bytes"]
        reasons=[]
        if fraction>rules["max_changed_fraction"]:
            reasons.append("pixel_change")
        if left["adapter"]==right["adapter"]:
            if draws>rules["draw_call_increase"]:
                reasons.append("draw_call_increase")
            if memory>rules["video_memory_increase_bytes"]:
                reasons.append("graphics_memory_increase")
        report.append(row | {"status":"review" if reasons else "within_threshold",
                             "changed_pixel_fraction":round(fraction,6),"mean_channel_difference":round(float(diff.mean()),4),
                             "draw_call_delta":draws,"video_memory_delta_bytes":memory,
                             "same_adapter":left["adapter"]==right["adapter"],"reasons":reasons})
    # S2-652: stable ordering — changed views first, then controls, then unchanged.
    report.sort(key=lambda r: review_order(r))
    return report


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render",action="store_true",help="Render the candidate before comparing")
    parser.add_argument("--baseline",type=Path)
    parser.add_argument("--candidate",type=Path)
    parser.add_argument("--output",type=Path,default=OUTPUT)
    parser.add_argument("--views",type=Path,help="Override the camera views file (offline verification; no rendering).")
    args=parser.parse_args()
    config=read(CONFIG)
    views_path=args.views or ROOT/config["views"]
    candidate=args.candidate or OUT/"automation-visual/current"
    stamp_path = candidate/"capture-inputs.json"
    if args.candidate is None:
        visual_files = [PROJECT/"project.godot", PROJECT/"free_drive.gd", PROJECT/"facade_runtime.gd",
                        PROJECT/"tools/capture_facades.gd",
                        PROJECT/"assets/rva_gis/pilot/richmond_free_drive.tscn",
                        *sorted((PROJECT/"assets/shockoe_materials").glob("*"))]
        inputs = {"world_assets":signature(asset_index(PROJECT)),"mode":config["mode"],
                  "cameras":sha256(views_path.read_bytes()).hexdigest(),
                  "scene_inputs":{str(p.relative_to(PROJECT)):sha256(p.read_bytes()).hexdigest()
                                  for p in visual_files if p.is_file() and p.suffix!=".import"}}
    if args.render:
        relative=candidate.resolve().relative_to(OUT.resolve()).as_posix()
        capture(config["mode"],relative,views_path)
        if args.candidate is None:
            write_json(stamp_path,inputs)
    if args.candidate is None and (not stamp_path.is_file() or read(stamp_path)!=inputs):
        print("The current scene or camera inputs need a fresh render. Run with --render.")
        return 75
    baseline=args.baseline or ROOT/config["baseline"]
    comparisons = compare(baseline,candidate,read(views_path),config["thresholds"])
    count=Counter(row["status"] for row in comparisons)
    changed=sum(1 for row in comparisons if review_order(row)==0)
    controls=sum(1 for row in comparisons if row.get("is_control"))
    write_json(args.output,{"schema":"rva-visual-regression/1","pass":not count["incomparable"],
                            "camera_file_sha256":sha256(views_path.read_bytes()).hexdigest(),
                            "reference_scope":"Image changes are review signals, including intended improvements.",
                            "counts":dict(count),
                            # S2-652: observed reviewed-image count for bounding review volume
                            "reviewed_image_count":len(comparisons),
                            "changed_count":changed,
                            "controls_count":controls,
                            "review_order":"changed views first, then controls, then unchanged (stable); nothing dropped",
                            "views":comparisons})
    print(f"{count['within_threshold']} views within thresholds, {count['review']} flagged, {count['incomparable']} incomparable")
    return int(bool(count["incomparable"]))


if __name__=="__main__":
    raise SystemExit(main())
