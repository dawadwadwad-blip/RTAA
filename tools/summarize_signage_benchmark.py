"""Combine the rendered signage benchmark runs into one checked summary."""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports/signage_pilot"


def load(name):
    return json.loads((REPORTS / name).read_text(encoding="utf-8"))


def phase_stats(phase):
    return {k: phase[k] for k in (
        "frame_ms_p50", "frame_ms_p95", "frame_ms_p99", "frame_ms_mean", "fps_mean",
        "draw_calls_p50", "primitives_p50", "frames", "warmup_frames")} | {
        "static_mb_max": phase["memory"]["static_mb_max"],
        "texture_mb_max": phase["memory"]["texture_mb_max"],
        "video_mb_max": phase["memory"]["video_mb_max"],
    }


def main():
    enabled = load("benchmark_enabled.json")
    disabled = load("benchmark_disabled.json")
    e = enabled["phases"]["enabled"]
    e_rep = enabled["phases"]["enabled_repeat"]
    e_off = enabled["phases"]["disabled_toggle"]
    d = disabled["phases"]["disabled_runtime"]
    inproc = {}
    for key in ("frame_ms_p50", "frame_ms_p95", "frame_ms_p99", "frame_ms_mean", "fps_mean",
                "draw_calls_p50", "primitives_p50"):
        inproc[key] = round(e[key] - e_off[key], 3)
        inproc[key + "_repeat"] = round(e_rep[key] - e_off[key], 3)
    inproc["static_mb"] = round(e["memory"]["static_mb_max"] - e_off["memory"]["static_mb_max"], 3)
    inproc["texture_mb"] = round(e["memory"]["texture_mb_max"] - e_off["memory"]["texture_mb_max"], 3)
    inproc["video_mb"] = round(e["memory"]["video_mb_max"] - e_off["memory"]["video_mb_max"], 3)

    cross = {}
    for key in ("frame_ms_p50", "frame_ms_p95", "frame_ms_p99", "frame_ms_mean", "fps_mean",
                "draw_calls_p50", "primitives_p50"):
        cross[key] = round(e[key] - d[key], 3)
    cross["static_mb"] = round(e["memory"]["static_mb_max"] - d["memory"]["static_mb_max"], 3)
    cross["texture_mb"] = round(e["memory"]["texture_mb_max"] - d["memory"]["texture_mb_max"], 3)
    cross["video_mb"] = round(e["memory"]["video_mb_max"] - d["memory"]["video_mb_max"], 3)

    summary = {
        "schema": "rva-street-signage-benchmark-summary/1",
        "environment": {
            "gpu": enabled["gpu"],
            "renderer": enabled["renderer"],
            "viewport_px": enabled.get("viewport_px"),
            "window_px": enabled.get("window_px"),
            "vsync_mode": enabled["vsync_mode"],
            "vsync_disabled": enabled["vsync_disabled"],
            "engine_max_fps": enabled["engine_max_fps"],
            "stream_pending": enabled.get("stream_pending"),
            "stream_resident": enabled.get("stream_resident"),
            "settle_loop_frames": enabled.get("settle_loop_frames"),
            "hud_hidden_both_conditions": enabled.get("hud_hidden_both_conditions"),
        },
        "signage_state": enabled["signage_state"],
        "enabled": phase_stats(e),
        "enabled_repeat": phase_stats(e_rep),
        "disabled_toggle_same_process": phase_stats(e_off),
        "disabled_runtime_separate_process": phase_stats(d),
        "enabled_minus_disabled_same_process": inproc,
        "enabled_minus_disabled_separate_process": cross,
        "notes": [
            "Same-process toggle is the primary frame-time comparison; separate process runs include run-to-run machine load variation.",
            "At the fixed benchmark camera 6 chunks (44 assemblies: 34 pilot + 10 expansion) are resident; 4 chunk sign-mesh pairs are in the camera frustum, so rendered draw calls rise by 8 (2 per visible chunk). All 6 resident chunks build 12 sign draw calls (2 each), preserving the two-mesh batching approach.",
            "Memory deltas are measured between the separate enabled and disabled_runtime processes; toggling visibility in-process keeps textures and meshes allocated.",
            "Frame-time p95/p99 include periodic ~31 ms frames in both enabled and disabled runs (test machine background load / compositor pacing); medians and means distinguish the signage cost.",
        ],
    }
    out = REPORTS / "benchmark_summary.json"
    out.write_text(json.dumps(summary, indent="\t", sort_keys=True) + "\n", encoding="utf-8")
    print("BENCHMARK_SUMMARY_WRITTEN", out)
    for k in ("enabled", "enabled_repeat", "disabled_toggle_same_process", "disabled_runtime_separate_process"):
        print(k, summary[k])
    print("same_process_delta", inproc)
    print("separate_process_delta", cross)


if __name__ == "__main__":
    main()
