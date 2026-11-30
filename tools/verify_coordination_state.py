#!/usr/bin/env python3
"""Deterministic, read-only validation of shared multi-agent coordination state.

RVA runs several autonomous providers (Codex, Kimi, Antigravity, OpenCode)
against one working tree. This tool checks the shared, provider-neutral
coordination files for internal consistency so agents do not build on stale
or divergent state. It never modifies anything.

Authoritative shared state (see AGENTS.md, docs/Richmond_Automation.md,
docs/Richmond_Gauntlet.md):

- data/development_tasks.json      task queue (schema rva-development-tasks/1)
- data/richmond_gauntlet.json      Gauntlet state (schema rva-gauntlet/1)
- outputs/automation/state.json    controller run state (generated, checked if present)
- outputs/automation/gauntlet.json Gauntlet snapshot (generated, checked if present)
- .task-run.lock / outputs/automation/.lock  advisory locks (presence reported)

Exit code 0 when no errors; 1 when errors are found; warnings never fail.

Usage:
    python tools/verify_coordination_state.py [--repo-root PATH] [--json]
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

DEVELOPMENT_TASKS_SCHEMA = "rva-development-tasks/1"
GAUNTLET_SCHEMA = "rva-gauntlet/1"
TASK_KINDS = {"local", "decision", "ai-review"}
CONTROLLER_STATUSES = {"passed", "failed", "waiting", "skipped", "running", "blocked"}
GAUNTLET_LEVELS = {"micro", "standard", "deep"}
GIT_SHA_RE = re.compile(r"^[0-9a-f]{40}$")
WINDOWS_ABS_RE = re.compile(r"^[A-Za-z]:[\\/]")


def _load_json(path: Path, errors: list[str], label: str):
    if not path.is_file():
        errors.append(f"{label}: missing required file {path}")
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        errors.append(f"{label}: cannot parse JSON ({exc})")
        return None


def _is_repo_relative_existing(root: Path, value: str) -> bool:
    """True if a referenced artifact exists; tolerate repo-relative or absolute paths."""
    if not isinstance(value, str) or not value:
        return False
    candidate = Path(value)
    if not candidate.is_absolute() and not WINDOWS_ABS_RE.match(value):
        candidate = root / value
    try:
        return candidate.exists()
    except OSError:
        return False


def verify_development_tasks(data, root: Path, errors: list[str], warnings: list[str]) -> None:
    label = "development_tasks"
    if data is None:
        return
    if data.get("schema") != DEVELOPMENT_TASKS_SCHEMA:
        errors.append(f"{label}: schema must be {DEVELOPMENT_TASKS_SCHEMA!r}, got {data.get('schema')!r}")
    tasks = data.get("tasks")
    if not isinstance(tasks, list) or not tasks:
        errors.append(f"{label}: 'tasks' must be a non-empty list")
        return

    ids: list[str] = []
    for index, task in enumerate(tasks):
        where = f"{label}: tasks[{index}]"
        if not isinstance(task, dict):
            errors.append(f"{where} must be an object")
            continue
        task_id = task.get("id")
        if not isinstance(task_id, str) or not task_id:
            errors.append(f"{where}: missing non-empty 'id'")
            continue
        ids.append(task_id)
        kind = task.get("kind")
        if kind not in TASK_KINDS:
            errors.append(f"{where} ({task_id}): kind must be one of {sorted(TASK_KINDS)}, got {kind!r}")
        if kind == "local" and not task.get("command"):
            errors.append(f"{where} ({task_id}): local task missing 'command'")
        if kind == "ai-review" and not task.get("prompt"):
            errors.append(f"{where} ({task_id}): ai-review task missing 'prompt'")
        priority = task.get("priority")
        if not isinstance(priority, int):
            errors.append(f"{where} ({task_id}): 'priority' must be an integer")
        timeout = task.get("timeout")
        if timeout is not None and (not isinstance(timeout, int) or timeout <= 0):
            errors.append(f"{where} ({task_id}): 'timeout' must be a positive integer or null")
        if kind == "local" and timeout is None:
            errors.append(f"{where} ({task_id}): local task missing positive integer 'timeout'")
        after = task.get("after", [])
        if not isinstance(after, list) or any(not isinstance(a, str) for a in after):
            errors.append(f"{where} ({task_id}): 'after' must be a list of task ids")
        for key in ("title",):
            if not isinstance(task.get(key), str) or not task.get(key):
                errors.append(f"{where} ({task_id}): missing non-empty '{key}'")

    if len(ids) != len(set(ids)):
        dupes = sorted({i for i in ids if ids.count(i) > 1})
        errors.append(f"{label}: duplicate task ids: {dupes}")

    known = set(ids)
    edges: dict[str, list[str]] = {}
    for task in tasks:
        if not isinstance(task, dict) or not isinstance(task.get("id"), str):
            continue
        task_id = task["id"]
        after = [a for a in task.get("after", []) if isinstance(a, str)]
        for dep in after:
            if dep not in known:
                errors.append(f"{label}: task '{task_id}' depends on unknown task '{dep}'")
            if dep == task_id:
                errors.append(f"{label}: task '{task_id}' depends on itself")
        edges[task_id] = [d for d in after if d in known and d != task_id]

    # cycle detection (iterative DFS, deterministic)
    WHITE, GRAY, BLACK = 0, 1, 2
    color = {tid: WHITE for tid in known}
    for start in sorted(known):
        if color.get(start, WHITE) != WHITE:
            continue
        stack = [(start, iter(sorted(edges.get(start, []))))]
        color[start] = GRAY
        while stack:
            node, it = stack[-1]
            advanced = False
            for nxt in it:
                if color.get(nxt, WHITE) == WHITE:
                    color[nxt] = GRAY
                    stack.append((nxt, iter(sorted(edges.get(nxt, [])))))
                    advanced = True
                    break
                if color.get(nxt) == GRAY:
                    errors.append(f"{label}: dependency cycle involving '{nxt}'")
            if not advanced:
                color[node] = BLACK
                stack.pop()


def verify_gauntlet(data, root: Path, errors: list[str], warnings: list[str]) -> None:
    label = "richmond_gauntlet"
    if data is None:
        return
    if data.get("schema") != GAUNTLET_SCHEMA:
        errors.append(f"{label}: schema must be {GAUNTLET_SCHEMA!r}, got {data.get('schema')!r}")

    levels = data.get("levels", {})
    if not isinstance(levels, dict) or not GAUNTLET_LEVELS.issubset(set(levels)):
        errors.append(f"{label}: 'levels' must define {sorted(GAUNTLET_LEVELS)}")
    else:
        for name, level in levels.items():
            if not isinstance(level.get("reassess_after_failed_repairs"), int):
                errors.append(f"{label}: level '{name}' missing integer 'reassess_after_failed_repairs'")
            if not isinstance(level.get("verification"), list) or not level.get("verification"):
                errors.append(f"{label}: level '{name}' missing non-empty 'verification'")

    policy = data.get("policy", {})
    if not isinstance(policy.get("weekly_reserve"), (int, float)):
        errors.append(f"{label}: policy.weekly_reserve must be numeric")
    if not isinstance(policy.get("bands"), list) or not policy.get("bands"):
        errors.append(f"{label}: policy.bands must be a non-empty list")
    offline = data.get("offline", {})
    if not isinstance(offline.get("targets"), list):
        errors.append(f"{label}: offline.targets must be a list")
    if not isinstance(offline.get("limit"), int):
        errors.append(f"{label}: offline.limit must be an integer")

    active = data.get("active")
    if not isinstance(active, dict):
        errors.append(f"{label}: missing 'active' record")
        return
    for key in ("id", "level", "objective", "next"):
        if not isinstance(active.get(key), str) or not active.get(key):
            errors.append(f"{label}: active.{key} must be a non-empty string")
    if active.get("level") not in GAUNTLET_LEVELS:
        errors.append(f"{label}: active.level must be one of {sorted(GAUNTLET_LEVELS)}")
    if not isinstance(active.get("iteration"), int):
        errors.append(f"{label}: active.iteration must be an integer")
    acceptance = active.get("acceptance")
    if not isinstance(acceptance, list) or not acceptance or any(not isinstance(a, str) or not a for a in acceptance):
        errors.append(f"{label}: active.acceptance must be a non-empty list of strings")
    if not isinstance(active.get("remaining"), list):
        errors.append(f"{label}: active.remaining must be a list")
    failed = active.get("failed_approaches", [])
    if not isinstance(failed, list):
        errors.append(f"{label}: active.failed_approaches must be a list")

    evidence = active.get("evidence", {})
    if not isinstance(evidence, dict):
        errors.append(f"{label}: active.evidence must be an object")
    else:
        for key, ref in sorted(evidence.items()):
            if not _is_repo_relative_existing(root, ref):
                errors.append(f"{label}: active.evidence.{key} references missing artifact {ref!r}")

    baseline = active.get("baseline")
    if isinstance(baseline, str) and baseline and not _is_repo_relative_existing(root, baseline):
        errors.append(f"{label}: active.baseline references missing artifact {baseline!r}")

    package = active.get("best_verified_package")
    if isinstance(package, str) and package and not _is_repo_relative_existing(root, package):
        errors.append(f"{label}: active.best_verified_package references missing artifact {package!r}")

    checkpoint = active.get("best_verified_git_checkpoint")
    if not isinstance(checkpoint, str) or not GIT_SHA_RE.match(checkpoint or ""):
        errors.append(f"{label}: active.best_verified_git_checkpoint must be a 40-hex git sha")


def verify_controller_state(data, root: Path, errors: list[str], warnings: list[str]) -> None:
    label = "controller_state"
    if data is None:
        return
    tasks = data.get("tasks")
    if not isinstance(tasks, dict):
        errors.append(f"{label}: 'tasks' must be an object")
        return
    for task_id, record in sorted(tasks.items()):
        if not isinstance(record, dict):
            errors.append(f"{label}: task '{task_id}' record must be an object")
            continue
        status = record.get("status")
        if status not in CONTROLLER_STATUSES:
            errors.append(f"{label}: task '{task_id}' has unknown status {status!r}")
        checkpoint = record.get("checkpoint")
        if checkpoint is not None and (not isinstance(checkpoint, str) or not GIT_SHA_RE.match(checkpoint)):
            errors.append(f"{label}: task '{task_id}' checkpoint must be a 40-hex git sha")
        evidence = record.get("evidence")
        if evidence and not _is_repo_relative_existing(root, evidence):
            errors.append(f"{label}: task '{task_id}' evidence references missing path {evidence!r}")
        stamp = record.get("stamp")
        # controller stamps are sha256 hex digests of the task fingerprint
        if stamp is not None and not re.fullmatch(r"[0-9a-f]{64}", stamp or ""):
            errors.append(f"{label}: task '{task_id}' stamp must be a 64-hex sha256 digest")


def verify_no_divergent_gauntlet_copies(root: Path, authoritative, errors: list[str], warnings: list[str]) -> None:
    """The generated Gauntlet snapshot must not fork the authoritative shared state."""
    snapshot_path = root / "outputs" / "automation" / "gauntlet.json"
    if not snapshot_path.is_file() or not isinstance(authoritative, dict):
        return
    snapshot = _load_json(snapshot_path, warnings, "gauntlet_snapshot")
    if not isinstance(snapshot, dict):
        return
    auth_active = authoritative.get("active", {})
    snap_active = snapshot.get("active", {})
    if not isinstance(auth_active, dict) or not isinstance(snap_active, dict):
        return
    for key in ("id", "level", "iteration"):
        if snap_active.get(key) != auth_active.get(key):
            warnings.append(
                "gauntlet_snapshot: generated outputs/automation/gauntlet.json active."
                f"{key}={snap_active.get(key)!r} diverges from authoritative "
                f"data/richmond_gauntlet.json active.{key}={auth_active.get(key)!r}; "
                "re-run tools/richmond_gauntlet.py resume to regenerate the snapshot"
            )


def verify_locks(root: Path) -> list[str]:
    """Advisory lock files present on disk; presence does not imply currently held."""
    present = []
    for rel in (".task-run.lock", "outputs/automation/.lock"):
        if (root / rel).is_file():
            present.append(rel)
    return present


def run(repo_root: Path) -> dict:
    errors: list[str] = []
    warnings: list[str] = []

    for required in ("AGENTS.md",):
        if not (repo_root / required).is_file():
            warnings.append(f"expected shared instructions file {required} is missing")

    tasks = _load_json(repo_root / "data" / "development_tasks.json", errors, "development_tasks")
    verify_development_tasks(tasks, repo_root, errors, warnings)

    gauntlet = _load_json(repo_root / "data" / "richmond_gauntlet.json", errors, "richmond_gauntlet")
    verify_gauntlet(gauntlet, repo_root, errors, warnings)

    controller_path = repo_root / "outputs" / "automation" / "state.json"
    if controller_path.is_file():
        controller = _load_json(controller_path, errors, "controller_state")
        verify_controller_state(controller, repo_root, errors, warnings)

    verify_no_divergent_gauntlet_copies(repo_root, gauntlet, errors, warnings)

    locks_present = verify_locks(repo_root)

    return {
        "ok": not errors,
        "repo_root": str(repo_root),
        "errors": sorted(errors),
        "warnings": sorted(warnings),
        "locks_present": locks_present,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--json", action="store_true", help="emit machine-readable JSON only")
    args = parser.parse_args(argv)

    report = run(args.repo_root.resolve())
    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True))
    else:
        print(f"coordination-state check: {'OK' if report['ok'] else 'FAILED'} (root={report['repo_root']})")
        for message in report["errors"]:
            print(f"ERROR   {message}")
        for message in report["warnings"]:
            print(f"WARNING {message}")
        for lock in report["locks_present"]:
            print(f"NOTE    advisory lock file present: {lock}")
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
