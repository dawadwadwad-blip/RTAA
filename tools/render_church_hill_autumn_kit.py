"""Build, gate and render the Church Hill autumn kit with the offline Godot 4.7.2.

    python tools/render_church_hill_autumn_kit.py

Steps: bake the scenes with build_church_hill_autumn_kit.py, run the in-engine
gate (verify_church_hill_autumn_kit.gd), render the daylight views with
capture_church_hill_autumn_kit.gd, then write a contact sheet and the session
record. Evidence stays in outputs/freebuff-model-mission/evidence.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT.parent / ".tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe"
PROJECT = ROOT / "godot/station_trial"
KIT = PROJECT / "assets/church_hill_autumn_kit"
MISSION = ROOT / "outputs/freebuff-model-mission"
EVIDENCE = MISSION / "evidence"
APP_DATA = Path(tempfile.gettempdir()) / "church_hill_autumn_godot"
VIEWS = KIT / "review_views.json"
RENDERS = EVIDENCE / "renders"


def godot(arguments, name, graphical, timeout):
    """Run one offline Godot step with an isolated editor profile."""
    APP_DATA.mkdir(parents=True, exist_ok=True)
    log = EVIDENCE / (name + ".log")
    settings = dict(os.environ, APPDATA=str(APP_DATA), PYTHONIOENCODING="utf-8")
    command = [str(GODOT), *([] if graphical else ["--headless"]),
               "--path", str(PROJECT), *arguments]
    started = time.perf_counter()
    with log.open("w", encoding="utf-8") as stream:
        result = subprocess.run(command, cwd=ROOT, env=settings, stdout=stream,
                                stderr=subprocess.STDOUT, timeout=timeout)
    text = log.read_text(encoding="utf-8", errors="replace")
    seconds = round(time.perf_counter() - started, 2)
    broken = [line for line in text.splitlines() if line.startswith(("SCRIPT ERROR:", "Parse Error"))]
    print(f"{name}: exit {result.returncode} in {seconds}s, log {log.relative_to(ROOT)}")
    if result.returncode != 0:
        print(text[-4000:])
    for line in broken[:10]:
        print("  " + line)
    return {"name": name, "command": command, "exit": result.returncode, "seconds": seconds,
            "log": str(log.relative_to(ROOT)), "script_errors": broken[:10]}


def bake():
    from build_church_hill_autumn_kit import build
    build()


def merge_manifest_sizes(report):
    """Copy the gate's in-engine AABB sizes into manifest.json (single source)."""
    manifest_path = KIT / "manifest.json"
    if not manifest_path.is_file():
        print("manifest merge skipped: no manifest")
        return {}
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    measured = report.get("scenes", {})
    merged = {}
    for entry in manifest.get("assets", []):
        entry.pop("declared_size_m", None)
        found = measured.get(entry["scene"])
        if found and not entry["scene"].endswith("_review.tscn"):
            entry["measured_size_m"] = found["size"]
            merged[entry["scene"]] = found["size"]
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")
    print("manifest sizes: %d measured scenes written" % len(merged))
    return merged


def contact_sheet():
    """Compose the twelve renders into one labelled sheet for the handoff."""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("contact sheet skipped: Pillow is not in this interpreter")
        return None
    names = [entry["name"] for entry in json.loads(VIEWS.read_text(encoding="utf-8"))]
    frames = [(name, RENDERS / (name + ".png")) for name in names]
    frames = [(name, path) for name, path in frames if path.is_file()]
    if not frames:
        return None
    columns, scale, label = 4, (500, 281), 24
    rows = (len(frames) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * scale[0], rows * (scale[1] + label)), (24, 24, 26))
    draw = ImageDraw.Draw(sheet)
    for index, (name, path) in enumerate(frames):
        image = Image.open(path).convert("RGB").resize(scale)
        x = (index % columns) * scale[0]
        y = (index // columns) * (scale[1] + label)
        sheet.paste(image, (x, y))
        draw.text((x + 8, y + scale[1] + 5), name, fill=(236, 223, 197))
    target = EVIDENCE / "kit-renders.jpg"
    sheet.save(target, quality=88)
    print(f"contact sheet: {target.relative_to(ROOT)} ({sheet.width}x{sheet.height})")
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--skip-verify", action="store_true")
    parser.add_argument("--skip-render", action="store_true")
    args = parser.parse_args()
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    session = {"schema": "rva-church-hill-autumn-kit-session/1", "godot": "4.7.2",
               "project": "godot/station_trial", "steps": [], "started": time.strftime("%Y-%m-%dT%H:%M:%S")}
    if not args.skip_build:
        bake()
        session["steps"].append({"name": "build", "tool": "tools/build_church_hill_autumn_kit.py"})
    if not args.skip_verify:
        report = EVIDENCE / "kit-report.json"
        os.environ["RVA_AUTUMN_REPORT"] = str(report)
        session["steps"].append(godot(["--script", "res://tools/verify_church_hill_autumn_kit.gd"],
                                     "verify", False, 300))
        if report.is_file():
            parsed = json.loads(report.read_text(encoding="utf-8"))
            session["gate"] = parsed.get("summary")
            if parsed.get("summary", {}).get("failed", 1) == 0:
                session["measured"] = merge_manifest_sizes(parsed)
            else:
                print("manifest merge skipped: the kit gate failed")
    if not args.skip_render:
        RENDERS.mkdir(parents=True, exist_ok=True)
        APP_DATA.mkdir(parents=True, exist_ok=True)
        settings = {"RVA_AUTUMN_VIEWS": str(VIEWS), "RVA_AUTUMN_CAPTURE": str(RENDERS)}
        previous = dict(os.environ)
        os.environ.update(settings)
        try:
            session["steps"].append(godot(["--resolution", "1600x900", "--script",
                                           "res://tools/capture_church_hill_autumn_kit.gd"],
                                          "render", True, 900))
        finally:
            os.environ.clear()
            os.environ.update(previous)
        sheet = contact_sheet()
        if sheet is not None:
            session["contact_sheet"] = str(sheet.relative_to(ROOT))
        render_report = RENDERS / "render-report.json"
        if render_report.is_file():
            renders = json.loads(render_report.read_text(encoding="utf-8"))
            session["renders"] = [{key: entry[key] for key in
                                   ("view", "resolution", "adapter", "draw_calls", "primitives")}
                                  for entry in renders]
    session["finished"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    (EVIDENCE / "session.json").write_text(json.dumps(session, indent=1) + "\n", encoding="utf-8")
    gate = session.get("gate")
    if gate:
        print(f"gate: {gate['passed']} passed, {gate['failed']} failed")
    broken = [step for step in session["steps"] if step.get("exit")]
    if broken:
        print("failed steps: " + ", ".join(step["name"] for step in broken))
    return 1 if broken or (gate and gate["failed"]) else 0


if __name__ == "__main__":
    sys.exit(main())
