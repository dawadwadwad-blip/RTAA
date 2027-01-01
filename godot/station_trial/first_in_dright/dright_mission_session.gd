extends Node
## Reusable session adapter for entering and leaving the standalone
## "First in Dright" test mission from the campaign.
##
## The adapter owns the mission scene lifetime and the temporary campaign
## hand-off. It does not write saves, change city geometry or edit the input map.
##
## Campaign host contract (all methods are required):
##   get_active_vehicle() -> Variant
##   set_active_vehicle(vehicle: Variant) -> void
##   is_input_enabled() -> bool
##   set_input_enabled(enabled: bool) -> void
##   get_active_camera() -> Variant
##   set_active_camera(camera: Variant) -> void
##   report_pr_outcome(report: Dictionary) -> void
##
## The host is asked for its current vehicle, input flag and camera when the
## mission starts. The adapter selects the temporary Sunchaser vehicle,
## disables campaign input, hands the viewport to the mission camera and keeps
## the saved state. Every exit path (finish, cancel, cancel while paused)
## restores that state and calls report_pr_outcome exactly once per session.
##
## Pause freezes the mission scene only. The adapter stays active so that
## pause/resume and cancellation still work. The adapter owns mission keys and
## gamepad buttons while a session is active so retries are counted once on
## every input path without double-processing.
## Keys & gamepad (default):
##   Enter / Space / A / Start  start the briefing, or retry after a landing, crash or bad PR
##   R / B / Back               retry after a landing, crash or bad PR
##   P                          pause / resume
##   Escape                     cancel and leave the mission

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const MISSION_SCENE_PATH := "res://first_in_dright/first_in_dright.tscn"
const MISSION_ID := "first_in_dright"
const SPONSOR := "Earl's Mustard"
const TEMP_VEHICLE_ID := "dright_sunchaser"
const PAUSE_KEY := KEY_P
const CANCEL_KEY := KEY_ESCAPE

const OUTCOME_SUCCESS := "success"
const OUTCOME_CRASH := "crash"
const OUTCOME_BAD_PR := "bad_pr"
const OUTCOME_CANCELLED := "cancelled"

const REQUIRED_HOST_METHODS: Array[String] = [
	"get_active_vehicle", "set_active_vehicle",
	"is_input_enabled", "set_input_enabled",
	"get_active_camera", "set_active_camera",
	"report_pr_outcome",
]
const TERMINAL_STATES: Array[String] = [
	RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR,
]

signal mission_entered(vehicle_id: String)
signal mission_exited(result: Dictionary)
signal pr_outcome_reported(result: Dictionary)
signal mission_paused
signal mission_resumed
signal mission_retried(attempts: int)

var campaign: Object = null
var mission_scene: Node = null
var mission_host: Node = null
var active := false
var paused := false
var retries := 0
var outcome_reported := false
var last_result: Dictionary = {}
var last_error := ""
var handle_input := true
var pause_enabled := true
var cancel_enabled := true
var scene_override: PackedScene = null
var pause_overlay: CanvasLayer = null
var pause_label: Label = null

var _saved_vehicle: Variant = null
var _saved_camera: Variant = null
var _saved_camera_current := false
var _saved_input_enabled := true
var _saved_scene_process_mode := Node.PROCESS_MODE_INHERIT


func configure(host: Object, options: Dictionary = {}) -> bool:
	last_error = ""
	if active:
		last_error = "already_active"
		return false
	campaign = host
	handle_input = bool(options.get("handle_input", true))
	pause_enabled = bool(options.get("pause_enabled", true))
	cancel_enabled = bool(options.get("cancel_enabled", true))
	scene_override = null
	if options.has("scene"):
		var value: Variant = options["scene"]
		if value is PackedScene:
			scene_override = value
		elif value is String:
			scene_override = load(String(value)) as PackedScene
			if scene_override == null:
				last_error = "scene_unavailable"
				return false
	return true


func is_active() -> bool:
	return active


func is_paused() -> bool:
	return paused


