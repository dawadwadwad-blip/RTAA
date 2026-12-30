extends RefCounted
## Build only the approved visual roof sector above the original collision shell.
const OPENINGS := preload("res://tools/facade_openings.gd")


static func valid(addition: Dictionary, building: Dictionary) -> bool:
	var boundary: Array = addition.get("boundary_xz", [])
	if boundary.size() != 4 or addition.front_wall_ids.size()!=2:
		return false
	if not is_equal_approx(addition.prior_roof_m,building.roof_m):
		return false
	var rise: float = addition.roof_m-building.roof_m
	if rise < .8 or rise > 16.0:
		return false
	var rows: float = addition.get("visual_grid_rows",0)
	if rows<2 or rows>7 or not is_equal_approx(rows,roundf(rows)) or not is_finite(addition.get("grid_base_m",INF)):
		return false
	var mapped := {}
	for wall: Dictionary in building.walls:
		if wall.id in addition.front_wall_ids and wall.ring==0 and not wall.shared:
			mapped[wall.id] = wall
	if mapped.size()!=2:
		return false
	var before: Dictionary = mapped[addition.front_wall_ids[0]]
	var after: Dictionary = mapped[addition.front_wall_ids[1]]
	var a := Vector2(before.a_xz[0],before.a_xz[1])
	var corner := Vector2(before.b_xz[0],before.b_xz[1])
	var b := Vector2(after.b_xz[0],after.b_xz[1])
	var expected := [a,corner,b,a+b-corner]
	for index in range(4):
		var xy: Array = boundary[index]
		if xy.size()!=2 or not is_finite(xy[0]) or not is_finite(xy[1]):
			return false
		if Vector2(xy[0],xy[1]).distance_to(expected[index])>.012:
			return false
	var base: float = maxf(maxf(before.base_m[0],before.base_m[1]),maxf(after.base_m[0],after.base_m[1]))
	return absf(addition.grid_base_m-base)<.005


static func surface(frame: Node3D, vertices: Array[Vector3], triangles: PackedInt32Array,
		material: StandardMaterial3D, normal: Vector3, roof: bool) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	for vertex: int in triangles:
		var p := vertices[vertex]
		tool.set_normal(normal)
		tool.set_uv((Vector2(p.x,p.z) if roof else Vector2(p.dot(Vector3.UP.cross(normal)),-p.y))/2.1)
		tool.add_vertex(p)
	tool.generate_tangents()
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	frame.add_child(mesh)


static func bake(addition: Dictionary, parent: Node3D) -> void:
	var roof := Node3D.new()
	parent.add_child(roof)
	roof.set_meta("reviewed_visual_roof",{"building_id":addition.building_id,"roof_m":addition.roof_m,
		"prior_roof_m":addition.prior_roof_m,"source_ids":addition.source_ids,"area_m2":addition.support.area_m2})
	var outline := PackedVector2Array()
	var vertices: Array[Vector3] = []
	for xy: Array in addition.boundary_xz:
		outline.append(Vector2(xy[0],xy[1]))
		vertices.append(Vector3(xy[0],addition.roof_m,xy[1]))
	var cap := OPENINGS.finish(Color("616765"))
	cap.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface(roof,vertices,Geometry2D.triangulate_polygon(outline),cap,Vector3.UP,true)
	var brick := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
	brick.albedo_color = Color("ad8174")
	for index: int in [2,3]:
		# The photographed sides are formed by the existing facade baker
		# using the corrected visual height. These close the two plain returns.
		var a := vertices[index]
		var b := vertices[(index+1)%4]
		var old_y: float = addition.prior_roof_m
		var skirt: Array[Vector3] = [
			Vector3(a.x,old_y,a.z),a,b,Vector3(b.x,old_y,b.z),
		]
		var normal := Vector3.DOWN.cross(b-a).normalized()
		surface(roof,skirt,PackedInt32Array([0,1,2,0,2,3]),brick,normal,false)
	OPENINGS.merge_panels(roof)

static func bake_upper_plateau(record: Dictionary, parent: Node3D) -> bool:
	var triangles := PackedInt32Array()
	var roof_vertices: Array[Vector3] = []
	for triangle: Array in record.high_triangles_xz:
		for raw: Array in triangle:
			triangles.append(roof_vertices.size())
			roof_vertices.append(Vector3(raw[0],record.high_roof_m,raw[1]))
	var cap_points: Array[Vector3] = []
	for raw: Array in record.high_boundary_xz:
		cap_points.append(Vector3(raw[0],record.high_roof_m,raw[1]))
	if triangles.is_empty() or record.high_roof_m<=record.roof_m:
		return false
	var frame := Node3D.new()
	parent.add_child(frame)
	frame.set_meta("reviewed_upper_plateau",{"building_id":record.building_id,"roof_m":record.high_roof_m,
		"lower_roof_m":record.roof_m,"prior_roof_m":record.prior_roof_m,"area_m2":record.high_area_m2})
	var cap := OPENINGS.finish(Color("555c60"))
	cap.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface(frame,roof_vertices,triangles,cap,Vector3.UP,true)
	var skirt := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
	skirt.albedo_color = Color("ad8474")
	skirt.cull_mode = BaseMaterial3D.CULL_DISABLED
	for index in cap_points.size():
		var a := cap_points[index]
		var b := cap_points[(index+1)%cap_points.size()]
		var points: Array[Vector3] = [Vector3(a.x,record.roof_m-.012,a.z),a,b,Vector3(b.x,record.roof_m-.012,b.z)]
		surface(frame,points,PackedInt32Array([0,1,2,0,2,3]),skirt,Vector3.UP.cross(b-a).normalized(),false)
	OPENINGS.merge_panels(frame)
	return true

