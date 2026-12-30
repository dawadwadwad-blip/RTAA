"""Run local Richmond development checks or produce a verified Windows build."""

import argparse
from datetime import datetime
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from time import perf_counter
from zipfile import BadZipFile, ZipFile

from atomic_output import write_json
from package_richmond_free_drive import ROOT, LAYER, SCENE, check_engine_log
from run_task import run_lock

PROJECT = ROOT / "godot/station_trial"
TOOLS = ROOT / "tools"
RUNS = ROOT / "outputs/development"
GODOT = ROOT.parent / ".tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe"
GIS = ROOT / "outputs/rva_gis"
COOK_INPUTS = (
    GIS / "rva_gis_manifest.json", GIS / "rva_heightmap.r16", GIS / "rva_roads.geojson",
    GIS / "rva_buildings.geojson", ROOT / "data/richmond_free_drive.json",
    ROOT / "data/richmond_drive_neighborhoods.geojson",
    ROOT / "outputs/rva_gis_east_main/east_main.json", ROOT / "requirements-gis.txt",
    *(TOOLS / name for name in (
        "prepare_richmond_free_drive.py", "prepare_richmond_street_details.py", "build_rva_3d_blocks.py",
        "build_pilot_mesh_preview.py", "pilot_street_graph.py", "station_approach.py", "atomic_output.py",
        "prepare_pilot_opening.py",
    )),
)
VERIFIERS = ("verify_free_drive.gd", "verify_vehicle_interaction.gd",
             "verify_franklin_permit.gd", "verify_streamed_shift.gd", "verify_pilot_story.gd",
             "verify_pilot_opening.gd", "verify_pilot_session.gd", "verify_pilot_tour.gd", "verify_facades.gd",
             "verify_north21_mobility.gd", "verify_church_hill_population.gd")


def digest(path):
    result = sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            result.update(block)
    return result.hexdigest()


def read_json(path):
    return json.loads(path.read_bytes())


def fingerprint(paths):
    return sha256(json.dumps({str(path): digest(path) for path in sorted(set(paths))},
                             sort_keys=True).encode()).hexdigest()


def layers(scene):
    return [PROJECT / name for name in sorted(set(LAYER.findall(scene.read_text(encoding="utf-8"))))]


