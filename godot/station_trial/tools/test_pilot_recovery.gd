extends SceneTree
## Deterministic headless fixtures for the Pilot player/vehicle recovery system.
##
## The fixture builds its own collision world (road, terrain, building, dock,
## gap, unloadable chunk), so no cooked city assets are needed.
##
## Run:
##   godot --headless --path godot/station_trial --script res://tools/test_pilot_recovery.gd
##
## Covers: invalid positions, unavailable collision and unloaded chunks,
## collision-first streaming, failed recovery, repeated recovery, traffic and
## building avoidance, vehicle re-entry, overturned/inaccessible/fall cases,
## log classification and preservation of real campaign/save state.

const RECOVERY := preload("res://pilot_recovery.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")

const ROAD_X_MIN := -64.0
const ROAD_X_MAX := 16.0
const CHUNK_B_MIN := 22.0
const CHUNK_B_MAX := 32.0
const TERRAIN_Y := 2.0

var failures: Array[String] = []
var passed := 0
var finished := false
var world: Node3D
var road_b: StaticBody3D
var dock: StaticBody3D


class FakeStream:
	extends RefCounted
	var critical_calls: Array[Vector3] = []
	var legacy_calls: Array[Vector3] = []
	var on_critical: Callable

	func load_now_critical(at: Vector3) -> void:
		critical_calls.append(at)
		if on_critical.is_valid():
			on_critical.call(at)

	func load_now(at: Vector3) -> void:
		legacy_calls.append(at)


class LegacyStream:
	extends RefCounted
	var calls: Array[Vector3] = []

	func load_now(at: Vector3) -> void:
		calls.append(at)


class Harness:
	extends RefCounted
	## Mirrors the small Free Drive glue: current mode, pose and campaign stay
	## on the harness; recovery only moves the active pose on success.

	var recovery: RefCounted
	var campaign: Node = null
	var mode := "vehicle"
	var vehicle_position := Vector3.ZERO
	var vehicle_yaw := 0.0
	var vehicle_upright := true
	var player_position := Vector3.ZERO
	var player_yaw := 0.0
	var space_provider: Callable
	var tree: SceneTree
	var stream: Object = null

	func on_foot() -> bool:
		return mode == "player"

	func position() -> Vector3:
		return player_position if on_foot() else vehicle_position

	func yaw() -> float:
		return player_yaw if on_foot() else vehicle_yaw

	func observe() -> bool:
		var space: PhysicsDirectSpaceState3D = space_provider.call()
		if on_foot():
			return recovery.record_player(space, player_position, player_yaw, [])
		return recovery.record_vehicle(space, vehicle_position, vehicle_yaw, [])

	func exit_to(door: Vector3, facing: float) -> void:
		mode = "player"
		player_position = door
		player_yaw = facing

	func enter_vehicle() -> void:
		mode = "vehicle"

	func recover(reason: String, from_override := Vector3.INF) -> Dictionary:
		var origin: Vector3 = from_override if from_override.is_finite() else position()
		var active_mode := "player" if on_foot() else "vehicle"
		var result: Dictionary = await recovery.restore(tree, space_provider, stream,
			active_mode, reason, origin, yaw(), [])
		if result.ok:
			if on_foot():
				player_position = result.position
				player_yaw = result.yaw
			else:
				vehicle_position = result.position
				vehicle_yaw = result.yaw
				vehicle_upright = true
		return result


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("FAIL: recovery fixtures hung before completion")
		quit(1)


func _check(label: String, condition: bool, detail := "") -> void:
	if condition:
		passed += 1
		print("PASS: ", label)
	else:
		var message := label if detail.is_empty() else label + " (" + detail + ")"
		failures.append(message)
		push_error("FAIL: " + message)


func _space() -> PhysicsDirectSpaceState3D:
	return world.get_world_3d().direct_space_state


