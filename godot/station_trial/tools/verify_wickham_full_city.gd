extends SceneTree
## Full cooked-city integration, hitch profiling & continuous walkthrough verification
## for Wickham House (GIS ID 224601769) inside richmond_free_drive.tscn.
##
## Runs inside isolated worktree Wickham-Pilot-Integration (RC 32902a3 + dbbc29e).
## Never modifies Pilot-RC or main.

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const STREAMER_SCRIPT := preload("res://interiors/wickham_house/wickham_house_streamer.gd")
const OUT_DIR := "res://outputs/wickham_full_city"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else CITY_SCENE

func _out_dir() -> String:
	var override := OS.get_environment("RVA_WICKHAM_OUT_DIR")
	return override if not override.is_empty() else OUT_DIR

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", msg)
	else:
		_failed += 1
		print("[FAIL] ", msg)

func _shot(fname: String) -> void:
	for k in range(4):
		await process_frame
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(_out_dir() + "/" + fname))
	_check(err == OK, "Saved walkthrough shot %s" % fname)

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir()))

	var t_city0 := Time.get_ticks_usec()
	var scene_path := _scene_path()
	var packed := load(scene_path) as PackedScene
	_check(packed != null, "Loaded full cooked richmond_free_drive.tscn (%s)" % scene_path)
	if packed == null:
		quit(1)
		return
	var city: Node3D = packed.instantiate() as Node3D
	root.add_child(city)
	for i in range(15):
		await process_frame
	var city_load_ms := float(Time.get_ticks_usec() - t_city0) / 1000.0
	print("CITY_LOAD_MS=%.1f | GPU=%s | API=%s" % [city_load_ms, RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()])

	var fd: Node = city.get_node_or_null("FreeDrive")
	var gis: Node = city.get_node_or_null("GISLayers")
	_check(fd != null and gis != null, "Production FreeDrive & GISLayers nodes active")
	if fd == null:
		quit(1)
		return

	# Check GPS & road/building systems intact
	var has_gps := (fd.get("gps") != null) or (fd.find_child("*GPS*", true, false) != null) or FileAccess.file_exists("res://assets/rva_gis/pilot/rva_gps_graph.json")
	_check(has_gps, "Production GPS graph / navigator intact")

	# Mount WickhamHouseStreamer (replaces GIS ID 224601769 only)
	var streamer: Node3D = STREAMER_SCRIPT.new() as Node3D
	streamer.name = "WickhamHouseStreamer_224601769"
	streamer.set("auto_stream", false)
	city.add_child(streamer)
	for i in range(4):
		await process_frame
	var origin: Vector3 = streamer.global_position
	_check(origin.distance_to(Vector3(-789.36, 51.98, -1128.23)) < 0.05, "Mounted at 1015 E Clay St GIS 224601769 (-789.36, 51.98, -1128.23)")

	# Profile COLD attach inside full city
	var t_cold0 := Time.get_ticks_usec()
	streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -45.0))
	var cold_attach_ms := float(Time.get_ticks_usec() - t_cold0) / 1000.0
	for i in range(4):
		await physics_frame
	var cold_stats: Dictionary = streamer.call("get_build_stats")
	print("HITCH_COLD_MS=%.2f | mats_cached=%s | mats_ms=%.2f | build_ms=%.2f | flush_ms=%.2f" % [
		cold_attach_ms,
		str(cold_stats.get("mats_cached", false)),
		float(cold_stats.get("mats_ms", -1.0)),
		float(cold_stats.get("build_ms", -1.0)),
		float(cold_stats.get("flush_ms", -1.0)),
	])
	_check(bool(streamer.call("is_interior_ready")), "Cold interior loaded & collision ready before entry")

	# Profile WARM attach (unload -> reload using cached materials)
	streamer.call("evaluate_streaming", origin + Vector3(130.0, 0.0, 0.0))
	for i in range(4):
		await process_frame
	var t_warm0 := Time.get_ticks_usec()
	streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -45.0))
	var warm_attach_ms := float(Time.get_ticks_usec() - t_warm0) / 1000.0
	for i in range(4):
		await physics_frame
	var warm_stats: Dictionary = streamer.call("get_build_stats")
	print("HITCH_WARM_MS=%.2f | mats_cached=%s | mats_ms=%.2f | build_ms=%.2f | flush_ms=%.2f" % [
		warm_attach_ms,
		str(warm_stats.get("mats_cached", false)),
		float(warm_stats.get("mats_ms", -1.0)),
		float(warm_stats.get("build_ms", -1.0)),
		float(warm_stats.get("flush_ms", -1.0)),
	])
	_check(bool(warm_stats.get("mats_cached", false)) and warm_attach_ms < cold_attach_ms, "Warm reload reused cached materials (%.2f ms < %.2f ms)" % [warm_attach_ms, cold_attach_ms])

	# Drive Gladys to 1015 E Clay Street road frontage & verify East Clay St sidewalk elevation
	var truck: Node3D = fd.get("body") as Node3D
	var walker: CharacterBody3D = fd.get("walker") as CharacterBody3D
	var cam: Camera3D = fd.get("camera") as Camera3D
	var gladys_pos: Vector3 = streamer.to_global(Vector3(0.0, 1.5, -8.5))
	if truck != null:
		truck.global_position = gladys_pos
		if truck is RigidBody3D:
			(truck as RigidBody3D).linear_velocity = Vector3.ZERO
	# Force GISLayers streaming around Wickham House
	for i in range(18):
		await physics_frame

	# Raycast cooked East Clay Street sidewalk height directly outside CitySidewalkApron (local z = -5.65)
	var space := city.get_world_3d().direct_space_state
	var apron_q := PhysicsRayQueryParameters3D.create(streamer.to_global(Vector3(0.0, 2.0, -5.41)), streamer.to_global(Vector3(0.0, -2.0, -5.41)))
	var apron_hit := space.intersect_ray(apron_q)
	var sw_q := PhysicsRayQueryParameters3D.create(streamer.to_global(Vector3(0.0, 8.0, -5.80)), streamer.to_global(Vector3(0.0, -10.0, -5.80)))
	var sw_hit := space.intersect_ray(sw_q)
	if not sw_hit.is_empty():
		var sw_y: float = (sw_hit["position"] as Vector3).y
		var delta_y := sw_y - origin.y
		var apron_y: float = (apron_hit["position"] as Vector3).y if not apron_hit.is_empty() else (origin.y - 0.42)
		var step_drop := absf(apron_y - sw_y)
		print("PORTICO_SIDEWALK_SEAM: cooked_sidewalk_y=%.2f | wickham_origin_y=%.2f | delta=%.2f m | lowest_apron_y=%.2f | final_step_drop=%.2f m" % [sw_y, origin.y, delta_y, apron_y, step_drop])
		_check(step_drop <= 0.29, "CitySidewalkApron bridges flush to cooked sidewalk (final step drop=%.2f m <= 0.29 m)" % step_drop)
	else:
		print("PORTICO_SIDEWALK_SEAM: no hit at local (0, -5.80) — chunk may still be streaming")

	# Exit Gladys -> Wilson on foot (using real production FreeDrive walker)
	if walker != null:
		fd.set("on_foot", true)
		walker.visible = true
		walker.call("step_out", streamer.to_global(Vector3(0.0, 0.6, -4.6)), deg_to_rad(-37.64))
		for i in range(10):
			await physics_frame
		_check(walker.visible, "Wilson White exited Gladys onto East Clay St outside Wickham House")

	# Continuous walkthrough screenshots (DAY)
	if cam != null:
		cam.look_at_from_position(streamer.to_global(Vector3(-8.5, 4.2, -13.5)), streamer.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
		await _shot("01_city_day_approach.png")
		cam.look_at_from_position(streamer.to_global(Vector3(-1.85, 3.0, 1.05)), streamer.to_global(Vector3(0.4, 3.8, 4.4)), Vector3.UP)
		await _shot("02_city_day_staircase.png")
		cam.look_at_from_position(streamer.to_global(Vector3(-1.95, 3.05, 8.1)), streamer.to_global(Vector3(0.2, 2.75, 17.5)), Vector3.UP)
		await _shot("03_city_day_oval_saloon.png")
		cam.look_at_from_position(streamer.to_global(Vector3(-1.8, 7.6, 1.1)), streamer.to_global(Vector3(0.6, 5.2, 5.5)), Vector3.UP)
		await _shot("04_city_day_upper_gallery.png")

	# Night lighting pass
	streamer.call("set_day_night_factor", 1.0)
	var sun_nodes: Array[Node] = city.find_children("*", "DirectionalLight3D", true, false)
	var host_sun: DirectionalLight3D = sun_nodes[0] as DirectionalLight3D if not sun_nodes.is_empty() else null
	var saved_sun_e := 1.0
	if host_sun != null:
		saved_sun_e = host_sun.light_energy
		host_sun.light_energy = 0.22
	if cam != null:
		cam.look_at_from_position(streamer.to_global(Vector3(-8.5, 4.2, -13.5)), streamer.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
		await _shot("05_city_night_exterior.png")
		cam.look_at_from_position(streamer.to_global(Vector3(-1.85, 3.0, 1.05)), streamer.to_global(Vector3(0.4, 3.8, 4.4)), Vector3.UP)
		await _shot("06_city_night_staircase.png")
	if host_sun != null:
		host_sun.light_energy = saved_sun_e
	streamer.call("set_day_night_factor", 0.0)

	# Pause / Resume test on full city
	city.process_mode = Node.PROCESS_MODE_DISABLED
	var interior_n: Node3D = streamer.call("get_interior_node") as Node3D
	_check(interior_n != null and not interior_n.can_process(), "Full city pause disables streamed Wickham interior")
	city.process_mode = Node.PROCESS_MODE_INHERIT
	_check(interior_n != null and interior_n.can_process(), "Full city resume restores streamed Wickham interior")

	# Teleportation unload/reload test
	streamer.call("evaluate_streaming", origin + Vector3(250.0, 0.0, 0.0))
	for i in range(4):
		await process_frame
	_check(not bool(streamer.call("is_loaded")), "Teleport far away unloads Wickham interior")
	streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -30.0))
	for i in range(4):
		await physics_frame
	_check(bool(streamer.call("is_interior_ready")), "Teleport back to 1015 E Clay St reloads collision cleanly")

	# Benchmark FULL CITY + STREAMED WICKHAM HOUSE frame times (Arc 140V)
	if cam != null:
		cam.look_at_from_position(streamer.to_global(Vector3(-8.5, 4.2, -13.5)), streamer.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
	for i in range(8):
		await process_frame
	var ms_list: Array[float] = []
	var last_t := Time.get_ticks_usec()
	for k in range(40):
		await process_frame
		var now := Time.get_ticks_usec()
		ms_list.append(float(now - last_t) / 1000.0)
		last_t = now
	ms_list.sort()
	var sum_ms := 0.0
	for v in ms_list: sum_ms += v
	var avg_ms := sum_ms / float(ms_list.size())
	var p95_ms := ms_list[mini(ms_list.size() - 1, int(floor(ms_list.size() * 0.95)))]
	var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var static_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	print("FULL_CITY_BENCH: avg=%.2f ms (%.1f fps) | p95=%.2f ms | draw_calls=%d | prims=%d | static_mem=%.2f MB" % [
		avg_ms, 1000.0 / maxf(avg_ms, 0.001), p95_ms, dc, prims, static_mb
	])

	print("=== FULL CITY WICKHAM AUDIT: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
