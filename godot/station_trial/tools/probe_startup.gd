extends SceneTree
## Temporary startup instrumentation probe.
## Args after "--": direct | session_new | session_save:<path>
## Env: RVA_PROBE_OUT (directory), RVA_PROBE_CAPTURE=1, RVA_PROBE_SECONDS=60,
## RVA_PROBE_MENU_RETURN=1 (pause and resume after playable)

var out_dir := ""
var log_file: FileAccess
var start_usec := 0
var launch_usec := 0
var mode := "direct"
var world: Node
var driver: Node
var session: Node
var frame_index := 0
var capture_frames := false
var capture_dir := ""
var max_seconds := 60.0
var last_capture_ms := -1
var events: Array[String] = []
var session_started := false
var session_request_frame := -1
var playable_ms := -1.0
var menu_return := false
var menu_stage := 0
var session_path_noted := false

func _init() -> void:
	call_deferred("_run")

func _note(msg: String) -> void:
	var t := (Time.get_ticks_usec() - launch_usec) / 1000.0
	print("PROBE_EVENT t=%.1f %s" % [t, msg])
	if log_file != null:
		log_file.store_line("EVENT\t%.1f\t%s" % [t, msg])
		log_file.flush()

func _run() -> void:
	launch_usec = Time.get_ticks_usec()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("mode="):
			mode = a.substr(5)
	out_dir = OS.get_environment("RVA_PROBE_OUT")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://outputs/startup_probe")
	DirAccess.make_dir_recursive_absolute(out_dir)
	capture_dir = out_dir.path_join("frames")
	if OS.get_environment("RVA_PROBE_CAPTURE") == "1":
		capture_frames = true
		DirAccess.make_dir_recursive_absolute(capture_dir)
	var sec_env := OS.get_environment("RVA_PROBE_SECONDS")
	if sec_env.is_valid_float():
		max_seconds = sec_env.to_float()
	menu_return = OS.get_environment("RVA_PROBE_MENU_RETURN") == "1"
	log_file = FileAccess.open(out_dir.path_join("probe.tsv"), FileAccess.WRITE)
	log_file.store_line("kind\tt_ms\tdraw_or_frame\tinit\tdeferred\tlocked\tprewarm_done\tcam_current\tcam_x\tcam_y\tcam_z\tbody_x\tbody_y\tbody_z\tbody_grounded\twalker_visible\twalker_x\twalker_y\twalker_z\twalker_floor\ton_foot\tstreaming\tresident\tpending\tvisual_jobs\tmetrics\tstatus\tcover\tcover_alpha\tstage\trecoveries\tfall_throughs")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	OS.set_environment("RVA_TRAFFIC_CONFIG", "res://data/richmond_expanded_traffic.json")
	_note("start mode=" + mode)
	start_usec = Time.get_ticks_usec()
	if mode == "direct":
		var scene := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
		world = scene
		root.add_child(world)
		driver = world.get_node("FreeDrive")
		_note("world_added")
	elif mode.begins_with("session"):
		session = (load("res://pilot_start.tscn") as PackedScene).instantiate()
		root.add_child(session)
		_note("session_added")
		await process_frame
		await process_frame
		_note("session_ready_menu mode=" + str(session.mode))
	else:
		_note("unknown mode")
		quit(2)
		return
	# Process frames and log.
	while true:
		await process_frame
		frame_index += 1
		var now_ms := (Time.get_ticks_usec() - launch_usec) / 1000.0
		if session != null and mode.begins_with("session") and session.world == null and session.mode == "main" and session_request_frame < 0 and frame_index >= 5:
			session_request_frame = frame_index
			_note("triggering new_game")
			if mode == "session_save":
				var save_path := OS.get_environment("RVA_PROBE_SAVE")
				session.load_profile(save_path)
			else:
				session.new_game()
		if session != null and session.world != null and world == null:
			world = session.world
			driver = world.get_node("FreeDrive")
			_note("session_world_assigned initialized=%s" % str(driver.initialized))
		_log_frame(now_ms)
		if capture_frames:
			await RenderingServer.frame_post_draw
			var whole_ms := int(now_ms / 50.0) * 50
			if whole_ms != last_capture_ms and frame_index < 2000:
				last_capture_ms = whole_ms
				var img := root.get_texture().get_image()
				if img != null:
					img.resize(640, 360, Image.INTERPOLATE_BILINEAR)
					img.save_png(capture_dir.path_join("f_%05d.png" % int(now_ms)))
		if now_ms / 1000.0 > max_seconds:
			_note("timeout")
			break
		if playable_ms < 0.0 and mode == "direct" and driver != null and driver.deferred_ready and driver.initialized and not driver.session_locked:
			playable_ms = now_ms
			_note("PLAYABLE direct deferred_ready=true initialized=true")
		if playable_ms < 0.0 and session != null and session.mode == "playing" and driver != null and driver.deferred_ready:
			playable_ms = now_ms
			_note("PLAYABLE session mode=playing deferred_ready=true initialized=%s path=%s" % [
				str(driver.initialized), str(session.active_path)])
		if session != null and not session_path_noted and session.mode == "playing":
			session_path_noted = true
			_note("session_path=%s" % str(session.active_path))
		if session != null and menu_return and playable_ms >= 0.0:
			if menu_stage == 0 and now_ms - playable_ms > 1500.0:
				menu_stage = 1
				session.pause_menu()
				_note("PAUSE_MENU_OPENED mode=%s" % str(session.mode))
			elif menu_stage == 1 and now_ms - playable_ms > 2800.0 and session.mode == "pause":
				menu_stage = 2
				session.resume()
				_note("RESUME_TRIGGERED mode=%s" % str(session.mode))
		var stop_after_ms := 5000.0 if menu_return else 4000.0
		if playable_ms >= 0.0 and now_ms - playable_ms > stop_after_ms:
			break
	if log_file != null:
		log_file.close()
	quit(0)

