extends RefCounted
## Bake original façade geometry over the streamed GIS building shells.

var root: Node3D
var boxes := {}
var triangles := {}
var materials := {}
var frame := Transform3D.IDENTITY


func bake(site: Dictionary) -> Dictionary:
	root = Node3D.new()
	root.name = site.name.validate_node_name()
	root.set_meta("osm_id", site.id)
	var probes := []
	for wall: Dictionary in site.walls:
		var at := flat(wall.center_xz)
		var n := flat(wall.outward_xz).normalized()
		frame = Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), at)
		var length: float = wall.width_m
		var base: float = wall.base_m
		var top: float = wall.top_m
		var floor_y := maxf(base, maxf(wall.ground_left_m, wall.ground_right_m))
		var bottom := minf(base, minf(wall.ground_left_m, wall.ground_right_m)) - 0.12
		probes.append({"point": at + Vector3.UP * (top - 0.6), "outward": n})
		match site.style:
			"painted_store", "awning_store", "cream_store":
				storefront(length, floor_y, bottom, top, site.style, wall.entrance,
					wall.get("awning_entry", {}))
			"feed_store":
				feed_store(length, floor_y, bottom, top)
			"warehouse":
				warehouse(length, floor_y, bottom, top, wall.entrance, wall.get("side_entry", false),
					site.get("painted_brick", false), site.get("roof_cornice", false))
			"row_house":
				row_house(length, floor_y, bottom, top, wall.entrance)
				for position: float in wall.get("downspouts", []):
					downspout(length * position, floor_y, top)
			"factory_conversion":
				factory_conversion(length, floor_y, bottom, top, wall.panel_count, wall.entrance)
			"market_store":
				market_store(length, floor_y, bottom, top, wall.entrance)
			"cooperage":
				cooperage(length, floor_y, bottom, top, wall.panel_count, wall.entrance)
			"meeting_hall", "clapboard_house":
				clapboard(length, floor_y, bottom, top, wall.entrance, site.style == "meeting_hall")
				if wall.entrance and site.style == "meeting_hall":
					# Pediment at the street-facing gable and trim along the rakes.
					var half := length * 0.34
					face([Vector3(-half, top, 0.18), Vector3(half, top, 0.18),
						Vector3(0, top + 1.55, 0.18)], "wood")
					bar(Vector3(-half, top, 0.23), Vector3(0, top + 1.55, 0.23), "trim", 0.14, 0.18)
					bar(Vector3(half, top, 0.23), Vector3(0, top + 1.55, 0.23), "trim", 0.14, 0.18)
	var outline: Array = site.outline_xz
	var bounds := Rect2(Vector2(outline[0][0], outline[0][1]), Vector2.ZERO)
	for point: Array in outline:
		bounds = bounds.expand(Vector2(point[0], point[1]))
	if site.has("utility_pole"):
		var foot: Array = site.utility_pole
		warehouse_corner_pole(Vector3(foot[0], foot[1], foot[2]))
		bounds = bounds.expand(Vector2(foot[0], foot[2]))
	if site.style == "meeting_hall":
		hall_roof(outline, site.roof_m)
	elif site.style == "clapboard_house":
		craig_roof(outline, site.roof_m)
	for finish: String in boxes:
		bake_boxes(finish, boxes[finish])
	for finish: String in triangles:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(material(finish))
		for point: Vector3 in triangles[finish]:
			tool.add_vertex(point)
		tool.generate_normals()
		var node := MeshInstance3D.new()
		node.mesh = tool.commit()
		node.visibility_range_end = 170.0
		own(node)
	root.set_meta("wall_probes", probes)
	return {"root": root, "bounds": bounds.grow(3.0)}


