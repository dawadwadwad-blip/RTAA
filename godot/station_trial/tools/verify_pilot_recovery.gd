extends SceneTree
## Real-scene verification for the Pilot player/vehicle recovery system.
##
## Requires the cooked Free Drive scene (git-ignored assets):
##   res://assets/rva_gis/pilot/richmond_free_drive.tscn
## When cooked assets are absent, run the fixture suite instead:
##   tools/test_pilot_recovery.gd
##
## Run:
##   godot --headless --path godot/station_trial --script res://tools/verify_pilot_recovery.gd
##
## Covers on the real assembled scene: seeded spawn history, collision-first
## streaming during restore, manual stuck recovery, automatic overturn and
## player fall-through recovery with geometry-defect logging, vehicle
## re-entry history separation, and preservation of campaign/GPS/permit state.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else SCENE_PATH
const RECOVERY := preload("res://pilot_recovery.gd")
const CAMPAIGN_PATH := "user://pilot_recovery_scene_fixture.cfg"
const LOG_PATH := "user://pilot_recovery_scene_fixture.jsonl"
const WATCHDOG_SECONDS := 180.0

var failures: Array[String] = []
var passed := 0
var finished := false
var world: Node3D
var driver: Node


class StreamProxy:
	extends Node
	var real: Node
	var critical_calls: Array[Vector3] = []
	var legacy_calls: Array[Vector3] = []

	func load_now_critical(at: Vector3) -> void:
		critical_calls.append(at)
		real.call("load_now_critical", at)

	func load_now(at: Vector3) -> void:
		legacy_calls.append(at)
		real.call("load_now", at)

	func set_focus(at: Vector3) -> void:
		real.call("set_focus", at)


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(WATCHDOG_SECONDS).timeout
	if not finished:
		push_error("FAIL: recovery real-scene verification hung before completion")
		quit(1)


func _check(label: String, condition: bool, detail := "") -> void:
	if condition:
		passed += 1
		print("PASS: ", label)
	else:
		var message := label if detail.is_empty() else label + " (" + detail + ")"
		failures.append(message)
		push_error("FAIL: " + message)


func remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func events_of(kind: String) -> Array:
	return driver.recovery_system.events.filter(func(entry: Dictionary) -> bool: return entry.event == kind)


func wait_for_new_recovery(previous_count: int, limit := 240) -> Dictionary:
	for _tick in range(limit):
		await physics_frame
		var entries := events_of("recovery")
		if entries.size() > previous_count and not driver.recovery_busy:
			return entries[entries.size() - 1]
	return {}


