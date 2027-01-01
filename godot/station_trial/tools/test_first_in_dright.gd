extends SceneTree
## Deterministic headless fixtures for the standalone "First in Dright" test mission.
##
## Run:
##   godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd
##
## Covers dialogue data, countdown and ramp-launch transitions, landing
## conditions, collision and out-of-bounds failures, bad PR, repeatable clean
## retries, and scene-level reset without campaign save writes.

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const DIALOGUE_PATH := "res://first_in_dright/data/first_in_dright_dialogue.json"
const SCENE_PATH := "res://first_in_dright/first_in_dright.tscn"
const DT := 1.0 / 60.0

var passed := 0
var failures: Array[String] = []
var finished := false


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("FAIL: First in Dright fixtures hung before completion")
		quit(1)


func check(label: String, condition: bool, detail := "") -> void:
	if condition:
		passed += 1
		print("PASS: ", label)
	else:
		var message := label if detail.is_empty() else label + " (" + detail + ")"
		failures.append(message)
		push_error("FAIL: " + message)


func set_flight(r: RULES, at: Vector3, yaw := 0.0, pitch := 0.0, speed := 15.0) -> void:
	r.state = RULES.STATE_FLIGHT
	r.state_time = 0.0
	r.position = at
	r.velocity = Vector3.ZERO
	r.yaw = yaw
	r.pitch = pitch
	r.speed = speed
	r.grounded = false
	r.failure_reason = ""
	r.landing_report = {}


func run_to_flight(r: RULES) -> int:
	var steps := 0
	while r.state != RULES.STATE_FLIGHT and steps < 2000:
		r.step(DT, {})
		steps += 1
	return steps


func crash_at_mast(r: RULES) -> int:
	set_flight(r, Vector3(-38.0, 16.0, 149.0), 0.0, 0.0, 20.0)
	r.state = RULES.STATE_FLIGHT
	var steps := 0
	while r.state == RULES.STATE_FLIGHT and steps < 300:
		r.step(DT, {})
		steps += 1
	return steps


func run() -> void:
	test_dialogue_data()
	test_transitions()
	test_landing_success()
	test_landing_failures()
	test_collisions_and_bounds()
	test_repeatable_retries()
	test_natural_dive_and_retry()
	test_no_campaign_save_references()
	await test_scene_integration()
	finish()


func test_dialogue_data() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIALOGUE_PATH))
	check("dialogue_is_json_object", parsed is Dictionary)
	if not parsed is Dictionary:
		return
	var mission: Dictionary = parsed.get("mission", {})
	check("dialogue_mission_id", String(mission.get("id", "")) == "first_in_dright")
	check("dialogue_mission_title", String(mission.get("title", "")) == "First in Dright")
	check("dialogue_sponsor_is_earls_mustard", String(mission.get("sponsor", "")) == "Earl's Mustard")
	var beats: Dictionary = parsed.get("beats", {})
	var all_present := true
	for state_name: String in RULES.STATES:
		if not beats.has(state_name) or not beats[state_name] is Dictionary:
			all_present = false
			continue
		var beat: Dictionary = beats[state_name]
		if String(beat.get("heading", "")).is_empty() or String(beat.get("objective", "")).is_empty() \
				or String(beat.get("prompt", "")).is_empty() or (beat.get("lines", []) as Array).is_empty():
			all_present = false
	check("dialogue_has_all_mission_states", all_present, str(beats.keys()))
	var briefing: Array = beats.get("briefing", {}).get("lines", [])
	var briefing_text := ""
	var speakers := {}
	for line: Variant in briefing:
		if line is Dictionary:
			briefing_text += String(line.get("text", "")) + " "
			speakers[String(line.get("speaker", ""))] = true
	check("dialogue_briefing_mentions_mistaken_pilot", briefing_text.contains("certified pilot") and briefing_text.contains("not a certified"))
	check("dialogue_briefing_mentions_solar_car", briefing_text.to_lower().contains("solar") and briefing_text.to_lower().contains("flying car"))
	check("dialogue_briefing_has_wilson_and_earl", speakers.has("Wilson") and speakers.has("Earl"), str(speakers.keys()))


