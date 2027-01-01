extends Node3D
## Standalone test mission "First in Dright", sponsored by Earl's Mustard.
##
## Run this scene directly:
##   godot --path godot/station_trial res://first_in_dright/first_in_dright.tscn
## or with a main scene override:
##   godot --path godot/station_trial first_in_dright/first_in_dright.tscn
##
## The mission owns no save file and never writes to the campaign record.
## All dialogue and headings come from data/first_in_dright_dialogue.json.
## The test course is a generic placeholder built in code. Crashes only add
## children to the transient "CrashEffects" node, and retry removes them.

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const FLIGHT_INPUT := preload("res://first_in_dright/first_in_dright_input.gd")
const DIALOGUE_PATH := RULES.DIALOGUE_PATH
const PR_ASSETS_PATH := "res://first_in_dright/data/pr_assets.json"
const VEHICLE_SCENE := "res://first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn"

# Chase camera tuning. The camera follows a smoothed yaw and focus so keyboard
# taps and small controller corrections do not shake the view.
const CAMERA_BACK := 15.0
const CAMERA_UP := 6.2
const CAMERA_LOOK_AHEAD := 5.0
const CAMERA_LOOK_UP := 2.2
const CAMERA_WING_BACK_BONUS := 1.0
const CAMERA_YAW_RATE := 3.6
const CAMERA_FOCUS_RATE := 7.0
const CAMERA_HEIGHT_RATE := 9.0
const CAMERA_DISTANCE_RATE := 2.5
const CAMERA_SNAP_DISTANCE := 25.0
const CAMERA_LANDING_SHAKE := 0.32
const CAMERA_CRASH_SHAKE := 0.45

# Pivots of the imported Dright Sunchaser asset. The node names match the art
# branch and must not change.
const WHEEL_NODES: Array[String] = [
	"Wheels/Wheel_FL", "Wheels/Wheel_FR", "Wheels/Wheel_RL", "Wheels/Wheel_RR",
]
const WING_NODES: Array[String] = ["Wings/Wing_L", "Wings/Wing_R"]
const AILERON_NODES: Array[String] = ["Wings/Wing_L/Aileron_L", "Wings/Wing_R/Aileron_R"]
const PROPELLER_NODES: Array[String] = [
	"Wings/Wing_L/Prop_Wing_L", "Wings/Wing_R/Prop_Wing_R",
	"Propellers/Prop_Rear_L", "Propellers/Prop_Rear_R",
]
const ELEVATOR_NODES: Array[String] = ["TailControls/Elevator_L", "TailControls/Elevator_R"]
const RUDDER_NODE := "TailControls/Rudder"
const MAX_AILERON_DEG := 18.0
const MAX_ELEVATOR_DEG := 16.0
const MAX_RUDDER_DEG := 20.0

const STATE_LABELS := {
	"briefing": "Briefing",
	"countdown": "Countdown",
	"launch": "Launch",
	"flight": "Flight",
	"landed": "Successful landing",
	"crash": "Crash",
	"bad_pr": "Bad PR",
	"retry": "Retry",
}

var rules: RefCounted
var input_shaper: RefCounted
var dialogue: Dictionary = {}
var dialogue_error := ""
var pr_content: Dictionary = {}
var pr_error := ""
var pr_mode := ""
var displayed_state := ""
var effects_remaining := 0.0

var environment_root: Node3D
var vehicle_root: Node3D
var wheels: Array[Node3D] = []
var wings: Array[Node3D] = []
var ailerons: Array[Node3D] = []
var propellers: Array[Node3D] = []
var elevators: Array[Node3D] = []
var rudder: Node3D
var vehicle_error := ""
var use_input_override := false
var input_override: Dictionary = {}
var effects_root: Node3D
var camera: Camera3D
var effect_tween: Tween

var state_label: Label
var stats_label: Label
var objective_label: Label
var countdown_label: Label
var countdown_sub_label: Label
var dialogue_heading: Label
var dialogue_text: Label
var dialogue_prompt: Label
var dialogue_panel: PanelContainer

# Compact flight HUD (top right).
var flight_hud: PanelContainer
var hud_speed_label: Label
var hud_altitude_label: Label
var hud_wings_label: Label
var hud_guide_label: Label
var hud_range_label: Label

# Post-attempt PR front page (success or failure).
var pr_panel: PanelContainer
var pr_masthead_label: Label
var pr_kicker_label: Label
var pr_headline_label: Label
var pr_detail_label: Label
var pr_slogan_label: Label
var pr_prompt_label: Label

# Camera smoothing state.
var camera_yaw := 0.0
var camera_focus := Vector3.ZERO
var camera_focus_height := 0.0
var camera_distance := CAMERA_BACK
var camera_shake := 0.0
var camera_time := 0.0
var camera_snap_requested := true


func _ready() -> void:
	rules = RULES.new()
	input_shaper = FLIGHT_INPUT.new()
	_load_dialogue()
	_load_pr_content()
	_build_environment()
	_build_vehicle()
	_build_effects()
	_build_hud()
	_sync_visuals()
	_update_camera(0.0)


