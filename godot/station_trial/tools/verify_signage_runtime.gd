extends SceneTree
## Headless runtime integration check: mounts signage in the real city,
## verifies two-mesh batching, chunk streaming and day/night emission.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const OUT := "res://../../reports/signage_pilot/runtime_check.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	if not bool(driver.get("initialized")):
		push_error("FreeDrive did not initialize")
		quit(2)
		return
	var signage: Node = driver.get("signage_runtime")
	if signage == null:
		push_error("signage_runtime missing")
		quit(3)
		return
	var report := {"schema": "rva-signage-runtime-check/1", "pilot": {}}
	# Spawn focus.
	for _f in range(8):
		await process_frame
	report["spawn_state"] = signage.debug_state()
	# Count actual mesh nodes and shared materials in the loaded pilot kit.
	var pilot: Node = signage.loaded["pilot_corridor"].node
	var meshes: Array = []
	for c in pilot.get_children():
		if c is MeshInstance3D:
			meshes.append(c)
	var tri_counts: Array = []
	for m: MeshInstance3D in meshes:
		var arr: Array = m.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		var tri_count: int = int(idx.size() / 3) if idx != null else int(verts.size() / 3)
		tri_counts.append(tri_count)
	report["pilot"]["name"] = str(pilot.name)
	report["pilot"]["mesh_children"] = meshes.size()
	report["pilot"]["mesh_names"] = meshes.map(func(m): return str(m.name))
	report["pilot"]["triangles_per_mesh"] = tri_counts
	report["pilot"]["materials_shared"] = meshes.size() == 2 and meshes[0].material_override == meshes[1].material_override
	report["pilot"]["stats"] = signage.loaded["pilot_corridor"].stats
	# Night factor.
	driver.day_night.set_time(22.5, true)
	for _f in range(4):
		await process_frame
	report["night_factor_after_set"] = signage.debug_state().night_factor
	report["night_emission_energy"] = pilot.face_mat.emission_energy_multiplier
	driver.day_night.set_time(13.5, true)
	for _f in range(4):
		await process_frame
	report["day_factor_after_set"] = signage.debug_state().night_factor
	report["day_emission_energy"] = pilot.face_mat.emission_energy_multiplier
	# Teleport focus far away: chunks must unload; pilot unloads too.
	driver.set_physics_process(false)
	driver.body.global_position = Vector3(2000.0, 30.0, -4000.0)
	for _f in range(8):
		await process_frame
	report["far_state"] = signage.debug_state()
	# Load every chunk at once to verify all build cleanly with two meshes each.
	signage.force_load_all()
	var all_meshes_ok := true
	var all_assemblies := 0
	for id: String in signage.loaded:
		var kit: Node = signage.loaded[id].node
		var mc := 0
		for c in kit.get_children():
			if c is MeshInstance3D:
				mc += 1
		if mc != 2:
			all_meshes_ok = false
		all_assemblies += int(signage.loaded[id].stats.get("total_assemblies", 0))
	report["all_chunks"] = signage.debug_state()
	report["all_chunks_have_two_meshes"] = all_meshes_ok
	report["all_chunks_assemblies"] = all_assemblies
	# Teleport focus into a far expansion chunk and ensure only nearby chunks stay.
	var exp: Dictionary = signage.registry[1]
	var center := Vector3((float(exp.bounds[0]) + float(exp.bounds[2])) * 0.5, 30.0, (float(exp.bounds[1]) + float(exp.bounds[3])) * 0.5)
	driver.body.global_position = center
	for _f in range(8):
		await process_frame
	report["expansion_focus_state"] = signage.debug_state()
	report["expansion_focus_xz"] = [center.x, center.z]
	var f := FileAccess.open(ProjectSettings.globalize_path(OUT), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("RUNTIME_CHECK ", JSON.stringify({
		"spawn_chunks": report.spawn_state.loaded_chunk_count,
		"pilot_meshes": report.pilot.mesh_children,
		"pilot_tris": tri_counts,
		"pilot_stats": report.pilot.stats,
		"night_energy": report.night_emission_energy,
		"day_energy": report.day_emission_energy,
		"far_chunks": report.far_state.loaded_chunk_count,
		"all_chunks": report.all_chunks.loaded_chunk_count,
		"all_chunks_assemblies": all_assemblies,
		"all_meshes_ok": all_meshes_ok,
		"expansion_chunks": report.expansion_focus_state.loaded_chunks,
	}))
	quit(0)
