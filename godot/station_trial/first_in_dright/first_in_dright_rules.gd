extends RefCounted
## Deterministic rules for the standalone "First in Dright" test mission.
##
## The rules own the mission state machine and the arcade vehicle motion.
## The scene only reads input, draws the generic test course and the Dright
## Sunchaser, and turns state changes and animation values into movement, HUD
## text and transient cartoon effects. Nothing here writes saves or changes
## city content.

const STATE_BRIEFING := "briefing"
const STATE_COUNTDOWN := "countdown"
const STATE_LAUNCH := "launch"
const STATE_FLIGHT := "flight"
const STATE_LANDED := "landed"
const STATE_CRASH := "crash"
const STATE_BAD_PR := "bad_pr"
const STATE_RETRY := "retry"
const STATES: Array[String] = [
	STATE_BRIEFING, STATE_COUNTDOWN, STATE_LAUNCH, STATE_FLIGHT,
	STATE_LANDED, STATE_CRASH, STATE_BAD_PR, STATE_RETRY,
]
const DIALOGUE_PATH := "res://first_in_dright/data/first_in_dright_dialogue.json"

# Generic test course, laid out along +Z with the vehicle starting at the origin.
const GROUND_Y := 0.0
const COURSE_MIN := Vector2(-90.0, -30.0)
const COURSE_MAX := Vector2(90.0, 320.0)
const CEILING_Y := 60.0
const START_POSITION := Vector3(0.0, 0.0, 0.0)

const RAMP_START_Z := 30.0
const RAMP_END_Z := 60.0
const RAMP_HEIGHT := 9.0
const RAMP_SLOPE := 0.3
const RAMP_WIDTH := 10.0

const LAUNCH_ACCEL := 14.0
const LAUNCH_MAX_SPEED := 30.0

const RUNWAY_Z_START := 140.0
const RUNWAY_Z_END := 260.0
const RUNWAY_HALF_WIDTH := 12.0
const RUNWAY_YAW := 0.0
const LANDING_MAX_YAW := 0.30
const LANDING_MAX_PITCH := 0.25
const LANDING_MAX_SINK := 5.0
const LANDING_MAX_SPEED := 40.0
const LANDING_MIN_SPEED := 5.0

const CRUISE_SPEED := 20.0
const FLIGHT_THROTTLE_ACCEL := 9.0
const FLIGHT_BRAKE_DECEL := 16.0
const FLIGHT_COAST_DECEL := 2.0
const FLIGHT_MIN_SPEED := 2.0
const FLIGHT_MAX_SPEED := 44.0
const YAW_RATE := 1.1
const MAX_PITCH := 0.55
const PITCH_RATE := 2.2
const SINK_RATE := 1.2

# Animation values driven by the arcade controller. The scene maps these to
# the Sunchaser's separate pivots: wheels (X spin), wings (Z fold), propellers
# (Z spin) and ailerons/elevators/rudder (hinges).
const WHEEL_RADIUS := 0.30
const WHEEL_AIR_SPIN_FACTOR := 0.35
const WING_HINGE_X := 0.64
const WING_HALF_SPAN := 2.35
const WING_DEPLOY_RATE := 2.5
const WING_RETRACT_RATE := 1.6
const PROP_SPIN_RATE := 36.0
const PROP_SPIN_ACCEL := 2.5
const SURFACE_RATE := 6.0
const PROP_SPIN_COUNTDOWN := 0.2
const PROP_SPIN_LAUNCH := 0.55
const PROP_SPIN_FLIGHT_BASE := 0.7
const PROP_SPIN_FLIGHT_THROTTLE := 0.3