func _physics_process(delta: float) -> void:
	if rules == null:
		return
	var controls := {}
	if rules.state == RULES.STATE_FLIGHT:
		if use_input_override:
			controls = input_override
		else:
			var raw := _read_raw_controls()
			input_shaper.update(delta, float(raw.steer), float(raw.pitch), float(raw.throttle))
			controls = input_shaper.controls()
	else:
		input_shaper.reset()
	rules.step(delta, controls)
	if effects_remaining > 0.0:
		effects_remaining -= delta
		if effects_remaining <= 0.0:
			_clear_effects()
	_sync_visuals()
	_update_camera(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var key: Key = event.keycode
		if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			advance()
		elif key == KEY_R:
			request_retry()
	elif event is InputEventJoypadButton:
		if not event.pressed:
			return
		var button: JoyButton = event.button_index
		if button in [JOY_BUTTON_A, JOY_BUTTON_START]:
			advance()
		elif button in [JOY_BUTTON_B, JOY_BUTTON_BACK]:
			request_retry()


func begin_mission() -> bool:
	return rules.start()


func advance() -> bool:
	if rules.state == RULES.STATE_BRIEFING:
		return begin_mission()
	if rules.state in [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]:
		return request_retry()
	return false


func request_retry() -> bool:
	return rules.retry()


func _axis(positive: Key, negative: Key) -> float:
	var value := 0.0
	if Input.is_key_pressed(positive):
		value += 1.0
	if Input.is_key_pressed(negative):
		value -= 1.0
	return value


func _joy_button_axis(positive: JoyButton, negative: JoyButton) -> float:
	var value := 0.0
	if Input.is_joy_button_pressed(0, positive):
		value += 1.0
	if Input.is_joy_button_pressed(0, negative):
		value -= 1.0
	return value


## Raw combined flight inputs from keyboard and gamepad device 0. The larger
## source wins on each axis. Left stick steers and pitches, triggers or
## shoulders work the throttle, D-pad mirrors the arrow/WASD keys.
func _read_raw_controls() -> Dictionary:
	var raw_steer := _axis(KEY_D, KEY_A)
	var raw_pitch := _axis(KEY_UP, KEY_DOWN)
	var raw_throttle := _axis(KEY_W, KEY_S)
	var pad_steer: float = Input.get_joy_axis(0, JOY_AXIS_LEFT_X) + _joy_button_axis(JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT)
	var pad_pitch: float = -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y) + _joy_button_axis(JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN)
	var pad_throttle: float = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) \
		+ _joy_button_axis(JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER)
	if absf(pad_steer) > absf(raw_steer):
		raw_steer = pad_steer
	if absf(pad_pitch) > absf(raw_pitch):
		raw_pitch = pad_pitch
	if absf(pad_throttle) > absf(raw_throttle):
		raw_throttle = pad_throttle
	return {
		"steer": clampf(raw_steer, -1.0, 1.0),
		"pitch": clampf(raw_pitch, -1.0, 1.0),
		"throttle": clampf(raw_throttle, -1.0, 1.0),
	}


func _load_dialogue() -> void:
	dialogue_error = ""
	if not FileAccess.file_exists(DIALOGUE_PATH):
		dialogue_error = "Missing dialogue data: " + DIALOGUE_PATH
		dialogue = {}
		push_error(dialogue_error)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIALOGUE_PATH))
	if not parsed is Dictionary:
		dialogue_error = "Dialogue data is not valid JSON."
		dialogue = {}
		push_error(dialogue_error)
		return
	dialogue = parsed
	var beats: Dictionary = dialogue.get("beats", {})
	for state_name: String in RULES.STATES:
		if not beats.has(state_name) or not beats[state_name] is Dictionary:
			dialogue_error = "Dialogue data is missing the '%s' beat." % state_name
			push_error(dialogue_error)


func _mission_value(key: String, fallback: String) -> String:
	var mission: Dictionary = dialogue.get("mission", {})
	return String(mission.get(key, fallback))


## Provisional PR content pack (data/pr_assets.json, copied into the prototype
## data folder). Headlines and slogans feed the post-attempt PR screens.
func _load_pr_content() -> void:
	pr_error = ""
	pr_content = {}
	if not FileAccess.file_exists(PR_ASSETS_PATH):
		pr_error = "Missing PR content: " + PR_ASSETS_PATH
		push_error(pr_error)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PR_ASSETS_PATH))
	if not parsed is Dictionary or not parsed.get("content") is Dictionary:
		pr_error = "PR content is not valid JSON."
		push_error(pr_error)
		return
	pr_content = parsed.get("content", {})
	var headlines: Dictionary = pr_content.get("headlines", {})
	for group in ["success", "failure", "building_damage"]:
		var items: Variant = headlines.get(group)
		if not items is Array or items.is_empty():
			pr_error = "PR content is missing the '%s' headlines." % group
			push_error(pr_error)
	if pr_content.get("slogans", []) is Array and pr_content.get("slogans", []).is_empty():
		pr_error = "PR content has no slogans."
		push_error(pr_error)


func _pr_headline(group: String, index: int) -> Dictionary:
	var headlines: Dictionary = pr_content.get("headlines", {})
	var items: Variant = headlines.get(group, [])
	if not items is Array or items.is_empty():
		return {}
	return items[index % items.size()]


func _pr_slogan(index: int) -> String:
	var items: Variant = pr_content.get("slogans", [])
	if not items is Array or items.is_empty():
		return ""
	return String(items[index % items.size()].get("text", ""))