class Pipeline:
    def __init__(self, output, godot, notices, mode):
        self.output = output
        self.godot = godot
        self.notices = notices
        self.source = [godot, "--headless", "--path", PROJECT]
        self.env = {key: value for key, value in os.environ.items() if not key.upper().startswith("RVA_")}
        self.report = {"mode": mode, "passed": False, "steps": []}

    def user_data(self, name):
        folder = self.output / "user-data" / name
        folder.mkdir(parents=True, exist_ok=True)
        return {"APPDATA": str(folder)}

    def run(self, name, command, *, cwd=ROOT, env=None, timeout=180, godot_log=None, validate=None):
        print(name, flush=True)
        log = self.output / (name + ".log")
        step = {"name": name, "log": log.name, "status": "failed"}
        self.report["steps"].append(step)
        start = perf_counter()
        try:
            with log.open("wb") as output:
                subprocess.run(command, cwd=cwd, env=self.env | (env or self.user_data(name)),
                               stdout=output, stderr=subprocess.STDOUT, check=True, timeout=timeout)
            check_engine_log(log)
            if godot_log is not None:
                step["engine_log"] = godot_log.name
                check_engine_log(godot_log)
            if validate is not None:
                step["evidence"] = validate()
            step["status"] = "passed"
        finally:
            step["seconds"] = round(perf_counter() - start, 3)

    def skip(self, name):
        self.report["steps"].append({"name": name, "status": "cached"})
        print(name + " (cached)", flush=True)

    def quick_checks(self):
        self.run("compile-work-orders", [sys.executable, TOOLS/"compile_pilot_work_orders.py"])
        self.run("road-data", [sys.executable, "-m", "unittest", "discover", "-s", "tests",
                               "-p", "test_richmond_free_drive.py", "-v"])
        self.run("godot-import", [*self.source, "--import"])
        # Godot's editor import refreshes resources. Check-only explicitly parses the entry scripts.
        for path in ("free_drive.gd", *(f"tools/{script}" for script in VERIFIERS)):
            self.run("parse-" + Path(path).stem, [*self.source, "--check-only", "--script", "res://" + path])

    def prepare(self, *, index_assets=True, modeled_sites=False):
        cache = RUNS / "cache"
        stamp = cache / "inputs.json"
        previous = read_json(stamp) if stamp.is_file() else {}
        streets = cache / "streets.json"
        inputs = list(COOK_INPUTS)
        if modeled_sites:
            from modeled_site_drive import review_inputs

            extra = ROOT / "outputs/rva_gis_neighborhoods"
            inputs.extend([TOOLS / "modeled_site_drive.py", *review_inputs(ROOT),
                           *(extra / name for name in ("rva_gis_manifest.json", "rva_roads.geojson",
                                                        "rva_heightmap.r16", "rva_aerial_albedo.png"))])
        source_key = fingerprint(inputs)
        if streets.is_file() and previous.get("cook") == [source_key, digest(streets)]:
            self.skip("street-cook")
        else:
            mode = ["--modeled-sites"] if modeled_sites else []
            self.run("street-cook", [sys.executable, TOOLS / "prepare_richmond_free_drive.py",
                                    "--output", streets, *mode], timeout=600)
        scene = PROJECT / SCENE
        base = scene.with_name("east_main_night_shift.tscn")
        assembly_scripts = ("assemble_free_drive.gd", "richmond_street_details.gd", "facade_joinery.gd", "gis_east_main.gd",
                            "north22_studio.gd", "short_roofs.gd", "street_shell.gd")
        assembly_key = fingerprint([streets, base, *layers(base),
                                    PROJECT / "assets/north22_studio/wrva_studio.glb",
                                    PROJECT / "assets/north22_studio/site-plan.json",
                                    PROJECT / "assets/shockoe_materials/2020_east_franklin_shell.json",
                                    PROJECT / "assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn",
                                    PROJECT / "art_style/clear_line_fill.gdshader",
                                    PROJECT / "art_style/clear_line_lighting.gdshaderinc",
                                    PROJECT / "art_style/printed_grime.gdshaderinc",
                                    *(PROJECT / "tools" / name for name in assembly_scripts)])
        output_layers = layers(scene) if scene.is_file() else []
        if (output_layers and all(path.is_file() for path in output_layers)
                and previous.get("assembly") == [assembly_key, fingerprint([scene, *output_layers])]):
            self.skip("scene-assembly")
        else:
            self.run("scene-assembly", [*self.source, "--script", "res://tools/assemble_free_drive.gd"],
                     env=self.user_data("assembly") | {"RVA_FREE_DRIVE_PACKAGE": str(streets)}, timeout=600)
        output_layers = layers(scene)
        if not output_layers:
            raise ValueError("The assembled Free Drive scene has no indexed layers.")
        write_json(stamp, {"cook": [source_key, digest(streets)],
                           "assembly": [assembly_key, fingerprint([scene, *output_layers])]})
        facade_python = ROOT / "outputs/facades/venv/Scripts/python.exe"
        facade_ledger = ROOT / "outputs/facades/church_hill/ten-building-batch/ledger.json"
        if not modeled_sites and facade_python.is_file() and facade_ledger.is_file():
            self.run("world-pipeline", [facade_python, TOOLS / "build_facades.py", "--stage", "world-build"], timeout=600)
        if index_assets:
            self.run("world-asset-impact", [sys.executable, TOOLS/"index_richmond_assets.py"])

    def gameplay(self, launch, cwd, absent, selected=None):
        def verify(name, script, report_variable, fields, user=None, timeout=180, **settings):
            if selected is not None and name not in selected:
                return
            result = self.output / (name + ".json")
            log = self.output / (name + ".engine.log")

            def validate():
                data = read_json(result)
                if any(data.get(key) != value for key, value in fields.items()):
                    raise ValueError("Unexpected results in " + str(result))
                return result.name

            env = self.user_data(user or name) | settings | {report_variable: str(result)}
            env.update(RVA_FREE_DRIVE_PACKAGE=str(absent / "streets.json"), RVA_AUDIT_GIS_DIR=str(absent))
            self.run(name, [*launch, "--fixed-fps", "60", "--log-file", log,
                            "--script", PROJECT / "tools" / script],
                     cwd=cwd, env=env, godot_log=log, validate=validate, timeout=timeout)

        if selected is not None and "modeled-site-drive" in selected:
            verify("modeled-site-drive", VERIFIERS[0], "RVA_FREE_DRIVE_REPORT",
                   {"passed": True, "offline_local_assets": True}, RVA_VERIFY_MODELED_ONLY="1")
        verify("free-drive", VERIFIERS[0], "RVA_FREE_DRIVE_REPORT",
               {"passed": True, "offline_local_assets": True, "completed_laps": 1, "quality_and_reset": True},
               timeout=360, RVA_VERIFY_MAIN_JOIN="1")
        verify("vehicle-interaction", VERIFIERS[1], "RVA_WALK_REPORT",
               {"passed": True, "reset_both_modes": True, "second_exit_and_entry": True})
        verify("north21-mobility", VERIFIERS[9], "RVA_OPENING_REPORT", {"passed": True})
        verify("church-hill-population", VERIFIERS[10], "RVA_TRAFFIC_REPORT", {"passed": True, "physics_frames": 18000})
        if (PROJECT / "assets/church_hill_facades/index.json").exists():
            verify("church-hill-facades", VERIFIERS[8], "RVA_FACADE_REPORT",
                   {"passed": True, "offline": True, "zero_added_collisions": True, "f6_cycle": True})
        if (selected is None or "showcase-entry" in selected) and (PROJECT/"assets/church_hill_facades/index.json").exists():
            log = self.output / "showcase-entry.engine.log"
            self.run("showcase-entry", [*launch, "--fixed-fps", "60", "--log-file", log,
                                       "--script", "res://tools/facade_showcase.gd"],
                     cwd=cwd, env=self.user_data("showcase-entry") | {"RVA_FACADE_SHOWCASE_TEST": "1"},
                     godot_log=log)
        roof_plan = PROJECT/"assets/church_hill_facades/visual_roofs.json"
        if (selected is None or "apartment-roof-entry" in selected) and roof_plan.is_file() and any("high_roof_m" in item for item in read_json(roof_plan).get("replacements",[])):
            log = self.output / "apartment-roof-entry.engine.log"
            self.run("apartment-roof-entry", [*launch, "--fixed-fps", "60", "--log-file", log,
                                            "--script", "res://tools/facade_showcase.gd", "--", "apartment-roof"],
                     cwd=cwd, env=self.user_data("apartment-roof-entry") | {"RVA_FACADE_SHOWCASE_TEST": "1"}, godot_log=log)
        roof_catalog = PROJECT / "assets/church_hill_facades/roof_review.json"
        if (selected is None or "roof-inspector" in selected) and roof_catalog.is_file():
            catalog = read_json(roof_catalog)
            audited_buildings = len(catalog["buildings"]) if catalog.get("residual_review") else 0
            roof_patches = sum(len(row.get("plateau_review", {}).get("candidate_patches", []))
                               for row in catalog["buildings"])
            verify("roof-inspector", "roof_inspector.gd", "RVA_ROOF_INSPECTOR_REPORT",
                   {"passed": True, "views_checked": 20, "offline_sources": True,
                    "height_difference_buildings": audited_buildings,
                    "roof_patch_previews": roof_patches}, RVA_ROOF_INSPECTOR_TEST="1")
        for choice, outcome in (("keep", "OPEN"), ("close", "CLOSED")):
            name = "permit-" + choice
            verify(name, VERIFIERS[4], "RVA_PERMIT_REPORT",
                   {"passed": True, "outcome": outcome, "survived_pavement_reload": True, "pilot_story": True},
                   RVA_PERMIT_CHOICE=choice)
            verify(name + "-relaunch", VERIFIERS[4], "RVA_PERMIT_REPORT",
                   {"passed": True, "restored_on_launch": outcome, "pilot_story": True}, user=name,
                   RVA_PERMIT_CHOICE=choice, RVA_PERMIT_RELOAD="1")
        for first in ("character", "affordable"):
            name = "opening-" + first
            verify(name, VERIFIERS[5], "RVA_OPENING_REPORT",
                   {"passed": True, "opening_complete": True, "first_porch": first},
                   RVA_OPENING_PORCH=first)
            verify(name + "-relaunch", VERIFIERS[5], "RVA_OPENING_REPORT",
                   {"passed": True, "restored_on_launch": True}, user=name,
                   RVA_OPENING_PORCH=first, RVA_OPENING_RELOAD="1")
        verify("session-entry", VERIFIERS[6], "RVA_SESSION_REPORT",
               {"passed": True, "session_entry": True, "checkpoint_stages": 8,
                "profile_isolation": True, "resume_input_isolated": True})
        verify("session-entry-relaunch", VERIFIERS[6], "RVA_SESSION_REPORT",
               {"passed": True, "restored_on_launch": True}, user="session-entry",
               RVA_SESSION_RELOAD="1")
        for choice in range(4):
            name = f"local-tour-{choice}"
            verify(name, VERIFIERS[7], "RVA_TOUR_REPORT",
                   {"passed": True, "local_covenant": True, "signatures": 2, "work_kit_resume": True},
                   RVA_TOUR_CHOICE=str(choice))
            verify(name + "-relaunch", VERIFIERS[7], "RVA_TOUR_REPORT",
                   {"passed": True, "restored_on_launch": True}, user=name,
                   RVA_TOUR_RELOAD="1")

    def night_shift(self):
        name = "night-shift"

        def validate():
            log = self.output / (name + ".log")
            if "completed the 22 m Night Shift pass" not in log.read_text(encoding="utf-8", errors="replace"):
                raise ValueError("Night Shift did not confirm completion.")
            return log.name

        self.run(name, [*self.source, "--fixed-fps", "60", "--script", "res://tools/" + VERIFIERS[3]],
                 validate=validate)

    def build(self, *, modeled_sites=False):
        self.prepare(modeled_sites=modeled_sites)
        archive_name = "RVA-Richmond-Free-Drive-Windows.zip"
        candidate = self.output / "candidate" / archive_name
        self.run("packaging", [sys.executable, TOOLS / "package_richmond_free_drive.py",
                              "--godot", self.godot, "--godot-notices", self.notices,
                              "--output", candidate], timeout=600)
        portable = self.output / "verified-windows"
        with ZipFile(candidate) as archive:
            archive.extractall(portable)
        manifest = read_json(portable / "package.json")
        files = manifest["files_sha256"]
        members = {path.relative_to(portable).as_posix() for path in portable.rglob("*") if path.is_file()}
        if (manifest.get("schema") != "rva-offline-free-drive-package/1"
                or not {"Godot.exe", "Play Richmond.cmd", "Richmond-Free-Drive.pck"} <= files.keys()
                or members != files.keys() | {"package.json"}):
            raise ValueError("Unexpected payload in the extracted package.")
        for name, expected in files.items():
            if digest(portable / name) != expected:
                raise ValueError("Package checksum mismatch for " + name)
        self.report["package"] = {"files_checked": len(files), "sha256": digest(candidate),
                                  "layers": manifest["layers"], "engine_version": manifest["engine_version"]}
        pack = portable / "Richmond-Free-Drive.pck"
        self.gameplay([portable / "Godot.exe", "--headless", "--main-pack", pack],
                      portable, portable / "absent-development-inputs")
        self.night_shift()
        archive = self.output / archive_name
        candidate.rename(archive)
        self.report["package"]["zip"] = archive.name
        print("Verified Windows ZIP: " + str(archive), flush=True)