# Simple gameplay collision per mode. Driving uses a grounded car-footprint
# box. Flight uses sphere probes at body, nose, tail, fin, mid-wings and wing
# tips, so a wing tip can hit an obstacle that the body clears. Wing probe
# offsets shrink toward the roof hinge while the wings fold.
const DRIVE_HALF_EXTENTS := Vector3(1.0, 0.95, 2.25)
const FLIGHT_BODY_PROBES: Array[Dictionary] = [
	{"id": "centre", "offset": Vector3(0.0, 1.0, 0.0), "radius": 0.85},
	{"id": "nose", "offset": Vector3(0.0, 0.9, 2.2), "radius": 0.45},
	{"id": "tail", "offset": Vector3(0.0, 1.05, -2.2), "radius": 0.45},
	{"id": "tail_fin", "offset": Vector3(0.0, 1.85, -1.65), "radius": 0.30},
]
const FLIGHT_WING_PROBES: Array[Dictionary] = [
	{"id": "wing_mid", "offset": Vector3(1.65, 1.55, -0.05), "radius": 0.40},
	{"id": "wing_tip", "offset": Vector3(2.95, 1.62, -0.15), "radius": 0.35},
]

const COUNTDOWN_SECONDS := 3.0
const RETRY_DELAY := 0.75
const EFFECTS_SECONDS := 1.6

# Crashes inside this box happen in front of the Earl's Mustard press stand
# and become the "bad PR" outcome instead of a plain crash.
const PR_ZONE_MIN := Vector2(18.0, 82.0)
const PR_ZONE_MAX := Vector2(55.0, 114.0)

const OBSTACLES: Array[Dictionary] = [
	{"id": "press_stand", "center": Vector3(34.0, 3.5, 98.0), "half": Vector3(7.0, 3.5, 6.0)},
	{"id": "workshop", "center": Vector3(-40.0, 5.0, 95.0), "half": Vector3(8.0, 5.0, 8.0)},
	{"id": "radio_mast", "center": Vector3(-38.0, 16.0, 155.0), "half": Vector3(2.0, 16.0, 2.0)},
	{"id": "barn", "center": Vector3(38.0, 5.0, 200.0), "half": Vector3(9.0, 5.0, 13.0)},
]

var state := STATE_BRIEFING
var state_time := 0.0
var countdown := COUNTDOWN_SECONDS
var attempts := 0
var position := START_POSITION
var velocity := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var speed := 0.0
var grounded := true
var failure_reason := ""
var landing_report: Dictionary = {}
var events: Array[String] = []

# Animation state. 0..1 for wing_deploy, prop_spin, deflections and 0..1 inputs;
# radians for wheel_angle and prop_angle.
var wheel_angle := 0.0
var wing_deploy := 0.0
var prop_angle := 0.0
var prop_spin := 0.0
var aileron := 0.0
var elevator := 0.0
var rudder := 0.0


func start() -> bool:
	if state != STATE_BRIEFING:
		return false
	_reset_vehicle()
	_enter(STATE_COUNTDOWN)
	return true


func retry() -> bool:
	if state not in [STATE_LANDED, STATE_CRASH, STATE_BAD_PR]:
		return false
	attempts += 1
	failure_reason = ""
	landing_report = {}
	_reset_vehicle()
	_enter(STATE_RETRY)
	return true


func step(dt: float, controls: Dictionary = {}) -> void:
	if dt <= 0.0:
		return
	state_time += dt
	match state:
		STATE_COUNTDOWN:
			countdown = maxf(0.0, countdown - dt)
			if countdown <= 0.0:
				_enter(STATE_LAUNCH)
		STATE_LAUNCH:
			_step_launch(dt)
		STATE_FLIGHT:
			_step_flight(dt, controls)
		STATE_RETRY:
			if state_time >= RETRY_DELAY:
				_reset_vehicle()
				_enter(STATE_COUNTDOWN)
		_:
			pass
	_step_animation(dt, controls)


func ramp_height(z: float) -> float:
	if z <= RAMP_START_Z:
		return 0.0
	if z >= RAMP_END_Z:
		return RAMP_HEIGHT
	return (z - RAMP_START_Z) * (RAMP_HEIGHT / (RAMP_END_Z - RAMP_START_Z))


