"""Regression tests for tools/richmond_gauntlet.py shared-state writing."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import richmond_gauntlet  # noqa: E402

POLICY = {"weekly_reserve": 10, "observation_max_age_seconds": 900, "bands": [[0, "offline"]]}
ACTIVE = {"id": "m", "level": "standard", "iteration": 1}


def _setup(tmp_path, monkeypatch, previous):
    state = tmp_path / "data" / "richmond_gauntlet.json"
    state.parent.mkdir(parents=True, exist_ok=True)
    state.write_text(json.dumps({
        "schema": "rva-gauntlet/1", "policy": POLICY, "active": ACTIVE,
        "offline": {"targets": [], "limit": 8},
    }), encoding="utf-8")
    out = tmp_path / "outputs" / "automation" / "gauntlet.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(previous), encoding="utf-8")
    monkeypatch.setattr(richmond_gauntlet, "STATE", state)
    monkeypatch.setattr(richmond_gauntlet, "OUT", out)
    return out


def test_status_preserves_unknown_keys(tmp_path, monkeypatch):
    out = _setup(tmp_path, monkeypatch, {
        "offline_verification": {"status": "passed"},
        "provider_note": "added by another agent",
        "offline_exit": 0,
        "sampled_at": 123,
        "source": "X",
        "windows": [],
    })
    monkeypatch.setattr(sys, "argv", ["richmond_gauntlet.py", "status"])
    assert richmond_gauntlet.main() == 0
    record = json.loads(out.read_text(encoding="utf-8"))
    # unknown keys not dropped
    assert record["offline_verification"] == {"status": "passed"}
    assert record["provider_note"] == "added by another agent"
    # carried-forward keys
    assert record["offline_exit"] == 0
    # managed keys refreshed
    assert record["active"] == ACTIVE
    assert record["policy"]["mode"] == "offline"
    assert "windows" in record and "sampled_at" in record and "source" in record


def test_status_without_existing_snapshot(tmp_path, monkeypatch):
    state = tmp_path / "data" / "richmond_gauntlet.json"
    state.parent.mkdir(parents=True, exist_ok=True)
    state.write_text(json.dumps({
        "schema": "rva-gauntlet/1", "policy": POLICY, "active": ACTIVE,
        "offline": {"targets": [], "limit": 8},
    }), encoding="utf-8")
    out = tmp_path / "outputs" / "automation" / "gauntlet.json"
    monkeypatch.setattr(richmond_gauntlet, "STATE", state)
    monkeypatch.setattr(richmond_gauntlet, "OUT", out)
    monkeypatch.setattr(sys, "argv", ["richmond_gauntlet.py", "status"])
    assert richmond_gauntlet.main() == 0
    record = json.loads(out.read_text(encoding="utf-8"))
    assert record["active"] == ACTIVE
    assert "offline_exit" not in record  # nothing to carry forward


def test_manual_windows_refresh_sample(tmp_path, monkeypatch):
    out = _setup(tmp_path, monkeypatch, {"custom": "keep"})
    monkeypatch.setattr(sys, "argv", ["richmond_gauntlet.py", "status", "--weekly", "12", "--short-term", "85"])
    assert richmond_gauntlet.main() == 0
    record = json.loads(out.read_text(encoding="utf-8"))
    assert record["custom"] == "keep"
    assert record["source"] == "Manual observation"
    assert len(record["windows"]) == 2
