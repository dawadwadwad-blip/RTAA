extends SceneTree
## Integrated Release Candidate verification for The Pilot (rc/the-pilot-20261230).
## Tests on the real assembled richmond_free_drive.tscn:
##  1. Active expanded generation, GPS/traffic generation agreement, and deferred-init readiness
##  2. Streaming priority, expanded traffic and pedestrians initialized and operating in-scene
##  3. Kinematic road-support trace at realistic speed (Church Hill -> Shockoe -> Downtown)
##  4. On-foot placement and vehicle re-entry handoff smoke check
##  5. Multi-district GPS routing, cell-load road-height probes and outer-boundary support
## Records frame-time (p50/p95/p99/max, >100/>250ms), memory, generation hashes and route evidence.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else SCENE_PATH
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const GPS_GRAPH_PATH := "res://assets/rva_gis/pilot/rva_gps_graph.json"
const EXPECTED_GENERATION := "free_drive_f79f3ddfd1a21456"
const EXPECTED_MANIFEST := "825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d"
const EXPECTED_SCENE_SHA256 := "bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f"
const INIT_TIMEOUT_FRAMES := 1200 # Bounded 20 s at 60 fps
const WARMUP_FRAMES := 45
const OPS_WARMUP_FRAMES := 120
const OPS_SAMPLE_FRAMES := 60
const DRIVE_SPEED_MPS := 13.4 # ~30 mph urban driving
const FOOT_ANCHOR := Vector2(-150.34, -168.75) # Church Hill
const SHOCKOE_ANCHOR := Vector2(-615.9, -230.6) # Shockoe Bottom
const DOWNTOWN_ANCHOR := Vector2(-1054.0, -1058.0) # Downtown
const MIN_ROUTE_M := 1200.0
const MIN_EDGES := 19000
const MIN_NODES := 17000
const MIN_NEIGHBORHOOD_TILES := 970
const BOUNDARY_SAMPLES := [
	["idlewood_west", -5379.841, -2326.707],
	["south_randolph_sw", -3279.783, -1524.152],
	["monteiro_north", -731.697, -2776.906],
	["juniper_north", -563.081, -3717.205],
	["sheppard_far_north", -456.261, -3824.477],
	["south_4th", -1902.624, -805.047],
	["church_hill_east", 1016.5, -172.5],
	["shockoe_deep", 899.8, 1596.3],
]

var checks: Array[Dictionary] = []
var failed := 0

func _check(name: String, ok: bool, detail: String) -> void:
	checks.append({"name": name, "passed": ok, "detail": detail})
	if not ok:
		failed += 1
	print("[%s] %s — %s" % ["PASS" if ok else "FAIL", name, detail])

func _init() -> void:
	call_deferred("_run")

func _percentile(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])

func _on_deferred_ready(ready: bool, state: Dictionary) -> void:
	if ready:
		state["signal"] = true

func _wait_for_deferred_ready(driver: Node, timeout_frames: int) -> Dictionary:
	var state := {"signal": false}
	var callback := Callable(self, "_on_deferred_ready").bind(state)
	if driver.has_signal("deferred_ready_changed") and not driver.is_connected("deferred_ready_changed", callback):
		driver.connect("deferred_ready_changed", callback, CONNECT_ONE_SHOT)
	var frames := 0
	while frames < timeout_frames and not bool(driver.get("deferred_ready")):
		await process_frame
		frames += 1
	var ready_now := bool(driver.get("deferred_ready"))
	return {
		"ready": ready_now,
		"locked": bool(driver.get("session_locked")),
		"frames": frames,
		"timed_out": frames >= timeout_frames and not ready_now,
		"signal": bool(state["signal"]),
	}

