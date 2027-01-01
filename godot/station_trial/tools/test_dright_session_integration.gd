extends SceneTree
## Targeted integration regressions for the First in Dright session adapter
## paired with the canonical prototype (keyboard/gamepad input layer, input
## shaping, countdown, chase camera, PR result screens and retry state handling).
##
## Run:
##   godot --headless --path godot/station_trial --script res://tools/test_dright_session_integration.gd

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const ADAPTER := preload("res://first_in_dright/dright_mission_session.gd")
const TEST_SCENE_PATH := "res://first_in_dright/tests/dright_adapter_test_scene.tscn"
const TERMINAL: Array[String] = [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]
const DT := 1.0 / 60.0

var passed := 0
var failures: Array[String] = []
var finished := false


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(180.0).timeout
	if not finished:
		push_error("FAIL: Dright session integration regressions hung before completion")
		quit(1)


func check(label: String, condition: bool, detail := "") -> void:
	if condition:
		passed += 1
		print("PASS: ", label)
	else:
		var message := label if detail.is_empty() else label + " (" + detail + ")"
		failures.append(message)
		push_error("FAIL: " + message)


func _new_scene() -> Node:
	var scene: Node = load(TEST_SCENE_PATH).instantiate()
	root.add_child(scene)
	return scene


func _drop_scene(scene: Node) -> void:
	if is_instance_valid(scene):
		if scene.adapter != null and scene.adapter.is_active():
			scene.adapter.cancel()
		scene.queue_free()
	await process_frame


func _enter_manual(scene: Node) -> bool:
	var ok: bool = scene.enter_mission()
	if ok:
		var mission: Node = scene.adapter.mission_scene
		mission.set_physics_process(false)
		mission.use_input_override = true
		mission.input_override = {}
	return ok


func _step_mission(scene: Node, controls: Dictionary = {}) -> void:
	var mission: Node = scene.adapter.mission_scene
	mission.input_override = controls
	mission._physics_process(DT)


func _run_to_flight(scene: Node) -> void:
	var mission: Node = scene.adapter.mission_scene
	var steps := 0
	while mission.rules.state != RULES.STATE_FLIGHT and steps < 1200:
		_step_mission(scene, {})
		steps += 1


func _success_controls(r: RULES) -> Dictionary:
	if r.state != RULES.STATE_FLIGHT:
		return {}
	var desired_sink := -2.5 if r.position.y > 4.0 else -1.0
	var ratio := clampf((desired_sink + RULES.SINK_RATE) / maxf(r.speed, 0.1), -1.0, 1.0)
	var target_pitch := asin(ratio)
	return {"throttle": 0.0, "steer": 0.0, "pitch": clampf((target_pitch - r.pitch) * 6.0, -1.0, 1.0)}


func _dive_controls() -> Dictionary:
	return {"throttle": 0.0, "steer": 0.0, "pitch": -1.0}


func _fly_until_terminal(scene: Node, mode: String, limit := 3000) -> void:
	var mission: Node = scene.adapter.mission_scene
	var steps := 0
	while String(mission.rules.state) not in TERMINAL and steps < limit:
		var controls := _success_controls(mission.rules) if mode == "success" else _dive_controls()
		_step_mission(scene, controls)
		steps += 1


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event