func run() -> void:
	remove_file(CAMPAIGN_PATH)
	remove_file(LOG_PATH)
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	var scene_path := _scene_path()
	var packed := load(scene_path) as PackedScene
	if packed == null:
		_check("scene_available", false, scene_path)
		finish()
		return
	world = packed.instantiate() as Node3D
	driver = world.get_node("FreeDrive")
	driver.campaign_path = CAMPAIGN_PATH
	root.add_child(world)
	await driver.session_ready
	for _tick in range(8):
		await physics_frame
	_check("free_drive_initialized", bool(driver.initialized))
	var recovery: RECOVERY = driver.recovery_system
	_check("recovery_system_attached", recovery != null)
	if recovery == null or not driver.initialized:
		finish()
		return
	recovery.log_path = LOG_PATH
	recovery.logging_enabled = true
	recovery.clear_events()
	remove_file(LOG_PATH)
	_check("traffic_disabled_for_determinism", driver.traffic == null)
	_check("collision_first_streamer_present", driver.survey_stream.has_method("load_now_critical"))

	var spawn: Vector3 = driver.body.position
	_check("spawn_history_seeded", recovery.vehicle_history.size() >= 1 and
		spawn.distance_to(recovery.vehicle_history[0].position) < 0.5,
		str(recovery.vehicle_history))

	# Capture mission/inventory state before recovery operations.
	var campaign_snapshot := JSON.stringify(driver.campaign.data)
	var campaign_checkpoint := String(driver.campaign.data.session.checkpoint)
	var parcel_inventory := bool(driver.campaign.data.opening.parcel)
	var permit_phase: Variant = driver.permit.phase
	var gps_snapshot := JSON.stringify(driver.gps.active_destination)
	var parcel_visible: bool = driver.walker.parcel != null and bool(driver.walker.parcel.visible)

	# 1. Manual stuck recovery uses collision-first streaming and restores the
	#    last safe vehicle pose without changing speed/game/campaign state.
	var proxy := StreamProxy.new()
	proxy.real = driver.survey_stream
	driver.survey_stream = proxy
	driver.body.position = Vector3(spawn.x, spawn.y + 40.0, spawn.z)
	driver.speed = 6.0
	var stuck_ok: bool = await driver.recover_to_safe(RECOVERY.REASON_STUCK)
	driver.survey_stream = proxy.real
	_check("manual_stuck_recovery_succeeds", stuck_ok)
	_check("manual_stuck_restores_safe_pose", driver.body.position.distance_to(spawn) < 0.6 and
		driver.speed == 0.0 and driver.on_foot == false,
		str(driver.body.position) + " vs " + str(spawn))
	_check("manual_stuck_uses_collision_first_stream", proxy.critical_calls.size() == 1 and
		proxy.critical_calls[0].distance_to(driver.body.position) < 0.6,
		str(proxy.critical_calls))
	_check("manual_stuck_logged_restored", String(recovery.events[-1].event) == "recovery" and
		String(recovery.events[-1].reason) == "stuck" and String(recovery.events[-1].outcome) == "restored",
		str(recovery.events[-1]))
	_check("manual_stuck_no_geometry_defect", recovery.geometry_defects == 0)
	proxy.queue_free()
	for _tick in range(4):
		await physics_frame

	# 1b. The minimal recovery option is the T key (input action "recover").
	_check("recover_action_registered", InputMap.has_action("recover"))
	var before_key := events_of("recovery").size()
	driver.body.position = Vector3(spawn.x, spawn.y + 35.0, spawn.z)
	driver.speed = 4.0
	Input.action_press("recover")
	var key_entry: Dictionary = await wait_for_new_recovery(before_key)
	Input.action_release("recover")
	_check("recover_key_action_restores_safe_pose", String(key_entry.get("reason", "")) ==
		RECOVERY.REASON_MANUAL and String(key_entry.get("outcome", "")) == "restored" and
		driver.body.position.distance_to(spawn) < 0.6 and driver.speed == 0.0, str(key_entry))
	for _tick in range(4):
		await physics_frame

	# 2. Overturned vehicle recovers automatically to the upright safe pose.
	var before_overturn := events_of("recovery").size()
	driver.body.rotation = Vector3(PI, driver.yaw, 0.0)
	var overturned: Dictionary = await wait_for_new_recovery(before_overturn)
	_check("overturned_auto_recovery_logged", String(overturned.get("reason", "")) == "overturned" and
		String(overturned.get("outcome", "")) == "restored", str(overturned))
	_check("overturned_vehicle_restored_upright", driver.body.position.distance_to(spawn) < 0.6 and
		driver.body.global_transform.basis.y.dot(Vector3.UP) > 0.99 and
		not driver.recovery_busy, str(driver.body.rotation))
	_check("overturned_is_recovery_not_defect", recovery.geometry_defects == 0)
	for _tick in range(6):
		await physics_frame

	# 3. Leave the vehicle with the existing interaction API; the player history
	#    fills from validated on-foot positions.
	var exited := false
	for _attempt in range(4):
		exited = driver.interact_with_truck()
		if exited:
			break
		await physics_frame
	_check("vehicle_exit_works", exited and driver.on_foot)
	if exited:
		_check("player_safe_position_recorded_immediately", recovery.player_history.size() >= 1 and
			recovery.player_history[recovery.player_history.size() - 1].position.distance_to(
				driver.walker.global_position) < 0.8, str(recovery.player_history))
		for _tick in range(24):
			await physics_frame
		_check("player_safe_position_recorded", recovery.player_history.size() >= 1,
			str(recovery.player_history))
		var safe_player: Vector3 = driver.walker.global_position
		var player_snapshot: Vector3 = recovery.player_history[recovery.player_history.size() - 1].position
		# 4. Inaccessible player position recovers to the last safe player spot.
		driver.walker.global_position = Vector3(safe_player.x + 100000.0, safe_player.y, safe_player.z)
		var inaccessible_ok: bool = await driver.recover_to_safe(RECOVERY.REASON_INACCESSIBLE)
		_check("player_inaccessible_recovery_succeeds", inaccessible_ok and driver.on_foot)
		_check("player_inaccessible_restores_safe_pose",
			driver.walker.global_position.distance_to(player_snapshot) < 0.8,
			str(driver.walker.global_position) + " vs " + str(player_snapshot))
		_check("player_inaccessible_logged", String(recovery.events[-1].reason) == "inaccessible" and
			String(recovery.events[-1].outcome) == "restored", str(recovery.events[-1]))
		for _tick in range(24):
			await physics_frame
		# 5. Player falling through terrain reports a geometry defect at the fall
		#    location and restores the last safe player pose.
		var safe_player_now: Vector3 = recovery.player_history[recovery.player_history.size() - 1].position
		var before_fall := events_of("recovery").size()
		driver.walker.global_position = Vector3(safe_player_now.x, safe_player_now.y - 4.0, safe_player_now.z)
		var fell: Dictionary = await wait_for_new_recovery(before_fall)
		_check("player_fall_auto_recovery_logged", String(fell.get("reason", "")) ==
			RECOVERY.REASON_FELL_THROUGH and String(fell.get("outcome", "")) == "restored", str(fell))
		_check("player_fall_restores_safe_pose",
			driver.walker.global_position.distance_to(safe_player_now) < 0.8 and driver.on_foot,
			str(driver.walker.global_position) + " vs " + str(safe_player_now))
		var defects := events_of("geometry_defect")
		var fall_defect_ok := false
		for defect: Dictionary in defects:
			if String(defect.reason) == RECOVERY.REASON_FELL_THROUGH \
					and absf(float(defect.location[0]) - safe_player_now.x) < 1.0 \
					and float(defect.location[1]) < safe_player_now.y - 2.0 \
					and absf(float(defect.location[2]) - safe_player_now.z) < 1.0:
				fall_defect_ok = true
		_check("player_fall_logs_geometry_defect_location", fall_defect_ok and
			driver.walker.fall_through_count >= 1, str(defects))
		for _tick in range(12):
			await physics_frame
		# 6. Vehicle re-entry keeps both histories and restores the vehicle,
		#    not the player's walking spot.
		var vehicle_history_before := recovery.vehicle_history.size()
		var player_history_before := recovery.player_history.size()
		var reentered := false
		for _attempt in range(4):
			await physics_frame
			reentered = driver.interact_with_truck()
			if reentered:
				break
		_check("vehicle_reentry_works", reentered and not driver.on_foot)
		_check("vehicle_reentry_preserves_histories",
			recovery.vehicle_history.size() >= vehicle_history_before and
			recovery.player_history.size() >= player_history_before and
			recovery.vehicle_history.size() > 0 and recovery.player_history.size() > 0,
			str(recovery.vehicle_history.size()) + "/" + str(recovery.player_history.size()))
		if reentered:
			for _tick in range(6):
				await physics_frame
			var safe_vehicle: Vector3 = recovery.vehicle_history[recovery.vehicle_history.size() - 1].position
			var player_spot: Vector3 = recovery.player_history[recovery.player_history.size() - 1].position
			driver.body.position = Vector3(spawn.x, spawn.y + 30.0, spawn.z)
			var reentry_ok: bool = await driver.recover_to_safe(RECOVERY.REASON_STUCK)
			_check("vehicle_reentry_recovers_vehicle_pose", reentry_ok and not driver.on_foot and
				driver.body.position.distance_to(safe_vehicle) < 0.8 and
				driver.body.position.distance_to(player_spot) > 1.0,
				str(driver.body.position) + " vehicle=" + str(safe_vehicle) + " player=" + str(player_spot))
		else:
			_check("vehicle_reentry_recovers_vehicle_pose", false, "re-entry failed")

	# 7. Campaign, inventory, permit and GPS state are unchanged.
	_check("campaign_state_preserved", JSON.stringify(driver.campaign.data) == campaign_snapshot,
		JSON.stringify(driver.campaign.data))
	_check("campaign_checkpoint_and_parcel_preserved",
		String(driver.campaign.data.session.checkpoint) == campaign_checkpoint and
		bool(driver.campaign.data.opening.parcel) == parcel_inventory)
	_check("permit_and_gps_preserved", driver.permit.phase == permit_phase and
		JSON.stringify(driver.gps.active_destination) == gps_snapshot)
	_check("parcel_visual_preserved", driver.walker.parcel == null or
		driver.walker.parcel.visible == parcel_visible)

	# 8. Log file distinguishes recovery events from geometry defects.
	_check("recovery_log_file_exists", FileAccess.file_exists(LOG_PATH))
	var lines: Array = []
	var file := FileAccess.open(LOG_PATH, FileAccess.READ)
	if file != null:
		while not file.eof_reached():
			var text := file.get_line().strip_edges()
			if not text.is_empty():
				lines.append(JSON.parse_string(text))
		file.close()
	_check("recovery_log_lines_match_events", lines.size() == recovery.events.size(),
		str(lines.size()) + " vs " + str(recovery.events.size()))
	var kinds_ok := true
	for line: Variant in lines:
		if not line is Dictionary or not line.has("event") or not line.has("reason") \
				or not line.has("location") or not line.location is Array \
				or (line.location as Array).size() != 3:
			kinds_ok = false
	_check("recovery_log_entries_have_location_and_reason", kinds_ok, str(lines))
	_check("recovery_log_has_both_event_kinds", not events_of("recovery").is_empty() and
		not events_of("geometry_defect").is_empty(),
		str(events_of("recovery").size()) + "/" + str(events_of("geometry_defect").size()))
	await run_traffic_checks(packed)
	finish()


