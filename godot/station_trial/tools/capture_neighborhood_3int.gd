extends SceneTree
## Captures a 60-second gameplay clip (1200 frames @ 20 FPS) sweeping along the
## connected 3-intersection Church Hill corridor (E Franklin -> E Grace -> E Broad)
## showing two-way traffic, stop/yield behavior, pedestrian crossings, and ART-04 variety.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var prefix := OS.get_environment("RVA_CAPTURE_PREFIX")
	if prefix.is_empty():
		prefix = "neighborhood_3int"
	var total_frames := int(OS.get_environment("RVA_CAPTURE_FRAMES"))
	if total_frames <= 0:
		total_frames = 1200 # 60 s @ 20 FPS

	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)

	var p_franklin := Vector3(-227.36, 26.0, -73.54)
	var p_grace := Vector3(-150.34, 26.0, -168.75)
	var p_broad := Vector3(-74.95, 26.0, -263.63)
	var corridor_dir := (p_broad - p_franklin).normalized()
	var right_dir := Vector3(-corridor_dir.z, 0.0, corridor_dir.x).normalized()

	var gis := world.get_node("GISLayers")
	gis.load_now(p_franklin)
	gis.load_now(p_grace)
	gis.load_now(p_broad)

	var camera := world.get_viewport().get_camera_3d()
	if camera == null:
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()

	var car: Node3D = driver.traffic
	var ped: Node3D = driver.ambient
	var dt := 1.0 / 20.0

	# Pre-warm traffic slightly so vehicles are already moving through the corridor at frame 0
	for _w in range(90):
		ped.update_population(dt, p_grace)
		car.update_traffic(dt, driver, p_grace)

	var frame_ms: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for i in range(total_frames):
		var u := float(i) / float(maxi(total_frames - 1, 1))
		# Smoothly glide from E Franklin -> E Grace -> E Broad and back slightly to catch crossing traffic
		var along := lerpf(-95.0, 95.0, 0.5 - 0.5 * cos(u * PI * 1.15))
		var focus := p_grace + corridor_dir * along
		var h: float = driver.road_height(focus)
		if is_finite(h):
			focus.y = h
		var cam_pos := focus - corridor_dir * 16.0 + right_dir * 9.5 + Vector3.UP * 8.5
		var look_at_pt := focus + corridor_dir * 18.0 + Vector3.UP * 1.4
		camera.look_at_from_position(cam_pos, look_at_pt)

		ped.update_population(dt, focus)
		car.update_traffic(dt, driver, focus)

		await process_frame
		var now_us := Time.get_ticks_usec()
		frame_ms.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us

		if i == int(total_frames * 0.45):
			var img := root.get_viewport().get_texture().get_image()
			if img != null and not img.is_empty():
				img.save_png(ProjectSettings.globalize_path("res://outputs/captures/%s_sheet_shot.png" % prefix))

	frame_ms.sort()
	var n := frame_ms.size()
	var sum := 0.0
	for v in frame_ms:
		sum += v
	var mean_ms := sum / maxf(float(n), 1.0)
	var ft_report := {
		"prefix": prefix,
		"frames": n,
		"mean_frame_ms": mean_ms,
		"avg_fps": 1000.0 / maxf(mean_ms, 0.001),
		"p50_ms": frame_ms[int(n * 0.50)],
		"p95_ms": frame_ms[int(n * 0.95)],
		"p99_ms": frame_ms[int(n * 0.99)],
		"max_ms": frame_ms[n - 1],
		"route_status": car.route_status(),
	}
	var out_ft := ProjectSettings.globalize_path("res://outputs/captures/%s_frametimes.json" % prefix)
	var f := FileAccess.open(out_ft, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ft_report, "  "))
	print("CAPTURE_DONE: " + JSON.stringify(ft_report))
	world.queue_free()
	await process_frame
	quit(0)
