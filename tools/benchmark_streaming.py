"""Repeatable streaming benchmark for the cooked Free Drive world.

Runs ``godot/station_trial/tools/benchmark_streaming.gd`` with the rendered
engine, records frame-time percentiles, memory, active chunk count and cell
loading latency for the 60 mph drive, chunk-boundary turnaround and cross-map
teleport scenarios, and writes ``summary.md`` + ``summary.json``.

Example:
    python tools/benchmark_streaming.py --scenarios drive60,turnaround,teleport

The default resolution is 1280x720 (the project's design window). The cooked
world is used when ``godot/station_trial/assets/rva_gis/pilot`` is present;
otherwise the command exits with a clear message and writes no synthetic data.
"""
from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / 'godot/station_trial'
SCRIPT = 'tools/benchmark_streaming.gd'
SCENE = PROJECT / 'assets/rva_gis/pilot/richmond_free_drive.tscn'
DEFAULT_SCENARIOS = 'drive60,turnaround,teleport'


def default_godot() -> str | None:
    rel = Path('.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe')
    for base in (ROOT.parent, *ROOT.parents):
        candidate = base / rel
        if candidate.is_file():
            return str(candidate)
    return os.environ.get('GODOT') or shutil.which('godot') or shutil.which('godot4')


def _fmt(value, digits: int = 1, suffix: str = '') -> str:
    if value is None:
        return 'n/a'
    if isinstance(value, bool):
        return 'yes' if value else 'no'
    if isinstance(value, (int, float)):
        return f'{value:.{digits}f}{suffix}'
    return str(value)


def flatten_report(report: dict) -> dict:
    """Produce the compact machine-readable summary used by summary.md."""
    summary = {
        'schema': 'rva-stream-benchmark-summary/1',
        'godot': report.get('godot'),
        'gpu': report.get('gpu'),
        'renderer': report.get('renderer'),
        'scene_sha256': report.get('scene_sha256'),
        'window_px': report.get('window_px'),
        'viewport_px': report.get('viewport_px'),
        'graphics_mode': report.get('graphics_mode'),
        'startup': report.get('startup', {}),
        'scenarios': {},
        'failures': report.get('failures', []),
    }
    for name, row in report.get('scenarios', {}).items():
        frames = row.get('frame_ms', {})
        memory = row.get('memory_mb', {})
        video = row.get('video_memory_mb', {})
        texture = row.get('texture_memory_mb', {})
        objects = row.get('object_counts', {})
        chunks = row.get('active_chunks', {})
        latency = row.get('loading_latency_ms', {})
        attachments = row.get('attachments', {})
        by_kind = attachments.get('by_kind', {})
        slowest = None
        if by_kind:
            slowest = max(by_kind.items(), key=lambda item: item[1].get('attach_ms_max') or 0.0)
        summary['scenarios'][name] = {
            'passed': bool(row.get('passed', False)),
            'frames': row.get('frames'),
            'wall_seconds': row.get('wall_seconds'),
            'frame_ms_p50': frames.get('p50'),
            'frame_ms_p95': frames.get('p95'),
            'frame_ms_p99': frames.get('p99'),
            'frame_ms_max': frames.get('max'),
            'frames_over_33ms': frames.get('over_33ms'),
            'frames_over_50ms': frames.get('over_50ms'),
            'frames_over_100ms': frames.get('over_100ms'),
            'memory_mb_peak': memory.get('max'),
            'memory_mb_peak_delta': memory.get('peak_delta'),
            'video_memory_mb_start': video.get('start'),
            'video_memory_mb_peak': video.get('max'),
            'video_memory_mb_end': video.get('end'),
            'texture_memory_mb_peak': texture.get('max'),
            'texture_memory_mb_end': texture.get('end'),
            'object_counts': objects,
            'active_chunks_max': chunks.get('max'),
            'active_chunks_mean': chunks.get('mean'),
            'active_chunks_end': chunks.get('end'),
            'pending_max': row.get('pending_max'),
            'loading_latency_ms': {
                'measured': latency.get('measured'),
                'p50': latency.get('wanted_to_attached_p50'),
                'p95': latency.get('wanted_to_attached_p95'),
                'max': latency.get('wanted_to_attached_max'),
                'request_to_attach_p50': latency.get('requested_to_attached_p50'),
                'request_to_attach_p95': latency.get('requested_to_attached_p95'),
                'request_to_attach_max': latency.get('requested_to_attached_max'),
            },
            'attachments_total': attachments.get('total'),
            'attachments_by_kind': {k: v.get('count') for k, v in sorted(by_kind.items())},
            'attach_max_ms_by_kind': {k: v.get('attach_ms_max') for k, v in sorted(by_kind.items())},
            'slowest_attach_kind': slowest[0] if slowest else None,
            'slowest_attach_ms': slowest[1].get('attach_ms_max') if slowest else None,
            'reloaded_paths': attachments.get('reloaded_paths'),
            'detached_total': row.get('detached_total'),
            'failures': row.get('failures', []),
        }
        for key in ('distance_m', 'target_distance_m', 'max_speed_mph', 'distance_at_60mph_m',
                    'chunk_boundaries_crossed', 'boundary_crossed', 'turnaround_seconds',
                    'turnaround_gear_changes', 'turnaround_yaw_error_rad', 'return_distance_m',
                    'return_chunk_boundaries_crossed', 'jumps'):
            if key in row:
                summary['scenarios'][name][key] = row[key]
    return summary


