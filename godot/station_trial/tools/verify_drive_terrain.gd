extends SceneTree
## Exercise both loader paths. Compare the actual vertex, index and contact
## arrays after all terrain callbacks, including a second load after eviction.
const Stream := preload("res://tools/gis_pilot_stream.gd")
const Network := preload("res://tools/metro_network.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var stream := Stream.new()
	root.add_child(stream)
	stream.set_process(false)
	var cache := stream._validated_cache(Stream.TERRAIN_MANIFEST)
	if cache.size() != 4:
		fail("Missing or stale terrain cache. Run bake_drive_terrain.gd first.")
		return
	var road := preload("res://tools/i95_shockoe_viaduct.gd").new()
	Network.load_network()
	for way in Network.ways:
		road._index_road(way)
	stream.cell_ready.connect(road._replace_preview)
	stream.cell_ready.connect(preload("res://tools/capitol_lawn.gd")._surface)
	preload("res://tools/libby_hill.gd").install(stream)
	for path: String in cache:
		stream.cells.append({"path":path,"kind":"terrain","bounds":Rect2(-10,-10,20,20)})
	var reference := {}
	for pass_index in 3:
		if pass_index == 1:
			stream._baked = cache.duplicate()
		stream.load_now(Vector3.ZERO)
		for path: String in cache:
			var layer := stream.resident_layer(path)
			var target: String = path if pass_index == 0 else cache[path]
			if layer == null or layer.scene_file_path != target:
				fail("Wrong terrain source for " + path)
				return
			var data := snapshot(layer)
			if pass_index == 0:
				reference[path] = data
			elif data != reference[path]:
				fail("Terrain changed for " + path)
				return
			elif path.get_file().begins_with("terrain_252_") and not layer.get_meta("freeway_cut_applied",false):
				fail("Missing freeway cut marker for " + path)
				return
		stream.load_now(Vector3(2000,0,2000))
		await process_frame
		if not stream.loaded_paths().is_empty():
			fail("Terrain was not evicted")
			return
		print("PASS: terrain load, comparison and eviction ",pass_index)
	stream.free()
	road.free()
	quit()

func snapshot(layer: Node) -> Dictionary:
	var ground := layer.get_node("Ground") as MeshInstance3D
	var shape := layer.get_node("TerrainCollision").get_child(0) as CollisionShape3D
	var data := {"faces":(shape.shape as ConcavePolygonShape3D).get_faces(),
		"shape_transform":shape.global_transform}
	for part in [ground] + ground.get_children():
		if part is MeshInstance3D:
			var arrays: Array = part.mesh.surface_get_arrays(0)
			data[part.name] = [part.global_transform, arrays[Mesh.ARRAY_VERTEX],
				arrays[Mesh.ARRAY_INDEX], arrays[Mesh.ARRAY_TEX_UV]]
	return data

func fail(message: String) -> void:
	push_error(message)
	quit(1)
