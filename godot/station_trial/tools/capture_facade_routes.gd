extends SceneTree
## Render deterministic camera paths at nominal 60 Hz and record wall-clock intervals.

func _initialize() -> void:
	run.call_deferred()

func apply_fallback_range(fallback: Node, maximum: float) -> void:
	if maximum <= 0:
		return
	for mesh: GeometryInstance3D in fallback.find_children("*", "GeometryInstance3D", true, false):
		if mesh.visibility_range_end > maximum:
			mesh.visibility_range_end = maximum


func run() -> void:
	var directory := OS.get_environment("RVA_FACADE_CAPTURE")
	DirAccess.make_dir_recursive_absolute(directory)
	var routes: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("RVA_FACADE_VIEWS")))
	var world: Node3D = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for item in world.find_children("*", "CanvasLayer", true, false):
		item.hide()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	var results := []
	var gis := world.get_node("GISLayers")
	var trace := OS.get_environment("RVA_FACADE_TRACE") == "1"
	var attachments := []
	var frame_index := [-1]
	if trace:
		gis.cell_attached.connect(func(path: String, kind: String, elapsed_us: int) -> void:
			attachments.append({"frame": frame_index[0], "path": path, "kind": kind, "attach_us": elapsed_us}))
	var fallback_range := OS.get_environment("RVA_FACADE_FALLBACK_RANGE").to_float()
	var fallback: Node = driver.facades.visual.get_node("Fallback")
	for stream in driver.facades.streams:
		if stream.get_parent().visible:
			stream.process_mode = Node.PROCESS_MODE_ALWAYS
	for route: Dictionary in routes:
		var points := PackedVector3Array()
		for p: Array in route.samples:
			points.append(Vector3(p[0], p[1], p[2]))
		var target := Vector3(route.target[0], route.target[1], route.target[2])
		world.get_node("GISLayers").load_now(points[0])
		driver.facades.set_focus(points[0])
		apply_fallback_range(fallback, fallback_range)
		camera.global_position = points[0]
		camera.look_at(target)
		for warm in range(30):
			await RenderingServer.frame_post_draw
		var frames := maxi(2, ceili(60 * route.length_m / route.speed_mps))
		var elapsed := PackedFloat64Array()
		var draws := PackedFloat64Array()
		var residency := []
		var worst_frame := 0
		var worst_ms := 0.0
		var slow_frames := []
		attachments.clear()
		var previous := Time.get_ticks_usec()
		for index in range(frames + 1):
			frame_index[0] = index
			var segment := float(index) / frames * (points.size()-1)
			var i := mini(floori(segment),points.size()-2)
			camera.global_position = points[i].lerp(points[i+1],segment-i)
			camera.look_at(target)
			if index % 18 == 0:
				var active_paths := []
				var pending := 0
				for stream in driver.facades.streams:
					if stream.get_parent().visible:
						stream.set_focus(camera.global_position)
						active_paths.append_array(stream.loaded_paths())
						pending += stream.pending_count()
				if residency.is_empty() or active_paths != residency.back().paths or pending != residency.back().pending:
					residency.append({"frame":index,"paths":active_paths,"pending":pending})
					apply_fallback_range(fallback, fallback_range)
			world.get_node("GISLayers").set_focus(camera.global_position)
			var before_draw := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			var interval_ms := (now-previous)/1000.0
			elapsed.append(interval_ms)
			if trace and interval_ms >= 100.0:
				slow_frames.append({"frame": index, "elapsed_ms": interval_ms,
					"wait_until_post_draw_ms": (now-before_draw)/1000.0,
					"gis_pending": gis.pending_count(), "gis_resident": gis.loaded_paths().size()})
			if interval_ms > worst_ms:
				worst_ms = interval_ms
				worst_frame = index
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			if index in [0, floori(frames*0.5), frames]:
				if root.get_texture().get_image().save_png(directory.path_join("%s-%04d.png" % [route.name,index])) != OK:
					push_error("Could not save route frame")
					quit(1)
					return
			previous = Time.get_ticks_usec()
		elapsed.sort()
		draws.sort()
		results.append({"route":route.name,"residency":residency,"frames":frames+1,"p50_ms":elapsed[floori(frames*0.50)],"p95_ms":elapsed[floori(frames*0.95)],
			"p99_ms":elapsed[floori(frames*0.99)],"worst_ms":worst_ms,"worst_frame":worst_frame,
			"adapter":RenderingServer.get_video_adapter_name(),"viewport_px":[root.size.x,root.size.y],
			"fallback_range_override_m":fallback_range,
			"median_draw_calls":draws[floori(frames*0.5)],"primitives_last":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			"video_memory_last":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)})
		var file := FileAccess.open(directory.path_join("routes.json"),FileAccess.WRITE)
		if trace:
			results.back()["timing_trace"] = {"slow_frames": slow_frames, "gis_attachments": attachments.duplicate()}
		file.store_string(JSON.stringify(results,"  "))
	quit()