func _build_environment() -> void:
	environment_root = Node3D.new()
	environment_root.name = "GenericTestEnvironment"
	add_child(environment_root)

	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.24, 0.5, 0.86)
	sky_material.sky_horizon_color = Color(0.78, 0.89, 0.97)
	sky_material.ground_horizon_color = Color(0.72, 0.83, 0.88)
	sky_material.ground_bottom_color = Color(0.22, 0.32, 0.2)
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	world_env.environment = env
	environment_root.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	environment_root.add_child(sun)

	# Flat green test field.
	_add_box(environment_root, "TestField", Vector3(0.0, -0.5, 145.0), Vector3(320.0, 1.0, 460.0),
		Color(0.36, 0.55, 0.28), 0.95)
	# Start pad and ramp run-up.
	_add_box(environment_root, "StartPad", Vector3(0.0, -0.04, 12.0), Vector3(16.0, 0.08, 56.0),
		Color(0.28, 0.3, 0.33), 0.9)

	# Orange ramp with yellow side rails.
	var ramp_angle := atan(RULES.RAMP_SLOPE)
	var ramp_length := sqrt(pow(RULES.RAMP_END_Z - RULES.RAMP_START_Z, 2.0) + pow(RULES.RAMP_HEIGHT, 2.0))
	var ramp := _add_box(environment_root, "LaunchRamp",
		Vector3(0.0, RULES.RAMP_HEIGHT * 0.5 - 0.28, (RULES.RAMP_START_Z + RULES.RAMP_END_Z) * 0.5),
		Vector3(RULES.RAMP_WIDTH, 0.6, ramp_length), Color(0.93, 0.42, 0.1), 0.8)
	ramp.rotation.x = -ramp_angle
	for side in [-1.0, 1.0]:
		var rail := _add_box(environment_root, "RampRail",
			Vector3(side * (RULES.RAMP_WIDTH * 0.5 - 0.15), RULES.RAMP_HEIGHT * 0.5 + 0.05,
				(RULES.RAMP_START_Z + RULES.RAMP_END_Z) * 0.5),
			Vector3(0.3, 0.35, ramp_length), Color(1.0, 0.84, 0.08), 0.6)
		rail.rotation.x = -ramp_angle
	_add_box(environment_root, "RampBaseStripe", Vector3(0.0, 0.1, RULES.RAMP_START_Z - 0.5),
		Vector3(RULES.RAMP_WIDTH, 0.12, 0.9), Color(1.0, 0.84, 0.08), 0.7)

	# Yellow landing runway.
	_add_box(environment_root, "YellowRunway",
		Vector3(0.0, 0.06, (RULES.RUNWAY_Z_START + RULES.RUNWAY_Z_END) * 0.5),
		Vector3(RULES.RUNWAY_HALF_WIDTH * 2.0, 0.12, RULES.RUNWAY_Z_END - RULES.RUNWAY_Z_START),
		Color(1.0, 0.84, 0.08), 0.45, 0.35)
	# Center dashes and threshold bars make the runway easy to line up.
	var dash_z := RULES.RUNWAY_Z_START + 8.0
	while dash_z <= RULES.RUNWAY_Z_END - 8.0:
		_add_box(environment_root, "RunwayDash", Vector3(0.0, 0.13, dash_z),
			Vector3(0.6, 0.03, 4.5), Color(0.22, 0.2, 0.08), 0.9)
		dash_z += 10.0
	for end_z in [RULES.RUNWAY_Z_START + 2.5, RULES.RUNWAY_Z_END - 2.5]:
		for bar in range(-2, 3):
			_add_box(environment_root, "ThresholdBar",
				Vector3(float(bar) * 4.0, 0.13, end_z), Vector3(2.2, 0.03, 2.2),
				Color(0.22, 0.2, 0.08), 0.9)
	for side in [-1.0, 1.0]:
		var light_z := RULES.RUNWAY_Z_START
		while light_z <= RULES.RUNWAY_Z_END:
			_add_box(environment_root, "RunwayEdgeLight",
				Vector3(side * (RULES.RUNWAY_HALF_WIDTH + 0.8), 0.35, light_z),
				Vector3(0.7, 0.7, 0.7), Color(1.0, 0.95, 0.45), 0.4, 0.8)
			light_z += 20.0

	# Sponsor arch at the start line.
	var sponsor := _mission_value("sponsor", "Earl's Mustard")
	var title := _mission_value("title", "First in Dright")
	# Tall enough that the chase camera passes under the arch and its labels
	# without clipping them on the way up the ramp.
	for side in [-1.0, 1.0]:
		_add_box(environment_root, "StartArchPost", Vector3(side * 8.0, 4.75, 22.0),
			Vector3(0.5, 9.5, 0.5), Color(0.86, 0.66, 0.08), 0.7)
	_add_box(environment_root, "StartArchBeam", Vector3(0.0, 9.6, 22.0),
		Vector3(17.0, 0.5, 0.5), Color(0.86, 0.66, 0.08), 0.7)
	_add_label(environment_root, "SponsorBanner", sponsor.to_upper(), Vector3(0.0, 11.35, 22.0),
		Color(1.0, 0.84, 0.08), PI, 0.011)
	_add_label(environment_root, "CourseSign", "%s · TEST COURSE" % title.to_upper(), Vector3(0.0, 10.28, 22.0),
		Color(0.98, 0.97, 0.9), PI, 0.006)

	# Generic placeholder obstacles. Their bounds match rules.OBSTACLES.
	var obstacle_colors := {
		"press_stand": Color(0.62, 0.64, 0.68),
		"workshop": Color(0.55, 0.42, 0.32),
		"radio_mast": Color(0.7, 0.24, 0.2),
		"barn": Color(0.66, 0.28, 0.22),
	}
	for obstacle: Dictionary in RULES.OBSTACLES:
		var center: Vector3 = obstacle.center
		var half: Vector3 = obstacle.half
		var color: Color = obstacle_colors.get(String(obstacle.id), Color(0.5, 0.5, 0.5))
		_add_box(environment_root, "Obstacle_" + String(obstacle.id), center, half * 2.0, color, 0.85)
		if String(obstacle.id) == "press_stand":
			_add_label(environment_root, "PressBanner", sponsor.to_upper(),
				Vector3(center.x - half.x - 0.1, center.y + 2.2, center.z),
				Color(1.0, 0.84, 0.08), -PI * 0.5, 0.009)
			_add_label(environment_root, "PressLabel", "PRESS",
				Vector3(center.x - half.x - 0.1, center.y + 1.0, center.z),
				Color(0.96, 0.96, 0.96), -PI * 0.5, 0.007)
		elif String(obstacle.id) == "radio_mast":
			_add_box(environment_root, "MastBeacon", center + Vector3(0.0, half.y + 0.7, 0.0),
				Vector3(1.1, 1.1, 1.1), Color(1.0, 0.25, 0.2), 0.4, 0.9)

	# Distant generic backdrop blocks, outside the flight course bounds.
	for index in range(8):
		var angle := float(index) * TAU / 8.0
		var at := Vector3(cos(angle) * 150.0, 9.0, 150.0 + sin(angle) * 190.0)
		_add_box(environment_root, "BackdropBlock", at, Vector3(26.0, 18.0, 26.0),
			Color(0.52, 0.56, 0.62), 0.9)


func _build_vehicle() -> void:
	# Imported standalone Dright Sunchaser scene (art/dright-solar-car 9775529).
	# The asset sits at ground centre with +Z forward, so it uses the rules
	# position and rotation directly.
	var packed: PackedScene = load(VEHICLE_SCENE)
	if packed == null:
		vehicle_error = "Missing vehicle asset: " + VEHICLE_SCENE
		push_error(vehicle_error)
		vehicle_root = Node3D.new()
		vehicle_root.name = "DrightSunchaserMissing"
		add_child(vehicle_root)
		return
	vehicle_root = packed.instantiate()
	vehicle_root.name = "DrightSunchaser"
	add_child(vehicle_root)
	for path in WHEEL_NODES:
		wheels.append(_require_pivot(path))
	for path in WING_NODES:
		wings.append(_require_pivot(path))
	for path in AILERON_NODES:
		ailerons.append(_require_pivot(path))
	for path in PROPELLER_NODES:
		propellers.append(_require_pivot(path))
	for path in ELEVATOR_NODES:
		elevators.append(_require_pivot(path))
	rudder = _require_pivot(RUDDER_NODE)


