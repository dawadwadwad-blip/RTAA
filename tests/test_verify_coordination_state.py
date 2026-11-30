"""Tests for tools/verify_coordination_state.py (read-only shared-state checks)."""
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import verify_coordination_state as vcs  # noqa: E402


def _write(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data), encoding="utf-8")


def _minimal_tasks(**overrides):
    task = {
        "id": "a",
        "title": "Task A",
        "kind": "local",
        "priority": 1,
        "after": [],
        "command": "check",
        "timeout": 30,
    }
    task.update(overrides)
    return {"schema": "rva-development-tasks/1", "tasks": [task]}


def _minimal_gauntlet(root: Path, **overrides):
    active = {
        "id": "m",
        "level": "standard",
        "iteration": 1,
        "objective": "obj",
        "next": "next action",
        "acceptance": ["criterion"],
        "remaining": [],
        "evidence": {},
        "best_verified_package": "",
        "best_verified_git_checkpoint": "0" * 40,
    }
    active.update(overrides)
    data = {
        "schema": "rva-gauntlet/1",
        "levels": {
            "micro": {"reassess_after_failed_repairs": 2, "verification": ["deterministic"]},
            "standard": {"reassess_after_failed_repairs": 3, "verification": ["functional"]},
            "deep": {"reassess_after_failed_repairs": 5, "verification": ["functional"]},
        },
        "policy": {"weekly_reserve": 10, "bands": [[0, "offline"]]},
        "offline": {"targets": [], "limit": 8},
        "active": active,
    }
    return data


def _make_repo(tmp_path: Path, tasks=None, gauntlet=None) -> Path:
    (tmp_path / "AGENTS.md").write_text("# rules", encoding="utf-8")
    _write(tmp_path / "data" / "development_tasks.json", tasks if tasks is not None else _minimal_tasks())
    _write(tmp_path / "data" / "richmond_gauntlet.json",
           gauntlet if gauntlet is not None else _minimal_gauntlet(tmp_path))
    return tmp_path


def test_minimal_valid_repo_passes(tmp_path):
    root = _make_repo(tmp_path)
    report = vcs.run(root)
    assert report["ok"], report["errors"]
    assert report["errors"] == []


def test_real_repository_passes():
    report = vcs.run(ROOT)
    assert report["ok"], report["errors"]


def test_duplicate_task_ids_flagged(tmp_path):
    tasks = _minimal_tasks()
    tasks["tasks"].append(dict(tasks["tasks"][0]))
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert not report["ok"]
    assert any("duplicate task ids" in e for e in report["errors"])


def test_unknown_dependency_flagged(tmp_path):
    tasks = _minimal_tasks(after=["missing"])
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("unknown task 'missing'" in e for e in report["errors"])


def test_dependency_cycle_flagged(tmp_path):
    tasks = {
        "schema": "rva-development-tasks/1",
        "tasks": [
            {"id": "a", "title": "A", "kind": "local", "priority": 1, "after": ["b"], "command": "x", "timeout": 1},
            {"id": "b", "title": "B", "kind": "local", "priority": 1, "after": ["a"], "command": "x", "timeout": 1},
        ],
    }
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("cycle" in e for e in report["errors"])


def test_self_dependency_flagged(tmp_path):
    tasks = _minimal_tasks(after=["a"])
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("depends on itself" in e for e in report["errors"])


def test_bad_schema_flagged(tmp_path):
    tasks = _minimal_tasks()
    tasks["schema"] = "wrong/9"
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("schema" in e for e in report["errors"])


def test_local_task_requires_command_and_timeout(tmp_path):
    tasks = _minimal_tasks(command="", timeout=None)
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("missing 'command'" in e for e in report["errors"])
    assert any("timeout" in e for e in report["errors"])


def test_nonpositive_timeout_flagged(tmp_path):
    tasks = _minimal_tasks(timeout=0)
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("timeout" in e for e in report["errors"])


