"""Deterministic tests for tools/day_one_acceptance.py with mocked commands."""
from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import day_one_acceptance as acc  # noqa: E402

MARKERS = "\n".join([
    "OK",
    "PASS:",
    "SUMMARY: 53/53 passed (0 failed)",
    "GPS_ROUTER_FIXTURE_SUMMARY passed=1 failed=0",
    "PASS: pilot recovery fixtures - 97 checks passed, 0 failed",
    "RIVER_DAY_NIGHT_CHECK PASS",
    "DAY_NIGHT_TESTS_PASSED checks=all",
    "verify_day_night_audio_integration: 14 checks, 0 failures",
    "PASS: streaming priority, dependency and hysteresis policy",
    "PASS: pause controller deterministic regression checks",
    "PREF LIGHT: ok",
    "GPS_CONNECTIVITY_AUDIT defects=0",
    "GPS_VERIFY_SUMMARY passed=1 failed=0",
    "STREAM_RESULT true peak_jobs=0",
    "WIRE_FREEWAYS_DONE added=2",
    "INTEGRATED_VERIFY_DONE",
    "PASS: street completion validation",
    "FULL_CITY SUMMARY: pass=1 fail=0",
    "FULL CITY WICKHAM AUDIT: 1 passed, 0 failed",
    "FLYOVER_36S_DONE frames=1",
    "TOD_CAPTURED river day",
    "KAYAK_AUDIT obstacles=1 docks=1",
    "BOUNDARY x=0 z=0 shore_valid=true",
    "BRIDGE_COLLISION mayo_north_hit=true",
    "CAPTURED baseline_day: median=1.0ms",
    "CAPTURED morning: median=1.0ms",
    "CAPTURED afternoon: median=1.0ms",
    "CAPTURED sunset: median=1.0ms",
    "CAPTURED night: median=1.0ms",
    "CAPTURE_DONE out_dir=run/lighting",
    "PASS: pilot recovery real-scene verification - 10 checks passed, 0 failed",
    "COMBINED RIVER LANDMARKS VALIDATION",
    "REPORT:",
]) + "\n"

SOURCE_SCENE = (
    '[gd_scene format=3]\n'
    'metadata/free_drive_generation = "free_drive_f79f3ddfd1a21456"\n'
    'wired = false\n'
)
WIRED_SCENE = (
    '[gd_scene format=3]\n'
    'metadata/free_drive_generation = "free_drive_f79f3ddfd1a21456"\n'
    'wired = true\n'
)

ASSET_REQS = {acc.SCENE_REL, acc.GPS_GRAPH_REL, acc.RAW_ROADS_REL, acc.STREET_INPUTS_REL}


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def make_root(tmp: Path, mode: str, include_assets: bool = True,
              scene_bytes: str | None = None):
    root = tmp / "project"
    root.mkdir()
    for spec in acc.specs_for_mode(mode):
        for req in spec.requires:
            if req in ("godot", "scene", "wired"):
                continue
            if not include_assets and req in ASSET_REQS:
                continue
            if req == acc.SCENE_REL:
                continue
            path = root / req
            if path.exists():
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("stub\n", encoding="utf-8")
    if include_assets:
        scene = root / acc.SCENE_REL
        scene.parent.mkdir(parents=True, exist_ok=True)
        scene.write_bytes((scene_bytes if scene_bytes is not None else SOURCE_SCENE).encode("utf-8"))
        graph = root / acc.GPS_GRAPH_REL
        graph.parent.mkdir(parents=True, exist_ok=True)
        graph.write_text('{"schema": "rva-gps-graph/1"}\n', encoding="utf-8")
    godot = tmp / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
    godot.parent.mkdir(parents=True, exist_ok=True)
    godot.write_text("fake-godot\n", encoding="utf-8")
    out = tmp / "out"
    return root, godot, out


