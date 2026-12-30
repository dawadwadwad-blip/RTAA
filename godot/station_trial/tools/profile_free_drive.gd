extends "res://tools/verify_free_drive.gd"
## Run with a window and the native renderer. Samples are wall time between frame_post_draw signals.

var frame_times := PackedFloat64Array()
var rows := PackedStringArray()
var hitches: Array[Dictionary] = []
var attaches: Array[Dictionary] = []
var previous_frame_us := 0
var draw_start_us := 0
var lap_start_us := 0


func _graphics_mode() -> String:
	if not driver.sun.shadow_enabled:
		return "Low"
	return "Laptop" if driver.get("laptop_mode") else "Normal"


func verify() -> void:
	var output := OS.get_environment("RVA_FREE_DRIVE_PROFILE")
	if DisplayServer.get_name() == "headless" or output.is_empty() or not DirAccess.dir_exists_absolute(output):
		fail("Use the rendered Windows engine and set RVA_FREE_DRIVE_PROFILE to an existing output directory.")
		return
	root.size = Vector2i(1920, 1080)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var scene_path := OS.get_environment("RVA_FREE_DRIVE_PROFILE_SCENE")
	if scene_path.is_empty():
		scene_path = SCENE
	var start_us := Time.get_ticks_usec()
	var scene := load(scene_path) as PackedScene
	if scene == null:
		fail("Could not load the profiling scene " + scene_path)
		return
	world = scene.instantiate()
	stream = world.get_node("GISLayers")
	var landmark_override := OS.get_environment("RVA_FREE_DRIVE_PROFILE_LANDMARK_MARGIN")
	if landmark_override.is_valid_float():
		stream.landmark_load_margin_m = maxf(0, landmark_override.to_float())
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	var attach_override := OS.get_environment("RVA_FREE_DRIVE_PROFILE_ATTACH_LIMIT").to_int()
	if attach_override > 0:
		stream.async_attach_per_frame = clampi(attach_override, 1, 3)
	var stop_after_m := OS.get_environment("RVA_FREE_DRIVE_PROFILE_MAIN_METERS").to_float()
	var idle_seconds := OS.get_environment("RVA_FREE_DRIVE_PROFILE_IDLE_SECONDS").to_float()
	await ticks(8)
	await RenderingServer.frame_post_draw
	if not driver.initialized:
		fail("The profiling scene did not initialize.")
		return
	var ready_ms := float(Time.get_ticks_usec() - start_us) / 1000.0
	var output_size := root.get_texture().get_size()
	var profile := {
		"godot": Engine.get_version_info().string,
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"scene_sha256": FileAccess.get_sha256(scene_path),
		"graphics_mode": _graphics_mode(),
		"window_px": [root.size.x, root.size.y],
		"viewport_px": [output_size.x, output_size.y],
		"render_scale_3d": root.scaling_3d_scale,
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"refresh_hz": DisplayServer.screen_get_refresh_rate(),
		"engine_fps_cap": Engine.max_fps,
		"physics_hz": Engine.physics_ticks_per_second,
		"async_attach_per_frame": stream.async_attach_per_frame,
		"landmark_load_margin_m": stream.landmark_load_margin_m,
		"startup_station_resident": stream.has_node("main_street_station"),
		"requested_prefix_m": stop_after_m,
		"requested_idle_seconds": idle_seconds,
		"scene_load_to_ready_frame_ms": snappedf(ready_ms, 0.01),
		"laps": [],
	}

	var laps := ["cold", "warm"]
	if OS.get_environment("RVA_FREE_DRIVE_PROFILE_INCLUDE_LOW") == "1":
		laps.append("warm-low")
	if stop_after_m > 0.0:
		laps = ["cold"]
	if idle_seconds > 0.0:
		laps = ["idle"]
	for label: String in laps:
		if label.begins_with("warm"):
			driver.completed_laps = 0
			await driver.reset_spawn()
			await ticks(8)
			await RenderingServer.frame_post_draw
		if label == "warm-low":
			Input.action_press("quality")
			await ticks(3)
			Input.action_release("quality")
			if driver.sun.shadow_enabled or root.scaling_3d_scale > 0.751:
				fail("Free Drive did not switch to Low mode for profiling.")
				return
		frame_times.clear()
		rows = PackedStringArray([
			"frame,elapsed_ms,frame_ms,x_m,z_m,street,loaded_cells,pending_cells,process_frame,draw_calls,primitives"
				+ ",draw_span_ms,outside_draw_ms,viewport_cpu_ms,viewport_gpu_ms"])
		hitches.clear()
		attaches.clear()
		lap_start_us = Time.get_ticks_usec()
		previous_frame_us = 0
		draw_start_us = 0
		RenderingServer.frame_pre_draw.connect(mark_draw_start)
		RenderingServer.frame_post_draw.connect(sample_frame)
		stream.cell_attached.connect(sample_attachment)
		var lap: Dictionary
		if label == "idle":
			lap = await observe_idle(idle_seconds)
		else:
			lap = await drive_perimeter(stop_after_m)
		stream.cell_attached.disconnect(sample_attachment)
		RenderingServer.frame_post_draw.disconnect(sample_frame)
		RenderingServer.frame_pre_draw.disconnect(mark_draw_start)
		if lap.is_empty():
			return
		if frame_times.is_empty():
			fail("No rendered frames were recorded.")
			return
		var trace := FileAccess.open(output.path_join(label + ".csv"), FileAccess.WRITE)
		if trace == null:
			fail("Could not write the " + label + " frame trace.")
			return
		trace.store_string("\n".join(rows) + "\n")
		frame_times.sort()
		lap.merge({"label": label, "frames": frame_times.size(),
			"graphics_mode": _graphics_mode(),
			"render_scale_3d": root.scaling_3d_scale,
			"wall_seconds": snappedf(float(Time.get_ticks_usec() - lap_start_us) / 1e6, 0.01),
			"median_ms": percentile(0.50), "p95_ms": percentile(0.95),
			"frames_over_100_ms": hitches.duplicate(), "frame_trace": label + ".csv",
			"cell_attachments": attaches.duplicate()})
		profile.laps.append(lap)
		print("PASS: ", label, " ", JSON.stringify(lap))
		var summary := FileAccess.open(output.path_join("profile.json"), FileAccess.WRITE)
		if summary == null:
			fail("Could not write the profile summary.")
			return
		summary.store_string(JSON.stringify(profile, "  ") + "\n")
	quit()


