extends RefCounted
## Flight input shaping for keyboard and gamepad.
##
## The mission scene reads raw keyboard keys and raw gamepad axes/buttons and
## passes the combined values here. This helper turns them into smooth flight
## controls for the arcade rules:
##   - a small deadzone removes stick drift;
##   - analog sticks get an expo curve for finer control near the centre;
##   - keyboard and stick deflections ramp in at a bounded rate and return to
##     centre faster when released, so taps feel deliberate and not twitchy.
## It is deterministic (fixed step rate, no randomness) and testable headless.

const STICK_DEADZONE := 0.16
const THROTTLE_DEADZONE := 0.06
const STEER_RESPONSE := 3.2
const STEER_RETURN := 5.5
const PITCH_RESPONSE := 3.0
const PITCH_RETURN := 5.0
const THROTTLE_RESPONSE := 4.0
const THROTTLE_RETURN := 6.0
const STEER_EXPO := 1.35
const PITCH_EXPO := 1.25

var steer := 0.0
var pitch := 0.0
var throttle := 0.0


func reset() -> void:
	steer = 0.0
	pitch = 0.0
	throttle = 0.0


func update(delta: float, raw_steer: float, raw_pitch: float, raw_throttle: float) -> void:
	if delta <= 0.0:
		return
	steer = _shape(steer, raw_steer, delta, STEER_RESPONSE, STEER_RETURN, STICK_DEADZONE, STEER_EXPO)
	pitch = _shape(pitch, raw_pitch, delta, PITCH_RESPONSE, PITCH_RETURN, STICK_DEADZONE, PITCH_EXPO)
	throttle = _shape(throttle, raw_throttle, delta, THROTTLE_RESPONSE, THROTTLE_RETURN, THROTTLE_DEADZONE, 1.0)


func controls() -> Dictionary:
	return {"throttle": throttle, "steer": steer, "pitch": pitch}


## Shapes one raw axis value toward its target. Full keyboard deflection is 1
## (or -1); analog sticks pass through the deadzone and expo curve.
static func _shape(current: float, raw: float, delta: float, response: float, release: float,
		deadzone: float, exponent: float) -> float:
	var target := 0.0
	var magnitude := absf(clampf(raw, -1.0, 1.0))
	if magnitude > deadzone:
		var scaled := (magnitude - deadzone) / (1.0 - deadzone)
		scaled = clampf(pow(scaled, exponent), 0.0, 1.0)
		target = signf(raw) * scaled
	var rate := response
	if is_zero_approx(target) or (not is_zero_approx(current) and signf(target) != signf(current)):
		rate = release
	return move_toward(current, target, rate * delta)