func _require_pivot(path: String) -> Node3D:
	var node := vehicle_root.get_node_or_null(path) as Node3D
	if node == null:
		vehicle_error = "Missing vehicle pivot: " + path
		push_error(vehicle_error)
		return Node3D.new()
	return node


func _build_effects() -> void:
	effects_root = Node3D.new()
	effects_root.name = "CrashEffects"
	add_child(effects_root)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	var hud_root := Control.new()
	hud_root.name = "HudRoot"
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud_root)

	var top_panel := PanelContainer.new()
	top_panel.name = "StatusPanel"
	top_panel.offset_left = 18.0
	top_panel.offset_top = 18.0
	top_panel.offset_right = 520.0
	top_panel.offset_bottom = 238.0
	top_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.07, 0.11, 0.8)))
	hud_root.add_child(top_panel)
	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 4)
	top_panel.add_child(top_box)
	var title_label := Label.new()
	title_label.text = _mission_value("title", "First in Dright").to_upper()
	title_label.add_theme_font_size_override("font_size", 28)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.08))
	top_box.add_child(title_label)
	var sponsor_label := Label.new()
	sponsor_label.text = "Sponsored by %s · %s" % [
		_mission_value("sponsor", "Earl's Mustard"), _mission_value("tagline", "Standalone test mission")]
	sponsor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sponsor_label.add_theme_font_size_override("font_size", 13)
	sponsor_label.add_theme_color_override("font_color", Color(0.86, 0.9, 0.94))
	top_box.add_child(sponsor_label)
	state_label = Label.new()
	state_label.add_theme_font_size_override("font_size", 18)
	state_label.add_theme_color_override("font_color", Color(0.98, 0.97, 0.9))
	top_box.add_child(state_label)
	stats_label = Label.new()
	stats_label.add_theme_font_size_override("font_size", 14)
	stats_label.add_theme_color_override("font_color", Color(0.8, 0.88, 0.95))
	top_box.add_child(stats_label)
	objective_label = Label.new()
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.add_theme_font_size_override("font_size", 14)
	objective_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62))
	top_box.add_child(objective_label)

	countdown_label = Label.new()
	countdown_label.name = "Countdown"
	countdown_label.anchor_left = 0.5
	countdown_label.anchor_right = 0.5
	countdown_label.anchor_top = 0.5
	countdown_label.anchor_bottom = 0.5
	countdown_label.offset_left = -420.0
	countdown_label.offset_right = 420.0
	countdown_label.offset_top = -260.0
	countdown_label.offset_bottom = 20.0
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	countdown_label.add_theme_font_size_override("font_size", 110)
	countdown_label.add_theme_constant_override("outline_size", 18)
	countdown_label.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02))
	countdown_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.12))
	countdown_label.pivot_offset = Vector2(420.0, 140.0)
	hud_root.add_child(countdown_label)

	countdown_sub_label = Label.new()
	countdown_sub_label.name = "CountdownSub"
	countdown_sub_label.anchor_left = 0.5
	countdown_sub_label.anchor_right = 0.5
	countdown_sub_label.anchor_top = 0.5
	countdown_sub_label.anchor_bottom = 0.5
	countdown_sub_label.offset_left = -420.0
	countdown_sub_label.offset_right = 420.0
	countdown_sub_label.offset_top = 22.0
	countdown_sub_label.offset_bottom = 62.0
	countdown_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_sub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	countdown_sub_label.add_theme_font_size_override("font_size", 20)
	countdown_sub_label.add_theme_constant_override("outline_size", 6)
	countdown_sub_label.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02))
	countdown_sub_label.add_theme_color_override("font_color", Color(0.96, 0.95, 0.9))
	hud_root.add_child(countdown_sub_label)

	dialogue_panel = PanelContainer.new()
	dialogue_panel.name = "DialoguePanel"
	dialogue_panel.anchor_left = 0.5
	dialogue_panel.anchor_right = 0.5
	dialogue_panel.anchor_top = 1.0
	dialogue_panel.anchor_bottom = 1.0
	dialogue_panel.offset_left = -520.0
	dialogue_panel.offset_right = 520.0
	dialogue_panel.offset_top = -176.0
	dialogue_panel.offset_bottom = -16.0
	dialogue_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.07, 0.11, 0.84)))
	hud_root.add_child(dialogue_panel)
	var dialogue_box := VBoxContainer.new()
	dialogue_box.add_theme_constant_override("separation", 6)
	dialogue_panel.add_child(dialogue_box)
	dialogue_heading = Label.new()
	dialogue_heading.add_theme_font_size_override("font_size", 20)
	dialogue_heading.add_theme_color_override("font_color", Color(1.0, 0.84, 0.08))
	dialogue_box.add_child(dialogue_heading)
	dialogue_text = Label.new()
	dialogue_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_text.custom_minimum_size = Vector2(1000.0, 0.0)
	dialogue_text.add_theme_font_size_override("font_size", 15)
	dialogue_text.add_theme_color_override("font_color", Color(0.96, 0.95, 0.9))
	dialogue_box.add_child(dialogue_text)
	dialogue_prompt = Label.new()
	dialogue_prompt.add_theme_font_size_override("font_size", 13)
	dialogue_prompt.add_theme_color_override("font_color", Color(0.72, 0.8, 0.88))
	dialogue_box.add_child(dialogue_prompt)

	_build_flight_hud(hud_root)
	_build_pr_panel(hud_root)

	camera = Camera3D.new()
	camera.name = "ChaseCamera"
	camera.current = true
	camera.fov = 68.0
	add_child(camera)


