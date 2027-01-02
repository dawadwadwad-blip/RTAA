extends SceneTree
## Continuous drive + walk verification through the pilot corridor in the
## real cooked city, in daylight and at night, using production controls
## (Input actions for the truck; on-foot driver physics for Wilson).
## Writes reports/signage_pilot/corridor_verification.json.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const KIT_DIR := "res://assets/richmond_street_signage/"
const OUT_DEFAULT := "res://../../reports/signage_pilot/corridor_verification.json"
const DAY_HOUR := 13.5
const NIGHT_HOUR := 22.5
const DRIVE_SPEED_LIMIT := 15.5
const DRIVE_START_SPEED := 6.0

# Verified East Main Street centerline from Shockoe Bottom (N18/N19) through
# N20, N21, N22, N23 to N24.
const DRIVE_ROUTE := [
	[-540.4, -169.9], [-485.6, -125.9], [-466.4, -110.7], [-461.5, -106.8],
	[-447.3, -95.3], [-421.2, -74.3], [-382.6, -43.3], [-310.0, 14.9],
	[-303.3, 20.3], [-297.2, 25.2], [-243.6, 67.5], [-230.9, 77.8],
	[-224.1, 83.3], [-218.5, 87.8], [-192.3, 109.0], [-161.7, 133.9],
	[-146.5, 146.1], [-71.5, 206.3], [-67.1, 209.8], [-61.1, 214.6],
	[1.2, 264.6], [5.8, 268.3], [6.9, 269.1], [12.1, 273.1],
	[17.5, 277.7], [19.4, 279.2], [21.5, 280.9], [46.7, 301.9],
	[90.1, 337.5],
]

# East Franklin Street north-west sidewalk from N22 to N23, 5.0 m left of
# the verified centerline (passes the N22 and N23 street assemblies).
const WALK_ROUTE := [
	[-151.23, -6.05], [-146.03, -1.90], [-72.64, 57.09], [-66.85, 61.78],
]

var world: Node
var driver: Node
var stream: Node
var signage: Node
var day_night: Node
var all_sign_xz: Array[Vector2] = []
var quick := false
var phases: Array[String] = ["drive_day", "drive_night", "walk_day", "walk_night"]


func _initialize() -> void:
	_run.call_deferred()


func _load_sign_positions() -> void:
	var files: Array[String] = [KIT_DIR + "pilot_placements_corrected.json"]
	var idx_path := KIT_DIR + "expansion/index.json"
	if FileAccess.file_exists(idx_path):
		var idx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(idx_path))
		for c: Dictionary in idx.get("chunks", []):
			files.append(KIT_DIR + "expansion/" + str(c.file))
	for path: String in files:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for group: String in ["street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"]:
			for item: Dictionary in data.get(group, []):
				all_sign_xz.append(Vector2(float(item.pos_xz[0]), float(item.pos_xz[1])))


func _release_all() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _set_steer(steer: float) -> void:
	if steer > 0.02:
		Input.action_press("right", clampf(steer, 0.0, 1.0))
		Input.action_release("left")
	elif steer < -0.02:
		Input.action_press("left", clampf(-steer, 0.0, 1.0))
		Input.action_release("right")
	else:
		Input.action_release("left")
		Input.action_release("right")


func _road_curve() -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for xz: Array in DRIVE_ROUTE:
		curve.add_point(Vector3(float(xz[0]), 0.0, float(xz[1])))
	return curve


func _corner_speed_limit(curve: Curve3D, length: float, offset: float, direction: float) -> float:
	var limit := DRIVE_SPEED_LIMIT
	var decel := 3.2
	var speed := absf(float(driver.speed))
	var horizon := maxf(20.0, speed * speed / (2.0 * decel) + speed * 0.9)
	var d := 4.0
	while d < horizon:
		var a := curve.sample_baked(fposmod(offset + direction * d, length))
		var b := curve.sample_baked(fposmod(offset + direction * (d + 4.0), length))
		var c := curve.sample_baked(fposmod(offset + direction * (d + 9.0), length))
		var incoming := Vector2(b.x - a.x, b.z - a.z)
		var outgoing := Vector2(c.x - b.x, c.z - b.z)
		if incoming.length() > 0.05 and outgoing.length() > 0.05:
			var angle := absf(incoming.angle_to(outgoing))
			var corner_speed := limit
			if angle > 0.9:
				corner_speed = minf(limit, 7.5)
			elif angle > 0.45:
				corner_speed = minf(limit, 9.0)
			elif angle > 0.25:
				corner_speed = minf(limit, 12.0)
			if corner_speed < limit:
				var entry := maxf(0.0, d - 2.0)
				limit = minf(limit, sqrt(corner_speed * corner_speed + 2.0 * decel * entry))
		d += 4.0
	return limit


