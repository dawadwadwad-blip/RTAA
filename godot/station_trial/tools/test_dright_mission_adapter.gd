extends SceneTree
## Deterministic headless fixtures for the First in Dright session adapter.
##
## Run:
##   godot --headless --path godot/station_trial --script res://tools/test_dright_mission_adapter.gd
##
## Uses the mock campaign and the standalone adapter test scene. Covers entry
## validation, temporary vehicle/input/camera hand-off and restoration, pause
## and resume, success, failure, bad PR, repeated retries, cancellation,
## re-entry, input routing and exactly-once PR outcome reporting. No save,
## city geometry or InputMap is changed.

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const ADAPTER := preload("res://first_in_dright/dright_mission_session.gd")
const TEST_SCENE_PATH := "res://first_in_dright/tests/dright_adapter_test_scene.tscn"
const ADAPTER_SOURCE := "res://first_in_dright/dright_mission_session.gd"
const MOCK_SOURCE := "res://first_in_dright/tests/mock_campaign.gd"
const TEST_SCENE_SOURCE := "res://first_in_dright/tests/dright_adapter_test_scene.gd"
const TERMINAL: Array[String] = [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]
const DT := 1.0 / 60.0

var passed := 0
var failures: Array[String] = []
var finished := false
var _signal_log: Array[String] = []


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(180.0).timeout
	if not finished:
		push_error("FAIL: First in Dright adapter fixtures hung before completion")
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


func _wire_signals(adapter: Node) -> void:
	_signal_log.clear()
	adapter.mission_entered.connect(func(vehicle_id: String) -> void:
		_signal_log.append("entered:" + vehicle_id))
	adapter.mission_exited.connect(func(result: Dictionary) -> void:
		_signal_log.append("exited:" + String(result.get("outcome", ""))))
	adapter.pr_outcome_reported.connect(func(result: Dictionary) -> void:
		_signal_log.append("reported:" + String(result.get("outcome", ""))))
	adapter.mission_paused.connect(func() -> void:
		_signal_log.append("paused"))
	adapter.mission_resumed.connect(func() -> void:
		_signal_log.append("resumed"))
	adapter.mission_retried.connect(func(attempts: int) -> void:
		_signal_log.append("retried:%d" % attempts))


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


func _run_to_flight(scene: Node) -> int:
	var mission: Node = scene.adapter.mission_scene
	var steps := 0
	while mission.rules.state != RULES.STATE_FLIGHT and steps < 1200:
		_step_mission(scene, {})
		steps += 1
	return steps


func _success_controls(r: RULES) -> Dictionary:
	if r.state != RULES.STATE_FLIGHT:
		return {}
	var desired_sink := -2.5 if r.position.y > 4.0 else -1.0
	var ratio := clampf((desired_sink + RULES.SINK_RATE) / maxf(r.speed, 0.1), -1.0, 1.0)
	var target_pitch := asin(ratio)
	return {"throttle": 0.0, "steer": 0.0, "pitch": clampf((target_pitch - r.pitch) * 6.0, -1.0, 1.0)}


func _dive_controls(_r: RULES) -> Dictionary:
	return {"throttle": 0.0, "steer": 0.0, "pitch": -1.0}


func _fly_until_terminal(scene: Node, mode: String, limit := 3000) -> int:
	var mission: Node = scene.adapter.mission_scene
	var steps := 0
	while String(mission.rules.state) not in TERMINAL and steps < limit:
		var controls := _success_controls(mission.rules) if mode == "success" else _dive_controls(mission.rules)
		_step_mission(scene, controls)
		steps += 1
	return steps


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event


func _check_restored(scene: Node, label: String, mission_camera: Camera3D = null) -> void:
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	var ok: bool = not adapter.is_active() and adapter.mission_scene == null and not adapter.is_paused() \
		and mock.get_active_vehicle() == "suav" and mock.is_input_enabled() \
		and mock.get_active_camera() == scene.base_camera and scene.base_camera.current
	check(label + "_restored", ok, "active %s vehicle %s input %s camera %s base_current %s" % [
		str(adapter.is_active()), str(mock.get_active_vehicle()), str(mock.is_input_enabled()),
		str(mock.get_active_camera()), str(scene.base_camera.current)])
	check(label + "_vehicle_history", mock.vehicle_history == ["dright_sunchaser", "suav"], str(mock.vehicle_history))
	check(label + "_input_history", mock.input_history == [false, true], str(mock.input_history))
	check(label + "_camera_history", mock.camera_history.size() == 2 \
		and mock.camera_history[1] == scene.base_camera and (mission_camera == null or mock.camera_history[0] == mission_camera),
		str(mock.camera_history.size()))