func _build_flight_hud(hud_root: Control) -> void:
	flight_hud = PanelContainer.new()
	flight_hud.name = "FlightHud"
	flight_hud.visible = false
	flight_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flight_hud.anchor_left = 1.0
	flight_hud.anchor_right = 1.0
	flight_hud.anchor_top = 0.0
	flight_hud.anchor_bottom = 0.0
	flight_hud.offset_left = -322.0
	flight_hud.offset_right = -18.0
	flight_hud.offset_top = 18.0
	flight_hud.offset_bottom = 196.0
	var style := _panel_style(Color(0.05, 0.07, 0.11, 0.82))
	style.border_color = Color(1.0, 0.84, 0.08, 0.6)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	flight_hud.add_theme_stylebox_override("panel", style)
	hud_root.add_child(flight_hud)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	flight_hud.add_child(box)
	var title := Label.new()
	title.name = "FlightHudTitle"
	title.text = "FLIGHT"
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.08))
	box.add_child(title)
	hud_speed_label = _hud_row(box, "HudSpeed", 15, Color(0.96, 0.96, 0.92))
	hud_altitude_label = _hud_row(box, "HudAltitude", 15, Color(0.96, 0.96, 0.92))
	hud_wings_label = _hud_row(box, "HudWings", 13, Color(0.96, 0.96, 0.92))
	hud_guide_label = _hud_row(box, "HudGuide", 15, Color(1.0, 0.86, 0.3))
	hud_range_label = _hud_row(box, "HudRange", 12, Color(0.82, 0.88, 0.95))


