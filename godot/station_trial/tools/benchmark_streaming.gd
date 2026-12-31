extends SceneTree
## Repeatable streaming benchmark on the cooked Free Drive world.
## Run with the rendered engine and RVA_STREAM_BENCH_OUT pointing at an existing
## directory (tools/benchmark_streaming.py wraps this and writes summary.md):
##   godot --path godot/station_trial --script res://tools/benchmark_streaming.gd
## Optional environment:
##   RVA_STREAM_BENCH_SCENARIOS=drive60,turnaround,teleport
##   RVA_STREAM_BENCH_RESOLUTION=1280x720
##   RVA_STREAM_BENCH_DRIVE_M=900
##   RVA_STREAM_BENCH_RETURN_M=500
##   RVA_STREAM_BENCH_MAIN_METERS (reuse profile-style early stop; 0 = full)

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CHUNK_STEP := 252.0
const CHUNK_X0 := -1377.8059
const CHUNK_Z0 := -938.60925
const HEADER := "frame,elapsed_ms,frame_ms,draw_ms,outside_ms,vp_cpu_ms,vp_gpu_ms,x_m,z_m,y_m,speed_mps,resident,pending,memory_mb,draw_calls,primitives,event,video_mb,texture_mb,objects,nodes,resources,orphans"

var out_dir := ""
var resolution := Vector2i(1280, 720)
var world: Node3D
var driver: Node
var stream: Node
var teleport: Node
var drive_state := {}

# Per-scenario sampling state.
var sampling := false
var scenario := ""
var scenario_start_us := 0
var previous_frame_us := 0
var draw_start_us := 0
var frame_times := PackedFloat64Array()
var draw_times := PackedFloat64Array()
var outside_times := PackedFloat64Array()
var rows := PackedStringArray()
var attaches: Array[Dictionary] = []
var latency_samples: Array[Dictionary] = []
var wanted_at := {}
var requested_at := {}
var attach_counts := {}
var cull_counts := {}
var first_wanted_scan_usec := 0
var hitches: Array[Dictionary] = []
var max_resident := 0
var max_pending := 0
var resident_sum := 0
var resident_samples := 0
var memory_start := 0
var memory_max := 0
var memory_end := 0
var video_max := 0
var video_start := 0
var texture_max := 0
var texture_start := 0
var counts_start := {}
var counts_end := {}
var event_label := ""
var failures: Array[String] = []
var has_request_signal := false
var has_detach_signal := false
var sample_stride_usec := 0
var resident_seen := {}
var inferred_detaches := 0
var session_ready_usec := 0


func _on_session_ready() -> void:
	session_ready_usec = Time.get_ticks_usec()


func _on_pre_draw() -> void:
	draw_start_us = Time.get_ticks_usec()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	out_dir = OS.get_environment("RVA_STREAM_BENCH_OUT")
	if DisplayServer.get_name() == "headless" or out_dir.is_empty() or not DirAccess.dir_exists_absolute(out_dir):
		fail("Use the rendered engine and set RVA_STREAM_BENCH_OUT to an existing directory.")
		return
	var res := OS.get_environment("RVA_STREAM_BENCH_RESOLUTION")
	if not res.is_empty() and res.contains("x"):
		var parts := res.to_lower().split("x")
		resolution = Vector2i(parts[0].to_int(), parts[1].to_int())
	if resolution.x <= 0 or resolution.y <= 0:
		resolution = Vector2i(1280, 720)
	root.size = resolution
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	Engine.max_fps = 60
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# Keep the streaming benchmark repeatable: ambient traffic collision and
	# density depend on time and would make the U-turn/teleport route vary.
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")

	var start_us := Time.get_ticks_usec()
	var scene := load(SCENE) as PackedScene
	if scene == null:
		fail("Could not load " + SCENE)
		return
	world = scene.instantiate() as Node3D
	stream = world.get_node("GISLayers")
	driver = world.get_node("FreeDrive")
	driver.session_ready.connect(_on_session_ready, CONNECT_ONE_SHOT)
	root.add_child(world)
	has_request_signal = stream.has_signal("cell_requested")
	has_detach_signal = stream.has_signal("cell_detached")
	# Wait for the full _ready sequence: spawn, content setup, compatibility
	# shader prewarm and the debug teleport panel.
	var wait_frames := 0
	while session_ready_usec == 0 and wait_frames < 1200:
		await process_frame
		wait_frames += 1
	if not driver.initialized or session_ready_usec == 0:
		fail("The Free Drive world did not initialize.")
		return
	teleport = driver.get_node_or_null("DevTeleport")
	var ready_ms := float(session_ready_usec - start_us) / 1000.0
	await ticks(4)
	await RenderingServer.frame_post_draw
	var settle_ticks := await _wait_settle(1200)
	var startup := {
		"scene_load_to_initialized_ms": snappedf(ready_ms, 0.01),
		"settle_after_ready_ticks": settle_ticks,
		"settle_after_ready_ms": snappedf(float(settle_ticks) * 1000.0 / Engine.physics_ticks_per_second, 0.1),
		"resident_after_settle": stream.loaded_paths().size(),
		"pending_after_settle": stream.pending_count(),
		"static_memory_mb": snappedf(float(OS.get_static_memory_usage()) / 1e6, 0.01),
		"video_memory_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, 0.01),
		"texture_memory_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, 0.01),
		"object_counts": _mem_counts(),
	}
	var output_size := root.get_texture().get_size()
	var report := {
		"schema": "rva-stream-benchmark/1",
		"godot": Engine.get_version_info().string,
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"scene": SCENE,
		"scene_sha256": FileAccess.get_sha256(SCENE),
		"window_px": [root.size.x, root.size.y],
		"viewport_px": [output_size.x, output_size.y],
		"render_scale_3d": root.scaling_3d_scale,
		"graphics_mode": _graphics_mode(),
		"traffic_enabled": false,
		"dev_teleport_available": teleport != null,
		"engine_fps_cap": Engine.max_fps,
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"physics_hz": Engine.physics_ticks_per_second,
		"load_radius_m": stream.load_radius_m,
		"unload_margin_m": stream.unload_margin_m,
		"async_attach_per_frame": stream.async_attach_per_frame,
		"landmark_load_margin_m": stream.landmark_load_margin_m,
		"has_cell_requested_signal": has_request_signal,
		"has_cell_detached_signal": has_detach_signal,
		"startup": startup,
		"scenarios": {},
		"failures": [],
	}
	if stream.has_method("metrics"):
		report["streamer_metrics"] = stream.metrics()

	var requested := OS.get_environment("RVA_STREAM_BENCH_SCENARIOS")
	if requested.is_empty():
		requested = "drive60,turnaround,teleport"
	var names := requested.split(",", false)
	# Cold/warm mode: run every requested scenario once (cold), then repeat
	# the identical sequence in the same process (warm: shader programs and
	# resources already compiled/uploaded) under "<name>-warm" labels.
	var cold_warm := OS.get_environment("RVA_STREAM_BENCH_COLD_WARM") == "1"
	var jobs: Array = []
	for name: String in names:
		jobs.append([name.strip_edges(), name.strip_edges()])
	if cold_warm:
		for name: String in names:
			var base := name.strip_edges()
			jobs.append([base, base + "-warm"])
	var all_passed := true
	for job: Array in jobs:
		var label := String(job[1])
		var result: Dictionary
		match String(job[0]):
			"drive60":
				result = await scenario_drive60(label)
			"turnaround":
				result = await scenario_turnaround(label)
			"teleport":
				result = await scenario_teleport(label)
			_:
				result = {"label": label, "passed": false, "failures": ["Unknown scenario " + label]}
				failures = ["Unknown scenario " + label]
		report.scenarios[label] = result
		if not bool(result.get("passed", false)):
			all_passed = false
			report.failures.append(label + ": " + ", ".join(result.get("failures", [])))
		var summary_write := FileAccess.open(out_dir.path_join("benchmark.json"), FileAccess.WRITE)
		if summary_write == null:
			fail("Could not write benchmark.json")
			return
		summary_write.store_string(JSON.stringify(report, "  ", false) + "\n")
		summary_write.close()
	print("BENCH: ", JSON.stringify({"startup": startup, "scenarios": report.scenarios, "failures": report.failures}))
	_release_drive()
	quit(0 if all_passed else 1)


