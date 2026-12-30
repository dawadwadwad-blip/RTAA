extends SceneTree
## Read-only Godot capture of tiled façades in the existing city.

const CITY := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const Stream := preload("res://tools/gis_pilot_stream.gd")
const ArtStyle := preload("res://art_style/art_style.gd")
const ILLUSTRATED_SKY := preload("res://art_style/illustrated_day_sky.gdshader")
const SKETCH_MASONRY := preload("res://art_style/sketch_masonry.gdshader")
const InkWashBlock := preload("res://art_style/ink_wash_block.gd")
const CLEAR_FACADE := preload("res://art_style/clear_line_facade.gdshader")
const CLEAR_CONTOURS := preload("res://art_style/clear_line_contours.gdshader")
const ShortRoofs := preload("res://tools/short_roofs.gd")
const StreetShell := preload("res://tools/street_shell.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var folder := OS.get_environment("RVA_FACADE_TILE_OUTPUT")
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	if not manifest is Dictionary or manifest.get("schema") != "rva-facade-tiles/1":
		fail("Bake the façade tile manifest first.")
		return
	var replacement: Dictionary = manifest.get("shell_replacement", {})
	if manifest.tiles.is_empty() and replacement.is_empty():
		fail("No façade tiles or replacement shell in the manifest.")
		return
	var preview_scene := OS.get_environment("RVA_FACADE_PREVIEW_SCENE")
	var scene := load(CITY if preview_scene.is_empty() else preview_scene) as PackedScene
	if scene == null:
		fail("Cook the local Free Drive scene first.")
		return
	var world := scene.instantiate() as Node3D
	if world.get_meta("source_manifest_sha256", "") != manifest.snapshot:
		fail("The local Free Drive scene is from a different GIS snapshot.")
		world.free()
		return
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	var look: String = manifest.get("look", "classic")
	var cartoon := look == "cartoon"
	var grungy := look == "grungy" or cartoon
	var subtle_weathering: bool = grungy and manifest.get("subtle_weathering", false) == true
	var clear_line := look == "clear_line" or grungy
	var wash := look == "ink_wash" or clear_line
	var sketch := look == "sketch" or wash
	var illustrated := look == "illustrated" or sketch
	var ink: ShaderMaterial
	var atmosphere: WorldEnvironment
	var normal_day: Environment
	var painted_day: Environment
	if illustrated:
		root.msaa_3d = Viewport.MSAA_2X
		if sketch:
			ink = ShaderMaterial.new()
			ink.shader = CLEAR_FACADE if clear_line else SKETCH_MASONRY
			if look == "ink_wash":
				ink.set_shader_parameter("pigment_wash",1.0)
			if grungy:
				ink.set_shader_parameter("grime_amount",1.0)
				ink.set_shader_parameter("subtle_weathering",subtle_weathering)
			if cartoon:
				ink.set_shader_parameter("cartoon_amount",0.78)
		else:
			ink = facade_ink()
		var environments := driver.find_children("*", "WorldEnvironment", false, false)
		if ink == null or environments.size() != 1:
			fail("Could not set up illustrated Free Drive presentation.")
			return
		atmosphere = environments[0] as WorldEnvironment
		normal_day = atmosphere.environment
		painted_day = illustrated_day(normal_day, look)
	var play := OS.get_environment("RVA_FACADE_TILE_PLAY") == "1"
	var replacement_mesh: MeshInstance3D
	if not replacement.is_empty():
		if play or not manifest.get("roof_fits", []).is_empty() or manifest.has("roof_fit"):
			fail("Replacement shells are available only in isolated camera captures.")
			return
		replacement_mesh = StreetShell.build(replacement.surfaces)
		if replacement_mesh == null:
			fail("Invalid replacement shell data.")
			return
		world.add_child(replacement_mesh)
		replacement_mesh.hide()
	var roof_building: String = manifest.get("reviewed_roof_building", "")
	var roof_layer: Node
	if not roof_building.is_empty():
		roof_layer = driver.facades
		if roof_layer == null or roof_layer.visual == null or not roof_layer.visual.get_meta(
				"short_roof_reports", []).any(func(report: Dictionary) -> bool: return report.building_id == roof_building):
			fail("The reviewed roof replacement is unavailable for " + roof_building)
			return
		# Keep the tiled preview's own materials and use the existing shell swap.
		roof_layer.visual.hide()
	var overlay := Node3D.new()
	overlay.name = "RichmondFacadeTilePreview"
	world.add_child(overlay)
	var tile_results := []
	var cells: Array[Dictionary] = []
	for tile: Dictionary in manifest.tiles:
		var path := folder.path_join(tile.asset)
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		if FileAccess.get_sha256(path) != tile.sha256 or document.append_from_file(path, state) != OK:
			fail("Cannot load checked tile " + str(tile.id))
			return
		var instance := document.generate_scene(state) as Node3D
		if instance == null:
			fail("Empty scene for tile " + str(tile.id))
			return
		overlay.add_child(instance)
		var meshes := instance.find_children("*", "MeshInstance3D", true, false)
		if meshes.size() != 1 or not instance.find_children("*", "CollisionObject3D", true, false).is_empty():
			fail("Unexpected mesh or physics layout for tile " + str(tile.id))
			return
		var mesh_instance := meshes[0] as MeshInstance3D
		var bounds := mesh_instance.global_transform * mesh_instance.get_aabb()
		if not bounds.has_volume() or mesh_instance.mesh.get_surface_count() != int(tile.material_groups):
			fail("Invalid bounds or material batches for tile " + str(tile.id))
			return
		var polygon_bounds := Rect2(tile.bounds_xz[0], tile.bounds_xz[1],
			tile.bounds_xz[2]-tile.bounds_xz[0], tile.bounds_xz[3]-tile.bounds_xz[1])
		var imported_bounds := Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)
		var colours: Variant = mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var finish := mesh_instance.mesh.surface_get_material(0) as StandardMaterial3D
		if not polygon_bounds.grow(0.5).encloses(imported_bounds) or colours == null or colours.is_empty() or finish == null:
			fail("Tile does not match its GIS bounds or lacks vertex colours " + str(tile.id))
			return
		finish.vertex_color_use_as_albedo = true
		if illustrated:
			mesh_instance.set_surface_override_material(0, ink)
		if sketch and mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] == null:
			fail("Missing sketch surface categories for " + str(tile.id))
			return
		tile_results.append({"tile":tile.id,"material_groups":mesh_instance.mesh.get_surface_count()})
		var packed := PackedScene.new()
		var packed_path := path.get_basename() + ".scn"
		if packed.pack(instance) != OK or ResourceSaver.save(packed, packed_path) != OK:
			fail("Cannot pack stream cell " + str(tile.id))
			return
		cells.append({"kind":"facade","path":packed_path,"bounds":imported_bounds})
	overlay.free()
	var facade_stream := Stream.new()
	facade_stream.cells = cells
	facade_stream.load_radius_m = 155.0
	facade_stream.unload_margin_m = 45.0
	facade_stream.preview_focus = focus(driver)
	world.add_child(facade_stream)
	var stream: Node = world.get_node("GISLayers")
	var fits: Array = manifest.get("roof_fits", [])
	if not replacement.is_empty():
		fits = [replacement]
	var legacy_fit: Dictionary = manifest.get("roof_fit", {})
	if fits.is_empty() and not legacy_fit.is_empty():
		fits = [legacy_fit]
	var targets_by_cell := {}
	var fit_meshes := {}
	var fitted_ids := []
	for fit: Dictionary in fits:
		var fit_target := ShortRoofs.prepare(fit.record, fit.building)
		if fit_target.is_empty():
			fail("The proposed façade roof fit does not match its source footprint.")
			return
		if not targets_by_cell.has(fit.cell_file):
			targets_by_cell[fit.cell_file] = []
		targets_by_cell[fit.cell_file].append(fit_target)
		fitted_ids.append(fit.record.building_id)
	if not targets_by_cell.is_empty():
		stream.cell_ready.connect(func(path: String, layer: Node3D) -> void:
			if targets_by_cell.has(path.get_file()):
				fit_preview_roofs(path,layer,targets_by_cell[path.get_file()],fit_meshes,play,not replacement.is_empty()))
		for layer_path: String in stream.loaded_paths():
			if targets_by_cell.has(layer_path.get_file()):
				fit_preview_roofs(layer_path,stream.resident_layer(layer_path),
					targets_by_cell[layer_path.get_file()],fit_meshes,play,not replacement.is_empty())
	var block: InkWashBlock
	var sign: Label3D
	var contours: MeshInstance3D
	var posters: Node3D
	if wash and manifest.get("street_art", {}).has("sign"):
		block = InkWashBlock.new()
		world.add_child(block)
		block.configure(stream,clear_line,grungy,cartoon)
		sign = add_block_sign(block,manifest.street_art.sign,clear_line)
		if grungy:
			posters = Node3D.new()
			block.add_child(posters)
			if not add_posters(posters,folder,manifest.street_art.get("posters", [])):
				fail("Could not load the weathered street posters.")
				return
	if clear_line:
		contours = add_contours(world,cartoon)
	if play:
		if roof_layer != null:
			roof_layer.set_mode(2)
		if illustrated:
			atmosphere.environment = painted_day
		process_frame.connect(func() -> void: facade_stream.set_focus(focus(driver)))
		print("PASS: Free Drive façade stream initialized with ", cells.size(), " available tiles, ",
			facade_stream.loaded_paths().size(), " resident at spawn (", manifest.get("look", "classic"), ")")
		return

	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for item in world.find_children("*", "CanvasLayer", true, false):
		item.hide()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	camera.far = 1100
	var report := []
	var relief_control := ""
	var contour_control := ""
	stream.set_process(false)
	facade_stream.set_process(false)
	var destination := folder.path_join("renders")
	DirAccess.make_dir_recursive_absolute(destination)
	for view: Dictionary in manifest.cameras:
		var hint := float(view.ground_hint)
		var eye := Vector3(view.camera_xz[0], hint, view.camera_xz[1])
		stream.load_now(eye)
		facade_stream.load_now(eye)
		var residents := facade_stream.loaded_paths().size()
		if residents == 0 and replacement_mesh == null:
			fail("No façade tile streamed for " + str(view.name))
			return
		await physics_frame
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(eye + Vector3.UP * 20, eye - Vector3.UP * 20, 3)
		var ground := world.get_world_3d().direct_space_state.intersect_ray(ray)
		if ground.is_empty():
			fail("No loaded street surface under " + str(view.name))
			return
		var camera_height := 1.7 if replacement_mesh == null else float(view.get("height_above_ground_m", 1.7))
		eye.y = ground.position.y + camera_height
		camera.fov = float(view.get("fov", 72.0))
		camera.global_position = eye
		camera.look_at(Vector3(view.target_xz[0], view.target_y, view.target_xz[1]))
		for variant: String in ["before", "after"]:
			facade_stream.visible = variant == "after"
			if replacement_mesh != null:
				replacement_mesh.visible = variant == "after"
			for entries: Array in fit_meshes.values():
				for edit: Dictionary in entries:
					var fitted: MeshInstance3D = edit.node
					if is_instance_valid(fitted):
						fitted.mesh = edit.after if variant == "after" else edit.before
			if roof_layer != null:
				roof_layer.set_mode(2 if variant == "after" else 0)
			if contours != null:
				contours.visible = variant == "after"
			if block != null:
				block.show_wash(variant == "after")
				sign.visible = variant == "after"
			if posters != null:
				posters.visible = variant == "after"
			if illustrated:
				atmosphere.environment = painted_day if variant == "after" or replacement_mesh != null else normal_day
			for frame in range(4):
				await process_frame
			await RenderingServer.frame_post_draw
			var filename: String = str(view.name) + "-" + variant + ".png"
			if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK:
				fail("Could not capture " + filename)
				return
			report.append({"file":filename,"camera_height_above_ground_m":camera_height,"resident_tiles":residents,
				"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)})
			if variant == "after" and contours != null and view.name == "franklin-corner-study":
				contours.hide()
				for frame in range(4):
					await process_frame
				await RenderingServer.frame_post_draw
				contour_control = "franklin-corner-contours-off.png"
				if root.get_texture().get_image().save_png(destination.path_join(contour_control)) != OK:
					fail("Could not capture the contour control.")
					return
				contours.show()
			if variant == "after" and look == "sketch" and view.name == "brick-study":
				# The streamer reloads each packed material as a separate resource.
				var resident_materials: Array[ShaderMaterial] = []
				for node in facade_stream.find_children("*", "MeshInstance3D", true, false):
					var surface := (node as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
					if surface != null and surface.shader.resource_path == SKETCH_MASONRY.resource_path:
						resident_materials.append(surface)
				if resident_materials.is_empty():
					fail("No streamed sketch materials for the relief control.")
					return
				for surface in resident_materials:
					surface.set_shader_parameter("relief_strength", 0.0)
				for frame in range(4):
					await process_frame
				await RenderingServer.frame_post_draw
				relief_control = "brick-study-flat-normals.png"
				if root.get_texture().get_image().save_png(destination.path_join(relief_control)) != OK:
					fail("Could not capture the brick relief control.")
					return
				for surface in resident_materials:
					surface.set_shader_parameter("relief_strength", 1.0)
	if fit_meshes.size() != targets_by_cell.size():
		fail("One or more reviewed roof cells never attached during the fixed-camera run.")
		return
	var result := FileAccess.open(destination.path_join("report.json"), FileAccess.WRITE)
	if result == null:
		fail("Could not write the render report.")
		return
	result.store_string(JSON.stringify({"passed":true,"look":manifest.get("look", "classic"),
		"tiles":tile_results,"renders":report,
		"subtle_weathering":subtle_weathering,
		"reviewed_roof_building":roof_building,
		"local_roof_fit":fitted_ids[0] if not fitted_ids.is_empty() else "",
		"local_roof_fits":fitted_ids,
		"relief_control":relief_control,
		"block_overrides":block.changes.size() if block != null else 0,
		"parked_vehicle":block.car.name if block != null else "",
		"prop_replacements":block.accents.size() if block != null else 0,
		"contours":contours != null,
		"contour_control":contour_control,
		"posters":posters.get_child_count() if posters != null else 0,
		"adapter":RenderingServer.get_video_adapter_name(),"production_scene_saved":false}, "  "))
	print("PASS: façade tile imports and fixed before/after renders")
	quit()


func fit_preview_roofs(path: String, layer: Node3D, targets: Array, meshes: Dictionary,
		active: bool, replace_shell: bool = false) -> void:
	var measured := targets.duplicate(true)
	var edits := []
	for node: MeshInstance3D in layer.find_children("*","MeshInstance3D",true,false):
		if node.find_children("*","CollisionShape3D",true,false).is_empty():
			continue
		var mesh := node.mesh as ArrayMesh
		if mesh == null:
			continue
		var result := ShortRoofs.modify(mesh,ShortRoofs.relative_transform(node,layer),measured,path,false,replace_shell)
		if result.has("error"):
			fail(str(result.error))
			return
		if not result.changed:
			continue
		edits.append({"node":node,"before":mesh,"after":result.mesh})
	for target: Dictionary in measured:
		var area: float = target.record.area_m2
		if absf(target.roof_area-area) > maxf(.04,area*.002) or target.wall_triangles < 2*target.edges.size():
			fail("The preview roof does not own the complete source shell for " + str(target.record.building_id))
			return
		if replace_shell and not StreetShell.complete(target):
			fail("Replacement shell is missing a complete source wall edge.")
			return
	meshes[path] = edits
	if active:
		for edit: Dictionary in edits:
			edit.node.mesh = edit.after


func facade_ink() -> ShaderMaterial:
	var style := ArtStyle.new()
	if not style.load_profiles():
		style.free()
		return null
	var values := style.uniforms_for("C", "jackson_ward_sincere")
	style.free()
	values.merge({"vertex_palette":1.0,"posterize":0.0,"bands":3.0,
		"band_softness":0.07,"halftone_depth":0.025,"ambient_lift":0.35,"light_energy":1.10}, true)
	var ink := ShaderMaterial.new()
	ink.shader = ArtStyle.SURFACE_SHADER
	for key: String in values:
		var value: Variant = values[key]
		if value is Array:
			value = Color(value[0],value[1],value[2],value[3])
		ink.set_shader_parameter(key,value)
	return ink


func add_block_sign(parent: Node3D, anchor: Array, graphic: bool) -> Label3D:
	var sign := Label3D.new()
	sign.text = "NORTH 18TH"
	sign.font_size = 84
	sign.pixel_size = 0.0034
	sign.outline_size = 0
	sign.modulate = Color("e4c6a0")
	sign.transform = Transform3D(Basis.looking_at(-Vector3(anchor[3],0,anchor[4])),
		Vector3(anchor[0],anchor[1],anchor[2]))
	parent.add_child(sign)
	if graphic:
		var board := MeshInstance3D.new()
		var face := BoxMesh.new()
		face.size = Vector3(2.42,0.36,0.026)
		var enamel := StandardMaterial3D.new()
		enamel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		enamel.albedo_color = Color("315956")
		face.material = enamel
		board.mesh = face
		board.position.z = -0.023
		sign.add_child(board)
	return sign


func add_posters(parent: Node3D, folder: String, spec: Array) -> bool:
	for entry: Dictionary in spec:
		var path := folder.path_join(entry.file)
		if FileAccess.get_sha256(path) != entry.sha256:
			return false
		var image := Image.load_from_file(path)
		if image == null or image.is_empty():
			return false
		image.generate_mipmaps()
		var ink := StandardMaterial3D.new()
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		ink.alpha_scissor_threshold = 0.35
		ink.albedo_texture = ImageTexture.create_from_image(image)
		var sheet := QuadMesh.new()
		sheet.size = Vector2(entry.size[0],entry.size[1])
		sheet.material = ink
		var node := MeshInstance3D.new()
		node.mesh = sheet
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.transform = Transform3D(Basis.looking_at(-Vector3(entry.normal[0],0,entry.normal[1])),
			Vector3(entry.position[0],entry.position[1],entry.position[2]))
		parent.add_child(node)
	return true


func add_contours(parent: Node3D, cartoon: bool) -> MeshInstance3D:
	var plane := QuadMesh.new()
	plane.size = Vector2(2,2)
	var ink := ShaderMaterial.new()
	ink.shader = CLEAR_CONTOURS
	if cartoon:
		ink.set_shader_parameter("pen",Color("31243b"))
		ink.set_shader_parameter("ink_weight",0.85)
	ink.render_priority = -20
	var layer := MeshInstance3D.new()
	layer.mesh = plane
	layer.material_override = ink
	layer.extra_cull_margin = 1600.0
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(layer)
	return layer


func illustrated_day(source: Environment, look: String) -> Environment:
	var day := source.duplicate() as Environment
	var palette := ShaderMaterial.new()
	palette.shader = ILLUSTRATED_SKY
	day.sky = Sky.new()
	day.sky.sky_material = palette
	day.background_energy_multiplier = 1.10
	day.ambient_light_color = Color("d9cfd8")
	day.ambient_light_energy = 0.80
	day.ambient_light_sky_contribution = 0.0
	day.fog_light_color = Color("c5b8bf")
	if look in ["sketch","ink_wash"]:
		palette.set_shader_parameter("overhead", Color("93b2c5"))
		palette.set_shader_parameter("horizon", Color("ede0ce"))
		palette.set_shader_parameter("cloud_light", Color("f4ead8"))
		day.ambient_light_color = Color("ded3cd")
	if look == "ink_wash":
		palette.set_shader_parameter("overhead",Color("899aa9"))
		palette.set_shader_parameter("horizon",Color("e9c9b2"))
		palette.set_shader_parameter("cloud_opacity",0.52)
		day.ambient_light_color = Color("d5c4d2")
		day.fog_light_color = Color("d4abb0")
		day.fog_density = 0.0039
	if look in ["clear_line","grungy","cartoon"]:
		palette.set_shader_parameter("overhead",Color("a1c1c8"))
		palette.set_shader_parameter("horizon",Color("ced8d1"))
		palette.set_shader_parameter("cloud_opacity",0.0)
		day.ambient_light_color = Color("d6cfdb")
		day.fog_light_color = Color("c0b6bb")
		day.fog_density = 0.0042
	if look in ["grungy","cartoon"]:
		palette.set_shader_parameter("overhead",Color("9aaeb4"))
		palette.set_shader_parameter("horizon",Color("c5c8bb"))
	if look == "cartoon":
		palette.set_shader_parameter("overhead",Color("91b4c7"))
		palette.set_shader_parameter("horizon",Color("cdcdc0"))
	return day


func focus(driver: Node) -> Vector3:
	return driver.walker.global_position if driver.on_foot else driver.body.global_position


func fail(message: String) -> void:
	push_error(message)
	quit(1)