func enter() -> bool:
	last_error = ""
	if active:
		last_error = "already_active"
		return false
	if not is_inside_tree():
		last_error = "adapter_not_in_tree"
		return false
	if not _validate_host():
		return false
	var scene_to_load: PackedScene = scene_override
	if scene_to_load == null:
		scene_to_load = load(MISSION_SCENE_PATH) as PackedScene
	if scene_to_load == null:
		last_error = "scene_unavailable"
		return false

	# Snapshot campaign state before any temporary change.
	_saved_vehicle = campaign.call("get_active_vehicle")
	_saved_input_enabled = bool(campaign.call("is_input_enabled"))
	_saved_camera = campaign.call("get_active_camera")
	_saved_camera_current = false
	if _saved_camera is Camera3D:
		_saved_camera_current = (_saved_camera as Camera3D).current

	# Temporary campaign state for the mission.
	campaign.call("set_active_vehicle", TEMP_VEHICLE_ID)
	campaign.call("set_input_enabled", false)

	var instance: Node = scene_to_load.instantiate()
	if instance == null or not instance.has_method("begin_mission") or not instance.has_method("request_retry"):
		if instance != null:
			instance.free()
		_restore_campaign()
		last_error = "scene_incompatible"
		return false
	if mission_host == null or not is_instance_valid(mission_host):
		mission_host = Node.new()
		mission_host.name = "DrightMissionHost"
		add_child(mission_host)
	instance.name = "FirstInDrightMission"
	mission_host.add_child(instance)
	if instance.get("rules") == null or instance.get("camera") == null:
		mission_host.remove_child(instance)
		instance.queue_free()
		_restore_campaign()
		last_error = "scene_incompatible"
		return false

	mission_scene = instance
	_saved_scene_process_mode = mission_scene.process_mode
	_reset_mission_input()
	# The adapter routes mission keys and gamepad buttons so retries are
	# counted once on every input path and never double-processed.
	mission_scene.set_process_unhandled_input(false)
	# The mission camera takes the viewport; the campaign keeps its saved camera.
	var mission_camera: Camera3D = mission_scene.camera
	mission_camera.current = true
	campaign.call("set_active_camera", mission_camera)

	active = true
	paused = false
	retries = 0
	outcome_reported = false
	last_result = {}
	_hide_pause_overlay()
	mission_entered.emit(TEMP_VEHICLE_ID)
	return true


func begin() -> bool:
	last_error = ""
	if not active or paused or mission_scene == null:
		last_error = "mission_not_running"
		return false
	return bool(mission_scene.begin_mission())


func pause() -> bool:
	last_error = ""
	if not active or paused or mission_scene == null:
		last_error = "cannot_pause"
		return false
	paused = true
	_saved_scene_process_mode = mission_scene.process_mode
	_reset_mission_input()
	mission_scene.process_mode = Node.PROCESS_MODE_DISABLED
	_show_pause_overlay()
	mission_paused.emit()
	return true


func resume() -> bool:
	last_error = ""
	if not active or not paused or mission_scene == null:
		last_error = "cannot_resume"
		return false
	paused = false
	_reset_mission_input()
	mission_scene.process_mode = _saved_scene_process_mode
	_hide_pause_overlay()
	mission_resumed.emit()
	return true


func toggle_pause() -> bool:
	return resume() if paused else pause()


func retry() -> bool:
	last_error = ""
	if not active or paused or mission_scene == null:
		last_error = "cannot_retry"
		return false
	if not bool(mission_scene.request_retry()):
		last_error = "retry_not_available"
		return false
	_reset_mission_input()
	retries = int(mission_scene.rules.attempts)
	mission_retried.emit(retries)
	return true


func can_finish() -> bool:
	if not active or paused or mission_scene == null:
		return false
	return String(mission_scene.rules.state) in TERMINAL_STATES


func finish() -> bool:
	last_error = ""
	if not active:
		last_error = "not_active"
		return false
	if paused:
		last_error = "paused"
		return false
	if not can_finish():
		last_error = "mission_not_finished"
		return false
	return _exit_session()


func cancel() -> bool:
	last_error = ""
	if not active:
		last_error = "not_active"
		return false
	return _exit_session()


func current_outcome() -> String:
	if not active or mission_scene == null:
		return ""
	match String(mission_scene.rules.state):
		RULES.STATE_LANDED:
			return OUTCOME_SUCCESS
		RULES.STATE_CRASH:
			return OUTCOME_CRASH
		RULES.STATE_BAD_PR:
			return OUTCOME_BAD_PR
		_:
			return OUTCOME_CANCELLED


func _validate_host() -> bool:
	if campaign == null:
		last_error = "host_missing"
		return false
	for method: String in REQUIRED_HOST_METHODS:
		if not campaign.has_method(method):
			last_error = "host_missing_method:" + method
			return false
	return true