func _append_route_points(target: Array[Vector2], points: Variant) -> void:
	if points is PackedVector2Array:
		for pt in points:
			var p := Vector2(pt.x, pt.y)
			if target.is_empty() or target[target.size() - 1].distance_to(p) > 0.05:
				target.append(p)
	elif points is Array:
		for raw in points:
			if raw is Vector2:
				var p2: Vector2 = raw
				if target.is_empty() or target[target.size() - 1].distance_to(p2) > 0.05:
					target.append(p2)
			elif raw is Array and raw.size() >= 2:
				var p3 := Vector2(float(raw[0]), float(raw[1]))
				if target.is_empty() or target[target.size() - 1].distance_to(p3) > 0.05:
					target.append(p3)

func _polyline_length(pts: Array[Vector2]) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total

func _min_distance_to(pts: Array[Vector2], anchor: Vector2) -> float:
	var best := INF
	for p in pts:
		best = minf(best, p.distance_to(anchor))
	return best

func _sample_polyline(pts: Array[Vector2], dist_m: float, total_m: float) -> Dictionary:
	var target := clampf(dist_m, 0.0, total_m)
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if target <= acc + seg or i == pts.size() - 2:
			var lt := clampf((target - acc) / maxf(0.001, seg), 0.0, 1.0)
			return {"pos": a.lerp(b, lt), "dir": (b - a).normalized()}
		acc += seg
	return {"pos": pts[0], "dir": Vector2.RIGHT}

func _traffic_snapshot(traffic: Node) -> Dictionary:
	var positions := {}
	if traffic == null:
		return {"active": 0, "positions": positions}
	var raw_vehicles: Variant = traffic.get("vehicles")
	if not (raw_vehicles is Array):
		return {"active": 0, "positions": positions}
	for v in raw_vehicles:
		if not (v is Dictionary):
			continue
		var node: Variant = v.get("node")
		if node is Node3D and is_instance_valid(node) and (node as Node3D).visible:
			var key := "%s:%d" % [str(v.get("route_id", "")), int(v.get("slot", 0))]
			positions[key] = (node as Node3D).global_position
	return {"active": positions.size(), "positions": positions}

func _pedestrian_snapshot(ambient: Node) -> Dictionary:
	var positions := {}
	if ambient == null:
		return positions
	var raw_walkers: Variant = ambient.get("walkers")
	if raw_walkers is Array:
		for i in range((raw_walkers as Array).size()):
			var walker: Variant = raw_walkers[i]
			if walker is Node3D and is_instance_valid(walker):
				positions["w%d" % i] = (walker as Node3D).global_position
	var raw_crossers: Variant = ambient.get("crossers")
	if raw_crossers is Array:
		for i in range((raw_crossers as Array).size()):
			var entry: Variant = raw_crossers[i]
			if entry is Dictionary:
				var cross_walker: Variant = entry.get("walker")
				if cross_walker is Node3D and is_instance_valid(cross_walker):
					positions["c%d" % i] = (cross_walker as Node3D).global_position
	return positions

func _moved_count(before: Dictionary, after: Dictionary, threshold_m: float) -> int:
	var moved := 0
	for key in before.keys():
		if after.has(key):
			var a: Vector3 = before[key]
			var b: Vector3 = after[key]
			if a.distance_to(b) > threshold_m:
				moved += 1
	return moved

