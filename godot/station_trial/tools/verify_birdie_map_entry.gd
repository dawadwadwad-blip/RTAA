extends SceneTree
## End-to-end headless flow from the production Compromise Map into Miss Birdie's
## House and back, using the real map UI, bridge, overlay and Pilot campaign.
##
##   godot --headless --path godot/station_trial --script res://tools/verify_birdie_map_entry.gd
##
## The host world is a minimal fixture because the external GIS scenes are not
## present in this worktree. The map button, bridge, Birdie scene, campaign save
## and return-to-map path are the production scripts.

const BRIDGE := preload("res://pilot_birdie_bridge.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const MAP := preload("res://pilot_map.gd")
const FOLDER := "user://sp03_birdie_map_profiles"
const LEGACY := "user://sp03_birdie_map_legacy.cfg"

var checks := 0
var failures: Array = []
var report_evidence := {}

class FakeStory extends Node:
	var opened := false
	func close() -> void:
		opened = false

class FakeTour extends Node:
	var driver: Node
	var campaign: Node
	var map: Node
	var fixture: Node3D
	func next_fixture(_district: String) -> Node3D:
		return fixture
	func pledge_dialog() -> void:
		pass
	func show_ledger() -> void:
		pass
	func offer_dialog(_district: String, _id: String) -> void:
		pass

class MapHost extends Node3D:
	var campaign: Node
	var story: Node
	var tour: Node
	var bridge: Node
	var body: Node3D
	var walker: Node3D
	var camera: Camera3D
	var network := {"nodes": [{"id": 1, "xz": [0.0, 0.0]}, {"id": 2, "xz": [10.0, 10.0]}],
		"edges": [{"a": 1, "b": 2, "name": "East Broad Street"}]}
	var on_foot := false
	var session_locked := false
	var input_resume_frame := 0
	var save_messages: Array = []
	var hud_updates := 0
	var enter_calls := 0

	func show_save_message(message: String) -> void:
		save_messages.append(message)

	func update_hud() -> void:
		hud_updates += 1

	func enter_birdie_house(return_to_map := false) -> bool:
		enter_calls += 1
		return bridge.enter(return_to_map)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_cleanup()
	var profiles = PROFILES.new(FOLDER, LEGACY)
	var path: String = profiles.create()
	if not check("temporary Pilot profile created", not path.is_empty()):
		_finish()
		return
	var campaign = CAMPAIGN.new(path)
	var world := Node3D.new()
	root.add_child(world)
	var host := MapHost.new()
	host.name = "FreeDrive"
	host.campaign = campaign
	world.add_child(host)
	host.body = Node3D.new()
	host.add_child(host.body)
	host.walker = Node3D.new()
	host.add_child(host.walker)
	host.camera = Camera3D.new()
	host.camera.current = true
	host.add_child(host.camera)
	var story := FakeStory.new()
	host.story = story
	host.add_child(story)
	var tour := FakeTour.new()
	tour.driver = host
	tour.campaign = campaign
	var fixture := Node3D.new()
	fixture.position = Vector3(2, 0, 3)
	world.add_child(fixture)
	tour.fixture = fixture
	host.tour = tour
	world.add_child(tour)
	var map = MAP.new()
	map.tour = tour
	tour.map = map
	tour.add_child(map)
	await frames(3)
	var bridge = BRIDGE.new()
	bridge.host = host
	bridge.campaign = campaign
	bridge.map = map
	host.bridge = bridge
	host.add_child(bridge)
	map.open()
	await frames(3)
	check("map: opens on the Church Hill page with month and Scandal",
		map.is_open and map.page == "Church Hill"
		and map.title.text.contains("September") and map.title.text.contains("Scandal 0"))
	check("map: Church Hill shows the initial Trust",
		map.text.text.contains("Trust · 50 / 60 required"))
	var button: Button = null
	for candidate: Button in map.actions.get_children():
		if candidate.text == "Enter Miss Birdie's House":
			button = candidate
			break
	if not check("map: the Church Hill page has the Birdie entry action", button != null):
		_finish()
		return
	button.grab_focus()
	await key(KEY_ENTER)
	await frames(4)
	check("map entry: the button enters Birdie's scene with the live campaign",
		host.enter_calls == 1 and not map.is_open and world.process_mode == Node.PROCESS_MODE_DISABLED
		and host.session_locked and is_instance_valid(bridge.entry)
		and bridge.entry.phase == "playing" and bridge.entry.campaign == campaign)
	if not is_instance_valid(bridge.entry):
		_finish()
		return
	check("map entry: the Birdie mission is active",
		bridge.entry.encounter != null and bridge.entry.encounter.mission != null
		and bridge.entry.encounter.mission.core.status == "active"
		and bridge.entry.encounter.mission.mode == "decision")
	report_evidence["entry_phase"] = bridge.entry.phase
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	check("map play: key input reviews all evidence",
		bridge.entry.encounter.mission.all_reviewed())
	await key(KEY_F)
	await frames(4)
	check("map completion: refuse is saved once through pilot_campaign",
		bridge.entry.phase == "result"
		and bridge.entry.last_outcome == "refused" and bridge.entry.last_error.is_empty()
		and int(campaign.data.trust["Church Hill"]) == 60 and int(campaign.data.scandal) == 0
		and int(campaign.data.month) == 1)
	var receipts: Dictionary = campaign.setpiece_ledger().get("receipts", {})
	check("map completion: one receipt is stored and applied once",
		receipts.size() == 1
		and String(receipts.get("setpiece_birdie", {}).get("outcome", "")) == "refused"
		and int(campaign.data.trust["Church Hill"]) == 60)
	var saved = CAMPAIGN.new(path)
	check("map completion: a fresh campaign reload sees the saved outcome",
		saved.writable
		and String(saved.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "refused"
		and int(saved.data.trust["Church Hill"]) == 60
		and int(saved.data.month) == 1 and int(saved.data.scandal) == 0)
	saved.free()
	report_evidence["result_screen"] = bridge.entry.body.text
	await key(KEY_ENTER)
	await frames(5)
	check("map return: exiting restores the world and reopens the map",
		not is_instance_valid(bridge.entry) and world.process_mode == Node.PROCESS_MODE_INHERIT
		and not host.session_locked and host.camera.current and map.is_open
		and map.page == "Church Hill")
	check("map return: the map shows updated Trust, Scandal and month",
		map.title.text.contains("October") and map.title.text.contains("Scandal 0")
		and map.text.text.contains("Trust · 60 / 60 required"))
	check("map return: the map shows the recorded Birdie outcome",
		map.text.text.contains("Outcome recorded · refused"))
	check("map return: the host HUD and save notice were updated",
		host.hud_updates > 0 and not host.save_messages.is_empty()
		and String(host.save_messages.back()).contains("Church Hill Trust 60"))
	report_evidence["map_title_after"] = map.title.text
	report_evidence["map_text_after"] = map.text.text
	report_evidence["trust_church_hill"] = int(campaign.data.trust["Church Hill"])
	report_evidence["scandal"] = int(campaign.data.scandal)
	report_evidence["month"] = int(campaign.data.month)
	report_evidence["save_notice"] = host.save_messages.back() if not host.save_messages.is_empty() else ""
	world.queue_free()
	campaign.free()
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
		"schema": "rva-sp03-birdie-map-entry/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": report_evidence,
		"limitations": [
			"Headless only: input is parsed InputEventKey traffic, not physical key presses.",
			"No rendered frame exists, so visual and feel acceptance is still owner review.",
			"The host world is a minimal fixture because external GIS world assets are absent from this worktree.",
		],
	}
	var target := OS.get_environment("RVA_BIRDIE_MAP_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/sp03_birdie/map_entry_report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Miss Birdie map entry and return.")
	quit(0 if failures.is_empty() else 1)