func test_transitions() -> void:
	var r: RULES = RULES.new()
	check("initial_state_briefing", r.state == RULES.STATE_BRIEFING and r.attempts == 0)
	check("retry_rejected_in_briefing", not r.retry() and r.state == RULES.STATE_BRIEFING)
	r.step(1.0, {})
	check("briefing_does_not_advance_alone", r.state == RULES.STATE_BRIEFING)
	check("start_enters_countdown", r.start() and r.state == RULES.STATE_COUNTDOWN and r.events == ["countdown"])
	check("start_rejected_outside_briefing", not r.start())
	check("retry_rejected_in_countdown", not r.retry())
	r.step(1.0, {})
	r.step(1.0, {})
	r.step(0.5, {})
	check("countdown_still_running_at_half_second", r.state == RULES.STATE_COUNTDOWN and is_equal_approx(r.countdown, 0.5), str(r.countdown))
	check("retry_rejected_in_countdown_late", not r.retry())
	r.step(0.5, {})
	check("countdown_enters_launch_at_zero", r.state == RULES.STATE_LAUNCH and is_zero_approx(r.countdown) and r.events == ["countdown", "launch"])
	check("retry_rejected_in_launch", not r.retry())

	var saw_ramp := false
	var ramp_matches := true
	var frames := 0
	while r.state == RULES.STATE_LAUNCH and frames < 1000:
		r.step(DT, {})
		frames += 1
		if r.position.z > RULES.RAMP_START_Z + 1.0 and r.position.z < RULES.RAMP_END_Z - 1.0:
			saw_ramp = true
			if not is_equal_approx(r.position.y, r.ramp_height(r.position.z)):
				ramp_matches = false
		if r.state == RULES.STATE_LAUNCH:
			if not r.grounded or r.speed <= 0.0 or r.position.x != 0.0:
				ramp_matches = false
	check("launch_climbs_the_ramp", saw_ramp and ramp_matches, "frame %d" % frames)
	check("launch_enters_flight", r.state == RULES.STATE_FLIGHT and r.events == ["countdown", "launch", "flight"])
	check("launch_exit_position", r.position.is_equal_approx(Vector3(0.0, RULES.RAMP_HEIGHT, RULES.RAMP_END_Z)), str(r.position))
	check("launch_exit_pitch_matches_ramp", is_equal_approx(r.pitch, atan(RULES.RAMP_SLOPE)), str(r.pitch))
	check("launch_exit_speed_at_max", is_equal_approx(r.speed, RULES.LAUNCH_MAX_SPEED), str(r.speed))
	check("launch_exit_airborne", not r.grounded)
	check("launch_exit_vertical_velocity_positive", r.velocity.y > 0.0, str(r.velocity))
	check("retry_rejected_in_flight", not r.retry() and r.state == RULES.STATE_FLIGHT)


func test_landing_success() -> void:
	var r: RULES = RULES.new()
	set_flight(r, Vector3(0.0, 2.0, 190.0), 0.0, 0.08, 16.0)
	var steps := 0
	while r.state == RULES.STATE_FLIGHT and steps < 600:
		r.step(DT, {})
		steps += 1
	check("landing_success_state", r.state == RULES.STATE_LANDED, r.state + " " + str(r.landing_report))
	check("landing_success_report", bool(r.landing_report.get("landed", false)) \
		and bool(r.landing_report.get("on_runway", false)) \
		and (r.landing_report.get("reasons", []) as Array).is_empty(), str(r.landing_report))
	check("landing_success_grounded_on_runway", r.grounded and is_zero_approx(r.position.y) \
		and absf(r.position.x) <= RULES.RUNWAY_HALF_WIDTH \
		and r.position.z >= RULES.RUNWAY_Z_START and r.position.z <= RULES.RUNWAY_Z_END, str(r.position))
	check("landing_success_events_recorded", r.events.has(RULES.STATE_LANDED))
	# A successful landing can be retried.
	check("retry_allowed_after_landing", r.retry() and r.state == RULES.STATE_RETRY and r.attempts == 1)


