"""Check the three-section Old Bellevue fit and its original-footprint bounds."""

from pathlib import Path
import sys
import unittest

import numpy as np
from shapely import union_all
from shapely.geometry import Polygon, shape

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from church_hill_old_bellevue import BUILDING_ID, EVIDENCE, fit, plan, section
from church_hill_roof_residuals import INVENTORY, SURVEY, predicted_height
from church_hill_school_roof import wall_frame
from world_pipeline_core import fingerprint, read


class OldBellevueRoofTests(unittest.TestCase):
    def test_section_roles_and_boundary_precedence(self):
        points = np.array([(4, 6), (5, 5), (5, 3), (5, 0), (1, 6)])
        np.testing.assert_array_equal(section(points, [4, 3, 2], 5), [2, 2, 0, 1, 1])
        np.testing.assert_array_equal(section(points, [4, 3, 2], 5, use_return=False), [2, 2, 1, 1, 1])

    def test_fit_rejects_invalid_training_support(self):
        samples = np.tile([3, 4, 47], (300, 1))
        with self.assertRaisesRegex(ValueError, "training samples"):
            fit(samples, np.arange(len(samples)) % 2, 5, 48, [(2, 6), (2, 6), (1, 3)])

    def test_fit_rejects_empty_validation_section(self):
        training = np.repeat([[5, 8, 49], [5, 3, 45], [0, 0, 46]], 60, axis=0)
        held = np.tile([0, 0, 46], (120, 1))
        points = np.concatenate([training, held])
        parity = np.repeat([0, 1], [len(training), len(held)])
        with self.assertRaisesRegex(ValueError, "held-out samples"):
            fit(points, parity, 5, 48, [(3, 4), (3, 4), (1, 2)])

    def test_measured_plan_matches_saved_cells_and_mapped_bounds(self):
        if not all(path.is_file() for path in (INVENTORY, SURVEY, EVIDENCE)):
            self.skipTest("Requires the cached Old Bellevue survey")
        building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
        observation, = [row for row in read(SURVEY)["buildings"] if row["building_id"] == BUILDING_ID]
        survey = read(EVIDENCE)
        settings = read(ROOT / "data/church_hill_roof_reviews.json")["old_bellevue_roof_review"]
        result = plan(building, observation, survey, settings)
        self.assertEqual(fingerprint(result), fingerprint(plan(building, observation, survey, settings)))
        support = result["support"]
        faces = result["segmented_roof"]["roof_triangles_xyz"]
        polygons = [Polygon([(vertex[0], vertex[2]) for vertex in face]) for face in faces]
        outline = shape(building["footprint_xz"])
        clipped = union_all(polygons)
        self.assertAlmostEqual(clipped.area, sum(poly.area for poly in polygons), delta=.004)
        self.assertAlmostEqual(clipped.area + support["areas_m2"][0], outline.area, delta=.006)
        self.assertTrue(outline.buffer(.001).covers(clipped))
        self.assertLess(support["three_level"]["p90_absolute_m"], support["two_level"]["p90_absolute_m"])
        self.assertLess(support["three_level"]["p90_absolute_m"], support["original"]["p90_absolute_m"])
        points = np.asarray(survey["points_xzy"])
        origin, basis = wall_frame(building, settings["axis_edge"])
        classes = section((points[:, :2] - origin) @ basis, support["cuts_m"], support["service_join_z_m"])
        forecast = predicted_height(points[:, :2], result["prior_roof_m"], replacement=result)
        for index, height in enumerate(support["roof_levels_m"]):
            self.assertAlmostEqual(float(np.median(forecast[classes == index])), height, delta=.001)
        eligible = {wall["id"] for wall in building["walls"] if wall["street_facing"] and wall["length_m"] >= 3}
        self.assertEqual(set(result["frontage_roofs_m"]), eligible)
        self.assertEqual(set(result["frontage_roofs_m"].values()), {support["roof_levels_m"][1]})
        self.assertEqual(result["survey_hash"], fingerprint(survey))
        with self.assertRaisesRegex(ValueError, "stale"):
            plan(building, observation, survey | {"ground_stable": False}, settings)


if __name__ == "__main__":
    unittest.main()
