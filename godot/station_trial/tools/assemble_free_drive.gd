extends SceneTree
## Cook a separate offline Free Drive scene without rebuilding the GIS or Night Shift.

const BASE := "res://assets/rva_gis/pilot/east_main_night_shift.tscn"
const OUTPUT := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const Surfaces = preload("res://tools/gis_east_main.gd")
const StreetDetails = preload("res://tools/richmond_street_details.gd")
const Driver = preload("res://free_drive.gd")
const ASPHALT = preload("res://assets/shockoe_materials/asphalt.tres")
const SETTS = preload("res://assets/shockoe_materials/granite_setts.tres")
const PAVERS = preload("res://assets/shockoe_materials/red_paving.tres")
const CONCRETE = preload("res://assets/shockoe_materials/sidewalk_concrete.tres")


func _initialize() -> void:
	assemble.call_deferred()


func assemble() -> void:
	var input := OS.get_environment("RVA_FREE_DRIVE_PACKAGE")
	if input.is_empty():
		input = ProjectSettings.globalize_path("res://../../outputs/richmond_free_drive/streets.json")
	var file := FileAccess.open(input, FileAccess.READ)
	if file == null:
		fail("Run tools/prepare_richmond_free_drive.py on the saved snapshot first.")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or parsed.get("schema") != "rva-free-drive/1" or not parsed.get("offline_only", false):
		fail("Unsupported offline road package.")
		return
	var package: Dictionary = parsed
	var world := (load(BASE) as PackedScene).instantiate()
	if world.get_meta("source_manifest_sha256") != package.snapshot_sha256:
		world.free()
		fail("The free-drive roads and saved city scene use different GIS snapshots.")
		return
	var old_driver := world.get_node("NightShift")
	world.remove_child(old_driver)
	old_driver.free()
	world.name = "RichmondFreeDrive"
	world.set_meta("offline_only", true)
	world.set_meta("free_drive_checks", package.checks)
	world.set_meta("free_drive_probes", package.probes)
	var stream: Node = world.get_node("GISLayers")
	stream.async_attach_per_frame = 1
	# Pull the authored station into the initial westbound view with its terrain.
	stream.landmark_load_margin_m = 65.0
	var revision := FileAccess.get_sha256(input) + FileAccess.get_sha256("res://tools/richmond_street_details.gd")
	revision += FileAccess.get_sha256("res://tools/assemble_free_drive.gd") + FileAccess.get_sha256("res://tools/gis_east_main.gd")
	var generation := "res://assets/rva_gis/pilot/free_drive_" + revision.sha256_text().left(16)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(generation)) != OK:
		world.free()
		fail("Cannot create the free-drive layer directory.")
		return
	var points := Surfaces.vertices(package)
	var materials := Surfaces.materials(package.palette)
	materials.merge({"corridor_road": ASPHALT, "corridor_setts": SETTS,
		"corridor_crossing": PAVERS, "corridor_brick_walk": PAVERS, "corridor_walk": CONCRETE,
		"corridor_curb": CONCRETE, "corridor_curb_ramp": CONCRETE}, true)
	for entry: Dictionary in stream.cells:
		if entry.kind == "street" and not refresh_existing_road(entry, generation):
			world.free()
			return
	var terrain: Rect2 = world.get_meta("gis_extent_xz")
	var count := 0
	for id: String in package.parts:
		var layer := Surfaces.layer(id, package.parts[id], points, materials, terrain, true)
		if layer.is_empty():
			world.free()
			fail("Invalid free-drive mesh " + id)
			return
		var path := generation.path_join(id + ".scn")
		layer.root.name = id
		if not save_scene(layer.root, path):
			world.free()
			return
		var dependencies := PackedStringArray()
		for entry: Dictionary in stream.cells:
			if entry.kind == "terrain" and entry.bounds.intersects(layer.bounds, true):
				dependencies.append(entry.path)
		if dependencies.is_empty():
			world.free()
			fail("Free-drive roads have no supporting terrain.")
			return
		stream.cells.append({"path": path, "bounds": layer.bounds, "kind": "street", "terrain_dependencies": dependencies})
		count += 1
	var corner: Dictionary = package.get("franklin_corner", {})
	if not corner.is_empty():
		if corner.has("crossing_drive"):
			world.set_meta("free_drive_crossing", corner.crossing_drive)
		var root_node := StreetDetails.new().bake_corner(corner)
		var bounds := Rect2(Vector2(corner.positions[0][0], corner.positions[0][2]), Vector2.ZERO)
		bounds = bounds.expand(Vector2(corner.positions[1][0], corner.positions[1][2])).grow(2.0)
		for p: Array in corner.utility_poles:
			bounds = bounds.expand(Vector2(p[0], p[2]))
		for p: Array in corner.trees:
			bounds = bounds.expand(Vector2(p[0], p[2]))
		var support := PackedStringArray()
		for entry: Dictionary in stream.cells:
			if entry.kind == "street" and entry.bounds.intersects(bounds):
				support.append(entry.path)
		var path := generation.path_join("franklin_crossing.scn")
		if support.is_empty():
			root_node.free()
			world.free()
			fail("Franklin lanterns need a supporting street cell.")
			return
		if not save_scene(root_node, path):
			world.free()
			return
		stream.cells.append({"path": path, "bounds": bounds, "kind": "corner", "dependencies": support})
	var facade_count := 0
	for site: Dictionary in package.get("street_facades", []):
		var detail := StreetDetails.new().bake(site)
		var supporting_shell := "/buildings_" + str(site.chunk) + ".scn"
		var dependencies := PackedStringArray()
		for entry: Dictionary in stream.cells:
			if str(entry.path).ends_with(supporting_shell):
				dependencies.append(entry.path)
				for path: String in entry.get("terrain_dependencies", []):
					dependencies.append(path)
				break
		if dependencies.is_empty():
			detail.root.free()
			world.free()
			fail("No streamed building shell for " + str(site.id))
			return
		var path := generation.path_join("facade_" + str(site.id).get_file() + ".scn")
		if not save_scene(detail.root, path):
			world.free()
			return
		stream.cells.append({"path": path, "bounds": detail.bounds, "kind": "facade", "dependencies": dependencies})
		facade_count += 1
	var driver := Node3D.new()
	driver.name = "FreeDrive"
	driver.set_script(Driver)
	driver.set("network", package.network)
	world.add_child(driver)
	driver.owner = world
	var spawn: Array = package.network.spawn_xz
	stream.preview_focus = Vector3(spawn[0], 0, spawn[1])
	var total_layers: int = stream.cells.size()
	var temporary := generation.path_join("free_drive.tscn")
	if not save_scene(world, temporary):
		return
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(OUTPUT)) != OK:
		fail("Cannot publish the Free Drive scene.")
		return
	print("PASS: Built offline Free Drive with ", count, " street layers, ", facade_count,
		" styled façade layers and ", total_layers, " total layers. ", OUTPUT)
	quit()


