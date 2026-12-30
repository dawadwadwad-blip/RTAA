extends SceneTree
## Freeze just the existing static geometry. Do not start the campaign,
## apply laptop settings or serialize transient driver / pedestrian state.
const CACHE := "res://assets/rva_gis/hill_cache/"
const CELLS := ["ep000_nm001", "ep000_np000", "ep000_np001"]
const BUILDERS := ["station_hill", "libby_hill", "libby_vista", "jefferson_crest",
	"jefferson_avenue", "broad_terrace", "grace_crossing", "franklin_approach",
	"princess_anne_corner", "richmond_street_details", "facade_joinery", "libby_planting"]
const PROP_SCENES := ["bench_slatted", "lantern_iron", "tree_street_mature_ochre"]

func _initialize() -> void:
	bake.call_deferred()

func bake() -> void:
	var scene := load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene
	# Godot's dummy renderer drops MultiMesh instance transforms on save.
	if DisplayServer.get_name() == "headless":
		push_error("Bake with the compatibility renderer to preserve tree crowns.")
		quit(1)
		return
	var state := scene.get_state()
	var cells: Array = []
	for i in state.get_node_count():
		if state.get_node_name(i) == &"GISLayers":
			for j in state.get_node_property_count(i):
				if state.get_node_property_name(i,j) == &"cells":
					cells = state.get_node_property_value(i,j)
	var stream := preload("res://tools/gis_pilot_stream.gd").new()
	root.add_child(stream)
	stream.set_process(false)
	preload("res://tools/station_hill.gd").install(stream)
	preload("res://tools/libby_hill.gd").install(stream)
	preload("res://tools/jefferson_crest.gd").install(stream)
	preload("res://tools/jefferson_avenue.gd").attach(stream)
	preload("res://tools/broad_terrace.gd").install(stream)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	var manifest := {"sources":{}, "cells":{}}
	for tool in BUILDERS:
		var source := "res://tools/%s.gd" % tool
		manifest.sources[source] = FileAccess.get_md5(source)
	for prop in PROP_SCENES:
		var source := "res://assets/church_hill_autumn_kit/%s.tscn" % prop
		manifest.sources[source] = FileAccess.get_md5(source)
	for entry in cells:
		var path: String = entry.path
		var key := path.get_file().get_basename().trim_prefix("buildings_rva_church_hill_")
		if key not in CELLS:
			continue
		var layer := (load(path) as PackedScene).instantiate() as Node3D
		stream.add_child(layer)
		stream.cell_ready.emit(path, layer)
		await process_frame
		for child in layer.find_children("*", "", true, false):
			child.scene_file_path = ""
			child.owner = layer
		layer.scene_file_path = ""
		var target := CACHE + key + ".scn"
		var packed := PackedScene.new()
		if packed.pack(layer) != OK or ResourceSaver.save(packed, target) != OK:
			push_error("Failed to save " + target)
			quit(1)
			return
		var check := (ResourceLoader.load(target,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
		var counts := _counts(layer)
		print("BAKED ", key, " ", counts)
		if counts != _counts(check) or counts.meshes == 0:
			push_error("Geometry mismatch in " + target)
			quit(1)
			return
		manifest.cells[path] = target
		manifest.sources[path] = FileAccess.get_md5(path)
		check.free()
		layer.free()
	stream.free()
	if manifest.cells.size() != CELLS.size():
		push_error("Expected three Church Hill source cells")
		quit(1)
		return
	var file := FileAccess.open(CACHE + "manifest.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest,"  ") + "\n")
	file.close()
	quit()

func _counts(layer: Node) -> Dictionary:
	var counts := {"nodes":0, "meshes":0, "vertices":0, "shapes":0, "instances":0, "buffers":[]}
	for node in layer.find_children("*","",true,false):
		counts.nodes += 1
		if node is MeshInstance3D and node.mesh:
			counts.meshes += 1
			if node.mesh is ArrayMesh:
				for i in node.mesh.get_surface_count():
					counts.vertices += node.mesh.surface_get_array_len(i)
		if node is MultiMeshInstance3D and node.multimesh:
			counts.instances += node.multimesh.instance_count
			counts.buffers.append(hash(node.multimesh.buffer))
		if node is CollisionShape3D and node.shape:
			counts.shapes += 1
	return counts
