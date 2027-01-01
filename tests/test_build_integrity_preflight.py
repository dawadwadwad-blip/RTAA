"""Automated preflight fixtures for The Pilot build-integrity tool.

Scenarios covered:
- clean build
- stale GPS graph
- mixed-generation chunks
- missing committed assets
- mismatched quality-gate report hashes
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import uuid
import unittest
from pathlib import Path
from typing import Any, Dict, List, Optional

_PREF_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(_PREF_ROOT / "tools"))
import run_preflight as preflight  # noqa: E402

_WORKSPACE_TEMP = Path(tempfile.mkdtemp(prefix="preflight-workspace-"))
assert _WORKSPACE_TEMP.is_dir(), f"temp root missing: {_WORKSPACE_TEMP}"


class ExpandedCookTest(unittest.TestCase):
    def test_scene_selects_binary_generation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            scene = root / preflight.SCENE_REL
            generation = "free_drive_f79f3ddfd1a21456"
            folder = scene.parent / generation
            folder.mkdir(parents=True)
            scene.write_text(f'metadata/free_drive_generation = "{generation}"\n')
            chunk = folder / "road.scn"
            chunk.write_bytes(b"road")
            self.assertEqual(preflight.cooked_directory(root), folder)
            self.assertEqual(preflight.cook_chunk_hashes(folder),
                             {"road.scn": preflight.sha256_file(chunk)})


class _TempGitTree:
    def __init__(self, root: Path, *, clone_from: Optional[Path] = None):
        self.root = Path(root)
        if clone_from is not None:
            shutil.copytree(clone_from, self.root, dirs_exist_ok=True)

    def __enter__(self) -> Path:
        root = self.root
        if not (root / ".git").is_dir():
            init = subprocess.run(["git", "init", "-q", "-b", "main"], cwd=root, capture_output=True, text=True)
            if init.returncode != 0:
                raise RuntimeError("git init failed:\n" + init.stderr)
        for k, v in (("user.email", "preflight-fixtures@example.invalid"), ("user.name", "Preflight Fixture")):
            subprocess.run(["git", "config", k, v], cwd=root, check=True, timeout=120)
        env = os.environ.copy()
        env["GIT_AUTHOR_NAME"] = "Preflight Fixture"
        env["GIT_AUTHOR_EMAIL"] = "preflight-fixtures@example.invalid"
        env["GIT_COMMITTER_NAME"] = "Preflight Fixture"
        env["GIT_COMMITTER_EMAIL"] = "preflight-fixtures@example.invalid"
        env["GIT_AUTHOR_DATE"] = "2026-12-31T12:00:00Z"
        env["GIT_COMMITTER_DATE"] = "2026-12-31T12:00:00Z"
        add = subprocess.run(["git", "add", "."], cwd=root, capture_output=True, text=True, timeout=120, env=env)
        if add.returncode != 0:
            raise RuntimeError("git add failed:\n" + repr(add.stderr))
        # An empty tree is allowed: tests create files and commit afterwards
        # via checkpoint()/seed_commit().
        staged = subprocess.run(["git", "diff", "--cached", "--name-only"], cwd=root, capture_output=True, text=True, timeout=120)
        if staged.returncode != 0 or not staged.stdout.strip():
            return root
        proc = subprocess.run(["git", "commit", "-q", "-m", "seed", "--no-gpg-sign"], cwd=root, capture_output=True, text=True, timeout=300, env=env)
        if proc.returncode != 0:
            raise RuntimeError("git commit failed:\n" + repr(proc.stderr) + "\nstdout:" + repr(proc.stdout))
        return root

    def __exit__(self, exc_type, exc_val, exc_tb):
        if self.root.exists():
            shutil.rmtree(self.root, ignore_errors=True)
            return True


def write(root: Path, rel: str, payload: Any) -> Path:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(payload, bytes):
        path.write_bytes(payload)
    elif isinstance(payload, str):
        path.write_text(payload, encoding="utf-8")
    else:
        tmp = path.parent / f".tmp-{path.name}.json"
        with tmp.open("w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(str(tmp), str(path))
    return path


def git(*args: str, cwd: Path) -> str:
    return subprocess.check_output(
        ["git", *args], cwd=cwd, text=True, stderr=subprocess.DEVNULL, timeout=120
    ).strip()


def run_preflight(root: Path, out: Path) -> Dict[str, Any]:
    env = os.environ.copy()
    env.update({
        "GIT_AUTHOR_NAME": "Preflight Fixture",
        "GIT_AUTHOR_EMAIL": "preflight-fixtures@example.invalid",
        "GIT_COMMITTER_NAME": "Preflight Fixture",
        "GIT_COMMITTER_EMAIL": "preflight-fixtures@example.invalid",
        "GIT_AUTHOR_DATE": "2026-12-31T12:00:00Z",
        "GIT_COMMITTER_DATE": "2026-12-31T12:00:00Z",
    })
    proc = subprocess.run(
        [sys.executable, str(_PREF_ROOT / "tools" / "run_preflight.py"),
         "--root", str(root), "--out", str(out)],
        cwd=str(_PREF_ROOT), env=env,
        text=True, capture_output=True, timeout=300,
    )
    out_file = out / "preflight-validate.json"
    if out_file.is_file():
        return json.loads(out_file.read_text(encoding="utf-8"))
    return {"stdout": proc.stdout, "stderr": proc.stderr, "exit": proc.returncode}


def seed_commit(root: Path) -> None:
    env = os.environ.copy()
    env["GIT_AUTHOR_NAME"] = "Preflight Fixture"
    env["GIT_AUTHOR_EMAIL"] = "preflight-fixtures@example.invalid"
    env["GIT_COMMITTER_NAME"] = "Preflight Fixture"
    env["GIT_COMMITTER_EMAIL"] = "preflight-fixtures@example.invalid"
    env["GIT_AUTHOR_DATE"] = "2026-12-31T12:00:00Z"
    env["GIT_COMMITTER_DATE"] = "2026-12-31T12:00:00Z"
    add = subprocess.run(["git", "add", "."], cwd=root, capture_output=True, text=True, timeout=120, env=env)
    if add.returncode != 0:
        raise RuntimeError("git add failed:\n" + repr(add.stderr))
    proc = subprocess.run(["git", "commit", "-m", "seed", "--no-gpg-sign"], cwd=root,
                          capture_output=True, text=True, timeout=300, env=env)
    if proc.returncode != 0:
        raise RuntimeError("git commit failed:\n" + repr(proc.stderr) + "\nstdout:" + repr(proc.stdout))


def gps_fixture(source_mode="committed_scene", scene_generation="clean_1",
                scene_manifest_sha256="0"*64, generation_hash="1"*64,
                nodes=[["0","0"]], edges=[["0","1"]], destinations=[], streets=[]):
    return {
        "schema": "rva-gps-graph/1",
        "source_mode": source_mode,
        "scene_generation": scene_generation,
        "scene_manifest_sha256": scene_manifest_sha256,
        "generation_hash": generation_hash,
        "nodes": nodes,
        "edges": edges,
        "destinations": destinations,
        "streets": streets,
    }


def integration_fixture(scene_sha="0" * 64, gps_sha="0" * 64,
                        generation="clean_1", gps_generation_hash="1" * 64,
                        source_manifest_sha256="0" * 64):
    pins = {key: "0" * 64 for key in preflight.PINNED_ASSET_KEYS}
    pins["assets/rva_gis/pilot/richmond_free_drive.tscn"] = scene_sha
    pins["assets/rva_gis/pilot/rva_gps_graph.json"] = gps_sha
    return {
        "generation": generation,
        "gps_generation_hash": gps_generation_hash,
        "source_manifest_sha256": source_manifest_sha256,
        "sha256": pins,
    }


def base_files(root: Path):
    write(root, "tools/build_gps_graph.py", "# builder stub\n")
    write(root, "data/richmond_free_drive.json", {"schema": "rva-free-drive-area/1"})
    write(root, "tools/quality_gate.py", "# gate stub\n")
    write(root, "tools/run_task.py", "# runner stub\n")
    write(root, "tools/godot_project_check.py", "# check stub\n")
    write(root, "tools/road_network_validate.py", "# road stub\n")
    write(root, "godot/station_trial/tools/export_road_chunk_collisions.gd", "# collision stub\n")
    write(root, "tests/test_quality_gate.py", "# test stub\n")
    write(root, "Play-The-Pilot-Alpha.cmd", "@echo alpha\n")
    write(root, "Play-The-Pilot-RC.cmd", "@echo rc\n")
    write(root, "Run Richmond Development.cmd", "@echo dev\n")
    write(root, "Run RVA Codex.cmd", "@echo codex\n")
    write(root, preflight.INTEGRATION_REL, integration_fixture())


def checkpoint(root: Path, *, chunk_names=("block_a.tscn", "block_b.tscn")):
    base_files(root)
    graph = gps_fixture()
    write(root, "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json", graph)
    write(root, "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn", "# scene\n")
    load_pins = integration_fixture(
        scene_sha=preflight.sha256_file(root / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"),
        gps_sha=preflight.sha256_file(root / "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"),
        generation=graph["scene_generation"],
        gps_generation_hash=graph["generation_hash"],
        source_manifest_sha256=graph["scene_manifest_sha256"],
    )
    write(root, preflight.INTEGRATION_REL, load_pins)
    chunk_dir = root / "godot/station_trial/assets/rva_gis/pilot/cooked_chunks"
    chunk_dir.mkdir(parents=True, exist_ok=True)
    for name in chunk_names:
        write(chunk_dir, name, f"# {name}\n")
    seed_commit(root)


def child_root() -> Path:
    child = _WORKSPACE_TEMP / uuid.uuid4().hex
    child.mkdir(parents=True, exist_ok=True)
    return child


class CleanBuildFixture(unittest.TestCase):
    def test_validates_clean_committed_build(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path)
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertTrue(result.get("valid"), result.get("issues"))
            head = git("rev-parse", "HEAD", cwd=root_path)
            self.assertEqual(result.get("source_commit"), head)
            manifest = json.loads((out_dir / "release-manifest.json").read_text(encoding="utf-8"))
            self.assertIn("gps_graph", manifest.get("gps_graph") or {})


class StaleGraphFixture(unittest.TestCase):
    def test_flags_disk_only_generated_gps_graph(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            base_files(root_path)
            write(root_path, "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json",
                  gps_fixture(source_mode="expanded_scene", scene_generation="free_drive_stale",
                              scene_manifest_sha256="f"*64, generation_hash="a"*64,
                              destinations=[{"id":"d1"}], streets=["Main"]))
            write(root_path, "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn", "# scene\n")
            write(root_path, "Play-Richmond-Free-Drive.cmd", "@echo free\n")
            seed_commit(root_path)
            self.assertEqual(git("rev-list", "--count", "HEAD", cwd=root_path), "1")
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertFalse(result.get("valid"))
            issues = result.get("issues", [])
            self.assertTrue(any("does not match integration.json" in i for i in issues), issues)
            self.assertFalse(any("not in HEAD tree" in i for i in issues), issues)


class MixedChunksFixture(unittest.TestCase):
    def test_records_cooked_chunk_hashes(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path, chunk_names=("block_a.tscn", "block_b.tscn"))
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
                if not (out_dir / "release-manifest.json").is_file():
                    self.fail("preflight did not write release-manifest.json: " + str(result.get("issues")))
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            manifest = json.loads((out_dir / "release-manifest.json").read_text(encoding="utf-8"))
            self.assertIn("cooked_chunks", manifest)
            self.assertIn("block_a.tscn", manifest["cooked_chunks"] or {})
            self.assertIn("block_b.tscn", manifest["cooked_chunks"] or {})


class MissingAssetsFixture(unittest.TestCase):
    def test_fails_when_required_committed_reference_is_missing(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            base_files(root_path)
            write(root_path, "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn", "# scene\n")
            (root_path / "godot/station_trial/tools/export_road_chunk_collisions.gd").unlink()
            seed_commit(root_path)
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertFalse(result.get("valid"))
            issues = result.get("issues", [])
            self.assertTrue(any("committed" in i.lower() or "required" in i.lower() for i in issues))


class MismatchedReportHashesFixture(unittest.TestCase):
    def test_flags_mismatched_gate_report_commit(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path, chunk_names=())
            gate_dir = root_path / "outputs/quality-gates/run-stale"
            gate_dir.mkdir(parents=True, exist_ok=True)
            stale_commit = "0" * 40
            summary = {
                "schema": "rva-quality-gate/1",
                "commit": stale_commit,
                "exit": 0,
                "gates": [
                    {"gate": "assets", "status": "passed", "reason": "ok"},
                    {"gate": "road-network", "status": "passed", "reason": "ok"},
                ],
                "not_run": [],
            }
            write(gate_dir, "summary.json", summary)
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertFalse(result.get("valid"))
            self.assertTrue(any("different commit" in i for i in result.get("issues", [])))


class CorruptGpsGraphFixture(unittest.TestCase):
    def test_manifest_and_fingerprint_survive_unparseable_gps_graph(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path)
            gps_path = root_path / "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"
            gps_path.write_text("{ not valid json", encoding="utf-8")
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
                self.assertTrue((out_dir / "release-manifest.json").is_file())
                self.assertTrue((out_dir / "fingerprint.json").is_file())
                self.assertFalse(result.get("valid"))
                manifest = json.loads((out_dir / "release-manifest.json").read_text(encoding="utf-8"))
                self.assertTrue(manifest.get("gps_parse_error"))
                self.assertIn("parse_error", manifest.get("gps_graph") or {})
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)


class PinnedFingerprintFixture(unittest.TestCase):
    def test_clean_build_keeps_six_pins_and_binary_scn_hashes(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path, chunk_names=("block_a.scn", "block_b.tscn"))
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
                self.assertTrue(result.get("valid"), result.get("issues"))
                manifest = json.loads((out_dir / "release-manifest.json").read_text(encoding="utf-8"))
                fingerprint = json.loads((out_dir / "fingerprint.json").read_text(encoding="utf-8"))
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            pins = fingerprint["integration_pins"]["sha256"]
            self.assertEqual(set(preflight.PINNED_ASSET_KEYS), set(pins))
            self.assertEqual(6, len(preflight.PINNED_ASSET_KEYS))
            self.assertEqual(pins, manifest["integration_pins"]["sha256"])
            chunk = root_path / "godot/station_trial/assets/rva_gis/pilot/cooked_chunks/block_a.scn"
            self.assertEqual(manifest["cooked_chunks"]["block_a.scn"], preflight.sha256_file(chunk))
            self.assertEqual(fingerprint["scene_sha256"],
                             preflight.sha256_file(root_path / preflight.SCENE_REL))

    def test_wrong_scene_sha_pin_fails(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path)
            pins = integration_fixture(
                scene_sha="b" * 64,
                gps_sha=preflight.sha256_file(root_path / preflight.MANIFEST_REL),
                generation="clean_1",
            )
            write(root_path, preflight.INTEGRATION_REL, pins)
            seed_commit(root_path)
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertFalse(result.get("valid"))
            self.assertTrue(any("Pinned asset SHA-256 mismatch" in i for i in result.get("issues", [])))

    def test_wrong_gps_generation_or_hash_fails(self):
        with _TempGitTree(child_root()) as root:
            root_path = Path(root)
            checkpoint(root_path)
            pins = integration_fixture(
                scene_sha=preflight.sha256_file(root_path / preflight.SCENE_REL),
                gps_sha=preflight.sha256_file(root_path / preflight.MANIFEST_REL),
                generation="free_drive_f79f3ddfd1a21456",
                gps_generation_hash="c" * 64,
                source_manifest_sha256="d" * 64,
            )
            write(root_path, preflight.INTEGRATION_REL, pins)
            seed_commit(root_path)
            out_dir = Path(tempfile.mkdtemp(prefix="preflight-out-"))
            try:
                result = run_preflight(root_path, out_dir)
            finally:
                shutil.rmtree(out_dir, ignore_errors=True)
            self.assertFalse(result.get("valid"))
            issues = result.get("issues", [])
            self.assertTrue(any("does not match integration.json generation" in i for i in issues), issues)
            self.assertTrue(any("does not match integration.json gps_generation_hash" in i for i in issues), issues)
            self.assertTrue(any("source_manifest_sha256" in i for i in issues), issues)


if __name__ == "__main__":
    unittest.main()
