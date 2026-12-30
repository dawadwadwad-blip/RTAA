extends SceneTree
## Focused, matched viewpoints. Run with --headless to validate both chunk sets.
const Loader := preload("res://tools/church_hill_chunk_loader.gd")
var layers := [Loader.new(), Loader.new()]
var targets: Array = []
var index := 0
var version := 1
var camera := Camera3D.new()
var caption := Label.new()
var ground := MeshInstance3D.new()

func _initialize() -> void:
	call_deferred("_start")

func _start() -> void:
	var base := ProjectSettings.globalize_path("res://").path_join("../../data/")
	var edits: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base + "church_hill_camera_edits.json"))
	var specs: Array = JSON.parse_string(FileAccess.get_file_as_string(base + "church_hill_pilot_v3.json")).buildings
	var original_size := specs.size()
	var wide := OS.get_cmdline_user_args().has("--all-sites")
	if wide:
		var batch := base.path_join("../outputs/church-hill-all/")
		edits = JSON.parse_string(FileAccess.get_file_as_string(batch + "pilot_edits.json"))
		specs = JSON.parse_string(FileAccess.get_file_as_string(batch + "bake.json")).buildings
		for i in range(original_size, specs.size()):
			edits[specs[i].id] = {}
			specs[i].expanded = true
	for b in specs:
		if edits.has(b.id): targets.append(b)
	layers[1].manifest_path = "res://assets/church_hill_review_chunks/manifest.json"
	if wide:
		layers[1].manifest_path = "res://assets/church_hill_site_chunks/manifest.json"
	for layer in layers:
		root.add_child(layer)
		var stats: Dictionary = layer.load_chunks()
		print(stats)
		var expected := original_size if layer == layers[0] else specs.size()
		if not stats.ok or stats.collision_shapes != expected or layer.osm_to_chunk.size() != expected:
			quit(1); return
		for chunk in layer.chunk_nodes.values():
			if chunk.get_child_count() != 3:
				quit(1); return
			for lod in chunk.get_children():
				if lod.get_child_count() == 0:
					quit(1); return
	var original: Node = layers[0].get_child(-1)
	var updated: Node = layers[1].get_child(-1)
	for shape in original.get_children():
		var other := updated.get_node_or_null(NodePath(shape.name))
		if other == null or shape.transform != other.transform or shape.shape.size != other.shape.size:
			push_error("Changed collision " + str(shape.name))
			quit(1); return
	if targets.size() != edits.size() or targets.is_empty():
		quit(1); return
	print("Verified collision transforms and sizes, views=", targets.size())
	if DisplayServer.get_name() == "headless":
		camera.free()
		ground.free()
		caption.free()
		quit(0); return
	original.process_mode = Node.PROCESS_MODE_DISABLED
	updated.process_mode = Node.PROCESS_MODE_DISABLED
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	camera.add_child(sun)
	sun.rotation_degrees = Vector3(-30, 35, 0)
	camera.fov = 52
	root.add_child(camera)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#bfd9e5")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.67
	camera.environment = env
	var plane := PlaneMesh.new()
	plane.size = Vector2(160,160)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#827e73")
	ground.material_override = mat
	root.add_child(ground)
	root.add_child(caption)
	caption.position = Vector2(20,20)
	caption.add_theme_font_size_override("font_size",20)
	caption.add_theme_constant_override("outline_size",7)
	_show()
	if OS.get_cmdline_user_args().has("--capture"):
		var out := ProjectSettings.globalize_path("res://../../outputs/church-hill-all/renders/" if wide else "res://../../outputs/church-hill-camera-review/")
		DirAccess.make_dir_recursive_absolute(out)
		for j in range(targets.size()):
			index = j
			for v in [0,1]:
				if v == 0 and targets[j].get("expanded",false): continue
				version = v
				_show()
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				if root.get_texture().get_image().save_png(out.path_join("%s_%d.png" % [targets[j].id,v])) != OK:
					quit(1); return
		quit(0); return
	root.window_input.connect(_input_event)

func _input_event(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_LEFT: index = wrapi(index-1,0,targets.size())
			KEY_RIGHT: index = wrapi(index+1,0,targets.size())
			KEY_SPACE: version = 1-version
			KEY_ESCAPE: quit(); return
			_: return
		_show()

func _show() -> void:
	if targets[index].get("expanded",false): version = 1
	layers[0].visible = version == 0
	layers[1].visible = version == 1
	var b: Dictionary = targets[index]
	var pts: Array = b.pts_xz_world
	var i := int(b.front_edge_idx)
	var a: Array = pts[i]
	var c: Array = pts[(i+1)%pts.size()]
	var center := Vector3((a[0]+c[0])/2,b.ground_y,(a[1]+c[1])/2)
	var normal := Vector3(b.front_normal[0],0,b.front_normal[1])
	ground.position = center
	camera.position = center + normal * clampf(b.front_dist_m+2,11,19) + Vector3.UP*2.8
	camera.look_at(center + Vector3.UP*4.1)
	var title := str(b.label) if b.label else str(b.id)
	caption.text = "%d / %d   %s   |   %s\nLeft / Right   Change building      Space   Compare      Esc   Exit" % [index+1, targets.size(), title, ["Original","Camera review"][version]]
	if b.get("expanded",false):
		caption.text = "%d / %d   %s   |   New study\nLeft / Right   Change building      Esc   Exit" % [index+1, targets.size(), title]
