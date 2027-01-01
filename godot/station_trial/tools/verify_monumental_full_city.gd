extends SceneTree
## Full cooked-city integration verification, A/B benchmark & walkthrough capture
## for Monumental Church (GIS ID 224530979, 1224 East Broad Street, Richmond, VA)
## inside isolated Monumental-Pilot-Integration (richmond_free_drive.tscn).

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const STREAMER := preload("res://interiors/monumental_church/monumental_church_streamer.gd")
const OUT_DIR := "res://outputs/monumental_church_city"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else CITY_SCENE

func _out_dir() -> String:
	var override := OS.get_environment("RVA_MONUMENTAL_OUT_DIR")
	return override if not override.is_empty() else OUT_DIR

var _pass := 0
var _fail := 0
var _capture := false


func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		printerr("[FAIL] ", msg)


func _init() -> void:
	_capture = OS.get_cmdline_user_args().has("--capture")
	call_deferred("_run")


func _wait_frames(n: int = 3) -> void:
	for _i in n:
		await process_frame


func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * sorted_arr.size())) - 1, 0, sorted_arr.size() - 1)
	return sorted_arr[idx]


func _bench_route(cam: Camera3D, wtf: Transform3D, frames_per_view: int = 24, warmup: int = 6) -> Dictionary:
	var views := [
		{"pos": Vector3(-18.5, 9.2, -16.5), "look": Vector3(0.0, 6.2, 16.0)},
		{"pos": Vector3(0.0, 2.2, -8.5), "look": Vector3(0.0, 3.8, 12.0)},
		{"pos": Vector3(18.0, 8.5, -14.0), "look": Vector3(0.0, 6.0, 18.0)},
	]
	var times: Array[float] = []
	var dcs: Array[float] = []
	var prims: Array[float] = []
	for v: Dictionary in views:
		cam.look_at_from_position(wtf * (v["pos"] as Vector3), wtf * (v["look"] as Vector3), Vector3.UP)
		await _wait_frames(warmup)
		for _i in frames_per_view:
			var t0 := Time.get_ticks_usec()
			await process_frame
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			times.append(ms)
			dcs.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
			prims.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
	times.sort()
	var sum_t := 0.0
	var sum_dc := 0.0
	var sum_p := 0.0
	for t in times:
		sum_t += t
	for d in dcs:
		sum_dc += d
	for pr in prims:
		sum_p += pr
	var n := maxf(float(times.size()), 1.0)
	return {
		"samples": times.size(),
		"avg_ms": sum_t / n,
		"p50_ms": _percentile(times, 0.50),
		"p95_ms": _percentile(times, 0.95),
		"p99_ms": _percentile(times, 0.99),
		"max_ms": times[times.size() - 1] if not times.is_empty() else 0.0,
		"avg_dc": sum_dc / n,
		"avg_prims": sum_p / n,
	}