func _graphics_mode() -> String:
	if not driver.sun.shadow_enabled:
		return "Low"
	return "Laptop" if driver.get("laptop_mode") else "Normal"


func ticks(count: int) -> void:
	for _index: int in range(count):
		await physics_frame


func _env_float(key: String, fallback: float) -> float:
	var value := OS.get_environment(key)
	return value.to_float() if value.is_valid_float() else fallback


# ---------------------------------------------------------------------------
# Sampling


func _begin_scenario(label: String) -> void:
	scenario = label
	frame_times.clear()
	draw_times.clear()
	outside_times.clear()
	rows = PackedStringArray([HEADER])
	attaches.clear()
	latency_samples.clear()
	wanted_at.clear()
	requested_at.clear()
	attach_counts.clear()
	cull_counts.clear()
	resident_seen.clear()
	for path: String in stream.loaded_paths():
		resident_seen[path] = true
	inferred_detaches = 0
	hitches.clear()
	failures.clear()
	max_resident = 0
	max_pending = 0
	resident_sum = 0
	resident_samples = 0
	memory_start = OS.get_static_memory_usage()
	memory_max = memory_start
	memory_end = memory_start
	counts_start = _mem_counts()
	video_start = int(counts_start.video)
	video_max = video_start
	texture_start = int(counts_start.texture)
	texture_max = texture_start
	event_label = "start"
	scenario_start_us = Time.get_ticks_usec()
	previous_frame_us = 0
	draw_start_us = 0
	first_wanted_scan_usec = 0
	sampling = true
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_sample_frame)
	if not stream.cell_attached.is_connected(_on_attached):
		stream.cell_attached.connect(_on_attached)
	if has_request_signal and not stream.cell_requested.is_connected(_on_requested):
		stream.cell_requested.connect(_on_requested)
	if has_detach_signal and not stream.cell_detached.is_connected(_on_detached):
		stream.cell_detached.connect(_on_detached)