static func bake_blue_sections(record: Dictionary, parent: Node3D) -> void:
	var frame := Node3D.new()
	parent.add_child(frame)
	frame.set_meta("reviewed_blue_sections",{"building_id":record.building_id,"seams_m":record.support.seams_m,
		"eaves_y_m":record.support.eaves_y_m,"area_m2":record.area_m2,"sections":record.blue_surfaces.size(),
		"base_roof_m":record.roof_m})
	var cap := OPENINGS.finish(Color("64696b"))
	cap.cull_mode = BaseMaterial3D.CULL_DISABLED
	var siding := OPENINGS.blue_siding()
	siding.cull_mode = BaseMaterial3D.CULL_DISABLED
	for region: Dictionary in record.blue_surfaces:
		for raw_face: Array in region.roof:
			var face: Array[Vector3] = []
			for raw: Array in raw_face:
				face.append(Vector3(raw[0],raw[1],raw[2]))
			# The trimmed original mesh already supplies the lowest flat cap.
			if face.all(func(v: Vector3) -> bool: return absf(v.y-record.roof_m)<.006):
				continue
			var normal := (face[1]-face[0]).cross(face[2]-face[0]).normalized()
			surface(frame,face,PackedInt32Array([0,1,2]),cap,normal if normal.y>0.0 else -normal,true)
		for raw_wall: Array in region.walls:
			var wall: Array[Vector3] = []
			for raw: Array in raw_wall:
				wall.append(Vector3(raw[0],raw[1],raw[2]))
			surface(frame,wall,PackedInt32Array([0,1,2,0,2,3]),siding,
				Vector3.DOWN.cross(wall[3]-wall[0]).normalized(),false)
	OPENINGS.merge_panels(frame)


static func bake_blue_front(wall: Dictionary, profile: Dictionary, record: Dictionary, parent: Node3D) -> bool:
	var frontage := wall.duplicate(true)
	var length: float = wall.length_m
	var start: float = record.front_start_m
	var fraction := start/length
	var grade: Array = wall.ground_profile
	var next := 1
	while next<grade.size()-1 and grade[next][0]<fraction:
		next += 1
	var a: Array = grade[next-1]
	var b: Array = grade[next]
	var y := lerpf(a[1],b[1],inverse_lerp(a[0],b[0],fraction))
	frontage.a_xz = [lerpf(wall.a_xz[0],wall.b_xz[0],fraction),lerpf(wall.a_xz[1],wall.b_xz[1],fraction)]
	frontage.base_m = [y,wall.base_m[1]]
	frontage.roof_m = record.front_roof_m
	frontage.length_m = length-start
	var ground := [[0.0,y]]
	for sample: Array in grade:
		if sample[0]>fraction:
			ground.append([(sample[0]-fraction)/(1.0-fraction),sample[1]])
	frontage.ground_profile = ground
	var fitted := profile.duplicate(true)
	var left := INF
	var right := -INF
	for opening: Dictionary in fitted.openings:
		left = minf(left,opening.x_m+length*.5-opening.size_m[0]*.5)
		right = maxf(right,opening.x_m+length*.5+opening.size_m[0]*.5)
	# Retain bay spacing and slide the inferred window group inside the measured eave.
	var shift := maxf(0.0,start+.25-left)
	if right+shift > length-.15:
		return false
	for opening: Dictionary in fitted.openings:
		opening.x_m += shift-start*.5
	fitted.downspout_x_m = fitted.get("downspout_x_m",-.045*length)+shift-start*.5
	OPENINGS.bake_wall(frontage,parent,fitted)
	return true


static func sampled_masonry() -> StandardMaterial3D:
	var masonry := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
	masonry.albedo_color = Color("936357")
	return masonry


static func bake_sampled_front(wall: Dictionary, record: Dictionary, parent: Node3D) -> void:
	var frontage := wall.duplicate()
	frontage.roof_m = record.support.flat_m
	var frame := OPENINGS.wall_frame(frontage, parent)
	frame.set_meta("sampled_roof_front", {"wall_id": wall.id, "building_id": record.building_id,
		"eave_m": frontage.roof_m})
	OPENINGS.grade_skin(frame, frontage, sampled_masonry(), .045, 2.1)
	OPENINGS.panel(frame, Vector3(0, frontage.roof_m - frame.position.y - .11, .051),
		Vector3(wall.length_m, .13, .10), OPENINGS.finish(Color("a79a85")))
	OPENINGS.merge_panels(frame)


