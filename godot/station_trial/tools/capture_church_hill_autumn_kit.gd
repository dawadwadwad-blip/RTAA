extends SceneTree
## Render original Godot screenshots of the Church Hill autumn review scene.
## The scene owns its daylight sky, sun, ground and camera; this script only
## poses the camera for each view in RVA_AUTUMN_VIEWS and saves the frames.

const SCENE := "res://assets/church_hill_autumn_kit/church_hill_autumn_review.tscn"
const WIDTH := 1600
const HEIGHT := 900

var world: Node3D


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var views_path := OS.get_environment("RVA_AUTUMN_VIEWS")
	var directory := OS.get_environment("RVA_AUTUMN_CAPTURE")
	if views_path.is_empty() or directory.is_empty():
		push_error("RVA_AUTUMN_VIEWS and RVA_AUTUMN_CAPTURE are required")
		quit(1)
		return
	var text := FileAccess.get_file_as_string(views_path)
	var views: Array = JSON.parse_string(text) if not text.is_empty() else null
	if views == null or views.is_empty():
		push_error("Missing view list " + views_path)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(directory)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(WIDTH, HEIGHT)
	root.msaa_3d = Viewport.MSAA_4X
	world = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(world)
	for layer in world.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	var camera := world.get_node_or_null("ReviewCamera") as Camera3D
	if camera == null:
		push_error("The review scene has no ReviewCamera")
		quit(1)
		return
	camera.current = true
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.05
	camera.far = 2000.0
	var results := []
	for view: Dictionary in views:
		var at := Vector3(view.position[0], view.position[1], view.position[2])
		var target := Vector3(view.target[0], view.target[1], view.target[2])
		camera.look_at_from_position(at, target, Vector3.UP)
		camera.fov = view.fov
		for index in range(16):
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var path: String = directory.path_join(str(view.name) + ".png")
		if image == null or image.save_png(path) != OK:
			push_error("Capture failed for " + path)
			quit(1)
			return
		results.append({"view": view.name, "position": view.position, "target": view.target,
			"fov": view.fov, "resolution": [image.get_width(), image.get_height()],
			"adapter": RenderingServer.get_video_adapter_name(),
			"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			"video_memory_bytes": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)})
		print("Rendered " + path)
	var report := FileAccess.open(directory.path_join("render-report.json"), FileAccess.WRITE)
	report.store_string(JSON.stringify(results, "  "))
	report.close()
	print("PASS: rendered %d Church Hill autumn views." % views.size())
	quit()