func _end_scenario() -> Dictionary:
	sampling = false
	if RenderingServer.frame_pre_draw.is_connected(_on_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_pre_draw)
	if RenderingServer.frame_post_draw.is_connected(_sample_frame):
		RenderingServer.frame_post_draw.disconnect(_sample_frame)
	if stream.cell_attached.is_connected(_on_attached):
		stream.cell_attached.disconnect(_on_attached)
	if has_request_signal and stream.cell_requested.is_connected(_on_requested):
		stream.cell_requested.disconnect(_on_requested)
	if has_detach_signal and stream.cell_detached.is_connected(_on_detached):
		stream.cell_detached.disconnect(_on_detached)
	memory_end = OS.get_static_memory_usage()
	counts_end = _mem_counts()
	var trace := FileAccess.open(out_dir.path_join(scenario + ".csv"), FileAccess.WRITE)
	if trace != null:
		trace.store_string("\n".join(rows) + "\n")
		trace.close()
	var stats := _frame_stats()
	var attach_by_kind := {}
	for rec: Dictionary in attaches:
		var kind: String = rec.kind
		if not attach_by_kind.has(kind):
			attach_by_kind[kind] = {"count": 0, "attach_ms": [], "wait_ms": []}
		var bucket: Dictionary = attach_by_kind[kind]
		bucket.count = int(bucket.count) + 1
		bucket.attach_ms.append(rec.attach_ms)
		if rec.has("wait_ms") and rec.wait_ms != null:
			bucket.wait_ms.append(rec.wait_ms)
	for kind: String in attach_by_kind:
		var entry: Dictionary = attach_by_kind[kind]
		var attach_values: Array = entry.attach_ms
		var wait_values: Array = entry.wait_ms
		attach_by_kind[kind] = {
			"count": entry.count,
			"attach_ms_p50": _percentile_of(attach_values, 0.50),
			"attach_ms_p95": _percentile_of(attach_values, 0.95),
			"attach_ms_max": _percentile_of(attach_values, 1.0),
			"wait_ms_p50": _percentile_of(wait_values, 0.50),
			"wait_ms_p95": _percentile_of(wait_values, 0.95),
			"wait_ms_max": _percentile_of(wait_values, 1.0),
		}
	var waits: Array = []
	var loads: Array = []
	for sample: Dictionary in latency_samples:
		if sample.has("wait_ms"):
			waits.append(sample.wait_ms)
		if sample.has("request_ms"):
			loads.append(sample.request_ms)
	var max_attach_per_path := 0
	var reloaded_paths := 0
	for path: String in attach_counts:
		max_attach_per_path = maxi(max_attach_per_path, attach_counts[path])
		if attach_counts[path] > 1:
			reloaded_paths += 1
	var culls := 0
	if has_detach_signal:
		for path: String in cull_counts:
			culls += cull_counts[path]
	else:
		_track_resident()
		culls = inferred_detaches
	var result := {
		"label": scenario,
		"frames": frame_times.size(),
		"wall_seconds": snappedf(float(Time.get_ticks_usec() - scenario_start_us) / 1e6, 0.01),
		"fps_mean": snappedf(float(frame_times.size()) / maxf(0.001, float(Time.get_ticks_usec() - scenario_start_us) / 1e6), 0.01),
		"frame_ms": stats,
		"memory_mb": {
			"start": snappedf(float(memory_start) / 1e6, 0.01),
			"max": snappedf(float(memory_max) / 1e6, 0.01),
			"end": snappedf(float(memory_end) / 1e6, 0.01),
			"peak_delta": snappedf(float(memory_max - memory_start) / 1e6, 0.01),
		},
		"video_memory_mb": {
			"start": snappedf(float(video_start) / 1e6, 0.01),
			"max": snappedf(float(video_max) / 1e6, 0.01),
			"end": snappedf(float(counts_end.video) / 1e6, 0.01),
		},
		"texture_memory_mb": {
			"start": snappedf(float(texture_start) / 1e6, 0.01),
			"max": snappedf(float(texture_max) / 1e6, 0.01),
			"end": snappedf(float(counts_end.texture) / 1e6, 0.01),
		},
		"object_counts": {
			"start": counts_start,
			"end": counts_end,
			"object_delta": int(counts_end.objects) - int(counts_start.objects),
			"node_delta": int(counts_end.nodes) - int(counts_start.nodes),
			"resource_delta": int(counts_end.resources) - int(counts_start.resources),
			"orphan_nodes_end": int(counts_end.orphans),
		},
		"active_chunks": {
			"max": max_resident,
			"mean": snappedf(float(resident_sum) / maxf(1.0, float(resident_samples)), 0.1),
			"end": stream.loaded_paths().size(),
		},
		"pending_max": max_pending,
		"loading_latency_ms": {
			"measured": latency_samples.size(),
			"wanted_to_attached_p50": _percentile_of(waits, 0.50),
			"wanted_to_attached_p95": _percentile_of(waits, 0.95),
			"wanted_to_attached_max": _percentile_of(waits, 1.0),
			"requested_to_attached_p50": _percentile_of(loads, 0.50),
			"requested_to_attached_p95": _percentile_of(loads, 0.95),
			"requested_to_attached_max": _percentile_of(loads, 1.0),
		},
		"attachments": {
			"total": attaches.size(),
			"by_kind": attach_by_kind,
			"reloaded_paths": reloaded_paths,
			"max_per_path": max_attach_per_path,
		},
		"attach_events": attaches.duplicate(),
		"detached_total": culls,
		"hitches_over_50ms": hitches,
		"failures": failures.duplicate(),
		"frame_trace": scenario + ".csv",
	}
	if stream.has_method("metrics"):
		result["streamer_metrics"] = stream.metrics()
	return result