def fake_run(calls, markers=None, overrides=None):
    text = MARKERS if markers is None else markers

    def run(args, **kwargs):
        string_args = [str(arg) for arg in args]
        joined = " ".join(string_args)
        calls.append({"args": string_args, "kwargs": kwargs, "env": dict(kwargs.get("env") or {})})
        for needle, handler in (overrides or {}).items():
            if needle in joined:
                if isinstance(handler, BaseException):
                    raise handler
                if callable(handler):
                    return handler(string_args, kwargs)
                return handler
        return subprocess.CompletedProcess(string_args, 0, stdout=text, stderr="")

    return run


def invoke(argv, runner, calls=None):
    with patch.object(acc.subprocess, "run", side_effect=runner), \
            patch.object(acc.subprocess, "check_output", return_value="abc123def\n"):
        code = acc.main(argv)
    return code, calls or []


def base_args(root, godot, out, mode, *extra):
    return ["--mode", mode, "--root", str(root), "--godot", str(godot), "--out", str(out), *extra]


def summary_data(out: Path):
    return json.loads((out / "summary.json").read_text(encoding="utf-8"))


def row(summary, test_id):
    return next(item for item in summary["tests"] if item["id"] == test_id)


def wired_handler(calls_holder=None):
    def handler(args, kwargs):
        wired = args[-1]
        Path(wired).write_bytes(WIRED_SCENE.encode("utf-8"))
        return subprocess.CompletedProcess(args, 0, stdout="WIRE_FREEWAYS_DONE added=2\n", stderr="")
    return handler


def integrated_report(scene_sha: str = acc.PINNED_SCENE_SHA256) -> dict:
    return {
        "overall_pass": True,
        "generation": acc.PINNED_GENERATION,
        "generation_preserved": True,
        "scene_sha256": scene_sha,
        "auto_overpasses_pass": True,
        "auto_caps_pass": True,
        "va195_eb_drive": {"pass": True},
        "va195_wb_drive": {"pass": True},
        "i95_under_broad_drive": {"pass": True},
    }


def save_report(phase: str, passed: int, failed: int, total: int,
                failed_check: str | None = None) -> dict:
    checks = []
    required = sorted(acc.SAVE_REQUIRED_CHECKS[phase])
    for name in required:
        status = "FAIL" if name == failed_check else "PASS"
        checks.append({"phase": phase, "test": name, "status": status, "detail": ""})
    index = len(checks)
    while len(checks) < total:
        checks.append({"phase": phase, "test": f"{phase}_extra_{index}", "status": "PASS", "detail": ""})
        index += 1
    return {"phase": phase, "passed": passed, "failed": failed, "total": total, "checks": checks}


def save_handler(overrides=None, skip_reports=(), seen=None):
    overrides = overrides or {}
    seen = seen if seen is not None else {}

    def handler(args, kwargs):
        env = kwargs.get("env") or {}
        phase = str(env.get("RVA_VAL_PHASE", ""))
        seen.setdefault("envs", []).append(dict(env))
        isolated = Path(env["APPDATA"])
        filename = str(env["RVA_VAL_PROFILE"]).rsplit("/", 1)[-1]
        save_dir = isolated / "Godot" / "app_userdata" / "RVA Night Shift - Godot Trial" / "pilot_saves"
        save_dir.mkdir(parents=True, exist_ok=True)
        primary = save_dir / filename
        backup = save_dir / (filename + ".bak")
        if phase == "phase1":
            primary.write_text("[pilot]\nstate=VALID\n", encoding="utf-8")
            backup.write_text(primary.read_text(encoding="utf-8"), encoding="utf-8")
        elif phase == "phase2":
            seen["phase2_persisted"] = primary.is_file() and backup.is_file()
        elif phase == "phase3":
            seen["phase3_saw_corruption"] = primary.is_file() and primary.read_text(encoding="utf-8").startswith("[pilot\nstate=CORRUPT")
            primary.write_text("[pilot]\nstate=RESTORED\n", encoding="utf-8")
        expected = acc.SAVE_PHASE_COUNTS[phase]
        report = save_report(phase, expected, 0, expected)
        if phase in overrides:
            spec = overrides[phase]
            report = save_report(
                phase,
                int(spec.get("passed", expected)),
                int(spec.get("failed", 0)),
                int(spec.get("total", expected)),
                spec.get("failed_check"),
            )
        report_path = Path(env["RVA_VAL_RESULTS"])
        report_path.parent.mkdir(parents=True, exist_ok=True)
        if phase not in skip_reports:
            report_path.write_text(json.dumps(report), encoding="utf-8")
        line = f"PHASE_SUMMARY[{phase}]: {report['passed']}/{report['total']} passed ({report['failed']} failed)\n"
        return subprocess.CompletedProcess(args, 0, stdout=line, stderr="")

    return handler


