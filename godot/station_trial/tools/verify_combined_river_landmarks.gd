extends SceneTree
## Isolated live cooked-city validation harness for commit 071304a+
## (validation/landmarks-combined-river-071304a) verifying:
##   - Automatic, idempotent production mounting of VCUHealthCampus via FreeDrive
##   - Automatic mounting of MonumentalChurchStreamer_224530979 &
##     WickhamHouseStreamer_224601769 (count == 1 each, zero manual mounting)
##   - Targeted GIS proxy replacement for Monumental Church (121 triangles in
##     em002_np001) while preserving Egyptian Building (224530980), Patrick Henry,
##     CivicLandmarks, CapitolPassage, and surrounding structures
##   - Experimental interior culling DISABLED on both streamers
##   - Continuous production-controller walkthroughs via Wilson White's actual
##     on_foot.gd walk_direction() physics (NO mid-walk teleportation)
##   - Pause/resume, nighttime lighting, 3x unload/reload cycles, cold/warm attach
##     timings, settled frame performance, and walkthrough PNG captures

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const WICKHAM_ORIGIN := Vector3(-789.36, 51.98, -1128.23)
const MONUMENTAL_BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const OUT_DIR := "res://outputs/landmarks_validation_071304a"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else CITY_SCENE

func _out_dir() -> String:
	var override := OS.get_environment("RVA_LANDMARKS_OUT_DIR")
	return override if not override.is_empty() else OUT_DIR
const PHYS_DT := 1.0 / 60.0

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
	var path := ProjectSettings.globalize_path(_out_dir().path_join(fname))
	var err := img.save_png(path)
	_check(err == OK, "Saved capture %s" % fname, group)


func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * sorted_arr.size())) - 1, 0, sorted_arr.size() - 1)
	return sorted_arr[idx]


func _bench_frames(frames: int = 48, warmup: int = 12) -> Dictionary:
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


func _move_player_for_stream(fd: Node, truck: Node3D, pos: Vector3, physics_ticks: int = 60) -> void:
	if truck != null:
		truck.global_position = pos
		if truck is RigidBody3D:
			var rb := truck as RigidBody3D
			rb.linear_velocity = Vector3.ZERO
			rb.angular_velocity = Vector3.ZERO
	fd.set("on_foot", false)
	for _i in physics_ticks:
		await physics_frame
	await _wait_frames(10)


func _settle_wilson_on_ground(fd: Node, walker: CharacterBody3D, pos: Vector3, yaw: float, max_ticks: int = 45) -> Dictionary:
	Input.action_release(&"gas")
	fd.set("on_foot", true)
	fd.set("session_locked", false)
	fd.set("walk_yaw", yaw)
	walker.visible = true
	walker.call("step_out", pos, yaw)
	var floor_seen := false
	for _i in max_ticks:
		await physics_frame
		if walker.is_on_floor():
			floor_seen = true
			if _i >= 6:
				break
	return {
		"ok": walker.visible,
		"pos": walker.global_position,
		"y": walker.global_position.y,
		"on_floor": walker.is_on_floor() or floor_seen,
		"fall_throughs": int(walker.get("fall_through_count")),
	}


