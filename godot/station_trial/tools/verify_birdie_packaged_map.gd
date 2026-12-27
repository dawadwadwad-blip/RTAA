extends SceneTree
## Real production map flow for every Birdie decision branch, in one run.
##
## For each branch the check starts a New Game on a fresh Pilot profile, opens
## the Compromise Map with M, enters Miss Birdie's House, reviews the evidence,
## takes the decision, plays the lawsuit or haul with key input, checks the
## saved result and a fresh save reload, then returns to the map and checks the
## updated map and HUD. Refuse, condemn (the lawsuit) and relocate (the haul)
## each run on their own profile because the ledger pays one outcome per save.
##
## Runs from the source project with GIS assets and from the packed PCK:
##   godot --headless --main-pack Richmond-Free-Drive.pck --script res://tools/verify_birdie_packaged_map.gd
## Set RVA_BIRDIE_CAPTURE to a folder to also save rendered frames for each branch.

const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const FOLDER := "user://sp03_birdie_packaged_map_profiles"
const LEGACY := "user://sp03_birdie_packaged_map_legacy.cfg"

const BRANCHES := [
	{"id": "refuse", "key": KEY_F, "decision": "refuse", "outcome": "refused",
		"trust": 60, "scandal": 0, "month": 1, "month_name": "October",
		"displacement": 0, "alignment": "refused", "action": ""},
	{"id": "condemn", "key": KEY_C, "decision": "condemn", "outcome": "condemned",
		"trust": 38, "scandal": 2, "month": 1, "month_name": "October",
		"displacement": 1, "alignment": "approved", "action": "lawsuit"},
	{"id": "relocate", "key": KEY_M, "decision": "relocate", "outcome": "relocated",
		"trust": 54, "scandal": 0, "month": 2, "month_name": "November",
		"displacement": 0, "alignment": "approved_with_relocation", "action": "haul"},
]

var checks := 0
var failures: Array = []
var evidence := {}
var branch_evidence := {}
var branch_captures: Array = []
var session: Node
var driver: Node
var campaign: Node
var map: Node


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_cleanup()
	evidence["branches"] = {}
	for branch: Dictionary in BRANCHES:
		await run_branch(branch)
		_cleanup()
	release_all()
	_finish()


