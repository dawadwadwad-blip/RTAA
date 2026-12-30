extends SceneTree
## Exercise the optional baked visual graph and F6 in the actual offline world.
var report := {"passed":false,"offline":false,"zero_added_collisions":false,"f6_cycle":false}

func _initialize() -> void:
	verify.call_deferred()

func fail(message: String) -> void:
	push_error(message)
	quit(1)

func verify() -> void:
	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	# Audit the historical shell geometry separately from the newer landmark.
	# verify_free_drive.gd exercises the normal production replacement.
	if world.has_meta("north22_studio"):
		world.remove_meta("north22_studio")
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	var layer: Node = driver.facades
	if layer == null or layer.visual == null:
		fail("The baked Church Hill visual graph was not loaded.")
		return
	var cells: Array = layer.visual.get_meta("facade_chunks",[])
	if cells.is_empty():
		fail("No facade chunks are indexed.")
		return
	var reviewed_finishes := {}
	var comparison_finishes := {}
	var comparison_only_walls := []
	var visual_roofs := []
	var upper_plateaus := []
	var blue_sections := []
	var sampled_roofs := []
	var sampled_fronts := {}
	for cell: Dictionary in cells:
		if not str(cell.path).begins_with("res://assets/church_hill_facades/chunks/") or not ResourceLoader.exists(cell.path):
			fail("A facade chunk is missing or external.")
			return
		var chunk: Node = (load(cell.path) as PackedScene).instantiate()
		if not chunk.find_children("*","CollisionObject3D",true,false).is_empty() or not chunk.find_children("*","HTTPRequest",true,false).is_empty():
			chunk.free()
			fail("Visual chunks must contain no physics objects or HTTP clients.")
			return
		for node: Node3D in chunk.find_children("*","Node3D",true,false):
			if node.has_meta("reviewed_visual_roof"):
				var roof: Dictionary = node.get_meta("reviewed_visual_roof")
				var mesh_top := -INF
				for piece: MeshInstance3D in node.get_children():
					mesh_top = maxf(mesh_top,piece.get_aabb().end.y+piece.position.y)
				if cell.variant!="Hybrid" or absf(mesh_top-roof.roof_m)>.006 or roof.roof_m<=roof.prior_roof_m:
					chunk.free()
					fail("Measured visual roof did not match its Hybrid-only plan.")
					return
				visual_roofs.append(roof)
			if node.has_meta("sampled_raised_roof"):
				var roof: Dictionary = node.get_meta("sampled_raised_roof")
				var top := -INF
				for mesh: MeshInstance3D in node.get_children():
					top = maxf(top, mesh.get_aabb().end.y + mesh.position.y)
				if (cell.variant != "Hybrid" or absf(top - roof.roof_m) > .006 or node.get_child_count() != 2
						or absf(horizontal_area(node.get_child(0).mesh) - roof.area_m2) > .06):
					chunk.free()
					fail("Sampled roof geometry or comparison mode disagrees with the plan")
					return
				sampled_roofs.append(roof)
			if node.has_meta("sampled_roof_front"):
				var frontage: Dictionary = node.get_meta("sampled_roof_front")
				if cell.variant != "Hybrid" or sampled_fronts.has(frontage.wall_id) or node.get_child_count() == 0:
					chunk.free()
					fail("Sampled roof frontage is missing or duplicated")
					return
				sampled_fronts[frontage.wall_id] = frontage
			if node.has_meta("reviewed_upper_plateau"):
				var plateau: Dictionary = node.get_meta("reviewed_upper_plateau")
				var area := upper_cap_area(node,plateau.roof_m)
				if (cell.variant!="Hybrid" or absf(area-plateau.area_m2)>.04
						or not plateau.lower_roof_m<plateau.roof_m or not plateau.roof_m<plateau.prior_roof_m):
					chunk.free()
					fail("Two-level roof area or heights disagree with the plan")
					return
				upper_plateaus.append(plateau)
			if node.has_meta("reviewed_blue_sections"):
				var blue: Dictionary = node.get_meta("reviewed_blue_sections")
				var mesh_top := -INF
				var roof_top: float = blue.eaves_y_m[2][1]
				for part: MeshInstance3D in node.get_children():
					mesh_top = maxf(mesh_top,part.get_aabb().end.y+part.position.y)
				if (cell.variant!="Hybrid" or absf(mesh_top-roof_top)>.006 or blue.sections!=4
						or upper_cap_area(node,blue.eaves_y_m[1][0])<20.0):
					chunk.free()
					fail("Blue-house cap heights or level frontage disagree with the plan")
					return
				blue_sections.append(blue)
			if cell.variant == "PhotoTrial" and node.has_meta("source_wall_id"):
				comparison_only_walls.append(node.get_meta("source_wall_id"))
			if not node.has_meta("reviewed_finish"):
				continue
			var metadata: Dictionary = node.get_meta("reviewed_finish")
			var finish_records := comparison_finishes if cell.variant=="OriginalHeight" else reviewed_finishes
			if finish_records.has(metadata.wall_id):
				chunk.free()
				fail("Duplicate reviewed finish for "+metadata.wall_id)
				return
			for piece: MeshInstance3D in node.get_children():
				var bounds: AABB = piece.get_aabb()
				if bounds.end.z + piece.position.z > metadata.projection_budget_m + .002:
					chunk.free()
					fail("Finish projects past its clearance allowance on "+metadata.wall_id)
					return
			finish_records[metadata.wall_id] = {"style":metadata.style,"projection_budget_m":metadata.projection_budget_m}
		chunk.free()
	if blue_sections.size()!=int(layer.visual.get_meta("reviewed_blue_roofs",0)):
		fail("Missing or duplicate blue-house roof.")
		return
	if upper_plateaus.size()!=int(layer.visual.get_meta("reviewed_upper_plateaus",0)):
		fail("Missing or duplicate split roof plateaus.")
		return
	if visual_roofs.size()!=int(layer.visual.get_meta("reviewed_visual_roofs",0)):
		fail("Missing or duplicate visual roof sectors.")
		return
	if sampled_roofs.size() != int(layer.visual.get_meta("sampled_raised_roofs", 0)):
		fail("Missing or duplicate sampled roof")
		return
	for front: Dictionary in sampled_fronts.values():
		if not sampled_roofs.any(func(roof: Dictionary) -> bool:
				return roof.building_id == front.building_id and roof.prior_roof_m < front.eave_m and front.eave_m <= roof.roof_m):
			fail("Sampled frontage does not join a validated roof")
			return
	for roof: Dictionary in sampled_roofs:
		var start := Vector3(roof.probe_xz[0], roof.roof_m + 1.0, roof.probe_xz[1])
		world.get_node("GISLayers").load_now(start)
		layer.set_focus(start)
		layer.set_mode(2)
		await physics_frame
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(start, Vector3(start.x, roof.prior_roof_m - 2.0, start.z), 1)
		var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or absf(hit.position.y - roof.prior_roof_m) > .025:
			fail("Sampled roof changed the original collision height")
			return
		roof["collision_roof_y"] = hit.position.y
	for wall_id: String in comparison_finishes:
		if not sampled_fronts.has(wall_id) and reviewed_finishes.get(wall_id)!=comparison_finishes[wall_id]:
			fail("A comparison-only finish differs from the Hybrid finish decision.")
			return
	var short_roofs: Array = await verify_short_roofs(world,layer)
	if short_roofs.size()!=layer.visual.get_meta("short_roof_reports",[]).size():
		fail("A baked shorter visual shell failed geometry or streaming verification.")
		return
	report["short_roofs"] = short_roofs
	layer.set_mode(0)
	if layer.visual.get_children().any(func(item: Node3D) -> bool: return item.visible):
		fail("Mode A did not restore the unmodified baseline.")
		return
	driver.story.opened = false
	driver.tour.map.is_open = false
	for expected in [1,2,3,0]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_F6
		event.pressed = true
		layer._unhandled_key_input(event)
		if layer.mode != expected:
			fail("F6 failed to cycle all four modes.")
			return
		layer.set_focus(Vector3(28,50,-40))
		await process_frame
		if layer.visual.get_node("Photographic").visible != (expected in [1,2]) or layer.visual.get_node("Hybrid").visible != (expected==2):
			fail("Mode visibility was inconsistent.")
			return
		var trial: Node3D = layer.visual.get_node_or_null("PhotoTrial")
		if trial != null and trial.visible != (expected == 1):
			fail("The experimental photo wall was shown outside Photo mode.")
			return
	if not world.find_children("*","HTTPRequest",true,false).is_empty():
		fail("Unexpected runtime HTTP client.")
		return
	var errors := []
	for probe: Dictionary in layer.visual.get_meta("wall_geometry_probes",[]):
		world.get_node("GISLayers").load_now(probe.point)
		await physics_frame
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(probe.point+probe.normal*0.3,probe.point-probe.normal*0.3,1)
		var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or probe.point.distance_to(hit.position) > 0.08:
			fail("Photographic source wall disagrees with the existing collision shell: "+probe.wall_id)
			return
		errors.append(probe.point.distance_to(hit.position))
	report["source_shell_alignment_errors_m"] = errors
	report["reviewed_finish_walls"] = reviewed_finishes
	report["comparison_only_photo_walls"] = comparison_only_walls
	report["visual_roofs"] = visual_roofs
	report["upper_plateaus"] = upper_plateaus
	report["blue_sections"] = blue_sections
	report["sampled_raised_roofs"] = sampled_roofs
	report["sampled_roof_fronts"] = sampled_fronts
	report.merge({"passed":true,"offline":true,"zero_added_collisions":true,"f6_cycle":true,"chunks":cells.size(),"photographic_walls":layer.visual.get_meta("photographic_walls",0)},true)
	var path := OS.get_environment("RVA_FACADE_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path,FileAccess.WRITE)
		file.store_string(JSON.stringify(report,"  "))
	print("PASS: Offline facade chunks, zero added physics, and four-mode F6 cycle.")
	quit()


func horizontal_area(mesh: ArrayMesh) -> float:
	var area := 0.0
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in range(0, vertices.size(), 3):
		area += absf((vertices[i + 1] - vertices[i]).cross(vertices[i + 2] - vertices[i]).y) * .5
	return area


func verify_short_roofs(world: Node3D, layer: Node) -> Array:
	var reports: Array = layer.visual.get_meta("short_roof_reports",[])
	var entries: Array = layer.visual.get_meta("short_roof_meshes",[])
	var result := []
	if reports.is_empty():
		return result
	var stream: Node = world.get_node("GISLayers")
	var outlines := {}
	for roof: Dictionary in reports:
		var polygon := PackedVector2Array()
		for raw: Array in roof.outline_xz:
			polygon.append(Vector2(raw[0],raw[1]))
		outlines[roof.building_id] = polygon
	for roof: Dictionary in reports:
		var polygon: PackedVector2Array = outlines[roof.building_id]
		var center := Vector2.ZERO
		for vertex in polygon:
			center += vertex
		center /= float(polygon.size())
		if not Geometry2D.is_point_in_polygon(center,polygon):
			return []
		var at := Vector3(center.x,roof.roof_m,center.y)
		var anchors := entries.filter(func(entry: Dictionary) -> bool: return entry.cell==roof.cell)
		layer.set_mode(0)
		stream.load_now(at)
		var cell: Node3D = stream.resident_layer(roof.cell)
		if cell == null:
			return []
		var shell: MeshInstance3D
		var original_meshes := {}
		for entry: Dictionary in anchors:
			var candidate := cell.get_node_or_null(entry.node) as MeshInstance3D
			if candidate == null:
				return []
			original_meshes[entry.node] = candidate.mesh
			if not candidate.find_children("*","CollisionShape3D",true,false).is_empty():
				shell = candidate
		if shell == null:
			return []
		var original := shell.mesh as ArrayMesh
		var physics_shape: CollisionShape3D = shell.find_children("*","CollisionShape3D",true,false)[0]
		var shape_resource := physics_shape.shape
		layer.set_mode(2)
		var replacement := shell.mesh as ArrayMesh
		if replacement == null or replacement==original or physics_shape.shape!=shape_resource:
			return []
		for entry: Dictionary in anchors:
			var swapped := cell.get_node_or_null(entry.node) as MeshInstance3D
			if entry.mesh.is_empty() and swapped.mesh!=null:
				return []
			if not entry.mesh.is_empty() and (swapped.mesh==null or swapped.mesh.resource_path!=entry.mesh):
				return []
		var siblings := reports.filter(func(item: Dictionary) -> bool: return item.cell==roof.cell)
		var changed := verify_shell_vertices(shell.global_transform,original,replacement,roof.building_id,siblings,outlines)
		if changed < 3:
			return []
		await physics_frame
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(Vector3(at.x,roof.prior_roof_m+.25,at.z),at,1)
		var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or absf(hit.position.y-roof.prior_roof_m)>.025 or hit.collider!=physics_shape.get_parent():
			return []
		for variant: int in [1,3,0]:
			layer.set_mode(variant)
			if shell.mesh!=original or physics_shape.shape!=shape_resource:
				return []
			for entry: Dictionary in anchors:
				if cell.get_node(entry.node).mesh!=original_meshes[entry.node]:
					return []
		layer.set_mode(2)
		var shell_name: NodePath = cell.get_path_to(shell)
		stream.load_now(Vector3(100000,0,100000))
		if stream.resident_layer(roof.cell)!=null:
			return []
		stream.load_now(at)
		var reattached: Node3D = stream.resident_layer(roof.cell)
		if reattached==null or reattached==cell:
			return []
		var swapped := reattached.get_node_or_null(shell_name) as MeshInstance3D
		if swapped==null or not swapped.has_meta("prior_visual_mesh") or swapped.mesh.resource_path!=replacement.resource_path:
			return []
		var details := roof.duplicate()
		details.merge({"edited_vertices_checked":changed,"collision_roof_y":hit.position.y,
			"original_mesh_restored":true,"reattachment_verified":true})
		result.append(details)
	return result


func verify_shell_vertices(placement: Transform3D, prior: ArrayMesh, replacement: ArrayMesh,
		building_id: String, roofs: Array, outlines: Dictionary) -> int:
	if prior.get_surface_count()!=replacement.get_surface_count():
		return 0
	var old_metadata: Array = prior.get("_surfaces")
	var new_metadata: Array = replacement.get("_surfaces")
	var moved := 0
	for surface in prior.get_surface_count():
		var original := prior.surface_get_arrays(surface)
		var updated := replacement.surface_get_arrays(surface)
		if (original[Mesh.ARRAY_INDEX]!=updated[Mesh.ARRAY_INDEX]
				or old_metadata[surface].get("lods",[])!=new_metadata[surface].get("lods",[])):
			return 0
		var before: PackedVector3Array = original[Mesh.ARRAY_VERTEX]
		var after: PackedVector3Array = updated[Mesh.ARRAY_VERTEX]
		if before.size()!=after.size():
			return 0
		for i in before.size():
			if before[i].distance_to(after[i])<.0005:
				continue
			var a := placement*before[i]
			var b := placement*after[i]
			if Vector2(a.x,a.z).distance_to(Vector2(b.x,b.z))>.0005:
				return 0
			var at := Vector2(a.x,a.z)
			var matches := roofs.filter(func(roof: Dictionary) -> bool:
				return (absf(a.y-roof.prior_roof_m)<=.012 and absf(b.y-roof.roof_m)<=.002 and
					point_on_outline(at,outlines[roof.building_id])))
			if matches.size()!=1:
				return 0
			if matches[0].building_id==building_id:
				moved += 1
	return moved


func point_on_outline(at: Vector2, polygon: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(at,polygon):
		return true
	for edge in polygon.size():
		var nearest := Geometry2D.get_closest_point_to_segment(at,polygon[edge],polygon[(edge+1)%polygon.size()])
		if nearest.distance_to(at)<.02:
			return true
	return false

func upper_cap_area(frame: Node3D, height: float) -> float:
	var area := 0.0
	for piece: MeshInstance3D in frame.get_children():
		var faces := piece.mesh.get_faces()
		for i in range(0,faces.size(),3):
			var a := piece.transform*faces[i]
			var b := piece.transform*faces[i+1]
			var c := piece.transform*faces[i+2]
			if absf(a.y-height)<.006 and absf(b.y-height)<.006 and absf(c.y-height)<.006:
				area += absf((b-a).cross(c-a).y)*.5
	return area