func _frame_stats() -> Dictionary:
	if frame_times.is_empty():
		return {"p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0, "min": 0.0, "over_33ms": 0, "over_100ms": 0}
	var over_33 := 0
	var over_100 := 0
	var over_33_draw := 0
	var over_50_draw := 0
	var over_50 := 0
	var total := 0.0
	for index: int in range(frame_times.size()):
		var value: float = frame_times[index]
		total += value
		var draw_dominant: bool = index < draw_times.size() and draw_times[index] > outside_times[index]
		if value > 33.4:
			over_33 += 1
			if draw_dominant:
				over_33_draw += 1
		if value > 50.0:
			over_50 += 1
			if draw_dominant:
				over_50_draw += 1
		if value > 100.0:
			over_100 += 1
	var sorted: Array = []
	for value: float in frame_times:
		sorted.append(value)
	sorted.sort()
	var draw_sorted: Array = []
	for value: float in draw_times:
		draw_sorted.append(value)
	draw_sorted.sort()
	var outside_sorted: Array = []
	for value: float in outside_times:
		outside_sorted.append(value)
	outside_sorted.sort()
	return {
		"p50": _percentile_sorted(sorted, 0.50),
		"p95": _percentile_sorted(sorted, 0.95),
		"p99": _percentile_sorted(sorted, 0.99),
		"max": _percentile_sorted(sorted, 1.0),
		"min": snappedf(float(sorted[0]), 0.001),
		"mean": snappedf(total / frame_times.size(), 0.001),
		"over_33ms": over_33,
		"over_50ms": over_50,
		"over_100ms": over_100,
		"over_33ms_draw_dominant": over_33_draw,
		"over_50ms_draw_dominant": over_50_draw,
		"draw_ms_p50": _percentile_sorted(draw_sorted, 0.50),
		"draw_ms_p95": _percentile_sorted(draw_sorted, 0.95),
		"draw_ms_p99": _percentile_sorted(draw_sorted, 0.99),
		"draw_ms_max": _percentile_sorted(draw_sorted, 1.0),
		"outside_ms_p50": _percentile_sorted(outside_sorted, 0.50),
		"outside_ms_p95": _percentile_sorted(outside_sorted, 0.95),
		"outside_ms_p99": _percentile_sorted(outside_sorted, 0.99),
		"outside_ms_max": _percentile_sorted(outside_sorted, 1.0),
	}


func _mem_counts() -> Dictionary:
	return {
		"video": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"texture": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	}


func _percentile_sorted(sorted: Array, fraction: float) -> float:
	if sorted.is_empty():
		return 0.0
	return snappedf(float(sorted[clampi(ceili(sorted.size() * fraction) - 1, 0, sorted.size() - 1)]), 0.001)


func _percentile_of(values: Array, fraction: float) -> Variant:
	if values.is_empty():
		return null
	var sorted := values.duplicate()
	sorted.sort()
	return _percentile_sorted(sorted, fraction)


func _sample_frame() -> void:
	if not sampling:
		return
	var now := Time.get_ticks_usec()
	if previous_frame_us > 0:
		var ms := float(now - previous_frame_us) / 1000.0
		var draw_ms := float(now - draw_start_us) / 1000.0 if draw_start_us > 0 else 0.0
		draw_ms = clampf(draw_ms, 0.0, ms)
		var outside_ms := maxf(0.0, ms - draw_ms)
		frame_times.append(ms)
		draw_times.append(draw_ms)
		outside_times.append(outside_ms)
		var at: Vector3 = driver.body.position
		var resident: int = stream.loaded_paths().size()
		var pending: int = stream.pending_count()
		var memory := OS.get_static_memory_usage()
		max_resident = maxi(max_resident, resident)
		max_pending = maxi(max_pending, pending)
		resident_sum += resident
		resident_samples += 1
		memory_max = maxi(memory_max, memory)
		var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
		var texture := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
		video_max = maxi(video_max, int(video))
		texture_max = maxi(texture_max, int(texture))
		var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
		var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		var resources := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
		var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var primitives := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var vp_cpu := RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
		var vp_gpu := RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		rows.append("%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%d,%.2f,%d,%d,%s,%.2f,%.2f,%d,%d,%d,%d" % [
			frame_times.size(), float(now - scenario_start_us) / 1000.0, ms, draw_ms, outside_ms, vp_cpu, vp_gpu,
			at.x, at.z, at.y, float(driver.speed), resident, pending,
			float(memory) / 1e6, draws, primitives, event_label,
			float(video) / 1e6, float(texture) / 1e6, int(objects), int(nodes), int(resources), int(orphans)])
		if ms > 50.0:
			hitches.append({"frame": frame_times.size(), "elapsed_ms": snappedf(float(now - scenario_start_us) / 1000.0, 0.1),
				"ms": snappedf(ms, 0.001), "draw_ms": snappedf(draw_ms, 0.001), "outside_ms": snappedf(outside_ms, 0.001),
				"vp_cpu_ms": snappedf(vp_cpu, 0.001), "vp_gpu_ms": snappedf(vp_gpu, 0.001),
				"xz_m": [snappedf(at.x, 0.1), snappedf(at.z, 0.1)],
				"resident": resident, "pending": pending, "event": event_label})
		_track_resident()
		# Track when cells first become wanted so discovery-to-attach latency can
		# be compared across streamer implementations.
		_scan_wanted(now)
	previous_frame_us = now


func _track_resident() -> void:
	var current := {}
	for path: String in stream.loaded_paths():
		current[path] = true
	if not has_detach_signal:
		for path: String in resident_seen:
			if not current.has(path):
				inferred_detaches += 1
	resident_seen = current


func _scan_wanted(now: int) -> void:
	var focus: Vector3 = stream._focus
	var point := Vector2(focus.x, focus.z)
	var radius_base: float = stream.load_radius_m
	for entry: Dictionary in stream.cells:
		var path: String = entry.path
		if stream._resident.has(path) or stream._pending.has(path) or wanted_at.has(path):
			continue
		if stream._failed.has(path):
			continue
		var bounds: Rect2 = entry.bounds
		var nearest := point.clamp(bounds.position, bounds.end)
		var radius := radius_base + float(stream._margin(entry))
		if point.distance_to(nearest) <= radius:
			wanted_at[path] = now


func _on_requested(path: String, _kind: String) -> void:
	requested_at[path] = Time.get_ticks_usec()


func _on_attached(path: String, kind: String, elapsed_us: int) -> void:
	var now := Time.get_ticks_usec()
	var rec := {
		"path": path, "kind": kind, "attach_ms": snappedf(float(elapsed_us) / 1000.0, 0.001),
		"elapsed_ms": snappedf(float(now - scenario_start_us) / 1000.0, 0.1),
		"frame": Engine.get_process_frames(),
	}
	var sample := {"kind": kind, "path": path}
	if wanted_at.has(path):
		rec["wait_ms"] = snappedf(float(now - int(wanted_at[path])) / 1000.0, 0.1)
		sample["wait_ms"] = rec.wait_ms
	elif requested_at.has(path):
		rec["wait_ms"] = null
	if requested_at.has(path):
		rec["request_ms"] = snappedf(float(now - int(requested_at[path])) / 1000.0, 0.1)
		sample["request_ms"] = rec.request_ms
	if sample.has("wait_ms") or sample.has("request_ms"):
		latency_samples.append(sample)
	wanted_at.erase(path)
	requested_at.erase(path)
	attach_counts[path] = int(attach_counts.get(path, 0)) + 1
	attaches.append(rec)


func _on_detached(path: String, _kind: String) -> void:
	cull_counts[path] = int(cull_counts.get(path, 0)) + 1


# ---------------------------------------------------------------------------
# Driving helpers


func _release_drive() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _set_steer(steer: float) -> void:
	if steer > 0.02:
		Input.action_press("right", clampf(steer, 0.0, 1.0))
		Input.action_release("left")
	elif steer < -0.02:
		Input.action_press("left", clampf(-steer, 0.0, 1.0))
		Input.action_release("right")
	else:
		Input.action_release("left")
		Input.action_release("right")


func _heading() -> Vector3:
	var yaw: float = driver.yaw
	return Vector3(sin(yaw), 0.0, cos(yaw))


func _circuit() -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for xz: Array in driver.network.circuit_xz:
		curve.add_point(Vector3(float(xz[0]), 0.0, float(xz[1])))
	return curve


func _corner_speed_limit(curve: Curve3D, length: float, offset: float, direction: float, speed: float) -> float:
	var limit: float = float(driver.TOP_SPEED)
	var decel := 3.2
	var horizon := maxf(26.0, speed * speed / (2.0 * decel) + speed * 0.9)
	var d := 4.0
	while d < horizon:
		var a := curve.sample_baked(fposmod(offset + direction * d, length))
		var b := curve.sample_baked(fposmod(offset + direction * (d + 4.0), length))
		var c := curve.sample_baked(fposmod(offset + direction * (d + 9.0), length))
		var incoming := Vector2(b.x - a.x, b.z - a.z)
		var outgoing := Vector2(c.x - b.x, c.z - b.z)
		if incoming.length() > 0.05 and outgoing.length() > 0.05:
			var angle := absf(incoming.angle_to(outgoing))
			var corner_speed := limit
			if angle > 0.9:
				corner_speed = 7.5
			elif angle > 0.45:
				corner_speed = 9.5
			elif angle > 0.25:
				corner_speed = 14.0
			if corner_speed < limit:
				var entry := maxf(0.0, d - 2.0)
				limit = minf(limit, sqrt(corner_speed * corner_speed + 2.0 * decel * entry))
		d += 4.0
	return limit


func _drive_circuit_tick(curve: Curve3D, length: float, offset: float, direction: float) -> void:
	var at: Vector3 = driver.body.position
	var speed := absf(float(driver.speed))
	var lookahead := clampf(5.0 + speed * 0.5, 5.0, 15.0)
	var target := curve.sample_baked(fposmod(offset + direction * lookahead, length))
	var delta := target - at
	var desired := atan2(delta.x, delta.z)
	var error := wrapf(desired - float(driver.yaw), -PI, PI)
	var flat := maxf(2.0, Vector2(delta.x, delta.z).length())
	var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / maxf(5.5, flat))
	_set_steer(clampf(-wheel / 0.46, -1.0, 1.0))
	var goal := _corner_speed_limit(curve, length, offset, direction, speed)
	if float(driver.speed) < goal - 0.4:
		Input.action_press("gas", 1.0)
		Input.action_release("brake")
	elif float(driver.speed) > goal + 0.5:
		Input.action_press("brake", 1.0)
		Input.action_release("gas")
	else:
		Input.action_release("gas")
		Input.action_release("brake")


