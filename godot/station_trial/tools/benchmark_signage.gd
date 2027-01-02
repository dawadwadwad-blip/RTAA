extends SceneTree
## Rendered benchmark on the real cooked city for the signage candidate.
## V-sync disabled, unlimited FPS, settled streaming, fixed viewpoint.
## Run once with RVA_SIGNAGE_ENABLED=1 and once with RVA_SIGNAGE_ENABLED=0;
## the enabled run also measures the same scene with signage visibility toggled
## off/on in-process. Records p50/p95/p99 frame ms, draw calls, primitives and
## memory on the Intel Arc 140V GL Compatibility renderer.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const KIT_DIR := "res://assets/richmond_street_signage/"
const OUT_DEFAULT := "res://../../reports/signage_pilot/benchmark.json"

var world: Node
var driver: Node
var stream: Node
var signage: Node
var day_night: Node
var cam: Camera3D
var out_path := ""
var label := "enabled"


func _initialize() -> void:
	_run.call_deferred()


func _find_sign(file: String, group: String, key: String) -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KIT_DIR + file))
	for item: Dictionary in data.get(group, []):
		if str(item.get("id", item.get("edge_id", item.get("junction_id", "")))) == key:
			return item
	return {}


func _stats_snapshot() -> Dictionary:
	return {
		"static_memory_mb": snappedf(float(OS.get_static_memory_usage()) / 1e6, 0.01),
		"video_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1e6, 0.01),
		"texture_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) / 1e6, 0.01),
	}


func _measure(phase: String, frames: int, warmup: int) -> Dictionary:
	for _i in range(warmup):
		await RenderingServer.frame_post_draw
	var times := PackedFloat64Array()
	var draws_samples := PackedInt32Array()
	var prims_samples := PackedInt32Array()
	var mem_samples: Array[Dictionary] = []
	var prev := Time.get_ticks_usec()
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	for i in range(frames):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append(float(now - prev) / 1000.0)
		prev = now
		draws = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		prims = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		draws_samples.append(draws)
		prims_samples.append(prims)
		if i % maxi(1, frames / 30) == 0:
			mem_samples.append(_stats_snapshot())
	var sorted_t := Array(times)
	sorted_t.sort()
	var sorted_d := Array(draws_samples)
	sorted_d.sort()
	var sorted_p := Array(prims_samples)
	sorted_p.sort()
	var n := sorted_t.size()
	var sum := 0.0
	for v: float in sorted_t:
		sum += v
	var mean_ms := sum / maxf(float(n), 1.0)
	var mem_max_static := 0.0
	var mem_max_video := 0.0
	var mem_max_tex := 0.0
	for m: Dictionary in mem_samples:
		mem_max_static = maxf(mem_max_static, float(m.static_memory_mb))
		mem_max_video = maxf(mem_max_video, float(m.video_mem_mb))
		mem_max_tex = maxf(mem_max_tex, float(m.texture_mem_mb))
	var result := {
		"phase": phase, "frames": n, "warmup_frames": warmup,
		"frame_ms_p50": snappedf(float(sorted_t[int(n * 0.50)]) if n > 0 else 0.0, 0.01),
		"frame_ms_p95": snappedf(float(sorted_t[int(n * 0.95)]) if n > 0 else 0.0, 0.01),
		"frame_ms_p99": snappedf(float(sorted_t[int(n * 0.99)]) if n > 0 else 0.0, 0.01),
		"frame_ms_mean": snappedf(mean_ms, 0.01),
		"frame_ms_max": snappedf(float(sorted_t[n - 1]) if n > 0 else 0.0, 0.01),
		"fps_mean": snappedf(1000.0 / maxf(mean_ms, 0.001), 1),
		"draw_calls_p50": int(sorted_d[int(n * 0.50)]) if n > 0 else 0,
		"draw_calls_min": int(sorted_d[0]) if n > 0 else 0,
		"draw_calls_max": int(sorted_d[n - 1]) if n > 0 else 0,
		"primitives_p50": int(sorted_p[int(n * 0.50)]) if n > 0 else 0,
		"primitives_min": int(sorted_p[0]) if n > 0 else 0,
		"primitives_max": int(sorted_p[n - 1]) if n > 0 else 0,
		"memory": {
			"static_mb_max": snappedf(mem_max_static, 0.01),
			"video_mb_max": snappedf(mem_max_video, 0.01),
			"texture_mb_max": snappedf(mem_max_tex, 0.01),
			"samples": mem_samples,
		},
	}
	print("BENCH_PHASE ", JSON.stringify(result))
	return result


