"""Unit tests for tools/benchmark_streaming.py report flattening.

These exercise the pure summary/report logic only; the rendered Godot
benchmark itself runs via ``python tools/benchmark_streaming.py``.
"""
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "benchmark_streaming", ROOT / "tools" / "benchmark_streaming.py")
BENCH = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BENCH)


def sample_report():
    return {
        "godot": "4.7.2-stable (official)",
        "gpu": "Intel(R) Arc(TM) 140V GPU (16GB)",
        "renderer": "gl_compatibility",
        "scene_sha256": "abc123",
        "window_px": [1280, 720],
        "viewport_px": [1280, 720],
        "graphics_mode": "Normal",
        "startup": {
            "scene_load_to_initialized_ms": 1200.0,
            "settle_after_ready_ms": 500.0,
            "resident_after_settle": 150,
            "static_memory_mb": 800.0,
        },
        "scenarios": {
            "drive60": {
                "passed": True,
                "frames": 1000,
                "wall_seconds": 16.7,
                "frame_ms": {"p50": 16.6, "p95": 20.0, "p99": 30.0, "max": 55.0,
                             "over_33ms": 3, "over_50ms": 1, "over_100ms": 0},
                "memory_mb": {"max": 900.0, "peak_delta": 50.0},
                "active_chunks": {"max": 180, "mean": 170.0, "end": 175},
                "pending_max": 3,
                "loading_latency_ms": {
                    "measured": 10,
                    "wanted_to_attached_p50": 100.0,
                    "wanted_to_attached_p95": 200.0,
                    "wanted_to_attached_max": 300.0,
                    "requested_to_attached_p50": 90.0,
                    "requested_to_attached_p95": 190.0,
                    "requested_to_attached_max": 290.0,
                },
                "attachments": {
                    "total": 12,
                    "by_kind": {
                        "terrain": {"count": 2, "attach_ms_max": 80.0},
                        "facade": {"count": 10, "attach_ms_max": 1.0},
                    },
                    "reloaded_paths": 0,
                },
                "detached_total": 4,
                "distance_m": 900.0,
                "target_distance_m": 900.0,
                "max_speed_mph": 59.3,
                "distance_at_60mph_m": 387.0,
                "chunk_boundaries_crossed": 4,
                "failures": [],
            },
            "teleport": {
                "passed": True,
                "frames": 500,
                "wall_seconds": 8.0,
                "frame_ms": {"p50": 16.7, "p95": 21.0, "p99": 29.0, "max": 300.0,
                             "over_33ms": 5, "over_100ms": 1},
                "memory_mb": {"max": 800.0, "peak_delta": 0.0},
                "active_chunks": {"max": 150, "mean": 100.0, "end": 150},
                "pending_max": 8,
                "loading_latency_ms": {"measured": 0},
                "attachments": {"total": 0, "by_kind": {}, "reloaded_paths": 0},
                "detached_total": 0,
                "jumps": [{
                    "place": "North 28th St", "landed": True,
                    "grounded_immediately": True, "ground_gap_m": 0.01,
                    "max_drop_m": 0.0, "jump_wall_ms": 35.0, "settle_ticks": 30,
                    "cells_in_radius": 0, "resident_after": 0, "memory_mb": 542.0,
                }],
                "failures": [],
            },
        },
        "failures": [],
    }


class FlattenReportTest(unittest.TestCase):
    def test_flattens_frame_and_latency_metrics(self):
        summary = BENCH.flatten_report(sample_report())
        drive = summary["scenarios"]["drive60"]
        self.assertEqual(drive["frame_ms_p50"], 16.6)
        self.assertEqual(drive["frame_ms_p99"], 30.0)
        self.assertEqual(drive["frames_over_50ms"], 1)
        self.assertEqual(drive["active_chunks_max"], 180)
        self.assertEqual(drive["loading_latency_ms"]["p95"], 200.0)
        self.assertEqual(drive["loading_latency_ms"]["request_to_attach_p50"], 90.0)
        self.assertEqual(drive["slowest_attach_kind"], "terrain")
        self.assertEqual(drive["slowest_attach_ms"], 80.0)
        self.assertEqual(drive["distance_m"], 900.0)

    def test_missing_scenario_fields_stay_missing(self):
        summary = BENCH.flatten_report(sample_report())
        teleport = summary["scenarios"]["teleport"]
        self.assertIsNone(teleport["loading_latency_ms"]["p50"])
        self.assertEqual(teleport["jumps"][0]["cells_in_radius"], 0)

    def test_markdown_mentions_outside_coverage_and_key_rows(self):
        markdown = BENCH.render_summary(BENCH.flatten_report(sample_report()))
        self.assertIn("drive60", markdown)
        self.assertIn("outside the cooked cell coverage", markdown)
        self.assertIn("Drove 900 m", markdown)


class ParserTest(unittest.TestCase):
    def test_defaults_target_1280x720_and_all_scenarios(self):
        args = BENCH.build_parser().parse_args([])
        self.assertEqual(args.resolution, "1280x720")
        self.assertEqual(args.scenarios, "drive60,turnaround,teleport")
        self.assertEqual(args.drive_m, 900.0)
        self.assertFalse(args.cold_warm)


if __name__ == "__main__":
    unittest.main()
