import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import mission_contract as contract


class MissionContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.design = contract.load_json(contract.DESIGN)
        cls.verbs = set(cls.design["gameplay"]["work_order_verbs"])
        cls.methods = set(cls.design["gameplay"]["method_dial"])
        cls.missions = contract.audit()["missions"]
        cls.mission_id = sorted(cls.missions)[0]
        cls.mission = cls.missions[cls.mission_id]
        cls.cases = contract.load_json(contract.CASES)

    def problems(self, mission):
        return contract.validate_mission(mission, self.verbs, self.methods, self.design)

    def mutated(self):
        return copy.deepcopy(self.mission)

    def test_checked_in_data_satisfies_the_contract(self):
        self.assertEqual(contract.audit()["problems"], [])

    def test_checked_in_mission_keeps_the_expected_corridor(self):
        config = self.mission["verb_config"]
        self.assertEqual(
            (config["start_along_m"], config["finish_along_m"], config["stroke_length_m"]),
            (27.0, 5.0, 0.5),
        )
        strokes = (config["start_along_m"] - config["finish_along_m"]) / config["stroke_length_m"]
        self.assertEqual(round(strokes), 44)

    def test_span_must_be_a_whole_number_of_strokes(self):
        mission = self.mutated()
        mission["verb_config"]["stroke_length_m"] = 0.7
        self.assertTrue(any("whole number of" in problem for problem in self.problems(mission)))

    def test_span_must_finish_below_its_start(self):
        mission = self.mutated()
        mission["verb_config"]["finish_along_m"] = 30.0
        self.assertTrue(any("finish below its start" in problem for problem in self.problems(mission)))

    def test_driver_must_spawn_above_the_start_cone(self):
        mission = self.mutated()
        mission["verb_config"]["spawn_along_m"] = 20.0
        self.assertTrue(any("spawn above the start cone" in problem for problem in self.problems(mission)))

    def test_unknown_verb_is_rejected(self):
        mission = self.mutated()
        mission["verb"] = "demolish"
        self.assertTrue(any("not a v2 Work Order verb" in problem for problem in self.problems(mission)))

    def test_method_must_come_from_the_method_dial(self):
        mission = self.mutated()
        mission["offered_methods"] = ["Extreme"]
        self.assertTrue(any("Method Dial" in problem for problem in self.problems(mission)))

    def test_work_zone_radius_must_shrink_with_strain(self):
        mission = self.mutated()
        mission["zone"]["degraded_radius_m"] = mission["zone"]["radius_m"] + 1
        self.assertTrue(any("degraded_radius_m" in problem for problem in self.problems(mission)))

    def test_corridor_zone_must_ascend(self):
        mission = self.tail()
        mission["zone"]["to_along_m"] = 0.0
        self.assertTrue(any("zone corridor must run" in problem
                            for problem in self.problems(mission)))

    def test_corridor_zone_width_must_shrink_with_strain(self):
        mission = self.tail()
        mission["zone"]["degraded_half_width_m"] = mission["zone"]["half_width_m"] + 1
        self.assertTrue(any("degraded_half_width_m" in problem
                            for problem in self.problems(mission)))

    def test_unknown_zone_shape_is_rejected(self):
        mission = self.tail()
        mission["zone"]["shape"] = "star"
        self.assertTrue(any("not circle or corridor" in problem
                            for problem in self.problems(mission)))

    def test_campaign_district_drift_is_rejected(self):
        mission = self.mutated()
        mission["campaign_ref"]["design_district"] = "Shockoe Bottom"
        self.assertTrue(any("design_district" in problem for problem in self.problems(mission)))

    def test_unapproved_outcome_values_must_stay_null(self):
        mission = self.mutated()
        mission["outcomes"] = {"Kind": {"helped_households": 4}}
        self.assertTrue(any("must stay null" in problem for problem in self.problems(mission)))

    def test_missing_local_source_is_rejected(self):
        mission = self.mutated()
        mission["sources"].append({"kind": "local_file", "ref": "docs/No_Such_Design.md"})
        self.assertTrue(any("source file is missing" in problem for problem in self.problems(mission)))

    def test_trial_drift_is_detected(self):
        corridor = contract.trial_corridor()
        corridor["ROAD_START"] = corridor["ROAD_START"] + 1.0
        problems = contract.trial_agreement(self.mission, corridor, contract.trial_expectations())
        self.assertTrue(any("ROAD_START" in problem for problem in problems))

    def test_trial_piece_expectation_is_guarded(self):
        expectations = contract.trial_expectations()
        expectations["pieces"] = expectations["pieces"] + 1
        problems = contract.trial_agreement(self.mission, contract.trial_corridor(), expectations)
        self.assertTrue(any("pieces" in problem for problem in problems))

    def deliver(self):
        return copy.deepcopy(self.missions["M13"])

    def test_hill_climb_uses_the_deliver_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M13"]["objectives"])
        self.assertEqual(kinds, ["deliver", "reach_warning"])

    def test_objective_kinds_are_per_verb(self):
        mission = self.deliver()
        mission["objectives"][0]["kind"] = "paint_span"
        mission["objectives"][0]["length_m"] = 10.0
        self.assertTrue(any("not valid for the deliver verb" in problem
                            for problem in self.problems(mission)))

    def test_deliver_landmarks_must_ascend(self):
        mission = self.deliver()
        mission["verb_config"]["pull_off_along_m"] = 50.0
        self.assertTrue(any("landmarks must ascend" in problem for problem in self.problems(mission)))

    def test_deliver_route_grades_must_cover_the_offered_methods(self):
        mission = self.deliver()
        del mission["verb_config"]["route_grades"]["Hard"]
        self.assertTrue(any("exactly the offered methods" in problem for problem in self.problems(mission)))

    def test_gentle_route_must_stay_under_the_slip_threshold(self):
        mission = self.deliver()
        mission["verb_config"]["grade_threshold"] = 0.05
        self.assertTrue(any("cannot slip" in problem for problem in self.problems(mission)))

    def test_direct_route_must_exceed_the_slip_threshold(self):
        mission = self.deliver()
        mission["verb_config"]["route_grades"]["Hard"] = 0.06
        self.assertTrue(any("so Hard can slip" in problem for problem in self.problems(mission)))

    def test_deliver_slip_step_must_cap_a_fraction_of_a_second(self):
        mission = self.deliver()
        mission["verb_config"]["slip_step_s"] = 3.0
        self.assertTrue(any("slip_step_s" in problem for problem in self.problems(mission)))

    def swap(self):
        return copy.deepcopy(self.missions["M04"])

    def test_survey_stakes_uses_the_swap_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M04"]["objectives"])
        self.assertEqual(kinds, ["mark_site", "mark_site"])

    def test_swap_objective_must_name_its_site(self):
        mission = self.swap()
        del mission["objectives"][0]["site"]
        self.assertTrue(any("needs the authored site id" in problem
                            for problem in self.problems(mission)))

    def test_swap_sites_must_match_the_objectives(self):
        mission = self.swap()
        mission["objectives"].pop()
        self.assertTrue(any("exactly one mark_site objective" in problem
                            for problem in self.problems(mission)))

    def test_swap_hard_limit_must_match_the_graybox_clamp(self):
        mission = self.swap()
        mission["verb_config"]["hard_time_limit_s"] = 600.0
        self.assertTrue(any("5 to 300 seconds" in problem for problem in self.problems(mission)))

    def test_swap_sites_need_positive_radii(self):
        mission = self.swap()
        mission["verb_config"]["sites"][0]["radius_m"] = 0
        self.assertTrue(any("radius_m must be positive" in problem for problem in self.problems(mission)))

    def test_swap_needs_a_walking_interaction_speed(self):
        mission = self.swap()
        mission["verb_config"]["interact_speed_mps"] = 0
        self.assertTrue(any("slow walking speed" in problem for problem in self.problems(mission)))

    def test_duplicate_swap_sites_are_rejected(self):
        mission = self.swap()
        mission["verb_config"]["sites"][1]["id"] = "stoop_a"
        self.assertTrue(any("duplicate survey site" in problem for problem in self.problems(mission)))

    def patch(self):
        return copy.deepcopy(self.missions["M02"])

    def test_cold_patch_uses_the_patch_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M02"]["objectives"])
        self.assertEqual(kinds, ["fill_pothole", "fill_pothole", "reopen_approach"])

    def test_patch_objective_must_name_its_hole(self):
        mission = self.patch()
        del mission["objectives"][0]["hole"]
        self.assertTrue(any("needs the authored hole id" in problem
                            for problem in self.problems(mission)))

    def test_patch_holes_must_match_the_objectives(self):
        mission = self.patch()
        mission["objectives"].pop(0)
        self.assertTrue(any("exactly one fill_pothole objective" in problem
                            for problem in self.problems(mission)))

    def test_patch_needs_exactly_one_reopen_objective(self):
        mission = self.patch()
        mission["objectives"].pop()
        self.assertTrue(any("exactly one reopen_approach" in problem
                            for problem in self.problems(mission)))

    def test_patch_needs_a_stop_speed(self):
        mission = self.patch()
        mission["verb_config"]["stop_speed_mps"] = 0
        self.assertTrue(any("small positive speed" in problem for problem in self.problems(mission)))

    def test_patch_approach_needs_a_positive_radius(self):
        mission = self.patch()
        mission["verb_config"]["approach"]["radius_m"] = 0
        self.assertTrue(any("approach.radius_m must be positive" in problem
                            for problem in self.problems(mission)))

    def test_duplicate_potholes_are_rejected(self):
        mission = self.patch()
        mission["verb_config"]["holes"][1]["id"] = "pothole_a"
        self.assertTrue(any("duplicate pothole" in problem for problem in self.problems(mission)))

    def tow(self):
        return copy.deepcopy(self.missions["M06"])

    def test_overtime_uses_the_tow_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M06"]["objectives"])
        self.assertEqual(kinds, ["hitch", "sign_receipt", "tow_through_gate"])

    def test_tow_objective_must_name_its_target(self):
        mission = self.tow()
        del mission["objectives"][0]["target"]
        self.assertTrue(any("needs the authored tow target id" in problem
                            for problem in self.problems(mission)))

    def test_tow_needs_every_stage_once(self):
        mission = self.tow()
        mission["objectives"].pop(1)
        self.assertTrue(any("exactly one tow_through_gate objective" in problem
                            for problem in self.problems(mission)))

    def test_tow_target_must_be_the_hitched_vehicle(self):
        mission = self.tow()
        mission["objectives"][0]["target"] = "flatbed"
        self.assertTrue(any("must name the configured tow target" in problem
                            for problem in self.problems(mission)))

    def test_tow_landmarks_must_ascend(self):
        mission = self.tow()
        mission["verb_config"]["receipt"]["along_m"] = 2.0
        self.assertTrue(any("landmarks must ascend" in problem for problem in self.problems(mission)))

    def test_tow_needs_a_stop_speed_under_the_tow_cap(self):
        mission = self.tow()
        mission["verb_config"]["max_tow_speed_mps"] = 0.5
        self.assertTrue(any("max_tow_speed_mps must exceed" in problem
                            for problem in self.problems(mission)))

    def block(self):
        return copy.deepcopy(self.missions["M17"])

    def test_bridge_count_uses_the_block_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M17"]["objectives"])
        self.assertEqual(kinds, ["block_segment", "block_segment", "commit_junction"])

    def test_block_objective_must_name_its_segment(self):
        mission = self.block()
        del mission["objectives"][0]["segment"]
        self.assertTrue(any("needs the authored segment id" in problem
                            for problem in self.problems(mission)))

    def test_block_segments_must_match_the_objectives(self):
        mission = self.block()
        mission["objectives"].pop(0)
        self.assertTrue(any("exactly one block_segment objective" in problem
                            for problem in self.problems(mission)))

    def test_block_needs_a_commit_junction(self):
        mission = self.block()
        mission["objectives"].pop()
        self.assertTrue(any("exactly one commit_junction" in problem
                            for problem in self.problems(mission)))

    def test_block_commit_must_name_the_configured_junction(self):
        mission = self.block()
        mission["objectives"][2]["junction"] = "j_elsewhere"
        self.assertTrue(any("must name the configured junction" in problem
                            for problem in self.problems(mission)))

    def test_block_states_must_use_the_road_states(self):
        mission = self.block()
        mission["verb_config"]["segments"][0]["states"]["Kind"] = "party_time"
        self.assertTrue(any("unknown road state" in problem for problem in self.problems(mission)))

    def test_block_states_must_cover_the_offered_methods(self):
        mission = self.block()
        del mission["verb_config"]["segments"][1]["states"]["Hard"]
        self.assertTrue(any("exactly the offered methods" in problem
                            for problem in self.problems(mission)))

    def test_block_approaches_must_sit_before_the_junction(self):
        mission = self.block()
        mission["verb_config"]["junction"]["along_m"] = 8.0
        self.assertTrue(any("must sit before the decision junction" in problem
                            for problem in self.problems(mission)))

    def tail(self):
        return copy.deepcopy(self.missions["M15"])

    def test_ghost_project_uses_the_tail_objectives(self):
        kinds = sorted(objective["kind"] for objective in self.missions["M15"]["objectives"])
        self.assertEqual(kinds, ["acquire_tail", "tail_destination", "tail_gate", "tail_gate"])

    def test_tail_objective_must_name_its_load(self):
        mission = self.tail()
        del mission["objectives"][0]["target"]
        self.assertTrue(any("needs the authored load id" in problem
                            for problem in self.problems(mission)))

    def test_tail_gates_must_match_the_objectives(self):
        mission = self.tail()
        mission["objectives"].pop(1)
        self.assertTrue(any("exactly one tail_gate objective" in problem
                            for problem in self.problems(mission)))

    def test_tail_needs_a_destination_objective(self):
        mission = self.tail()
        mission["objectives"].pop()
        self.assertTrue(any("exactly one tail_destination objective" in problem
                            for problem in self.problems(mission)))

    def test_tail_acquisition_must_name_the_configured_load(self):
        mission = self.tail()
        mission["objectives"][0]["target"] = "flatbed"
        self.assertTrue(any("must name the configured load" in problem
                            for problem in self.problems(mission)))

    def test_tail_gate_objective_must_name_its_gate(self):
        mission = self.tail()
        del mission["objectives"][1]["gate"]
        self.assertTrue(any("needs the authored gate id" in problem
                            for problem in self.problems(mission)))

    def test_tail_gates_must_ascend(self):
        mission = self.tail()
        mission["verb_config"]["gates"][1]["along_m"] = 30.0
        self.assertTrue(any("gates must ascend" in problem for problem in self.problems(mission)))

    def test_tail_destination_must_follow_the_gates(self):
        mission = self.tail()
        mission["verb_config"]["destination"]["along_m"] = 60.0
        self.assertTrue(any("beyond the last observation gate" in problem
                            for problem in self.problems(mission)))

    def test_tail_gap_band_must_be_ordered(self):
        mission = self.tail()
        mission["verb_config"]["max_gap_m"] = 4.0
        self.assertTrue(any("max_gap_m must exceed" in problem for problem in self.problems(mission)))

    def test_tail_speed_cap_must_exceed_the_escort_speed(self):
        mission = self.tail()
        mission["verb_config"]["max_tail_speed_mps"] = 5.0
        self.assertTrue(any("must exceed the escorted load's speed" in problem
                            for problem in self.problems(mission)))

    def test_tail_lost_wait_is_required(self):
        mission = self.tail()
        del mission["verb_config"]["lost_wait_s"]
        self.assertTrue(any("lost_wait_s must be a number" in problem
                            for problem in self.problems(mission)))

    def test_tail_lost_wait_must_be_positive(self):
        mission = self.tail()
        mission["verb_config"]["lost_wait_s"] = 0
        self.assertTrue(any("lost_wait_s must be positive" in problem
                            for problem in self.problems(mission)))

    def test_cases_reference_known_missions(self):
        cases = copy.deepcopy(self.cases)
        cases["cases"][0]["steps"][0]["mission"] = "M99"
        problems = contract.validate_cases(cases, self.missions)
        self.assertTrue(any("unknown mission" in problem for problem in problems))

    def test_every_boolean_step_needs_an_expected_result(self):
        cases = copy.deepcopy(self.cases)
        del cases["cases"][0]["expect_results"]
        problems = contract.validate_cases(cases, self.missions)
        self.assertTrue(any("need expect_results" in problem for problem in problems))

    def test_cases_must_start_by_beginning_a_mission(self):
        cases = copy.deepcopy(self.cases)
        cases["cases"][0]["steps"].pop(0)
        problems = contract.validate_cases(cases, self.missions)
        self.assertTrue(any("first step must begin" in problem for problem in problems))

    def test_case_suite_is_not_a_stub(self):
        self.assertGreaterEqual(len(self.cases["cases"]), 8)
        self.assertEqual(len({case["id"] for case in self.cases["cases"]}), len(self.cases["cases"]))


if __name__ == "__main__":
    unittest.main()
