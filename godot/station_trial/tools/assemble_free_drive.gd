extends SceneTree
## Cook a separate offline Free Drive scene without rebuilding the GIS or Night Shift.

const BASE := "res://assets/rva_gis/pilot/east_main_night_shift.tscn"
const OUTPUT := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const Surfaces = preload("res://tools/gis_east_main.gd")
const StreetDetails = preload("res://tools/richmond_street_details.gd")
const Driver = preload("res://free_drive.gd")
const North22Studio = preload("res://tools/north22_studio.gd")
const ShortRoofs = preload("res://tools/short_roofs.gd")
const StreetShell = preload("res://tools/street_shell.gd")
const FRANKLIN_SHELL := "res://assets/shockoe_materials/2020_east_franklin_shell.json"
const BAY_HOUSE_SHELL := "res://assets/shockoe_materials/2702_east_franklin_shell.json"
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
	# JSON numbers parse as floats; large OSM way ids lose digits when Godot
	# serializes those floats again.  Store them as integers so the saved scene
	# keeps the exact way id from the edge id.
	for edge_entry: Dictionary in package.get("network", {}).get("edges", []):
		edge_entry["way"] = int(edge_entry.get("way", 0))
	var destination := OS.get_environment("RVA_FREE_DRIVE_OUTPUT")
	if destination.is_empty():
		destination = OUTPUT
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
	# Every OSM way the cooked network touches; runtime metro overlays skip these
	# so one street never has two road meshes at different heights.
	var cooked_ways := {}
	for edge: Dictionary in package.network.get("edges", []):
		cooked_ways[int(edge.way)] = true
	world.set_meta("cooked_street_ways", cooked_ways.keys())
	world.set_meta("neighborhood_coverage", package.get("neighborhood_coverage", {}))
	var stream: Node = world.get_node("GISLayers")
	# Older GIS stream scripts use their built-in attach budget and radius.
	if "async_attach_per_frame" in stream:
		stream.async_attach_per_frame = 1
	if "landmark_load_margin_m" in stream:
		stream.landmark_load_margin_m = 65.0
	var revision := FileAccess.get_sha256(input) + FileAccess.get_sha256("res://tools/richmond_street_details.gd")
	revision += FileAccess.get_sha256("res://tools/facade_joinery.gd")
	revision += FileAccess.get_sha256("res://tools/assemble_free_drive.gd") + FileAccess.get_sha256("res://tools/gis_east_main.gd")
	revision += FileAccess.get_sha256(North22Studio.SITE + "wrva_studio.glb")
	revision += FileAccess.get_sha256(North22Studio.SITE + "site-plan.json")
	revision += FileAccess.get_sha256("res://tools/north22_studio.gd")
	for source: String in [FRANKLIN_SHELL, BAY_HOUSE_SHELL, "res://tools/short_roofs.gd", "res://tools/street_shell.gd"]:
		revision += FileAccess.get_sha256(source)
	revision += FileAccess.get_sha256("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn")
	var approach: Dictionary = package.get("modeled_site_approach", {})
	if not approach.is_empty():
		revision += FileAccess.get_sha256(approach.intersection.scene)
		revision += FileAccess.get_sha256(approach.frontage_dressing)
	var generation := "res://assets/rva_gis/pilot/free_drive_" + revision.sha256_text().left(16)
	world.set_meta("free_drive_generation", generation.get_file())
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(generation)) != OK:
		world.free()
		fail("Cannot create the free-drive layer directory.")
		return
	# Large packages keep their street cells in shards; small ones stay in one file.
	var points: PackedVector3Array = Surfaces.vertices(package) if package.has("vertices") else PackedVector3Array()
	var materials := Surfaces.materials(package.palette)
	materials.merge({"corridor_road": ASPHALT, "corridor_setts": SETTS,
		"corridor_crossing": PAVERS, "corridor_brick_walk": PAVERS, "corridor_walk": CONCRETE,
		"corridor_curb": CONCRETE, "corridor_curb_ramp": CONCRETE}, true)
	for entry: Dictionary in stream.cells:
		if entry.kind == "street" and not refresh_existing_road(entry, generation):
			world.free()
			return
	if not approach.is_empty() and not use_reviewed_storefront(stream, generation, approach.frontage_dressing):
		world.free()
		return
	if not replace_franklin_shell(world, stream, generation, FRANKLIN_SHELL, "east_franklin_2020"):
		world.free()
		return
	if not replace_franklin_shell(world, stream, generation, BAY_HOUSE_SHELL, "east_franklin_2702"):
		world.free()
		return
	if not add_north22_studio(world, stream, generation):
		world.free()
		return
	var terrain: Rect2 = world.get_meta("gis_extent_xz")
	if not approach.is_empty():
		var extent: Array = approach.extent_en
		terrain = Rect2(extent[0], -extent[3], extent[2]-extent[0], extent[3]-extent[1])
		world.set_meta("gis_extent_xz", terrain)
		world.set_meta("modeled_site_targets", approach.targets)
		if not add_site_terrain(stream, generation, approach):
			world.free()
			return
	var extension: Dictionary = package.get("neighborhood_extension", {})
	if not extension.is_empty():
		var ext_extent: Array = extension.extent_en
		terrain = Rect2(ext_extent[0], -ext_extent[3], ext_extent[2]-ext_extent[0], ext_extent[3]-ext_extent[1])
		world.set_meta("gis_extent_xz", terrain)
		world.set_meta("neighborhood_extension", {"manifest_sha256": extension.manifest_sha256,
			"seam_blend_m": extension.seam_blend_m, "tiles": extension.tiles.size(),
			"existing_extent_en": extension.existing_extent_en})
		if not add_neighborhood_terrain(stream, generation, extension):
			world.free()
			return
	var count := 0
	if package.has("part_shards"):
		var shard_dir: String = input.get_base_dir().path_join(str(package.get("part_shards_dir", "streets_parts")))
		for shard_name: String in package.part_shards:
			var shard_file := FileAccess.open(shard_dir.path_join(shard_name), FileAccess.READ)
			if shard_file == null:
				world.free()
				fail("Missing cooked street shard " + shard_name)
				return
			var shard_parsed: Variant = JSON.parse_string(shard_file.get_as_text())
			shard_file.close()
			if not shard_parsed is Dictionary or not shard_parsed.get("parts") is Dictionary:
				world.free()
				fail("Invalid cooked street shard " + shard_name)
				return
			var shard: Dictionary = shard_parsed
			var shard_points := Surfaces.vertices(shard)
			for id: String in shard.parts:
				if not add_street_layer(world, stream, generation, id, shard.parts[id], shard_points, materials, terrain):
					return
				count += 1
			shard_parsed = null
			shard = {}
			shard_points = PackedVector3Array()
	else:
		for id: String in package.parts:
			if not add_street_layer(world, stream, generation, id, package.parts[id], points, materials, terrain):
				return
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
	if not add_franklin_canopy(world, stream, generation, package.get("east_franklin_block", {})):
		world.free()
		return
	if not approach.is_empty() and not add_modeled_intersection(stream, generation, approach.intersection):
		world.free()
		return
	var facade_count := 0
	for site: Dictionary in package.get("street_facades", []):
		var fitted: Dictionary = world.get_meta("east_franklin_2702", {})
		if site.has("roof_fit"):
			var fit_key := "photo_roof_" + str(site.id).get_file()
			if not fit_franklin_shell(world, stream, generation, site.roof_fit, str(site.id), fit_key):
				world.free()
				return
			fitted = world.get_meta(fit_key)
		if site.id == fitted.get("building_id", ""):
			for wall: Dictionary in site.walls:
				wall.top_m = fitted.roof_m
			site.roof_m = fitted.roof_m
		var detail := StreetDetails.new().bake(site)
		if site.has("upper_shell"):
			var upper := StreetShell.build(site.upper_shell.surfaces)
			if upper == null:
				detail.root.free()
				world.free()
				fail("Could not build the photo-supported upper shell for " + str(site.id))
				return
			upper.name = "UpperFrontageShell"
			detail.root.add_child(upper)
			upper.owner = detail.root
			upper.create_trimesh_collision()
			for node: Node in upper.find_children("*", "", true, false):
				node.owner = detail.root
			world.set_meta("photo_upper_" + str(site.id).get_file(),
				{"building_id": site.id, "roof_m": site.upper_shell.roof_m})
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
	# Retain the local metro extension when refreshing the original street cook.
	if FileAccess.file_exists("res://../../data/metro_drive.json"):
		var corridors := {
			"I95ShockoeViaduct": "i95_shockoe_viaduct",
			"BroadStUS250Bridge": "broad_st_us250_bridge",
			"TargetAreaRoads": "target_area_roads",
			"OverpassStructurePilot": "overpass_structure_pilot",
			"DowntownExpresswayCap": "downtown_expressway_cap",
		}
		for label: String in corridors:
			if world.has_node(label):
				continue
			var corridor := Node3D.new()
			corridor.name = label
			var script_path: String = get_script().resource_path.get_base_dir().path_join(str(corridors[label]) + ".gd")
			corridor.set_script(load(script_path))
			world.add_child(corridor)
			corridor.owner = world
	var spawn: Array = package.network.spawn_xz
	stream.preview_focus = Vector3(spawn[0], 0, spawn[1])
	var total_layers: int = stream.cells.size()
	var temporary := generation.path_join("free_drive.tscn")
	if not save_scene(world, temporary):
		return
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(destination)) != OK:
		fail("Cannot publish the Free Drive scene.")
		return
	print("PASS: Built offline Free Drive with ", count, " street layers, ", facade_count,
		" styled façade layers and ", total_layers, " total layers. ", destination)
	quit()