static func bake_sampled_raise(record: Dictionary, building: Dictionary, parent: Node3D) -> bool:
	var outline := PackedVector2Array()
	var shared: Array[Dictionary] = []
	var masonry_returns: Array[Dictionary] = []
	var clearance := float(record.get("shared_clearance_m", 0.0))
	for wall: Dictionary in building.walls:
		if wall.ring != 0:
			return false
		if wall.shared:
			if clearance < .25 or clearance > .65:
				return false
			shared.append(wall)
		outline.append(Vector2(wall.a_xz[0], wall.a_xz[1]))
		if wall.id in record.get("masonry_base_wall_ids", []):
			masonry_returns.append(wall)
	if not is_equal_approx(record.prior_roof_m, building.roof_m) or record.outline_xz.size() != outline.size():
		return false
	for index: int in outline.size():
		var xz: Array = record.outline_xz[index]
		if outline[index].distance_to(Vector2(xz[0], xz[1])) > .01:
			return false
	var geometry: Dictionary = record.get("segmented_roof", record)
	var base: float = record.roof_m if record.has("segmented_roof") else record.prior_roof_m
	var rise: float = geometry.roof_m - base
	if rise < 2.0 or rise > 12.0 or geometry.roof_triangles_xyz.is_empty() or geometry.closure_triangles_xyz.is_empty():
		return false
	var cap := OPENINGS.finish(Color("565c61"))
	var masonry := sampled_masonry()
	if record.has("continued_brick_wall_id") or record.has("segmented_roof"):
		masonry.albedo_color = Color("c49b85")
	var allocated: Array[ArrayMesh] = []
	var area := 0.0
	for section: Array in [[geometry.roof_triangles_xyz, cap, true], [geometry.closure_triangles_xyz, masonry, false]]:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var material: StandardMaterial3D = section[1]
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		tool.set_material(material)
		for triangle: Array in section[0]:
			if triangle.size() != 3:
				return false
			var vertices := PackedVector3Array()
			for raw: Array in triangle:
				var v := Vector3(raw[0], raw[1], raw[2])
				if not v.is_finite() or v.y < base - .001 or v.y > geometry.roof_m + .001:
					return false
				var xz := Vector2(v.x, v.z)
				for wall: Dictionary in shared:
					var a := Vector2(wall.a_xz[0], wall.a_xz[1])
					var b := Vector2(wall.b_xz[0], wall.b_xz[1])
					if Geometry2D.get_closest_point_to_segment(xz, a, b).distance_to(xz) < clearance - .004:
						return false
				if not Geometry2D.is_point_in_polygon(xz, outline):
					var on_edge := false
					for index: int in outline.size():
						var nearest := Geometry2D.get_closest_point_to_segment(xz, outline[index], outline[(index + 1) % outline.size()])
						if nearest.distance_squared_to(xz) < .0001:
							on_edge = true
							break
					if not on_edge:
						return false
				vertices.append(v)
			var cross := (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0])
			if cross.length_squared() < .00000000001:
				return false
			var normal := cross.normalized()
			if not section[2]:
				for wall in masonry_returns:
					var a := Vector2(wall.a_xz[0], wall.a_xz[1])
					var b := Vector2(wall.b_xz[0], wall.b_xz[1])
					var on_return := true
					for vertex in vertices:
						var xz := Vector2(vertex.x, vertex.z)
						if Geometry2D.get_closest_point_to_segment(xz, a, b).distance_to(xz) > .001:
							on_return = false
							break
					if on_return:
						normal = Vector3(wall.outward_xz[0], 0, wall.outward_xz[1])
						if cross.dot(normal) > 0.0:
							var second := vertices[1]
							vertices[1] = vertices[2]
							vertices[2] = second
						break
			if section[2]:
				area += absf(cross.y) * .5
				if normal.y < 0.0:
					normal = -normal
				if (record.has("continued_brick_wall_id") or record.has("segmented_roof")) and cross.y > 0.0:
					var second := vertices[1]
					vertices[1] = vertices[2]
					vertices[2] = second
			for vertex: Vector3 in vertices:
				tool.set_normal(normal)
				tool.set_uv((Vector2(vertex.x, vertex.z) if section[2] else Vector2(vertex.dot(Vector3.UP.cross(normal)), -vertex.y)) / 2.1)
				tool.add_vertex(vertex)
		tool.generate_tangents()
		allocated.append(tool.commit())
	if absf(area - geometry.area_m2) > .06:
		return false
	var frame := Node3D.new()
	frame.name = "SampledRaisedRoof"
	frame.set_meta("sampled_raised_roof", {"building_id": record.building_id, "roof_m": geometry.roof_m,
		"prior_roof_m": record.prior_roof_m, "area_m2": geometry.area_m2, "probe_xz": geometry.probe_xz})
	for mesh: ArrayMesh in allocated:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		frame.add_child(instance)
	parent.add_child(frame)
	return true
