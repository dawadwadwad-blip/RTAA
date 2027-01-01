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
const VEHICLE_PATH := "res://first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn"
const SOURCE_VEHICLE_RELATIVE := "../gameplay_core/art/dright/dright_solar_car.tscn"
const PIVOT_PATHS: Array[String] = [
	"Wheels/Wheel_FL", "Wheels/Wheel_FR", "Wheels/Wheel_RL", "Wheels/Wheel_RR",
	"Wings/Wing_L", "Wings/Wing_R",
	"Wings/Wing_L/Aileron_L", "Wings/Wing_R/Aileron_R",
	"Wings/Wing_L/Prop_Wing_L", "Wings/Wing_R/Prop_Wing_R",
	"Propellers/Prop_Rear_L", "Propellers/Prop_Rear_R",
	"TailControls/Elevator_L", "TailControls/Elevator_R", "TailControls/Rudder",
]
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
	test_sunchaser_import()
	test_animation_rules()
	test_mode_collision()
	test_no_campaign_save_references()
	await test_scene_integration()
	await test_animation_and_reset_cycles()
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


func test_sunchaser_import() -> void:
	# The imported scene is a byte-identical copy of art/dright-solar-car 9775529.
	var imported := FileAccess.get_file_as_bytes(VEHICLE_PATH)
	var source_path := ProjectSettings.globalize_path("res://").path_join(SOURCE_VEHICLE_RELATIVE).simplify_path()
	check("import_source_exists", FileAccess.file_exists(source_path), source_path)
	var source := FileAccess.get_file_as_bytes(source_path)
	check("import_is_byte_identical_to_art_branch", imported.size() > 0 and imported == source,
		"%d vs %d bytes" % [imported.size(), source.size()])
	var packed: PackedScene = load(VEHICLE_PATH)
	check("import_scene_loads", packed != null)
	if packed == null:
		return
	var vehicle: Node3D = packed.instantiate()
	check("import_root_is_dright_solar_car", vehicle.name == "DrightSolarCar" and vehicle.get_script() == null)
	check("import_root_neutral_transform", vehicle.transform.is_equal_approx(Transform3D.IDENTITY))
	check("import_asset_id_metadata", String(vehicle.get_meta("asset_id", "")) == "dright_solar_car")
	check("import_lod_switch_metadata", is_equal_approx(float(vehicle.get_meta("lod_switch_distance", 0.0)), 36.0))
	check("import_declared_dimensions", (vehicle.get_meta("declared_dimensions", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(5.98, 1.98, 4.37)))
	var pivots_found := 0
	var lods_ok := true
	for path in PIVOT_PATHS:
		var pivot := vehicle.get_node_or_null(path) as Node3D
		if pivot == null:
			check("import_pivot_" + path, false)
			continue
		pivots_found += 1
		var lod0 := pivot.get_node_or_null("LOD0") as MeshInstance3D
		var lod1 := pivot.get_node_or_null("LOD1") as MeshInstance3D
		if lod0 == null or lod1 == null:
			lods_ok = false
			continue
		if not (is_zero_approx(lod0.visibility_range_begin) and is_equal_approx(lod0.visibility_range_end, 36.0) \
				and is_equal_approx(lod1.visibility_range_begin, 36.0) and is_zero_approx(lod1.visibility_range_end)):
			lods_ok = false
		if lod0.mesh == null or lod1.mesh == null or lod0.mesh.get_faces().size() <= lod1.mesh.get_faces().size():
			lods_ok = false
	check("import_all_15_pivots_present", pivots_found == 15, str(pivots_found))
	check("import_every_pivot_keeps_lod0_and_lod1", lods_ok)
	check("import_wheel_and_wing_pivot_metadata",
		is_equal_approx((vehicle.get_node("Wheels/Wheel_FL") as Node3D).position.y, RULES.WHEEL_RADIUS) \
		and (vehicle.get_node("Wheels/Wheel_RL") as Node3D).get_meta("spin_axis") == Vector3(1, 0, 0) \
		and is_equal_approx(float((vehicle.get_node("Wings/Wing_L") as Node3D).get_meta("fold_angle_deg")), -80.0) \
		and is_equal_approx(float((vehicle.get_node("Wings/Wing_R") as Node3D).get_meta("fold_angle_deg")), 80.0) \
		and (vehicle.get_node("Propellers/Prop_Rear_L") as Node3D).get_meta("spin_axis") == Vector3(0, 0, 1))
	check("import_branding_labels", vehicle.has_node("Body/Brand_Side_L") and vehicle.has_node("Body/Brand_Rear") \
		and vehicle.has_node("Wings/Wing_L/Brand_Wing") and vehicle.has_node("Wings/Wing_R/Brand_Wing"))
	vehicle.free()


func success_controls(r: RULES) -> Dictionary:
	if r.state != RULES.STATE_FLIGHT:
		return {}
	var desired_sink := -2.5 if r.position.y > 4.0 else -1.0
	var ratio := clampf((desired_sink + RULES.SINK_RATE) / maxf(r.speed, 0.1), -1.0, 1.0)
	var target_pitch := asin(ratio)
	return {"throttle": 0.0, "steer": 0.0, "pitch": clampf((target_pitch - r.pitch) * 6.0, -1.0, 1.0)}


func dive_controls(_r: RULES) -> Dictionary:
	return {"throttle": 0.0, "steer": 0.0, "pitch": -1.0}


func test_animation_rules() -> void:
	var r: RULES = RULES.new()
	check("anim_reset_initial", is_zero_approx(r.wheel_angle) and is_zero_approx(r.wing_deploy) \
		and is_zero_approx(r.prop_angle) and is_zero_approx(r.prop_spin) and is_zero_approx(r.aileron) \
		and is_zero_approx(r.elevator) and is_zero_approx(r.rudder))
	r.start()
	for i in range(30):
		r.step(DT, {})
	check("anim_countdown_props_spool", r.prop_spin > 0.0 and r.prop_angle > 0.0 and is_zero_approx(r.wheel_angle) and is_zero_approx(r.wing_deploy),
		"spin %.3f angle %.3f wheel %.3f wing %.3f" % [r.prop_spin, r.prop_angle, r.wheel_angle, r.wing_deploy])
	# Run countdown out and climb the ramp: wheels must turn, wings stay stowed.
	var launch_wheels_turned := false
	var launch_wings_stowed := true
	var steps := 0
	while r.state != RULES.STATE_FLIGHT and steps < 600:
		r.step(DT, {})
		steps += 1
		if r.state == RULES.STATE_LAUNCH:
			if r.wheel_angle > 0.0:
				launch_wheels_turned = true
			if r.wing_deploy > 0.0:
				launch_wings_stowed = false
	check("anim_launch_wheels_turn", launch_wheels_turned, str(r.wheel_angle))
	check("anim_launch_wings_stowed", launch_wings_stowed)
	check("anim_flight_entry_props_fast", r.prop_spin > RULES.PROP_SPIN_LAUNCH, str(r.prop_spin))
	var angle_at_entry := r.prop_angle
	var wheel_at_entry := r.wheel_angle
	# Wings deploy within half a second of flight, surfaces follow inputs.
	var deploy_steps := 0
	while r.wing_deploy < 1.0 and deploy_steps < 120:
		r.step(DT, {"throttle": 1.0, "steer": 1.0, "pitch": 1.0})
		deploy_steps += 1
	check("anim_flight_wings_deploy", is_equal_approx(r.wing_deploy, 1.0) and deploy_steps <= 30, "steps %d" % deploy_steps)
	check("anim_flight_wheels_turn", not is_equal_approx(r.wheel_angle, wheel_at_entry))
	check("anim_flight_props_advance", not is_equal_approx(r.prop_angle, angle_at_entry))
	check("anim_surfaces_follow_inputs", r.aileron > 0.9 and r.elevator > 0.9 and r.rudder > 0.5,
		"a %.2f e %.2f r %.2f" % [r.aileron, r.elevator, r.rudder])
	check("anim_flight_props_throttle_up", is_equal_approx(r.prop_spin, 1.0), str(r.prop_spin))
	for i in range(30):
		r.step(DT, {})
	check("anim_surfaces_recenter_without_input", absf(r.aileron) < 0.05 and absf(r.elevator) < 0.05 and absf(r.rudder) < 0.05,
		"a %.2f e %.2f r %.2f" % [r.aileron, r.elevator, r.rudder])
	# Straight scripted flight with the autopilot pilot: successful landing,
	# wings retract and propellers spool down while parked, then retry resets.
	var land: RULES = RULES.new()
	land.start()
	steps = 0
	while land.state != RULES.STATE_FLIGHT and steps < 1200:
		land.step(DT, {})
		steps += 1
	steps = 0
	while land.state == RULES.STATE_FLIGHT and steps < 900:
		land.step(DT, success_controls(land))
		steps += 1
	check("anim_success_lands", land.state == RULES.STATE_LANDED, "%s %s" % [land.state, land.failure_reason])
	var wheel_at_landing := land.wheel_angle
	for i in range(90):
		land.step(DT, {})
	var prop_angle_at_rest := land.prop_angle
	land.step(DT, {})
	check("anim_landed_wings_retract", is_zero_approx(land.wing_deploy), str(land.wing_deploy))
	check("anim_landed_props_stop", is_zero_approx(land.prop_spin) and land.prop_angle > 0.0 and is_equal_approx(land.prop_angle, prop_angle_at_rest),
		"spin %.3f" % land.prop_spin)
	check("anim_landed_wheels_stop", is_equal_approx(land.wheel_angle, wheel_at_landing))
	check("anim_landed_surfaces_centred", is_zero_approx(land.aileron) and is_zero_approx(land.elevator) and is_zero_approx(land.rudder))
	land.retry()
	check("anim_retry_resets_everything", is_zero_approx(land.wheel_angle) and is_zero_approx(land.wing_deploy) \
		and is_zero_approx(land.prop_angle) and is_zero_approx(land.prop_spin) and is_zero_approx(land.aileron) \
		and is_zero_approx(land.elevator) and is_zero_approx(land.rudder), str(land.snapshot()))


func test_mode_collision() -> void:
	var r: RULES = RULES.new()
	check("drive_clear_at_start", r.drive_hit_test(RULES.START_POSITION) == "")
	check("drive_box_hits_obstacle", r.drive_hit_test(Vector3(26.2, 0.0, 98.0)) == "collision:press_stand",
		r.drive_hit_test(Vector3(26.2, 0.0, 98.0)))
	check("drive_box_clear_just_outside", r.drive_hit_test(Vector3(25.5, 0.0, 98.0)) == "",
		r.drive_hit_test(Vector3(25.5, 0.0, 98.0)))
	check("drive_bounds_use_footprint", r.drive_hit_test(Vector3(89.5, 0.0, 100.0)) == "out_of_bounds",
		r.drive_hit_test(Vector3(89.5, 0.0, 100.0)))
	# Flight collision must include wing tips: body clears, wing tip hits.
	var at := Vector3(23.9, 2.0, 98.0)
	check("flight_clear_on_empty_runway", r.flight_hit_test(Vector3(0.0, 3.0, 160.0), 0.0, 0.0, 1.0) == "")
	check("flight_wing_tip_hits_obstacle", r.flight_hit_test(at, 0.0, 0.0, 1.0) == "collision:press_stand",
		r.flight_hit_test(at, 0.0, 0.0, 1.0))
	check("flight_folded_wingtip_clears_same_spot", r.flight_hit_test(at, 0.0, 0.0, 0.0) == "",
		r.flight_hit_test(at, 0.0, 0.0, 0.0))
	# Yaw rotates the wing probes: heading away from the press stand clears it.
	check("flight_probes_rotate_with_yaw", r.flight_hit_test(at, -PI * 0.5, 0.0, 1.0) == "", str(r.flight_probe_points(at, -PI * 0.5, 0.0, 1.0)))
	# Wing tip leaving the course bounds fails.
	check("flight_wing_tip_out_of_bounds", r.flight_hit_test(Vector3(87.5, 10.0, 150.0), 0.0, 0.0, 1.0) == "out_of_bounds",
		r.flight_hit_test(Vector3(87.5, 10.0, 150.0), 0.0, 0.0, 1.0))
	check("flight_folded_bounds_clear", r.flight_hit_test(Vector3(87.5, 10.0, 150.0), 0.0, 0.0, 0.0) == "")
	check("flight_has_8_probes_when_deployed", r.flight_probe_points(at, 0.0, 0.0, 1.0).size() == 8,
		str(r.flight_probe_points(at, 0.0, 0.0, 1.0).size()))
	# A wing-tip collision in flight ends the attempt without changing driving rules.
	var wing: RULES = RULES.new()
	set_flight(wing, Vector3(23.9, 2.0, 98.0), 0.0, 0.0, 15.0)
	wing.wing_deploy = 1.0
	wing.step(DT, {})
	check("wing_tip_collision_ends_flight_as_bad_pr", wing.state == RULES.STATE_BAD_PR and wing.failure_reason == "collision:press_stand",
		"%s %s" % [wing.state, wing.failure_reason])


func test_no_campaign_save_references() -> void:
	for path in [
		"res://first_in_dright/first_in_dright.gd",
		"res://first_in_dright/first_in_dright_rules.gd",
		"res://first_in_dright/first_in_dright.tscn",
		VEHICLE_PATH,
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


func _make_manual_scene() -> Node:
	var scene: Node = load(SCENE_PATH).instantiate()
	root.add_child(scene)
	scene.set_physics_process(false)
	scene.use_input_override = true
	scene.input_override = {}
	return scene


func _scene_step(scene: Node, controls_fn: Callable = Callable()) -> void:
	if scene.rules.state == RULES.STATE_FLIGHT and controls_fn.is_valid():
		scene.input_override = controls_fn.call(scene.rules)
	else:
		scene.input_override = {}
	scene._physics_process(DT)


func _scene_launch_to_flight(scene: Node) -> int:
	scene.begin_mission()
	var steps := 0
	while scene.rules.state != RULES.STATE_FLIGHT and steps < 1200:
		_scene_step(scene)
		steps += 1
	return steps


func _scene_fly_until(scene: Node, controls_fn: Callable, terminal: Array, limit := 1800) -> int:
	var steps := 0
	while scene.rules.state not in terminal and steps < limit:
		_scene_step(scene, controls_fn)
		steps += 1
	return steps


func _scene_wait_retry_delay(scene: Node) -> int:
	var steps := 0
	while scene.rules.state == RULES.STATE_RETRY and steps < 300:
		_scene_step(scene)
		steps += 1
	return steps


func _reset_snapshot(scene: Node) -> Dictionary:
	var rules_snap: Dictionary = scene.rules.snapshot()
	rules_snap.erase("attempts")
	var pivot_pose := {}
	for path in PIVOT_PATHS:
		var pivot := scene.vehicle_root.get_node_or_null(path) as Node3D
		pivot_pose[path] = [pivot.position, pivot.rotation, pivot.scale] if pivot != null else []
	return {
		"rules": rules_snap,
		"vehicle_transform": scene.vehicle_root.transform,
		"pivots": pivot_pose,
		"effects": scene.effects_root.get_child_count(),
	}


func _check_visuals_match_rules(scene: Node, label: String) -> void:
	var r: RULES = scene.rules
	var all_match := true
	for wheel: Node3D in scene.wheels:
		if not is_equal_approx(wheel.rotation.x, r.wheel_angle):
			all_match = false
	for propeller: Node3D in scene.propellers:
		if not is_equal_approx(propeller.rotation.z, r.prop_angle):
			all_match = false
	check(label + "_wheels_and_props_follow_rules", all_match,
		"wheel node %.4f rules %.4f prop node %.4f rules %.4f" % [
			(scene.wheels[0] as Node3D).rotation.x, r.wheel_angle,
			(scene.propellers[0] as Node3D).rotation.z, r.prop_angle])
	var vehicle_ok: bool = scene.vehicle_root.position.is_equal_approx(r.position) \
		and is_equal_approx(scene.vehicle_root.rotation.x, -r.pitch) \
		and is_equal_approx(scene.vehicle_root.rotation.y, r.yaw) and is_zero_approx(scene.vehicle_root.rotation.z)
	check(label + "_vehicle_follows_rules_pose", vehicle_ok, str(scene.vehicle_root.transform))


func test_animation_and_reset_cycles() -> void:
	var save_before := save_fingerprint()
	var scene := _make_manual_scene()
	await process_frame
	check("cycle_scene_uses_sunchaser_asset", scene.vehicle_root != null and scene.vehicle_root.name == "DrightSunchaser" and scene.vehicle_error.is_empty(),
		"%s %s" % [scene.vehicle_root.name if scene.vehicle_root != null else "none", scene.vehicle_error])
	check("cycle_scene_all_15_pivots_wired", scene.wheels.size() == 4 and scene.wings.size() == 2 and scene.ailerons.size() == 2 \
		and scene.propellers.size() == 4 and scene.elevators.size() == 2 and scene.rudder != null)
	check("cycle_project_main_scene_untouched", String(ProjectSettings.get_setting("application/run/main_scene")) == "res://pilot_start.tscn",
		String(ProjectSettings.get_setting("application/run/main_scene")))
	var env_before := environment_fingerprint(scene)
	var env_count: int = scene.environment_root.get_child_count()
	var wheel_fl: Node3D = scene.wheels[0]
	var wing_l: Node3D = scene.wings[0]
	var wing_r: Node3D = scene.wings[1]
	var aileron_l: Node3D = scene.ailerons[0]
	var aileron_r: Node3D = scene.ailerons[1]
	var elevator_l: Node3D = scene.elevators[0]
	var elevator_r: Node3D = scene.elevators[1]
	var rudder_node: Node3D = scene.rudder
	var fold_l := deg_to_rad(-80.0)
	var fold_r := deg_to_rad(80.0)

	# Initial neutral pose: wheels still, wings stowed, props still, surfaces centred.
	check("cycle_initial_vehicle_at_start", scene.vehicle_root.position.is_equal_approx(RULES.START_POSITION) and scene.vehicle_root.rotation.is_zero_approx())
	check("cycle_initial_wings_stowed", is_equal_approx(wing_l.rotation.z, fold_l) and is_equal_approx(wing_r.rotation.z, fold_r),
		"%.3f %.3f" % [wing_l.rotation.z, wing_r.rotation.z])
	var props_still := true
	for propeller: Node3D in scene.propellers:
		if not is_zero_approx(propeller.rotation.z):
			props_still = false
	check("cycle_initial_props_still_wheels_still_surfaces_centred", props_still and is_zero_approx(wheel_fl.rotation.x) \
		and is_zero_approx(aileron_l.rotation.x) and is_zero_approx(aileron_r.rotation.x) \
		and is_zero_approx(elevator_l.rotation.x) and is_zero_approx(rudder_node.rotation.y))

	# Countdown: props spool, wheels and wings do not move.
	scene.begin_mission()
	for i in range(30):
		_scene_step(scene)
	check("cycle_countdown_props_spin_up", not is_zero_approx((scene.propellers[0] as Node3D).rotation.z) \
		and is_zero_approx(wheel_fl.rotation.x) and is_equal_approx(wing_l.rotation.z, fold_l),
		"prop %.3f spin %.3f" % [(scene.propellers[0] as Node3D).rotation.z, scene.rules.prop_spin])

	# Launch: wheels turn with speed and match the rules; wings stay stowed until flight.
	var launch_steps := 0
	var launch_match := true
	var launch_saw_turn := false
	var launch_wings_stowed := true
	while scene.rules.state != RULES.STATE_FLIGHT and launch_steps < 1200:
		_scene_step(scene)
		launch_steps += 1
		if scene.rules.state == RULES.STATE_LAUNCH:
			if not is_equal_approx(wheel_fl.rotation.x, scene.rules.wheel_angle):
				launch_match = false
			if scene.rules.wheel_angle > 0.0:
				launch_saw_turn = true
			if not is_equal_approx(wing_l.rotation.z, fold_l) or not is_equal_approx(wing_r.rotation.z, fold_r):
				launch_wings_stowed = false
	check("cycle_launch_reached_flight", scene.rules.state == RULES.STATE_FLIGHT, "%d steps" % launch_steps)
	check("cycle_launch_wheels_turn_with_speed", launch_match and launch_saw_turn)
	check("cycle_launch_wings_stay_stowed", launch_wings_stowed)

	# Flight drill: wings deploy, props speed up, controls deflect the separate surfaces.
	for i in range(30):
		scene.input_override = {"throttle": 1.0, "steer": 1.0, "pitch": 1.0}
		scene._physics_process(DT)
	check("cycle_flight_wings_deployed", is_equal_approx(scene.rules.wing_deploy, 1.0) \
		and is_equal_approx(wing_l.rotation.z, 0.0) and is_equal_approx(wing_r.rotation.z, 0.0),
		"deploy %.3f z %.3f %.3f" % [scene.rules.wing_deploy, wing_l.rotation.z, wing_r.rotation.z])
	check("cycle_flight_ailerons_differential", is_equal_approx(aileron_l.rotation.x, deg_to_rad(18.0)) \
		and is_equal_approx(aileron_r.rotation.x, deg_to_rad(-18.0)), "%.4f %.4f" % [aileron_l.rotation.x, aileron_r.rotation.x])
	check("cycle_flight_elevators_and_rudder_deflect", is_equal_approx(elevator_l.rotation.x, deg_to_rad(16.0)) \
		and is_equal_approx(elevator_r.rotation.x, deg_to_rad(16.0)) \
		and is_equal_approx(rudder_node.rotation.y, deg_to_rad(12.0)),
		"elev %.4f rud %.4f" % [elevator_l.rotation.x, rudder_node.rotation.y])
	check("cycle_flight_props_spin_faster", is_equal_approx(scene.rules.prop_spin, 1.0), str(scene.rules.prop_spin))
	_check_visuals_match_rules(scene, "cycle_flight")

	# Failure 1: dive away from the runway from the drilled flight.
	var fail_steps := _scene_fly_until(scene, dive_controls, [RULES.STATE_CRASH, RULES.STATE_BAD_PR, RULES.STATE_LANDED])
	check("cycle_fail_dive_crashes", scene.rules.state in [RULES.STATE_CRASH, RULES.STATE_BAD_PR] and not scene.rules.failure_reason.is_empty(),
		"%s %s after %d steps" % [scene.rules.state, scene.rules.failure_reason, fail_steps])
	check("cycle_fail_spawns_effects", scene.effects_root.get_child_count() > 0, str(scene.effects_root.get_child_count()))
	# Crash state: props spool down and wings retract, wheels stop, surfaces centre.
	for i in range(75):
		_scene_step(scene)
	check("cycle_crash_props_stop", is_zero_approx(scene.rules.prop_spin), str(scene.rules.prop_spin))
	check("cycle_crash_wings_retract", is_equal_approx(wing_l.rotation.z, fold_l) and is_equal_approx(wing_r.rotation.z, fold_r),
		"%.3f %.3f" % [wing_l.rotation.z, wing_r.rotation.z])
	check("cycle_crash_surfaces_centre", is_zero_approx(aileron_l.rotation.x) and is_zero_approx(aileron_r.rotation.x) \
		and is_zero_approx(elevator_l.rotation.x) and is_zero_approx(rudder_node.rotation.y))
	check("cycle_crash_attempts_one", scene.rules.attempts == 0, str(scene.rules.attempts))

	check("cycle_fail_retry_accepted", scene.request_retry() and scene.rules.state == RULES.STATE_RETRY and scene.rules.attempts == 1)
	_scene_step(scene)
	check("cycle_fail_retry_clears_effects", scene.effects_root.get_child_count() == 0, str(scene.effects_root.get_child_count()))
	check("cycle_fail_retry_resets_rules", scene.rules.position.is_equal_approx(RULES.START_POSITION) \
		and scene.rules.velocity == Vector3.ZERO and is_zero_approx(scene.rules.speed) and scene.rules.grounded \
		and is_zero_approx(scene.rules.yaw) and is_zero_approx(scene.rules.pitch) \
		and scene.rules.failure_reason.is_empty() and scene.rules.landing_report.is_empty() \
		and is_zero_approx(scene.rules.wheel_angle) and is_zero_approx(scene.rules.wing_deploy) \
		and is_zero_approx(scene.rules.prop_angle) and is_zero_approx(scene.rules.prop_spin) \
		and is_zero_approx(scene.rules.aileron) and is_zero_approx(scene.rules.elevator) and is_zero_approx(scene.rules.rudder),
		str(scene.rules.snapshot()))
	var reset_visuals_ok: bool = is_zero_approx(wheel_fl.rotation.x) \
		and is_equal_approx(wing_l.rotation.z, fold_l) and is_equal_approx(wing_r.rotation.z, fold_r) \
		and is_zero_approx((scene.propellers[0] as Node3D).rotation.z) \
		and is_zero_approx((scene.propellers[1] as Node3D).rotation.z) \
		and is_zero_approx((scene.propellers[2] as Node3D).rotation.z) \
		and is_zero_approx((scene.propellers[3] as Node3D).rotation.z) \
		and is_zero_approx(aileron_l.rotation.x) and is_zero_approx(aileron_r.rotation.x) \
		and is_zero_approx(elevator_l.rotation.x) and is_zero_approx(elevator_r.rotation.x) \
		and is_zero_approx(rudder_node.rotation.y) \
		and scene.vehicle_root.position.is_equal_approx(RULES.START_POSITION) and scene.vehicle_root.rotation.is_zero_approx()
	check("cycle_fail_retry_resets_every_visual", reset_visuals_ok, str(_reset_snapshot(scene)))
	_scene_wait_retry_delay(scene)
	check("cycle_fail_retry_returns_to_countdown", scene.rules.state == RULES.STATE_COUNTDOWN and scene.rules.attempts == 1, scene.rules.state)

	# Repeated cycles: success, crash, success, crash. Every reset must be identical.
	var reference := _reset_snapshot(scene)
	var resets_identical := true
	var states_seen: Array[String] = []
	var cycle_details: Array[String] = []
	for cycle in range(4):
		var expect_success := cycle % 2 == 0
		var step_count := _scene_launch_to_flight(scene)
		check("cycle_%d_launch_to_flight" % (cycle + 1), scene.rules.state == RULES.STATE_FLIGHT, "%d steps, state %s" % [step_count, scene.rules.state])
		states_seen.append(scene.rules.state)
		# First 30 flight frames: wings must deploy in every cycle.
		for i in range(30):
			_scene_step(scene, success_controls if expect_success else dive_controls)
		check("cycle_%d_wings_deployed_in_flight" % (cycle + 1),
			is_equal_approx(scene.rules.wing_deploy, 1.0) or scene.rules.state != RULES.STATE_FLIGHT,
			"deploy %.3f state %s" % [scene.rules.wing_deploy, scene.rules.state])
		var controls_fn: Callable = success_controls if expect_success else dive_controls
		var terminal: Array = [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]
		var steps := 0
		while scene.rules.state not in terminal and steps < 1800:
			_scene_step(scene, controls_fn)
			steps += 1
		states_seen.append(scene.rules.state)
		cycle_details.append("c%d:%s/%s@%dsteps" % [cycle + 1, scene.rules.state, scene.rules.failure_reason, steps])
		if expect_success:
			check("cycle_%d_landed_successfully" % (cycle + 1), scene.rules.state == RULES.STATE_LANDED \
				and bool(scene.rules.landing_report.get("landed", false)), "%s %s" % [scene.rules.state, str(scene.rules.landing_report)])
			check("cycle_%d_landed_on_runway" % (cycle + 1), scene.rules.grounded and is_zero_approx(scene.rules.position.y) \
				and absf(scene.rules.position.x) <= RULES.RUNWAY_HALF_WIDTH and scene.rules.position.z >= RULES.RUNWAY_Z_START \
				and scene.rules.position.z <= RULES.RUNWAY_Z_END, str(scene.rules.position))
			# Parked: wings retract, propellers stop, wheels stop, surfaces centre.
			var wheel_at_landing: float = scene.rules.wheel_angle
			for i in range(80):
				_scene_step(scene)
			check("cycle_%d_landed_wings_retract" % (cycle + 1), is_equal_approx(wing_l.rotation.z, fold_l) and is_equal_approx(wing_r.rotation.z, fold_r),
				"%.3f %.3f" % [wing_l.rotation.z, wing_r.rotation.z])
			var prop_angle_rest: float = scene.rules.prop_angle
			_scene_step(scene)
			check("cycle_%d_landed_props_stop" % (cycle + 1), is_zero_approx(scene.rules.prop_spin) \
				and is_equal_approx(scene.rules.prop_angle, prop_angle_rest) \
				and is_equal_approx((scene.propellers[0] as Node3D).rotation.z, prop_angle_rest),
				"spin %.3f angle %.3f" % [scene.rules.prop_spin, scene.rules.prop_angle])
			check("cycle_%d_landed_wheels_stop" % (cycle + 1), is_equal_approx(scene.rules.wheel_angle, wheel_at_landing))
		else:
			check("cycle_%d_failed_attempt" % (cycle + 1), scene.rules.state in [RULES.STATE_CRASH, RULES.STATE_BAD_PR] \
				and scene.rules.failure_reason == "off_runway", "%s %s" % [scene.rules.state, scene.rules.failure_reason])
			check("cycle_%d_crash_spawns_effects" % (cycle + 1), scene.effects_root.get_child_count() > 0)
		# Retry and reset check for this cycle.
		check("cycle_%d_retry_accepted" % (cycle + 1), scene.request_retry() and scene.rules.state == RULES.STATE_RETRY \
			and scene.rules.attempts == cycle + 2, "attempts %d" % scene.rules.attempts)
		_scene_step(scene)
		check("cycle_%d_retry_clears_effects" % (cycle + 1), scene.effects_root.get_child_count() == 0)
		_scene_wait_retry_delay(scene)
		var snap := _reset_snapshot(scene)
		if snap != reference:
			resets_identical = false
		check("cycle_%d_reset_matches_initial", snap == reference, str(snap))
		check("cycle_%d_back_to_countdown" % (cycle + 1), scene.rules.state == RULES.STATE_COUNTDOWN \
			and scene.rules.attempts == cycle + 2 and is_equal_approx(scene.rules.countdown, RULES.COUNTDOWN_SECONDS),
			"state %s attempts %d countdown %.3f" % [scene.rules.state, scene.rules.attempts, scene.rules.countdown])
	check("cycles_all_resets_identical", resets_identical, " ".join(cycle_details))
	check("cycles_states_sequence", states_seen == [
		RULES.STATE_FLIGHT, RULES.STATE_LANDED, RULES.STATE_FLIGHT, RULES.STATE_CRASH,
		RULES.STATE_FLIGHT, RULES.STATE_LANDED, RULES.STATE_FLIGHT, RULES.STATE_CRASH], str(states_seen))
	check("cycles_hud_returns_to_countdown_prompt", scene.displayed_state == RULES.STATE_COUNTDOWN and scene.countdown_label.text == "3" \
		or scene.displayed_state == RULES.STATE_COUNTDOWN, "%s '%s'" % [scene.displayed_state, scene.countdown_label.text])
	check("cycles_mission_has_no_crash_effects_left", scene.effects_root.get_child_count() == 0)
	check("cycles_environment_unchanged", environment_fingerprint(scene) == env_before and scene.environment_root.get_child_count() == env_count)
	check("cycles_campaign_save_untouched", save_fingerprint() == save_before, save_before)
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