func test_landing_failures() -> void:
	var cases := [
		{"label": "misaligned", "pos": Vector3(0.0, 0.01, 200.0), "yaw": 0.6, "pitch": 0.0, "speed": 15.0, "reason": "misaligned"},
		{"label": "off_runway", "pos": Vector3(20.0, 0.01, 200.0), "yaw": 0.0, "pitch": 0.0, "speed": 15.0, "reason": "off_runway"},
		{"label": "sink_rate", "pos": Vector3(0.0, 0.01, 200.0), "yaw": 0.0, "pitch": -0.22, "speed": 30.0, "reason": "sink_rate"},
		{"label": "too_fast", "pos": Vector3(0.0, 0.01, 200.0), "yaw": 0.0, "pitch": 0.0, "speed": 42.0, "reason": "too_fast"},
		{"label": "too_slow", "pos": Vector3(0.0, 0.01, 200.0), "yaw": 0.0, "pitch": 0.0, "speed": 2.5, "reason": "too_slow"},
		{"label": "nose_too_steep", "pos": Vector3(0.0, 0.01, 200.0), "yaw": 0.0, "pitch": -0.5, "speed": 15.0, "reason": "nose_too_steep"},
	]
	for item: Dictionary in cases:
		var r: RULES = RULES.new()
		set_flight(r, item.pos, item.yaw, item.pitch, item.speed)
		r.step(DT, {})
		check("landing_fail_%s_state_crash" % item.label, r.state == RULES.STATE_CRASH, r.state + " " + str(r.landing_report))
		check("landing_fail_%s_reason" % item.label, r.failure_reason == item.reason,
			r.failure_reason + " " + str(r.landing_report))
		check("landing_fail_%s_report_not_landed" % item.label, not bool(r.landing_report.get("landed", true)))
	# Runway boundary is inclusive. A touchdown just inside the edge is valid.
	var edge: RULES = RULES.new()
	set_flight(edge, Vector3(RULES.RUNWAY_HALF_WIDTH - 0.5, 0.01, RULES.RUNWAY_Z_START + 1.0), 0.0, 0.0, 15.0)
	edge.step(DT, {})
	check("landing_edge_inside_runway_is_valid", edge.state == RULES.STATE_LANDED, edge.state + " " + edge.failure_reason)