func add_street_layer(world: Node3D, stream: Node, generation: String, id: String, parts: Dictionary, points: PackedVector3Array, materials: Dictionary, terrain: Rect2) -> bool:
	var layer := Surfaces.layer(id, parts, points, materials, terrain, true)
	if layer.is_empty():
		world.free()
		fail("Invalid free-drive mesh " + id)
		return false
	var path := generation.path_join(id + ".scn")
	layer.root.name = id
	if not save_scene(layer.root, path):
		return false
	var dependencies := PackedStringArray()
	for entry: Dictionary in stream.cells:
		if entry.kind == "terrain" and entry.bounds.intersects(layer.bounds, true):
			dependencies.append(entry.path)
	if dependencies.is_empty():
		world.free()
		fail("Free-drive roads have no supporting terrain.")
		return false
	stream.cells.append({"path": path, "bounds": layer.bounds, "kind": "street", "terrain_dependencies": dependencies})
	return true


func use_reviewed_storefront(stream: Node, generation: String, source: String) -> bool:
	var asset := load(source) as PackedScene
	if asset == null:
		fail("The reviewed 1821 East Main dressing is missing.")
		return false
	var destination := generation.path_join("reviewed_east_main_dressing.scn")
	var found := false
	for entry: Dictionary in stream.cells:
		if str(entry.path).get_file() == "east_main_detail_2.scn":
			entry.path = destination
			found = true
		for key: String in ["dependencies","terrain_dependencies"]:
			if entry.has(key):
				for index in entry[key].size():
					if str(entry[key][index]).get_file() == "east_main_detail_2.scn":
						entry[key][index] = destination
	if not found:
		fail("The base scene has no 1821 East Main dressing slot.")
		return false
	return ResourceSaver.save(asset,destination) == OK