func save_fingerprint() -> String:
	var path := "user://franklin_permit.cfg"
	if not FileAccess.file_exists(path):
		return "absent"
	var bytes := FileAccess.get_file_as_bytes(path)
	return "%d:%s" % [bytes.size(), bytes.hex_encode()]


func run() -> void:
	var save_before := save_fingerprint()
	await process_frame
	test_validation_and_missing_host()
	await test_enter_pause_resume()
	await test_success()
	await test_failure_and_bad_pr()
	await test_repeated_retries()
	await test_cancellation()
	await test_reenter_after_cancel()
	await test_input_routing_and_host_isolation()
	test_source_isolation()
	check("campaign_save_untouched", save_fingerprint() == save_before, save_before)
	finish()


func test_validation_and_missing_host() -> void:
	var bad_adapter: Node = ADAPTER.new()
	root.add_child(bad_adapter)
	check("enter_rejects_missing_host", not bad_adapter.enter() and bad_adapter.last_error == "host_missing",
		bad_adapter.last_error)
	var bad_host := Node.new()
	root.add_child(bad_host)
	check("configure_accepts_host_object", bad_adapter.configure(bad_host))
	check("enter_rejects_incomplete_host", not bad_adapter.enter() \
		and bad_adapter.last_error == "host_missing_method:get_active_vehicle", bad_adapter.last_error)
	check("inactive_pause_resume_retry_rejected", not bad_adapter.pause() and not bad_adapter.resume() \
		and not bad_adapter.retry() and not bad_adapter.finish() and not bad_adapter.cancel())
	bad_adapter.queue_free()
	bad_host.queue_free()


