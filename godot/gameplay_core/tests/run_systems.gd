extends SceneTree

## Headless tests for slice sequencing, Hill Climb hauling and authored road
## states.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd
##
## Multi-job sequencing uses synthetic fixtures under res://tests/fixtures. The
## Hill Climb and slice checks read the shipped mission data.

const CampaignState := preload("res://core/rva_campaign_state.gd")
const WorkOrder := preload("res://core/rva_work_order.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")
const SliceDirector := preload("res://core/rva_slice_director.gd")
const RoadState := preload("res://core/rva_road_state.gd")

const FIXTURES := "res://tests/fixtures"

var checks := 0
var failures := 0


func _initialize() -> void:
	catalog_tests()
	pilot_mapping_tests()
	route_fixture_tests()
	slice_tests()
	production_slice_tests()
	deliver_tests()
	swap_tests()
	patch_tests()
	tow_tests()
	block_tests()
	tail_tests()
	road_tests()
	print("%d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("PASS: slice sequencing, Hill Climb hauling and authored road states.")
	quit(0 if failures == 0 else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		print("FAIL: " + label)


func has_problem(problems: PackedStringArray, needle: String) -> bool:
	for problem in problems:
		if problem.contains(needle):
			return true
	return false


func drive(order, from_along: float, to_along: float, lateral: float = 0.0) -> void:
	var samples := maxi(1, int(ceil(absf(to_along - from_along) / 0.5)))
	for index in range(samples + 1):
		order.advance_stripe(lerpf(from_along, to_along, float(index) / float(samples)), lateral, 1.0)


func prerequisite_campaign():
	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	return campaign


func catalog_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	check("catalog: the shipped missions pass the guard", missions.size() == 7)
	if not missions.has("M06"):
		return

	var unhitched = missions["M06"].duplicate(true)
	unhitched["objectives"].pop_front()
	check("catalog: a tow mission without a hitch objective is rejected",
		has_problem(Catalog.validate(unhitched), "exactly one hitch objective"))
	var no_gate = missions["M06"].duplicate(true)
	no_gate["objectives"].pop_at(1)
	check("catalog: a tow mission without a gate objective is rejected",
		has_problem(Catalog.validate(no_gate), "exactly one tow_through_gate objective"))
	var stray_target = missions["M06"].duplicate(true)
	stray_target["objectives"][0]["target"] = "flatbed"
	check("catalog: a hitch objective naming another vehicle is rejected",
		has_problem(Catalog.validate(stray_target), "must name the configured tow target"))
	var late_gate = missions["M06"].duplicate(true)
	late_gate["verb_config"]["gate"]["along_m"] = 40.0
	check("catalog: tow landmarks out of order are rejected",
		has_problem(Catalog.validate(late_gate), "landmarks must ascend"))
	var slow_tow = missions["M06"].duplicate(true)
	slow_tow["verb_config"]["max_tow_speed_mps"] = 0.5
	check("catalog: a tow cap under the stop speed is rejected",
		has_problem(Catalog.validate(slow_tow), "max tow speed must exceed the stop speed"))

	var unblocked = missions["M17"].duplicate(true)
	unblocked["objectives"].pop_front()
	check("catalog: an approach without a block_segment objective is rejected",
		has_problem(Catalog.validate(unblocked), "exactly one block_segment objective"))
	var stray_segment = missions["M17"].duplicate(true)
	stray_segment["objectives"][0]["segment"] = "seg_elsewhere"
	check("catalog: a block_segment objective naming an unknown segment is rejected",
		has_problem(Catalog.validate(stray_segment), "exactly one block_segment objective"))
	var uncommitted = missions["M17"].duplicate(true)
	uncommitted["objectives"].pop_back()
	check("catalog: a block mission without a commit_junction objective is rejected",
		has_problem(Catalog.validate(uncommitted), "exactly one commit_junction objective"))
	var stray_junction = missions["M17"].duplicate(true)
	stray_junction["objectives"][2]["junction"] = "j_elsewhere"
	check("catalog: a commit_junction objective naming an unknown junction is rejected",
		has_problem(Catalog.validate(stray_junction), "must name the configured junction"))
	var unknown_state = missions["M17"].duplicate(true)
	unknown_state["verb_config"]["segments"][0]["states"]["Kind"] = "party_time"
	check("catalog: an unknown road state is rejected",
		has_problem(Catalog.validate(unknown_state), "unknown road state party_time"))
	var unlisted_method = missions["M17"].duplicate(true)
	unlisted_method["verb_config"]["segments"][0]["states"].erase("Hard")
	check("catalog: segment states must cover the offered methods",
		has_problem(Catalog.validate(unlisted_method), "missing Hard state for seg_bridge_east"))
	var behind = missions["M17"].duplicate(true)
	behind["verb_config"]["junction"]["along_m"] = 8.0
	check("catalog: a junction before its approaches is rejected",
		has_problem(Catalog.validate(behind), "must sit before the decision junction"))

	if not missions.has("M04") or not missions.has("M02"):
		return

	var unmarked = missions["M04"].duplicate(true)
	unmarked["objectives"].pop_back()
	check("catalog: a survey site without a mark_site objective is rejected",
		has_problem(Catalog.validate(unmarked), "exactly one mark_site objective"))
	var stray_site = missions["M04"].duplicate(true)
	stray_site["objectives"][0]["site"] = "stoop_z"
	check("catalog: a mark_site objective naming an unknown site is rejected",
		has_problem(Catalog.validate(stray_site), "exactly one mark_site objective"))

	var unfilled = missions["M02"].duplicate(true)
	unfilled["objectives"].pop_front()
	check("catalog: a pothole without a fill_pothole objective is rejected",
		has_problem(Catalog.validate(unfilled), "exactly one fill_pothole objective"))
	var stray_hole = missions["M02"].duplicate(true)
	stray_hole["objectives"][0]["hole"] = "pothole_z"
	check("catalog: a fill_pothole objective naming an unknown pothole is rejected",
		has_problem(Catalog.validate(stray_hole), "exactly one fill_pothole objective"))

	var no_reopen = missions["M02"].duplicate(true)
	no_reopen["objectives"].pop_back()
	check("catalog: a patch mission without a reopen_approach objective is rejected",
		has_problem(Catalog.validate(no_reopen), "exactly one reopen_approach objective"))
	var double_reopen = missions["M02"].duplicate(true)
	double_reopen["objectives"].append({"id": "reopen_the_approach_again", "kind": "reopen_approach"})
	check("catalog: a patch mission with two reopen_approach objectives is rejected",
		has_problem(Catalog.validate(double_reopen), "exactly one reopen_approach objective"))

	var unacquired = missions["M15"].duplicate(true)
	unacquired["objectives"].pop_front()
	check("catalog: a tail mission without an acquire_tail objective is rejected",
		has_problem(Catalog.validate(unacquired), "exactly one acquire_tail objective"))
	var unobserved = missions["M15"].duplicate(true)
	unobserved["objectives"].pop_at(1)
	check("catalog: an unobserved gate is rejected",
		has_problem(Catalog.validate(unobserved), "exactly one tail_gate objective"))
	var stray_gate = missions["M15"].duplicate(true)
	stray_gate["objectives"][1]["gate"] = "gate_elsewhere"
	check("catalog: a tail_gate objective naming an unknown gate is rejected",
		has_problem(Catalog.validate(stray_gate), "exactly one tail_gate objective"))
	var unarrived = missions["M15"].duplicate(true)
	unarrived["objectives"].pop_back()
	check("catalog: a tail mission without a destination objective is rejected",
		has_problem(Catalog.validate(unarrived), "exactly one tail_destination objective"))
	var stray_load = missions["M15"].duplicate(true)
	stray_load["objectives"][0]["target"] = "flatbed"
	check("catalog: an acquire_tail objective naming another load is rejected",
		has_problem(Catalog.validate(stray_load), "must name the configured load"))
	var backward_gates = missions["M15"].duplicate(true)
	backward_gates["verb_config"]["gates"][1]["along_m"] = 30.0
	check("catalog: observation gates out of order are rejected",
		has_problem(Catalog.validate(backward_gates), "gates must ascend"))
	var late_trailer = missions["M15"].duplicate(true)
	late_trailer["verb_config"]["destination"]["along_m"] = 60.0
	check("catalog: a destination before the last gate is rejected",
		has_problem(Catalog.validate(late_trailer), "beyond the last observation gate"))
	var squeezed = missions["M15"].duplicate(true)
	squeezed["verb_config"]["max_gap_m"] = 4.0
	check("catalog: a far gap under the near gap is rejected",
		has_problem(Catalog.validate(squeezed), "farthest following gap must exceed the closest"))
	var fast_escort = missions["M15"].duplicate(true)
	fast_escort["verb_config"]["max_tail_speed_mps"] = 5.0
	check("catalog: a tail cap under the escort speed is rejected",
		has_problem(Catalog.validate(fast_escort), "max tail speed must exceed the escorted load's speed"))
	var stalled_wait = missions["M15"].duplicate(true)
	stalled_wait["verb_config"]["lost_wait_s"] = 0.0
	check("catalog: a non-positive lost-escort wait is rejected",
		has_problem(Catalog.validate(stalled_wait), "lost escort wait must be positive"))
	var squeezed_corridor = missions["M15"].duplicate(true)
	squeezed_corridor["zone"]["to_along_m"] = 0.0
	check("catalog: a corridor that ends before it starts is rejected",
		has_problem(Catalog.validate(squeezed_corridor),
			"corridor zone must run from a lower to a higher along"))
	var wide_corridor = missions["M15"].duplicate(true)
	wide_corridor["zone"]["degraded_half_width_m"] = 6.0
	check("catalog: a degraded corridor wider than the full width is rejected",
		has_problem(Catalog.validate(wide_corridor),
			"degraded corridor half width must be positive and at most the full width"))
	var unknown_shape = missions["M15"].duplicate(true)
	unknown_shape["zone"]["shape"] = "star"
	check("catalog: an unknown zone shape is rejected",
		has_problem(Catalog.validate(unknown_shape), "unknown zone shape star"))

	var duplicate_id = missions["M02"].duplicate(true)
	duplicate_id["objectives"][2]["id"] = "fill_pothole_a"
	check("catalog: duplicate objective ids are rejected",
		has_problem(Catalog.validate(duplicate_id), "duplicate objective id fill_pothole_a"))


func pilot_mapping_tests() -> void:
	var fixture = Catalog.load_json(FIXTURES + "/pilot_ledger_mapping.json")
	check("pilot map: mapping fixture loads",
		fixture is Dictionary and fixture.get("schema") == "rva-pilot-ledger-map/1")
	if not fixture is Dictionary:
		return
	var scenarios: Dictionary = fixture.get("scenarios", {})
	check("pilot map: saved choice, repeat interaction and relaunch are covered",
		scenarios.has("saved_choice") and scenarios.has("repeat_interaction") and scenarios.has("relaunch"))
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M01") or not missions.has("M13"):
		check("pilot map: the Church Hill portable missions load", false)
		return

	var choice: Dictionary = scenarios.get("saved_choice", {})
	var choice_pilot: Dictionary = choice.get("pilot", {})
	var choice_expected: Dictionary = choice.get("expect", {})
	var choice_campaign = CampaignState.new()
	check("pilot map: saved choice restores the authoritative ledger",
		choice_campaign.restore(choice.get("ledger", {})))
	var choice_order = WorkOrder.new()
	check("pilot map: saved choice begins Hill Climb after Night Shift",
		choice_order.begin(missions["M13"], choice_campaign))
	check("pilot map: saved choice restores the portable order",
		choice_order.restore(choice.get("portable", {})))
	check("pilot map: saved choice keeps its phase and method",
		choice_order.phase_name() == String(choice_expected.get("phase", ""))
			and choice_order.chosen_method == String(choice_expected.get("method", "")))
	check("pilot map: saved choice keeps its progress",
		absf(choice_order.progress_m - float(choice_expected.get("progress_m", -1.0))) <= 0.001
			and choice_order.pieces == int(choice_expected.get("pieces", -1)))
	check("pilot map: the Pilot promise stays authoritative",
		String(choice_pilot.get("tour", {}).get("districts", {}).get("Church Hill", {}).get("promise", ""))
			== String(choice_expected.get("pilot_promise", "")))
	check("pilot map: the Pilot first-porch choice stays authoritative",
		String(choice_pilot.get("opening", {}).get("first", "")) == String(choice_expected.get("pilot_first", "")))
	check("pilot map: an in-progress projection does not file the order",
		choice_campaign.completed_work_orders == int(choice_expected.get("completed_work_orders", -1)))

	var repeat: Dictionary = scenarios.get("repeat_interaction", {})
	var repeat_pilot: Dictionary = repeat.get("pilot", {})
	var repeat_expected: Dictionary = repeat.get("expect", {})
	var repeat_campaign = CampaignState.new()
	check("pilot map: repeat interaction restores the full ledger",
		repeat_campaign.restore(repeat.get("ledger", {})))
	var seed_campaign = CampaignState.new()
	seed_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	var repeat_order = WorkOrder.new()
	check("pilot map: a filed Hill Climb restores",
		repeat_order.begin(missions["M13"], seed_campaign)
			and repeat_order.restore(repeat.get("portable", {})))
	check("pilot map: a repeat filing is refused",
		repeat_order.file(repeat_campaign, {"helped_households": 2}) == bool(repeat_expected.get("repeat_file", true)))
	check("pilot map: a repeat filing leaves the ledger unchanged",
		repeat_campaign.completed_work_orders == int(repeat_expected.get("completed_work_orders", -1))
			and repeat_campaign.helped_households == int(repeat_expected.get("helped_households", -1)))
	check("pilot map: a resolved mission cannot begin again",
		repeat_order.begin(missions["M13"], repeat_campaign) == bool(repeat_expected.get("repeat_begin", true)))
	check("pilot map: the Pilot delivery event is recorded once",
		bool(repeat_pilot.get("events", {}).get("opening_delivery", false)) == bool(repeat_expected.get("pilot_event_once", false)))

	var relaunch: Dictionary = scenarios.get("relaunch", {})
	var relaunch_pilot: Dictionary = relaunch.get("pilot", {})
	var relaunch_expected: Dictionary = relaunch.get("expect", {})
	var relaunch_campaign = CampaignState.new()
	check("pilot map: relaunch restores the ledger",
		relaunch_campaign.restore(relaunch.get("ledger", {})))
	var relaunch_order = WorkOrder.new()
	check("pilot map: relaunch begins the same mission",
		relaunch_order.begin(missions["M13"], relaunch_campaign))
	check("pilot map: relaunch restores the in-progress order",
		relaunch_order.restore(relaunch.get("portable", {})) == bool(relaunch_expected.get("restore", false)))
	check("pilot map: relaunch keeps its phase and method",
		relaunch_order.phase_name() == String(relaunch_expected.get("phase", ""))
			and relaunch_order.chosen_method == String(relaunch_expected.get("method", "")))
	check("pilot map: relaunch keeps its progress",
		absf(relaunch_order.progress_m - float(relaunch_expected.get("progress_m", -1.0))) <= 0.001
			and relaunch_order.pieces == int(relaunch_expected.get("pieces", -1)))
	check("pilot map: the Pilot v4 save version is unchanged",
		int(relaunch_pilot.get("version", 0)) == int(relaunch_expected.get("pilot_version", -1)))
	check("pilot map: the Pilot checkpoint is unchanged",
		String(relaunch_pilot.get("session", {}).get("checkpoint", "")) == String(relaunch_expected.get("pilot_checkpoint", "")))
	check("pilot map: both first-porch choices are represented",
		String(choice_pilot.get("opening", {}).get("first", "")) == "character"
			and String(relaunch_pilot.get("opening", {}).get("first", "")) == "affordable")


func route_fixture_tests() -> void:
	var route = Catalog.load_json(FIXTURES + "/route_alt.json")
	check("route fixture: alternate route loads",
		route is Dictionary and route.get("schema") == "rva-route-fixture/1")
	if not route is Dictionary:
		return
	var road = RoadState.new()
	check("route fixture: alternate road graph configures",
		road.configure(route.get("road", {})) and road.segment_ids().size() == 4)
	check("route fixture: alpha closes", road.set_state("seg_alpha", "closed"))
	check("route fixture: beta reverses", road.set_state("seg_beta", "reversed"))
	check("route fixture: gamma becomes a bike lane", road.set_state("seg_gamma", "bike_lane"))
	check("route fixture: delta closes", road.set_state("seg_delta", "closed"))
	check("route fixture: the first junction applies two changes", road.commit("j_alpha") == 2)
	check("route fixture: alpha is closed to every mode",
		not road.allows("seg_alpha", "car") and not road.allows("seg_alpha", "foot"))
	check("route fixture: beta only runs in reverse",
		not road.traversable("seg_beta", true) and road.traversable("seg_beta", false))
	check("route fixture: the second junction applies the other two", road.commit("j_beta") == 2)
	check("route fixture: gamma remains open to bikes and foot",
		road.allows("seg_gamma", "bike") and road.allows("seg_gamma", "foot")
			and not road.allows("seg_gamma", "car"))
	check("route fixture: delta is closed", not road.allows("seg_delta", "car"))
	check("route fixture: four authored changes are auditable", road.history().size() == 4)
	check("route fixture: a no-op is refused", not road.set_state("seg_alpha", "closed"))
	var saved_road = road.snapshot()
	var restored_road = RoadState.new()
	check("route fixture: the alternate road graph restores",
		restored_road.configure(route.get("road", {})) and restored_road.restore(saved_road)
			and restored_road.state("seg_alpha") == "closed"
			and restored_road.state("seg_beta") == "reversed"
			and restored_road.state("seg_gamma") == "bike_lane"
			and restored_road.state("seg_delta") == "closed")
	check("route fixture: an unknown segment in a save is rejected",
		not restored_road.restore({"states": {"seg_ghost": "normal"}, "pending": {}}))
	check("route fixture: a rejected save keeps the graph", restored_road.state("seg_alpha") == "closed")

	var mission: Dictionary = route.get("mission", {})
	check("route fixture: the alternate escort is a synthetic tail mission",
		String(mission.get("mission_id", "")) == "M92" and String(mission.get("verb", "")) == "tail"
			and bool(mission.get("fixture", false)))
	var campaign = CampaignState.new()
	var order = WorkOrder.new()
	check("route fixture: the alternate escort begins", order.begin(mission, campaign))
	check("route fixture: the alternate escort chooses Kind", order.select_method("Kind"))
	check("route fixture: the load is acquired in the authored band",
		order.acquire_tail("fixture_load", 4.0, 0.0, 0.0) and bool(order.snapshot()["tail_started"]))
	var along := 7.0
	for tick in 20:
		order.advance_tail(along, 0.0, 6.0, 0.5)
		along += 3.0
	check("route fixture: both alternate gates are observed",
		int(order.snapshot()["gates_cleared"]) == 2)
	check("route fixture: the alternate trailer arrival completes the order",
		order.phase_name() == "COMPLETE" and bool(order.snapshot()["destination_reached"])
			and order.objectives_met())
	var saved_tail: Dictionary = order.to_dict()
	check("route fixture: the alternate outcome files once",
		order.file(campaign, {"helped_households": 1}) and campaign.is_resolved("M92")
			and not order.file(campaign, {"helped_households": 1}))
	var resumed = WorkOrder.new()
	check("route fixture: the alternate escort restores",
		resumed.begin(mission, CampaignState.new()) and resumed.restore(saved_tail)
			and resumed.phase_name() == "COMPLETE"
			and int(resumed.snapshot()["gates_cleared"]) == 2
			and bool(resumed.snapshot()["destination_reached"]))

	var missed = WorkOrder.new()
	check("route fixture: a second alternate escort begins",
		missed.begin(mission, CampaignState.new()) and missed.select_method("Kind"))
	missed.acquire_tail("fixture_load", 4.0, 0.0, 0.0)
	var dropped: Dictionary = missed.advance_tail(4.0, 0.0, 9.0, 5.0)
	check("route fixture: overspeeding drops the escort and misses the first gate",
		not bool(dropped["tail_held"]) and int(dropped["gates_missed"]) == 1
			and not bool(dropped["destination_reached"]))
	check("route fixture: the dropped load waits",
		absf(float(missed.advance_tail(4.0, 0.0, 6.0, 3.0)["convoy_along_m"]) - 40.0) < 0.000001)
	var lone: Dictionary = missed.advance_tail(4.0, 0.0, 6.0, 3.0)
	check("route fixture: the unescorted load resumes and misses the second gate",
		absf(float(lone["convoy_along_m"]) - 58.0) < 0.000001
			and int(lone["gates_missed"]) == 2)
	var parked: Dictionary = missed.advance_tail(4.0, 0.0, 6.0, 3.0)
	check("route fixture: the unescorted load parks without arriving",
		absf(float(parked["convoy_along_m"]) - 70.0) < 0.000001
			and not bool(parked["destination_reached"]))


func slice_tests() -> void:
	var missions := Catalog.load_missions(FIXTURES)
	check("slice: two fixture missions load", missions.size() == 2)
	if missions.size() != 2:
		return
	var definition = Catalog.load_json(FIXTURES + "/slice_fixture.json")
	var campaign = CampaignState.new()
	var order = WorkOrder.new()
	var director = SliceDirector.new()

	check("slice: unknown jobs are refused",
		not director.configure({"schema_version": 1, "slice_id": "bad", "jobs": ["M99"]}, missions))
	check("slice: configures", director.configure(definition, missions))
	check("slice: starts on the first job", director.current_mission_id() == "M90")
	check("slice: a later job is locked", not director.can_begin("M91", campaign))
	check("slice: the first job can begin", director.can_begin("M90", campaign))

	var completed := [false]
	director.slice_completed.connect(func() -> void: completed[0] = true)

	check("slice: begins the current job", director.begin_current(order, campaign))
	check("slice: method chosen", order.select_method("Kind"))
	drive(order, 12.0, 0.0)
	check("slice: first job completes", order.phase_name() == "COMPLETE" and order.pieces == 20)
	check("slice: outcome files once",
		order.file(campaign, {"helped_households": 1, "harmed_households": 0, "collateral": 0}))
	check("slice: an unfiled job cannot advance the slice", not director.note_filed("M91", campaign))
	check("slice: filing advances the slice", director.note_filed("M90", campaign))
	check("slice: the next job is current", director.current_mission_id() == "M91")
	check("slice: a duplicate filing is refused", not director.note_filed("M90", campaign))

	check("slice: a retry reoffers the current job",
		director.restart_current(order, campaign) and order.phase_name() == "OFFERED")
	check("slice: a retry keeps earned progress", director.completed_count() == 1)
	check("slice: the retried job still offers its method", order.select_method("Kind"))
	drive(order, 8.0, 0.0)
	check("slice: second job completes", order.phase_name() == "COMPLETE" and order.pieces == 12)
	check("slice: second outcome files",
		order.file(campaign, {"helped_households": 1, "harmed_households": 0, "collateral": 0}))
	check("slice: the last filing finishes the slice",
		director.note_filed("M91", campaign) and director.is_complete())
	check("slice: completion signal fired", completed[0])
	check("slice: no current job when complete", director.current_mission_id() == "")
	check("slice: both jobs are in the ledger",
		campaign.is_resolved("M90") and campaign.is_resolved("M91") and campaign.completed_work_orders == 2)

	var skipped = WorkOrder.new()
	check("slice: prerequisites block a skipped job",
		not skipped.begin(missions["M91"], CampaignState.new()))

	var saved = director.snapshot()
	var restored = SliceDirector.new()
	restored.configure(definition, missions)
	check("slice: restores a completed slice", restored.restore(saved, campaign) and restored.is_complete())
	check("slice: restores the filing count", restored.completed_count() == 2)
	check("slice: rejects a foreign slice",
		not restored.restore({"slice_id": "nope", "index": 0, "filed": []}, campaign))
	check("slice: rejects an out-of-range index",
		not restored.restore({"slice_id": "fixture_slice", "index": 9, "filed": []}, campaign))
	check("slice: rejects a filing missing from the ledger",
		not restored.restore({"slice_id": "fixture_slice", "index": 1, "filed": ["M90"]}, CampaignState.new()))

	var fresh = SliceDirector.new()
	fresh.configure(definition, missions)
	var resumed = CampaignState.new()
	resumed.apply_outcome("M90", "Church Hill", {"helped_households": 1})
	check("slice: a resumed save skips an already resolved job",
		fresh.restore({"slice_id": "fixture_slice", "index": 0, "filed": []}, resumed)
			and fresh.current_mission_id() == "M91")


func production_slice_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	var slice_definition = Catalog.load_json("res://missions/slice_church_hill.json")
	var director = SliceDirector.new()
	var campaign = CampaignState.new()
	var order = WorkOrder.new()
	check("slice: the shipped slice lists five jobs",
		director.configure(slice_definition, missions) and director.job_ids().size() == 5)
	check("slice: Hill Climb is locked behind Night Shift", not director.can_begin("M13", campaign))
	check("slice: Survey Stakes is locked too", not director.can_begin("M04", campaign))
	check("slice: Cold Patch is locked too", not director.can_begin("M02", campaign))
	check("slice: Night Shift is current first", director.current_mission_id() == "M01")
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	check("slice: filing Night Shift unlocks Hill Climb",
		director.note_filed("M01", campaign) and director.current_mission_id() == "M13")
	check("slice: Hill Climb begins with its prerequisite filed",
		director.begin_current(order, campaign) and order.verb() == "deliver")
	check("slice: the order reports its verb", order.snapshot()["verb"] == "deliver")
	check("slice: two jobs done leaves Survey Stakes",
		campaign.apply_outcome("M13", "Church Hill", {})
			and director.note_filed("M13", campaign) and director.current_mission_id() == "M04")
	var survey = WorkOrder.new()
	check("slice: Survey Stakes begins with both prerequisites filed",
		director.begin_current(survey, campaign) and survey.verb() == "swap")
	check("slice: three jobs done leaves Cold Patch",
		campaign.apply_outcome("M04", "Church Hill", {})
			and director.note_filed("M04", campaign) and director.current_mission_id() == "M02")
	var patcher = WorkOrder.new()
	check("slice: Cold Patch begins after Night Shift",
		director.begin_current(patcher, campaign) and patcher.verb() == "patch")
	check("slice: four jobs done leaves Overtime",
		campaign.apply_outcome("M02", "Shockoe Bottom", {})
			and director.note_filed("M02", campaign) and director.current_mission_id() == "M06")
	var tower = WorkOrder.new()
	check("slice: Overtime begins after Cold Patch",
		director.begin_current(tower, campaign) and tower.verb() == "tow")
	check("slice: the slice is not complete yet", not director.is_complete())


func deliver_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M13"):
		check("deliver: Hill Climb mission loads", false)
		return
	check("deliver: Hill Climb is a deliver mission",
		missions["M13"]["verb"] == "deliver" and missions["M13"]["depends_on"] == ["M01"])

	var campaign = prerequisite_campaign()
	var order = WorkOrder.new()
	check("deliver: begins once its prerequisite is filed", order.begin(missions["M13"], campaign))
	check("deliver: a route cannot be chosen before loading", not order.select_method("Kind"))
	check("deliver: nothing hauls before loading",
		order.advance_delivery(5.0, 0.0, 10.0, 0.25)["phase"] == "OFFERED")
	check("deliver: loading moves to LOADED", order.load_cargo() and order.phase_name() == "LOADED")
	check("deliver: the Kind method is the gentle route",
		order.select_method("Kind") and order.phase_name() == "WORKING")

	for step in 12:
		order.advance_delivery(2.0 * step, 0.0, 6.0, 0.25)
	check("deliver: the gentle grade never slips", absf(float(order.snapshot()["slip"])) < 0.000001)
	check("deliver: reaching the warning needs a stop",
		order.advance_delivery(24.5, 0.0, 6.0, 0.1)["phase"] == "STOP_TO_SECURE")
	check("deliver: securing while moving is refused", not order.secure_load(31.4, 0.0, 3.0))
	check("deliver: securing away from the pull-off is refused",
		not order.secure_load(20.0, 0.0, 0.2))
	check("deliver: securing stopped at the pull-off works",
		order.secure_load(31.4, 0.0, 0.2) and order.phase_name() == "WORKING")
	check("deliver: delivery needs its drop-off zone", not order.deliver_cargo(30.0, 0.0, 0.2))
	check("deliver: delivery needs a stop", not order.deliver_cargo(39.9, 0.0, 4.0))
	check("deliver: delivery completes the order",
		order.deliver_cargo(39.9, 0.0, 0.5) and order.phase_name() == "COMPLETE"
			and order.objectives_met())
	check("deliver: the outcome files once",
		order.file(campaign, {"helped_households": 2})
			and not order.file(campaign, {"helped_households": 2}))
	check("deliver: the ledger keeps it", campaign.is_resolved("M13"))

	var hauler = WorkOrder.new()
	check("deliver: the Hard route is the direct grade",
		hauler.begin(missions["M13"], prerequisite_campaign()) and hauler.load_cargo()
			and hauler.select_method("Hard"))
	for tick in 6:
		hauler.advance_delivery(4.0, 0.0, 12.0, 0.25)
	check("deliver: the direct grade sheds the load before the warning",
		hauler.phase_name() == "STOP_TO_SECURE" and hauler.snapshot()["warning_seen"] == false)
	check("deliver: resecuring restores the haul",
		hauler.secure_load(31.4, 0.0, 0.0) and hauler.phase_name() == "WORKING")
	check("deliver: delivery stays gated by the warning", not hauler.deliver_cargo(39.9, 0.0, 0.0))
	hauler.advance_delivery(24.5, 0.0, 2.0, 0.1)
	check("deliver: the warning stops the haul again",
		hauler.phase_name() == "STOP_TO_SECURE" and hauler.snapshot()["warning_seen"] == true)
	check("deliver: recovery finishes the delivery",
		hauler.secure_load(31.4, 0.0, 0.0) and hauler.deliver_cargo(39.9, 0.0, 0.0))

	var saved = hauler.to_dict()
	var resumed = WorkOrder.new()
	resumed.begin(missions["M13"], prerequisite_campaign())
	check("deliver: a haul restores from a save", resumed.restore(saved) and resumed.phase_name() == "COMPLETE")
	check("deliver: a corrupt haul is rejected",
		not resumed.restore({"mission_id": "M13", "phase": "COMPLETE", "slip": 4.0}))


func swap_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M04"):
		check("swap: Survey Stakes mission loads", false)
		return
	check("swap: Survey Stakes is a swap mission",
		missions["M04"]["verb"] == "swap" and missions["M04"]["depends_on"] == ["M01", "M13"])

	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	campaign.apply_outcome("M13", "Church Hill", {})
	var order = WorkOrder.new()
	check("swap: begins with its prerequisites filed", order.begin(missions["M04"], campaign))
	check("swap: marking before a briefing is refused",
		not order.mark_site("stoop_a", 10.5, 0.0, 0.0))
	check("swap: the Kind brief starts work",
		order.select_method("Kind") and order.phase_name() == "WORKING")
	check("swap: a moving vehicle cannot mark", not order.mark_site("stoop_a", 10.5, 0.0, 3.0))
	check("swap: a mark needs its stoop", not order.mark_site("stoop_a", 18.0, 0.0, 0.3))
	check("swap: an unknown stoop is refused", not order.mark_site("stoop_z", 10.5, 0.0, 0.3))
	check("swap: the first stoop marks", order.mark_site("stoop_a", 10.5, 0.0, 0.3))
	check("swap: a stoop marks once", not order.mark_site("stoop_a", 10.5, 0.0, 0.3))
	check("swap: Kind has no countdown", not order.tick_swap(1000.0))
	check("swap: the second stoop completes the order",
		order.mark_site("stoop_b", 19.8, 0.0, 0.0) and order.phase_name() == "COMPLETE")
	check("swap: Kind leaves loading access open", not order.delivery_diverted())
	check("swap: the outcome files",
		order.file(campaign, {"helped_households": 2}) and campaign.is_resolved("M04"))

	var hard_campaign = CampaignState.new()
	hard_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	hard_campaign.apply_outcome("M13", "Church Hill", {})
	var hard = WorkOrder.new()
	check("swap: the Hard brief starts the countdown",
		hard.begin(missions["M04"], hard_campaign) and hard.select_method("Hard")
			and absf(float(hard.snapshot()["seconds_left"]) - 40.0) < 0.000001)
	check("swap: a partial tick holds the attempt",
		not hard.tick_swap(10.0) and absf(float(hard.snapshot()["seconds_left"]) - 30.0) < 0.000001)
	check("swap: a marked stoop survives a partial tick",
		hard.mark_site("stoop_a", 10.5, 0.0, 0.0) and not hard.tick_swap(5.0))
	check("swap: expiry resets the attempt",
		hard.tick_swap(25.0) and hard.phase_name() == "OFFERED"
			and int(hard.snapshot()["sites_marked"]) == 0 and hard.chosen_method == "")
	check("swap: a clean Hard attempt runs in the other order",
		hard.select_method("Hard") and hard.mark_site("stoop_b", 19.8, 0.0, 0.0)
			and hard.mark_site("stoop_a", 10.5, 0.0, 0.0) and hard.phase_name() == "COMPLETE")
	check("swap: Hard diverts the loading approach", hard.delivery_diverted())

	var resumed = WorkOrder.new()
	resumed.begin(missions["M04"], hard_campaign)
	check("swap: a briefing restores from a save",
		resumed.restore(hard.to_dict()) and resumed.phase_name() == "COMPLETE"
			and resumed.delivery_diverted())
	check("swap: an unknown stoop in a save is rejected",
		not resumed.restore({"mission_id": "M04", "phase": "WORKING", "chosen_method": "Kind",
			"marked_sites": ["stoop_z"]}))
	check("swap: a countdown above its limit is rejected",
		not resumed.restore({"mission_id": "M04", "phase": "WORKING", "chosen_method": "Hard",
			"seconds_left": 90.0}))


func patch_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M02"):
		check("patch: Cold Patch mission loads", false)
		return
	check("patch: Cold Patch is a patch mission",
		missions["M02"]["verb"] == "patch" and missions["M02"]["depends_on"] == ["M01"])
	check("patch: Cold Patch offers only the lawful method",
		missions["M02"]["offered_methods"] == ["Kind"])

	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	var order = WorkOrder.new()
	check("patch: begins after Night Shift", order.begin(missions["M02"], campaign))
	check("patch: filling before the method is chosen is refused",
		not order.fill_pothole("pothole_a", 6.0, 0.0, 0.0))
	check("patch: choosing Kind starts the work",
		order.select_method("Kind") and order.phase_name() == "WORKING")
	check("patch: a moving truck cannot fill", not order.fill_pothole("pothole_a", 6.0, 0.0, 2.0))
	check("patch: a fill needs its pothole", not order.fill_pothole("pothole_a", 12.0, 0.0, 0.0))
	check("patch: an unknown pothole is refused", not order.fill_pothole("pothole_z", 6.0, 0.0, 0.0))
	check("patch: the first pothole fills", order.fill_pothole("pothole_a", 6.0, 0.0, 0.2))
	check("patch: a pothole fills once", not order.fill_pothole("pothole_a", 6.0, 0.0, 0.2))
	check("patch: the approach stays shut until both are filled",
		not order.reopen_approach(22.0, 0.0, 0.0) and order.phase_name() == "WORKING")
	check("patch: the second pothole fills", order.fill_pothole("pothole_b", 14.0, 0.0, 0.0))
	check("patch: reopening needs its approach", not order.reopen_approach(30.0, 0.0, 0.0))
	check("patch: reopening needs a stop", not order.reopen_approach(22.0, 0.0, 3.0))
	check("patch: reopening completes the order",
		order.reopen_approach(22.0, 0.0, 0.0) and order.phase_name() == "COMPLETE"
			and order.snapshot()["approach_reopened"])
	check("patch: the honest outcome files",
		order.file(campaign, {"helped_households": 1}) and campaign.is_resolved("M02"))

	var resume_campaign = CampaignState.new()
	resume_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	var resumed = WorkOrder.new()
	resumed.begin(missions["M02"], resume_campaign)
	check("patch: a half-done order restores", resumed.restore({
		"mission_id": "M02", "phase": "WORKING", "chosen_method": "Kind", "progress_m": 0.0,
		"pieces": 0, "last_along_m": 0.0, "filled_holes": ["pothole_a"],
		"approach_reopened": false}))
	check("patch: the restored order keeps the filled pothole",
		not resumed.objectives_met() and resumed.fill_pothole("pothole_b", 14.0, 0.0, 0.0)
			and resumed.reopen_approach(22.0, 0.0, 0.0))
	check("patch: an unknown pothole in a save is rejected whole",
		not resumed.restore({"mission_id": "M02", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0,
			"filled_holes": ["pothole_z"]}) and resumed.phase_name() == "COMPLETE")


func tow_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M06"):
		check("tow: Overtime mission loads", false)
		return
	check("tow: Overtime is a tow mission",
		missions["M06"]["verb"] == "tow" and missions["M06"]["depends_on"] == ["M02"])
	check("tow: Overtime offers only the lawful method",
		missions["M06"]["offered_methods"] == ["Kind"])

	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	campaign.apply_outcome("M02", "Shockoe Bottom", {})
	var order = WorkOrder.new()
	check("tow: begins after Cold Patch", order.begin(missions["M06"], campaign))
	check("tow: hitching before the method is chosen is refused",
		not order.attach_tow("service_truck", 9.0, 0.0, 0.0))
	check("tow: choosing Kind starts the work",
		order.select_method("Kind") and order.phase_name() == "WORKING")
	check("tow: a moving truck cannot hitch", not order.attach_tow("service_truck", 9.0, 0.0, 3.0))
	check("tow: an unknown vehicle is refused", not order.attach_tow("other_truck", 9.0, 0.0, 0.0))
	check("tow: a hitch needs its target", not order.attach_tow("service_truck", 20.0, 0.0, 0.0))
	check("tow: the stranded truck hitches", order.attach_tow("service_truck", 9.0, 0.0, 0.2))
	check("tow: a hitch is not doubled", not order.attach_tow("service_truck", 9.0, 0.0, 0.0))
	check("tow: a receipt cannot be signed before the gate", not order.sign_receipt(30.0, 0.0, 0.0))
	var towed: Dictionary = order.advance_tow(20.0, 0.0, 3.0)
	check("tow: the towed pair passes the open gate", bool(towed["through_gate"]))
	check("tow: the receipt needs its yard zone", not order.sign_receipt(24.0, 0.0, 0.0))
	check("tow: the receipt needs a stop", not order.sign_receipt(30.0, 0.0, 2.0))
	check("tow: signing in the yard zone completes the order",
		order.sign_receipt(30.0, 0.0, 0.0) and order.phase_name() == "COMPLETE"
			and order.objectives_met())
	var saved: Dictionary = order.to_dict()

	var restore_campaign = CampaignState.new()
	restore_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	restore_campaign.apply_outcome("M02", "Shockoe Bottom", {})
	var resumed = WorkOrder.new()
	resumed.begin(missions["M06"], restore_campaign)
	check("tow: a run restores from a save",
		resumed.restore(saved) and resumed.phase_name() == "COMPLETE"
			and bool(resumed.snapshot()["receipt_signed"]))
	check("tow: a receipt without a gate crossing is rejected",
		not resumed.restore({"mission_id": "M06", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0,
			"hitch_done": true, "receipt_signed": true}) and resumed.phase_name() == "COMPLETE")
	check("tow: a gate signal without the hook is rejected",
		not resumed.restore({"mission_id": "M06", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0, "through_gate": true}))

	check("tow: the honest outcome files",
		order.file(campaign, {"helped_households": 1}) and campaign.is_resolved("M06"))
	check("tow: a filed run files once", not order.file(campaign, {"helped_households": 1}))

	var clipped_campaign = CampaignState.new()
	clipped_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	clipped_campaign.apply_outcome("M02", "Shockoe Bottom", {})
	var clipped_order = WorkOrder.new()
	check("tow: a retry begins fresh",
		clipped_order.begin(missions["M06"], clipped_campaign)
			and clipped_order.select_method("Kind")
			and clipped_order.attach_tow("service_truck", 9.0, 0.0, 0.0))
	var clipped: Dictionary = clipped_order.advance_tow(21.0, 2.0, 2.0)
	check("tow: a gatepost outside the opening pops the hitch",
		not bool(clipped["hitched"]) and int(clipped["tow_failures"]) == 1
			and not bool(clipped["through_gate"]))
	check("tow: no receipt after clipping the gate",
		not clipped_order.sign_receipt(30.0, 0.0, 0.0))
	check("tow: the pair re-hitches after a pop",
		clipped_order.attach_tow("service_truck", 9.0, 0.0, 0.0))
	var over: Dictionary = clipped_order.advance_tow(10.0, 0.0, 9.0)
	check("tow: speeding pops the hitch",
		not bool(over["hitched"]) and int(over["tow_failures"]) == 2)


func block_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M17"):
		check("block: Bridge Count mission loads", false)
		return
	check("block: Bridge Count is a block mission",
		missions["M17"]["verb"] == "block" and missions["M17"]["depends_on"] == ["M06"])
	check("block: Bridge Count offers both routes",
		missions["M17"]["offered_methods"] == ["Kind", "Hard"])

	var graph := {"segments": [
		{"id": "seg_bridge_east", "junction": "j_bridge_split"},
		{"id": "seg_bridge_west", "junction": "j_bridge_split"},
	]}
	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	campaign.apply_outcome("M02", "Shockoe Bottom", {})
	campaign.apply_outcome("M06", "Shockoe Bottom", {})
	var road = RoadState.new()
	check("block: the bridge graph configures", road.configure(graph))
	var order = WorkOrder.new()
	check("block: begins after Overtime", order.begin(missions["M17"], campaign))
	check("block: marking before the method is chosen is refused",
		not order.set_block(road, "seg_bridge_east", 10.0, 0.0, 0.0))
	check("block: the Kind brief starts the work",
		order.select_method("Kind") and order.phase_name() == "WORKING")
	check("block: a moving truck cannot set a segment",
		not order.set_block(road, "seg_bridge_east", 10.0, 0.0, 3.0))
	check("block: an unknown segment is refused",
		not order.set_block(road, "seg_main_east_1", 10.0, 0.0, 0.0))
	check("block: a marking needs its approach zone",
		not order.set_block(road, "seg_bridge_east", 20.0, 0.0, 0.0))
	check("block: the east approach closes",
		order.set_block(road, "seg_bridge_east", 10.0, 0.0, 0.0))
	check("block: a segment arms once",
		not order.set_block(road, "seg_bridge_east", 10.0, 0.0, 0.0))
	check("block: the change waits for the junction",
		road.state("seg_bridge_east") == "normal"
			and road.pending_state("seg_bridge_east") == "closed")
	check("block: the west approach reverses",
		order.set_block(road, "seg_bridge_west", 16.0, 0.0, 0.0))
	check("block: a foreign junction commits nothing",
		not order.commit_block(road, "j_main_17th", 22.0, 0.0, 0.0))
	check("block: a commit needs its junction zone",
		not order.commit_block(road, "j_bridge_split", 5.0, 0.0, 0.0))
	check("block: a commit needs a stop",
		not order.commit_block(road, "j_bridge_split", 22.0, 0.0, 3.0))
	check("block: the split applies both approaches",
		order.commit_block(road, "j_bridge_split", 22.0, 0.0, 0.0)
			and road.state("seg_bridge_east") == "closed"
			and road.state("seg_bridge_west") == "reversed"
			and order.phase_name() == "COMPLETE")
	check("block: Kind keeps the span open to cars", road.allows("seg_bridge_west", "car"))
	var saved: Dictionary = order.to_dict()

	var resume_campaign = CampaignState.new()
	resume_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	resume_campaign.apply_outcome("M02", "Shockoe Bottom", {})
	resume_campaign.apply_outcome("M06", "Shockoe Bottom", {})
	var resumed = WorkOrder.new()
	resumed.begin(missions["M17"], resume_campaign)
	check("block: a run restores from a save",
		resumed.restore(saved) and resumed.phase_name() == "COMPLETE"
			and int(resumed.snapshot()["segments_blocked"]) == 2)
	check("block: an unknown segment in a save is rejected",
		not resumed.restore({"mission_id": "M17", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0,
			"armed_segments": ["seg_main_east_1"]}) and resumed.phase_name() == "COMPLETE")
	check("block: a blocked segment without arming is rejected",
		not resumed.restore({"mission_id": "M17", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0,
			"blocked_segments": ["seg_bridge_east"]}))
	check("block: a committed junction without a segment is rejected",
		not resumed.restore({"mission_id": "M17", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 0.0, "junction_committed": true}))

	check("block: the outcome files",
		order.file(campaign, {"helped_households": 1}) and campaign.is_resolved("M17"))

	var hard_campaign = CampaignState.new()
	hard_campaign.apply_outcome("M01", "Shockoe Bottom", {})
	hard_campaign.apply_outcome("M02", "Shockoe Bottom", {})
	hard_campaign.apply_outcome("M06", "Shockoe Bottom", {})
	var hard_road = RoadState.new()
	hard_road.configure(graph)
	var hard = WorkOrder.new()
	check("block: the Hard brief starts the work",
		hard.begin(missions["M17"], hard_campaign) and hard.select_method("Hard"))
	check("block: the Hard run arms both approaches",
		hard.set_block(hard_road, "seg_bridge_east", 10.0, 0.0, 0.0)
			and hard.set_block(hard_road, "seg_bridge_west", 16.0, 0.0, 0.0))
	check("block: the Hard closure closes the span to cars",
		hard.commit_block(hard_road, "j_bridge_split", 22.0, 0.0, 0.0)
			and hard_road.state("seg_bridge_west") == "closed"
			and not hard_road.allows("seg_bridge_west", "car"))

	var slice_definition = Catalog.load_json("res://missions/slice_bridge_count.json")
	var director = SliceDirector.new()
	check("slice: the Bridge Count slice configures",
		director.configure(slice_definition, missions) and director.current_mission_id() == "M17")
	var slice_campaign = CampaignState.new()
	slice_campaign.apply_outcome("M06", "Shockoe Bottom", {})
	var bridger = WorkOrder.new()
	check("slice: the director begins the block job",
		director.begin_current(bridger, slice_campaign) and bridger.verb() == "block")


func tail_tests() -> void:
	var missions = Catalog.load_missions("res://missions")
	if not missions.has("M15"):
		check("tail: Ghost Project mission loads", false)
		return
	check("tail: Ghost Project is a tail mission",
		missions["M15"]["verb"] == "tail" and missions["M15"]["depends_on"] == ["M13"])
	check("tail: Ghost Project offers only the escort route",
		missions["M15"]["offered_methods"] == ["Kind"])

	var campaign = CampaignState.new()
	campaign.apply_outcome("M01", "Shockoe Bottom", {})
	campaign.apply_outcome("M13", "Church Hill", {})
	var order = WorkOrder.new()
	check("tail: begins after Hill Climb", order.begin(missions["M15"], campaign))
	check("tail: picking up before the method is chosen is refused",
		not order.acquire_tail("ghost_project_load", 6.0, 0.0, 0.0))
	check("tail: the Kind brief starts the work",
		order.select_method("Kind") and order.phase_name() == "WORKING")
	check("tail: hi-vis covers the escort corridor from its start",
		order.zone_check("ghost_project_escort", true, true, Vector2(6.0, 0.0), 0))
	check("tail: hi-vis stops at the corridor's lateral edge",
		not order.zone_check("ghost_project_escort", true, true, Vector2(48.0, 6.0), 0))
	check("tail: hi-vis stops past the corridor end",
		not order.zone_check("ghost_project_escort", true, true, Vector2(97.0, 0.0), 0))
	check("tail: Strain narrows the escort corridor",
		order.zone_check("ghost_project_escort", true, true, Vector2(48.0, 3.0), 0)
			and not order.zone_check("ghost_project_escort", true, true, Vector2(48.0, 3.0), 3))
	check("tail: the escort corridor still needs the vest",
		not order.zone_check("ghost_project_escort", false, true, Vector2(48.0, 0.0), 0))
	check("tail: a moving truck cannot pick up the load",
		not order.acquire_tail("ghost_project_load", 6.0, 0.0, 3.0))
	check("tail: an unknown load is refused",
		not order.acquire_tail("other_load", 6.0, 0.0, 0.0))
	check("tail: crowding the load is refused",
		not order.acquire_tail("ghost_project_load", 10.0, 0.0, 0.0))
	check("tail: picking up out of sight is refused",
		not order.acquire_tail("ghost_project_load", -11.0, 0.0, 0.0))
	check("tail: picking up outside the lane is refused",
		not order.acquire_tail("ghost_project_load", 6.0, 5.0, 0.0))
	check("tail: the load is picked up inside the band",
		order.acquire_tail("ghost_project_load", 6.0, 0.0, 0.0)
			and bool(order.snapshot()["tail_started"]) and bool(order.snapshot()["tail_held"]))
	check("tail: a pickup is not doubled",
		not order.acquire_tail("ghost_project_load", 6.0, 0.0, 0.0))

	var held: Dictionary = order.advance_tail(6.5, 0.0, 6.0, 0.5)
	check("tail: the load moves on its own beat",
		bool(held["tail_held"]) and absf(float(held["convoy_along_m"]) - 15.0) < 0.000001)
	check("tail: no gate has been passed yet", int(held["gates_cleared"]) == 0)
	var overspeed: Dictionary = order.advance_tail(7.5, 0.0, 13.0, 0.5)
	check("tail: driving faster than the cap drops the escort",
		not bool(overspeed["tail_held"]) and int(overspeed["tail_lost"]) == 1)
	var waiting: Dictionary = order.advance_tail(7.5, 0.0, 6.0, 0.5)
	check("tail: a dropped load holds inside the wait window",
		absf(float(waiting["convoy_along_m"]) - 18.0) < 0.000001)
	check("tail: the load is picked back up inside the band",
		order.acquire_tail("ghost_project_load", 12.0, 0.0, 0.0)
			and float(order.snapshot()["tail_wait_left_s"]) == 0.0)

	for tick in 8:
		order.advance_tail(15.0 + 3.0 * tick, 0.0, 6.0, 0.5)
	check("tail: the first gate is observed from the band",
		int(order.snapshot()["gates_cleared"]) == 1)
	for tick in 12:
		order.advance_tail(39.0 + 3.0 * tick, 0.0, 6.0, 0.5)
	check("tail: the yard gate is observed too", int(order.snapshot()["gates_cleared"]) == 2)
	check("tail: the order is still running before the trailer",
		order.phase_name() == "WORKING" and not bool(order.snapshot()["destination_reached"]))
	for tick in 6:
		order.advance_tail(75.0 + 3.0 * tick, 0.0, 6.0, 0.5)
	check("tail: arriving at the trailer completes the order",
		order.phase_name() == "COMPLETE" and bool(order.snapshot()["destination_reached"])
			and order.objectives_met())
	var saved: Dictionary = order.to_dict()
	check("tail: the outcome files once",
		order.file(campaign, {"helped_households": 1}) and campaign.is_resolved("M15")
			and not order.file(campaign, {"helped_households": 1}))

	var restore_campaign = CampaignState.new()
	restore_campaign.apply_outcome("M13", "Church Hill", {})
	var resumed = WorkOrder.new()
	resumed.begin(missions["M15"], restore_campaign)
	check("tail: an escort restores from a save",
		resumed.restore(saved) and resumed.phase_name() == "COMPLETE"
			and int(resumed.snapshot()["gates_cleared"]) == 2)
	check("tail: an unknown gate in a save is rejected whole",
		not resumed.restore({"mission_id": "M15", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 90.0, "convoy_along_m": 96.0,
			"gates_cleared": ["gate_elsewhere"]}) and resumed.phase_name() == "COMPLETE")
	check("tail: an arrival without the pickup is rejected",
		not resumed.restore({"mission_id": "M15", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 90.0, "convoy_along_m": 96.0,
			"destination_reached": true}))
	check("tail: an arrival short of a gate is rejected",
		not resumed.restore({"mission_id": "M15", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 90.0, "convoy_along_m": 96.0,
			"tail_started": true, "destination_reached": true,
			"gates_cleared": ["gate_river_road"]}))
	check("tail: a save with a missed gate stays unfinished",
		resumed.restore({"mission_id": "M15", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 90.0, "convoy_along_m": 96.0,
			"tail_started": true, "destination_reached": true,
			"gates_cleared": ["gate_river_road"], "gates_missed": ["gate_trailer_yard"]})
			and resumed.phase_name() == "WORKING" and not resumed.objectives_met())
	check("tail: a convoy past the destination is rejected",
		not resumed.restore({"mission_id": "M15", "phase": "WORKING", "chosen_method": "Kind",
			"progress_m": 0.0, "pieces": 0, "last_along_m": 90.0, "convoy_along_m": 120.0,
			"tail_started": true}))

	var missed_order = WorkOrder.new()
	check("tail: a second escort begins for the missed-gate run",
		missed_order.begin(missions["M15"], restore_campaign) and missed_order.select_method("Kind"))
	missed_order.acquire_tail("ghost_project_load", 6.0, 0.0, 0.0)
	var unobserved_gate: Dictionary = missed_order.advance_tail(0.0, 0.0, 0.0, 6.0)
	check("tail: a gate crossed out of band is not observed",
		not bool(unobserved_gate["tail_held"]) and int(unobserved_gate["gates_cleared"]) == 0
			and int(unobserved_gate["gates_missed"]) == 1)
	check("tail: the dropped load holds for the authored wait window",
		absf(float(missed_order.advance_tail(0.0, 0.0, 0.0, 6.0)["convoy_along_m"]) - 48.0) < 0.000001)
	var lone_load: Dictionary = missed_order.advance_tail(0.0, 0.0, 0.0, 3.0)
	check("tail: the load resumes unescorted once the window expires",
		absf(float(lone_load["convoy_along_m"]) - 66.0) < 0.000001)
	var parked: Dictionary = missed_order.advance_tail(0.0, 0.0, 0.0, 10.0)
	check("tail: the unescorted load parks at the trailer without arriving",
		absf(float(parked["convoy_along_m"]) - 96.0) < 0.000001
			and not bool(parked["destination_reached"]) and int(parked["gates_missed"]) == 2)
	check("tail: a missed gate keeps the order open at the trailer",
		missed_order.acquire_tail("ghost_project_load", 90.0, 0.0, 0.0)
			and bool(missed_order.advance_tail(90.0, 0.0, 6.0, 0.1)["destination_reached"])
			and missed_order.phase_name() == "WORKING" and not missed_order.objectives_met())

	var arrival_order = WorkOrder.new()
	check("tail: an escort begins for the out-of-band arrival run",
		arrival_order.begin(missions["M15"], restore_campaign) and arrival_order.select_method("Kind"))
	arrival_order.acquire_tail("ghost_project_load", 6.0, 0.0, 0.0)
	for tick in 24:
		arrival_order.advance_tail(3.0 + 3.0 * tick, 0.0, 6.0, 0.5)
	check("tail: both gates are observed before the arrival test",
		int(arrival_order.snapshot()["gates_cleared"]) == 2)
	var out_of_band: Dictionary = arrival_order.advance_tail(0.0, 0.0, 6.0, 6.0)
	check("tail: arrival out of band does not complete the order",
		not bool(out_of_band["destination_reached"]) and arrival_order.phase_name() == "WORKING")
	check("tail: catching back up at the trailer finishes the job",
		arrival_order.acquire_tail("ghost_project_load", 90.0, 0.0, 0.0)
			and bool(arrival_order.advance_tail(90.0, 0.0, 6.0, 0.1)["destination_reached"])
			and arrival_order.phase_name() == "COMPLETE")

	var slice_definition = Catalog.load_json("res://missions/slice_ghost_project.json")
	var director = SliceDirector.new()
	check("slice: the Ghost Project slice configures",
		director.configure(slice_definition, missions) and director.current_mission_id() == "M15")
	var slice_campaign = CampaignState.new()
	slice_campaign.apply_outcome("M13", "Church Hill", {})
	var escort = WorkOrder.new()
	check("slice: the director begins the tail job",
		director.begin_current(escort, slice_campaign) and escort.verb() == "tail")


func road_tests() -> void:
	var graph = Catalog.load_json(FIXTURES + "/road_segments.json")
	var road = RoadState.new()
	check("road: configures a fixture block", road.configure(graph) and road.segment_ids().size() == 3)
	check("road: fixture multi-use lane reads as a bike lane", road.state("seg_slave_trail") == "bike_lane")
	check("road: cars cannot use a bike lane", not road.allows("seg_slave_trail", "car"))
	check("road: bikes can", road.allows("seg_slave_trail", "bike"))
	check("road: foot can", road.allows("seg_slave_trail", "foot"))
	check("road: unknown segments are refused", not road.set_state("seg_missing", "closed"))
	check("road: unknown states are refused", not road.set_state("seg_main_east_1", "party_time"))

	check("road: one stroke arms one segment", road.set_state("seg_main_east_1", "closed"))
	check("road: a second stroke waits for the junction",
		not road.set_state("seg_main_east_1", "reversed"))
	check("road: the marking is not applied early", road.state("seg_main_east_1") == "normal")
	check("road: the pending state is visible to authoring",
		road.pending_state("seg_main_east_1") == "closed")
	check("road: the wrong junction applies nothing", road.commit("j_main_18th") == 0)
	check("road: the downstream junction applies it", road.commit("j_main_17th") == 1)
	check("road: the marking is now authoritative", road.state("seg_main_east_1") == "closed")
	check("road: closed blocks every mode",
		not road.allows("seg_main_east_1", "car") and not road.allows("seg_main_east_1", "foot"))
	check("road: closed blocks both directions",
		not road.traversable("seg_main_east_1", true) and not road.traversable("seg_main_east_1", false))
	check("road: the change is auditable", road.history().size() == 1)

	check("road: reversed arms and applies",
		road.set_state("seg_main_east_2", "reversed") and road.commit("j_main_18th") == 1)
	check("road: reversed blocks forward travel",
		not road.traversable("seg_main_east_2", true))
	check("road: reversed allows the reverse", road.traversable("seg_main_east_2", false))
	check("road: reversed still admits cars", road.allows("seg_main_east_2", "car"))
	check("road: no-op changes are refused", not road.set_state("seg_main_east_2", "reversed"))

	var saved = road.snapshot()
	var restored = RoadState.new()
	restored.configure(graph)
	check("road: restores authored states",
		restored.restore(saved) and restored.state("seg_main_east_1") == "closed"
			and restored.state("seg_main_east_2") == "reversed")
	check("road: rejects an unknown segment in a save",
		not restored.restore({"states": {"ghost": "normal"}, "pending": {}}))
	check("road: rejects an unknown state in a save",
		not restored.restore({"states": {"seg_main_east_1": "party_time"}, "pending": {}}))
	check("road: a rejected save keeps the graph", restored.state("seg_main_east_1") == "closed")
