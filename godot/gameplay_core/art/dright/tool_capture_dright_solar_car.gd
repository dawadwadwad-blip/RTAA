extends SceneTree

## Renders review screenshots of the Dright Solar Car with the project's
## GL Compatibility renderer. Needs a display (not --headless).
##
##   godot --path godot/gameplay_core --script res://art/dright/tool_capture_dright_solar_car.gd
##
## Writes PNGs to res://art/dright/screenshots/. The stage (ground, shadow
## plane, camera) is capture-only and is not part of the asset scene.

const Builder := preload("res://art/dright/dright_solar_car_builder.gd")
const SCENE_PATH := "res://art/dright/dright_solar_car.tscn"
const SHOT_DIR := "res://art/dright/screenshots/"
const WIDTH := 1280
const HEIGHT := 800

var car: Node3D
var camera: Camera3D
var stage: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	root.size = Vector2i(WIDTH, HEIGHT)
	stage = Node3D.new()
	stage.name = "CaptureStage"
	root.add_child(stage)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.80, 0.85, 0.89)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	stage.add_child(world_env)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	ground.mesh = plane
	var ground_mat := StandardMaterial3D.new()
	ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ground_mat.albedo_color = Color(0.66, 0.69, 0.71)
	ground.material_override = ground_mat
	stage.add_child(ground)

	var packed: PackedScene = load(SCENE_PATH)
	car = packed.instantiate()
	stage.add_child(car)

	camera = Camera3D.new()
	camera.current = true
	stage.add_child(camera)

	await process_frame
	await process_frame

	var wing_l: Node3D = car.get_node("Wings/Wing_L")
	var wing_r: Node3D = car.get_node("Wings/Wing_R")

	await _shoot("01_front_three_quarter.png", Vector3(4.4, 2.5, 5.8), Vector3(0.0, 0.85, -0.05), Vector3.UP, 36.0)
	await _shoot("02_rear_three_quarter.png", Vector3(-4.6, 2.6, -6.4), Vector3(0.0, 0.9, -0.1), Vector3.UP, 36.0)
	await _shoot("03_side_profile.png", Vector3(8.4, 1.15, 0.0), Vector3(0.0, 0.98, -0.08), Vector3.UP, 22.0)
	await _shoot("04_top_plan.png", Vector3(0.0, 8.8, -0.05), Vector3(0.0, 0.0, -0.05), Vector3(0, 0, -1), 34.0)

	# Folded wings: pose the separate wing pivots only for this shot.
	wing_l.rotation_degrees.z = float(wing_l.get_meta("fold_angle_deg"))
	wing_r.rotation_degrees.z = float(wing_r.get_meta("fold_angle_deg"))
	await _shoot("05_wings_folded.png", Vector3(6.0, 3.6, 7.4), Vector3(0.0, 1.75, -0.1), Vector3.UP, 40.0)
	wing_l.rotation_degrees.z = 0.0
	wing_r.rotation_degrees.z = 0.0

	# Animation pose: spin propellers, deflect control surfaces (pose only).
	var prop_nodes := ["Wings/Wing_L/Prop_Wing_L", "Wings/Wing_R/Prop_Wing_R",
		"Propellers/Prop_Rear_L", "Propellers/Prop_Rear_R"]
	for n in prop_nodes:
		car.get_node(n).rotation_degrees.z = 27.0 if String(n).ends_with("L") else 63.0
	car.get_node("Wings/Wing_L/Aileron_L").rotation_degrees.x = 16.0
	car.get_node("Wings/Wing_R/Aileron_R").rotation_degrees.x = -16.0
	car.get_node("TailControls/Elevator_L").rotation_degrees.x = -18.0
	car.get_node("TailControls/Elevator_R").rotation_degrees.x = -18.0
	car.get_node("TailControls/Rudder").rotation_degrees.y = 20.0
	await _shoot("06_controls_pose.png", Vector3(-4.8, 2.2, -6.0), Vector3(0.0, 0.95, -0.15), Vector3.UP, 36.0)

	print("Captured 6 screenshots to " + ProjectSettings.globalize_path(SHOT_DIR))
	quit(0)


func _shoot(file_name: String, position: Vector3, target: Vector3, up: Vector3, fov: float) -> void:
	camera.fov = fov
	camera.look_at_from_position(position, target, up)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(SHOT_DIR + file_name)
	var error := image.save_png(path)
	if error != OK:
		push_error("Could not save " + path + ": " + error_string(error))
	else:
		print("Saved " + path)
