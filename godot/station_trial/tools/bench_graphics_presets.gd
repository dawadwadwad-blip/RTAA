extends SceneTree
## Benchmarks one graphics preset (low | balanced | high) across:
## 1) Identical dense static viewpoints (with screenshots for visual comparison sheet)
## 2) An identical multi-district driving route (Church Hill -> Shockoe Bottom -> Downtown)
## Measures p50/p95/p99/avg/max frame times and static RAM usage.
##
## Env vars:
##   RVA_GFX_PRESET: low | balanced | high (default: high)
##   RVA_GFX_OUT_DIR: output folder (default: res://outputs/graphics_bench)
##   RVA_GFX_VIEW_FRAMES: measured frames per viewpoint (default: 90)
##   RVA_GFX_ROUTE_FRAMES: measured frames along driving route (default: 360)

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const GFX := preload("res://graphics_settings.gd")

const WARMUP_FRAMES := 30
const VIEW_POSITIONS := [
	{"id":"franklin","label":"Franklin permit desk","pos":Vector3(-295.5,15.2,-141.5),"yaw_deg":-35.0},
	{"id":"belle","label":"Belle Isle","pos":Vector3(-2180,29,33),"yaw_deg":65.0},
	{"id": "shockoe_main", "label": "Shockoe Bottom · East Main", "pos": Vector3(-615.9, 24.5, -230.6), "yaw_deg": -28.0},
	{"id": "church_hill_grace", "label": "Church Hill · N 21st & Grace", "pos": Vector3(-35.0, 42.0, -210.0), "yaw_deg": 45.0},
	{"id": "downtown_broad", "label": "Downtown · East Broad", "pos": Vector3(-1054.0, 48.0, -1058.0), "yaw_deg": -72.0},
]


func _init() -> void:
	call_deferred("_run")


func _percentile(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])


