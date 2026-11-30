"""Check that the photographed eave and the rising roof stay distinct."""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from church_hill_blue_roof import fit_bands


def measured_bands():
    sections = (
        (np.arange(.25,2.0,.5), lambda x: 34.92),
        (np.arange(2.75,13.7,.5), lambda x: 41.625),
        (np.arange(13.75,24.6,.5), lambda x: 41.464+.042*x),
        (np.arange(25.25,27.0,.5), lambda x: 35.42),
    )
    points = [[x, across, height(x)] for stations,height in sections for x in stations
              for across in (-.35,-.75,-1.15,-1.55)]
    points.extend([[x,-3,43.3] for x in range(3,24)])
    return np.array(points)


class BlueRoofTests(unittest.TestCase):
    def test_four_sections_ignore_ambiguous_rear_band(self):
        seams,bands = fit_bands(measured_bands())
        np.testing.assert_allclose(seams,[2.25,13.5,24.75])
        self.assertAlmostEqual(bands[1]["intercept"],41.625)
        self.assertAlmostEqual(bands[2]["rate"],.042)
        self.assertAlmostEqual(bands[3]["intercept"],35.42)

    def test_missing_end_cells_are_insufficient(self):
        points = measured_bands()
        with self.assertRaisesRegex(ValueError, "too few"):
            fit_bands(points[points[:,0]>2.5])


if __name__ == "__main__":
    unittest.main()
