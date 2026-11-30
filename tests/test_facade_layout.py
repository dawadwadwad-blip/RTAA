import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import facade_layout as facade


class FacadeLayoutTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = facade.load_json(facade.RULES)
        cls.rules = cls.catalog["districts"]["Church Hill"]

    def test_catalog_is_structurally_sound(self):
        self.assertEqual(facade.validate_rules(self.catalog), [])

    def test_bays_sum_to_the_frontage(self):
        for width in (3.2, 4.8, 7.8, 9.0, 11.2, 18.4):
            plan = facade.layout(width, self.rules, "row-01", "Church Hill")
            self.assertAlmostEqual(sum(bay["width_m"] for bay in plan["bays"]), width, places=6)
            self.assertEqual(facade.validate_layout(plan, width, self.rules), [])

    def test_interior_bays_hold_the_target_width(self):
        plan = facade.layout(11.2, self.rules, "row-02", "Church Hill")
        interior = [bay["width_m"] for bay in plan["bays"] if bay["role"] == "interior"]
        self.assertTrue(interior)
        for value in interior:
            self.assertAlmostEqual(value, self.rules["target_bay_width_m"], places=6)

    def test_only_end_bays_absorb_the_remainder(self):
        plan = facade.layout(7.9, self.rules, "row-03", "Church Hill")
        widths = [bay["width_m"] for bay in plan["bays"]]
        self.assertNotAlmostEqual(widths[0], self.rules["target_bay_width_m"], places=6)
        self.assertAlmostEqual(widths[0], widths[-1], places=6)

    def test_generation_is_deterministic(self):
        first = facade.layout(9.0, self.rules, "row-04", "Church Hill")
        second = facade.layout(9.0, self.rules, "row-04", "Church Hill")
        self.assertEqual(first, second)
        self.assertEqual(first["provenance"]["seed"], second["provenance"]["seed"])

    def test_identity_changes_variation_but_not_bay_geometry(self):
        alpha = facade.layout(9.0, self.rules, "row-05", "Church Hill")
        beta = facade.layout(9.0, self.rules, "row-06", "Church Hill")
        self.assertNotEqual(alpha["provenance"]["seed"], beta["provenance"]["seed"])
        self.assertEqual([bay["width_m"] for bay in alpha["bays"]],
                         [bay["width_m"] for bay in beta["bays"]])

    def test_party_walls_suppress_side_windows(self):
        plan = facade.layout(9.0, self.rules, "row-07", "Church Hill",
                             shared_left=True, shared_right=True)
        self.assertFalse(plan["bays"][0]["side_windows"])
        self.assertFalse(plan["bays"][-1]["side_windows"])
        self.assertTrue(all(bay["side_windows"] for bay in plan["bays"][1:-1]))
        self.assertTrue(plan["bays"][0]["party_wall"])

    def test_narrow_frontage_is_flagged_not_faked(self):
        plan = facade.layout(1.4, self.rules, "shed-01", "Church Hill")
        self.assertEqual(plan["bay_count"], 1)
        self.assertIn("narrow_frontage", plan["warnings"])
        self.assertAlmostEqual(plan["bays"][0]["width_m"], 1.4, places=6)

    def test_corner_chamfer_follows_the_district_rule(self):
        church_hill = facade.layout(9.0, self.rules, "corner-01", "Church Hill", corner=True)
        shockoe = facade.layout(9.0, self.catalog["districts"]["Shockoe Bottom"],
                                "corner-02", "Shockoe Bottom", corner=True)
        self.assertTrue(church_hill["chamfered_entry"])
        self.assertFalse(shockoe["chamfered_entry"])
        self.assertEqual(church_hill["entrance_bay"], 0)

    def test_invalid_width_is_rejected(self):
        for width in (0.0, -2.0):
            with self.assertRaises(ValueError):
                facade.layout(width, self.rules, "bad", "Church Hill")

    def test_rule_catalog_rejects_inverted_width_bands(self):
        broken = copy.deepcopy(self.catalog)
        broken["districts"]["Church Hill"]["min_bay_width_m"] = 4.0
        problems = facade.validate_rules(broken)
        self.assertTrue(any("min_bay_width_m" in problem for problem in problems))

    def test_rule_catalog_rejects_a_missing_field(self):
        broken = copy.deepcopy(self.catalog)
        del broken["districts"]["The Fan"]["roof_forms"]
        problems = facade.validate_rules(broken)
        self.assertTrue(any("missing roof_forms" in problem for problem in problems))

    def test_validator_catches_a_broken_plan(self):
        plan = facade.layout(11.2, self.rules, "row-08", "Church Hill")
        plan["bays"][0]["width_m"] += 0.5
        self.assertTrue(any("sum to" in problem
                            for problem in facade.validate_layout(plan, 11.2, self.rules)))

    def test_end_bays_outside_the_band_are_flagged_not_faked(self):
        rules = dict(self.rules)
        rules["max_bay_width_m"] = 2.7
        plan = facade.layout(9.0, rules, "narrow-band", "Church Hill")
        self.assertIn("end_bay_out_of_band", plan["warnings"])
        self.assertAlmostEqual(sum(bay["width_m"] for bay in plan["bays"]), 9.0, places=6)


if __name__ == "__main__":
    unittest.main()