func _drive_tick(curve: Curve3D, length: float, offset: float) -> void:
	var at: Vector3 = driver.body.position
	var speed := absf(float(driver.speed))
	var lookahead := clampf(5.0 + speed * 0.5, 5.0, 15.0)
	var target := curve.sample_baked(fposmod(offset + lookahead, length))
	var delta := target - at
	var desired := atan2(delta.x, delta.z)
	var error := wrapf(desired - float(driver.yaw), -PI, PI)
	var flat := maxf(2.0, Vector2(delta.x, delta.z).length())
	var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / maxf(5.5, flat))
	_set_steer(clampf(-wheel / 0.46, -1.0, 1.0))
	var goal := _corner_speed_limit(curve, length, offset, 1.0)
	if float(driver.speed) < goal - 0.4:
		Input.action_press("gas", 1.0)
		Input.action_release("brake")
	elif float(driver.speed) > goal + 0.5:
		Input.action_press("brake", 1.0)
		Input.action_release("gas")
	else:
		Input.action_release("gas")
		Input.action_release("brake")


func _unique_signs_within(positions: Array[Vector3], radius: float, seen: Dictionary) -> int:
	var at: Vector3 = positions.back()
	for i in range(all_sign_xz.size()):
		if seen.has(i):
			continue
		if Vector2(at.x, at.z).distance_to(all_sign_xz[i]) <= radius:
			seen[i] = true
	return seen.size()


func _wait_ready() -> bool:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	if not bool(driver.get("initialized")):
		return false
	for _w in range(1200):
		await process_frame
		if driver.day_night != null and driver.get("signage_runtime") != null and not bool(driver.get("session_locked")):
			break
	day_night = driver.get("day_night")
	signage = driver.get("signage_runtime")
	return day_night != null and signage != null


func _settle_stream(max_ticks: int = 1200) -> int:
	var stable := 0
	var last_count: int = stream.loaded_paths().size()
	for tick in range(max_ticks):
		await physics_frame
		var count: int = stream.loaded_paths().size()
		var busy: bool = stream.pending_count() > 0 or (stream.has_method("is_streaming") and stream.is_streaming())
		if not busy and count == last_count:
			stable += 1
			if stable >= 30:
				return tick
		else:
			stable = 0
		last_count = count
	return max_ticks


func _place_truck_at_route_start(curve: Curve3D) -> Dictionary:
	var p := curve.sample_baked(0.0)
	var ahead := curve.sample_baked(4.0)
	var dir := (ahead - p).normalized()
	# Ensure road collision around the start is streamed before sampling height.
	stream.set_focus(Vector3(p.x, 30.0, p.z))
	stream.load_now_critical(Vector3(p.x, 30.0, p.z))
	var gy := NAN
	for _i in range(120):
		await physics_frame
		gy = float(driver.road_height(Vector3(p.x, 0.0, p.z)))
		if is_finite(gy):
			break
	if not is_finite(gy):
		return {"x": p.x, "z": p.z, "ground_y": 0.0, "on_floor": false, "y": 0.0}
	if driver.on_foot:
		driver.on_foot = false
	driver.walker.step_in()
	driver.speed = 0.0
	driver.yaw = atan2(dir.x, dir.z)
	driver.body.global_position = Vector3(p.x, gy + 0.08, p.z)
	driver.body.rotation.y = float(driver.yaw)
	driver.body.velocity = Vector3.ZERO
	Input.action_release("gas")
	Input.action_release("brake")
	Input.action_release("left")
	Input.action_release("right")
	var on_floor := false
	for _i in range(180):
		await physics_frame
		if bool(driver.body.is_on_floor()):
			on_floor = true
			break
	return {"x": p.x, "z": p.z, "ground_y": gy, "on_floor": on_floor, "y": float(driver.body.position.y)}


