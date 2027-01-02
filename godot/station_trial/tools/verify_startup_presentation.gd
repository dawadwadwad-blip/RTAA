extends SceneTree
## Regression checks for the branded startup presentation and readiness gate.
## Covers direct scene launch, normal session new game, saved checkpoint reload,
## and return from the pause menu. Run headless with --fixed-fps 60, or with a
## real renderer to also inspect the rendered first visible frame.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const SESSION := "res://pilot_start.tscn"

var failures: Array[String] = []
var report := {
	"direct": {},
	"session_new": {},
	"session_reload": {},
	"menu_return": {},
}


func _initialize() -> void:
	verify.call_deferred()


func require(condition: bool, message: String) -> bool:
	if condition:
		return true
	failures.append(message)
	push_error("FAIL: " + message)
	return false


func _ticks(count: int) -> void:
	for index in range(count):
		await physics_frame


func _frames(count: int) -> void:
	for index in range(count):
		await process_frame


func _screen_covering(screen) -> bool:
	return screen != null and is_instance_valid(screen) and screen.visible and screen.is_covering()


func _validate_driver(driver: Node, stream: Node, label: String) -> bool:
	var ok := true
	ok = require(bool(driver.initialized), label + ": driver not initialized") and ok
	ok = require(bool(driver.deferred_ready), label + ": deferred_ready is false") and ok
	ok = require(not bool(driver.session_locked), label + ": player input still locked") and ok
	ok = require(not stream.is_streaming(), label + ": nearby streaming still active") and ok
	var pose_error: String = driver._startup_pose_failure()
	ok = require(pose_error.is_empty(), label + ": pose unsupported (" + pose_error + ")") and ok
	var camera_error: String = driver._startup_camera_failure()
	ok = require(camera_error.is_empty(), label + ": camera invalid (" + camera_error + ")") and ok
	if driver.on_foot:
		ok = require(driver.walker != null and driver.walker.visible
			and driver.walker.is_on_floor(), label + ": walker not grounded") and ok
	else:
		ok = require(driver.body != null and driver.body.is_on_floor(),
			label + ": vehicle not grounded") and ok
	var recovery = driver.recovery_system
	if recovery != null:
		ok = require(int(recovery.recoveries) == 0 and int(recovery.failed_recoveries) == 0
			and int(recovery.geometry_defects) == 0,
			label + ": unexpected recovery event") and ok
	if driver.walker != null:
		ok = require(int(driver.walker.fall_through_count) == 0,
			label + ": walker fall-through was reported") and ok
	return ok


