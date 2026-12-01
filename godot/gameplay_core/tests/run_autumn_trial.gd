extends SceneTree

## Headless check of the portable Autumn trial: real Input actions move Ren
## through the trial's own physics step, the nearest-interaction path records
## objectives, dialogue choices go through the same handler the buttons use, and
## save/continue rebuilds the session.

const TrialScene := preload("res://autumn/autumn_trial.tscn")
const Factory := preload("res://art/rva_asset_factory.gd")

var checks := 0
var failures: Array = []
var trial


func _initialize() -> void:
	# Deferred so the scene tree and physics space are live before the trial is
	# instantiated; frame awaits are inside the running loop.
	call_deferred("_test_and_quit")


func _test_and_quit() -> void:
	await _run()
	if checks == 0:
		failures.append("No checks ran; the trial scene did not load.")
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: portable Autumn trial scene.")
	quit(0 if failures.is_empty() else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func _run() -> void:
	if FileAccess.file_exists("user://autumn_trial.cfg"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autumn_trial.cfg"))
	trial = TrialScene.instantiate()
	root.add_child(trial)
	await process_frame
	check("trial: the walker exists", trial.walker != null)
	check("trial: the menu is shown first", trial.menu_panel.visible)

	trial.new_game()
	check("trial: new game starts Day One", trial.campaign.active_mission() == "A1")
	check("trial: only the active mission's pedestals are visible", _visible_count() == 6)

	var usage: Dictionary = trial.art_usage()
	check("trial: Ren is the procedural cast model",
		usage.get("walker") == "ren_marlowe" and trial.ren_art != null)
	check("trial: the cast rig has its shared clips",
		trial.ren_player != null and trial.ren_player.has_animation("shared/idle")
		and trial.ren_player.has_animation("shared/walk"))
	check("trial: every interaction pedestal carries a procedural asset",
		usage.get("pedestals", {}).size() == trial.interactables.size())
	check("trial: the meeting pedestal shows Miss Birdie",
		usage.get("pedestals", {}).get("a1_meet") == "miss_birdie")
	var nodes := _interaction_nodes()
	var mapped: Dictionary = trial.pedestal_art_map()
	var unmapped: Array = []
	for node in nodes:
		if not mapped.has(String(node)):
			unmapped.append(String(node))
	check("trial: the campaign defines interaction nodes", not nodes.is_empty())
	check("trial: every interaction node has an entry in PEDESTAL_ART"
		+ ("" if unmapped.is_empty() else " (unmapped: " + ", ".join(unmapped) + ")"),
		not nodes.is_empty() and unmapped.is_empty())
	check("trial: every pedestal and dressing id exists in the art catalogue", _art_ids_valid(usage))
	check("trial: the plaza is dressed from the art library", int(usage.get("dressing_count", 0)) >= 8)

	var before: Vector3 = trial.walker.global_position
	Input.action_press("move_forward")
	for frame in 20:
		await physics_frame
	Input.action_release("move_forward")
	check("trial: real input moves Ren", trial.walker.global_position.distance_to(before) > 0.5)

	trial.teleport_to("a1_meet")
	var result: Dictionary = trial.interact_nearest()
	check("trial: nearby interaction records the objective", bool(result.get("ok")))
	check("trial: the objective is in the campaign record",
		bool(trial.campaign.mission_state("A1").objectives.get("a1_meet", false)))
	check("trial: repeating the interaction is refused", not bool(trial.interact_nearest().get("ok")))

	for interaction in ["a1_battery", "a1_cables"]:
		trial.teleport_to(interaction)
		check("trial: " + interaction + " records", bool(trial.interact_nearest().get("ok")))
		check("trial: " + interaction + " is in the record",
			bool(trial.campaign.mission_state("A1").objectives.get(interaction, false)))

	trial.teleport_to("a1_jump")
	trial.interact_nearest()
	check("trial: a choice opens the dialogue", trial.dialogue.visible and trial.choice_buttons.size() == 1)
	trial.choose(0)
	check("trial: the jump-start choice is recorded", trial.campaign.chosen("a1_jump") == "jump")

	trial.teleport_to("a1_porch")
	trial.interact_nearest()
	check("trial: both porch choices are offered", trial.choice_buttons.size() == 2)
	trial.choose(0)
	check("trial: the porch choice is recorded", trial.campaign.chosen("a1_porch") == "character")
	check("trial: Church Hill Trust changed", trial.campaign.trust("Church Hill") == 57)

	trial.teleport_to("a1_deliver")
	check("trial: the parcel records", bool(trial.interact_nearest().get("ok")))
	check("trial: the receipt is available",
		int(trial.campaign.progress().get("done", 0)) == int(trial.campaign.progress().get("total", 0)))
	var receipt: Dictionary = trial.file_receipt()
	check("trial: the receipt completes Day One", bool(receipt.get("ok")))
	check("trial: Day One has a receipt", bool(trial.campaign.mission_state("A1").get("completed")))
	check("trial: the next mission starts automatically", trial.campaign.active_mission() == "A2")
	check("trial: the save file exists", FileAccess.file_exists("user://autumn_trial.cfg"))
	check("trial: the journal gained an entry", trial.campaign.journal().size() == 1)
	check("trial: only A2 pedestals are visible", _visible_count() == 6)

	trial._toggle_journal()
	check("trial: the journal shows the Day One record",
		trial.journal_panel.visible and trial.journal_text.text.contains("Day One"))
	trial._toggle_calendar()
	check("trial: the calendar shows the autumn month",
		trial.journal_text.text.contains("September") and trial.journal_text.text.contains("Autumn"))

	# Continue in a fresh instance, as a relaunch would.
	trial.queue_free()
	trial = TrialScene.instantiate()
	root.add_child(trial)
	await process_frame
	check("trial: Continue loads the saved campaign", trial.continue_game())
	check("trial: Continue restores the active mission", trial.campaign.active_mission() == "A2")
	check("trial: Continue restores the Day One receipt", bool(trial.campaign.mission_state("A1").get("completed")))
	check("trial: Continue restores Trust", trial.campaign.trust("Church Hill") == 57)
	check("trial: the UI sits under the canvas layer", trial.dialogue.get_parent() == trial.ui_root)

	# Reach the Block Party hearing through ordinary play: A2 and A3 are walked
	# one pedestal at a time and filed with real receipts, not injected state.
	for interaction in ["a2_arrive", "a2_skel_a", "a2_skel_b", "a2_ordinance"]:
		_record(interaction)
	check("trial: the ordinance grants a Point of Order",
		trial.campaign.data.flags.get("point_available", false) == true)
	check("trial: the A2 decision opens a dialogue", bool(_tap("a2_decide").get("ok")))
	check("trial: the investigation choice is recorded", bool(_choose("investigate").get("ok")))
	check("trial: A2 gets its receipt", bool(trial.file_receipt().get("ok")))
	check("trial: the Listening Tour starts", trial.campaign.active_mission() == "A3")

	for interaction in ["a3_wish_shockoe", "a3_fear_shockoe"]:
		_record(interaction)
	_tap("a3_promise_shockoe")
	check("trial: the Shockoe compromise is recorded", bool(_choose("walking_access").get("ok")))
	_record("a3_return_shockoe")
	for interaction in ["a3_wish_church", "a3_fear_church"]:
		_record(interaction)
	_tap("a3_promise_church")
	check("trial: the Church Hill compromise is recorded", bool(_choose("porch_care").get("ok")))
	_record("a3_return_church")
	check("trial: A3 gets its receipt", bool(trial.file_receipt().get("ok")))
	check("trial: the Block Party Permit starts", trial.campaign.active_mission() == "A4")
	check("trial: only the A4 pedestals are visible", _visible_count() == 9)

	for interaction in ["a4_request", "a4_resident", "a4_business"]:
		_record(interaction)
	var early: Dictionary = _tap("a4_hearing_1")
	check("trial: the hearing is locked before the ordinance is read", not bool(early.get("ok")))
	check("trial: a locked hearing does not open its panel", not trial.hearing_panel.visible)
	_record("a4_rule")
	check("trial: the first round is still locked before the second", not bool(_tap("a4_hearing_2").get("ok")))

	var trust_before: int = trial.campaign.trust("Carytown")
	var scandal_before := int(trial.campaign.data.scandal)
	var opened: Dictionary = _tap("a4_hearing_1")
	check("trial: the hearing opens after the ordinance", bool(opened.get("ok")) and trial.hearing_panel.visible)
	check("trial: the hearing offers the authored responses", trial.hearing_buttons.size() == 2)
	check("trial: the hearing presents the ordinance item", trial.hearing_lines.text.contains("Item 4"))
	var button: Button = trial.hearing_buttons[0]
	var response_id := String(button.get_meta("response_id", ""))
	var campaign_choice := String(button.get_meta("campaign_choice", ""))
	check("trial: the hearing button carries its authored response",
		not response_id.is_empty() and campaign_choice in ["cite", "promise"])

	# Answer by pressing the button, so the signal wiring and the scene's hearing
	# handler are what record the round.
	button.pressed.emit()
	await process_frame
	check("trial: answering closes the hearing panel", not trial.hearing_panel.visible)
	check("trial: the pressed button's choice is the recorded campaign choice",
		trial.campaign.chosen("a4_hearing_1") == campaign_choice)
	check("trial: the hearing objective is recorded",
		trial.campaign.mission_state("A4").objectives.get("a4_hearing_1", false) == true)
	var transcript: Array = trial.hearing.summary().transcript
	check("trial: the transcript records the pressed response",
		transcript.size() == 1 and String(transcript[0].get("response", "")) == response_id)
	check("trial: the transcript keeps the campaign mapping",
		String(transcript[0].get("campaign_choice", "")) == campaign_choice)
	var expected_trust := trust_before + (2 if campaign_choice == "cite" else -2)
	check("trial: the pressed choice applies its campaign effect",
		trial.campaign.trust("Carytown") == expected_trust)
	check("trial: the pressed choice applies its scandal",
		int(trial.campaign.data.scandal) == scandal_before + (5 if campaign_choice == "promise" else 0))
	check("trial: the answered hearing cannot be replayed",
		not bool(trial.interact("a4_hearing_1").get("ok")))
	check("trial: a refused replay leaves the panel closed", not trial.hearing_panel.visible)
	check("trial: a refused replay does not change Trust", trial.campaign.trust("Carytown") == expected_trust)

	check("trial: the next hearing round opens", bool(_tap("a4_hearing_2").get("ok")))
	check("trial: the second round presents the curfew item", trial.hearing_lines.text.contains("Item 5"))
	check("trial: the Point of Order is not offered in the curfew round", trial.point_button == null)
	var curfew_button: Button = trial.hearing_buttons[0]
	var curfew_choice := String(curfew_button.get_meta("campaign_choice", ""))
	curfew_button.pressed.emit()
	await process_frame
	check("trial: the second round is answered through its button",
		trial.campaign.chosen("a4_hearing_2") == curfew_choice and not trial.hearing_panel.visible)
	check("trial: the second hearing objective is recorded",
		trial.campaign.mission_state("A4").objectives.get("a4_hearing_2", false) == true)

	var scandal_before_point := int(trial.campaign.data.scandal)
	check("trial: the record round opens", bool(_tap("a4_hearing_3").get("ok")))
	check("trial: the record round offers the record response and the point",
		trial.hearing_buttons.size() == 1 and trial.point_button != null)
	trial.point_button.pressed.emit()
	await process_frame
	check("trial: the Point of Order closes the hearing", not trial.hearing_panel.visible)
	check("trial: the Point of Order is the recorded campaign choice",
		trial.campaign.chosen("a4_hearing_3") == "point")
	check("trial: the point_used flag is set", trial.campaign.data.flags.get("point_used", false) == true)
	check("trial: the point is no longer available", trial.campaign.data.flags.get("point_available", false) == false)
	check("trial: the point spends its scandal",
		int(trial.campaign.data.scandal) == maxi(0, scandal_before_point - 5))
	var point_entry: Dictionary = trial.hearing.summary().transcript.back()
	check("trial: the transcript records the Point of Order",
		String(point_entry.get("response", "")) == "point_of_order"
		and String(point_entry.get("campaign_choice", "")) == "point")
	check("trial: the hearing ledger marks the point used", bool(trial.hearing.summary().point_used))
	check("trial: a second Point of Order is refused", not bool(trial.hearing.point_of_order().get("ok")))
	check("trial: the answered record round cannot be replayed", not bool(trial.interact("a4_hearing_3").get("ok")))
	check("trial: the refused replay leaves the panel closed", not trial.hearing_panel.visible)

	trial.queue_free()
	trial = TrialScene.instantiate()
	root.add_child(trial)
	await process_frame
	check("trial: Continue restores the hearing record", trial.continue_game())
	check("trial: the answered rounds survive the save",
		trial.campaign.active_mission() == "A4"
		and trial.campaign.chosen("a4_hearing_1") == campaign_choice
		and trial.campaign.chosen("a4_hearing_3") == "point")
	check("trial: the used point survives the save",
		trial.campaign.data.flags.get("point_used", false) == true
		and trial.campaign.data.flags.get("point_available", false) == false)


func _tap(interaction_id: String) -> Dictionary:
	trial.teleport_to(interaction_id)
	return trial.interact_nearest()


func _record(interaction_id: String) -> void:
	var result: Dictionary = _tap(interaction_id)
	check("trial: " + interaction_id + " records", bool(result.get("ok")))


func _choose(choice_id: String) -> Dictionary:
	for index in trial.choice_buttons.size():
		var button: Button = trial.choice_buttons[index]
		if String(button.get_meta("choice_id", "")) == choice_id:
			return trial.choose(index)
	return {"ok": false, "message": "No authored choice: " + choice_id}


func _interaction_nodes() -> Array:
	var file := FileAccess.open("res://autumn/autumn_campaign.json", FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var nodes: Array = []
	for interaction in parsed.get("interactions", []):
		nodes.append(String(interaction.get("node", "")))
	return nodes


func _art_ids_valid(usage: Dictionary) -> bool:
	var known := {}
	for entry in Factory.catalog():
		known[String(entry["id"])] = true
	for id in usage.get("pedestals", {}).values():
		if not known.has(String(id)):
			return false
	for id in usage.get("dressing", []):
		if not known.has(String(id)):
			return false
	return true


func _visible_count() -> int:
	var count := 0
	for row in trial.interactables:
		if row.node.visible:
			count += 1
	return count