func add_site_terrain(stream: Node, generation: String, approach: Dictionary) -> bool:
	var image := Image.load_from_file(approach.aerial.file)
	if image == null or image.is_empty():
		fail("Missing the audited aerial image for the modeled-site extension.")
		return false
	var aerial_origin := Vector2(approach.aerial.xz[0], approach.aerial.xz[1])
	var meters_per_pixel := Vector2(approach.aerial.span[0], approach.aerial.span[1]) / Vector2(image.get_size())
	for index in approach.tiles.size():
		var tile: Dictionary = approach.tiles[index]
		var rows: Array = tile.heights
		var columns: int = rows[0].size()
		var start := Vector2(tile.xz[0], tile.xz[1])
		var spacing := Vector2(tile.spacing[0], tile.spacing[1])
		var span := Vector2(columns-1, rows.size()-1)*spacing
		var top_left := Vector2i(((start-aerial_origin)/meters_per_pixel).floor())-Vector2i(2,2)
		var bottom_right := Vector2i(((start+span-aerial_origin)/meters_per_pixel).ceil())+Vector2i(2,2)
		var crop := Rect2i(top_left,bottom_right-top_left).intersection(Rect2i(Vector2i.ZERO,image.get_size()))
		var verts := PackedVector3Array()
		var indices := PackedInt32Array()
		var uv := PackedVector2Array()
		for row in rows.size():
			for col in columns:
				var offset := Vector2(col,row)*spacing
				verts.append(Vector3(offset.x,rows[row][col],offset.y))
				uv.append(((start+offset-aerial_origin)/meters_per_pixel-Vector2(crop.position))/Vector2(crop.size))
				if row < rows.size()-1 and col < columns-1:
					var at := row*columns+col
					indices.append_array([at,at+1,at+columns+1,at,at+columns+1,at+columns])
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex in verts.size():
			surface.set_uv(uv[vertex])
			surface.add_vertex(verts[vertex])
		for vertex in indices:
			surface.add_index(vertex)
		surface.generate_normals()
		var mesh := surface.commit()
		var material := StandardMaterial3D.new()
		var pixels := image.get_region(crop)
		pixels.generate_mipmaps()
		material.albedo_texture = ImageTexture.create_from_image(pixels)
		material.roughness = .96
		mesh.surface_set_material(0,material)
		var part := Node3D.new()
		part.name = "ModeledSiteTerrain_%d" % index
		part.position = Vector3(start.x,0,start.y)
		var ground := MeshInstance3D.new()
		ground.mesh = mesh
		part.add_child(ground)
		ground.create_trimesh_collision()
		for node: Node in part.find_children("*","",true,false):
			node.owner = part
		var path := generation.path_join("modeled_terrain_%d.scn" % index)
		if not save_scene(part,path):
			return false
		stream.cells.append({"path": path, "bounds": Rect2(start,span), "kind": "terrain"})
	return true


