extends SceneTree

# Matched before/after visual verification + continuous flyover + frame-time probe
# for the James River unification (Belle Isle, Quarry Spring, Mayo, Downtown/Rocketts).
# Usage:
#   Godot_v4.7.2-stable_win64.exe --path <project> --script <this_script> -- <prefix> [out_dir]

var _shots := [
	# Belle Isle (visual standard)
	["belle_rapids", Vector3(-2860.0, 23.0, -79.0), Vector3(-2583.0, 11.0, -130.0), Vector3(-2700.0, 12.0, -100.0)],
	["belle_lee_bridge", Vector3(-2522.0, 15.0, -97.0), Vector3(-2487.0, 19.0, -185.0), Vector3(-2480.0, 12.0, -180.0)],
	["belle_north_channel", Vector3(-2535.0, 27.0, -104.0), Vector3(-2533.0, 12.0, -45.0), Vector3(-2530.0, 12.0, -60.0)],
	["belle_dry_rocks", Vector3(-2819.0, 19.8, 418.0), Vector3(-2872.0, 10.0, 428.0), Vector3(-2845.0, 12.0, 420.0)],
	# Quarry Spring
	["quarry_lagoon", Vector3(-3116.0, 22.0, 264.0), Vector3(-3098.0, 14.0, 279.0), Vector3(-3094.0, 15.0, 282.0)],
	["quarry_rim_close", Vector3(-3085.0, 20.0, 247.0), Vector3(-3081.0, 14.0, 255.0), Vector3(-3094.0, 15.0, 282.0)],
	# Connecting Reach 1: Belle Isle -> Manchester -> Mayo
	["reach_manchester", Vector3(-1780.0, 22.0, -100.0), Vector3(-1480.0, 6.0, -50.0), Vector3(-1650.0, 8.0, -60.0)],
	["reach_falls_drop", Vector3(-1114.0, 24.0, 90.0), Vector3(-1420.0, 8.0, -40.0), Vector3(-1200.0, 4.0, 40.0)],
	# Mayo Island / Downtown west
	["mayo_landing", Vector3(-994.0, 6.5, 22.0), Vector3(-990.0, 0.55, 55.0), Vector3(-1000.0, 2.0, 25.0)],
	["mayo_overview", Vector3(-1130.0, 82.0, 255.0), Vector3(-920.0, 0.0, 185.0), Vector3(-1000.0, 2.0, 180.0)],
	# Connecting Reach 2: Mayo East -> Downtown Bend -> Rocketts
	["reach_east_bend", Vector3(-520.0, 95.0, 380.0), Vector3(120.0, 2.0, 880.0), Vector3(-350.0, 4.0, 520.0)],
	["reach_seam_gap", Vector3(-120.0, 75.0, 680.0), Vector3(310.0, 1.0, 1120.0), Vector3(100.0, 2.0, 900.0)],
	# Downtown / Rocketts Terminal
	["downtown_rocketts", Vector3(260.0, 36.0, 1320.0), Vector3(330.0, 1.0, 1580.0), Vector3(330.0, 2.0, 1450.0)],
	["downtown_bridge_clearance", Vector3(285.0, 12.0, 1495.0), Vector3(335.0, 16.0, 1580.0), Vector3(330.0, 2.0, 1560.0)],
]

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var prefix := args[0] if args.size() > 0 else "before"
	var out_dir := args[1] if args.size() > 1 else "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Unified-James-River/outputs/river-unify/"
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)

	var renderer: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"))
	print("CAPTURE_START prefix=%s renderer=%s gpu=%s" % [prefix, renderer, RenderingServer.get_video_adapter_name()])

	var w: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d: Node = w.get_node("FreeDrive")
	d.campaign_path = "user://unified_river_capture.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	for layer in w.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	d.camera.fov = 62.0

	var report := []
	var last_focus := Vector3(1e9, 0, 0)
	for shot in _shots:
		var label: String = shot[0]
		var cam_pos: Vector3 = shot[1]
		var look_at: Vector3 = shot[2]
		var focus: Vector3 = shot[3]
		if focus.distance_to(last_focus) > 220.0:
			d.survey_stream.load_now(focus)
			await physics_frame
			await physics_frame
			last_focus = focus
		d.update_daylight(cam_pos)
		d.camera.look_at_from_position(cam_pos, look_at)
		# Warm up 3 frames, then time 6 frames
		for _j in 3:
			await RenderingServer.frame_post_draw
		var t0 := Time.get_ticks_usec()
		for _j in 6:
			await RenderingServer.frame_post_draw
		var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / 6.0
		var img := root.get_texture().get_image()
		var path := out_dir + prefix + "_" + label + ".png"
		img.save_png(path)
		report.append({"shot": label, "avg_frame_ms": snapped(elapsed_ms, 0.01)})
		print("SHOT %s %.2f ms" % [label, elapsed_ms])

	# Continuous flyover along the James River (west -> east -> downtown bend -> Rocketts)
	var fly_dir := out_dir + "flyover_" + prefix + "/"
	DirAccess.make_dir_recursive_absolute(fly_dir)
	var waypoints := [
		Vector3(-3100.0, 58.0, 80.0),
		Vector3(-2550.0, 48.0, -90.0),
		Vector3(-1950.0, 46.0, -100.0),
		Vector3(-1350.0, 42.0, 20.0),
		Vector3(-920.0, 44.0, 175.0),
		Vector3(-420.0, 55.0, 540.0),
		Vector3(60.0, 52.0, 870.0),
		Vector3(320.0, 42.0, 1180.0),
		Vector3(330.0, 38.0, 1520.0),
	]
	var total_frames := 0
	var fly_ms_sum := 0.0
	for seg in range(waypoints.size() - 1):
		var a: Vector3 = waypoints[seg]
		var b: Vector3 = waypoints[seg + 1]
		for step in range(4):
			var u := float(step) / 4.0
			var pos := a.lerp(b, u)
			var ahead := a.lerp(b, minf(1.0, u + 0.35))
			ahead.y = 4.0
			if pos.distance_to(last_focus) > 380.0:
				d.survey_stream.load_now(Vector3(pos.x, 2.0, pos.z))
				await physics_frame
				last_focus = pos
			d.update_daylight(pos)
			d.camera.look_at_from_position(pos, ahead)
			var ft0 := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			var ft_ms := float(Time.get_ticks_usec() - ft0) / 1000.0
			fly_ms_sum += ft_ms
			var fpath := fly_dir + "frame_%03d.png" % total_frames
			root.get_texture().get_image().save_png(fpath)
			total_frames += 1

	var f := FileAccess.open(out_dir + prefix + "_metrics.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"prefix": prefix,
			"renderer": renderer,
			"gpu": RenderingServer.get_video_adapter_name(),
			"shots": report,
			"flyover_frames": total_frames,
			"flyover_avg_frame_ms": snapped(fly_ms_sum / maxf(1.0, float(total_frames)), 0.01),
		}, "\t"))
		f.close()
	print("CAPTURE_DONE prefix=%s flyover_frames=%d avg_ms=%.2f" % [prefix, total_frames, fly_ms_sum / maxf(1.0, float(total_frames))])
	quit(0)
