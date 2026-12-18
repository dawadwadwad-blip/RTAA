extends SceneTree
## Real production map flow: start a new Pilot profile, open the Compromise Map
## with M, enter Miss Birdie's House, complete it with key input, and return to
## the map with updated Trust, Scandal and month.
##
## Runs from the source project with GIS assets and from the packed PCK:
##   godot --headless --main-pack Richmond-Free-Drive.pck --script res://tools/verify_birdie_packaged_map.gd

const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const FOLDER := "user://sp03_birdie_packaged_map_profiles"
const LEGACY := "user://sp03_birdie_packaged_map_legacy.cfg"

var checks := 0
var failures: Array = []
var evidence := {}
var session: Node
var driver: Node
var campaign: Node
var map: Node


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_cleanup()
	session = (load("res://pilot_start.tscn") as PackedScene).instantiate()
	root.add_child(session)
	await ticks(4)
	session.profiles = PROFILES.new(FOLDER, LEGACY)
	check("entry: production menu is visible", session.mode == "main" and session.buttons.size() >= 2)
	await key(KEY_2)
	var started := false
	for tick in range(240):
		if session.mode == "playing":
			started = true
			break
		await ticks(1)
	if not check("entry: New Game loads the production Richmond world", started):
		_finish()
		return
	await ticks(10)
	driver = session.world.get_node("FreeDrive")
	campaign = driver.campaign
	map = driver.tour.map if driver.tour != null else null
	check("world: cooked GIS FreeDrive and local tour map are available",
		driver.initialized and driver.tour != null and driver.tour.available and map != null)
	var packaged := String(ProjectSettings.get_setting("application/config/name")) == "RVA Richmond | Offline Free Drive"
	var birdie_scene_path := ("res://setpieces/birdie/birdie_scene.gd" if packaged
		else "res://../gameplay_core/setpieces/birdie/birdie_scene.gd")
	check("package: Birdie scene resolves from the expected layout",
		ResourceLoader.exists(birdie_scene_path))
	evidence["layout"] = "packaged" if packaged else "source"
	evidence["scene_path"] = birdie_scene_path
	evidence["profile"] = session.active_path
	if map == null or not driver.initialized:
		_finish()
		return
	var before_trust: int = int(campaign.data.trust["Church Hill"])
	var before_scandal: int = int(campaign.data.scandal)
	var before_month: int = int(campaign.data.month)
	await key(KEY_M)
	await ticks(4)
	check("map: M opens the Compromise Map on Church Hill",
		map.is_open and map.page == "Church Hill"
		and map.title.text.contains("Scandal %d" % before_scandal))
	await capture("01_map_before")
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
	await ticks(8)
	var bridge: Node = driver.birdie_bridge
	var entry: Node = bridge.entry if is_instance_valid(bridge) else null
	check("map entry: the map action enters Birdie with the live campaign",
		not map.is_open and world_disabled(session.world) and driver.session_locked
		and is_instance_valid(entry) and entry.phase == "playing" and entry.campaign == campaign)
	if not is_instance_valid(entry):
		_finish()
		return
	check("map entry: the production Birdie mission is active",
		entry.encounter != null and entry.encounter.mission != null
		and entry.encounter.mission.core.status == "active"
		and entry.encounter.mission.mode == "decision")
	var visible_host_layers := 0
	for node in driver.find_children("*", "CanvasLayer", true, false):
		if not entry.is_ancestor_of(node) and (node as CanvasLayer).visible:
			visible_host_layers += 1
	check("map entry: the host HUD is hidden while Birdie is on screen",
		visible_host_layers == 0 and not driver.program_status.is_visible_in_tree()
		and not map.canvas.visible and not session.game_hint.is_visible_in_tree())
	await capture("02_birdie_decision")
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	check("play: five evidence keys review every piece", entry.encounter.mission.all_reviewed())
	await key(KEY_F)
	await ticks(6)
	check("completion: refuse is saved once through pilot_campaign",
		entry.phase == "result" and entry.last_outcome == "refused" and entry.last_error.is_empty()
		and int(campaign.data.trust["Church Hill"]) == before_trust + 10
		and int(campaign.data.scandal) == before_scandal
		and int(campaign.data.month) == before_month + 1)
	var receipts: Dictionary = campaign.setpiece_ledger().get("receipts", {})
	var effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	check("completion: one receipt carries the authored campaign effects",
		receipts.size() == 1
		and String(receipts.get("setpiece_birdie", {}).get("outcome", "")) == "refused"
		and int(effects.get("displacement", -1)) == 0
		and String(effects.get("project", {}).get("rail_alignment", "")) == "refused")
	var saved = CAMPAIGN.new(session.active_path)
	check("completion: a fresh save load matches campaign state",
		saved.writable
		and String(saved.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "refused"
		and int(saved.data.trust["Church Hill"]) == before_trust + 10
		and int(saved.data.scandal) == before_scandal
		and int(saved.data.month) == before_month + 1)
	saved.free()
	evidence["result_screen"] = entry.body.text
	await capture("03_birdie_result")
	await key(KEY_ENTER)
	await ticks(10)
	check("return: the world restores and the map reopens",
		not is_instance_valid(bridge.entry) and session.world.process_mode == Node.PROCESS_MODE_INHERIT
		and not driver.session_locked and map.is_open and map.page == "Church Hill")
	check("return: the host HUD is visible again",
		driver.program_status.is_visible_in_tree() and map.canvas.visible
		and session.game_hint.is_visible_in_tree())
	check("return: the map shows updated Trust, Scandal and month",
		map.title.text.contains("Scandal %d" % before_scandal)
		and map.title.text.contains("October")
		and map.text.text.contains("Trust · %d / 60 required" % (before_trust + 10)))
	check("return: the map shows the recorded Birdie outcome",
		map.text.text.contains("Outcome recorded · refused"))
	check("return: the production HUD summary shows the updated campaign state",
		driver.program_status.text.contains("October")
		and driver.program_status.text.contains("Church Hill Trust %d" % (before_trust + 10))
		and driver.program_status.text.contains("Scandal %d" % before_scandal))
	evidence["map_title_after"] = map.title.text
	evidence["map_text_after"] = map.text.text
	evidence["hud_status_after"] = driver.program_status.text
	evidence["save_notice"] = driver.save_notice.text
	await capture("04_map_after")
	evidence["trust_before"] = before_trust
	evidence["trust_after"] = int(campaign.data.trust["Church Hill"])
	evidence["scandal_before"] = before_scandal
	evidence["scandal_after"] = int(campaign.data.scandal)
	evidence["month_before"] = before_month
	evidence["month_after"] = int(campaign.data.month)
	session.queue_free()
	await ticks(4)
	_cleanup()
	_finish()


func capture(name: String) -> void:
	var directory := OS.get_environment("RVA_BIRDIE_CAPTURE")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	if shot != null and shot.save_png(directory.path_join(name + ".png")) == OK:
		if not evidence.has("captures"):
			evidence["captures"] = []
		evidence["captures"].append(name + ".png")


func world_disabled(world: Node) -> bool:
	return world.process_mode == Node.PROCESS_MODE_DISABLED


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await ticks(3)
	event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	Input.parse_input_event(event)
	await ticks(3)


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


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
		"schema": "rva-sp03-birdie-packaged-map/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": evidence,
		"limitations": [
			"Input is parsed InputEventKey traffic, not physical key presses.",
			"Visual and feel acceptance is still owner review; set RVA_BIRDIE_CAPTURE to a folder to save rendered frames.",
		],
	}
	var target := OS.get_environment("RVA_BIRDIE_PACKAGED_MAP_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/sp03_birdie/packaged_map_report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Miss Birdie packaged production map flow.")
	quit(0 if failures.is_empty() else 1)