func _run_drive(label: String, hour: float) -> Dictionary:
	day_night.set_time(hour, true)
	_release_all()
	var curve := _road_curve()
	var length := curve.get_baked_length()
	var quick_len := minf(length, 200.0)
	var target_len := quick_len if quick else length - 8.0
	var start_info: Dictionary = await _place_truck_at_route_start(curve)
	stream.set_focus(driver.body.global_position)
	var settle_ticks := await _settle_stream()
	var start_us := Time.get_ticks_usec()
	var last_offset := 0.0
	var travel := 0.0
	var previous: Vector3 = driver.body.position
	var last_position: Vector3 = previous
	var held := 0
	var frames := 0
	var failures: Array[String] = []
	var seen: Dictionary = {}
	var sample_min_sign_m := INF
	var min_speed := INF
	var max_speed := 0.0
	var max_pending := 0
	var pilot_loaded_during := false
	var night_factor_min := 1.0
	var night_factor_max := 0.0
	var sample: Array = []
	var max_frames := 9000 if not quick else 1500
	Input.action_press("gas", 1.0)
	while travel < target_len and frames < max_frames and failures.is_empty():
		var at3: Vector3 = driver.body.position
		var at := Vector3(at3.x, 0.0, at3.z)
		var offset: float = curve.get_closest_offset(at)
		var change := offset - last_offset
		if change < -length * 0.5:
			change += length
		if change > length * 0.5:
			change -= length
		if frames > 2:
			travel += change
		last_offset = offset
		var spd := absf(float(driver.speed))
		max_speed = maxf(max_speed, spd)
		if frames > 30:
			min_speed = minf(min_speed, spd)
		_drive_tick(curve, length, offset)
		await physics_frame
		frames += 1
		var now_at: Vector3 = driver.body.position
		if not now_at.is_finite() or now_at.y < -10.0:
			failures.append("truck_fell_through_world")
		if now_at.distance_to(previous) < 0.002 and absf(float(driver.speed)) < 0.15:
			held += 1
			if held > 360:
				failures.append("truck_stuck_at_%.1f_%.1f" % [now_at.x, now_at.z])
		else:
			held = 0
		previous = now_at
		last_position = now_at
		_sample_min_sign(now_at, sample_min_sign_m)
		if sample_min_sign_m == INF:
			pass
		var dsign := _nearest_sign_distance(now_at)
		sample_min_sign_m = minf(sample_min_sign_m, dsign)
		_unique_signs_within([now_at], 28.0, seen)
		var st: Dictionary = signage.debug_state()
		if st.loaded_chunks.has("pilot_corridor"):
			pilot_loaded_during = true
		max_pending = maxi(max_pending, int(stream.pending_count()))
		var nf := float(st.night_factor)
		night_factor_min = minf(night_factor_min, nf)
		night_factor_max = maxf(night_factor_max, nf)
		if frames % 120 == 0:
			sample.append({"t": snappedf(float(Time.get_ticks_usec() - start_us) / 1e6, 1),
				"x": snappedf(now_at.x, 1), "z": snappedf(now_at.z, 1), "speed": snappedf(spd, 1),
				"signs_seen": seen.size(), "chunks": st.loaded_chunk_count})
	_release_all()
	# Brake to stop.
	for _b in range(90):
		Input.action_press("brake", 1.0)
		await physics_frame
	Input.action_release("brake")
	var expected_night := 1.0 if hour >= 20.0 else 0.0
	if not bool(start_info.on_floor):
		failures.append("truck_not_supported_at_start")
	if absf(night_factor_max - expected_night) > 0.02:
		failures.append("night_factor_not_applied_expected_%.1f_got_%.2f" % [expected_night, night_factor_max])
	if not pilot_loaded_during:
		failures.append("pilot_corridor_chunk_never_loaded")
	if seen.is_empty():
		failures.append("no_signage_encountered")
	var result := {
		"label": label, "mode": "drive", "hour": hour,
		"route_length_m": snappedf(length, 0.1), "target_distance_m": snappedf(target_len, 0.1),
		"distance_m": snappedf(travel, 0.1), "ticks": frames,
		"wall_seconds": snappedf(float(Time.get_ticks_usec() - start_us) / 1e6, 1),
		"max_speed_mps": snappedf(max_speed, 0.1), "min_moving_speed_mps": snappedf(min_speed, 0.1),
		"start": start_info, "settle_ticks": settle_ticks,
		"signs_passed_within_28m": seen.size(), "nearest_sign_distance_m": snappedf(sample_min_sign_m, 1),
		"pilot_chunk_loaded": pilot_loaded_during, "max_stream_pending": max_pending,
		"night_factor_min": snappedf(night_factor_min, 0.01), "night_factor_max": snappedf(night_factor_max, 0.01),
		"final_chunks": signage.debug_state().loaded_chunks,
		"samples": sample, "failures": failures, "passed": failures.is_empty(),
	}
	print("CORRIDOR_DRIVE ", JSON.stringify({"label": label, "distance_m": result.distance_m, "signs": seen.size(),
		"nearest_m": result.nearest_sign_distance_m, "night": result.night_factor_max, "passed": result.passed,
		"failures": failures}))
	return result


