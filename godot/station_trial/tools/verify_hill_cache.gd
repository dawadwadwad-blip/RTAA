extends SceneTree
## Headless round trip through the real cell loader, without starting a save.
## The rendered bake separately checks the GPU instance buffers.
const Stream := preload("res://tools/gis_pilot_stream.gd")
const REQUIRED := {
	"ep000_nm001": ["StationHillCanopy", "LibbyHill", "BroadTerrace"],
	"ep000_np000": ["JeffersonAvenue", "JeffersonCrest"],
	"ep000_np001": ["JeffersonCrest"],
}

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var stream := Stream.new()
	root.add_child(stream)
	stream.set_process(false)
	stream._baked = stream._validated_cache()
	if stream._baked.size() != REQUIRED.size():
		fail("Missing or stale Church Hill cache. Run bake_hill_cells.gd with GL Compatibility.")
		return
	preload("res://tools/station_hill.gd").install(stream)
	preload("res://tools/libby_hill.gd").install(stream)
	preload("res://tools/jefferson_crest.gd").install(stream)
	preload("res://tools/jefferson_avenue.gd").attach(stream)
	preload("res://tools/broad_terrace.gd").install(stream)
	# Put the three independent sections together so a single focus change
	# exercises all callbacks and a second one evicts everything.
	for path: String in stream._baked:
		stream.cells.append({"kind":"buildings", "path":path, "bounds":Rect2(-10,-10,20,20)})
	for pass_index in 2:
		stream.load_now(Vector3.ZERO)
		for path: String in stream._baked:
			var layer := stream.resident_layer(path)
			var key := path.get_file().get_basename().trim_prefix("buildings_rva_church_hill_")
			if layer == null or not REQUIRED.has(key) or layer.scene_file_path != stream._baked[path]:
				fail("Did not load the prepared scene under the source ID " + path)
				return
			for group in REQUIRED[key]:
				if layer.find_children(group+"*", "Node3D", false, false).size() != 1:
					fail("Missing or repeated " + group + " in " + key)
					return
			if key == "ep000_np000":
				var instances := 0
				for part in layer.get_node("JeffersonAvenue/JeffersonMaples").find_children("*","MultiMeshInstance3D",true,false):
					instances += part.multimesh.instance_count
				if instances != 1428:
					fail("Jefferson Avenue foliage count changed")
					return
		stream.load_now(Vector3(2000,0,2000))
		await process_frame
		if not stream.loaded_paths().is_empty():
			fail("Distant layers remained resident")
			return
		print("PASS: Church Hill load and eviction ", pass_index + 1)
	stream.free()
	quit()

func fail(message: String) -> void:
	push_error(message)
	quit(1)
