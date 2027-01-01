#!/usr/bin/env python3
"""Synthetic regression tests for tools/build_storage_audit.py.

The fixture creates a real Git repository with worktrees plus synthetic
cooked GIS generations, Godot import caches, old exports, hardlinks
(including one link held outside the workspace) and a Windows directory
junction pointing at an external directory.  The audit must stay read-only,
deduplicate hardlinks, never traverse the junction, and classify active,
dirty and inactive assets with explicit reasons.
"""
from __future__ import annotations

import ctypes
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Dict, List, Tuple

if os.name == "nt":
    from ctypes import wintypes
    _kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _GetCompressedFileSizeW = _kernel32.GetCompressedFileSizeW
    _GetCompressedFileSizeW.argtypes = [wintypes.LPCWSTR, ctypes.POINTER(wintypes.DWORD)]
    _GetCompressedFileSizeW.restype = wintypes.DWORD

TOOL_PATH = Path(__file__).resolve().parents[1] / "tools" / "build_storage_audit.py"
SPEC = importlib.util.spec_from_file_location("build_storage_audit", TOOL_PATH)
assert SPEC and SPEC.loader
audit_mod = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = audit_mod
SPEC.loader.exec_module(audit_mod)

GEN_ACTIVE = "free_drive_aaaaaaaaaaaaaaaa"
GEN_OLD = "free_drive_bbbbbbbbbbbbbbbb"
GEN_DIRTY = "free_drive_cccccccccccccccc"
GEN_CLEAN = "free_drive_dddddddddddddddd"
CELLS_ACTIVE = "cells_100_200"

GIT_ENV = {
    **os.environ,
    "GIT_AUTHOR_NAME": "Storage Audit Test",
    "GIT_AUTHOR_EMAIL": "storage-audit@example.invalid",
    "GIT_COMMITTER_NAME": "Storage Audit Test",
    "GIT_COMMITTER_EMAIL": "storage-audit@example.invalid",
    "GIT_AUTHOR_DATE": "2025-01-01T00:00:00Z",
    "GIT_COMMITTER_DATE": "2025-01-01T00:00:00Z",
}
OLD_MTIME = 1577836800  # 2020-01-01T00:00:00Z, well before the fixture commits


def _actual_bytes(path: str) -> int:
    if os.name == "nt":
        high = wintypes.DWORD(0)
        low = _GetCompressedFileSizeW(path, ctypes.byref(high))
        if low == 0xFFFFFFFF:
            err = ctypes.get_last_error()
            if err:
                raise OSError(err, f"GetCompressedFileSizeW failed: {path}")
        return (high.value << 32) | low
    st = os.stat(path)
    return int(getattr(st, "st_blocks", 0)) * 512 or st.st_size


def _git(*args: str, cwd: str) -> str:
    proc = subprocess.run(
        ["git", *args], cwd=cwd, env=GIT_ENV, capture_output=True, text=True, encoding="utf-8"
    )
    if proc.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {proc.stderr}")
    return proc.stdout


def _write(path: str, data: bytes | str, mtime: float | None = None) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if isinstance(data, str):
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(data)
    else:
        with open(path, "wb") as fh:
            fh.write(data)
    if mtime is not None:
        os.utime(path, (mtime, mtime))


def _make_project(root: str, generation: str, launcher_name: str, launcher_body: str,
                  integration: Dict | None, extra_untracked: bool = False) -> Dict[str, str]:
    project = os.path.join(root, "godot", "station_trial")
    pilot = os.path.join(project, "assets", "rva_gis", "pilot")
    paths = {
        "project": os.path.join(project, "project.godot"),
        "scene": os.path.join(pilot, "richmond_free_drive.tscn"),
        "pilot": pilot,
        "launcher": os.path.join(root, launcher_name),
        "integration": os.path.join(root, "integration.json"),
        "cache": os.path.join(project, ".godot", "imported", "cache.bin"),
    }
    _write(paths["project"], 'config_version=5\n[application]\nrun/main_scene="res://pilot_start.tscn"\n')
    _write(os.path.join(project, "pilot_start.tscn"), '[gd_scene format=3]\n[node name="Pilot" type="Node"]\n')
    _write(
        paths["scene"],
        '; synthetic scene\n'
        f'metadata/free_drive_generation = "{generation}"\n'
        'metadata/source_manifest_sha256 = "' + "1" * 64 + '"\n'
        f'"cell": "res://assets/rva_gis/pilot/{generation}/cell.scn"\n'
        f'"shells": PackedStringArray("res://assets/rva_gis/pilot/{CELLS_ACTIVE}/shell.scn")\n',
    )
    _write(paths["launcher"], launcher_body)
    if integration is not None:
        _write(paths["integration"], json.dumps(integration, indent=2) + "\n")
    _write(paths["cache"], b"cache" * 6000)
    for gen in (GEN_ACTIVE, GEN_OLD, GEN_DIRTY, GEN_CLEAN):
        _write(os.path.join(pilot, gen, "marker.txt"), f"generation {gen}\n")
    _write(os.path.join(pilot, "rva_gps_graph.json"), "{\"nodes\": [], \"edges\": []}\n")
    _write(os.path.join(pilot, CELLS_ACTIVE, "shell.scn"), b"cells" * 1000)
    _write(os.path.join(root, "README.md"), "synthetic repository\n")
    _write(os.path.join(root, ".gitignore"), "*.tmp\n")
    if extra_untracked:
        _write(os.path.join(root, "local_notes.txt"), "uncommitted work\n")
    return paths