func observe_idle(duration: float) -> Dictionary:
	release_controls()
	# Park the controller while observing render and stream timing. A physical
	# input device or transient vehicle motion would contaminate the idle sample.
	driver.set_physics_process(false)
	var start := Vector2(driver.body.position.x, driver.body.position.z)
	var end_us := lap_start_us + roundi(duration * 1e6)
	while Time.get_ticks_usec() < end_us:
		await process_frame
	var finish := Vector2(driver.body.position.x, driver.body.position.z)
	driver.set_physics_process(true)
	var movement := start.distance_to(finish)
	if movement > 0.1:
		fail("The truck moved during the stationary profile.")
		return {}
	return {"movement_m": snappedf(movement, 0.001), "vehicle_controller_parked": true}


func percentile(fraction: float) -> float:
	return snappedf(frame_times[ceili(frame_times.size() * fraction) - 1], 0.001)


func mark_draw_start() -> void:
	draw_start_us = Time.get_ticks_usec()


func sample_frame() -> void:
	var now := Time.get_ticks_usec()
	if previous_frame_us > 0:
		var ms := float(now - previous_frame_us) / 1000.0
		var at: Vector3 = driver.body.position
		var elapsed_ms := float(now - lap_start_us) / 1000.0
		var loaded: int = stream.loaded_paths().size()
		var pending: int = stream.pending_count()
		var street: String = driver.last_road
		frame_times.append(ms)
		var process_frame := Engine.get_process_frames()
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var primitives := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var draw_ms := float(now - draw_start_us) / 1000.0
		var outside_ms := maxf(0.0, ms - draw_ms)
		var viewport := root.get_viewport_rid()
		var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(viewport)
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
		rows.append("%d,%.3f,%.3f,%.3f,%.3f,%s,%d,%d,%d,%d,%d,%.3f,%.3f,%.3f,%.3f" % [
			frame_times.size(), elapsed_ms, ms, at.x, at.z, street, loaded, pending, process_frame, draws, primitives,
			draw_ms, outside_ms, cpu_ms, gpu_ms])
		if ms > 100.0:
			hitches.append({"frame": frame_times.size(), "elapsed_ms": elapsed_ms, "ms": ms,
				"xz_m": [at.x, at.z], "street": street, "pending_cells": pending,
				"process_frame": process_frame, "draw_calls": draws, "primitives": primitives,
				"draw_span_ms": draw_ms, "outside_draw_ms": outside_ms, "viewport_cpu_ms": cpu_ms,
				"viewport_gpu_ms": gpu_ms})
	previous_frame_us = now


func sample_attachment(path: String, kind: String, elapsed_us: int) -> void:
	attaches.append({"path": path, "kind": kind, "attach_ms": float(elapsed_us) / 1000.0,
		"elapsed_ms": float(Time.get_ticks_usec() - lap_start_us) / 1000.0,
		"process_frame": Engine.get_process_frames()})
