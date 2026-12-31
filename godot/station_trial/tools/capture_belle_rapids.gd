extends SceneTree

# Matched close-up verification + continuous low-angle rapids video + uncapped perf check
# for feat/belle-isle-rapids.
# Usage:
#   Godot_v4.7.2-stable_win64_console.exe --path <proj> --rendering-driver opengl3 --resolution 1280x720 --disable-vsync --script <this> -- <mode> <out_dir>
#   mode: "before" | "after"

var _shots := [
	["rapids_hollywood_drop", Vector3(-2845.0, 17.5, -62.0), Vector3(-2620.0, 11.2, -108.0)],
	["rapids_belle_boulders", Vector3(-2710.0, 15.8, -88.0), Vector3(-2615.0, 11.0, -112.0)],
	["rapids_eddy_closeup", Vector3(-2548.0, 14.0, -68.0), Vector3(-2492.0, 10.2, -88.0)],
	["rapids_north_channel", Vector3(-2538.0, 21.0, -96.0), Vector3(-2415.0, 10.0, -78.0)],
	["rapids_lee_bridge", Vector3(-2522.0, 15.0, -97.0), Vector3(-2465.0, 11.5, -165.0)],
	["rapids_manchester_drop", Vector3(-1445.0, 12.0, 18.0), Vector3(-1215.0, 2.5, 45.0)],
	["rapids_calm_pool", Vector3(-1185.0, 12.5, 58.0), Vector3(-1040.0, 1.2, 62.0)],
	["rapids_mayo_calm", Vector3(-994.0, 6.8, 24.0), Vector3(-975.0, 0.9, 68.0)],
]

var _route := [
	{"pos": Vector3(-2855.0, 16.5, -64.0), "target": Vector3(-2690.0, 11.8, -96.0)},
	{"pos": Vector3(-2715.0, 14.8, -86.0), "target": Vector3(-2560.0, 10.8, -108.0)},
	{"pos": Vector3(-2555.0, 14.0, -78.0), "target": Vector3(-2420.0, 10.2, -88.0)},
	{"pos": Vector3(-2390.0, 15.5, -80.0), "target": Vector3(-2180.0, 9.2, -92.0)},
	{"pos": Vector3(-1640.0, 15.0, -35.0), "target": Vector3(-1410.0, 4.2, 12.0)},
	{"pos": Vector3(-1390.0, 10.5, 22.0), "target": Vector3(-1195.0, 2.2, 46.0)},
	{"pos": Vector3(-1175.0, 9.0, 56.0), "target": Vector3(-1005.0, 1.1, 64.0)},
	{"pos": Vector3(-995.0, 7.2, 32.0), "target": Vector3(-910.0, 0.9, 98.0)},
]

func _initialize() -> void:
	run.call_deferred()

func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

func _sample_route(u: float) -> Dictionary:
	var n := _route.size()
	var seg_f := clampf(u, 0.0, 0.9999) * float(n - 1)
	var i := int(seg_f)
	var t := seg_f - float(i)
	return {
		"pos": _catmull(_route[maxi(i - 1, 0)].pos, _route[i].pos, _route[mini(i + 1, n - 1)].pos, _route[mini(i + 2, n - 1)].pos, t),
		"target": _catmull(_route[maxi(i - 1, 0)].target, _route[i].target, _route[mini(i + 1, n - 1)].target, _route[mini(i + 2, n - 1)].target, t),
	}

func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	return sorted_arr[clampi(int(round((sorted_arr.size() - 1) * p)), 0, sorted_arr.size() - 1)]

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if args.size() > 0 else "after"
	var out_dir := args[1] if args.size() > 1 else "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Belle-Isle-Rapids/outputs/rapids/"
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)

	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var w: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d: Node = w.get_node("FreeDrive")
	d.campaign_path = "user://belle_rapids_verify.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	var cam: Camera3D = d.camera
	var river: Node = d.river
	var viewport := root.get_viewport()
	cam.current = true
	cam.fov = 60.0

	# 1. Matched close-up shots
	for sh in _shots:
		cam.global_position = sh[1]
		cam.look_at(sh[2], Vector3.UP)
		if d.has_method("update_daylight"):
			d.update_daylight(sh[1])
		d.survey_stream.set_focus(sh[1])
		for _i in 4:
			await process_frame
		var img := viewport.get_texture().get_image()
		img.save_png(out_dir + "%s_%s.png" % [mode, sh[0]])
		print("SHOT %s %s" % [mode, sh[0]])

	# 2. Uncapped frame-time benchmark (100 samples along the rapids-to-pool route)
	var samples_ms: Array[float] = []
	for s in 100:
		var pose := _sample_route(float(s) / 99.0)
		cam.global_position = pose.pos
		cam.look_at(pose.target, Vector3.UP)
		d.survey_stream.set_focus(pose.pos)
		var t0 := Time.get_ticks_usec()
		await process_frame
		samples_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	samples_ms.sort()
	var mean_ms := 0.0
	for v in samples_ms:
		mean_ms += v
	mean_ms /= float(samples_ms.size())
	var bench := {
		"mode": mode,
		"gpu": RenderingServer.get_video_adapter_name(),
		"mean_ms": mean_ms,
		"p50_ms": _percentile(samples_ms, 0.50),
		"p95_ms": _percentile(samples_ms, 0.95),
		"p99_ms": _percentile(samples_ms, 0.99),
		"max_ms": samples_ms[samples_ms.size() - 1],
	}
	var bf := FileAccess.open(out_dir + mode + "_rapids_metrics.json", FileAccess.WRITE)
	if bf != null:
		bf.store_string(JSON.stringify(bench, "\t"))
		bf.close()
	print("RAPIDS_BENCH mode=%s mean=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms" % [
		mode, bench.mean_ms, bench.p50_ms, bench.p95_ms, bench.p99_ms, bench.max_ms
	])

	# 3. Continuous low-angle rapids video frames (after mode only: 200 frames @ 10fps = 20s)
	if mode == "after":
		var fdir := out_dir + "video_frames_after/"
		DirAccess.make_dir_recursive_absolute(fdir)
		for idx in 200:
			var pose := _sample_route(float(idx) / 199.0)
			cam.global_position = pose.pos
			cam.look_at(pose.target, Vector3.UP)
			d.survey_stream.set_focus(pose.pos)
			await process_frame
			var vimg := viewport.get_texture().get_image()
			vimg.save_png(fdir + ("frame_%03d.png" % idx))
		print("RAPIDS_VIDEO_FRAMES_DONE count=200")
		print("KAYAK_CHECK obstacles=%d docks=%d drop_flow=%s pool_flow=%s" % [
			river.obstacles.size(),
			river.DOCKS.size(),
			str(river.river_flow(-1300.0, 20.0)),
			str(river.river_flow(-1000.0, 60.0)),
		])

	quit()