func add_neighborhood_terrain(stream: Node, generation: String, extension: Dictionary) -> bool:
	var aerial: Dictionary = extension.aerial
	var image := Image.load_from_file(aerial.file)
	if image == null or image.is_empty():
		fail("Missing the expanded neighbourhood aerial image.")
		return false
	var aerial_origin := Vector2(aerial.xz[0], aerial.xz[1])
	var meters_per_pixel := Vector2(aerial.span[0], aerial.span[1]) / Vector2(image.get_size())
	var added := 0
	for index in extension.tiles.size():
		var tile: Dictionary = extension.tiles[index]
		var rows: Array = tile.heights
		var columns: int = rows[0].size()
		var start := Vector2(tile.xz[0], tile.xz[1])
		var spacing := Vector2(tile.spacing[0], tile.spacing[1])
		var span := Vector2(columns-1, rows.size()-1)*spacing
		var top_left := Vector2i(((start-aerial_origin)/meters_per_pixel).floor())-Vector2i(2,2)
		var bottom_right := Vector2i(((start+span-aerial_origin)/meters_per_pixel).ceil())+Vector2i(2,2)
		var crop := Rect2i(top_left,bottom_right-top_left).intersection(Rect2i(Vector2i.ZERO,image.get_size()))
		var verts := PackedVector3Array()
		var indices := PackedInt32Array()
		var uv := PackedVector2Array()
		for row in rows.size():
			for col in columns:
				var offset := Vector2(col,row)*spacing
				verts.append(Vector3(offset.x,rows[row][col],offset.y))
				uv.append(((start+offset-aerial_origin)/meters_per_pixel-Vector2(crop.position))/Vector2(crop.size))
				if row < rows.size()-1 and col < columns-1:
					var at := row*columns+col
					indices.append_array([at,at+1,at+columns+1,at,at+columns+1,at+columns])
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex in verts.size():
			surface.set_uv(uv[vertex])
			surface.add_vertex(verts[vertex])
		for vertex in indices:
			surface.add_index(vertex)
		surface.generate_normals()
		var mesh := surface.commit()
		var material := StandardMaterial3D.new()
		var pixels := image.get_region(crop)
		pixels.generate_mipmaps()
		material.albedo_texture = ImageTexture.create_from_image(pixels)
		material.roughness = .96
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mesh.surface_set_material(0,material)
		var part := Node3D.new()
		part.name = "NeighborhoodTerrain_%d" % index
		part.position = Vector3(start.x,0,start.y)
		var ground := MeshInstance3D.new()
		ground.name = "Ground"
		ground.mesh = mesh
		part.add_child(ground)
		var body := StaticBody3D.new()
		body.name = "TerrainCollision"
		part.add_child(body)
		var shape := CollisionShape3D.new()
		shape.shape = mesh.create_trimesh_shape()
		body.add_child(shape)
		for node: Node in part.find_children("*","",true,false):
			node.owner = part
		var path := generation.path_join("neighborhood_terrain_%d.scn" % index)
		if not save_scene(part,path):
			return false
		stream.cells.append({"path": path, "bounds": Rect2(start,span), "kind": "terrain"})
		added += 1
	print("Neighborhood terrain tiles: ", added)
	return added == extension.tiles.size()