func forward_vector() -> Vector3:
	return Vector3(sin(yaw), 0.0, cos(yaw))


func in_pr_zone(point: Vector3) -> bool:
	return point.x >= PR_ZONE_MIN.x and point.x <= PR_ZONE_MAX.x \
		and point.z >= PR_ZONE_MIN.y and point.z <= PR_ZONE_MAX.y


## Driving collision: grounded car footprint box against the course bounds and
## obstacles. Returns "" when clear, otherwise a failure reason.
func drive_hit_test(at: Vector3) -> String:
	var half := DRIVE_HALF_EXTENTS
	if at.x - half.x < COURSE_MIN.x or at.x + half.x > COURSE_MAX.x \
			or at.z - half.z < COURSE_MIN.y or at.z + half.z > COURSE_MAX.y:
		return "out_of_bounds"
	var center := at + Vector3(0.0, half.y, 0.0)
	for obstacle: Dictionary in OBSTACLES:
		var c: Vector3 = obstacle.center
		var h: Vector3 = obstacle.half
		if absf(center.x - c.x) <= half.x + h.x \
				and absf(center.y - c.y) <= half.y + h.y \
				and absf(center.z - c.z) <= half.z + h.z:
			return "collision:" + String(obstacle.id)
	return ""


## Flight collision probes in world space for the given pose and wing state.
func flight_probe_points(at: Vector3, yaw_value: float, pitch_value: float, deploy: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var basis := Basis.from_euler(Vector3(-pitch_value, yaw_value, 0.0))
	for probe: Dictionary in FLIGHT_BODY_PROBES:
		result.append({
			"id": String(probe.id),
			"center": at + basis * (probe.offset as Vector3),
			"radius": float(probe.radius),
		})
	for probe: Dictionary in FLIGHT_WING_PROBES:
		var offset: Vector3 = probe.offset
		var outward := WING_HINGE_X + (absf(offset.x) - WING_HINGE_X) * clampf(deploy, 0.0, 1.0)
		for side in [-1.0, 1.0]:
			var local := Vector3(float(side) * outward, offset.y, offset.z)
			result.append({
				"id": "%s_%s" % [String(probe.id), "L" if float(side) < 0.0 else "R"],
				"center": at + basis * local,
				"radius": float(probe.radius),
			})
	return result


## Flight collision: wing-aware probes against the course bounds and obstacles.
## Returns "" when clear, otherwise a failure reason.
func flight_hit_test(at: Vector3, yaw_value: float, pitch_value: float, deploy: float) -> String:
	for probe: Dictionary in flight_probe_points(at, yaw_value, pitch_value, deploy):
		var point: Vector3 = probe.center
		if point.x < COURSE_MIN.x or point.x > COURSE_MAX.x \
				or point.z < COURSE_MIN.y or point.z > COURSE_MAX.y:
			return "out_of_bounds"
		var radius: float = probe.radius
		for obstacle: Dictionary in OBSTACLES:
			if _probe_hits_obstacle(point, radius, obstacle):
				return "collision:" + String(obstacle.id)
	return ""


func evaluate_touchdown(vertical_speed: float) -> Dictionary:
	var alignment := absf(wrapf(yaw - RUNWAY_YAW, -PI, PI))
	var on_runway := absf(position.x) <= RUNWAY_HALF_WIDTH \
		and position.z >= RUNWAY_Z_START and position.z <= RUNWAY_Z_END
	var reasons: Array[String] = []
	if not on_runway:
		reasons.append("off_runway")
	if alignment > LANDING_MAX_YAW:
		reasons.append("misaligned")
	if absf(pitch) > LANDING_MAX_PITCH:
		reasons.append("nose_too_steep")
	if vertical_speed < -LANDING_MAX_SINK:
		reasons.append("sink_rate")
	if speed > LANDING_MAX_SPEED:
		reasons.append("too_fast")
	if speed < LANDING_MIN_SPEED:
		reasons.append("too_slow")
	var report := {
		"landed": reasons.is_empty(),
		"on_runway": on_runway,
		"alignment": alignment,
		"descent_rate": -vertical_speed,
		"speed": speed,
		"pitch": pitch,
		"position": position,
		"runway_offset": position.x - 0.0,
		"reasons": reasons,
	}
	report["grade"] = "" if not reasons.is_empty() else _landing_grade(-vertical_speed, position.x, alignment)
	return report


func _landing_grade(descent_rate: float, runway_offset: float, alignment: float) -> String:
	if descent_rate <= 2.0 and absf(runway_offset) <= 4.0 and alignment <= 0.08:
		return "BUTTER"
	if descent_rate <= 3.5 and absf(runway_offset) <= 8.0:
		return "SMOOTH"
	return "FIRM"


## Landing guidance for the compact flight HUD while airborne. Pure read of
## the current pose and speed. Returns "" hint outside flight.
func landing_guidance() -> Dictionary:
	var guidance := {
		"active": state == STATE_FLIGHT,
		"hint": "",
		"aligned": false,
		"over_runway": false,
		"on_centre": false,
		"descent_rate": 0.0,
		"sink_ok": true,
		"speed_ok": true,
		"distance": 0.0,
		"lateral": 0.0,
		"yaw_error": 0.0,
	}
	if state != STATE_FLIGHT:
		return guidance
	var yaw_error := wrapf(yaw - RUNWAY_YAW, -PI, PI)
	var lateral := position.x
	# Positive descent matches the rules vertical speed sign (downward).
	var descent := SINK_RATE - speed * sin(pitch)
	var over_runway := position.z >= RUNWAY_Z_START and position.z <= RUNWAY_Z_END
	var aligned := absf(yaw_error) <= LANDING_MAX_YAW
	var on_centre := absf(lateral) <= 3.0
	var speed_ok := speed <= LANDING_MAX_SPEED and speed >= LANDING_MIN_SPEED
	var sink_ok := descent <= LANDING_MAX_SINK - 0.5
	var distance := 0.0
	if position.z < RUNWAY_Z_START:
		distance = RUNWAY_Z_START - position.z
	elif position.z > RUNWAY_Z_END:
		distance = position.z - RUNWAY_Z_END
	var hint := "HOLD STEADY"
	if not aligned:
		hint = "TURN RIGHT" if yaw_error > 0.0 else "TURN LEFT"
	elif position.z > RUNWAY_Z_END:
		hint = "OVERSHOOT – TURN BACK"
	elif not over_runway:
		if absf(lateral) > RUNWAY_HALF_WIDTH:
			hint = "EASE RIGHT" if lateral > 0.0 else "EASE LEFT"
		elif position.y < 5.0:
			hint = "CLIMB – TOO LOW"
		elif position.z > RUNWAY_Z_START - 60.0 and position.y > 9.0:
			hint = "DESCEND"
		elif descent < 0.5 and position.y > 6.0:
			hint = "DESCEND"
	else:
		if absf(lateral) > RUNWAY_HALF_WIDTH:
			hint = "OFF RUNWAY – EASE BACK"
		elif not on_centre:
			hint = "EASE RIGHT" if lateral > 0.0 else "EASE LEFT"
		elif descent > LANDING_MAX_SINK - 1.0:
			hint = "PULL UP – SINK RATE"
		elif position.y > 3.0:
			hint = "DESCEND" if descent < 2.0 else "FLARE – EASE UP"
		elif descent > 3.5:
			hint = "FLARE – EASE UP"
		elif not speed_ok:
			hint = "SLOW DOWN" if speed > LANDING_MAX_SPEED else "SPEED UP"
		else:
			hint = "LAND NOW"
	guidance.hint = hint
	guidance.aligned = aligned
	guidance.over_runway = over_runway
	guidance.on_centre = on_centre
	guidance.descent_rate = descent
	guidance.sink_ok = sink_ok
	guidance.speed_ok = speed_ok
	guidance.distance = distance
	guidance.lateral = lateral
	guidance.yaw_error = yaw_error
	return guidance


func snapshot() -> Dictionary:
	return {
		"state": state,
		"position": position,
		"velocity": velocity,
		"yaw": yaw,
		"pitch": pitch,
		"speed": speed,
		"grounded": grounded,
		"attempts": attempts,
		"countdown": countdown,
		"failure_reason": failure_reason,
		"wheel_angle": wheel_angle,
		"wing_deploy": wing_deploy,
		"prop_angle": prop_angle,
		"prop_spin": prop_spin,
		"aileron": aileron,
		"elevator": elevator,
		"rudder": rudder,
	}


func _reset_vehicle() -> void:
	position = START_POSITION
	velocity = Vector3.ZERO
	yaw = 0.0
	pitch = 0.0
	speed = 0.0
	grounded = true
	countdown = COUNTDOWN_SECONDS
	wheel_angle = 0.0
	wing_deploy = 0.0
	prop_angle = 0.0
	prop_spin = 0.0
	aileron = 0.0
	elevator = 0.0
	rudder = 0.0


func _enter(next: String) -> void:
	state = next
	state_time = 0.0
	events.append(next)


func _step_launch(dt: float) -> void:
	speed = minf(LAUNCH_MAX_SPEED, speed + LAUNCH_ACCEL * dt)
	position.x = 0.0
	position.z += speed * dt
	if position.z >= RAMP_END_Z:
		position.z = RAMP_END_Z
		position.y = RAMP_HEIGHT
		pitch = atan(RAMP_SLOPE)
		grounded = false
		velocity = Vector3(0.0, speed * sin(pitch), speed * cos(pitch))
		var end_hit := drive_hit_test(position)
		if not end_hit.is_empty():
			_fail(end_hit)
			return
		_enter(STATE_FLIGHT)
		return
	position.y = ramp_height(position.z)
	pitch = atan(RAMP_SLOPE) if position.z > RAMP_START_Z else 0.0
	grounded = true
	velocity = Vector3(0.0, speed * sin(pitch), speed * cos(pitch))
	var drive_hit := drive_hit_test(position)
	if not drive_hit.is_empty():
		_fail(drive_hit)


func _step_flight(dt: float, controls: Dictionary) -> void:
	var throttle := clampf(float(controls.get("throttle", 0.0)), -1.0, 1.0)
	var steer := clampf(float(controls.get("steer", 0.0)), -1.0, 1.0)
	var pitch_input := clampf(float(controls.get("pitch", 0.0)), -1.0, 1.0)
	if throttle > 0.0:
		speed += FLIGHT_THROTTLE_ACCEL * throttle * dt
	elif throttle < 0.0:
		speed += FLIGHT_BRAKE_DECEL * throttle * dt
	else:
		speed = move_toward(speed, CRUISE_SPEED, FLIGHT_COAST_DECEL * dt)
	speed = clampf(speed, FLIGHT_MIN_SPEED, FLIGHT_MAX_SPEED)
	var turn_scale := clampf(speed / CRUISE_SPEED, 0.5, 1.2)
	yaw = wrapf(yaw - steer * YAW_RATE * turn_scale * dt, -PI, PI)
	pitch = move_toward(pitch, pitch_input * MAX_PITCH, PITCH_RATE * dt)

	var forward := forward_vector()
	var vertical_speed := speed * sin(pitch) - SINK_RATE
	position.x += forward.x * speed * dt
	position.z += forward.z * speed * dt
	position.y += vertical_speed * dt
	velocity = Vector3(forward.x * speed, vertical_speed, forward.z * speed)

	var hit := flight_hit_test(position, yaw, pitch, wing_deploy)
	if not hit.is_empty():
		_fail(hit)
		return
	if position.y > CEILING_Y:
		position.y = CEILING_Y
		velocity.y = 0.0
	if position.y <= GROUND_Y:
		position.y = GROUND_Y
		grounded = true
		velocity.y = 0.0
		_settle_touchdown(vertical_speed)


func _step_animation(dt: float, controls: Dictionary) -> void:
	var throttle := 0.0
	var steer := 0.0
	var pitch_input := 0.0
	if state == STATE_FLIGHT:
		throttle = clampf(float(controls.get("throttle", 0.0)), -1.0, 1.0)
		steer = clampf(float(controls.get("steer", 0.0)), -1.0, 1.0)
		pitch_input = clampf(float(controls.get("pitch", 0.0)), -1.0, 1.0)

	# Wheels roll with the ground speed and free-spin slowly while airborne.
	var wheel_factor := 0.0
	if state == STATE_LAUNCH:
		wheel_factor = 1.0
	elif state == STATE_FLIGHT:
		wheel_factor = WHEEL_AIR_SPIN_FACTOR
	wheel_angle = fposmod(wheel_angle + speed / WHEEL_RADIUS * wheel_factor * dt, TAU)

	# Wings deploy in flight and retract otherwise.
	var wing_target := 1.0 if state == STATE_FLIGHT else 0.0
	var wing_rate := WING_DEPLOY_RATE if wing_target > wing_deploy else WING_RETRACT_RATE
	wing_deploy = move_toward(wing_deploy, wing_target, wing_rate * dt)

	# Propellers spool with the controller state and the throttle.
	var spin_target := 0.0
	match state:
		STATE_COUNTDOWN:
			spin_target = PROP_SPIN_COUNTDOWN
		STATE_LAUNCH:
			spin_target = PROP_SPIN_LAUNCH
		STATE_FLIGHT:
			spin_target = clampf(PROP_SPIN_FLIGHT_BASE + PROP_SPIN_FLIGHT_THROTTLE * maxf(throttle, 0.0), 0.0, 1.0)
		_:
			spin_target = 0.0
	prop_spin = move_toward(prop_spin, spin_target, PROP_SPIN_ACCEL * dt)
	prop_angle = fposmod(prop_angle + PROP_SPIN_RATE * prop_spin * dt, TAU)

	# Control surfaces follow the flight inputs and centre in every other state.
	aileron = move_toward(aileron, steer, SURFACE_RATE * dt)
	elevator = move_toward(elevator, pitch_input, SURFACE_RATE * dt)
	rudder = move_toward(rudder, steer * 0.6, SURFACE_RATE * dt)


func _probe_hits_obstacle(point: Vector3, radius: float, obstacle: Dictionary) -> bool:
	var center: Vector3 = obstacle.center
	var half: Vector3 = obstacle.half
	var closest := Vector3(
		clampf(point.x, center.x - half.x, center.x + half.x),
		clampf(point.y, center.y - half.y, center.y + half.y),
		clampf(point.z, center.z - half.z, center.z + half.z))
	return point.distance_to(closest) <= radius


func _settle_touchdown(vertical_speed: float) -> void:
	landing_report = evaluate_touchdown(vertical_speed)
	if bool(landing_report.landed):
		speed = landing_report.speed
		_enter(STATE_LANDED)
		return
	var reasons: Array = landing_report.reasons
	failure_reason = String(reasons[0]) if not reasons.is_empty() else "landing_failed"
	_enter(STATE_BAD_PR if in_pr_zone(position) else STATE_CRASH)


func _fail(reason: String) -> void:
	failure_reason = reason
	landing_report = {}
	grounded = false
	speed = 0.0
	velocity = Vector3.ZERO
	_enter(STATE_BAD_PR if in_pr_zone(position) else STATE_CRASH)