func test_enter_pause_resume() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	_wire_signals(adapter)
	check("initial_mock_state", mock.active_vehicle == "suav" and mock.input_enabled \
		and mock.active_camera == scene.base_camera and scene.base_camera.current and mock.report_count == 0)
	check("initial_adapter_inactive", not adapter.is_active() and not adapter.is_paused())

	check("enter_ok", scene.enter_mission())
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("enter_active_state", adapter.is_active() and not adapter.is_paused() \
		and adapter.mission_scene != null and adapter.mission_scene.rules.state == RULES.STATE_BRIEFING)
	check("enter_temporary_vehicle", mock.active_vehicle == "dright_sunchaser" and mock.vehicle_history == ["dright_sunchaser"],
		str(mock.vehicle_history))
	check("enter_campaign_input_suspended", not mock.input_enabled and mock.input_history == [false], str(mock.input_history))
	check("enter_camera_handoff", mission_camera.current and not scene.base_camera.current \
		and mock.active_camera == mission_camera and mock.camera_history == [mission_camera])
	check("enter_rejects_second_enter", not scene.enter_mission() and adapter.last_error == "already_active")
	check("enter_did_not_report", mock.report_count == 0)

	check("enter_hint_hidden_later", adapter.is_active())
	check("begin_ok", scene.begin_mission())
	check("begin_twice_rejected", not scene.begin_mission())
	for i in range(6):
		await physics_frame
	var rules: RefCounted = adapter.mission_scene.rules
	check("countdown_running", rules.state == RULES.STATE_COUNTDOWN and rules.countdown < RULES.COUNTDOWN_SECONDS \
		and rules.countdown > 0.0, "%.3f" % rules.countdown)
	check("pause_ok", adapter.pause() and adapter.is_paused() \
		and adapter.mission_scene.process_mode == Node.PROCESS_MODE_DISABLED and adapter.pause_overlay.visible)
	var frozen_countdown: float = rules.countdown
	var frozen_time: float = rules.state_time
	var frozen_position: Vector3 = rules.position
	check("pause_second_rejected", not adapter.pause())
	check("retry_rejected_while_paused", not adapter.retry() and rules.state == RULES.STATE_COUNTDOWN)
	check("finish_rejected_while_paused", not adapter.finish() and adapter.last_error == "paused")
	for i in range(6):
		await physics_frame
	check("pause_freezes_mission", is_equal_approx(rules.countdown, frozen_countdown) \
		and is_equal_approx(rules.state_time, frozen_time) and rules.position == frozen_position,
		"countdown %.4f/%.4f time %.4f/%.4f" % [rules.countdown, frozen_countdown, rules.state_time, frozen_time])
	check("pause_keeps_campaign_suspended", adapter.is_active() and mock.active_vehicle == "dright_sunchaser" \
		and not mock.input_enabled and not scene.base_camera.current and mock.report_count == 0)
	check("resume_ok", adapter.resume() and not adapter.is_paused() \
		and adapter.mission_scene.process_mode != Node.PROCESS_MODE_DISABLED and not adapter.pause_overlay.visible)
	check("resume_second_rejected", not adapter.resume())
	for i in range(6):
		await physics_frame
	check("resume_continues_mission", rules.countdown < frozen_countdown, "%.4f < %.4f" % [rules.countdown, frozen_countdown])

	check("cancel_after_resume_ok", scene.cancel_mission())
	_check_restored(scene, "pause_resume_cancel", mission_camera)
	check("pause_resume_cancel_report", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled" \
		and bool(mock.pr_reports[0].cancelled) and mock.pr_reports[0].state == RULES.STATE_COUNTDOWN, str(mock.pr_reports))
	check("pause_resume_signals", _signal_log == ["entered:dright_sunchaser", "paused", "resumed", "reported:cancelled",
		"exited:cancelled"], str(_signal_log))
	check("resume_after_exit_rejected", not adapter.resume() and not adapter.pause())
	await _drop_scene(scene)


func test_success() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	_wire_signals(adapter)
	check("success_enter", _enter_manual(scene))
	check("success_begin", scene.begin_mission())
	_run_to_flight(scene)
	check("success_reached_flight", adapter.mission_scene.rules.state == RULES.STATE_FLIGHT, adapter.mission_scene.rules.state)
	check("success_retry_rejected_in_flight", not adapter.retry() and adapter.last_error == "retry_not_available")
	_fly_until_terminal(scene, "success")
	var rules: RefCounted = adapter.mission_scene.rules
	check("success_landed", rules.state == RULES.STATE_LANDED and bool(rules.landing_report.get("landed", false)),
		"%s %s" % [rules.state, str(rules.landing_report)])
	check("success_not_reported_before_exit", mock.report_count == 0)
	check("success_can_finish", adapter.can_finish())
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("success_finish_ok", scene.finish_mission())
	_check_restored(scene, "success", mission_camera)
	check("success_report_once", mock.report_count == 1 and adapter.outcome_reported, str(mock.report_count))
	var report: Dictionary = mock.pr_reports[0]
	check("success_report_fields", report.mission == "first_in_dright" and report.sponsor == "Earl's Mustard" \
		and report.vehicle == "dright_sunchaser" and report.outcome == "success" and not bool(report.cancelled) \
		and report.state == RULES.STATE_LANDED and report.failure_reason == "" and int(report.attempts) == 0 \
		and int(report.retries) == 0 and bool(report.landing_report.get("landed", false)) \
		and bool(report.landing_report.get("on_runway", false)), str(report))
	check("success_second_finish_rejected", not adapter.finish() and adapter.last_error == "not_active")
	check("success_cancel_after_exit_rejected", not adapter.cancel() and mock.report_count == 1)
	check("success_signals", _signal_log == ["entered:dright_sunchaser", "reported:success", "exited:success"], str(_signal_log))
	await _drop_scene(scene)


func test_failure_and_bad_pr() -> void:
	# Plain failure: dive into the ground away from the runway and press.
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	check("failure_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	var rules: RefCounted = adapter.mission_scene.rules
	check("failure_crash", rules.state == RULES.STATE_CRASH and rules.failure_reason == "off_runway",
		"%s %s" % [rules.state, rules.failure_reason])
	check("failure_not_reported_before_exit", mock.report_count == 0)
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("failure_finish_ok", scene.finish_mission())
	_check_restored(scene, "failure", mission_camera)
	check("failure_report_once", mock.report_count == 1)
	var report: Dictionary = mock.pr_reports[0]
	check("failure_report_fields", report.outcome == "crash" and not bool(report.cancelled) \
		and report.state == RULES.STATE_CRASH and report.failure_reason == "off_runway" \
		and int(report.attempts) == 0 and int(report.retries) == 0 \
		and not bool(report.get("landing_report", {}).get("landed", true)) \
		and not bool(report.get("landing_report", {}).get("on_runway", true)) \
		and (report.get("landing_report", {}).get("reasons", []) as Array).has("off_runway"), str(report))
	check("failure_second_finish_rejected", not adapter.finish() and mock.report_count == 1)
	await _drop_scene(scene)

	# Bad PR: ground contact inside the press zone.
	scene = _new_scene()
	await process_frame
	mock = scene.mock_campaign
	adapter = scene.adapter
	check("bad_pr_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	rules = adapter.mission_scene.rules
	rules.position = Vector3(20.0, 0.01, 110.0)
	rules.yaw = 0.0
	rules.pitch = 0.0
	rules.speed = 15.0
	rules.grounded = false
	_step_mission(scene, {})
	check("bad_pr_state", rules.state == RULES.STATE_BAD_PR and rules.failure_reason == "off_runway",
		"%s %s" % [rules.state, rules.failure_reason])
	check("bad_pr_not_reported_before_exit", mock.report_count == 0)
	mission_camera = adapter.mission_scene.camera
	check("bad_pr_finish_ok", scene.finish_mission())
	_check_restored(scene, "bad_pr", mission_camera)
	report = mock.pr_reports[0]
	check("bad_pr_report_once", mock.report_count == 1 and report.outcome == "bad_pr" \
		and not bool(report.cancelled) and report.state == RULES.STATE_BAD_PR \
		and report.failure_reason == "off_runway", str(report))
	await _drop_scene(scene)


func test_repeated_retries() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	_wire_signals(adapter)
	check("retries_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	var rules: RefCounted = adapter.mission_scene.rules
	check("retries_in_flight", rules.state == RULES.STATE_FLIGHT)
	for cycle in range(3):
		_fly_until_terminal(scene, "dive")
		check("retry_cycle_%d_crash" % (cycle + 1), rules.state == RULES.STATE_CRASH and rules.failure_reason == "off_runway",
			"%s %s" % [rules.state, rules.failure_reason])
		check("retry_cycle_%d_no_report" % (cycle + 1), mock.report_count == 0)
		check("retry_cycle_%d_accepted" % (cycle + 1), adapter.retry() and rules.state == RULES.STATE_RETRY \
			and adapter.retries == cycle + 1 and int(rules.attempts) == cycle + 1,
			"retries %d attempts %d state %s" % [adapter.retries, rules.attempts, rules.state])
		check("retry_cycle_%d_duplicate_rejected" % (cycle + 1), not adapter.retry() and int(rules.attempts) == cycle + 1)
		_run_to_flight(scene)
		check("retry_cycle_%d_back_in_flight" % (cycle + 1), rules.state == RULES.STATE_FLIGHT, rules.state)
	# Final flight succeeds after three retries: only the final result is reported once.
	_fly_until_terminal(scene, "success")
	check("retries_final_landed", rules.state == RULES.STATE_LANDED and bool(rules.landing_report.get("landed", false)),
		"%s %s" % [rules.state, str(rules.landing_report)])
	check("retries_not_reported_before_exit", mock.report_count == 0)
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("retries_finish_ok", scene.finish_mission())
	_check_restored(scene, "retries", mission_camera)
	check("retries_report_once", mock.report_count == 1, str(mock.report_count))
	var report: Dictionary = mock.pr_reports[0]
	check("retries_report_fields", report.outcome == "success" and int(report.attempts) == 3 and int(report.retries) == 3 \
		and bool(report.landing_report.get("landed", false)), str(report))
	check("retries_event_counts", rules.events.count(RULES.STATE_FLIGHT) == 4 \
		and rules.events.count(RULES.STATE_CRASH) == 3 and rules.events.count(RULES.STATE_RETRY) == 3 \
		and rules.events.count(RULES.STATE_LANDED) == 1,
		"flight %d crash %d retry %d landed %d" % [rules.events.count(RULES.STATE_FLIGHT),
			rules.events.count(RULES.STATE_CRASH), rules.events.count(RULES.STATE_RETRY),
			rules.events.count(RULES.STATE_LANDED)])
	check("retries_signal_log", _signal_log == ["entered:dright_sunchaser", "retried:1", "retried:2", "retried:3",
		"reported:success", "exited:success"], str(_signal_log))
	check("retries_second_finish_rejected", not adapter.finish() and mock.report_count == 1)
	await _drop_scene(scene)


func test_cancellation() -> void:
	# Cancel during flight after a retry: the final outcome is cancelled.
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	_wire_signals(adapter)
	check("cancel_flight_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	check("cancel_flight_retry", adapter.retry())
	_run_to_flight(scene)
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("cancel_flight_ok", scene.cancel_mission())
	_check_restored(scene, "cancel_flight", mission_camera)
	check("cancel_flight_report_once", mock.report_count == 1 and adapter.last_result.outcome == "cancelled" \
		and bool(adapter.last_result.cancelled) and adapter.last_result.state == RULES.STATE_FLIGHT \
		and int(adapter.last_result.attempts) == 1 and int(adapter.last_result.retries) == 1, str(adapter.last_result))
	check("cancel_flight_second_cancel_rejected", not adapter.cancel() and mock.report_count == 1)
	check("cancel_flight_signals", _signal_log == ["entered:dright_sunchaser", "retried:1", "reported:cancelled",
		"exited:cancelled"], str(_signal_log))
	await _drop_scene(scene)

	# Cancel during the briefing before the countdown starts.
	scene = _new_scene()
	await process_frame
	mock = scene.mock_campaign
	adapter = scene.adapter
	check("cancel_briefing_enter", scene.enter_mission() and adapter.mission_scene.rules.state == RULES.STATE_BRIEFING)
	mission_camera = adapter.mission_scene.camera
	check("cancel_briefing_ok", scene.cancel_mission())
	_check_restored(scene, "cancel_briefing", mission_camera)
	check("cancel_briefing_report_once", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled" \
		and mock.pr_reports[0].state == RULES.STATE_BRIEFING and int(mock.pr_reports[0].attempts) == 0,
		str(mock.pr_reports))
	await _drop_scene(scene)

	# Cancel while paused: still restores and reports once.
	scene = _new_scene()
	await process_frame
	mock = scene.mock_campaign
	adapter = scene.adapter
	check("cancel_paused_enter", _enter_manual(scene) and scene.begin_mission())
	check("cancel_paused_pause", adapter.pause() and adapter.pause_overlay.visible)
	mission_camera = adapter.mission_scene.camera
	check("cancel_paused_ok", scene.cancel_mission())
	_check_restored(scene, "cancel_paused", mission_camera)
	check("cancel_paused_overlay_hidden", not adapter.pause_overlay.visible)
	check("cancel_paused_report_once", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled" \
		and mock.pr_reports[0].state == RULES.STATE_COUNTDOWN, str(mock.pr_reports))
	check("cancel_paused_resume_rejected", not adapter.resume())
	await _drop_scene(scene)

	# Cancel from a crash result screen keeps the determined crash outcome.
	scene = _new_scene()
	await process_frame
	mock = scene.mock_campaign
	adapter = scene.adapter
	check("cancel_crash_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	_fly_until_terminal(scene, "dive")
	mission_camera = adapter.mission_scene.camera
	check("cancel_crash_ok", scene.cancel_mission())
	_check_restored(scene, "cancel_crash", mission_camera)
	check("cancel_crash_report_once", mock.report_count == 1 and mock.pr_reports[0].outcome == "crash" \
		and not bool(mock.pr_reports[0].cancelled) and mock.pr_reports[0].state == RULES.STATE_CRASH,
		str(mock.pr_reports))
	await _drop_scene(scene)


func test_reenter_after_cancel() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	check("reenter_first_enter", _enter_manual(scene) and scene.begin_mission())
	_run_to_flight(scene)
	check("reenter_first_cancel", scene.cancel_mission() and mock.report_count == 1)
	await process_frame
	mock.vehicle_history.clear()
	mock.input_history.clear()
	mock.camera_history.clear()
	check("reenter_enter_again", _enter_manual(scene))
	check("reenter_state_reset", adapter.is_active() and adapter.retries == 0 and not adapter.outcome_reported \
		and adapter.mission_scene.rules.state == RULES.STATE_BRIEFING)
	check("reenter_temporary_vehicle_again", mock.active_vehicle == "dright_sunchaser" and not mock.input_enabled \
		and not scene.base_camera.current and adapter.mission_scene.camera.current)
	check("reenter_begin", scene.begin_mission())
	_run_to_flight(scene)
	_fly_until_terminal(scene, "success")
	check("reenter_landed", adapter.mission_scene.rules.state == RULES.STATE_LANDED)
	var mission_camera: Camera3D = adapter.mission_scene.camera
	check("reenter_finish", scene.finish_mission())
	_check_restored(scene, "reenter", mission_camera)
	check("reenter_two_reports_total", mock.report_count == 2 and mock.pr_reports[0].outcome == "cancelled" \
		and mock.pr_reports[1].outcome == "success", str(mock.pr_reports))
	await _drop_scene(scene)


func test_input_routing_and_host_isolation() -> void:
	var scene := _new_scene()
	await process_frame
	var mock: Node = scene.mock_campaign
	var adapter: Node = scene.adapter
	check("input_inactive_keys_ignored", not adapter.is_active() and not adapter.is_paused())
	adapter._unhandled_input(_key(KEY_P))
	adapter._unhandled_input(_key(KEY_ESCAPE))
	check("input_inactive_no_change", not adapter.is_active() and not adapter.is_paused() and mock.report_count == 0)
	check("input_enter", _enter_manual(scene))
	check("input_mission_input_disabled", not adapter.mission_scene.is_processing_unhandled_input())
	# Campaign input handler ignores keys while the campaign is suspended.
	mock._unhandled_input(_key(KEY_W))
	check("input_campaign_suppressed", mock.received_input_events == 0, str(mock.received_input_events))
	# Enter starts the mission through the adapter.
	adapter._unhandled_input(_key(KEY_ENTER))
	check("input_enter_starts_mission", adapter.mission_scene.rules.state == RULES.STATE_COUNTDOWN,
		adapter.mission_scene.rules.state)
	# P pauses and resumes.
	adapter._unhandled_input(_key(KEY_P))
	check("input_p_pauses", adapter.is_paused() and adapter.mission_scene.process_mode == Node.PROCESS_MODE_DISABLED)
	adapter._unhandled_input(_key(KEY_P))
	check("input_p_resumes", not adapter.is_paused() and adapter.mission_scene.process_mode != Node.PROCESS_MODE_DISABLED)
	# R retries only after a result and is counted by the adapter.
	_run_to_flight(scene)
	adapter._unhandled_input(_key(KEY_R))
	check("input_r_ignored_in_flight", adapter.mission_scene.rules.state == RULES.STATE_FLIGHT and adapter.retries == 0)
	_fly_until_terminal(scene, "dive")
	var mission_camera: Camera3D = adapter.mission_scene.camera
	adapter._unhandled_input(_key(KEY_R))
	check("input_r_retries_after_crash", adapter.mission_scene.rules.state == RULES.STATE_RETRY \
		and adapter.retries == 1 and int(adapter.mission_scene.rules.attempts) == 1,
		"state %s retries %d" % [adapter.mission_scene.rules.state, adapter.retries])
	check("input_retry_not_reported", mock.report_count == 0)
	_run_to_flight(scene)
	# Escape cancels and restores campaign input, which then receives keys again.
	adapter._unhandled_input(_key(KEY_ESCAPE))
	_check_restored(scene, "input", mission_camera)
	check("input_escape_reports_cancelled_once", mock.report_count == 1 and mock.pr_reports[0].outcome == "cancelled" \
		and int(mock.pr_reports[0].retries) == 1, str(mock.pr_reports))
	mock._unhandled_input(_key(KEY_W))
	check("input_campaign_restored_after_exit", mock.received_input_events == 1, str(mock.received_input_events))
	adapter._unhandled_input(_key(KEY_ESCAPE))
	check("input_escape_after_exit_ignored", mock.report_count == 1 and not adapter.is_active())
	await _drop_scene(scene)


func test_source_isolation() -> void:
	for path in [ADAPTER_SOURCE, MOCK_SOURCE, TEST_SCENE_SOURCE]:
		var source := FileAccess.get_file_as_string(path)
		check("source_no_save_or_city:" + path.get_file(),
			not source.contains("user://") and not source.contains("pilot_campaign") \
			and not source.contains("franklin_permit") and not source.contains("pilot_profiles") \
			and not source.contains("pilot_checkpoints") and not source.contains("InputMap.") \
			and not source.contains("richmond_free_drive") and not source.contains("PilotSession") \
			and not source.contains("jefferson") and not source.contains("mayo"))
	check("project_main_scene_unchanged",
		String(ProjectSettings.get_setting("application/run/main_scene")) == "res://pilot_start.tscn",
		String(ProjectSettings.get_setting("application/run/main_scene")))


func finish() -> void:
	finished = true
	if failures.is_empty():
		print("PASS: First in Dright adapter fixtures - ", passed, " checks passed, 0 failed")
		quit(0)
	else:
		print("FAIL: First in Dright adapter fixtures - ", passed, " passed, ", failures.size(), " failed")
		for failure: String in failures:
			print("  FAILED: ", failure)
		quit(1)