func _exit_session() -> bool:
	var rules: RefCounted = mission_scene.rules
	var outcome := current_outcome()
	var attempts := int(rules.attempts)
	retries = attempts
	var pr_mode := ""
	if mission_scene.get("pr_mode") != null:
		pr_mode = String(mission_scene.get("pr_mode"))
	var report := {
		"mission": MISSION_ID,
		"sponsor": SPONSOR,
		"vehicle": TEMP_VEHICLE_ID,
		"outcome": outcome,
		"cancelled": outcome == OUTCOME_CANCELLED,
		"state": String(rules.state),
		"pr_mode": pr_mode,
		"failure_reason": String(rules.failure_reason),
		"attempts": attempts,
		"retries": attempts,
		"landing_report": rules.landing_report.duplicate(true),
	}

	# Restore the campaign before the mission scene and its camera are freed.
	paused = false
	_hide_pause_overlay()
	if is_instance_valid(mission_scene):
		_reset_mission_input()
		mission_scene.process_mode = _saved_scene_process_mode
	_restore_campaign()

	var finished_scene := mission_scene
	mission_scene = null
	if is_instance_valid(finished_scene):
		if finished_scene.get_parent() != null:
			finished_scene.get_parent().remove_child(finished_scene)
		finished_scene.queue_free()
	active = false
	last_result = report.duplicate(true)

	# Exactly one report per session, including cancellation.
	if not outcome_reported:
		outcome_reported = true
		campaign.call("report_pr_outcome", report.duplicate(true))
		pr_outcome_reported.emit(report.duplicate(true))
	mission_exited.emit(last_result.duplicate(true))
	return true


func _reset_mission_input() -> void:
	if mission_scene == null or not is_instance_valid(mission_scene):
		return
	var shaper: Variant = mission_scene.get("input_shaper")
	if shaper != null and shaper.has_method("reset"):
		shaper.reset()


func _restore_campaign() -> void:
	if mission_scene != null and is_instance_valid(mission_scene):
		var mission_camera: Variant = mission_scene.get("camera")
		if mission_camera is Camera3D and is_instance_valid(mission_camera):
			(mission_camera as Camera3D).current = false
	if campaign == null:
		return
	if _saved_camera is Camera3D and is_instance_valid(_saved_camera):
		(_saved_camera as Camera3D).current = _saved_camera_current
	if campaign.has_method("set_active_camera"):
		campaign.call("set_active_camera", _saved_camera)
	if campaign.has_method("set_input_enabled"):
		campaign.call("set_input_enabled", _saved_input_enabled)
	if campaign.has_method("set_active_vehicle"):
		campaign.call("set_active_vehicle", _saved_vehicle)
	_saved_camera = null
	_saved_camera_current = false


func _show_pause_overlay() -> void:
	if pause_overlay == null:
		pause_overlay = CanvasLayer.new()
		pause_overlay.name = "DrightPauseOverlay"
		pause_overlay.layer = 40
		add_child(pause_overlay)
		var panel := PanelContainer.new()
		panel.name = "PausePanel"
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
		panel.anchor_top = 0.5
		panel.anchor_bottom = 0.5
		panel.offset_left = -220.0
		panel.offset_right = 220.0
		panel.offset_top = -60.0
		panel.offset_bottom = 60.0
		pause_overlay.add_child(panel)
		pause_label = Label.new()
		pause_label.name = "PauseLabel"
		pause_label.text = "PAUSED\nP  Resume    Esc  Cancel mission"
		pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pause_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pause_label.add_theme_font_size_override("font_size", 24)
		pause_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
		panel.add_child(pause_label)
	pause_overlay.visible = true


func _hide_pause_overlay() -> void:
	if pause_overlay != null and is_instance_valid(pause_overlay):
		pause_overlay.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not handle_input or not active or mission_scene == null:
		return
	var handled := false
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var key: Key = event.keycode
		if key == PAUSE_KEY and pause_enabled:
			handled = toggle_pause()
		elif key == CANCEL_KEY and cancel_enabled:
			handled = cancel()
		elif not paused and key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			handled = _handle_advance_input()
		elif not paused and key == KEY_R:
			handled = _handle_retry_input()
	elif event is InputEventJoypadButton:
		if not event.pressed:
			return
		var button: JoyButton = event.button_index
		if not paused and button in [JOY_BUTTON_A, JOY_BUTTON_START]:
			handled = _handle_advance_input()
		elif not paused and button in [JOY_BUTTON_B, JOY_BUTTON_BACK]:
			handled = _handle_retry_input()
	if handled and is_inside_tree():
		get_viewport().set_input_as_handled()


func _handle_advance_input() -> bool:
	var mission_state := String(mission_scene.rules.state)
	if mission_state == RULES.STATE_BRIEFING:
		return begin()
	if mission_state in TERMINAL_STATES:
		return retry()
	return false


func _handle_retry_input() -> bool:
	if String(mission_scene.rules.state) in TERMINAL_STATES:
		return retry()
	return false
