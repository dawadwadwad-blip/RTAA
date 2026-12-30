extends SceneTree

func _initialize() -> void:
	var world := preload("res://assets/rva_gis/pilot/richmond_free_drive.tscn").get_state()
	var stream := preload("res://tools/gis_pilot_stream.gd").new()
	stream.name = "GISLayers"
	stream.preview_focus = Vector3(-1045,49,-839)
	var cells: Array = []
	for i in world.get_node_count():
		if world.get_node_name(i) != &"GISLayers": continue
		for j in world.get_node_property_count(i):
			if world.get_node_property_name(i,j)==&"cells":
				cells = world.get_node_property_value(i,j)
	for cell in cells:
		if cell.path.ends_with("buildings_rva_shockoe_slip_em003_np001.scn") or cell.path.ends_with("buildings_rva_shockoe_slip_em002_np001.scn"):
			stream.cells.append({"path":cell.path,"bounds":cell.bounds,"kind":"buildings"})
	root.add_child.call_deferred(stream)
	var campus := preload("res://tools/vcu_health_campus.gd").new()
	root.add_child.call_deferred(campus)
	await process_frame
	await physics_frame
	await physics_frame
	var civic := campus.get_node_or_null("CivicLandmarks")
	if not civic:
		printerr("Missing civic landmarks")
		quit(1)
		return
	var state := root.world_3d.direct_space_state
	for center: Vector3 in [Vector3(-1044.6,48,-839.36),Vector3(-975.34,49,-936.61),Vector3(-985.6,52,-1079.11)]:
		var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(center+Vector3.UP*115,center-Vector3.UP*6,17))
		if hit.is_empty() or not civic.is_ancestor_of(hit.collider):
			printerr("Missing collision at ",center)
			quit(1)
			return
		print("Civic collision ",hit.position)
	for cycle in 2:
		var q := Vector3(-1044.6,48.81,-839.36)+Vector3(-0.62,0,0.785)*24
		var porch := state.intersect_ray(PhysicsRayQueryParameters3D.create(q+Vector3.UP*10,q,17))
		if stream.loaded_paths().size()!=2 or porch.is_empty() or not civic.is_ancestor_of(porch.collider) or absf(porch.position.y-51.51)>0.05:
			printerr("Portico blocked on cycle ",cycle, " ",porch)
			quit(1)
			return
		var henry := campus.get_node("PatrickHenryBuilding")
		for sample in [[0,5,80.3],[28,0,74.7],[31.5,0,69.1],[0,-6,82.89]]:
			var center: Vector3 = Vector3(-901.89,100,-879.65)+Vector3(0.774,0,0.633)*sample[0]+Vector3(-0.633,0,0.774)*sample[1]
			var roof := state.intersect_ray(PhysicsRayQueryParameters3D.create(center,center-Vector3.UP*60,17))
			if roof.is_empty() or not henry.is_ancestor_of(roof.collider) or absf(roof.position.y-sample[2])>0.12:
				printerr("Missing Patrick Henry tier ",sample," on cycle ",cycle," ",roof)
				quit(1)
				return
		if cycle==0:
			stream.load_now(Vector3.ZERO)
			await physics_frame
			stream.load_now(stream.preview_focus)
			await physics_frame
			await physics_frame
	print("PASS: four landmark cores, stepped roof and portico after reload")
	quit()
