extends SceneTree
## Captures three short 1280x720 real-GPU gameplay clips showing representative
## intersections across Church Hill, Shockoe Bottom, and Downtown using the
## production richmond_free_drive.tscn, ambient_traffic.gd, and ambient_pedestrians.gd.
## Grounds each probe on verified streamed road support so pilot_recovery is never triggered.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const WARMUP_FRAMES := 60
const CLIP_FRAMES := 90 # 3 seconds @ 30fps per intersection
const DT := 1.0 / 30.0

func _init() -> void:
	call_deferred("_run")

func _find_route_anchor(cfg: Dictionary, route_id: String, frac: float, fallback: Vector3) -> Vector3:
	for r in cfg.get("routes", []):
		if String(r.get("id", "")) == route_id:
			var wps: Array = r.get("waypoints_xz", [])
			if wps.size() >= 2:
				var idx := clampi(int(round(frac * float(wps.size() - 1))), 0, wps.size() - 1)
				var wp: Array = wps[idx]
				return Vector3(float(wp[0]), fallback.y, float(wp[1]))
	return fallback

func _ground_support(driver: Node, candidate: Vector3, fallback_y: float) -> Vector3:
	var ry: float = float(driver.road_height(Vector3(candidate.x, fallback_y + 20.0, candidate.z)))
	if is_finite(ry) and ry > -10.0 and ry < 200.0:
		return Vector3(candidate.x, ry, candidate.z)
	return Vector3(candidate.x, fallback_y, candidate.z)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))

	var cfg: Dictionary = {}
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			cfg = parsed

	var intersections := [
		{
			"id": "church_hill_n21_grace",
			"pos": Vector3(-140.33, 25.63, -181.37),
			"eye_offset": Vector3(24.0, 12.0, 26.0),
			"aim_offset": Vector3(0.0, 1.4, -2.0),
			"density": 1.0,
		},
		{
			"id": "shockoe_bottom_main",
			"pos": _find_route_anchor(cfg, "sb_main_wb", 0.5, Vector3(-580.0, 10.5, -350.0)),
			"eye_offset": Vector3(26.0, 13.0, 24.0),
			"aim_offset": Vector3(-8.0, 1.5, 0.0),
			"density": 1.0,
		},
		{
			"id": "downtown_broad",
			"pos": _find_route_anchor(cfg, "dt_broad_wb", 0.35, Vector3(-1000.41, 22.0, -1143.41)),
			"eye_offset": Vector3(28.0, 15.0, 26.0),
			"aim_offset": Vector3(-10.0, 1.5, -6.0),
			"density": 1.0,
		},
	]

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

	for inter: Dictionary in intersections:
		var cid: String = String(inter.id)
		var out_dir := "res://outputs/clips/%s" % cid
		var abs_out := ProjectSettings.globalize_path(out_dir)
		DirAccess.make_dir_recursive_absolute(abs_out)

		var raw_pos: Vector3 = inter.pos
		if survey_stream != null and survey_stream.has_method("load_now"):
			survey_stream.load_now(raw_pos)
		await process_frame
		var pos := _ground_support(driver, raw_pos, raw_pos.y)
		var park_pos := _ground_support(driver, pos + Vector3(38.0, 0.0, 12.0), pos.y)

		if traffic != null:
			traffic.set_density(float(inter.density))
		if body != null:
			body.global_position = park_pos + Vector3(0.0, 0.9, 0.0)
			if body is RigidBody3D:
				(body as RigidBody3D).linear_velocity = Vector3.ZERO
				(body as RigidBody3D).angular_velocity = Vector3.ZERO

		var eye := pos + (inter.eye_offset as Vector3)
		var aim := pos + (inter.aim_offset as Vector3)
		cam.look_at_from_position(eye, aim)

		# Warmup streaming and let traffic/pedestrians populate around the verified anchor
		for _w in range(WARMUP_FRAMES):
			if body != null:
				body.global_position = park_pos + Vector3(0.0, 0.9, 0.0)
				if body is RigidBody3D:
					(body as RigidBody3D).linear_velocity = Vector3.ZERO
			if survey_stream != null and survey_stream.has_method("set_focus"):
				survey_stream.set_focus(pos)
			if ambient != null:
				ambient.update_population(DT, pos)
			if traffic != null:
				traffic.update_traffic(DT, driver, pos)
			await process_frame

		var saved := 0
		var body_drift_max := 0.0
		for i in range(CLIP_FRAMES):
			var t0 := Time.get_ticks_usec()
			var orbit := float(i) / float(CLIP_FRAMES - 1) * 0.25 - 0.125
			var off := (inter.eye_offset as Vector3).rotated(Vector3.UP, orbit)
			cam.look_at_from_position(pos + off, aim)
			if body != null:
				var drift := Vector2(body.global_position.x - park_pos.x, body.global_position.z - park_pos.z).length()
				body_drift_max = maxf(body_drift_max, drift)
				body.global_position = park_pos + Vector3(0.0, 0.9, 0.0)
				if body is RigidBody3D:
					(body as RigidBody3D).linear_velocity = Vector3.ZERO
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
		print("CLIP_DONE id=%s anchor=(%.1f,%.1f,%.1f) park=(%.1f,%.1f,%.1f) frames=%d visible_vehicles=%d body_drift_max_m=%.2f dir=%s" % [
			cid, pos.x, pos.y, pos.z, park_pos.x, park_pos.y, park_pos.z, saved, vis, body_drift_max, abs_out
		])

	frame_times_ms.sort()
	var n := frame_times_ms.size()
	var p50 := frame_times_ms[clampi(int(round(0.50 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	var p95 := frame_times_ms[clampi(int(round(0.95 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	var p99 := frame_times_ms[clampi(int(round(0.99 * (n - 1))), 0, n - 1)] if n > 0 else 0.0
	print("CLIPS_GPU_FRAME_MS p50=%.2f p95=%.2f p99=%.2f samples=%d" % [p50, p95, p99, n])
	quit(0)
