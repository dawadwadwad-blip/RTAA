extends SceneTree
## Automated regression suite for the expanded multi-district ambient traffic system.
## Tests: config/graph validation, intersections, turning, one-way streets,
## player obstruction, pedestrian yielding, gridlock recovery, chunk transitions,
## distance-based spawning/recycling, density scaling, and proximity-bounded LOD.

var _passed := 0
var _failed := 0
var _results: Array[Dictionary] = []

class MockAmbient extends Node:
	var crossings: Array[Vector3] = []
	func crossing_positions() -> Array[Vector3]:
		return crossings

class MockDriver extends Node:
	var body: Node3D = null
	var walker: Node3D = null
	var on_foot := false
	var ambient: Node = null
	var height_value := 25.0
	var return_nan := false
	func road_height(_at: Vector3, _local_only := false) -> float:
		if return_nan:
			return NAN
		return height_value


func _assert(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [name, (" — " + detail) if not detail.is_empty() else ""])
		_results.append({"test": name, "status": "PASS", "detail": detail})
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [name, (" — " + detail) if not detail.is_empty() else ""])
		_results.append({"test": name, "status": "FAIL", "detail": detail})


func _init() -> void:
	# Defer one frame so physics world/viewport exist
	call_deferred("_run_all")


func _run_all() -> void:
	var traffic_script = load("res://ambient_traffic.gd")
	var router = load("res://gps_router.gd").new()
	_assert("gps_graph_loads", router.load_default_graph(), "nodes=%d edges=%d" % [router.node_count, router.edge_count])

	# 1. Config & district coverage + zero invented road geometry
	var cfg_path := "res://data/richmond_expanded_traffic.json"
	_assert("expanded_config_exists", FileAccess.file_exists(cfg_path), cfg_path)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	_assert("config_generation_matches_graph",
		not str(cfg.get("source_generation_hash", "")).is_empty()
		and str(cfg.get("source_generation_hash", "")) == str(router.generation_hash)
		and str(cfg.get("source_scene_manifest_sha256", "")) == str(router.scene_manifest_sha256)
		and not str(cfg.get("source_scene_generation", "")).is_empty()
		and str(cfg.get("source_scene_generation", "")) == str(router.scene_generation),
		"config=%s graph=%s" % [str(cfg.get("source_scene_generation", "")), str(router.scene_generation)])
	var districts_seen := {}
	var oneway_routes: Array[String] = []
	var turning_routes: Array[String] = []
	for r: Dictionary in cfg.get("routes", []):
		districts_seen[String(r.get("district", ""))] = true
		if bool(r.get("one_way", false)):
			oneway_routes.append(String(r.id))
		if int(r.get("turns", 0)) > 0:
			turning_routes.append(String(r.id))
	_assert("covers_all_three_districts",
		districts_seen.has("church_hill") and districts_seen.has("shockoe_bottom") and districts_seen.has("downtown"),
		"districts=" + str(districts_seen.keys()))
	_assert("has_oneway_routes", oneway_routes.size() >= 3, "count=%d %s" % [oneway_routes.size(), str(oneway_routes)])
	_assert("has_turning_routes", turning_routes.size() >= 4, "count=%d %s" % [turning_routes.size(), str(turning_routes)])
	_assert("intersections_populated", (cfg.get("intersections", []) as Array).size() >= 15, "count=%d" % (cfg.get("intersections", []) as Array).size())

	# Instantiate ambient traffic + mock driver/ambient/camera
	var host := Node3D.new()
	root.add_child(host)

	var cam := Camera3D.new()
	# Place camera far away looking away during spawn tests so outside_view passes cleanly
	cam.position = Vector3(5000.0, 50.0, 5000.0)
	cam.look_at_from_position(cam.position, cam.position + Vector3.FORWARD)
	host.add_child(cam)
	cam.current = true

	var driver := MockDriver.new()
	driver.body = Node3D.new()
	driver.ambient = MockAmbient.new()
	host.add_child(driver)
	host.add_child(driver.body)
	host.add_child(driver.ambient)

	var traffic = traffic_script.new()
	traffic.config_path = cfg_path
	host.add_child(traffic)
	await process_frame

	_assert("vehicle_pool_built", traffic.vehicles.size() >= 20, "pooled_slots=%d" % traffic.vehicles.size())
	var av: Dictionary = traffic.active_variants()
	_assert("compat_active_variants", int(av.get("models_available", 0)) >= 3 and int(av.get("palette_size", 0)) >= 8, "models=%d palette=%d" % [av.models_available, av.palette_size])

	# 2. Far-away bounded cost: zero physics queries, zero visible vehicles
	driver.body.global_position = Vector3(4500.0, 25.0, 4500.0)
	traffic.update_traffic(0.05, driver, driver.body.global_position)
	var p_far: Dictionary = traffic.perf_stats()
	_assert("lod_far_zero_cost",
		int(p_far.tier_near) == 0 and int(p_far.tier_mid) == 0 and int(p_far.physics_queries_last_frame) == 0 and int(p_far.raycasts_last_frame) == 0,
		"far=%d phys=%d rays=%d" % [p_far.tier_far, p_far.physics_queries_last_frame, p_far.raycasts_last_frame])

	# 3. Distance-based spawning in Church Hill
	var ch_focus := Vector3(-150.34, 25.0, -168.75)
	driver.body.global_position = Vector3(4000.0, 25.0, 4000.0) # keep player body clear of intersection box
	for _i in range(80):
		traffic.update_traffic(0.1, driver, ch_focus)
	var st_ch: Dictionary = traffic.route_status()
	_assert("distance_spawn_church_hill",
		int(st_ch.visible_vehicles) > 0 and int(st_ch.tier_far) > 0,
		"visible=%d near=%d mid=%d far=%d" % [st_ch.visible_vehicles, st_ch.tier_near, st_ch.tier_mid, st_ch.tier_far])

	# 4. Turning behavior & smooth heading on a multi-segment turning route
	var turn_v: Dictionary = {}
	for v: Dictionary in traffic.vehicles:
		if String(v.route_id) == "sb_ch_turn_loop":
			turn_v = v
			break
	_assert("turning_route_slot_found", not turn_v.is_empty(), "route=sb_ch_turn_loop")
	var found_turn_angle := false
	var pose_finite := true
	var geom: Dictionary = turn_v.geom
	var sample_steps := 40
	var r_len: float = float(geom.length)
	for s_i in range(sample_steps):
		var pose: Dictionary = traffic._sample_route_pose(geom, r_len * float(s_i) / float(sample_steps))
		if not is_finite((pose.pos as Vector3).x) or not is_finite((pose.dir as Vector3).x):
			pose_finite = false
		if float(pose.turn_deg) >= 25.0:
			found_turn_angle = true
	_assert("turning_pose_interpolation", found_turn_angle and pose_finite, "found_turn=%s finite=%s len=%.1fm" % [str(found_turn_angle), str(pose_finite), r_len])

	# 5. One-way street compliance (strict forward heading along validated one-way edges)
	var ow_ok := true
	var ow_checked := 0
	for v: Dictionary in traffic.vehicles:
		if not bool(v.one_way):
			continue
		var og: Dictionary = v.geom
		var seg_dirs: Array = og.seg_dirs
		var seg_starts: PackedFloat32Array = og.seg_starts
		var seg_lens: PackedFloat32Array = og.seg_lens
		for i in range(seg_dirs.size()):
			var mid_s := seg_starts[i] + seg_lens[i] * 0.5
			var pose: Dictionary = traffic._sample_route_pose(og, mid_s)
			var d: Vector3 = pose.dir
			if d.dot(seg_dirs[i] as Vector3) <= 0.0:
				ow_ok = false
			ow_checked += 1
	_assert("one_way_forward_compliance", ow_ok and ow_checked > 0, "segments_checked=%d" % ow_checked)

	# 6. Pedestrian yielding & player obstruction inside intersection box
	var lead: Dictionary = traffic.vehicles[0]
	var stops: Array = lead.stops
	_assert("lead_has_3_church_hill_stops", stops.size() >= 3, "stops=%d" % stops.size())
	var icenter: Vector3 = stops[0].center
	var irad: float = float(stops[0].clearance_radius)
	# Clear player, add crossing pedestrian
	driver.body.global_position = Vector3(4000.0, 25.0, 4000.0)
	(driver.ambient as MockAmbient).crossings = [icenter]
	_assert("pedestrian_yielding_blocks_box", traffic._intersection_occupied(driver, icenter, irad, int(lead.slot)), "crossing ped holds vehicle")
	# Remove ped, place player in box
	(driver.ambient as MockAmbient).crossings = []
	driver.body.global_position = icenter
	_assert("player_obstruction_blocks_box", traffic._intersection_occupied(driver, icenter, irad, int(lead.slot)), "player car holds vehicle")
	driver.body.global_position = Vector3(4000.0, 25.0, 4000.0)
	_assert("clear_box_allows_proceed", not traffic._intersection_occupied(driver, icenter, irad, int(lead.slot)), "clear box proceeds")

	# 7. Gridlock recovery (deterministic release when stalled past timeout with no player/ped in box)
	lead.node.show()
	lead.travel = float(stops[0].stop_at)
	lead.speed = 0.0
	lead.wait_secs = traffic.gridlock_timeout_s + 0.5
	lead.cleared[0] = false
	var before_gl: int = traffic.total_gridlock_recoveries
	# Place another lower-slot vehicle? Or just force occupied check via player_or_ped == false
	# Simulate by advancing past timeout with empty box
	traffic._step_vehicle(lead, 0.1, driver, 0, cam)
	_assert("gridlock_recovery_releases_intersection",
		bool(lead.cleared[0]) and traffic.total_gridlock_recoveries > before_gl,
		"recoveries=%d" % traffic.total_gridlock_recoveries)

	# 8. Chunk transition guard (road_height returns NAN -> holds last_y cleanly, no freeze/NaN in MID LOD)
	lead.last_y = 25.4
	lead.travel = 15.0
	lead.speed = 5.0
	lead.node.global_position = Vector3(lead.start.x, 25.4, lead.start.z)
	driver.return_nan = true
	var before_holds: int = traffic.total_chunk_holds
	for _k in range(6):
		traffic._frame_counter += 1
		traffic._step_vehicle(lead, 0.1, driver, 1, cam)
	driver.return_nan = false
	_assert("chunk_transition_no_freeze_no_nan",
		is_finite(lead.node.global_position.y) and float(lead.travel) > 15.0 and traffic.total_chunk_holds > before_holds,
		"travel=%.2f y=%.2f holds=%d" % [float(lead.travel), lead.node.global_position.y, traffic.total_chunk_holds])

	# 9. Density scaling (0.0 -> 0 active, 0.5 -> reduced budget, 1.0 -> full budget)
	traffic.set_density(0.0)
	var p0: Dictionary = traffic.perf_stats()
	traffic.update_traffic(0.05, driver, ch_focus)
	var st0: Dictionary = traffic.route_status()
	_assert("density_zero_disables_all", int(st0.visible_vehicles) == 0 and int(p0.active_budget) == 0, "visible=%d budget=%d" % [st0.visible_vehicles, p0.active_budget])

	traffic.set_density(0.5)
	var p_half: Dictionary = traffic.perf_stats()
	traffic.set_density(1.0)
	var p_full: Dictionary = traffic.perf_stats()
	_assert("density_scaling_bounded",
		int(p_half.active_budget) > 0 and int(p_half.active_budget) < int(p_full.active_budget),
		"half=%d full=%d" % [p_half.active_budget, p_full.active_budget])

	# 10. Transition from Church Hill -> Shockoe Bottom -> Downtown recycles vehicles without pop
	for focus_pt: Vector3 in [Vector3(-150.34, 25.0, -168.75), Vector3(-420.0, 12.0, -90.0), Vector3(-920.0, 18.0, -940.0)]:
		for _i in range(40):
			traffic.update_traffic(0.1, driver, focus_pt)
	var st_dt: Dictionary = traffic.route_status()
	_assert("multi_district_transition_runs",
		int(st_dt.visible_vehicles) > 0 and int(st_dt.tier_near) + int(st_dt.tier_mid) == int(st_dt.visible_vehicles) and int(st_dt.total_respawns) < 40,
		"dt_visible=%d near=%d mid=%d far=%d respawns=%d" % [st_dt.visible_vehicles, st_dt.tier_near, st_dt.tier_mid, st_dt.tier_far, st_dt.total_respawns])

	# Write JSON report
	var report := {
		"passed": _passed,
		"failed": _failed,
		"total": _passed + _failed,
		"tests": _results,
	}
	var out_path := "res://outputs/traffic_regression_results.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://outputs"))
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()

	print("\nSUMMARY: %d/%d passed (%d failed)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)
