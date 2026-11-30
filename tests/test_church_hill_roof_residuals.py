"""Regression checks for roof-height diagnostics and their evidence gates."""

from pathlib import Path
import sys
import unittest

import numpy as np
from shapely.geometry import box, mapping, Polygon

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from church_hill_roof_residuals import audit_building, patches, predicted_height, source_tiles


class RoofResidualTests(unittest.TestCase):
    def test_level_overrides_respect_front_and_upper_polygons(self):
        xz = np.array([[.5, .5], [1.5, .5], [2.5, .5]])
        outline = [(0, 0), (2, 0), (2, 2), (0, 2)]
        np.testing.assert_array_equal(predicted_height(xz, 10), [10, 10, 10])
        np.testing.assert_array_equal(predicted_height(xz, 10, addition={"boundary_xz": outline, "roof_m": 13}), [13, 13, 10])
        np.testing.assert_array_equal(predicted_height(xz, 10, replacement={"roof_m": 8}), [8, 8, 8])
        np.testing.assert_array_equal(predicted_height(xz, 10, replacement={
            "roof_m": 8, "high_boundary_xz": outline, "high_roof_m": 13}), [13, 13, 8])
        with self.assertRaisesRegex(ValueError, "Conflicting"):
            predicted_height(xz, 10, {"boundary_xz": outline, "roof_m": 13}, {"roof_m": 8})

    def test_stepped_plane_uses_actual_triangle_at_each_sample(self):
        shape = {"blue_surfaces": [{"roof": [[[0, 10, 0], [2, 12, 0], [0, 10, 2]],
                                             [[2, 13, 0], [2, 13, 2], [0, 13, 2]]]}]}
        np.testing.assert_allclose(predicted_height(np.array([[.5, .5], [1, 1], [1.75, .75]]), 8, replacement=shape),
                                   [10.5, 13, 13])
        with self.assertRaisesRegex(ValueError, "do not cover"):
            predicted_height(np.array([[50, 50]]), 10, replacement=shape)

    def test_neighbor_mask_and_terrain_height_transform(self):
        footprint = box(0, 0, 4, 4)
        near_neighbor = box(1.3, 1.3, 1.9, 1.9)
        building = {"id": "test", "roof_m": 10, "footprint_xz": mapping(footprint)}
        survey = {"ground_control": {"cells": 20, "spread_m": .05, "dem_minus_lidar_m": 1}}
        roof = np.array([[.25, 1, 19], [1.6, 1.6, 19], [2.55, 2.55, 9],
                         [2.57, 2.52, 9], [2.55, 3.05, 11], [3.05, 2.55, 7]])
        audit = audit_building(building, footprint, near_neighbor, roof, survey)
        self.assertEqual(audit["cell_counts"], {"edge": 2, "within": 1, "above": 1, "below": 1})
        self.assertEqual(audit["neighbor_mask_cells"], 1)
        self.assertEqual(audit["playable"]["cells"], 3)

    def test_sparse_and_single_scan_cells_do_not_form_supported_groups(self):
        points = np.array([[x * .5 + .25, z * .5 + .25, 12] for x in range(4) for z in range(4)])
        residual = np.full(len(points), 2)
        self.assertEqual(patches(points[:4], residual[:4], np.full(4, "above"), True), [])
        fitted = patches(points, residual, np.full(len(points), "above"), True)
        self.assertEqual(fitted[0]["status"], "review")
        self.assertEqual(fitted[0]["split_cells"], [8, 8])
        held = patches(points, residual, np.full(len(points), "above"), False)
        self.assertEqual(held[0]["status"], "hold")

    def test_opposite_sign_and_height_discontinuity_never_merge(self):
        points = np.array([[x * .5 + .25, z * .5 + .25, 12 if x < 2 else 14]
                           for x in range(4) for z in range(4)])
        only_above = patches(points, np.full(len(points), 2), np.full(len(points), "above"), True)
        self.assertEqual([row["cells"] for row in only_above], [8, 8])
        signs = np.array(["above"] * 8 + ["below"] * 8)
        residual = np.array([2] * 8 + [-2] * 8)
        self.assertEqual([row["kind"] for row in patches(points, residual, signs, True)], ["above", "below"])

    def test_preview_budget_keeps_all_available_classes(self):
        footprint = box(0, 0, 20, 20)
        building = {"id": "test", "roof_m": 10, "footprint_xz": mapping(footprint)}
        survey = {"ground_control": {"cells": 20, "spread_m": .05, "dem_minus_lidar_m": 0}}
        roof = np.array([[x * .5 + .25, z * .5 + .25, 8 + (x % 3) * 2]
                         for x in range(40) for z in range(40)])
        audit = audit_building(building, footprint, Polygon(), roof, survey)
        sizes = [len(group) for group in audit["preview_xzy_residual_m"].values()]
        self.assertTrue(all(0 < size <= 60 for size in sizes))
        self.assertEqual(sum(audit["cell_counts"].values()), len(roof))

    def test_source_lock_rejects_duplicate_or_outside_tile_paths(self):
        for names in (["../outside.laz"], ["same.laz", "same.laz"]):
            with self.assertRaisesRegex(ValueError, "Invalid roof tile names"):
                source_tiles({"tiles": [{"file": name} for name in names]})


if __name__ == "__main__":
    unittest.main()
