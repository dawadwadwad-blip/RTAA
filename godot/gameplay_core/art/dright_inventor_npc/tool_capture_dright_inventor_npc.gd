extends SceneTree

## Renders GL Compatibility matched before/after screenshots, dialogue preview
## frames, and performance timings for the Dright inventor NPC.
## Needs a display (do NOT pass --headless).
##
## Usage:
##   godot --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_capture_dright_inventor_npc.gd -- --phase=before
##   godot --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_capture_dright_inventor_npc.gd -- --phase=after

const NPC_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const PREVIEW_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc_dialogue_preview.tscn"
const BASE_SHOT_DIR := "res://art/dright_inventor_npc/screenshots/"
const FRAME_DIR := "res://art/dright_inventor_npc/screenshots/_frames/"
const WIDTH := 1280
const HEIGHT := 800

var stage: Node3D
var npc: Node3D
var ap: AnimationPlayer
var camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _parse_phase() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):
			return arg.substr(8)
	return "after"


func _run() -> void:
	var phase := _parse_phase()
	var out_dir := BASE_SHOT_DIR + phase + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	if phase == "after":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FRAME_DIR))
	root.size = Vector2i(WIDTH, HEIGHT)

	stage = Node3D.new()
	stage.name = "CaptureStage"
	root.add_child(stage)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.86, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.79, 0.84)
	env.ambient_light_energy = 0.68
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	stage.add_child(world_env)

	# Warm 3-point studio lighting matching early-PS3 look-dev
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.94, 0.86)
	key.light_energy = 1.35
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-34.0, 32.0, 0.0)
	stage.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.74, 0.84, 0.98)
	fill.light_energy = 0.48
	fill.rotation_degrees = Vector3(-16.0, -58.0, 0.0)
	stage.add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.88, 0.92, 1.0)
	rim.light_energy = 0.62
	rim.rotation_degrees = Vector3(-20.0, -148.0, 0.0)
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
	gmat.albedo_color = Color(0.70, 0.73, 0.75)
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
	camera.fov = 32.0
	camera.current = true
	stage.add_child(camera)

	await process_frame
	await process_frame

	# Warmup & basic render timing sample (10 frames)
	ap.play("Idle")
	ap.seek(0.0, true)
	var t0 := Time.get_ticks_usec()
	for _i in 10:
		await process_frame
		await RenderingServer.frame_post_draw
	var avg_frame_ms := float(Time.get_ticks_usec() - t0) / 10000.0
	var render_objs := Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var render_prims := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var render_draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("PERF[%s]: avg_frame_ms=%.2f objects=%.0f primitives=%.0f draw_calls=%.0f" % [
		phase, avg_frame_ms, render_objs, render_prims, render_draws
	])

	# Matched full-body views
	ap.play("Idle")
	ap.seek(0.0, true)
	await _shoot(out_dir + "full_front_idle.png", Vector3(0.0, 1.02, 3.45), Vector3(0.0, 0.94, 0.0))
	await _shoot(out_dir + "full_side_idle.png", Vector3(3.45, 1.02, 0.0), Vector3(0.0, 0.94, 0.0))
	await _shoot(out_dir + "full_three_quarter_idle.png", Vector3(1.88, 1.22, 2.95), Vector3(0.0, 0.96, 0.0))
	await _shoot(out_dir + "full_back_idle.png", Vector3(-0.75, 1.18, -3.25), Vector3(0.0, 0.96, 0.0))

	# Matched face & torso close-ups
	await _shoot(out_dir + "face_closeup_front.png", Vector3(0.0, 1.62, 1.08), Vector3(0.0, 1.54, 0.02))
	await _shoot(out_dir + "face_closeup_three_quarter.png", Vector3(0.62, 1.66, 0.94), Vector3(0.0, 1.54, 0.02))

	# Matched hand / forearm / clicker close-up
	ap.play("Present")
	ap.seek(0.55, true)
	await _shoot(out_dir + "full_three_quarter_present.png", Vector3(2.05, 1.24, 3.10), Vector3(0.0, 0.98, 0.0))
	await _shoot(out_dir + "hand_closeup.png", Vector3(0.88, 1.28, 1.05), Vector3(0.24, 1.22, 0.24))

	# Short dialogue animation clip (after phase only): 90 frames @ 20 fps = 4.5s
	if phase == "after":
		stage.queue_free()
		await process_frame
		var preview: Node = load(PREVIEW_SCENE).instantiate()
		root.add_child(preview)
		await process_frame
		await process_frame
		preview.call("set_camera_preset", "three_quarter")
		var p_ap: AnimationPlayer = preview.get("anim_player")

		# Save hero dialogue preview screenshot
		await process_frame
		await RenderingServer.frame_post_draw
		var hero_img := root.get_texture().get_image()
		hero_img.save_png(ProjectSettings.globalize_path(out_dir + "dialogue_preview.png"))

		for f in 90:
			if f == 0:
				preview.call("_apply_dialogue", 0) # Present
			elif f == 34:
				preview.call("_apply_dialogue", 1) # Talk
			elif f == 66:
				preview.call("_apply_dialogue", 3) # Idle
			if p_ap != null:
				var anim_name := String(p_ap.current_animation)
				if anim_name == "Present":
					p_ap.seek(fmod(float(f) * 0.05, 2.4), true)
				elif anim_name == "Talk":
					p_ap.seek(fmod(float(f - 34) * 0.05, 2.0), true)
				else:
					p_ap.seek(fmod(float(f - 66) * 0.05, 3.2), true)
			await process_frame
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			img.save_png(ProjectSettings.globalize_path(FRAME_DIR + "frame_%03d.png" % f))
		print("Saved 90 dialogue animation frames")
	else:
		stage.queue_free()
		await process_frame
		var preview: Node = load(PREVIEW_SCENE).instantiate()
		root.add_child(preview)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(out_dir + "dialogue_preview.png"))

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