func bake_boxes(finish: String, transforms: Array) -> void:
	# Store the actual vertex arrays so the same bake works without a renderer.
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var cube := unit.get_mesh_arrays()
	var positions: PackedVector3Array = cube[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = cube[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = cube[Mesh.ARRAY_INDEX]
	var verts := PackedVector3Array()
	var directions := PackedVector3Array()
	var uv := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var textured := finish in ["old_brick", "red_brick", "painted_brick", "oxide", "stucco"]
	for transform: Transform3D in transforms:
		var normal_basis := transform.basis.inverse().transposed()
		for index: int in indices:
			var p: Vector3 = transform * positions[index]
			var n: Vector3 = (normal_basis * normals[index]).normalized()
			verts.append(p)
			directions.append(n)
			if textured:
				# Project in metres along each wall so courses stay level on diagonal streets.
				var u := Vector3.UP.cross(n).normalized() if absf(n.y) < 0.95 else Vector3.RIGHT
				var v := u.cross(n).normalized()
				uv.append(Vector2(p.dot(u) / 1.35, p.dot(v) / 1.15))
				tangents.append_array(PackedFloat32Array([u.x, u.y, u.z, -1.0]))
			elif finish == "display_glass":
				uv.append(Vector2(positions[index].x + 0.5, 0.5 - positions[index].y))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = directions
	if not uv.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uv
	if textured:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if finish == "display_glass":
		mesh.surface_set_material(0, preload("res://assets/shockoe_materials/display_glass.tres"))
	else:
		mesh.surface_set_material(0, material(finish))
	var node := MeshInstance3D.new()
	node.name = finish
	node.mesh = mesh
	node.visibility_range_end = 170.0
	own(node)


func storefront(length: float, base: float, bottom: float, top: float, style: String,
		entrance: bool, awning_entry: Dictionary) -> void:
	var finish := "oxide" if style == "painted_store" else "stucco"
	var floor_top := base + (top - base) * 0.49
	var bays := maxi(2, roundi(length / 3.2))
	var bay := length / bays
	band(length, top - 0.12, "iron", 0.16, 0.20)
	skin(length, bottom if awning_entry.is_empty() else floor_top, top, finish)
	for i: int in range(bays):
		var x := (i + 0.5) * bay - length * 0.5
		pane(x, floor_top + 0.45, maxf(0.65, (top - floor_top) * 0.51), bay * 0.44, "iron", false, false)
		if awning_entry.is_empty():
			var door := entrance and i == bays - 1
			var sill := base + (0.08 if door else 0.55)
			pane(x, sill, maxf(0.9, floor_top - sill - 0.35), bay * (0.43 if door else 0.77),
				"wood_joint", door, false, false, "display_glass")
	if not awning_entry.is_empty():
		recessed_shopfront(length, bottom, base, floor_top, bays, awning_entry)
	if style == "awning_store" and entrance:
		var canopy_depth := 1.14 if awning_entry.is_empty() else 1.43
		var canopy_back := 0.02 if awning_entry.is_empty() else 0.30
		var canopy_front := canopy_back + canopy_depth
		var canopy := Basis(Vector3.RIGHT, 0.22) * Basis.from_scale(Vector3(length * 0.97, 0.12, canopy_depth))
		if not boxes.has("canvas"):
			boxes["canvas"] = []
		boxes["canvas"].append(frame * Transform3D(canopy,
			Vector3(0, floor_top - 0.10, (canopy_back + canopy_front) * 0.5)))
		box("canvas", Vector3(0, floor_top - 0.34, canopy_front), Vector3(length * 0.97, 0.19, 0.07))


func recessed_shopfront(length: float, bottom: float, base: float, floor_top: float,
		bays: int, entry: Dictionary) -> void:
	var bay := length / bays
	var lintel := floor_top - 0.36
	var jamb_front := 0.43
	var glass_front := 0.13
	var next_pier := -length * 0.5
	for i: int in range(bays):
		var door := i == bays - 1
		var center := float(entry.x_m) if door else (i + 0.5) * bay - length * 0.5
		var width := bay * (0.59 if door else 0.80)
		var left := center - width * 0.5
		var right := center + width * 0.5
		var sill := float(entry.walk_y_m) + 0.015 if door else base + 0.58
		var opening_top := minf(sill + 2.25, lintel) if door else lintel
		var pier_width := left - next_pier
		box("stucco", Vector3(next_pier + pier_width * 0.5, (bottom + floor_top) * 0.5, 0.225),
			Vector3(pier_width, floor_top - bottom, 0.41))
		box("stucco", Vector3(center, (opening_top + floor_top) * 0.5, 0.225),
			Vector3(width, floor_top - opening_top, 0.41))
		if door:
			box("stone", Vector3(center, sill - 0.045, 0.245), Vector3(width, 0.09, 0.37))
			box("iron", Vector3(center, sill + 0.23, glass_front + 0.022), Vector3(width, 0.46, 0.06))
		else:
			box("stone", Vector3(center, (bottom + sill) * 0.5, 0.225), Vector3(width, sill - bottom, 0.41))
			box("stone", Vector3(center, sill - 0.035, 0.246), Vector3(width + 0.05, 0.07, 0.42))
		var opening_height := opening_top - sill
		var middle := (sill + opening_top) * 0.5
		box("glass" if door else "display_glass", Vector3(center, middle, glass_front - 0.01),
			Vector3(width, opening_height, 0.02))
		for x: float in [left + 0.028, center, right - 0.028]:
			box("iron", Vector3(x, middle, glass_front + 0.025), Vector3(0.056, opening_height, 0.06))
		box("iron", Vector3(center, opening_top - 0.032, glass_front + 0.025), Vector3(width, 0.065, 0.06))
		if door:
			root.set_meta("awning_entry", {
				"threshold": frame * Vector3(center, sill, jamb_front),
				"glass_recess_m": jamb_front - glass_front})
		next_pier = right
	var last_width := length * 0.5 - next_pier
	box("stucco", Vector3(next_pier + last_width * 0.5, (floor_top + bottom) * 0.5, 0.225),
		Vector3(last_width, floor_top - bottom, 0.41))


func bake_corner(site: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "FranklinCrossing"
	root.set_meta("mapillary_images", site.mapillary_images)
	var black := material("iron")
	var lantern_head := make_lantern_head(black, material("lamp_glass"))
	for p: Array in site.positions:
		var foot := Vector3(p[0], p[1], p[2])
		var lamp := Node3D.new()
		lamp.name = "CornerLantern"
		lamp.position = foot
		own(lamp)
		turned(lamp, black, 0.00, 0.14, 0.25, 0.23, 10)
		turned(lamp, black, 0.14, 0.65, 0.17, 0.12, 10)
		turned(lamp, black, 0.65, 3.14, 0.088, 0.057, 10)
		var head := MeshInstance3D.new()
		head.name = "LanternHead"
		head.mesh = lantern_head
		head.position.y = 3.14
		head.visibility_range_end = 130.0
		lamp.add_child(head)
		head.owner = root
	# The blades share the eastern lantern post, with their long axes along the streets.
	var post: Array = site.positions[0]
	var at := Vector3(post[0], post[1], post[2])
	var along := flat(site.along_xz).normalized()
	for i: int in range(2):
		var axis := along if i == 0 else Vector3.UP.cross(along)
		frame = Transform3D(Basis(axis, Vector3.UP, axis.cross(Vector3.UP)), at + axis * 0.43)
		var height := 2.98 - i * 0.23
		box("street_green", Vector3(0, height, 0), Vector3(1.13, 0.19, 0.035))
		var nameplate := "N 18th St" if i == 0 else "E Franklin St"
		lettering(nameplate, height, 42, 0.0029, 0.026, Color.WHITE)
		frame.basis = frame.basis.rotated(Vector3.UP, PI)
		lettering(nameplate, height, 42, 0.0029, 0.026, Color.WHITE)
	bake_boxes("street_green", boxes["street_green"])
	frame = Transform3D.IDENTITY
	var previous := Vector3.ZERO
	for i: int in range(site.utility_poles.size()):
		var p: Array = site.utility_poles[i]
		var base := Vector3(p[0], p[1], p[2])
		var pole := turned(root, material("pole"), 0, 7.8, 0.135, 0.085, 10)
		pole.position += base
		var side_axis := Vector3.UP.cross(along)
		var crossarm := Basis(side_axis, Vector3.UP, side_axis.cross(Vector3.UP))
		frame = Transform3D(crossarm, base)
		box("pole", Vector3.UP * 7.42, Vector3(1.35, 0.13, 0.12))
		frame = Transform3D.IDENTITY
		if i > 0:
			for wire: int in [-1, 0, 1]:
				var offset := Vector3.UP * (7.52 if wire else 7.88) + side_axis * wire * 0.55
				var a := previous + offset
				for j: int in range(1, 7):
					var t := j / 6.0
					var b := previous.lerp(base, t) + offset - Vector3.UP * (2.5 * t * (1.0 - t))
					frame = Transform3D(Basis(Quaternion(Vector3.UP, (b-a).normalized())), (a+b)*0.5)
					box("cable", Vector3.ZERO, Vector3(0.032, a.distance_to(b), 0.032))
					a = b
		previous = base
	for finish: String in ["pole", "cable"]:
		if boxes.has(finish):
			bake_boxes(finish, boxes[finish])
	# Scale each axis from the same planted root and shared mesh.
	var crown_scales := [Vector3(0.49, 0.55, 0.51), Vector3(0.67, 0.64, 0.57),
		Vector3(0.42, 0.62, 0.45), Vector3(0.61, 0.55, 0.54), Vector3(0.53, 0.67, 0.62)]
	for i: int in range(site.trees.size()):
		var tree := (preload("res://assets/shockoe_props/maple-detailed.glb") as PackedScene).instantiate() as Node3D
		var p: Array = site.trees[i]
		tree.name = "SidewalkMaple"
		tree.position = Vector3(p[0], p[1], p[2])
		tree.rotation.y = i * 2.37
		tree.scale = crown_scales[i % crown_scales.size()]
		own(tree)
	if site.has("parked_sedan"):
		add_parked_sedan(site.parked_sedan)
	var probe := ReflectionProbe.new()
	probe.name = "ShopWindowReflections"
	probe.position = at + Vector3.UP * 2.0 + along * 8.0
	probe.size = Vector3(75, 24, 75)
	probe.max_distance = 85.0
	probe.box_projection = true
	own(probe)
	return root


func add_parked_sedan(spec: Dictionary) -> void:
	var p: Array = spec.position
	var d: Array = spec.forward
	var back := -Vector3(d[0], d[1], d[2]).normalized()
	var side := back.cross(Vector3.UP).normalized()
	var body := StaticBody3D.new()
	body.name = "ParkedSedan"
	body.transform = Transform3D(Basis(back, side.cross(back), side), Vector3(p[0], p[1], p[2]))
	body.set_meta("curb_gap_m", spec.curb_gap_m)
	body.set_meta("lane_clearance_m", spec.lane_clearance_m)
	own(body)
	var art := (load("res://assets/shockoe_props/east-main-sedan.glb") as PackedScene).instantiate()
	body.add_child(art)
	art.owner = root
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(2 * spec.half_length_m, 1.48, 2 * spec.half_width_m)
	var collision := CollisionShape3D.new()
	collision.shape = box_shape
	collision.position.y = 0.74
	body.add_child(collision)
	collision.owner = root


func make_lantern_head(iron: Material, glazing: Material) -> ArrayMesh:
	var metal := SurfaceTool.new()
	metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	metal.set_material(iron)
	# A stepped eave, two slopes and a finial match the silhouette in the 18th Street view.
	for band: Array in [[0.00, 0.14, 0.08, 0.17, 4], [0.14, 0.18, 0.17, 0.19, 4],
			[0.62, 0.67, 0.32, 0.34, 4], [0.67, 0.76, 0.34, 0.23, 4],
			[0.76, 0.96, 0.23, 0.05, 4], [0.96, 1.04, 0.05, 0.025, 8],
			[1.04, 1.10, 0.025, 0.0, 8]]:
		var section := turned_shape(band[1] - band[0], band[2], band[3], band[4])
		metal.append_from(section, 0, Transform3D(Basis.IDENTITY, Vector3.UP * (band[0] + band[1]) * 0.5))
	for k: int in range(4):
		var axis := Vector3(sin(k * PI / 2), 0, cos(k * PI / 2))
		var start := axis * 0.177 + Vector3.UP * 0.17
		var end := axis * 0.303 + Vector3.UP * 0.64
		var strut := turned_shape(start.distance_to(end), 0.014, 0.014, 5)
		metal.append_from(strut, 0, Transform3D(Basis(Quaternion(Vector3.UP, (end - start).normalized())),
			(start + end) * 0.5))
	var mesh := metal.commit()
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	glass.set_material(glazing)
	glass.append_from(turned_shape(0.47, 0.172, 0.30, 4), 0,
		Transform3D(Basis.IDENTITY, Vector3.UP * 0.405))
	glass.commit(mesh)
	return mesh


func turned_shape(height: float, bottom: float, top: float, sides: int) -> CylinderMesh:
	var shape := CylinderMesh.new()
	shape.radial_segments = sides
	shape.rings = 0
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.height = height
	return shape


func turned(parent: Node3D, finish: Material, low: float, high: float, bottom: float, top: float, sides: int) -> MeshInstance3D:
	var shape := turned_shape(high - low, bottom, top, sides)
	shape.material = finish
	var section := MeshInstance3D.new()
	section.mesh = shape
	section.position.y = (low + high) * 0.5
	section.visibility_range_end = 130.0
	parent.add_child(section, true)
	section.owner = root
	return section


func feed_store(length: float, base: float, bottom: float, top: float) -> void:
	skin(length, bottom, top, "old_brick")
	var split := base + (top - base) * 0.50
	var bay := length / 5.0
	band(length, split, "iron", 0.22, 0.23)
	band(length, top - 0.18, "stone", 0.12, 0.22)
	for i: int in range(5):
		var x := (i - 2) * bay
		var opening := bay * (0.79 if i == 2 else 0.66)
		pane(x, base + 0.23, split - base - 0.48, opening, "iron", true, false)
		pane(x, split + 0.53, (top - split) * 0.48, opening * 0.75, "iron", false, true)
	for i: int in range(6):
		var x := (i - 2.5) * (bay - 0.06)
		box("old_brick", Vector3(x, (split + top) * 0.5, 0.15),
			Vector3(0.19, top - split + 0.54, 0.27))
	box("old_brick", Vector3(0, top + 0.36, -0.12), Vector3(length * 0.5, 0.84, 0.66))
	box("stone", Vector3(0, top + 0.78, -0.12), Vector3(length * 0.51, 0.09, 0.73))
	lettering("S. H. CAMPBELL", top + 0.32, 43, 0.016, 0.23, Color("e4d4ad"))
	lettering("HAY   GRAIN   MILL FEED", top - 0.47, 38, 0.013, 0.105, Color("e4d4ad"))


func warehouse(length: float, base: float, bottom: float, top: float, entrance: bool, side_entry: bool,
		painted_brick: bool, cornice: bool) -> void:
	var masonry := "painted_brick" if painted_brick else "red_brick"
	skin(length, bottom, top, masonry)
	if cornice:
		band(length, top - 0.24, "stone", 0.19, 0.24)
		band(length, top - 0.10, "roof_trim", 0.09, 0.36)
		band(length, top - 0.035, "stone", 0.075, 0.42)
	else:
		band(length, top - 0.16, "stone", 0.16, 0.24)
	var bays := clampi(roundi(length / 3.35), 3, 13)
	var pitch := length / bays
	var story := (top - base - 0.34) / 4.0
	for col: int in range(bays):
		var x := (col + 0.5) * pitch - length * 0.5
		for floor: int in range(4):
			if side_entry and floor == 0:
				warehouse_side_opening(x, base, story, col == bays - 1)
				continue
			var door := entrance and floor == 0 and col == int(bays * 0.5)
			var sill := base + floor * story + (0.16 if door else 0.55)
			pane(x, sill, story * (0.77 if door else 0.62), minf(pitch * 0.64, 1.4),
				"stone", door, door)
		if entrance and absf(x) > length * 0.25:
			# Stepped parapet at the end of the Franklin elevation.
			var step := 0.46 if absf(x) > length * 0.40 else 0.94
			if x > 0:
				box(masonry, Vector3(x, top + step * 0.5, -0.13), Vector3(pitch + 0.02, step, 0.48))
				box("stone", Vector3(x, top + step, -0.13), Vector3(pitch + 0.04, 0.10, 0.54))
				pane(x, top - 0.31, 0.20, 0.68, "stone", false, true)
	if entrance:
		lettering("SHOCKOE CENTER", base + story * 0.92, 28, 0.010, 0.19, Color("d7c69d"))


func row_house(length: float, base: float, bottom: float, top: float, entrance: bool) -> void:
	skin(length, bottom, top, "red_brick")
	band(length, top - 0.24, "stone", 0.18, 0.30)
	band(length, top - 0.06, "roof_trim", 0.12, 0.40)
	var floors := clampi(roundi((top - base) / 3.1), 2, 3)
	var story_height := (top - base - 0.45) / floors
	for floor_index in range(floors):
		for column in range(3):
			var x := (column - 1) * length / 3.0
			var door := entrance and floor_index == 0 and column == 1
			var sill := base + floor_index * story_height + (0.16 if door else 0.70)
			pane(x, sill, minf(2.45 if door else 1.90, story_height - 0.85),
				minf(1.3, length * 0.19), "stone", door, false)


func downspout(x: float, base: float, top: float) -> void:
	var start := Vector3(x, base + 0.34, 0.094)
	var elbow := Vector3(x, top - 0.58, 0.094)
	bar(start, elbow, "roof_trim", 0.078, 0.076)
	bar(elbow, Vector3(x + 0.13, top - 0.23, 0.11), "roof_trim", 0.078, 0.076)
	bar(start, Vector3(x + 0.14, base + 0.23, 0.11), "roof_trim", 0.078, 0.076)
	for step: float in [0.21, 0.48, 0.74]:
		box("iron", start.lerp(elbow, step), Vector3(0.13, 0.052, 0.085))


func factory_conversion(length: float, floor_y: float, bottom: float, top: float, count: int,
		has_entry: bool) -> void:
	skin(length, bottom, top, "old_brick")
	var sill := floor_y + 0.31
	var head := minf(floor_y + 3.40, top - 0.64)
	var pitch := (length - 1.20) / count
	var opening := minf(3.26, pitch - 0.68)
	for index: int in range(count):
		var x := -length * 0.5 + 0.60 + (index + 0.5) * pitch
		var entry := has_entry and index == count - 2
		var lower := sill if entry else sill + 0.34
		# Raise the jambs beyond the panel so this reads as an infill.
		for side: float in [-1, 1]:
			box("old_brick", Vector3(x + side * (opening * 0.5 + 0.09), (lower + head) * 0.5, 0.10),
				Vector3(0.18, head - lower, 0.25))
		box("old_brick", Vector3(x, head + 0.10, 0.11), Vector3(opening + 0.38, 0.20, 0.23))
		box("stone", Vector3(x, lower - 0.06, 0.12), Vector3(opening + 0.24, 0.12, 0.26))
		factory_panel(x, lower, head, opening, entry)
	box("old_brick", Vector3(0, top - 0.21, 0.012), Vector3(length + 0.035, 0.42, 0.17))
	box("coping", Vector3(0, top + 0.014, 0.006), Vector3(length + 0.15, 0.10, 0.28))


func factory_panel(x: float, sill: float, head: float, width: float, entry: bool) -> void:
	var height := head - sill
	var middle := (sill + head) * 0.5
	box("iron", Vector3(x, middle, 0.061), Vector3(width + 0.015, height, 0.075))
	box("factory_glass", Vector3(x, middle + 0.04, 0.105), Vector3(width - 0.13, height - 0.20, 0.027))
	for horizontal: float in [sill + 0.035, head - 0.044, head - 0.50]:
		box("aluminum", Vector3(x, horizontal, 0.126), Vector3(width, 0.045, 0.040))
	for lateral: float in [-0.48, -0.17, 0.17, 0.48]:
		box("aluminum", Vector3(x + lateral * width, middle, 0.126), Vector3(0.048, height - 0.02, 0.040))
	if entry:
		box("aluminum", Vector3(x, sill + 1.00, 0.17), Vector3(0.36, 0.030, 0.048))
		box("stone", Vector3(x, sill - 0.055, 0.26), Vector3(width * 0.39, 0.11, 0.47))
	else:
		box("shutter", Vector3(x, sill + 0.21, 0.123), Vector3(width - 0.11, 0.31, 0.029))


func market_store(length: float, floor_y: float, bottom: float, top: float, street_front: bool) -> void:
	skin(length, bottom, top, "red_brick")
	band(length, top - 0.16, "coping", 0.125, 0.15)
	if not street_front:
		return
	var x := -length * 0.08
	var base := floor_y + 0.30
	var head := minf(base + 2.70, top - 1.10)
	var width := minf(4.4, length * 0.55)
	var middle := (base + head) * 0.5
	box("iron", Vector3(x, middle, 0.075), Vector3(width, head - base, 0.11))
	box("factory_glass", Vector3(x, middle + 0.11, 0.145), Vector3(width - 0.22, head - base - 0.26, 0.047))
	for post: float in [-0.48, -0.18, 0.18, 0.48]:
		box("wood", Vector3(x + post * width, middle, 0.18), Vector3(0.12, head - base, 0.082))
	box("wood", Vector3(x, head - 0.055, 0.18), Vector3(width + 0.15, 0.14, 0.10))
	box("wood", Vector3(x, head - 0.48, 0.18), Vector3(width, 0.075, 0.06))
	for side: float in [-1.0, 1.0]:
		box("shutter", Vector3(x + side * width * 0.325, base + 0.24, 0.172), Vector3(width * 0.29, 0.46, 0.07))
	box("stone", Vector3(x, base - 0.062, 0.27), Vector3(width * 0.36, 0.124, 0.50))
	# The survey records a horizontal brick panel above a single storefront.
	for offset: float in [0.18, 0.70]:
		box("red_brick", Vector3(0, head + offset, 0.078), Vector3(length * 0.78, 0.105, 0.16))
	for side: float in [-1.0, 1.0]:
		box("red_brick", Vector3(side * length * 0.385, head + 0.445, 0.078), Vector3(0.12, 0.63, 0.16))


func cooperage(length: float, floor_y: float, bottom: float, top: float, count: int,
		twentieth_side: bool) -> void:
	skin(length, bottom, top, "painted_brick")
	var pitch := (length - 1.10) / count
	var head := minf(floor_y + 3.12, top - 1.0)
	var middle_bay := floori(count * 0.5)
	for index: int in range(count):
		var x := (index + 0.5 - count * 0.5) * pitch
		var width := minf(pitch * 0.79, 2.9)
		if twentieth_side and index != middle_bay:
			var sill := floor_y + 0.70
			var spring := head - 0.38
			pane(x, sill, spring - sill, width, "red_brick", false, true, false, "factory_glass")
			box("coping", Vector3(x, sill - 0.075, 0.16), Vector3(width + 0.27, 0.10, 0.29))
			for mullion: float in [-0.16, 0.16]:
				box("aluminum", Vector3(x + width * mullion, (sill + spring) * 0.5, 0.175),
					Vector3(0.034, spring - sill - 0.04, 0.032))
		else:
			var sill := floor_y + (0.31 if twentieth_side else 0.61)
			box("stone", Vector3(x, sill - 0.055, 0.12), Vector3(width + 0.20, 0.11, 0.26))
			factory_panel(x, sill, head, width, twentieth_side)
	if twentieth_side:
		band(length, top - 0.11, "coping", 0.12, 0.24)
	else:
		box("shutter", Vector3(0, top - 0.36, 0.15), Vector3(length + 0.14, 0.74, 0.30))
		band(length + 0.14, top + 0.025, "coping", 0.08, 0.32)
		band(length + 0.14, top - 0.74, "aluminum", 0.065, 0.33)


func warehouse_corner_pole(foot: Vector3) -> void:
	var pole := Node3D.new()
	pole.name = "ShockoeCornerUtilityPole"
	pole.position = foot
	own(pole)
	turned(pole, material("pole"), 0.0, 8.7, 0.14, 0.088, 10)
	frame = Transform3D(Basis(Vector3.UP, 0.52), foot)
	box("pole", Vector3(0, 7.98, 0), Vector3(1.62, 0.115, 0.13))
	for offset: float in [-0.63, -0.24, 0.63]:
		box("stone", Vector3(offset, 8.10, 0), Vector3(0.12, 0.13, 0.12))
	var a := Vector3(0.04, 6.28, 0)
	var b := Vector3(0.40, 6.77, 0)
	bar(a, b, "iron", 0.065, 0.065)
	bar(b, Vector3(1.10, 7.0, 0), "iron", 0.055, 0.06)
	box("iron", Vector3(1.18, 7.0, 0), Vector3(0.25, 0.09, 0.23))


func warehouse_side_opening(x: float, base: float, story: float, door: bool) -> void:
	var sill := base + (0.15 if door else 0.54)
	var height := story * (0.75 if door else 0.64)
	var width := 1.10 if door else 0.96
	pane(x, sill, height, width, "stone", door, false)
	box("stone", Vector3(x, sill + height + 0.09, 0.14), Vector3(width + 0.28, 0.17, 0.22))
	if door:
		box("stone", Vector3(x, sill - 0.08, 0.20), Vector3(width + 0.20, 0.16, 0.35))
	else:
		for bar_index in [-1, 1]:
			box("iron", Vector3(x + bar_index * width * 0.22, sill + height * 0.5, 0.193),
				Vector3(0.037, height * 0.97, 0.044))


func clapboard(length: float, base: float, bottom: float, top: float, entrance: bool, hall: bool) -> void:
	var plinth := base + (0.84 if hall else 0.34)
	skin(length, bottom, plinth, "old_brick")
	skin(length, plinth, top, "wood")
	var course_y := plinth + 0.10
	while course_y < top - 0.14:
		band(length, course_y, "wood_joint", 0.027, 0.081)
		course_y += 0.17
	band(length + 0.07, top - 0.10, "trim", 0.20, 0.23)
	band(length, plinth, "trim", 0.09, 0.15)
	var bays := 3 if entrance and hall else clampi(roundi(length / 2.45), 1, 7)
	var pitch := length / bays
	var story := (top - plinth - 0.25) * 0.5
	for i: int in range(bays):
		var x := (i + 0.5) * pitch - length * 0.5
		var door := entrance and i == int(bays * 0.5)
		var width := minf(pitch * 0.6, 1.13)
		pane(x, plinth + (0.02 if door else story * 0.32), story * (0.76 if door else 0.53),
			width, "trim", door, false, not door)
		pane(x, plinth + story * 1.28, story * 0.54, width * (1.55 if door and hall else 1.0),
			"trim", false, false, not (door and hall))
		if door:
			porch(x, base, plinth, story, hall)


func porch(x: float, base: float, plinth: float, story: float, hall: bool) -> void:
	var width := 3.15 if hall else 2.22
	var depth := 1.35 if hall else 0.82
	var roof := plinth + story * 0.83
	var steps := 5 if hall else 2
	for i: int in range(steps):
		var rise := (plinth - base + 0.03) * (i + 1) / steps
		var tread := depth + (steps - 1 - i) * 0.24
		box("stone", Vector3(x, base + rise * 0.5, tread * 0.5),
			Vector3(width - 0.22, rise, tread))
	for side: float in [-1.0, 1.0]:
		box("trim", Vector3(x + side * (width * 0.5 - 0.17), (roof + plinth) * 0.5, depth - 0.13),
			Vector3(0.18, roof - plinth, 0.18))
	box("trim", Vector3(x, roof, depth * 0.5), Vector3(width, 0.25, depth + 0.18))
	if hall:
		face([Vector3(x - width * 0.5, roof + 0.12, depth + 0.1),
			Vector3(x + width * 0.5, roof + 0.12, depth + 0.1),
			Vector3(x, roof + 0.67, depth + 0.1)], "trim")
		for side: float in [-1.0, 1.0]:
			var rail_x := x + side * (width * 0.5 - 0.18)
			for i: int in range(5):
				box("trim", Vector3(rail_x, plinth + 0.44 - i * 0.15, depth + i * 0.234),
					Vector3(0.052, 0.77, 0.052))
			var rail := BoxMesh.new()
			var first := Vector3(rail_x, plinth + 0.84, depth)
			var last := Vector3(rail_x, plinth + 0.24, depth + 0.94)
			rail.size = Vector3(0.094, 0.075, first.distance_to(last))
			rail.material = material("trim")
			var node := MeshInstance3D.new()
			node.mesh = rail
			node.transform = frame * Transform3D(
				Basis.looking_at(first - last, Vector3.UP), (first + last) * 0.5)
			own(node)


func hall_roof(outline: Array, roof: float) -> void:
	if outline.size() != 4:
		return
	frame = Transform3D.IDENTITY
	var center := Vector3.ZERO
	for point: Array in outline:
		center += flat(point) * 0.25
	for i: int in range(4):
		var a := flat(outline[i])
		var b := flat(outline[(i + 1) % 4])
		a += (a - center).normalized() * 0.26
		b += (b - center).normalized() * 0.26
		face([a + Vector3.UP * roof, b + Vector3.UP * roof,
			center + Vector3.UP * (roof + 1.8)], "roof")
	var cupola := CylinderMesh.new()
	cupola.radial_segments = 8
	cupola.top_radius = 0.96
	cupola.bottom_radius = 1.04
	cupola.height = 1.78
	cupola.material = material("trim")
	var drum := MeshInstance3D.new()
	drum.mesh = cupola
	drum.position = center + Vector3.UP * (roof + 2.49)
	own(drum)
	var cap := CylinderMesh.new()
	cap.radial_segments = 8
	cap.bottom_radius = 1.13
	cap.top_radius = 0.04
	cap.height = 0.77
	cap.material = material("roof")
	var cap_node := MeshInstance3D.new()
	cap_node.mesh = cap
	cap_node.position = center + Vector3.UP * (roof + 3.75)
	own(cap_node)
	for i: int in range(8):
		var angle := TAU * i / 8.0 + PI / 8.0
		var n := Vector3(sin(angle), 0, cos(angle))
		frame = Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), center)
		box("wood", Vector3(0, roof + 2.54, 0.96), Vector3(0.44, 1.02, 0.13))
		box("iron", Vector3(0, roof + 2.54, 1.04), Vector3(0.32, 0.88, 0.03))
		for slat: int in range(8):
			box("wood", Vector3(0, roof + 2.19 + slat * 0.10, 1.062), Vector3(0.32, 0.026, 0.02))


func craig_roof(outline: Array, roof: float) -> void:
	if outline.size() != 6:
		return
	frame = Transform3D.IDENTITY
	var a := flat(outline[0]) + Vector3.UP * roof
	var b := flat(outline[1]) + Vector3.UP * roof
	var c := flat(outline[2]) + Vector3.UP * roof
	var d := flat(outline[3]) + Vector3.UP * roof
	var e := flat(outline[4]) + Vector3.UP * roof
	var f := flat(outline[5]) + Vector3.UP * roof
	var join := a + c - b
	gable(a, b, c, join, 1.75)
	gable(d, join, f, e, 1.35)
	box("old_brick", c.lerp(b, 0.37) + Vector3.UP * 1.05, Vector3(0.64, 2.10, 0.64))
	box("old_brick", f.lerp(e, 0.45) + Vector3.UP * 0.83, Vector3(0.63, 1.66, 0.63))


func gable(a: Vector3, b: Vector3, c: Vector3, d: Vector3, rise: float) -> void:
	var near := (a + d) * 0.5 + Vector3.UP * rise
	var far := (b + c) * 0.5 + Vector3.UP * rise
	face([a, b, far], "roof")
	face([a, far, near], "roof")
	face([d, far, c], "roof")
	face([d, near, far], "roof")
	face([a, near, d], "wood")
	face([b, c, far], "wood")


func pane(x: float, sill: float, height: float, width: float, trim: String, door: bool,
		arch: bool, shutters := false, glazing := "glass") -> void:
	var y := sill + height * 0.5
	box(trim, Vector3(x, y, 0.085), Vector3(width + 0.13, height + 0.13, 0.12))
	box(glazing, Vector3(x, y, 0.15), Vector3(width, height - 0.04, 0.028))
	box(trim, Vector3(x, sill - 0.03, 0.14), Vector3(width + 0.22, 0.11, 0.22))
	box("iron", Vector3(x, y + height * 0.10, 0.178), Vector3(width, 0.035, 0.04))
	if door or shutters:
		box(trim, Vector3(x, y, 0.18), Vector3(0.055, height, 0.035))
	if shutters:
		for side: float in [-1.0, 1.0]:
			box("shutter", Vector3(x + side * (width * 0.5 + 0.17), y, 0.118),
				Vector3(0.25, height, 0.055))
	if arch:
		var spring := sill + height
		var last := Vector3(x + width * 0.59, spring, 0.16)
		for i: int in range(1, 9):
			var angle := PI * i / 8.0
			var point := Vector3(x + cos(angle) * width * 0.59, spring + sin(angle) * width * 0.24, 0.16)
			bar(last, point, trim, 0.10, 0.14)
			face([Vector3(x, spring - 0.03, 0.15), last, point], glazing)
			last = point


func skin(length: float, bottom: float, top: float, finish: String) -> void:
	box(finish, Vector3(0, (bottom + top) * 0.5, 0.008), Vector3(length, top - bottom, 0.072))


func band(length: float, y: float, finish: String, height: float, depth: float) -> void:
	box(finish, Vector3(0, y, depth * 0.5), Vector3(length, height, depth))


func bar(a: Vector3, b: Vector3, finish: String, width: float, depth: float) -> void:
	var vector := b - a
	box(finish, (a + b) * 0.5, Vector3(vector.length() + 0.027, width, depth), atan2(vector.y, vector.x))


func box(finish: String, point: Vector3, size: Vector3, roll := 0.0) -> void:
	if not boxes.has(finish):
		boxes[finish] = []
	var basis := Basis(Vector3.BACK, roll) * Basis.from_scale(size)
	boxes[finish].append(frame * Transform3D(basis, point))


func face(points: Array, finish: String) -> void:
	if not triangles.has(finish):
		triangles[finish] = []
	for index: int in [0, 2, 1, 0, 1, 2]:
		triangles[finish].append(frame * (points[index] as Vector3))


func lettering(value: String, y: float, size: int, scale_m: float, depth: float, tint: Color) -> void:
	var label := Label3D.new()
	label.text = value
	label.font_size = size
	label.pixel_size = scale_m
	label.outline_size = 0
	label.modulate = tint
	label.transform = frame * Transform3D(Basis.IDENTITY, Vector3(0, y, depth))
	own(label)


func material(finish: String) -> StandardMaterial3D:
	if not materials.has(finish):
		var palette := {"old_brick": "a36851", "red_brick": "a85747", "stone": "b9aa95",
			"wood": "e2d6bc", "wood_joint": "c3b599", "trim": "ede3ce", "shutter": "343e36",
			"iron": "383c3b", "glass": "4d5d61", "roof": "3d4345", "canvas": "302e30",
			"oxide": "964e47", "stucco": "c9c5b9", "street_green": "305c4c", "lamp_glass": "d9cbb0",
			"pole": "696255", "cable": "302e2b", "roof_trim": "a79b85", "painted_brick": "b16558",
			"aluminum": "a4a9a5", "factory_glass": "3b515a", "coping": "9f9a8e"}
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(palette[finish])
		mat.roughness = 0.16 if finish == "glass" else 0.88
		if finish == "glass":
			mat.metallic = 0.53
		elif finish == "factory_glass":
			mat.roughness = 0.26
			mat.metallic = 0.37
		elif finish == "aluminum":
			mat.roughness = 0.38
			mat.metallic = 0.35
		if finish in ["old_brick", "red_brick", "painted_brick"]:
			mat = preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate()
			mat.albedo_color = Color("e6d4c5" if finish == "old_brick" else "fff0df")
			if finish == "painted_brick":
				mat.albedo_color = Color(1.03, 0.75, 0.72)
				mat.normal_scale = 0.44
		if finish in ["oxide", "stucco"]:
			var masonry := preload("res://assets/shockoe_materials/warehouse_brick.tres")
			mat.normal_enabled = true
			mat.normal_texture = masonry.normal_texture
			mat.normal_scale = 0.52 if finish == "oxide" else 0.23
			mat.roughness_texture = masonry.roughness_texture
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		materials[finish] = mat
	return materials[finish]


func own(node: Node3D) -> void:
	root.add_child(node, true)
	node.owner = root


static func flat(point: Array) -> Vector3:
	return Vector3(point[0], 0, point[1])
