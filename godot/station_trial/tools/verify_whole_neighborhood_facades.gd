extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var folder := OS.get_environment("RVA_FACADE_TILE_OUTPUT")
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	if not manifest is Dictionary or manifest.get("schema") != "rva-facade-tiles/1":
		fail("Invalid façade tile manifest")
		return
	var checked := 0
	var triangles := 0
	var bytes := 0
	var report := {"schema":"rva-neighborhood-facade-godot-import/1","snapshot":manifest.snapshot,
		"status":"passed","tiles":[],"total_triangles":0,"total_bytes":0}
	for tile: Dictionary in manifest.tiles:
		var path: String = ProjectSettings.globalize_path(tile.asset) if str(tile.asset).begins_with("res://") else folder.path_join(tile.asset)
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or FileAccess.get_sha256(path) != tile.sha256:
			fail("Missing or mismatched tile checksum: " + str(tile.id))
			return
		bytes += file.get_length()
		file.close()
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		if document.append_from_file(path, state) != OK:
			fail("Godot could not import " + str(tile.id))
			return
		var scene := document.generate_scene(state) as Node3D
		if scene == null:
			fail("Empty imported scene " + str(tile.id))
			return
		var meshes := scene.find_children("*", "MeshInstance3D", true, false)
		if meshes.size() != 1 or not scene.find_children("*", "CollisionObject3D", true, false).is_empty():
			scene.free()
			fail("Tile is not a single collision-free render mesh: " + str(tile.id))
			return
		var instance := meshes[0] as MeshInstance3D
		var mesh := instance.mesh as ArrayMesh
		if mesh == null or mesh.get_surface_count() != 1:
			scene.free()
			fail("Unexpected surface layout " + str(tile.id))
			return
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		if vertices.is_empty() or colors.size() != vertices.size() or uv.size() != vertices.size():
			scene.free()
			fail("Missing vertex color or sketch material coordinates " + str(tile.id))
			return
		var box := instance.transform * mesh.get_aabb()
		var bounds: Array = tile.bounds_xz
		if box.position.x < float(bounds[0]) - 0.5 or box.position.z < float(bounds[1]) - 0.5 \
				or box.end.x > float(bounds[2]) + 0.5 or box.end.z > float(bounds[3]) + 0.5:
			scene.free()
			fail("Imported bounds exceed geographic tile bounds " + str(tile.id))
			return
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += int(indices.size() / 3) if not indices.is_empty() else int(vertices.size() / 3)
		report.tiles.append({"id":tile.id,"vertices":vertices.size(),"triangles":
			int(indices.size() / 3) if not indices.is_empty() else int(vertices.size() / 3)})
		checked += 1
		scene.free()
	report.total_triangles = triangles
	report.total_bytes = bytes
	report.tiles_checked = checked
	var destination := folder.path_join("godot-import-report.json")
	var out := FileAccess.open(destination, FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "\t") + "\n")
	out.close()
	print("PASS: Godot 4.7.2 imported ", checked, " façade tiles (", triangles,
		" triangles, ", bytes, " bytes). Report: ", destination)
	quit()

func fail(message: String) -> void:
	var folder := OS.get_environment("RVA_FACADE_TILE_OUTPUT")
	var output := FileAccess.open(folder.path_join("godot-import-report.json"), FileAccess.WRITE)
	if output != null:
		output.store_string(JSON.stringify({"schema":"rva-neighborhood-facade-godot-import/1",
			"status":"failed","error":message}, "\t") + "\n")
		output.close()
	push_error(message)
	quit(1)