class AcceptanceRunnerTests(unittest.TestCase):
    def setUp(self):
        self.tmp_obj = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp_obj.cleanup)
        self.tmp = Path(self.tmp_obj.name)

    # --- Quick mode -------------------------------------------------------

    def test_quick_pass_writes_logs_and_summaries(self):
        root, godot, out = make_root(self.tmp, "quick")
        calls = []
        code, calls = invoke(base_args(root, godot, out, "quick"), fake_run(calls), calls)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 10)
        summary = summary_data(out)
        self.assertEqual(summary["schema"], acc.SCHEMA)
        self.assertEqual(summary["overall_status"], "PASS")
        self.assertEqual(summary["counts"], {"PASS": 10, "FAIL": 0, "BLOCKED": 0})
        self.assertTrue(summary["asset_integrity"]["ok"])
        markdown = (out / "summary.md").read_text(encoding="utf-8")
        self.assertIn("**PASS**", markdown)
        self.assertIn("`quick.gps_router`", markdown)
        for test in summary["tests"]:
            self.assertEqual(test["status"], "PASS")
            self.assertTrue((out / test["log"]).is_file(), test["log"])
            self.assertIn("EXIT:", (out / test["log"]).read_text(encoding="utf-8"))

    def test_nonzero_exit_is_fail_with_individual_log(self):
        root, godot, out = make_root(self.tmp, "quick")
        failure = subprocess.CompletedProcess([], 4, stdout="boom stdout\n", stderr="boom stderr\n")
        calls = []
        runner = fake_run(calls, overrides={"test_gps_router.gd": failure})
        code, _ = invoke(base_args(root, godot, out, "quick", "--only", "quick.gps_router"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "quick.gps_router")
        self.assertEqual(row_data["status"], "FAIL")
        log = (out / row_data["log"]).read_text(encoding="utf-8")
        self.assertIn("boom stdout", log)
        self.assertIn("boom stderr", log)

    def test_missing_expected_marker_is_fail(self):
        root, godot, out = make_root(self.tmp, "quick")
        calls = []
        runner = fake_run(calls, markers="nothing useful here\n")
        code, _ = invoke(base_args(root, godot, out, "quick", "--only", "quick.day_night_cycle"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "quick.day_night_cycle")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("missing expected output", row_data["reason"])

    def test_timeout_is_fail_and_keeps_partial_output(self):
        root, godot, out = make_root(self.tmp, "quick")
        timeout = subprocess.TimeoutExpired(["test"], 5, output="partial output\n")
        calls = []
        runner = fake_run(calls, overrides={"verify_pause_controller.gd": timeout})
        code, _ = invoke(base_args(root, godot, out, "quick", "--only", "quick.pause_controller"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "quick.pause_controller")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("timeout", row_data["reason"])
        log = (out / row_data["log"]).read_text(encoding="utf-8")
        self.assertIn("TIMEOUT", log)
        self.assertIn("partial output", log)

    def test_missing_prerequisite_is_blocked_not_run(self):
        root, godot, out = make_root(self.tmp, "quick")
        (root / "godot/station_trial/tools/test_gps_router.gd").unlink()
        calls = []
        code, _ = invoke(base_args(root, godot, out, "quick"), fake_run(calls), calls)
        self.assertEqual(code, 2)
        self.assertEqual(len(calls), 9)
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "BLOCKED")
        self.assertEqual(summary["counts"], {"PASS": 9, "FAIL": 0, "BLOCKED": 1})
        row_data = row(summary, "quick.gps_router")
        self.assertEqual(row_data["status"], "BLOCKED")
        self.assertIn("missing prerequisite", row_data["reason"])
        self.assertIn("godot/station_trial/tools/test_gps_router.gd", row_data["missing_prerequisites"])
        self.assertIn("BLOCKED", (out / row_data["log"]).read_text(encoding="utf-8"))

    def test_resume_skips_passed_and_reruns_blocked(self):
        root, godot, out = make_root(self.tmp, "quick")
        target = root / "godot/station_trial/tools/test_gps_router.gd"
        target.unlink()
        calls = []
        code, _ = invoke(base_args(root, godot, out, "quick"), fake_run(calls), calls)
        self.assertEqual(code, 2)
        target.write_text("restored\n", encoding="utf-8")
        calls2 = []
        code2, _ = invoke(base_args(root, godot, out, "quick"), fake_run(calls2), calls2)
        self.assertEqual(code2, 0)
        self.assertEqual(len(calls2), 1)
        self.assertIn("test_gps_router.gd", " ".join(calls2[0]["args"]))
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "PASS")
        self.assertEqual(summary["counts"], {"PASS": 10, "FAIL": 0, "BLOCKED": 0})
        rows = {item["id"]: item for item in summary["tests"]}
        self.assertTrue(rows["quick.python_source"]["resumed"])
        self.assertFalse(rows["quick.gps_router"]["resumed"])

    def test_fresh_and_rerun_ignore_saved_passes(self):
        root, godot, out = make_root(self.tmp, "quick")
        calls = []
        code, _ = invoke(base_args(root, godot, out, "quick"), fake_run(calls), calls)
        self.assertEqual(code, 0)
        first_count = len(calls)
        calls2 = []
        code2, _ = invoke(base_args(root, godot, out, "quick", "--rerun"), fake_run(calls2), calls2)
        self.assertEqual(code2, 0)
        self.assertEqual(len(calls2), first_count)
        calls3 = []
        code3, _ = invoke(base_args(root, godot, out, "quick", "--fresh"), fake_run(calls3), calls3)
        self.assertEqual(code3, 0)
        self.assertEqual(len(calls3), first_count)

    def test_child_environment_isolates_saves_and_strips_rva_vars(self):
        root, godot, out = make_root(self.tmp, "quick")
        calls = []
        with patch.dict(acc.os.environ, {"RVA_TRAFFIC_TRIAL": "1", "RVA_SECRET": "do-not-leak"}):
            code, calls = invoke(base_args(root, godot, out, "quick", "--only", "quick.pause_controller"),
                                 fake_run(calls), calls)
        self.assertEqual(code, 0)
        env = calls[0]["env"]
        isolated = (out / "isolated").resolve()
        self.assertEqual(Path(env["APPDATA"]), isolated / "user")
        self.assertEqual(Path(env["LOCALAPPDATA"]), isolated / "local")
        self.assertEqual(Path(env["XDG_DATA_HOME"]), isolated / "user")
        self.assertEqual(Path(env["XDG_CONFIG_HOME"]), isolated / "config")
        self.assertEqual(Path(env["XDG_CACHE_HOME"]), isolated / "cache")
        self.assertEqual(Path(env["TEMP"]), isolated / "tmp")
        self.assertEqual(Path(env["TMP"]), isolated / "tmp")
        for key in env:
            self.assertFalse(key.upper().startswith("RVA_"), key)
        summary = summary_data(out)
        self.assertFalse(summary["isolation"]["real_user_save_data_used"])

    def test_output_inside_shared_assets_is_rejected(self):
        root, godot, _out = make_root(self.tmp, "quick")
        bad_out = root / "godot" / "station_trial" / "assets" / "acceptance"
        calls = []
        code, _ = invoke(base_args(root, godot, bad_out, "quick"), fake_run(calls), calls)
        self.assertEqual(code, 3)
        self.assertEqual(calls, [])

    def test_list_and_unknown_only(self):
        self.assertEqual(acc.main(["--mode", "quick", "--list"]), 0)
        self.assertEqual(acc.main(["--mode", "full", "--list"]), 0)
        root, godot, out = make_root(self.tmp, "quick")
        calls = []
        code, _ = invoke(base_args(root, godot, out, "quick", "--only", "nope"), fake_run(calls), calls)
        self.assertEqual(code, 3)
        self.assertEqual(calls, [])

    # --- Full mode and shared wired scene --------------------------------

    def test_full_mode_blocks_without_cooked_assets_and_runs_nothing(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=False)
        calls = []
        code, _ = invoke(base_args(root, godot, out, "full"), fake_run(calls), calls)
        self.assertEqual(code, 2)
        self.assertEqual(calls, [])
        summary = summary_data(out)
        total = len(acc.specs_for_mode("full"))
        self.assertEqual(summary["overall_status"], "BLOCKED")
        self.assertEqual(summary["counts"], {"PASS": 0, "FAIL": 0, "BLOCKED": total})
        self.assertFalse(summary["prerequisites"]["cooked_scene"])
        for row_data in summary["tests"]:
            self.assertEqual(row_data["status"], "BLOCKED")
            self.assertTrue(row_data["missing_prerequisites"])

    def test_full_mode_covers_required_areas(self):
        specs = acc.specs_for_mode("full")
        areas = {spec.area for spec in specs}
        for area in ("preflight", "gps", "streaming", "freeways", "landmarks", "river", "lighting", "pause", "save"):
            self.assertIn(area, areas)
        self.assertIn("full.cooked_city_save_validation", {spec.id for spec in specs})
        self.assertIn("full.wired_scene", {spec.id for spec in specs})

    def test_live_verifiers_use_one_independent_wired_scene_copy(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        source = root / acc.SCENE_REL
        before = source.read_bytes()
        source_hash = sha256_text(SOURCE_SCENE)
        wired_hash = sha256_text(WIRED_SCENE)
        calls = []
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=source_hash, PINNED_SCENE_SHA256=wired_hash):
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_gps_navigation.gd": lambda args, kwargs: subprocess.CompletedProcess(
                    args, 0, stdout=MARKERS + "GPS_VERIFY_SUMMARY passed=3 failed=0\n", stderr=""),
            })
            code, calls = invoke(base_args(root, godot, out, "full", "--only", "full.gps_live"), runner, calls)
        self.assertEqual(code, 0)
        self.assertTrue(source.is_file())
        self.assertEqual(source.read_bytes(), before)
        wired = (out / "work" / "independent_wired_scene.tscn").resolve().as_posix()
        wire_call = next(call for call in calls if "wire_freeway_corridors.gd" in " ".join(call["args"]))
        self.assertIn(wired, " ".join(wire_call["args"]))
        self.assertNotIn(source.resolve().as_posix(), " ".join(wire_call["args"]))
        verify_call = next(call for call in calls if "verify_gps_navigation.gd" in " ".join(call["args"]))
        self.assertEqual(verify_call["env"]["RVA_FREE_DRIVE_TEST_SCENE"], wired)
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "PASS")
        self.assertTrue(summary["asset_integrity"]["ok"])
        self.assertTrue(row(summary, "full.wired_scene")["status"] == "PASS")

    def test_every_live_command_uses_the_shared_wired_scene_env(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        calls = []
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            runner = fake_run(calls, overrides={"wire_freeway_corridors.gd": wired_handler()})
            code, calls = invoke(base_args(root, godot, out, "full", "--only", "full.streaming_live"), runner, calls)
        self.assertEqual(code, 0)
        verify_call = next(call for call in calls if "verify_alpha_stream.gd" in " ".join(call["args"]))
        wired = (out / "work" / "independent_wired_scene.tscn").resolve().as_posix()
        self.assertEqual(verify_call["env"]["RVA_FREE_DRIVE_TEST_SCENE"], wired)

    def test_wrong_source_scene_hash_fails_and_blocks_dependents(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        calls = []
        code, _ = invoke(base_args(root, godot, out, "full", "--only", "full.gps_live"), fake_run(calls), calls)
        self.assertEqual(code, 1)
        self.assertEqual(calls, [])
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "FAIL")
        wired_row = row(summary, "full.wired_scene")
        gps_row = row(summary, "full.gps_live")
        self.assertEqual(wired_row["status"], "FAIL")
        self.assertIn("source scene SHA-256", wired_row["reason"])
        self.assertEqual(gps_row["status"], "BLOCKED")
        self.assertIn("dependency full.wired_scene", gps_row["reason"])

    def test_integrated_freeways_checks_fresh_report_and_summary(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        report = integrated_report()
        wired_hash = sha256_text(WIRED_SCENE)
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=wired_hash):
            report["scene_sha256"] = wired_hash

            def integrated_handler(args, kwargs):
                env = kwargs.get("env") or {}
                Path(env["RVA_INTEGRATED_FREEWAYS_REPORT"]).write_text(json.dumps(report), encoding="utf-8")
                out_text = "INTEGRATED_SUMMARY " + json.dumps(report) + "\nINTEGRATED_VERIFY_DONE\n"
                return subprocess.CompletedProcess(args, 0, stdout=out_text, stderr="")

            calls = []
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_integrated_freeways.gd": integrated_handler,
            })
            code, calls = invoke(base_args(root, godot, out, "full", "--only", "full.freeways_live"), runner, calls)
        self.assertEqual(code, 0)
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "PASS")
        verify_call = next(call for call in calls if "verify_integrated_freeways.gd" in " ".join(call["args"]))
        self.assertEqual(verify_call["env"]["RVA_INTEGRATED_FREEWAYS_REPORT"],
                         (out / "reports" / "integrated_freeways_verification.json").resolve().as_posix())

    def test_stale_integrated_report_fails_even_when_exit_is_zero(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        wired_hash = sha256_text(WIRED_SCENE)
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=wired_hash):
            report = integrated_report(wired_hash)
            report_path = out / "reports" / "integrated_freeways_verification.json"
            report_path.parent.mkdir(parents=True, exist_ok=True)
            report_path.write_text(json.dumps(report), encoding="utf-8")
            old = 1_600_000_000
            os.utime(report_path, (old, old))

            def no_report_handler(args, kwargs):
                out_text = "INTEGRATED_SUMMARY " + json.dumps(report) + "\nINTEGRATED_VERIFY_DONE\n"
                return subprocess.CompletedProcess(args, 0, stdout=out_text, stderr="")

            calls = []
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_integrated_freeways.gd": no_report_handler,
            })
            code, _ = invoke(base_args(root, godot, out, "full", "--only", "full.freeways_live"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "full.freeways_live")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("fresh report missing", row_data["reason"])

    def test_sheppard_false_pass_report_is_fail(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        wired_hash = sha256_text(WIRED_SCENE)
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=wired_hash):
            def sheppard_handler(args, kwargs):
                env = kwargs.get("env") or {}
                report = {
                    "scene_sha256": wired_hash,
                    "generation": acc.PINNED_GENERATION,
                    "drive_fwd": {"ok": False},
                    "drive_rev": {"ok": True},
                }
                folder = Path(env["SHEPPARD_OUT"])
                folder.mkdir(parents=True, exist_ok=True)
                (folder / "sheppard_i195_report.json").write_text(json.dumps(report), encoding="utf-8")
                return subprocess.CompletedProcess(
                    args, 0, stdout="SHEPPARD_I195_DONE fwd_ok=true rev_ok=true\n", stderr="")

            calls = []
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_sheppard_i195_underpass.gd": sheppard_handler,
            })
            code, _ = invoke(base_args(root, godot, out, "full", "--only", "full.freeways_sheppard"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "full.freeways_sheppard")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("drive_fwd.ok", row_data["reason"])

    def test_wrong_report_scene_hash_is_fail(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        wired_hash = sha256_text(WIRED_SCENE)
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=wired_hash):
            report = integrated_report("0" * 64)
            summary_line = dict(report)
            summary_line["scene_sha256"] = wired_hash  # stdout lies; fresh report has the wrong hash

            def bad_hash_handler(args, kwargs):
                env = kwargs.get("env") or {}
                Path(env["RVA_INTEGRATED_FREEWAYS_REPORT"]).write_text(json.dumps(report), encoding="utf-8")
                out_text = "INTEGRATED_SUMMARY " + json.dumps(summary_line) + "\nINTEGRATED_VERIFY_DONE\n"
                return subprocess.CompletedProcess(args, 0, stdout=out_text, stderr="")

            calls = []
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_integrated_freeways.gd": bad_hash_handler,
            })
            code, _ = invoke(base_args(root, godot, out, "full", "--only", "full.freeways_live"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "full.freeways_live")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("scene_sha256", row_data["reason"])

    def test_asset_integrity_detects_source_mutation(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=SOURCE_SCENE)
        wired_hash = sha256_text(WIRED_SCENE)
        source = root / acc.SCENE_REL
        with patch.multiple(acc, PINNED_UNWIRED_SCENE_SHA256=sha256_text(SOURCE_SCENE),
                            PINNED_SCENE_SHA256=wired_hash):
            def mutate(args, kwargs):
                source.write_text("mutated-by-test\n", encoding="utf-8")
                return subprocess.CompletedProcess(
                    args, 0, stdout=MARKERS + "GPS_VERIFY_SUMMARY passed=1 failed=0\n", stderr="")

            calls = []
            runner = fake_run(calls, overrides={
                "wire_freeway_corridors.gd": wired_handler(),
                "verify_gps_navigation.gd": mutate,
            })
            code, _ = invoke(base_args(root, godot, out, "full", "--only", "full.gps_live"), runner, calls)
        self.assertEqual(code, 1)
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "FAIL")
        self.assertFalse(summary["asset_integrity"]["ok"])
        self.assertIn("asset_integrity", {item["id"] for item in summary["tests"]})
        self.assertTrue((out / "logs" / "asset_integrity.log").is_file())

    # --- Three-process cooked-city save validation ------------------------

    def test_cooked_city_save_validation_three_processes_pass(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=WIRED_SCENE)
        seen = {}
        calls = []
        with patch.multiple(acc, PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            runner = fake_run(calls, overrides={
                "verify_cooked_city_save_validation.gd": save_handler(seen=seen),
            })
            code, calls = invoke(base_args(root, godot, out, "full",
                                           "--only", "full.cooked_city_save_validation"), runner, calls)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 3)
        self.assertEqual([call["env"]["RVA_VAL_PHASE"] for call in calls], ["phase1", "phase2", "phase3"])
        appdatas = [call["env"]["APPDATA"] for call in calls]
        profiles = [call["env"]["RVA_VAL_PROFILE"] for call in calls]
        self.assertEqual(len(set(appdatas)), 1)
        self.assertIn("rtaa_validation_appdata", appdatas[0])
        self.assertIn((out / "isolated").resolve(), Path(appdatas[0]).resolve().parents)
        self.assertEqual(len(set(profiles)), 1)
        self.assertTrue(profiles[0].startswith("user://pilot_saves/game_disposable_validation_"))
        self.assertTrue(seen.get("phase2_persisted"))
        self.assertTrue(seen.get("phase3_saw_corruption"))
        summary = summary_data(out)
        self.assertEqual(summary["overall_status"], "PASS")
        row_data = row(summary, "full.cooked_city_save_validation")
        self.assertEqual(row_data["status"], "PASS")
        for phase in ("phase1", "phase2", "phase3"):
            self.assertTrue((out / "reports" / "save_validation" / f"{phase}.json").is_file())
        first_profile = profiles[0]
        # Rerun must create a new unique disposable profile.
        calls2 = []
        with patch.multiple(acc, PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            runner2 = fake_run(calls2, overrides={
                "verify_cooked_city_save_validation.gd": save_handler(),
            })
            code2, calls2 = invoke(base_args(root, godot, out, "full",
                                             "--only", "full.cooked_city_save_validation", "--rerun"),
                                   runner2, calls2)
        self.assertEqual(code2, 0)
        self.assertNotEqual(calls2[0]["env"]["RVA_VAL_PROFILE"], first_profile)

    def test_cooked_city_save_validation_phase_failure_fails(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=WIRED_SCENE)
        calls = []
        with patch.multiple(acc, PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            runner = fake_run(calls, overrides={
                "verify_cooked_city_save_validation.gd": save_handler(overrides={
                    "phase2": {"passed": 16, "failed": 1, "total": 17,
                               "failed_check": "phase2_campaign_progress_survived"},
                }),
            })
            code, calls = invoke(base_args(root, godot, out, "full",
                                           "--only", "full.cooked_city_save_validation"), runner, calls)
        self.assertEqual(code, 1)
        self.assertEqual(len(calls), 3)
        row_data = row(summary_data(out), "full.cooked_city_save_validation")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("phase2", row_data["reason"])

    def test_cooked_city_save_validation_stale_report_fails(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=WIRED_SCENE)
        report_path = out / "reports" / "save_validation" / "phase3.json"
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_text(json.dumps(save_report("phase3", 14, 0, 14)), encoding="utf-8")
        old = 1_600_000_000
        os.utime(report_path, (old, old))
        calls = []
        with patch.multiple(acc, PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            runner = fake_run(calls, overrides={
                "verify_cooked_city_save_validation.gd": save_handler(skip_reports=("phase3",)),
            })
            code, calls = invoke(base_args(root, godot, out, "full",
                                           "--only", "full.cooked_city_save_validation"), runner, calls)
        self.assertEqual(code, 1)
        row_data = row(summary_data(out), "full.cooked_city_save_validation")
        self.assertEqual(row_data["status"], "FAIL")
        self.assertIn("fresh report missing", row_data["reason"])
        self.assertIn("phase3", row_data["reason"])

    def test_cooked_city_save_validation_profile_isolation_failure_is_blocked_before_launch(self):
        root, godot, out = make_root(self.tmp, "full", include_assets=True, scene_bytes=WIRED_SCENE)
        real_appdata = self.tmp / "real_appdata"
        bad_out = real_appdata / "acceptance"
        calls = []
        with patch.dict(os.environ, {"APPDATA": str(real_appdata),
                                     "LOCALAPPDATA": str(self.tmp / "real_local")}), \
                patch.multiple(acc, PINNED_SCENE_SHA256=sha256_text(WIRED_SCENE)):
            code, _ = invoke(base_args(root, godot, bad_out, "full",
                                       "--only", "full.cooked_city_save_validation"),
                             fake_run(calls), calls)
        self.assertEqual(code, 2)
        self.assertEqual(calls, [])
        summary = summary_data(bad_out)
        self.assertEqual(summary["overall_status"], "BLOCKED")
        row_data = row(summary, "full.cooked_city_save_validation")
        self.assertEqual(row_data["status"], "BLOCKED")
        self.assertIn("profile isolation check failed before launch", row_data["reason"])


if __name__ == "__main__":
    unittest.main()
