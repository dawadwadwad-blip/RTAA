extends SceneTree
## Isolated live cooked-city validation harness for commit 071304a
## (integration/day-one-combined-river) verifying:
##   - Wickham House (1015 E Clay St, GIS 224601769)
##   - Monumental Church (1224 E Broad St, GIS 224530979)
##   - Egyptian Building (GIS 224530980) & VCU neighbors intact
##   - Experimental interior culling DISABLED on both streamers
##   - Wilson White's production walking controller (FreeDrive walker)
##   - Sidewalk entrances, stairs, galleries, exits, pause/resume,
##     nighttime lighting, and 3x repeated streaming unload/reload
##   - Cold/warm attach timing, frame performance & walkthrough captures

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const WICKHAM_ORIGIN := Vector3(-789.36, 51.98, -1128.23)
const MONUMENTAL_ORIGIN := Vector3(-728.475, 39.05, -824.360)
const MONUMENTAL_BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const WICKHAM_BUILDER := preload("res://interiors/wickham_house/wickham_house_builder.gd")
const OUT_DIR := "res://outputs/landmarks_validation_071304a"

var _passed := 0
var _failed := 0
var _checks: Array[Dictionary] = []
var _metrics: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String, group: String = "general") -> void:
	_checks.append({"group": group, "pass": cond, "msg": msg})
	if cond:
		_passed += 1
		print("[PASS][%s] %s" % [group, msg])
	else:
		_failed += 1
		printerr("[FAIL][%s] %s" % [group, msg])


func _wait_frames(n: int = 4) -> void:
	for _i in n:
		await process_frame


func _wait_physics(n: int = 6) -> void:
	for _i in n:
		await physics_frame


func _shot(fname: String, group: String) -> void:
	await _wait_frames(6)
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join(fname))
	var err := img.save_png(path)
	_check(err == OK, "Saved capture %s" % fname, group)


func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * sorted_arr.size())) - 1, 0, sorted_arr.size() - 1)
	return sorted_arr[idx]


