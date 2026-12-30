extends SceneTree
## Isolated before/after preview for the direct-photo trial of 200 N 21st.
##
##   RVA_DIRECT_ASSETS  directory holding facade_pilot_direct/manifest.json
##   RVA_DIRECT_OUT     directory for the before/after renders and report
##
## The production scene is instantiated, never saved.  Baseline and direct GLBs
## live under separate overlay nodes; hiding or freeing an overlay is reversible.
var world: Node3D
var baseline: Node3D
var direct: Node3D
var checks: Array = []

func _initialize() -> void:
	run.call_deferred()

func check(name: String, ok: bool, detail: String = "") -> void:
	checks.append({"check": name, "pass": ok, "detail": detail})
	if not ok:
		push_warning("DIRECT TRIAL CHECK FAILED: " + name + " " + detail)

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

func mesh_vertex_levels(node: MeshInstance3D) -> int:
	var arrays := node.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var levels := {}
	for vertex in vertices:
		levels[roundi((node.global_transform * vertex).y * 100.0)] = true
	return levels.size()

func mesh_span_along(node: MeshInstance3D, tangent: Vector3, origin: Vector3) -> float:
	var arrays := node.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var low := INF
	var high := -INF
	for vertex in vertices:
		var world_vertex := node.global_transform * vertex
		var u := (world_vertex - origin).dot(tangent)
		low = minf(low, u)
		high = maxf(high, u)
	return high - low

func load_glb(path: String) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		return null
	return document.generate_scene(state) as Node3D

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

