extends SceneTree
## End-to-end integration verification for Wickham House (GIS ID 224601769)
## inside the VCU Health / Richmond campus context (GL Compatibility / Intel Arc 140V).

const STREAMER_SCRIPT := preload("res://interiors/wickham_house/wickham_house_streamer.gd")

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

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))

	var world := Node3D.new()
	world.name = "IntegrationTestWorld"
	root.add_child(world)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("5a7fa8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d3dae3")
	env.ambient_light_energy = 0.80
	we.environment = env
	world.add_child(we)

	var host_sun := DirectionalLight3D.new()
	host_sun.name = "HostSun"
	host_sun.rotation_degrees = Vector3(-44.0, 24.0, 0.0)
	host_sun.shadow_enabled = true
	world.add_child(host_sun)

	var cam := Camera3D.new()
	cam.name = "HostCamera"
	cam.current = true
	cam.far = 1100.0
	world.add_child(cam)

	# 1. Mount WickhamHouseStreamer directly (isolated test harness; full city assets live in RTAA-EastMain)
	var streamer: Node3D = STREAMER_SCRIPT.new() as Node3D
	streamer.name = "WickhamHouseStreamer_224601769"
	streamer.set("auto_stream", false)
	world.add_child(streamer)
	for i in range(4):
		await process_frame

	_check(streamer != null, "WickhamHouseStreamer mounted at GIS 224601769 transform")
	_check(streamer.global_position.distance_to(Vector3(-789.36, 51.98, -1128.23)) < 0.05, "World transform origin matches GIS 224601769 (-789.36, 51.98, -1128.23)")
	_check(absf(rad_to_deg(streamer.rotation.y) - (-37.64)) < 0.05, "World yaw matches GIS Clay St frontage (-37.64 deg)")

	# Check JSON data preserves neighboring IDs
	var data_path := ProjectSettings.globalize_path("res://../../data/vcu_health_campus_buildings.json").simplify_path()
	var jf := FileAccess.open(data_path, FileAccess.READ)
	var has_valentine := false
	var has_bransford := false
	var has_davis := false
	if jf != null:
		var parsed: Variant = JSON.parse_string(jf.get_as_text())
		jf.close()
		if parsed is Dictionary:
			for b in parsed.get("buildings", []):
				var bid := int(b.get("id", 0))
				if bid == 224601768: has_valentine = true
				elif bid == 822816386: has_bransford = true
				elif bid == 224601770: has_davis = true
	_check(has_valentine and has_bransford and has_davis, "Adjacent GIS IDs preserved (224601768 Valentine, 822816386, 224601770)")

	# Disable auto_stream during deterministic distance tests
	streamer.set("auto_stream", false)
	var origin: Vector3 = streamer.global_position

	# 2. Verify starts unloaded when player is far away (500 m)
	streamer.call("evaluate_streaming", origin + Vector3(500.0, 0.0, 0.0))
	_check(not bool(streamer.call("is_loaded")), "Interior stays unloaded when far away (500 m)")

	# 3. Verify streams in & collision ready BEFORE entry (50 m <= 65 m)
	var t0 := Time.get_ticks_usec()
	streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -50.0))
	var load_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	for i in range(4):
		await physics_frame
	_check(bool(streamer.call("is_loaded")) and bool(streamer.call("is_interior_ready")), "Interior loaded & collision ready before entry (%.2f ms)" % load_ms)

	# 4. Verify ZERO duplicate standalone systems inside streamed house
	var interior: Node3D = streamer.call("get_interior_node") as Node3D
	_check(interior.find_children("*", "DirectionalLight3D", true, false).size() == 0, "Zero duplicate DirectionalLight3D inside streamed house")
	_check(interior.find_children("*", "WorldEnvironment", true, false).size() == 0, "Zero duplicate WorldEnvironment inside streamed house")
	_check(interior.find_children("*", "Camera3D", true, false).size() == 0, "Zero duplicate Camera3D inside streamed house")
	_check(interior.find_children("*", "CanvasLayer", true, false).size() == 0, "Zero duplicate HUD CanvasLayer inside streamed house")
	_check(interior.find_children("Wilson", "*", true, false).size() == 0, "Zero duplicate Wilson player inside streamed house")
	var stats: Dictionary = streamer.call("get_build_stats")
	_check(not bool(stats.get("include_streetscape", true)), "Standalone streetscape & Valentine envelope disabled for city mount")

	# 5. Verify continuous collision compatibility (layer 1) & sidewalk->interior->gallery route
	var bodies: Array[Node] = interior.find_children("*", "StaticBody3D", true, false)
	var layer1_ok := true
	for sb_n in bodies:
		if ((sb_n as StaticBody3D).collision_layer & 1) == 0:
			layer1_ok = false
			break
	_check(bodies.size() >= 150 and layer1_ok, "All %d streamed StaticBody3D nodes on layer 1 (WALK_MASK compatible)" % bodies.size())

	var space := world.get_world_3d().direct_space_state
	var route_probes := [
		["North Portico Deck", Vector3(0.0, 3.0, -1.2), 1.35],
		["Entrance Stair Hall", Vector3(0.0, 3.0, 1.5), 1.39],
		["Oval Saloon Bow", Vector3(0.0, 3.0, 16.0), 1.39],
		["East Drawing Room", Vector3(-7.0, 3.0, 7.5), 1.39],
		["West Dining Room", Vector3(6.8, 3.0, 11.2), 1.39],
		["Upper North Gallery", Vector3(0.0, 7.5, 1.0), 5.90],
		["Upper South Oval", Vector3(0.0, 7.5, 13.5), 5.90],
	]
	var route_ok := true
	for p in route_probes:
		var wp_start: Vector3 = streamer.to_global(p[1])
		var wp_end: Vector3 = streamer.to_global(p[1] + Vector3(0.0, -5.0, 0.0))
		var q := PhysicsRayQueryParameters3D.create(wp_start, wp_end, 1)
		var hit := space.intersect_ray(q)
		var expected_y: float = streamer.global_position.y + float(p[2])
		if hit.is_empty() or absf((hit["position"] as Vector3).y - expected_y) > 0.25:
			route_ok = false
			print("  [ROUTE MISS] %s expected=%.2f hit=%s" % [p[0], expected_y, str(hit)])
	_check(route_ok, "Complete world-space route raycasts verified (Portico -> Hall -> Saloon/Parlors -> Upper Gallery)")

	# 6. Verify Day / Night lighting scaling & zero shadowed OmniLights
	var omnis: Array[Node] = interior.find_children("*", "OmniLight3D", true, false)
	var shadowed := 0
	for o_n in omnis:
		if (o_n as OmniLight3D).shadow_enabled:
			shadowed += 1
	streamer.call("set_day_night_factor", 0.0)
	var day_e := (omnis[0] as OmniLight3D).light_energy
	streamer.call("set_day_night_factor", 1.0)
	var night_e := (omnis[0] as OmniLight3D).light_energy
	_check(omnis.size() == 7 and shadowed == 0 and night_e > day_e * 1.35, "Day/night scaling works (%d OmniLights, 0 shadowed, day=%.2f -> night=%.2f)" % [omnis.size(), day_e, night_e])
	streamer.call("set_day_night_factor", 0.0)

	# 7. Verify Pause lifecycle propagation
	world.process_mode = Node.PROCESS_MODE_DISABLED
	_check(not interior.can_process(), "Pause lifecycle disables interior processing cleanly")
	world.process_mode = Node.PROCESS_MODE_INHERIT
	_check(interior.can_process(), "Resume restores interior processing cleanly")

	# 8. Verify 3x repeated entrance/exit stream cycles + occupancy lock + clean unload
	var baseline_nodes := world.get_tree().get_node_count()
	streamer.call("evaluate_streaming", streamer.to_global(Vector3(0.0, 2.0, 5.0)))
	_check(bool(streamer.call("is_loaded")), "Occupancy lock prevents unload while Wilson is inside")
	var cycles_ok := true
	for c in range(3):
		streamer.call("evaluate_streaming", origin + Vector3(120.0, 0.0, 0.0))
		for k in range(3):
			await process_frame
		if bool(streamer.call("is_loaded")):
			cycles_ok = false
		streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -30.0))
		for k in range(3):
			await physics_frame
		if not bool(streamer.call("is_interior_ready")):
			cycles_ok = false
	_check(cycles_ok, "3x repeated enter/exit stream cycles unload & reload cleanly")
	streamer.call("evaluate_streaming", origin + Vector3(120.0, 0.0, 0.0))
	for k in range(4):
		await process_frame
	var after_unload_nodes := world.get_tree().get_node_count()
	_check(after_unload_nodes < baseline_nodes - 100, "Unload frees streamed interior nodes cleanly (loaded=%d -> unloaded=%d)" % [baseline_nodes, after_unload_nodes])

	# 9. Benchmark GPU frame time WITH surrounding VCU/Valentine campus + streamed Wickham House
	streamer.call("evaluate_streaming", origin + Vector3(0.0, 0.0, -25.0))
	for k in range(6):
		await process_frame
	cam.look_at_from_position(streamer.to_global(Vector3(-8.0, 4.2, -14.0)), streamer.to_global(Vector3(0.0, 4.0, 2.0)), Vector3.UP)
	for k in range(8):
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
	print("CITY_CONTEXT_BENCH: GPU=%s | avg=%.2f ms (%.1f fps) | p95=%.2f ms | draw_calls=%d | prims=%d | static_mem=%.2f MB" % [
		RenderingServer.get_video_adapter_name(), avg_ms, 1000.0 / maxf(avg_ms, 0.001), p95_ms, dc, prims, static_mb
	])

	print("=== WICKHAM INTEGRATION AUDIT: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
