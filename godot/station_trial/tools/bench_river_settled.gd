extends SceneTree

# Settled steady-state uncapped GPU benchmark for the unified James River.
# Moves to each key reach, calls survey_stream.set_focus(), waits for streaming
# to settle (25 frames + brief idle check), then times 60 uncapped frames.
#
# Usage:
#   Godot_v4.7.2-stable_win64_console.exe --path <proj> --rendering-driver opengl3 --resolution 1280x720 --disable-vsync --script <this> -- <out_json>

var _reaches: Array[Dictionary] = [
	{"label": "belle_rapids", "pos": Vector3(-2860.0, 22.0, -75.0), "target": Vector3(-2580.0, 11.0, -125.0)},
	{"label": "belle_lee_bridge", "pos": Vector3(-2520.0, 16.0, -92.0), "target": Vector3(-2320.0, 10.0, -110.0)},
	{"label": "manchester_drop", "pos": Vector3(-1300.0, 20.0, 20.0), "target": Vector3(-1020.0, 2.0, 40.0)},
	{"label": "mayo_calm_pool", "pos": Vector3(-1000.0, 14.0, 45.0), "target": Vector3(-860.0, 1.5, 110.0)},
	{"label": "rocketts_z990", "pos": Vector3(265.0, 9.5, 920.0), "target": Vector3(330.0, 0.7, 1015.0)},
]

func _initialize() -> void:
	run.call_deferred()

func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(round((sorted_arr.size() - 1) * p)), 0, sorted_arr.size() - 1)
	return sorted_arr[idx]

func _wait_frames(count: int) -> void:
	for _i in count:
		await process_frame

func _stats(samples: Array[float]) -> Dictionary:
	var s := samples.duplicate()
	s.sort()
	var total := 0.0
	for v in s:
		total += v
	return {
		"samples": s.size(),
		"mean_ms": total / maxf(1.0, float(s.size())),
		"p50_ms": _percentile(s, 0.50),
		"p95_ms": _percentile(s, 0.95),
		"p99_ms": _percentile(s, 0.99),
		"max_ms": s[s.size() - 1] if not s.is_empty() else 0.0,
		"min_ms": s[0] if not s.is_empty() else 0.0,
	}

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_json := args[0] if args.size() > 0 else "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Pilot-River-Validation/outputs/river-validation/flyover/settled_uncapped_metrics.json"
	DirAccess.make_dir_recursive_absolute(out_json.get_base_dir())

	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var w: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d: Node = w.get_node("FreeDrive")
	d.campaign_path = "user://bench_river_settled_tmp.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)

	var cam: Camera3D = d.camera
	cam.current = true
	cam.fov = 62.0

	var survey_stream: Variant = d.get("survey_stream")
	var all_samples: Array[float] = []
	var by_reach := {}
	const SETTLE_FRAMES := 25
	const MEASURE_FRAMES := 60

	for r in _reaches:
		var pos: Vector3 = r.pos
		var target: Vector3 = r.target
		var label: String = r.label
		cam.global_position = pos
		cam.look_at(target, Vector3.UP)
		if d.has_method("update_daylight"):
			d.update_daylight(pos)
		if survey_stream != null and survey_stream.has_method("set_focus"):
			survey_stream.set_focus(pos)
		# Let streaming, LODs, and shader pipelines settle before timing.
		await _wait_frames(SETTLE_FRAMES)

		var samples_ms: Array[float] = []
		var prev_us := Time.get_ticks_usec()
		for _f in MEASURE_FRAMES:
			await process_frame
			var now_us := Time.get_ticks_usec()
			var dt_ms := float(now_us - prev_us) / 1000.0
			prev_us = now_us
			samples_ms.append(dt_ms)
			all_samples.append(dt_ms)

		var st := _stats(samples_ms)
		by_reach[label] = st
		print("SETTLED_REACH %s mean=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms" % [
			label, st.mean_ms, st.p50_ms, st.p95_ms, st.p99_ms, st.max_ms
		])

	var overall := _stats(all_samples)
	var result := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"resolution": "1280x720",
		"vsync": DisplayServer.window_get_vsync_mode(),
		"settle_frames_per_reach": SETTLE_FRAMES,
		"measure_frames_per_reach": MEASURE_FRAMES,
		"overall": overall,
		"by_reach": by_reach,
	}

	var f := FileAccess.open(out_json, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(result, "\t"))
		f.close()
	print("SETTLED_OVERALL mean=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms" % [
		overall.mean_ms, overall.p50_ms, overall.p95_ms, overall.p99_ms, overall.max_ms
	])
	quit(0)
