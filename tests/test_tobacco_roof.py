"""Require coherent ATC roof patches and keep protected or ambiguous areas out."""

from pathlib import Path
import sys
import unittest

import numpy as np
from shapely import union_all
from shapely.geometry import Polygon, shape

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from church_hill_roof_residuals import DEST as AUDIT_DIR, INVENTORY, PLAN
from church_hill_tobacco_roof import BUILDING_ID, fit, pop_rectangle, stable_heights
from world_pipeline_core import fingerprint, read


class TobaccoRoofTests(unittest.TestCase):
    def test_height_bands_reject_extreme_low_and_high_returns(self):
        samples = np.r_[np.linspace(29.8, 30.2, 1000), np.linspace(36.9, 37.1, 200),
                        np.linspace(39.8, 40.2, 380), np.linspace(55.8, 56.2, 1000)]
        np.testing.assert_allclose(stable_heights(samples, 32, 45), [37, 40], atol=.08)

    def test_candidate_rectangle_does_not_bridge_a_gap(self):
        mask = np.ones((8, 20), dtype=bool)
        mask[:, 7:12] = False
        self.assertEqual(pop_rectangle(mask), (64, 12, 20, 0, 8))
        self.assertEqual(pop_rectangle(mask), (56, 0, 7, 0, 8))
        self.assertIsNone(pop_rectangle(mask))

    def test_candidate_rectangle_rejects_thin_or_sparse_geometry(self):
        self.assertIsNone(pop_rectangle(np.ones((2, 120), dtype=bool)))
        self.assertIsNone(pop_rectangle(np.ones((3, 8), dtype=bool)))

    def test_current_site_is_reproducible_and_preserves_the_corner(self):
        audit_path = AUDIT_DIR / "audit.json"
        if not all(path.is_file() for path in (audit_path, INVENTORY, PLAN)):
            self.skipTest("Requires the saved ATC visual plan and LiDAR audit")
        corner, = [row for row in read(PLAN)["additions"] if row["building_id"] == BUILDING_ID]
        building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
        audit, = [row for row in read(audit_path)["buildings"] if row["building_id"] == BUILDING_ID]
        study = fit(audit, building, corner)
        self.assertEqual(fingerprint(study), fingerprint(fit(audit, building, corner)))
        polygons = [Polygon(row["outline_xz"]) for row in study["candidate_patches"]]
        expected = shape(building["footprint_xz"])
        protected = Polygon(corner["boundary_xz"])
        self.assertGreater(len(polygons), 5)
        self.assertEqual(study["status"], "review_only")
        self.assertEqual(study["protected_corner_signature"], fingerprint(corner))
        self.assertTrue(all(expected.buffer(.001).covers(p) and p.distance(protected) > .349 for p in polygons))
        self.assertAlmostEqual(sum(p.area for p in polygons), union_all(polygons).area, delta=.005)
        self.assertLess(study["fit_in_proposed_patches"]["p90_absolute_m"], .5)
        self.assertGreater(study["baseline_in_proposed_patches"]["p90_absolute_m"], 8)
        self.assertEqual({group["reason"] for group in study["hold_groups"]},
                         {"below_roof_envelope", "above_roof_envelope"})
        with self.assertRaisesRegex(ValueError, "current"):
            fit(audit | {"footprint_signature": "stale"}, building, corner)


if __name__ == "__main__":
    unittest.main()