func refresh_existing_road(entry: Dictionary, generation: String) -> bool:
	var original: String = entry.path
	var layer := (load(original) as PackedScene).instantiate()
	var changed := false
	for child: MeshInstance3D in layer.find_children("*", "MeshInstance3D", true, false):
		var old := child.mesh as ArrayMesh
		if old == null:
			continue
		var fresh := ArrayMesh.new()
		var has_asphalt := false
		for i: int in range(old.get_surface_count()):
			var finish := old.surface_get_material(i)
			var arrays := old.surface_get_arrays(i)
			if finish and finish.resource_name in ["approach_asphalt", "corridor_road"]:
				arrays[Mesh.ARRAY_TANGENT] = Surfaces.road_tangents(arrays[Mesh.ARRAY_NORMAL])
				finish = ASPHALT
				has_asphalt = true
			fresh.add_surface_from_arrays(old.surface_get_primitive_type(i), arrays)
			fresh.surface_set_material(i, finish)
		if has_asphalt:
			child.mesh = fresh
			changed = true
	if not changed:
		layer.free()
		return true
	entry.path = generation.path_join(original.get_file())
	return save_scene(layer, entry.path)


func save_scene(node: Node, path: String) -> bool:
	var packed := PackedScene.new()
	var result := packed.pack(node)
	if result == OK:
		result = ResourceSaver.save(packed, path)
	node.free()
	if result != OK:
		fail("Could not save free-drive resources at " + path)
		return false
	return true


func fail(message: String) -> void:
	push_error(message)
	quit(1)
