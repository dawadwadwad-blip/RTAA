"""Check Bellevue School's measured roof fit and generated visual geometry."""

from pathlib import Path
import sys
import unittest

import numpy as np
from shapely.geometry import Polygon, box
from shapely import union_all

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from church_hill_roof_residuals import INVENTORY, predicted_height
from church_hill_school_roof import BUILDING_ID, EVIDENCE, fit, geometry, plan, roof_height
from world_pipeline_core import fingerprint, read


class SchoolRoofTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.review = read(ROOT / "data/church_hill_roof_reviews.json")["school_roof_review"]

    def sample(self, reverse=False):
        x, z = np.meshgrid(np.arange(.25, 67, .5), np.arange(-43.75, 0, .5))
        points = np.c_[x.ravel(), z.ravel()]
        slope = -.5 if reverse else .5
        sheets = [(slope, 61.4 - 35 * slope), (-slope, 61.4 + 35 * slope)]
        y = roof_height(points, 54.2, 58.9, sheets, 35, [24, 46, -37, -10], self.review["retained_pockets_m"])
        return np.c_[points, y + .025 * np.sin(3 * points[:, 0])]

    def test_fit_distinguishes_two_slopes_from_flat_control(self):
        fitted = fit(self.sample(), 54.2, self.review)
        self.assertAlmostEqual(fitted["ridge_m"], 35, delta=.06)
        self.assertAlmostEqual(fitted["ridge_y_m"], 61.4, delta=.06)
        self.assertAlmostEqual(fitted["flat_m"], 58.9, delta=.05)
        self.assertLess(fitted["p90_fitted_m"], fitted["p90_flat_only_m"] / 3)
        self.assertGreater(fitted["held_out_cells"], 1000)

    def test_reverse_pitches_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "pitch directions"):
            fit(self.sample(reverse=True), 54.2, self.review)

    def test_geometry_covers_raised_area_and_keeps_original_pockets(self):
        fitted = fit(self.sample(), 54.2, self.review)
        footprint = box(0, -44, 67, 0)
        faces, closures, area, retained = geometry(footprint, np.zeros(2), np.eye(2), 54.2, fitted)
        caps = [Polygon([(p[0], p[2]) for p in face]) for face in faces]
        self.assertAlmostEqual(sum(p.area for p in caps), area, delta=.01)
        self.assertAlmostEqual(union_all(caps).area, area, delta=.01)
        self.assertAlmostEqual(area + retained, footprint.area, delta=.001)
        self.assertGreater(retained, 20)
        for triangle in closures:
            a, b, c = np.asarray(triangle)
            self.assertGreater(np.linalg.norm(np.cross(b - a, c - a)), .000001)
        values = predicted_height(np.array([[35, -22], [27, -40], [10, -2]]), 54.2,
                                  raised={"roof_triangles_xyz": faces})
        np.testing.assert_allclose(values, [61.4, 54.2, 58.9], atol=.06)

    def test_real_evidence_repeats_and_rejects_stale_footprint(self):
        if not EVIDENCE.is_file() or not INVENTORY.is_file():
            self.skipTest("Requires the cached Bellevue School survey")
        building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
        sample = read(EVIDENCE)
        original = plan(building, sample, sample, self.review)
        repeated = plan(building, sample, sample, self.review)
        self.assertEqual(fingerprint(original), fingerprint(repeated))
        self.assertLess(original["support"]["p90_fitted_m"], .75)
        self.assertGreater(len(original["closure_triangles_xyz"]), 30)
        with self.assertRaisesRegex(ValueError, "stale"):
            plan(building, sample, sample | {"footprint_signature": "changed"}, self.review)


if __name__ == "__main__":
    unittest.main()