func _summarize_ms(samples: PackedFloat32Array) -> Dictionary:
	var arr := []
	var total := 0.0
	var over_33 := 0
	var over_50 := 0
	var over_100 := 0
	for v: float in samples:
		arr.append(v)
		total += v
		if v > 33.3:
			over_33 += 1
		if v > 50.0:
			over_50 += 1
		if v > 100.0:
			over_100 += 1
	arr.sort()
	var n := maxi(1, arr.size())
	return {
		"frames": arr.size(),
		"avg_ms": snappedf(total / float(n), 0.01),
		"p50_ms": snappedf(_percentile(arr, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(arr, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(arr, 0.99), 0.01),
		"max_ms": snappedf(float(arr[arr.size() - 1]) if not arr.is_empty() else 0.0, 0.01),
		"fps_p50": snappedf(1000.0 / maxf(0.01, _percentile(arr, 0.50)), 0.1),
		"over_33ms": over_33,
		"over_50ms": over_50,
		"over_100ms": over_100,
	}


func _load_route() -> Dictionary:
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
				for wp in by_id[rid].get("waypoints_xz", []):
					if wp is Array and wp.size() >= 2:
						var p := Vector2(float(wp[0]), float(wp[1]))
						if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 2.0:
							pts.append(p)
	if pts.size() < 2:
		pts = [Vector2(-166, -150), Vector2(-112, -220), Vector2(-35, -210), Vector2(-260, -230)]
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return {"pts": pts, "total_m": total}


func _sample_polyline(pts: Array[Vector2], dist_m: float, total_m: float) -> Dictionary:
	var target := clampf(dist_m, 0.0, total_m)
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


func _save_screenshot(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tex := root.get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img != null and not img.is_empty():
		img.save_png(path)


func _run() -> void:
	var preset_raw := OS.get_environment("RVA_GFX_PRESET").strip_edges().to_lower()
	if preset_raw.is_empty():
		preset_raw = "high"
	var preset_id := StringName(preset_raw)
	if not GFX.PRESETS.has(preset_id):
		push_error("Invalid RVA_GFX_PRESET: " + preset_raw)
		quit(1)
		return

	var out_dir := OS.get_environment("RVA_GFX_OUT_DIR")
	if out_dir.is_empty():
		out_dir = "res://outputs/graphics_bench"
	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)

	var view_frames := 90
	var env_vf := OS.get_environment("RVA_GFX_VIEW_FRAMES")
	if not env_vf.is_empty() and env_vf.is_valid_int():
		view_frames = maxi(20, env_vf.to_int())

	var route_frames := 360
	var env_rf := OS.get_environment("RVA_GFX_ROUTE_FRAMES")
	if not env_rf.is_empty() and env_rf.is_valid_int():
		route_frames = maxi(60, env_rf.to_int())

	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))

	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("Failed to load scene: " + SCENE_PATH)
		quit(2)
		return
	var scene := packed.instantiate()
	root.add_child(scene)

	var driver: Node = scene.get_node_or_null("FreeDrive")
	if driver == null or not driver.has_method("road_height"):
		driver = scene.find_child("FreeDrive", true, false)
	if driver != null and driver.has_signal("session_ready"):
		var wait_i := 0
		while bool(driver.get("session_locked")) and wait_i < 600:
			await process_frame
			wait_i += 1

	# Apply target preset cleanly via graphics_settings.gd (without modifying user config)
	var gfx: GFX = driver.get("graphics_settings")
	if gfx == null:
		gfx = GFX.new()
	gfx.apply_preset(preset_id)
	gfx.apply_to_scene(driver, root, root.get_window(), false)
	if driver.has_method("update_hud"):
		driver.update_hud()
	for _w in range(WARMUP_FRAMES):
		await process_frame

	var mem_start_mb := snappedf(float(OS.get_static_memory_usage()) / 1048576.0, 0.1)
	var mem_peak_mb := mem_start_mb
	var stream: Node = driver.get("survey_stream")
	var cam: Camera3D = driver.get("camera")
	var body: Node3D = driver.get("body")

	# Pause player physics so camera holds exact viewpoint pose across presets
	driver.set_physics_process(false)

	var viewpoints_out := []
	for vp: Dictionary in VIEW_POSITIONS:
		var pos: Vector3 = vp.pos
		if stream != null:
			stream.load_now(pos)
			await physics_frame
		if body != null:
			var gh: float = driver.road_height(pos)
			if is_finite(gh) and vp.id != "belle":
				pos.y = gh + 0.05
			body.global_position = pos
			body.rotation.y = deg_to_rad(float(vp.yaw_deg))
		if stream != null:
			stream.load_now(pos)
		if cam != null:
			var fwd := Vector3(sin(deg_to_rad(float(vp.yaw_deg))), 0.0, cos(deg_to_rad(float(vp.yaw_deg))))
			cam.global_position = pos - fwd * 7.5 + Vector3.UP * 3.8
			cam.look_at(pos + fwd * 14.0 + Vector3.UP * 2.1)
		for _w in range(WARMUP_FRAMES):
			await process_frame
		# Re-apply so newly loaded chunks obey active preset identically
		gfx.apply_to_scene(driver, root, root.get_window(), false)
		for _w in range(10):
			await process_frame

		var shot_path := "%s/%s_%s.png" % [abs_out, preset_raw, String(vp.id)]
		await RenderingServer.frame_post_draw
		_save_screenshot(shot_path)

		var samples := PackedFloat32Array()
		var last_us := Time.get_ticks_usec()
		for _f in range(view_frames):
			await process_frame
			var now_us := Time.get_ticks_usec()
			samples.append(float(now_us - last_us) / 1000.0)
			last_us = now_us
			mem_peak_mb = maxf(mem_peak_mb, float(OS.get_static_memory_usage()) / 1048576.0)

		var stats := _summarize_ms(samples)
		stats["id"] = String(vp.id)
		stats["label"] = String(vp.label)
		stats["screenshot"] = shot_path.get_file()
		viewpoints_out.append(stats)

	# Capture one menu screenshot on Balanced preset
	if preset_raw == "balanced" and driver.get("graphics_menu") != null:
		driver.graphics_menu.open()
		for _f in range(6):
			await process_frame
		await RenderingServer.frame_post_draw
		_save_screenshot("%s/menu_balanced.png" % abs_out)
		driver.graphics_menu.close(false)
		for _f in range(4):
			await process_frame

	# 2. Driving route benchmark
	var route := _load_route()
	var pts: Array[Vector2] = route.pts
	var total_m: float = float(route.total_m)
	var step_m := maxf(0.5, total_m / float(route_frames))
	var route_samples := PackedFloat32Array()
	var last_y := 25.5
	var last_us := Time.get_ticks_usec()
	for i in range(route_frames):
		var pose := _sample_polyline(pts, float(i) * step_m, total_m)
		var p2: Vector2 = pose.pos
		var d2: Vector2 = pose.dir
		var world_p := Vector3(p2.x, last_y, p2.y)
		var gh: float = driver.road_height(world_p) if (driver != null and driver.has_method("road_height")) else last_y
		if is_finite(gh):
			last_y = gh
		world_p.y = last_y + 0.05
		if body != null:
			body.global_position = world_p
			body.rotation.y = atan2(d2.x, d2.y)
		if stream != null:
			stream.set_focus(world_p)
		if cam != null:
			var fwd := Vector3(d2.x, 0.0, d2.y)
			cam.global_position = world_p - fwd * 8.0 + Vector3.UP * 3.8
			cam.look_at(world_p + fwd * 14.0 + Vector3.UP * 2.0)
		var traffic: Node = driver.get("traffic")
		if traffic != null and traffic.has_method("update_traffic"):
			traffic.update_traffic(1.0 / 60.0, driver, world_p)
		await process_frame
		var now_us := Time.get_ticks_usec()
		route_samples.append(float(now_us - last_us) / 1000.0)
		last_us = now_us
		mem_peak_mb = maxf(mem_peak_mb, float(OS.get_static_memory_usage()) / 1048576.0)

	var mem_end_mb := snappedf(float(OS.get_static_memory_usage()) / 1048576.0, 0.1)
	var report := {
		"preset": preset_raw,
		"label": GFX.preset_label(preset_id),
		"renderer": RenderingServer.get_current_rendering_method(),
		"window": "1280x720",
		"settings": {
			"render_scale": gfx.render_scale,
			"shadows": String(gfx.shadows),
			"distant_detail": String(gfx.distant_detail),
			"foliage_density": String(gfx.foliage_density),
			"traffic_density": gfx.traffic_density,
		},
		"memory_mb": {
			"start": mem_start_mb,
			"peak": snappedf(mem_peak_mb, 0.1),
			"end": mem_end_mb,
		},
		"viewpoints": viewpoints_out,
		"driving_route": _summarize_ms(route_samples),
		"route_distance_m": snappedf(total_m, 1.0),
	}

	var json_path := "%s/bench_%s.json" % [abs_out, preset_raw]
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	print("GFX_BENCH_DONE preset=%s path=%s route_p50=%.2fms route_p95=%.2fms route_p99=%.2fms peak_mb=%.1f" % [
		preset_raw, json_path,
		float(report.driving_route.p50_ms),
		float(report.driving_route.p95_ms),
		float(report.driving_route.p99_ms),
		mem_peak_mb
	])
	quit(0)
