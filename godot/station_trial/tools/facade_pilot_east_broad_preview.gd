extends SceneTree
## Reversible preview of the facade pilot GLBs in the real free-drive world.
##
##   RVA_EB_ASSETS  directory holding manifest.json + *.glb
##   RVA_EB_OUT     directory for renders and render-report.json
##
## The production scene is only instantiated: nothing is saved, no existing
## node is edited, and every pilot node lives under "FacadePilotOverlay" so the
## overlay can be removed by freeing one node. Collision is added inside that
## overlay only; the world keeps its own collisions untouched.
var world: Node3D
var overlay: Node3D
var checks: Array = []

func _initialize() -> void:
	run.call_deferred()

func check(name: String, ok: bool, detail: String = "") -> void:
	checks.append({"check": name, "pass": ok, "detail": detail})
	if not ok:
		push_warning("PILOT CHECK FAILED: " + name + " " + detail)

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

func run() -> void:
	var asset_dir := OS.get_environment("RVA_EB_ASSETS")
	var out_dir := OS.get_environment("RVA_EB_OUT")
	if asset_dir.is_empty() or out_dir.is_empty():
		push_error("RVA_EB_ASSETS and RVA_EB_OUT are required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(asset_dir.path_join("manifest.json")))
	if manifest.is_empty():
		push_error("pilot manifest missing")
		quit(2)
		return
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
	# Neutral review light: the production sun is warm and leaves a painted
	# façade reading brown in the comparison render.
	sun.light_color = Color(1.0, 1.0, 1.0)
	sun.light_energy = 1.15
	sun.global_basis = Basis.looking_at(-Vector3(-0.45, -0.72, 0.42).normalized(), Vector3.UP)
	for direction in [Vector3(0.35, -0.55, 0.75), Vector3(-0.35, -0.55, -0.75)]:
		var fill := DirectionalLight3D.new()
		fill.light_color = Color(1.0, 0.98, 0.95)
		fill.light_energy = 0.42
		world.add_child(fill)
		fill.global_basis = Basis.looking_at(-direction.normalized(), Vector3.UP)
	overlay = Node3D.new()
	overlay.name = "FacadePilotOverlay"
	world.add_child(overlay)
	var results := []
	for asset: Dictionary in manifest["assets"]:
		# Runtime glTF load: the preview never depends on the editor import cache,
		# so adding or rebuilding a GLB cannot leave a stale import behind.
		var gltf_path := asset_dir.path_join(String(asset["glb"]))
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		var error := document.append_from_file(gltf_path, state)
		var instance: Node3D = null
		if error == OK:
			instance = document.generate_scene(state) as Node3D
		if instance == null:
			check("load_" + String(asset["glb"]), false, "glTF append error %d" % error)
			continue
		var evidence_class := String(asset.get("evidence_class", ""))
		check("evidence_" + String(asset["wall_id"]),
			evidence_class in ["registered_rectification", "partial_rectification"],
			evidence_class if evidence_class != "" else "missing")
		var labelled := true
		for opening: Dictionary in asset["openings"]:
			if not String(opening.get("evidence", "")) in ["observed", "estimated", "unknown"]:
				labelled = false
		check("opening_evidence_" + String(asset["wall_id"]), labelled,
			"every opening must carry an observed/estimated/unknown label")
		instance.name = "east_broad_" + String(asset["wall_id"]).replace("/", "_")
		overlay.add_child(instance)
		var legs: Dictionary = asset["placement"]
		var tangent := Vector3(legs["tangent_xz"][0], 0, legs["tangent_xz"][1]).normalized()
		var outward := Vector3(legs["outward_xz"][0], 0, legs["outward_xz"][1]).normalized()
		# Lift the overlay clear of the production massing box.  0.35 m is still
		# reversible and leaves the surveyed footprint authoritative.
		instance.position = outward * 0.35
		var leg_length: float = legs["length_m"]
		var centre := Vector3(legs["origin_area"][0], 0, legs["origin_area"][1]) + tangent * (leg_length * 0.5)
		var base_mid: float = (float(legs["base_m"][0]) + float(legs["base_m"][1])) * 0.5
		var roof: float = legs["roof_m"]
		# Keep the placement at grade.  The old midpoint centre put the
		# "pedestrian" camera several metres above the pavement.
		centre.y = base_mid
		# Collision inside the overlay only: the world's own collision is untouched.
		var bounds := world_bounds(instance)
		var body := StaticBody3D.new()
		body.name = "pilot_collision"
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = bounds.size
		shape.shape = box
		body.add_child(shape)
		instance.add_child(body)
		body.global_position = bounds.get_center()
		# Span and footing are measured on the wall slab, not on the plinth or roof.
		var wall_node: MeshInstance3D = null
		for candidate in instance.find_children("*", "MeshInstance3D", true, false):
			if String(candidate.name).to_lower().begins_with("wall"):
				wall_node = candidate as MeshInstance3D
				break
		var wall_box := world_bounds(wall_node) if wall_node != null else bounds
		var span := wall_box.size.x * absf(tangent.x) + wall_box.size.z * absf(tangent.z)
		check("span_" + String(asset["wall_id"]),
			absf(span - leg_length) <= max(0.35, leg_length * 0.04),
			"wall span %.2f vs %.2f m" % [span, leg_length])
		# The slab bottom follows the grade, so the lowest corner is the lower
		# of the two surveyed base heights, not their midpoint.
		var base_low: float = min(float(legs["base_m"][0]), float(legs["base_m"][1]))
		check("footing_" + String(asset["wall_id"]),
			absf(wall_box.position.y - base_low) <= 0.45,
			"wall base %.2f vs survey %.2f m" % [wall_box.position.y, base_low])
		# Mirror check: the modelled door must sit at its measured station along
		# the wall, measured on the left-to-right axis of the profile.
		var door_name := ""
		var door_u := 0.0
		var door_w := 0.0
		for opening: Dictionary in asset["openings"]:
			if String(opening["kind"]) == "door":
				door_name = String(opening["name"]) + "_glass"
				door_u = float(opening["u_m"])
				door_w = float(opening["w_m"])
				break
		var door := instance.find_child(door_name, true, false) as Node3D
		if door != null:
			var anchor := Vector3(legs["origin_area"][0], door.global_position.y, legs["origin_area"][1])
			var actual_u := (door.global_position - anchor).dot(tangent) - door_w * 0.5
			check("mirror_" + String(asset["wall_id"]), absf(actual_u - door_u) <= 0.45,
				"door edge u %.2f vs manifest %.2f m" % [actual_u, door_u])
		else:
			check("mirror_" + String(asset["wall_id"]), false, "door node missing")
		var views := [
			{"name": "front", "offset": outward * min(18.0, leg_length * 0.6 + 6.0) + Vector3.UP * 1.70,
			 "target": Vector3(centre.x, base_mid + 2.2, centre.z), "fov": 55},
			{"name": "oblique", "offset": (outward * (leg_length * 0.7 + 3.0) + tangent * (leg_length * 0.55) + Vector3.UP * (roof - base_mid) * 0.9),
			 "target": Vector3(centre.x, base_mid + 2.5, centre.z), "fov": 50},
			{"name": "pedestrian", "offset": outward * max(8.0, leg_length * 0.85 + 3.0) + tangent * (leg_length * 0.42) + Vector3.UP * 1.70,
			 "target": Vector3(centre.x, base_mid + 1.70, centre.z), "fov": 62},
		]
		for view: Dictionary in views:
			camera.global_position = centre + view["offset"]
			camera.look_at(view["target"], Vector3.UP)
			camera.fov = view["fov"]
			var layers: Node = world.get_node_or_null("GISLayers")
			if layers != null:
				layers.load_now(centre)
			for i in range(10):
				await process_frame
			await RenderingServer.frame_post_draw
			var file: String = out_dir.path_join(String(asset["wall_id"]).replace("/", "_") + "_" + view["name"] + ".png")
			if root.get_texture().get_image().save_png(file) != OK:
				check("render_" + view["name"], false, file)
			if view["name"] == "pedestrian":
				check("pedestrian_height_" + String(asset["wall_id"]),
					absf(camera.global_position.y - (base_mid + 1.70)) <= 0.02,
					"pedestrian camera %.2f m above grade" % (camera.global_position.y - base_mid))
		# Same camera without the overlay, for the contact sheet's before column.
		instance.hide()
		camera.global_position = centre + outward * min(18.0, leg_length * 0.6 + 6.0) + Vector3.UP * 1.70
		camera.look_at(Vector3(centre.x, base_mid + 2.2, centre.z), Vector3.UP)
		camera.fov = 55
		for i in range(4):
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(
			out_dir.path_join(String(asset["wall_id"]).replace("/", "_") + "_front_before.png"))
		instance.show()
		results.append({
			"wall_id": asset["wall_id"],
			"address": asset["address"],
			"side": asset["side"],
			"evidence_class": asset.get("evidence_class", "missing"),
			"unknown_fraction": asset.get("unknown_fraction", 0.0),
			"bounds": {"position": [bounds.position.x, bounds.position.y, bounds.position.z],
				"size": [bounds.size.x, bounds.size.y, bounds.size.z]},
			"objects": asset["objects"].size(),
			"counts": asset["counts"],
			"views": views.map(func(view): return view["name"]),
		})
	sun.global_basis = original_light
	var failed := checks.filter(func(item): return not item["pass"])
	var report := {
		"schema": "rva-facade-pilot/render-report/1",
		"assets": results,
		"checks": checks,
		"passed": failed.is_empty(),
		"production_scene_saved": false,
					"production_collisions_modified": false,
		"overlay_presentation_offset_m": 0.35,
		"overlay_node": "FacadePilotOverlay",
		"adapter": RenderingServer.get_video_adapter_name(),
	}
	var handle := FileAccess.open(out_dir.path_join("render-report.json"), FileAccess.WRITE)
	handle.store_string(JSON.stringify(report, "  "))
	if failed.is_empty():
		print("PASS: facade pilot preview rendered %d assets." % results.size())
		quit()
	else:
		print("FAIL: %d facade pilot checks failed." % failed.size())
		quit(1)