def _snapshot_tree(root: str) -> List[Tuple[str, int, int, int]]:
    """Snapshot files without following junctions/symlinks."""
    out: List[Tuple[str, int, int, int]] = []
    stack = [root]
    while stack:
        cur = stack.pop()
        try:
            entries = list(os.scandir(cur))
        except OSError:
            continue
        for entry in entries:
            if audit_mod._reparse_kind(entry.path, entry):
                out.append((audit_mod._norm(entry.path), -1, 0, 0))
                continue
            try:
                if entry.is_dir(follow_symlinks=False):
                    stack.append(entry.path)
                    continue
                st = os.stat(entry.path, follow_symlinks=False)
            except OSError:
                continue
            out.append((audit_mod._norm(entry.path), st.st_size, st.st_mtime_ns, st.st_nlink))
    out.sort()
    return out


class BuildStorageAuditFixture(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory(prefix="pilot-storage-audit-")
        base = cls.tmp.name
        cls.ws = os.path.join(base, "workspace")
        cls.main = os.path.join(cls.ws, "mainrepo")
        cls.dirty = os.path.join(cls.ws, "dirty-wt")
        cls.clean = os.path.join(cls.ws, "clean-wt")
        cls.reports = os.path.join(base, "reports")
        os.makedirs(cls.ws)
        os.makedirs(cls.main)

        # Tools/engine outside the worktrees.
        cls.engine = os.path.join(cls.ws, ".tools", "godot-4.7.2", "godot.exe")
        _write(cls.engine, b"MZ" + b"\0" * 1024)

        alpha_launcher = (
            "@echo off\n"
            "setlocal\n"
            'set "BIN=%~dp0..\\.tools\\godot-4.7.2\\godot.exe"\n'
            'set "EXTRA=%~dp0..\\ReferencedExport\\The-Pilot.pck"\n'
            'if not exist "%BIN%" goto missing\n'
            'if not exist "%~dp0godot\\station_trial\\assets\\rva_gis\\pilot\\richmond_free_drive.tscn" goto missing\n'
            'if not exist "%EXTRA%" goto missing\n'
            'start "" "%BIN%" --path "%~dp0godot\\station_trial" --rendering-method gl_compatibility\n'
            "exit /b 0\n"
            ":missing\n"
            "exit /b 1\n"
        )
        rc_launcher = (
            "@echo off\n"
            "setlocal\n"
            f'set "EXPECTED_GEN={GEN_CLEAN}"\n'
            'set "EXPECTED_SCENE_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"\n'
            'set "BIN=%~dp0..\\.tools\\godot-4.7.2\\godot.exe"\n'
            'set "EXTRA=%~dp0..\\ReferencedExport\\The-Pilot.pck"\n'
            'if not exist "%BIN%" goto missing\n'
            'if not exist "%~dp0godot\\station_trial\\assets\\rva_gis\\pilot\\richmond_free_drive.tscn" goto missing\n'
            'if not exist "%EXTRA%" goto missing\n'
            'findstr /R /C:"^metadata/free_drive_generation = .%EXPECTED_GEN%." "%~dp0godot\\station_trial\\assets\\rva_gis\\pilot\\richmond_free_drive.tscn" >nul\n'
            'start "" "%BIN%" --path "%~dp0godot\\station_trial"\n'
            "exit /b 0\n"
            ":missing\n"
            "exit /b 1\n"
        )
        cls.main_paths = _make_project(
            cls.main,
            GEN_ACTIVE,
            "Play-The-Pilot-Alpha.cmd",
            alpha_launcher,
            {
                "launcher": "Play-The-Pilot-Alpha.cmd",
                "generation": GEN_ACTIVE,
                "project": "godot/station_trial",
                "entry": "res://pilot_start.tscn",
                "archived_windows_before_streaming": "../OldExport/The-Pilot.pck",
                "windows": "../.tools/godot-4.7.2/godot.exe",
                "sha256": {"assets/rva_gis/pilot/richmond_free_drive.tscn": "1" * 64},
            },
        )

        # Old export archived by integration.json; referenced export kept by active launcher.
        cls.old_export = os.path.join(cls.ws, "OldExport")
        cls.ref_export = os.path.join(cls.ws, "ReferencedExport")
        _write(os.path.join(cls.old_export, "The-Pilot.pck"), b"OLD-PCK" * 9000, mtime=OLD_MTIME)
        _write(os.path.join(cls.old_export, "The-Pilot.exe"), b"MZ" * 500, mtime=OLD_MTIME)
        _write(os.path.join(cls.ref_export, "The-Pilot.pck"), b"REF-PCK" * 9000, mtime=OLD_MTIME)

        # External directory joined into an export directory with a real junction.
        cls.outside = os.path.join(cls.ws, "outside-junction-target")
        cls.outside_file = os.path.join(cls.outside, "large_outside.bin")
        _write(cls.outside_file, b"X" * 65536, mtime=OLD_MTIME)
        cls.junction = os.path.join(cls.old_export, "junction_to_outside")
        if os.name == "nt":
            import _winapi
            _winapi.CreateJunction(cls.outside, cls.junction)
        else:
            os.symlink(cls.outside, cls.junction, target_is_directory=True)

        # Initialize main repository and commit the baseline.
        _git("init", "-b", "main", cwd=cls.main)
        _git("add", "-A", cwd=cls.main)
        _git("commit", "-m", "baseline synthetic project", cwd=cls.main)

        # Large inactive generation payloads: one exclusive, one shared with dirty worktree,
        # one linked to a file held outside the scanned workspace.
        cls.main_old_dir = os.path.join(cls.main_paths["pilot"], GEN_OLD)
        cls.main_exclusive = os.path.join(cls.main_old_dir, "exclusive_old.bin")
        cls.main_shared = os.path.join(cls.main_old_dir, "shared_old.bin")
        cls.main_external = os.path.join(cls.main_old_dir, "external_old.bin")
        _write(cls.main_exclusive, b"E" * 32768, mtime=OLD_MTIME)
        _write(cls.main_shared, b"S" * 49152, mtime=OLD_MTIME)
        cls.outside_hardlink = os.path.join(cls.ws, "outside-held-link.bin")
        _write(cls.main_external, b"L" * 28672, mtime=OLD_MTIME)
        os.link(cls.main_external, cls.outside_hardlink)
        _git("add", "-A", cwd=cls.main)
        _git("commit", "-m", "synthetic old generation payload", cwd=cls.main)

        # Clean playable worktree with a newer active generation pinned by launcher/integration.
        _git("worktree", "add", "-b", "clean-test", cls.clean, cwd=cls.main)
        clean_project = os.path.join(cls.clean, "godot", "station_trial")
        clean_pilot = os.path.join(clean_project, "assets", "rva_gis", "pilot")
        _write(
            os.path.join(clean_pilot, "richmond_free_drive.tscn"),
            f'metadata/free_drive_generation = "{GEN_CLEAN}"\n'
            f'"cell": "res://assets/rva_gis/pilot/{GEN_CLEAN}/cell.scn"\n'
            f'"shells": PackedStringArray("res://assets/rva_gis/pilot/{CELLS_ACTIVE}/shell.scn")\n',
        )
        _write(os.path.join(clean_pilot, GEN_CLEAN, "clean.bin"), b"C" * 20480)
        _write(os.path.join(cls.clean, "Play-The-Pilot-RC.cmd"), rc_launcher)
        _write(
            os.path.join(cls.clean, "integration.json"),
            json.dumps(
                {
                    "launcher": "Play-The-Pilot-RC.cmd",
                    "branch": "dirty-test",
                    "generation": GEN_CLEAN,
                    "project": "godot/station_trial",
                    "entry": "res://pilot_start.tscn",
                    "archived_windows_before_streaming": "../OldExport/The-Pilot.pck",
                    "windows": "../.tools/godot-4.7.2/godot.exe",
                    "sha256": {"assets/rva_gis/pilot/richmond_free_drive.tscn": "2" * 64},
                },
                indent=2,
            ) + "\n",
        )
        _git("add", "-A", cwd=cls.clean)
        _git("commit", "-m", "clean playable generation", cwd=cls.clean)

        # Dirty worktree with uncommitted local notes and a hardlink back to main's old payload.
        _git("worktree", "add", "-b", "dirty-test", cls.dirty, cwd=cls.main)
        os.remove(os.path.join(cls.dirty, "integration.json"))
        dirty_old = os.path.join(cls.dirty, "godot", "station_trial", "assets", "rva_gis", "pilot", GEN_OLD, "shared_old.bin")
        os.remove(dirty_old)
        os.link(cls.main_shared, dirty_old)
        _write(os.path.join(cls.dirty, "local_notes.txt"), "uncommitted local edits\n")
        _write(os.path.join(cls.dirty, "unresolved_source.gd"), "extends Node\n")
        _write(os.path.join(cls.dirty, "README.md"), "synthetic repository\nunstaged local edit\n")
        _write(os.path.join(cls.dirty, "staged_source.gd"), "extends Node\n# staged source\n")
        _git("add", "staged_source.gd", cwd=cls.dirty)
        # Untracked regenerable generated files, evidence, and unrelated source work.
        _write(
            os.path.join(
                cls.dirty, "godot", "station_trial", "assets", "rva_gis", "pilot",
                "free_drive_ffffffffffffffff", "untracked.scn",
            ),
            b"generated" * 32,
        )
        _write(os.path.join(cls.dirty, "godot", "station_trial", "local_script.gd.uid"), "uid://synthetic\n")
        _write(os.path.join(cls.dirty, "godot", "station_trial", "local_asset.import"), "[remap]\n")
        _write(os.path.join(cls.dirty, "godot", "station_trial", ".godot", "untracked_cache.bin"), b"cache")
        _write(os.path.join(cls.dirty, "reports", "review_evidence.json"), "{}\n")

        # Record file state before running the audit to prove it is read-only.
        cls.before = _snapshot_tree(cls.ws)
        cls.json_path = os.path.join(cls.reports, "storage-audit.json")
        cls.md_path = os.path.join(cls.reports, "storage-audit.md")
        proc = subprocess.run(
            [
                sys.executable, str(TOOL_PATH),
                "--workspace", cls.ws,
                "--repo", cls.main,
                "--json", cls.json_path,
                "--markdown", cls.md_path,
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
        )
        cls.proc = proc
        cls.after = _snapshot_tree(cls.ws)
        if proc.returncode != 0:
            raise AssertionError(f"audit CLI failed ({proc.returncode}): {proc.stdout}\n{proc.stderr}")
        with open(cls.json_path, "r", encoding="utf-8") as fh:
            cls.report = json.load(fh)
        cls.md = Path(cls.md_path).read_text(encoding="utf-8")

    @classmethod
    def tearDownClass(cls) -> None:
        # Remove junction first so cleanup never traverses the external target.
        if os.name == "nt" and os.path.lexists(cls.junction):
            try:
                os.rmdir(cls.junction)
            except OSError:
                pass
        cls.tmp.cleanup()

    # ------------------------------------------------------------------ helpers
    def _worktree(self, name: str) -> Dict:
        for wt in self.report["worktrees"]:
            if wt["name"] == name:
                return wt
        self.fail(f"worktree {name} not found in report")

    def _item_by_path(self, path: str) -> Dict:
        norm = os.path.normcase(os.path.abspath(path))
        for item in self.report["items"]:
            if os.path.normcase(os.path.abspath(item["path"])) == norm:
                return item
        self.fail(f"item for path {path} not found in report")

    def _items_under(self, root: str, category: str | None = None) -> List[Dict]:
        nroot = os.path.normcase(os.path.abspath(root))
        out = []
        for item in self.report["items"]:
            ip = os.path.normcase(os.path.abspath(item["path"]))
            if ip == nroot or ip.startswith(nroot + os.sep):
                if category is None or item["category"] == category:
                    out.append(item)
        return out

    # ------------------------------------------------------------------ tests
    def test_report_files_and_read_only_behavior(self) -> None:
        self.assertEqual(self.report["schema"], "pilot-build-storage-audit/1")
        self.assertTrue(self.report["read_only"])
        self.assertEqual(self.before, self.after, "audit modified, added or removed files in the workspace")
        self.assertTrue(os.path.isfile(self.json_path))
        self.assertTrue(os.path.isfile(self.md_path))
        self.assertIn("# The Pilot - Build Storage Audit", self.md)
        self.assertIn("## Active Playable Dependency Chains (protected)", self.md)
        self.assertIn("## Export Packages", self.md)
        self.assertIn("## Cleanup Candidates", self.md)
        self.assertIn("read-only audit; no assets deleted or modified", self.md)
        self.assertIn("Classifications are advisory", self.md)

    def test_worktree_detection_and_dirty_protection(self) -> None:
        main = self._worktree("mainrepo")
        clean = self._worktree("clean-wt")
        dirty = self._worktree("dirty-wt")
        self.assertFalse(main["dirty"])
        self.assertTrue(main["has_playable_scene"])
        self.assertEqual(main["classification"], "protected")
        self.assertFalse(clean["dirty"])
        self.assertTrue(clean["has_playable_scene"])
        self.assertEqual(clean["classification"], "protected")
        self.assertTrue(dirty["dirty"])
        self.assertEqual(dirty["classification"], "protected")
        self.assertTrue(any("uncommitted work" in r for r in dirty["reasons"]))
        self.assertGreaterEqual(dirty["uncommitted"]["untracked"], 1)
        self.assertEqual(self.report["summary"]["dirty_worktree_count"], 1)

    def test_active_dependency_chain_is_reported(self) -> None:
        clean = self._worktree("clean-wt")
        self.assertEqual(clean["active_launcher"], "Play-The-Pilot-RC.cmd")
        self.assertEqual(clean["scene"]["generation"], GEN_CLEAN)
        deps = clean["active_dependencies"]
        roles = {d["role"] for d in deps}
        self.assertIn("active_scene", roles)
        self.assertIn("cooked_generation_dir", roles)
        self.assertIn("gps_graph", roles)
        self.assertIn("project_dir", roles)
        self.assertIn("engine", roles)
        self.assertIn("export_pack", roles)
        self.assertIn("project_main_scene", roles)
        for dep in deps:
            self.assertTrue(dep["exists"], f"active dependency missing: {dep}")
        gen_deps = [d for d in deps if d["role"] == "cooked_generation_dir"]
        self.assertEqual(len(gen_deps), 1, f"coincidental findstr /C: token parsed as path: {gen_deps}")
        clean_pilot = os.path.join(self.clean, "godot", "station_trial", "assets", "rva_gis", "pilot")
        self.assertEqual(
            os.path.normcase(os.path.abspath(gen_deps[0]["path"])),
            os.path.normcase(os.path.abspath(os.path.join(clean_pilot, GEN_CLEAN))),
        )
        rc_launcher = next(l for l in clean["launchers"] if l["name"] == "Play-The-Pilot-RC.cmd")
        self.assertIn(GEN_CLEAN, rc_launcher["generation_pins"])
        self.assertIn("b" * 64, rc_launcher["sha256_pins"])

    def test_active_scene_launcher_and_cells_generations_are_protected(self) -> None:
        aaaa = self._item_by_path(os.path.join(self.main_paths["pilot"], GEN_ACTIVE))
        cells = self._item_by_path(os.path.join(self.main_paths["pilot"], CELLS_ACTIVE))
        dddd = self._item_by_path(
            os.path.join(self.clean, "godot", "station_trial", "assets", "rva_gis", "pilot", GEN_CLEAN)
        )
        self.assertEqual(aaaa["classification"], "protected")
        self.assertEqual(cells["classification"], "protected")
        self.assertEqual(dddd["classification"], "protected")
        self.assertTrue(any("active scene" in r for r in aaaa["reasons"]))
        self.assertTrue(any(GEN_ACTIVE in r for r in aaaa["reasons"]))
        self.assertTrue(any(GEN_CLEAN in r for r in dddd["reasons"]))
        self.assertTrue(any("launcher" in r or "integration.json" in r for r in dddd["reasons"]))
        self.assertGreater(len(dddd["reasons"]), 1)
        # Main's active import cache is regenerable, but the playable chain itself stays protected.
        main_cache = self._item_by_path(
            os.path.join(self.main, "godot", "station_trial", ".godot", "imported")
        )
        self.assertEqual(main_cache["classification"], "cleanup_candidate")
        self.assertTrue(any("regenerable" in r for r in main_cache["reasons"]))

    def test_inactive_clean_generations_are_cleanup_candidates(self) -> None:
        main_old = self._item_by_path(self.main_old_dir)
        clean_old = self._item_by_path(
            os.path.join(self.clean, "godot", "station_trial", "assets", "rva_gis", "pilot", GEN_OLD)
        )
        clean_old_active_name = self._item_by_path(
            os.path.join(self.clean, "godot", "station_trial", "assets", "rva_gis", "pilot", GEN_ACTIVE)
        )
        self.assertEqual(main_old["classification"], "cleanup_candidate")
        self.assertEqual(clean_old["classification"], "cleanup_candidate")
        self.assertEqual(clean_old_active_name["classification"], "cleanup_candidate")
        self.assertTrue(any("superseded cooked GIS generation" in r for r in main_old["reasons"]))
        self.assertTrue(any(GEN_ACTIVE in r for r in main_old["reasons"]))

    def test_dirty_worktree_generations_and_cache_are_not_cleanup_candidates(self) -> None:
        dirty_pilot = os.path.join(self.dirty, "godot", "station_trial", "assets", "rva_gis", "pilot")
        # The active generation referenced by the dirty checkout's scene stays protected.
        active = self._item_by_path(os.path.join(dirty_pilot, GEN_ACTIVE))
        self.assertEqual(active["classification"], "protected")
        # Inactive generations and the untracked local generation are review-only because of uncommitted work.
        dirty_generation = os.path.join(dirty_pilot, GEN_DIRTY)
        _write(os.path.join(dirty_generation, "local_untracked.bin"), b"U" * 8192)
        for gen in (GEN_OLD, GEN_DIRTY):
            item = self._item_by_path(os.path.join(dirty_pilot, gen))
            self.assertEqual(item["classification"], "review", gen)
            self.assertTrue(any("uncommitted work" in r for r in item["reasons"]), gen)
            self.assertEqual(item["usage"]["reclaimable_actual_bytes"], 0)
        dirty_cache = self._item_by_path(
            os.path.join(self.dirty, "godot", "station_trial", ".godot", "imported")
        )
        self.assertEqual(dirty_cache["classification"], "review")
        self.assertTrue(any("uncommitted work" in r for r in dirty_cache["reasons"]))

    def test_export_classification_by_active_reference_and_archive_pin(self) -> None:
        old = self._item_by_path(self.old_export)
        ref = self._item_by_path(self.ref_export)
        self.assertEqual(old["classification"], "cleanup_candidate")
        self.assertTrue(any("archived_windows_before_streaming" in r for r in old["reasons"]))
        self.assertIn("mainrepo/integration.json#archived_windows_before_streaming", old["extra"]["archived_integration_refs"])
        self.assertEqual(ref["classification"], "protected")
        self.assertTrue(any("active launcher dependency" in r for r in ref["reasons"]))
        # Old export's reclaimable bytes must not include its pck if that file is still linked elsewhere none here.
        self.assertGreater(old["usage"]["reclaimable_actual_bytes"], 0)

    def test_hardlinks_are_deduplicated_and_only_exclusive_bytes_are_reclaimable(self) -> None:
        main_old = self._item_by_path(self.main_old_dir)
        expected_exclusive = _actual_bytes(self.main_exclusive)
        expected_shared = _actual_bytes(self.main_shared)
        expected_external = _actual_bytes(self.main_external)
        usage = main_old["usage"]
        # Logical still sums every directory entry; actual is deduplicated by file id.
        self.assertEqual(
            usage["logical_bytes"],
            os.path.getsize(self.main_exclusive)
            + os.path.getsize(self.main_shared)
            + os.path.getsize(self.main_external)
            + os.path.getsize(os.path.join(self.main_old_dir, "marker.txt")),
        )
        # shared_old.bin is also inside dirty worktree (review), so its block is not reclaimable.
        # external_old.bin has nlink=2 but only one observed link, so it is not reclaimable either.
        exclusive_marker = _actual_bytes(os.path.join(self.main_old_dir, "marker.txt"))
        self.assertEqual(usage["reclaimable_actual_bytes"], expected_exclusive + exclusive_marker)
        self.assertLess(usage["reclaimable_actual_bytes"], usage["logical_bytes"])
        self.assertEqual(usage["shared_actual_bytes"], expected_shared + expected_external)
        self.assertGreaterEqual(expected_shared, 49152 - 4096)
        self.assertGreaterEqual(expected_external, 28672 - 4096)

        avoided = self.report["hardlinks"]["avoided_bytes"]
        self.assertGreaterEqual(avoided, expected_shared)
        self.assertGreaterEqual(self.report["summary"]["external_hardlink_files"], 1)
        external_samples = self.report["hardlinks"]["external_links_sample"]
        self.assertTrue(
            any(os.path.normcase(s["path"]) == os.path.normcase(self.main_external) for s in external_samples),
            external_samples,
        )
        groups = self.report["hardlinks"]["groups_sample"]
        shared_group = next(
            g for g in groups if any(os.path.normcase(p) == os.path.normcase(self.main_shared) for p in g["paths_sample"])
        )
        self.assertEqual(shared_group["observed_links"], 2)
        self.assertFalse(shared_group["reclaimable"])
        self.assertTrue(any("dirty-wt" in p for p in shared_group["paths_sample"]))

        # Summary actual bytes count each inode once: tighter than logical by the hardlink avoided bytes.
        summary = self.report["summary"]
        self.assertGreater(summary["total_logical_bytes"], summary["total_unique_actual_bytes"])
        self.assertGreater(summary["hardlink_avoided_bytes"], 0)

    def test_junction_is_recorded_and_never_traversed(self) -> None:
        links = self.report["links_not_traversed"]
        junc = next((l for l in links if os.path.normcase(l["path"]) == os.path.normcase(self.junction)), None)
        self.assertIsNotNone(junc, f"junction not recorded: {links}")
        self.assertEqual(junc["type"], "junction")
        self.assertFalse(junc["traversed"])
        self.assertEqual(
            os.path.normcase(os.path.abspath(junc["target"])),
            os.path.normcase(os.path.abspath(self.outside)),
        )
        old = self._item_by_path(self.old_export)
        self.assertGreaterEqual(old["usage"]["skipped_links"], 1)
        # The 64 KiB file behind the junction must not be counted anywhere.
        for item in self.report["items"]:
            self.assertNotIn("outside-junction-target", item["path"].lower(), item["id"])
        expected_export_logical = (
            os.path.getsize(os.path.join(self.old_export, "The-Pilot.pck"))
            + os.path.getsize(os.path.join(self.old_export, "The-Pilot.exe"))
        )
        self.assertEqual(old["usage"]["logical_bytes"], expected_export_logical)

    def test_dirty_reconciliation_and_advisory_cleanup_plan(self) -> None:
        rec = self.report["dirty_reconciliation"]
        self.assertTrue(rec["advisory"])
        self.assertEqual(rec["cleanup_plan_status"], "advisory_blocked_until_unified_build_approved")
        self.assertEqual(rec["summary"]["dirty_worktree_count"], 1)
        self.assertEqual(rec["summary"]["dirty_with_unresolved_source"], 1)
        entry = next(e for e in rec["worktrees"] if e["name"] == "dirty-wt")
        self.assertEqual(entry["branch"], "dirty-test")
        self.assertEqual(entry["head"], self._worktree("dirty-wt")["head"])
        self.assertEqual(entry["upstream_status"], "no_upstream")
        self.assertIsNone(entry["upstream"])
        self.assertEqual(entry["unpushed_basis"], "any_remote")
        self.assertIsNotNone(entry["unpushed_commits"])
        self.assertEqual(entry["counts"]["staged"], 1)
        self.assertEqual(entry["counts"]["unstaged"], 2)
        self.assertGreaterEqual(entry["counts"]["untracked"], 7)
        self.assertGreaterEqual(entry["counts"]["unique_files"], 10)
        self.assertTrue(entry["active_launcher_referenced"])
        self.assertFalse(entry["integration_candidate"])
        self.assertTrue(entry["referenced_by_integration_candidate"])
        self.assertIn("clean-wt", entry["integration_candidate_referenced_by"])
        self.assertTrue(entry["referenced"])
        self.assertIn("dirty-wt", entry["active_launcher_referenced_by"])
        triage = entry["triage"]
        self.assertEqual(triage["bucket"], "unresolved_source")
        self.assertGreaterEqual(triage["redundant_generated"]["count"], 4)
        self.assertGreaterEqual(triage["generated_evidence"]["count"], 1)
        self.assertGreaterEqual(triage["unresolved_source"]["count"], 4)
        self.assertIn("cooked_generation", triage["redundant_generated"]["categories"])
        self.assertIn("uid_metadata", triage["redundant_generated"]["categories"])
        self.assertIn("import_metadata", triage["redundant_generated"]["categories"])
        self.assertIn("cache", triage["redundant_generated"]["categories"])
        self.assertEqual(entry["priority"], "P0-blocking")
        self.assertEqual(entry["rank"], 1)
        self.assertEqual(rec["astra_review"][0]["name"], "dirty-wt")
        self.assertEqual(rec["summary"]["priority_counts"].get("P0-blocking"), 1)
        plan = rec["cleanup_plan"]
        self.assertEqual(plan["status"], "advisory_blocked_until_unified_build_approved")
        self.assertEqual(plan["performed_actions"], [])
        self.assertTrue(all(p["status"] != "performed" for p in plan["phases"]))
        self.assertIn("dirty-wt", plan["phases"][1]["items"])
        self.assertIn("dirty-wt", plan["phases"][3]["items"])
        self.assertIn("## Dirty Worktree Reconciliation", self.md)
        self.assertIn("### Astra Prioritized Review List", self.md)
        self.assertIn("### Advisory Cleanup Plan", self.md)
        self.assertIn("P0-blocking", self.md)
        self.assertIn("advisory_blocked_until_unified_build_approved", self.md)
        self.assertIn("redundant generated", self.md.lower())

    def test_dirty_path_triage_rules(self) -> None:
        entries = [
            ("??", "godot/station_trial/.godot/imported/x.bin"),
            ("??", ".godot/imported/top_level.bin"),
            ("??", f"godot/station_trial/assets/rva_gis/pilot/{GEN_CLEAN}/a.scn"),
            ("??", "godot/station_trial/assets/rva_gis/pilot/cells_10_20/a.scn"),
            ("??", "scripts/new.gd.uid"),
            ("??", "assets/tex.import"),
            ("??", "reports/review.json"),
            ("??", "outputs/frame.png"),
            ("??", "review/hud/a.png"),
            ("??", "scripts/new.gd"),
            (" M", "scripts/existing.gd"),
            ("A ", "docs/new.md"),
            ("MM", "both.gd"),
            ("??", f"src/{GEN_CLEAN}/not_cooked.txt"),
        ]
        summary = audit_mod.summarize_dirty_triage(entries)
        self.assertEqual(summary["unique_files"], 14)
        self.assertEqual(summary["staged"], 2)
        self.assertEqual(summary["unstaged"], 2)
        self.assertEqual(summary["untracked"], 11)
        self.assertEqual(summary["redundant_generated"]["count"], 6)
        self.assertEqual(summary["redundant_generated"]["categories"].get("cache"), 2)
        self.assertEqual(summary["generated_evidence"]["count"], 3)
        self.assertEqual(summary["unresolved_source"]["count"], 5)
        self.assertEqual(summary["bucket"], "unresolved_source")
        self.assertEqual(
            set(summary["redundant_generated"]["categories"]),
            {"cache", "cooked_generation", "uid_metadata", "import_metadata"},
        )
        self.assertEqual(summary["unresolved_source"]["categories"].get("tracked_or_staged"), 3)
        self.assertEqual(summary["unresolved_source"]["categories"].get("untracked_source"), 2)
        evidence_only = audit_mod.summarize_dirty_triage([("??", "reports/x.json"), ("??", "x.gd.uid")])
        self.assertEqual(evidence_only["bucket"], "generated_evidence_only")
        generated_only = audit_mod.summarize_dirty_triage(
            [("??", "x.gd.uid"), ("??", f"godot/station_trial/assets/rva_gis/pilot/{GEN_CLEAN}/a.scn")]
        )
        self.assertEqual(generated_only["bucket"], "redundant_generated_only")
        candidate = audit_mod.StorageAuditor._is_integration_candidate
        self.assertTrue(candidate(None, SimpleNamespace(integration={"branch": "x"}, branch="feature", has_playable_scene=False)))
        self.assertTrue(candidate(None, SimpleNamespace(integration=None, branch="integration/x", has_playable_scene=False)))
        self.assertTrue(candidate(None, SimpleNamespace(integration=None, branch="rc/x", has_playable_scene=False)))
        self.assertFalse(candidate(None, SimpleNamespace(integration=None, branch="feature/x", has_playable_scene=True)))

    def test_upstream_status_ahead_behind_gone_and_no_upstream(self) -> None:
        with tempfile.TemporaryDirectory(prefix="pilot-upstream-test-") as tmp:
            remote = os.path.join(tmp, "remote.git")
            seed = os.path.join(tmp, "seed")
            other = os.path.join(tmp, "other")
            _git("init", "--bare", remote, cwd=tmp)
            os.makedirs(seed)
            _git("init", "-b", "main", cwd=seed)
            _write(os.path.join(seed, "a.txt"), "one\n")
            _git("add", "-A", cwd=seed)
            _git("commit", "-m", "one", cwd=seed)
            _git("remote", "add", "origin", remote, cwd=seed)
            _git("push", "-u", "origin", "main", cwd=seed)
            head = _git("rev-parse", "HEAD", cwd=seed).strip()
            up = audit_mod.probe_git_upstream(seed, "main", head, False)
            self.assertEqual(up["upstream"], "origin/main")
            self.assertEqual(up["upstream_status"], "up_to_date")
            self.assertEqual(up["unpushed_commits"], 0)
            self.assertEqual(up["upstream_ahead"], 0)
            self.assertEqual(up["upstream_behind"], 0)

            _write(os.path.join(seed, "a.txt"), "two\n")
            _git("add", "-A", cwd=seed)
            _git("commit", "-m", "two", cwd=seed)
            head = _git("rev-parse", "HEAD", cwd=seed).strip()
            up = audit_mod.probe_git_upstream(seed, "main", head, False)
            self.assertEqual(up["upstream_status"], "ahead")
            self.assertEqual(up["unpushed_commits"], 1)
            self.assertEqual(up["upstream_ahead"], 1)
            self.assertEqual(up["upstream_behind"], 0)

            _git("clone", remote, other, cwd=tmp)
            _git("checkout", "-B", "main", "origin/main", cwd=other)
            _write(os.path.join(other, "b.txt"), "three\n")
            _git("add", "-A", cwd=other)
            _git("commit", "-m", "three", cwd=other)
            _git("push", "origin", "main", cwd=other)
            _git("fetch", "origin", cwd=seed)
            up = audit_mod.probe_git_upstream(seed, "main", head, False)
            self.assertEqual(up["upstream_status"], "diverged")
            self.assertEqual(up["unpushed_commits"], 1)
            self.assertEqual(up["upstream_ahead"], 1)
            self.assertEqual(up["upstream_behind"], 1)

            _git("checkout", "-b", "local-only", cwd=seed)
            up = audit_mod.probe_git_upstream(seed, "local-only", head, False)
            self.assertEqual(up["upstream_status"], "no_upstream")
            self.assertIsNone(up["upstream"])
            self.assertEqual(up["unpushed_basis"], "any_remote")
            self.assertEqual(up["unpushed_commits"], 1)

            _git("checkout", "main", cwd=seed)
            _git("update-ref", "-d", "refs/remotes/origin/main", cwd=seed)
            up = audit_mod.probe_git_upstream(seed, "main", head, False)
            self.assertEqual(up["upstream_status"], "gone")
            self.assertEqual(up["upstream"], "origin/main")
            self.assertIsNone(up["unpushed_commits"])

    def test_cleanup_and_review_lists_are_populated(self) -> None:
        cleanup = self.report["cleanup_candidates"]
        review = self.report["review_items"]
        self.assertTrue(cleanup)
        self.assertTrue(review)
        by_category = {c["category"] for c in cleanup}
        self.assertIn("cooked_gis_generation", by_category)
        self.assertIn("old_export", by_category)
        self.assertIn("import_cache", by_category)
        self.assertTrue(all(c["reasons"] for c in cleanup))
        self.assertTrue(all(c["reasons"] for c in review))
        self.assertTrue(any("dirty" in r.lower() or "uncommitted" in r.lower() for i in review for r in i["reasons"]))
        # No protected item appears in cleanup candidates.
        protected_paths = {
            os.path.normcase(os.path.abspath(i["path"]))
            for i in self.report["items"]
            if i["classification"] == "protected"
        }
        for item in cleanup:
            self.assertNotIn(os.path.normcase(os.path.abspath(item["path"])), protected_paths)


if __name__ == "__main__":
    unittest.main(verbosity=2)