func run() -> void:
	var asset_dir := OS.get_environment("RVA_DIRECT_ASSETS")
	var out_dir := OS.get_environment("RVA_DIRECT_OUT")
	if asset_dir.is_empty() or out_dir.is_empty():
		push_error("RVA_DIRECT_ASSETS and RVA_DIRECT_OUT are required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(asset_dir.path_join("manifest.json")))
	if manifest.is_empty() or manifest.get("assets", []).is_empty():
		push_error("direct trial manifest missing")
		quit(2)
		return
	var asset: Dictionary = manifest["assets"][0]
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
	var overlay := Node3D.new()
	overlay.name = "DirectTrialOverlay"
	world.add_child(overlay)
	baseline = load_glb("res://assets/facade_pilot/" + String(asset["baseline_glb"]).get_file())
	direct = load_glb("res://assets/facade_pilot_direct/" + String(asset["glb"]))
	check("baseline_loaded", baseline != null)
	check("direct_loaded", direct != null)
	if baseline == null or direct == null:
		push_error("could not load baseline or direct GLB")
		quit(1)
		return
	baseline.name = "DirectTrialBaseline"
	direct.name = "DirectTrialAfter"
	overlay.add_child(baseline)
	overlay.add_child(direct)
	var legs: Dictionary = asset["placement"]
	var tangent := Vector3(legs["tangent_xz"][0], 0, legs["tangent_xz"][1]).normalized()
	var outward := Vector3(legs["outward_xz"][0], 0, legs["outward_xz"][1]).normalized()
	var length: float = legs["length_m"]
	var base_mid: float = (float(legs["base_m"][0]) + float(legs["base_m"][1])) * 0.5
	var centre := Vector3(legs["origin_area"][0], base_mid,
		legs["origin_area"][1]) + tangent * (length * 0.5)
	# Camera y is grade + eye height, not the middle of a 7.4 m building.
	var pedestrian_eye := 1.70
	var pedestrian := {
		"offset": outward * 11.0 + tangent * 0.7 + Vector3.UP * pedestrian_eye,
		"target": Vector3(centre.x, base_mid + 2.1, centre.z),
		"fov": 58,
	}
	var front := {
		"offset": outward * 16.0 + Vector3.UP * pedestrian_eye,
		"target": Vector3(centre.x, base_mid + 2.4, centre.z),
		"fov": 48,
	}
	var oblique := {
		"offset": outward * (length * 0.9 + 4.0) + tangent * (length * 0.65) + Vector3.UP * 3.0,
		"target": Vector3(centre.x, base_mid + 3.0, centre.z),
		"fov": 52,
	}
	# Checks on the direct GLB only.
	var wall: MeshInstance3D = null
	for candidate in direct.find_children("*", "MeshInstance3D", true, false):
		if String(candidate.name).to_lower() == "wall":
			wall = candidate as MeshInstance3D
			break
	var shingle := direct.find_child("shingle_roof", true, false) as MeshInstance3D
	check("shingle_roof_present", shingle != null)
	check("eave_trim_present", direct.find_child("eave_fascia", true, false) != null
		and direct.find_child("gutter", true, false) != null)
	check("rake_edges_present", direct.find_child("rake_left", true, false) != null
		and direct.find_child("rake_right", true, false) != null)
	if shingle != null:
		var roof_box := world_bounds(shingle)
		check("roof_base_at_eave", absf(roof_box.position.y - float(legs["eave_m"])) <= 0.08,
			"roof base %.2f vs eave %.2f m" % [roof_box.position.y, legs["eave_m"]])
		check("roof_top_at_gis", absf((roof_box.position.y + roof_box.size.y) - float(legs["roof_m"])) <= 0.10,
			"roof top %.2f vs GIS %.2f m" % [roof_box.position.y + roof_box.size.y, legs["roof_m"]])
		var roof_origin := Vector3(legs["origin_area"][0], 0, legs["origin_area"][1])
		var roof_span := mesh_span_along(shingle, tangent, roof_origin)
		check("roof_width_matches_wall", absf(roof_span - (length + 0.36)) <= 0.60,
			"roof width %.2f vs wall %.2f m" % [roof_span, length])
		var roof_slope := mesh_span_along(shingle, outward, roof_origin)
		check("roof_is_sloped", roof_box.size.y > 2.0 and roof_slope >= 0.45,
			"roof rise %.2f m, recede %.2f m" % [roof_box.size.y, roof_slope])
		var mesh_levels := mesh_vertex_levels(shingle)
		check("roof_course_count", mesh_levels >= 12,
			"%d mesh levels / %d manifest courses" % [mesh_levels, int(asset["roof"]["courses"])])
	else:
		check("roof_base_at_eave", false, "shingle_roof missing")
		check("roof_top_at_gis", false, "shingle_roof missing")
		check("roof_width_matches_wall", false, "shingle_roof missing")
		check("roof_is_sloped", false, "shingle_roof missing")
		check("roof_course_count", false, "shingle_roof missing")
	if wall != null:
		var wall_box := world_bounds(wall)
		var span := wall_box.size.x * absf(tangent.x) + wall_box.size.z * absf(tangent.z)
		check("wall_span", absf(span - length) <= max(0.35, length * 0.04),
			"wall span %.2f vs %.2f m" % [span, length])
		var base_low: float = min(float(legs["base_m"][0]), float(legs["base_m"][1]))
		check("footing", absf(wall_box.position.y - base_low) <= 0.45,
			"wall base %.2f vs survey %.2f m" % [wall_box.position.y, base_low])
	else:
		check("wall_span", false, "wall mesh missing")
		check("footing", false, "wall mesh missing")
	var door := direct.find_child("door_01_glass", true, false) as Node3D
	var door_data: Dictionary = {}
	for opening in asset["openings"]:
		if opening["kind"] == "door":
			door_data = opening
			break
	if door != null and not door_data.is_empty():
		var anchor := Vector3(legs["origin_area"][0], door.global_position.y, legs["origin_area"][1])
		var actual_u := (door.global_position - anchor).dot(tangent) - float(door_data["w_m"]) * 0.5
		check("door_station", absf(actual_u - float(door_data["u_m"])) <= 0.45,
			"door edge u %.2f vs profile %.2f m" % [actual_u, door_data["u_m"]])
	else:
		check("door_station", false, "door_01_glass missing or profile has no door")
	baseline.show()
	direct.hide()
	await render_view(camera, centre, pedestrian, out_dir.path_join("pedestrian-before.png"))
	check("pedestrian_camera_height", absf(camera.global_position.y - (base_mid + pedestrian_eye)) <= 0.02,
		"camera %.2f m above grade" % (camera.global_position.y - base_mid))
	baseline.hide()
	direct.show()
	await render_view(camera, centre, pedestrian, out_dir.path_join("pedestrian-after.png"))
	baseline.show()
	direct.hide()
	await render_view(camera, centre, front, out_dir.path_join("front-before.png"))
	baseline.hide()
	direct.show()
	await render_view(camera, centre, front, out_dir.path_join("front-after.png"))
	await render_view(camera, centre, oblique, out_dir.path_join("oblique-after.png"))
	sun.global_basis = original_light
	var failed := checks.filter(func(item): return not item["pass"])
	var report := {
		"schema": "rva-facade-pilot/direct-render-report/1",
		"address": asset["address"],
		"wall_id": asset["wall_id"],
		"checks": checks,
		"passed": failed.is_empty(),
		"production_scene_saved": false,
		"overlay_node": "DirectTrialOverlay",
		"baseline_node": "DirectTrialBaseline",
		"after_node": "DirectTrialAfter",
		"adapter": RenderingServer.get_video_adapter_name(),
	}
	var handle := FileAccess.open(out_dir.path_join("direct-render-report.json"), FileAccess.WRITE)
	handle.store_string(JSON.stringify(report, "  "))
	if failed.is_empty():
		print("PASS: direct facade trial rendered before/after.")
		quit()
	else:
		print("FAIL: %d direct facade checks failed." % failed.size())
		quit(1)