func test_collisions_and_bounds() -> void:
	# Collision with the radio mast away from the press: plain crash.
	var mast: RULES = RULES.new()
	var mast_steps := crash_at_mast(mast)
	check("collision_mast_ends_flight", mast.state == RULES.STATE_CRASH and mast_steps < 300, "%d steps %s" % [mast_steps, mast.state])
	check("collision_mast_reason", mast.failure_reason == "collision:radio_mast", mast.failure_reason)
	check("collision_mast_freezes_vehicle", mast.speed == 0.0 and mast.velocity == Vector3.ZERO)

	# Collision with the press stand: bad PR.
	var press: RULES = RULES.new()
	set_flight(press, Vector3(20.0, 3.0, 98.0), PI * 0.5, 0.0, 20.0)
	var press_steps := 0
	while press.state == RULES.STATE_FLIGHT and press_steps < 300:
		press.step(DT, {})
		press_steps += 1
	check("collision_press_stand_is_bad_pr", press.state == RULES.STATE_BAD_PR and press.failure_reason == "collision:press_stand",
		"%d steps %s %s" % [press_steps, press.state, press.failure_reason])

	# Ground contact in front of the press: bad PR.
	var ground_pr: RULES = RULES.new()
	set_flight(ground_pr, Vector3(20.0, 0.01, 110.0), 0.0, 0.0, 15.0)
	ground_pr.step(DT, {})
	check("ground_crash_in_press_zone_is_bad_pr", ground_pr.state == RULES.STATE_BAD_PR and ground_pr.failure_reason == "off_runway",
		ground_pr.state + " " + ground_pr.failure_reason)
	check("ground_crash_in_press_zone_location", ground_pr.in_pr_zone(ground_pr.position))

	# Ground contact away from the press and outside the runway: plain crash.
	var ground: RULES = RULES.new()
	set_flight(ground, Vector3(0.0, 0.01, 100.0), 0.0, 0.0, 15.0)
	ground.step(DT, {})
	check("ground_crash_outside_press_is_crash", ground.state == RULES.STATE_CRASH and ground.failure_reason == "off_runway",
		ground.state + " " + ground.failure_reason)

	# Leaving the course bounds fails.
	var bounds: RULES = RULES.new()
	set_flight(bounds, Vector3(88.0, 20.0, 150.0), PI * 0.5, 0.0, 20.0)
	var bound_steps := 0
	while bounds.state == RULES.STATE_FLIGHT and bound_steps < 100:
		bounds.step(DT, {})
		bound_steps += 1
	check("out_of_bounds_is_crash", bounds.state == RULES.STATE_CRASH and bounds.failure_reason == "out_of_bounds",
		"%d steps %s %s" % [bound_steps, bounds.state, bounds.failure_reason])

	# The ceiling clamps altitude without failing.
	var ceiling: RULES = RULES.new()
	set_flight(ceiling, Vector3(0.0, 59.0, 150.0), 0.0, 0.5, 25.0)
	for i in range(10):
		ceiling.step(DT, {"pitch": 1.0})
	check("ceiling_clamped_no_crash", ceiling.state == RULES.STATE_FLIGHT and ceiling.position.y <= RULES.CEILING_Y,
		"%s %.2f" % [ceiling.state, ceiling.position.y])


func test_repeatable_retries() -> void:
	var r: RULES = RULES.new()
	check("cycle_start", r.start() and r.state == RULES.STATE_COUNTDOWN and r.attempts == 0)
	var first_snapshot: Dictionary = {}
	var snapshots_equal := true
	var attempts_ok := true
	for cycle in range(3):
		run_to_flight(r)
		check("cycle_%d_reached_flight" % (cycle + 1), r.state == RULES.STATE_FLIGHT, r.state)
		check("cycle_%d_flight_entry_pose" % (cycle + 1),
			r.position.is_equal_approx(Vector3(0.0, RULES.RAMP_HEIGHT, RULES.RAMP_END_Z)) \
			and is_equal_approx(r.speed, RULES.LAUNCH_MAX_SPEED) and not r.grounded \
			and is_zero_approx(r.yaw) and is_equal_approx(r.pitch, atan(RULES.RAMP_SLOPE)), str(r.snapshot()))
		var snapshot := {
			"position": r.position, "velocity": r.velocity, "yaw": r.yaw,
			"pitch": r.pitch, "speed": r.speed, "grounded": r.grounded,
		}
		if cycle == 0:
			first_snapshot = snapshot
		elif snapshot != first_snapshot:
			snapshots_equal = false
		crash_at_mast(r)
		check("cycle_%d_crash_into_mast" % (cycle + 1),
			r.state == RULES.STATE_CRASH and r.failure_reason == "collision:radio_mast",
			r.state + " " + r.failure_reason)
		check("cycle_%d_retry_accepted" % (cycle + 1),
			r.retry() and r.state == RULES.STATE_RETRY and r.attempts == cycle + 1,
			"attempts %d state %s" % [r.attempts, r.state])
		if not (r.attempts == cycle + 1):
			attempts_ok = false
		check("cycle_%d_retry_resets_vehicle" % (cycle + 1),
			r.position == RULES.START_POSITION and r.velocity == Vector3.ZERO and r.speed == 0.0 \
			and r.grounded and is_zero_approx(r.yaw) and is_zero_approx(r.pitch) \
			and r.failure_reason.is_empty() and r.landing_report.is_empty(), str(r.snapshot()))
		check("cycle_%d_retry_rejects_duplicate" % (cycle + 1), not r.retry() and not r.start())
		r.step(RULES.RETRY_DELAY * 0.5, {})
		check("cycle_%d_retry_waiting" % (cycle + 1), r.state == RULES.STATE_RETRY)
		r.step(RULES.RETRY_DELAY * 0.5 + 0.01, {})
		check("cycle_%d_retry_returns_to_countdown" % (cycle + 1),
			r.state == RULES.STATE_COUNTDOWN and is_equal_approx(r.countdown, RULES.COUNTDOWN_SECONDS),
			r.state)
	check("retry_attempts_count_three_times", attempts_ok and r.attempts == 3, str(r.attempts))
	check("retry_flight_entries_are_identical", snapshots_equal)
	# Event log shows three complete retry cycles.
	var crash_count := r.events.count(RULES.STATE_CRASH)
	var retry_count := r.events.count(RULES.STATE_RETRY)
	var flight_count := r.events.count(RULES.STATE_FLIGHT)
	var countdown_count := r.events.count(RULES.STATE_COUNTDOWN)
	check("retry_event_cycle_counts", crash_count == 3 and retry_count == 3 and flight_count == 3 and countdown_count == 4,
		"crash %d retry %d flight %d countdown %d" % [crash_count, retry_count, flight_count, countdown_count])


