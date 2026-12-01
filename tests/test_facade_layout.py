import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "tests/fixtures/facade_layout_row.json"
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

    def test_adjacent_row_uses_shared_party_walls(self):
        fixture = facade.load_json(FIXTURE)
        row = facade.layout_row(fixture["frontages"], self.rules, fixture["district"])
        self.assertEqual(facade.validate_row(row, self.rules), [])
        self.assertAlmostEqual(row["total_width_m"], 28.6, places=6)
        self.assertEqual([wall["offset_m"] for wall in row["party_walls"]], [9.0, 21.4])
        for plan in row["buildings"]:
            self.assertAlmostEqual(sum(bay["width_m"] for bay in plan["bays"]),
                                   plan["width_m"], places=6)
            self.assertEqual(facade.validate_layout(plan, plan["width_m"], self.rules), [])
        self.assertTrue(row["buildings"][0]["bays"][-1]["party_wall"])
        self.assertFalse(row["buildings"][0]["bays"][-1]["side_windows"])
        self.assertTrue(row["buildings"][-1]["bays"][0]["party_wall"])
        self.assertFalse(row["buildings"][-1]["bays"][0]["side_windows"])
        self.assertTrue(row["buildings"][0]["bays"][0]["side_windows"])
        self.assertTrue(row["buildings"][-1]["bays"][-1]["side_windows"])

    def test_row_requires_and_records_differing_grades(self):
        fixture = facade.load_json(FIXTURE)
        row = facade.layout_row(fixture["frontages"], self.rules, fixture["district"])
        self.assertEqual([step["step_m"] for step in row["grade_steps"]], [0.4, -0.7])
        self.assertAlmostEqual(row["relief_m"], 0.7, places=6)
        self.assertEqual([plan["grade_m"] for plan in row["buildings"]],
                         [12.0, 12.4, 11.7])
        with self.assertRaises(ValueError):
            facade.layout_row([{"building_id": "no-grade", "width_m": 9.0}],
                              self.rules, "Church Hill")

    def test_uncertain_openings_stay_inferred_not_reviewed(self):
        fixture = facade.load_json(FIXTURE)
        row = facade.layout_row(fixture["frontages"], self.rules, fixture["district"])
        openings = [plan["openings"] for plan in row["buildings"]]
        self.assertEqual(openings[0]["status"], "partial")
        self.assertEqual([evidence["count"] for evidence in openings[0]["reviewed"]], [2])
        self.assertTrue(all(evidence["source"] == "reviewed"
                            for evidence in openings[0]["reviewed"]))
        self.assertEqual(row["buildings"][0]["bays"][0]["window_count"], 2)
        self.assertEqual(openings[1]["status"], "unknown")
        self.assertEqual([evidence["bay"] for evidence in openings[1]["unknown"]], [1])
        self.assertTrue(all(evidence["count"] == 0 for evidence in openings[1]["unknown"]))
        self.assertEqual(row["buildings"][1]["bays"][1]["window_count"], 0)
        self.assertEqual(openings[2]["status"], "inferred")
        self.assertTrue(all(evidence["source"] == "procedural"
                            for evidence in openings[2]["inferred"]))
        self.assertIn("row-b: uncertain_openings", row["warnings"])
        with self.assertRaises(ValueError):
            facade.opening_summary(row["buildings"][2],
                                   [{"bay": 1, "status": "guessed", "count": 1}])
        with self.assertRaises(ValueError):
            facade.opening_summary(row["buildings"][2],
                                   [{"bay": 1, "status": "unknown", "count": 1}])
        with self.assertRaises(ValueError):
            facade.opening_summary(row["buildings"][2],
                                   [{"bay": 99, "status": "unknown"}])

    def test_row_validator_catches_tampered_claims(self):
        fixture = facade.load_json(FIXTURE)

        def reload_row():
            return facade.layout_row(fixture["frontages"], self.rules, fixture["district"])

        row = reload_row()
        row["buildings"][0]["bays"][-1]["side_windows"] = True
        self.assertTrue(any("party wall" in problem
                            for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["grade_steps"][0]["step_m"] = 9.0
        self.assertTrue(any("grade steps" in problem
                            for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["buildings"][0]["openings"]["reviewed"][0]["source"] = "procedural"
        self.assertTrue(any("reviewed" in problem for problem in facade.validate_layout(
            row["buildings"][0], 9.0, self.rules)))
        row = reload_row()
        del row["buildings"][0]["grade_m"]
        self.assertTrue(any("grade" in problem for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["buildings"][1] = "broken"
        self.assertTrue(any("plan object" in problem
                            for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["relief_m"] = 99.0
        self.assertTrue(any("relief" in problem for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["party_walls"][0]["left"] = "wrong"
        self.assertTrue(any("identities" in problem
                            for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["buildings"][1]["openings"]["inferred"][0]["status"] = "reviewed"
        self.assertTrue(any("inferred" in problem for problem in facade.validate_layout(
            row["buildings"][1], row["buildings"][1]["width_m"], self.rules)))
        row = reload_row()
        row["buildings"][0]["bays"][0]["window_count"] = 9
        self.assertTrue(any("window_count" in problem for problem in facade.validate_layout(
            row["buildings"][0], row["buildings"][0]["width_m"], self.rules)))
        for malformed in (None, [], "x"):
            self.assertTrue(facade.validate_row(malformed, self.rules))
        self.assertTrue(facade.validate_layout("x", 9.0, self.rules))
        row = reload_row()
        row["total_width_m"] = "x"
        self.assertTrue(any("total_width_m" in problem
                            for problem in facade.validate_row(row, self.rules)))
        row = reload_row()
        row["buildings"][0]["provenance"] = "x"
        self.assertTrue(any("provenance" in problem for problem in facade.validate_layout(
            row["buildings"][0], row["buildings"][0]["width_m"], self.rules)))
        row = reload_row()
        del row["buildings"][0]["bays"][0]["width_m"]
        self.assertTrue(any("width_m" in problem for problem in facade.validate_layout(
            row["buildings"][0], row["buildings"][0]["width_m"], self.rules)))


if __name__ == "__main__":
    unittest.main()
