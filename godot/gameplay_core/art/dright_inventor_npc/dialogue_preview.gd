extends Node3D

## Standalone dialogue preview stage for the Dright eccentric inventor NPC.
## Displays the character in a clean GL Compatibility studio stage with
## interactive pose switching (Idle / Present / Talk), camera angles, and
## civic-satire dialogue cycling.

const NPC_SCENE := preload("res://art/dright_inventor_npc/dright_inventor_npc.tscn")

const DIALOGUE_LINES := [
	{
		"pose": "Present",
		"speaker": "Gordon Dright — Founder, Dright Mobility",
		"text": "Behold! Zero emissions, zero regulatory friction, and only *minor* roof-panel flutter above forty miles an hour!"
	},
	{
		"pose": "Talk",
		"speaker": "Gordon Dright — Founder, Dright Mobility",
		"text": "Yes, technically the battery is held in by a reusable grocery zip-tie. That’s called modular field serviceability."
	},
	{
		"pose": "Present",
		"speaker": "Gordon Dright — Founder, Dright Mobility",
		"text": "When Richmond asks for a feasibility study, I hand them a lanyard and a vision. Mostly the lanyard."
	},
	{
		"pose": "Idle",
		"speaker": "Gordon Dright — Founder, Dright Mobility",
		"text": "Don't mind the green LED blinking fast. That just means the prototype is feeling optimistic about sunlight."
	},
]

var npc: Node3D
var anim_player: AnimationPlayer
var camera: Camera3D
var speaker_label: Label
var line_label: Label
var line_index := 0


func _ready() -> void:
	_build_stage()
	_build_ui()
	_apply_dialogue(0)


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.87, 0.89)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.74, 0.78, 0.83)
	env.ambient_light_energy = 0.72
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	# Warm key light
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.96, 0.89)
	key.light_energy = 1.25
	key.rotation_degrees = Vector3(-36.0, 34.0, 0.0)
	add_child(key)

	# Cool fill / rim light for crisp PS2/PS3 silhouette readability
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.72, 0.86, 1.0)
	rim.light_energy = 0.55
	rim.rotation_degrees = Vector3(-22.0, -142.0, 0.0)
	add_child(rim)

	# Studio floor disc
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "StudioFloor"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 12.0
	cyl.bottom_radius = 12.0
	cyl.height = 0.04
	cyl.radial_segments = 48
	floor_mi.mesh = cyl
	floor_mi.position = Vector3(0.0, -0.02, 0.0)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.72, 0.75, 0.77)
	floor_mat.roughness = 0.92
	floor_mi.material_override = floor_mat
	add_child(floor_mi)

	# Grounded pedestal ring (visual scale anchor, ~1.2m diameter)
	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "ScaleRing"
	var ring := CylinderMesh.new()
	ring.top_radius = 0.62
	ring.bottom_radius = 0.65
	ring.height = 0.012
	ring.radial_segments = 32
	ring_mi.mesh = ring
	ring_mi.position = Vector3(0.0, 0.006, 0.0)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.86, 0.63, 0.12)
	ring_mat.roughness = 0.75
	ring_mi.material_override = ring_mat
	add_child(ring_mi)

	npc = NPC_SCENE.instantiate()
	add_child(npc)
	anim_player = npc.get_node_or_null("AnimationPlayer")

	camera = Camera3D.new()
	camera.name = "PreviewCamera"
	camera.fov = 34.0
	camera.current = true
	add_child(camera)
	set_camera_preset("three_quarter")


func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "DialogueUI"
	add_child(canvas)

	# Bottom dialogue card
	var panel := PanelContainer.new()
	panel.anchor_left = 0.08
	panel.anchor_right = 0.92
	panel.anchor_top = 0.74
	panel.anchor_bottom = 0.95
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.15, 0.18, 0.92)
	style.border_color = Color(0.86, 0.63, 0.12, 1.0)
	style.border_width_left = 4
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	speaker_label = Label.new()
	speaker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speaker_label.add_theme_color_override("font_color", Color(0.95, 0.76, 0.25))
	speaker_label.add_theme_font_size_override("font_size", 18)
	header.add_child(speaker_label)

	for pose_name in ["Idle", "Present", "Talk"]:
		var btn := Button.new()
		btn.text = pose_name
		btn.pressed.connect(func(): set_pose(pose_name))
		header.add_child(btn)

	var next_btn := Button.new()
	next_btn.text = "Next Line"
	next_btn.pressed.connect(next_line)
	header.add_child(next_btn)

	line_label = Label.new()
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	line_label.add_theme_font_size_override("font_size", 19)
	vbox.add_child(line_label)

	# Top-left compact camera bar
	var cam_bar := HBoxContainer.new()
	cam_bar.position = Vector2(18, 16)
	cam_bar.add_theme_constant_override("separation", 8)
	canvas.add_child(cam_bar)
	for preset in [["Front", "front"], ["Side", "side"], ["3/4", "three_quarter"]]:
		var cb := Button.new()
		cb.text = preset[0]
		cb.pressed.connect(func(): set_camera_preset(preset[1]))
		cam_bar.add_child(cb)


func set_pose(pose_name: String) -> void:
	if anim_player != null and anim_player.has_animation(pose_name):
		anim_player.play(pose_name)


func set_camera_preset(preset: String) -> void:
	match preset:
		"front":
			camera.look_at_from_position(Vector3(0.0, 1.05, 3.35), Vector3(0.0, 0.95, 0.0), Vector3.UP)
		"side":
			camera.look_at_from_position(Vector3(3.35, 1.05, 0.0), Vector3(0.0, 0.95, 0.0), Vector3.UP)
		_:
			camera.look_at_from_position(Vector3(1.85, 1.24, 3.05), Vector3(0.0, 0.98, 0.0), Vector3.UP)


func next_line() -> void:
	_apply_dialogue((line_index + 1) % DIALOGUE_LINES.size())


func _apply_dialogue(index: int) -> void:
	line_index = index
	var entry: Dictionary = DIALOGUE_LINES[index]
	if speaker_label != null:
		speaker_label.text = entry["speaker"]
	if line_label != null:
		line_label.text = entry["text"]
	set_pose(entry["pose"])