func _hud_row(parent: Node, node_name: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _build_pr_panel(hud_root: Control) -> void:
	pr_panel = PanelContainer.new()
	pr_panel.name = "PrScreen"
	pr_panel.visible = false
	pr_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pr_panel.anchor_left = 0.5
	pr_panel.anchor_right = 0.5
	pr_panel.anchor_top = 0.5
	pr_panel.anchor_bottom = 0.5
	pr_panel.offset_left = -340.0
	pr_panel.offset_right = 340.0
	pr_panel.offset_top = -114.0
	pr_panel.offset_bottom = 148.0
	pr_panel.add_theme_stylebox_override("panel", _pr_style("success"))
	hud_root.add_child(pr_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	pr_panel.add_child(box)
	pr_masthead_label = Label.new()
	pr_masthead_label.name = "PrMasthead"
	pr_masthead_label.text = "THE DRIGHT DAILY  ·  FRONT PAGE"
	pr_masthead_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_masthead_label.add_theme_font_size_override("font_size", 11)
	pr_masthead_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	box.add_child(pr_masthead_label)
	pr_kicker_label = Label.new()
	pr_kicker_label.name = "PrKicker"
	pr_kicker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_kicker_label.add_theme_font_size_override("font_size", 12)
	box.add_child(pr_kicker_label)
	pr_headline_label = Label.new()
	pr_headline_label.name = "PrHeadline"
	pr_headline_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pr_headline_label.custom_minimum_size = Vector2(640.0, 0.0)
	pr_headline_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_headline_label.add_theme_font_size_override("font_size", 24)
	pr_headline_label.add_theme_color_override("font_color", Color(0.98, 0.97, 0.9))
	box.add_child(pr_headline_label)
	pr_detail_label = Label.new()
	pr_detail_label.name = "PrDetail"
	pr_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pr_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_detail_label.add_theme_font_size_override("font_size", 13)
	pr_detail_label.add_theme_color_override("font_color", Color(0.94, 0.93, 0.86))
	box.add_child(pr_detail_label)
	pr_slogan_label = Label.new()
	pr_slogan_label.name = "PrSlogan"
	pr_slogan_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pr_slogan_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_slogan_label.add_theme_font_size_override("font_size", 12)
	box.add_child(pr_slogan_label)
	pr_prompt_label = Label.new()
	pr_prompt_label.name = "PrPrompt"
	pr_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pr_prompt_label.add_theme_font_size_override("font_size", 11)
	pr_prompt_label.add_theme_color_override("font_color", Color(0.72, 0.8, 0.88))
	box.add_child(pr_prompt_label)


func _pr_style(mode: String) -> StyleBoxFlat:
	var background := Color(0.05, 0.15, 0.09, 0.95) if mode == "success" else Color(0.2, 0.05, 0.05, 0.95)
	var accent := Color(0.42, 0.9, 0.5) if mode == "success" else Color(1.0, 0.45, 0.38)
	if mode == "bad_pr":
		background = Color(0.22, 0.09, 0.03, 0.95)
	var style := _panel_style(background)
	style.border_color = accent
	style.border_width_left = 3
	style.border_width_right = 3
	style.border_width_top = 3
	style.border_width_bottom = 3
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	return style


func _sync_visuals() -> void:
	if rules == null:
		return
	vehicle_root.position = rules.position
	vehicle_root.rotation = Vector3(-rules.pitch, rules.yaw, 0.0)
	_apply_animation()
	if rules.state != displayed_state:
		displayed_state = rules.state
		_on_state_changed(displayed_state)
	_refresh_hud()


func _on_state_changed(state_name: String) -> void:
	match state_name:
		RULES.STATE_LANDED:
			_spawn_landing_effects()
			camera_shake = CAMERA_LANDING_SHAKE
		RULES.STATE_CRASH, RULES.STATE_BAD_PR:
			_spawn_crash_effects()
			camera_shake = CAMERA_CRASH_SHAKE
		RULES.STATE_BRIEFING, RULES.STATE_COUNTDOWN, RULES.STATE_RETRY:
			_clear_effects()
			camera_snap_requested = true
		_:
			_clear_effects()


func _camera_needs_snap() -> bool:
	if camera_snap_requested:
		return true
	var flat := Vector3(rules.position.x - camera_focus.x, 0.0, rules.position.z - camera_focus.z)
	return flat.length() > CAMERA_SNAP_DISTANCE


func _snap_camera() -> void:
	camera_snap_requested = false
	camera_yaw = rules.yaw
	camera_focus = rules.position
	camera_focus_height = rules.position.y
	camera_distance = CAMERA_BACK + CAMERA_WING_BACK_BONUS * rules.wing_deploy
	camera_shake = 0.0
	_place_camera()


func _place_camera() -> void:
	if camera == null:
		return
	var back := Vector3(-sin(camera_yaw), 0.0, -cos(camera_yaw))
	var forward := Vector3(sin(camera_yaw), 0.0, cos(camera_yaw))
	var focus := Vector3(camera_focus.x, camera_focus_height, camera_focus.z)
	var shake := 0.0
	if camera_shake > 0.0:
		shake = sin(camera_time * 42.0) * camera_shake * 0.45
	camera.position = focus + back * camera_distance + Vector3(0.0, CAMERA_UP + shake, 0.0)
	camera.look_at(focus + forward * CAMERA_LOOK_AHEAD + Vector3(0.0, CAMERA_LOOK_UP, 0.0), Vector3.UP)


## Stable chase camera: yaw, horizontal focus, height and follow distance are
## smoothed separately. The camera keeps its framing while parked, snaps on
## retry or teleport, and adds a short damped shake on touchdown or crash.
func _update_camera(delta: float) -> void:
	if camera == null or rules == null:
		return
	if delta <= 0.0 or _camera_needs_snap():
		_snap_camera()
		return
	camera_time += delta
	var target_yaw: float = rules.yaw
	if rules.state not in [RULES.STATE_FLIGHT, RULES.STATE_LAUNCH]:
		target_yaw = camera_yaw
	camera_yaw = lerp_angle(camera_yaw, target_yaw, 1.0 - exp(-CAMERA_YAW_RATE * delta))
	var follow := 1.0 - exp(-CAMERA_FOCUS_RATE * delta)
	camera_focus.x = lerpf(camera_focus.x, rules.position.x, follow)
	camera_focus.z = lerpf(camera_focus.z, rules.position.z, follow)
	camera_focus_height = lerpf(camera_focus_height, rules.position.y, 1.0 - exp(-CAMERA_HEIGHT_RATE * delta))
	camera_distance = lerpf(camera_distance, CAMERA_BACK + CAMERA_WING_BACK_BONUS * rules.wing_deploy,
		1.0 - exp(-CAMERA_DISTANCE_RATE * delta))
	if camera_shake > 0.0:
		camera_shake = maxf(0.0, camera_shake - delta)
	_place_camera()


func _apply_animation() -> void:
	# Wheels: spin around local X from ground speed (free-spin in the air).
	for wheel in wheels:
		wheel.rotation.x = rules.wheel_angle
	# Wings: fold angle from metadata, blended from stowed to deployed.
	for wing in wings:
		var fold_degrees := float(wing.get_meta("fold_angle_deg", 0.0))
		wing.rotation.z = deg_to_rad(fold_degrees * (1.0 - rules.wing_deploy))
	# Propellers: spin around local Z with the controller spin scale.
	for propeller in propellers:
		propeller.rotation.z = rules.prop_angle
	# Control surfaces: differential ailerons, paired elevators, single rudder.
	if ailerons.size() >= 2:
		ailerons[0].rotation.x = deg_to_rad(MAX_AILERON_DEG * rules.aileron)
		ailerons[1].rotation.x = -deg_to_rad(MAX_AILERON_DEG * rules.aileron)
	for elevator_node in elevators:
		elevator_node.rotation.x = deg_to_rad(MAX_ELEVATOR_DEG * rules.elevator)
	if rudder != null:
		rudder.rotation.y = deg_to_rad(MAX_RUDDER_DEG * rules.rudder)


func _beat(state_name: String) -> Dictionary:
	var beats: Dictionary = dialogue.get("beats", {})
	var beat: Variant = beats.get(state_name, {})
	return beat if beat is Dictionary else {}


func _beat_lines(beat: Dictionary) -> String:
	var parts: PackedStringArray = []
	for line: Variant in beat.get("lines", []):
		if line is Dictionary:
			var speaker := String(line.get("speaker", ""))
			var text := String(line.get("text", ""))
			parts.append((speaker + ": " + text) if not speaker.is_empty() else text)
		else:
			parts.append(String(line))
	return "\n\n".join(parts)


func _refresh_hud() -> void:
	var state_name: String = rules.state
	var beat := _beat(state_name)
	var heading := String(beat.get("heading", STATE_LABELS.get(state_name, state_name)))
	var body := _beat_lines(beat)
	var objective := String(beat.get("objective", ""))
	var prompt := String(beat.get("prompt", ""))
	state_label.text = "State: %s   ·   Attempts: %d" % [STATE_LABELS.get(state_name, state_name), rules.attempts]
	stats_label.text = "Speed %.0f km/h   ·   Altitude %.1f m   ·   %s   ·   Wings %d%%   ·   Props %d%%" % [
		rules.speed * 3.6, rules.position.y, "Wheels down" if rules.grounded else "Airborne",
		int(round(rules.wing_deploy * 100.0)), int(round(rules.prop_spin * 100.0))]
	objective_label.text = objective

	var pulse_scale := 1.0
	var sub_text := ""
	match state_name:
		RULES.STATE_COUNTDOWN:
			var digit := int(ceil(rules.countdown))
			countdown_label.text = str(digit)
			countdown_label.add_theme_font_size_override("font_size", 130)
			var digit_colors := [Color(1.0, 0.92, 0.3), Color(1.0, 0.78, 0.12), Color(1.0, 0.52, 0.12)]
			countdown_label.add_theme_color_override("font_color", digit_colors[clampi(digit - 1, 0, 2)])
			var second_fraction := clampf(rules.countdown - floorf(rules.countdown), 0.0, 1.0)
			pulse_scale = 0.9 + 0.32 * second_fraction
			sub_text = "GET READY  ·  PROPS SPOOLING  ·  WINGS STOWED"
		RULES.STATE_LAUNCH:
			countdown_label.text = "LAUNCH!"
			countdown_label.add_theme_font_size_override("font_size", 84)
			countdown_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.45))
			sub_text = "RAMP RUN  ·  LAUNCH IS AUTOMATIC  ·  HOLD ON"
		RULES.STATE_LANDED:
			countdown_label.text = "TOUCHDOWN!"
			countdown_label.add_theme_font_size_override("font_size", 76)
			countdown_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.45))
		RULES.STATE_CRASH:
			countdown_label.text = "SPLAT!"
			countdown_label.add_theme_font_size_override("font_size", 110)
			countdown_label.add_theme_color_override("font_color", Color(0.96, 0.36, 0.16))
		RULES.STATE_BAD_PR:
			countdown_label.text = "BAD PR!"
			countdown_label.add_theme_font_size_override("font_size", 96)
			countdown_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
		RULES.STATE_RETRY:
			countdown_label.text = "RETRY"
			countdown_label.add_theme_font_size_override("font_size", 76)
			countdown_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.12))
		_:
			countdown_label.text = ""
			countdown_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.12))
	countdown_label.scale = Vector2(pulse_scale, pulse_scale)
	countdown_sub_label.text = sub_text
	# After each attempt the PR front page carries the outcome, so the big
	# terminal banner steps aside instead of overlapping it.
	var show_pr_screen: bool = state_name in [RULES.STATE_LANDED, RULES.STATE_CRASH, RULES.STATE_BAD_PR]
	countdown_label.visible = not show_pr_screen
	countdown_sub_label.visible = not show_pr_screen and not sub_text.is_empty()

	match state_name:
		RULES.STATE_CRASH:
			body += "\n\nReason: " + rules.failure_reason
		RULES.STATE_BAD_PR:
			body += "\n\nReason: " + rules.failure_reason
	dialogue_heading.text = heading
	dialogue_text.text = body
	dialogue_prompt.text = prompt
	if dialogue_error.is_empty():
		dialogue_prompt.tooltip_text = ""
	else:
		dialogue_prompt.text = dialogue_error
		dialogue_prompt.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	_refresh_flight_hud(state_name)
	_update_pr_screen(state_name)


