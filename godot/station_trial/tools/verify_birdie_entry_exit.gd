extends SceneTree
## Deterministic entry and exit through the playable Miss Birdie wrapper.
##
##   godot --headless --path godot/station_trial --script res://tools/verify_birdie_entry_exit.gd
##
## Uses parsed key input events for entry, evidence, decision and exit, and a
## temporary Pilot profile.

const FLOW := preload("res://pilot_birdie_entry.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const FOLDER := "user://sp03_birdie_entry_profiles"
const LEGACY := "user://sp03_birdie_entry_legacy.cfg"

var checks := 0
var failures: Array = []
var exited_outcomes: Array = []
var report_evidence := {}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_cleanup()
	var profiles = PROFILES.new(FOLDER, LEGACY)
	var path: String = profiles.create()
	if not check("temporary Pilot profile created", not path.is_empty()):
		_finish()
		return
	var flow = FLOW.new()
	flow.profile_path = path
	flow.exited.connect(func(outcome: String) -> void: exited_outcomes.append(outcome))
	root.add_child(flow)
	await frames(3)
	check("entry: starts on the production entry screen", flow.phase == "entry"
		and flow.layer.visible and flow.heading.text == "Miss Birdie's House")
	check("entry: shows the Pilot profile summary",
		flow.body.text.contains("Profile ·") and flow.body.text.contains("Church Hill Trust"))
	await key(KEY_ENTER)
	check("entry: Enter enters Birdie's scene", flow.phase == "playing"
		and flow.encounter != null and not flow.layer.visible)
	if flow.encounter == null:
		_finish()
		return
	check("entry: the Birdie mission is active", flow.encounter.mission != null
		and flow.encounter.mission.core.status == "active"
		and flow.encounter.mission.mode == "decision")
	# Interact through the scene's real key handler: five evidence keys and refuse.
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	check("play: all five evidence topics are reviewed by key input",
		flow.encounter.mission.all_reviewed())
	await key(KEY_F)
	await frames(4)
	check("exit: completed outcome is saved once and shows the result screen",
		flow.phase == "result" and flow.layer.visible
		and flow.last_outcome == "refused" and flow.last_error.is_empty())
	var saved = CAMPAIGN.new(path)
	check("save: the outcome is in the Pilot profile", saved.writable
		and String(saved.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "refused")
	check("save: authored effects are applied once", int(saved.data.trust["Church Hill"]) == 60
		and int(saved.data.scandal) == 0 and int(saved.data.month) == 1)
	var effects: Dictionary = saved.setpiece_ledger().get("effects", {})
	check("save: displacement and project effects reached campaign state",
		int(effects.get("displacement", -1)) == 0
		and String(effects.get("project", {}).get("rail_alignment", "")) == "refused")
	report_evidence["result_screen"] = flow.body.text
	saved.free()
	await key(KEY_ENTER)
	await frames(4)
	check("exit: Enter exits the scene back to the entry summary",
		flow.phase == "entry" and flow.encounter == null and flow.layer.visible
		and exited_outcomes == ["refused"])
	check("exit: the entry summary shows the recorded outcome",
		flow.body.text.contains("Recorded outcome · refused"))
	var readable := ConfigFile.new()
	check("exit: the Pilot save keeps version 4 and the receipt",
		readable.load(path) == OK
		and int(readable.get_value("pilot", "state", {}).get("version", 0)) == 4
		and String(readable.get_value("pilot", "state", {}).get("setpieces", {}).get("receipts", {})
			.get("setpiece_birdie", {}).get("outcome", "")) == "refused")
	var reloaded = CAMPAIGN.new(path)
	check("exit: a fresh campaign instance reloads the saved outcome once",
		reloaded.writable and int(reloaded.data.trust["Church Hill"]) == 60
		and String(reloaded.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "refused")
	report_evidence["profile"] = path
	report_evidence["exited"] = exited_outcomes
	report_evidence["trust_church_hill"] = int(reloaded.data.trust["Church Hill"])
	reloaded.free()
	flow.queue_free()
	await frames(2)
	_cleanup()
	_finish()


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await frames(3)
	event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	Input.parse_input_event(event)
	await frames(2)


func frames(count: int) -> void:
	for index in count:
		await process_frame


func _cleanup() -> void:
	var directory := DirAccess.open(FOLDER)
	if directory != null:
		for name in directory.get_files():
			DirAccess.remove_absolute(FOLDER.path_join(name))
	if FileAccess.file_exists(LEGACY):
		DirAccess.remove_absolute(LEGACY)


func check(label: String, condition: bool) -> bool:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: " + label)
	return condition


func _finish() -> void:
	var report := {
		"schema": "rva-sp03-birdie-entry-exit/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": report_evidence,
		"limitations": [
			"Headless only: input is parsed InputEventKey traffic, not physical key presses.",
			"No rendered frame exists, so visual and feel acceptance is still owner review.",
			"Standalone source-run flow; no map placement or GIS world is involved.",
		],
	}
	var target := OS.get_environment("RVA_BIRDIE_ENTRY_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/sp03_birdie/entry_exit_report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Miss Birdie entry and exit.")
	quit(0 if failures.is_empty() else 1)
