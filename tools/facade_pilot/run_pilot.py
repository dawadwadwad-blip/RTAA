"""One command for the whole Church Hill facade pilot.

    python -m tools.facade_pilot.run_pilot              # every stage
    python -m tools.facade_pilot.run_pilot --stage plan # selection + inventory only

Stages, in order: ``plan`` (block + inventory), ``rectify`` (registered metric
elevations), ``profile`` (measurements, drawings, review sheet), ``blender``
(editable geometry + GLB), ``godot`` (preview overlay renders), ``sheets``
(contact sheets). Evidence lands in ``outputs/freebuff-facade-pilot``.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile

from pathlib import Path

from . import common

STAGES = ("plan", "rectify", "profile", "blender", "godot", "sheets", "report")
BLENDER_ARGS = (
    "-b", "-P", "tools/facade_pilot/blender_export.py", "--",
    "--profiles", "outputs/freebuff-facade-pilot/profiles.json",
    "--out", "godot/station_trial/assets/facade_pilot",
)


def run(command, label, env=None):
    print("== " + label, flush=True)
    result = subprocess.run(command, cwd=common.ROOT, env=env)
    if result.returncode != 0:
        raise SystemExit("%s failed with exit %d" % (label, result.returncode))


def python(*module):
    return [str(common.PYTHON), "-m", "tools.facade_pilot." + module[0], *module[1:]]


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--stage", choices=STAGES, action="append", default=None)
    parser.add_argument("--skip-godot", action="store_true", help="plan/rectify/profile/blender/sheets only")
    args = parser.parse_args(argv)
    stages = args.stage or [stage for stage in STAGES if not (args.skip_godot and stage == "godot")]
    for stage in stages:
        if stage == "plan":
            run(python("select_block"), "block selection")
            run(python("inventory"), "inventory")
        elif stage == "rectify":
            run(python("rectify"), "registered rectifications")
        elif stage == "profile":
            run(python("profile"), "profiles and drawings")
        elif stage == "blender":
            run([str(common.BLENDER), *BLENDER_ARGS], "Blender geometry and GLB export")
        elif stage == "godot":
            env = dict(os.environ)
            cache = Path(tempfile.gettempdir()) / "rva-facade-pilot-appdata"
            cache.mkdir(parents=True, exist_ok=True)
            env["APPDATA"] = str(cache)
            env["RVA_PILOT_ASSETS"] = str(common.ROOT / "godot/station_trial/assets/facade_pilot")
            env["RVA_PILOT_OUT"] = str(common.OUT / "godot")
            run(
                [str(common.GODOT), "--path", "godot/station_trial", "--resolution", "1280x720",
                 "--rendering-method", "mobile", "--rendering-driver", "vulkan",
                 "--script", "res://tools/facade_pilot_preview.gd"],
                "Godot preview renders",
                env,
            )
        elif stage == "sheets":
            run(python("contact_sheet"), "contact sheets")
        elif stage == "report":
            run(python("report"), "handoff, review sheet and GLB inspection")
    print("pilot complete:", ", ".join(stages))
    return 0


if __name__ == "__main__":
    sys.exit(main())
