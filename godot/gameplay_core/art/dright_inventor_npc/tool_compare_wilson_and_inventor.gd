extends SceneTree

## Side-by-side GL Compatibility comparison: Wilson White (assets/ren/ren.glb)
## vs. Dright Inventor NPC under identical lighting and camera settings.
## Loads Wilson read-only at runtime via GLTFDocument — never modifies Wilson!
##
## Run (with display, no --headless):
##   godot --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_compare_wilson_and_inventor.gd

const NPC_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const WILSON_GLB_ABS := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Day-One-Alpha/godot/station_trial/assets/ren/ren.glb"
const OUT_DIR := "res://art/dright_inventor_npc/screenshots/compare/"
const WIDTH := 1280
const HEIGHT := 800

var camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _load_wilson() -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(WILSON_GLB_ABS, state)
	if err != OK:
		push_error("Failed loading Wilson GLB: " + error_string(err))
		return null
	return doc.generate_scene(state) as Node3D


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	root.size = Vector2i(WIDTH, HEIGHT)

	var stage := Node3D.new()
	root.add_child(stage)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.86, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.79, 0.84)
	env.ambient_light_energy = 0.68
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 1.32
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-34.0, 32.0, 0.0)
	stage.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.74, 0.84, 0.98)
	fill.light_energy = 0.50
	fill.rotation_degrees = Vector3(-16.0, -58.0, 0.0)
	stage.add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.88, 0.92, 1.0)
	rim.light_energy = 0.60
	rim.rotation_degrees = Vector3(-20.0, -148.0, 0.0)
	stage.add_child(rim)

	var floor_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 12.0
	cyl.bottom_radius = 12.0
	cyl.height = 0.04
	floor_mi.mesh = cyl
	floor_mi.position = Vector3(0.0, -0.02, 0.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.72, 0.75, 0.77)
	fmat.roughness = 0.92
	floor_mi.material_override = fmat
	stage.add_child(floor_mi)

	var wilson := _load_wilson()
	if wilson != null:
		wilson.position = Vector3(-0.56, 0.0, 0.0)
		stage.add_child(wilson)
		var wap: AnimationPlayer = wilson.find_child("AnimationPlayer", true, false)
		if wap != null and wap.has_animation("Idle"):
			wap.play("Idle")
			wap.seek(0.0, true)

	var npc: Node3D = load(NPC_SCENE).instantiate()
	npc.position = Vector3(0.56, 0.0, 0.0)
	stage.add_child(npc)
	var nap: AnimationPlayer = npc.get_node_or_null("AnimationPlayer")
	if nap != null and nap.has_animation("Idle"):
		nap.play("Idle")
		nap.seek(0.0, true)

	camera = Camera3D.new()
	camera.fov = 32.0
	camera.current = true
	stage.add_child(camera)

	await process_frame
	await process_frame

	# 1. Close-up (head & shoulders side by side)
	await _shoot(OUT_DIR + "compare_closeup.png", Vector3(0.0, 1.54, 1.85), Vector3(0.0, 1.48, 0.0))
	# 2. Dialogue distance (mid-shot side by side)
	await _shoot(OUT_DIR + "compare_dialogue.png", Vector3(0.0, 1.32, 2.75), Vector3(0.0, 1.24, 0.0))
	# 3. Normal gameplay distance (full body side by side)
	await _shoot(OUT_DIR + "compare_gameplay.png", Vector3(0.0, 1.05, 4.15), Vector3(0.0, 0.92, 0.0))
	# 4. Rear full body
	await _shoot(OUT_DIR + "compare_back.png", Vector3(0.0, 1.05, -4.15), Vector3(0.0, 0.92, 0.0))

	print("Saved Wilson vs Inventor side-by-side comparisons to " + OUT_DIR)
	quit(0)


func _shoot(res_path: String, pos: Vector3, target: Vector3) -> void:
	camera.look_at_from_position(pos, target, Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(res_path))
	if err != OK:
		push_error("Failed saving " + res_path + ": " + error_string(err))
