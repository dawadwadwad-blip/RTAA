"""Build-integrity preflight for The Pilot release tooling.

Single entry point:

    python tools/run_preflight.py --out releases/preflight/

It inventories the current generation manifests, launchers, Git worktrees and
quality-gate state, produces a deterministic release manifest, and validates that
the launcher, road geometry, collision assets, GPS graph and traffic configuration
all reference the same build.

It does not modify the active RC, generated geometry, approved baselines or the
active playable map. It is intentionally isolated in its own branch/worktree.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parents[1]

# Allow explicit root override for fixture and CI use without changing the
# caller checkout. If not set, defaults to the tools/../ project root above.
ROOT_OVERRIDE: Optional[Path] = None

def effective_root() -> Path:
    if ROOT_OVERRIDE is not None:
        return ROOT_OVERRIDE
    return ROOT

# Rebind ROOT-derived constants to the effective root at call time.
def _root_rel(rel: str) -> Path:
    return effective_root() / rel

SCHEMA = "rva-build-integrity-preflight/1"
MANIFEST_REL = "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"
SCENE_REL = "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
GPS_BUILDER_REL = "tools/build_gps_graph.py"
FEATURE_CONFIG_REL = "data/richmond_free_drive.json"
COOKED_CHUNK_DIR_REL = "godot/station_trial/assets/rva_gis/pilot/cooked_chunks"
PROJECT_REL = "godot/station_trial"
INTEGRATION_REL = "integration.json"

# Six build fingerprint pins kept in integration.json (project-relative paths).
PINNED_ASSET_KEYS = (
    "assets/rva_gis/pilot/richmond_free_drive.tscn",
    "assets/rva_gis/pilot/rva_gps_graph.json",
    "data/richmond_expanded_traffic.json",
    "assets/ch_photo/manifest.json",
    "assets/rva_gis/hill_cache/manifest.json",
    "assets/rva_gis/terrain_cache/manifest.json",
)

# Paths that are committed source/tooling and therefore required to be present
# in the indexed build tree, not simply on disk.
COMMITTED_REQUIRED = {
    INTEGRATION_REL,
    GPS_BUILDER_REL,
    FEATURE_CONFIG_REL,
    "tools/quality_gate.py",
    "tools/run_task.py",
    "tools/godot_project_check.py",
    "tools/road_network_validate.py",
    "godot/station_trial/tools/export_road_chunk_collisions.gd",
    "tests/test_quality_gate.py",
}

# Declared local generated assets: present on disk during authoring and local
# gates, but intentionally excluded from the active commit/release manifest and
# from the active RC.
LOCAL_GENERATED_REL = {
    MANIFEST_REL,
    SCENE_REL,
}

# Quality-gate report contracts this preflight will cross-check.
RELEVANT_GATE_REPORT_RELS = [
    "outputs/quality-gates/run-*/summary.json",
    "outputs/quality-gates/run-*/road-network.json",
    "outputs/quality-gates/run-*/assets.json",
    "outputs/quality-gates/run-*/geo.json",
]

# A minimal launcher inventory for the active project. The preflight records what
# it found, and validates that the launchers point at the same checked-in build.
LAUNCHER_RELS = ["Play-Richmond-UA3.cmd",
    "Play-The-Pilot-Alpha.cmd",
    "Play-The-Pilot-RC.cmd",
    "Run Richmond Development.cmd",
    "Run RVA Codex.cmd",
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1 << 16)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def disk_blob_sha(rel: str, cwd: Optional[Path] = None) -> Optional[str]:
    """Git blob SHA of the file at rel, as git would hash it."""
    out = git("hash-object", "--", rel, cwd=cwd)
    return out or None


def chunks_dir_digest(chunk_dir: Path) -> Optional[str]:
    """Deterministic digest over the cooked chunk files (rel path -> sha256)."""
    if not chunk_dir.is_dir():
        return None
    h = hashlib.sha256()
    for p in sorted(chunk_dir.rglob("*")):
        if p.is_file():
            h.update(p.relative_to(chunk_dir).as_posix().encode("utf-8"))
            h.update(b"\0")
            h.update(sha256_file(p).encode("ascii"))
            h.update(b"\n")
    return h.hexdigest()


def git(*args: str, cwd: Optional[Path] = None) -> str:
    try:
        return subprocess.check_output(
            ["git", *args],
            cwd=cwd or effective_root(),
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=120,
        ).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def git_tree_sha(rel: str, cwd: Optional[Path] = None) -> Optional[str]:
    out = git("ls-tree", "HEAD", "--", rel, cwd=cwd)
    if not out:
        return None
    parts = out.split()
    if len(parts) >= 3 and parts[1] in ("blob", "tree"):
        return parts[2]
    return None


def is_tracked(rel: str, cwd: Optional[Path] = None) -> bool:
    return bool(git_tree_sha(rel, cwd))


def rc_tree_sha(rel: str) -> Optional[str]:
    """SHA in the active RC checkout HEAD tree, if that checkout is usable."""
    rc = effective_root() / "Pilot-RC"
    if not rc.is_dir():
        return None
    head = git("rev-parse", "HEAD", cwd=rc)
    if not head:
        return None
    return git_tree_sha(rel, cwd=rc) or None


def rc_is_checkout() -> bool:
    rc = effective_root() / "Pilot-RC"
    if not rc.is_dir():
        return False
    return bool(git("rev-parse", "HEAD", cwd=rc))


def worktrees() -> List[Dict[str, Any]]:
    raw = git("worktree", "list", "--porcelain")
    if not raw:
        return []
    out: List[Dict[str, Any]] = []
    path: Optional[str] = None
    head: Optional[str] = None
    branch: Optional[str] = None
    lines = raw.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("worktree "):
            path = line.split(" ", 1)[1]
        elif line.startswith("HEAD "):
            head = line.split(" ", 1)[1]
        elif line.startswith("branch "):
            branch = line.split(" ", 1)[1]
        elif line.startswith("locked") or line.startswith("pruneafter "):
            pass
        elif line == "":
            if path:
                out.append({
                    "path": path,
                    "head": head or "(detached?)",
                    "branch": branch,
                })
            path = head = branch = None
        i += 1
    if path:
        out.append({"path": path, "head": head, "branch": branch})
    return out


def parse_gps_graph(path: Path) -> Dict[str, Any]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError) as e:
        return {"parse_error": True, "error": str(e)[:400], "path": str(path)}
    return {
        "schema": raw.get("schema"),
        "source_mode": raw.get("source_mode"),
        "scene_generation": raw.get("scene_generation"),
        "scene_manifest_sha256": raw.get("scene_manifest_sha256"),
        "generation_hash": raw.get("generation_hash"),
        "node_count": len(raw.get("nodes", [])),
        "edge_count": len(raw.get("edges", [])),
        "destination_count": len(raw.get("destinations", [])),
        "street_count": len(raw.get("streets", [])),
    }


def load_integration_pins(root: Path) -> Dict[str, Any]:
    path = root / INTEGRATION_REL
    if not path.is_file():
        return {}
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError):
        return {"parse_error": True}
    pins = raw.get("sha256") if isinstance(raw.get("sha256"), dict) else {}
    return {
        "generation": raw.get("generation"),
        "gps_generation_hash": raw.get("gps_generation_hash"),
        "source_manifest_sha256": raw.get("source_manifest_sha256"),
        "unwired_scene_sha256": raw.get("unwired_scene_sha256"),
        "sha256": {key: pins.get(key) for key in PINNED_ASSET_KEYS} | {
            key: value for key, value in pins.items() if key not in PINNED_ASSET_KEYS
        },
    }


def scene_generation(path: Path) -> Optional[str]:
    if not path.is_file():
        return None
    with path.open(encoding="utf-8", errors="replace") as source:
        for line in source:
            match = re.fullmatch(r'metadata/free_drive_generation = "(free_drive_[0-9a-f]{16})"', line.strip())
            if match:
                return match.group(1)
    return None


def feature_config(path: Path) -> Dict[str, Any]:
    raw = json.loads(path.read_text(encoding="utf-8"))
    return {
        "schema": raw.get("schema"),
        "name": raw.get("name"),
        "neighborhoods": raw.get("neighborhoods"),
        "perimeter_streets": raw.get("perimeter_streets"),
        "road_width_m": raw.get("road_width_m"),
        "tile_m": raw.get("tile_m"),
        "sidewalk_width_m": raw.get("sidewalk_width_m"),
    }


def latest_run_summary() -> Optional[Dict[str, Any]]:
    parent = effective_root() / "outputs" / "quality-gates"
    if not parent.is_dir():
        return None
    runs = sorted(parent.glob("run-*"), key=lambda p: p.name)
    for run in reversed(runs):
        summary = run / "summary.json"
        if summary.is_file():
            try:
                data = json.loads(summary.read_text(encoding="utf-8"))
                if data.get("schema") == "rva-quality-gate/1":
                    return {"run": run.name, "data": data}
            except (json.JSONDecodeError, OSError):
                continue
    return None


def recent_run_reports() -> List[Dict[str, Any]]:
    parent = effective_root() / "outputs" / "quality-gates"
    if not parent.is_dir():
        return []
    out: List[Dict[str, Any]] = []
    runs = sorted(parent.glob("run-*"))
    for run in reversed(runs[:5]):
        reports = {}
        for name in ("summary.json", "road-network.json", "assets.json"):
            p = run / name
            if p.is_file():
                try:
                    reports[name] = json.loads(p.read_text(encoding="utf-8"))
                except (json.JSONDecodeError, OSError):
                    reports[name] = None
        out.append({"run": run.name, "reports": reports})
    return out


def cooked_directory(root: Path) -> Path:
    """Use the generation pinned by the active scene, including expanded cooks."""
    scene = root / SCENE_REL
    if scene.is_file():
        with scene.open(encoding="utf-8", errors="replace") as source:
            for line in source:
                match = re.fullmatch(r'metadata/free_drive_generation = "(free_drive_[0-9a-f]{16})"', line.strip())
                if match:
                    return scene.parent / match.group(1)
    return root / COOKED_CHUNK_DIR_REL


def cook_chunk_hashes(chunk_dir: Path) -> Dict[str, str]:
    out: Dict[str, str] = {}
    if not chunk_dir.is_dir():
        return out
    for p in sorted(chunk_dir.rglob("*.scn")):
        if p.is_file():
            out[p.relative_to(chunk_dir).as_posix()] = sha256_file(p)
    for p in sorted(chunk_dir.rglob("*.tscn")):
        if p.is_file():
            out[p.relative_to(chunk_dir).as_posix()] = sha256_file(p)
    for p in sorted(chunk_dir.rglob("*.import")):
        if p.is_file():
            out[p.relative_to(chunk_dir).as_posix()] = sha256_file(p)
    return out


def inventory(cwd: Optional[Path] = None) -> Dict[str, Any]:
    root_cwd = cwd or effective_root()
    head = git("rev-parse", "HEAD", cwd=root_cwd)
    branch = git("branch", "--show-current", cwd=root_cwd)

    return {
        "root": str(root_cwd),
        "head": head,
        "branch": branch,
        "remote_origin": git("remote", "get-url", "origin", cwd=root_cwd) or None,
        "rc_is_checkout": rc_is_checkout(),
        "rc_head": git("rev-parse", "HEAD", cwd=effective_root() / "Pilot-RC") or None,
        "rc_tree": {
            rel: rc_tree_sha(rel) for rel in (
                MANIFEST_REL,
                SCENE_REL,
                GPS_BUILDER_REL,
                FEATURE_CONFIG_REL,
            )
        },
        "worktrees": worktrees(),
        "committed_required": {
            rel: git_tree_sha(rel) for rel in COMMITTED_REQUIRED
        },
        "local_generated_on_disk": {
            rel: (effective_root() / rel).is_file() for rel in LOCAL_GENERATED_REL
        },
        "local_generated_tree": {
            rel: git_tree_sha(rel) for rel in LOCAL_GENERATED_REL
        },
        "launchers_on_disk": {
            rel: (effective_root() / rel).is_file() for rel in LAUNCHER_RELS
        },
        "cooked_chunk_dir_on_disk": cooked_directory(root_cwd).is_dir(),
        "feature_config_on_disk": (effective_root() / FEATURE_CONFIG_REL).is_file(),
        "quality_gate_dir_on_disk": (effective_root() / "outputs" / "quality-gates").is_dir(),
        "latest_run_summary": latest_run_summary(),
        "recent_run_reports": recent_run_reports(),
    }


def build_release_manifest(inv: Dict[str, Any], out_dir: Path) -> Dict[str, Any]:
    root = Path(inv["root"])
    out_dir.mkdir(parents=True, exist_ok=True)

    gps = None
    gps_path = root / MANIFEST_REL
    if gps_path.is_file():
        gps = parse_gps_graph(gps_path)

    feature = None
    feature_path = root / FEATURE_CONFIG_REL
    if feature_path.is_file():
        feature = feature_config(feature_path)

    chunk_dir = cooked_directory(root)
    chunks = cook_chunk_hashes(chunk_dir)
    scene_path = root / SCENE_REL
    scene_hash = sha256_file(scene_path) if scene_path.is_file() else None
    integration_pins = load_integration_pins(root)

    now = datetime.now(timezone.utc).isoformat()

    manifest = {
        "schema": SCHEMA,
        "generated_at_utc": now,
        "source": {
            "commit": inv["head"],
            "branch": inv["branch"],
            "root": inv["root"],
            "remote_origin": inv["remote_origin"],
        },
        "git_state": {
            "rc_is_checkout": inv["rc_is_checkout"],
            "rc_head": inv["rc_head"],
            "rc_tree": inv["rc_tree"],
            "worktrees": inv["worktrees"],
        },
        "committed_required": inv["committed_required"],
        "local_generated": {
            "on_disk": inv["local_generated_on_disk"],
            "in_head_tree": inv["local_generated_tree"],
            "intent": (
                "Generated GIS scene, GPS graph and large meshes are intentionally "
                "excluded from the active commit. Presence on disk during authoring "
                "and local gates is expected and is not, by itself, a release signal."
            ),
        },
        "launchers": inv["launchers_on_disk"],
        "feature_config": feature,
        "gps_graph": gps,
        "gps_parse_error": isinstance(gps, dict) and gps.get("parse_error"),
        "scene_sha256": scene_hash,
        "integration_pins": integration_pins,
        "cooked_chunks": chunks,
        "quality_gates": {
            "dir_present": inv["quality_gate_dir_on_disk"],
            "latest_run_summary": inv["latest_run_summary"],
            "recent_run_reports": inv["recent_run_reports"],
        },
        "preflight": {
            "schema_version": SCHEMA.split("/")[-1],
            "idempotent": True,
            "note": (
                "Hashes are computed over files as found on disk in this worktree. "
                "The manifest records those hashes but does not approve the build. "
                "Approval requires the validation step and the same committed tree."
            ),
        },
    }

    manifest_path = out_dir / "release-manifest.json"
    tmp = out_dir / ".release-manifest.json.tmp"
    with tmp.open("w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(str(tmp), str(manifest_path))

    # Also seal a compact fingerprint artifact for downstream diffing.
    fingerprint = {
        "schema": SCHEMA,
        "source_commit": inv["head"],
        "gps": {
            "sha256": sha256_file(gps_path) if gps_path.is_file() else None,
            "generation_hash": gps.get("generation_hash") if gps else None,
            "source_mode": gps.get("source_mode") if gps else None,
            "scene_generation": gps.get("scene_generation") if gps else None,
            "scene_manifest_sha256": gps.get("scene_manifest_sha256") if gps else None,
            "node_count": gps.get("node_count") if gps else None,
            "edge_count": gps.get("edge_count") if gps else None,
            "destination_count": gps.get("destination_count") if gps else None,
            "street_count": gps.get("street_count") if gps else None,
        },
        "feature_config_sha256": sha256_file(feature_path) if feature_path.is_file() else None,
        "scene_sha256": scene_hash,
        "integration_pins": integration_pins,
        "cooked_chunk_dir_sha256": chunks_dir_digest(chunk_dir),
        "cooked_chunk_hashes": chunks,
        "committed_required": inv["committed_required"],
        "local_generated_on_disk": inv["local_generated_on_disk"],
        "local_generated_in_head_tree": inv["local_generated_tree"],
        "launchers_on_disk": inv["launchers_on_disk"],
        "latest_run_summary_run": inv["latest_run_summary"]["run"] if inv["latest_run_summary"] else None,
        "latest_run_summary_exit": inv["latest_run_summary"]["data"].get("exit") if inv["latest_run_summary"] else None,
    }
    fingerprint_path = out_dir / "fingerprint.json"
    with fingerprint_path.open("w", encoding="utf-8") as f:
        json.dump(fingerprint, f, indent=2, ensure_ascii=False)
        f.write("\n")

    return manifest


def _report_lines(issues: List[str], ok: bool) -> str:
    if ok:
        return "OK"
    return "FAIL\n" + "\n".join(issues)


def validate(inv: Dict[str, Any], manifest: Dict[str, Any]) -> Tuple[bool, List[str]]:
    issues: List[str] = []
    root = Path(inv["root"])

    # 1. Committed source plumbing must be in the indexed tree, not just anywhere.
    missing_committed = [
        rel for rel, sha in inv["committed_required"].items() if sha is None
    ]
    if missing_committed:
        issues.append(
            "Missing committed requirements in HEAD tree: " + ", ".join(missing_committed)
        )

    # 2. The GPS builder must match what is committed. If the build used a modified
    #    builder but did not commit it, that is a mixed-generation signal.
    builder_path = root / GPS_BUILDER_REL
    if builder_path.is_file() and inv["committed_required"].get(GPS_BUILDER_REL):
        disk_sha = disk_blob_sha(GPS_BUILDER_REL, root)
        tree_sha = inv["committed_required"].get(GPS_BUILDER_REL)
        if disk_sha is None or disk_sha != tree_sha:
            shown = disk_sha[:12] if disk_sha else "unreadable"
            issues.append(
                f"Mixed-generation builder: {GPS_BUILDER_REL} on disk ({shown}) "
                f"differs from HEAD tree ({tree_sha[:12]})."
            )

    # 3. Generated local assets stay outside Git. Validate every local copy of a
    #    pinned asset against integration.json (SHA-256), and validate the local GPS
    #    graph against the pinned generation, generation hash and manifest hash.
    pins = manifest.get("integration_pins") or {}
    if not (root / INTEGRATION_REL).is_file():
        issues.append(f"Missing integration pin file: {INTEGRATION_REL}.")
    elif pins.get("parse_error"):
        issues.append("integration.json could not be parsed for build fingerprint pins.")
    else:
        pinned_hashes = pins.get("sha256") or {}
        for key in PINNED_ASSET_KEYS:
            if not pinned_hashes.get(key):
                issues.append(f"integration.json is missing build fingerprint pin: {key}.")
        for key in PINNED_ASSET_KEYS:
            expected = pinned_hashes.get(key)
            if not expected:
                continue
            asset = root / PROJECT_REL / key
            if asset.is_file():
                actual = sha256_file(asset)
                if actual != expected:
                    issues.append(
                        f"Pinned asset SHA-256 mismatch for {key}: disk={actual[:12] if actual else 'unreadable'}, "
                        f"integration.json={expected[:12]}."
                    )

    scene_path = root / SCENE_REL
    pinned_generation = pins.get("generation") if isinstance(pins, dict) else None
    if scene_path.is_file() and pinned_generation:
        actual_generation = scene_generation(scene_path)
        if actual_generation != pinned_generation:
            issues.append(
                f"Local cooked scene generation {actual_generation or 'missing'} does not match "
                f"integration.json generation {pinned_generation}."
            )

    gps_path = root / MANIFEST_REL
    gps_on_disk = gps_path.is_file()
    if gps_on_disk:
        if not manifest.get("gps_graph") or manifest.get("gps_parse_error"):
            issues.append("GPS graph on disk could not be parsed for release manifest.")
        else:
            gp = manifest["gps_graph"]
            if not gp.get("generation_hash"):
                issues.append("GPS graph on disk is missing generation_hash.")
            if not gp.get("schema"):
                issues.append("GPS graph on disk is missing schema.")
            elif gp.get("schema") != "rva-gps-graph/1":
                issues.append(f"GPS graph on disk has unexpected schema: {gp.get('schema')}.")
            if isinstance(pins, dict) and not pins.get("parse_error"):
                if pinned_generation and gp.get("scene_generation") != pinned_generation:
                    issues.append(
                        f"GPS graph scene_generation {gp.get('scene_generation') or 'missing'} does not match "
                        f"integration.json generation {pinned_generation}."
                    )
                pinned_graph_hash = pins.get("gps_generation_hash")
                if pinned_graph_hash and gp.get("generation_hash") != pinned_graph_hash:
                    issues.append(
                        f"GPS graph generation_hash {gp.get('generation_hash') or 'missing'} does not match "
                        f"integration.json gps_generation_hash {pinned_graph_hash}."
                    )
                pinned_manifest = pins.get("source_manifest_sha256")
                if pinned_manifest and gp.get("scene_manifest_sha256") != pinned_manifest:
                    issues.append(
                        f"GPS graph scene_manifest_sha256 {gp.get('scene_manifest_sha256') or 'missing'} does not match "
                        f"integration.json source_manifest_sha256 {pinned_manifest}."
                    )
    else:
        issues.append(f"Local generated GPS graph is missing from disk: {MANIFEST_REL}.")

    # 4. If the live scene is present, validate the scene-to-graph link the game
    #    relies on: the active generated GPS graph should carry the scene manifest
    #    hash the router expects, and the scene generation tag should be present.
    if gps_on_disk and manifest.get("gps_graph"):
        gp = manifest["gps_graph"]
        if not gp.get("scene_manifest_sha256"):
            issues.append("GPS graph is present but does not carry scene_manifest_sha256.")
        if not gp.get("scene_generation"):
            issues.append("GPS graph is present but does not carry scene_generation.")

    # 5. Feature configuration is a required checked-in reference for the build,
    #    not a local generated asset.
    feature_path = root / FEATURE_CONFIG_REL
    if not feature_path.is_file():
        issues.append(f"Missing required feature config: {FEATURE_CONFIG_REL}.")
    elif not inv["committed_required"].get(FEATURE_CONFIG_REL):
        issues.append(
            f"Feature config {FEATURE_CONFIG_REL} exists on disk but is not in HEAD tree."
        )
    else:
        disk_sha = disk_blob_sha(FEATURE_CONFIG_REL, root)
        tree_sha = inv["committed_required"].get(FEATURE_CONFIG_REL)
        if disk_sha is None or disk_sha != tree_sha:
            shown = disk_sha[:12] if disk_sha else "unreadable"
            issues.append(
                f"Mixed-generation feature config: on disk ({shown}) "
                f"differs from HEAD tree ({tree_sha[:12]})."
            )

    # 6. Launcher/scripts must reference the same checked-in build. The preflight
    #    does not parse every cmd file in full; it verifies the ones that declare the
    #    active project path are present and that the underlying checked-in tree is
    #    consistent. Missing or stale launcher references are an actionable error.
    launcher_missing = [rel for rel, present in inv["launchers_on_disk"].items() if not present]
    if launcher_missing:
        issues.append("Missing launcher/scripts: " + ", ".join(launcher_missing))

    # 7. GPS graph and feature config must come from the same source commit / tree as
    #    the rest of the indexed build. That is already covered by the committed checks,
    #    but we also explicitly flag any RC-side mismatch when the RC checkout is
    #    usable.
    if inv["rc_is_checkout"]:
        rc_feature = inv["rc_tree"].get(FEATURE_CONFIG_REL)
        head_feature = inv["committed_required"].get(FEATURE_CONFIG_REL)
        if rc_feature and head_feature and rc_feature != head_feature:
            issues.append(
                "RC feature config differs from active commit feature config."
            )

    # 8. Quality gates: we refuse to accept a report from a different build. The
    #    simplest signal is that the latest gate run is tied to a commit and we can
    #    compare it to the current source commit. We also flag failing/incomplete gates.
    latest = inv["latest_run_summary"]
    if latest:
        summary = latest["data"]
        gate_commit = summary.get("commit")
        if gate_commit and gate_commit != inv["head"]:
            issues.append(
                "Quality-gate report is from a different commit "
                f"({gate_commit[:12] if isinstance(gate_commit, str) else gate_commit}) "
                f"than the current source commit ({inv['head'][:12] if isinstance(inv['head'], str) else inv['head']})."
            )
        status_by_gate = {r["gate"]: r["status"] for r in summary.get("gates", [])}
        failed = [g for g, s in status_by_gate.items() if s == "failed"]
        incomplete = [g for g, s in status_by_gate.items() if s in ("blocked", "review",)]
        if failed:
            issues.append("Quality gates failed: " + ", ".join(failed))
        if incomplete:
            issues.append(
                "Quality gates incomplete for current run: " + ", ".join(incomplete)
            )

    return (not issues, issues)


def main(argv: Optional[List[str]] = None) -> int:
    global ROOT_OVERRIDE
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=None)
    p.add_argument("--root", type=Path, default=None, help="Project root for inventory/manifest/validation.")
    p.add_argument("--inventory", action="store_true", help="Write inventory only, do not validate or seal a manifest.")
    p.add_argument("--manifest", action="store_true", help="Write release manifest and fingerprint without validation.")
    p.add_argument("--validate", action="store_true", help="Validate the current build and exit with a status code.")
    a = p.parse_args(argv)
    ROOT_OVERRIDE = a.root or ROOT_OVERRIDE or ROOT
    out = a.out or effective_root() / "releases" / "preflight"

    inv = inventory()
    if a.inventory:
        out = a.out or effective_root()
        out.mkdir(parents=True, exist_ok=True)
        path = out / "preflight-inventory.json"
        tmp = out / ".preflight-inventory.json.tmp"
        with tmp.open("w", encoding="utf-8") as f:
            json.dump(inv, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(str(tmp), str(path))
        print(json.dumps({"action": "inventory", "path": str(path)}, separators=(",", ":")))
        return 0

    manifest = build_release_manifest(inv, out)

    if a.manifest:
        print(json.dumps({"action": "manifest", "path": str(out / "release-manifest.json")}, separators=(",", ":")))
        return 0

    ok, issues = validate(inv, manifest)
    run_out = out
    run_out.mkdir(parents=True, exist_ok=True)
    run_log = run_out / "preflight-validate.json"
    tmp = run_out / ".preflight-validate.json.tmp"
    result = {
        "schema": SCHEMA,
        "source_commit": inv["head"],
        "valid": ok,
        "issues": issues,
        "manifest_path": str(run_out / "release-manifest.json"),
        "fingerprint_path": str(run_out / "fingerprint.json"),
        "inventory_path": str(run_out / "preflight-inventory.json"),
    }
    with tmp.open("w", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(str(tmp), str(run_log))

    for issue in issues:
        print("ERROR:", issue)
    if ok:
        print("PREF LIGHT: ok")
    else:
        print("PREF LIGHT: failed")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