PLAYTESTS = {
    "drive": {"free-drive"}, "walk": {"vehicle-interaction", "north21-mobility"},
    "modeled-sites": {"modeled-site-drive"},
    "population": {"church-hill-population"},
    "facades": {"church-hill-facades","showcase-entry","apartment-roof-entry","roof-inspector"},
    "franklin": {"permit-keep","permit-keep-relaunch","permit-close","permit-close-relaunch"},
    "opening": {"opening-character","opening-character-relaunch","opening-affordable","opening-affordable-relaunch"},
    "session": {"session-entry","session-entry-relaunch"},
    "tour": {f"local-tour-{index}{suffix}" for index in range(4) for suffix in ("","-relaunch")},
    "night-shift": set(),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("check", "build", "playtest", "prepare"))
    parser.add_argument("--gameplay", action="store_true", help="Run grouped headless gameplay checks in Check mode")
    parser.add_argument("--modeled-sites", action="store_true", help="Include a drive to the reviewed models")
    parser.add_argument("--suite", action="append", choices=sorted(PLAYTESTS), help="Repeat to group focused playtests")
    parser.add_argument("--godot", type=Path, default=GODOT, help="Path to the Godot Windows console executable")
    parser.add_argument("--godot-notices", type=Path, help="Folder containing the matching Godot license notices")
    args = parser.parse_args()
    if args.gameplay and args.mode != "check":
        parser.error("--gameplay is available in check mode. Build already verifies the packed game and Night Shift.")
    if bool(args.suite) != (args.mode == "playtest"):
        parser.error("Playtest mode requires at least one --suite")
    if args.mode not in {"prepare", "build"} and args.modeled_sites:
        parser.error("--modeled-sites is available in prepare and build modes")
    godot = args.godot.resolve()
    notices = args.godot_notices.resolve() if args.godot_notices else godot.parent / "licenses"
    RUNS.mkdir(parents=True, exist_ok=True)
    label = args.mode + ("-gameplay" if args.gameplay else "")
    output = Path(tempfile.mkdtemp(prefix=f"{datetime.now():%Y%m%d-%H%M%S}-{label}-", dir=RUNS))
    pipeline = Pipeline(output, godot, notices, label)
    start = perf_counter()
    print("Run folder: " + str(output), flush=True)
    try:
        if not godot.is_file():
            raise FileNotFoundError("Godot console executable not found: " + str(godot))
        with run_lock(RUNS / ".pipeline.lock"):
            if args.mode in {"check", "build"}:
                pipeline.quick_checks()
            if args.mode == "prepare":
                pipeline.prepare(index_assets=False, modeled_sites=args.modeled_sites)
            elif args.mode == "playtest":
                pipeline.run("compile-work-orders", [sys.executable, TOOLS/"compile_pilot_work_orders.py","--check"])
                selected = set().union(*(PLAYTESTS[suite] for suite in args.suite))
                pipeline.gameplay(pipeline.source, ROOT, output/"absent-development-inputs",selected)
                if "night-shift" in args.suite:
                    pipeline.night_shift()
                if len(pipeline.report["steps"])==1:
                    raise ValueError("None of the selected playtests were available")
                pipeline.report["suites"] = sorted(set(args.suite))
            elif args.mode == "build":
                pipeline.build(modeled_sites=args.modeled_sites)
            elif args.gameplay:
                pipeline.gameplay(pipeline.source, ROOT, output / "absent-development-inputs")
                pipeline.night_shift()
        pipeline.report["passed"] = True
    except (OSError, ValueError, KeyError, BadZipFile, subprocess.SubprocessError) as error:
        pipeline.report["error"] = str(error)
        print("Failed: " + str(error), file=sys.stderr)
    finally:
        pipeline.report["seconds"] = round(perf_counter() - start, 3)
        summary = output / "summary.json"
        write_json(summary, pipeline.report)
        print(("PASS" if pipeline.report["passed"] else "FAIL") + "  " + str(summary))
    return 0 if pipeline.report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
