"""Verify Birdie's House is staged in the portable package and runs from it.

The real package build needs external GIS world assets that are absent from this
worktree. This check stages a minimal world fixture through the production
stage_project function, confirms the Birdie files are copied, then runs the
standalone and map entry tests in a staged project that only has the packaged
res://setpieces Birdie path (no gameplay_core sibling).
"""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
sys.path.insert(0, str(TOOLS))
import package_richmond_free_drive as package  # noqa: E402

STATION = ROOT / "godot/station_trial"
CORE = ROOT / "godot/gameplay_core"
RUN_FILES = (
    "project.godot", "pilot_birdie_entry.gd", "pilot_birdie_entry.tscn",
    "pilot_birdie_bridge.gd", "pilot_campaign.gd", "pilot_birdie.gd",
    "pilot_tour_rules.gd", "pilot_work_orders_data.gd", "pilot_profiles.gd",
    "pilot_map.gd", "tools/verify_birdie_entry_exit.gd",
    "tools/verify_birdie_map_entry.gd",
)


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def make_world_fixture(source):
    scene = source / package.SCENE
    scene.parent.mkdir(parents=True, exist_ok=True)
    scene.write_text(
        '[gd_scene format=3]\n\n[node name="World" type="Node3D"]\n'
        '# "path": "res://assets/rva_gis/pilot/cells_1_1/cells_1_2.scn"\n',
        encoding="utf-8",
    )
    layer = scene.parent / "cells_1_1/cells_1_2.scn"
    layer.parent.mkdir(parents=True, exist_ok=True)
    layer.write_bytes(b"fixture")
    (source / "project.godot").write_text(
        'config_version=5\n[application]\nrun/main_scene="res://pilot_start.tscn"\n'
        'config/name="Fixture"\n', encoding="utf-8")
    for relative in package.SCRIPTS:
        path = source / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("# fixture\n", encoding="utf-8")
    model = source / package.CHARACTER_MODEL
    model.parent.mkdir(parents=True, exist_ok=True)
    model.write_bytes(b"fixture")
    (source / "assets/church_hill_facades").mkdir(parents=True, exist_ok=True)


def check_engine_log(text, label):
    bad = [line for line in text.splitlines()
           if line.startswith(("ERROR:", "SCRIPT ERROR:", "Parse Error:"))]
    check(not bad, label + " reported errors: " + " | ".join(bad[:5]))


def run(godot, project, script, report_env):
    env = os.environ.copy()
    env[report_env[0]] = str(report_env[1])
    result = subprocess.run(
        [str(godot), "--headless", "--path", str(project), "--script", script],
        capture_output=True, text=True, env=env, timeout=120,
    )
    output = result.stdout + result.stderr
    check_engine_log(output, script)
    check("PASS:" in output, script + " did not pass: " + output[-800:])
    check(result.returncode == 0, script + " exited " + str(result.returncode))
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    default_godot = ROOT.parent / ".tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe"
    parser.add_argument("--godot", type=Path, default=Path(os.environ.get("GODOT", default_godot)))
    args = parser.parse_args()
    check(args.godot.is_file(), "Godot executable not found: " + str(args.godot))
    for relative in package.SETPIECES:
        check((CORE / relative).is_file(), "Missing gameplay_core Birdie file: " + relative)
    for name in ("pilot_birdie_entry.gd", "pilot_birdie_entry.tscn", "pilot_birdie_bridge.gd"):
        check(name in package.SCRIPTS, "Birdie production file missing from package SCRIPTS: " + name)

    with tempfile.TemporaryDirectory(prefix="birdie-package-") as temporary:
        work = Path(temporary)
        fixture = work / "fixture/godot/station_trial"
        fixture.mkdir(parents=True)
        shutil.copytree(CORE / "setpieces", work / "fixture/godot/gameplay_core/setpieces")
        staged = work / "fixture_stage"
        staged.mkdir()
        make_world_fixture(fixture)
        package.stage_project(fixture, staged)
        for relative in package.SETPIECES:
            copied = staged / relative
            check(copied.is_file(), "stage_project did not copy " + relative)
            check(copied.read_bytes() == (CORE / relative).read_bytes(),
                  "staged Birdie content differs: " + relative)
        for name in ("pilot_birdie_entry.gd", "pilot_birdie_entry.tscn", "pilot_birdie_bridge.gd"):
            check((staged / name).is_file(), "stage_project did not copy " + name)
        check(not (staged / "gameplay_core").exists(),
              "Staged fixture unexpectedly copied gameplay_core as a folder")

        run_stage = work / "run/godot/station_trial"
        for relative in RUN_FILES:
            destination = run_stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(STATION / relative, destination)
        for relative in package.SETPIECES:
            destination = run_stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(CORE / relative, destination)
        check(not (run_stage.parent.parent / "gameplay_core").exists(),
              "Run stage must use only the packaged Birdie path")
        entry_report = work / "entry.json"
        map_report = work / "map.json"
        entry_out = run(args.godot, run_stage, "res://tools/verify_birdie_entry_exit.gd",
                        ("RVA_BIRDIE_ENTRY_REPORT", entry_report))
        map_out = run(args.godot, run_stage, "res://tools/verify_birdie_map_entry.gd",
                      ("RVA_BIRDIE_MAP_REPORT", map_report))
        check(entry_report.is_file() and map_report.is_file(), "Staged tests did not write reports")
        print("PASS: Birdie package content and staged headless runs.")
        print("standalone:", entry_out.strip().splitlines()[-1])
        print("map entry:", map_out.strip().splitlines()[-1])


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, OSError, subprocess.SubprocessError) as error:
        print("FAIL: " + str(error))
        sys.exit(1)
