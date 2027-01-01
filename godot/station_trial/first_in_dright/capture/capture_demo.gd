extends Node
## Capture driver for the First in Dright prototype.
##
## Drives the standalone mission through REAL keyboard input events
## (Input.parse_input_event), so the recorded clip uses the same input path as a
## player: Enter starts the mission, arrow keys fly the plane. The mission runs
## its own physics; this node only decides which keys are held. Two modes:
##   --mode=success  briefing -> countdown -> launch -> flight -> runway landing
##   --mode=failure  briefing -> countdown -> launch -> flight -> dive crash
##
## Record through Godot's Movie Maker:
##   godot --path godot/station_trial --rendering-method gl_compatibility \
##     --write-movie /tmp/first_in_dright_success.avi --fixed-fps 30 \
##     res://first_in_dright/capture/capture_demo.tscn -- --mode=success
##
## This scene is a test-capture helper only. It is not the project main scene
## and changes no city, campaign or save content.

const MISSION_SCENE := "res://first_in_dright/first_in_dright.tscn"
const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const BRIEFING_HOLD := 1.2
const END_HOLD := 1.9

var mission: Node
var mode := "success"
var elapsed := 0.0
var started := false
var finished_at := -1.0
var frames := 0
var outcome := "unfinished"
var outcome_reason := ""
var held := {}


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mode="):
			mode = argument.trim_prefix("--mode=")
	mission = load(MISSION_SCENE).instantiate()
	add_child(mission)
	# Let this driver run first each physics step so key changes are visible to
	# the mission in the same step. No input override is used.
	process_physics_priority = 0
	mission.process_physics_priority = 10


func _physics_process(delta: float) -> void:
	elapsed += delta
	if not started and elapsed >= BRIEFING_HOLD:
		started = true
		_send_key(KEY_ENTER, true)
		_send_key(KEY_ENTER, false)
	var rules: RULES = mission.rules
	if rules.state == RULES.STATE_FLIGHT:
		if mode == "success":
			var desired_sink := -2.5 if rules.position.y > 4.0 else -1.0
			var ratio := clampf((desired_sink + RULES.SINK_RATE) / maxf(rules.speed, 0.1), -1.0, 1.0)
			var target_pitch := asin(ratio)
			var want_pitch := clampf((target_pitch - rules.pitch) * 6.0, -1.0, 1.0)
			if want_pitch > 0.16:
				_hold(KEY_UP, true)
				_hold(KEY_DOWN, false)
			elif want_pitch < 0.05:
				_hold(KEY_UP, false)
				_hold(KEY_DOWN, true)
			else:
				_hold(KEY_UP, false)
				_hold(KEY_DOWN, false)
		else:
			_hold(KEY_UP, false)
			_hold(KEY_DOWN, true)
	else:
		_hold(KEY_UP, false)
		_hold(KEY_DOWN, false)
	frames += 1
	if rules.state in [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR] and finished_at < 0.0:
		finished_at = elapsed
		outcome = rules.state
		outcome_reason = rules.failure_reason
		print("CAPTURE terminal mode=%s state=%s reason=%s attempts=%d position=%s" % [
			mode, rules.state, rules.failure_reason, rules.attempts, str(rules.position)])
	if finished_at >= 0.0 and elapsed - finished_at >= END_HOLD:
		_hold(KEY_UP, false)
		_hold(KEY_DOWN, false)
		print("CAPTURE done mode=%s state=%s reason=%s frames=%d seconds=%.2f" % [
			mode, outcome, outcome_reason, frames, elapsed])
		get_tree().quit(0)


func _hold(key: Key, pressed: bool) -> void:
	if bool(held.get(key, false)) == pressed:
		return
	held[key] = pressed
	_send_key(key, pressed)


func _send_key(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
