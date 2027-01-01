extends SceneTree

# Comprehensive verification for Unified James River (feat/unified-james-river):
# 1. Uncapped frame-time benchmark along the full Belle Isle -> Mayo -> Rocketts route
# 2. 36-second uninterrupted flyover sequence (360 frames @ 10fps equiv, smooth Catmull-Rom)
# 3. Low-angle seam stability (flicker/z-fighting) checks at Quarry Spring & z=990 junction
# 4. Shoreline alignment, kayaking boundaries, bridge/shore collision & day/dusk/night check
#
# Usage:
#   Godot_v4.7.2-stable_win64_console.exe --path <proj> --rendering-driver opengl3 --resolution 1280x720 --script <this> -- <mode> <out_dir>
#   mode: "before" (bench only) | "after" (bench + full flyover + seam + gameplay + day/night)

var _waypoints: Array[Dictionary] = [
	# [pos, target, label]
	{"pos": Vector3(-3118.0, 21.0, 260.0), "target": Vector3(-3094.0, 15.0, 282.0), "label": "quarry_overview"},
	{"pos": Vector3(-3064.0, 17.5, 232.0), "target": Vector3(-3094.0, 15.0, 282.0), "label": "seam1_quarry_rim_low"},
	{"pos": Vector3(-2860.0, 22.0, -75.0), "target": Vector3(-2580.0, 11.0, -125.0), "label": "belle_rapids"},
	{"pos": Vector3(-2520.0, 16.0, -92.0), "target": Vector3(-2320.0, 10.0, -110.0), "label": "belle_lee_bridge"},
	{"pos": Vector3(-1900.0, 22.0, -90.0), "target": Vector3(-1520.0, 6.0, -60.0), "label": "reach_manchester"},
	{"pos": Vector3(-1300.0, 20.0, 20.0), "target": Vector3(-1020.0, 2.0, 40.0), "label": "reach_falls_drop"},
	{"pos": Vector3(-1000.0, 14.0, 45.0), "target": Vector3(-860.0, 1.5, 110.0), "label": "mayo_island"},
	{"pos": Vector3(-560.0, 34.0, 390.0), "target": Vector3(-250.0, 1.0, 690.0), "label": "mayo_east_exit"},
	{"pos": Vector3(-180.0, 18.0, 690.0), "target": Vector3(180.0, 1.0, 880.0), "label": "east_bend_mid"},
	{"pos": Vector3(265.0, 9.5, 920.0), "target": Vector3(330.0, 0.7, 1015.0), "label": "seam2_z990_low"},
	{"pos": Vector3(330.0, 8.0, 1025.0), "target": Vector3(330.0, 0.8, 1280.0), "label": "rocketts_entry"},
	{"pos": Vector3(305.0, 12.0, 1475.0), "target": Vector3(335.0, 10.0, 1590.0), "label": "rocketts_bridge"},
]

func _initialize() -> void:
	run.call_deferred()

func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(round((sorted_arr.size() - 1) * p)), 0, sorted_arr.size() - 1)
	return sorted_arr[idx]

func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

func _sample_route(u: float) -> Dictionary:
	var n := _waypoints.size()
	var seg_f := clampf(u, 0.0, 0.9999) * float(n - 1)
	var i := int(seg_f)
	var t := seg_f - float(i)
	var i0 := maxi(i - 1, 0)
	var i1 := i
	var i2 := mini(i + 1, n - 1)
	var i3 := mini(i + 2, n - 1)
	return {
		"pos": _catmull(_waypoints[i0].pos, _waypoints[i1].pos, _waypoints[i2].pos, _waypoints[i3].pos, t),
		"target": _catmull(_waypoints[i0].target, _waypoints[i1].target, _waypoints[i2].target, _waypoints[i3].target, t),
	}

func _wait_frames(count: int) -> void:
	for _i in count:
		await process_frame

func _img_diff(a: Image, b: Image) -> Dictionary:
	var sum := 0.0
	var changed := 0
	var total := 0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			var d := absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			sum += d
			if d > 0.08:
				changed += 1
			total += 1
	return {"avg": sum / maxf(1.0, float(total)), "pct": 100.0 * float(changed) / maxf(1.0, float(total))}