func _box(parent: Node3D, body_name: String, center: Vector3, size: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = center
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
	return body


func build_world() -> void:
	world = Node3D.new()
	world.name = "RecoveryFixtureWorld"
	root.add_child(world)
	# Road A: x [-64, 16], top y = 0.
	_box(world, "RoadA", Vector3(-24.0, -0.5, 0.0), Vector3(80.0, 1.0, 12.0), 2)
	# Road B: x [22, 32], top y = 0. Its collision layer can be unloaded.
	road_b = _box(world, "RoadChunkB", Vector3(27.0, -0.5, 0.0), Vector3(10.0, 1.0, 12.0), 2)
	# Terrain patch on the building/support layer: x [42, 60], top y = 2.
	# Real terrain collision bodies are named TerrainCollision in terrain layers.
	_box(world, "TerrainCollision", Vector3(51.0, 1.0, 0.0), Vector3(18.0, 2.0, 16.0), 1)
	# Solid building over road A: x [8, 12], y [0, 3], z [-2, 2].
	_box(world, "Building", Vector3(10.0, 1.5, 0.0), Vector3(4.0, 3.0, 4.0), 1)
	# Raised dock: top y = 0.9, x [-3, 3], z [4, 8]. Straddling wheels are invalid.
	dock = _box(world, "Dock", Vector3(0.0, 0.45, 6.0), Vector3(6.0, 0.9, 4.0), 1)


func new_recovery(log_name := "user://pilot_recovery_fixture_default.jsonl", write_log := false) -> RECOVERY:
	if write_log:
		remove_file(log_name)
	var recovery: RECOVERY = RECOVERY.new()
	recovery.configure({
		"support_mask": 1 | 2 | 16 | 8,
		"obstacle_mask": 1 | 32,
		"void_y": -25.0,
		"traffic_query": Callable(),
		"log_path": log_name,
		"logging_enabled": write_log,
	})
	return recovery


func new_harness(recovery: RECOVERY) -> Harness:
	var harness := Harness.new()
	harness.recovery = recovery
	harness.space_provider = Callable(self, "_space")
	harness.tree = self
	return harness


func remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Removes the profile and every sidecar the save-integrity layer can create,
## so a recorded backup never leaks into the next fixture run.
func remove_campaign_files(path: String) -> void:
	for suffix in ["", ".tmp", ".bak", ".bak.tmp", ".old"]:
		remove_file(path + suffix)


func events_of(recovery: RECOVERY, event_kind: String) -> Array:
	return recovery.events.filter(func(entry: Dictionary) -> bool: return entry.event == event_kind)


func last_event(recovery: RECOVERY) -> Dictionary:
	return recovery.events[recovery.events.size() - 1] if not recovery.events.is_empty() else {}


func approx(a: Vector3, b: Vector3, tolerance := 0.05) -> bool:
	return a.distance_to(b) <= tolerance


func run() -> void:
	build_world()
	await physics_frame
	await physics_frame
	test_recording_and_validation()
	await test_traffic_fallback()
	await test_unloaded_chunk_and_streaming()
	await test_failed_recovery()
	await test_repeated_recovery()
	await test_vehicle_reentry()
	await test_overturned_inaccessible_and_fall()
	await test_history_capacity()
	await test_mission_state_preservation()
	test_log_file()
	finish()


func test_recording_and_validation() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	var space := _space()

	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	_check("record_valid_vehicle", harness.observe())
	_check("record_duplicate_vehicle_rejected", not harness.observe())
	harness.vehicle_position = Vector3(-7.0, 0.04, 0.0)
	_check("record_second_vehicle", harness.observe())
	_check("vehicle_history_has_two_entries", recovery.vehicle_history.size() == 2,
		str(recovery.vehicle_history.size()))
	harness.vehicle_position = Vector3(50.0, TERRAIN_Y + 0.04, 0.0)
	_check("record_vehicle_on_terrain_collision", harness.observe())
	_check("vehicle_history_has_terrain_entry", recovery.vehicle_history.size() == 3 and
		approx(recovery.vehicle_history[2].position, Vector3(50.0, TERRAIN_Y + 0.04, 0.0)))

	harness.exit_to(Vector3(-10.0, 0.025, 2.5), 0.0)
	_check("record_valid_player", harness.observe())
	_check("record_duplicate_player_rejected", not harness.observe())
	_check("player_history_has_one_entry", recovery.player_history.size() == 1)

	# Invalid vehicle positions.
	var checks := {
		"vehicle_nan_rejected": [recovery.validate_vehicle(space, Vector3(NAN, 0.04, 0.0), 0.0), "invalid_position"],
		"vehicle_infinite_rejected": [recovery.validate_vehicle(space, Vector3(INF, 0.04, 0.0), 0.0), "invalid_position"],
		"vehicle_below_void_rejected": [recovery.validate_vehicle(space, Vector3(-10.0, -30.0, 0.0), 0.0), "fell_through_terrain"],
		"vehicle_floating_rejected": [recovery.validate_vehicle(space, Vector3(-10.0, 3.0, 0.0), 0.0), "invalid_position"],
		"vehicle_gap_no_collision_rejected": [recovery.validate_vehicle(space, Vector3(19.0, 0.04, 0.0), 0.0), "unavailable_collision"],
		"vehicle_inside_building_rejected": [recovery.validate_vehicle(space, Vector3(10.0, 0.04, 0.0), 0.0), "obstructed"],
		"vehicle_on_building_roof_rejected": [recovery.validate_vehicle(space, Vector3(10.0, 3.04, 0.0), 0.0), "obstructed"],
		"vehicle_straddling_dock_rejected": [recovery.validate_vehicle(space, Vector3(0.0, 0.04, 3.5), 0.0), "wheel_unsupported"],
	}
	for label: String in checks:
		var row: Array = checks[label]
		var result: Dictionary = row[0]
		_check(label, not bool(result.ok) and String(result.reason) == String(row[1]), str(result))

	var player_checks := {
		"player_nan_rejected": [recovery.validate_player(space, Vector3(NAN, 0.025, 0.0), 0.0), "invalid_position"],
		"player_below_void_rejected": [recovery.validate_player(space, Vector3(-10.0, -30.0, 0.0), 0.0), "fell_through_terrain"],
		"player_gap_no_collision_rejected": [recovery.validate_player(space, Vector3(19.0, 0.025, 0.0), 0.0), "unavailable_collision"],
		"player_inside_building_rejected": [recovery.validate_player(space, Vector3(10.0, 0.025, 0.0), 0.0), "obstructed"],
		"player_floating_rejected": [recovery.validate_player(space, Vector3(-10.0, 1.5, 0.0), 0.0), "invalid_position"],
	}
	for label: String in player_checks:
		var row: Array = player_checks[label]
		var result: Dictionary = row[0]
		_check(label, not bool(result.ok) and String(result.reason) == String(row[1]), str(result))
	# Player on terrain collision.
	var terrain_player := recovery.validate_player(space, Vector3(50.0, TERRAIN_Y + 0.025, 0.0), 0.0)
	_check("player_terrain_collision_valid", bool(terrain_player.ok), str(terrain_player))

	# Fake traffic circle around the origin.
	var car_at_origin := func(at: Vector3, _yaw: float, _mode: String) -> bool:
		return Vector2(at.x, at.z).length() < 4.6
	recovery.traffic_query = car_at_origin
	_check("vehicle_traffic_rejected",
		String(recovery.validate_vehicle(space, Vector3(0.0, 0.04, 0.0), 0.0).reason) == "traffic")
	_check("player_traffic_rejected",
		String(recovery.validate_player(space, Vector3(0.0, 0.025, 0.0), 0.0).reason) == "traffic")
	var query_args: Array = []
	recovery.traffic_query = func(_at: Vector3, query_yaw: float, query_mode: String) -> bool:
		query_args.append([query_yaw, query_mode])
		return false
	recovery.validate_vehicle(space, Vector3(-10.0, 0.04, 0.0), 0.7)
	recovery.validate_player(space, Vector3(-10.0, 0.025, 0.0), 0.2)
	_check("traffic_query_receives_yaw_and_mode", query_args.size() == 2 and
		is_equal_approx(float(query_args[0][0]), 0.7) and String(query_args[0][1]) == "vehicle" and
		is_equal_approx(float(query_args[1][0]), 0.2) and String(query_args[1][1]) == "player",
		str(query_args))
	recovery.traffic_query = Callable()

	# Invalid positions are never recorded.
	var vehicle_count := recovery.vehicle_history.size()
	harness.enter_vehicle()
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	_check("invalid_vehicle_not_recorded", not harness.observe() and
		recovery.vehicle_history.size() == vehicle_count)
	var before_roof := recovery.vehicle_history.size()
	_check("building_roof_support_not_recorded",
		not recovery.record_vehicle(space, Vector3(10.0, 3.04, 0.0), 0.0) and
		recovery.vehicle_history.size() == before_roof)
	harness.exit_to(Vector3(19.0, 0.025, 0.0), 0.0)
	var player_count := recovery.player_history.size()
	_check("invalid_player_not_recorded", not harness.observe() and
		recovery.player_history.size() == player_count)


func test_traffic_fallback() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	_check("traffic_setup_record_a", harness.observe())
	harness.vehicle_position = Vector3(-4.0, 0.04, 0.0)
	_check("traffic_setup_record_b", harness.observe())
	var car_at_b := func(at: Vector3, _yaw: float, _mode: String) -> bool:
		return Vector2(at.x + 4.0, at.z).length() < 4.6
	recovery.traffic_query = car_at_b
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var result: Dictionary = await harness.recover(RECOVERY.REASON_MANUAL)
	_check("traffic_candidate_skipped", bool(result.ok) and approx(result.position, Vector3(-10.0, 0.04, 0.0)),
		str(result))
	_check("traffic_skip_leaves_no_geometry_defect", recovery.geometry_defects == 0,
		str(recovery.events))
	_check("traffic_recovery_logged_restored", last_event(recovery).get("outcome", "") == "restored" and
		int(last_event(recovery).get("attempts", 0)) == 2, str(last_event(recovery)))


func test_unloaded_chunk_and_streaming() -> void:
	# Chunk B is recorded, then unloaded. A streamer that does not restore it
	# must cause a defect log at that location and a fallback to chunk A.
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(26.0, 0.04, 0.0)
	_check("record_vehicle_on_chunk_b", harness.observe())
	road_b.collision_layer = 0
	await physics_frame
	await physics_frame
	var stream := FakeStream.new()
	harness.stream = stream
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var result: Dictionary = await harness.recover(RECOVERY.REASON_MANUAL)
	_check("unloaded_chunk_restore_falls_back", bool(result.ok) and
		approx(result.position, Vector3(-10.0, 0.04, 0.0)), str(result))
	_check("collision_first_stream_used", stream.critical_calls.size() == 2 and
		approx(stream.critical_calls[0], Vector3(26.0, 0.04, 0.0)) and
		approx(stream.critical_calls[1], Vector3(-10.0, 0.04, 0.0)), str(stream.critical_calls))
	_check("legacy_load_not_used_when_critical_exists", stream.legacy_calls.is_empty())
	var defects := events_of(recovery, "geometry_defect")
	_check("unloaded_chunk_defect_logged", defects.size() == 1 and
		String(defects[0].reason) == "unavailable_collision" and
		String(defects[0].context) == "restore_candidate" and
		absf(float(defects[0].location[0]) - 26.0) < 0.05, str(defects))
	_check("unloaded_chunk_recovery_restored", String(last_event(recovery).outcome) == "restored" and
		int(last_event(recovery).attempts) == 2, str(last_event(recovery)))

	# Collision-first streamer that reloads the chunk before validation succeeds
	# at the newest candidate without logging a defect.
	var recovery_reload := new_recovery()
	var harness_reload := new_harness(recovery_reload)
	harness_reload.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness_reload.observe()
	road_b.collision_layer = 2
	await physics_frame
	await physics_frame
	harness_reload.vehicle_position = Vector3(26.0, 0.04, 0.0)
	_check("reload_setup_record_chunk_b", harness_reload.observe())
	road_b.collision_layer = 0
	await physics_frame
	await physics_frame
	var chunk := road_b
	var reload_stream := FakeStream.new()
	reload_stream.on_critical = func(at: Vector3) -> void:
		if at.x > 20.0:
			chunk.collision_layer = 2
	harness_reload.stream = reload_stream
	harness_reload.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var reloaded: Dictionary = await harness_reload.recover(RECOVERY.REASON_MANUAL)
	_check("collision_first_stream_reloads_chunk", bool(reloaded.ok) and
		approx(reloaded.position, Vector3(26.0, 0.04, 0.0)), str(reloaded))
	_check("collision_first_reload_single_attempt", reload_stream.critical_calls.size() == 1 and
		recovery_reload.geometry_defects == 0, str(reload_stream.critical_calls))
	road_b.collision_layer = 2
	await physics_frame
	await physics_frame

	# Streamer without load_now_critical falls back to load_now.
	var recovery_legacy := new_recovery()
	var harness_legacy := new_harness(recovery_legacy)
	harness_legacy.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness_legacy.observe()
	var legacy := LegacyStream.new()
	harness_legacy.stream = legacy
	harness_legacy.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var legacy_result: Dictionary = await harness_legacy.recover(RECOVERY.REASON_MANUAL)
	_check("legacy_stream_load_now_fallback", bool(legacy_result.ok) and
		legacy.calls.size() == 1 and approx(legacy.calls[0], Vector3(-10.0, 0.04, 0.0)),
		str(legacy.calls))


func test_failed_recovery() -> void:
	# Empty history fails without moving.
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	var gap := Vector3(19.0, 0.04, 0.0)
	harness.vehicle_position = gap
	var result: Dictionary = await harness.recover(RECOVERY.REASON_MANUAL)
	_check("failed_empty_history_no_safe_position", not bool(result.ok) and
		String(result.failure) == "no_safe_position" and harness.vehicle_position == gap, str(result))
	_check("failed_empty_history_logged", recovery.failed_recoveries == 1 and
		String(last_event(recovery).outcome) == "failed" and
		String(last_event(recovery).failed_reason) == "no_safe_position" and
		events_of(recovery, "geometry_defect").is_empty(), str(last_event(recovery)))

	# History exists only in a chunk whose collision is unavailable. Recovery
	# fails safely, leaves the pose unchanged, and logs the defect location.
	var recovery_chunk := new_recovery()
	var harness_chunk := new_harness(recovery_chunk)
	harness_chunk.vehicle_position = Vector3(26.0, 0.04, 0.0)
	_check("failed_chunk_setup_recorded", harness_chunk.observe())
	road_b.collision_layer = 0
	await physics_frame
	await physics_frame
	harness_chunk.stream = FakeStream.new()
	harness_chunk.vehicle_position = gap
	var chunk_result: Dictionary = await harness_chunk.recover(RECOVERY.REASON_MANUAL)
	_check("failed_unavailable_collision", not bool(chunk_result.ok) and
		String(chunk_result.failure) == "unavailable_collision" and
		harness_chunk.vehicle_position == gap, str(chunk_result))
	_check("failed_recovery_keeps_history", recovery_chunk.vehicle_history.size() == 1)
	_check("failed_recovery_logs_defect_and_failure", recovery_chunk.geometry_defects == 1 and
		recovery_chunk.failed_recoveries == 1 and
		String(last_event(recovery_chunk).outcome) == "failed" and
		String(last_event(recovery_chunk).failed_reason) == "unavailable_collision" and
		absf(float(events_of(recovery_chunk, "geometry_defect")[0].location[0]) - 26.0) < 0.05,
		str(recovery_chunk.events))
	# Repeated failed recovery stays safe and deterministic.
	var second: Dictionary = await harness_chunk.recover(RECOVERY.REASON_MANUAL)
	_check("failed_recovery_repeats_safely", not bool(second.ok) and
		harness_chunk.vehicle_position == gap and recovery_chunk.failed_recoveries == 2 and
		recovery_chunk.vehicle_history.size() == 1, str(second))
	road_b.collision_layer = 2
	await physics_frame
	await physics_frame

	# Missing physics space is unavailable collision, not a crash.
	var recovery_null := new_recovery()
	var harness_null := new_harness(recovery_null)
	harness_null.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness_null.observe()
	harness_null.space_provider = func():
		return null
	harness_null.vehicle_position = gap
	var null_result: Dictionary = await harness_null.recover(RECOVERY.REASON_MANUAL)
	_check("failed_null_space_rejected", not bool(null_result.ok) and
		String(null_result.failure) == "unavailable_collision" and
		harness_null.vehicle_position == gap, str(null_result))
	_check("failed_null_space_logs_defect", recovery_null.geometry_defects == 1, str(recovery_null.events))


func test_repeated_recovery() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness.observe()
	var gap := Vector3(19.0, 0.04, 0.0)
	for index in range(3):
		harness.vehicle_position = gap
		var result: Dictionary = await harness.recover(RECOVERY.REASON_STUCK)
		_check("repeated_recovery_%d_restores_same_spot" % (index + 1), bool(result.ok) and
			approx(result.position, Vector3(-6.0, 0.04, 0.0)), str(result))
	_check("repeated_recovery_keeps_history", recovery.vehicle_history.size() == 2,
		str(recovery.vehicle_history.size()))
	_check("repeated_recovery_counts", recovery.recoveries == 3 and recovery.failed_recoveries == 0 and
		recovery.geometry_defects == 0, str(recovery.events))
	var entries := events_of(recovery, "recovery")
	var all_restored := entries.size() == 3
	for entry: Dictionary in entries:
		if String(entry.outcome) != "restored" or String(entry.reason) != RECOVERY.REASON_STUCK \
				or int(entry.attempts) != 1:
			all_restored = false
	_check("repeated_recovery_all_logged_restored", all_restored, str(entries))
	_check("repeated_recovery_target_still_valid",
		bool(recovery.validate_vehicle(_space(), harness.vehicle_position, harness.vehicle_yaw).ok))


func test_vehicle_reentry() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness.observe()
	# Step out beside the parked SUAV and walk away.
	harness.exit_to(Vector3(-6.0, 0.025, 3.0), 0.3)
	_check("reentry_record_player_at_door", harness.observe())
	harness.player_position = Vector3(-10.0, 0.025, 3.0)
	_check("reentry_record_player_after_walk", harness.observe() and recovery.player_history.size() == 2)
	harness.enter_vehicle()
	_check("reentry_preserves_vehicle_history", recovery.vehicle_history.size() == 2 and
		approx(recovery.vehicle_history[1].position, Vector3(-6.0, 0.04, 0.0)))
	_check("reentry_preserves_player_history", recovery.player_history.size() == 2 and
		approx(recovery.player_history[1].position, Vector3(-10.0, 0.025, 3.0)))
	_check("reentry_parked_vehicle_duplicate", not harness.observe())
	harness.vehicle_position = Vector3(0.0, 0.04, 0.0)
	_check("reentry_records_new_vehicle_position", harness.observe() and recovery.vehicle_history.size() == 3)
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var vehicle_result: Dictionary = await harness.recover(RECOVERY.REASON_STUCK)
	_check("reentry_vehicle_recovers_to_new_safe_spot", bool(vehicle_result.ok) and
		approx(vehicle_result.position, Vector3(0.0, 0.04, 0.0)), str(vehicle_result))
	# Step out again; player history is independent from the vehicle history.
	harness.exit_to(Vector3(0.0, 0.025, 3.0), 0.0)
	_check("reentry_record_player_after_second_exit", harness.observe() and recovery.player_history.size() == 3)
	var vehicle_at_recovery: Vector3 = harness.vehicle_position
	harness.player_position = Vector3(19.0, 0.025, 0.0)
	var player_result: Dictionary = await harness.recover(RECOVERY.REASON_STUCK)
	_check("reentry_player_recovers_to_player_spot", bool(player_result.ok) and
		approx(player_result.position, Vector3(0.0, 0.025, 3.0)), str(player_result))
	_check("reentry_player_recovery_leaves_vehicle", harness.vehicle_position == vehicle_at_recovery and
		recovery.vehicle_history.size() == 3 and recovery.player_history.size() == 3,
		str(recovery.vehicle_history.size()) + "/" + str(recovery.player_history.size()))


func test_overturned_inaccessible_and_fall() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(2.0, 0.04, 0.0)
	harness.vehicle_yaw = 1.2
	harness.vehicle_upright = false
	var overturned: Dictionary = await harness.recover(RECOVERY.REASON_OVERTURNED)
	_check("overturned_recovers_to_safe_pose", bool(overturned.ok) and
		approx(overturned.position, Vector3(-6.0, 0.04, 0.0)) and is_zero_approx(overturned.yaw) and
		harness.vehicle_upright, str(overturned))
	_check("overturned_is_recovery_not_defect", recovery.geometry_defects == 0 and
		String(last_event(recovery).event) == "recovery" and
		String(last_event(recovery).reason) == "overturned", str(last_event(recovery)))

	# Inaccessible player (inside a building) returns to the last safe spot.
	var recovery_player := new_recovery()
	var harness_player := new_harness(recovery_player)
	harness_player.exit_to(Vector3(-10.0, 0.025, 2.5), 0.0)
	_check("inaccessible_setup_recorded", harness_player.observe())
	harness_player.player_position = Vector3(10.0, 0.025, 0.0)
	_check("inaccessible_building_validation_obstructed",
		String(recovery_player.validate_player(_space(), harness_player.player_position, 0.0).reason) == "obstructed")
	var inaccessible: Dictionary = await harness_player.recover(RECOVERY.REASON_INACCESSIBLE)
	_check("inaccessible_recovers_player", bool(inaccessible.ok) and
		approx(inaccessible.position, Vector3(-10.0, 0.025, 2.5)), str(inaccessible))
	_check("inaccessible_is_recovery_not_defect", recovery_player.geometry_defects == 0 and
		String(last_event(recovery_player).reason) == "inaccessible" and
		String(last_event(recovery_player).outcome) == "restored", str(last_event(recovery_player)))

	# Vehicle fall through terrain logs a geometry defect at the fall location.
	var recovery_fall := new_recovery()
	var harness_fall := new_harness(recovery_fall)
	harness_fall.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness_fall.observe()
	harness_fall.vehicle_position = Vector3(-6.0, -30.0, 0.0)
	var vehicle_fall: Dictionary = await harness_fall.recover(RECOVERY.REASON_FELL_THROUGH)
	_check("vehicle_fall_recovers", bool(vehicle_fall.ok) and
		approx(vehicle_fall.position, Vector3(-6.0, 0.04, 0.0)), str(vehicle_fall))
	var fall_defects := events_of(recovery_fall, "geometry_defect")
	_check("vehicle_fall_logs_defect_location_and_reason", recovery_fall.geometry_defects == 1 and
		fall_defects.size() == 1 and String(fall_defects[0].reason) == "fell_through_terrain" and
		String(fall_defects[0].context) == "current_position" and
		approx(Vector3(fall_defects[0].location[0], fall_defects[0].location[1], fall_defects[0].location[2]),
			Vector3(-6.0, -30.0, 0.0), 0.01), str(fall_defects))

	# Player fall below terrain (walker reports the fall location).
	var recovery_walk := new_recovery()
	var harness_walk := new_harness(recovery_walk)
	harness_walk.exit_to(Vector3(-10.0, 0.025, 2.5), 0.0)
	harness_walk.observe()
	# The local safeguard snaps the player back; recovery is told where the fall began.
	harness_walk.player_position = Vector3(-10.0, 0.025, 2.5)
	var fall_at := Vector3(19.0, -9.0, 0.5)
	var player_fall: Dictionary = await harness_walk.recover(RECOVERY.REASON_FELL_THROUGH, fall_at)
	_check("player_fall_recovers", bool(player_fall.ok) and
		approx(player_fall.position, Vector3(-10.0, 0.025, 2.5)), str(player_fall))
	var walk_defects := events_of(recovery_walk, "geometry_defect")
	_check("player_fall_logs_defect_at_fall_location", walk_defects.size() == 1 and
		String(walk_defects[0].reason) == "fell_through_terrain" and
		approx(Vector3(walk_defects[0].location[0], walk_defects[0].location[1], walk_defects[0].location[2]),
			fall_at, 0.01), str(walk_defects))


func test_history_capacity() -> void:
	var recovery := new_recovery()
	var harness := new_harness(recovery)
	var recorded := 0
	for index in range(33):
		var x := -59.0 + float(index) * 2.0
		harness.vehicle_position = Vector3(x, 0.04, 0.0)
		if harness.observe():
			recorded += 1
	_check("history_spacing_records_all_valid", recorded == 33, str(recorded))
	_check("history_capped_at_maximum", recovery.vehicle_history.size() == RECOVERY.MAX_HISTORY,
		str(recovery.vehicle_history.size()))
	_check("history_keeps_newest_entries", approx(recovery.vehicle_history[0].position, Vector3(-41.0, 0.04, 0.0)) and
		approx(recovery.vehicle_history[recovery.vehicle_history.size() - 1].position, Vector3(5.0, 0.04, 0.0)),
		str(recovery.vehicle_history[0].position) + " / " + str(recovery.vehicle_history[-1].position))
	var dedupe := new_recovery()
	var dedupe_harness := new_harness(dedupe)
	dedupe_harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	_check("spacing_first_recorded", dedupe_harness.observe())
	dedupe_harness.vehicle_position = Vector3(-9.0, 0.04, 0.0)
	_check("spacing_near_duplicate_rejected", not dedupe_harness.observe())
	dedupe_harness.vehicle_position = Vector3(-8.0, 0.04, 0.0)
	_check("spacing_far_position_recorded", dedupe_harness.observe() and dedupe.vehicle_history.size() == 2)


func test_mission_state_preservation() -> void:
	var path := "user://pilot_recovery_campaign_fixture.cfg"
	remove_campaign_files(path)
	var campaign: Node = CAMPAIGN.new(path)
	root.add_child(campaign)
	var actions := ["opening_begin", "opening_meet", "opening_inspect", "opening_cables",
		"opening_start", "porch_character", "opening_load"]
	var steps_ok := true
	for action: String in actions:
		if not campaign.act(action):
			steps_ok = false
			push_error("Campaign fixture setup failed at " + action + ": " + campaign.error)
	_check("campaign_fixture_progress_created", steps_ok and campaign.writable)
	var snapshot: Dictionary = campaign.data.duplicate(true)
	_check("campaign_fixture_has_inventory_and_mission",
		bool(snapshot.opening.parcel) and String(snapshot.opening.stage) == "loaded" and
		String(snapshot.opening.first) == "character" and bool(snapshot.day_one_pledge) and
		String(snapshot.session.checkpoint) == "church_hill" and snapshot.tour.cargo == "",
		str(snapshot.opening))

	var recovery := new_recovery()
	var harness := new_harness(recovery)
	harness.campaign = campaign
	harness.vehicle_position = Vector3(-10.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness.observe()
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	var stuck: Dictionary = await harness.recover(RECOVERY.REASON_STUCK)
	_check("mission_vehicle_recovery_succeeded", bool(stuck.ok), str(stuck))
	harness.exit_to(Vector3(-10.0, 0.025, 2.5), 0.0)
	harness.observe()
	var fell: Dictionary = await harness.recover(RECOVERY.REASON_FELL_THROUGH, Vector3(19.0, -9.0, 0.0))
	_check("mission_player_recovery_succeeded", bool(fell.ok), str(fell))
	harness.exit_to(Vector3(10.0, 0.025, 0.0), 0.0)
	var inaccessible: Dictionary = await harness.recover(RECOVERY.REASON_INACCESSIBLE)
	_check("mission_player_inaccessible_recovery_succeeded", bool(inaccessible.ok), str(inaccessible))

	_check("mission_state_identical_after_recovery", JSON.stringify(campaign.data) == JSON.stringify(snapshot),
		JSON.stringify(campaign.data))
	_check("mission_parcel_inventory_preserved", bool(campaign.data.opening.parcel) and
		String(campaign.data.opening.stage) == "loaded" and String(campaign.data.opening.first) == "character")
	_check("mission_campaign_flags_preserved", bool(campaign.data.day_one_pledge) and
		String(campaign.data.session.checkpoint) == "church_hill" and
		int(campaign.data.trust["Church Hill"]) == int(snapshot.trust["Church Hill"]) and
		campaign.data.seen == snapshot.seen and campaign.data.events == snapshot.events,
		str(campaign.data.trust))
	_check("mission_save_remains_writable", campaign.writable and campaign.error.is_empty(), campaign.error)
	var reloaded: Node = CAMPAIGN.new(path)
	root.add_child(reloaded)
	_check("mission_saved_record_preserved_on_disk", reloaded.writable and
		JSON.stringify(reloaded.data) == JSON.stringify(snapshot), JSON.stringify(reloaded.data))
	var harness_kept: Harness = harness
	_check("mission_harness_keeps_campaign_reference", harness_kept.campaign == campaign)
	reloaded.queue_free()
	campaign.queue_free()
	await process_frame
	remove_campaign_files(path)


func test_log_file() -> void:
	var path := "user://pilot_recovery_fixture_log.jsonl"
	var recovery := new_recovery(path, true)
	var harness := new_harness(recovery)
	harness.vehicle_position = Vector3(-6.0, 0.04, 0.0)
	harness.observe()
	# One successful manual recovery.
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	await harness.recover(RECOVERY.REASON_MANUAL)
	# One failed recovery with no safe history.
	recovery.vehicle_history.clear()
	await harness.recover(RECOVERY.REASON_MANUAL)
	# Unavailable collision logs a geometry defect at the candidate.
	harness.vehicle_position = Vector3(26.0, 0.04, 0.0)
	recovery.vehicle_history.clear()
	road_b.collision_layer = 2
	await physics_frame
	await physics_frame
	_check("log_setup_record_chunk_b", harness.observe())
	road_b.collision_layer = 0
	await physics_frame
	await physics_frame
	harness.stream = FakeStream.new()
	harness.vehicle_position = Vector3(19.0, 0.04, 0.0)
	await harness.recover(RECOVERY.REASON_MANUAL)
	road_b.collision_layer = 2
	await physics_frame
	await physics_frame
	_check("log_file_exists", FileAccess.file_exists(path))
	var lines: Array = []
	var file := FileAccess.open(path, FileAccess.READ)
	if file != null:
		while not file.eof_reached():
			var text := file.get_line().strip_edges()
			if not text.is_empty():
				lines.append(JSON.parse_string(text))
		file.close()
	_check("log_file_lines_match_events", lines.size() == recovery.events.size() and lines.size() == 4,
		str(lines.size()))
	var parsed_ok := true
	for line: Variant in lines:
		if not line is Dictionary or not line.has("event") or not line.has("reason") or not line.has("location") \
				or not line.location is Array or (line.location as Array).size() != 3:
			parsed_ok = false
	_check("log_entries_have_event_reason_location", parsed_ok, str(lines))
	if lines.size() == 4:
		_check("log_restored_entry_fields", String(lines[0].event) == "recovery" and
			String(lines[0].reason) == "manual" and String(lines[0].outcome) == "restored" and
			lines[0].restored_to.size() == 3, str(lines[0]))
		_check("log_failed_entry_fields", String(lines[1].outcome) == "failed" and
			String(lines[1].failed_reason) == "no_safe_position", str(lines[1]))
		_check("log_defect_entry_fields", String(lines[2].event) == "geometry_defect" and
			String(lines[2].reason) == "unavailable_collision" and
			absf(float(lines[2].location[0]) - 26.0) < 0.05, str(lines[2]))
		_check("log_chunk_failure_entry_fields", String(lines[3].outcome) == "failed" and
			String(lines[3].failed_reason) == "unavailable_collision", str(lines[3]))
	remove_file(path)


func finish() -> void:
	finished = true
	if world != null:
		world.queue_free()
	if failures.is_empty():
		print("PASS: pilot recovery fixtures - ", passed, " checks passed, 0 failed")
		quit(0)
	else:
		print("FAIL: pilot recovery fixtures - ", passed, " passed, ", failures.size(), " failed")
		for failure: String in failures:
			print("  FAILED: ", failure)
		quit(1)