func run_branch(branch: Dictionary) -> void:
	var id := String(branch["id"])
	var decision := String(branch["decision"])
	var outcome := String(branch["outcome"])
	var action := String(branch["action"])
	var trust := int(branch["trust"])
	var scandal := int(branch["scandal"])
	var month := int(branch["month"])
	var month_name := String(branch["month_name"])
	var displacement := int(branch["displacement"])
	var alignment := String(branch["alignment"])
	branch_captures = []
	branch_evidence = {}
	branch_evidence["id"] = id
	branch_evidence["outcome"] = outcome
	evidence["branches"][id] = branch_evidence

	session = (load("res://pilot_start.tscn") as PackedScene).instantiate()
	root.add_child(session)
	await ticks(4)
	session.profiles = PROFILES.new(FOLDER, LEGACY)
	check("%s entry: production menu is visible" % id,
		session.mode == "main" and session.buttons.size() >= 2)
	await key(KEY_2)
	var started := false
	for tick in range(240):
		if session.mode == "playing":
			started = true
			break
		await ticks(1)
	if not check("%s entry: New Game loads the production Richmond world" % id, started):
		await close_branch()
		return
	await ticks(10)
	driver = session.world.get_node("FreeDrive")
	campaign = driver.campaign
	map = driver.tour.map if driver.tour != null else null
	check("%s world: cooked GIS FreeDrive and local tour map are available" % id,
		driver.initialized and driver.tour != null and driver.tour.available and map != null)
	var packaged := String(ProjectSettings.get_setting("application/config/name")) == "RVA Richmond | Offline Free Drive"
	var birdie_scene_path := ("res://setpieces/birdie/birdie_scene.gd" if packaged
		else "res://../gameplay_core/setpieces/birdie/birdie_scene.gd")
	check("%s package: Birdie scene resolves from the expected layout" % id,
		ResourceLoader.exists(birdie_scene_path))
	evidence["layout"] = "packaged" if packaged else "source"
	evidence["scene_path"] = birdie_scene_path
	branch_evidence["scene_path"] = birdie_scene_path
	branch_evidence["profile"] = session.active_path
	if map == null or not driver.initialized:
		await close_branch()
		return

	var before_trust: int = int(campaign.data.trust["Church Hill"])
	var before_scandal: int = int(campaign.data.scandal)
	var before_month: int = int(campaign.data.month)
	check("%s profile: a new profile starts at Trust 50, Scandal 0, September" % id,
		before_trust == 50 and before_scandal == 0 and before_month == 0)
	await key(KEY_M)
	await ticks(4)
	check("%s map: M opens the Compromise Map on Church Hill" % id,
		map.is_open and map.page == "Church Hill"
		and map.title.text.contains("Scandal %d" % before_scandal))
	if id == "refuse":
		await capture("00_map_before")
	var button: Button = null
	for candidate: Button in map.actions.get_children():
		if candidate.text == "Enter Miss Birdie's House":
			button = candidate
			break
	if not check("%s map: the Church Hill page has the Birdie entry action" % id, button != null):
		await close_branch()
		return
	button.grab_focus()
	await key(KEY_ENTER)
	await ticks(8)
	var bridge: Node = driver.birdie_bridge
	var entry: Node = bridge.entry if is_instance_valid(bridge) else null
	check("%s map entry: the map action enters Birdie with the live campaign" % id,
		not map.is_open and world_disabled(session.world) and driver.session_locked
		and is_instance_valid(entry) and entry.phase == "playing" and entry.campaign == campaign)
	if not is_instance_valid(entry):
		await close_branch()
		return
	check("%s map entry: the production Birdie mission is active" % id,
		entry.encounter != null and entry.encounter is Node3D
		and entry.encounter.mission != null
		and entry.encounter.mission.core.status == "active"
		and entry.encounter.mission.mode == "decision")
	check("%s map entry: the Birdie scene runs from the expected scene script" % id,
		entry.encounter.get_script() != null
		and entry.encounter.get_script().resource_path.ends_with("birdie_scene.gd"))
	var visible_host_layers := 0
	for node in driver.find_children("*", "CanvasLayer", true, false):
		if not entry.is_ancestor_of(node) and (node as CanvasLayer).visible:
			visible_host_layers += 1
	check("%s map entry: the host HUD is hidden while Birdie is on screen" % id,
		visible_host_layers == 0 and not driver.program_status.is_visible_in_tree()
		and not map.canvas.visible and not session.game_hint.is_visible_in_tree())
	await capture("%s_decision" % id)
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	check("%s play: five evidence keys review every piece" % id,
		entry.encounter.mission.all_reviewed())
	await key(branch["key"] as Key)
	await ticks(6)

	if id == "condemn":
		var mission = entry.encounter.mission
		check("%s decision: condemn opens the lawsuit" % id,
			entry.phase == "playing" and mission.mode == "boss"
			and mission.chosen == "condemn" and mission.core.status == "active"
			and mission.pending_attack and not mission.attack_name.is_empty())
		await capture("%s_action" % id)
		await play_lawsuit(entry)
		mission = entry.encounter.mission if is_instance_valid(entry.encounter) else null
		check("%s lawsuit: sustained objections defeat the boss and end the lawsuit" % id,
			entry.phase == "result" and entry.last_outcome == "condemned"
			and mission != null and mission.boss_defeated
			and mission.bureaucracy <= 0.0 and mission.phase >= 2
			and mission.receipt_data.get("decision", "") == "condemn"
			and int(mission.receipt_data.get("boss_phases", 0)) >= 2)
	elif id == "relocate":
		var mission = entry.encounter.mission
		check("%s decision: relocate starts the haul" % id,
			entry.phase == "playing" and mission.mode == "relocation"
			and mission.chosen == "relocate" and mission.core.status == "active")
		await drive_haul(entry, id)
		mission = entry.encounter.mission if is_instance_valid(entry.encounter) else null
		if mission != null:
			branch_evidence["haul_state"] = {
				"mode": mission.mode, "status": mission.core.status,
				"haul_s": snappedf(mission.haul_s, 0.01), "speed": snappedf(mission.haul_speed, 0.01),
				"lateral": snappedf(mission.haul_lateral, 0.01),
				"clearance_hits": mission.clearance_hits,
				"checkpoints": mission.checkpoints_passed.size(),
				"delivered": mission.delivered, "last_event": mission.last_event,
				"phase": entry.phase, "entry_outcome": entry.last_outcome,
			}
		check("%s haul: the house reaches the destination with every waypoint" % id,
			entry.phase == "result" and entry.last_outcome == "relocated"
			and mission != null and mission.delivered
			and mission.haul_s >= mission.relocation_route_length() - 1.0
			and mission.checkpoints_passed.size() == 3
			and mission.clearance_hits == 0
			and mission.receipt_data.get("decision", "") == "relocate"
			and bool(mission.receipt_data.get("house_delivered", false)))
	else:
		check("%s decision: refuse resolves without a lawsuit or haul" % id,
			entry.phase == "result" and entry.last_outcome == "refused"
			and entry.encounter != null and entry.encounter.mission.mode == "decision")

	check("%s completion: %s is saved once through pilot_campaign" % [id, outcome],
		entry.phase == "result" and entry.last_outcome == outcome and entry.last_error.is_empty()
		and int(campaign.data.trust["Church Hill"]) == trust
		and int(campaign.data.scandal) == scandal
		and int(campaign.data.month) == month)
	var receipts: Dictionary = campaign.setpiece_ledger().get("receipts", {})
	var effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	var stored_receipt: Dictionary = receipts.get("setpiece_birdie", {})
	check("%s completion: one receipt carries the authored campaign effects" % id,
		receipts.size() == 1
		and String(stored_receipt.get("outcome", "")) == outcome
		and String(stored_receipt.get("decision", "")) == decision
		and String(stored_receipt.get("set_piece", "")) == "setpiece_birdie"
		and int(effects.get("displacement", -1)) == displacement
		and String(effects.get("project", {}).get("rail_alignment", "")) == alignment)
	var saved = CAMPAIGN.new(session.active_path)
	check("%s completion: a fresh save load matches campaign state" % id,
		saved.writable
		and String(saved.setpiece_receipt("setpiece_birdie").get("outcome", "")) == outcome
		and String(saved.setpiece_receipt("setpiece_birdie").get("decision", "")) == decision
		and int(saved.data.trust["Church Hill"]) == trust
		and int(saved.data.scandal) == scandal
		and int(saved.data.month) == month)
	saved.free()
	var result_text: String = entry.body.text
	check("%s completion: the result screen reports the saved outcome" % id,
		entry.heading.text.contains("Outcome saved")
		and result_text.contains("Outcome · " + outcome)
		and result_text.contains("Church Hill Trust · %d" % trust)
		and result_text.contains("Scandal · %d" % scandal)
		and result_text.contains("Month · %d" % month)
		and result_text.contains("Displacement · %d" % displacement)
		and result_text.contains("Rail alignment · " + alignment))
	branch_evidence["result_heading"] = entry.heading.text
	branch_evidence["result_screen"] = result_text
	await capture("%s_result" % id)
	await key(KEY_ENTER)
	await ticks(10)
	check("%s return: the world restores and the map reopens" % id,
		not is_instance_valid(bridge.entry) and session.world.process_mode == Node.PROCESS_MODE_INHERIT
		and not driver.session_locked and map.is_open and map.page == "Church Hill")
	check("%s return: the host HUD is visible again" % id,
		driver.program_status.is_visible_in_tree() and map.canvas.visible
		and session.game_hint.is_visible_in_tree())
	check("%s return: the map shows updated Trust, Scandal and month" % id,
		map.title.text.contains(month_name)
		and map.title.text.contains("Scandal %d" % scandal)
		and map.text.text.contains("Trust · %d / 60 required" % trust))
	check("%s return: the map shows the recorded Birdie outcome" % id,
		map.text.text.contains("Outcome recorded · " + outcome))
	check("%s return: the production HUD summary shows the updated campaign state" % id,
		driver.program_status.text.contains(month_name)
		and driver.program_status.text.contains("Church Hill Trust %d" % trust)
		and driver.program_status.text.contains("Scandal %d" % scandal))
	check("%s return: the save notice reports the saved summary" % id,
		driver.save_notice.text.contains("Miss Birdie's House · ")
		and driver.save_notice.text.contains(month_name)
		and driver.save_notice.text.contains("Church Hill Trust %d" % trust))
	await capture("%s_map_after" % id)
	branch_evidence["trust_before"] = before_trust
	branch_evidence["trust_after"] = int(campaign.data.trust["Church Hill"])
	branch_evidence["scandal_before"] = before_scandal
	branch_evidence["scandal_after"] = int(campaign.data.scandal)
	branch_evidence["month_before"] = before_month
	branch_evidence["month_after"] = int(campaign.data.month)
	branch_evidence["map_title_after"] = map.title.text
	branch_evidence["map_text_after"] = map.text.text
	branch_evidence["hud_status_after"] = driver.program_status.text
	branch_evidence["save_notice"] = driver.save_notice.text
	branch_evidence["captures"] = branch_captures.duplicate()
	if id == "refuse":
		await direct_free_drive_flow()
	await close_branch()