func test_natural_dive_and_retry() -> void:
	# A full input-driven run: briefing, countdown, launch, dive into the
	# ground away from the runway and press, crash, retry, and a clean restart.
	for cycle in range(2):
		var r: RULES = RULES.new()
		check("dive_%d_start" % (cycle + 1), r.start())
		run_to_flight(r)
		var steps := 0
		while r.state == RULES.STATE_FLIGHT and steps < 3000:
			r.step(DT, {"pitch": -1.0})
			steps += 1
		check("dive_%d_crash" % (cycle + 1), r.state == RULES.STATE_CRASH and r.failure_reason == "off_runway",
			"%s %s at %s" % [r.state, r.failure_reason, str(r.position)])
		check("dive_%d_crash_outside_press_zone" % (cycle + 1), not r.in_pr_zone(r.position), str(r.position))
		check("dive_%d_retry" % (cycle + 1), r.retry() and r.state == RULES.STATE_RETRY)
		r.step(RULES.RETRY_DELAY + 0.01, {})
		check("dive_%d_back_to_countdown" % (cycle + 1), r.state == RULES.STATE_COUNTDOWN and r.position == RULES.START_POSITION)


func test_no_campaign_save_references() -> void:
	for path in [
		"res://first_in_dright/first_in_dright.gd",
		"res://first_in_dright/first_in_dright_rules.gd",
		"res://first_in_dright/first_in_dright.tscn",
	]:
		var source := FileAccess.get_file_as_string(path)
		check("source_has_no_campaign_save:" + path.get_file(),
			not source.contains("user://") and not source.contains("pilot_campaign") \
			and not source.contains("franklin_permit") and not source.contains("pilot_profiles") \
			and not source.contains("pilot_checkpoints"))


func save_fingerprint() -> String:
	var path := "user://franklin_permit.cfg"
	if not FileAccess.file_exists(path):
		return "absent"
	var bytes := FileAccess.get_file_as_bytes(path)
	return "%d:%s" % [bytes.size(), bytes.hex_encode()]


func environment_fingerprint(scene: Node) -> String:
	var parts: PackedStringArray = []
	for child: Node in scene.environment_root.get_children():
		if child is Node3D:
			var node := child as Node3D
			parts.append("%s@%s|%s" % [node.name, str(node.position), str(node.scale)])
		else:
			parts.append(String(child.name))
	return "\n".join(parts)