func _drive_state_for_current() -> Dictionary:
	if not drive_state.is_empty():
		return drive_state
	var curve := _circuit()
	var at: Vector3 = driver.body.position
	return {"curve": curve, "length": curve.get_baked_length(),
		"offset": curve.get_closest_offset(Vector3(at.x, 0.0, at.z))}


func _cell_key(at: Vector3) -> Vector2i:
	return Vector2i(floori((at.x - CHUNK_X0) / CHUNK_STEP), floori((at.z - CHUNK_Z0) / CHUNK_STEP))


func _note_boundary(at: Vector3, seen: Dictionary) -> bool:
	var key := _cell_key(at)
	if seen.has(key):
		return false
	seen[key] = true
	return true


func _step_drive_checks(previous: Vector3, held: int) -> Dictionary:
	var at: Vector3 = driver.body.position
	var ok := true
	var message := ""
	if not at.is_finite() or at.y < -10.0:
		ok = false
		message = "fell through the world at " + str(at)
	elif not is_finite(float(driver.road_height(at))):
		ok = false
		message = "no road collision under truck at " + str(at)
	var new_held := held
	if at.distance_to(previous) < 0.001:
		new_held += 1
	else:
		new_held = 0
	if new_held > 240 and ok:
		ok = false
		message = "truck stuck at " + str(at) + " on " + str(driver.last_road) + ": " + str(driver.boundary_message)
	return {"ok": ok, "message": message, "held": new_held}


