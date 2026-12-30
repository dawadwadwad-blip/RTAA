extends RefCounted
## Offline edits of the imported visual mesh. Physics remains attached to its original shape.
const Y_TOLERANCE := 0.012
const EDGE_TOLERANCE := 0.018
const OUTPUT := "res://assets/church_hill_facades/chunks"


static func point(row: Array) -> Vector2:
	return Vector2(row[0], row[1])


static func prepare(record: Dictionary, building: Dictionary) -> Dictionary:
	if not is_equal_approx(record.prior_roof_m, building.roof_m):
		return {}
	var outline := PackedVector2Array()
	var edges := []
	for raw: Array in record.outline_xz:
		outline.append(point(raw))
	var ring: Array = building.footprint_xz.coordinates[0]
	if outline.size() != ring.size() - 1 or outline.size() < 3:
		return {}
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i+1)%outline.size()]
		if not a.is_equal_approx(point(ring[i])) or a.distance_to(b) < EDGE_TOLERANCE:
			return {}
		edges.append({"a":a, "b":b, "length":a.distance_to(b), "seen":0.0})
	var next_y: float = record.roof_m
	var prior_y: float = record.prior_roof_m
	var change := next_y-prior_y
	if not is_finite(next_y) or absf(change) < 1.0 or absf(change) > 12.0:
		return {}
	if change > 0.0 and (not record.get("allow_raise",false) or record.get("evidence") != "registered_lidar_single_band"):
		return {}
	var longest: Dictionary = edges[0]
	for wall: Dictionary in building.walls:
		if next_y < maxf(wall.base_m[0],wall.base_m[1])+2.1:
			return {}
	for edge: Dictionary in edges:
		if edge.length > longest.length:
			longest = edge
	var bounds := Rect2(outline[0],Vector2.ZERO)
	for p in outline:
		bounds = bounds.expand(p)
	return {"record":record,"edges":edges,"outline":outline,"bounds":bounds,
		"roof_area":0.0,"roof_triangles":0,"wall_triangles":0,"removed_sign_triangles":0,
		"longest":longest,"shell_path":""}


static func on_edge(p: Vector2, edge: Dictionary, tolerance: float) -> bool:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p,edge.a,edge.b)) <= tolerance


static func modify(mesh: ArrayMesh, placement: Transform3D, targets: Array,
		path: String, signs: bool, replace_shell: bool = false) -> Dictionary:
	var output := ArrayMesh.new()
	var changed := false
	var source_surfaces: Array = mesh.get("_surfaces")
	var lod_tables := []
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var texture: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var moved := {}
		var untouched := {}
		var removed := {}
		var world := PackedVector3Array()
		world.resize(vertices.size())
		for i in vertices.size():
			world[i] = placement * vertices[i]
		if indices.is_empty() or mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return {"error":"Unexpected imported building surface"}
		for at in range(0,indices.size(),3):
			var ids := [indices[at],indices[at+1],indices[at+2]]
			var samples := [world[ids[0]],world[ids[1]],world[ids[2]]]
			var flat := [Vector2(samples[0].x,samples[0].z),Vector2(samples[1].x,samples[1].z),
				Vector2(samples[2].x,samples[2].z)]
			var matched := {}
			var top: Array[int] = []
			for target: Dictionary in targets:
				if not target.bounds.grow(.07).has_point((flat[0]+flat[1]+flat[2])/3.0):
					continue
				var roof: Dictionary = target.record
				if signs:
					var edge: Dictionary = target.longest
					var mid: Vector2 = (edge.a+edge.b)*.5
					# The original generator adds a short centered billboard to its longest wall.
					if flat.all(func(p: Vector2) -> bool: return on_edge(p,edge,.065) and p.distance_to(mid)<2.31) and samples.any(func(p: Vector3) -> bool: return p.y > roof.roof_m-.55):
						removed[at] = true
						target.removed_sign_triangles += 1
					continue
				var near_top: Array[int] = []
				for i in 3:
					if absf(samples[i].y-roof.prior_roof_m)<=Y_TOLERANCE:
						near_top.append(i)
				if near_top.is_empty():
					continue
				if near_top.size() == 3:
					if not Geometry2D.is_point_in_polygon((flat[0]+flat[1]+flat[2])/3.0,target.outline):
						continue
					if not flat.all(func(p: Vector2) -> bool:
							return target.edges.any(func(edge: Dictionary) -> bool:
								return on_edge(p,edge,EDGE_TOLERANCE))):
						return {"error":"Unexpected roof vertex inside reviewed bounds"}
					target.roof_area += absf((flat[1]-flat[0]).cross(flat[2]-flat[0]))*.5
					target.roof_triangles += 1
				else:
					var edge_found := false
					for edge: Dictionary in target.edges:
						if flat.all(func(p: Vector2) -> bool: return on_edge(p,edge,EDGE_TOLERANCE)):
							if near_top.size() == 2:
								edge.seen += flat[near_top[0]].distance_to(flat[near_top[1]])
							edge_found = true
							break
					if not edge_found:
						continue
					if samples.any(func(p: Vector3) -> bool:
							return p.y<roof.prior_roof_m-Y_TOLERANCE and p.y>=roof.roof_m-.05):
						return {"error":"Lowered roof would cross a foundation vertex"}
					target.wall_triangles += 1
				if not matched.is_empty() or (not target.shell_path.is_empty() and target.shell_path!=path):
					return {"error":"Ambiguous visual shell ownership"}
				target.shell_path = path
				matched = target
				top = near_top
			if signs:
				continue
			if replace_shell and not matched.is_empty():
				removed[at] = true
				continue
			for i in 3:
				if i in top:
					var lowered_y: float = matched.record.roof_m
					if moved.has(ids[i]) and not is_equal_approx(moved[ids[i]].y,lowered_y):
						return {"error":"Ambiguous shared roof vertex"}
					moved[ids[i]] = {"y":lowered_y,"wall":top.size()!=3}
				else:
					untouched[ids[i]] = true
		if not moved.is_empty():
			var inverse := placement.affine_inverse()
			for index: int in moved:
				if untouched.has(index):
					return {"error":"Roof vertex also belongs to an unedited triangle"}
				var old := world[index]
				var next_y: float = moved[index].y
				vertices[index] = inverse*Vector3(old.x,next_y,old.z)
				if moved[index].wall and not texture.is_empty():
					texture[index].y -= (next_y-old.y)/3.0
			arrays[Mesh.ARRAY_VERTEX] = vertices
			if not texture.is_empty():
				arrays[Mesh.ARRAY_TEX_UV] = texture
		if not removed.is_empty():
			var filtered := PackedInt32Array()
			for at in range(0,indices.size(),3):
				if not removed.has(at):
					filtered.append_array(indices.slice(at,at+3))
			if filtered.is_empty():
				changed = true
				continue
			arrays[Mesh.ARRAY_INDEX] = filtered
		changed = changed or not moved.is_empty() or not removed.is_empty()
		output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		lod_tables.append(source_surfaces[surface].get("lods",[]) if removed.is_empty() else [])
		var index := output.get_surface_count()-1
		output.surface_set_material(index,mesh.surface_get_material(surface))
		output.surface_set_name(index,mesh.surface_get_name(surface))
	if changed:
		# The imported LOD tables reference the same vertex indices. Godot
		# 4.7 exposes them in the serialized surface data, separate from the arrays.
		var generated: Array = output.get("_surfaces")
		for surface in lod_tables.size():
			if not lod_tables[surface].is_empty():
				generated[surface].lods = lod_tables[surface]
		output.set("_surfaces",generated)
	return {"changed":changed, "mesh":output}