func find_isolated_vehicle(traffic_parent: Node) -> Node3D:
	var vehicles_value: Variant = traffic_parent.get("vehicles")
	if not vehicles_value is Array:
		return null
	var vehicles: Array = vehicles_value
	var visible_nodes: Array[Node3D] = []
	for entry: Variant in vehicles:
		if not entry is Dictionary:
			continue
		var node := (entry as Dictionary).get("node") as Node3D
		if node != null and is_instance_valid(node) and node.is_visible_in_tree():
			visible_nodes.append(node)
	for node: Node3D in visible_nodes:
		var isolated := true
		for other: Node3D in visible_nodes:
			if other == node:
				continue
			if Vector2(other.global_position.x - node.global_position.x,
					other.global_position.z - node.global_position.z).length() < 14.0:
				isolated = false
				break
		if isolated:
			return node
	return null


## Ambient traffic stays enabled here. The production traffic query is checked
## directly against a real traffic node, then a full recovery runs with the
## real traffic list present and frozen for determinism.
func run_traffic_checks(packed: PackedScene) -> void:
	OS.set_environment("RVA_TRAFFIC_TRIAL", "1")
	if world != null:
		world.queue_free()
		await process_frame
		world = null
	var traffic_campaign := "user://pilot_recovery_traffic_fixture.cfg"
	remove_file(traffic_campaign)
	var traffic_world := packed.instantiate() as Node3D
	var traffic_driver: Node = traffic_world.get_node("FreeDrive")
	traffic_driver.campaign_path = traffic_campaign
	root.add_child(traffic_world)
	await traffic_driver.session_ready
	var traffic_parent: Node = traffic_driver.traffic
	_check("traffic_enabled_world", traffic_parent != null)
	var vehicle_node: Node3D = null
	if traffic_parent != null:
		for _tick in range(900):
			vehicle_node = find_isolated_vehicle(traffic_parent)
			if vehicle_node != null:
				break
			await physics_frame
	_check("traffic_vehicle_available", vehicle_node != null)
	if traffic_parent == null or vehicle_node == null:
		traffic_world.queue_free()
		await process_frame
		remove_file(traffic_campaign)
		return
	traffic_parent.process_mode = Node.PROCESS_MODE_DISABLED
	var car_pos := vehicle_node.global_position
	var basis := vehicle_node.global_transform.basis
	var along := Vector3(basis.x.x, 0.0, basis.x.z)
	if along.length_squared() < 0.0001:
		along = Vector3(basis.z.x, 0.0, basis.z.z)
	along = along.normalized()
	var across := Vector3(-along.z, 0.0, along.x)
	var car_yaw := atan2(along.x, along.z)
	var blocks := func(at: Vector3, yaw: float, mode: String) -> bool:
		return bool(traffic_driver.call("_recovery_traffic_blocks", at, yaw, mode))
	_check("traffic_query_blocks_same_vehicle_pose", blocks.call(car_pos, car_yaw, "vehicle"))
	_check("traffic_query_blocks_same_player_pose", blocks.call(car_pos, car_yaw, "player"))
	_check("traffic_query_ignores_bridge_height_vehicle",
		not blocks.call(car_pos + Vector3.UP * 6.0, car_yaw, "vehicle"))
	_check("traffic_query_ignores_bridge_height_player",
		not blocks.call(car_pos + Vector3.UP * 6.0, car_yaw, "player"))
	_check("traffic_query_allows_adjacent_lane_vehicle",
		not blocks.call(car_pos + across * 3.2, car_yaw, "vehicle"))
	_check("traffic_query_allows_adjacent_lane_player",
		not blocks.call(car_pos + across * 3.2, car_yaw, "player"))
	_check("traffic_query_blocks_overlapping_lane_vehicle",
		blocks.call(car_pos + across * 1.5, car_yaw, "vehicle"))
	_check("traffic_query_blocks_overlapping_lane_player",
		blocks.call(car_pos + across * 1.5, car_yaw, "player"))
	_check("traffic_query_blocks_same_lane_ahead_vehicle",
		blocks.call(car_pos + along * 4.0, car_yaw, "vehicle"))
	_check("traffic_query_allows_clear_same_lane_ahead_vehicle",
		not blocks.call(car_pos + along * 5.6, car_yaw, "vehicle"))

	var traffic_recovery: RECOVERY = traffic_driver.recovery_system
	traffic_recovery.logging_enabled = false
	traffic_recovery.clear_events()
	traffic_recovery.clear_history()
	var space: PhysicsDirectSpaceState3D = traffic_world.get_world_3d().direct_space_state
	var exclude: Array = [traffic_driver.walker.get_rid(), traffic_driver.body.get_rid()]
	var spawn: Vector3 = traffic_driver.body.position
	var yaw := float(traffic_driver.yaw)
	var candidate := Vector3.INF
	for z_step: float in [0.0, -2.5, 2.5, -5.0, 5.0]:
		for x_step: int in range(-15, 16):
			if candidate.is_finite():
				break
			var probe := Vector3(spawn.x + float(x_step) * 2.0, spawn.y, spawn.z + z_step)
			var probe_check: Dictionary = traffic_recovery.validate_vehicle(space, probe, yaw, exclude)
			if bool(probe_check.get("ok", false)):
				candidate = probe_check.snapped
	_check("traffic_clear_safe_candidate_found", candidate.is_finite(), str(candidate))
	if not candidate.is_finite():
		candidate = spawn
	var recorded: bool = traffic_recovery.record_vehicle(space, candidate, yaw, exclude)
	_check("traffic_clear_candidate_recorded", recorded and traffic_recovery.vehicle_history.size() == 1,
		str(traffic_recovery.vehicle_history))
	traffic_driver.body.position = Vector3(candidate.x, candidate.y + 35.0, candidate.z)
	var traffic_stuck: bool = await traffic_driver.recover_to_safe(RECOVERY.REASON_STUCK)
	_check("traffic_enabled_recovery_succeeds", traffic_stuck and
		traffic_driver.body.position.distance_to(candidate) < 0.8,
		str(traffic_driver.body.position) + " vs " + str(candidate))
	_check("traffic_enabled_recovery_logged_restored", not traffic_recovery.events.is_empty() and
		String(traffic_recovery.events[-1].event) == "recovery" and
		String(traffic_recovery.events[-1].outcome) == "restored" and
		traffic_recovery.geometry_defects == 0, str(traffic_recovery.events))
	_check("traffic_enabled_recovery_pose_clear_of_traffic",
		not blocks.call(traffic_driver.body.position, float(traffic_driver.yaw), "vehicle"))
	traffic_parent.process_mode = Node.PROCESS_MODE_INHERIT
	traffic_world.queue_free()
	await process_frame
	remove_file(traffic_campaign)


func finish() -> void:
	finished = true
	remove_file(CAMPAIGN_PATH)
	remove_file(LOG_PATH)
	if world != null:
		world.queue_free()
	await process_frame
	if failures.is_empty():
		print("PASS: pilot recovery real-scene verification - ", passed, " checks passed, 0 failed")
		quit(0)
	else:
		print("FAIL: pilot recovery real-scene verification - ", passed, " passed, ", failures.size(), " failed")
		for failure: String in failures:
			print("  FAILED: ", failure)
		quit(1)