func _road_under_truck() -> bool:
	var at: Vector3 = driver.body.position
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.5, at - Vector3.UP * 4.5,
		int(driver.STREET_MASK) | int(driver.SIDEWALK_LAYER))
	var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and absf(hit.position.y - at.y) < 0.8


# ---------------------------------------------------------------------------
# Scenarios


func _wait_settle(max_ticks: int) -> int:
	var stable := 0
	var last_count: int = stream.loaded_paths().size()
	for tick: int in range(max_ticks):
		await physics_frame
		var count: int = stream.loaded_paths().size()
		var busy: bool = stream.pending_count() > 0
		if stream.has_method("is_streaming"):
			busy = busy or bool(stream.is_streaming())
		if not busy and count == last_count:
			stable += 1
			if stable >= 30:
				return tick + 1
		else:
			stable = 0
		last_count = count
	return max_ticks


func _cells_within(at: Vector3) -> int:
	var point := Vector2(at.x, at.z)
	var count := 0
	for entry: Dictionary in stream.cells:
		var bounds: Rect2 = entry.bounds
		var nearest := point.clamp(bounds.position, bounds.end)
		if point.distance_to(nearest) <= float(stream.load_radius_m) + float(stream._margin(entry)):
			count += 1
	return count


func scenario_drive60(run_label := "drive60") -> Dictionary:
	var curve := _circuit()
	var length := curve.get_baked_length()
	var target_m := _env_float("RVA_STREAM_BENCH_DRIVE_M", 900.0)
	var prefix := _env_float("RVA_STREAM_BENCH_MAIN_METERS", 0.0)
	if prefix > 0.0:
		target_m = prefix
	_release_drive()
	await driver.reset_spawn()
	await ticks(20)
	var begin := Vector3(driver.body.position.x, 0.0, driver.body.position.z)
	var start_offset: float = curve.get_closest_offset(begin)
	_begin_scenario(run_label)
	event_label = "drive"
	var travel := 0.0
	var last_offset := start_offset
	var max_speed := 0.0
	var fast_m := 0.0
	var boundaries := {}
	_note_boundary(driver.body.position, boundaries)
	var held := 0
	var last_position: Vector3 = driver.body.position
	var ok := true
	var max_speed_before_end := 0.0
	var timeout_us := 240_000_000
	while travel < target_m and ok:
		var at3: Vector3 = driver.body.position
		var at := Vector3(at3.x, 0.0, at3.z)
		var offset: float = curve.get_closest_offset(at)
		var change := offset - last_offset
		if change < -length * 0.5:
			change += length
		if change > length * 0.5:
			change -= length
		travel += change
		last_offset = offset
		var speed := absf(float(driver.speed))
		max_speed = maxf(max_speed, speed)
		if speed >= 26.0:
			fast_m += absf(change)
		_note_boundary(at3, boundaries)
		_drive_circuit_tick(curve, length, offset, 1.0)
		await physics_frame
		var check := _step_drive_checks(last_position, held)
		held = check.held
		last_position = driver.body.position
		if not check.ok:
			failures.append(check.message)
			ok = false
		if Time.get_ticks_usec() - scenario_start_us > timeout_us:
			failures.append("drive timed out after %.1f m" % travel)
			ok = false
	_release_drive()
	event_label = "done"
	await ticks(20)
	var result := _end_scenario()
	result.merge({
		"target_distance_m": snappedf(target_m, 0.01),
		"distance_m": snappedf(travel, 0.01),
		"max_speed_mph": snappedf(max_speed * 2.23694, 0.1),
		"distance_at_60mph_m": snappedf(fast_m, 0.01),
		"chunk_boundaries_crossed": boundaries.size(),
		"passed": ok and travel >= target_m - 1.0 and max_speed >= 26.0 and failures.is_empty(),
	})
	drive_state = {"curve": curve, "length": length, "offset": last_offset, "direction": 1.0, "boundaries": boundaries}
	return result


