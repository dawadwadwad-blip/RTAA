"""The Pilot Day One acceptance runner (Windows-compatible, stdlib only).

Two modes reuse the existing verification scripts and preflight tools:

- quick: source-level Python tests, the Godot project check and headless
  deterministic Godot suites. No cooked city assets are required.
- full: live cooked-city checks for GPS, streaming, freeways, landmarks,
  river, lighting, pause, recovery and the three-process cooked-city save
  validation. Missing local assets or tools mark the affected test BLOCKED;
  they are never reported as PASS or FAIL.

Safety rules:
- Every test runs with isolated APPDATA/LOCALAPPDATA/XDG/TEMP folders, so real
  player saves are never touched.
- The shared cooked scene and GPS graph are only read and hashed. All live
  verifiers use one independent wired copy inside the run output folder.
- The save validation uses a unique disposable profile and a unique isolated
  user data folder from the first launch. A profile-isolation failure is
  BLOCKED before Godot starts.
- The source asset hashes are checked again after the run. A changed source
  file is a FAIL.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable, Dict, Iterable, List, Optional, Sequence

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-day-one-acceptance/1"
PROJECT_REL = "godot/station_trial"
SCENE_REL = "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
GPS_GRAPH_REL = "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"
STREET_INPUTS_REL = "godot/station_trial/assets/rva_gis/pilot/street_completion_inputs.json"
RAW_ROADS_REL = "outputs/rva_gis_metro_expansion/rva_roads.geojson"
DEFAULT_UI_FORBID = r"^\s*(?:SCRIPT ERROR:|Parse Error:|FAIL:)"
DEFAULT_TIMEOUTS = {"quick": 180, "full": 900}

# Pins copied from integration.json for checkpoint 68bfb92.
PINNED_SCENE_SHA256 = "bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f"
PINNED_UNWIRED_SCENE_SHA256 = "9b887e09bb38dcc368ba8f887c97059ca118a32fd98c559e7ab21470ba3e6810"
PINNED_GENERATION = "free_drive_f79f3ddfd1a21456"
PINNED_GPS_SHA256 = "5dc6e8ae6fa8b1d28bfe2aee883c08bf1579cdfdd6cbbd6c3429d11552b99394"
PINNED_GPS_GENERATION_HASH = "3362718a6ab7ffe8000f0cd1b991cdc43b9f36c755b45964c0f279f3678e72f7"
PINNED_ASSET_KEYS = (
    "assets/rva_gis/pilot/richmond_free_drive.tscn",
    "assets/rva_gis/pilot/rva_gps_graph.json",
    "data/richmond_expanded_traffic.json",
    "assets/ch_photo/manifest.json",
    "assets/rva_gis/hill_cache/manifest.json",
    "assets/rva_gis/terrain_cache/manifest.json",
)

SAVE_PHASE_COUNTS = {"phase1": 26, "phase2": 17, "phase3": 14}
SAVE_REQUIRED_CHECKS = {
    "phase1": {
        "isolated_user_data_dir",
        "phase1_create_disposable_profile",
        "phase1_load_cooked_city",
        "phase1_duplicate_reward_prevented",
        "phase1_final_persist_ok",
        "phase1_backup_matches_main",
    },
    "phase2": {
        "isolated_user_data_dir",
        "phase2_restart_load_cooked_city",
        "phase2_campaign_progress_survived",
        "phase2_duplicate_reward_prevented_post_restart",
        "phase2_audio_settings_persisted",
        "phase2_graphics_settings_persisted",
        "phase2_input_settings_persisted",
    },
    "phase3": {
        "isolated_user_data_dir",
        "phase3_corrupt_primary_recovers_and_loads",
        "phase3_recovered_profile_writable",
        "phase3_recovered_campaign_intact",
        "phase3_primary_restored_on_disk",
        "phase3_backup_preserved",
    },
}

GPU_UNAVAILABLE_RE = re.compile(
    r"(Unable to initialize (?:video|display|Vulkan|OpenGL)|"
    r"Failed to initialize (?:Vulkan|OpenGL|video|display)|"
    r"Could not initialize (?:Vulkan|OpenGL|video|display)|"
    r"video card drivers seem not to support|"
    r"No (?:display|GPU|rendering device)|"
    r"Could not create (?:a )?(?:Vulkan|OpenGL)|"
    r"X11|Wayland|DRI3|EGL.*fail)",
    re.IGNORECASE,
)


class ProfileIsolationError(RuntimeError):
    """Raised when the disposable save profile is not provably isolated."""


@dataclass
class Command:
    args: List[str]
    cwd: Path
    env: Dict[str, str] = field(default_factory=dict)
    expect: List[str] = field(default_factory=list)
    forbid_regex: Optional[str] = DEFAULT_UI_FORBID
    label: str = ""
    requires_gpu: bool = False


@dataclass
class TestSpec:
    id: str
    area: str
    mode: str
    title: str
    description: str
    requires: List[str]
    build: Callable[["Context"], List[Command]]
    timeout: int
    prepare: Optional[Callable[["Context"], None]] = None
    depends_on: List[str] = field(default_factory=list)
    reports: Optional[Callable[["Context"], List[Path]]] = None
    validate: Optional[Callable[["Context", str, int], Optional[str]]] = None
    before_command: Optional[Callable[["Context", int], None]] = None
    requires_gpu: bool = False


@dataclass
class Context:
    root: Path
    out: Path
    godot: Optional[Path]
    project: Path
    scene_source: Path
    work: Path
    isolated: Path
    python: str
    state: Dict[str, object] = field(default_factory=dict)


def _now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def _sha256(path: Path) -> Optional[str]:
    if not path.is_file():
        return None
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 16), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _as_text(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return str(value)


def _atomic_json(path: Path, payload: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.replace(str(tmp), str(path))


def _godot_path(path: Path) -> str:
    """Godot accepts forward slashes on Windows; use them for user arguments."""
    return path.resolve().as_posix()


def _scene_generation(path: Path) -> Optional[str]:
    if not path.is_file():
        return None
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    match = re.search(r'metadata/free_drive_generation\s*=\s*"(free_drive_[0-9a-f]{16})"', text)
    return match.group(1) if match else None


def _find_godot(explicit: Optional[str], root: Path) -> Optional[Path]:
    names = (
        "Godot_v4.7.2-stable_win64_console.exe",
        "Godot_v4.7.2-stable_win64.exe",
    )
    if explicit:
        candidate = Path(explicit)
        if not candidate.is_absolute():
            candidate = (Path.cwd() / candidate)
        return candidate.resolve()
    for env_name in ("RVA_GODOT", "GODOT_BIN"):
        value = os.environ.get(env_name)
        if value:
            candidate = Path(value)
            return candidate.resolve() if candidate.is_file() else None
    bases: List[Path] = [root]
    for parent in list(root.parents)[:5]:
        bases.append(parent)
    candidates: List[Path] = []
    for base in bases:
        for name in names:
            candidates.append(base / ".tools" / "godot-4.7.2" / name)
    for name in ("godot", "godot4", "godot4.7"):
        found = shutil.which(name)
        if found:
            candidates.append(Path(found))
    for candidate in candidates:
        if candidate.is_file():
            return candidate.resolve()
    return None


def _child_env(ctx: Context, extra: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    env = {key: value for key, value in os.environ.items() if not key.upper().startswith("RVA_")}
    user = ctx.isolated / "user"
    local = ctx.isolated / "local"
    config = ctx.isolated / "config"
    cache = ctx.isolated / "cache"
    tmp = ctx.isolated / "tmp"
    env.update({
        "APPDATA": str(user),
        "LOCALAPPDATA": str(local),
        "XDG_DATA_HOME": str(user),
        "XDG_CONFIG_HOME": str(config),
        "XDG_CACHE_HOME": str(cache),
        "TEMP": str(tmp),
        "TMP": str(tmp),
        "TMPDIR": str(tmp),
        "PYTHONIOENCODING": "utf-8",
    })
    if extra:
        env.update(extra)
    return env


def _missing_prerequisites(ctx: Context, spec: TestSpec) -> List[str]:
    missing: List[str] = []
    for req in spec.requires:
        if req == "godot":
            if ctx.godot is None or not ctx.godot.is_file():
                missing.append("Godot executable" + (f" ({ctx.godot})" if ctx.godot else ""))
            continue
        if req == "scene":
            if not ctx.scene_source.is_file():
                missing.append(str(ctx.scene_source))
            continue
        if req == "wired":
            wired = ctx.work / "independent_wired_scene.tscn"
            if not wired.is_file():
                missing.append("independent wired scene copy")
            continue
        path = Path(req)
        if not path.is_absolute():
            path = ctx.root / path
        if not path.exists():
            missing.append(req)
    return missing


def _headless(ctx: Context, script: str, extra: Optional[Sequence[str]] = None,
              expect: Optional[Sequence[str]] = None, label: str = "",
              env: Optional[Dict[str, str]] = None,
              requires_gpu: bool = False) -> Command:
    return Command(
        args=[str(ctx.godot), "--headless", "--fixed-fps", "60", "--path", str(ctx.project),
              "--script", f"res://tools/{script}", *(extra or [])],
        cwd=ctx.root,
        env=dict(env or {}),
        expect=list(expect or []),
        label=label or script,
        requires_gpu=requires_gpu,
    )


def _display(ctx: Context, script: str, extra: Optional[Sequence[str]] = None,
             expect: Optional[Sequence[str]] = None,
             env: Optional[Dict[str, str]] = None, label: str = "") -> Command:
    return Command(
        args=[str(ctx.godot), "--path", str(ctx.project), "--rendering-method", "gl_compatibility",
              "--resolution", "1280x720", "--script", f"res://tools/{script}", *(extra or [])],
        cwd=ctx.root,
        env=dict(env or {}),
        expect=list(expect or []),
        label=label or script,
        requires_gpu=True,
    )


def _python_script(ctx: Context, rel: str, args: Sequence[str],
                   expect: Optional[Sequence[str]] = None, forbid: Optional[str] = None,
                   env: Optional[Dict[str, str]] = None, label: str = "") -> Command:
    return Command(
        args=[ctx.python, str(ctx.root / rel), *args],
        cwd=ctx.root,
        env=dict(env or {}),
        expect=list(expect or []),
        forbid_regex=forbid,
        label=label or rel,
    )


def _report(ctx: Context, *parts: str) -> Path:
    return ctx.out.joinpath("reports", *parts)


def _wired_paths(ctx: Context) -> tuple[Path, Path]:
    return ctx.work / "independent_scene_source.tscn", ctx.work / "independent_wired_scene.tscn"


def _wired_scene(ctx: Context) -> Path:
    return _wired_paths(ctx)[1]


def _wired_scene_godot(ctx: Context) -> str:
    return _godot_path(_wired_scene(ctx))


def _live_env(ctx: Context, extra: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    env = {"RVA_FREE_DRIVE_TEST_SCENE": _wired_scene_godot(ctx)}
    if extra:
        env.update(extra)
    return env


def _prepare_wired_scene(ctx: Context) -> None:
    source_copy, wired = _wired_paths(ctx)
    if not ctx.scene_source.is_file():
        raise FileNotFoundError(str(ctx.scene_source))
    source_hash = _sha256(ctx.scene_source)
    if source_hash not in {PINNED_SCENE_SHA256, PINNED_UNWIRED_SCENE_SHA256}:
        raise ValueError(
            f"source scene SHA-256 {source_hash or 'missing'} is not the pinned unwired "
            f"({PINNED_UNWIRED_SCENE_SHA256}) or wired ({PINNED_SCENE_SHA256}) scene"
        )
    ctx.work.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ctx.scene_source, source_copy)
    if wired.exists():
        wired.unlink()


def _wire_command(ctx: Context) -> Command:
    source_copy, wired = _wired_paths(ctx)
    return Command(
        args=[str(ctx.godot), "--headless", "--path", str(ctx.project), "--script",
              "res://tools/wire_freeway_corridors.gd", "--",
              _godot_path(source_copy), _godot_path(wired)],
        cwd=ctx.root,
        expect=["WIRE_FREEWAYS_DONE"],
        label="wire independent cooked scene copy",
    )


def _validate_wired_scene(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    source_copy, wired = _wired_paths(ctx)
    source_hash = _sha256(source_copy)
    if source_hash not in {PINNED_SCENE_SHA256, PINNED_UNWIRED_SCENE_SHA256}:
        return f"source copy SHA-256 {source_hash or 'missing'} is not pinned"
    actual = _sha256(wired)
    if actual != PINNED_SCENE_SHA256:
        return f"wired scene SHA-256 {actual or 'missing'} != pinned {PINNED_SCENE_SHA256}"
    gen = _scene_generation(wired)
    if gen != PINNED_GENERATION:
        return f"wired scene generation {gen or 'missing'} != pinned {PINNED_GENERATION}"
    if "WIRE_FREEWAYS_DONE" not in output:
        return "missing WIRE_FREEWAYS_DONE output"
    _atomic_json(_report(ctx, "wired_scene_identity.json"), {
        "schema": "rva-wired-scene-identity/1",
        "source_path": str(ctx.scene_source),
        "source_sha256": source_hash,
        "wired_scene": str(wired),
        "wired_scene_sha256": actual,
        "generation": gen,
        "pinned_scene_sha256": PINNED_SCENE_SHA256,
        "pinned_generation": PINNED_GENERATION,
    })
    return None


def _fresh_report(ctx: Context, path: Path, started_ns: int) -> tuple[Optional[Dict[str, object]], Optional[str]]:
    resolved = path.resolve()
    out_resolved = ctx.out.resolve()
    try:
        resolved.relative_to(out_resolved)
    except ValueError:
        return None, f"report path is not inside the isolated run output: {resolved}"
    if not resolved.is_file():
        return None, f"fresh report missing: {resolved}"
    try:
        stat = resolved.stat()
    except OSError as exc:
        return None, f"cannot stat report {resolved}: {exc}"
    if stat.st_mtime_ns < started_ns - 1_000_000_000:
        return None, f"stale report (older than run start): {resolved}"
    try:
        data = json.loads(resolved.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return None, f"invalid JSON report {resolved}: {exc}"
    if not isinstance(data, dict):
        return None, f"report is not a JSON object: {resolved}"
    return data, None


def _validate_preflight(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    data, err = _fresh_report(ctx, _report(ctx, "preflight", "preflight-validate.json"), started_ns)
    if err:
        return err
    if data.get("valid") is not True:
        return "preflight report valid is not true: " + ", ".join(data.get("issues", []) or [])
    if data.get("issues"):
        return "preflight report has issues: " + ", ".join(map(str, data.get("issues", [])))
    return None


def _validate_gps_connectivity(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    data, err = _fresh_report(ctx, _report(ctx, "gps_connectivity_report.json"), started_ns)
    if err:
        return err
    match = re.search(r"GPS_CONNECTIVITY_AUDIT\s+defects=(\d+)", output)
    if match and int(match.group(1)) != 0:
        return f"GPS connectivity audit reported {match.group(1)} defects"
    return None


def _validate_gps_live(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    match = re.search(r"GPS_VERIFY_SUMMARY\s+passed=(\d+)\s+failed=0\b", output)
    if not match or int(match.group(1)) <= 0:
        return "GPS_VERIFY_SUMMARY did not report passed>0 with failed=0"
    return None


def _validate_stream_live(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    if "STREAM_RESULT true" not in output:
        return "STREAM_RESULT did not report true"
    return None


def _validate_integrated_freeways(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    summary = None
    for line in output.splitlines():
        if line.startswith("INTEGRATED_SUMMARY "):
            try:
                summary = json.loads(line[len("INTEGRATED_SUMMARY "):])
            except ValueError as exc:
                return f"INTEGRATED_SUMMARY is not valid JSON: {exc}"
            break
    if not isinstance(summary, dict):
        return "missing INTEGRATED_SUMMARY JSON line"
    if summary.get("overall_pass") is not True:
        return "INTEGRATED_SUMMARY overall_pass is not true"
    if summary.get("generation") != PINNED_GENERATION or summary.get("generation_preserved") is not True:
        return "INTEGRATED_SUMMARY generation does not match the pinned generation"
    if summary.get("scene_sha256") != PINNED_SCENE_SHA256:
        return "INTEGRATED_SUMMARY scene_sha256 does not match the pinned wired scene"
    report_path = _report(ctx, "integrated_freeways_verification.json")
    data, err = _fresh_report(ctx, report_path, started_ns)
    if err:
        return err
    if data.get("overall_pass") is not True:
        return "integrated report overall_pass is not true"
    if data.get("generation") != PINNED_GENERATION or data.get("generation_preserved") is not True:
        return "integrated report generation does not match the pinned generation"
    if data.get("scene_sha256") != PINNED_SCENE_SHA256:
        return "integrated report scene_sha256 does not match the pinned wired scene"
    for key in ("auto_overpasses_pass", "auto_caps_pass"):
        if data.get(key) is not True:
            return f"integrated report {key} is not true"
    for key in ("va195_eb_drive", "va195_wb_drive", "i95_under_broad_drive"):
        item = data.get(key)
        if not isinstance(item, dict) or item.get("pass") is not True:
            return f"integrated report {key}.pass is not true"
    return None


def _validate_sheppard(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    report_path = _report(ctx, "sheppard_i195", "sheppard_i195_report.json")
    data, err = _fresh_report(ctx, report_path, started_ns)
    if err:
        return err
    if data.get("scene_sha256") != PINNED_SCENE_SHA256:
        return "Sheppard report scene_sha256 does not match the pinned wired scene"
    if data.get("generation") != PINNED_GENERATION:
        return "Sheppard report generation does not match the pinned generation"
    for key in ("drive_fwd", "drive_rev"):
        item = data.get(key)
        if not isinstance(item, dict) or item.get("ok") is not True:
            return f"Sheppard report {key}.ok is not true"
    if "SHEPPARD_I195_DONE" not in output:
        return "missing SHEPPARD_I195_DONE output"
    return None


def _validate_street_completion(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    data, err = _fresh_report(ctx, _report(ctx, "street_completion_report.json"), started_ns)
    if err:
        return err
    if data.get("exit_code") != 0:
        return f"street completion report exit_code {data.get('exit_code')} is not 0"
    if data.get("errors"):
        return "street completion report has errors: " + ", ".join(map(str, data.get("errors")))
    if str(data.get("scene", "")) != _wired_scene_godot(ctx):
        return "street completion report scene does not match the independent wired scene"
    acceptance = data.get("acceptance")
    if isinstance(acceptance, dict):
        failed = [key for key, value in acceptance.items() if value is not True]
        if failed:
            return "street completion acceptance failed: " + ", ".join(failed)
    return None


def _validate_monumental(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    match = re.search(r"FULL_CITY SUMMARY:\s*pass=(\d+)\s+fail=(\d+)", output)
    if not match or int(match.group(1)) <= 0 or int(match.group(2)) != 0:
        return "FULL_CITY SUMMARY did not report pass>0 with fail=0"
    return None


def _validate_wickham(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    match = re.search(r"FULL CITY WICKHAM AUDIT:\s*(\d+)\s+passed,\s*(\d+)\s+failed", output)
    if not match or int(match.group(1)) <= 0 or int(match.group(2)) != 0:
        return "FULL CITY WICKHAM AUDIT did not report passed>0 with failed=0"
    return None


def _validate_river(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    data, err = _fresh_report(ctx, _report(ctx, "river", "after_uncapped_metrics.json"), started_ns)
    if err:
        return err
    return None


def _validate_lighting(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    report_path = _report(ctx, "lighting", "benchmark_report.json")
    data, err = _fresh_report(ctx, report_path, started_ns)
    if err:
        return err
    if data.get("scene_sha256") != PINNED_SCENE_SHA256:
        return "lighting report scene_sha256 does not match the pinned wired scene"
    phases = data.get("phases")
    if not isinstance(phases, dict):
        return "lighting report has no phases"
    lighting_out = _report(ctx, "lighting").resolve()
    for label in ("baseline_day", "morning", "afternoon", "sunset", "night"):
        entry = phases.get(label)
        if not isinstance(entry, dict):
            return f"lighting report missing phase {label}"
        screenshot = Path(str(entry.get("screenshot", ""))).resolve()
        try:
            screenshot.relative_to(lighting_out)
        except ValueError:
            return f"lighting phase {label} screenshot is not in the isolated output"
        if not screenshot.is_file():
            return f"lighting phase {label} screenshot is missing"
    return None


def _validate_pause_combined(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    report_path = _report(ctx, "landmarks", "validation_report.json")
    data, err = _fresh_report(ctx, report_path, started_ns)
    if err:
        return err
    if data.get("scene_sha256") != PINNED_SCENE_SHA256:
        return "combined report scene_sha256 does not match the pinned wired scene"
    if data.get("generation") != PINNED_GENERATION:
        return "combined report generation does not match the pinned generation"
    passed = data.get("passed")
    failed = data.get("failed")
    if not isinstance(passed, int) or passed <= 0 or failed != 0:
        return f"combined report passed/failed invalid: {passed}/{failed}"
    checks = data.get("checks")
    if not isinstance(checks, list) or not checks:
        return "combined report has no checks"
    pause_checks = 0
    for check in checks:
        if not isinstance(check, dict) or check.get("pass") is not True:
            return "combined report has a failed check"
        if "pause" in str(check.get("msg", "")).lower():
            pause_checks += 1
    if pause_checks <= 0:
        return "combined report has no passing pause/resume checks"
    return None


def _validate_recovery(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    match = re.search(r"pilot recovery real-scene verification - (\d+) checks passed, 0 failed", output)
    if not match or int(match.group(1)) <= 0:
        return "recovery verification did not report checks passed with 0 failed"
    return None


def _save_report_path(ctx: Context, phase: str) -> Path:
    return _report(ctx, "save_validation", f"{phase}.json")


def _save_reports(ctx: Context) -> List[Path]:
    return [_save_report_path(ctx, phase) for phase in ("phase1", "phase2", "phase3")]


def _profile_isolation_problem(ctx: Context) -> Optional[str]:
    token = ctx.state.get("save_profile_token")
    if not isinstance(token, str) or len(token) < 8:
        return "save profile token is missing"
    raw_dir = ctx.state.get("save_validation_dir")
    if not isinstance(raw_dir, str) or not raw_dir:
        return "isolated save validation directory is missing"
    isolated_dir = Path(raw_dir).resolve()
    try:
        isolated_dir.relative_to(ctx.out.resolve())
    except ValueError:
        return f"isolated save validation directory is outside run output: {isolated_dir}"
    if "rtaa_validation_appdata" not in str(isolated_dir).lower():
        return f"isolated save validation directory name is not marked disposable: {isolated_dir}"
    real_appdata = os.environ.get("APPDATA")
    if real_appdata:
        try:
            isolated_dir.relative_to(Path(real_appdata).resolve())
            return f"isolated save validation directory is inside the real APPDATA: {isolated_dir}"
        except ValueError:
            pass
    real_local = os.environ.get("LOCALAPPDATA")
    if real_local:
        real_godot = (Path(real_local) / "Godot" / "app_userdata").resolve()
        try:
            isolated_dir.relative_to(real_godot)
            return f"isolated save validation directory is inside real Godot user data: {isolated_dir}"
        except ValueError:
            pass
    env = ctx.state.get("save_validation_env")
    if not isinstance(env, dict):
        return "isolated save validation environment is missing"
    for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "TEMP", "TMP"):
        value = env.get(key)
        if not isinstance(value, str) or not value:
            return f"isolated save validation environment is missing {key}"
        resolved = Path(value).resolve()
        try:
            resolved.relative_to(isolated_dir)
        except ValueError:
            return f"isolated save validation environment {key} is outside the disposable directory"
    if "rtaa_validation_appdata" not in str(Path(env["APPDATA"]).resolve()).lower():
        return "APPDATA for save validation does not point at the disposable validation directory"
    profile_uri = ctx.state.get("save_profile_uri")
    if not isinstance(profile_uri, str) or not profile_uri.startswith("user://pilot_saves/"):
        return f"disposable profile URI is not under user://pilot_saves/: {profile_uri}"
    filename = Path(profile_uri).name
    if not filename.startswith("game_disposable_validation_") or token not in filename:
        return f"profile URI is not unique and disposable: {profile_uri}"
    return None


def _prepare_save_validation(ctx: Context) -> None:
    token = uuid.uuid4().hex[:12]
    isolated_dir = (ctx.out / "isolated" / f"rtaa_validation_appdata_{token}").resolve()
    isolated_dir.mkdir(parents=True, exist_ok=True)
    for sub in ("config", "cache", "tmp"):
        (isolated_dir / sub).mkdir(parents=True, exist_ok=True)
    profile_filename = f"game_disposable_validation_{token}.cfg"
    profile_uri = f"user://pilot_saves/{profile_filename}"
    env = {
        "APPDATA": str(isolated_dir),
        "LOCALAPPDATA": str(isolated_dir),
        "XDG_DATA_HOME": str(isolated_dir),
        "XDG_CONFIG_HOME": str(isolated_dir / "config"),
        "XDG_CACHE_HOME": str(isolated_dir / "cache"),
        "TEMP": str(isolated_dir / "tmp"),
        "TMP": str(isolated_dir / "tmp"),
        "TMPDIR": str(isolated_dir / "tmp"),
    }
    ctx.state.update({
        "save_profile_token": token,
        "save_profile_filename": profile_filename,
        "save_profile_uri": profile_uri,
        "save_validation_dir": str(isolated_dir),
        "save_validation_env": env,
        "save_phase3_corrupted": False,
    })
    problem = _profile_isolation_problem(ctx)
    if problem:
        raise ProfileIsolationError(problem)
    scene_path = ctx.root / SCENE_REL
    if not scene_path.is_file():
        raise FileNotFoundError(str(scene_path))
    scene_hash = _sha256(scene_path)
    if scene_hash != PINNED_SCENE_SHA256:
        raise ValueError(
            f"cooked scene SHA-256 {scene_hash or 'missing'} does not match pinned wired scene {PINNED_SCENE_SHA256}"
        )
    gen = _scene_generation(scene_path)
    if gen != PINNED_GENERATION:
        raise ValueError(f"cooked scene generation {gen or 'missing'} does not match pinned {PINNED_GENERATION}")


def _save_command(ctx: Context, phase: str) -> Command:
    env = dict(ctx.state["save_validation_env"])  # type: ignore[arg-type]
    env.update({
        "RVA_VAL_PHASE": phase,
        "RVA_VAL_PROFILE": str(ctx.state["save_profile_uri"]),
        "RVA_VAL_RESULTS": _godot_path(_save_report_path(ctx, phase)),
    })
    return _headless(
        ctx,
        "verify_cooked_city_save_validation.gd",
        env=env,
        expect=[f"PHASE_SUMMARY[{phase}]"],
        label=f"save validation {phase}",
    )


def _before_save_validation_step(ctx: Context, index: int) -> None:
    if index != 2:
        return
    problem = _profile_isolation_problem(ctx)
    if problem:
        raise ProfileIsolationError(problem)
    isolated_dir = Path(str(ctx.state["save_validation_dir"])).resolve()
    filename = str(ctx.state["save_profile_filename"])
    matches = [path for path in isolated_dir.rglob(filename) if path.is_file()]
    if len(matches) != 1:
        raise RuntimeError(
            f"expected one disposable primary save {filename} in {isolated_dir}, found {len(matches)}"
        )
    primary = matches[0].resolve()
    try:
        primary.relative_to(isolated_dir)
    except ValueError as exc:
        raise ProfileIsolationError(f"primary save escaped the disposable directory: {primary}") from exc
    backup = primary.with_name(primary.name + ".bak")
    if not backup.is_file():
        raise RuntimeError(f"backup save is missing before phase3: {backup}")
    primary.write_text("[pilot\nstate=CORRUPT", encoding="utf-8")
    ctx.state["save_phase3_corrupted"] = True


def _validate_save_validation(ctx: Context, output: str, started_ns: int) -> Optional[str]:
    problem = _profile_isolation_problem(ctx)
    if problem:
        return problem
    if ctx.state.get("save_phase3_corrupted") is not True:
        return "phase3 corruption step did not run"
    for phase, expected in SAVE_PHASE_COUNTS.items():
        data, err = _fresh_report(ctx, _save_report_path(ctx, phase), started_ns)
        if err:
            return f"{phase}: {err}"
        if data.get("phase") != phase:
            return f"{phase}: report phase is {data.get('phase')}"
        if (data.get("passed") != expected or data.get("failed") != 0
                or data.get("total") != expected):
            return (
                f"{phase}: expected {expected}/{expected} passed with 0 failed, got "
                f"{data.get('passed')}/{data.get('total')} passed with {data.get('failed')} failed"
            )
        checks = data.get("checks")
        if not isinstance(checks, list):
            return f"{phase}: report has no checks list"
        statuses: Dict[str, str] = {}
        for check in checks:
            if not isinstance(check, dict):
                return f"{phase}: report check is not an object"
            test = str(check.get("test", ""))
            status = str(check.get("status", ""))
            statuses[test] = status
            if status != "PASS":
                return f"{phase}: check {test} has status {status}"
        missing = sorted(SAVE_REQUIRED_CHECKS[phase] - set(statuses))
        if missing:
            return f"{phase}: missing required checks: " + ", ".join(missing)
        for test in SAVE_REQUIRED_CHECKS[phase]:
            if statuses.get(test) != "PASS":
                return f"{phase}: required check {test} did not pass"
    isolated_dir = Path(str(ctx.state["save_validation_dir"])).resolve()
    filename = str(ctx.state["save_profile_filename"])
    matches = [path for path in isolated_dir.rglob(filename) if path.is_file()]
    if len(matches) != 1:
        return f"phase3: expected one recovered primary save in disposable directory, found {len(matches)}"
    primary = matches[0].resolve()
    if not primary.with_name(primary.name + ".bak").is_file():
        return "phase3: backup save is missing after recovery"
    try:
        text = primary.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return f"phase3: cannot read recovered primary save: {exc}"
    if text.startswith("[pilot\nstate=CORRUPT"):
        return "phase3: primary save was not restored from backup"
    return None


def _quick_specs() -> List[TestSpec]:
    python_tests = [
        "tests.test_godot_project_check",
        "tests.test_build_integrity_preflight",
        "tests.test_quality_gate",
        "tests.test_freeway_crossing_diagnostics",
        "tests.test_gps_graph_connectivity",
        "tests.test_benchmark_streaming",
    ]
    specs: List[TestSpec] = [
        TestSpec(
            id="quick.python_source",
            area="source",
            mode="quick",
            title="Python source and preflight unit tests",
            description="Runs the existing source-level Python suites for project check, build preflight, quality gate, freeway diagnostics, GPS graph and streaming report logic.",
            requires=[
                "tools/quality_gate.py", "tools/run_preflight.py", "tools/godot_project_check.py",
                *[name.replace(".", "/") + ".py" for name in python_tests],
            ],
            timeout=240,
            build=lambda ctx: [Command(
                args=[ctx.python, "-m", "unittest", *python_tests],
                cwd=ctx.root,
                expect=["OK"],
                forbid_regex=None,
                label="python source unittest",
            )],
        ),
        TestSpec(
            id="quick.godot_project_check",
            area="source",
            mode="quick",
            title="Godot project reference check",
            description="Runs tools/godot_project_check.py to confirm committed Godot references resolve.",
            requires=["tools/godot_project_check.py", "godot/station_trial/project.godot"],
            timeout=120,
            build=lambda ctx: [_python_script(ctx, "tools/godot_project_check.py",
                                              ["--report", str(_report(ctx, "godot-project-check.json"))],
                                              expect=["PASS:"], forbid=None)],
        ),
        TestSpec(
            id="quick.gps_router",
            area="gps",
            mode="quick",
            title="GPS router fixture suite",
            description="Headless deterministic GPS router and navigator fixtures.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_gps_router.gd"],
            timeout=120,
            build=lambda ctx: [_headless(ctx, "test_gps_router.gd",
                                         expect=["GPS_ROUTER_FIXTURE_SUMMARY"])],
        ),
        TestSpec(
            id="quick.save_integrity",
            area="save",
            mode="quick",
            title="Save integrity regression suite",
            description="Headless save-integrity fixtures; each case uses temporary user:// folders.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_pilot_save_integrity.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "test_pilot_save_integrity.gd",
                                         expect=["SUMMARY: 53/53 passed (0 failed)"])],
        ),
        TestSpec(
            id="quick.recovery_fixtures",
            area="save",
            mode="quick",
            title="Recovery fixture suite",
            description="Headless deterministic recovery fixtures with isolated user data.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_pilot_recovery.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "test_pilot_recovery.gd",
                                         expect=["PASS: pilot recovery fixtures"])],
        ),
        TestSpec(
            id="quick.river_lighting",
            area="river",
            mode="quick",
            title="River day/night lighting check",
            description="Headless deterministic river illumination regression check.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_river_day_night.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "test_river_day_night.gd",
                                         expect=["RIVER_DAY_NIGHT_CHECK PASS"])],
        ),
        TestSpec(
            id="quick.day_night_cycle",
            area="lighting",
            mode="quick",
            title="Day/night cycle regression suite",
            description="Headless deterministic day/night cycle tests.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_day_night_cycle.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "test_day_night_cycle.gd",
                                         expect=["DAY_NIGHT_TESTS_PASSED checks=all"])],
        ),
        TestSpec(
            id="quick.day_night_audio",
            area="lighting",
            mode="quick",
            title="Day/night audio integration suite",
            description="Headless deterministic day/night audio integration tests.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/verify_day_night_audio_integration.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "verify_day_night_audio_integration.gd",
                                         expect=["14 checks, 0 failures"])],
        ),
        TestSpec(
            id="quick.streaming_priority",
            area="streaming",
            mode="quick",
            title="Streaming priority policy tests",
            description="Headless deterministic streaming priority, dependency and hysteresis tests.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/test_streaming_priority.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "test_streaming_priority.gd",
                                         expect=["PASS: streaming priority, dependency and hysteresis policy"])],
        ),
        TestSpec(
            id="quick.pause_controller",
            area="pause",
            mode="quick",
            title="Pause controller regression suite",
            description="Headless deterministic pause controller regression tests.",
            requires=["godot", "godot/station_trial/project.godot",
                      "godot/station_trial/tools/verify_pause_controller.gd"],
            timeout=180,
            build=lambda ctx: [_headless(ctx, "verify_pause_controller.gd",
                                         expect=["PASS: pause controller deterministic regression checks"])],
        ),
    ]
    return specs


def _full_specs() -> List[TestSpec]:
    project_requires = ["godot", "godot/station_trial/project.godot", SCENE_REL]
    preflight_requires = ["Play-Richmond-UA3.cmd",
        "tools/run_preflight.py", "tools/quality_gate.py", "tools/run_task.py",
        "tools/godot_project_check.py", "tools/road_network_validate.py",
        "godot/station_trial/tools/export_road_chunk_collisions.gd",
        "tests/test_quality_gate.py", "integration.json",
        "data/richmond_free_drive.json", SCENE_REL, GPS_GRAPH_REL,
        "Play-The-Pilot-Alpha.cmd", "Play-The-Pilot-RC.cmd",
        "Run Richmond Development.cmd", "Run RVA Codex.cmd",
    ]
    live_requires = lambda script, extra=(): [
        *project_requires, "wired", f"godot/station_trial/tools/{script}", *extra,
    ]
    specs: List[TestSpec] = [
        TestSpec(
            id="full.preflight",
            mode="full",
            area="preflight",
            title="Build-integrity preflight",
            description="Runs the fixed tools/run_preflight.py against the local checkout; validates launchers, local generated assets and pinned build fingerprints.",
            requires=preflight_requires,
            timeout=300,
            reports=lambda ctx: [_report(ctx, "preflight", "preflight-validate.json")],
            build=lambda ctx: [Command(
                args=[ctx.python, str(ROOT / "tools" / "run_preflight.py"),
                      "--root", str(ctx.root), "--out", str(_report(ctx, "preflight"))],
                cwd=ctx.root,
                expect=["PREF LIGHT: ok"],
                forbid_regex=None,
                label="run preflight",
            )],
            validate=_validate_preflight,
        ),
        TestSpec(
            id="full.gps_connectivity",
            mode="full",
            area="gps",
            title="GPS connectivity audit",
            description="Runs tools/audit_gps_connectivity.py against the cooked scene, GPS graph and raw roads.",
            requires=["tools/audit_gps_connectivity.py", SCENE_REL, GPS_GRAPH_REL, RAW_ROADS_REL],
            timeout=300,
            reports=lambda ctx: [_report(ctx, "gps_connectivity_report.json")],
            build=lambda ctx: [_python_script(ctx, "tools/audit_gps_connectivity.py", [
                "--graph", str(ctx.root / GPS_GRAPH_REL),
                "--scene", str(ctx.root / SCENE_REL),
                "--raw-roads", str(ctx.root / RAW_ROADS_REL),
                "--out", str(_report(ctx, "gps_connectivity_report.json")),
                "--fail-on-defects",
            ], expect=["GPS_CONNECTIVITY_AUDIT"], forbid=None)],
            validate=_validate_gps_connectivity,
        ),
        TestSpec(
            id="full.wired_scene",
            mode="full",
            area="preflight",
            title="Independent wired cooked scene preparation",
            description="Copies the cooked scene, wires freeway corridors into the copy and verifies the pinned SHA-256 and generation. All live verifiers use this copy.",
            requires=[*project_requires, "godot/station_trial/tools/wire_freeway_corridors.gd"],
            timeout=300,
            prepare=_prepare_wired_scene,
            build=lambda ctx: [_wire_command(ctx)],
            validate=_validate_wired_scene,
        ),
        TestSpec(
            id="full.gps_live",
            mode="full",
            area="gps",
            title="Live GPS navigation verification",
            description="Runs verify_gps_navigation.gd on the independent wired cooked scene and pinned GPS graph (needs a display and GPU).",
            requires=live_requires("verify_gps_navigation.gd", [GPS_GRAPH_REL]),
            depends_on=["full.wired_scene"],
            timeout=600,
            requires_gpu=True,
            build=lambda ctx: [_display(ctx, "verify_gps_navigation.gd", env=_live_env(ctx),
                                        expect=["GPS_VERIFY_SUMMARY"], label="verify GPS navigation")],
            validate=_validate_gps_live,
        ),
        TestSpec(
            id="full.streaming_live",
            mode="full",
            area="streaming",
            title="Live streaming cell transitions",
            description="Runs verify_alpha_stream.gd on the independent wired cooked scene (needs a display and GPU).",
            requires=live_requires("verify_alpha_stream.gd"),
            depends_on=["full.wired_scene"],
            timeout=600,
            requires_gpu=True,
            build=lambda ctx: [_display(ctx, "verify_alpha_stream.gd", env=_live_env(ctx),
                                        expect=["STREAM_RESULT true"], label="verify alpha streaming")],
            validate=_validate_stream_live,
        ),
        TestSpec(
            id="full.freeways_live",
            mode="full",
            area="freeways",
            title="Integrated freeway verification",
            description="Runs verify_integrated_freeways.gd against the independent wired cooked scene and checks a fresh report and the INTEGRATED_SUMMARY line.",
            requires=live_requires("verify_integrated_freeways.gd"),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "integrated_freeways_verification.json")],
            build=lambda ctx: [_display(
                ctx, "verify_integrated_freeways.gd",
                extra=["--", _wired_scene_godot(ctx)],
                env=_live_env(ctx, {
                    "RVA_INTEGRATED_FREEWAYS_REPORT": _godot_path(_report(ctx, "integrated_freeways_verification.json")),
                }),
                expect=["INTEGRATED_SUMMARY", "INTEGRATED_VERIFY_DONE"],
                label="verify integrated freeways",
            )],
            validate=_validate_integrated_freeways,
        ),
        TestSpec(
            id="full.freeways_sheppard",
            mode="full",
            area="freeways",
            title="Sheppard I-195 underpass traversal verification",
            description="Runs verify_sheppard_i195_underpass.gd on the independent wired cooked scene, writes an isolated report and requires both traversal .ok values.",
            requires=live_requires("verify_sheppard_i195_underpass.gd"),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "sheppard_i195", "sheppard_i195_report.json")],
            build=lambda ctx: [_display(
                ctx, "verify_sheppard_i195_underpass.gd",
                env=_live_env(ctx, {
                    "SHEPPARD_OUT": _godot_path(_report(ctx, "sheppard_i195")),
                }),
                expect=["SHEPPARD_I195_DONE"],
                label="verify Sheppard I-195 underpass",
            )],
            validate=_validate_sheppard,
        ),
        TestSpec(
            id="full.freeways_street_completion",
            mode="full",
            area="freeways",
            title="Street completion on independent wired scene",
            description="Runs verify_street_completion.gd against the independent wired cooked scene with explicit validation inputs and an isolated report.",
            requires=live_requires("verify_street_completion.gd", [STREET_INPUTS_REL]),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "street_completion_report.json")],
            build=lambda ctx: [_display(
                ctx, "verify_street_completion.gd",
                env=_live_env(ctx, {
                    "RVA_COMPLETION_INPUTS": _godot_path(ctx.root / STREET_INPUTS_REL),
                    "RVA_COMPLETION_REPORT": _godot_path(_report(ctx, "street_completion_report.json")),
                }),
                expect=["PASS: street completion validation"],
                label="verify street completion",
            )],
            validate=_validate_street_completion,
        ),
        TestSpec(
            id="full.landmarks_monumental",
            mode="full",
            area="landmarks",
            title="Monumental Church full-city verification",
            description="Runs verify_monumental_full_city.gd on the independent wired cooked city (needs a display and GPU).",
            requires=live_requires("verify_monumental_full_city.gd"),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            build=lambda ctx: [_display(
                ctx, "verify_monumental_full_city.gd",
                env=_live_env(ctx, {"RVA_MONUMENTAL_OUT_DIR": _godot_path(_report(ctx, "monumental"))}),
                expect=["FULL_CITY SUMMARY"], label="verify Monumental Church",
            )],
            validate=_validate_monumental,
        ),
        TestSpec(
            id="full.landmarks_wickham",
            mode="full",
            area="landmarks",
            title="Wickham House full-city verification",
            description="Runs verify_wickham_full_city.gd on the independent wired cooked city (needs a display and GPU).",
            requires=live_requires("verify_wickham_full_city.gd"),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            build=lambda ctx: [_display(
                ctx, "verify_wickham_full_city.gd",
                env=_live_env(ctx, {"RVA_WICKHAM_OUT_DIR": _godot_path(_report(ctx, "wickham"))}),
                expect=["FULL CITY WICKHAM AUDIT"], label="verify Wickham House",
            )],
            validate=_validate_wickham,
        ),
        TestSpec(
            id="full.river_live",
            mode="full",
            area="river",
            title="Unified James River and rapids verification",
            description="Runs verify_unified_river_deep.gd in after mode on the independent wired cooked scene and writes metrics/captures to the isolated run folder (needs a display and GPU).",
            requires=live_requires("verify_unified_river_deep.gd"),
            depends_on=["full.wired_scene"],
            timeout=1200,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "river", "after_uncapped_metrics.json")],
            build=lambda ctx: [_display(
                ctx, "verify_unified_river_deep.gd",
                extra=["--", "after", _godot_path(_report(ctx, "river"))],
                env=_live_env(ctx),
                expect=["FLYOVER_36S_DONE", "TOD_CAPTURED", "KAYAK_AUDIT", "BOUNDARY", "BRIDGE_COLLISION"],
                label="verify unified river",
            )],
            validate=_validate_river,
        ),
        TestSpec(
            id="full.lighting_live",
            mode="full",
            area="lighting",
            title="Live day/night lighting captures",
            description="Runs capture_day_night.gd on the independent wired cooked city and checks the fresh report, five phases and isolated screenshots (needs a display and GPU).",
            requires=live_requires("capture_day_night.gd"),
            depends_on=["full.wired_scene"],
            timeout=900,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "lighting", "benchmark_report.json")],
            build=lambda ctx: [_display(
                ctx, "capture_day_night.gd",
                env=_live_env(ctx, {"RVA_DN_OUT_DIR": _godot_path(_report(ctx, "lighting"))}),
                expect=["CAPTURED baseline_day", "CAPTURED morning", "CAPTURED afternoon",
                        "CAPTURED sunset", "CAPTURED night", "CAPTURE_DONE"],
                label="capture day night",
            )],
            validate=_validate_lighting,
        ),
        TestSpec(
            id="full.pause_live",
            mode="full",
            area="pause",
            title="Live pause/resume and combined landmark verification",
            description="Runs verify_combined_river_landmarks.gd on the independent wired cooked scene and checks the fresh report including pause/resume checks (needs a display and GPU).",
            requires=live_requires("verify_combined_river_landmarks.gd"),
            depends_on=["full.wired_scene"],
            timeout=1200,
            requires_gpu=True,
            reports=lambda ctx: [_report(ctx, "landmarks", "validation_report.json")],
            build=lambda ctx: [_display(
                ctx, "verify_combined_river_landmarks.gd",
                env=_live_env(ctx, {"RVA_LANDMARKS_OUT_DIR": _godot_path(_report(ctx, "landmarks"))}),
                expect=["COMBINED RIVER LANDMARKS VALIDATION", "REPORT:"],
                label="verify combined landmarks and pause",
            )],
            validate=_validate_pause_combined,
        ),
        TestSpec(
            id="full.save_recovery_live",
            mode="full",
            area="save",
            title="Live cooked-city recovery verification",
            description="Runs verify_pilot_recovery.gd on the independent wired cooked scene with isolated user data.",
            requires=live_requires("verify_pilot_recovery.gd"),
            depends_on=["full.wired_scene"],
            timeout=600,
            build=lambda ctx: [_headless(ctx, "verify_pilot_recovery.gd", env=_live_env(ctx),
                                         expect=["pilot recovery real-scene verification -"],
                                         label="verify real-scene recovery")],
            validate=_validate_recovery,
        ),
        TestSpec(
            id="full.cooked_city_save_validation",
            mode="full",
            area="save",
            title="Three-process cooked-city save validation",
            description="Runs verify_cooked_city_save_validation.gd in three separate Godot processes with a unique disposable profile and isolated user:// directory. Verifies 26/17/14 phase results, fresh reports, restart persistence, backup recovery and duplicate reward prevention.",
            requires=[*project_requires, "godot/station_trial/pilot_start.tscn",
                      "godot/station_trial/tools/verify_cooked_city_save_validation.gd"],
            timeout=1500,
            prepare=_prepare_save_validation,
            reports=_save_reports,
            before_command=_before_save_validation_step,
            build=lambda ctx: [_save_command(ctx, "phase1"), _save_command(ctx, "phase2"), _save_command(ctx, "phase3")],
            validate=_validate_save_validation,
        ),
    ]
    return specs


def specs_for_mode(mode: str) -> List[TestSpec]:
    if mode == "quick":
        return _quick_specs()
    if mode == "full":
        return _full_specs()
    raise ValueError(f"unknown mode: {mode}")


def _init_isolation(out: Path) -> Path:
    isolated = out / "isolated"
    for name in ("user", "local", "config", "cache", "tmp"):
        (isolated / name).mkdir(parents=True, exist_ok=True)
    for name in ("logs", "reports", "work"):
        (out / name).mkdir(parents=True, exist_ok=True)
    return isolated


def _command_summary(cmd: Command) -> Dict[str, object]:
    return {
        "label": cmd.label,
        "command": [Path(cmd.args[0]).name if cmd.args else "", *map(str, cmd.args[1:])],
        "expect": list(cmd.expect),
    }


def _run_command(ctx: Context, cmd: Command, log_handle, timeout: float) -> Dict[str, object]:
    started = time.monotonic()
    log_handle.write(f"\n=== {cmd.label} ===\n")
    log_handle.write("COMMAND: " + " ".join(str(arg) for arg in cmd.args) + "\n")
    log_handle.write(f"CWD: {cmd.cwd}\n")
    env = _child_env(ctx, cmd.env)
    for key in sorted(cmd.env):
        log_handle.write(f"ENV {key}={cmd.env[key]}\n")
    log_handle.flush()
    try:
        proc = subprocess.run(
            [str(arg) for arg in cmd.args],
            cwd=str(cmd.cwd),
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        output = _as_text(exc.stdout) + _as_text(exc.stderr)
        if output:
            log_handle.write(output)
            if not output.endswith("\n"):
                log_handle.write("\n")
        seconds = round(time.monotonic() - started, 2)
        log_handle.write(f"\nTIMEOUT after {timeout:.1f}s\n")
        log_handle.flush()
        return {"ok": False, "exit_code": None, "seconds": seconds,
                "reason": f"timeout after {timeout:.1f}s", "label": cmd.label,
                "output": output}
    except OSError as exc:
        seconds = round(time.monotonic() - started, 2)
        log_handle.write(f"\nCOMMAND_START_ERROR: {exc}\n")
        log_handle.flush()
        return {"ok": False, "exit_code": None, "seconds": seconds,
                "reason": f"command failed to start: {exc}", "label": cmd.label, "output": ""}

    output = _as_text(proc.stdout) + _as_text(proc.stderr)
    if output:
        log_handle.write(output)
        if not output.endswith("\n"):
            log_handle.write("\n")
    seconds = round(time.monotonic() - started, 2)
    ok = proc.returncode == 0
    reason = ""
    blocked = False
    if not ok:
        reason = f"exit code {proc.returncode}"
        if cmd.requires_gpu and GPU_UNAVAILABLE_RE.search(output):
            blocked = True
            reason = "GPU or display unavailable"
    if ok and cmd.expect:
        missing = [marker for marker in cmd.expect if marker not in output]
        if missing:
            ok = False
            reason = "missing expected output: " + ", ".join(missing)
    if ok and cmd.forbid_regex:
        match = re.search(cmd.forbid_regex, output, re.MULTILINE)
        if match:
            ok = False
            reason = "forbidden output: " + match.group(0).strip()
    label = "BLOCKED" if blocked else ("PASS" if ok else "FAIL")
    log_handle.write(f"EXIT: {proc.returncode} | {label}"
                     + (f" | {reason}" if reason else "") + f" | {seconds}s\n")
    log_handle.flush()
    result = {"ok": ok, "exit_code": proc.returncode, "seconds": seconds,
              "reason": reason, "label": cmd.label, "output": output}
    if blocked:
        result["blocked"] = True
    return result


def _record_log(log_path: Path, text: str) -> None:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    log_path.write_text(text, encoding="utf-8")


def _spec_signature(spec: TestSpec) -> str:
    payload = {
        "id": spec.id,
        "mode": spec.mode,
        "requires": spec.requires,
        "depends_on": spec.depends_on,
        "timeout": spec.timeout,
    }
    return hashlib.sha256(json.dumps(payload, sort_keys=True).encode("utf-8")).hexdigest()[:16]


def _base_record(spec: TestSpec, log_name: str) -> Dict[str, object]:
    return {
        "id": spec.id,
        "area": spec.area,
        "mode": spec.mode,
        "title": spec.title,
        "status": "BLOCKED",
        "reason": "",
        "exit_code": None,
        "duration_seconds": 0.0,
        "timeout_seconds": spec.timeout,
        "log": log_name,
        "requires": list(spec.requires),
        "missing_prerequisites": [],
        "steps": [],
        "signature": _spec_signature(spec),
        "resumed": False,
        "started_at": _now(),
        "finished_at": None,
    }


def _gpu_unavailable_problem() -> Optional[str]:
    if os.environ.get("RVA_ACCEPTANCE_NO_GPU") == "1":
        return "GPU access disabled by RVA_ACCEPTANCE_NO_GPU"
    if sys.platform not in ("win32", "darwin"):
        if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
            return "display unavailable (no DISPLAY or WAYLAND_DISPLAY)"
    return None


def _run_test(ctx: Context, spec: TestSpec, prior: Optional[Dict[str, Dict[str, object]]] = None) -> Dict[str, object]:
    log_name = f"logs/{spec.id}.log"
    log_path = ctx.out / log_name
    record = _base_record(spec, log_name)
    missing = _missing_prerequisites(ctx, spec)
    dep_problems: List[str] = []
    for dep in spec.depends_on:
        status = str((prior or {}).get(dep, {}).get("status", "")) if prior else ""
        if status != "PASS":
            dep_problems.append(f"dependency {dep} status is {status or 'not run'}")
    if missing or dep_problems:
        parts: List[str] = []
        if missing:
            parts.append("missing prerequisite: " + ", ".join(missing))
        parts.extend(dep_problems)
        reason = "; ".join(parts)
        record.update({
            "status": "BLOCKED",
            "reason": reason,
            "missing_prerequisites": missing,
            "finished_at": _now(),
        })
        _record_log(log_path, "BLOCKED: " + reason + "\n"
                    + "\n".join(f"  - {item}" for item in missing) + ("\n" if missing else ""))
        return record

    started = time.monotonic()
    if spec.prepare is not None:
        try:
            spec.prepare(ctx)
        except ProfileIsolationError as exc:
            reason = f"profile isolation check failed before launch: {exc}"
            record.update({
                "status": "BLOCKED",
                "reason": reason,
                "duration_seconds": round(time.monotonic() - started, 2),
                "finished_at": _now(),
            })
            _record_log(log_path, f"BLOCKED: {reason}\n")
            return record
        except Exception as exc:  # noqa: BLE001 - keep the failure in the record
            record.update({
                "status": "FAIL",
                "reason": f"setup failed: {type(exc).__name__}: {exc}",
                "duration_seconds": round(time.monotonic() - started, 2),
                "finished_at": _now(),
            })
            _record_log(log_path, f"FAIL: setup failed: {type(exc).__name__}: {exc}\n")
            return record

    try:
        commands = spec.build(ctx)
    except Exception as exc:  # noqa: BLE001
        record.update({
            "status": "FAIL",
            "reason": f"command build failed: {type(exc).__name__}: {exc}",
            "duration_seconds": round(time.monotonic() - started, 2),
            "finished_at": _now(),
        })
        _record_log(log_path, f"FAIL: command build failed: {type(exc).__name__}: {exc}\n")
        return record
    if not commands:
        record.update({
            "status": "FAIL",
            "reason": "no commands defined",
            "duration_seconds": round(time.monotonic() - started, 2),
            "finished_at": _now(),
        })
        _record_log(log_path, "FAIL: no commands defined\n")
        return record

    if spec.requires_gpu:
        gpu_problem = _gpu_unavailable_problem()
        if gpu_problem:
            record.update({
                "status": "BLOCKED",
                "reason": gpu_problem,
                "duration_seconds": round(time.monotonic() - started, 2),
                "finished_at": _now(),
            })
            _record_log(log_path, f"BLOCKED: {gpu_problem}\n")
            return record

    report_paths: List[Path] = []
    if spec.reports is not None:
        try:
            report_paths = [path.resolve() for path in spec.reports(ctx)]
            out_resolved = ctx.out.resolve()
            assets = (ctx.root / PROJECT_REL / "assets").resolve()
            for path in report_paths:
                path.relative_to(out_resolved)
                try:
                    path.relative_to(assets)
                    raise ValueError(f"report path is inside shared assets: {path}")
                except ValueError as exc:
                    if str(exc).startswith("report path is inside shared assets"):
                        raise
                if path.exists():
                    path.unlink()
                if path.exists():
                    raise OSError(f"could not remove stale report: {path}")
        except Exception as exc:  # noqa: BLE001
            record.update({
                "status": "FAIL",
                "reason": f"report setup failed: {type(exc).__name__}: {exc}",
                "duration_seconds": round(time.monotonic() - started, 2),
                "finished_at": _now(),
            })
            _record_log(log_path, f"FAIL: report setup failed: {type(exc).__name__}: {exc}\n")
            return record

    started_ns = time.time_ns()
    deadline = started + float(spec.timeout)
    steps: List[Dict[str, object]] = []
    last_exit: Optional[int] = None
    failure_reason = ""
    blocked_reason = ""
    combined_output: List[str] = []
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("w", encoding="utf-8", newline="\n") as log_handle:
        log_handle.write(f"TEST: {spec.id} ({spec.area}) — {spec.title}\n")
        for index, cmd in enumerate(commands):
            if spec.before_command is not None:
                try:
                    spec.before_command(ctx, index)
                except ProfileIsolationError as exc:
                    blocked_reason = f"profile isolation check failed before launch: {exc}"
                    log_handle.write(f"\nBLOCKED: {blocked_reason}\n")
                    break
                except Exception as exc:  # noqa: BLE001
                    failure_reason = f"before-command step failed: {type(exc).__name__}: {exc}"
                    log_handle.write(f"\nFAIL: {failure_reason}\n")
                    break
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                failure_reason = f"timeout after {spec.timeout}s"
                steps.append({"label": cmd.label, "ok": False, "exit_code": None,
                              "seconds": 0.0, "reason": failure_reason, "output": ""})
                log_handle.write(f"\nTIMEOUT: test budget {spec.timeout}s exceeded before {cmd.label}\n")
                break
            result = _run_command(ctx, cmd, log_handle, remaining)
            combined_output.append(str(result.get("output", "")))
            steps.append(result)
            last_exit = result.get("exit_code")  # type: ignore[assignment]
            if result.get("blocked"):
                blocked_reason = str(result.get("reason", "GPU or display unavailable"))
                break
            if not result["ok"]:
                failure_reason = str(result["reason"])
                break
        if not failure_reason and not blocked_reason and spec.validate is not None:
            try:
                validation_error = spec.validate(ctx, "\n".join(combined_output), started_ns)
            except Exception as exc:  # noqa: BLE001
                validation_error = f"validation error: {type(exc).__name__}: {exc}"
            if validation_error:
                failure_reason = validation_error
                log_handle.write(f"\nVALIDATION FAILED: {validation_error}\n")
            else:
                log_handle.write("\nVALIDATION: PASS\n")
        log_handle.flush()

    duration = round(time.monotonic() - started, 2)
    if blocked_reason:
        status = "BLOCKED"
        final_reason = blocked_reason
    elif failure_reason:
        status = "FAIL"
        final_reason = failure_reason
    else:
        status = "PASS"
        final_reason = "all checks passed"
    record.update({
        "status": status,
        "reason": final_reason,
        "exit_code": last_exit,
        "duration_seconds": duration,
        "steps": [_command_summary(cmd) | {"ok": step["ok"], "exit_code": step["exit_code"],
                                           "seconds": step["seconds"], "reason": step["reason"]}
                  for cmd, step in zip(commands, steps)],
        "finished_at": _now(),
    })
    return record


def _asset_paths(ctx: Context) -> Dict[str, Path]:
    paths: Dict[str, Path] = {}
    for key in PINNED_ASSET_KEYS:
        paths[key] = ctx.root / PROJECT_REL / key
    paths["scene_override"] = ctx.scene_source
    return paths


def _asset_snapshot(ctx: Context) -> Dict[str, Optional[str]]:
    return {name: _sha256(path) for name, path in _asset_paths(ctx).items()}


def _asset_integrity(ctx: Context, before: Dict[str, Optional[str]]) -> Dict[str, object]:
    paths = _asset_paths(ctx)
    rows: Dict[str, object] = {}
    ok = True
    for name, path in paths.items():
        old = before.get(name)
        new = _sha256(path)
        if old is None and new is None:
            continue
        same = old == new
        ok = ok and same
        rows[name] = {"path": str(path), "before": old, "after": new, "unchanged": same}
    return {"ok": ok, "files": rows}


def _overall_status(records: List[Dict[str, object]]) -> str:
    if any(record["status"] == "FAIL" for record in records):
        return "FAIL"
    if any(record["status"] == "BLOCKED" for record in records):
        return "BLOCKED"
    return "PASS"


def _exit_code(status: str) -> int:
    return {"PASS": 0, "FAIL": 1, "BLOCKED": 2}.get(status, 1)


def _counts(records: List[Dict[str, object]]) -> Dict[str, int]:
    return {status: sum(1 for record in records if record["status"] == status)
            for status in ("PASS", "FAIL", "BLOCKED")}


def _summary_payload(mode: str, ctx: Context, records: List[Dict[str, object]],
                     integrity: Dict[str, object], started_at: str) -> Dict[str, object]:
    status = _overall_status(records)
    commit = ""
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ctx.root,
                                         text=True, stderr=subprocess.DEVNULL, timeout=15).strip()
    except (OSError, subprocess.SubprocessError):
        commit = ""
    return {
        "schema": SCHEMA,
        "mode": mode,
        "overall_status": status,
        "counts": _counts(records),
        "started_at": started_at,
        "updated_at": _now(),
        "root": str(ctx.root),
        "commit": commit,
        "godot": str(ctx.godot) if ctx.godot else None,
        "scene_source": str(ctx.scene_source),
        "pins": {
            "scene_sha256": PINNED_SCENE_SHA256,
            "unwired_scene_sha256": PINNED_UNWIRED_SCENE_SHA256,
            "generation": PINNED_GENERATION,
            "gps_sha256": PINNED_GPS_SHA256,
            "gps_generation_hash": PINNED_GPS_GENERATION_HASH,
        },
        "prerequisites": {
            "godot": bool(ctx.godot and ctx.godot.is_file()),
            "cooked_scene": (ctx.root / SCENE_REL).is_file(),
            "scene_source": ctx.scene_source.is_file(),
            "gps_graph": (ctx.root / GPS_GRAPH_REL).is_file(),
            "raw_roads": (ctx.root / RAW_ROADS_REL).is_file(),
            "street_completion_inputs": (ctx.root / STREET_INPUTS_REL).is_file(),
            "cooked_city_save_validation_harness": (
                ctx.root / PROJECT_REL / "tools" / "verify_cooked_city_save_validation.gd"
            ).is_file(),
            "display_gpu_note": "full live Godot tests need a display and GPU; missing assets or tools are BLOCKED before launch",
        },
        "isolation": {
            "user_data": str(ctx.isolated / "user"),
            "local_data": str(ctx.isolated / "local"),
            "config": str(ctx.isolated / "config"),
            "cache": str(ctx.isolated / "cache"),
            "temp": str(ctx.isolated / "tmp"),
            "real_user_save_data_used": False,
        },
        "asset_integrity": integrity,
        "tests": [{
            "id": record["id"],
            "area": record["area"],
            "title": record["title"],
            "status": record["status"],
            "reason": record["reason"],
            "exit_code": record.get("exit_code"),
            "duration_seconds": record.get("duration_seconds"),
            "timeout_seconds": record.get("timeout_seconds"),
            "log": record.get("log"),
            "resumed": bool(record.get("resumed")),
            "missing_prerequisites": list(record.get("missing_prerequisites", [])),
        } for record in records],
    }


def _markdown_summary(payload: Dict[str, object]) -> str:
    counts = payload["counts"]  # type: ignore[index]
    lines = [
        f"# The Pilot Day One Acceptance — {payload['mode']}",
        "",
        f"- Overall: **{payload['overall_status']}**",
        f"- Counts: PASS {counts['PASS']}, FAIL {counts['FAIL']}, BLOCKED {counts['BLOCKED']}",  # type: ignore[index]
        f"- Root: `{payload['root']}`",
        f"- Commit: `{payload['commit'] or 'unknown'}`",
        f"- Godot: `{payload['godot'] or 'not found'}`",
        f"- Scene source: `{payload['scene_source']}`",
        f"- Pinned scene SHA-256: `{payload['pins']['scene_sha256']}`",  # type: ignore[index]
        f"- Pinned generation: `{payload['pins']['generation']}`",  # type: ignore[index]
        f"- Source asset integrity: {'OK (unchanged)' if payload['asset_integrity']['ok'] else 'FAIL (source asset changed)'}",  # type: ignore[index]
        f"- Save isolation: `{payload['isolation']['user_data']}` (real user save data is not used)",  # type: ignore[index]
        "",
        "| Test | Area | Status | Reason | Log |",
        "| --- | --- | --- | --- | --- |",
    ]
    for row in payload["tests"]:  # type: ignore[assignment]
        reason = str(row["reason"]).replace("|", "\\|")
        lines.append(f"| `{row['id']}` | {row['area']} | **{row['status']}** | {reason} | `{row['log']}` |")
    lines.append("")
    return "\n".join(lines)


def _write_outputs(out: Path, mode: str, records: Dict[str, Dict[str, object]],
                   payload: Dict[str, object]) -> None:
    _atomic_json(out / "results.json", {
        "schema": SCHEMA,
        "mode": mode,
        "updated_at": _now(),
        "tests": records,
    })
    _atomic_json(out / "summary.json", payload)
    (out / "summary.md").write_text(_markdown_summary(payload), encoding="utf-8")


def _load_results(path: Path, mode: str) -> Dict[str, Dict[str, object]]:
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if data.get("schema") != SCHEMA or data.get("mode") != mode:
        return {}
    tests = data.get("tests")
    return tests if isinstance(tests, dict) else {}


def _resolve_out(raw: Optional[str], root: Path, mode: str) -> Path:
    out = Path(raw).resolve() if raw else (root / "outputs" / "day-one-acceptance" / mode).resolve()
    assets = (root / "godot" / "station_trial" / "assets").resolve()
    try:
        out.relative_to(assets)
    except ValueError:
        return out
    raise ValueError(f"refusing to use an output folder inside shared Godot assets: {out}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=("quick", "full"), default="quick",
                        help="quick: source/headless tests; full: live cooked-city checks")
    parser.add_argument("--root", type=Path, help="Project root (default: repository root)")
    parser.add_argument("--out", type=Path, help="Run output folder (default: outputs/day-one-acceptance/<mode>)")
    parser.add_argument("--godot", help="Path to the Godot 4.7 console executable")
    parser.add_argument("--scene", type=Path,
                        help=f"Independent cooked scene source for copy-based tests (default: {SCENE_REL})")
    parser.add_argument("--only", action="append", default=[], help="Run only this test id (repeatable)")
    parser.add_argument("--rerun", action="store_true", help="Rerun tests that already passed")
    parser.add_argument("--fresh", action="store_true", help="Discard saved results before running")
    parser.add_argument("--list", action="store_true", help="List the tests for this mode and exit")
    return parser


def _expand_selection(specs: List[TestSpec], wanted: set[str]) -> List[TestSpec]:
    by_id = {spec.id: spec for spec in specs}
    required_ids = set(wanted)
    changed = True
    while changed:
        changed = False
        for test_id in list(required_ids):
            spec = by_id.get(test_id)
            if spec is None:
                continue
            for dep in spec.depends_on:
                if dep not in required_ids:
                    required_ids.add(dep)
                    changed = True
    return [spec for spec in specs if spec.id in required_ids]


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    root = args.root.resolve() if args.root else ROOT.resolve()
    if args.list:
        for spec in specs_for_mode(args.mode):
            print(f"{spec.id}\t{spec.area}\t{spec.title}")
        return 0
    try:
        out = _resolve_out(str(args.out) if args.out else None, root, args.mode)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 3
    specs = specs_for_mode(args.mode)
    if args.only:
        wanted = set(args.only)
        known = {spec.id for spec in specs}
        unknown = wanted - known
        if unknown:
            print("ERROR: unknown test id(s): " + ", ".join(sorted(unknown)), file=sys.stderr)
            return 3
        specs = _expand_selection(specs, wanted)
    context = Context(
        root=root,
        out=out,
        godot=_find_godot(args.godot, root),
        project=root / PROJECT_REL,
        scene_source=(args.scene.resolve() if args.scene else (root / SCENE_REL).resolve()),
        work=out / "work",
        isolated=out / "isolated",
        python=sys.executable,
    )
    context.isolated = _init_isolation(out)
    results_path = out / "results.json"
    saved = {} if args.fresh else _load_results(results_path, args.mode)
    started_at = _now()
    before_assets = _asset_snapshot(context)
    records: Dict[str, Dict[str, object]] = {}
    record_order: List[str] = []
    for spec in specs:
        existing = saved.get(spec.id)
        log_path = out / "logs" / f"{spec.id}.log"
        deps_ok = all(records.get(dep, {}).get("status") == "PASS" for dep in spec.depends_on)
        reusable = (
            not args.rerun
            and isinstance(existing, dict)
            and existing.get("status") == "PASS"
            and existing.get("signature") == _spec_signature(spec)
            and log_path.is_file()
            and deps_ok
            and not _missing_prerequisites(context, spec)
        )
        if reusable:
            record = dict(existing)
            record["resumed"] = True
        else:
            record = _run_test(context, spec, records)
        records[spec.id] = record
        record_order.append(spec.id)
        ordered = [records[test_id] for test_id in record_order]
        integrity = _asset_integrity(context, before_assets)
        payload = _summary_payload(args.mode, context, ordered, integrity, started_at)
        _write_outputs(out, args.mode, records, payload)
        mark = "RESUMED" if record.get("resumed") else record["status"]
        print(f"[{mark}] {spec.id}: {record['reason']}")

    ordered = [records[test_id] for test_id in record_order]
    integrity = _asset_integrity(context, before_assets)
    if not integrity["ok"]:
        safety_record = {
            "id": "asset_integrity",
            "area": "safety",
            "mode": args.mode,
            "title": "Source cooked asset integrity",
            "status": "FAIL",
            "reason": "a shared source asset changed during the run",
            "exit_code": None,
            "duration_seconds": 0.0,
            "timeout_seconds": 0,
            "log": "logs/asset_integrity.log",
            "resumed": False,
            "missing_prerequisites": [],
        }
        _record_log(out / "logs" / "asset_integrity.log",
                    "FAIL: shared source asset hash changed during the run\n")
        ordered.append(safety_record)
    payload = _summary_payload(args.mode, context, ordered, integrity, started_at)
    _write_outputs(out, args.mode, records, payload)
    status = str(payload["overall_status"])
    print(f"OVERALL: {status} (PASS {payload['counts']['PASS']}, FAIL {payload['counts']['FAIL']}, BLOCKED {payload['counts']['BLOCKED']})")
    print(f"SUMMARY: {out / 'summary.md'}")
    print(f"JSON: {out / 'summary.json'}")
    return _exit_code(status)


if __name__ == "__main__":
    raise SystemExit(main())
