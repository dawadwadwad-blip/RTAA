extends SceneTree
## Export road collision triangles from the cooked Godot road chunk scenes.
## Used by tools/road_network_validate.py for real-map validation.

const DEFAULT_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"


func _init() -> void:
	var output := OS.get_environment("RVA_ROAD_COLLISION_OUTPUT")
	if output.is_empty():
		push_error("RVA_ROAD_COLLISION_OUTPUT is required.")
		quit(1)
		return
	var scene_path := OS.get_environment("RVA_ROAD_COLLISION_SCENE")
	if scene_path.is_empty():
		scene_path = DEFAULT_SCENE
	var scenes := _scene_paths(scene_path)
	if scenes.is_empty():
		push_error("No road chunk scenes found in " + scene_path)
		quit(1)
		return
	var out := FileAccess.open(output, FileAccess.WRITE)
	if out == null:
		push_error("Cannot write road collision audit: " + output)
		quit(1)
		return
	out.store_string('{"schema":"rva-road-collision-audit/1","unit":"mm","scene":' + JSON.stringify(scene_path) + ',"chunks":[')
	var first := true
	var total_road := 0
	var total_walk := 0
	for path: String in scenes:
		var record := _inspect(path)
		total_road += int(record.get("road_faces", 0))
		total_walk += int(record.get("walk_faces", 0))
		if not first:
			out.store_string(",")
		first = false
		out.store_string(JSON.stringify(record))
	out.store_string("]}")
	out.close()
	print("PASS: ", scenes.size(), " road chunk scenes exported; road collision triangles=", total_road, "; walk collision triangles=", total_walk)
	quit(0)


func _scene_paths(scene_path: String) -> Array[String]:
	var text := FileAccess.get_file_as_string(scene_path)
	var re := RegEx.new()
	re.compile('res://assets/rva_gis/pilot/[^"\\s]+\\.scn')
	var found := {}
	for match: RegExMatch in re.search_all(text):
		var path := match.get_string()
		var name := path.get_file()
		if name.begins_with("free_drive_") or name.begins_with("EastMain_"):
			found[path] = true
	var result: Array[String] = []
	result.assign(found.keys())
	result.sort()
	return result


func _inspect(path: String) -> Dictionary:
	var record := {
		"id": path.get_file().get_basename(),
		"path": path,
		"loaded": false,
		"road": [],
		"road_faces": 0,
		"walk_faces": 0,
		"materials": [],
	}
	var packed := load(path) as PackedScene
	if packed == null:
		record["error"] = "load_failed"
		return record
	record["loaded"] = true
	var root := packed.instantiate()
	var road: Array = []
	var stats := {"walk_faces": 0}
	var materials: Array = []
	_collect(root, road, stats, materials)
	record["road"] = road
	record["road_faces"] = road.size() / 9
	record["walk_faces"] = int(stats["walk_faces"])
	record["materials"] = materials
	root.free()
	return record


func _collect(node: Node, road: Array, stats: Dictionary, materials: Array) -> void:
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			for index: int in range(mesh.get_surface_count()):
				var material := mesh.surface_get_material(index)
				if material != null:
					var name := material.resource_name
					if not name.is_empty() and not materials.has(name):
						materials.append(name)
	if node is StaticBody3D:
		var body := node as StaticBody3D
		var road_body := body.name == "EastMainRoad" or (body.collision_layer & 2) != 0
		var walk_body := body.name == "PedestrianPavement" or (body.collision_layer & 8) != 0
		for child: Node in body.get_children():
			if child is CollisionShape3D:
				var shape := (child as CollisionShape3D).shape
				if shape is ConcavePolygonShape3D:
					var faces := (shape as ConcavePolygonShape3D).get_faces()
					if road_body:
						_append_faces(road, faces)
					if walk_body:
						stats["walk_faces"] = int(stats["walk_faces"]) + faces.size() / 3
	for child: Node in node.get_children():
		_collect(child, road, stats, materials)


func _append_faces(target: Array, faces: PackedVector3Array) -> void:
	var index := 0
	while index + 2 < faces.size():
		for offset: int in range(3):
			var point := faces[index + offset]
			target.append(roundi(point.x * 1000.0))
			target.append(roundi(point.y * 1000.0))
			target.append(roundi(point.z * 1000.0))
		index += 3