func _u_turn() -> Dictionary:
	var desired_yaw := wrapf(float(driver.yaw) + PI, -PI, PI)
	var start_us := Time.get_ticks_usec()
	var ticks_used := 0
	_release_drive()
	# Stop before starting the multi-point turn.
	Input.action_press("brake", 1.0)
	while absf(float(driver.speed)) > 0.4 and ticks_used < 240:
		await physics_frame
		ticks_used += 1
	_release_drive()
	# Three-point turn on the real controls. Each phase turns toward the
	# reversed heading at a slow crawl; gear changes after a useful arc, a yaw
	# overshoot, a wall stop, or a bounded phase length.
	var gear := 1.0
	var gear_changes := 0
	var phase_ticks := 0
	var phase_progress := 0.0
	var stalled_ticks := 0
	var speed_target := 3.2
	var error := wrapf(desired_yaw - float(driver.yaw), -PI, PI)
	var previous_error := absf(error)
	var previous_signed := error
	var last_position: Vector3 = driver.body.position
	var max_ticks := 1500
	while ticks_used < max_ticks:
		error = wrapf(desired_yaw - float(driver.yaw), -PI, PI)
		var abs_error := absf(error)
		if abs_error <= 0.10:
			break
		var speed := float(driver.speed)
		phase_progress += previous_error - abs_error
		phase_ticks += 1
		var crossed := error * previous_signed < 0.0
		previous_error = abs_error
		previous_signed = error
		# Forward gear steers left (negative input) to raise yaw, reverse steers right.
		var steer_axis := -signf(error) * gear
		var steer_mag := clampf(abs_error / 0.35, 0.30, 1.0)
		if speed * gear > 0.25:
			_set_steer(steer_axis * steer_mag)
		else:
			_set_steer(0.0)
		Input.action_release("gas")
		Input.action_release("brake")
		if gear > 0.0:
			if speed < speed_target:
				Input.action_press("gas", 0.55)
			elif speed > speed_target + 0.8:
				Input.action_press("brake", 0.45)
		else:
			if speed > -speed_target:
				Input.action_press("brake", 0.75)
			elif speed < -speed_target - 0.8:
				Input.action_press("gas", 0.35)
		await physics_frame
		ticks_used += 1
		var at: Vector3 = driver.body.position
		if at.distance_to(last_position) < 0.004 and speed * gear > 0.4:
			stalled_ticks += 1
		else:
			stalled_ticks = 0
		last_position = at
		if not at.is_finite() or at.y < -10.0:
			break
		var phase_done: bool = phase_progress >= 0.95 or phase_ticks >= 130 or stalled_ticks >= 24 or crossed
		if phase_done and abs_error > 0.10 and ticks_used < max_ticks - 40:
			gear = -gear
			gear_changes += 1
			phase_ticks = 0
			phase_progress = 0.0
			previous_error = abs_error
			previous_signed = error
			stalled_ticks = 0
			_release_drive()
	_release_drive()
	# Settle the truck to rest before handing it back to the route follower.
	for _i: int in range(90):
		var sp := float(driver.speed)
		if absf(sp) <= 0.15:
			break
		if sp > 0.0:
			Input.action_press("brake", 1.0)
			Input.action_release("gas")
		else:
			Input.action_press("gas", 0.5)
			Input.action_release("brake")
		await physics_frame
		ticks_used += 1
	_release_drive()
	var final_error := absf(wrapf(desired_yaw - float(driver.yaw), -PI, PI))
	return {
		"seconds": snappedf(float(Time.get_ticks_usec() - start_us) / 1e6, 0.01),
		"ticks": ticks_used,
		"gear_changes": gear_changes,
		"yaw_error_rad": snappedf(final_error, 0.001),
		"success": final_error <= 0.25 and driver.body.position.y > -10.0 and driver.body.position.is_finite(),
	}


func scenario_turnaround(run_label := "turnaround") -> Dictionary:
	# Run from a clean spawn so the first boundary crossing is deterministic
	# regardless of which scenarios ran earlier in this process.
	_release_drive()
	await driver.reset_spawn()
	await ticks(20)
	await _wait_settle(600)
	var curve := _circuit()
	var length := curve.get_baked_length()
	var offset: float = curve.get_closest_offset(Vector3(driver.body.position.x, 0.0, driver.body.position.z))
	var boundaries := {}
	_note_boundary(driver.body.position, boundaries)
	var state := {"curve": curve, "length": length, "offset": offset, "direction": 1.0, "boundaries": boundaries}
	var return_m := _env_float("RVA_STREAM_BENCH_RETURN_M", 500.0)
	_begin_scenario(run_label)
	event_label = "approach-boundary"
	var held := 0
	var last_position: Vector3 = driver.body.position
	var approach := 0.0
	var crossed_new := 0
	var crossed_before := boundaries.size()
	var last_offset := offset
	var ok := true
	while crossed_new == 0 and approach < 600.0 and ok:
		var at3: Vector3 = driver.body.position
		var at := Vector3(at3.x, 0.0, at3.z)
		offset = curve.get_closest_offset(at)
		var change := offset - last_offset
		if change < -length * 0.5:
			change += length
		if change > length * 0.5:
			change -= length
		approach += change
		last_offset = offset
		_drive_circuit_tick(curve, length, offset, 1.0)
		await physics_frame
		var check := _step_drive_checks(last_position, held)
		held = check.held
		last_position = driver.body.position
		if not check.ok:
			failures.append(check.message)
			ok = false
		if _note_boundary(driver.body.position, boundaries):
			crossed_new = boundaries.size() - crossed_before
	_release_drive()
	var boundary_point: Vector3 = driver.body.position
	var boundary_offset := offset
	event_label = "u-turn"
	var turn := await _u_turn()
	event_label = "return"
	var returned := 0.0
	held = 0
	last_position = driver.body.position
	last_offset = curve.get_closest_offset(Vector3(boundary_point.x, 0.0, boundary_point.z))
	var return_keys := {}
	_note_boundary(driver.body.position, return_keys)
	var reversed_crossed := 0
	if ok and bool(turn.success):
		while returned < return_m and ok:
			var at3: Vector3 = driver.body.position
			var at := Vector3(at3.x, 0.0, at3.z)
			var current_offset: float = curve.get_closest_offset(at)
			var change := current_offset - last_offset
			if change < -length * 0.5:
				change += length
			if change > length * 0.5:
				change -= length
			returned += -change
			last_offset = current_offset
			offset = current_offset
			_drive_circuit_tick(curve, length, current_offset, -1.0)
			await physics_frame
			var check := _step_drive_checks(last_position, held)
			held = check.held
			last_position = driver.body.position
			if not check.ok:
				failures.append(check.message)
				ok = false
			if _note_boundary(driver.body.position, return_keys):
				reversed_crossed += 1
			if Time.get_ticks_usec() - scenario_start_us > 300_000_000:
				failures.append("turnaround timed out after %.1f m" % returned)
				ok = false
	else:
		failures.append("three-point turn did not reverse heading (error %.2f rad)" % turn.yaw_error_rad)
	_release_drive()
	event_label = "done"
	await ticks(20)
	var result := _end_scenario()
	result.merge({
		"approach_distance_m": snappedf(approach, 0.01),
		"boundary_crossed": crossed_new > 0,
		"turnaround_seconds": turn.seconds,
		"turnaround_gear_changes": turn.gear_changes,
		"turnaround_yaw_error_rad": turn.yaw_error_rad,
		"return_target_m": return_m,
		"return_distance_m": snappedf(returned, 0.01),
		"return_chunk_boundaries_crossed": reversed_crossed,
		"passed": ok and crossed_new > 0 and bool(turn.success) and returned >= return_m * 0.9 and failures.is_empty(),
	})
	state["offset"] = offset
	state["direction"] = -1.0
	drive_state = state
	return result


