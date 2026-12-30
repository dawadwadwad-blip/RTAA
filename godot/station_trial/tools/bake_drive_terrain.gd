extends SceneTree
## Prepare the same terrain edits used by Free Drive, without changing survey
## tiles for other scenes. Use a rendered window to preserve ImageTextures.
const CACHE := "res://assets/rva_gis/terrain_cache/"
const NETWORK := preload("res://tools/metro_network.gd")
const FREEWAY := preload("res://tools/i95_shockoe_viaduct.gd")
const CAPITOL := preload("res://tools/capitol_lawn.gd")
const LIBBY := preload("res://tools/libby_hill.gd")
const TILES := ["terrain_252_0", "terrain_252_126", "terrain_126_0", "terrain_756_630"]
const SOURCES := ["res://tools/metro_network.gd", "res://tools/i95_shockoe_viaduct.gd",
	"res://tools/capitol_lawn.gd", "res://tools/libby_hill.gd",
	"res://../../data/metro_drive.json"]

func _initialize() -> void:
	bake.call_deferred()

func bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Terrain textures require the compatibility renderer")
		quit(1)
		return
	var state := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).get_state()
	var cells: Array = []
	for i in state.get_node_count():
		if state.get_node_name(i) == &"GISLayers":
			for j in state.get_node_property_count(i):
				if state.get_node_property_name(i,j) == &"cells":
					cells = state.get_node_property_value(i,j)
	var road := FREEWAY.new()
	NETWORK.load_network()
	for way in NETWORK.ways:
		road._index_road(way)
	# Keep the freeway cut off every ground-level street corridor in the circle build.
	var freeway_ways := [572934557,1539455043,1539455044,601107603,601103323,601107599,175298408,45088311]
	var input_path := "res://../../outputs/street-completion/circle/validation-inputs.json"
	var config_path := "res://../../data/richmond_free_drive_circle.json"
	if FileAccess.file_exists(input_path) and FileAccess.file_exists(config_path):
		var inputs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(input_path))
		var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(config_path))
		var sidewalk := float(config.get("sidewalk_width_m", 1.8))
		var protect: Array = []
		for edge in inputs.get("edges", []):
			if bool(edge.get("bridge", false)):
				continue
			var id := str(edge.get("id", ""))
			var parts := id.split("/")
			if parts.size() >= 3 and parts[1] == "way" and int(parts[2]) in freeway_ways:
				continue
			var a: Array = edge["a"]
			var b: Array = edge["b"]
			protect.append([Vector2(float(a[0]),float(a[1])), Vector2(float(b[0]),float(b[1])),
				float(edge["width_m"]) * 0.5 + sidewalk + 0.6])
		road.index_ground_protection(protect)
		print("FREEWAY_PROTECT ", protect.size())
	else:
		push_error("Missing street inputs for freeway ground-street protection")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	var manifest := {"sources":{}, "cells":{}}
	for source in SOURCES:
		manifest.sources[source] = FileAccess.get_md5(source)
	for entry in cells:
		var path: String = entry.path
		var key := path.get_file().get_basename()
		if key not in TILES:
			continue
		var layer := (load(path) as PackedScene).instantiate() as Node3D
		root.add_child(layer)
		var ground := layer.get_node("Ground") as MeshInstance3D
		var original := ground.mesh
		road._replace_preview(path,layer)
		if original != ground.mesh:
			layer.set_meta("freeway_cut_applied",true)
		CAPITOL._surface(path, layer)
		if key == "terrain_756_630":
			LIBBY._lawn(ground)
		for part in layer.find_children("*","",true,false):
			part.owner = layer
		layer.scene_file_path = ""
		var target := CACHE + key + ".scn"
		var scene := PackedScene.new()
		if scene.pack(layer) != OK or ResourceSaver.save(scene,target) != OK:
			push_error("Failed to save " + target)
			quit(1)
			return
		var check := (ResourceLoader.load(target,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
		var expected := geometry(layer)
		print("TERRAIN ",key," ", expected)
		if geometry(check) != expected or expected.faces == 0:
			push_error("Terrain verification failed " + key)
			quit(1)
			return
		manifest.sources[path] = FileAccess.get_md5(path)
		manifest.cells[path] = target
		check.free()
		layer.free()
	road.free()
	if manifest.cells.size() != TILES.size():
		push_error("Missing terrain tiles")
		quit(1)
		return
	var file := FileAccess.open(CACHE+"manifest.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest,"  ")+"\n")
	file.close()
	quit()

func geometry(layer: Node) -> Dictionary:
	var ground := layer.get_node("Ground") as MeshInstance3D
	var shape := layer.get_node("TerrainCollision").get_child(0) as CollisionShape3D
	var faces := (shape.shape as ConcavePolygonShape3D).get_faces()
	var result := {"cut":layer.get_meta("freeway_cut_applied",false),
		"vertices":hash(ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]),
		"faces":faces.size(), "collision":hash(faces)}
	for part in ground.get_children():
		if part is MeshInstance3D:
			result[part.name] = hash(part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	return result
