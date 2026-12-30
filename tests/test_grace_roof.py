"""Verify the East Grace hip envelope, footprint clearance and repeatability."""

from pathlib import Path
import sys
import unittest

import numpy as np
from shapely import union_all
from shapely.geometry import LineString, Polygon, shape

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from church_hill_grace_roof import BUILDING_ID, EVIDENCE, envelope, plan, plane_clip, robust_fit
from church_hill_roof_residuals import INVENTORY, SURVEY, predicted_height
from world_pipeline_core import fingerprint, read


class GraceRoofTests(unittest.TestCase):
    def test_hip_envelope_uses_all_four_planes(self):
        planes = [(0, -.5, 57), (0, .5, 63), (.5, 0, 56), (-.5, 0, 74)]
        positions = np.array([[18, -6], [18, 0], [18, -12], [1, -6], [30, -6]])
        np.testing.assert_allclose(envelope(positions, planes), [60, 57, 57, 56.5, 59])

    def test_half_plane_clips_a_roof_sector_and_rejects_absent_support(self):
        triangle = plane_clip((0, 0, 5, 5), (1, 1, -5))
        self.assertAlmostEqual(triangle.area, 12.5)
        self.assertTrue(plane_clip((0, 0, 5, 5), (0, 0, 1)).is_empty)
        self.assertEqual(plane_clip((0, 0, 5, 5), (0, 0, 0)).area, 25)

    def test_robust_fit_rejects_high_returns_and_singular_samples(self):
        x = np.linspace(0, 12, 120)
        heights = 55 + .45 * x
        heights[[2, 36, 87, 119]] += 6
        values, error = robust_fit(np.c_[x, np.ones(len(x))], heights)
        np.testing.assert_allclose(values, [.45, 55], atol=.001)
        self.assertLess(error, .001)
        with self.assertRaisesRegex(ValueError, "underdetermined"):
            robust_fit(np.ones((120, 2)), heights)

    def test_saved_fit_preserves_lower_and_shared_walls(self):
        if not all(path.is_file() for path in (INVENTORY, SURVEY, EVIDENCE)):
            self.skipTest("Requires the cached East Grace survey")
        building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
        source, = [row for row in read(SURVEY)["buildings"] if row["building_id"] == BUILDING_ID]
        survey = read(EVIDENCE)
        settings = read(ROOT / "data/church_hill_roof_reviews.json")["grace_roof_review"]
        first = plan(building, source, survey, settings)
        self.assertEqual(fingerprint(first), fingerprint(plan(building, source, survey, settings)))
        polygons = [Polygon([(v[0], v[2]) for v in face]) for face in first["roof_triangles_xyz"]]
        outline = shape(building["footprint_xz"])
        unique_area = union_all(polygons).area
        self.assertAlmostEqual(first["area_m2"], unique_area, delta=.003)
        self.assertAlmostEqual(sum(p.area for p in polygons), unique_area, delta=.003)
        self.assertAlmostEqual(unique_area + first["retained_area_m2"], outline.area, delta=.004)
        edges = [LineString([wall["a_xz"], wall["b_xz"]]) for wall in building["walls"] if wall["shared"]]
        self.assertTrue(all(p.distance(edge) >= .349 for p in polygons for edge in edges))
        self.assertTrue(all(outline.buffer(.001).covers(p) for p in polygons))
        forecast = predicted_height(np.array([first["probe_xz"]]), first["prior_roof_m"], raised=first)
        self.assertAlmostEqual(float(forecast[0]), first["support"]["mid_ridge_y_m"], delta=.005)
        with self.assertRaisesRegex(ValueError, "stale"):
            plan(building, source, survey | {"ground_stable": False}, settings)


if __name__ == "__main__":
    unittest.main()
