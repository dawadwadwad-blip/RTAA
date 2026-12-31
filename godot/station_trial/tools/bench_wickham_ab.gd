extends SceneTree
## Controlled alternating A/B benchmark comparing the full cooked city
## (richmond_free_drive.tscn) with Wickham House enabled vs. original GIS shell only.
##
## Uses identical camera poses, 1280x720 resolution, VSync OFF, fixed midday time,
## traffic state, and driving route across 3 alternating rounds:
##   Round 1: A -> B | Round 2: B -> A | Round 3: A -> B
##
## Also measures cold/warm attachment latency, CPU/GPU render times, draw calls,
## primitives, and retained static memory after unload.

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const STREAMER_SCRIPT := preload("res://interiors/wickham_house/wickham_house_streamer.gd")
const OUT_DIR := "res://outputs/wickham_ab_bench"

const WARMUP_FRAMES := 10
const MEASURE_FRAMES := 45
const ROUNDS := 3

func _init() -> void:
	call_deferred("_run")

static func _pct(sorted_vals: Array[float], p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := clampi(int(ceil(sorted_vals.size() * p)) - 1, 0, sorted_vals.size() - 1)
	return sorted_vals[idx]

static func _stats(vals: Array[float]) -> Dictionary:
	if vals.is_empty():
		return {"avg": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
	var s: Array[float] = vals.duplicate()
	s.sort()
	var total := 0.0
	for v in s:
		total += v
	return {
		"avg": total / float(s.size()),
		"p50": _pct(s, 0.50),
		"p95": _pct(s, 0.95),
		"p99": _pct(s, 0.99),
		"max": s[s.size() - 1],
	}

func _sample_frames(n: int, step_fn: Callable = Callable()) -> Dictionary:
	var frame_ms: Array[float] = []
	var cpu_ms: Array[float] = []
	var gpu_ms: Array[float] = []
	var dc_sum := 0.0
	var prim_sum := 0.0
	var vp_rid := root.get_viewport_rid()

	for w in range(WARMUP_FRAMES):
		if step_fn.is_valid():
			step_fn.call(float(w) / float(max(1, WARMUP_FRAMES)))
		await process_frame

	var last_t := Time.get_ticks_usec()
	for i in range(n):
		if step_fn.is_valid():
			step_fn.call(float(i) / float(max(1, n - 1)))
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - last_t) / 1000.0)
		last_t = now
		cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(vp_rid))
		gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
		dc_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prim_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

	var cnt := float(max(1, frame_ms.size()))
	return {
		"frame_ms": frame_ms,
		"cpu_ms": cpu_ms,
		"gpu_ms": gpu_ms,
		"draw_calls": dc_sum / cnt,
		"prims": prim_sum / cnt,
	}

func _merge_samples(dst: Dictionary, src: Dictionary) -> void:
	dst["frame_ms"].append_array(src["frame_ms"])
	dst["cpu_ms"].append_array(src["cpu_ms"])
	dst["gpu_ms"].append_array(src["gpu_ms"])
	dst["dc_list"].append(float(src["draw_calls"]))
	dst["prim_list"].append(float(src["prims"]))

func _new_bucket() -> Dictionary:
	return {
		"frame_ms": [] as Array[float],
		"cpu_ms": [] as Array[float],
		"gpu_ms": [] as Array[float],
		"dc_list": [] as Array[float],
		"prim_list": [] as Array[float],
	}

func _summarize_bucket(b: Dictionary) -> Dictionary:
	var dc_avg := 0.0
	for v in b["dc_list"]:
		dc_avg += float(v)
	if not b["dc_list"].is_empty():
		dc_avg /= float(b["dc_list"].size())
	var pr_avg := 0.0
	for v in b["prim_list"]:
		pr_avg += float(v)
	if not b["prim_list"].is_empty():
		pr_avg /= float(b["prim_list"].size())
	return {
		"frame": _stats(b["frame_ms"]),
		"cpu": _stats(b["cpu_ms"]),
		"gpu": _stats(b["gpu_ms"]),
		"draw_calls": dc_avg,
		"prims": pr_avg,
		"samples": b["frame_ms"].size(),
	}

