import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
REPORT = ROOT / "reports/godot_project_check.json"

EXT_RESOURCE = re.compile(r'path="(res://[^"]+)"')
RES_LITERAL = re.compile(r'"(res://[^"]+)"')
MAIN_SCENE = re.compile(r'^run/main_scene="([^"]+)"$', re.MULTILINE)
FEATURES = re.compile(r"^config/features=PackedStringArray\(([^)]*)\)", re.MULTILINE)

DEFAULT_LOCAL_PREFIXES = (
    "assets/rva_gis/", "assets/church_hill_facades/",
    "audit_renders/", "../../outputs/richmond_free_drive/",
    "assets/route.json", "assets/shockoe.glb", "pilot_work_orders_data.gd",
)

GENERATED_DIRECTORIES = {
    "assets/rva_gis", "assets/ch_photo", "assets/church_hill_site_chunks",
    "assets/church_hill_review_chunks", "assets/church_hill_pilot_chunks",
    "assets/rva_neighborhood_facades", "assets/church_hill_facades",
    "assets/church_hill_autumn_kit", "assets/facade_pilot",
    "assets/shockoe_materials", "assets/shockoe_props",
    "assets/north22_studio", "assets/north21", "assets/mara",
    "assets/ren", "assets/church_hill_architecture",
    "outputs", "audit_renders",
}

GENERATED_EXTENSIONS = {
    ".scn", ".glb", ".gltf", ".blend", ".blend1", ".import",
    ".png", ".jpg", ".jpeg", ".hdr", ".exr", ".mp4", ".avi",
    ".wav", ".log", ".bin",
}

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


def is_generated_asset(relative):
    rel = relative
    if rel.startswith("../../"):
        rel = rel[len("../../"):]
    rel = rel.lstrip("/")
    for directory in GENERATED_DIRECTORIES:
        if rel == directory or rel.startswith(directory + "/"):
            return True
    for part in rel.split("/"):
        if part in ("outputs", "audit_renders", "rva_gis"):
            return True
    # Generated extensions only count as generated assets in the directories
    # where this repository actually emits them; a missing .glb under an
    # authored directory such as art/ is a genuine defect.
    if Path(rel).suffix.lower() in GENERATED_EXTENSIONS and (
        rel.startswith("assets/") or rel.startswith("outputs/") or rel.startswith("../../outputs/")
    ):
        return True
    return False


def committed_in_head(repo_relative):
    """True when the path is tracked in the current HEAD tree."""
    if not repo_relative:
        return False
    try:
        result = subprocess.run(
            ["git", "ls-tree", "HEAD", "--", repo_relative],
            cwd=ROOT, capture_output=True, text=True, timeout=10,
        )
        return bool(result.stdout.strip())
    except (OSError, subprocess.SubprocessError):
        return False


def classify_missing(relative, repo_relative, owner, local_prefixes=DEFAULT_LOCAL_PREFIXES):
    # A file committed in the current HEAD tree is a required checked-in asset.
    # If it is missing on disk that is a defect, even when its path or extension
    # would otherwise look generated or locally produced.
    if committed_in_head(repo_relative):
        return None
    candidates = (relative, repo_relative)
    for prefix in local_prefixes:
        if any(candidate.startswith(prefix) for candidate in candidates):
            return "local-dependency"
    if is_generated_asset(relative):
        return "generated-asset"
    if owner.startswith("tools/"):
        return "development-tool"
    return None


def check_project(project_directory, local_prefixes=DEFAULT_LOCAL_PREFIXES):
    project_file = project_directory / "project.godot"
    result = {
        "project": project_directory.name,
        "main_scene": None,
        "features": [],
        "files_checked": 0,
        "references_checked": 0,
        "missing_local_assets": [],
        "warning_details": [],
        "problems": [],
    }
    if not project_file.is_file():
        result["problems"].append("project.godot is missing")
        return result

    settings = read_settings(project_directory)
    result["main_scene"] = settings["main_scene"]
    result["features"] = settings["features"]
    has_scenes = any(path.suffix in (".tscn", ".tres") for path in project_sources(project_directory))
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
            owner = path.relative_to(project_directory).as_posix()
            kind = classify_missing(relative, repo_relative, owner, local_prefixes)
            if kind is not None:
                if relative not in result["missing_local_assets"]:
                    result["missing_local_assets"].append(relative)
                result["warning_details"].append({
                    "owner": owner,
                    "reference": reference,
                    "kind": kind,
                })
            else:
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
        for detail in result["warning_details"]:
            print(f"  {detail['kind']} reference absent (expected): {detail['reference']} ({detail['owner']})")
        for problem in result["problems"]:
            print("FAIL: " + problem)
            problems += 1

    write_json(Path(args.report), {
        "projects": results,
        "problem_count": problems,
        "note": "declared local dependencies, generated assets and development-tool references are expected absences; other missing references are defects",
    })
    if problems:
        print(f"{problems} broken reference(s).", file=sys.stderr)
        return 1
    print(f"PASS: {len(results)} project(s) resolve every committed reference.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