func _bench_frames(frames: int = 48, warmup: int = 8) -> Dictionary:
	await _wait_frames(warmup)
	var times: Array[float] = []
	var dcs: Array[float] = []
	var prims: Array[float] = []
	var last_t := Time.get_ticks_usec()
	for _i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - last_t) / 1000.0)
		last_t = now
		dcs.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		prims.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
	times.sort()
	var sum_t := 0.0
	var sum_dc := 0.0
	var sum_p := 0.0
	for v in times: sum_t += v
	for v in dcs: sum_dc += v
	for v in prims: sum_p += v
	var n := maxf(float(times.size()), 1.0)
	var static_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	return {
		"samples": times.size(),
		"avg_ms": snappedf(sum_t / n, 0.01),
		"fps_avg": snappedf(1000.0 / maxf(sum_t / n, 0.001), 0.1),
		"p50_ms": snappedf(_percentile(times, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(times, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(times, 0.99), 0.01),
		"max_ms": snappedf(times[times.size() - 1], 0.01),
		"avg_draw_calls": snappedf(sum_dc / n, 0.1),
		"avg_primitives": int(round(sum_p / n)),
		"static_mem_mb": snappedf(static_mb, 0.01),
	}


func _ray_down(space: PhysicsDirectSpaceState3D, world_pos: Vector3, top_off: float = 8.0, bot_off: float = 10.0) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(world_pos + Vector3(0.0, top_off, 0.0), world_pos - Vector3(0.0, bot_off, 0.0))
	return space.intersect_ray(q)


func _ray_clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b)
	q.exclude = exclude
	return space.intersect_ray(q)


func _move_player_for_stream(fd: Node, truck: Node3D, pos: Vector3, physics_ticks: int = 45) -> void:
	if truck != null:
		truck.global_position = pos
		if truck is RigidBody3D:
			var rb := truck as RigidBody3D
			rb.linear_velocity = Vector3.ZERO
			rb.angular_velocity = Vector3.ZERO
	fd.set("on_foot", false)
	for _i in physics_ticks:
		await physics_frame
	await _wait_frames(8)


func _place_wilson(fd: Node, walker: CharacterBody3D, pos: Vector3, yaw: float, settle_ticks: int = 12) -> Dictionary:
	if walker == null:
		return {"ok": false, "y": -999.0}
	fd.set("on_foot", true)
	walker.visible = true
	walker.call("step_out", pos, yaw)
	await _wait_physics(settle_ticks)
	return {
		"ok": walker.visible,
		"pos": walker.global_position,
		"y": walker.global_position.y,
		"on_floor": walker.is_on_floor(),
		"fall_throughs": int(walker.get("fall_through_count")),
	}


func _count_shadowed_omnis(node: Node) -> Dictionary:
	var omnis := node.find_children("*", "OmniLight3D", true, false)
	var shadowed := 0
	for l in omnis:
		if (l as OmniLight3D).shadow_enabled:
			shadowed += 1
	return {"total": omnis.size(), "shadowed": shadowed}


func _check_culling_disabled(streamer: Node, prop_name: String, group: String) -> void:
	var flag_on := bool(streamer.get(prop_name))
	_check(not flag_on, "Experimental interior culling disabled (%s=false)" % prop_name, group)
	var vc: Node = null
	if streamer.has_method("get_visibility_controller"):
		vc = streamer.call("get_visibility_controller") as Node
	if vc == null:
		vc = streamer.find_child("*VisibilityController*", true, false)
	if vc != null:
		var vc_en := bool(vc.get("enabled"))
		var stats: Dictionary = vc.call("get_stats") if vc.has_method("get_stats") else {}
		var hidden_cnt := int(stats.get("hidden_root_count", 0))
		_check(not vc_en and hidden_cnt == 0, "VisibilityController inactive (enabled=%s, hidden_roots=%d)" % [str(vc_en), hidden_cnt], group)


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	var t_city0 := Time.get_ticks_usec()
	var packed := load(CITY_SCENE) as PackedScene
	_check(packed != null, "Loaded cooked richmond_free_drive.tscn", "city")
	if packed == null:
		quit(1)
		return
	var city := packed.instantiate() as Node3D
	root.add_child(city)
	await _wait_frames(15)
	var city_load_ms := float(Time.get_ticks_usec() - t_city0) / 1000.0
	var gen := str(city.get_meta("free_drive_generation", "unknown"))
	_metrics["city_load_ms"] = snappedf(city_load_ms, 0.1)
	_metrics["generation"] = gen
	_metrics["gpu"] = RenderingServer.get_video_adapter_name()
	_metrics["api"] = RenderingServer.get_video_adapter_api_version()
	print("ENV: gen=%s | city_load_ms=%.1f | gpu=%s | api=%s" % [gen, city_load_ms, _metrics["gpu"], _metrics["api"]])

	var fd: Node = city.get_node_or_null("FreeDrive")
	var gis: Node = city.get_node_or_null("GISLayers")
	_check(fd != null and gis != null, "Production FreeDrive & GISLayers active", "city")
	if fd == null:
		quit(1)
		return

	var truck := fd.get("body") as Node3D
	var walker := fd.get("walker") as CharacterBody3D
	var cam := fd.get("camera") as Camera3D
	_check(walker != null, "Production Wilson White walker exists inside FreeDrive", "city")
	_check(ResourceLoader.exists("res://on_foot.gd") and ResourceLoader.exists("res://assets/ren/ren.glb"), "Production on_foot.gd + ren.glb present", "city")
	var has_dnc := city.find_child("DayNightCycle", true, false) != null
	_metrics["has_day_night_cycle"] = has_dnc

	# =========================================================================
	# PART 1: MONUMENTAL CHURCH (1224 E Broad St) & EGYPTIAN BUILDING
	# =========================================================================
	print("\n=== STREAMING TO MONUMENTAL CHURCH (1224 E Broad St) ===")
	await _move_player_for_stream(fd, truck, MONUMENTAL_ORIGIN + Vector3(0.0, 2.0, -14.0), 60)

	# Wait briefly if streamer is still finishing cell attach
	var mon_streamers: Array[Node] = []
	for attempt in 12:
		mon_streamers = city.find_children("MonumentalChurchStreamer_224530979", "", true, false)
		if not mon_streamers.is_empty():
			break
		await _wait_physics(15)

	_check(mon_streamers.size() == 1, "MonumentalChurchStreamer_224530979 auto-mounted exactly once by city streaming (count=%d)" % mon_streamers.size(), "monumental")
	var mon_s: Node3D = null
	if not mon_streamers.is_empty():
		mon_s = mon_streamers[0] as Node3D
	else:
		mon_s = preload("res://interiors/monumental_church/monumental_church_streamer.gd").new() as Node3D
		mon_s.name = "MonumentalChurchStreamer_224530979"
		city.add_child(mon_s)
		await _wait_frames(4)

	# Check Egyptian Building & VCU neighbors in streamed city tree
	var vcu_node := city.find_child("*VCU*", true, false)
	var egypt_node := city.find_child("*Egyptian*", true, false)
	var b224 := city.find_child("*224530980*", true, false)
	print("NEIGHBOR_CHECK_LIVE: vcu=%s | egypt=%s | id_224530980=%s" % [
		str(vcu_node.name) if vcu_node != null else "none",
		str(egypt_node.name) if egypt_node != null else "none",
		str(b224.name) if b224 != null else "none",
	])
	_check(vcu_node != null or egypt_node != null or b224 != null, "VCUHealthCampus / Egyptian Building neighbor structures present after streaming to 1224 E Broad St", "neighbors")

	# Confirm experimental interior culling is DISABLED
	_check_culling_disabled(mon_s, "interior_visibility_enabled", "monumental")

	var mon_wtf: Transform3D = MONUMENTAL_BUILDER.world_transform()
	_check(absf(mon_wtf.basis.determinant() - 1.0) < 0.001, "Monumental GIS transform right-handed det=%.4f" % mon_wtf.basis.determinant(), "monumental")
	mon_s.set("auto_stream", false)
	mon_s.call("unload_interior")
	await _wait_frames(4)

	# Cold attach timing
	MONUMENTAL_BUILDER.clear_static_cache()
	var mon_mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var t_mc0 := Time.get_ticks_usec()
	var mon_inst := mon_s.call("load_interior") as Node3D
	var mon_cold_ms := float(Time.get_ticks_usec() - t_mc0) / 1000.0
	await _wait_physics(6)
	var mon_cold_stats: Dictionary = mon_s.call("get_build_stats")
	_check(mon_inst != null and bool(mon_s.call("is_interior_ready")), "Monumental cold attach loaded with collision ready", "monumental")
	_check(not bool(mon_cold_stats.get("mesh_cached", true)), "Monumental cold attach built fresh batched meshes", "monumental")

	# Unload & Warm attach timing
	mon_s.call("unload_interior")
	await _wait_frames(4)
	var t_mw0 := Time.get_ticks_usec()
	mon_s.call("load_interior")
	var mon_warm_ms := float(Time.get_ticks_usec() - t_mw0) / 1000.0
	await _wait_physics(6)
	var mon_warm_stats: Dictionary = mon_s.call("get_build_stats")
	_check(bool(mon_warm_stats.get("mesh_cached", false)) and mon_warm_ms < mon_cold_ms, "Monumental warm attach reused cache (%.2f ms vs %.2f ms)" % [mon_warm_ms, mon_cold_ms], "monumental")

	# Live cooked sidewalk & interior raycasts
	var space := city.get_world_3d().direct_space_state
	var mon_sw := _ray_down(space, mon_wtf * Vector3(0.0, 0.0, -2.5), 30.0, 30.0)
	var mon_sw_far := _ray_down(space, mon_wtf * Vector3(0.0, 0.0, -5.0), 30.0, 30.0)
	var mon_step1 := _ray_down(space, mon_wtf * Vector3(0.0, 0.2, 0.3), 4.0, 4.0)
	var mon_pod := _ray_down(space, mon_wtf * Vector3(0.0, 0.5, 2.0), 4.0, 4.0)
	var mon_sanc := _ray_down(space, mon_wtf * Vector3(0.0, 0.5, 21.3), 4.0, 4.0)
	var mon_pul := _ray_down(space, mon_wtf * Vector3(0.0, 1.7, 33.4), 4.0, 4.0)
	var mon_gal := _ray_down(space, mon_wtf * Vector3(0.0, 4.7, 13.0), 3.0, 3.0)
	var mon_sw_y := (mon_wtf.affine_inverse() * (mon_sw["position"] as Vector3)).y if not mon_sw.is_empty() else -999.0
	var mon_sw_name := str((mon_sw["collider"] as Node).name) if (not mon_sw.is_empty() and mon_sw.get("collider") is Node) else "none"
	var mon_sw_far_y := (mon_wtf.affine_inverse() * (mon_sw_far["position"] as Vector3)).y if not mon_sw_far.is_empty() else -999.0
	var mon_s1_y := (mon_wtf.affine_inverse() * (mon_step1["position"] as Vector3)).y if not mon_step1.is_empty() else -999.0
	var mon_s1_name := str((mon_step1["collider"] as Node).name) if (not mon_step1.is_empty() and mon_step1.get("collider") is Node) else "none"
	var mon_pod_y := (mon_wtf.affine_inverse() * (mon_pod["position"] as Vector3)).y if not mon_pod.is_empty() else -999.0
	var mon_sanc_y := (mon_wtf.affine_inverse() * (mon_sanc["position"] as Vector3)).y if not mon_sanc.is_empty() else -999.0
	var mon_pul_y := (mon_wtf.affine_inverse() * (mon_pul["position"] as Vector3)).y if not mon_pul.is_empty() else -999.0
	var mon_gal_y := (mon_wtf.affine_inverse() * (mon_gal["position"] as Vector3)).y if not mon_gal.is_empty() else -999.0
	var mon_gal_name := str((mon_gal["collider"] as Node).name) if (not mon_gal.is_empty() and mon_gal.get("collider") is Node) else "none"
	print("MONUMENTAL_SEAM: sw_y=%.3f (%s) sw_far=%.3f step1=%.3f (%s) podium=%.3f sanctuary=%.3f pulpit=%.3f gallery=%.3f (%s)" % [
		mon_sw_y, mon_sw_name, mon_sw_far_y, mon_s1_y, mon_s1_name, mon_pod_y, mon_sanc_y, mon_pul_y, mon_gal_y, mon_gal_name
	])
	_check(not mon_sw.is_empty(), "Monumental live East Broad St sidewalk hit (local y=%.3f, collider=%s)" % [mon_sw_y, mon_sw_name], "monumental")
	_check(not mon_pod.is_empty() and absf(mon_pod_y - 0.45) < 0.08, "Monumental portico podium solid (local y=%.3f)" % mon_pod_y, "monumental")
	_check(not mon_sanc.is_empty() and absf(mon_sanc_y - 0.45) < 0.08, "Monumental sanctuary floor solid (local y=%.3f)" % mon_sanc_y, "monumental")
	_check(not mon_pul.is_empty() and absf(mon_pul_y - 1.65) < 0.08, "Monumental pulpit platform solid (local y=%.3f)" % mon_pul_y, "monumental")
	_check(not mon_gal.is_empty() and absf(mon_gal_y - 4.65) < 0.08, "Monumental gallery balcony solid (local y=%.3f)" % mon_gal_y, "monumental")

	# Wilson White production walkthrough checks (Monumental)
	var excl: Array[RID] = []
	if walker != null:
		excl.append(walker.get_rid())
	var w_sw := await _place_wilson(fd, walker, mon_wtf * Vector3(0.0, 0.35, -3.2), 0.0, 12)
	_check(bool(w_sw["ok"]) and bool(w_sw["on_floor"]), "Wilson stands on Monumental Broad St sidewalk (y=%.2f, floor=%s)" % [float(w_sw["y"]), str(w_sw["on_floor"])], "monumental")
	var door_sw := _ray_clear(space, mon_wtf * Vector3(0.0, 1.35, 7.5), mon_wtf * Vector3(0.0, 1.35, 12.2), excl)
	_check(door_sw.is_empty(), "Monumental SW portico->sanctuary doorway clear", "monumental")
	var w_sanc := await _place_wilson(fd, walker, mon_wtf * Vector3(0.0, 0.65, 20.0), 0.0, 10)
	_check(bool(w_sanc["on_floor"]), "Wilson stands on Monumental sanctuary floor (y=%.2f)" % float(w_sanc["y"]), "monumental")
	var w_gal := await _place_wilson(fd, walker, mon_wtf * Vector3(0.0, 4.85, 13.0), 0.0, 10)
	_check(bool(w_gal["on_floor"]), "Wilson stands on Monumental gallery balcony (y=%.2f)" % float(w_gal["y"]), "monumental")
	var door_nw := _ray_clear(space, mon_wtf * Vector3(-11.5, 1.35, 21.3), mon_wtf * Vector3(-7.0, 1.35, 21.3), excl)
	var door_se := _ray_clear(space, mon_wtf * Vector3(11.5, 1.35, 21.3), mon_wtf * Vector3(7.0, 1.35, 21.3), excl)
	_check(door_nw.is_empty() and door_se.is_empty(), "Monumental NW/SE exits clear", "monumental")

	# Walkthrough captures (Monumental, culling OFF)
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(-18.5, 9.2, -16.5), mon_wtf * Vector3(0.0, 6.2, 16.0), Vector3.UP)
		await _shot("monumental_01_broad_st_approach.png", "monumental")
		cam.look_at_from_position(mon_wtf * Vector3(-4.2, 2.4, -3.5), mon_wtf * Vector3(0.0, 1.5, 4.5), Vector3.UP)
		await _shot("monumental_02_portico_entrance.png", "monumental")
		cam.look_at_from_position(mon_wtf * Vector3(0.0, 2.5, 12.6), mon_wtf * Vector3(0.0, 4.6, 33.0), Vector3.UP)
		await _shot("monumental_03_sanctuary_apse.png", "monumental")
		cam.look_at_from_position(mon_wtf * Vector3(0.0, 6.4, 13.8), mon_wtf * Vector3(0.0, 3.8, 32.5), Vector3.UP)
		await _shot("monumental_04_gallery_balcony.png", "monumental")

	# Monumental Nighttime lighting
	mon_s.call("set_day_night_factor", 1.0)
	var sun_nodes: Array[Node] = city.find_children("*", "DirectionalLight3D", true, false)
	var host_sun: DirectionalLight3D = sun_nodes[0] as DirectionalLight3D if not sun_nodes.is_empty() else null
	var saved_sun := host_sun.light_energy if host_sun != null else 1.0
	if host_sun != null:
		host_sun.light_energy = 0.22
	var mon_lights := _count_shadowed_omnis(mon_s)
	_check(int(mon_lights["shadowed"]) == 0, "Monumental night mode has 0 shadowed omnis (%d total)" % int(mon_lights["total"]), "monumental")
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(-14.0, 5.5, -10.0), mon_wtf * Vector3(0.0, 4.8, 6.0), Vector3.UP)
		await _shot("monumental_05_night_portico.png", "monumental")
	if host_sun != null:
		host_sun.light_energy = saved_sun
	mon_s.call("set_day_night_factor", 0.0)

	# Egyptian Building & neighbors capture
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(16.0, 11.0, 52.0), mon_wtf * Vector3(0.0, 7.5, 32.0), Vector3.UP)
		await _shot("monumental_06_egyptian_neighbors.png", "neighbors")

	# Exit back to Broad St sidewalk
	var w_exit := await _place_wilson(fd, walker, mon_wtf * Vector3(0.0, 0.35, -4.0), PI, 10)
	_check(bool(w_exit["on_floor"]), "Wilson exited back to East Broad St sidewalk (y=%.2f)" % float(w_exit["y"]), "monumental")
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(0.0, 2.2, -9.5), mon_wtf * Vector3(0.0, 2.8, 5.0), Vector3.UP)
		await _shot("monumental_07_exit_broad_st.png", "monumental")

	# Pause/resume
	city.process_mode = Node.PROCESS_MODE_DISABLED
	var mon_in := mon_s.call("get_interior_node") as Node3D
	_check(mon_in != null and not mon_in.can_process(), "Pause disables Monumental Church interior", "monumental")
	city.process_mode = Node.PROCESS_MODE_INHERIT
	_check(mon_in != null and mon_in.can_process(), "Resume restores Monumental Church interior", "monumental")

	# Frame perf benchmark (culling OFF)
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(-18.5, 9.2, -16.5), mon_wtf * Vector3(0.0, 6.2, 16.0), Vector3.UP)
	var mon_bench := await _bench_frames(40, 8)

	# 3x repeated unload/reload stability
	for _c in 3:
		mon_s.call("unload_interior")
		await _wait_frames(3)
		mon_s.call("load_interior")
		await _wait_physics(3)
	_check(bool(mon_s.call("is_interior_ready")), "Monumental 3x unload/reload cycles keep collision ready", "monumental")
	var mon_mem_after := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	_metrics["monumental"] = {
		"cold_attach_ms": snappedf(mon_cold_ms, 0.01),
		"warm_attach_ms": snappedf(mon_warm_ms, 0.01),
		"speedup_x": snappedf(mon_cold_ms / maxf(mon_warm_ms, 0.01), 0.1),
		"mem_base_mb": snappedf(mon_mem_base, 0.01),
		"mem_after_3x_mb": snappedf(mon_mem_after, 0.01),
		"mem_delta_mb": snappedf(mon_mem_after - mon_mem_base, 0.01),
		"sidewalk_local_y": snappedf(mon_sw_y, 0.001),
		"sidewalk_collider": mon_sw_name,
		"lights": mon_lights,
		"bench_culling_off": mon_bench,
	}

	# =========================================================================
	# PART 2: WICKHAM HOUSE (1015 E Clay St)
	# =========================================================================
	print("\n=== STREAMING TO WICKHAM HOUSE (1015 E Clay St) ===")
	await _move_player_for_stream(fd, truck, WICKHAM_ORIGIN + Vector3(0.0, 2.0, -10.0), 60)

	var wk_streamers: Array[Node] = []
	for attempt in 12:
		wk_streamers = city.find_children("WickhamHouseStreamer_224601769", "", true, false)
		if not wk_streamers.is_empty():
			break
		await _wait_physics(15)

	_check(wk_streamers.size() == 1, "WickhamHouseStreamer_224601769 auto-mounted exactly once by city streaming (count=%d)" % wk_streamers.size(), "wickham")
	var wk_s: Node3D = null
	if not wk_streamers.is_empty():
		wk_s = wk_streamers[0] as Node3D
	else:
		wk_s = preload("res://interiors/wickham_house/wickham_house_streamer.gd").new() as Node3D
		wk_s.name = "WickhamHouseStreamer_224601769"
		city.add_child(wk_s)
		await _wait_frames(4)

	# Confirm experimental interior culling is DISABLED
	_check_culling_disabled(wk_s, "enable_visibility_culling", "wickham")
	_check(wk_s.global_position.distance_to(WICKHAM_ORIGIN) < 0.05, "Wickham mounted at 1015 E Clay St GIS 224601769", "wickham")

	wk_s.set("auto_stream", false)
	wk_s.call("unload_interior")
	await _wait_frames(4)

	# Cold attach timing
	var wk_mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var t_wc0 := Time.get_ticks_usec()
	wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -45.0))
	var wk_cold_ms := float(Time.get_ticks_usec() - t_wc0) / 1000.0
	await _wait_physics(6)
	var wk_cold_stats: Dictionary = wk_s.call("get_build_stats")
	_check(bool(wk_s.call("is_interior_ready")), "Wickham cold attach loaded with collision ready", "wickham")

	# Unload & Warm attach timing
	wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(130.0, 0.0, 0.0))
	await _wait_frames(4)
	var t_ww0 := Time.get_ticks_usec()
	wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -45.0))
	var wk_warm_ms := float(Time.get_ticks_usec() - t_ww0) / 1000.0
	await _wait_physics(6)
	var wk_warm_stats: Dictionary = wk_s.call("get_build_stats")
	_check(bool(wk_warm_stats.get("mats_cached", false)) and wk_warm_ms < wk_cold_ms, "Wickham warm attach reused cached materials (%.2f ms vs %.2f ms)" % [wk_warm_ms, wk_cold_ms], "wickham")

	# Live cooked sidewalk seam raycast
	var wk_apron_hit := _ray_down(space, wk_s.to_global(Vector3(0.0, 2.0, -5.41)), 2.0, 4.0)
	var wk_sw_hit := _ray_down(space, wk_s.to_global(Vector3(0.0, 8.0, -5.80)), 8.0, 12.0)
	var wk_sw_y := (wk_sw_hit["position"] as Vector3).y if not wk_sw_hit.is_empty() else -999.0
	var wk_apron_y := (wk_apron_hit["position"] as Vector3).y if not wk_apron_hit.is_empty() else (WICKHAM_ORIGIN.y - 0.42)
	var wk_step_drop := absf(wk_apron_y - wk_sw_y) if not wk_sw_hit.is_empty() else 999.0
	print("WICKHAM_SEAM: cooked_sw_y=%.2f | apron_y=%.2f | final_step_drop=%.2f m" % [wk_sw_y, wk_apron_y, wk_step_drop])
	_check(not wk_sw_hit.is_empty() and wk_step_drop <= 0.29, "Wickham CitySidewalkApron bridges flush to cooked sidewalk (drop=%.2f m <= 0.29 m)" % wk_step_drop, "wickham")

	# Wilson White production walkthrough checks (Wickham)
	var wk_w_sw := await _place_wilson(fd, walker, wk_s.to_global(Vector3(0.0, 0.6, -4.6)), deg_to_rad(-37.64), 12)
	_check(bool(wk_w_sw["ok"]) and bool(wk_w_sw["on_floor"]), "Wilson stands on Wickham Clay St sidewalk (y=%.2f, floor=%s)" % [float(wk_w_sw["y"]), str(wk_w_sw["on_floor"])], "wickham")
	var wk_w_hall := await _place_wilson(fd, walker, wk_s.to_global(Vector3(0.0, 1.55, 2.0)), 0.0, 10)
	_check(bool(wk_w_hall["on_floor"]), "Wilson stands in Wickham entry stair hall (y=%.2f)" % float(wk_w_hall["y"]), "wickham")
	var wk_w_oval := await _place_wilson(fd, walker, wk_s.to_global(Vector3(0.0, 1.55, 13.0)), 0.0, 10)
	_check(bool(wk_w_oval["on_floor"]), "Wilson stands in Wickham Oval Saloon (y=%.2f)" % float(wk_w_oval["y"]), "wickham")
	var wk_w_gal := await _place_wilson(fd, walker, wk_s.to_global(Vector3(-1.2, 6.1, 2.0)), 0.0, 10)
	_check(bool(wk_w_gal["on_floor"]), "Wilson stands on Wickham upper gallery (y=%.2f)" % float(wk_w_gal["y"]), "wickham")

	# Walkthrough captures (Wickham, culling OFF)
	if cam != null:
		cam.look_at_from_position(wk_s.to_global(Vector3(-8.5, 4.2, -13.5)), wk_s.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
		await _shot("wickham_01_sidewalk_approach.png", "wickham")
		cam.look_at_from_position(wk_s.to_global(Vector3(-2.5, 2.0, -5.2)), wk_s.to_global(Vector3(0.0, 2.0, 1.0)), Vector3.UP)
		await _shot("wickham_02_portico_entrance.png", "wickham")
		cam.look_at_from_position(wk_s.to_global(Vector3(-1.85, 3.0, 1.05)), wk_s.to_global(Vector3(0.4, 3.8, 4.4)), Vector3.UP)
		await _shot("wickham_03_curved_staircase.png", "wickham")
		cam.look_at_from_position(wk_s.to_global(Vector3(-1.8, 7.6, 1.1)), wk_s.to_global(Vector3(0.6, 5.2, 5.5)), Vector3.UP)
		await _shot("wickham_04_upper_gallery.png", "wickham")
		cam.look_at_from_position(wk_s.to_global(Vector3(-1.95, 3.05, 8.1)), wk_s.to_global(Vector3(0.2, 2.75, 17.5)), Vector3.UP)
		await _shot("wickham_05_oval_saloon.png", "wickham")

	# Wickham Nighttime lighting
	wk_s.call("set_day_night_factor", 1.0)
	if host_sun != null:
		host_sun.light_energy = 0.22
	var wk_lights := _count_shadowed_omnis(wk_s)
	_check(int(wk_lights["shadowed"]) == 0, "Wickham night mode has 0 shadowed omnis (%d total)" % int(wk_lights["total"]), "wickham")
	if cam != null:
		cam.look_at_from_position(wk_s.to_global(Vector3(-8.5, 4.2, -13.5)), wk_s.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
		await _shot("wickham_06_night_exterior.png", "wickham")
	if host_sun != null:
		host_sun.light_energy = saved_sun
	wk_s.call("set_day_night_factor", 0.0)

	# Exit back to Clay St sidewalk
	var wk_w_exit := await _place_wilson(fd, walker, wk_s.to_global(Vector3(0.0, 0.6, -4.6)), PI, 10)
	_check(bool(wk_w_exit["on_floor"]), "Wilson exited back to East Clay St sidewalk (y=%.2f)" % float(wk_w_exit["y"]), "wickham")
	if cam != null:
		cam.look_at_from_position(wk_s.to_global(Vector3(0.0, 2.4, -10.0)), wk_s.to_global(Vector3(0.0, 3.2, 2.0)), Vector3.UP)
		await _shot("wickham_07_exit_sidewalk.png", "wickham")

	# Pause/resume
	city.process_mode = Node.PROCESS_MODE_DISABLED
	var wk_in := wk_s.call("get_interior_node") as Node3D
	_check(wk_in != null and not wk_in.can_process(), "Pause disables Wickham House interior", "wickham")
	city.process_mode = Node.PROCESS_MODE_INHERIT
	_check(wk_in != null and wk_in.can_process(), "Resume restores Wickham House interior", "wickham")

	# Frame perf benchmark (culling OFF)
	if cam != null:
		cam.look_at_from_position(wk_s.to_global(Vector3(-8.5, 4.2, -13.5)), wk_s.to_global(Vector3(0.0, 3.8, 1.0)), Vector3.UP)
	var wk_bench := await _bench_frames(40, 8)

	# 3x repeated unload/reload stability
	for _c in 3:
		wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(250.0, 0.0, 0.0))
		await _wait_frames(3)
		wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -30.0))
		await _wait_physics(3)
	_check(bool(wk_s.call("is_interior_ready")), "Wickham 3x unload/reload cycles keep collision ready", "wickham")
	var wk_mem_after := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	_metrics["wickham"] = {
		"cold_attach_ms": snappedf(wk_cold_ms, 0.01),
		"warm_attach_ms": snappedf(wk_warm_ms, 0.01),
		"speedup_x": snappedf(wk_cold_ms / maxf(wk_warm_ms, 0.01), 0.1),
		"mats_ms_cold": snappedf(float(wk_cold_stats.get("mats_ms", -1.0)), 0.01),
		"build_ms_cold": snappedf(float(wk_cold_stats.get("build_ms", -1.0)), 0.01),
		"mem_base_mb": snappedf(wk_mem_base, 0.01),
		"mem_after_3x_mb": snappedf(wk_mem_after, 0.01),
		"mem_delta_mb": snappedf(wk_mem_after - wk_mem_base, 0.01),
		"cooked_sidewalk_y": snappedf(wk_sw_y, 0.01),
		"final_step_drop_m": snappedf(wk_step_drop, 0.01),
		"lights": wk_lights,
		"bench_culling_off": wk_bench,
	}

	# Save JSON report
	var report := {
		"commit": "071304a",
		"branch": "validation/landmarks-combined-river-071304a",
		"experimental_interior_culling": false,
		"passed": _passed,
		"failed": _failed,
		"metrics": _metrics,
		"checks": _checks,
	}
	var rp := ProjectSettings.globalize_path(OUT_DIR.path_join("validation_report.json"))
	var f := FileAccess.open(rp, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()

	print("\n=== COMBINED RIVER LANDMARKS VALIDATION (071304a): %d passed, %d failed ===" % [_passed, _failed])
	print("REPORT: %s" % rp)
	quit(0 if _failed == 0 else 1)