## Proves the direct Mission 12 free-drive entry/exit path on the real world:
## cancel restores the player, vehicle, camera and HUD; a replay after the
## completed save is rejected without changing save bytes; result Esc exits
## back to free drive.
func direct_free_drive_flow() -> void:
	map.close()
	await ticks(4)
	var before_state := free_drive_state(driver)
	var before_bytes := FileAccess.get_file_as_bytes(session.active_path)
	var returns: Array = []
	var states: Array = []
	var bridge: Node = driver.birdie_bridge
	var on_return := func(outcome: String) -> void:
		returns.append(outcome)
		states.append(free_drive_state(driver))
	bridge.returned.connect(on_return)
	check("direct free drive: entry starts Mission 12", driver.enter_birdie_house(false))
	await ticks(8)
	var direct_entry: Node = bridge.entry
	check("direct free drive: entry pauses the world and hides the host HUD",
		world_disabled(session.world) and driver.session_locked
		and is_instance_valid(direct_entry) and direct_entry.phase == "playing"
		and not map.is_open and not driver.program_status.is_visible_in_tree())
	if not is_instance_valid(direct_entry):
		return
	await key(KEY_1)
	await key(KEY_ESCAPE)
	await ticks(10)
	check("direct free drive: cancel saves nothing and restores player and vehicle state",
		returns == [""] and not is_instance_valid(bridge.entry)
		and session.world.process_mode == Node.PROCESS_MODE_INHERIT
		and not driver.session_locked and not map.is_open
		and driver.program_status.is_visible_in_tree() and session.game_hint.is_visible_in_tree()
		and not states.is_empty() and same_drive_state(before_state, states.back())
		and FileAccess.get_file_as_bytes(session.active_path) == before_bytes)
	if not check("direct free drive: replay entry after the completed save starts",
			driver.enter_birdie_house(false)):
		return
	await ticks(8)
	direct_entry = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	await key(KEY_F)
	await ticks(8)
	check("direct free drive: duplicate outcome is rejected without another payout",
		is_instance_valid(direct_entry) and direct_entry.phase == "result"
		and direct_entry.heading.text.contains("Not recorded")
		and direct_entry.last_error.contains("already recorded")
		and FileAccess.get_file_as_bytes(session.active_path) == before_bytes
		and int(campaign.data.trust["Church Hill"]) == 60)
	await key(KEY_ESCAPE)
	await ticks(10)
	check("direct free drive: result Esc returns to free drive with state restored",
		returns == ["", "refused"] and not is_instance_valid(bridge.entry)
		and session.world.process_mode == Node.PROCESS_MODE_INHERIT
		and not driver.session_locked and not map.is_open
		and driver.program_status.is_visible_in_tree()
		and not states.is_empty() and same_drive_state(before_state, states.back()))
	branch_evidence["direct_free_drive"] = {"returns": returns, "checks": "cancel, replay, result Esc"}


