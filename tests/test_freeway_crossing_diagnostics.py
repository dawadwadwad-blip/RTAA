import json
from pathlib import Path
import sys
import tempfile
import os
import unittest

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests" / "fixtures" / "freeway_crossing_diagnostics"

sys.path.insert(0, str(ROOT / "tools"))
import freeway_crossing_diagnostics as fcd


class FreewayCrossingDiagnosticsTests(unittest.TestCase):
    def setUp(self):
        self.stopped_capture = fcd.load_capture(str(FIXTURES / "i95_under_broad_stopped.json"))
        self.completed_capture = fcd.load_capture(str(FIXTURES / "i95_under_broad_completed.json"))

    def test_stopped_fixture_loads_and_parses(self):
        c = self.stopped_capture
        self.assertEqual(c.stop_reason, fcd.StopReason.SUPPORT_FAILURE)
        self.assertEqual(c.progress_m, 815.0)
        self.assertEqual(c.route_length_m, 2765.0)
        self.assertAlmostEqual(c.progress_ratio, 815.0 / 2765.0, places=6)
        self.assertEqual(c.route_segment.way_id, 601103323)
        self.assertEqual(c.route_segment.route_index, 0)
        self.assertEqual(c.road_elevation_m, 19.4)
        self.assertEqual(c.terrain_elevation_m, 17.9)
        self.assertEqual(c.elevation_gap_m, 1.5)
        self.assertEqual(c.vehicle_state.on_floor, False)
        self.assertFalse(c.support_raycast.supported)
        self.assertEqual(len(c.collision_contacts), 1)
        self.assertEqual(len(c.nearby_loaded_cells), 3)

    def test_completed_fixture_loads_and_parses(self):
        c = self.completed_capture
        self.assertEqual(c.stop_reason, fcd.StopReason.COMPLETED)
        self.assertEqual(c.progress_m, 2765.0)
        self.assertEqual(c.route_length_m, 2765.0)
        self.assertEqual(c.progress_ratio, 1.0)
        self.assertTrue(c.vehicle_state.on_floor)
        self.assertTrue(c.support_raycast.supported)
        self.assertEqual(len(c.collision_contacts), 0)

    def test_make_report_stopped(self):
        report = fcd.make_report(self.stopped_capture, "gen_a", "i95-under-broad")
        d = fcd.report_to_dict(report)
        self.assertEqual(d["schema"], "rva-freeway-crossing-diagnostics/1")
        self.assertEqual(d["generation"], "gen_a")
        self.assertEqual(d["focus"], "i95-under-broad")
        self.assertEqual(d["stop_reason"], "support_failure")
        self.assertEqual(d["progress_m"], 815.0)
        self.assertEqual(d["route_length_m"], 2765.0)
        self.assertAlmostEqual(d["progress_ratio"], 815.0 / 2765.0, places=6)
        self.assertEqual(d["elevation_gap_m"], 1.5)
        self.assertEqual(d["collision_contact_count"], 1)
        self.assertFalse(d["support_raycast_supported"])
        self.assertEqual(d["nearby_loaded_cells_count"], 3)
        self.assertFalse(d["pass_fail"]["progress_complete"])
        self.assertFalse(d["pass_fail"]["vehicle_on_floor"])
        self.assertFalse(d["pass_fail"]["elevation_within_tolerance"])
        self.assertTrue(d["pass_fail"]["not_unknown_stop"])

    def test_make_report_completed(self):
        report = fcd.make_report(self.completed_capture, "gen_b")
        d = fcd.report_to_dict(report)
        self.assertEqual(d["stop_reason"], "completed")
        self.assertEqual(d["progress_m"], 2765.0)
        self.assertTrue(d["pass_fail"]["progress_complete"])
        self.assertTrue(d["pass_fail"]["vehicle_on_floor"])
        self.assertTrue(d["pass_fail"]["elevation_within_tolerance"])
        self.assertTrue(d["support_raycast_supported"])
        self.assertEqual(d["collision_contact_count"], 0)

    def test_report_deterministic(self):
        r1 = fcd.make_report(self.stopped_capture, "gen_a")
        r2 = fcd.make_report(self.stopped_capture, "gen_a")
        self.assertEqual(fcd.report_to_dict(r1), fcd.report_to_dict(r2))

    def test_compare_reports(self):
        ra = fcd.make_report(self.stopped_capture, "gen_a")
        rb = fcd.make_report(self.completed_capture, "gen_b")
        diff = fcd.compare_reports(ra, rb)
        self.assertEqual(diff["generation_a"], "gen_a")
        self.assertEqual(diff["generation_b"], "gen_b")
        self.assertFalse(diff["same_stop_reason"])
        self.assertFalse(diff["same_progress_ok"])
        self.assertFalse(diff["same_elevation_ok"])
        self.assertFalse(diff["same_on_floor"])
        self.assertIn("progress_m", diff["deltas"])
        self.assertIn("elevation_gap_m", diff["deltas"])
        self.assertIn("vehicle_state", diff["deltas"])

    def test_compare_identical_reports_no_deltas(self):
        ra = fcd.make_report(self.stopped_capture, "gen_a")
        rb = fcd.make_report(self.stopped_capture, "gen_a2")
        diff = fcd.compare_reports(ra, rb)
        self.assertTrue(diff["same_stop_reason"])
        self.assertTrue(diff["same_progress_ok"])
        self.assertTrue(diff["same_elevation_ok"])
        self.assertTrue(diff["same_on_floor"])
        self.assertEqual(diff["deltas"], {})

    def test_dump_report_roundtrip(self):
        report = fcd.make_report(self.stopped_capture, "gen_a")
        with tempfile.TemporaryDirectory() as td:
            path = os.path.join(td, "report.json")
            fcd.dump_report(report, path)
            with open(path, "r", encoding="utf-8") as f:
                data = json.load(f)
            self.assertEqual(data["stop_reason"], "support_failure")
            self.assertEqual(data["progress_m"], 815.0)

    def test_capture_from_dict_minimal(self):
        minimal = {"stop_reason": "completed", "progress_m": 100.0, "route_length_m": 200.0}
        c = fcd.capture_from_dict(minimal)
        self.assertEqual(c.stop_reason, fcd.StopReason.COMPLETED)
        self.assertEqual(c.progress_m, 100.0)
        self.assertEqual(c.route_length_m, 200.0)
        self.assertAlmostEqual(c.progress_ratio, 0.5, places=6)
        self.assertEqual(c.elevation_gap_m, 0.0)

    def test_capture_from_dict_gap_derived(self):
        data = {
            "stop_reason": "below_terrain",
            "road_elevation_m": 10.0,
            "terrain_elevation_m": 8.0,
        }
        c = fcd.capture_from_dict(data)
        self.assertEqual(c.elevation_gap_m, 2.0)

    def test_fixture_path_helper(self):
        path = fcd.fixture_path("i95_under_broad_stopped.json")
        self.assertTrue(path.endswith("i95_under_broad_stopped.json"))
        self.assertTrue(Path(path).is_file())

    def test_cli_main(self):
        with tempfile.TemporaryDirectory() as td:
            out_path = os.path.join(td, "r.json")
            rc = fcd.main([
                "--capture", str(FIXTURES / "i95_under_broad_stopped.json"),
                "--generation", "gen_cli",
                "--output", out_path,
            ])
            self.assertEqual(rc, 0)
            with open(out_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            self.assertEqual(data["generation"], "gen_cli")
            self.assertEqual(data["stop_reason"], "support_failure")

    def test_cli_compare(self):
        with tempfile.TemporaryDirectory() as td:
            out_path = os.path.join(td, "r.json")
            rc = fcd.main([
                "--capture", str(FIXTURES / "i95_under_broad_stopped.json"),
                "--generation", "gen_a",
                "--output", out_path,
                "--compare", str(FIXTURES / "i95_under_broad_completed.json"),
                "--compare-generation", "gen_b",
            ])
            self.assertEqual(rc, 0)
            diff_path = os.path.join(td, "r_diff.json")
            self.assertTrue(os.path.isfile(diff_path))
            with open(diff_path, "r", encoding="utf-8") as f:
                diff = json.load(f)
            self.assertFalse(diff["same_stop_reason"])


if __name__ == "__main__":
    unittest.main()
