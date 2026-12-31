extends SceneTree
## Deterministic continuous-drive acceptance clip on the real Free Drive circuit.
## Records via Godot Movie Maker (run with --fixed-fps 30|60 --write-movie ...) while
## driving the same 900 m benchmark circuit at a capped target speed (30 or 60 mph).
## Writes per-frame telemetry CSV and a JSON summary; fails on collision/fall-through
## or stuck-vehicle conditions.
## Environment:
##   RVA_ACCEPT_SPEED_MPH=30|60
##   RVA_ACCEPT_OUT=<existing directory>
##   RVA_ACCEPT_PREFIX=<file prefix>
##   RVA_ACCEPT_DISTANCE_M=900 (optional)
##   RVA_ACCEPT_MAX_FRAMES=6000 (optional)

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CHUNK_STEP := 252.0
const CHUNK_X0 := -1377.8059
const CHUNK_Z0 := -938.60925
const HEADER := "frame,elapsed_ms,frame_ms,x_m,z_m,y_m,speed_mph,resident,pending_visual,draw_calls,primitives,memory_mb,event"

var out_dir := ""
var prefix := "accept"
var speed_limit := 26.8224
var target_m := 900.0
var max_frames := 6000
var world: Node3D
var driver: Node
var stream: Node
var ready_flag := false
var frame_times := PackedFloat64Array()
var rows := PackedStringArray([HEADER])
var attaches: Array[Dictionary] = []
var boundaries: Array[String] = []
var failures: Array[String] = []
var previous_frame_us := 0
var scenario_start_us := 0
var event_label := "start"
var held := 0


func _on_ready() -> void:
	ready_flag = true


func _initialize() -> void:
	run.call_deferred()


func _on_attached(path: String, kind: String, elapsed_us: int) -> void:
	attaches.append({
		"frame": frame_times.size(),
		"elapsed_ms": snappedf(float(Time.get_ticks_usec() - scenario_start_us) / 1000.0, 0.1),
		"kind": kind,
		"path": path,
		"attach_ms": snappedf(float(elapsed_us) / 1000.0, 0.001),
	})


func _release_drive() -> void:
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


func _circuit() -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for xz: Array in driver.network.circuit_xz:
		curve.add_point(Vector3(float(xz[0]), 0.0, float(xz[1])))
	return curve


func _corner_speed_limit(curve: Curve3D, length: float, offset: float, direction: float) -> float:
	var limit := speed_limit
	var decel := 3.2
	var speed := absf(float(driver.speed))
	var horizon := maxf(26.0, speed * speed / (2.0 * decel) + speed * 0.9)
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
				corner_speed = minf(limit, 9.5)
			elif angle > 0.25:
				corner_speed = minf(limit, 14.0)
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


func _cell_key(at: Vector3) -> Vector2i:
	return Vector2i(floori((at.x - CHUNK_X0) / CHUNK_STEP), floori((at.z - CHUNK_Z0) / CHUNK_STEP))


func _step_check(previous: Vector3, held_ticks: int) -> Dictionary:
	var at: Vector3 = driver.body.position
	var ok := true
	var message := ""
	if not at.is_finite() or at.y < -10.0:
		ok = false
		message = "fell through the world at " + str(at)
	elif not is_finite(float(driver.road_height(at))):
		ok = false
		message = "no road collision under truck at " + str(at)
	var new_held := held_ticks
	if at.distance_to(previous) < 0.001:
		new_held += 1
	else:
		new_held = 0
	if new_held > 240 and ok:
		ok = false
		message = "truck stuck at " + str(at) + " on " + str(driver.last_road) + ": " + str(driver.boundary_message)
	return {"ok": ok, "message": message, "held": new_held}