func _nearest_sign_distance(at: Vector3) -> float:
	var best := INF
	var p := Vector2(at.x, at.z)
	for s: Vector2 in all_sign_xz:
		best = minf(best, p.distance_to(s))
	return best


func _sample_min_sign(_at: Vector3, _current: float) -> void:
	pass


func _run_walk(label: String, hour: float) -> Dictionary:
	day_night.set_time(hour, true)
	_release_all()
	var route: Array[Vector2] = []
	for xz: Array in WALK_ROUTE:
		route.append(Vector2(float(xz[0]), float(xz[1])))
	if quick:
		route = [route[0], route[1]]
	var start := route[0]
	# Make sure the sidewalk cells and buildings are loaded before stepping out.
	var probe_pos := Vector3(start.x, 0.0, start.y)
	stream.set_focus(Vector3(start.x, 30.0, start.y))
	stream.load_now_critical(Vector3(start.x, 30.0, start.y))
	for _i in range(30):
		await physics_frame
	var gy: float = float(driver.road_height(Vector3(start.x, 0.0, start.y)))
	var start_y := gy if is_finite(gy) else 30.0
	# Prefer raycast to any walkable surface (sidewalk layer included).
	var space: PhysicsDirectSpaceState3D = driver.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(start.x, 300.0, start.y), Vector3(start.x, -100.0, start.y), 0xFFFFFFFF)
	q.hit_back_faces = true
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		start_y = float(hit.position.y)
	var heading := route[1] - route[0]
	driver.on_foot = true
	driver.walker.step_out(Vector3(start.x, start_y + 0.05, start.y), atan2(heading.x, heading.y))
	driver.walk_yaw = atan2(heading.x, heading.y)
	for _i in range(20):
		await physics_frame
	var settle_ticks := await _settle_stream(240)
	await physics_frame
	var start_us := Time.get_ticks_usec()
	var waypoint := 1
	var frames := 0
	var failures: Array[String] = []
	var seen: Dictionary = {}
	var max_pending := 0
	var min_sign := INF
	var held := 0
	var max_held := 0
	var previous: Vector3 = driver.walker.global_position
	var pilot_loaded_during := false
	var night_min := 1.0
	var night_max := 0.0
	var total_distance := 0.0
	var samples: Array = []
	Input.action_press("gas", 1.0)
	var max_frames := 4800 if not quick else 1600
	while waypoint < route.size() and frames < max_frames and failures.is_empty():
		var pos: Vector3 = driver.walker.global_position
		var target := route[waypoint]
		var delta := Vector3(target.x - pos.x, 0.0, target.y - pos.z)
		var dist := delta.length()
		if dist < 0.75:
			waypoint += 1
			if waypoint >= route.size():
				break
			continue
		# Face the current waypoint; production on-foot walk uses gas/brake + walk_yaw.
		driver.walk_yaw = atan2(delta.x, delta.z)
		stream.set_focus(Vector3(pos.x, pos.y + 1.0, pos.z))
		await physics_frame
		frames += 1
		var now_pos: Vector3 = driver.walker.global_position
		if not now_pos.is_finite() or now_pos.y < -10.0:
			failures.append("walker_fell_through_world")
		var moved := Vector2(now_pos.x - previous.x, now_pos.z - previous.z).length()
		total_distance += moved
		if moved < 0.004:
			held += 1
			max_held = maxi(max_held, held)
			if held > 150:
				failures.append("walker_stuck_at_%.1f_%.1f" % [now_pos.x, now_pos.z])
		else:
			held = 0
		previous = now_pos
		min_sign = minf(min_sign, _nearest_sign_distance(now_pos))
		_unique_signs_within([now_pos], 20.0, seen)
		var st: Dictionary = signage.debug_state()
		if st.loaded_chunks.has("pilot_corridor"):
			pilot_loaded_during = true
		max_pending = maxi(max_pending, int(stream.pending_count()))
		night_min = minf(night_min, float(st.night_factor))
		night_max = maxf(night_max, float(st.night_factor))
		if frames % 120 == 0:
			samples.append({"t": snappedf(float(Time.get_ticks_usec() - start_us) / 1e6, 1),
				"x": snappedf(now_pos.x, 1), "z": snappedf(now_pos.z, 1),
				"waypoint": waypoint, "signs_seen": seen.size()})
	Input.action_release("gas")
	for _b in range(40):
		await physics_frame
	var expected_night := 1.0 if hour >= 20.0 else 0.0
	if waypoint < route.size():
		failures.append("did_not_reach_walk_route_end_waypoint_%d" % waypoint)
	if absf(night_max - expected_night) > 0.02:
		failures.append("night_factor_not_applied_expected_%.1f_got_%.2f" % [expected_night, night_max])
	if not pilot_loaded_during:
		failures.append("pilot_corridor_chunk_never_loaded")
	if seen.is_empty():
		failures.append("no_signage_encountered")
	var end_pos: Vector3 = driver.walker.global_position
	var result := {
		"label": label, "mode": "walk", "hour": hour,
		"route_length_m": snappedf(_route_length(route), 0.1),
		"distance_walked_m": snappedf(total_distance, 0.1), "ticks": frames,
		"wall_seconds": snappedf(float(Time.get_ticks_usec() - start_us) / 1e6, 1),
		"waypoints_reached": waypoint, "waypoints_total": route.size(),
		"start": [snappedf(start.x, 2), snappedf(start_y, 2), snappedf(start.y, 2)],
		"end": [snappedf(end_pos.x, 2), snappedf(end_pos.y, 2), snappedf(end_pos.z, 2)],
		"settle_ticks": settle_ticks,
		"signs_passed_within_20m": seen.size(), "nearest_sign_distance_m": snappedf(min_sign, 1),
		"pilot_chunk_loaded": pilot_loaded_during, "max_stream_pending": max_pending,
		"max_stuck_ticks": max_held,
		"night_factor_min": snappedf(night_min, 0.01), "night_factor_max": snappedf(night_max, 0.01),
		"final_chunks": signage.debug_state().loaded_chunks,
		"samples": samples, "failures": failures, "passed": failures.is_empty(),
	}
	print("CORRIDOR_WALK ", JSON.stringify({"label": label, "distance_m": result.distance_walked_m, "waypoints": waypoint,
		"signs": seen.size(), "nearest_m": result.nearest_sign_distance_m, "night": result.night_factor_max,
		"passed": result.passed, "failures": failures}))
	return result