func _verify_direct() -> void:
	var started := Time.get_ticks_msec()
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var added := Time.get_ticks_msec()
	var driver: Node = world.get_node("FreeDrive")
	var stream: Node = world.get_node("GISLayers")
	var screen = driver.startup_screen
	var observed_loading := false
	var first_frames_covered := true
	var frames := 0
	while not driver.deferred_ready and frames < 3600:
		await process_frame
		frames += 1
		if not driver.deferred_ready:
			if not _screen_covering(screen):
				first_frames_covered = false
			if not bool(driver.session_locked) or bool(driver.startup_revealed):
				first_frames_covered = false
			if screen != null and screen.stage_label != null \
					and screen.stage_label.text == "Loading local streets":
				observed_loading = true
	require(frames < 3600, "direct: startup timed out")
	var ready_ms := Time.get_ticks_msec()
	require(first_frames_covered,
		"direct: first rendered frames were not covered by the opaque startup screen")
	require(bool(driver.initialized), "direct: world not initialized at readiness")
	require(not stream.is_streaming(), "direct: stream still busy at readiness")
	require(_screen_covering(screen), "direct: startup screen did not cover the world at readiness")
	require(screen.stage_label.text == "Ready", "direct: readiness status was not reported")
	require(_validate_driver(driver, stream, "direct@ready"), "direct: invalid readiness state")

	var fade_start_camera: Vector3 = driver.camera.global_position
	var fade_frames := 0
	while screen.visible and fade_frames < 180:
		await process_frame
		fade_frames += 1
		if not screen.visible:
			break
		if not _screen_covering(screen) and not bool(driver.deferred_ready):
			require(false, "direct: screen faded before readiness")
			break
	var fade_ms := Time.get_ticks_msec()
	require(not screen.visible, "direct: startup screen did not finish fading")
	require(fade_frames > 0 and fade_frames <= 90,
		"direct: fade duration out of brief range (%d frames)" % fade_frames)

	var last_camera: Vector3 = driver.camera.global_position
	require(last_camera.distance_to(fade_start_camera) < 2.0,
		"direct: camera jumped when gameplay was revealed (%s -> %s)" % [fade_start_camera, last_camera])
	var bad_visible_frames := 0
	var max_camera_step := 0.0
	for index in range(45):
		await process_frame
		var camera: Camera3D = driver.camera
		if not screen.visible:
			var camera_now := camera.global_position
			max_camera_step = maxf(max_camera_step, camera_now.distance_to(last_camera))
			last_camera = camera_now
			if not driver._startup_camera_failure().is_empty() \
					or not driver._startup_pose_failure().is_empty() \
					or stream.is_streaming() or not driver.body.is_on_floor():
				bad_visible_frames += 1
	require(bad_visible_frames == 0,
		"direct: invalid gameplay frames appeared after reveal (%d)" % bad_visible_frames)
	require(max_camera_step < 1.0,
		"direct: camera moved too far between visible frames (%.3f m)" % max_camera_step)
	await _ticks(2)
	require(_validate_driver(driver, stream, "direct@settled"), "direct: invalid settled state")
	var reveal_camera: Vector3 = driver.camera.global_position
	report.direct = {
		"world_add_ms": added - started,
		"ready_ms": ready_ms - started,
		"fade_complete_ms": fade_ms - started,
		"ready_wait_frames": frames,
		"fade_frames": fade_frames,
		"loading_status_observed": observed_loading,
		"underground_or_invalid_visible_frames": bad_visible_frames,
		"max_camera_step_m": snappedf(max_camera_step, 0.001),
		"camera_at_reveal": [snappedf(reveal_camera.x, 0.001),
			snappedf(reveal_camera.y, 0.001), snappedf(reveal_camera.z, 0.001)],
	}
	print("STARTUP_DIRECT ", JSON.stringify(report.direct))
	world.queue_free()
	await _frames(3)


