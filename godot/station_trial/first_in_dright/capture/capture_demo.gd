extends Node
## Capture driver for the First in Dright prototype.
##
## Runs the standalone mission with scripted inputs so a continuous clip can be
## recorded without keyboard input. Two modes:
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
const END_HOLD := 1.8

var mission: Node
var mode := "success"
var elapsed := 0.0
var started := false
var finished_at := -1.0
var frames := 0
var outcome := "unfinished"
var outcome_reason := ""


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mode="):
			mode = argument.trim_prefix("--mode=")
	mission = load(MISSION_SCENE).instantiate()
	add_child(mission)
	# Drive the mission manually from this node so scripted inputs are applied
	# before each controller step and the run is deterministic.
	mission.set_physics_process(false)
	mission.use_input_override = true
	mission.input_override = {}


func _physics_process(delta: float) -> void:
	elapsed += delta
	if not started and elapsed >= BRIEFING_HOLD:
		started = mission.begin_mission()
	var rules: RULES = mission.rules
	if rules.state == RULES.STATE_FLIGHT:
		mission.input_override = _success_controls(rules) if mode == "success" else _dive_controls()
	else:
		mission.input_override = {}
	mission._physics_process(delta)
	frames += 1
	if rules.state in [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR] and finished_at < 0.0:
		finished_at = elapsed
		outcome = rules.state
		outcome_reason = rules.failure_reason
		print("CAPTURE terminal mode=%s state=%s reason=%s attempts=%d position=%s" % [
			mode, rules.state, rules.failure_reason, rules.attempts, str(rules.position)])
	if finished_at >= 0.0 and elapsed - finished_at >= END_HOLD:
		print("CAPTURE done mode=%s state=%s reason=%s frames=%d seconds=%.2f" % [
			mode, outcome, outcome_reason, frames, elapsed])
		get_tree().quit(0)


func _success_controls(rules: RULES) -> Dictionary:
	var desired_sink := -2.5 if rules.position.y > 4.0 else -1.0
	var ratio := clampf((desired_sink + RULES.SINK_RATE) / maxf(rules.speed, 0.1), -1.0, 1.0)
	var target_pitch := asin(ratio)
	return {
		"throttle": 0.0,
		"steer": 0.0,
		"pitch": clampf((target_pitch - rules.pitch) * 6.0, -1.0, 1.0),
	}


func _dive_controls() -> Dictionary:
	return {"throttle": 0.0, "steer": 0.0, "pitch": -1.0}