func free_drive_state(host: Node) -> Dictionary:
	return {
		"body_transform": host.body.global_transform,
		"body_velocity": host.body.velocity,
		"walker_transform": host.walker.global_transform,
		"camera_transform": host.camera.global_transform,
		"camera_current": host.camera.current,
		"speed": host.speed,
		"yaw": host.yaw,
		"on_foot": host.on_foot,
		"walk_yaw": host.walk_yaw,
	}


func same_drive_state(a: Dictionary, b: Dictionary) -> bool:
	if b.is_empty():
		return false
	for key: String in ["body_transform", "walker_transform", "camera_transform"]:
		var ta: Transform3D = a[key]
		var tb: Transform3D = b[key]
		if ta.origin.distance_to(tb.origin) > 0.0001:
			return false
		if ta.basis.x.distance_to(tb.basis.x) > 0.0001 \
				or ta.basis.y.distance_to(tb.basis.y) > 0.0001 \
				or ta.basis.z.distance_to(tb.basis.z) > 0.0001:
			return false
	if (a["body_velocity"] as Vector3).distance_to(b["body_velocity"] as Vector3) > 0.0001:
		return false
	for key: String in ["speed", "yaw", "walk_yaw"]:
		if absf(float(a[key]) - float(b[key])) > 0.0001:
			return false
	return bool(a["camera_current"]) == bool(b["camera_current"]) \
		and bool(a["on_foot"]) == bool(b["on_foot"])


