extends SceneTree
## Mission 12 entry and exit flow for Miss Birdie's House.
##
##   godot --headless --path godot/station_trial --script res://tools/verify_birdie_mission_flow.gd
##
## Runs the real production bridge, entry overlay, Birdie scene, Pilot campaign
## save and receipt adapter against a host fixture that exposes the same player,
## vehicle and camera fields as FreeDrive. Covers all three decisions, free-drive
## state preservation, safe cancellation while playing and on the result screen,
## interrupted runs, fresh save reloads and replay attempts.

const BRIDGE := preload("res://pilot_birdie_bridge.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const FOLDER := "user://sp03_birdie_mission_flow_profiles"
const LEGACY := "user://sp03_birdie_mission_flow_legacy.cfg"

class FakeStory extends Node:
	var opened := false
	func close() -> void:
		opened = false

class FakeTour extends Node:
	var map: Node = null

class MissionHost extends Node3D:
	var campaign: Node
	var story: Node
	var tour: Node
	var bridge: Node
	var body: CharacterBody3D
	var walker: CharacterBody3D
	var camera: Camera3D
	var hud_layer: CanvasLayer
	var map_open := false
	var on_foot := false
	var session_locked := false
	var input_resume_frame := 0
	var speed := 0.0
	var yaw := 0.0
	var walk_yaw := 0.0
	var last_road := "East Broad Street"
	var checkpoint_index := 2
	var completed_laps := 1
	var road_poll := 0.17
	var interaction_time := 0.0
	var save_messages: Array = []
	var hud_updates := 0

	func show_save_message(message: String) -> void:
		save_messages.append(message)

	func update_hud() -> void:
		hud_updates += 1

	func enter_birdie_house(return_to_map := false) -> bool:
		return bridge.enter(return_to_map)

var checks := 0
var failures: Array = []
var evidence := {}
var returned_outcomes: Array = []
var returned_states: Array = []


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_cleanup()
	await refuse_flow()
	_cleanup()
	await condemn_flow()
	_cleanup()
	await relocate_flow()
	_cleanup()
	Engine.time_scale = 1.0
	release_all()
	_finish()


func refuse_flow() -> void:
	evidence["refuse"] = {}
	var path := _new_profile()
	if not check("refuse: profile created", not path.is_empty()):
		return
	var setup := _make_host(path)
	var host: MissionHost = setup.host
	var campaign: Node = setup.campaign
	var bridge: Node = setup.bridge
	var before_data: Dictionary = campaign.data.duplicate(true)
	var before_bytes := _bytes(path)
	_configure_driving(host)
	var before_state := _state(host)
	connect_return(host, bridge)
	check("refuse: free-drive entry starts Mission 12", bridge.enter(false))
	await frames(4)
	var entry: Node = bridge.entry
	check("refuse: entry pauses free drive and opens Birdie",
		host.get_parent().process_mode == Node.PROCESS_MODE_DISABLED
		and host.session_locked and is_instance_valid(entry)
		and entry.phase == "playing" and entry.campaign == campaign)
	check("refuse: entry hides the host HUD", not host.hud_layer.visible)
	# Interrupt during evidence review. Nothing is saved and the host is restored.
	await key(KEY_1)
	await key(KEY_2)
	check("refuse: partial evidence is not an outcome",
		entry.encounter.mission.reviewed.size() == 2
		and entry.encounter.mission.receipt_data.is_empty())
	await key(KEY_ESCAPE)
	await frames(4)
	check("refuse cancel: returns to free drive without a receipt",
		returned_outcomes == [""] and not is_instance_valid(bridge.entry)
		and host.get_parent().process_mode == Node.PROCESS_MODE_INHERIT
		and not host.session_locked and host.camera.current)
	check("refuse cancel: host HUD, map and save notice are unchanged",
		host.hud_layer.visible and not host.map_open and host.save_messages.is_empty())
	check("refuse cancel: player and vehicle state is restored exactly",
		_state_matches(before_state, returned_states.back() if not returned_states.is_empty() else {}))
	check("refuse cancel: campaign state, receipt and save bytes are unchanged",
		campaign.data == before_data and campaign.setpiece_receipt("setpiece_birdie").is_empty()
		and _bytes(path) == before_bytes)
	# Re-enter after the interruption and complete refuse through key input.
	if not check("refuse: re-entry after cancel succeeds", bridge.enter(false)):
		return
	await frames(4)
	entry = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	check("refuse: all evidence is reviewed", entry.encounter.mission.all_reviewed())
	await key(KEY_F)
	await frames(4)
	check("refuse: decision saves once through the existing receipt path",
		entry.phase == "result" and entry.last_outcome == "refused"
		and entry.heading.text.contains("Outcome saved") and entry.last_error.is_empty()
		and int(campaign.data.trust["Church Hill"]) == 60 and int(campaign.data.scandal) == 0
		and int(campaign.data.month) == 1)
	var receipts: Dictionary = campaign.setpiece_ledger().get("receipts", {})
	var effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	check("refuse: one receipt carries the authored effects",
		receipts.size() == 1
		and String(receipts.get("setpiece_birdie", {}).get("outcome", "")) == "refused"
		and int(effects.get("displacement", -1)) == 0
		and String(effects.get("project", {}).get("rail_alignment", "")) == "refused")
	var saved_bytes := _bytes(path)
	var fresh = CAMPAIGN.new(path)
	check("refuse: fresh save reload matches once-only state",
		fresh.writable and int(fresh.data.trust["Church Hill"]) == 60
		and int(fresh.data.scandal) == 0 and int(fresh.data.month) == 1
		and String(fresh.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "refused")
	fresh.free()
	# Esc on the result screen exits safely to free drive, not the host game.
	await key(KEY_ESCAPE)
	await frames(4)
	check("refuse result: Esc exits to free drive and preserves the outcome",
		returned_outcomes == ["", "refused"] and not is_instance_valid(bridge.entry)
		and host.get_parent().process_mode == Node.PROCESS_MODE_INHERIT
		and not host.session_locked and host.hud_layer.visible and not host.map_open
		and _state_matches(before_state, returned_states.back())
		and int(campaign.data.trust["Church Hill"]) == 60 and _bytes(path) == saved_bytes)
	# Replay the same decision after a reload. The adapter must reject it once.
	campaign.reload()
	var reloaded_data: Dictionary = campaign.data.duplicate(true)
	var reloaded_bytes := _bytes(path)
	connect_return(host, bridge)
	if check("refuse replay: re-entry after reload succeeds", bridge.enter(false)):
		await frames(4)
		entry = bridge.entry
		for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
			await key(code)
		await key(KEY_F)
		await frames(4)
		check("refuse replay: duplicate outcome is rejected without another payout",
			entry.phase == "result" and entry.heading.text.contains("Not recorded")
			and entry.last_error.contains("already recorded")
			and campaign.data == reloaded_data and _bytes(path) == reloaded_bytes
			and int(campaign.data.trust["Church Hill"]) == 60
			and campaign.setpiece_ledger().get("receipts", {}).size() == 1)
		await key(KEY_ENTER)
		await frames(4)
		check("refuse replay: exit restores free drive without changing state",
			not is_instance_valid(bridge.entry) and host.hud_layer.visible
			and _state_matches(before_state, returned_states.back()))
	evidence["refuse"] = {
		"trust": int(campaign.data.trust["Church Hill"]),
		"scandal": int(campaign.data.scandal),
		"month": int(campaign.data.month),
		"returned": returned_outcomes.duplicate(),
	}
	_free_host(setup)
	await frames(2)


func condemn_flow() -> void:
	evidence["condemn"] = {}
	var path := _new_profile()
	if not check("condemn: profile created", not path.is_empty()):
		return
	var setup := _make_host(path)
	var host: MissionHost = setup.host
	var campaign: Node = setup.campaign
	var bridge: Node = setup.bridge
	_configure_on_foot(host)
	var before_state := _state(host)
	var before_data: Dictionary = campaign.data.duplicate(true)
	var before_bytes := _bytes(path)
	connect_return(host, bridge)
	if not check("condemn: free-drive entry starts Mission 12", bridge.enter(false)):
		return
	await frames(4)
	var entry: Node = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	await key(KEY_C)
	await frames(4)
	check("condemn: the lawsuit opens", entry.encounter.mission.mode == "boss"
		and entry.encounter.mission.core.status == "active")
	# Interrupt mid-lawsuit.
	await key(KEY_E)
	await frames(2)
	await key(KEY_ESCAPE)
	await frames(4)
	check("condemn cancel: mid-lawsuit cancellation saves nothing",
		returned_outcomes == [""] and not is_instance_valid(bridge.entry)
		and campaign.data == before_data and campaign.setpiece_receipt("setpiece_birdie").is_empty()
		and _bytes(path) == before_bytes and host.hud_layer.visible)
	check("condemn cancel: on-foot player state is restored exactly",
		_state_matches(before_state, returned_states.back()))
	# Re-enter and complete the lawsuit to condemnation.
	if not check("condemn: re-entry after cancel succeeds", bridge.enter(false)):
		return
	await frames(4)
	entry = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	await key(KEY_C)
	await frames(4)
	await play_lawsuit(entry)
	check("condemn: sustained objections defeat the lawsuit",
		entry.phase == "result" and entry.last_outcome == "condemned"
		and entry.heading.text.contains("Outcome saved") and entry.last_error.is_empty()
		and entry.encounter.mission.boss_defeated
		and int(campaign.data.trust["Church Hill"]) == 38
		and int(campaign.data.scandal) == 2 and int(campaign.data.month) == 1)
	var effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	check("condemn: one receipt carries disposal and rail effects",
		campaign.setpiece_ledger().get("receipts", {}).size() == 1
		and int(effects.get("displacement", -1)) == 1
		and String(effects.get("project", {}).get("rail_alignment", "")) == "approved")
	var saved_bytes := _bytes(path)
	var fresh = CAMPAIGN.new(path)
	check("condemn: fresh save reload matches once-only state",
		fresh.writable and int(fresh.data.trust["Church Hill"]) == 38
		and int(fresh.data.scandal) == 2 and int(fresh.data.month) == 1
		and String(fresh.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "condemned")
	fresh.free()
	await key(KEY_ENTER)
	await frames(4)
	check("condemn result: exit returns to free drive with state restored",
		returned_outcomes == ["", "condemned"] and not is_instance_valid(bridge.entry)
		and host.get_parent().process_mode == Node.PROCESS_MODE_INHERIT
		and not host.session_locked and host.hud_layer.visible
		and _state_matches(before_state, returned_states.back())
		and _bytes(path) == saved_bytes)
	# Conflicting replay after reload: refuse must not overwrite condemnation.
	campaign.reload()
	var reloaded_data: Dictionary = campaign.data.duplicate(true)
	var reloaded_bytes := _bytes(path)
	connect_return(host, bridge)
	if check("condemn replay: re-entry after reload succeeds", bridge.enter(false)):
		await frames(4)
		entry = bridge.entry
		for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
			await key(code)
		await key(KEY_F)
		await frames(4)
		check("condemn replay: conflicting outcome is rejected without state or byte changes",
			entry.phase == "result" and entry.heading.text.contains("Not recorded")
			and entry.last_error.contains("different outcome")
			and campaign.data == reloaded_data and _bytes(path) == reloaded_bytes
			and int(campaign.data.trust["Church Hill"]) == 38
			and String(campaign.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "condemned")
		await key(KEY_ESCAPE)
		await frames(4)
		check("condemn replay: exit restores free drive without changing state",
			not is_instance_valid(bridge.entry) and host.hud_layer.visible
			and _state_matches(before_state, returned_states.back()))
	evidence["condemn"] = {
		"trust": int(campaign.data.trust["Church Hill"]),
		"scandal": int(campaign.data.scandal),
		"month": int(campaign.data.month),
		"displacement": 1,
		"returned": returned_outcomes.duplicate(),
	}
	_free_host(setup)
	await frames(2)


func relocate_flow() -> void:
	evidence["relocate"] = {}
	var path := _new_profile()
	if not check("relocate: profile created", not path.is_empty()):
		return
	var setup := _make_host(path)
	var host: MissionHost = setup.host
	var campaign: Node = setup.campaign
	var bridge: Node = setup.bridge
	_configure_driving(host)
	var before_state := _state(host)
	var before_data: Dictionary = campaign.data.duplicate(true)
	var before_bytes := _bytes(path)
	connect_return(host, bridge)
	if not check("relocate: free-drive entry starts Mission 12", bridge.enter(false)):
		return
	await frames(4)
	var entry: Node = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	await key(KEY_M)
	await frames(4)
	check("relocate: the haul starts", entry.encounter.mission.mode == "relocation"
		and entry.encounter.mission.core.status == "active")
	# Interrupt during the haul after a short driven start.
	hold_key(KEY_W, true)
	await ticks(20)
	hold_key(KEY_W, false)
	var interrupted_haul: float = entry.encounter.mission.haul_s
	await key(KEY_ESCAPE)
	await frames(4)
	check("relocate cancel: mid-haul cancellation saves nothing",
		interrupted_haul > 0.0 and returned_outcomes == [""]
		and not is_instance_valid(bridge.entry) and campaign.data == before_data
		and campaign.setpiece_receipt("setpiece_birdie").is_empty()
		and _bytes(path) == before_bytes and host.hud_layer.visible)
	check("relocate cancel: vehicle state is restored exactly",
		_state_matches(before_state, returned_states.back()))
	# Re-enter and complete the haul through held key input.
	if not check("relocate: re-entry after cancel succeeds", bridge.enter(false)):
		return
	await frames(4)
	entry = bridge.entry
	for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await key(code)
	await key(KEY_M)
	await frames(4)
	Engine.time_scale = 3.0
	await drive_haul(entry)
	Engine.time_scale = 1.0
	release_all()
	await frames(6)
	check("relocate: house reaches the destination with every waypoint",
		entry.phase == "result" and entry.last_outcome == "relocated"
		and entry.heading.text.contains("Outcome saved") and entry.last_error.is_empty()
		and entry.encounter.mission.delivered
		and entry.encounter.mission.checkpoints_passed.size() == 3
		and entry.encounter.mission.clearance_hits == 0
		and int(campaign.data.trust["Church Hill"]) == 54
		and int(campaign.data.scandal) == 0 and int(campaign.data.month) == 2)
	var effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	check("relocate: one receipt carries relocation and rail effects",
		campaign.setpiece_ledger().get("receipts", {}).size() == 1
		and int(effects.get("displacement", -1)) == 0
		and String(effects.get("project", {}).get("rail_alignment", "")) == "approved_with_relocation")
	var saved_bytes := _bytes(path)
	var fresh = CAMPAIGN.new(path)
	check("relocate: fresh save reload matches once-only state",
		fresh.writable and int(fresh.data.trust["Church Hill"]) == 54
		and int(fresh.data.scandal) == 0 and int(fresh.data.month) == 2
		and String(fresh.setpiece_receipt("setpiece_birdie").get("outcome", "")) == "relocated")
	fresh.free()
	await key(KEY_ENTER)
	await frames(4)
	check("relocate result: exit returns to free drive with state restored",
		returned_outcomes == ["", "relocated"] and not is_instance_valid(bridge.entry)
		and host.get_parent().process_mode == Node.PROCESS_MODE_INHERIT
		and not host.session_locked and host.hud_layer.visible
		and _state_matches(before_state, returned_states.back())
		and _bytes(path) == saved_bytes)
	# Replay after reload must not pay the relocation twice.
	campaign.reload()
	var reloaded_data: Dictionary = campaign.data.duplicate(true)
	var reloaded_bytes := _bytes(path)
	connect_return(host, bridge)
	if check("relocate replay: re-entry after reload succeeds", bridge.enter(false)):
		await frames(4)
		entry = bridge.entry
		for code: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
			await key(code)
		await key(KEY_M)
		await frames(4)
		# Finish the replay haul quickly so the duplicate completion is exercised.
		Engine.time_scale = 3.0
		await drive_haul(entry)
		Engine.time_scale = 1.0
		release_all()
		await frames(6)
		check("relocate replay: duplicate outcome is rejected without another payout",
			entry.phase == "result" and entry.heading.text.contains("Not recorded")
			and entry.last_error.contains("already recorded")
			and campaign.data == reloaded_data and _bytes(path) == reloaded_bytes
			and int(campaign.data.trust["Church Hill"]) == 54
			and campaign.setpiece_ledger().get("receipts", {}).size() == 1)
		await key(KEY_ESCAPE)
		await frames(4)
		check("relocate replay: exit restores free drive without changing state",
			not is_instance_valid(bridge.entry) and host.hud_layer.visible
			and _state_matches(before_state, returned_states.back()))
	evidence["relocate"] = {
		"trust": int(campaign.data.trust["Church Hill"]),
		"scandal": int(campaign.data.scandal),
		"month": int(campaign.data.month),
		"returned": returned_outcomes.duplicate(),
	}
	_free_host(setup)
	await frames(2)


func _make_host(path: String) -> Dictionary:
	var campaign = CAMPAIGN.new(path)
	var world := Node3D.new()
	root.add_child(world)
	var host := MissionHost.new()
	host.name = "FreeDrive"
	host.campaign = campaign
	host.body = CharacterBody3D.new()
	host.body.name = "Truck"
	host.add_child(host.body)
	host.walker = CharacterBody3D.new()
	host.walker.name = "Ren"
	host.add_child(host.walker)
	host.camera = Camera3D.new()
	host.camera.current = true
	host.add_child(host.camera)
	host.hud_layer = CanvasLayer.new()
	host.add_child(host.hud_layer)
	var hud_label := Label.new()
	hud_label.text = "HUD"
	host.hud_layer.add_child(hud_label)
	var story := FakeStory.new()
	host.story = story
	host.add_child(story)
	var tour := FakeTour.new()
	host.tour = tour
	host.add_child(tour)
	world.add_child(host)
	host.add_child(campaign)
	var bridge = BRIDGE.new()
	bridge.host = host
	bridge.campaign = campaign
	bridge.map = null
	host.bridge = bridge
	host.add_child(bridge)
	bridge.returned.connect(_on_returned.bind(host))
	return {"world": world, "host": host, "campaign": campaign, "bridge": bridge}


func _configure_driving(host: MissionHost) -> void:
	host.on_foot = false
	host.body.position = Vector3(18.5, 0.4, -12.0)
	host.body.rotation = Vector3(0.0, 0.35, 0.0)
	host.body.velocity = Vector3(3.2, 0.0, -4.1)
	host.walker.position = Vector3(17.2, 0.25, -10.4)
	host.walker.rotation = Vector3(0.0, -0.4, 0.0)
	host.walker.velocity = Vector3.ZERO
	host.camera.position = Vector3(13.5, 4.8, -14.0)
	host.camera.look_at(Vector3(18.5, 1.0, -8.0))
	host.speed = 5.75
	host.yaw = 0.35
	host.walk_yaw = 0.12
	host.last_road = "East Broad Street"
	host.checkpoint_index = 2
	host.completed_laps = 1
	host.road_poll = 0.17
	host.interaction_time = 0.0


func _configure_on_foot(host: MissionHost) -> void:
	host.on_foot = true
	host.body.position = Vector3(24.0, 0.5, 16.0)
	host.body.rotation = Vector3(0.0, -0.6, 0.0)
	host.body.velocity = Vector3.ZERO
	host.walker.position = Vector3(25.4, 0.27, 17.2)
	host.walker.rotation = Vector3(0.0, 0.85, 0.0)
	host.walker.velocity = Vector3(0.4, 0.0, 0.2)
	host.camera.position = Vector3(22.2, 2.6, 19.4)
	host.camera.look_at(Vector3(25.4, 1.4, 17.2))
	host.speed = 0.0
	host.yaw = -0.6
	host.walk_yaw = 0.85
	host.last_road = "East Grace Street"
	host.checkpoint_index = 3
	host.completed_laps = 2
	host.road_poll = 0.09
	host.interaction_time = 0.4


func connect_return(_host: MissionHost, _bridge: Node) -> void:
	returned_outcomes.clear()
	returned_states.clear()


func _on_returned(outcome: String, host: MissionHost) -> void:
	returned_outcomes.append(outcome)
	returned_states.append(_state(host))


func _state(host: MissionHost) -> Dictionary:
	return {
		"body_transform": host.body.global_transform,
		"body_velocity": host.body.velocity,
		"walker_transform": host.walker.global_transform,
		"walker_velocity": host.walker.velocity,
		"camera_transform": host.camera.global_transform,
		"camera_current": host.camera.current,
		"on_foot": host.on_foot,
		"walk_yaw": host.walk_yaw,
		"speed": host.speed,
		"yaw": host.yaw,
		"last_road": host.last_road,
		"checkpoint_index": host.checkpoint_index,
		"completed_laps": host.completed_laps,
		"road_poll": host.road_poll,
		"interaction_time": host.interaction_time,
	}


func _state_matches(want: Dictionary, got: Dictionary) -> bool:
	if got.is_empty():
		return false
	for key: String in ["body_transform", "walker_transform", "camera_transform"]:
		if not _near_transform(want[key], got[key]):
			return false
	for key: String in ["body_velocity", "walker_velocity"]:
		if not _near_vec(want[key], got[key]):
			return false
	for key: String in ["speed", "yaw", "walk_yaw", "road_poll", "interaction_time"]:
		if absf(float(want[key]) - float(got[key])) > 0.0001:
			return false
	return bool(want["camera_current"]) == bool(got["camera_current"]) \
		and bool(want["on_foot"]) == bool(got["on_foot"]) \
		and String(want["last_road"]) == String(got["last_road"]) \
		and int(want["checkpoint_index"]) == int(got["checkpoint_index"]) \
		and int(want["completed_laps"]) == int(got["completed_laps"])


func _near_transform(a: Transform3D, b: Transform3D) -> bool:
	return _near_vec(a.origin, b.origin) and _near_vec(a.basis.x, b.basis.x) \
		and _near_vec(a.basis.y, b.basis.y) and _near_vec(a.basis.z, b.basis.z)


func _near_vec(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) <= 0.0001


func _new_profile() -> String:
	var profiles = PROFILES.new(FOLDER, LEGACY)
	return profiles.create()


func _bytes(path: String) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


func _free_host(setup: Dictionary) -> void:
	var world: Node = setup.get("world")
	if world != null and is_instance_valid(world):
		world.queue_free()


func play_lawsuit(entry: Node) -> void:
	var guard := 0
	while guard < 600 and entry.phase == "playing":
		var mission = entry.encounter.mission if is_instance_valid(entry.encounter) else null
		if mission == null or mission.core.status != "active" or mission.mode != "boss":
			break
		await key(KEY_E)
		guard += 1
	await frames(4)
	evidence["lawsuit_inputs"] = guard


func drive_haul(entry: Node) -> void:
	var a_down := false
	var d_down := false
	var guard := 0
	var started_ms := Time.get_ticks_msec()
	var mission = entry.encounter.mission if is_instance_valid(entry.encounter) else null
	if mission == null:
		return
	hold_key(KEY_W, true)
	while guard < 9000 and Time.get_ticks_msec() - started_ms < 120000 and entry.phase == "playing":
		if not is_instance_valid(entry.encounter):
			break
		mission = entry.encounter.mission
		if mission == null or mission.core.status != "active" or mission.mode != "relocation":
			break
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
		if mission != null and mission.core.status == "active" \
				and mission.haul_s >= mission.relocation_route_length() - 1.0 \
				and mission.haul_speed <= 1.0:
			await key(KEY_E)
			await frames(6)
	evidence["haul_ticks"] = guard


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
	await frames(3)
	hold_key(code, false)
	await frames(3)


func frames(count: int) -> void:
	for index in count:
		await process_frame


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
		"schema": "rva-sp03-birdie-mission-flow/1",
		"mission": "M12",
		"title": "Miss Birdie's House",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": evidence,
		"limitations": [
			"Headless only: input is parsed InputEventKey traffic, not physical key presses.",
			"The host is a free-drive state fixture because external GIS scenes are not loaded in this isolated script.",
			"Visual, feel and tone acceptance remains owner review; no rendered frame exists.",
		],
	}
	var target := OS.get_environment("RVA_BIRDIE_MISSION_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/sp03_birdie/mission_flow_report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Miss Birdie Mission 12 entry and exit flow.")
	quit(0 if failures.is_empty() else 1)
