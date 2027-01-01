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
const DIALOGUE_PATH := RULES.DIALOGUE_PATH
const VEHICLE_SCENE := "res://first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn"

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
var dialogue: Dictionary = {}
var dialogue_error := ""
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
var dialogue_heading: Label
var dialogue_text: Label
var dialogue_prompt: Label
var dialogue_panel: PanelContainer


func _ready() -> void:
	rules = RULES.new()
	_load_dialogue()
	_build_environment()
	_build_vehicle()
	_build_effects()
	_build_hud()
	_sync_visuals()


func _physics_process(delta: float) -> void:
	if rules == null:
		return
	var controls := {}
	if rules.state == RULES.STATE_FLIGHT:
		if use_input_override:
			controls = input_override
		else:
			controls = {
				"throttle": _axis(KEY_W, KEY_S),
				"steer": _axis(KEY_D, KEY_A),
				"pitch": _axis(KEY_UP, KEY_DOWN),
			}
	rules.step(delta, controls)
	if effects_remaining > 0.0:
		effects_remaining -= delta
		if effects_remaining <= 0.0:
			_clear_effects()
	_sync_visuals()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: Key = event.keycode
	if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		advance()
	elif key == KEY_R:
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
	for side in [-1.0, 1.0]:
		_add_box(environment_root, "StartArchPost", Vector3(side * 8.0, 3.5, 22.0),
			Vector3(0.5, 7.0, 0.5), Color(0.86, 0.66, 0.08), 0.7)
	_add_box(environment_root, "StartArchBeam", Vector3(0.0, 7.1, 22.0),
		Vector3(17.0, 0.5, 0.5), Color(0.86, 0.66, 0.08), 0.7)
	_add_label(environment_root, "SponsorBanner", sponsor.to_upper(), Vector3(0.0, 8.4, 22.0),
		Color(1.0, 0.84, 0.08), PI, 0.011)
	_add_label(environment_root, "CourseSign", "%s · TEST COURSE" % title.to_upper(), Vector3(0.0, 6.3, 22.0),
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
	hud_root.add_child(countdown_label)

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

	camera = Camera3D.new()
	camera.name = "ChaseCamera"
	camera.current = true
	camera.fov = 68.0
	add_child(camera)


func _sync_visuals() -> void:
	if rules == null:
		return
	vehicle_root.position = rules.position
	vehicle_root.rotation = Vector3(-rules.pitch, rules.yaw, 0.0)
	_apply_animation()
	var forward: Vector3 = rules.forward_vector()
	var back := Vector3(-forward.x, 0.0, -forward.z)
	camera.position = rules.position + back * 15.0 + Vector3(0.0, 6.2, 0.0)
	camera.look_at(rules.position + forward * 5.0 + Vector3(0.0, 2.2, 0.0), Vector3.UP)
	if rules.state != displayed_state:
		displayed_state = rules.state
		_on_state_changed(displayed_state)
	_refresh_hud()


func _on_state_changed(state_name: String) -> void:
	match state_name:
		RULES.STATE_CRASH, RULES.STATE_BAD_PR:
			_spawn_crash_effects()
		_:
			_clear_effects()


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

	match state_name:
		RULES.STATE_COUNTDOWN:
			countdown_label.text = str(int(ceil(rules.countdown)))
			countdown_label.add_theme_font_size_override("font_size", 130)
		RULES.STATE_LAUNCH:
			countdown_label.text = "LAUNCH!"
			countdown_label.add_theme_font_size_override("font_size", 84)
		RULES.STATE_LANDED:
			countdown_label.text = "TOUCHDOWN!"
			countdown_label.add_theme_font_size_override("font_size", 76)
		RULES.STATE_CRASH:
			countdown_label.text = "SPLAT!"
			countdown_label.add_theme_font_size_override("font_size", 110)
		RULES.STATE_BAD_PR:
			countdown_label.text = "BAD PR!"
			countdown_label.add_theme_font_size_override("font_size", 96)
		RULES.STATE_RETRY:
			countdown_label.text = "RETRY"
			countdown_label.add_theme_font_size_override("font_size", 76)
		_:
			countdown_label.text = ""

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