func run() -> void:
	out_dir = OS.get_environment("RVA_ACCEPT_OUT")
	prefix = OS.get_environment("RVA_ACCEPT_PREFIX")
	if prefix.is_empty():
		prefix = "accept"
	if out_dir.is_empty() or not DirAccess.dir_exists_absolute(out_dir):
		push_error("Set RVA_ACCEPT_OUT to an existing directory.")
		quit(1)
		return
	var speed_mph := OS.get_environment("RVA_ACCEPT_SPEED_MPH").to_float()
	if speed_mph <= 0.0:
		speed_mph = 60.0
	speed_limit = speed_mph / 2.23694
	var dist_env := OS.get_environment("RVA_ACCEPT_DISTANCE_M")
	if dist_env.is_valid_float() and dist_env.to_float() > 0.0:
		target_m = dist_env.to_float()
	var max_env := OS.get_environment("RVA_ACCEPT_MAX_FRAMES")
	if max_env.is_valid_int() and max_env.to_int() > 0:
		max_frames = max_env.to_int()
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	Engine.max_fps = 60
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var scene := load(SCENE) as PackedScene
	if scene == null:
		push_error("Could not load " + SCENE)
		quit(1)
		return
	world = scene.instantiate() as Node3D
	stream = world.get_node("GISLayers")
	driver = world.get_node("FreeDrive")
	driver.session_ready.connect(_on_ready, CONNECT_ONE_SHOT)
	root.add_child(world)
	var waited := 0
	while not ready_flag and waited < 1200:
		await process_frame
		waited += 1
	if not driver.initialized or not ready_flag:
		push_error("Free Drive did not initialize.")
		quit(1)
		return
	# Drain startup streaming before driving starts.
	var stable := 0
	var last_count: int = stream.loaded_paths().size()
	for _tick: int in range(1200):
		await physics_frame
		var count: int = stream.loaded_paths().size()
		var busy: bool = stream.pending_count() > 0 or (stream.has_method("is_streaming") and stream.is_streaming())
		if not busy and count == last_count:
			stable += 1
			if stable >= 30:
				break
		else:
			stable = 0
		last_count = count
	_release_drive()
	await driver.reset_spawn()
	for _tick: int in range(20):
		await physics_frame
	var curve := _circuit()
	var length := curve.get_baked_length()
	var begin := Vector3(driver.body.position.x, 0.0, driver.body.position.z)
	var start_offset: float = curve.get_closest_offset(begin)
	var last_offset := start_offset
	var previous: Vector3 = driver.body.position
	var last_position: Vector3 = driver.body.position
	var seen_boundaries := {}
	_note_boundary(previous, seen_boundaries)
	stream.cell_attached.connect(_on_attached)
	scenario_start_us = Time.get_ticks_usec()
	previous_frame_us = scenario_start_us
	var travel := 0.0
	var max_speed := 0.0
	var fast_m := 0.0
	event_label = "drive"
	rows = PackedStringArray([HEADER])
	frame_times.clear()
	var ok := true
	var frame_index := 0
	while travel < target_m and ok and frame_index < max_frames:
		var at3: Vector3 = driver.body.position
		var at := Vector3(at3.x, 0.0, at3.z)
		var offset: float = curve.get_closest_offset(at)
		var change := offset - last_offset
		if change < -length * 0.5:
			change += length
		if change > length * 0.5:
			change -= length
		travel += change
		last_offset = offset
		var speed := absf(float(driver.speed))
		max_speed = maxf(max_speed, speed)
		if speed >= speed_limit * 0.95:
			fast_m += absf(change)
		var new_boundary := _note_boundary(at3, seen_boundaries)
		_drive_tick(curve, length, offset)
		await process_frame
		frame_index += 1
		var now := Time.get_ticks_usec()
		var ms := float(now - previous_frame_us) / 1000.0
		previous_frame_us = now
		frame_times.append(ms)
		var check := _step_check(last_position, held)
		held = int(check.held)
		last_position = driver.body.position
		if not check.ok:
			failures.append(check.message)
			ok = false
		var resident: int = stream.loaded_paths().size()
		var visual_pending: int = stream.pending_visual_jobs() if stream.has_method("pending_visual_jobs") else 0
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var primitives := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var ev := "boundary" if new_boundary else event_label
		rows.append("%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%d,%d,%d,%d,%.2f,%s" % [
			frame_index, float(now - scenario_start_us) / 1000.0, ms,
			driver.body.position.x, driver.body.position.z, driver.body.position.y,
			absf(float(driver.speed)) * 2.23694, resident, visual_pending, draws, primitives,
			float(OS.get_static_memory_usage()) / 1e6, ev])
	_release_drive()
	stream.cell_attached.disconnect(_on_attached)
	event_label = "done"
	var trace := FileAccess.open(out_dir.path_join(prefix + "_telemetry.csv"), FileAccess.WRITE)
	if trace != null:
		trace.store_string("\n".join(rows) + "\n")
		trace.close()
	var sorted := frame_times.duplicate()
	sorted.sort()
	var result := {
		"prefix": prefix,
		"target_speed_mph": speed_mph,
		"target_distance_m": target_m,
		"frames": frame_index,
		"distance_m": snappedf(travel, 0.01),
		"max_speed_mph": snappedf(max_speed * 2.23694, 0.1),
		"distance_at_target_speed_m": snappedf(fast_m, 0.01),
		"chunk_boundaries_crossed": seen_boundaries.size(),
		"attached_cells": attaches.size(),
		"building_attaches": attaches.filter(func(a: Dictionary) -> bool: return str(a.kind) in ["buildings", "landmark", "corner"]),
		"frame_ms_p50": snappedf(float(sorted[int(sorted.size() * 0.5)]) if not sorted.is_empty() else 0.0, 0.01),
		"frame_ms_p95": snappedf(float(sorted[int(sorted.size() * 0.95)]) if not sorted.is_empty() else 0.0, 0.01),
		"frame_ms_max": snappedf(float(sorted[sorted.size() - 1]) if not sorted.is_empty() else 0.0, 0.01),
		"failures": failures.duplicate(),
		"passed": ok and travel >= target_m - 1.0 and failures.is_empty(),
	}
	var jf := FileAccess.open(out_dir.path_join(prefix + "_summary.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(result, "  ") + "\n")
		jf.close()
	print("ACCEPT_CLIP: ", JSON.stringify(result))
	world.queue_free()
	await process_frame
	quit(0 if bool(result.passed) else 1)


func _note_boundary(at: Vector3, seen: Dictionary) -> bool:
	var key := _cell_key(at)
	if seen.has(key):
		return false
	seen[key] = true
	boundaries.append(str(key))
	return true
