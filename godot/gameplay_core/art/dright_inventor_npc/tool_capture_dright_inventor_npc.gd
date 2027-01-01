extends SceneTree

## Renders GL Compatibility review screenshots and turntable/pose frames for the
## Dright eccentric inventor NPC. Needs a display (do NOT pass --headless).
##
##   godot --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_capture_dright_inventor_npc.gd

const NPC_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const PREVIEW_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc_dialogue_preview.tscn"
const SHOT_DIR := "res://art/dright_inventor_npc/screenshots/"
const FRAME_DIR := "res://art/dright_inventor_npc/screenshots/_frames/"
const WIDTH := 1280
const HEIGHT := 800

var stage: Node3D
var npc: Node3D
var ap: AnimationPlayer
var camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FRAME_DIR))
	root.size = Vector2i(WIDTH, HEIGHT)

	stage = Node3D.new()
	stage.name = "CaptureStage"
	root.add_child(stage)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.87, 0.89)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.80, 0.85)
	env.ambient_light_energy = 0.72
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	stage.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.96, 0.89)
	key.light_energy = 1.25
	key.rotation_degrees = Vector3(-36.0, 34.0, 0.0)
	stage.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.72, 0.86, 1.0)
	rim.light_energy = 0.55
	rim.rotation_degrees = Vector3(-22.0, -142.0, 0.0)
	stage.add_child(rim)

	var ground := MeshInstance3D.new()
	var plane := CylinderMesh.new()
	plane.top_radius = 12.0
	plane.bottom_radius = 12.0
	plane.height = 0.04
	plane.radial_segments = 48
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.02, 0.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.72, 0.75, 0.77)
	gmat.roughness = 0.92
	ground.material_override = gmat
	stage.add_child(ground)

	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.62
	cyl.bottom_radius = 0.65
	cyl.height = 0.012
	ring.mesh = cyl
	ring.position = Vector3(0.0, 0.006, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.86, 0.63, 0.12)
	rmat.roughness = 0.75
	ring.material_override = rmat
	stage.add_child(ring)

	npc = load(NPC_SCENE).instantiate()
	stage.add_child(npc)
	ap = npc.get_node("AnimationPlayer")

	camera = Camera3D.new()
	camera.fov = 34.0
	camera.current = true
	stage.add_child(camera)

	await process_frame
	await process_frame

	# Still shots
	ap.play("Idle")
	ap.seek(0.0, true)
	await _shoot(SHOT_DIR + "01_front_idle.png", Vector3(0.0, 1.04, 3.25), Vector3(0.0, 0.94, 0.0))
	await _shoot(SHOT_DIR + "02_side_idle.png", Vector3(3.25, 1.04, 0.0), Vector3(0.0, 0.94, 0.0))
	await _shoot(SHOT_DIR + "03_three_quarter_idle.png", Vector3(1.85, 1.22, 2.85), Vector3(0.0, 0.96, 0.0))

	ap.play("Present")
	ap.seek(0.55, true)
	await _shoot(SHOT_DIR + "04_three_quarter_present.png", Vector3(2.05, 1.24, 3.05), Vector3(0.0, 0.98, 0.0))

	# Short preview recording sequence: 60 frames @ 20 fps = 3.0s
	# 0..19: Idle front-3/4, 20..59: Present turntable orbit
	for f in 60:
		if f < 20:
			ap.play("Idle")
			ap.seek(float(f) / 10.0, true)
			var ang := 0.35 + float(f) * 0.02
			var pos := Vector3(sin(ang) * 3.2, 1.20, cos(ang) * 3.2)
			await _shoot(FRAME_DIR + "frame_%03d.png" % f, pos, Vector3(0.0, 0.96, 0.0))
		else:
			ap.play("Present")
			ap.seek(float(f - 20) / 15.0, true)
			var ang := 0.75 + float(f - 20) * (TAU * 0.65 / 40.0)
			var pos := Vector3(sin(ang) * 3.4, 1.26, cos(ang) * 3.4)
			await _shoot(FRAME_DIR + "frame_%03d.png" % f, pos, Vector3(0.0, 0.98, 0.0))

	# Dialogue preview shot
	stage.queue_free()
	await process_frame
	var preview: Node = load(PREVIEW_SCENE).instantiate()
	root.add_child(preview)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(SHOT_DIR + "05_dialogue_preview.png"))
	print("Saved dialogue preview screenshot")

	quit(0)


func _shoot(res_path: String, pos: Vector3, target: Vector3) -> void:
	camera.look_at_from_position(pos, target, Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var abs_path := ProjectSettings.globalize_path(res_path)
	var err := img.save_png(abs_path)
	if err != OK:
		push_error("Failed saving " + abs_path + ": " + error_string(err))