func _route_length(route: Array[Vector2]) -> float:
	var total := 0.0
	for i in range(route.size() - 1):
		total += route[i].distance_to(route[i + 1])
	return total


func _run() -> void:
	quick = OS.get_environment("RVA_CORRIDOR_QUICK") == "1"
	var phase_env := OS.get_environment("RVA_CORRIDOR_PHASES")
	if not phase_env.is_empty():
		phases = []
		for p in phase_env.split(",", false):
			phases.append(p.strip_edges())
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_load_sign_positions()
	if not await _wait_ready():
		push_error("FreeDrive or signage runtime did not initialize")
		quit(2)
		return
	var results := []
	for phase in phases:
		if phase == "drive_day":
			results.append(await _run_drive("drive_day", DAY_HOUR))
		elif phase == "drive_night":
			results.append(await _run_drive("drive_night", NIGHT_HOUR))
		elif phase == "walk_day":
			results.append(await _run_walk("walk_day", DAY_HOUR))
		elif phase == "walk_night":
			results.append(await _run_walk("walk_night", NIGHT_HOUR))
	var all_pass := true
	for r: Dictionary in results:
		if not bool(r.passed):
			all_pass = false
	var report := {
		"schema": "rva-signage-corridor-verification/1",
		"quick": quick, "phases": phase_env,
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"drive_route_points": DRIVE_ROUTE, "walk_route_points": WALK_ROUTE,
		"results": results, "passed": all_pass,
	}
	var out_path := OS.get_environment("RVA_CORRIDOR_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path(OUT_DEFAULT)
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("CORRIDOR_DONE passed=", all_pass)
	quit(0 if all_pass else 1)
