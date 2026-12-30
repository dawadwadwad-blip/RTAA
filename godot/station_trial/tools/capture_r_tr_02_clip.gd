extends SceneTree
## Captures a real still frame + 45s driving-and-walking gameplay clip at N 21st x E Grace
## with frame-time JSON metrics. Works for both R-TR-02 and ART-04 via env vars:
##   RVA_CAPTURE_PREFIX (default: r_tr_02)
##   RVA_CAPTURE_FRAMES (default: 900 at fixed 20 fps = 45s)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var prefix := OS.get_environment("RVA_CAPTURE_PREFIX")
	if prefix.is_empty():
		prefix = "r_tr_02"
	var total_frames := int(OS.get_environment("RVA_CAPTURE_FRAMES"))
	if total_frames <= 0:
		total_frames = 900

	var out_dir := ProjectSettings.globalize_path("res://outputs/captures")
	DirAccess.make_dir_recursive_absolute(out_dir)

	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)

	var car: Node3D = driver.traffic
	var ped: Node3D = driver.ambient
	var focus_center := Vector3(-134.0, 26.2, -189.0)
	world.get_node("GISLayers").load_now(focus_center)

	# Place truck on the N 21st St approach facing the E Grace crossing.
	var axis: Vector3 = car.axis
	var right := Vector3(-axis.z, 0.0, axis.x).normalized()
	var truck_start: Vector3 = car.START + axis * 34.0 + right * 4.8
	var ty: float = driver.road_height(truck_start)
	truck_start.y = ty if is_finite(ty) else 26.0
	driver.body.global_position = truck_start
	driver.yaw = atan2(-axis.x, -axis.z)
	driver.body.rotation.y = driver.yaw
	driver.camera_yaw = driver.yaw
	driver.speed = 0.0
	driver.on_foot = false
	driver.walker.step_in()
	driver.update_drive_camera(1.0)

	# Advance simulation slightly so both sedans and all pedestrians are visibly active.
	var dt := 1.0 / 20.0
	for _i in range(110):
		ped.update_population(dt, focus_center)
		car.update_traffic(dt, driver, focus_center)
	await process_frame
	await process_frame

	# Capture still comparison frame overlooking both lanes and the crosswalk.
	var cam := world.get_viewport().get_camera_3d()
	var shot_pos := focus_center - axis * 18.0 + right * 11.0 + Vector3.UP * 7.5
	var shot_aim := focus_center + axis * 2.0 + Vector3.UP * 1.4
	cam.look_at_from_position(shot_pos, shot_aim)
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(out_dir.path_join(prefix + "_sheet_shot.png"))

	# Run scripted 45s clip: first half driving view, second half on-foot walking view.
	var split := total_frames / 2
	var frame_times: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for f in range(total_frames):
		var t_norm := float(f) / float(maxi(total_frames - 1, 1))
		if f < split:
			# Driving phase: smoothly follow SUAV toward the junction.
			var p := float(f) / float(maxi(split, 1))
			var drive_pos: Vector3 = car.START + axis * lerpf(36.0, 22.0, p) + right * 4.8
			var gy: float = driver.road_height(drive_pos)
			drive_pos.y = gy if is_finite(gy) else 26.0
			driver.body.global_position = drive_pos
			driver.speed = lerpf(4.2, 0.0, clampf((p - 0.7) / 0.3, 0.0, 1.0))
			driver.on_foot = false
			driver.update_drive_camera(0.18)
			ped.update_population(dt, drive_pos)
			car.update_traffic(dt, driver, drive_pos)
		else:
			# Walking phase: Wilson steps out and walks across the crosswalk & sidewalk.
			if f == split:
				var walk_start: Vector3 = ped.CROSS_A + Vector3.UP * 0.05
				driver.on_foot = true
				driver.walker.step_out(walk_start, atan2((ped.CROSS_B - ped.CROSS_A).x, (ped.CROSS_B - ped.CROSS_A).z))
				driver.walk_yaw = driver.walker.rotation.y
			var wp := float(f - split) / float(maxi(total_frames - split, 1))
			var walk_target := (ped.CROSS_A as Vector3).lerp(ped.CROSS_B as Vector3, clampf(wp * 1.15, 0.0, 1.0))
			var wdir: Vector3 = walk_target - driver.walker.global_position
			wdir.y = 0.0
			driver.walker.walk_direction(dt, wdir.normalized() if wdir.length() > 0.2 else Vector3.ZERO, 2.2)
			driver.walk_yaw = lerp_angle(driver.walk_yaw, atan2((ped.CROSS_B - ped.CROSS_A).x, (ped.CROSS_B - ped.CROSS_A).z) + sin(t_norm * PI * 2.0) * 0.35, 0.08)
			driver.update_walk_camera()
			ped.update_population(dt, driver.walker.global_position)
			car.update_traffic(dt, driver, driver.walker.global_position)
		driver.update_hud()
		await process_frame
		var now_us := Time.get_ticks_usec()
		frame_times.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us

	frame_times.sort()
	var n := frame_times.size()
	var sum := 0.0
	for v in frame_times:
		sum += v
	var mean_ms := sum / maxf(float(n), 1.0)
	var metrics := {
		"prefix": prefix,
		"frames": n,
		"mean_frame_ms": mean_ms,
		"avg_fps": 1000.0 / maxf(mean_ms, 0.001),
		"p50_ms": frame_times[int(n * 0.50)] if n > 0 else 0.0,
		"p95_ms": frame_times[int(n * 0.95)] if n > 0 else 0.0,
		"p99_ms": frame_times[int(n * 0.99)] if n > 0 else 0.0,
		"max_ms": frame_times[n - 1] if n > 0 else 0.0,
	}
	var mf := FileAccess.open(out_dir.path_join(prefix + "_frametimes.json"), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(metrics, "  "))
	print("CAPTURE_DONE: " + JSON.stringify(metrics))
	world.queue_free()
	await process_frame
	quit(0)