func _wing_status_text() -> String:
	if rules.wing_deploy >= 0.99:
		return "WINGS   DEPLOYED"
	if rules.wing_deploy <= 0.01:
		return "WINGS   STOWED"
	if rules.state == RULES.STATE_FLIGHT:
		return "WINGS   DEPLOYING %d%%" % int(round(rules.wing_deploy * 100.0))
	return "WINGS   RETRACTING %d%%" % int(round(rules.wing_deploy * 100.0))


func _refresh_flight_hud(state_name: String) -> void:
	var show_hud: bool = state_name in [RULES.STATE_LAUNCH, RULES.STATE_FLIGHT]
	flight_hud.visible = show_hud
	if not show_hud:
		return
	var guidance: Dictionary = rules.landing_guidance()
	hud_speed_label.text = "SPEED   %d km/h" % int(round(rules.speed * 3.6))
	var speed_ok: bool = rules.speed <= RULES.LANDING_MAX_SPEED and rules.speed >= RULES.LANDING_MIN_SPEED
	hud_speed_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.92) if speed_ok else Color(1.0, 0.55, 0.4))
	hud_altitude_label.text = "ALT     %.1f m" % rules.position.y
	hud_wings_label.text = _wing_status_text()
	if rules.wing_deploy >= 0.99:
		hud_wings_label.add_theme_color_override("font_color", Color(0.62, 0.95, 0.56))
	elif rules.wing_deploy <= 0.01:
		hud_wings_label.add_theme_color_override("font_color", Color(0.8, 0.86, 0.92))
	else:
		hud_wings_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
	if state_name == RULES.STATE_LAUNCH:
		hud_guide_label.text = "GUIDE   HOLD ON"
		hud_guide_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.3))
		hud_range_label.text = "RAMP RUN  ·  LAUNCH IS AUTOMATIC"
		return
	var hint := String(guidance.get("hint", "HOLD STEADY"))
	hud_guide_label.text = "GUIDE   " + hint
	hud_guide_label.add_theme_color_override("font_color", Color(0.62, 0.98, 0.55) if hint == "LAND NOW" else Color(1.0, 0.86, 0.3))
	if bool(guidance.get("over_runway", false)):
		hud_range_label.text = "OVER RUNWAY  ·  OFFSET %+.1f m" % float(guidance.get("lateral", 0.0))
	else:
		hud_range_label.text = "RUNWAY IN %d m  ·  OFFSET %+.1f m" % [
			int(round(float(guidance.get("distance", 0.0)))), float(guidance.get("lateral", 0.0))]


func _update_pr_screen(state_name: String) -> void:
	pr_mode = ""
	if state_name == RULES.STATE_LANDED:
		pr_mode = "success"
		var report: Dictionary = rules.landing_report
		var grade := String(report.get("grade", ""))
		if grade.is_empty():
			grade = "TOUCHDOWN"
		pr_masthead_label.text = "THE DRIGHT DAILY  ·  FRONT PAGE"
		pr_kicker_label.text = "SPECIAL EDITION  ·  SUCCESS  ·  CLEAN LANDING  ·  ATTEMPT %d" % (rules.attempts + 1)
		pr_kicker_label.add_theme_color_override("font_color", Color(0.5, 0.92, 0.58))
		pr_headline_label.text = String(_pr_headline("success", rules.attempts).get("text", "FIRST IN DRIGHT LANDING COMPLETE"))
		pr_headline_label.add_theme_font_size_override("font_size", 24)
		pr_headline_label.add_theme_color_override("font_color", Color(0.98, 0.97, 0.9))
		pr_detail_label.text = "LANDING GRADE %s  ·  Sink %.1f m/s  ·  Speed %.0f km/h  ·  Runway offset %+.1f m" % [
			grade, float(report.get("descent_rate", 0.0)), float(report.get("speed", 0.0)) * 3.6,
			float(report.get("runway_offset", 0.0))]
		pr_slogan_label.text = _pr_slogan(rules.attempts)
		pr_slogan_label.add_theme_color_override("font_color", Color(0.86, 0.93, 0.82))
		pr_prompt_label.text = "SUCCESS  —  Enter / Space / R: fly again"
	elif state_name == RULES.STATE_CRASH or state_name == RULES.STATE_BAD_PR:
		var bad_pr: bool = state_name == RULES.STATE_BAD_PR
		pr_mode = "bad_pr" if bad_pr else "failure"
		var group := "building_damage" if bad_pr else "failure"
		pr_masthead_label.text = "THE DRIGHT DAILY  ·  FRONT PAGE"
		pr_kicker_label.text = ("SPECIAL EDITION  ·  FAILURE  ·  BAD PR  ·  BUILDING DAMAGE  ·  ATTEMPT %d" if bad_pr else "ABORT EDITION  ·  FAILURE  ·  NO FLIGHT RECORDED  ·  ATTEMPT %d") % (rules.attempts + 1)
		pr_kicker_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.46))
		pr_headline_label.text = String(_pr_headline(group, rules.attempts).get("text", "FIRST IN DRIGHT ATTEMPT FAILED"))
		pr_headline_label.add_theme_font_size_override("font_size", 22)
		pr_headline_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.86))
		pr_detail_label.text = "OUTCOME %s  ·  Reason: %s  ·  The test course resets; the city is unchanged." % [
			"BAD PR" if bad_pr else "CRASH", rules.failure_reason]
		pr_slogan_label.text = _pr_slogan(rules.attempts + 1)
		pr_slogan_label.add_theme_color_override("font_color", Color(0.93, 0.82, 0.78))
		pr_prompt_label.text = "FAILURE  —  Enter / Space / R: fly again"
	else:
		pr_panel.visible = false
		pr_panel.set_meta("pr_mode", "")
		return
	pr_panel.add_theme_stylebox_override("panel", _pr_style(pr_mode))
	pr_panel.set_meta("pr_mode", pr_mode)
	pr_panel.visible = true


