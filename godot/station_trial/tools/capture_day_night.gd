extends SceneTree
## Captures matched Richmond street screenshots across 4 times of day + baseline,
## records per-phase frame timing benchmarks, and saves transition clip frames.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else SCENE
const OUT_DIR := "user://day_night_review"

var world: Node3D
var driver: Node
var stream: Node
var day_night: Node


func _init() -> void:
	call_deferred("_run")


func _ticks(n: int) -> void:
	for _i in range(n):
		await physics_frame


func _frames(n: int) -> void:
	for _i in range(n):
		await RenderingServer.frame_post_draw


func _run() -> void:
	var out_dir := OS.get_environment("RVA_DN_OUT_DIR")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var frames_dir := out_dir.path_join("transition_frames")
	DirAccess.make_dir_recursive_absolute(frames_dir)

	var scene_path := _scene_path()
	world = (load(scene_path) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await _ticks(12)
	for _w in range(180):
		if driver.initialized and driver.day_night != null:
			break
		await RenderingServer.frame_post_draw
	if not driver.initialized:
		push_error("Free Drive initialization failed")
		quit(1)
		return
	day_night = driver.day_night
	if day_night == null:
		push_error("DayNightCycle missing on FreeDrive")
		quit(2)
		return

	# Keep the camera locked on the same dense Richmond street viewpoint (spawn corridor).
	driver.set_physics_process(false)
	driver.set_process(false)
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.hide()

	var spawn: Array = driver.network.spawn_xz
	var facing: Array = driver.network.spawn_direction_xz
	var fwd := Vector3(float(facing[0]), 0.0, float(facing[1])).normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var car_pos: Vector3 = driver.body.global_position
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 65.0
	cam.far = driver.camera.far
	cam.global_position = car_pos - fwd * 10.5 + Vector3.UP * 3.8 + right * 2.1
	cam.look_at(car_pos + fwd * 28.0 + Vector3.UP * 3.2, Vector3.UP)
	cam.make_current()

	stream.load_now(car_pos)
	for i in range(240):
		await RenderingServer.frame_post_draw
		if i >= 24 and stream.pending_count() == 0:
			break

	var report := {
		"scene_path": scene_path,
		"scene_sha256": FileAccess.get_sha256(scene_path),
		"renderer": RenderingServer.get_current_rendering_method(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"viewpoint": {"x": cam.global_position.x, "y": cam.global_position.y, "z": cam.global_position.z},
		"car_position": {"x": car_pos.x, "y": car_pos.y, "z": car_pos.z},
		"loaded_layers": stream.loaded_paths().size(),
		"phases": {},
	}

	var captures := [
		["baseline_day", false, 13.5],
		["morning", true, 7.5],
		["afternoon", true, 13.5],
		["sunset", true, 18.75],
		["night", true, 22.5],
	]
	for entry in captures:
		var label: String = entry[0]
		var enabled: bool = entry[1]
		var hour: float = entry[2]
		if not enabled:
			day_night.reset_to_baseline()
		else:
			day_night.set_time(hour, true)
		await _frames(8)
		var times: Array[float] = []
		var last := Time.get_ticks_usec()
		for _f in range(30):
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		times.sort()
		var img := root.get_texture().get_image()
		var png_path := out_dir.path_join(label + ".png")
		img.save_png(png_path)
		report.phases[label] = {
			"enabled": enabled,
			"hour": hour,
			"clock": day_night.format_clock(hour),
			"frame_ms_median": snappedf(times[15], 0.01),
			"frame_ms_p95": snappedf(times[28], 0.01),
			"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			"tracked_lamps": day_night.tracked_lamp_count(),
			"active_pool_lights": day_night.active_pool_light_count(),
			"headlight_active": driver.gladys.headlight_beam != null and driver.gladys.headlight_beam.visible,
			"screenshot": png_path,
		}
		print("CAPTURED %s: median=%.2fms p95=%.2fms draws=%d lamps=%d pool=%d" % [
			label,
			report.phases[label].frame_ms_median,
			report.phases[label].frame_ms_p95,
			report.phases[label].draw_calls,
			report.phases[label].tracked_lamps,
			report.phases[label].active_pool_lights,
		])

	# Capture smooth 96-frame transition clip: 06:30 -> 23:30 (morning -> afternoon -> sunset -> night).
	var total_frames := 96
	for i in range(total_frames):
		var t := float(i) / float(total_frames - 1)
		var h := lerpf(6.5, 23.5, t)
		day_night.set_time(h, true)
		await _frames(2)
		var fimg := root.get_texture().get_image()
		fimg.save_png(frames_dir.path_join("frame_%03d.png" % i))
	report["transition_frames"] = total_frames
	report["transition_dir"] = frames_dir

	var out_json := FileAccess.open(out_dir.path_join("benchmark_report.json"), FileAccess.WRITE)
	out_json.store_string(JSON.stringify(report, "\t"))
	out_json.close()
	print("CAPTURE_DONE out_dir=" + out_dir)
	quit(0)
