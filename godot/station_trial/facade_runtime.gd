extends Node3D
## Optional baked visual layer. No network, GIS, Python, model, or collision work.
const ASSET := "res://assets/church_hill_facades/facades.tscn"
const STREAM := preload("res://tools/gis_pilot_stream.gd")
const LABELS := ["A · Existing baseline", "B · Photographic + fallback", "C · Hybrid experiment", "D · Photo-informed templates"]
var mode := 0
var visual: Node3D
var label: Label
var driver: Node
var streams := []
var focus_timer := 0.0
var shell_meshes := {}

static func variant_active(name: String, selected: int) -> bool:
	match name:
		"Photographic": return selected in [1,2]
		"PhotoTrial": return selected == 1
		"Fallback": return selected > 0
		"OriginalHeight": return selected in [1,3]
		"Hybrid": return selected == 2
		"OpenFACADES": return selected == 3
	return false

func _ready() -> void:
	if not ResourceLoader.exists(ASSET):
		return
	visual = (load(ASSET) as PackedScene).instantiate()
	add_child(visual)
	for entry: Dictionary in visual.get_meta("short_roof_meshes",[]):
		if not shell_meshes.has(entry.cell):
			shell_meshes[entry.cell] = []
		shell_meshes[entry.cell].append(entry)
	if not shell_meshes.is_empty():
		driver.survey_stream.cell_ready.connect(_apply_shell)
	var requested := OS.get_environment("RVA_FACADE_MODE")
	if requested.is_empty():
		requested = "procedural"
	mode = 0 if requested == "procedural" else 2 if requested == "hybrid" else 3 if requested == "openfacades" else 1
	for variant in visual.get_children():
		var stream := STREAM.new()
		stream.load_radius_m = 220
		stream.unload_margin_m = 80
		var active := variant_active(variant.name,mode)
		stream.preview_focus = driver.body.global_position if active else Vector3(1e8,0,1e8)
		for entry: Dictionary in visual.get_meta("facade_chunks",[]):
			if entry.variant == variant.name:
				stream.cells.append(entry)
		variant.add_child(stream)
		streams.append(stream)
	var canvas := CanvasLayer.new()
	canvas.layer = 2
	add_child(canvas)
	label = Label.new()
	label.position = Vector2(24, 270)
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_outline_color", Color("102126"))
	label.add_theme_constant_override("outline_size", 5)
	canvas.add_child(label)
	set_mode(0 if requested == "procedural" else 2 if requested == "hybrid" else 3 if requested == "openfacades" else 1)

func set_mode(value: int) -> void:
	mode = value % LABELS.size()
	if visual == null:
		return
	for variant: Node3D in visual.get_children():
		variant.visible = variant_active(variant.name,mode)
	for stream in streams:
		stream.process_mode = Node.PROCESS_MODE_INHERIT if stream.get_parent().visible else Node.PROCESS_MODE_DISABLED
	for path: String in shell_meshes:
		var layer: Node = driver.survey_stream.resident_layer(path)
		if layer != null:
			_apply_shell(path,layer)
	set_focus(driver.walker.global_position if driver.on_foot else driver.body.global_position)
	label.text = "F6  Façades · " + LABELS[mode] + "\nPhoto sources · HKocen / RichmondVA via Mapillary · CC BY-SA 4.0"

func _apply_shell(path: String, layer: Node) -> void:
	for entry: Dictionary in shell_meshes.get(path,[]):
		var node := layer.get_node_or_null(NodePath(entry.node)) as MeshInstance3D
		if node == null:
			push_error("Missing baked visual shell anchor "+entry.node)
			continue
		if mode == 2 and not node.has_meta("prior_visual_mesh"):
			var replacement := load(entry.mesh) as ArrayMesh if not entry.mesh.is_empty() else null
			if replacement == null and not entry.mesh.is_empty():
				push_error("Cannot load baked visual shell "+entry.mesh)
				continue
			node.set_meta("prior_visual_mesh",node.mesh)
			node.mesh = replacement
		elif mode != 2 and node.has_meta("prior_visual_mesh"):
			node.mesh = node.get_meta("prior_visual_mesh")
			node.remove_meta("prior_visual_mesh")


func set_focus(at: Vector3) -> void:
	for stream in streams:
		if stream.get_parent().visible:
			stream.load_now(at)

func _process(delta: float) -> void:
	if visual == null:
		return
	focus_timer -= delta
	if focus_timer <= 0:
		focus_timer = 0.3
		var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
		for stream in streams:
			if stream.get_parent().visible:
				stream.set_focus(at)

func _unhandled_key_input(event: InputEvent) -> void:
	if visual == null or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_F6 and not driver.story.opened and not driver.tour.map.is_open:
		set_mode(mode + 1)
		get_viewport().set_input_as_handled()
