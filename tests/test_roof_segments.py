"""Regression checks for disconnected roofs, local slopes and malformed measurements."""
from pathlib import Path
import sys
import unittest

import numpy as np
from shapely.geometry import box

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from church_hill_roof_segments import segment


class RoofSegmentTests(unittest.TestCase):
    def test_adjacent_plateaus_remain_distinct(self):
        points=[[x+.5,z+.5,10 if x<6 else 13] for x in range(0,12,2) for z in range(0,8,2)]
        result=segment(points,box(0,0,12,8))
        self.assertEqual([g["cell_count"] for g in result["groups"]],[12,12])
        self.assertEqual([g["median_y_m"] for g in result["groups"]],[10,13])
        self.assertEqual(result["sampled_fraction"],1)
        self.assertEqual(result,segment(points,box(0,0,12,8)))

    def test_plane_reports_slope_instead_of_flat_roof(self):
        points=[[x+.5,z+.5,10+.1*(x+.5)] for x in range(0,12,2) for z in range(0,8,2)]
        group,=segment(points,box(0,0,12,8))["groups"]
        self.assertAlmostEqual(group["slope_degrees"],5.711,places=3)
        self.assertEqual(group["plane_residual_p90_m"],0)

    def test_gap_breaks_same_height_and_sparse_samples_stay_flagged(self):
        points=[[x+.5,z+.5,10] for x in (0,2,8,10) for z in (0,2)]
        result=segment(points,box(0,0,12,8))
        self.assertEqual(len(result["groups"]),2)
        self.assertTrue(all(g["status"]=="sparse_samples" for g in result["groups"]))
        self.assertGreater(result["uncovered_area_m2"],0)

    def test_duplicate_nonfinite_and_outside_samples_fail(self):
        for points in ([[.5,.5,10],[.6,.6,10]],[[.5,.5,float("nan")]],[[20,20,10]]):
            with self.subTest(points=points),self.assertRaises(ValueError):
                segment(points,box(0,0,12,8))

    def test_plane_proposal_covers_mask_without_extrapolating(self):
        from roof_plane_proposals import propose
        points=[[x+.5,z+.5,10+.1*x] for x in range(0,12,2) for z in range(0,8,2)]
        group,=segment(points,box(0,0,12,8))["groups"]
        result=propose(group,box(0,0,12,8))
        self.assertEqual(result["status"],"preview")
        self.assertEqual(result["area_m2"],96)
        self.assertFalse(result["gameplay_approved"])
        self.assertEqual(result,propose(group,box(0,0,12,8)))
        for face in result["triangles_xyz"]:
            self.assertTrue(all(0<=v[0]<=12 and 0<=v[2]<=8 for v in face))

    def test_sparse_or_noisy_proposal_is_held(self):
        from roof_plane_proposals import propose
        points=[[x+.5,z+.5,10] for x in range(0,12,2) for z in range(0,8,2)]
        group,=segment(points,box(0,0,12,8))["groups"]
        group["plane_residual_p90_m"]=.8
        result=propose(group,box(0,0,12,8))
        self.assertEqual(result["status"],"hold")
        self.assertEqual(result["triangles_xyz"],[])
        self.assertIn("plane_residual_above_0.25m",result["reasons"])

    def test_proposal_preserves_unsampled_hole(self):
        from roof_plane_proposals import propose
        from shapely.geometry import Polygon, Point
        points=[[x+.5,z+.5,10] for x in range(0,8,2) for z in range(0,8,2)
                if not (x in (2,4) and z in (2,4))]
        group,=segment(points,box(0,0,8,8))["groups"]
        proposal=propose(group,box(0,0,8,8))
        self.assertEqual(proposal["status"],"preview")
        self.assertEqual(proposal["area_m2"],48)
        for face in proposal["triangles_xyz"]:
            self.assertFalse(Polygon([(v[0],v[2]) for v in face]).contains(Point(4,4)))


if __name__=="__main__":
    unittest.main()