func _spawn_landing_effects() -> void:
	_clear_effects()
	var report: Dictionary = rules.landing_report
	var grade := String(report.get("grade", ""))
	if grade.is_empty():
		grade = "TOUCHDOWN"
	var landed_at: Vector3 = rules.position
	effect_tween = create_tween().set_parallel(true)
	effects_root.add_child(_effect_label(grade + "!", landed_at + Vector3(0.0, 3.4, 0.0), Color(0.55, 1.0, 0.45)))
	# Light dust puffs at the wheels spread out and fade.
	for side in [-1.0, 1.0]:
		for axle in [-1.0, 1.0]:
			var puff := MeshInstance3D.new()
			puff.name = "LandingDust"
			var puff_mesh := SphereMesh.new()
			puff_mesh.radius = 0.32
			puff_mesh.height = 0.64
			puff.mesh = puff_mesh
			puff.material_override = _mat(Color(1.0, 0.9, 0.55), 1.0)
			var start := landed_at + Vector3(float(side) * 0.9, 0.25, float(axle) * 1.3)
			puff.position = start
			effects_root.add_child(puff)
			effect_tween.tween_property(puff, "position", start + Vector3(float(side) * 1.8, 0.9, float(axle) * 1.2), 0.9) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			effect_tween.tween_property(puff, "scale", Vector3.ZERO, 0.6).set_delay(0.35)
	effects_remaining = RULES.EFFECTS_SECONDS


func _spawn_crash_effects() -> void:
	_clear_effects()
	var origin: Vector3 = rules.position + Vector3(0.0, 1.5, 0.0)
	var bad_pr: bool = rules.state == RULES.STATE_BAD_PR
	var words := "OH NO!" if bad_pr else "POW!"
	effects_root.add_child(_effect_label(words, origin + Vector3(0.0, 3.0, 0.0),
		Color(1.0, 0.35, 0.1) if bad_pr else Color(1.0, 0.88, 0.1)))

	effect_tween = create_tween().set_parallel(true)
	# Cartoon stars burst outward and fall.
	var star_colors := [
		Color(1.0, 0.9, 0.15), Color(1.0, 0.45, 0.15), Color(0.4, 0.85, 1.0),
		Color(1.0, 0.55, 0.85), Color(0.6, 1.0, 0.45),
	]
	for index in range(10):
		var angle := TAU * float(index) / 10.0
		var direction := Vector3(cos(angle), sin(angle) * 0.6 + 0.35, sin(angle) * 0.4)
		var star := MeshInstance3D.new()
		star.name = "CartoonStar"
		var sphere := SphereMesh.new()
		sphere.radius = 0.38
		sphere.height = 0.76
		star.mesh = sphere
		star.material_override = _mat(star_colors[index % star_colors.size()], 0.4, 0.9)
		star.position = origin
		effects_root.add_child(star)
		effect_tween.tween_property(star, "position", origin + direction * 6.0 + Vector3(0.0, -2.5, 0.0), 1.1) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		effect_tween.tween_property(star, "scale", Vector3.ZERO, 0.35).set_delay(0.75)
	# Grey cartoon smoke puffs rise and shrink.
	for index in range(6):
		var offset := Vector3(float(index - 2) * 1.1, float(index % 3) * 0.5, float(index % 2) * 0.8 - 0.4)
		var puff := MeshInstance3D.new()
		puff.name = "CartoonPuff"
		var puff_mesh := SphereMesh.new()
		puff_mesh.radius = 0.9
		puff_mesh.height = 1.8
		puff.mesh = puff_mesh
		puff.material_override = _mat(Color(0.72, 0.72, 0.72), 1.0)
		puff.position = origin + offset
		effects_root.add_child(puff)
		effect_tween.tween_property(puff, "position", origin + offset + Vector3(0.0, 3.5, 0.0), 1.4) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		effect_tween.tween_property(puff, "scale", Vector3.ZERO, 0.9).set_delay(0.5)
	effects_remaining = RULES.EFFECTS_SECONDS


func _effect_label(text: String, at: Vector3, color: Color) -> Label3D:
	var label := Label3D.new()
	label.name = "CartoonWord"
	label.text = text
	label.font_size = 180
	label.pixel_size = 0.018
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = color
	label.outline_size = 28
	label.outline_modulate = Color(0.14, 0.05, 0.02)
	label.position = at
	label.scale = Vector3.ONE * 0.2
	if effect_tween == null:
		effect_tween = create_tween().set_parallel(true)
	effect_tween.tween_property(label, "scale", Vector3.ONE * 1.5, 0.3) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	effect_tween.tween_property(label, "modulate", Color(color.r, color.g, color.b, 0.0), 0.45) \
		.set_delay(1.05)
	return label


func _clear_effects() -> void:
	effects_remaining = 0.0
	if effect_tween != null and effect_tween.is_valid():
		effect_tween.kill()
	effect_tween = null
	if effects_root == null:
		return
	for child in effects_root.get_children():
		effects_root.remove_child(child)
		child.queue_free()


func _add_box(parent: Node3D, label: String, center: Vector3, size: Vector3, color: Color,
		roughness := 0.85, emission := 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = center
	instance.material_override = _mat(color, roughness, emission)
	parent.add_child(instance)
	return instance


func _add_label(parent: Node3D, label: String, text: String, at: Vector3, color: Color,
		yaw: float, pixel_size: float) -> Label3D:
	var node := Label3D.new()
	node.name = label
	node.text = text
	node.font_size = 96
	node.pixel_size = pixel_size
	node.modulate = color
	node.outline_size = 16
	node.outline_modulate = Color(0.1, 0.07, 0.02)
	node.position = at
	node.rotation.y = yaw
	parent.add_child(node)
	return node


func _mat(color: Color, roughness := 0.85, emission := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	return material


func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style
