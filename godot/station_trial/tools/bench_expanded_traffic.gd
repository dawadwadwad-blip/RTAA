extends SceneTree
## Benchmarks Richmond Free Drive at 1280x720 on the active GPU (Arc 140V)
## with configurable traffic mode via environment variables:
##   RVA_BENCH_LABEL, RVA_TRAFFIC_TRIAL, RVA_TRAFFIC_CONFIG, RVA_TRAFFIC_DENSITY

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const WARMUP_FRAMES := 40
const SAMPLE_FRAMES := 120

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var label := OS.get_environment("RVA_BENCH_LABEL")
	if label.is_empty():
		label = "expanded_full"
	var out_dir := "res://outputs/traffic_bench"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	# Force 1280x720 window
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
	if driver != null and driver.has_signal("session_ready"):
		var wait_s := 0
		while bool(driver.get("session_locked")) and wait_s < 600:
			await process_frame
			wait_s += 1

	# Warmup frames in Church Hill N 21st corridor
	var cam: Camera3D = root.get_camera_3d()
	var start_xz := Vector2(-227.36, -73.54)
	var end_xz := Vector2(-74.95, -263.63)
	for i in range(WARMUP_FRAMES):
		if driver != null and driver.get("body") != null:
			var p := start_xz.lerp(end_xz, float(i) / float(WARMUP_FRAMES) * 0.25)
			var y: float = driver.road_height(Vector3(p.x, 25.0, p.y))
			if not is_finite(y):
				y = 25.5
			(driver.body as Node3D).global_position = Vector3(p.x, y + 1.0, p.y)
		await process_frame

	var frame_ms := PackedFloat32Array()
	var phys_queries := 0
	var ray_queries := 0
	var max_visible := 0
	var max_near := 0
	var max_mid := 0
	var max_far := 0
	var frames_over_50ms := 0
	var last_usec := Time.get_ticks_usec()

	for i in range(SAMPLE_FRAMES):
		# Smoothly traverse N 21st St corridor across Church Hill intersections toward Shockoe Bottom
		var t := float(i) / float(SAMPLE_FRAMES)
		var p := start_xz.lerp(end_xz, t)
		if driver != null and driver.get("body") != null:
			var y: float = driver.road_height(Vector3(p.x, 25.0, p.y))
			if not is_finite(y):
				y = 25.5
			(driver.body as Node3D).global_position = Vector3(p.x, y + 1.0, p.y)
		await process_frame
		var now_usec := Time.get_ticks_usec()
		var ms := float(now_usec - last_usec) / 1000.0
		last_usec = now_usec
		frame_ms.append(ms)
		if ms > 50.0:
			frames_over_50ms += 1
		if driver != null and driver.get("traffic") != null:
			var st: Dictionary = driver.traffic.perf_stats()
			phys_queries += int(st.physics_queries_last_frame)
			ray_queries += int(st.raycasts_last_frame)
			max_visible = maxi(max_visible, int(st.tier_near) + int(st.tier_mid))
			max_near = maxi(max_near, int(st.tier_near))
			max_mid = maxi(max_mid, int(st.tier_mid))
			max_far = maxi(max_far, int(st.tier_far))

	var sorted := Array(frame_ms)
	sorted.sort()
	var sum_ms := 0.0
	for v in sorted:
		sum_ms += float(v)
	var avg_ms := sum_ms / float(maxi(1, sorted.size()))
	var med_ms := float(sorted[sorted.size() / 2])
	var p95_ms := float(sorted[mini(sorted.size() - 1, int(sorted.size() * 0.95))])
	var max_ms := float(sorted[sorted.size() - 1])
	var avg_fps := 1000.0 / maxf(0.001, avg_ms)

	var adapter := RenderingServer.get_video_adapter_name()
	var res := {
		"label": label,
		"adapter": adapter,
		"resolution": "1280x720",
		"sample_frames": SAMPLE_FRAMES,
		"avg_fps": snappedf(avg_fps, 0.1),
		"avg_ms": snappedf(avg_ms, 0.01),
		"median_ms": snappedf(med_ms, 0.01),
		"p95_ms": snappedf(p95_ms, 0.01),
		"max_ms": snappedf(max_ms, 0.01),
		"frames_over_50ms": frames_over_50ms,
		"max_visible_vehicles": max_visible,
		"max_tier_near": max_near,
		"max_tier_mid": max_mid,
		"max_tier_far": max_far,
		"avg_physics_queries_per_frame": snappedf(float(phys_queries) / float(SAMPLE_FRAMES), 0.1),
		"avg_raycasts_per_frame": snappedf(float(ray_queries) / float(SAMPLE_FRAMES), 0.1),
	}
	var out_path := "%s/%s.json" % [out_dir, label]
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(res, "  "))
		f.close()
	print("BENCH %s" % JSON.stringify(res))
	quit(0)
