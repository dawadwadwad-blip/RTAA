import unittest
from unittest.mock import patch
from tools import rva_review as review


class ReviewTests(unittest.TestCase):
    def test_lookup_and_camera(self):
        with patch.object(review, "capture_viewpoint", return_value={}) as render:
            self.assertEqual(review.capture_building("1205 N. 26th St.")["building_id"], "CH-755104121")
            x, z, heading = render.call_args.args
            self.assertAlmostEqual(x, 1006, places=1)
            self.assertAlmostEqual(z, -801.83, places=1)
            self.assertAlmostEqual(heading, 129.36, places=1)

    def test_invalid_inputs(self):
        for args in [dict(heading=float("nan")), dict(heading=0, pitch=91)]:
            with self.assertRaises(ValueError):
                review.capture_viewpoint(0, 0, **args)
        with self.assertRaises(ValueError):
            review.inspect_building("Unknown Road")
        with self.assertRaises(ValueError):
            review.inspect_road(0, 0, 0, 101)

    def test_gap_is_not_a_step(self):
        rows = [{"offset_m": i, "road": {} if y is None else {"y": y}}
                for i, y in enumerate([0, 1, None, 20])]
        with patch.object(review, "run_view", return_value={"samples": rows}):
            result = review.inspect_road(0, 0, 0)
            self.assertEqual(result["missing_offsets"], [2])
            self.assertEqual(result["max_adjacent_height_change_m"], 1)
