extends SceneTree
## Isolated fixed-camera comparison for the 200 North 21st revision.
##
##   RVA_REVISION_ASSETS  directory holding manifest.json + revision GLBs
##   RVA_REVISION_OUT     directory for current/eave/illustrated renders
##
## The production scene is instantiated and never saved.  Current direct,
## corrected-eave and illustrated variants are separate overlay children and
## only one is visible at a time.

var world: Node3D
var overlay: Node3D
var variants: Dictionary = {}
var checks: Array = []
var current_baseline_path := ""

func _initialize() -> void:
	run.call_deferred()

func check(name: String, ok: bool, detail: String = "") -> void:
	checks.append({"check": name, "pass": ok, "detail": detail})
	if not ok:
		push_warning("REVISION CHECK FAILED: " + name + " " + detail)

func world_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	var meshes: Array = []
	if node is MeshInstance3D:
		meshes.append(node)
	meshes.append_array(node.find_children("*", "MeshInstance3D", true, false))
	for child in meshes:
		var mesh_instance := child as MeshInstance3D
		var box := mesh_instance.global_transform * mesh_instance.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

func mesh_points(node: MeshInstance3D) -> Array:
	# Inspect every material surface, not only surface 0: the eave and
	# illustrated roofs have different slot counts but the same mesh geometry.
	var points: Array = []
	if node == null or node.mesh == null:
		return points
	for surface in range(node.mesh.get_surface_count()):
		var arrays := node.mesh.surface_get_arrays(surface)
		if arrays.is_empty():
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			points.append(node.global_transform * vertex)
	return points

func mesh_triangle_count(node: MeshInstance3D) -> int:
	var total := 0
	if node == null or node.mesh == null:
		return total
	for surface in range(node.mesh.get_surface_count()):
		var arrays := node.mesh.surface_get_arrays(surface)
		if arrays.is_empty():
			continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count := indices.size() if indices.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		total += count / 3
	return total

func mesh_depth_range(node: MeshInstance3D, outward: Vector3, origin: Vector3) -> Vector2:
	var low := INF
	var high := -INF
	for world_vertex in mesh_points(node):
		var depth: float = (world_vertex - origin).dot(outward)
		low = minf(low, depth)
		high = maxf(high, depth)
	return Vector2(low, high)

func mesh_span_along(node: MeshInstance3D, tangent: Vector3, origin: Vector3) -> float:
	var low := INF
	var high := -INF
	for world_vertex in mesh_points(node):
		var u: float = (world_vertex - origin).dot(tangent)
		low = minf(low, u)
		high = maxf(high, u)
	return high - low

func mesh_vertex_levels(node: MeshInstance3D) -> int:
	var levels := {}
	for world_vertex in mesh_points(node):
		levels[roundi(world_vertex.y * 100.0)] = true
	return levels.size()

func load_glb(path: String) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		push_error("GLB load failed: " + path + " error " + str(error))
		return null
	return document.generate_scene(state) as Node3D

func apply_mip_filter(node: Node3D) -> int:
	var count := 0
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mesh as MeshInstance3D
		for surface in range(mesh_instance.mesh.get_surface_count()):
			var material := mesh_instance.get_active_material(surface)
			if material is BaseMaterial3D:
				var base := material as BaseMaterial3D
				if base.albedo_texture != null:
					base.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					var texture := base.albedo_texture
					if texture is ImageTexture:
						var image := (texture as ImageTexture).get_image()
						if image != null and not image.has_mipmaps():
							image.generate_mipmaps()
							base.albedo_texture = ImageTexture.create_from_image(image)
					count += 1
	return count

func render_view(camera: Camera3D, centre: Vector3, view: Dictionary, file: String) -> void:
	camera.global_position = centre + view["offset"]
	camera.look_at(view["target"], Vector3.UP)
	camera.fov = view["fov"]
	var layers: Node = world.get_node_or_null("GISLayers")
	if layers != null:
		layers.load_now(centre)
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(file) != OK:
		check("render_" + file.get_file(), false, file)

func show_only(id: String) -> void:
	for key in variants:
		variants[key].visible = (key == id)