func _run() -> void:
	label = OS.get_environment("RVA_SIGNAGE_BENCH_LABEL")
	if label.is_empty():
		label = "enabled" if OS.get_environment("RVA_SIGNAGE_ENABLED") != "0" else "disabled"
	out_path = OS.get_environment("RVA_SIGNAGE_BENCH_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path(OUT_DEFAULT)
	var frames := 600
	var warmup := 90
	if OS.get_environment("RVA_SIGNAGE_BENCH_FRAMES").is_valid_int():
		frames = maxi(60, OS.get_environment("RVA_SIGNAGE_BENCH_FRAMES").to_int())
	if OS.get_environment("RVA_SIGNAGE_BENCH_WARMUP").is_valid_int():
		warmup = maxi(10, OS.get_environment("RVA_SIGNAGE_BENCH_WARMUP").to_int())
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	for _w in range(1200):
		await process_frame
		if driver.day_night != null and driver.get("signage_runtime") != null and not bool(driver.get("session_locked")):
			break
	day_night = driver.day_night
	signage = driver.signage_runtime
	if day_night == null or signage == null:
		push_error("FreeDrive or signage runtime did not initialize")
		quit(2)
		return
	driver.set_physics_process(false)
	driver.set_process(false)
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	# Fixed corridor viewpoint: E Main St at N 20th St, facing the street assembly.
	var s_main := _find_sign("pilot_placements_corrected.json", "street_assemblies", "49615890")
	var p_sign := Vector3(float(s_main.pos_xz[0]), float(s_main.ground_y), float(s_main.pos_xz[1]))
	var j_main := Vector3(float(s_main.junction_xz[0]), 0.0, float(s_main.junction_xz[1]))
	var dir_main := Vector3(j_main.x - p_sign.x, 0.0, j_main.z - p_sign.z).normalized()
	var cam_pos := Vector3(p_sign.x + dir_main.x * 8.5, p_sign.y + 1.7, p_sign.z + dir_main.z * 8.5)
	driver.body.global_position = Vector3(cam_pos.x, 300.0, cam_pos.z)
	stream.set_focus(Vector3(cam_pos.x, 30.0, cam_pos.z))
	stream.load_now(Vector3(cam_pos.x, 30.0, cam_pos.z))
	var stable := 0
	var last_count: int = stream.loaded_paths().size()
	var settle_i := 0
	for i in range(2400):
		await process_frame
		settle_i = i
		var count: int = stream.loaded_paths().size()
		var busy: bool = stream.pending_count() > 0 or (stream.has_method("is_streaming") and stream.is_streaming())
		if not busy and count == last_count:
			stable += 1
			if stable >= 90:
				break
		else:
			stable = 0
		last_count = count
	await RenderingServer.frame_post_draw
	cam = Camera3D.new()
	cam.fov = 67.0
	cam.far = driver.camera.far
	world.add_child(cam)
	cam.global_position = cam_pos
	cam.look_at(Vector3(p_sign.x, p_sign.y + 2.35, p_sign.z), Vector3.UP)
	cam.make_current()
	# Use default approved afternoon daylight baseline for both runs.
	day_night.reset_to_baseline()
	for _f in range(30):
		await RenderingServer.frame_post_draw
	var initial_state: Dictionary = signage.debug_state()
	var phases := {}
	if bool(signage.enabled):
		signage.set_signage_visible(true)
		phases["enabled"] = await _measure("enabled", frames, warmup)
		signage.set_signage_visible(false)
		for _f in range(20):
			await RenderingServer.frame_post_draw
		phases["disabled_toggle"] = await _measure("disabled_toggle", frames, warmup)
		signage.set_signage_visible(true)
		for _f in range(20):
			await RenderingServer.frame_post_draw
		phases["enabled_repeat"] = await _measure("enabled_repeat", frames, warmup)
	else:
		phases["disabled_runtime"] = await _measure("disabled_runtime", frames, warmup)
	var delta := {}
	if phases.has("enabled") and phases.has("disabled_toggle"):
		for key: String in ["frame_ms_p50", "frame_ms_p95", "frame_ms_p99", "frame_ms_mean", "draw_calls_p50", "primitives_p50", "fps_mean"]:
			delta[key] = snappedf(float(phases.enabled[key]) - float(phases.disabled_toggle[key]), 0.01)
		delta["static_mb"] = snappedf(float(phases.enabled.memory.static_mb_max) - float(phases.disabled_toggle.memory.static_mb_max), 0.01)
		delta["video_mb"] = snappedf(float(phases.enabled.memory.video_mb_max) - float(phases.disabled_toggle.memory.video_mb_max), 0.01)
		delta["texture_mb"] = snappedf(float(phases.enabled.memory.texture_mb_max) - float(phases.disabled_toggle.memory.texture_mb_max), 0.01)
	var report := {
		"schema": "rva-signage-benchmark/1",
		"label": label,
		"signage_runtime_enabled": bool(signage.enabled),
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"display_server": DisplayServer.get_name(),
		"window_px": [root.size.x, root.size.y],
		"viewport_px": [root.get_texture().get_size().x, root.get_texture().get_size().y],
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"vsync_disabled": DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED,
		"engine_max_fps": Engine.max_fps,
		"physics_hz": Engine.physics_ticks_per_second,
		"scene": SCENE,
		"scene_sha256": FileAccess.get_sha256(SCENE),
		"viewpoint": {"camera": [snappedf(cam_pos.x, 0.01), snappedf(cam_pos.y, 0.01), snappedf(cam_pos.z, 0.01)],
			"target": [snappedf(p_sign.x, 0.01), snappedf(p_sign.y + 2.35, 0.01), snappedf(p_sign.z, 0.01)]},
		"hud_hidden_both_conditions": true,
		"traffic_enabled": false,
		"settle_loop_frames": settle_i,
		"stream_resident": stream.loaded_paths().size(),
		"stream_pending": stream.pending_count(),
		"signage_state": initial_state,
		"phases": phases,
		"enabled_vs_disabled_delta": delta,
	}
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("BENCH_DONE label=", label, " out=", out_path)
	quit(0)