func test_scene_integration() -> void:
	var save_before := save_fingerprint()
	var scene: Node = load(SCENE_PATH).instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	check("scene_ready_in_briefing", scene.rules != null and scene.rules.state == RULES.STATE_BRIEFING, str(scene.rules.state))
	check("scene_dialogue_loaded", scene.dialogue_error.is_empty() and scene.dialogue.has("beats"), scene.dialogue_error)
	check("scene_shows_mission_title", scene.dialogue_heading.text == "First in Dright · Briefing", scene.dialogue_heading.text)
	check("scene_no_effects_initially", scene.effects_root.get_child_count() == 0)
	check("scene_environment_built", scene.environment_root.get_child_count() > 20, str(scene.environment_root.get_child_count()))
	var env_before := environment_fingerprint(scene)
	var env_count: int = scene.environment_root.get_child_count()

	check("scene_begin_mission", scene.begin_mission() and scene.rules.state == RULES.STATE_COUNTDOWN)
	await physics_frame
	var frames := 0
	while scene.rules.state != RULES.STATE_FLIGHT and frames < 800:
		await physics_frame
		frames += 1
	check("scene_reaches_flight", scene.rules.state == RULES.STATE_FLIGHT, "state %s after %d frames" % [scene.rules.state, frames])

	# Put the airborne car into the press zone and let the scene step it to a bad PR crash.
	scene.rules.position = Vector3(20.0, 0.01, 110.0)
	scene.rules.yaw = 0.0
	scene.rules.pitch = 0.0
	scene.rules.speed = 15.0
	scene.rules.grounded = false
	await physics_frame
	await physics_frame
	check("scene_bad_pr_state", scene.rules.state == RULES.STATE_BAD_PR, scene.rules.state)
	check("scene_cartoon_effects_spawned", scene.effects_root.get_child_count() > 0, str(scene.effects_root.get_child_count()))
	check("scene_crash_does_not_change_environment", environment_fingerprint(scene) == env_before \
		and scene.environment_root.get_child_count() == env_count)
	check("scene_bad_pr_hud", scene.dialogue_heading.text == "BAD PR!" and scene.dialogue_text.text.contains("Reason: off_runway"),
		scene.dialogue_text.text)
	check("scene_effects_are_transient_children", scene.effects_root.get_parent() == scene)

	check("scene_retry_accepted", scene.request_retry() and scene.rules.state == RULES.STATE_RETRY)
	await physics_frame
	await physics_frame
	check("scene_effects_cleared_on_retry", scene.effects_root.get_child_count() == 0, str(scene.effects_root.get_child_count()))
	check("scene_vehicle_reset_on_retry", scene.vehicle_root.position.is_equal_approx(RULES.START_POSITION),
		str(scene.vehicle_root.position))
	frames = 0
	while scene.rules.state != RULES.STATE_COUNTDOWN and frames < 200:
		await physics_frame
		frames += 1
	check("scene_retry_returns_to_countdown", scene.rules.state == RULES.STATE_COUNTDOWN, scene.rules.state)
	check("scene_attempt_incremented", scene.rules.attempts == 1, str(scene.rules.attempts))
	check("scene_environment_unchanged_after_retry", environment_fingerprint(scene) == env_before \
		and scene.environment_root.get_child_count() == env_count)
	check("scene_campaign_save_untouched", save_fingerprint() == save_before, save_before)

	scene.queue_free()
	await process_frame
	await physics_frame


func finish() -> void:
	finished = true
	if failures.is_empty():
		print("PASS: First in Dright fixtures - ", passed, " checks passed, 0 failed")
		quit(0)
	else:
		print("FAIL: First in Dright fixtures - ", passed, " passed, ", failures.size(), " failed")
		for failure: String in failures:
			print("  FAILED: ", failure)
		quit(1)