def test_decision_task_without_timeout_ok(tmp_path):
    tasks = _minimal_tasks(kind="decision", command=None, timeout=None)
    tasks["tasks"][0].pop("command", None)
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert report["ok"], report["errors"]


def test_unknown_kind_flagged(tmp_path):
    tasks = _minimal_tasks(kind="weird")
    root = _make_repo(tmp_path, tasks=tasks)
    report = vcs.run(root)
    assert any("kind" in e for e in report["errors"])


def test_missing_evidence_artifact_flagged(tmp_path):
    gauntlet = _minimal_gauntlet(tmp_path, evidence={"release": "outputs/nope.json"})
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert any("active.evidence.release" in e for e in report["errors"])


def test_existing_evidence_artifact_ok(tmp_path):
    artifact = tmp_path / "outputs" / "evidence.json"
    artifact.parent.mkdir(parents=True, exist_ok=True)
    artifact.write_text("{}", encoding="utf-8")
    gauntlet = _minimal_gauntlet(tmp_path, evidence={"release": "outputs/evidence.json"})
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert report["ok"], report["errors"]


def test_missing_best_verified_package_flagged(tmp_path):
    gauntlet = _minimal_gauntlet(tmp_path, best_verified_package="outputs/nope.zip")
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert any("best_verified_package" in e for e in report["errors"])


def test_bad_checkpoint_sha_flagged(tmp_path):
    gauntlet = _minimal_gauntlet(tmp_path, best_verified_git_checkpoint="xyz")
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert any("best_verified_git_checkpoint" in e for e in report["errors"])


def test_empty_acceptance_flagged(tmp_path):
    gauntlet = _minimal_gauntlet(tmp_path, acceptance=[])
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert any("acceptance" in e for e in report["errors"])


def test_bad_gauntlet_level_flagged(tmp_path):
    gauntlet = _minimal_gauntlet(tmp_path, level="turbo")
    root = _make_repo(tmp_path, gauntlet=gauntlet)
    report = vcs.run(root)
    assert any("active.level" in e for e in report["errors"])


def test_controller_state_checks(tmp_path):
    root = _make_repo(tmp_path)
    _write(root / "outputs" / "automation" / "state.json", {
        "tasks": {
            "a": {"status": "passed", "checkpoint": "f" * 40, "evidence": "", "stamp": "a" * 64},
            "b": {"status": "weird"},
            "c": {"status": "waiting", "checkpoint": "not-a-sha"},
        }
    })
    report = vcs.run(root)
    assert any("task 'b' has unknown status" in e for e in report["errors"])
    assert any("task 'c' checkpoint" in e for e in report["errors"])


def test_divergent_gauntlet_snapshot_warns_not_errors(tmp_path):
    root = _make_repo(tmp_path)
    snapshot = {
        "active": {"id": "other-id", "level": "deep", "iteration": 99},
    }
    _write(root / "outputs" / "automation" / "gauntlet.json", snapshot)
    report = vcs.run(root)
    assert report["ok"], report["errors"]
    assert any("diverges from authoritative" in w for w in report["warnings"])


def test_matching_gauntlet_snapshot_no_warning(tmp_path):
    root = _make_repo(tmp_path)
    _write(root / "outputs" / "automation" / "gauntlet.json",
           {"active": {"id": "m", "level": "standard", "iteration": 1}})
    report = vcs.run(root)
    assert not any("diverges" in w for w in report["warnings"])


def test_cli_json_and_exit_code(tmp_path, capsys):
    root = _make_repo(tmp_path)
    assert vcs.main(["--repo-root", str(root), "--json"]) == 0
    out = capsys.readouterr().out
    report = json.loads(out)
    assert report["ok"] is True
    # break it
    tasks = _minimal_tasks(after=["ghost"])
    _write(root / "data" / "development_tasks.json", tasks)
    assert vcs.main(["--repo-root", str(root), "--json"]) == 1


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))