func _joy_button(button: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	return event


func run() -> void:
	await process_frame
	await test_keyboard_and_gamepad_retry_no_double_process()
	await test_pause_resume_blocks_gamepad_and_resets_shaper()
	await test_cancel_restores_initial_false_input_and_camera()
	await test_pr_screens_and_exactly_once_reporting()
	finish()


func test_keyboard_and_gamepad_retry_no_double_process() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	var retry_events: Array[int] = []
	adapter.mission_retried.connect(func(n: int) -> void: retry_events.append(n))

	check("int_enter_ok", _enter_manual(scene))
	var mission: Node = adapter.mission_scene
	check("int_mission_unhandled_disabled", not mission.is_processing_unhandled_input())
	check("int_initial_pr_hidden", not mission.pr_panel.visible and mission.pr_mode == "")

	# Gamepad B/Back in briefing must NOT start the mission.
	adapter._unhandled_input(_joy_button(JOY_BUTTON_B))
	adapter._unhandled_input(_joy_button(JOY_BUTTON_BACK))
	check("int_gamepad_b_back_ignored_in_briefing", mission.rules.state == RULES.STATE_BRIEFING and adapter.retries == 0)

	# Gamepad A starts briefing once; a second press during countdown must not retry.
	adapter._unhandled_input(_joy_button(JOY_BUTTON_A))
	check("int_gamepad_a_starts_briefing", mission.rules.state == RULES.STATE_COUNTDOWN)
	adapter._unhandled_input(_joy_button(JOY_BUTTON_START))
	check("int_gamepad_start_ignored_in_countdown", mission.rules.state == RULES.STATE_COUNTDOWN and adapter.retries == 0)

	# Keyboard retry after crash via R, then gamepad retry via A, B, Start, Back.
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	check("int_crash_pr_screen_visible", mission.rules.state == RULES.STATE_CRASH and mission.pr_panel.visible and mission.pr_mode == "failure")

	# Inject stale shaper values to verify retry clears them.
	mission.input_shaper.steer = 0.8
	mission.input_shaper.pitch = -0.6
	mission.input_shaper.throttle = 0.9
	adapter._unhandled_input(_key(KEY_R))
	check("int_kb_r_retry_once", mission.rules.state == RULES.STATE_RETRY and adapter.retries == 1 and int(mission.rules.attempts) == 1 and retry_events.size() == 1)
	check("int_kb_r_shaper_reset", is_zero_approx(mission.input_shaper.steer) and is_zero_approx(mission.input_shaper.pitch) and is_zero_approx(mission.input_shaper.throttle))
	check("int_kb_r_no_premature_report", mock.report_count == 0)

	# Verify camera snaps back to start and PR panel hides after visual sync.
	_step_mission(scene, {})
	check("int_pr_hidden_on_retry_sync", not mission.pr_panel.visible and mission.camera_focus.distance_to(RULES.START_POSITION) < 0.01)

	# Retry via JOY_BUTTON_A.
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	adapter._unhandled_input(_joy_button(JOY_BUTTON_A))
	check("int_pad_a_retry_once", mission.rules.state == RULES.STATE_RETRY and adapter.retries == 2 and int(mission.rules.attempts) == 2 and retry_events.size() == 2)
	check("int_pad_a_no_premature_report", mock.report_count == 0)

	# Retry via JOY_BUTTON_B.
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	adapter._unhandled_input(_joy_button(JOY_BUTTON_B))
	check("int_pad_b_retry_once", mission.rules.state == RULES.STATE_RETRY and adapter.retries == 3 and int(mission.rules.attempts) == 3 and retry_events.size() == 3)
	check("int_pad_b_no_premature_report", mock.report_count == 0)

	# Retry via JOY_BUTTON_START and JOY_BUTTON_BACK.
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	adapter._unhandled_input(_joy_button(JOY_BUTTON_START))
	check("int_pad_start_retry_once", mission.rules.state == RULES.STATE_RETRY and adapter.retries == 4 and retry_events.size() == 4)

	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	adapter._unhandled_input(_joy_button(JOY_BUTTON_BACK))
	check("int_pad_back_retry_once", mission.rules.state == RULES.STATE_RETRY and adapter.retries == 5 and retry_events.size() == 5)
	check("int_retries_never_reported", mock.report_count == 0)

	# Finish after landing reports once with attempts == retries == 5.
	_run_to_flight(scene)
	_fly_until_terminal(scene, "success")
	check("int_final_landed_pr_visible", mission.rules.state == RULES.STATE_LANDED and mission.pr_panel.visible and mission.pr_mode == "success")
	check("int_finish_ok", scene.finish_mission())
	check("int_finish_reported_once_with_count", mock.report_count == 1 \
		and mock.pr_reports[0].outcome == "success" \
		and mock.pr_reports[0].pr_mode == "success" \
		and int(mock.pr_reports[0].attempts) == 5 \
		and int(mock.pr_reports[0].retries) == 5, str(mock.pr_reports))
	await _drop_scene(scene)


func test_pause_resume_blocks_gamepad_and_resets_shaper() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	check("int_pr_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	var mission: Node = adapter.mission_scene
	mission.input_shaper.steer = -0.7
	mission.input_shaper.pitch = 0.5
	mission.input_shaper.throttle = 0.4

	# Pause freezes flight and clears shaped input.
	check("int_pause_flight", adapter.pause() and adapter.is_paused())
	check("int_pause_resets_shaper", is_zero_approx(mission.input_shaper.steer) \
		and is_zero_approx(mission.input_shaper.pitch) and is_zero_approx(mission.input_shaper.throttle))
	var saved_pos: Vector3 = mission.rules.position

	# Gamepad and keyboard retry/advance must be blocked while paused.
	adapter._unhandled_input(_joy_button(JOY_BUTTON_A))
	adapter._unhandled_input(_joy_button(JOY_BUTTON_B))
	adapter._unhandled_input(_joy_button(JOY_BUTTON_START))
	adapter._unhandled_input(_joy_button(JOY_BUTTON_BACK))
	adapter._unhandled_input(_key(KEY_R))
	adapter._unhandled_input(_key(KEY_ENTER))
	check("int_paused_blocks_all_retry_inputs", adapter.is_paused() and adapter.retries == 0 and mission.rules.position == saved_pos)

	# Resume restores process_mode and continues cleanly.
	check("int_resume_flight", adapter.resume() and not adapter.is_paused() and mission.process_mode != Node.PROCESS_MODE_DISABLED)
	_step_mission(scene, {})
	check("int_resume_advances_flight", mission.rules.position.z > saved_pos.z)
	check("int_pause_resume_no_report", mock.report_count == 0)

	# Cancel while paused restores camera and deactivates mission camera.
	check("int_pause_before_cancel", adapter.pause())
	var mission_camera: Camera3D = mission.camera
	check("int_cancel_while_paused", scene.cancel_mission())
	check("int_cancel_paused_mission_cam_off", not is_instance_valid(mission_camera) or not mission_camera.current)
	check("int_cancel_paused_base_cam_on", scene.base_camera.current and mock.active_camera == scene.base_camera)
	check("int_cancel_paused_one_report", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled")
	await _drop_scene(scene)


func test_cancel_restores_initial_false_input_and_camera() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	# Use a second dummy current camera so Godot preserves base_camera.current == false.
	var other_cam := Camera3D.new()
	other_cam.name = "OtherCampaignCamera"
	scene.add_child(other_cam)
	other_cam.current = true

	# Simulate entering from a campaign state where input was already disabled and vehicle was custom.
	mock.active_vehicle = "gladys"
	mock.input_enabled = false
	scene.base_camera.current = false
	mock.active_camera = scene.base_camera

	check("int_custom_enter", _enter_manual(scene))
	check("int_custom_temp_vehicle", mock.active_vehicle == "dright_sunchaser" and not mock.input_enabled)
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("int_custom_mission_cam_current", mission_camera.current)
	check("int_custom_cancel", scene.cancel_mission())
	check("int_custom_vehicle_restored", mock.active_vehicle == "gladys", str(mock.active_vehicle))
	check("int_custom_input_false_restored", not mock.input_enabled)
	check("int_custom_cam_current_false_restored", not scene.base_camera.current and mock.active_camera == scene.base_camera)
	check("int_custom_one_report", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled")
	await _drop_scene(scene)


func test_pr_screens_and_exactly_once_reporting() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	check("int_bad_pr_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	var mission: Node = adapter.mission_scene
	mission.rules.position = Vector3(34.0, 2.0, 98.0)
	_step_mission(scene, {})
	check("int_bad_pr_screen", mission.rules.state == RULES.STATE_BAD_PR and mission.pr_panel.visible and mission.pr_mode == "bad_pr")
	check("int_bad_pr_finish", scene.finish_mission())
	check("int_bad_pr_second_finish_blocked", not scene.finish_mission())
	check("int_bad_pr_cancel_after_finish_blocked", not scene.cancel_mission())
	check("int_bad_pr_exact_one_report", mock.report_count == 1 and mock.pr_reports[0].outcome == "bad_pr" and mock.pr_reports[0].pr_mode == "bad_pr")
	await _drop_scene(scene)


func finish() -> void:
	finished = true
	if failures.is_empty():
		print("PASS: Dright session integration regressions - ", passed, " checks passed, 0 failed")
		quit(0)
	else:
		print("FAIL: Dright session integration regressions - ", passed, " passed, ", failures.size(), " failed")
		for failure: String in failures:
			print("  FAILED: ", failure)
		quit(1)
