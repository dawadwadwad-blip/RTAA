extends SceneTree
## Developer-only A/B using the same Godot world, camera, light and exposure.

const SHOTS = {
	"corner": [Vector3(-310, 16.8, -137), Vector3(-282.3, 17.85, -142), 63.0],
	"overview": [Vector3(-348, 107, -58), Vector3(-226, 16, -153), 61.0],
}

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var out := OS.get_environment("RVA_BLOCK_EVIDENCE")
	var glb := OS.get_environment("RVA_BLOCK_GLB")
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(out.path_join("comparison.json")))
	root.size = Vector2i(1280, 800)
	var world := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver := world.get_node("FreeDrive")
	var layers := world.get_node("GISLayers") as Node3D
	for i in range(8):
		await physics_frame
	var start: Vector3 = driver.body.position
	Input.action_press("gas")
	for i in range(120):
		await physics_frame
	Input.action_release("gas")
	driver.set_physics_process(false)
	await RenderingServer.frame_post_draw
	var moved := start.distance_to(driver.body.position)
	if moved < 5.0 or not driver.road_supports(driver.body.position, driver.heading()):
		push_error("Truck failed to advance on supported road")
		quit(1)
		return
	if root.get_texture().get_image().save_png(out.path_join("current-driving.png")) != OK:
		quit(1)
		return
	print("Third-person East Main capture at ", moved, " m from spawn")
	driver.truck.visible = false
	for child in driver.get_children():
		if child is CanvasLayer:
			child.visible = false
	var doc := GLTFDocument.new()
	var data := GLTFState.new()
	if doc.append_from_file(glb, data) != OK:
		quit(1)
		return
	var model := doc.generate_scene(data) as Node3D
	if model == null:
		quit(1)
		return
	world.add_child(model)
	var f: Array = stats.horizontal_fit_a_b_tx_tz
	model.transform = Transform3D(Basis(Vector3(f[0], 0, f[1]), Vector3.UP, Vector3(-f[1], 0, f[0])),
		Vector3(f[2], stats.single_vertical_offset_m, f[3]))
	print("Imported meshes=", model.find_children("*", "MeshInstance3D", true, false).size(),
		" collision shapes=", model.find_children("*", "CollisionShape3D", true, false).size())
	for name: String in SHOTS:
		var shot: Array = SHOTS[name]
		layers.load_now(shot[0])
		driver.camera.fov = shot[2]
		driver.camera.look_at_from_position(shot[0], shot[1])
		for variant: String in ["current", "converter"]:
			layers.visible = variant == "current"
			model.visible = variant == "converter"
			for i in range(20):
				await RenderingServer.frame_post_draw
			var picture := root.get_texture().get_image()
			if picture.save_png(out.path_join(variant + "-" + name + ".png")) != OK:
				quit(1)
				return
	quit()
