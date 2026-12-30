extends SceneTree
## Benchmarks Richmond Free Drive at 1280x720 on the active GPU (Arc 140V)
## across the exact same route for traffic_off and full_density comparisons.
## Records p50/p95/p99 frame times, worst frame, visible vehicles, and physics cost.
## Env vars: RVA_BENCH_LABEL, RVA_TRAFFIC_TRIAL, RVA_TRAFFIC_CONFIG, RVA_TRAFFIC_DENSITY

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const WARMUP_FRAMES := 45
const SAMPLE_FRAMES := 240

func _init() -> void:
	call_deferred("_run")


func _load_route_waypoints() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			var by_id := {}
			for r in parsed.get("routes", []):
				by_id[String(r.get("id", ""))] = r
			for rid in ["nb_n21", "ch_grace_wb", "ch_sb_broad_wb", "sb_main_wb", "dt_broad_wb"]:
				if not by_id.has(rid):
					continue
				var wps: Array = by_id[rid].get("waypoints_xz", [])
				for wp in wps:
					if wp is Array and wp.size() >= 2:
						var p := Vector2(float(wp[0]), float(wp[1]))
						if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 2.0:
							pts.append(p)
	if pts.size() < 2:
		pts = [Vector2(-227.36, -73.54), Vector2(-74.95, -263.63)]
	return pts


func _sample_polyline(pts: Array[Vector2], t: float) -> Dictionary:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var target := clampf(t, 0.0, 1.0) * total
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


func _percentile(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])


func _run() -> void:
	var label := OS.get_environment("RVA_BENCH_LABEL")
	if label.is_empty():
		label = "expanded_full"
	var out_dir := "res://outputs/traffic_bench"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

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

	var route_pts := _load_route_waypoints()
	var start_pose := _sample_polyline(route_pts, 0.0)
	var last_y := 25.5
	for i in range(WARMUP_FRAMES):
		var p: Vector2 = start_pose.pos
		if driver != null and driver.get("body") != null:
			var y: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(y):
				last_y = y
			(driver.body as Node3D).global_position = Vector3(p.x, last_y + 1.0, p.y)
			if driver.get("survey_stream") != null:
				driver.survey_stream.set_focus(Vector3(p.x, last_y, p.y))
		await process_frame

	var frame_ms := PackedFloat32Array()
	var phys_queries := 0
	var ray_queries := 0
	var vis_sum := 0
	var max_visible := 0
	var max_near := 0
	var max_mid := 0
	var max_far := 0
	var frames_over_50ms := 0
	var last_usec := Time.get_ticks_usec()

	for i in range(SAMPLE_FRAMES):
		var t := float(i) / float(maxi(1, SAMPLE_FRAMES - 1))
		var pose := _sample_polyline(route_pts, t)
		var p: Vector2 = pose.pos
		var d: Vector2 = pose.dir
		if driver != null and driver.get("body") != null:
			var y: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(y):
				last_y = lerpf(last_y, y, 0.35)
			var b := driver.body as Node3D
			b.global_position = Vector3(p.x, last_y + 1.0, p.y)
			b.rotation = Vector3(0.0, atan2(-d.x, -d.y), 0.0)
			if driver.get("survey_stream") != null:
				driver.survey_stream.set_focus(Vector3(p.x, last_y, p.y))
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
			var cur_vis := int(st.tier_near) + int(st.tier_mid)
			vis_sum += cur_vis
			max_visible = maxi(max_visible, cur_vis)
			max_near = maxi(max_near, int(st.tier_near))
			max_mid = maxi(max_mid, int(st.tier_mid))
			max_far = maxi(max_far, int(st.tier_far))

	var sorted := Array(frame_ms)
	sorted.sort()
	var sum_ms := 0.0
	for v in sorted:
		sum_ms += float(v)
	var avg_ms := sum_ms / float(maxi(1, sorted.size()))
	var p50_ms := _percentile(sorted, 0.50)
	var p95_ms := _percentile(sorted, 0.95)
	var p99_ms := _percentile(sorted, 0.99)
	var max_ms := float(sorted[sorted.size() - 1])
	var avg_fps := 1000.0 / maxf(0.001, avg_ms)

	var adapter := RenderingServer.get_video_adapter_name()
	var deferred_overlaps := 0
	var path_blocks := 0
	if driver != null and driver.get("traffic") != null:
		var ps: Dictionary = driver.traffic.perf_stats()
		deferred_overlaps = int(ps.get("total_collision_deferred_overlaps", 0))
		path_blocks = int(ps.get("total_spawn_path_blocks", 0))

	var res := {
		"label": label,
		"route": "church_hill_shockoe_bottom_downtown",
		"adapter": adapter,
		"resolution": "1280x720",
		"sample_frames": SAMPLE_FRAMES,
		"avg_fps": snappedf(avg_fps, 0.1),
		"avg_ms": snappedf(avg_ms, 0.01),
		"p50_ms": snappedf(p50_ms, 0.01),
		"p95_ms": snappedf(p95_ms, 0.01),
		"p99_ms": snappedf(p99_ms, 0.01),
		"max_ms": snappedf(max_ms, 0.01),
		"frames_over_50ms": frames_over_50ms,
		"avg_visible_vehicles": snappedf(float(vis_sum) / float(SAMPLE_FRAMES), 0.1),
		"max_visible_vehicles": max_visible,
		"max_tier_near": max_near,
		"max_tier_mid": max_mid,
		"max_tier_far": max_far,
		"avg_physics_queries_per_frame": snappedf(float(phys_queries) / float(SAMPLE_FRAMES), 0.1),
		"avg_raycasts_per_frame": snappedf(float(ray_queries) / float(SAMPLE_FRAMES), 0.1),
		"total_collision_deferred_overlaps": deferred_overlaps,
		"total_spawn_path_blocks": path_blocks,
	}
	var out_path := "%s/%s.json" % [out_dir, label]
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(res, "  "))
		f.close()
	print("BENCH %s" % JSON.stringify(res))
	quit(0)
