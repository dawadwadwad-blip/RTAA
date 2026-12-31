extends SceneTree
## Deterministic route capture for baseline-vs-candidate visual and frame-time comparison.
## Holds camera pose, target, FOV, lighting, and renderer fixed across all capture points.
## Never substitutes fixture images when cooked GIS or required scene assets are missing.

func _initialize() -> void:
	run.call_deferred()


func _fail(message: String, code: int = 1) -> void:
	printerr("ROUTE_COMPARE_ERROR: ", message)
	quit(code)


func _percentile(sorted_vals: Array, pct: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := int(floor(pct * float(sorted_vals.size() - 1)))
	idx = clampi(idx, 0, sorted_vals.size() - 1)
	return float(sorted_vals[idx])


func _mean(vals: Array) -> float:
	if vals.is_empty():
		return 0.0
	var total := 0.0
	for v in vals:
		total += float(v)
	return total / float(vals.size())


func _vec3(arr: Array) -> Vector3:
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


func _color(arr: Array) -> Color:
	return Color(float(arr[0]), float(arr[1]), float(arr[2]))


func run() -> void:
	var config_path := OS.get_environment("RVA_COMPARE_CONFIG")
	var out_dir := OS.get_environment("RVA_COMPARE_OUT")
	var run_label := OS.get_environment("RVA_COMPARE_LABEL")
	if run_label.is_empty():
		run_label = "build"

	if config_path.is_empty() or not FileAccess.file_exists(config_path):
		_fail("Missing RVA_COMPARE_CONFIG file: " + config_path, 2)
		return
	if out_dir.is_empty():
		_fail("Missing RVA_COMPARE_OUT directory.", 2)
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(config_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("Invalid JSON in config: " + config_path, 2)
		return
	var config: Dictionary = parsed

	var scene_path := str(config.get("scene", "res://assets/rva_gis/pilot/richmond_free_drive.tscn"))
	if not ResourceLoader.exists(scene_path):
		_fail("Missing required real-map scene: " + scene_path + " (refusing to substitute fixture images)", 3)
		return

	for req_scene in config.get("required_scene_files", []):
		var res_path := "res://" + str(req_scene).trim_prefix("res://")
		if not FileAccess.file_exists(res_path):
			_fail("Missing required cooked scene asset: " + res_path + " (refusing to substitute fixture images)", 3)
			return

	var points: Array = config.get("points", [])
	if points.is_empty():
		_fail("Config contains no capture points: " + config_path, 2)
		return

	DirAccess.make_dir_recursive_absolute(out_dir)

	var packed := load(scene_path) as PackedScene
	if packed == null:
		_fail("Failed to load scene: " + scene_path, 3)
		return
	var world := packed.instantiate() as Node3D
	if world == null:
		_fail("Scene root is not a Node3D: " + scene_path, 3)
		return
	root.add_child(world)

	var driver: Node = world.get_node_or_null("FreeDrive")
	if driver != null:
		if driver.has_signal("session_ready"):
			await driver.session_ready
		driver.process_mode = Node.PROCESS_MODE_DISABLED

	for layer in world.find_children("*", "CanvasLayer", true, false):
		if layer is CanvasLayer:
			layer.hide()

	var camera := Camera3D.new()
	camera.name = "RouteCompareCamera"
	world.add_child(camera)
	camera.current = true
	camera.far = 1500.0
	camera.near = 0.1

	var sun: DirectionalLight3D = null
	if driver != null and "sun" in driver and driver.sun is DirectionalLight3D:
		sun = driver.sun
	else:
		var found_lights := world.find_children("*", "DirectionalLight3D", true, false)
		if not found_lights.is_empty():
			sun = found_lights[0] as DirectionalLight3D

	var default_light_from: Array = config.get("light_from", [-0.45, 0.72, -0.53])
	var default_sun_energy := float(config.get("sun_energy", 1.35))
	var default_sun_color: Array = config.get("sun_color", [1.0, 0.96, 0.90])
	var default_fov := float(config.get("fov", 67.0))
	var default_horiz_fov := bool(config.get("horizontal_fov", false))
	var warmup_frames := int(config.get("warmup_frames", 24))
	var sample_frames := int(config.get("sample_frames", 30))

	var rendering_method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"))
	var rendering_driver := str(RenderingServer.get_current_rendering_driver_name())
	var adapter_name := str(RenderingServer.get_video_adapter_name())

	var layers: Node = world.get_node_or_null("GISLayers")
	var captures: Array = []

	for pt_var in points:
		var pt: Dictionary = pt_var
		var pt_name := str(pt.get("name", ""))
		if pt_name.is_empty():
			_fail("Capture point is missing 'name' field.", 2)
			return

		var pos_arr: Array = pt.get("position", [])
		var tgt_arr: Array = pt.get("target", [])
		if pos_arr.size() != 3 or tgt_arr.size() != 3:
			_fail("Capture point '" + pt_name + "' requires 3-element position and target.", 2)
			return

		var pos := _vec3(pos_arr)
		if driver != null and driver.has_method("update_daylight"):
			driver.update_daylight(pos)
		var tgt := _vec3(tgt_arr)
		var fov := float(pt.get("fov", default_fov))
		var horiz_fov := bool(pt.get("horizontal_fov", default_horiz_fov))
		var light_from: Array = pt.get("light_from", default_light_from)
		var sun_energy := float(pt.get("sun_energy", default_sun_energy))
		var sun_color_arr: Array = pt.get("sun_color", default_sun_color)

		# Lock lighting deterministically before every capture point.
		if sun != null:
			var light_dir := _vec3(light_from).normalized()
			sun.global_basis = Basis.looking_at(-light_dir, Vector3.UP)
			sun.light_energy = sun_energy
			sun.light_color = _color(sun_color_arr)

		# Stream required GIS and facade chunks synchronously for repeatability.
		if layers != null and layers.has_method("load_now"):
			layers.load_now(pos)
		# Staged visual jobs (candidate builds heavy cells' detail after the
		# collision-first attach) must drain before the settled comparison
		# frame is sampled; otherwise the PNG shows a half-built block.
		var visual_drain_frames := 0
		if layers != null and layers.has_method("pending_visual_jobs"):
			while int(layers.pending_visual_jobs()) > 0 and visual_drain_frames < 1800:
				await RenderingServer.frame_post_draw
				visual_drain_frames += 1
		if driver != null and "facades" in driver and driver.facades != null and driver.facades.has_method("set_focus"):
			driver.facades.set_focus(pos)

		# Lock camera pose and projection deterministically.
		camera.global_position = pos
		camera.look_at(tgt, Vector3.UP)
		camera.set_perspective(fov,0.1,1500.0)
		if pt.get("shift",0.0) != 0.0:
			var near_height := 0.2 * tan(deg_to_rad(fov)/2)
			camera.set_frustum(near_height,Vector2(0,near_height*float(pt.shift)),0.1,1500.0)
		camera.keep_aspect = Camera3D.KEEP_WIDTH if horiz_fov else Camera3D.KEEP_HEIGHT

		for _w in range(warmup_frames):
			await RenderingServer.frame_post_draw

		var frame_times_ms: Array = []
		var draw_calls_samples: Array = []
		var prev_us := Time.get_ticks_usec()
		for _s in range(sample_frames):
			await RenderingServer.frame_post_draw
			var now_us := Time.get_ticks_usec()
			var dt_ms := float(now_us - prev_us) / 1000.0
			frame_times_ms.append(dt_ms)
			draw_calls_samples.append(float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			prev_us = now_us

		var png_name := pt_name + ".png"
		var png_path := out_dir.path_join(png_name)
		var img := root.get_texture().get_image()
		if img == null or img.save_png(png_path) != OK:
			_fail("Failed to save capture PNG: " + png_path, 4)
			return

		var sorted_ms := frame_times_ms.duplicate()
		sorted_ms.sort()
		var sorted_draws := draw_calls_samples.duplicate()
		sorted_draws.sort()

		captures.append({
			"name": pt_name,
			"label": str(pt.get("label", pt_name)),
			"file": png_name,
			"position": [pos.x, pos.y, pos.z],
			"target": [tgt.x, tgt.y, tgt.z],
			"fov": fov,
			"horizontal_fov": horiz_fov,
			"light_from": [float(light_from[0]), float(light_from[1]), float(light_from[2])],
			"sun_energy": sun_energy,
			"sun_color": [float(sun_color_arr[0]), float(sun_color_arr[1]), float(sun_color_arr[2])],
			"sample_frames": sample_frames,
			"warmup_frames": warmup_frames,
			"visual_drain_frames": visual_drain_frames,
			"avg_ms": snappedf(_mean(frame_times_ms), 0.01),
			"p50_ms": snappedf(_percentile(sorted_ms, 0.50), 0.01),
			"p95_ms": snappedf(_percentile(sorted_ms, 0.95), 0.01),
			"p99_ms": snappedf(_percentile(sorted_ms, 0.99), 0.01),
			"worst_ms": snappedf(float(sorted_ms.back()), 0.01),
			"median_draw_calls": int(_percentile(sorted_draws, 0.50)),
			"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"video_memory_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		})
		print("CAPTURED ", pt_name, " | p50=", snappedf(_percentile(sorted_ms, 0.50), 0.01), "ms | p95=", snappedf(_percentile(sorted_ms, 0.95), 0.01), "ms | draws=", int(_percentile(sorted_draws, 0.50)))

	var report := {
		"schema": "rva-route-compare-capture/1",
		"label": run_label,
		"route_name": str(config.get("route_name", "unnamed")),
		"scene": scene_path,
		"rendering_method": rendering_method,
		"rendering_driver": rendering_driver,
		"adapter": adapter_name,
		"viewport_px": [root.size.x, root.size.y],
		"timestamp_unix": Time.get_unix_time_from_system(),
		"captures": captures
	}

	var report_path := out_dir.path_join("capture-report.json")
	var f := FileAccess.open(report_path, FileAccess.WRITE)
	if f == null:
		_fail("Failed to write capture report: " + report_path, 4)
		return
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("PASS: Route compare capture saved ", captures.size(), " points to ", out_dir)
	quit(0)
