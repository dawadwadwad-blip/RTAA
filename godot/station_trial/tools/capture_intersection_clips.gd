extends SceneTree
## Captures three short 1280x720 real-GPU gameplay clips showing representative
## intersections across Church Hill, Shockoe Bottom, and Downtown using the
## production richmond_free_drive.tscn, ambient_traffic.gd, and ambient_pedestrians.gd.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const WARMUP_FRAMES := 45
const CLIP_FRAMES := 90 # 3 seconds @ 30fps per intersection
const DT := 1.0 / 30.0

const INTERSECTIONS := [
	{
		"id": "church_hill_n21_grace",
		"pos": Vector3(-140.33, 25.63, -181.37),
		"eye_offset": Vector3(24.0, 12.0, 26.0),
		"aim_offset": Vector3(0.0, 1.4, -2.0),
		"density": 1.0,
	},
	{
		"id": "shockoe_bottom_main",
		"pos": Vector3(-580.0, 10.5, -350.0),
		"eye_offset": Vector3(26.0, 13.0, 24.0),
		"aim_offset": Vector3(-8.0, 1.5, 0.0),
		"density": 1.0,
	},
	{
		"id": "downtown_broad",
		"pos": Vector3(-1060.0, 22.0, -1080.0),
		"eye_offset": Vector3(28.0, 15.0, 26.0),
		"aim_offset": Vector3(-10.0, 1.5, -6.0),
		"density": 1.0,
	},
]

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))

	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("Failed to load " + SCENE_PATH)
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)

	var driver: Node = scene.find_child("Driver", true, false)
	if driver == null:
		driver = scene.get_node_or_null("FreeDrive")
	if driver == null:
		push_error("Driver not found")
		quit(1)
		return

	var wait_s := 0
	while bool(driver.get("session_locked")) and wait_s < 120:
		await process_frame
		wait_s += 1

	var traffic: Node = driver.get("traffic")
	var ambient: Node = driver.get("ambient")
	var survey_stream: Node = driver.get("survey_stream")
	var body: Node3D = driver.get("body") as Node3D

	var cam := Camera3D.new()
	cam.fov = 62.0
	cam.far = 1600.0
	root.add_child(cam)
	cam.current = true

	var frame_times_ms := PackedFloat64Array()

	for inter: Dictionary in INTERSECTIONS:
		var cid: String = String(inter.id)
		var out_dir := "res://outputs/clips/%s" % cid
		var abs_out := ProjectSettings.globalize_path(out_dir)
		DirAccess.make_dir_recursive_absolute(abs_out)

		var pos: Vector3 = inter.pos
		var ry: float = float(driver.road_height(pos))
		if is_finite(ry):
			pos.y = ry

		if traffic != null:
			traffic.set_density(float(inter.density))
		if body != null:
			body.global_position = pos + Vector3(38.0, 0.9, 12.0)
		if survey_stream != null and survey_stream.has_method("load_now"):
			survey_stream.load_now(pos)

		var eye := pos + (inter.eye_offset as Vector3)
		var aim := pos + (inter.aim_offset as Vector3)
		cam.look_at_from_position(eye, aim)

		# Warmup streaming and let traffic/pedestrians populate around the intersection
		for _w in range(WARMUP_FRAMES):
			if survey_stream != null and survey_stream.has_method("set_focus"):
				survey_stream.set_focus(pos)
			if ambient != null:
				ambient.update_population(DT, pos)
			if traffic != null:
				traffic.update_traffic(DT, driver, pos)
			await process_frame

		var saved := 0
		for i in range(CLIP_FRAMES):
			var t0 := Time.get_ticks_usec()
			var orbit := float(i) / float(CLIP_FRAMES - 1) * 0.25 - 0.125
			var off := (inter.eye_offset as Vector3).rotated(Vector3.UP, orbit)
			cam.look_at_from_position(pos + off, aim)
			if survey_stream != null and survey_stream.has_method("set_focus"):
				survey_stream.set_focus(pos)
			if ambient != null:
				ambient.update_population(DT, pos)
			if traffic != null:
				traffic.update_traffic(DT, driver, pos)
			await process_frame
			await RenderingServer.frame_post_draw
			var ft_ms := float(Time.get_ticks_usec() - t0) / 1000.0
			frame_times_ms.append(ft_ms)
			var img := root.get_texture().get_image()
			if img != null:
				if img.get_width() != 1280 or img.get_height() != 720:
					img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
				img.save_png("%s/frame_%04d.png" % [abs_out, saved])
				saved += 1

		var vis := 0
		if traffic != null:
			var st: Dictionary = traffic.perf_stats()
			vis = int(st.tier_near) + int(st.tier_mid)
		print("CLIP_DONE id=%s frames=%d visible_vehicles=%d dir=%s" % [cid, saved, vis, abs_out])

	frame_times_ms.sort()
	var n := frame_times_ms.size()
	var p50 := frame_times_ms[clampi(int(round(0.50 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	var p95 := frame_times_ms[clampi(int(round(0.95 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	var p99 := frame_times_ms[clampi(int(round(0.99 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	print("CLIPS_GPU_FRAME_MS p50=%.2f p95=%.2f p99=%.2f samples=%d" % [p50, p95, p99, n])
	quit(0)