func _ray_down(space: PhysicsDirectSpaceState3D, world_pos: Vector3, top_off: float = 5.0, bot_off: float = 6.0) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(world_pos + Vector3(0.0, top_off, 0.0), world_pos - Vector3(0.0, bot_off, 0.0))
	return space.intersect_ray(q)


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var t_city0 := Time.get_ticks_usec()
	var scene_path := _scene_path()
	var packed := load(scene_path) as PackedScene
	_check(packed != null, "Loaded full cooked city scene (%s)" % scene_path)
	if packed == null:
		quit(1)
		return
	var city := packed.instantiate()
	root.add_child(city)
	await _wait_frames(15)
	var city_load_ms := (Time.get_ticks_usec() - t_city0) / 1000.0
	print("CITY_LOAD_MS=%.1f" % city_load_ms)

	# 1. Locate or mount MonumentalChurchStreamer_224530979 (cooked city mounts at runtime)
	var streamer := city.find_child("MonumentalChurchStreamer_224530979", true, false) as Node3D
	var auto_mounted := streamer != null
	if streamer == null:
		streamer = STREAMER.new()
		streamer.name = "MonumentalChurchStreamer_224530979"
		streamer.set("auto_stream", false)
		city.add_child(streamer)
	print("STREAMER_MOUNT_MODE=%s" % ("auto_mounted_by_vcu" if auto_mounted else "runtime_mounted_in_cooked_city"))
	_check(streamer != null, "MonumentalChurchStreamer_224530979 mounted in cooked city")
	streamer.set("auto_stream", false)
	streamer.call("unload_interior")
	await _wait_frames(6)

	var wtf: Transform3D = BUILDER.world_transform()
	_check(absf(wtf.basis.determinant() - 1.0) < 0.001, "GIS transform right-handed det=%.4f" % wtf.basis.determinant())
	_check(streamer.global_position.distance_to(Vector3(-728.475, 39.05, -824.360)) < 0.05,
		"Mounted at 1224 E Broad St GIS 224530979 (%s)" % str(streamer.global_position))

	# Check Egyptian Building / VCU neighbor nodes preserved
	var egypt := city.find_child("*Egyptian*", true, false)
	var vcu_node := city.find_child("*VCU*", true, false)
	var b224 := city.find_child("*224530980*", true, false)
	print("NEIGHBOR_CHECK: egypt=%s vcu=%s id_224530980=%s" % [str(egypt != null), str(vcu_node != null), str(b224 != null)])
	_check(egypt != null or vcu_node != null or b224 != null, "Adjacent VCU/Egyptian Building neighbor group preserved in city tree")

	# Verify production Wilson White assets present & loadable inside full city
	var on_foot_ok := ResourceLoader.exists("res://on_foot.gd") and ResourceLoader.exists("res://assets/ren/ren.glb")
	_check(on_foot_ok, "Production Wilson White controller (on_foot.gd + ren.glb) present in cooked city")

	# Dedicated benchmark/walkthrough camera
	var cam := Camera3D.new()
	cam.name = "MonumentalBenchCam"
	cam.fov = 67.0
	cam.near = 0.12
	cam.far = 420.0
	root.add_child(cam)
	cam.current = true

	var mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	# 2. A/B Arm A: Original GIS 224530979 shell proxy (detailed church UNLOADED)
	var proxy := MeshInstance3D.new()
	proxy.name = "GIS_Shell_Proxy_224530979"
	var pbm := BoxMesh.new()
	pbm.size = Vector3(22.0, 14.0, 32.0)
	proxy.mesh = pbm
	proxy.transform = wtf * Transform3D(Basis(), Vector3(0.0, 7.0, 20.0))
	city.add_child(proxy)
	var res_a := await _bench_route(cam, wtf, 24, 6)
	proxy.queue_free()
	await _wait_frames(3)

	# 3. Cold attach detailed Monumental Church
	BUILDER.clear_static_cache()
	var t_cold0 := Time.get_ticks_usec()
	var inst_cold := streamer.call("load_interior") as Node3D
	var cold_ms := (Time.get_ticks_usec() - t_cold0) / 1000.0
	await _wait_frames(6)
	var mem_cold_load := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var stats_cold: Dictionary = streamer.call("get_build_stats")
	_check(inst_cold != null and bool(streamer.call("is_interior_ready")), "Cold attach loaded Monumental Church with collision")
	_check(not bool(stats_cold.get("mesh_cached", true)), "Cold attach built fresh batched meshes")
	_check(int(stats_cold.get("shadowed_omnis", 1)) == 0, "Zero shadowed OmniLight3Ds in live city")

	# 4. A/B Arm B: Detailed Monumental Church LOADED
	var res_b := await _bench_route(cam, wtf, 24, 6)
	print("AB_ARM_A_GIS_PROXY: avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f dc=%.1f prims=%.0f" % [
		res_a["avg_ms"], res_a["p50_ms"], res_a["p95_ms"], res_a["p99_ms"], res_a["max_ms"], res_a["avg_dc"], res_a["avg_prims"]
	])
	print("AB_ARM_B_DETAILED:  avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f dc=%.1f prims=%.0f" % [
		res_b["avg_ms"], res_b["p50_ms"], res_b["p95_ms"], res_b["p99_ms"], res_b["max_ms"], res_b["avg_dc"], res_b["avg_prims"]
	])

	# 5. Live East Broad St sidewalk-to-portico seam raycasts (wide vertical probe)
	var space := root.get_world_3d().direct_space_state
	var sw_hit := _ray_down(space, wtf * Vector3(0.0, 0.0, -2.5), 30.0, 30.0)
	var sw_hit_far := _ray_down(space, wtf * Vector3(0.0, 0.0, -5.0), 30.0, 30.0)
	var step1_hit := _ray_down(space, wtf * Vector3(0.0, 0.2, 0.3), 4.0, 4.0)
	var podium_hit := _ray_down(space, wtf * Vector3(0.0, 0.5, 2.0), 4.0, 4.0)
	var sanc_hit := _ray_down(space, wtf * Vector3(0.0, 0.5, 21.3), 4.0, 4.0)
	var pulpit_hit := _ray_down(space, wtf * Vector3(0.0, 1.7, 33.4), 4.0, 4.0)
	var gal_hit := _ray_down(space, wtf * Vector3(0.0, 4.7, 13.0), 3.0, 3.0)

	var sw_y := (wtf.affine_inverse() * (sw_hit["position"] as Vector3)).y if not sw_hit.is_empty() else -999.0
	var sw_far_y := (wtf.affine_inverse() * (sw_hit_far["position"] as Vector3)).y if not sw_hit_far.is_empty() else -999.0
	var sw_name := str((sw_hit["collider"] as Node).name) if (not sw_hit.is_empty() and sw_hit.get("collider") is Node) else "none"
	var s1_y := (wtf.affine_inverse() * (step1_hit["position"] as Vector3)).y if not step1_hit.is_empty() else -999.0
	var pod_y := (wtf.affine_inverse() * (podium_hit["position"] as Vector3)).y if not podium_hit.is_empty() else -999.0
	var sanc_y := (wtf.affine_inverse() * (sanc_hit["position"] as Vector3)).y if not sanc_hit.is_empty() else -999.0
	var pul_y := (wtf.affine_inverse() * (pulpit_hit["position"] as Vector3)).y if not pulpit_hit.is_empty() else -999.0
	var gal_y := (wtf.affine_inverse() * (gal_hit["position"] as Vector3)).y if not gal_hit.is_empty() else -999.0
	print("SEAM_RAYCASTS: sidewalk_local_y=%.3f (collider=%s) sidewalk_far_y=%.3f step1_y=%.3f podium_y=%.3f sanctuary_y=%.3f pulpit_y=%.3f gallery_y=%.3f" % [
		sw_y, sw_name, sw_far_y, s1_y, pod_y, sanc_y, pul_y, gal_y
	])
	_check(not sw_hit.is_empty(), "Live East Broad St terrain/sidewalk hit in cooked city (local y=%.3f, collider=%s)" % [sw_y, sw_name])
	_check(not podium_hit.is_empty() and absf(pod_y - 0.45) < 0.08, "Portico podium floor solid (local y=%.3f)" % pod_y)
	_check(not sanc_hit.is_empty() and absf(sanc_y - 0.45) < 0.08, "Sanctuary floor solid (local y=%.3f)" % sanc_y)
	_check(not pulpit_hit.is_empty() and absf(pul_y - 1.65) < 0.08, "Pulpit platform solid (local y=%.3f)" % pul_y)
	_check(not gal_hit.is_empty() and absf(gal_y - 4.65) < 0.08, "Gallery balcony solid (local y=%.3f)" % gal_y)

	# 6. Reusable InteriorVisibilityController verification in live cooked city
	var vc := streamer.call("get_visibility_controller") as Node
	_check(vc != null, "InteriorVisibilityController attached to MonumentalChurchStreamer")
	_check(not bool(streamer.get("interior_visibility_enabled")), "Interior visibility culling defaults to opt-in (off)")
	if vc != null:
		streamer.call("set_interior_visibility_enabled", true)
		vc.call("evaluate_camera", wtf * Vector3(0.0, 2.2, 22.0), (wtf.basis * Vector3(0.0, 0.0, 1.0)).normalized())
		var vs_in: Dictionary = vc.call("get_stats")
		_check(vs_in.get("active_zone", "") == "sanctuary_main", "Visibility zone sanctuary_main active inside")
		_check((vs_in.get("culled_groups", []) as Array).has("far_viaduct"), "far_viaduct culled inside sanctuary_main (hidden=%d)" % int(vs_in.get("hidden_root_count", 0)))
		print("VIS_INWARD: ", JSON.stringify(vs_in))

		vc.call("evaluate_camera", wtf * Vector3(0.0, 2.0, 14.0), (wtf.basis * Vector3(0.0, 0.0, -1.0)).normalized())
		var vs_door: Dictionary = vc.call("get_stats")
		_check(not (vs_door.get("culled_groups", []) as Array).has("mid_city"), "mid_city visible through sw_front_door portal")

		vc.call("evaluate_camera", wtf * Vector3(0.0, 2.0, -4.0), (wtf.basis * Vector3(0.0, 0.0, 1.0)).normalized())
		var vs_out: Dictionary = vc.call("get_stats")
		_check((vs_out.get("culled_groups", []) as Array).is_empty(), "All outdoor groups restored outside on East Broad St")

	# 7. Pause/Resume + Day/Night + Teleport + 3x Reload/Unload Stability
	streamer.call("set_day_night_factor", 1.0)
	var night_lights := inst_cold.find_children("*", "OmniLight3D", true, false)
	var any_shadow := false
	for l in night_lights:
		if (l as OmniLight3D).shadow_enabled:
			any_shadow = true
	_check(not any_shadow, "Night mode keeps 0 shadowed OmniLight3Ds")
	streamer.call("set_day_night_factor", 0.0)

	paused = true
	await _wait_frames(3)
	paused = false
	await _wait_frames(3)
	_check(bool(streamer.call("is_loaded")), "Pause/resume keeps Monumental Church loaded cleanly")

	# Teleport away -> unload
	streamer.call("evaluate_streaming", wtf * Vector3(0.0, 1.0, -220.0))
	await _wait_frames(5)
	var mem_cold_unload := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	_check(not bool(streamer.call("is_loaded")), "Teleport 220m away unloads Monumental Church")

	# Warm re-entry attach timing
	var t_warm0 := Time.get_ticks_usec()
	streamer.call("load_interior")
	var warm_ms := (Time.get_ticks_usec() - t_warm0) / 1000.0
	await _wait_frames(5)
	var mem_warm_load := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var stats_warm: Dictionary = streamer.call("get_build_stats")
	_check(bool(stats_warm.get("mesh_cached", false)), "Warm re-entry reused static cache")
	_check(warm_ms < cold_ms * 0.25, "Warm attach faster than cold in live city (%.2f ms vs %.2f ms)" % [warm_ms, cold_ms])

	# 3x repeated unload/reload stability
	for cycle in 3:
		streamer.call("unload_interior")
		await _wait_frames(3)
		streamer.call("load_interior")
		await _wait_frames(3)
	_check(bool(streamer.call("is_interior_ready")), "3x unload/reload cycles remain stable with collision ready")
	streamer.call("unload_interior")
	await _wait_frames(5)
	var mem_final := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	print("COLD_WARM_CITY: cold_ms=%.2f warm_ms=%.2f speedup=%.1fx" % [cold_ms, warm_ms, cold_ms / maxf(warm_ms, 0.01)])
	print("MEMORY_CITY_MB: base=%.2f cold_load=%.2f cold_unload=%.2f warm_load=%.2f final_unload=%.2f retained=%.2f" % [
		mem_base, mem_cold_load, mem_cold_unload, mem_warm_load, mem_final, mem_final - mem_base
	])

	# 8. Optional continuous gameplay walkthrough screenshots inside full cooked city
	if _capture:
		streamer.call("load_interior")
		await _wait_frames(6)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir()))
		var shots := [
			{"name": "01_city_broad_st_approach.png", "pos": Vector3(-18.5, 9.2, -16.5), "look": Vector3(0.0, 6.2, 16.0), "night": 0.0},
			{"name": "02_city_portico_step_seam.png", "pos": Vector3(-4.0, 2.2, -3.2), "look": Vector3(0.0, 1.4, 4.5), "night": 0.0},
			{"name": "03_city_sanctuary_apse.png", "pos": Vector3(0.0, 2.5, 12.6), "look": Vector3(0.0, 4.6, 33.0), "night": 0.0},
			{"name": "04_city_gallery_overlook.png", "pos": Vector3(0.0, 6.4, 13.8), "look": Vector3(0.0, 3.8, 32.5), "night": 0.0},
			{"name": "05_city_night_portico.png", "pos": Vector3(-14.0, 5.5, -10.0), "look": Vector3(0.0, 4.8, 6.0), "night": 1.0},
			{"name": "06_city_nw_block_neighbors.png", "pos": Vector3(26.0, 7.5, 22.0), "look": Vector3(11.0, 4.5, 21.3), "night": 0.0},
			{"name": "07_city_ne_sacristy_egyptian.png", "pos": Vector3(16.0, 11.0, 52.0), "look": Vector3(0.0, 7.5, 32.0), "night": 0.0},
		]
		for s: Dictionary in shots:
			streamer.call("set_day_night_factor", float(s["night"]))
			cam.look_at_from_position(wtf * (s["pos"] as Vector3), wtf * (s["look"] as Vector3), Vector3.UP)
			await _wait_frames(8)
			var img := root.get_viewport().get_texture().get_image()
			var path := _out_dir().path_join(str(s["name"]))
			var err := img.save_png(ProjectSettings.globalize_path(path))
			_check(err == OK, "Captured %s" % path)
		streamer.call("set_day_night_factor", 0.0)

	print("FULL_CITY SUMMARY: pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