def render_summary(summary: dict) -> str:
    lines = ['# Stream benchmark', '']
    lines.append(f"- Godot: {summary.get('godot')}")
    lines.append(f"- GPU: {summary.get('gpu')} ({summary.get('renderer')}, {summary.get('graphics_mode')})")
    lines.append(f"- Window {summary.get('window_px')} -> viewport {summary.get('viewport_px')}")
    lines.append(f"- Scene sha256: `{summary.get('scene_sha256')}`")
    startup = summary.get('startup', {})
    if startup:
        lines.append(
            f"- Startup: load-to-initialized {_fmt(startup.get('scene_load_to_initialized_ms'), 1, ' ms')}, "
            f"settle +{_fmt(startup.get('settle_after_ready_ms'), 1, ' ms')}, "
            f"resident {startup.get('resident_after_settle')}, memory {_fmt(startup.get('static_memory_mb'), 1, ' MB')}, "
            f"VRAM {_fmt(startup.get('video_memory_mb'), 1, ' MB')}, textures {_fmt(startup.get('texture_memory_mb'), 1, ' MB')}")
    lines.append('')
    lines.append('| Scenario | Pass | Frames | p50 ms | p95 ms | p99 ms | Worst ms | >33 ms | >50 ms | >100 ms | Peak mem delta MB | Active chunks max/end | Latency p50/p95/max ms | Slowest attach | Reloads |')
    lines.append('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
    for name, row in summary.get('scenarios', {}).items():
        latency = row.get('loading_latency_ms', {})
        lines.append('| ' + ' | '.join([
            name,
            'yes' if row.get('passed') else 'NO',
            str(row.get('frames')),
            _fmt(row.get('frame_ms_p50'), 2),
            _fmt(row.get('frame_ms_p95'), 2),
            _fmt(row.get('frame_ms_p99'), 2),
            _fmt(row.get('frame_ms_max'), 2),
            str(row.get('frames_over_33ms')),
            str(row.get('frames_over_50ms')),
            str(row.get('frames_over_100ms')),
            _fmt(row.get('memory_mb_peak_delta'), 1),
            f"{row.get('active_chunks_max')} / {row.get('active_chunks_end')}",
            f"{_fmt(latency.get('p50'), 0)} / {_fmt(latency.get('p95'), 0)} / {_fmt(latency.get('max'), 0)}",
            f"{row.get('slowest_attach_kind') or 'n/a'} {_fmt(row.get('slowest_attach_ms'), 1, ' ms')}",
            str(row.get('reloaded_paths')),
        ]) + ' |')
    lines.append('')
    if any(row.get('video_memory_mb_peak') is not None for row in summary.get('scenarios', {}).values()):
        lines.append('| Scenario | RAM peak MB | VRAM start/peak/end MB | Tex peak/end MB | Objects delta | Nodes delta | Resources delta | Orphans end |')
        lines.append('|---|---|---|---|---|---|---|---|')
        for name, row in summary.get('scenarios', {}).items():
            objs = row.get('object_counts') or {}
            lines.append('| ' + ' | '.join([
                name,
                _fmt(row.get('memory_mb_peak'), 1),
                f"{_fmt(row.get('video_memory_mb_start'), 1)} / {_fmt(row.get('video_memory_mb_peak'), 1)} / {_fmt(row.get('video_memory_mb_end'), 1)}",
                f"{_fmt(row.get('texture_memory_mb_peak'), 1)} / {_fmt(row.get('texture_memory_mb_end'), 1)}",
                str(objs.get('object_delta')),
                str(objs.get('node_delta')),
                str(objs.get('resource_delta')),
                str(objs.get('orphan_nodes_end')),
            ]) + ' |')
        lines.append('')
    for name, row in summary.get('scenarios', {}).items():
        lines.append(f'## {name}')
        if name.startswith('drive60'):
            lines.append(
                f"- Drove {_fmt(row.get('distance_m'), 0, ' m')} (target {_fmt(row.get('target_distance_m'), 0, ' m')}), "
                f"max speed {_fmt(row.get('max_speed_mph'), 1, ' mph')}, "
                f"{_fmt(row.get('distance_at_60mph_m'), 0, ' m')} at >= 60 mph, "
                f"{row.get('chunk_boundaries_crossed')} chunk cells visited.")
        if name.startswith('turnaround'):
            lines.append(
                f"- Boundary crossed: {_fmt(row.get('boundary_crossed'))}; "
                f"three-point turn {_fmt(row.get('turnaround_seconds'), 2, ' s')} "
                f"({row.get('turnaround_gear_changes')} gear changes, yaw error {_fmt(row.get('turnaround_yaw_error_rad'), 2, ' rad')}); "
                f"returned {_fmt(row.get('return_distance_m'), 0, ' m')} across "
                f"{row.get('return_chunk_boundaries_crossed')} chunk cells.")
        if name.startswith('teleport') and row.get('jumps'):
            lines.append('')
            lines.append('| Place | Cells in radius | Landed | Grounded | Ground gap m | Max drop m | Jump wall ms | Settle ticks | Resident after | RAM MB | VRAM MB | Objects | Nodes | Resources | Orphans |')
            lines.append('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
            for jump in row['jumps']:
                lines.append('| ' + ' | '.join([
                    jump.get('place', ''),
                    str(jump.get('cells_in_radius', 'n/a')),
                    'yes' if jump.get('landed') else 'NO',
                    'yes' if jump.get('grounded_immediately') else 'NO',
                    _fmt(jump.get('ground_gap_m'), 2),
                    _fmt(jump.get('max_drop_m'), 2),
                    _fmt(jump.get('jump_wall_ms'), 1),
                    str(jump.get('settle_ticks')),
                    str(jump.get('resident_after')),
                    _fmt(jump.get('memory_mb'), 1),
                    _fmt(jump.get('video_memory_mb'), 1),
                    str(jump.get('objects', 'n/a')),
                    str(jump.get('nodes', 'n/a')),
                    str(jump.get('resources', 'n/a')),
                    str(jump.get('orphans', 'n/a')),
                ]) + ' |')
            empty = [j.get('place') for j in row['jumps'] if j.get('cells_in_radius') == 0]
            if empty:
                lines.append(f"- Note: {', '.join(empty)} lies outside the cooked cell coverage (no streamed cells within the load radius); zero resident cells there is expected.")
        if row.get('attachments_by_kind'):
            kinds = ', '.join(f'{k}={v}' for k, v in row['attachments_by_kind'].items())
            lines.append(f"- Attachments: {row.get('attachments_total')} ({kinds}); measured latencies: {row.get('loading_latency_ms', {}).get('measured')}; detached: {row.get('detached_total')}.")
        if row.get('failures'):
            lines.append(f"- Failures: {'; '.join(row['failures'])}")
        lines.append('')
    if summary.get('failures'):
        lines.append('## Overall failures')
        for failure in summary['failures']:
            lines.append(f'- {failure}')
    lines.append('')
    return '\n'.join(lines)


def run(args: argparse.Namespace) -> dict:
    godot = args.godot or default_godot()
    if not godot or not Path(godot).is_file():
        raise SystemExit('Godot executable not found. Pass --godot PATH.')
    if not SCENE.is_file():
        raise SystemExit(
            'Cooked world missing: ' + str(SCENE)
            + '\nThis benchmark requires the local cooked map; no synthetic report was written.')
    out = Path(args.out).resolve() if args.out else ROOT / 'outputs/streaming-benchmark' / time.strftime('%Y%m%d-%H%M%S')
    out.mkdir(parents=True, exist_ok=True)
    for sub in ('user', 'config', 'tmp'):
        (out / sub).mkdir(exist_ok=True)
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('RVA_')}
    env.update(APPDATA=str(out / 'user'), XDG_DATA_HOME=str(out / 'user'),
               XDG_CONFIG_HOME=str(out / 'config'), TEMP=str(out / 'tmp'), TMP=str(out / 'tmp'), TMPDIR=str(out / 'tmp'))
    env.update({
        'RVA_STREAM_BENCH_OUT': str(out),
        'RVA_STREAM_BENCH_SCENARIOS': args.scenarios,
        'RVA_STREAM_BENCH_RESOLUTION': args.resolution,
        'RVA_STREAM_BENCH_DRIVE_M': str(args.drive_m),
        'RVA_STREAM_BENCH_RETURN_M': str(args.return_m),
    })
    if args.main_meters:
        env['RVA_STREAM_BENCH_MAIN_METERS'] = str(args.main_meters)
    if args.cold_warm:
        env['RVA_STREAM_BENCH_COLD_WARM'] = '1'
    cmd = [str(godot), '--path', str(PROJECT.relative_to(ROOT)), '--script', 'res://' + SCRIPT]
    if args.laptop:
        cmd += ['--', '--laptop']
    log_path = out / 'godot.log'
    start = time.monotonic()
    with log_path.open('wb') as log:
        try:
            proc = subprocess.run(cmd, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=args.timeout)
        except subprocess.TimeoutExpired:
            raise SystemExit(f'Benchmark timed out after {args.timeout}s; see {log_path}')
    seconds = round(time.monotonic() - start, 2)
    report_path = out / 'benchmark.json'
    if not report_path.is_file():
        tail = log_path.read_text(encoding='utf-8', errors='replace').splitlines()[-25:]
        raise SystemExit(f'Benchmark wrote no report (exit {proc.returncode}); log tail:\n' + '\n'.join(tail))
    report = json.loads(report_path.read_text(encoding='utf-8'))
    report.setdefault('runner', {})['seconds'] = seconds
    report['runner'] = {'seconds': seconds, 'exit_code': proc.returncode, 'command': cmd,
                        'host': platform.node(), 'platform': platform.platform(), 'output': str(out)}
    summary = flatten_report(report)
    summary['runner'] = report['runner']
    (out / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n', encoding='utf-8')
    markdown = render_summary(summary)
    (out / 'summary.md').write_text(markdown, encoding='utf-8')
    meta = {
        'schema': 'rva-stream-benchmark-run/1',
        'out': str(out),
        'seconds': seconds,
        'exit_code': proc.returncode,
        'passed': proc.returncode == 0 and not summary.get('failures'),
        'summary': summary,
    }
    (out / 'run.json').write_text(json.dumps(meta, indent=2) + '\n', encoding='utf-8')
    return meta


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--godot', help='Godot 4.7 console executable')
    parser.add_argument('--out', type=Path, help='Output folder (default outputs/streaming-benchmark/<timestamp>)')
    parser.add_argument('--scenarios', default=DEFAULT_SCENARIOS,
                        help='Comma separated: drive60,turnaround,teleport')
    parser.add_argument('--resolution', default='1280x720', help='Window resolution WIDTHxHEIGHT')
    parser.add_argument('--drive-m', type=float, default=900.0, help='Distance for the 60 mph drive scenario')
    parser.add_argument('--return-m', type=float, default=500.0, help='Return distance after the boundary turnaround')
    parser.add_argument('--main-meters', type=float, default=0.0, help='Optional short prefix for smoke runs')
    parser.add_argument('--laptop', action='store_true', help='Pass --laptop to the game (reduced shadow/3D scale mode)')
    parser.add_argument('--cold-warm', action='store_true',
                        help='Run each scenario twice in-process: cold, then an identical warm repeat')
    parser.add_argument('--timeout', type=int, default=900)
    parser.add_argument('--json', action='store_true', help='Print the run.json payload')
    return parser


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    meta = run(args)
    if args.json:
        print(json.dumps(meta, indent=2))
    else:
        print(Path(meta['out']).joinpath('summary.md').read_text(encoding='utf-8'))
        print(f"Output: {meta['out']}")
    return 0 if meta['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
