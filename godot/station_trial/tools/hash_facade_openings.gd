extends SceneTree
## Compare actual baked mesh buffers and transforms across an interrupted rebuild.
func _initialize() -> void:
	var profiles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("RVA_RETRY_PROFILES")))
	var inventory: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/church_hill_facades/manifest.json"))
	var baker = preload("res://tools/facade_openings.gd")
	if not baker.validate(profiles, inventory.buildings):
		quit(1)
		return
	var signatures := {}
	for building: Dictionary in inventory.buildings:
		var holder := Node3D.new()
		baker.bake(building,holder,profiles)
		for frame in holder.get_children():
			var context := HashingContext.new()
			context.start(HashingContext.HASH_SHA256)
			context.update(var_to_bytes(frame.transform))
			for instance in frame.get_children():
				var mesh: Mesh = instance.mesh
				for index in range(mesh.get_surface_count()):
					context.update(var_to_bytes(mesh.surface_get_arrays(index)))
					context.update(var_to_bytes(mesh.surface_get_material(index).albedo_color))
			signatures[frame.get_meta("opening_profile").wall_id] = context.finish().hex_encode()
		holder.free()
	var report := FileAccess.open(OS.get_environment("RVA_RETRY_MESH_HASHES"), FileAccess.WRITE)
	report.store_string(JSON.stringify(signatures,"  "))
	quit()