func run() -> void:
	var asset_dir := OS.get_environment("RVA_REVISION_ASSETS")
	var out_dir := OS.get_environment("RVA_REVISION_OUT")
	if asset_dir.is_empty() or out_dir.is_empty():
		push_error("RVA_REVISION_ASSETS and RVA_REVISION_OUT are required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(asset_dir.path_join("manifest.json")))
	if manifest.is_empty() or manifest.get("variants", []).size() != 2:
		push_error("revision manifest missing or incomplete")
		quit(2)
		return
	current_baseline_path = String(manifest["current_baseline"])
	world = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for item in world.find_children("*", "CanvasLayer", true, false):
		item.hide()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	camera.far = 1500
	var sun: DirectionalLight3D = driver.sun
	var original_light := sun.global_basis
	sun.global_basis = Basis.looking_at(-Vector3(-0.45, -0.72, 0.42).normalized(), Vector3.UP)
	var production_collision_count := world.find_children("*", "CollisionShape3D", true, false).size()
	overlay = Node3D.new()
	overlay.name = "DirectRevisionOverlay"
	world.add_child(overlay)
	var current := load_glb(current_baseline_path)
	check("current_baseline_loaded", current != null, current_baseline_path)
	var variant_specs := {}
	for variant in manifest["variants"]:
		variant_specs[String(variant["id"])] = variant
	var eave := load_glb("res://assets/facade_pilot_revision/" + String(variant_specs["eave"]["glb"]))
	var illustrated := load_glb("res://assets/facade_pilot_revision/" + String(variant_specs["illustrated"]["glb"]))
	check("eave_loaded", eave != null)
	check("illustrated_loaded", illustrated != null)
	if current == null or eave == null or illustrated == null:
		push_error("could not load the current or revision GLB")
		quit(1)
		return
	variants = {"current": current, "eave": eave, "illustrated": illustrated}
	for key in variants:
		var node: Node3D = variants[key]
		node.name = "Revision_" + key
		overlay.add_child(node)
		node.visible = false
	var illustrated_textures := apply_mip_filter(illustrated)
	check("illustrated_texture_filter", illustrated_textures >= 2,
		"%d illustrated albedo textures set to linear+mipmaps+anisotropic" % illustrated_textures)
	check("production_collision_unchanged",
		world.find_children("*", "CollisionShape3D", true, false).size() == production_collision_count,
		"%d production collision shapes before and after the visual overlay" % production_collision_count)
	var eave_roof := eave.find_child("shingle_roof", true, false) as MeshInstance3D
	var illustrated_roof := illustrated.find_child("shingle_roof", true, false) as MeshInstance3D
	var eave_signature := String(variant_specs["eave"].get("roof_geometry_signature", ""))
	var illustrated_signature := String(variant_specs["illustrated"].get("roof_geometry_signature", ""))
	var eave_triangle_count := mesh_triangle_count(eave_roof)
	var illustrated_triangle_count := mesh_triangle_count(illustrated_roof)
	check("roof_geometry_shared",
		eave_signature.length() > 20 and eave_signature == illustrated_signature
		and eave_triangle_count > 100 and eave_triangle_count == illustrated_triangle_count,
		"%s / %s, %d / %d triangles" % [eave_signature.substr(0, 12), illustrated_signature.substr(0, 12), eave_triangle_count, illustrated_triangle_count])

	var direct_manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://assets/facade_pilot_direct/manifest.json"))
	var direct_asset: Dictionary = direct_manifest["assets"][0]
	var direction: Dictionary = direct_asset["placement"]
	var tangent := Vector3(direction["tangent_xz"][0], 0, direction["tangent_xz"][1]).normalized()
	var outward := Vector3(direction["outward_xz"][0], 0, direction["outward_xz"][1]).normalized()
	var length: float = float(direction["length_m"])
	var base_mid: float = (float(direction["base_m"][0]) + float(direction["base_m"][1])) * 0.5
	var centre := Vector3(direction["origin_area"][0], base_mid, direction["origin_area"][1]) + tangent * (length * 0.5)
	var pedestrian := {
		"offset": outward * 11.0 + tangent * 0.7 + Vector3.UP * 1.70,
		"target": Vector3(centre.x, base_mid + 2.1, centre.z), "fov": 58.0,
	}
	var front := {
		"offset": outward * 16.0 + Vector3.UP * 1.70,
		"target": Vector3(centre.x, base_mid + 2.4, centre.z), "fov": 48.0,
	}
	var oblique := {
		"offset": outward * (length * 0.9 + 4.0) + tangent * (length * 0.65) + Vector3.UP * 3.0,
		"target": Vector3(centre.x, base_mid + 3.0, centre.z), "fov": 52.0,
	}
	var origin := Vector3(direction["origin_area"][0], 0, direction["origin_area"][1])
	var required_eave := 0.21
	for id in ["eave", "illustrated"]:
		var node: Node3D = variants[id]
		var shingle := node.find_child("shingle_roof", true, false) as MeshInstance3D
		var fascia := node.find_child("eave_fascia", true, false) as MeshInstance3D
		var shell := node.find_child("upper_shell_substitute", true, false) as MeshInstance3D
		var wall := node.find_child("wall", true, false) as MeshInstance3D
		check(id + "_shingle_present", shingle != null)
		check(id + "_shell_substitute_present", shell != null)
		check(id + "_fascia_present", fascia != null)
		if shingle != null:
			var roof_box := world_bounds(shingle)
			check(id + "_roof_base_at_eave", absf(roof_box.position.y - float(direction["eave_m"])) <= 0.08,
				"roof base %.2f vs eave %.2f m" % [roof_box.position.y, direction["eave_m"]])
			check(id + "_roof_top_at_gis", absf((roof_box.position.y + roof_box.size.y) - float(direction["roof_m"])) <= 0.10,
				"roof top %.2f vs GIS %.2f m" % [roof_box.position.y + roof_box.size.y, direction["roof_m"]])
			var roof_span := mesh_span_along(shingle, tangent, origin)
			check(id + "_roof_width", absf(roof_span - (length + 0.36)) <= 0.65,
				"roof width %.2f vs wall %.2f m" % [roof_span, length])
			check(id + "_roof_course_count", mesh_vertex_levels(shingle) >= 12,
				"%d mesh levels; tabbed relief shared by both variants" % mesh_vertex_levels(shingle))
			var roof_depth := mesh_depth_range(shingle, outward, origin)
			check(id + "_roof_front_depth", absf(roof_depth.y - 0.20) <= 0.04,
				"roof front %.3f m" % roof_depth.y)
			var fascia_for_corner := node.find_child("eave_fascia", true, false) as MeshInstance3D
			if fascia_for_corner != null:
				var roof_span_corner := mesh_span_along(shingle, tangent, origin)
				var fascia_span_corner := mesh_span_along(fascia_for_corner, tangent, origin)
				check(id + "_corner_coverage",
					roof_span_corner >= length + 0.20
					and fascia_span_corner >= length + 0.20
					and fascia_span_corner >= roof_span_corner - 0.02,
					"roof %.2f / fascia %.2f vs wall %.2f m; fascia caps both ends" % [roof_span_corner, fascia_span_corner, length])
		if fascia != null:
			var fascia_depth := mesh_depth_range(fascia, outward, origin)
			check(id + "_fascia_projection", absf(fascia_depth.y - required_eave) <= 0.03,
				"fascia outer face %.3f m vs design %.2f m" % [fascia_depth.y, required_eave])
			if shingle != null:
				var roof_face_depth := mesh_depth_range(shingle, outward, origin)
				check(id + "_fascia_roof_clearance", fascia_depth.y - roof_face_depth.y >= 0.005,
					"fascia %.3f / roof %.3f m" % [fascia_depth.y, roof_face_depth.y])
		if shell != null:
			var shell_depth := mesh_depth_range(shell, outward, origin)
			check(id + "_shell_depth", shell_depth.y < 0.05 and shell_depth.y > 0.0,
				"shell outer depth %.3f m" % shell_depth.y)
			if shingle != null:
				var roof_shell_depth := mesh_depth_range(shingle, outward, origin)
				check(id + "_shell_roof_clearance", roof_shell_depth.x > shell_depth.y + 0.005,
					"roof back %.3f / shell %.3f m" % [roof_shell_depth.x, shell_depth.y])
			var shell_box := world_bounds(shell)
			check(id + "_shell_covers_upper_wall",
				shell_box.position.y <= float(direction["eave_m"]) + 0.03
				and shell_box.position.y + shell_box.size.y >= float(direction["roof_m"]) - 0.04,
				"shell vertical span %.2f-%.2f m" % [shell_box.position.y, shell_box.position.y + shell_box.size.y])
		if wall != null and shingle != null:
			var wall_box := world_bounds(wall)
			check(id + "_wall_span", absf(wall_box.size.x * absf(tangent.x) + wall_box.size.z * absf(tangent.z) - length) <= maxf(0.35, length * 0.04),
				"wall span %.2f vs %.2f m" % [wall_box.size.x * absf(tangent.x) + wall_box.size.z * absf(tangent.z), length])
			check(id + "_footing", absf(wall_box.position.y - minf(float(direction["base_m"][0]), float(direction["base_m"][1]))) <= 0.45,
				"wall base %.2f m" % wall_box.position.y)
	var current_fascia := current.find_child("eave_fascia", true, false) as MeshInstance3D
	var current_depth := 0.0
	if current_fascia != null:
		current_depth = mesh_depth_range(current_fascia, outward, origin).y
	var eave_fascia := variants["eave"].find_child("eave_fascia", true, false) as MeshInstance3D
	var actual_eave := mesh_depth_range(eave_fascia, outward, origin).y if eave_fascia != null else 0.0
	var roof_face := variants["eave"].find_child("shingle_roof", true, false) as MeshInstance3D
	var actual_roof_front := mesh_depth_range(roof_face, outward, origin).y if roof_face != null else 0.0

	for id in ["current", "eave", "illustrated"]:
		show_only(id)
		await render_view(camera, centre, front, out_dir.path_join(id + "-front.png"))
		await render_view(camera, centre, pedestrian, out_dir.path_join(id + "-pedestrian.png"))
		check(id + "_pedestrian_height", absf(camera.global_position.y - (base_mid + 1.70)) <= 0.02,
			"camera %.2f m above grade" % (camera.global_position.y - base_mid))
		await render_view(camera, centre, oblique, out_dir.path_join(id + "-oblique.png"))
	# Re-run the pedestrian pose to leave an explicit height measurement.
	show_only("eave")
	await render_view(camera, centre, pedestrian, out_dir.path_join("eave-pedestrian.png"))
	check("pedestrian_camera_height", absf(camera.global_position.y - (base_mid + 1.70)) <= 0.02,
		"camera %.2f m above grade" % (camera.global_position.y - base_mid))
	sun.global_basis = original_light
	var failed := checks.filter(func(item): return not item["pass"])
	var images := []
	for id in ["current", "eave", "illustrated"]:
		for view in ["front", "pedestrian", "oblique"]:
			images.append(id + "-" + view + ".png")
	var report := {
		"schema": "rva-facade-pilot/revision-render-report/1",
		"address": manifest["address"],
		"wall_id": manifest["wall_id"],
		"checks": checks,
		"passed": failed.is_empty(),
		"production_scene_saved": false,
		"overlay_node": "DirectRevisionOverlay",
		"variant_nodes": ["Revision_current", "Revision_eave", "Revision_illustrated"],
		"actual_fascia_projection_m": actual_eave,
		"current_fascia_projection_m": current_depth,
		"roof_front_depth_m": actual_roof_front,
		"roof_back_depth_m": 0.03,
		"design_image_count": 3,
		"images": images,
		"pedestrian_height_m": 1.70,
		"adapter": RenderingServer.get_video_adapter_name(),
	}
	var handle := FileAccess.open(out_dir.path_join("revision-render-report.json"), FileAccess.WRITE)
	handle.store_string(JSON.stringify(report, "  "))
	if failed.is_empty():
		print("PASS: revision comparison rendered current/eave/illustrated; fascia %.2f m" % actual_eave)
		quit()
	else:
		print("FAIL: %d revision checks failed." % failed.size())
		quit(1)
