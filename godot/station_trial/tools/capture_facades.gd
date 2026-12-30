extends SceneTree
## Repeatable real-scene viewpoints. No save/profile writes outside isolated APPDATA.
var world: Node3D

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("RVA_FACADE_VIEWS")))
	var directory := OS.get_environment("RVA_FACADE_CAPTURE")
	DirAccess.make_dir_recursive_absolute(directory)
	var source := OS.get_environment("RVA_FACADE_SCENE")
	if source.is_empty():
		source = "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
	world = (load(source) as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for item in world.find_children("*", "CanvasLayer", true, false):
		item.hide()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	camera.far = 1500
	var results := []
	var sun: DirectionalLight3D = driver.sun
	var original_light := sun.global_basis
	for view: Dictionary in views:
		sun.global_basis = original_light
		if view.has("light_from"):
			var direction := Vector3(view.light_from[0],view.light_from[1],view.light_from[2])
			sun.global_basis = Basis.looking_at(-direction.normalized(),Vector3.UP)
		var at := Vector3(view.position[0], view.position[1], view.position[2])
		var layers: Node = world.get_node("GISLayers")
		layers.load_now(at)
		var hidden: Array[Node3D] = []
		var tinted := {}
		for entry: Dictionary in layers.cells:
			if entry.kind == view.get("hide_gis_kind", ""):
				var layer := layers.resident_layer(entry.path) as Node3D
				if layer != null and layer.visible:
					layer.hide()
					hidden.append(layer)
			if entry.kind == "terrain" and view.has("terrain_albedo_tint"):
				var layer: Node = layers.resident_layer(entry.path)
				var ground := layer.get_node_or_null("Ground") as MeshInstance3D if layer != null else null
				# A reference tint temporarily replaces the runtime survey finish.
				if ground != null and ground.mesh != null and ground.mesh.surface_get_material(0) is StandardMaterial3D:
					var material := ground.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
					material.albedo_color = Color(view.terrain_albedo_tint)
					tinted[ground] = ground.material_override
					ground.material_override = material
		if view.has("facade_mode"):
			var mode: Variant = view.facade_mode
			if driver.facades == null or typeof(mode) not in [TYPE_INT, TYPE_FLOAT] or not (float(mode) in [0.0, 1.0, 2.0, 3.0]):
				push_error("Invalid facade mode for view " + str(view.name) + " (" + str(mode) + ", facade layer: " + str(driver.facades != null) + ")")
				quit(1)
				return
			if driver.facades.mode != int(mode):
				driver.facades.set_mode(int(mode))
		if driver.facades != null:
			driver.facades.set_focus(at)
		var trial := Node3D.new()
		world.add_child(trial)
		for panel: Dictionary in view.get("trial_panels", []):
			var cube := BoxMesh.new()
			cube.size = Vector3(panel.size[0],panel.size[1],panel.size[2])
			var finish := StandardMaterial3D.new()
			finish.albedo_color = Color(panel.color)
			cube.material = finish
			var instance := MeshInstance3D.new()
			instance.mesh = cube
			trial.add_child(instance)
			instance.rotation.y = panel.yaw
			instance.position = Vector3(panel.center[0],panel.center[1],panel.center[2])
		camera.global_position = at
		camera.look_at(Vector3(view.target[0], view.target[1], view.target[2]))
		camera.fov = view.get("fov", 67)
		camera.keep_aspect = Camera3D.KEEP_WIDTH if view.get("horizontal_fov",false) else Camera3D.KEEP_HEIGHT
		for i in range(8):
			await process_frame
		var timings := []
		if OS.get_environment("RVA_FACADE_BENCHMARK") == "1":
			for i in range(60):
				await process_frame
			var previous := Time.get_ticks_usec()
			for i in range(120):
				await process_frame
				var now := Time.get_ticks_usec()
				timings.append((now-previous)/1000.0)
				previous = now
		await RenderingServer.frame_post_draw
		var file: String = directory.path_join(view.name + ".png")
		if root.get_texture().get_image().save_png(file) != OK:
			push_error("Facade capture failed")
			quit(1)
			return
		trial.free()
		for layer in hidden:
			if is_instance_valid(layer):
				layer.show()
		for ground: MeshInstance3D in tinted:
			if is_instance_valid(ground):
				ground.material_override = tinted[ground]
		var elapsed := 0.0
		for value: float in timings:
			elapsed += value
		timings.sort()
		results.append({"view":view.name,"position":view.position,"target":view.target,
			"light_from":view.get("light_from",null),
			"short_stationary_fps":120000.0/elapsed if elapsed > 0 else null,
			"frame_p95_ms":timings[113] if timings.size()==120 else null,
			"adapter":RenderingServer.get_video_adapter_name(),
			"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			"video_memory_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)})
	var report := FileAccess.open(directory.path_join("render-report.json"), FileAccess.WRITE)
	report.store_string(JSON.stringify(results,"  "))
	print("PASS: Captured ", views.size(), " Church Hill facade viewpoints.")
	quit()