func scenario_teleport(run_label := "teleport") -> Dictionary:
	# Expanded whole-circle map: jump between widely separated neighborhoods
	# (3.5-5 km apart) and return to the spawn to expose distance-dependent
	# retention or leak behaviour.
	var labels: Array[String] = [
		"East Main  /  Start", "Shockoe Bottom", "Downtown  /  Broad",
		"VCU  /  West Broad", "Museum  /  Monument", "Hermitage  /  Northside",
		"West Cary  /  Fan", "Forest Hill  /  Semmes", "Maury St  /  Manchester",
		"Nine Mile  /  East End", "Government Rd  /  East End", "East Main  /  Start",
	]
	if teleport == null:
		return {"label": run_label, "passed": false, "failures": ["DevTeleport node unavailable in this build"]}
	_release_drive()
	_begin_scenario(run_label)
	var jumps: Array[Dictionary] = []
	var ok := true
	for label: String in labels:
		if not teleport.places.has(label):
			failures.append("missing teleport place " + label)
			ok = false
			continue
		event_label = "jump:" + label.strip_edges()
		var expected_cells := _cells_within(teleport.places[label][0])
		var t0 := Time.get_ticks_usec()
		var landed: bool = await teleport.jump(teleport.places[label])
		var wall_ms := float(Time.get_ticks_usec() - t0) / 1000.0
		await physics_frame
		var landed_at: Vector3 = driver.body.position
		var grounded := _road_under_truck()
		var ray := PhysicsRayQueryParameters3D.create(landed_at + Vector3.UP * 2.5, landed_at - Vector3.UP * 4.5,
			int(driver.STREET_MASK) | int(driver.SIDEWALK_LAYER))
		var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
		var ground_gap := absf(hit.position.y - landed_at.y) if not hit.is_empty() else 999.0
		if not landed or not driver.initialized:
			failures.append(label + ": teleport found no landing")
			ok = false
		if not grounded:
			failures.append(label + ": no road collision under landing (gap %.2f m)" % ground_gap)
			ok = false
		event_label = "settle:" + label.strip_edges()
		var min_y := landed_at.y
		for _tick: int in range(150):
			await physics_frame
			min_y = minf(min_y, driver.body.position.y)
			if not is_finite(driver.body.position.y) or driver.body.position.y < -10.0:
				break
		var fell: bool = driver.body.position.y < landed_at.y - 0.7 or min_y < landed_at.y - 0.7
		if fell:
			failures.append(label + ": fell after teleport (%.2f -> %.2f)" % [landed_at.y, driver.body.position.y])
			ok = false
		var settle_ticks := await _wait_settle(900)
		var resident_after: int = stream.loaded_paths().size()
		var pending_after: int = stream.pending_count()
		if pending_after != 0:
			failures.append(label + ": stream did not settle (%d pending)" % pending_after)
			ok = false
		if settle_ticks >= 900 and expected_cells > 0:
			failures.append(label + ": stream did not finish within settle budget (%d/%d cells resident)" % [resident_after, expected_cells])
			ok = false
		jumps.append({
			"place": label,
			"landed": landed,
			"jump_wall_ms": snappedf(wall_ms, 0.01),
			"grounded_immediately": grounded,
			"ground_gap_m": snappedf(ground_gap, 0.01),
			"max_drop_m": snappedf(landed_at.y - min_y, 0.01),
			"fell_through": fell,
			"cells_in_radius": expected_cells,
			"settle_ticks": settle_ticks,
			"resident_after": resident_after,
			"pending_after": pending_after,
			"memory_mb": snappedf(float(OS.get_static_memory_usage()) / 1e6, 0.01),
			"video_memory_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, 0.01),
			"texture_memory_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, 0.01),
			"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		})
	_release_drive()
	event_label = "done"
	await ticks(10)
	var result := _end_scenario()
	result.merge({
		"jumps": jumps,
		"passed": ok and failures.is_empty() and jumps.size() == labels.size(),
	})
	return result


func fail(message: String) -> void:
	_release_drive()
	push_error(message)
	quit(1)