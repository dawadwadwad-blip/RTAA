extends RefCounted
## Deterministic rules for the standalone "First in Dright" test mission.
##
## The rules own the mission state machine and the arcade vehicle motion.
## The scene only reads input, draws the generic test course and the winged
## car placeholder, and turns state changes into HUD text and transient
## cartoon effects. Nothing here writes saves or changes city content.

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
const VEHICLE_RADIUS := 2.0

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
	return {
		"landed": reasons.is_empty(),
		"on_runway": on_runway,
		"alignment": alignment,
		"descent_rate": -vertical_speed,
		"speed": speed,
		"pitch": pitch,
		"position": position,
		"reasons": reasons,
	}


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
	}


func _reset_vehicle() -> void:
	position = START_POSITION
	velocity = Vector3.ZERO
	yaw = 0.0
	pitch = 0.0
	speed = 0.0
	grounded = true
	countdown = COUNTDOWN_SECONDS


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
		_enter(STATE_FLIGHT)
		return
	position.y = ramp_height(position.z)
	pitch = atan(RAMP_SLOPE) if position.z > RAMP_START_Z else 0.0
	grounded = true
	velocity = Vector3(0.0, speed * sin(pitch), speed * cos(pitch))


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

	if position.x < COURSE_MIN.x or position.x > COURSE_MAX.x \
			or position.z < COURSE_MIN.y or position.z > COURSE_MAX.y:
		_fail("out_of_bounds")
		return
	for obstacle: Dictionary in OBSTACLES:
		if _hits_obstacle(obstacle):
			_fail("collision:" + String(obstacle.id))
			return
	if position.y > CEILING_Y:
		position.y = CEILING_Y
		velocity.y = 0.0
	if position.y <= GROUND_Y:
		position.y = GROUND_Y
		grounded = true
		velocity.y = 0.0
		_settle_touchdown(vertical_speed)


func _hits_obstacle(obstacle: Dictionary) -> bool:
	var center: Vector3 = obstacle.center
	var half: Vector3 = obstacle.half
	var closest := Vector3(
		clampf(position.x, center.x - half.x, center.x + half.x),
		clampf(position.y, center.y - half.y, center.y + half.y),
		clampf(position.z, center.z - half.z, center.z + half.z))
	return position.distance_to(closest) <= VEHICLE_RADIUS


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
