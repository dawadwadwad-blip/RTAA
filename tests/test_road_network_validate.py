import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "tools" / "road_network_validate.py"
FIXTURES = ROOT / "tests" / "fixtures" / "road_network"


def run_tool(fixture, output, map_path):
    return subprocess.run(
        [sys.executable, str(TOOL), "--chunks", str(FIXTURES / fixture),
         "--output", str(output), "--map", str(map_path)],
        cwd=ROOT, text=True, capture_output=True,
    )


class RoadNetworkValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.temp.cleanup)
        cls.out = Path(cls.temp.name)
        cls.clean_report = cls.out / "clean-report.json"
        cls.clean_map = cls.out / "clean-map.svg"
        cls.broken_report = cls.out / "broken-report.json"
        cls.broken_map = cls.out / "broken-map.svg"
        cls.clean_run = run_tool("clean_city.json", cls.clean_report, cls.clean_map)
        cls.broken_run = run_tool("broken_city.json", cls.broken_report, cls.broken_map)
        cls.clean = json.loads(cls.clean_report.read_text(encoding="utf-8"))
        cls.broken = json.loads(cls.broken_report.read_text(encoding="utf-8"))

    def failures(self, category):
        return [row for row in self.broken["failures"] if row["category"] == category]

    def test_clean_fixture_passes(self):
        self.assertEqual(self.clean_run.returncode, 0, self.clean_run.stderr)
        self.assertEqual(self.clean["schema"], "rva-road-network-validation/1")
        self.assertEqual(self.clean["validation_kind"], "synthetic_fixture")
        self.assertTrue(self.clean["summary"]["passed"])
        self.assertEqual(self.clean["summary"]["failure_count"], 0)
        self.assertTrue(self.clean["summary"]["collision_holes_verified"])
        self.assertTrue(self.clean_map.is_file())
        self.assertIn("No network failures detected.", self.clean_map.read_text(encoding="utf-8"))

    def test_broken_fixture_exit_and_category_counts(self):
        self.assertEqual(self.broken_run.returncode, 1, self.broken_run.stderr)
        self.assertEqual(self.broken["validation_kind"], "synthetic_fixture")
        self.assertFalse(self.broken["summary"]["passed"])
        self.assertTrue(self.broken["summary"]["review_required"])
        counts = self.broken["summary"]["counts_by_category"]
        self.assertEqual(counts["missing_road_section"], 1)
        self.assertEqual(counts["disconnected_intersection"], 1)
        self.assertEqual(counts["elevation_discontinuity"], 2)
        self.assertEqual(counts["sidewalk_gap"], 1)
        self.assertEqual(counts["collision_hole"], 1)
        self.assertEqual(self.broken["summary"]["failure_count"], 6)

    def test_missing_road_reports_street_block_coordinates_and_chunk(self):
        [failure] = self.failures("missing_road_section")
        self.assertEqual(failure["street_name"], "South Street")
        self.assertIn("South Street between", failure["block"])
        self.assertIn("Center Street", failure["block"])
        self.assertIn("East Street", failure["block"])
        self.assertEqual(failure["affected_chunks"], ["fixture_east"])
        self.assertEqual(failure["affected_chunk"], "fixture_east")
        self.assertEqual(failure["edge_id"], "e_s_1")
        self.assertAlmostEqual(failure["coordinates_m"][0], 90.0, delta=4.0)
        self.assertAlmostEqual(failure["coordinates_m"][2], 0.0, delta=0.1)
        self.assertGreater(failure["length_m"], 5.0)
        self.assertEqual(failure["start_xz_m"][1], 0.0)

    def test_disconnected_intersection_reports_junction(self):
        [failure] = self.failures("disconnected_intersection")
        self.assertEqual(failure["street_name"], "Center Street / Middle Street")
        self.assertIn("junction", failure["block"])
        self.assertEqual(set(failure["affected_chunks"]), {"fixture_east", "fixture_west"})
        self.assertAlmostEqual(failure["coordinates_m"][0], 60.0, delta=0.1)
        self.assertAlmostEqual(failure["coordinates_m"][2], 60.0, delta=0.1)
        self.assertFalse(failure["center_covered"])
        self.assertGreaterEqual(failure["covered_approaches"], 2)

    def test_elevation_discontinuity_reports_grade_step(self):
        failures = self.failures("elevation_discontinuity")
        self.assertEqual({row["street_name"] for row in failures}, {"West Street"})
        self.assertIn("West Street between", failures[0]["block"])
        self.assertEqual({row["affected_chunk"] for row in failures}, {"fixture_west"})
        self.assertTrue(any(abs(row["coordinates_m"][2] - 95.0) <= 0.1 for row in failures))
        self.assertTrue(any(abs(row["coordinates_m"][2] - 110.0) <= 0.1 for row in failures))
        for row in failures:
            self.assertGreater(row["grade"], 0.35)
            self.assertGreaterEqual(abs(row["height_delta_m"]), 0.5)

    def test_sidewalk_gap_reports_side_length_and_chunk(self):
        [failure] = self.failures("sidewalk_gap")
        self.assertEqual(failure["street_name"], "North Street")
        self.assertIn("North Street between", failure["block"])
        self.assertEqual(failure["side"], "left")
        self.assertEqual(failure["affected_chunks"], ["fixture_west"])
        self.assertAlmostEqual(failure["coordinates_m"][0], 25.0, delta=4.0)
        self.assertAlmostEqual(failure["coordinates_m"][2], 125.08, delta=0.2)
        self.assertGreater(failure["length_m"], 5.0)
        self.assertGreater(failure["coordinates_m"][1], 0.2)

    def test_collision_hole_reports_visual_road_without_collision(self):
        [failure] = self.failures("collision_hole")
        self.assertEqual(failure["street_name"], "Middle Street")
        self.assertIn("Middle Street between", failure["block"])
        self.assertEqual(failure["surface"], "road")
        self.assertEqual(failure["affected_chunks"], ["fixture_west"])
        self.assertAlmostEqual(failure["coordinates_m"][0], 35.0, delta=4.0)
        self.assertAlmostEqual(failure["coordinates_m"][2], 60.0, delta=0.2)
        self.assertGreater(failure["length_m"], 5.0)

    def test_groups_and_annotated_map_list_failures(self):
        self.assertTrue(self.broken["groups"])
        self.assertIn("South Street", self.broken["summary"]["streets_with_failures"])
        self.assertTrue(self.broken_map.is_file())
        svg = self.broken_map.read_text(encoding="utf-8")
        self.assertIn("<svg", svg)
        self.assertIn("SYNTHETIC FIXTURE", svg)
        self.assertIn("Missing road section", svg)
        self.assertIn("Sidewalk gap", svg)
        self.assertIn("Collision hole", svg)
        self.assertIn("RN-0001", svg)
        self.assertIn("fixture_east", svg)
        for failure in self.broken["failures"]:
            self.assertTrue(failure["id"].startswith("RN-"))
            self.assertTrue(failure["street_name"])
            self.assertTrue(failure["block"])
            self.assertEqual(len(failure["coordinates_m"]), 3)
            self.assertTrue(failure["affected_chunks"])


if __name__ == "__main__":
    unittest.main()
