extends Node
## Standalone Movie Maker demo driver for the First in Dright session adapter.
##
## Uses the mock campaign host + DrightMissionSession adapter + real keyboard
## events (Input.parse_input_event) to demonstrate:
##   1. Starting in the mock campaign (suav vehicle, campaign camera & HUD)
##   2. Entering First in Dright via Enter (temporary dright_sunchaser + mission camera)
##   3. Starting countdown via Enter, launching, flying to a clean runway landing
##   4. Showing the PR front-page success screen
##   5. Returning cleanly to the mock campaign (suav + camera restored, outcome shown)
##
## Record via Godot Movie Maker:
##   godot --path godot/station_trial --rendering-method gl_compatibility \
##     --write-movie <out.avi> --fixed-fps 30 \
##     res://first_in_dright/tests/capture_session_demo.tscn

const TEST_SCENE := "res://first_in_dright/tests/dright_adapter_test_scene.tscn"
const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")

const CAMPAIGN_HOLD_SECONDS := 1.6
const BRIEFING_HOLD_SECONDS := 1.4
const PR_HOLD_SECONDS := 2.4
const RETURN_HOLD_SECONDS := 2.2

var host_scene: Node
var elapsed := 0.0
var phase := "campaign_intro"
var phase_started_at := 0.0
var held := {}
var frames := 0


func _ready() -> void:
	host_scene = load(TEST_SCENE).instantiate()
	add_child(host_scene)
	process_physics_priority = 0


func _physics_process(delta: float) -> void:
	elapsed += delta
	frames += 1
	var adapter: Node = host_scene.adapter

	match phase:
		"campaign_intro":
			if elapsed - phase_started_at >= CAMPAIGN_HOLD_SECONDS:
				_send_key(KEY_ENTER, true)
				_send_key(KEY_ENTER, false)
				phase = "briefing"
				phase_started_at = elapsed
				print("SESSION_DEMO entered mission vehicle=%s" % str(host_scene.mock_campaign.get_active_vehicle()))
		"briefing":
			if adapter.is_active() and adapter.mission_scene != null and elapsed - phase_started_at >= BRIEFING_HOLD_SECONDS:
				_send_key(KEY_ENTER, true)
				_send_key(KEY_ENTER, false)
				phase = "running"
				phase_started_at = elapsed
				print("SESSION_DEMO started mission countdown")
		"running":
			if adapter.mission_scene == null:
				return
			var rules: RULES = adapter.mission_scene.rules
			if rules.state == RULES.STATE_FLIGHT:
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
				_hold(KEY_DOWN, false)
			if rules.state in [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]:
				_hold(KEY_UP, false)
				_hold(KEY_DOWN, false)
				phase = "pr_result"
				phase_started_at = elapsed
				print("SESSION_DEMO reached terminal state=%s pr_mode=%s" % [rules.state, String(adapter.mission_scene.pr_mode)])
		"pr_result":
			if elapsed - phase_started_at >= PR_HOLD_SECONDS:
				adapter.finish()
				phase = "returned"
				phase_started_at = elapsed
				print("SESSION_DEMO returned vehicle=%s reports=%d outcome=%s" % [
					str(host_scene.mock_campaign.get_active_vehicle()),
					int(host_scene.mock_campaign.report_count),
					String(adapter.last_result.get("outcome", "")),
				])
		"returned":
			if elapsed - phase_started_at >= RETURN_HOLD_SECONDS:
				print("SESSION_DEMO done frames=%d seconds=%.2f" % [frames, elapsed])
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