func _run_session_load(session: Node, label: String, start_call: Callable) -> Dictionary:
	var started := Time.get_ticks_msec()
	var driver: Node = null
	var stream: Node = null
	var observed_statuses := {}
	var saw_cover := false
	var covered_until_ready := true
	var canvas_was_hidden := true
	var input_during_load_ignored := false
	var sent_loading_key := false
	var load_wait_frames := 0
	start_call.call()
	while session.mode != "playing" and load_wait_frames < 3600:
		load_wait_frames += 1
		if is_instance_valid(session.world):
			driver = session.world.get_node("FreeDrive")
			stream = session.world.get_node("GISLayers")
			if session.mode != "playing":
				if _screen_covering(session.startup_screen):
					saw_cover = true
				else:
					covered_until_ready = false
				if session.canvas.visible:
					canvas_was_hidden = false
				if session.startup_screen != null \
						and session.startup_screen.stage_label != null:
					observed_statuses[session.startup_screen.stage_label.text] = true
				if driver != null and session.world.process_mode != Node.PROCESS_MODE_DISABLED \
						and (not bool(driver.session_locked) or bool(driver.deferred_ready)):
					covered_until_ready = false
				if not sent_loading_key and session.mode == "loading":
					sent_loading_key = true
					var press := InputEventKey.new()
					press.keycode = KEY_F10
					press.physical_keycode = KEY_F10
					press.pressed = true
					Input.parse_input_event(press)
					await process_frame
					var release := InputEventKey.new()
					release.keycode = KEY_F10
					release.physical_keycode = KEY_F10
					release.pressed = false
					Input.parse_input_event(release)
					await process_frame
					input_during_load_ignored = session.mode == "loading" and not session.canvas.visible
		await process_frame
	require(load_wait_frames < 3600, label + ": loading timed out in mode " + str(session.mode))
	if session.mode != "playing":
		return {}
	var playable_ms := Time.get_ticks_msec()
	driver = session.world.get_node("FreeDrive")
	stream = session.world.get_node("GISLayers")
	require(covered_until_ready, label + ": loading screen did not cover the whole wait")
	require(canvas_was_hidden, label + ": old menu panel was visible during loading")
	require(saw_cover or _screen_covering(session.startup_screen),
		label + ": branded loading screen was not shown")
	require(input_during_load_ignored, label + ": F10 was accepted during loading")
	require(not session.startup_screen.stage_label.text.is_empty(),
		label + ": loading status text missing")
	observed_statuses[session.startup_screen.stage_label.text] = true
	require(observed_statuses.size() >= 2, label + ": no loading statuses observed")
	require(bool(observed_statuses.get("Ready", false)),
		label + ": ready status was not shown")

	# The resume call locks input for two physics ticks; gameplay should start
	# under the fading cover and the cover should finish over a brief interval.
	var fade_frames := 0
	var screen = session.startup_screen
	require(_screen_covering(screen), label + ": fade did not begin from opaque cover")
	var reveal_camera: Vector3 = driver.camera.global_position
	var stream_restarted_in_fade := false
	while screen.visible and fade_frames < 180:
		await process_frame
		fade_frames += 1
		if screen.visible and stream.is_streaming():
			stream_restarted_in_fade = true
		if not screen.visible:
			break
	require(not stream_restarted_in_fade,
		label + ": streaming restarted under the reveal fade")
	var fade_ms := Time.get_ticks_msec()
	require(not screen.visible, label + ": startup screen did not finish fading")
	require(fade_frames > 0 and fade_frames <= 90,
		label + ": fade duration out of brief range (%d frames)" % fade_frames)
	require(not stream.is_streaming(),
		label + ": nearby streaming restarted while the reveal cover faded")
	await _ticks(3)
	require(_validate_driver(driver, stream, label + "@visible"),
		label + ": invalid state at first visible gameplay")
	var bad_visible_frames := 0
	var last_camera: Vector3 = driver.camera.global_position
	require(last_camera.distance_to(reveal_camera) < 2.0,
		label + ": camera jumped during reveal")
	var max_camera_step := 0.0
	for index in range(30):
		await process_frame
		if not screen.visible:
			var camera_now: Vector3 = driver.camera.global_position
			max_camera_step = maxf(max_camera_step, camera_now.distance_to(last_camera))
			last_camera = camera_now
			if not driver._startup_camera_failure().is_empty() \
					or not driver._startup_pose_failure().is_empty() \
					or stream.is_streaming():
				bad_visible_frames += 1
	require(bad_visible_frames == 0,
		label + ": invalid frames visible after reveal (%d)" % bad_visible_frames)
	require(max_camera_step < 1.0,
		label + ": camera jumped between visible frames (%.3f m)" % max_camera_step)
	var summary := {
		"trigger_ms": started,
		"playable_ms": playable_ms - started,
		"fade_complete_ms": fade_ms - started,
		"load_wait_frames": load_wait_frames,
		"fade_frames": fade_frames,
		"observed_statuses": observed_statuses.keys(),
		"loading_key_ignored": input_during_load_ignored,
		"stream_restarted_in_fade": stream_restarted_in_fade,
		"underground_or_invalid_visible_frames": bad_visible_frames,
		"max_camera_step_m": snappedf(max_camera_step, 0.001),
		"active_path": session.active_path,
	}
	print("STARTUP_", label.to_upper(), " ", JSON.stringify(summary))
	return summary