static func relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var placement := Transform3D.IDENTITY
	while node != root:
		placement = node.transform*placement
		node = node.get_parent()
	return placement


static func bake(targets: Array) -> Dictionary:
	if targets.is_empty():
		return {"meshes":[],"reports":[]}
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var scene := load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene
	var world := scene.instantiate()
	var layers: Array = world.get_node("GISLayers").cells.duplicate()
	world.free()
	var files := []
	for entry: Dictionary in layers:
		if entry.kind!="buildings":
			continue
		var bounds: Rect2 = entry.bounds
		var local := targets.filter(func(target: Dictionary) -> bool: return bounds.intersects(target.bounds,true))
		if local.is_empty():
			continue
		var layer := (load(entry.path) as PackedScene).instantiate() as Node3D
		# Runtime building tools edit these cells before the facade shells apply.
		# Mirror those edits so the baked replacement mesh matches the live cell.
		match entry.path.get_file():
			"buildings_rva_shockoe_bottom_em001_np000.scn":
				var entry_script := load("res://tools/north21_entry.gd")
				if entry_script != null:
					entry_script.call("attach", entry.path, layer)
			"buildings_rva_church_hill_ep000_np000.scn":
				var avenue_script := load("res://tools/jefferson_avenue.gd")
				if avenue_script != null:
					avenue_script.call("_fit_shops", layer)
		for node: MeshInstance3D in layer.find_children("*","MeshInstance3D",true,false):
			var signs := str(node.name).ends_with("_signs")
			var owns_collision := not node.find_children("*","CollisionShape3D",true,false).is_empty()
			if not signs and not owns_collision:
				continue
			var result := modify(node.mesh,relative_transform(node,layer),local,entry.path,signs)
			if result.has("error"):
				layer.free()
				return result
			if not result.changed:
				continue
			var path := OUTPUT.path_join(entry.path.get_file().get_basename()+("_short_signs.res" if signs else "_short_shell.res"))
			if result.mesh.get_surface_count()==0:
				path = ""
			elif ResourceSaver.save(result.mesh,path,ResourceSaver.FLAG_COMPRESS)!=OK:
				layer.free()
				return {"error":"Could not save replacement visual mesh"}
			files.append({"cell":entry.path,"node":str(layer.get_path_to(node)),"mesh":path})
		layer.free()
	var reports := []
	for target: Dictionary in targets:
		var record: Dictionary = target.record
		if (absf(target.roof_area-record.area_m2) > maxf(.04,record.area_m2*.002)
				or target.edges.any(func(edge: Dictionary) -> bool:
					return absf(edge.seen-edge.length) > maxf(.035,edge.length*.004))
				or target.wall_triangles < 2*target.edges.size() or target.shell_path.is_empty()):
			return {"error":"Incomplete roof or wall ownership for %s: area %.4f/%.4f and %s" %
				[record.building_id,target.roof_area,record.area_m2,target.edges]}
		reports.append({"building_id":record.building_id,"roof_m":record.roof_m,"prior_roof_m":record.prior_roof_m,
			"cell":target.shell_path,"roof_area_m2":target.roof_area,"roof_triangles":target.roof_triangles,
			"wall_triangles":target.wall_triangles,"removed_sign_triangles":target.removed_sign_triangles,
			"outline_xz":record.outline_xz})
	return {"meshes":files,"reports":reports}