func play_lawsuit(entry: Node) -> void:
	var guard := 0
	while guard < 600 and entry.phase == "playing":
		var mission = entry.encounter.mission if is_instance_valid(entry.encounter) else null
		if mission == null or mission.core.status != "active" or mission.mode != "boss":
			break
		await key(KEY_E)
		guard += 1
	await ticks(8)
	if is_instance_valid(entry.encounter):
		branch_evidence["lawsuit_inputs"] = guard


func drive_haul(entry: Node, id: String) -> void:
	var w_down := false
	var a_down := false
	var d_down := false
	var captured := false
	var guard := 0
	var started_ms := Time.get_ticks_msec()
	var mission = entry.encounter.mission
	hold_key(KEY_W, true)
	w_down = true
	while guard < 9000 and Time.get_ticks_msec() - started_ms < 120000 and entry.phase == "playing":
		if not is_instance_valid(entry.encounter):
			break
		mission = entry.encounter.mission
		if mission == null or mission.core.status != "active" or mission.mode != "relocation":
			break
		if not captured and mission.haul_s >= 150.0:
			captured = true
			await capture("%s_action" % id)
		if mission.haul_s >= mission.relocation_route_length() - 0.05:
			break
		var gate: Dictionary = mission.relocation_clearance_at(mission.haul_s + 24.0)
		var target := float(gate.get("lateral", 0.0)) if not gate.is_empty() else 0.0
		var error: float = target - float(mission.haul_lateral)
		var want_d: bool = error > 0.08
		var want_a: bool = error < -0.08
		if want_d != d_down:
			hold_key(KEY_D, want_d)
			d_down = want_d
		if want_a != a_down:
			hold_key(KEY_A, want_a)
			a_down = want_a
		guard += 1
		await ticks(1)
	release_all()
	await ticks(4)
	if entry.phase == "playing" and is_instance_valid(entry.encounter):
		mission = entry.encounter.mission
		if (mission != null and mission.core.status == "active"
				and mission.haul_s >= mission.relocation_route_length() - 1.0
				and mission.haul_speed <= 1.0):
			await key(KEY_E)
			await ticks(8)
	branch_evidence["haul_ticks"] = guard
	branch_evidence["haul_seconds"] = snappedf(float(Time.get_ticks_msec() - started_ms) / 1000.0, 0.1)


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
		branch_captures.append(name + ".png")


func world_disabled(world: Node) -> bool:
	return world.process_mode == Node.PROCESS_MODE_DISABLED


func hold_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func release_all() -> void:
	for code: Key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_F, KEY_C, KEY_M]:
		hold_key(code, false)


func key(code: Key) -> void:
	hold_key(code, true)
	await ticks(3)
	hold_key(code, false)
	await ticks(3)


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func close_branch() -> void:
	release_all()
	if session != null and is_instance_valid(session):
		session.queue_free()
		session = null
	await ticks(4)
	driver = null
	campaign = null
	map = null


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
		"schema": "rva-sp03-birdie-packaged-map/2",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": evidence,
		"limitations": [
			"Input is parsed InputEventKey traffic, not physical key presses.",
			"Visual and feel acceptance is still owner review; set RVA_BIRDIE_CAPTURE to a folder to save rendered frames.",
			"Each branch uses its own fresh Pilot profile because the ledger pays one Birdie outcome per save.",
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
		print("PASS: Miss Birdie packaged production map flow (refuse, condemn, lawsuit, relocate, haul).")
	quit(0 if failures.is_empty() else 1)
