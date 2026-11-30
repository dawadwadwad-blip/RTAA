extends SceneTree

## Headless acceptance runner for the engine-free Work Order core.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
##
## Every expectation comes from missions/cases/session_cases.json, so new cases
## need no GDScript change.

const CampaignState := preload("res://core/rva_campaign_state.gd")
const WorkOrder := preload("res://core/rva_work_order.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")

const CASES_PATH := "res://missions/cases/session_cases.json"
const MISSIONS_DIR := "res://missions"

var checks := 0
var failures := 0


func _initialize() -> void:
	var missions = Catalog.load_missions(MISSIONS_DIR)
	if missions.is_empty():
		push_error("No mission definitions loaded from " + MISSIONS_DIR)
		quit(1)
		return
	var cases = Catalog.load_json(CASES_PATH)
	if not (cases is Dictionary) or not cases.has("cases"):
		push_error("Unreadable case file " + CASES_PATH)
		quit(1)
		return
	for case in cases["cases"]:
		run_case(case, missions)
	print("%d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("PASS: Work Order core cases against %d mission definition(s)." % missions.size())
	quit(0 if failures == 0 else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		print("FAIL: " + label)


func run_case(case: Dictionary, missions: Dictionary) -> void:
	var name := String(case.get("id", "unnamed"))
	var campaign = CampaignState.new()
	var order = WorkOrder.new()
	var results: Array = []
	for step in case.get("steps", []):
		apply_step(name, step, missions, order, campaign, results)
	var expected: Dictionary = case.get("expect", {})
	if case.has("expect_results"):
		var wanted: Array = case["expect_results"]
		check("%s: boolean result count" % name, results.size() == wanted.size())
		for index in mini(results.size(), wanted.size()):
			check("%s: result %d is %s" % [name, index, str(wanted[index])],
				bool(results[index]) == bool(wanted[index]))
	expect_state(name, expected, order, campaign)


func apply_step(name: String, step: Dictionary, missions: Dictionary,
		order, campaign, results: Array) -> void:
	match String(step.get("op", "")):
		"begin":
			var definition: Dictionary = missions.get(String(step.get("mission", "")), {})
			results.append(order.begin(definition, campaign))
		"select_method":
			results.append(order.select_method(String(step.get("method", ""))))
		"drive":
			var from_along := float(step.get("from_along", 0.0))
			var to_along := float(step.get("to_along", from_along))
			var stride := maxf(float(step.get("step", 0.5)), 0.01)
			var lateral := float(step.get("lateral", 0.0))
			var west_dot := float(step.get("west_dot", 1.0))
			var samples := maxi(1, int(ceil(absf(to_along - from_along) / stride)))
			for index in range(samples + 1):
				var share := float(index) / float(samples)
				order.advance_stripe(lerpf(from_along, to_along, share), lateral, west_dot)
		"sample":
			order.advance_stripe(float(step.get("along", 0.0)), float(step.get("lateral", 0.0)),
				float(step.get("west_dot", 1.0)))
		"file":
			results.append(order.file(campaign, step.get("outcome", {})))
		"abandon":
			results.append(order.abandon())
		"zone":
			results.append(order.zone_check(String(step.get("zone", "")),
				bool(step.get("vest", false)), bool(step.get("cones", false)),
				Vector2(float(step.get("along", 0.0)), float(step.get("lateral", 0.0))),
				int(step.get("strain", 0))))
		"contact":
			results.append(campaign.unlock_contact(String(step.get("id", "")),
				bool(step.get("means", false))))
		"committee":
			results.append(campaign.unlock_committee_procedure())
		"ending":
			results.append(campaign.is_ending_eligible(String(step.get("ending", "")),
				step.get("thresholds", {})))
		"restore":
			results.append(campaign.restore(step.get("payload", {})))
		"roundtrip":
			results.append(campaign.restore(campaign.to_dict()))
		"order_restore":
			results.append(order.restore(step.get("payload", {})))
		"order_roundtrip":
			results.append(order.restore(order.to_dict()))
		"expect":
			expect_state(name, step, order, campaign)
		_:
			check("%s: unknown op %s" % [name, String(step.get("op", ""))], false)


func expect_state(name: String, expected: Dictionary, order, campaign) -> void:
	if expected.has("phase"):
		check("%s: phase is %s" % [name, String(expected["phase"])],
			order.phase_name() == String(expected["phase"]))
	if expected.has("progress_m"):
		check("%s: progress %s m" % [name, str(expected["progress_m"])],
			absf(order.progress_m - float(expected["progress_m"])) <= 0.001)
	if expected.has("pieces"):
		check("%s: %d stripe pieces" % [name, int(expected["pieces"])],
			order.pieces == int(expected["pieces"]))
	if expected.has("objectives_met"):
		check("%s: objectives met is %s" % [name, str(expected["objectives_met"])],
			order.objectives_met() == bool(expected["objectives_met"]))
	if expected.has("method"):
		check("%s: method %s" % [name, String(expected["method"])],
			order.chosen_method == String(expected["method"]))
	if expected.has("campaign"):
		expect_campaign(name, expected["campaign"], campaign)


func expect_campaign(name: String, expected: Dictionary, campaign) -> void:
	var state: Dictionary = campaign.to_dict()
	for field in ["helped_households", "harmed_households", "collateral",
			"compliance_tier", "completed_work_orders"]:
		if expected.has(field):
			check("%s: %s is %d" % [name, field, int(expected[field])],
				int(state[field]) == int(expected[field]))
	if expected.has("strain"):
		for district in expected["strain"]:
			check("%s: %s strain is %d" % [name, String(district), int(expected["strain"][district])],
				campaign.strain(String(district)) == int(expected["strain"][district]))
	if expected.has("resolved"):
		var resolved: Array = state["resolved"]
		var wanted: Array = expected["resolved"]
		check("%s: resolved mission count" % name, resolved.size() == wanted.size())
		for mission_id in wanted:
			check("%s: %s is resolved" % [name, String(mission_id)],
				campaign.is_resolved(String(mission_id)))