func _verify_session() -> void:
	var session := (load(SESSION) as PackedScene).instantiate()
	root.add_child(session)
	await _ticks(4)
	require(session.mode == "main", "session: entry menu did not open")
	require(not session.startup_screen.visible, "session: loading screen was visible in the menu")
	var new_report: Dictionary = await _run_session_load(session, "session_new", session.new_game)
	report.session_new = new_report
	require(not new_report.is_empty(), "session_new: new game did not become playable")
	if new_report.is_empty():
		session.queue_free()
		return
	var path: String = str(new_report.get("active_path", ""))
	require(not path.is_empty(), "session_new: no active save path")
	var driver: Node = session.world.get_node("FreeDrive")
	require(driver.on_foot and driver.walker.is_on_floor(),
		"session_new: new game did not start on foot on a supported walkway")

	# Reload the same checkpoint through the normal session path.
	var reload_report: Dictionary = await _run_session_load(session, "session_reload",
		session.load_profile.bind(path))
	report.session_reload = reload_report
	require(not reload_report.is_empty(), "session_reload: saved checkpoint did not reload")

	# Pause and return from the pause menu; the brief resume fade must not
	# reveal an invalid camera or lose the settled pose.
	driver = session.world.get_node("FreeDrive")
	var stream: Node = session.world.get_node("GISLayers")
	var pause_camera: Vector3 = driver.camera.global_position
	session.pause_menu()
	await _frames(2)
	require(session.mode == "pause", "menu_return: pause menu did not open")
	require(session.canvas.visible and not session.startup_screen.visible,
		"menu_return: pause presentation was not clean")
	var press := InputEventKey.new()
	press.keycode = KEY_1
	press.physical_keycode = KEY_1
	press.pressed = true
	Input.parse_input_event(press)
	await _ticks(1)
	var release := InputEventKey.new()
	release.keycode = KEY_1
	release.physical_keycode = KEY_1
	release.pressed = false
	Input.parse_input_event(release)
	var resume_wait := 0
	while session.mode != "playing" and resume_wait < 120:
		await process_frame
		resume_wait += 1
	require(session.mode == "playing", "menu_return: resume did not return to gameplay")
	var saw_resume_fade := false
	var resume_fade_frames := 0
	while resume_fade_frames < 120:
		if session.resume_fade_layer != null and session.resume_fade_layer.visible:
			saw_resume_fade = true
		if not session.resume_fade_layer.visible:
			break
		await process_frame
		resume_fade_frames += 1
	require(saw_resume_fade, "menu_return: no fade was played on resume")
	require(not session.resume_fade_layer.visible, "menu_return: resume fade did not finish")
	require(resume_fade_frames > 0 and resume_fade_frames <= 60,
		"menu_return: resume fade duration out of range (%d frames)" % resume_fade_frames)
	await _ticks(3)
	require(_validate_driver(driver, stream, "menu_return@resumed"),
		"menu_return: invalid state after returning from menu")
	require(driver.camera.global_position.distance_to(pause_camera) < 0.75,
		"menu_return: camera moved unexpectedly across pause/resume")
	report.menu_return = {
		"resume_wait_frames": resume_wait,
		"resume_fade_frames": resume_fade_frames,
		"camera_delta_m": snappedf(driver.camera.global_position.distance_to(pause_camera), 0.001),
	}
	print("STARTUP_MENU_RETURN ", JSON.stringify(report.menu_return))
	session.queue_free()
	await _frames(3)


func verify() -> void:
	root.size = Vector2i(1280, 720)
	OS.set_environment("RVA_TRAFFIC_TRIAL", "1")
	OS.set_environment("RVA_TRAFFIC_CONFIG", "res://data/richmond_expanded_traffic.json")
	await _verify_direct()
	await _verify_session()
	var passed := failures.is_empty()
	report["passed"] = passed
	report["failures"] = failures
	var report_path := OS.get_environment("RVA_STARTUP_REPORT")
	if not report_path.is_empty():
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  ") + "\n")
	if passed:
		print("PASS: startup presentation readiness checks ", JSON.stringify(report))
		quit(0)
	else:
		print("FAIL: startup presentation readiness checks ", JSON.stringify(failures))
		quit(1)
