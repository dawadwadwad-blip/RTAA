"""Roof-seam geometry and evidence separation regression checks."""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from church_hill_apartment_roof import classify, fit_stations, score


class ApartmentSeamTests(unittest.TestCase):
    def test_l_seam_recovers_both_levels_on_unseen_cells(self):
        points = np.array([(x,z) for x in range(1,79,2) for z in range(-21,0,2)])
        expected = (points[:,0]>=70)|((points[:,0]>=47)&(points[:,1]>=-10))
        parity = np.floor(points/2).astype(int).sum(axis=1)%2
        for part in (0,1):
            train = parity==part
            stations = fit_stations(points[train],expected[train])
            recalls = score(classify(points[~train],stations),expected[~train])
            self.assertGreaterEqual(min(recalls),.96)
            np.testing.assert_array_equal(stations,fit_stations(points[train],expected[train]))

    def test_corner_inside_the_step_stays_on_the_high_level(self):
        points = np.array([[47,-11],[46,-9],[47,-10],[70,-21],[69,-21]])
        np.testing.assert_array_equal(classify(points,(47,70,-10)),[False,False,True,True,False])


if __name__=="__main__":
    unittest.main()