func add_modeled_intersection(stream: Node, generation: String, site: Dictionary) -> bool:
	var asset := load(site.scene) as PackedScene
	if asset == null:
		fail("The reviewed North 25th and Jefferson models have not been exported.")
		return false
	var layer := asset.instantiate() as Node3D
	layer.scene_file_path = ""
	layer.position = Vector3(site.shift[0],site.shift[1],site.shift[2])
	var first: Array = site.sites[0].outline_xz[0]
	var bounds := Rect2(Vector2(first[0],first[1]),Vector2.ZERO)
	for model: Dictionary in site.sites:
		for position: Array in model.outline_xz:
			bounds = bounds.expand(Vector2(position[0],position[1]))
	var support := PackedStringArray()
	for entry: Dictionary in stream.cells:
		if entry.kind == "terrain" and entry.bounds.intersects(bounds,true):
			support.append(entry.path)
	var path := generation.path_join("north25_jefferson.scn")
	if not save_scene(layer,path):
		return false
	stream.cells.append({"path":path,"bounds":bounds,"kind":"building","terrain_dependencies":support})
	return true


func add_franklin_canopy(world: Node3D, stream: Node, generation: String, site: Dictionary) -> bool:
	if site.is_empty():
		return true
	var origin := Vector2(site.bank_origin_xz[0], site.bank_origin_xz[1])
	var along := Vector2(site.bank_along_xz[0], site.bank_along_xz[1]).normalized()
	var across := Vector2(-along.y, along.x)
	var extent := Vector4(site.bank_bounds_m[0], site.bank_bounds_m[1], site.bank_bounds_m[2], site.bank_bounds_m[3])
	var box := Rect2(origin + along * extent.x + across * extent.y, Vector2.ZERO)
	for u: float in [extent.x, extent.z]:
		for v: float in [extent.y, extent.w]:
			box = box.expand(origin + along * u + across * v)
	world.set_meta("east_franklin_bank", {"origin": origin, "along": along, "extent": extent, "bounds": box})
	for tree: Dictionary in site.trees:
		box = box.expand(Vector2(tree.position[0], tree.position[2]))
	box = box.grow(6.0)
	var terrain := PackedStringArray()
	for entry: Dictionary in stream.cells:
		if entry.kind == "terrain" and entry.bounds.intersects(box, true):
			terrain.append(entry.path)
	if terrain.is_empty():
		fail("The East Franklin canopy has no local ground cells.")
		return false
	var path := generation.path_join("east_franklin_canopy.scn")
	if not save_scene(StreetDetails.new().bake_franklin_trees(site), path):
		return false
	stream.cells.append({"path": path, "bounds": box, "kind": "streetscape", "terrain_dependencies": terrain})
	return true


func replace_franklin_shell(world: Node3D, stream: Node, generation: String, recipe_path: String, metadata: String) -> bool:
	var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string(recipe_path))
	if not recipe is Dictionary or recipe.get("schema") != "rva-street-shell/1":
		fail("Cannot read the reviewed shell " + recipe_path)
		return false
	if world.get_meta("source_manifest_sha256") != recipe.snapshot:
		print(recipe_path + " is pinned to a different GIS snapshot.")
		return true
	return fit_franklin_shell(world, stream, generation, recipe, recipe_path, metadata)