func _run() -> void:
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	OS.set_environment("RVA_TRAFFIC_CONFIG", CONFIG_PATH)

	var scene_path := _scene_path()
	var packed := load(scene_path) as PackedScene
	_check("scene_loads", packed != null, scene_path)
	if packed == null:
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)

	var driver: Node = scene.find_child("Driver", true, false)
	if driver == null:
		driver = scene.get_node_or_null("FreeDrive")
	_check("driver_found", driver != null, driver.name if driver != null else "missing")
	if driver == null:
		quit(1)
		return

	var scene_generation := str(scene.get_meta("free_drive_generation", ""))
	var scene_manifest := str(scene.get_meta("source_manifest_sha256", ""))
	var scene_sha256 := FileAccess.get_sha256(scene_path)
	_check("active_map_generation",
		scene_generation == EXPECTED_GENERATION and scene_manifest == EXPECTED_MANIFEST and scene_sha256 == EXPECTED_SCENE_SHA256,
		"generation=%s expected=%s manifest=%s scene_sha256=%s" % [scene_generation, EXPECTED_GENERATION, scene_manifest, scene_sha256])

	# Explicit deferred-initialization readiness with a bounded timeout.
	var ready_info: Dictionary = await _wait_for_deferred_ready(driver, INIT_TIMEOUT_FRAMES)
	_check("deferred_initialization_ready",
		bool(ready_info.ready) and not bool(ready_info.locked) and not bool(ready_info.timed_out),
		"ready=%s locked=%s signal=%s wait_frames=%d timeout_frames=%d timed_out=%s" % [
			str(ready_info.ready), str(ready_info.locked), str(ready_info.signal),
			int(ready_info.frames), INIT_TIMEOUT_FRAMES, str(ready_info.timed_out)])

	var stream: Node = driver.get("survey_stream")
	var traffic: Node = driver.get("traffic")
	var ambient: Node = driver.get("ambient")
	var gps_node: Node = driver.get("gps")
	var has_critical: bool = stream != null and stream.has_method("load_now_critical")
	var has_metrics: bool = stream != null and stream.has_method("metrics")
	_check("streaming_priority_integrated", has_critical and has_metrics,
		"load_now_critical=%s metrics=%s" % [str(has_critical), str(has_metrics)])

	# Expanded geometry metadata and network size.
	var extent: Rect2 = scene.get_meta("gis_extent_xz", Rect2())
	var ext_meta: Variant = scene.get_meta("neighborhood_extension", {})
	var tile_count := 0
	if ext_meta is Dictionary:
		tile_count = int(ext_meta.get("tiles", 0))
	var network: Dictionary = driver.get("network") if driver.get("network") is Dictionary else {}
	var node_count: int = (network.get("nodes", []) as Array).size()
	var edge_count: int = (network.get("edges", []) as Array).size()
	var geometry_ok := extent.size.x >= 8000.0 and extent.size.y >= 7000.0 \
		and edge_count >= MIN_EDGES and node_count >= MIN_NODES and tile_count >= MIN_NEIGHBORHOOD_TILES
	_check("expanded_map_geometry_loaded", geometry_ok,
		"extent=%.0fx%.0fm area=%.1fkm2 edges=%d nodes=%d neighborhood_tiles=%d" % [
			extent.size.x, extent.size.y, extent.size.x * extent.size.y / 1000000.0,
			edge_count, node_count, tile_count])

	# GPS generation and routing graph.
	var graph_dict: Dictionary = {}
	var graph_loaded := false
	if FileAccess.file_exists(GPS_GRAPH_PATH):
		var parsed_graph: Variant = JSON.parse_string(FileAccess.get_file_as_string(GPS_GRAPH_PATH))
		if parsed_graph is Dictionary:
			graph_dict = parsed_graph
	var router: Variant = load("res://gps_router.gd").new()
	graph_loaded = not graph_dict.is_empty() and bool(router.load_from_dictionary(graph_dict))
	var graph_verify := graph_loaded and not scene_manifest.is_empty() and not scene_generation.is_empty() \
		and bool(router.verify_generation(scene_manifest, scene_generation)) \
		and str(router.scene_generation) == scene_generation
	var navigator_ok := gps_node != null and bool(gps_node.get("generation_verified")) \
		and gps_node.get("router") != null and bool(gps_node.get("router").loaded)
	_check("gps_generation_matches_scene", graph_verify and navigator_ok,
		"graph_generation=%s scene_generation=%s graph_hash=%s navigator_verified=%s" % [
			str(router.scene_generation), scene_generation, str(router.generation_hash),
			str(navigator_ok)])

	# Expanded traffic config generation agreement.
	var cfg_hash := ""
	var cfg_generation := ""
	var cfg_manifest := ""
	var cfg_ok := false
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed_cfg is Dictionary:
			cfg_hash = str(parsed_cfg.get("source_generation_hash", ""))
			cfg_generation = str(parsed_cfg.get("source_scene_generation", ""))
			cfg_manifest = str(parsed_cfg.get("source_scene_manifest_sha256", ""))
			cfg_ok = graph_loaded and not cfg_generation.is_empty() \
				and cfg_generation == scene_generation \
				and cfg_hash == str(router.generation_hash) \
				and cfg_manifest == scene_manifest
	_check("traffic_config_matches_generation", cfg_ok,
		"config_generation=%s config_hash=%s graph_hash=%s" % [cfg_generation, cfg_hash, str(router.generation_hash)])

	# Integrated traffic node and config.
	var traffic_ok: bool = traffic != null and traffic.has_method("perf_stats") \
		and traffic.has_method("set_density") and traffic.has_method("route_status")
	var traffic_status: Dictionary = {}
	var traffic_runtime_gen := false
	var traffic_info := "present=%s" % str(traffic != null)
	if traffic_ok:
		traffic_status = traffic.route_status()
		traffic_runtime_gen = bool(traffic.get("traffic_generation_verified"))
		traffic_ok = int(traffic_status.get("routes", 0)) > 0 \
			and int(traffic_status.get("intersections", 0)) > 0 \
			and int(traffic_status.get("total_vehicles", 0)) > 0 and traffic_runtime_gen
		traffic_info = "routes=%d inters=%d slots=%d density=%.1f runtime_generation_verified=%s" % [
			int(traffic_status.get("routes", 0)), int(traffic_status.get("intersections", 0)),
			int(traffic_status.get("total_vehicles", 0)), float(traffic_status.get("density", 0.0)),
			str(traffic_runtime_gen)]
	_check("expanded_traffic_integrated", traffic_ok, traffic_info)

	# Integrated pedestrian node.
	var track_count := 0
	var crosswalk_count := 0
	if ambient != null:
		var raw_tracks: Variant = ambient.get("tracks")
		if raw_tracks is Array:
			track_count = (raw_tracks as Array).size()
		var raw_specs: Variant = ambient.get("crosswalk_specs")
		if raw_specs is Array:
			crosswalk_count = (raw_specs as Array).size()
	_check("ambient_pedestrians_present", ambient != null and track_count > 0 and crosswalk_count > 0,
		"present=%s tracks=%d crosswalks=%d" % [str(ambient != null), track_count, crosswalk_count])

	# Place the player in Church Hill so ambient traffic and pedestrians initialize and operate.
	if stream != null:
		if has_critical:
			stream.load_now_critical(Vector3(FOOT_ANCHOR.x, 25.0, FOOT_ANCHOR.y))
		elif stream.has_method("load_now"):
			stream.load_now(Vector3(FOOT_ANCHOR.x, 25.0, FOOT_ANCHOR.y))
	await physics_frame
	await physics_frame
	var anchor_y := 25.0
	var anchor_road_y: float = driver.road_height(Vector3(FOOT_ANCHOR.x, 25.0, FOOT_ANCHOR.y))
	if is_finite(anchor_road_y):
		anchor_y = anchor_road_y
	if driver.body != null:
		(driver.body as Node3D).global_position = Vector3(FOOT_ANCHOR.x, anchor_y + 0.9, FOOT_ANCHOR.y)
	if stream != null:
		stream.set_focus(Vector3(FOOT_ANCHOR.x, anchor_y, FOOT_ANCHOR.y))
	for _i in range(OPS_WARMUP_FRAMES):
		await physics_frame
		if stream != null:
			stream.set_focus(Vector3(FOOT_ANCHOR.x, anchor_y, FOOT_ANCHOR.y))

	var traffic_before := _traffic_snapshot(traffic)
	var pedestrians_before := _pedestrian_snapshot(ambient)
	for _i in range(OPS_SAMPLE_FRAMES):
		await physics_frame
		if stream != null:
			stream.set_focus(Vector3(FOOT_ANCHOR.x, anchor_y, FOOT_ANCHOR.y))
	var traffic_after := _traffic_snapshot(traffic)
	var pedestrians_after := _pedestrian_snapshot(ambient)
	var traffic_status_after: Dictionary = traffic.route_status() if traffic != null else {}
	var moved_vehicles := _moved_count(traffic_before.positions, traffic_after.positions, 0.2)
	var moved_pedestrians := _moved_count(pedestrians_before, pedestrians_after, 0.05)
	var active_vehicles := int(traffic_after.active)
	var visible_after := int(traffic_status_after.get("visible_vehicles", 0))
	var traffic_operating := traffic_ok and active_vehicles > 0 and visible_after > 0 and moved_vehicles > 0
	_check("traffic_operates_in_scene", traffic_operating,
		"visible_after=%d moved=%d active_snapshot=%d total_respawns=%d" % [
			visible_after, moved_vehicles, active_vehicles,
			int(traffic_status_after.get("total_respawns", 0))])
	var walker_count_after := 0
	var crossers_after := 0
	if ambient != null:
		var raw_w2: Variant = ambient.get("walkers")
		if raw_w2 is Array:
			walker_count_after = (raw_w2 as Array).size()
		var raw_c2: Variant = ambient.get("crossers")
		if raw_c2 is Array:
			crossers_after = (raw_c2 as Array).size()
	var pedestrians_operating := ambient != null and walker_count_after > 0 and crossers_after > 0 \
		and pedestrians_after.size() > 0 and moved_pedestrians > 0
	_check("pedestrians_operate_in_scene", pedestrians_operating,
		"walkers=%d crossers=%d tracked=%d moved=%d" % [
			walker_count_after, crossers_after, pedestrians_after.size(), moved_pedestrians])

	# Plan a continuous Church Hill -> Shockoe Bottom -> Downtown route on the validated graph.
	var drive_pts: Array[Vector2] = []
	var route_a: Dictionary = {}
	var route_b: Dictionary = {}
	var route_total_m := 0.0
	var route_planned := false
	var route_detail := "graph unavailable"
	if graph_loaded:
		route_a = router.compute_route(FOOT_ANCHOR, SHOCKOE_ANCHOR, {"mode": "car", "avoid_freeways": true})
		route_b = router.compute_route(SHOCKOE_ANCHOR, DOWNTOWN_ANCHOR, {"mode": "car", "avoid_freeways": true})
		var a_ok := bool(route_a.get("ok", false))
		var b_ok := bool(route_b.get("ok", false))
		if a_ok and b_ok:
			_append_route_points(drive_pts, route_a.get("points", []))
			_append_route_points(drive_pts, route_b.get("points", []))
			route_total_m = _polyline_length(drive_pts)
			var shockoe_dist := _min_distance_to(drive_pts, SHOCKOE_ANCHOR)
			var ch_dist := _min_distance_to(drive_pts, FOOT_ANCHOR)
			var dt_dist := _min_distance_to(drive_pts, DOWNTOWN_ANCHOR)
			var combined := drive_pts.size() >= 2 and route_total_m >= MIN_ROUTE_M \
				and shockoe_dist <= 120.0 and ch_dist <= 120.0 and dt_dist <= 120.0
			route_planned = combined
			route_detail = "ch_to_sb=%.1fm sb_to_dt=%.1fm total=%.1fm points=%d min_shockoe=%.1fm" % [
				float(route_a.get("total_m", 0.0)), float(route_b.get("total_m", 0.0)),
				route_total_m, drive_pts.size(), shockoe_dist]
		else:
			route_detail = "route_a_ok=%s route_b_ok=%s reasons=%s/%s" % [
				str(a_ok), str(b_ok), str(route_a.get("reason", "")), str(route_b.get("reason", ""))]
	_check("cross_district_route_planned", route_planned, route_detail)

	# 2. Continuous realistic-speed driving with real ground height / collision support.
	var drive_frames := 0
	var dist := 0.0
	var ground_hits := 0
	var ground_misses := 0
	var ground_pct := 0.0
	var over_100 := 0
	var over_250 := 0
	var p50 := 0.0
	var p95 := 0.0
	var p99 := 0.0
	var max_ms := 0.0
	var mem_start_mb := float(OS.get_static_memory_usage()) / 1048576.0
	var mem_peak_mb := mem_start_mb
	var mem_end_mb := mem_start_mb
	var step_m := DRIVE_SPEED_MPS * (1.0 / 60.0) # True ~30 mph per-frame step (NOT compressed)
	if route_planned:
		drive_frames = clampi(int(ceil(route_total_m / step_m)) + 90, 600, 20000)
		var last_y := anchor_y
		var start_pose := _sample_polyline(drive_pts, 0.0, route_total_m)
		for _i in range(WARMUP_FRAMES):
			var sp: Vector2 = start_pose.pos
			var ry: float = driver.road_height(Vector3(sp.x, last_y, sp.y))
			if is_finite(ry):
				last_y = ry
			if driver.body != null:
				(driver.body as Node3D).global_position = Vector3(sp.x, last_y + 0.9, sp.y)
			if stream != null:
				stream.set_focus(Vector3(sp.x, last_y, sp.y))
			await process_frame

		mem_start_mb = float(OS.get_static_memory_usage()) / 1048576.0
		mem_peak_mb = mem_start_mb
		var frame_ms := PackedFloat32Array()
		var last_usec := Time.get_ticks_usec()
		for i in range(drive_frames):
			dist = minf(route_total_m, float(i) * step_m)
			var pose := _sample_polyline(drive_pts, dist, route_total_m)
			var p: Vector2 = pose.pos
			var d: Vector2 = pose.dir
			var ry: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(ry):
				ground_hits += 1
				last_y = lerpf(last_y, ry, 0.4)
			else:
				ground_misses += 1
			if driver.body != null:
				var b := driver.body as Node3D
				b.global_position = Vector3(p.x, last_y + 0.9, p.y)
				b.rotation = Vector3(0.0, atan2(-d.x, -d.y), 0.0)
				if driver.body is CharacterBody3D:
					(driver.body as CharacterBody3D).velocity = Vector3(d.x * DRIVE_SPEED_MPS, 0.0, d.y * DRIVE_SPEED_MPS)
			if stream != null:
				stream.set_focus(Vector3(p.x, last_y, p.y))
			await process_frame
			var now_usec := Time.get_ticks_usec()
			var ms := float(now_usec - last_usec) / 1000.0
			last_usec = now_usec
			frame_ms.append(ms)
			if ms > 100.0:
				over_100 += 1
			if ms > 250.0:
				over_250 += 1
			var cm := float(OS.get_static_memory_usage()) / 1048576.0
			if cm > mem_peak_mb:
				mem_peak_mb = cm
		mem_end_mb = float(OS.get_static_memory_usage()) / 1048576.0
		var sorted := Array(frame_ms)
		sorted.sort()
		p50 = _percentile(sorted, 0.50)
		p95 = _percentile(sorted, 0.95)
		p99 = _percentile(sorted, 0.99)
		max_ms = float(sorted[sorted.size() - 1]) if not sorted.is_empty() else 0.0
		ground_pct = 100.0 * float(ground_hits) / float(maxi(1, ground_hits + ground_misses))
	_check("route_road_support_samples", route_planned and ground_pct >= 98.0,
		"dist_m=%.1f/%.1f hits=%d misses=%d support=%.1f%%" % [dist, route_total_m, ground_hits, ground_misses, ground_pct])
	_check("cross_district_route_trace_completed",
		route_planned and drive_frames > 0 and dist >= route_total_m - 0.5 and route_total_m >= MIN_ROUTE_M,
		"completed_m=%.1f total_m=%.1f frames=%d speed=%.1fm/s mode=kinematic_road_support" % [dist, route_total_m, drive_frames, DRIVE_SPEED_MPS])
	_check("route_trace_frame_times", route_planned and over_250 == 0,
		"p50=%.2f p95=%.2f p99=%.2f max=%.2f >100=%d >250=%d" % [p50, p95, p99, max_ms, over_100, over_250])

	# 3. On-foot placement and vehicle re-entry handoff smoke check (not input-driven walking).
	var walk_ok := false
	var reenter_ok := false
	if driver.get("walker") != null:
		var car_pos: Vector3 = (driver.body as Node3D).global_position
		var exit_pos := car_pos + Vector3(2.5, 0.0, 0.0)
		var ey: float = driver.road_height(exit_pos)
		if is_finite(ey):
			exit_pos.y = ey
		driver.on_foot = true
		var walker: Node3D = driver.walker
		if walker.has_method("step_out"):
			walker.step_out(exit_pos, 0.0)
		else:
			walker.global_position = exit_pos
		for _w in range(12):
			await process_frame
		walk_ok = bool(driver.on_foot) and is_finite(walker.global_position.y) and walker.global_position.y > -50.0
		if driver.has_method("seat_driver"):
			driver.seat_driver()
		else:
			driver.on_foot = false
		await process_frame
		reenter_ok = not bool(driver.on_foot)
	_check("on_foot_handoff_smoke", walk_ok and reenter_ok, "walk_ok=%s reenter_ok=%s" % [str(walk_ok), str(reenter_ok)])

	# 4. Multi-district GPS routing (computed above on the validated graph).
	_check("gps_multi_district_routing", route_planned, route_detail)

	# 5. Cell-load road-height probes at teleport targets using validated cooked road coordinates.
	var sb_tp := Vector3(-553.4, 10.0, -652.8)
	if FileAccess.file_exists(CONFIG_PATH):
		var cp: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if cp is Dictionary:
			for r in cp.get("routes", []):
				if String(r.get("id", "")) == "sb_main_wb":
					var wps: Array = r.get("waypoints_xz", [])
					if not wps.is_empty():
						sb_tp = Vector3(float(wps[0][0]), 10.0, float(wps[0][1]))
	var tp_targets := [
		["shockoe_bottom", sb_tp],
		["church_hill", Vector3(FOOT_ANCHOR.x, 25.5, FOOT_ANCHOR.y)],
	]
	var tp_all_ok := true
	var tp_notes: Array[String] = []
	for tp in tp_targets:
		var tname: String = tp[0]
		var tpos: Vector3 = tp[1]
		var t0 := Time.get_ticks_usec()
		if has_critical:
			stream.load_now_critical(tpos)
		elif stream != null:
			stream.load_now(tpos)
		await physics_frame
		await physics_frame
		var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0
		var ty: float = driver.road_height(tpos)
		var ok := is_finite(ty) and ty > -50.0
		if not ok:
			tp_all_ok = false
		tp_notes.append("%s:%.0fms(y=%.1f)" % [tname, elapsed_ms, ty if is_finite(ty) else -999.0])
	_check("teleport_cell_load_road_heights", tp_all_ok, ", ".join(tp_notes))

	# 6. Outer-boundary samples on the expanded 39.4 km2 circle street network.
	var boundary_ok := true
	var boundary_notes: Array[String] = []
	for sample in BOUNDARY_SAMPLES:
		var sname: String = sample[0]
		var sx := float(sample[1])
		var sz := float(sample[2])
		var svec := Vector3(sx, 25.0, sz)
		var rh := -INF
		var th := -INF
		# Streamed road/terrain cells attach over several passes; wait for the
		# support ray with a bounded timeout so fixed-step headless runs and
		# windowed runs both measure the loaded generation deterministically.
		for _attempt in range(120):
			if stream != null:
				stream.set_focus(svec)
				if has_critical:
					stream.load_now_critical(svec)
				elif stream.has_method("load_now"):
					stream.load_now(svec)
			await physics_frame
			await process_frame
			rh = driver.road_height(Vector3(sx, 25.0, sz))
			th = driver.road_ray_height(Vector3(sx, 150.0, sz), Vector3(sx, -50.0, sz), driver.SUPPORT_MASK)
			if is_finite(rh) and rh > -50.0 and is_finite(th) and th > -50.0:
				break
		var ok := is_finite(rh) and rh > -50.0 and is_finite(th) and th > -50.0
		if not ok:
			boundary_ok = false
		boundary_notes.append("%s:road=%s/support=%s" % [
			sname, ("%.1f" % rh) if is_finite(rh) else "MISS", ("%.1f" % th) if is_finite(th) else "MISS"])
	_check("expanded_boundary_samples_supported", boundary_ok, ", ".join(boundary_notes))

	var passed := checks.size() - failed
	var report := {
		"rc_branch": "rc/the-pilot-20261230",
		"base_commit": "91e0fa2",
		"generated_at": Time.get_datetime_string_from_system(),
		"scene_path": scene_path,
		"scene_sha256": scene_sha256,
		"scene_generation": scene_generation,
		"scene_manifest_sha256": scene_manifest,
		"gps_generation_hash": str(graph_dict.get("generation_hash", "")),
		"traffic_source_generation_hash": cfg_hash,
		"map_extent_xz": [extent.position.x, extent.position.y, extent.size.x, extent.size.y],
		"map_area_km2": snappedf(extent.size.x * extent.size.y / 1000000.0, 0.1),
		"network_nodes": node_count,
		"network_edges": edge_count,
		"neighborhood_tiles": tile_count,
		"deferred_init_frames": int(ready_info.frames),
		"deferred_init_signal": bool(ready_info.signal),
		"traffic_operational": {
			"visible_after": visible_after,
			"moved_vehicles": moved_vehicles,
			"total_vehicles": int(traffic_status_after.get("total_vehicles", 0)),
			"total_respawns": int(traffic_status_after.get("total_respawns", 0)),
			"runtime_generation_verified": traffic_runtime_gen,
		},
		"pedestrians_operational": {
			"walkers": walker_count_after,
			"crossers": crossers_after,
			"tracked": pedestrians_after.size(),
			"moved": moved_pedestrians,
		},
		"drive_route": {
			"mode": "kinematic_road_support",
			"from": "church_hill",
			"via": "shockoe_bottom",
			"to": "downtown",
			"ch_to_sb_m": snappedf(float(route_a.get("total_m", 0.0)), 0.1),
			"sb_to_dt_m": snappedf(float(route_b.get("total_m", 0.0)), 0.1),
			"total_m": snappedf(route_total_m, 0.1),
			"completed_m": snappedf(dist, 0.1),
			"frames": drive_frames,
			"points": drive_pts.size(),
		},
		"adapter": RenderingServer.get_video_adapter_name(),
		"resolution": "1280x720",
		"drive_distance_m": snappedf(dist, 0.1),
		"drive_frames": drive_frames,
		"ground_support_pct": snappedf(ground_pct, 0.1),
		"p50_ms": snappedf(p50, 0.01),
		"p95_ms": snappedf(p95, 0.01),
		"p99_ms": snappedf(p99, 0.01),
		"max_ms": snappedf(max_ms, 0.01),
		"frames_over_100ms": over_100,
		"frames_over_250ms": over_250,
		"mem_start_mb": snappedf(mem_start_mb, 0.1),
		"mem_peak_mb": snappedf(mem_peak_mb, 0.1),
		"mem_end_mb": snappedf(mem_end_mb, 0.1),
		"mem_delta_mb": snappedf(mem_peak_mb - mem_start_mb, 0.1),
		"passed": passed,
		"failed": failed,
		"total": checks.size(),
		"checks": checks,
	}
	var report_path := OS.get_environment("RVA_RC_REPORT")
	if report_path.is_empty():
		report_path = "user://rc_verification/pilot_rc_report.json"
	var out_dir := ProjectSettings.globalize_path(report_path.get_base_dir())
	DirAccess.make_dir_recursive_absolute(out_dir)
	print("RC_REPORT ", report_path)
	var f := FileAccess.open(report_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("RC_SUMMARY passed=%d failed=%d total=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f >250=%d mem_d=%.1fMB dist=%.1f/%.1f" % [
		passed, failed, checks.size(), p50, p95, p99, max_ms, over_250, mem_peak_mb - mem_start_mb, dist, route_total_m
	])
	quit(0 if failed == 0 else 1)