func _log_frame(now_ms: float) -> void:
	var init := false
	var deferred := false
	var locked := false
	var cam_current := false
	var cam_pos := Vector3.ZERO
	var body_pos := Vector3.ZERO
	var grounded := false
	var walker_vis := false
	var walker_pos := Vector3.ZERO
	var walker_floor := false
	var on_foot := false
	var streaming := false
	var resident := 0
	var pending := 0
	var vjobs := 0
	var metrics := ""
	var status := ""
	if driver != null and is_instance_valid(driver):
		init = bool(driver.initialized)
		deferred = bool(driver.deferred_ready)
		locked = bool(driver.session_locked)
		if driver.camera != null:
			cam_current = driver.camera.current
			cam_pos = driver.camera.global_position
		if driver.body != null:
			body_pos = driver.body.global_position
			grounded = driver.body.is_on_floor() if driver.body is CharacterBody3D else false
		if driver.walker != null:
			walker_vis = driver.walker.visible
			walker_pos = driver.walker.global_position
			walker_floor = driver.walker.is_on_floor()
		on_foot = bool(driver.on_foot)
		if driver.survey_stream != null:
			streaming = driver.survey_stream.is_streaming()
			resident = driver.survey_stream.loaded_paths().size()
			pending = driver.survey_stream.pending_count()
			vjobs = driver.survey_stream.pending_visual_jobs()
			metrics = str(driver.survey_stream.metrics().get("resident_by_kind", {}))
		if driver.status != null:
			status = driver.status.text
	var cover := false
	var cover_alpha := 0.0
	var stage_text := ""
	var recoveries := -1
	var fall_throughs := -1
	var overlay_screen = null
	if session != null and session.startup_screen != null:
		overlay_screen = session.startup_screen
	elif driver != null:
		overlay_screen = driver.startup_screen
	if overlay_screen != null and is_instance_valid(overlay_screen):
		cover = overlay_screen.visible and overlay_screen.is_covering()
		if overlay_screen.root != null:
			cover_alpha = overlay_screen.root.modulate.a
		if overlay_screen.stage_label != null:
			stage_text = overlay_screen.stage_label.text
	if driver != null and is_instance_valid(driver):
		if driver.recovery_system != null:
			recoveries = int(driver.recovery_system.recoveries)
			recoveries += int(driver.recovery_system.geometry_defects) * 1000
		if driver.walker != null:
			fall_throughs = int(driver.walker.fall_through_count)
	var kind := "FRAME"
	if session != null:
		var smode := str(session.mode)
		var svis: bool = session.canvas.visible if session.canvas != null else false
		var resume_fade: bool = session.resume_fade_layer != null and session.resume_fade_layer.visible
		status = "session_mode=%s canvas_visible=%s resume_fade=%s world=%s" % [smode, str(svis), str(resume_fade), str(session.world != null)] + (" | " + status if not status.is_empty() else "")
	if driver != null and is_instance_valid(driver) and not str(driver.startup_error).is_empty():
		status += " | startup_error=" + str(driver.startup_error)
	if log_file != null:
		log_file.store_line("%s\t%.1f\t%d\t%s\t%s\t%s\t%s\t%s\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%s\t%s\t%.3f\t%.3f\t%.3f\t%s\t%s\t%s\t%d\t%d\t%d\t%s\t%s\t%s\t%.3f\t%s\t%d\t%d" % [
			kind, now_ms, frame_index, str(init), str(deferred), str(locked), str(false), str(cam_current),
			cam_pos.x, cam_pos.y, cam_pos.z, body_pos.x, body_pos.y, body_pos.z, str(grounded),
			str(walker_vis), walker_pos.x, walker_pos.y, walker_pos.z, str(walker_floor), str(on_foot),
			str(streaming), resident, pending, vjobs, metrics, status, str(cover), cover_alpha,
			stage_text, recoveries, fall_throughs])
		if frame_index <= 5 or frame_index % 15 == 0:
			log_file.flush()


