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

## Files under these prefixes are produced locally (GIS exports, facade bakes,
## report outputs) and are intentionally absent from the repository. They are
## declared dependencies, not missing checked-in assets.
DEFAULT_LOCAL_DEPENDENCIES = {
    "gis": ("assets/rva_gis/", "assets/route.json"),
    "bake": ("assets/church_hill_facades/",),
    "generated": ("pilot_work_orders_data.gd",),
    "export": ("../../outputs/richmond_free_drive/", "audit_renders/", "assets/shockoe.glb"),
    "reports": (
        "../../outputs/autumn_campaign/report.json",
        "../../outputs/traffic_sim/report.json",
        "../../outputs/traffic_sim/scene_report.json",
    ),
}
DEFAULT_LOCAL_PREFIXES = tuple(
    prefix for prefixes in DEFAULT_LOCAL_DEPENDENCIES.values() for prefix in prefixes
)
LOCAL_DEPENDENCY_KINDS = ("gis", "bake", "generated", "export", "reports", "local")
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


def local_dependency_kind(relative, repo_relative, local_prefixes):
    """Classify an absent reference as a declared local dependency, if it is one."""
    candidates = (relative, repo_relative)
    for kind, prefixes in DEFAULT_LOCAL_DEPENDENCIES.items():
        if any(candidate.startswith(prefix) for candidate in candidates for prefix in prefixes):
            return kind
    if any(candidate.startswith(prefix) for candidate in candidates for prefix in local_prefixes):
        return "local"
    return ""


def project_sources(project_directory):
    found = []
    for suffix in SOURCE_SUFFIXES:
        for path in sorted(project_directory.rglob(f"*{suffix}")):
            if SKIP_PARTS.isdisjoint(path.parts):
                found.append(path)
    return found


def check_project(project_directory, local_prefixes=DEFAULT_LOCAL_PREFIXES):
    project_file = project_directory / "project.godot"
    result = {
        "project": project_directory.name,
        "main_scene": None,
        "features": [],
        "files_checked": 0,
        "references_checked": 0,
        "missing_local_assets": [],
        "local_dependencies": {kind: [] for kind in LOCAL_DEPENDENCY_KINDS},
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
            kind = local_dependency_kind(relative, repo_relative, local_prefixes)
            if kind:
                if relative not in result["missing_local_assets"]:
                    result["missing_local_assets"].append(relative)
                if relative not in result["local_dependencies"][kind]:
                    result["local_dependencies"][kind].append(relative)
            else:
                owner = path.relative_to(project_directory).as_posix()
                result["missing_checked_in_assets"].append({"owner": owner, "reference": reference})
                result["problems"].append(f"{owner} references a missing file: {reference}")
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
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args()

    projects = args.project or discover_projects()
    if not projects:
        print("No Godot projects found under godot/.", file=sys.stderr)
        return 3
    prefixes = tuple(args.local_prefix) if args.local_prefix else DEFAULT_LOCAL_PREFIXES
    results = [check_project(Path(project).resolve(), prefixes) for project in projects]

    problems = 0
    for result in results:
        print(f"{result['project']}: {result['files_checked']} files, "
              f"{result['references_checked']} references")
        for kind in LOCAL_DEPENDENCY_KINDS:
            for asset in result["local_dependencies"][kind]:
                print(f"  local {kind} dependency absent (expected): {asset}")
        for missing in result["missing_checked_in_assets"]:
            print(f"  missing checked-in asset: {missing['reference']} ({missing['owner']})")
        for problem in result["problems"]:
            print("FAIL: " + problem)
            problems += 1

    write_json(Path(args.report), {
        "projects": results,
        "problem_count": problems,
        "note": "declared local dependencies are expected absences; missing_checked_in_assets are defects",
    })
    if problems:
        print(f"{problems} broken reference(s).", file=sys.stderr)
        return 1
    print(f"PASS: {len(results)} project(s) resolve every committed reference.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
