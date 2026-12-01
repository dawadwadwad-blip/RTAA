import argparse
import json
import re
import sys
from pathlib import Path

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
REPORT = ROOT / "reports/godot_project_check.json"

EXT_RESOURCE = re.compile(r'path="(res://[^"]+)"')
RES_LITERAL = re.compile(r'"(res://[^"]+)"')
MAIN_SCENE = re.compile(r'^run/main_scene="([^"]+)"$', re.MULTILINE)
FEATURES = re.compile(r"^config/features=PackedStringArray\(([^)]*)\)", re.MULTILINE)

## Missing references are classified by how they are produced. GIS cook and bake
## outputs are expected absences; a missing checked-in asset remains a defect.
DEFAULT_GIS_PREFIXES = ("assets/rva_gis/", "../../outputs/richmond_free_drive/")
DEFAULT_BAKE_PREFIXES = ("assets/church_hill_facades/",)
DEFAULT_LOCAL_PREFIXES = (
    "audit_renders/", "assets/route.json", "assets/shockoe.glb", "pilot_work_orders_data.gd",
)
SKIP_PARTS = {".godot"}
SOURCE_SUFFIXES = (".tscn", ".tres", ".gd")


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_settings(project_directory):
    text = (project_directory / "project.godot").read_text(encoding="utf-8")
    main = MAIN_SCENE.search(text)
    features = FEATURES.search(text)
    return {
        "main_scene": main.group(1) if main else None,
        "features": [part.strip().strip('"') for part in features.group(1).split(",")] if features else [],
    }


def references(path):
    """Every res:// path a scene, resource or script literal points at."""
    text = path.read_text(encoding="utf-8", errors="replace")
    pattern = EXT_RESOURCE if path.suffix in (".tscn", ".tres") else RES_LITERAL
    return sorted(set(pattern.findall(text)))


def project_sources(project_directory):
    found = []
    for suffix in SOURCE_SUFFIXES:
        for path in sorted(project_directory.rglob(f"*{suffix}")):
            if SKIP_PARTS.isdisjoint(path.parts):
                found.append(path)
    return found


def check_project(project_directory, local_prefixes=DEFAULT_LOCAL_PREFIXES,
                  gis_prefixes=DEFAULT_GIS_PREFIXES, bake_prefixes=DEFAULT_BAKE_PREFIXES):
    project_file = project_directory / "project.godot"
    result = {
        "project": project_directory.name,
        "main_scene": None,
        "features": [],
        "files_checked": 0,
        "references_checked": 0,
        "missing_gis_assets": [],
        "missing_bake_assets": [],
        "missing_local_assets": [],
        "missing_checked_in_assets": [],
        "problems": [],
    }
    if not project_file.is_file():
        result["problems"].append("project.godot is missing")
        return result

    settings = read_settings(project_directory)
    result["main_scene"] = settings["main_scene"]
    result["features"] = settings["features"]
    has_scenes = any(path.suffix in (".tscn", ".tres") for path in project_sources(project_directory))
    # A headless logic project has no scenes and legitimately has no main scene.
    if settings["main_scene"] is None:
        if has_scenes:
            result["problems"].append("project.godot declares no run/main_scene")
    elif not (project_directory / settings["main_scene"][len("res://"):]).is_file():
        result["problems"].append(f"main scene is missing: {settings['main_scene']}")
    if not any(feature.startswith("4.") for feature in settings["features"]):
        result["problems"].append("config/features does not pin a Godot 4 version")

    for path in project_sources(project_directory):
        result["files_checked"] += 1
        for reference in references(path):
            result["references_checked"] += 1
            relative = reference[len("res://"):]
            target = project_directory / relative
            if target.exists():
                continue
            repo_relative = target.relative_to(ROOT).as_posix() if target.is_relative_to(ROOT) else relative
            candidates = (relative, repo_relative)
            if any(candidate.startswith(prefix) for candidate in candidates for prefix in bake_prefixes):
                bucket = "missing_bake_assets"
            elif any(candidate.startswith(prefix) for candidate in candidates for prefix in gis_prefixes):
                bucket = "missing_gis_assets"
            elif any(candidate.startswith(prefix) for candidate in candidates for prefix in local_prefixes):
                bucket = "missing_local_assets"
            else:
                bucket = "missing_checked_in_assets"
                owner = path.relative_to(project_directory).as_posix()
                result["problems"].append(f"{owner} references a missing file: {reference}")
            if relative not in result[bucket]:
                result[bucket].append(relative)
    return result


def discover_projects():
    return sorted(path.parent for path in (ROOT / "godot").glob("*/project.godot"))


def main():
    parser = argparse.ArgumentParser(
        description="Check Godot projects for missing scenes, scripts and resource references.")
    parser.add_argument("--project", type=Path, action="append",
                        help="Project directory to check. Defaults to every godot/*/project.godot.")
    parser.add_argument("--local-prefix", action="append",
                        help="Path prefix expected to be produced locally; missing files become warnings.")
    parser.add_argument("--gis-prefix", action="append",
                        help="Path prefix produced by the GIS cook; missing files are expected warnings.")
    parser.add_argument("--bake-prefix", action="append",
                        help="Path prefix produced by the bake; missing files are expected warnings.")
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args()

    projects = args.project or discover_projects()
    if not projects:
        print("No Godot projects found under godot/.", file=sys.stderr)
        return 3
    prefixes = tuple(args.local_prefix) if args.local_prefix else DEFAULT_LOCAL_PREFIXES
    gis_prefixes = tuple(args.gis_prefix) if args.gis_prefix else DEFAULT_GIS_PREFIXES
    bake_prefixes = tuple(args.bake_prefix) if args.bake_prefix else DEFAULT_BAKE_PREFIXES
    results = [check_project(Path(project).resolve(), prefixes, gis_prefixes, bake_prefixes)
               for project in projects]

    problems = 0
    for result in results:
        print(f"{result['project']}: {result['files_checked']} files, "
              f"{result['references_checked']} references")
        for label, key in (("GIS dependency absent (expected)", "missing_gis_assets"),
                           ("bake dependency absent (expected)", "missing_bake_assets"),
                           ("local-only asset absent (expected)", "missing_local_assets")):
            for asset in result[key]:
                print(f"  {label}: {asset}")
        for problem in result["problems"]:
            print("FAIL: " + problem)
            problems += 1

    write_json(Path(args.report), {
        "projects": results,
        "problem_count": problems,
        "note": ("GIS, bake and other local-only assets are expected absences; "
                 "missing checked-in assets are defects"),
    })
    if problems:
        print(f"{problems} broken reference(s).", file=sys.stderr)
        return 1
    print(f"PASS: {len(results)} project(s) resolve every committed reference.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
