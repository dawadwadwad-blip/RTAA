extends Node3D
## Stream baked façade layers and preserve authored landmark replacements.
const HitchProbe := preload("res://tools/hitch_probe.gd")
const ASSET := "res://assets/church_hill_facades/facades.tscn"
const STREAM := preload("res://tools/gis_pilot_stream.gd")
const HUD_STYLE := preload("res://hud_style.gd")
const North22Studio := preload("res://tools/north22_studio.gd")
const LABELS := ["A · Existing baseline", "B · Photographic + fallback", "C · Hybrid experiment", "D · Photo-informed templates"]
var mode := 0
var visual: Node3D
var label: Label
var driver: Node
var streams := []
var focus_timer := 0.0
var label_until := 0
var shell_meshes := {}
var site: RefCounted
var site_shells := PackedStringArray()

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
	var probe_started := Time.get_ticks_usec()
	var landmark: Dictionary = driver.get_parent().get_meta("north22_studio", {})
	if not landmark.is_empty():
		site = North22Studio.new(landmark.outlines)
		site_shells = landmark.shells
	driver.survey_stream.cell_ready.connect(_apply_shell)
	for path: String in site_shells:
		var layer: Node = driver.survey_stream.resident_layer(path)
		if layer != null:
			_apply_shell(path, layer)
	if not ResourceLoader.exists(ASSET):
		HitchProbe.mark("facade.ready", probe_started)
		return
	var asset_started := Time.get_ticks_usec()
	visual = (load(ASSET) as PackedScene).instantiate()
	add_child(visual)
	HitchProbe.mark("facade.asset_instantiate", asset_started)
	probe_started = Time.get_ticks_usec()
	for entry: Dictionary in visual.get_meta("short_roof_meshes",[]):
		if not shell_meshes.has(entry.cell):
			shell_meshes[entry.cell] = []
		shell_meshes[entry.cell].append(entry)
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
		if site != null:
			stream.cell_ready.connect(site.hide_facade_overlays)
		for entry: Dictionary in visual.get_meta("facade_chunks",[]):
			if entry.variant == variant.name:
				stream.cells.append(entry)
		variant.add_child(stream)
		streams.append(stream)
	var canvas := CanvasLayer.new()
	canvas.layer = 2
	add_child(canvas)
	# Contextual F6 confirmation only: hidden until the key is pressed so the
	# top-left view stays clear during play.
	label = HUD_STYLE.label("", HUD_STYLE.body(), 13, HUD_STYLE.CREAM_SOFT)
	label.add_theme_stylebox_override("normal",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL, HUD_STYLE.AMBER, 3, 0, 0, 0, 11, 12, 5, 6))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	label.offset_left = 18.0
	label.offset_right = 470.0
	label.offset_top = -88.0
	label.offset_bottom = -52.0
	label.visible = false
	set_mode(0 if requested == "procedural" else 2 if requested == "hybrid" else 3 if requested == "openfacades" else 1)
	HitchProbe.mark("facade.ready_setup", probe_started)

func set_mode(value: int, announce := false) -> void:
	var probe_started := Time.get_ticks_usec()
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
	HitchProbe.mark("facade.set_mode", probe_started)
	label.text = "F6  Façades · " + LABELS[mode] + "\nPhoto sources · HKocen / RichmondVA via Mapillary · CC BY-SA 4.0"
	if announce and label != null:
		label_until = Time.get_ticks_msec() + 4200
		label.visible = true
		label.modulate.a = 1.0

func _apply_shell(path: String, layer: Node) -> void:
	var probe_started := Time.get_ticks_usec()
	var entries: Array = shell_meshes.get(path,[])
	if entries.is_empty():
		var file := path.get_file()
		for key: String in shell_meshes:
			if key.get_file() == file:
				entries = shell_meshes[key]
				break
	for entry: Dictionary in entries:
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
	if site != null and path in site_shells:
		site.hide_source_shell(layer)
	elif site != null:
		var file := path.get_file()
		for shell_path: String in site_shells:
			if shell_path.get_file() == file:
				site.hide_source_shell(layer)
				break
	HitchProbe.mark("cb.facade_apply_shell", probe_started)


func set_focus(at: Vector3) -> void:
	for stream in streams:
		if stream.get_parent().visible:
			stream.load_now(at)

func _process(delta: float) -> void:
	if label != null and label_until > 0:
		var remaining := label_until - Time.get_ticks_msec()
		if remaining <= 0:
			label_until = 0
			label.visible = false
		else:
			label.visible = true
			label.modulate.a = clampf(remaining / 650.0, 0.0, 1.0)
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
		set_mode(mode + 1, true)
		get_viewport().set_input_as_handled()
