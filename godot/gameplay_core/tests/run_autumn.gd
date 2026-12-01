extends SceneTree

## Deterministic Autumn campaign playtester.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_autumn.gd
##
## Drives the campaign through its real interaction API: starting missions,
## walking the authored interactions, choosing responses, finishing receipts and
## saving between milestones. Nothing marks a mission complete directly. A
## compact machine-readable report is written under outputs/autumn_campaign/.

const Campaign := preload("res://autumn/rva_autumn_campaign.gd")
const PublicComment := preload("res://autumn/public_comment.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")

const DEFINITION := "res://autumn/autumn_campaign.json"
const REPORT := "res://../../outputs/autumn_campaign/report.json"

var checks := 0
var failures: Array = []
var choices_made := {}


func _initialize() -> void:
	var definition = Catalog.load_json(DEFINITION)
	if not definition is Dictionary or definition.get("schema") != "rva-autumn-campaign/1":
		push_error("Unreadable Autumn campaign definition: " + DEFINITION)
		quit(1)
		return
	var routes: Array = []
	routes.append(ordinary_route("ordinary_accept", "character", "approve", "accept", "investigate"))
	routes.append(ordinary_route("alternative_refuse", "affordable", "deny", "refuse", "decline"))
	routes.append(ordinary_route("waiver_route", "affordable", "waiver", "accept", "investigate"))
	boundary_checks(definition)
	var hearing_summary := public_comment_checks(definition)
	var boundary_failures: Array = []
	for failure in failures:
		if String(failure).begins_with("boundary:"):
			boundary_failures.append(failure)
	var acceptance := {
		"five_missions_in_order": routes[0].missions_completed == ["A1", "A2", "A3", "A4", "A5"],
		"alternative_choices_complete": routes[1].missions_completed.size() == 5,
		"funding_accept_and_refuse": routes[0].funding == "accepted" and routes[1].funding == "refused",
		"waiver_spent_and_expiry": routes[2].permit == "waiver" and int(routes[2].calendar.waivers) == 1,
		"skeleton_optional_participation": routes[0].missions_completed.size() == 5 and routes[1].skeleton == "false",
		"save_and_continue": boundary_failures.is_empty(),
		"invalid_skips_refused": boundary_failures.is_empty(),
		"duplicate_rewards_prevented": boundary_failures.is_empty(),
	}
	var report := {
		"schema": "rva-autumn-playtest/1",
		"campaign": "pilot_autumn",
		"definition": DEFINITION,
		"routes": routes,
		"assertions": {"checks": checks, "failed": failures.size(), "failures": failures},
		"acceptance": acceptance,
		"recovery": {"boundary_checks": "passed" if boundary_failures.is_empty() else "failed",
			"failures": boundary_failures, "save_reload": "passed" if boundary_failures.is_empty() else "failed",
			"partial_mission_restore": "passed" if boundary_failures.is_empty() else "failed",
			"corrupt_and_future_saves_rejected": "passed" if boundary_failures.is_empty() else "failed",
			"version_0_migration": "passed" if boundary_failures.is_empty() else "failed"},
		"public_comment": hearing_summary,
		"gametime": "headless",
		"note": "Portable fixture only. The production Pilot save and Richmond scene are untouched.",
	}
	var target := ProjectSettings.globalize_path("res://").path_join("../../outputs/autumn_campaign/report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		push_error("Could not write " + target)
		quit(1)
		return
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	if checks == 0:
		failures.append("No checks ran; the campaign did not load.")
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Autumn campaign playtest. Report: " + target)
	quit(0 if failures.is_empty() else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func do_step(campaign, expected: bool, interaction: String, choice: String = "") -> Dictionary:
	var result: Dictionary = campaign.interact(interaction, choice)
	check("%s: %s %s" % [campaign.active_mission(), interaction, choice], bool(result.get("ok")) == expected)
	if bool(result.get("ok")) and not choice.is_empty() and campaign.active_mission() != "":
		choices_made[interaction] = choice
	return result


func ordinary_route(name: String, porch: String, permit: String, funding: String, skeleton: String) -> Dictionary:
	var campaign = Campaign.new(Catalog.load_json(DEFINITION))
	var started: Array = []
	var completed: Array = []
	choices_made = {}

	# Order and prerequisites: A2 cannot open before A1, and no mission can skip ahead.
	check(name + ": A2 is locked before A1", not bool(campaign.start("A2").get("ok")))
	check(name + ": only A1 is available", campaign.available() == ["A1"])
	check(name + ": A1 starts", bool(campaign.start("A1").get("ok")))
	started.append("A1")
	check(name + ": a second active mission is refused", not bool(campaign.start("A2").get("ok")))
	do_step(campaign, true, "a1_meet")
	do_step(campaign, false, "a1_meet")
	do_step(campaign, true, "a1_battery")
	do_step(campaign, true, "a1_cables")
	do_step(campaign, true, "a1_jump", "jump")
	do_step(campaign, false, "a1_jump", "jump")
	do_step(campaign, true, "a1_porch", porch)
	check(name + ": the alternate porch is refused", not bool(campaign.interact("a1_porch", "affordable" if porch == "character" else "character").get("ok")))
	do_step(campaign, true, "a1_deliver")
	check(name + ": finish refuses an unknown mission", not bool(campaign.finish("A9").get("ok")))
	check(name + ": A1 finishes", bool(campaign.finish("A1").get("ok")))
	completed.append("A1")
	check(name + ": a second A1 receipt is refused", not bool(campaign.finish("A1").get("ok")))
	check(name + ": Church Hill trust reflects the jump-start and porch", campaign.trust("Church Hill") == (57 if porch == "character" else 55))

	# Save, relaunch and duplicate rewards.
	var save_path := "user://autumn_playtest_%s.cfg" % name
	check(name + ": campaign saves", campaign.save(save_path))
	var resumed = Campaign.new(Catalog.load_json(DEFINITION))
	check(name + ": campaign reloads", bool(resumed.load_file(save_path)))
	check(name + ": trust survives the save", resumed.trust("Church Hill") == campaign.trust("Church Hill"))
	check(name + ": the A1 receipt survives", bool(resumed.mission_state("A1").get("completed")))
	check(name + ": the journal survives", resumed.journal().size() == campaign.journal().size())

	# Skeleton investigation: clues in a different order, optional clue, one ordinance point.
	check(name + ": A3 stays locked while A2 is next", not bool(resumed.start("A3").get("ok")))
	check(name + ": A2 starts", bool(resumed.start("A2").get("ok")))
	started.append("A2")
	do_step(resumed, true, "a2_arrive")
	do_step(resumed, true, "a2_skel_b")
	do_step(resumed, true, "a2_skel_a")
	do_step(resumed, true, "a2_neighbor")
	do_step(resumed, true, "a2_ordinance")
	do_step(resumed, false, "a2_ordinance")
	check(name + ": the ordinance grants one Point of Order", bool(resumed.data.flags.get("point_available")))
	do_step(resumed, true, "a2_decide", skeleton)
	check(name + ": A2 finishes", bool(resumed.finish("A2").get("ok")))
	completed.append("A2")
	check(name + ": the investigation choice is persistent", bool(resumed.data.flags.get("skeleton_investigation")) == (skeleton == "investigate"))

	# Listening Tour in reverse district order, with one conflicting promise refused.
	check(name + ": A3 starts", bool(resumed.start("A3").get("ok")))
	started.append("A3")
	do_step(resumed, true, "a3_wish_shockoe")
	do_step(resumed, true, "a3_fear_shockoe")
	do_step(resumed, true, "a3_promise_shockoe", "walking_access")
	do_step(resumed, false, "a3_promise_shockoe", "delivery_plan")
	do_step(resumed, true, "a3_return_shockoe")
	do_step(resumed, true, "a3_wish_church")
	do_step(resumed, true, "a3_fear_church")
	do_step(resumed, true, "a3_promise_church", "porch_care")
	do_step(resumed, false, "a3_wish_church")
	do_step(resumed, true, "a3_return_church")
	check(name + ": A3 finishes", bool(resumed.finish("A3").get("ok")))
	completed.append("A3")

	# Block party: hearing, waived permit, visible consequence.
	check(name + ": A4 starts", bool(resumed.start("A4").get("ok")))
	started.append("A4")
	do_step(resumed, true, "a4_request")
	do_step(resumed, true, "a4_resident")
	do_step(resumed, true, "a4_business")
	do_step(resumed, true, "a4_rule")
	do_step(resumed, true, "a4_hearing_1", "cite")
	do_step(resumed, true, "a4_hearing_2", "curfew")
	do_step(resumed, true, "a4_hearing_3", "review")
	do_step(resumed, true, "a4_decide", permit)
	do_step(resumed, true, "a4_return")
	check(name + ": A4 finishes", bool(resumed.finish("A4").get("ok")))
	completed.append("A4")
	if permit == "waiver":
		check(name + ": the Waiver is spent", int(resumed.data.waivers) == 1)
		check(name + ": the Waiver expiry is recorded", int(resumed.data.waiver_until) == int(resumed.data.month) + 1)
		check(name + ": the Waiver covers this month", bool(resumed.calendar().get("waiver_active")))

	# Folk festival and the funding decision that closes Autumn.
	check(name + ": A5 starts", bool(resumed.start("A5").get("ok")))
	started.append("A5")
	do_step(resumed, true, "a5_deliver")
	do_step(resumed, true, "a5_access", "neighbors")
	do_step(resumed, true, "a5_supplies")
	do_step(resumed, true, "a5_vendor")
	do_step(resumed, true, "a5_reception")
	do_step(resumed, true, "a5_funding", funding)
	check(name + ": A5 finishes", bool(resumed.finish("A5").get("ok")))
	completed.append("A5")
	check(name + ": all five missions completed", completed == ["A1", "A2", "A3", "A4", "A5"])
	check(name + ": Autumn closes into Winter", resumed.calendar().get("month") == 3 and resumed.calendar().get("season") == "Winter")
	check(name + ": the funding choice is persistent", String(resumed.data.flags.get("tate_funding", "")) == ("accepted" if funding == "accept" else "refused"))
	check(name + ": the journal records every mission", resumed.journal().size() == 5)
	check(name + ": no mission remains available", resumed.available().is_empty())

	var objectives := {}
	for mission_id in ["A1", "A2", "A3", "A4", "A5"]:
		var mission: Dictionary = resumed.mission_definition(mission_id)
		var total := 0
		var done := 0
		for objective in mission.get("objectives", []):
			if bool(objective.get("optional", false)):
				continue
			total += 1
			if resumed.mission_state(mission_id).objectives.has(String(objective.get("id", ""))):
				done += 1
		objectives[mission_id] = {"done": done, "total": total}
	return {"name": name, "missions_started": started, "missions_completed": completed,
		"objective_results": objectives, "choices": choices_made.duplicate(),
		"trust": resumed.data.trust.duplicate(), "trust_delta_from_50": _deltas(resumed.data.trust),
		"scandal": int(resumed.data.scandal), "journal_entries": resumed.journal().size(),
		"funding": str(resumed.data.flags.get("tate_funding", "")),
		"skeleton": str(resumed.data.flags.get("skeleton_investigation", false)),
		"permit": permit, "persistent_flags": _flags(resumed.data.flags),
		"calendar": resumed.calendar()}


func _round_signature(module) -> String:
	var round: Dictionary = module.current()
	var ids: Array = []
	for response in round.get("responses", []):
		ids.append(String(response.get("id", "")))
	return "%s|%s|%s|%s" % [round.get("id", ""), round.get("evidence", ""),
		round.get("testimony", ""), ",".join(ids)]


func public_comment_checks(definition: Dictionary) -> Dictionary:
	var data: Dictionary = definition.get("public_comment", {})
	check("hearing: three challenges are authored", data.get("challenges", []).size() == 3)
	var first = PublicComment.new(data)
	check("hearing: a session starts", first.start(7, false))
	check("hearing: a session has three rounds", first.summary().rounds == 3 and not first.finished())
	var replay = PublicComment.new(data)
	replay.start(7, false)
	check("hearing: the same seed reproduces the round", _round_signature(first) == _round_signature(replay))
	var signatures := {}
	for seed_value in [7, 8, 19, 23]:
		var probe = PublicComment.new(data)
		probe.start(seed_value, false)
		signatures[_round_signature(probe)] = true
	check("hearing: different seeds vary evidence, testimony or order", signatures.size() > 1)
	check("hearing: an unknown response is refused", not bool(first.respond("not_a_response").get("ok")))
	var round: Dictionary = first.current()
	var response: Dictionary = round.responses[0]
	check("hearing: a response is accepted", bool(first.respond(String(response.get("id", ""))).get("ok")))
	check("hearing: the response records its Trust delta",
		int(first.summary().trust_delta.get("Carytown", 0)) == int(response.get("trust", {}).get("Carytown", 0)))
	check("hearing: the transcript records the round", first.summary().transcript.size() == 1)
	check("hearing: a Point of Order is refused without an offer", not bool(first.point_of_order().get("ok")))
	var offered = PublicComment.new(data)
	offered.start(7, true)
	check("hearing: the Point of Order is offered", bool(offered.current().can_point))
	check("hearing: the Point of Order is accepted once", bool(offered.point_of_order().get("ok")))
	check("hearing: a second Point of Order is refused", not bool(offered.point_of_order().get("ok")))
	check("hearing: the Point of Order is on the record",
		offered.summary().point_used and offered.summary().transcript[0].response == "point_of_order")
	var guard := 0
	while not first.finished() and guard < 5:
		first.respond(String(first.current().responses[0].id))
		guard += 1
	check("hearing: three responses finish the session", first.finished() and first.summary().answered == 3)
	replay.respond(String(replay.current().responses[0].id))
	var snapshot: Dictionary = replay.save_state().duplicate(true)
	var restored = PublicComment.new(data)
	check("hearing: a mid-session save restores", restored.restore(snapshot) and restored.summary().answered == 1)
	snapshot["version"] = 99
	check("hearing: an unknown version is rejected", not restored.restore(snapshot))
	var summary: Dictionary = first.summary()
	return {"challenges": data.get("challenges", []).size(), "seed": 7, "rounds": summary.rounds,
		"finished": summary.finished, "scandal_delta": summary.scandal_delta,
		"trust_delta": summary.trust_delta, "point_used": summary.point_used}


func _deltas(trust: Dictionary) -> Dictionary:
	var deltas := {}
	for district in trust:
		var delta := int(trust[district]) - 50
		if delta != 0:
			deltas[district] = delta
	return deltas


func _flags(flags: Dictionary) -> Dictionary:
	var kept := {}
	for key in ["first_porch", "point_available", "point_used", "skeleton_investigation",
			"tate_funding", "showpiece", "permit_approved", "permit_denied", "autumn_complete"]:
		if flags.has(key):
			kept[key] = flags[key]
	return kept


func boundary_checks(definition: Dictionary) -> void:
	var campaign = Campaign.new(definition)

	# Invalid transitions and unfinished receipts.
	check("boundary: finish before start is refused", not bool(campaign.finish("A1").get("ok")))
	check("boundary: an unknown mission cannot start", not bool(campaign.start("Z9").get("ok")))
	campaign.start("A1")
	check("boundary: an unfinished mission cannot receive a receipt", not bool(campaign.finish("A1").get("ok")))
	check("boundary: an inactive interaction is refused", not bool(campaign.interact("a2_arrive").get("ok")))

	# Partial mission save and reload keeps the missing objectives missing.
	do_step(campaign, true, "a1_meet")
	var partial := "user://autumn_partial.cfg"
	check("boundary: a partial mission saves", campaign.save(partial))
	var resumed = Campaign.new(definition)
	check("boundary: a partial mission reloads", bool(resumed.load_file(partial)))
	check("boundary: the partial objective is restored", bool(resumed.mission_state("A1").objectives.get("a1_meet", false)))
	check("boundary: the missing objective still blocks the receipt", not bool(resumed.finish("A1").get("ok")))

	# Corrupt and future-version records are rejected without touching the live state.
	var before: Dictionary = resumed.data.duplicate(true)
	var corrupt := "user://autumn_corrupt.cfg"
	var config := ConfigFile.new()
	config.set_value("autumn", "state", {"version": 1, "month": "September"})
	config.save(corrupt)
	check("boundary: a corrupt save is rejected", not bool(resumed.load_file(corrupt)))
	check("boundary: a rejected save leaves the record unchanged", resumed.data == before)
	var future := "user://autumn_future.cfg"
	var future_config := ConfigFile.new()
	var future_state: Dictionary = resumed.data.duplicate(true)
	future_state.version = 99
	future_config.set_value("autumn", "state", future_state)
	future_config.save(future)
	check("boundary: a future save version is refused", not bool(resumed.load_file(future)))

	# Version-0 fixture records migrate instead of being discarded.
	var old := {"version": 0, "month": 1, "trust": {"Church Hill": 61}, "scandal": 0,
		"waivers": 2, "waiver_until": -1, "missions": {}, "flags": {}, "choices": {}, "journal": []}
	var migrated: Variant = campaign.migrate(old)
	check("boundary: a version-0 record migrates", migrated is Dictionary and campaign.valid(migrated))
	check("boundary: migration keeps an existing score", migrated.trust["Church Hill"] == 61)
	check("boundary: migration fills a missing district", migrated.trust["Carytown"] == 50)

	# Failed writes surface an error rather than pretending to save.
	check("boundary: a failed write reports failure", not bool(campaign.save("/nonexistent-folder/autumn.cfg")))
	check("boundary: a failed write sets the error", not String(campaign.error).is_empty())

	# Trust, Scandal and Waiver bounds hold under repeated effects.
	var stress = Campaign.new(definition)
	for index in 30:
		stress._apply({"trust": {"Carytown": 10}, "scandal": 10, "waivers": -1})
	check("boundary: trust stays within 0-100", stress.trust("Carytown") <= 100)
	check("boundary: scandal stays within 0-100", int(stress.data.scandal) <= 100)
	check("boundary: waivers stay within 0-2", int(stress.data.waivers) >= 0 and int(stress.data.waivers) <= 2)
