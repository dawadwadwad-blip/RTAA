"""Closed roof-model geometry regression tests."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
import numpy as np
from shapely.geometry import box
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from church_hill_roof_segments import segment
from roof_plane_proposals import propose
from fitted_roof_shells import fit, audit, export_glb

class FittedRoofTests(unittest.TestCase):
    def model(self,hole=False):
        points=[[x+.5,z+.5,10] for x in range(0,8,2) for z in range(0,8,2)
                if not (hole and x in (2,4) and z in (2,4))]
        group,=segment(points,box(0,0,8,8))["groups"]
        return fit(group,propose(group,box(0,0,8,8)),box(0,0,8,8),0)

    def test_volume_is_closed_and_consistently_oriented(self):
        shell=self.model()
        self.assertEqual(shell["status"],"fitted_review")
        self.assertTrue(shell["quality"]["watertight"])
        self.assertTrue(shell["quality"]["consistent_winding"])
        self.assertAlmostEqual(shell["quality"]["volume_m3"],640,places=2)

    def test_hole_remains_open_in_plan_and_closed_in_volume(self):
        shell=self.model(True)
        self.assertEqual(shell["status"],"fitted_review")
        self.assertAlmostEqual(shell["quality"]["volume_m3"],480,places=2)

    def test_missing_face_fails_manifold_audit(self):
        shell=self.model()
        faces=[face for group in shell["surfaces"].values() for face in group]
        self.assertFalse(audit(faces[:-1])["watertight"])

    def test_export_repeats_exact_bytes(self):
        shell=self.model()
        with tempfile.TemporaryDirectory(dir=Path(__file__).resolve().parents[1]/"outputs") as folder:
            a,b=Path(folder)/"a.glb",Path(folder)/"b.glb"
            export_glb(a,[shell],[0,0]);export_glb(b,[shell],[0,0])
            self.assertEqual(a.read_bytes(),b.read_bytes())
            self.assertEqual(a.read_bytes()[:4],b"glTF")

if __name__=="__main__":
    unittest.main()
