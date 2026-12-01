extends SceneTree

## Headless check of the portable Autumn trial: real Input actions move Ren
## through the trial's own physics step, the nearest-interaction path records
## objectives, dialogue choices go through the same handler the buttons use, and
## save/continue rebuilds the session.

const TrialScene := preload("res://autumn/autumn_trial.tscn")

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

	trial.preview_hearing("a4_hearing_1")
	check("trial: the hearing panel opens", trial.hearing_panel.visible)
	check("trial: the hearing offers responses", trial.hearing_box.get_child_count() >= 1)
	check("trial: the hearing presents the ordinance item", trial.hearing_lines.text.contains("Item 4"))
	trial.hearing_panel.hide()


func _visible_count() -> int:
	var count := 0
	for row in trial.interactables:
		if row.node.visible:
			count += 1
	return count