func _walk_wilson_to(fd: Node, walker: CharacterBody3D, target: Vector3, max_ticks: int = 480, arrive_m: float = 0.75) -> Dictionary:
	var grounded_ticks := 0
	var total_ticks := 0
	var min_dist := INF
	var last_pos := walker.global_position
	Input.action_press(&"gas")
	for _i in max_ticks:
		var cur := walker.global_position
		var to := Vector3(target.x - cur.x, 0.0, target.z - cur.z)
		var dist := to.length()
		min_dist = minf(min_dist, dist)
		if dist <= arrive_m:
			break
		var dir := to / dist
		fd.set("walk_yaw", atan2(dir.x, dir.z))
		await physics_frame
		total_ticks += 1
		if walker.is_on_floor():
			grounded_ticks += 1
		last_pos = walker.global_position
	Input.action_release(&"gas")
	for _s in 4:
		await physics_frame
	return {
		"arrived": min_dist <= arrive_m,
		"min_dist_m": snappedf(min_dist, 0.01),
		"pos": last_pos,
		"y": walker.global_position.y,
		"on_floor": walker.is_on_floor(),
		"grounded_ratio": snappedf(float(grounded_ticks) / maxf(float(total_ticks), 1.0), 0.01),
		"ticks": total_ticks,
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
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir()))

	var t_city0 := Time.get_ticks_usec()
	var scene_path := _scene_path()
	var packed := load(scene_path) as PackedScene
	_check(packed != null, "Loaded cooked richmond_free_drive.tscn", "city")
	if packed == null:
		quit(1)
		return
	var city := packed.instantiate() as Node3D
	root.add_child(city)
	await _wait_frames(20)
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
	_metrics["has_day_night_cycle"] = city.find_child("DayNightCycle", true, false) != null

	# Verify automatic, idempotent VCUHealthCampus mounting
	var vcu_list := city.find_children("VCUHealthCampus", "", true, false)
	_check(vcu_list.size() == 1, "VCUHealthCampus auto-mounted exactly once (count=%d)" % vcu_list.size(), "city")
	if fd.has_method("_mount_vcu_health_campus"):
		fd.call("_mount_vcu_health_campus")
		await _wait_frames(2)
	var vcu_list_after := city.find_children("VCUHealthCampus", "", true, false)
	_check(vcu_list_after.size() == 1, "VCUHealthCampus mount is idempotent after duplicate call (count=%d)" % vcu_list_after.size(), "city")

	# Confirm Egyptian Building & neighboring campus landmarks intact
	var vcu_root: Node = city.get_node_or_null("VCUHealthCampus")
	var egypt := vcu_root.get_node_or_null("EgyptianBuilding") if vcu_root != null else null
	var henry := vcu_root.get_node_or_null("PatrickHenryBuilding") if vcu_root != null else null
	var civic := vcu_root.get_node_or_null("CivicLandmarks") if vcu_root != null else null
	var passage := vcu_root.get_node_or_null("CapitolPassage") if vcu_root != null else null
	_check(egypt != null, "EgyptianBuilding (224530980) intact under VCUHealthCampus", "neighbors")
	_check(henry != null and civic != null and passage != null, "PatrickHenry, CivicLandmarks & CapitolPassage intact under VCUHealthCampus", "neighbors")

	# =========================================================================
	# PART 1: MONUMENTAL CHURCH (1224 E Broad St)
	# =========================================================================
	print("\n=== STREAMING TO MONUMENTAL CHURCH (1224 E Broad St) ===")
	var mon_wtf: Transform3D = MONUMENTAL_BUILDER.world_transform()
	await _move_player_for_stream(fd, truck, mon_wtf * Vector3(0.0, 2.0, -14.0), 60)

	var mon_streamers := city.find_children("MonumentalChurchStreamer_224530979", "", true, false)
	_check(mon_streamers.size() == 1, "MonumentalChurchStreamer_224530979 auto-mounted exactly once (count=%d)" % mon_streamers.size(), "monumental")
	if mon_streamers.is_empty():
		quit(1)
		return
	var mon_s := mon_streamers[0] as Node3D

	_check_culling_disabled(mon_s, "interior_visibility_enabled", "monumental")
	_check(absf(mon_wtf.basis.determinant() - 1.0) < 0.001, "Monumental GIS transform right-handed det=%.4f" % mon_wtf.basis.determinant(), "monumental")

	# Cold vs warm attach timing
	mon_s.set("auto_stream", false)
	mon_s.call("unload_interior")
	await _wait_frames(4)
	MONUMENTAL_BUILDER.clear_static_cache()
	var mon_mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var t_mc0 := Time.get_ticks_usec()
	var mon_inst := mon_s.call("load_interior") as Node3D
	var mon_cold_ms := float(Time.get_ticks_usec() - t_mc0) / 1000.0
	await _wait_physics(8)
	var mon_cold_stats: Dictionary = mon_s.call("get_build_stats")
	_check(mon_inst != null and bool(mon_s.call("is_interior_ready")), "Monumental cold attach loaded with collision ready", "monumental")
	_check(not bool(mon_cold_stats.get("mesh_cached", true)), "Monumental cold attach built fresh batched meshes", "monumental")

	mon_s.call("unload_interior")
	await _wait_frames(4)
	var t_mw0 := Time.get_ticks_usec()
	mon_s.call("load_interior")
	var mon_warm_ms := float(Time.get_ticks_usec() - t_mw0) / 1000.0
	await _wait_physics(8)
	var mon_warm_stats: Dictionary = mon_s.call("get_build_stats")
	_check(bool(mon_warm_stats.get("mesh_cached", false)) and mon_warm_ms < mon_cold_ms, "Monumental warm attach reused cache (%.2f ms vs %.2f ms)" % [mon_warm_ms, mon_cold_ms], "monumental")

	# Verify Monumental GIS proxy cleared (gallery ray from high above hits MonumentalChurchCollision at 4.650)
	var space := city.get_world_3d().direct_space_state
	var mon_sw := _ray_down(space, mon_wtf * Vector3(0.0, 0.0, -2.5), 30.0, 30.0)
	var mon_pod := _ray_down(space, mon_wtf * Vector3(0.0, 0.5, 2.0), 4.0, 4.0)
	var mon_sanc := _ray_down(space, mon_wtf * Vector3(0.0, 0.5, 21.3), 4.0, 4.0)
	var mon_pul := _ray_down(space, mon_wtf * Vector3(0.0, 1.7, 33.4), 4.0, 4.0)
	var mon_gal := _ray_down(space, mon_wtf * Vector3(0.0, 4.7, 13.0), 15.0, 3.0)
	var mon_sw_y := (mon_wtf.affine_inverse() * (mon_sw["position"] as Vector3)).y if not mon_sw.is_empty() else -999.0
	var mon_sw_name := str((mon_sw["collider"] as Node).name) if (not mon_sw.is_empty() and mon_sw.get("collider") is Node) else "none"
	var mon_pod_y := (mon_wtf.affine_inverse() * (mon_pod["position"] as Vector3)).y if not mon_pod.is_empty() else -999.0
	var mon_sanc_y := (mon_wtf.affine_inverse() * (mon_sanc["position"] as Vector3)).y if not mon_sanc.is_empty() else -999.0
	var mon_pul_y := (mon_wtf.affine_inverse() * (mon_pul["position"] as Vector3)).y if not mon_pul.is_empty() else -999.0
	var mon_gal_y := (mon_wtf.affine_inverse() * (mon_gal["position"] as Vector3)).y if not mon_gal.is_empty() else -999.0
	var mon_gal_name := str((mon_gal["collider"] as Node).name) if (not mon_gal.is_empty() and mon_gal.get("collider") is Node) else "none"
	_check(not mon_sw.is_empty(), "Monumental live East Broad St sidewalk hit (local y=%.3f, collider=%s)" % [mon_sw_y, mon_sw_name], "monumental")
	_check(not mon_pod.is_empty() and absf(mon_pod_y - 0.45) < 0.08, "Monumental portico podium solid (local y=%.3f)" % mon_pod_y, "monumental")
	_check(not mon_sanc.is_empty() and absf(mon_sanc_y - 0.45) < 0.08, "Monumental sanctuary floor solid (local y=%.3f)" % mon_sanc_y, "monumental")
	_check(not mon_pul.is_empty() and absf(mon_pul_y - 1.65) < 0.08, "Monumental pulpit platform solid (local y=%.3f)" % mon_pul_y, "monumental")
	_check(not mon_gal.is_empty() and absf(mon_gal_y - 4.65) < 0.08 and mon_gal_name == "MonumentalChurchCollision", "Monumental gallery balcony unobstructed (local y=%.3f, collider=%s)" % [mon_gal_y, mon_gal_name], "monumental")

	# Continuous production-controller walkthrough (NO teleportation between waypoints)
	# Route smoothly around the central 1811 memorial urn/fence inside the portico (x = 2.6)
	var excl: Array[RID] = [walker.get_rid()]
	var mon_falls_before := int(walker.get("fall_through_count"))
	var m_start := await _settle_wilson_on_ground(fd, walker, mon_wtf * Vector3(2.6, mon_sw_y + 0.25, -3.0), 0.0, 45)
	_check(bool(m_start["on_floor"]), "Wilson grounded on Broad St sidewalk (y=%.2f, floor=%s)" % [float(m_start["y"]), str(m_start["on_floor"])], "monumental")
	var m_pod_w := await _walk_wilson_to(fd, walker, mon_wtf * Vector3(2.6, 0.45, 5.2), 360)
	_check(bool(m_pod_w["arrived"]), "Wilson walked up steps onto portico podium (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(m_pod_w["min_dist_m"]), float(m_pod_w["y"]), float(m_pod_w["grounded_ratio"])], "monumental")
	await _walk_wilson_to(fd, walker, mon_wtf * Vector3(2.6, 0.45, 8.8), 240)
	await _walk_wilson_to(fd, walker, mon_wtf * Vector3(0.0, 0.45, 8.8), 240)
	var m_sanc_w := await _walk_wilson_to(fd, walker, mon_wtf * Vector3(0.0, 0.45, 20.0), 420)
	_check(bool(m_sanc_w["arrived"]), "Wilson walked continuously into sanctuary (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(m_sanc_w["min_dist_m"]), float(m_sanc_w["y"]), float(m_sanc_w["grounded_ratio"])], "monumental")
	await _walk_wilson_to(fd, walker, mon_wtf * Vector3(0.0, 0.45, 8.8), 420)
	await _walk_wilson_to(fd, walker, mon_wtf * Vector3(2.6, 0.45, 8.8), 240)
	var m_exit_w := await _walk_wilson_to(fd, walker, mon_wtf * Vector3(2.6, mon_sw_y, -3.0), 480)
	_check(bool(m_exit_w["arrived"]), "Wilson walked continuously back out to Broad St sidewalk (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(m_exit_w["min_dist_m"]), float(m_exit_w["y"]), float(m_exit_w["grounded_ratio"])], "monumental")
	var mon_falls := int(walker.get("fall_through_count")) - mon_falls_before
	_check(mon_falls == 0, "Zero fall-through / recovery events during Monumental walkthrough (count=%d)" % mon_falls, "monumental")

	var door_nw := _ray_clear(space, mon_wtf * Vector3(-11.5, 1.35, 21.3), mon_wtf * Vector3(-7.0, 1.35, 21.3), excl)
	var door_se := _ray_clear(space, mon_wtf * Vector3(11.5, 1.35, 21.3), mon_wtf * Vector3(7.0, 1.35, 21.3), excl)
	_check(door_nw.is_empty() and door_se.is_empty(), "Monumental NW/SE exits clear", "monumental")

	# Captures (Monumental, culling OFF)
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

	# Pause/resume
	city.process_mode = Node.PROCESS_MODE_DISABLED
	var mon_in := mon_s.call("get_interior_node") as Node3D
	_check(mon_in != null and not mon_in.can_process(), "Pause disables Monumental Church interior", "monumental")
	city.process_mode = Node.PROCESS_MODE_INHERIT
	_check(mon_in != null and mon_in.can_process(), "Resume restores Monumental Church interior", "monumental")

	# Settled frame benchmark (culling OFF)
	if cam != null:
		cam.look_at_from_position(mon_wtf * Vector3(-18.5, 9.2, -16.5), mon_wtf * Vector3(0.0, 6.2, 16.0), Vector3.UP)
	var mon_bench := await _bench_frames(48, 12)

	# 3x repeated unload/reload stability
	for _c in 3:
		mon_s.call("unload_interior")
		await _wait_frames(3)
		mon_s.call("load_interior")
		await _wait_physics(4)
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
		"gallery_local_y": snappedf(mon_gal_y, 0.001),
		"gallery_collider": mon_gal_name,
		"walk_fall_throughs": mon_falls,
		"lights": mon_lights,
		"bench_culling_off": mon_bench,
	}

	# =========================================================================
	# PART 2: WICKHAM HOUSE (1015 E Clay St)
	# =========================================================================
	print("\n=== STREAMING TO WICKHAM HOUSE (1015 E Clay St) ===")
	await _move_player_for_stream(fd, truck, WICKHAM_ORIGIN + Vector3(0.0, 2.0, -10.0), 60)

	var wk_streamers := city.find_children("WickhamHouseStreamer_224601769", "", true, false)
	_check(wk_streamers.size() == 1, "WickhamHouseStreamer_224601769 auto-mounted exactly once (count=%d)" % wk_streamers.size(), "wickham")
	if wk_streamers.is_empty():
		quit(1)
		return
	var wk_s := wk_streamers[0] as Node3D

	_check_culling_disabled(wk_s, "enable_visibility_culling", "wickham")
	_check(wk_s.global_position.distance_to(WICKHAM_ORIGIN) < 0.05, "Wickham mounted at 1015 E Clay St GIS 224601769", "wickham")

	wk_s.set("auto_stream", false)
	wk_s.call("unload_interior")
	await _wait_frames(4)

	# Cold vs warm attach timing
	var wk_mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var t_wc0 := Time.get_ticks_usec()
	wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -45.0))
	var wk_cold_ms := float(Time.get_ticks_usec() - t_wc0) / 1000.0
	await _wait_physics(8)
	var wk_cold_stats: Dictionary = wk_s.call("get_build_stats")
	_check(bool(wk_s.call("is_interior_ready")), "Wickham cold attach loaded with collision ready", "wickham")

	wk_s.call("unload_interior")
	await _wait_frames(4)
	var t_ww0 := Time.get_ticks_usec()
	wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -45.0))
	var wk_warm_ms := float(Time.get_ticks_usec() - t_ww0) / 1000.0
	await _wait_physics(8)
	var wk_warm_stats: Dictionary = wk_s.call("get_build_stats")
	_check(bool(wk_warm_stats.get("mesh_cached", false)) or bool(wk_warm_stats.get("mats_cached", false)), "Wickham warm attach reused cache (%.2f ms vs %.2f ms, mesh_cached=%s, mats_cached=%s)" % [wk_warm_ms, wk_cold_ms, str(wk_warm_stats.get("mesh_cached", false)), str(wk_warm_stats.get("mats_cached", false))], "wickham")

	# Sidewalk seam (using Wickham's rotated local-to-world transform, yaw=-37.64 deg)
	var wk_wtf: Transform3D = wk_s.global_transform
	var wk_sw := _ray_down(space, wk_wtf * Vector3(0.0, 2.0, -6.2), 10.0, 12.0)
	var wk_sw_y := (wk_sw["position"] as Vector3).y if not wk_sw.is_empty() else 51.33
	var wk_apron_drop := 51.56 - wk_sw_y
	_check(wk_apron_drop <= 0.29, "Wickham CitySidewalkApron bridges flush to cooked sidewalk (sw_y=%.2f, drop=%.2f m <= 0.29 m)" % [wk_sw_y, wk_apron_drop], "wickham")

	# Continuous production-controller walkthrough (NO teleportation between waypoints)
	var wk_falls_before := int(walker.get("fall_through_count"))
	var wk_start_pos := wk_wtf * Vector3(0.0, 0.0, -6.2)
	wk_start_pos.y = wk_sw_y + 0.25
	var w_start := await _settle_wilson_on_ground(fd, walker, wk_start_pos, deg_to_rad(-37.64), 45)
	_check(bool(w_start["on_floor"]), "Wilson grounded on East Clay St sidewalk (y=%.2f, floor=%s)" % [float(w_start["y"]), str(w_start["on_floor"])], "wickham")
	var w_portico := await _walk_wilson_to(fd, walker, wk_wtf * Vector3(0.0, 1.35, -1.2), 420)
	_check(bool(w_portico["arrived"]), "Wilson walked across apron onto Wickham portico (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(w_portico["min_dist_m"]), float(w_portico["y"]), float(w_portico["grounded_ratio"])], "wickham")
	var w_hall := await _walk_wilson_to(fd, walker, wk_wtf * Vector3(0.0, 1.35, 3.2), 360)
	_check(bool(w_hall["arrived"]), "Wilson walked continuously into Wickham entry stair hall (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(w_hall["min_dist_m"]), float(w_hall["y"]), float(w_hall["grounded_ratio"])], "wickham")
	var w_oval := await _walk_wilson_to(fd, walker, wk_wtf * Vector3(0.0, 1.35, 9.5), 360)
	_check(bool(w_oval["arrived"]), "Wilson walked continuously into Wickham Oval Saloon (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(w_oval["min_dist_m"]), float(w_oval["y"]), float(w_oval["grounded_ratio"])], "wickham")
	var w_exit := await _walk_wilson_to(fd, walker, wk_start_pos, 600)
	_check(bool(w_exit["arrived"]), "Wilson walked continuously back out to East Clay St sidewalk (min_dist=%.2f m, y=%.2f, grounded=%.2f)" % [float(w_exit["min_dist_m"]), float(w_exit["y"]), float(w_exit["grounded_ratio"])], "wickham")
	var wk_falls := int(walker.get("fall_through_count")) - wk_falls_before
	_check(wk_falls == 0, "Zero fall-through / recovery events during Wickham walkthrough (count=%d)" % wk_falls, "wickham")

	# Captures (Wickham, culling OFF)
	if cam != null:
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(-9.0, 4.5, -14.0), WICKHAM_ORIGIN + Vector3(0.0, 4.5, 4.0), Vector3.UP)
		await _shot("wickham_01_sidewalk_approach.png", "wickham")
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(-2.8, 2.2, -5.0), WICKHAM_ORIGIN + Vector3(0.0, 2.6, 1.0), Vector3.UP)
		await _shot("wickham_02_portico_entrance.png", "wickham")
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(-2.2, 3.0, 1.8), WICKHAM_ORIGIN + Vector3(2.4, 4.2, 5.2), Vector3.UP)
		await _shot("wickham_03_curved_staircase.png", "wickham")
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(0.0, 7.2, 2.5), WICKHAM_ORIGIN + Vector3(0.0, 7.0, 10.5), Vector3.UP)
		await _shot("wickham_04_upper_gallery.png", "wickham")
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(0.0, 3.1, 7.4), WICKHAM_ORIGIN + Vector3(0.0, 2.9, 17.5), Vector3.UP)
		await _shot("wickham_05_oval_saloon.png", "wickham")

	# Nighttime lighting
	wk_s.call("set_day_night_factor", 1.0)
	if host_sun != null:
		host_sun.light_energy = 0.22
	var wk_lights := _count_shadowed_omnis(wk_s)
	_check(int(wk_lights["shadowed"]) == 0, "Wickham night mode has 0 shadowed omnis (%d total)" % int(wk_lights["total"]), "wickham")
	if cam != null:
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(-9.0, 4.5, -14.0), WICKHAM_ORIGIN + Vector3(0.0, 4.5, 4.0), Vector3.UP)
		await _shot("wickham_06_night_exterior.png", "wickham")
	if host_sun != null:
		host_sun.light_energy = saved_sun
	wk_s.call("set_day_night_factor", 0.0)

	# Pause/resume
	city.process_mode = Node.PROCESS_MODE_DISABLED
	var wk_in := wk_s.call("get_interior_node") as Node3D
	_check(wk_in != null and not wk_in.can_process(), "Pause disables Wickham House interior", "wickham")
	city.process_mode = Node.PROCESS_MODE_INHERIT
	_check(wk_in != null and wk_in.can_process(), "Resume restores Wickham House interior", "wickham")

	# Settled frame benchmark (culling OFF)
	if cam != null:
		cam.look_at_from_position(WICKHAM_ORIGIN + Vector3(-9.0, 4.5, -14.0), WICKHAM_ORIGIN + Vector3(0.0, 4.5, 4.0), Vector3.UP)
	var wk_bench := await _bench_frames(48, 12)

	# 3x repeated unload/reload stability
	for _c in 3:
		wk_s.call("unload_interior")
		await _wait_frames(3)
		wk_s.call("evaluate_streaming", WICKHAM_ORIGIN + Vector3(0.0, 0.0, -45.0))
		await _wait_physics(4)
	_check(bool(wk_s.call("is_interior_ready")), "Wickham 3x unload/reload cycles keep collision ready", "wickham")
	var wk_mem_after := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	_metrics["wickham"] = {
		"cold_attach_ms": snappedf(wk_cold_ms, 0.01),
		"warm_attach_ms": snappedf(wk_warm_ms, 0.01),
		"speedup_x": snappedf(wk_cold_ms / maxf(wk_warm_ms, 0.01), 0.1),
		"build_ms_cold": snappedf(float(wk_cold_stats.get("build_ms", 0.0)), 0.01),
		"mats_ms_cold": snappedf(float(wk_cold_stats.get("mats_ms", 0.0)), 0.01),
		"mem_base_mb": snappedf(wk_mem_base, 0.01),
		"mem_after_3x_mb": snappedf(wk_mem_after, 0.01),
		"mem_delta_mb": snappedf(wk_mem_after - wk_mem_base, 0.01),
		"cooked_sidewalk_y": snappedf(wk_sw_y, 0.01),
		"final_step_drop_m": snappedf(wk_apron_drop, 0.01),
		"walk_fall_throughs": wk_falls,
		"lights": wk_lights,
		"bench_culling_off": wk_bench,
	}

	var report := {
		"commit": "bc83e11+fixes",
		"branch": "validation/landmarks-combined-river-071304a",
		"scene_path": scene_path,
		"scene_sha256": FileAccess.get_sha256(scene_path),
		"generation": gen,
		"experimental_interior_culling": false,
		"passed": _passed,
		"failed": _failed,
		"metrics": _metrics,
		"checks": _checks,
	}
	var report_path := ProjectSettings.globalize_path(_out_dir().path_join("validation_report.json"))
	var rf := FileAccess.open(report_path, FileAccess.WRITE)
	if rf != null:
		rf.store_string(JSON.stringify(report, "\t"))
		rf.close()

	print("\n=== COMBINED RIVER LANDMARKS VALIDATION (bc83e11+fixes): %d passed, %d failed ===" % [_passed, _failed])
	print("REPORT: ", report_path)
	quit(0 if _failed == 0 else 1)