func fit_franklin_shell(world: Node3D, stream: Node, generation: String, recipe: Dictionary, source: String, metadata: String) -> bool:
	var entries: Array = stream.cells.filter(func(entry: Dictionary) -> bool:
		return entry.kind == "buildings" and str(entry.path).get_file() == recipe.cell_file)
	var target := ShortRoofs.prepare(recipe.record, recipe.building)
	if entries.size() != 1 or target.is_empty():
		fail("Cannot locate the reviewed footprint and building cell for " + source)
		return false
	var entry: Dictionary = entries[0]
	var original: String = entry.path
	var layer := (ResourceLoader.load(original, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
	var baked_meshes := {}
	var replace_mesh: bool = recipe.has("surfaces")
	for node: MeshInstance3D in layer.find_children("*", "MeshInstance3D", true, false):
		if node.find_children("*", "CollisionShape3D", true, false).is_empty():
			continue
		var collider_mesh := node.mesh as ArrayMesh
		if collider_mesh == null:
			continue
		var edited := ShortRoofs.modify(collider_mesh, ShortRoofs.relative_transform(node, layer),
			[target], original, false, replace_mesh)
		if edited.has("error"):
			layer.free()
			fail(str(edited.error))
			return false
		if edited.changed:
			node.mesh = edited.mesh
			baked_meshes[layer.get_path_to(node)] = edited.mesh
	if not StreetShell.complete(target):
		layer.free()
		fail("The shell edit does not account for the entire original roof and all walls of " + source)
		return false
	if replace_mesh:
		var replacement := StreetShell.build(recipe.surfaces)
		if replacement == null:
			layer.free()
			fail("Invalid reviewed mesh in " + source)
			return false
		replacement.name = "EastFranklin2020"
		layer.add_child(replacement)
		replacement.owner = layer
		replacement.transform = layer.transform.affine_inverse()
	# The shell mesh lives inside an imported GLB instance. Bake this cell's
	# scene tree locally so PackedScene saves the edited mesh and its collider.
	for node: Node in layer.find_children("*", "", true, false):
		node.scene_file_path = ""
		node.owner = layer
	var cooked := generation.path_join(original.get_file())
	if not save_scene(layer, cooked):
		return false
	var stored := (ResourceLoader.load(cooked, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
	for path: NodePath in baked_meshes:
		var node := stored.get_node_or_null(path) as MeshInstance3D
		var expected: ArrayMesh = baked_meshes[path]
		if node == null or node.mesh.get_surface_count() != expected.get_surface_count():
			stored.free()
			fail("Cooked East Franklin mesh differs from the validated replacement.")
			return false
		for surface in expected.get_surface_count():
			var stored_arrays := node.mesh.surface_get_arrays(surface)
			var expected_arrays := expected.surface_get_arrays(surface)
			if stored_arrays[Mesh.ARRAY_INDEX] != expected_arrays[Mesh.ARRAY_INDEX] or stored_arrays[Mesh.ARRAY_VERTEX] != expected_arrays[Mesh.ARRAY_VERTEX]:
				stored.free()
				fail("Cooked East Franklin mesh restored unedited building triangles.")
				return false
	stored.free()
	entry.path = cooked
	for dependent: Dictionary in stream.cells:
		var dependencies: PackedStringArray = dependent.get("dependencies", PackedStringArray())
		var index := dependencies.find(original)
		if index != -1:
			dependencies[index] = cooked
			dependent.dependencies = dependencies
	world.set_meta(metadata, {"building_id": recipe.record.building_id, "cell": cooked, "roof_m": recipe.record.roof_m,
		"roof_area_m2": target.roof_area, "original_wall_triangles": target.wall_triangles})
	return true


func add_north22_studio(world: Node3D, stream: Node, generation: String) -> bool:
	var site := North22Studio.assemble()
	if site.is_empty():
		fail("Cannot import the surveyed North 22nd studio and tower.")
		return false
	var terrain := PackedStringArray()
	var shells := PackedStringArray()
	for entry: Dictionary in stream.cells:
		if not entry.bounds.intersects(site.bounds, true):
			continue
		if entry.kind == "terrain":
			terrain.append(entry.path)
		elif entry.kind == "buildings":
			shells.append(entry.path)
	if terrain.is_empty() or shells.is_empty():
		site.root.free()
		fail("The surveyed North 22nd landmark has no cached terrain or buildings.")
		return false
	var path := generation.path_join("north22_studio.scn")
	if not save_scene(site.root, path):
		return false
	world.set_meta("north22_studio", {"outlines": site.outlines, "shells": shells, "layer_path": path})
	stream.cells.append({"path": path, "bounds": site.bounds, "kind": "landmark", "terrain_dependencies": terrain})
	return true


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
