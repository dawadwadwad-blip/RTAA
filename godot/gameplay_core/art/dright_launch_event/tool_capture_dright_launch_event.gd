extends SceneTree

## Renders 6 GL Compatibility review screenshots of the standalone preview scene
## into res://art/dright_launch_event/screenshots/.
##
##   godot --path godot/gameplay_core --rendering-method gl_compatibility --script res://art/dright_launch_event/tool_capture_dright_launch_event.gd

const PREVIEW_PATH := "res://art/dright_launch_event/dright_launch_event_preview.tscn"
const SHOT_DIR := "res://art/dright_launch_event/screenshots/"
const WIDTH := 1280
const HEIGHT := 800

var camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	root.size = Vector2i(WIDTH, HEIGHT)

	var packed: PackedScene = load(PREVIEW_PATH)
	if packed == null:
		push_error("Failed to load " + PREVIEW_PATH)
		quit(1)
		return
	var preview := packed.instantiate()
	root.add_child(preview)
	camera = preview.get_node("PreviewCamera") as Camera3D
	camera.current = true

	await process_frame
	await process_frame

	await _shoot("01_hero_overview.png", Vector3(8.8, 4.4, 10.6), Vector3(-0.2, 1.7, -1.2), Vector3.UP, 44.0)
	await _shoot("02_arch_and_bottle.png", Vector3(5.6, 2.5, 4.2), Vector3(1.1, 2.2, -2.5), Vector3.UP, 44.0)
	await _shoot("03_press_podium_area.png", Vector3(-1.9, 1.9, 3.8), Vector3(0.0, 1.05, -1.1), Vector3.UP, 38.0)
	await _shoot("04_audience_and_barriers.png", Vector3(7.4, 2.8, 7.6), Vector3(0.2, 0.7, 3.2), Vector3.UP, 42.0)
	await _shoot("05_solar_demo_props.png", Vector3(-1.2, 1.9, 2.1), Vector3(-3.45, 0.95, -1.3), Vector3.UP, 40.0)
	await _shoot("06_top_plan.png", Vector3(0.0, 18.5, 0.8), Vector3(0.0, 0.0, 0.4), Vector3(0, 0, -1), 46.0)
	await _shoot("07_sponsor_banner_closeup.png", Vector3(2.05, 1.30, -1.55), Vector3(2.35, 1.15, -4.45), Vector3.UP, 42.0)

	print("Captured 7 screenshots to " + ProjectSettings.globalize_path(SHOT_DIR))
	quit(0)


func _shoot(file_name: String, pos: Vector3, target: Vector3, up: Vector3, fov: float) -> void:
	camera.fov = fov
	camera.look_at_from_position(pos, target, up)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(SHOT_DIR + file_name)
	var err := image.save_png(path)
	if err != OK:
		push_error("Could not save %s: %s" % [path, error_string(err)])
	else:
		print("Saved " + path)