func _make_gis_proxy(streamer: Node3D) -> MeshInstance3D:
	## Simple proxy box representing the original GIS 224601769 footprint shell
	## (20.88 x 9.4 x 15.0 m) when Wickham House interior is unloaded.
	var mi := MeshInstance3D.new()
	mi.name = "GIS_Shell_Proxy_224601769"
	var bm := BoxMesh.new()
	bm.size = Vector3(20.88, 9.4, 15.0)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("b6a892")
	mat.roughness = 0.92
	mi.material_override = mat
	mi.position = Vector3(0.0, 4.7, 7.5)
	streamer.add_child(mi)
	return mi

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	var t_city0 := Time.get_ticks_usec()
	var packed := load(CITY_SCENE) as PackedScene
	if packed == null:
		printerr("FAIL: Could not load ", CITY_SCENE)
		quit(1)
		return
	var city: Node3D = packed.instantiate() as Node3D
	root.add_child(city)
	for i in range(18):
		await process_frame
	var city_load_ms := float(Time.get_ticks_usec() - t_city0) / 1000.0

	var fd: Node = city.get_node_or_null("FreeDrive")
	var cam: Camera3D = fd.get("camera") as Camera3D if fd != null else null
	var truck: Node3D = fd.get("body") as Node3D if fd != null else null
	if fd == null or cam == null:
		printerr("FAIL: Missing FreeDrive or camera")
		quit(1)
		return

	# Check whether vcu_health_campus.gd already mounted WickhamHouseStreamer_224601769
	var existing_streamers := city.find_children("WickhamHouseStreamer_224601769", "", true, false)
	var duplicate_count_initial := existing_streamers.size()
	var streamer: Node3D
	var auto_mounted := false
	if existing_streamers.size() >= 1:
		streamer = existing_streamers[0] as Node3D
		auto_mounted = true
		# Clean up any accidental extra instance so we benchmark exactly 1
		for k in range(1, existing_streamers.size()):
			existing_streamers[k].queue_free()
	else:
		streamer = STREAMER_SCRIPT.new() as Node3D
		streamer.name = "WickhamHouseStreamer_224601769"
		city.add_child(streamer)

	streamer.set("auto_stream", false)
	streamer.call("unload_interior")
	for i in range(6):
		await process_frame

	# Lock time of day to midday (12.0) and interior lighting to daytime (0.0)
	var dnc := city.find_child("DayNightCycle", true, false)
	if dnc != null and dnc.has_method("set_time"):
		dnc.call("set_time", 12.0)
	streamer.call("set_day_night_factor", 0.0)

	# Park Gladys at approach start so GISLayers streams the 1015 E Clay Street neighborhood
	if truck != null:
		truck.global_position = streamer.to_global(Vector3(0.0, 1.5, -18.0))
		if truck is RigidBody3D:
			(truck as RigidBody3D).linear_velocity = Vector3.ZERO
	for i in range(25):
		await physics_frame

	var gis_proxy := _make_gis_proxy(streamer)
	gis_proxy.visible = true

	var origin: Vector3 = streamer.global_position
	print("=== WICKHAM A/B BENCHMARK START ===")
	print("GPU=%s | API=%s | RES=1280x720 | VSYNC=OFF" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()])
	print("CITY_LOAD_MS=%.1f | AUTO_MOUNTED=%s | INITIAL_STREAMER_COUNT=%d" % [city_load_ms, str(auto_mounted), duplicate_count_initial])

	# --- 1. Cold & Warm Attachment Latency + Retained Memory ---
	var mem_baseline_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	gis_proxy.visible = false
	var t_cold0 := Time.get_ticks_usec()
	streamer.call("load_interior")
	var cold_attach_ms := float(Time.get_ticks_usec() - t_cold0) / 1000.0
	for i in range(6):
		await physics_frame
	var cold_stats: Dictionary = streamer.call("get_build_stats")
	var mem_after_cold_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	streamer.call("unload_interior")
	gis_proxy.visible = true
	for i in range(12):
		await process_frame
	var mem_after_unload_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	gis_proxy.visible = false
	var t_warm0 := Time.get_ticks_usec()
	streamer.call("load_interior")
	var warm_attach_ms := float(Time.get_ticks_usec() - t_warm0) / 1000.0
	for i in range(6):
		await physics_frame
	var warm_stats: Dictionary = streamer.call("get_build_stats")
	var mem_after_warm_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	streamer.call("unload_interior")
	gis_proxy.visible = true
	for i in range(12):
		await process_frame
	var mem_after_warm_unload_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	print("ATTACH_COLD_MS=%.2f | mats_ms=%.2f | build_ms=%.2f | flush_ms=%.2f | mesh_cached=%s" % [
		cold_attach_ms, float(cold_stats.get("mats_ms", -1.0)), float(cold_stats.get("build_ms", -1.0)),
		float(cold_stats.get("flush_ms", -1.0)), str(cold_stats.get("mesh_cached", false))
	])
	print("ATTACH_WARM_MS=%.2f | mats_ms=%.2f | build_ms=%.2f | flush_ms=%.2f | mesh_cached=%s" % [
		warm_attach_ms, float(warm_stats.get("mats_ms", -1.0)), float(warm_stats.get("build_ms", -1.0)),
		float(warm_stats.get("flush_ms", -1.0)), str(warm_stats.get("mesh_cached", false))
	])
	print("MEMORY_MB: baseline=%.2f | after_cold=%.2f | after_unload=%.2f (retained=%.2f) | after_warm=%.2f | after_warm_unload=%.2f (retained=%.2f)" % [
		mem_baseline_mb, mem_after_cold_mb, mem_after_unload_mb, mem_after_unload_mb - mem_baseline_mb,
		mem_after_warm_mb, mem_after_warm_unload_mb, mem_after_warm_unload_mb - mem_baseline_mb
	])

	# --- 2. Controlled Alternating A/B Rounds ---
	var poses := {
		"ext_clay_approach": [Vector3(-8.5, 4.2, -13.5), Vector3(0.0, 3.8, 1.0)],
		"ext_portico_front": [Vector3(0.0, 2.2, -9.0), Vector3(0.0, 3.0, 0.0)],
		"ext_east_corner": [Vector3(-16.0, 4.5, 4.0), Vector3(0.0, 4.0, 6.0)],
	}
	var results := {
		"gis_only": {},
		"wickham_on": {},
	}
	for pk in poses.keys():
		results["gis_only"][pk] = _new_bucket()
		results["wickham_on"][pk] = _new_bucket()
	results["gis_only"]["driving_route"] = _new_bucket()
	results["wickham_on"]["driving_route"] = _new_bucket()
	var interior_bucket := _new_bucket()

	for r in range(ROUNDS):
		var order := ["gis_only", "wickham_on"] if (r % 2 == 0) else ["wickham_on", "gis_only"]
		for arm in order:
			if arm == "wickham_on":
				gis_proxy.visible = false
				streamer.call("load_interior")
				streamer.call("set_day_night_factor", 0.0)
			else:
				streamer.call("unload_interior")
				gis_proxy.visible = true
			for s in range(8):
				await process_frame

			# Fixed exterior viewpoints
			for pk in poses.keys():
				var p: Array = poses[pk]
				cam.look_at_from_position(streamer.to_global(p[0]), streamer.to_global(p[1]), Vector3.UP)
				var smp := await _sample_frames(MEASURE_FRAMES)
				_merge_samples(results[arm][pk], smp)

			# Driving route along East Clay St (z = -38 -> -10)
			var drive_step := func(t: float) -> void:
				var z := lerpf(-38.0, -10.0, t)
				if truck != null:
					truck.global_position = streamer.to_global(Vector3(0.0, 1.5, z))
					if truck is RigidBody3D:
						(truck as RigidBody3D).linear_velocity = Vector3.ZERO
				cam.look_at_from_position(streamer.to_global(Vector3(-4.0, 4.0, z - 8.5)), streamer.to_global(Vector3(0.0, 3.0, z + 6.0)), Vector3.UP)
			var dsmp := await _sample_frames(MEASURE_FRAMES, drive_step)
			_merge_samples(results[arm]["driving_route"], dsmp)

			# Separate interior traversal benchmark (Wickham ON only)
			if arm == "wickham_on":
				var int_step := func(t: float) -> void:
					if t < 0.33:
						var u := t / 0.33
						cam.look_at_from_position(
							streamer.to_global(Vector3(0.0, 2.9, lerpf(-3.0, 3.5, u))),
							streamer.to_global(Vector3(0.0, 3.0, 9.0)),
							Vector3.UP
						)
					elif t < 0.66:
						var u := (t - 0.33) / 0.33
						cam.look_at_from_position(
							streamer.to_global(Vector3(lerpf(-1.85, -1.95, u), 3.05, lerpf(1.2, 8.1, u))),
							streamer.to_global(Vector3(0.2, 2.9, 17.5)),
							Vector3.UP
						)
					else:
						var u := (t - 0.66) / 0.34
						cam.look_at_from_position(
							streamer.to_global(Vector3(-1.8, 7.6, lerpf(1.1, 4.0, u))),
							streamer.to_global(Vector3(0.6, 5.2, 7.0)),
							Vector3.UP
						)
				var ismp := await _sample_frames(MEASURE_FRAMES, int_step)
				_merge_samples(interior_bucket, ismp)

		print("ROUND_%d_COMPLETE" % (r + 1))

	# Print summary table & save JSON
	var out := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"city_load_ms": city_load_ms,
		"auto_mounted": auto_mounted,
		"initial_streamer_count": duplicate_count_initial,
		"attach_cold_ms": cold_attach_ms,
		"attach_warm_ms": warm_attach_ms,
		"memory_mb": {
			"baseline": mem_baseline_mb,
			"after_cold": mem_after_cold_mb,
			"after_unload": mem_after_unload_mb,
			"retained_after_cold_unload": mem_after_unload_mb - mem_baseline_mb,
			"after_warm": mem_after_warm_mb,
			"after_warm_unload": mem_after_warm_unload_mb,
			"retained_after_warm_unload": mem_after_warm_unload_mb - mem_baseline_mb,
		},
		"scenarios": {},
	}

	var all_keys := ["ext_clay_approach", "ext_portico_front", "ext_east_corner", "driving_route"]
	for sk in all_keys:
		var sa := _summarize_bucket(results["gis_only"][sk])
		var sb := _summarize_bucket(results["wickham_on"][sk])
		var d_avg := float(sb["frame"]["avg"]) - float(sa["frame"]["avg"])
		var d_p95 := float(sb["frame"]["p95"]) - float(sa["frame"]["p95"])
		var d_dc := float(sb["draw_calls"]) - float(sa["draw_calls"])
		var d_gpu := float(sb["gpu"]["avg"]) - float(sa["gpu"]["avg"])
		var d_cpu := float(sb["cpu"]["avg"]) - float(sa["cpu"]["avg"])
		out["scenarios"][sk] = {"gis_only": sa, "wickham_on": sb, "delta_avg_ms": d_avg, "delta_p95_ms": d_p95, "delta_draw_calls": d_dc}
		print("SCENARIO %s | A(GIS) avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f cpu=%.2f gpu=%.2f dc=%.0f prims=%.0f" % [
			sk, sa["frame"]["avg"], sa["frame"]["p50"], sa["frame"]["p95"], sa["frame"]["p99"], sa["frame"]["max"],
			sa["cpu"]["avg"], sa["gpu"]["avg"], sa["draw_calls"], sa["prims"]
		])
		print("SCENARIO %s | B(WCK) avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f cpu=%.2f gpu=%.2f dc=%.0f prims=%.0f" % [
			sk, sb["frame"]["avg"], sb["frame"]["p50"], sb["frame"]["p95"], sb["frame"]["p99"], sb["frame"]["max"],
			sb["cpu"]["avg"], sb["gpu"]["avg"], sb["draw_calls"], sb["prims"]
		])
		print("DELTA    %s | avg=%+.2f ms | p95=%+.2f ms | cpu=%+.2f ms | gpu=%+.2f ms | dc=%+.0f" % [
			sk, d_avg, d_p95, d_cpu, d_gpu, d_dc
		])

	var si := _summarize_bucket(interior_bucket)
	out["interior_traversal"] = si
	print("SCENARIO interior_traversal | B(WCK) avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f cpu=%.2f gpu=%.2f dc=%.0f prims=%.0f" % [
		si["frame"]["avg"], si["frame"]["p50"], si["frame"]["p95"], si["frame"]["p99"], si["frame"]["max"],
		si["cpu"]["avg"], si["gpu"]["avg"], si["draw_calls"], si["prims"]
	])

	var f := FileAccess.open(ProjectSettings.globalize_path(OUT_DIR + "/ab_results.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("=== WICKHAM A/B BENCHMARK COMPLETE ===")
	quit(0)