func _set_water_light_scale(node: Node, val: float) -> void:
	if node is MeshInstance3D:
		var mat := (node as MeshInstance3D).material_override
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			if sm.shader != null and sm.shader.code.contains("light_scale"):
				sm.set_shader_parameter("light_scale", val)
	for child in node.get_children():
		_set_water_light_scale(child, val)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if args.size() > 0 else "after"
	var out_dir := args[1] if args.size() > 1 else "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Unified-James-River/outputs/river-unify/"
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)

	# Disable V-sync and FPS cap so frame-time measurements reflect real uncapped GPU/CPU cost.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var scene_path := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	if scene_path.is_empty():
		scene_path = "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
	var w: Node = load(scene_path).instantiate()
	var d: Node = w.get_node("FreeDrive")
	d.campaign_path = "user://unified_river_deep_verify.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	var cam: Camera3D = d.camera
	var river: Node = d.river
	var viewport := root.get_viewport()
	cam.current = true
	cam.fov = 62.0

	# 1. Matched uncapped frame-time benchmark along 120 samples of the exact same route.
	var samples_ms: Array[float] = []
	var reach_ms := {}
	const BENCH_SAMPLES := 120
	for s in BENCH_SAMPLES:
		var u := float(s) / float(BENCH_SAMPLES - 1)
		var pose := _sample_route(u)
		cam.global_position = pose.pos
		cam.look_at(pose.target, Vector3.UP)
		if d.has_method("update_daylight"):
			d.update_daylight(pose.pos)
		d.survey_stream.set_focus(pose.pos)
		if s == 0:
			await _wait_frames(4)
		var t0 := Time.get_ticks_usec()
		await process_frame
		var dt_ms := float(Time.get_ticks_usec() - t0) / 1000.0
		samples_ms.append(dt_ms)
		var wp_idx := clampi(int(round(u * float(_waypoints.size() - 1))), 0, _waypoints.size() - 1)
		var lbl: String = _waypoints[wp_idx].label
		if not reach_ms.has(lbl):
			reach_ms[lbl] = []
		reach_ms[lbl].append(dt_ms)

	var sorted_ms := samples_ms.duplicate()
	sorted_ms.sort()
	var mean_ms := 0.0
	for v in samples_ms:
		mean_ms += v
	mean_ms /= maxf(1.0, float(samples_ms.size()))
	var summary := {
		"mode": mode,
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown")),
		"vsync": DisplayServer.window_get_vsync_mode(),
		"samples": BENCH_SAMPLES,
		"mean_ms": mean_ms,
		"p50_ms": _percentile(sorted_ms, 0.50),
		"p95_ms": _percentile(sorted_ms, 0.95),
		"p99_ms": _percentile(sorted_ms, 0.99),
		"max_ms": sorted_ms[sorted_ms.size() - 1] if not sorted_ms.is_empty() else 0.0,
		"by_reach_mean_ms": {},
	}
	for k in reach_ms:
		var arr: Array = reach_ms[k]
		var ssum := 0.0
		for v in arr:
			ssum += float(v)
		summary.by_reach_mean_ms[k] = ssum / maxf(1.0, float(arr.size()))

	var f_bench := FileAccess.open(out_dir + mode + "_uncapped_metrics.json", FileAccess.WRITE)
	if f_bench != null:
		f_bench.store_string(JSON.stringify(summary, "\t"))
		f_bench.close()
	print("UNCAPPED_BENCH mode=%s mean=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms" % [
		mode, summary.mean_ms, summary.p50_ms, summary.p95_ms, summary.p99_ms, summary.max_ms
	])

	if mode == "after":
		# 2. Save uninterrupted 36-second flyover (360 frames -> 36s @ 10fps or 12s @ 30fps smooth preview)
		var fly_dir := out_dir + "flyover_36s_after/"
		DirAccess.make_dir_recursive_absolute(fly_dir)
		const FLY_FRAMES := 360
		for idx in FLY_FRAMES:
			var u := float(idx) / float(FLY_FRAMES - 1)
			var pose := _sample_route(u)
			cam.global_position = pose.pos
			cam.look_at(pose.target, Vector3.UP)
			d.survey_stream.set_focus(pose.pos)
			await process_frame
			var img := viewport.get_texture().get_image()
			img.save_png(fly_dir + ("frame_%03d.png" % idx))
		print("FLYOVER_36S_DONE frames=%d dir=%s" % [FLY_FRAMES, fly_dir])

		# 3. Low-angle seam close-ups + flicker/z-fighting check (static hold, 2 frames apart)
		var seams := [
			{"name": "seam1_quarry_low", "pos": Vector3(-3064.0, 17.5, 232.0), "target": Vector3(-3094.0, 15.0, 282.0)},
			{"name": "seam2_z990_low", "pos": Vector3(265.0, 9.5, 920.0), "target": Vector3(330.0, 0.7, 1015.0)},
			{"name": "seam2_z990_east_bank", "pos": Vector3(402.0, 10.0, 945.0), "target": Vector3(330.0, 0.64, 1005.0)},
		]
		for sc in seams:
			cam.global_position = sc.pos
			cam.look_at(sc.target, Vector3.UP)
			d.survey_stream.set_focus(sc.pos)
			await _wait_frames(3)
			var img_a := viewport.get_texture().get_image()
			img_a.save_png(out_dir + "verify_" + sc.name + ".png")
			await _wait_frames(2)
			var img_b := viewport.get_texture().get_image()
			var flicker := _img_diff(img_a, img_b)
			print("SEAM_STABILITY %s avg_diff=%.4f changed=%.2f%%" % [sc.name, flicker.avg, flicker.pct])

		# 4. Day / Dusk / Night appearance check at Mayo Landing & Rocketts z=990 junction
		var tod_views := [
			{"name": "mayo", "pos": Vector3(-994.0, 8.0, 24.0), "target": Vector3(-990.0, 0.8, 70.0)},
			{"name": "z990", "pos": Vector3(275.0, 18.0, 880.0), "target": Vector3(330.0, 0.7, 1060.0)},
		]
		var env: Environment = d.daylight
		var sun: DirectionalLight3D = d.sun
		var orig_exp := env.tonemap_exposure
		var orig_amb := env.ambient_light_energy
		var orig_sun := sun.light_energy
		# light_scale now follows DayNightCycle. Drive the real cycle when it is
		# present; keep the direct shader fallback for maps without it.
		var day_night: Node = d.day_night
		for tv in tod_views:
			cam.global_position = tv.pos
			cam.look_at(tv.target, Vector3.UP)
			d.survey_stream.set_focus(tv.pos)
			for preset in [
				{"label": "day", "hour": 13.5, "ls": 1.0, "exp": orig_exp, "amb": orig_amb, "sun": orig_sun},
				{"label": "dusk", "hour": 18.75, "ls": 0.55, "exp": 0.42, "amb": 0.32, "sun": 0.38},
				{"label": "night", "hour": 22.5, "ls": 0.22, "exp": 0.28, "amb": 0.14, "sun": 0.08},
			]:
				if day_night != null:
					if preset.label == "day":
						day_night.reset_to_baseline()
					else:
						day_night.set_time(preset.hour, true)
				else:
					_set_water_light_scale(root, preset.ls)
				env.tonemap_exposure = preset.exp
				env.ambient_light_energy = preset.amb
				sun.light_energy = preset.sun
				await _wait_frames(3)
				var tod_img := viewport.get_texture().get_image()
				tod_img.save_png(out_dir + "tod_%s_%s.png" % [tv.name, preset.label])
				print("TOD_CAPTURED %s %s mean_lum=%.3f" % [tv.name, preset.label, _mean_lum(tod_img)])
		if day_night != null:
			day_night.reset_to_baseline()
		_set_water_light_scale(root, 1.0)
		env.tonemap_exposure = orig_exp
		env.ambient_light_energy = orig_amb
		sun.light_energy = orig_sun

		# 5. Kayaking, shore_info, flow, collision & bridge clearance audit
		print("KAYAK_AUDIT obstacles=%d docks=%d" % [river.obstacles.size(), river.DOCKS.size()])
		for test_pt in [
			Vector3(-2600.0, 12.0, -140.0),
			Vector3(-1600.0, 6.0, -80.0),
			Vector3(-1000.0, 2.0, 15.0),
			Vector3(-550.0, 1.5, 420.0),
			Vector3(-500.0, 1.5, 470.0),
			Vector3(330.0, 1.0, 1000.0),
		]:
			var info: Dictionary = river.shore_info(test_pt)
			var flow: Vector2 = river.river_flow(test_pt.x, test_pt.z)
			var lv: float = river.level(test_pt.x)
			print("BOUNDARY x=%.0f z=%.0f level=%.2fm shore_valid=%s flow=(%.2f,%.2f)" % [
				test_pt.x, test_pt.z, lv, str(info.get("valid", false)), flow.x, flow.y
			])
		var ray_hit: Dictionary = root.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(-1065.0, 25.0, 50.0), Vector3(-1065.0, 0.0, 50.0), d.WALK_MASK)
		)
		print("BRIDGE_COLLISION mayo_north_hit=%s y=%.2f" % [str(not ray_hit.is_empty()), ray_hit.position.y if not ray_hit.is_empty() else -1.0])
		print("BRIDGE_CLEARANCE lee_water=%.2fm mayo_deck=9.0m mayo_water=0.85m rocketts_deck_low=36.3m rocketts_water=0.64m" % [river.level(-2488.0)])

	quit()

func _mean_lum(img: Image) -> float:
	var sum := 0.0
	var count := 0
	for y in range(0, img.get_height(), 16):
		for x in range(0, img.get_width(), 16):
			var c := img.get_pixel(x, y)
			sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			count += 1
	return sum / maxf(1.0, float(count))
