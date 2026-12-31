extends RefCounted
## Bake original façade geometry over the streamed GIS building shells.

var root: Node3D
var boxes := {}
var triangles := {}
var flat_triangles := {}
var materials := {}
var frame := Transform3D.IDENTITY
const MATURE_CROWN := preload("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn")
const Joinery := preload("res://tools/facade_joinery.gd")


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
		var wall_style: String = str(wall.get("style", site.style))
		match wall_style:
			"mural_wall":
				mural_wall(length, bottom, top, wall.get("visual_observation", {}))
			"painted_store", "awning_store", "cream_store", "reviewed_store":
				var cladding := float(wall.get("cladding_depth_m", 0.0))
				frame.origin += n * cladding
				storefront(length, floor_y, bottom, top, wall_style, wall.entrance,
					wall.get("awning_entry", {}), wall.get("visual_observation", {}), cladding)
			"feed_store":
				feed_store(length, floor_y, bottom, top)
			"industrial_annex":
				industrial_annex(length, bottom, top, wall)
			"warehouse":
				warehouse(length, floor_y, bottom, top, wall.entrance, wall.get("side_entry", false),
					site.get("painted_brick", false), site.get("roof_cornice", false))
			"row_house":
				row_house(length, floor_y, bottom, top, wall.entrance,
					wall.get("visual_observation", {}))
				for position: float in wall.get("downspouts", []):
					downspout(length * position, floor_y, top)
			"factory_conversion":
				factory_conversion(length, floor_y, bottom, top, wall.panel_count, wall.entrance)
			"market_store":
				market_store(length, floor_y, bottom, top, wall.entrance)
			"cooperage":
				cooperage(length, floor_y, bottom, top, wall.panel_count, wall.entrance)
			"paneled_apartments":
				paneled_apartments(length, floor_y, bottom, top, wall.get("visual_observation", {}))
			"brick_lofts":
				brick_lofts(length, floor_y, bottom, top, int(site.get("stories", 0)),
					wall.get("visual_observation", {}))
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
	bake_triangles(triangles, false)
	bake_triangles(flat_triangles, true)
	root.set_meta("wall_probes", probes)
	return {"root": root, "bounds": bounds.grow(3.0)}


func bake_triangles(faces: Dictionary, flat_shading: bool) -> void:
	for finish: String in faces:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(material(finish))
		if flat_shading:
			tool.set_smooth_group(-1)
		var vertices: Array = faces[finish]
		var textured := flat_shading and masonry_uv(finish)
		for index in range(0, vertices.size(), 3):
			var a: Vector3 = vertices[index]
			var b: Vector3 = vertices[index + 1]
			var c: Vector3 = vertices[index + 2]
			var normal := (c - a).cross(b - a).normalized()
			var across := Vector3.UP.cross(normal).normalized() if absf(normal.y) < 0.95 else Vector3.RIGHT
			var down := across.cross(normal).normalized()
			for point: Vector3 in [a, b, c]:
				if textured:
					tool.set_uv(Vector2(point.dot(across) / 1.35, point.dot(down) / 1.15))
				tool.add_vertex(point)
		tool.generate_normals()
		if textured:
			tool.generate_tangents()
		var node := MeshInstance3D.new()
		node.mesh = tool.commit()
		node.visibility_range_end = 170.0
		own(node)


class BoxBake:
	var finish := ""
	var positions: PackedVector3Array
	var normals: PackedVector3Array
	var indices: PackedInt32Array
	var textured := false
	var verts := PackedVector3Array()
	var directions := PackedVector3Array()
	var uv := PackedVector2Array()
	var tangents := PackedFloat32Array()


func _begin_box_bake(finish: String) -> BoxBake:
	# Store the actual vertex arrays so the same bake works without a renderer.
	var state := BoxBake.new()
	state.finish = finish
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var cube := unit.get_mesh_arrays()
	state.positions = cube[Mesh.ARRAY_VERTEX]
	state.normals = cube[Mesh.ARRAY_NORMAL]
	state.indices = cube[Mesh.ARRAY_INDEX]
	state.textured = masonry_uv(finish)
	return state


func _append_box_bake(state: BoxBake, transforms: Array) -> void:
	var finish := state.finish
	var positions := state.positions
	var normals := state.normals
	var indices := state.indices
	for transform: Transform3D in transforms:
		var normal_basis := transform.basis.inverse().transposed()
		for index: int in indices:
			var p: Vector3 = transform * positions[index]
			var n: Vector3 = (normal_basis * normals[index]).normalized()
			state.verts.append(p)
			state.directions.append(n)
			if state.textured:
				# Project in metres along each wall so courses stay level on diagonal streets.
				var u := Vector3.UP.cross(n).normalized() if absf(n.y) < 0.95 else Vector3.RIGHT
				var v := u.cross(n).normalized()
				state.uv.append(Vector2(p.dot(u) / 1.35, p.dot(v) / 1.15))
				state.tangents.append_array(PackedFloat32Array([u.x, u.y, u.z, -1.0]))
			elif finish == "display_glass":
				state.uv.append(Vector2(positions[index].x + 0.5, 0.5 - positions[index].y))


func _commit_box_bake(state: BoxBake) -> void:
	var finish := state.finish
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = state.verts
	arrays[Mesh.ARRAY_NORMAL] = state.directions
	if not state.uv.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = state.uv
	if state.textured:
		arrays[Mesh.ARRAY_TANGENT] = state.tangents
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


func bake_boxes(finish: String, transforms: Array) -> void:
	var state := _begin_box_bake(finish)
	_append_box_bake(state, transforms)
	_commit_box_bake(state)


func storefront(length: float, base: float, bottom: float, top: float, style: String,
		entrance: bool, awning_entry: Dictionary, observation: Dictionary = {}, cladding := 0.0) -> void:
	var finish := "oxide" if style == "painted_store" else "stucco"
	var observed_openings: Array = observation.get("openings", [])
	var reviewed_blank: bool = style == "reviewed_store" and observation.get("replace_procedural_openings", false)
	if not observed_openings.is_empty() or reviewed_blank:
		var use_photo_finish := style == "reviewed_store"
		var photo_finish: Dictionary = observation.get("storefront_finish", {}) if use_photo_finish else {}
		if use_photo_finish:
			finish = "paint:" + str(observation.get("finish_hex", "#a65f45"))
		var cornice := str(photo_finish.get("cornice", ""))
		var bay: Dictionary = photo_finish.get("bay", {})
		var frontage: Dictionary = photo_finish.get("frontage", {})
		var joinery: Dictionary = frontage.get("joinery", {})
		var shop_joinery: bool = frontage.get("profiled_shop", false)
		var mill_frontage: bool = frontage.get("industrial_sashes", false)
		if mill_frontage:
			finish = "industrial_masonry"
		elif bay.has("historic_turret"):
			finish = "broad_bay_brick"
		elif frontage.get("brick_relief", false):
			finish = "brick:" + str(observation.get("finish_hex", "#a65f45"))
		if shop_joinery:
			finish = "deep_red_brick"
		if bay.is_empty():
			var roof_band := float(frontage.get("roof_band_m", 0.0))
			var eave_y := top - maxf(0.12, roof_band)
			band(length, eave_y, "iron" if cornice.is_empty() else "paint:" + cornice, 0.16, 0.20)
			if mill_frontage:
				band(length, top - 0.055, "iron", 0.09, 0.39)
				band(length, top - 0.22, "stone", 0.16, 0.36)
				band(length, top - 0.40, finish, 0.19, 0.26)
				band(length, top - 0.57, "stone", 0.07, 0.16)
			if frontage.get("raised_store_cornice", false):
				var crown := "paint:" + cornice
				band(length, top - 0.055, crown, 0.11, 0.32)
				band(length, top - 0.24, crown, 0.13, 0.40)
				band(length, top - 0.68, crown, 0.105, 0.26)
				var count := maxi(4, roundi(length / 0.48))
				for corbel in range(count):
					var x := length * ((corbel + 0.5) / count - 0.5)
					for step in range(3):
						box(crown, Vector3(x, top - 0.58 + step * 0.092, 0.19 + step * 0.044),
							Vector3(0.125, 0.10, 0.20))
			elif frontage.get("layered_cornice", false):
				var crown := "paint:" + cornice
				band(length, top - 0.075, crown, 0.13, 0.38)
				band(length, top - 0.20, crown, 0.12, 0.32)
				band(length, top - 0.34, crown, 0.11, 0.23)
				var count := maxi(4, roundi(length / 0.33))
				for dentil in range(count):
					var at := length * ((dentil + 0.5) / count - 0.5)
					box(crown, Vector3(at, top - 0.28, 0.22), Vector3(0.12, 0.11, 0.16))
			if roof_band > 0.2:
				var half := length * 0.5
				shingle_slope(Vector3(-half, eave_y, 0.35), Vector3(half, eave_y, 0.35),
					Vector3(-half, top + 0.04, 0.075), Vector3(half, top + 0.04, 0.075),
					frontage.get("slate_roof", false))
				if frontage.has("roof_oculus_center"):
					var at := (float(frontage.roof_oculus_center) - 0.5) * length
					var oculus_y := eave_y + roof_band * 0.52
					var oculus := Vector3(at, oculus_y, 0.375)
					box(finish, oculus - Vector3.BACK * 0.115, Vector3(0.56, 0.57, 0.23))
					gable_oculus(oculus + Vector3.BACK * 0.018, 0.16)
			if frontage.has("front_gable"):
				var gable_width := length * float(frontage.front_gable)
				var gable_x := (float(frontage.get("front_gable_center", 0.5)) - 0.5) * length
				var spring := eave_y + float(frontage.get("front_gable_spring_m", 0.0))
				var rise := float(frontage.get("front_gable_rise_m", top + 0.10 - spring))
				var projection_base := lerpf(bottom, top, float(frontage.get("front_gable_base", 0.46)))
				box(finish, Vector3(gable_x, (projection_base + spring) * 0.5, 0.203),
					Vector3(gable_width, spring - projection_base, 0.354))
				if frontage.get("wall_dormer", false):
					wall_dormer_face(gable_x, gable_width, spring, rise, finish)
				else:
					trimmed_pediment(gable_x, gable_width, spring, rise, 0.38, finish, "stone")
				if frontage.has("front_gable_depth_m"):
					var ridge_back := Vector3(gable_x, top + 0.04, -float(frontage.front_gable_depth_m))
					var peak := Vector3(gable_x, spring + rise, 0.38)
					for side: float in [-1.0, 1.0]:
						var verge := Vector3(gable_x + side * gable_width * 0.5, spring, 0.38)
						var heel := Vector3(verge.x, eave_y, ridge_back.z)
						face([verge, heel, ridge_back], "turret_slate")
						face([verge, ridge_back, peak], "turret_slate")
				if frontage.has("gable_oculus_m"):
					var radius := float(frontage.gable_oculus_m)
					gable_oculus(Vector3(gable_x, spring + rise * 0.24, 0.435), radius)
				if frontage.get("gable_vent", false):
					var vent := Vector3(gable_x, spring + rise * 0.33, 0.40)
					box("roof_trim", vent, Vector3(0.25, 0.39, 0.067))
					box("wood_joint", vent + Vector3.BACK * 0.04, Vector3(0.118, 0.24, 0.028))
		if frontage.has("roof_hip"):
			var roof: Dictionary = frontage.roof_hip
			var half := length * float(roof.width) * 0.5
			var x := (float(roof.center) - 0.5) * length
			hip_cap(x - half, x + half, top - 0.04, 0.20, -float(roof.depth_m),
				float(roof.rise_m), float(roof.get("peak_fraction", 0.5)))
		var wall_height := top - bottom
		if joinery.is_empty():
			skin(length, bottom, top, finish)
			if cladding > 0.0:
				box(finish, Vector3(0, (bottom + top) * 0.5, -cladding * 0.5),
					Vector3(length, top - bottom, cladding))
		else:
			var trim_finish := "paint:" + str(photo_finish.get("upper_trim", "#d5c9b3"))
			Joinery.build(self, length, bottom, top, finish, trim_finish, observed_openings, joinery)
			var return_width := float(frontage.get("left_masonry_return_m", 0.0))
			if return_width > 0.0:
				box(finish, Vector3(-length * .5 - return_width * .48, (bottom + top) * .5, -.094),
					Vector3(return_width + .035, wall_height, .297))
			for course: Array in frontage.get("profiled_stringcourses", []):
				var y := bottom + wall_height * float(course[0])
				var rise := float(course[1])
				var projection := float(course[2])
				var shade := "paint:" + str(course[3])
				var center := -return_width * .5
				var span := length + return_width
				box(shade, Vector3(center, y, projection * .5), Vector3(span, rise, projection))
				box(shade, Vector3(center, y + rise * .45, (projection + .064) * .5),
					Vector3(span + .06, .036, projection + .064))
				box("roof_trim", Vector3(center, y - rise * .42, (projection + .016) * .5),
					Vector3(span, .032, projection + .016))
		if frontage.has("rounded_bay"):
			bake_rounded_bay(length, bottom, top, finish, frontage.rounded_bay)
		for position: float in frontage.get("paired_pilasters", []):
			var x := (position - 0.5) * length
			box("paint:#bcaa83", Vector3(x, top - wall_height * .22, 0.06),
				Vector3(.15, wall_height * .43, .16))
		for position: float in frontage.get("frieze_panels", []):
			var x := (position - 0.5) * length
			for side: float in [-1.0, 1.0]:
				box("paint:#8d7755", Vector3(x + side * .34, top - wall_height * .105, .048),
					Vector3(.56, wall_height * .16, .025))
		if frontage.has("shared_lintel"):
			var lintel: Array = frontage.shared_lintel
			var center := (float(lintel[0]) - 0.5) * length
			var y := lerpf(bottom, top, float(lintel[2]))
			box("stone", Vector3(center, y, 0.38), Vector3(float(lintel[1]) * length, 0.15, 0.21))
			box("trim", Vector3(center, y + 0.09, 0.39), Vector3(float(lintel[1]) * length + 0.08, 0.065, 0.23))
		var lap_pitch := float(frontage.get("siding_pitch_m", 0.0))
		if lap_pitch > 0.1 and joinery.is_empty():
			var siding_top := top - float(frontage.get("roof_band_m", 0.0))
			for course in range(floori((siding_top - bottom) / lap_pitch)):
				box(finish, Vector3(0, bottom + (course + 1) * lap_pitch - 0.02, 0.047),
					Vector3(length, 0.026, 0.04))
		if frontage.has("parapet_crown_m"):
			segmental_parapet(length, top, float(frontage.parapet_crown_m), finish)
		for step: Array in frontage.get("parapet_steps", []):
			var span := (float(step[1]) - float(step[0])) * length
			var center := (0.5 * (float(step[0]) + float(step[1])) - 0.5) * length
			var rise := float(step[2])
			box(finish, Vector3(center, top + rise * 0.5 - 0.025, -0.075), Vector3(span, rise + 0.05, 0.21))
			box("roof", Vector3(center, top + rise, -0.075), Vector3(span + 0.02, 0.075, 0.26))
		if photo_finish.has("lower"):
			var split := bottom + wall_height * float(photo_finish.split)
			var left := (float(photo_finish.get("lower_start", 0.0)) - 0.5) * length
			var right := (float(photo_finish.get("lower_end", 1.0)) - 0.5) * length
			box("paint:" + str(photo_finish.lower), Vector3((left + right) * 0.5, (bottom + split) * 0.5, 0.052),
				Vector3(right - left, split - bottom, 0.038))
			if photo_finish.has("fascia"):
				var fascia := "paint:" + str(photo_finish.fascia)
				if shop_joinery:
					profiled_shop_surround(length, bottom, split, fascia)
				elif frontage.has("fascia_depth_m"):
					var fascia_depth := float(frontage.fascia_depth_m)
					band(length, split + 0.20, fascia, 0.42, fascia_depth)
					band(length, split + 0.43, fascia, 0.10, fascia_depth + 0.045)
					var apron := float(frontage.get("fascia_apron_m", 0.0))
					if apron > 0.0:
						band(length, split - apron * 0.5, fascia, apron + 0.025, fascia_depth + 0.015)
				else:
					band(length, split, fascia, 0.18, 0.24)
			if photo_finish.get("awning", false):
				var spans: Array = photo_finish.get("awning_spans", [0.5])
				var awning_width := length * (0.24 if spans.size() > 1 else 0.96)
				var awning_basis := Basis(Vector3.RIGHT, 0.28) * Basis.from_scale(Vector3(awning_width, 0.10, 0.95))
				if not boxes.has("canvas"):
					boxes["canvas"] = []
				for center: float in spans:
					boxes["canvas"].append(frame * Transform3D(awning_basis,
						Vector3((center - 0.5) * length, split - 0.24, 0.53)))
		for pier: float in photo_finish.get("piers", []):
			box(finish, Vector3((pier - 0.5) * length, (bottom + top) * 0.5, 0.16),
				Vector3(length * 0.023, wall_height, 0.25))
		if mill_frontage:
			for position: float in frontage.get("pilaster_positions", []):
				var x := (position - 0.5) * length
				box(finish, Vector3(x, (bottom + top - 0.44) * 0.5, 0.09),
					Vector3(0.15, wall_height - 0.44, 0.13))
				box("industrial_stone", Vector3(x, top - 0.62, 0.13), Vector3(0.24, 0.13, 0.20))
		if frontage.has("porch_span"):
			profile_porch(length, base + float(frontage.get("porch_grade_offset_m", 0.0)), frontage)
		if frontage.has("entry_marquee"):
			entry_marquee(length, base, frontage.entry_marquee)
		if photo_finish.get("porch", false):
			var porch_roof := base + minf(2.85, wall_height * 0.43)
			var post_base := bottom
			if bay.is_empty():
				box("roof", Vector3(0, porch_roof, 0.7), Vector3(length * 0.95, 0.18, 1.5))
			else:
				porch_roof = base + float(bay.porch_eave_m)
				post_base = base + float(bay.deck_rise_m)
				bay_house_porch(length, base, post_base, observed_openings)
				var half := length * 0.485
				shingle_slope(Vector3(-half, porch_roof, 1.51), Vector3(half, porch_roof, 1.51),
					Vector3(-half, porch_roof + 0.38, 0.04), Vector3(half, porch_roof + 0.38, 0.04))
			box("trim", Vector3(0, porch_roof - 0.12, 1.43), Vector3(length * 0.95, 0.18, 0.11))
			for column: float in [-0.44, -0.15, 0.15, 0.44]:
				var post_x := column * length
				box("trim", Vector3(post_x, (post_base + porch_roof) * 0.5, 1.34),
					Vector3(0.12, porch_roof - post_base, 0.12))
				if not bay.is_empty():
					for collar_y: float in [post_base + 0.075, porch_roof - 0.22]:
						box("trim", Vector3(post_x, collar_y, 1.34), Vector3(0.18, 0.13, 0.18))
		if not bay.is_empty():
			storefront_bay(length, bottom, wall_height, finish, bay)
		var shallow_bay: Dictionary = frontage.get("shallow_window_bay", {})
		if not shallow_bay.is_empty():
			shallow_window_bay(length, bottom, top, finish, shallow_bay)
		for opening: Dictionary in observed_openings:
			if not joinery.is_empty():
				break
			var bounds: Dictionary = opening.get("bounds_fraction", {})
			if bounds.is_empty():
				continue
			var x := (float(bounds.get("left", 0.5)) + float(bounds.get("width", 0.0)) * 0.5 - 0.5) * length
			var sill := bottom + float(bounds.get("bottom", 0.0)) * wall_height
			var height := float(bounds.get("height", 0.0)) * wall_height
			var width := float(bounds.get("width", 0.0)) * length
			if height <= 0.1 or width <= 0.1 or sill + height >= top - 0.08:
				continue
			var kind: String = opening.get("kind", "window")
			var opening_head: String = opening.get("head", "")
			if opening_head in ["gothic_lancet", "dormer_lancet"]:
				gothic_lancet(x, sill, height, width, "stone", "sash_glass", opening_head == "dormer_lancet")
				continue
			if frontage.get("shop_paint", "") != "" and kind in ["door", "display"]:
				var panel_paint := "paint:" + str(opening.get("paint_hex", frontage.shop_paint))
				var solid := float(opening.get("solid_panel_fraction", 0.0))
				if shop_joinery:
					profiled_shop_opening(x, sill, height, width, panel_paint, kind == "door", solid,
						str(opening.get("address_number", "")))
				else:
					carpentered_shop_panel(x, sill, height, width, panel_paint, kind == "door", solid)
				continue
			if mill_frontage:
				var industrial_entry := kind in ["door", "double_door"]
				industrial_segmental_sash(x, sill, height, width, industrial_entry, kind == "double_door")
				if industrial_entry and frontage.get("entry_lights", []).any(
						func(center: float) -> bool: return absf(x / length + 0.5 - center) < 0.014):
					industrial_entry_light(x, sill + height + width * 0.15)
				continue
			if kind == "door" and frontage.has("porch_span"):
				var center := x / length + 0.5
				var span: Array = frontage.porch_span
				if float(span[0]) < center and center < float(span[1]):
					height = clampf(base + float(frontage.porch_eave_m) - 0.18 - sill, 0.1, height)
			var trim := "wood_joint" if kind == "display" else "iron"
			var glazing := "display_glass" if kind == "display" else "glass"
			if use_photo_finish:
				var lower_trim := str(photo_finish.get("trim", "#4a443c"))
				trim = "paint:" + str(photo_finish.get("upper_trim", lower_trim) if kind == "window" else lower_trim)
				if kind != "window":
					glazing = "dark_store_glass"
			if not bay.is_empty() and kind == "door":
				var transom := minf(height * 0.13, 0.31)
				pane(x, sill, height - transom, width, trim, true, false, false, glazing)
				var transom_y := sill + height - transom * 0.5
				box(trim, Vector3(x, transom_y, 0.085), Vector3(width + 0.13, transom + 0.06, 0.12))
				box("sash_glass", Vector3(x, transom_y + 0.02, 0.15), Vector3(width, transom - 0.08, 0.028))
				continue
			var sash_depth := 0.0
			if frontage.get("gable_sashes", false) and kind == "window":
				var sash_center := x / length + 0.5
				if absf(sash_center - float(frontage.front_gable_center)) < float(frontage.front_gable) * 0.46:
					sash_depth = 0.34
			if not shallow_bay.is_empty() and kind == "window":
				var window_center := x / length + 0.5
				var within_span := absf(window_center - float(shallow_bay.center)) < float(shallow_bay.width) * 0.48
				var above_base := sill >= lerpf(bottom, top, float(shallow_bay.bottom))
				if within_span and above_base:
					sash_depth = float(shallow_bay.depth_m)
			pane(x, sill, height, width, trim, kind == "door",
				opening.get("head", "") in ["round_arch", "segmental_arch"], false, glazing, sash_depth,
				(not bay.is_empty() or frontage.get("painted_sash", false)) and kind == "window")
			if opening.get("six_light_sash", false):
				for line: float in [-1.0, 1.0]:
					box(trim, Vector3(x + line * width / 6.0, sill + height * 0.5, 0.183 + sash_depth),
						Vector3(0.026, height - 0.08, 0.029))
			elif kind == "window" and int(opening.get("lights", 1)) == 2:
				box(trim, Vector3(x, sill + height * 0.5, 0.183 + sash_depth),
					Vector3(0.031, height - 0.08, 0.029))
			if frontage.get("stone_lintels", false) and kind == "window":
				box("stone", Vector3(x, sill + height + 0.11, 0.095), Vector3(width + 0.25, 0.14, 0.18))
				if frontage.get("raised_store_cornice", false):
					box("paint:#b3a48d", Vector3(x, sill + height + 0.17, 0.12),
						Vector3(width + 0.32, 0.065, 0.24))
					box(trim, Vector3(x, sill - 0.10, 0.115), Vector3(width + 0.16, 0.045, 0.22))
			if opening.get("head", "") == "pointed_arch":
				var spring := sill + height
				var a := Vector3(x - width * 0.5, spring, 0.155)
				var b := Vector3(x + width * 0.5, spring, 0.155)
				var peak := Vector3(x, spring + width * 0.42, 0.155)
				face([a, b, peak], glazing)
				bar(a, peak, trim, 0.07, 0.09)
				bar(b, peak, trim, 0.07, 0.09)
		var balcony: Dictionary = observation.get("balcony", {})
		if not balcony.is_empty():
			var left: float = float(balcony.get("left", 0.0))
			var right: float = float(balcony.get("right", 1.0))
			var balcony_width := maxf(0.0, right - left) * length
			var center := (left + right - 1.0) * length * 0.5
			var balcony_y := bottom + float(balcony.get("height_fraction", 0.55)) * wall_height
			if balcony_width > 0.5:
				box("iron", Vector3(center, balcony_y, 0.39), Vector3(balcony_width, 0.09, 0.62))
				box("iron", Vector3(center, balcony_y + 0.78, 0.64), Vector3(balcony_width, 0.065, 0.065))
				var posts := maxi(2, ceili(balcony_width / 0.8))
				for post in range(posts + 1):
					var post_x := center - balcony_width * 0.5 + balcony_width * post / posts
					box("iron", Vector3(post_x, balcony_y + 0.40, 0.64), Vector3(0.055, 0.78, 0.065))
		return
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
		var p: Array = site.trees[i]
		plant_maple(Vector3(p[0], p[1], p[2]), crown_scales[i % crown_scales.size()], i)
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


func profile_porch(length: float, base: float, profile: Dictionary) -> void:
	var span: Array = profile.porch_span
	var left := (float(span[0]) - 0.5) * length
	var right := (float(span[1]) - 0.5) * length
	var width := right - left
	var center := (left + right) * 0.5
	var depth := float(profile.porch_depth_m)
	var roof_y := base + float(profile.porch_eave_m)
	var deck := base + float(profile.get("deck_rise_m", 0.28))
	var rise := float(profile.get("porch_rise_m", 0.26))
	var overhang := depth + 0.09
	if profile.get("hip_porch", false):
		hip_cap(left, right, roof_y, overhang, 0.02, rise, 0.55)
	elif profile.get("standing_seam_porch", false):
		quad(Vector3(left, roof_y, overhang), Vector3(right, roof_y, overhang),
			Vector3(left, roof_y + rise, 0.03), Vector3(right, roof_y + rise, 0.03), "roof")
		var seams := maxi(2, roundi(width / 0.34))
		for seam in range(1, seams):
			var x := lerpf(left, right, float(seam) / seams)
			detail_rod(Vector3(x, roof_y + 0.026, overhang), Vector3(x, roof_y + rise + 0.026, 0.03),
				"turret_slate_seam", 0.025)
	else:
		shingle_slope(Vector3(left, roof_y, overhang), Vector3(right, roof_y, overhang),
			Vector3(left, roof_y + rise, 0.03), Vector3(right, roof_y + rise, 0.03),
			profile.get("slate_roof", false))
	box("trim", Vector3(center, roof_y - 0.045, depth), Vector3(width, 0.13, 0.13))
	if profile.get("built_up_porch", false):
		box("wood_joint", Vector3(center, roof_y - .112, depth), Vector3(width, .075, .19))
		box("trim", Vector3(center, roof_y + .011, depth + .018), Vector3(width + .07, .048, .24))
		box("trim", Vector3(center, deck + .021, depth - .005), Vector3(width + .07, .077, .20))
		box("wood_joint", Vector3(center, deck - .047, depth - .008), Vector3(width, .063, .13))
	if profile.get("pediment", false):
		var pediment_center := (float(profile.pediment_center) - 0.5) * length if profile.has("pediment_center") else center
		var pediment_width := width * float(profile.get("pediment_width_fraction", 0.74))
		trimmed_pediment(pediment_center, pediment_width, roof_y, rise + 0.12, overhang, "wood", "trim")
	if profile.has("lattice_span"):
		var screen: Array = profile.lattice_span
		var screen_left := (float(screen[0]) - .5) * length
		var screen_right := (float(screen[1]) - .5) * length
		var screen_depth := depth - .04
		var screen_top := deck - .075
		box("deep_red_brick", Vector3(center, (base + deck) * .5 - .035, depth * .43),
			Vector3(width, deck - base + .07, depth * .86))
		porch_lattice(screen_left, screen_right, base + .07, screen_top, screen_depth)
	else:
		box("stone", Vector3(center, (base + deck) * 0.5 - 0.08, depth * 0.5),
			Vector3(width, deck - base + 0.16, depth))
	var post_count := int(profile.get("post_count", 3 if width > 3.8 else 2))
	var posts: Array = profile.get("porch_posts", [])
	if posts.is_empty():
		for column in range(post_count):
			var x := lerpf(left + 0.11, right - 0.11, float(column) / (post_count - 1))
			posts.append(x / length + 0.5)
	for post: float in posts:
		var x := (post - 0.5) * length
		if profile.get("turned_porch_posts", false):
			var column_z := depth - .08
			box("trim", Vector3(x, deck + .12, column_z), Vector3(.114, .25, .114))
			turned_detail(Vector3(x, (deck + roof_y) * .5, column_z), roof_y - deck - .47, .038, .049, "trim")
			turned_detail(Vector3(x, roof_y - .37, column_z), .28, .036, .061, "trim")
			box("trim", Vector3(x, roof_y - .14, column_z), Vector3(.129, .245, .124))
		elif profile.get("round_porch_columns", false):
			turned_detail(Vector3(x, (deck + roof_y) * 0.5, depth - 0.08),
				roof_y - deck, 0.16, 0.12, "trim")
		else:
			box("trim", Vector3(x, (deck + roof_y) * 0.5, depth - 0.08),
				Vector3(0.105, roof_y - deck, 0.105))
		if profile.get("porch_post_caps", false):
			for y: float in [deck + 0.085, roof_y - 0.15]:
				box("trim", Vector3(x, y, depth - 0.08), Vector3(0.16, 0.12, 0.16))
		if profile.get("curved_porch_brackets", false):
			for side: float in [-1.0, 1.0]:
				var start := Vector3(x, roof_y - .39, depth - .071)
				var end := Vector3(x + side * .26, roof_y - .145, depth - .071)
				if end.x < left or end.x > right:
					continue
				var previous := start
				for n in range(1, 9):
					var t := n / 8.0
					var next := Vector3(lerpf(start.x, end.x, t * t), lerpf(start.y, end.y, sqrt(t)), start.z)
					detail_rod(previous, next, "trim", .054)
					previous = next
		elif profile.get("porch_fretwork", false):
			for side: float in [-1.0, 1.0]:
				var a := Vector3(x, roof_y - 0.33, depth - 0.08)
				var b := Vector3(x + side * 0.22, roof_y - 0.18, depth - 0.08)
				detail_rod(a, b, "trim", 0.045)
	if profile.get("porch_fretwork", false):
		var count := maxi(2, floori(width / 0.15))
		box("trim", Vector3(center, roof_y - 0.24, depth - 0.08), Vector3(width, 0.052, 0.064))
		for index in count:
			var x := left + width * (index + 0.5) / count
			box("trim", Vector3(x, roof_y - 0.156, depth - 0.076), Vector3(0.028, 0.13, 0.042))
	var railings: Array = profile.get("rail_spans", [profile.rail_span] if profile.has("rail_span") else [])
	for railing: Array in railings:
		var rail_a := (float(railing[0]) - 0.5) * length
		var rail_b := (float(railing[1]) - 0.5) * length
		for y: float in [deck + 0.13, deck + 0.78]:
			box("trim", Vector3((rail_a + rail_b) * 0.5, y, depth - 0.08),
				Vector3(rail_b - rail_a, 0.055, 0.07))
		var balusters := maxi(2, floori((rail_b - rail_a) / float(profile.get("baluster_spacing_m", .16))))
		for index in range(balusters):
			var x := lerpf(rail_a + 0.08, rail_b - 0.08, float(index) / (balusters - 1))
			box("trim", Vector3(x, deck + 0.45, depth - 0.08), Vector3(0.035, 0.64, 0.035))
	var stairs: Array = profile.get("entry_stairs", [profile.entry_steps] if profile.has("entry_steps") else [])
	for stair: float in stairs:
		var stair_x := (stair - 0.5) * length
		var stair_width := minf(float(profile.get("entry_width_m", 1.26)), width * 0.45)
		var risers := maxi(3, ceili((deck - base) / 0.18)) if profile.get("stair_rails", false) else 3
		for index in range(risers):
			var step_depth := (risers - index) * 0.21
			var step_height := (deck - base) * (index + 1) / risers
			box("stone", Vector3(stair_x, base + step_height * 0.5 - 0.03, depth + step_depth * 0.5),
				Vector3(stair_width, step_height + 0.06, step_depth))
		if profile.get("stair_rails", false):
			for side: float in [-1.0, 1.0]:
				var x := stair_x + side * stair_width * 0.5
				var top := Vector3(x, deck + 0.82, depth + .04)
				var toe := Vector3(x, base + 0.82, depth + risers * 0.21)
				detail_rod(top, toe, "trim", 0.058)
				detail_rod(toe, toe - Vector3.UP * 0.76, "trim", 0.053)
				if profile.get("built_up_porch", false):
					for index in range(1, risers):
						var ratio := float(index) / risers
						var rail := toe.lerp(top, ratio)
						detail_rod(rail, rail - Vector3.UP * .76, "trim", .036)


func porch_lattice(left: float, right: float, low: float, high: float, z: float) -> void:
	var height := high - low
	box("dark_store_glass", Vector3((left + right) * .5, (high + low) * .5, z - .04),
		Vector3(right - left, height, .036))
	for sign: float in [-1.0, 1.0]:
		for line in range(ceili((right - left + height) / .115)):
			var x := left - height + line * .115
			var a := maxf(0.0, left - x)
			var b := minf(height, right - x)
			if b - a < .012:
				continue
			var start := Vector3(x + a, low + a if sign > 0 else high - a, z)
			var end := Vector3(x + b, low + b if sign > 0 else high - b, z)
			detail_rod(start, end, "trim", .024)
	for y: float in [low, high]:
		detail_rod(Vector3(left, y, z), Vector3(right, y, z), "trim", .063)


func entry_marquee(length: float, base: float, profile: Dictionary) -> void:
	var left := (float(profile.left) - 0.5) * length
	var right := (float(profile.right) - 0.5) * length
	var width := right - left
	var x := (left + right) * 0.5
	var depth := float(profile.depth_m)
	var head := base + float(profile.height_m)
	box("street_green", Vector3(x, head, depth * .5), Vector3(width, .17, depth))
	box("turret_copper_edge", Vector3(x, head + .081, depth * .53),
		Vector3(width + .10, .054, depth * 1.05))
	box("turret_copper", Vector3(x, head - .117, depth - .04), Vector3(width - .05, .10, .12))
	var brackets := maxi(6, roundi(width / .58))
	for n in brackets:
		var px := left + width * (n + .5) / brackets
		box("street_green", Vector3(px, head - .158, depth - .28), Vector3(.105, .20, .48))


func bake_rounded_bay(length: float, bottom: float, top: float, finish: String, profile: Dictionary) -> void:
	var center := (float(profile.center) - 0.5) * length
	var radius := length * float(profile.width) * 0.5
	var depth := float(profile.depth_m)
	var foot := lerpf(bottom, top, float(profile.bottom))
	var eave := lerpf(bottom, top, float(profile.eave))
	var base_depth := 0.055
	var plinth_rise := float(profile.get("plinth_rise_m", 0.0))
	var outline := PackedVector3Array()
	for index in range(25):
		var angle := lerpf(-PI * 0.5, PI * 0.5, index / 24.0)
		outline.append(Vector3(center + sin(angle) * radius, foot, base_depth + cos(angle) * depth))
	for edge in range(outline.size() - 1):
		var a := outline[edge]
		var b := outline[edge + 1]
		var c := Vector3(a.x, eave, a.z)
		var d := Vector3(b.x, eave, b.z)
		quad(a, b, c, d, finish)
		for lift: float in [-0.09, 0.0, 0.075]:
			var offset := Vector3(0, lift, 0.053)
			detail_rod(c + offset, d + offset, "stone", 0.055)
		if plinth_rise > 0.0:
			var outer := Vector3(0, 0, 0.042)
			var base_a := Vector3(a.x, bottom - 0.09, a.z) + outer
			var base_b := Vector3(b.x, bottom - 0.09, b.z) + outer
			var crest_a := Vector3(a.x, bottom + plinth_rise, a.z) + outer
			var crest_b := Vector3(b.x, bottom + plinth_rise, b.z) + outer
			quad(base_a, base_b, crest_a, crest_b, "paint:#a89677")
			detail_rod(crest_a + outer, crest_b + outer, "stone", 0.085)
		if edge % 2 == 0:
			var base_trim := Vector3(0, 0.13, 0.025)
			detail_rod(a + base_trim, b + base_trim, "stone", 0.10)
	var wall_frame := frame
	for degrees: float in [-42.0, 0.0, 42.0]:
		var angle := deg_to_rad(degrees)
		var p := Vector3(center + sin(angle) * radius, 0.0, base_depth + cos(angle) * depth)
		var yaw := atan2(sin(angle) * depth, cos(angle) * radius)
		frame = wall_frame * Transform3D(Basis(Vector3.UP, yaw), p)
		var width := radius * (0.49 if degrees == 0.0 else 0.41)
		for opening: Array in [profile.lower_sash, profile.upper_sash]:
			var sill := lerpf(bottom, top, float(opening[0]))
			var height := (top - bottom) * float(opening[1])
			pane(0.0, sill, height, width, "trim", false, false, false, "sash_glass", -0.037, true)
			box("stone", Vector3(0, sill + height + 0.07, 0.072), Vector3(width + 0.14, 0.105, 0.16))
	frame = wall_frame
	var dome := float(profile.roof_rise_m)
	var roof_rings := [Vector2(1.0, 0.0), Vector2(0.95, 0.14), Vector2(0.83, 0.38),
		Vector2(0.58, 0.66), Vector2(0.30, 0.87), Vector2(0.025, 1.0)]
	var belly := depth + 0.16
	for ring in range(roof_rings.size() - 1):
		var low: Vector2 = roof_rings[ring]
		var high: Vector2 = roof_rings[ring + 1]
		for edge in range(24):
			var angle_a := TAU * edge / 24.0
			var angle_b := TAU * (edge + 1) / 24.0
			var a := Vector3(center + sin(angle_a) * radius * low.x, eave + dome * low.y, cos(angle_a) * belly * low.x)
			var b := Vector3(center + sin(angle_b) * radius * low.x, eave + dome * low.y, cos(angle_b) * belly * low.x)
			var c := Vector3(center + sin(angle_a) * radius * high.x, eave + dome * high.y, cos(angle_a) * belly * high.x)
			var d := Vector3(center + sin(angle_b) * radius * high.x, eave + dome * high.y, cos(angle_b) * belly * high.x)
			shingle_slope(a, b, c, d, true)
	turned_detail(Vector3(center, eave + dome + 0.05, 0.0), 0.17, 0.060, 0.018, "stone")


func shallow_window_bay(length: float, bottom: float, top: float, finish: String, profile: Dictionary) -> void:
	var center := (float(profile.center) - 0.5) * length
	var width := length * float(profile.width)
	var depth := float(profile.depth_m)
	var foot := lerpf(bottom, top, float(profile.bottom))
	var head := lerpf(bottom, top, float(profile.top))
	var outline := PackedVector3Array([Vector3(center - width * 0.5, foot, 0.05),
		Vector3(center - width * 0.36, foot, depth + 0.04),
		Vector3(center + width * 0.36, foot, depth + 0.04),
		Vector3(center + width * 0.5, foot, 0.05)])
	for edge in range(3):
		var a := outline[edge]
		var b := outline[edge + 1]
		var c := Vector3(a.x, head, a.z)
		var d := Vector3(b.x, head, b.z)
		quad(a, b, c, d, finish)
		detail_rod(a, b, "trim", 0.055)
		detail_rod(c, d, "trim", 0.060)
		face([c, d, Vector3(center, head + 0.20, 0.015)], "turret_slate")
		face([a, b, Vector3(center, foot, 0.035)], finish)


func hip_cap(left: float, right: float, y: float, front: float, back: float, rise: float, peak_fraction: float) -> void:
	var nose_a := Vector3(left, y, front)
	var nose_b := Vector3(right, y, front)
	var heel_a := Vector3(left, y, back)
	var heel_b := Vector3(right, y, back)
	var peak := Vector3(lerpf(left, right, peak_fraction), y + rise, lerpf(front, back, 0.64))
	shingle_slope(nose_a, nose_b, peak - Vector3.RIGHT * 0.045, peak + Vector3.RIGHT * 0.045, true)
	face([heel_a, nose_a, peak], "turret_slate")
	face([nose_b, heel_b, peak], "turret_slate")
	face([heel_b, heel_a, peak], "turret_slate")
	bar(nose_a, nose_b, "roof_trim", 0.08, 0.15)


func trimmed_pediment(x: float, width: float, spring: float, rise: float, z: float, field: String, trim: String) -> void:
	var a := Vector3(x - width * 0.5, spring, z)
	var b := Vector3(x + width * 0.5, spring, z)
	var peak := Vector3(x, spring + rise, z)
	face([a, b, peak], field)
	for segment: Array in [[a, peak], [peak, b], [a, b]]:
		bar(segment[0], segment[1], trim, 0.09, 0.20)


func wall_dormer_face(x: float, width: float, spring: float, rise: float, finish: String) -> void:
	var a := Vector3(x - width * 0.5, spring, 0.38)
	var b := Vector3(x + width * 0.5, spring, 0.38)
	var peak := Vector3(x, spring + rise, 0.38)
	if not flat_triangles.has(finish):
		flat_triangles[finish] = []
	flat_triangles[finish].append_array([frame * a, frame * peak, frame * b])
	for side: float in [-1.0, 1.0]:
		var shoulder := Vector3(x + side * width * 0.5, spring, 0.405)
		var edge := Vector3(x + side * (width * 0.5 + 0.12), spring - 0.035, 0.405)
		detail_rod(Vector3(peak.x, peak.y, 0.405), shoulder, "stone", 0.065)
		detail_rod(shoulder, edge, "stone", 0.063)
		box("stone", shoulder - Vector3.UP * 0.14, Vector3(0.11, 0.19, 0.11))


func gable_oculus(center: Vector3, radius: float) -> void:
	for step in range(12):
		var a := TAU * step / 12.0
		var b := TAU * (step + 1) / 12.0
		var from := center + Vector3(cos(a), sin(a), 0.0) * radius
		var to := center + Vector3(cos(b), sin(b), 0.0) * radius
		face([center, from, to], "sash_glass")
		detail_rod(from, to, "stone", 0.085)
	for arm: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT]:
		box("stone", center + arm * (radius + 0.065), Vector3(0.13, 0.13, 0.13))
	box("trim", center + Vector3.BACK * 0.02, Vector3(radius * 1.9, 0.038, 0.032))


func gothic_lancet(x: float, sill: float, height: float, width: float, trim: String, glazing: String,
		dormer := false) -> void:
	var spring := sill + height * (0.44 if dormer else 0.65)
	var rise := sill + height - spring
	var frame_depth := 0.402 if dormer else 0.495
	var casing := 0.044 if dormer else 0.075
	var middle := Vector3(x, spring, frame_depth)
	box(glazing, Vector3(x, (sill + spring) * 0.5, frame_depth),
		Vector3(width, spring - sill, 0.022))
	for side: float in [-1.0, 1.0]:
		var last := Vector3(x + side * width * 0.50, spring, frame_depth + 0.012)
		box(trim, Vector3(last.x, (sill + spring) * 0.5, last.z),
			Vector3(casing, spring - sill, 0.075 if dormer else 0.105))
		for step in range(1, 9):
			var t := step / 8.0
			var point := Vector3(x + side * width * 0.5 * (1.0 - t * t), spring + rise * t, last.z)
			face([middle, last, point], glazing)
			bar(last, point, trim, casing, 0.075 if dormer else 0.095)
			last = point
	box(trim, Vector3(x, sill - 0.035, frame_depth),
		Vector3(width + (0.08 if dormer else 0.18), 0.07 if dormer else 0.10, 0.09 if dormer else 0.19))
	box(trim, Vector3(x, (sill + spring) * 0.5, frame_depth + 0.018), Vector3(0.048, spring - sill, 0.055))
	if not dormer:
		box(trim, Vector3(x, sill + height * 0.43, frame_depth + 0.018), Vector3(width, 0.045, 0.05))
	for side: float in [-1.0, 1.0]:
		bar(middle, Vector3(x + side * width * 0.20, spring + height * 0.14, frame_depth + 0.018),
			trim, 0.044, 0.05)


func carpentered_shop_panel(x: float, sill: float, height: float, width: float, paint: String, door: bool,
		solid_panel_fraction := 0.0) -> void:
	var y := sill + height * 0.5
	var low := sill + height * (maxf(0.11, solid_panel_fraction) if door else 0.20)
	var transom := sill + height * 0.73
	box(paint, Vector3(x, y, 0.092), Vector3(width + 0.16, height + 0.10, 0.14))
	box("industrial_window_glass", Vector3(x, (low + transom) * 0.5, 0.173),
		Vector3(width - 0.04, transom - low, 0.025))
	box("industrial_window_glass", Vector3(x, sill + height * 0.855, 0.173),
		Vector3(width - 0.04, height * 0.20, 0.025))
	box(paint, Vector3(x, transom, 0.202), Vector3(width + 0.02, 0.095, 0.10))
	box(paint, Vector3(x, low, 0.201), Vector3(width + 0.02, 0.085, 0.09))
	if door:
		box("industrial_stone", Vector3(x + width * 0.31, sill + height * 0.43, 0.208),
			Vector3(0.035, 0.13, 0.051))
	else:
		box(paint, Vector3(x, (low + transom) * 0.5, 0.187), Vector3(0.052, transom - low, 0.04))


func profiled_shop_surround(length: float, bottom: float, spring: float, paint: String) -> void:
	# A backing frieze clears the legacy storefront trim. The narrow outer
	# courses give the visible millwork its stepped profile.
	band(length, spring + 0.26, paint, 0.52, 0.74)
	band(length, spring + 0.04, paint, 0.065, 0.78)
	band(length, spring + 0.115, "paint:#bbb1a0", 0.042, 0.81)
	band(length, spring + 0.23, paint, 0.10, 0.82)
	band(length, spring + 0.39, "paint:#bfb5a4", 0.040, 0.81)
	band(length, spring + 0.49, paint, 0.078, 0.86)
	for side: float in [-1.0, 1.0]:
		var x := side * (length * 0.5 - 0.115)
		box(paint, Vector3(x, (bottom + spring) * 0.5, 0.136), Vector3(0.20, spring - bottom, 0.20))
		box("paint:#c1b7a6", Vector3(x, (bottom + spring) * 0.5, 0.24),
			Vector3(0.128, spring - bottom - 0.42, 0.025))
		for y: float in [bottom + 0.09, spring - 0.09, spring + 0.49]:
			box(paint, Vector3(x, y, 0.20), Vector3(0.245, 0.105, 0.23))


func profiled_shop_opening(x: float, sill: float, height: float, width: float,
		paint: String, door: bool, solid: float, address_number: String) -> void:
	var cream := "paint:#d8cdb8"
	var glazing := "industrial_window_glass"
	var left := x - width * 0.5
	var right := x + width * 0.5
	if door:
		var transom := sill + height * (0.59 if solid >= 0.5 else 0.65)
		shop_glazing(Vector3(left, transom + 0.04, 0.134), Vector3(right, transom + 0.04, 0.134),
			sill + height - transom - 0.04, cream, glazing)
		box(paint, Vector3(x, (sill + transom) * 0.5, 0.129),
			Vector3(width, transom - sill, 0.105))
		var inset := Vector3(width - 0.14, (transom - sill) * 0.68, 0.025)
		box("paint:#87362d" if solid >= 0.5 else glazing,
			Vector3(x, lerpf(sill, transom, 0.54), 0.19), inset)
		box("industrial_stone", Vector3(right - 0.09, lerpf(sill, transom, 0.49), 0.232),
			Vector3(0.025, 0.11, 0.045))
		if not address_number.is_empty():
			var sign_position := Vector3(x, transom + height * 0.21, 0.175)
			box("dark_store_glass", sign_position, Vector3(width * 0.71, 0.19, 0.043))
			var numbers := Label3D.new()
			numbers.text = address_number
			numbers.font_size = 40
			numbers.pixel_size = 0.0038
			numbers.outline_size = 0
			numbers.modulate = Color("dfd6bd")
			numbers.transform = frame * Transform3D(Basis.IDENTITY, sign_position + Vector3.BACK * 0.024)
			own(numbers)
		return

	var sill_top := sill + height * 0.085
	var glass_top := sill + height * 0.72
	var return_width := width * 0.22
	var entry_side := Vector3(left, sill_top, 0.115)
	var corner := Vector3(left + return_width, sill_top, 0.51)
	var far_side := Vector3(right, sill_top, 0.51)
	var middle := corner.lerp(far_side, 0.51)
	for span: Array in [[entry_side, corner], [corner, middle], [middle, far_side]]:
		var a: Vector3 = span[0]
		var b: Vector3 = span[1]
		shop_glazing(a, b, glass_top - sill_top, cream, "dark_store_glass" if a == entry_side else glazing)
		quad(Vector3(a.x, sill, a.z), Vector3(b.x, sill, b.z), a, b, "paint:#b7ad9e")
		quad(Vector3(a.x, glass_top, a.z), Vector3(b.x, glass_top, b.z),
			Vector3(a.x, sill + height, a.z), Vector3(b.x, sill + height, b.z), cream)
		detail_rod(a - Vector3.UP * 0.025, b - Vector3.UP * 0.025, cream, 0.083)
	var reveal := Vector3(right, sill_top, 0.074)
	quad(far_side, reveal, Vector3(right, sill + height, far_side.z),
		Vector3(right, sill + height, reveal.z), cream)


func shop_glazing(a: Vector3, b: Vector3, height: float, trim: String, glass: String) -> void:
	var top := Vector3.UP * height
	quad(a, b, a + top, b + top, glass)
	for end: Vector3 in [a, b]:
		detail_rod(end, end + top, trim, 0.05)
	detail_rod(a, b, trim, 0.055)
	detail_rod(a + top, b + top, trim, 0.075)


func segmental_parapet(length: float, top: float, rise: float, finish: String) -> void:
	var span := length * 0.23
	var previous := Vector3(-span, top, 0.075)
	for index in range(1, 11):
		var x := lerpf(-span, span, index / 10.0)
		var current := Vector3(x, top + rise * (1.0 - pow(x / span, 2.0)), 0.075)
		quad(Vector3(previous.x, top - 0.035, 0.075), Vector3(x, top - 0.035, 0.075),
			previous, current, finish)
		bar(previous, current, finish, 0.09, 0.18)
		previous = current


func bay_house_porch(length: float, base: float, deck: float, openings: Array) -> void:
	var rise := deck - base
	box("stone", Vector3(0, base + (rise - 0.24) * 0.5, 0.70),
		Vector3(length * 0.95, rise + 0.24, 1.40))
	box("wood_joint", Vector3(0, deck - 0.035, 0.73), Vector3(length * 0.96, 0.07, 1.46))
	for opening: Dictionary in openings:
		if opening.get("kind", "") != "door":
			continue
		var bounds: Dictionary = opening.bounds_fraction
		var width: float = (float(bounds.width) + 0.065) * length
		var x: float = (float(bounds.left) + float(bounds.width) * 0.5 - 0.5) * length
		for step in range(3):
			var depth := 0.20 * (3 - step)
			var step_rise := rise * (step + 1) / 3.0
			box("stone", Vector3(x, base + step_rise * 0.5, 1.40 + depth * 0.5),
				Vector3(width, step_rise, depth))
		for side: float in [-1.0, 1.0]:
			var rail_x := x + side * width * 0.48
			box("trim", Vector3(rail_x, deck + 0.35, 1.39), Vector3(0.086, 0.70, 0.086))
			box("trim", Vector3(rail_x, base + 0.43, 1.97), Vector3(0.086, 0.64, 0.086))
			var first := Vector3(rail_x, deck + 0.68, 1.39)
			var last := Vector3(rail_x, base + 0.74, 1.97)
			if not boxes.has("trim"):
				boxes["trim"] = []
			var rail := Basis.looking_at(last - first).scaled_local(Vector3(0.08, 0.06, first.distance_to(last)))
			boxes["trim"].append(frame * Transform3D(rail, (first + last) * 0.5))
	var left := length * 0.19
	var right := length * 0.44
	for rail_y: float in [deck + 0.13, deck + 0.77]:
		box("trim", Vector3((left + right) * 0.5, rail_y, 1.34), Vector3(right - left, 0.065, 0.085))
	for index in range(9):
		var x := lerpf(left + 0.04, right - 0.04, index / 8.0)
		box("trim", Vector3(x, deck + 0.45, 1.34), Vector3(0.035, 0.62, 0.039))


func storefront_bay(length: float, bottom: float, height: float, finish: String, bay: Dictionary) -> void:
	var center := (float(bay.center) - 0.5) * length
	var span := float(bay.width) * length
	var depth := float(bay.depth_m)
	var sill := bottom + height * float(bay.bottom)
	var eave := bottom + height * float(bay.eave)
	var front_eave := eave + float(bay.front_eave_offset_m)
	var front_half := span * float(bay.front_width_fraction) * 0.5
	var historic_turret: Dictionary = bay.get("historic_turret", {})
	var cone_rise := float(bay.get("cone_rise_m", 0.0))
	var window_sill := bottom + height * float(bay.window_sill)
	var window_height := height * float(bay.window_height)
	var cap := "paint:" + str(bay.cornice)
	var outline := PackedVector3Array([
		Vector3(center - span * 0.5, 0, 0.03),
		Vector3(center - front_half, 0, depth),
		Vector3(center + front_half, 0, depth),
		Vector3(center + span * 0.5, 0, 0.03)])
	var wall_frame := frame
	for edge in range(3):
		var a := outline[edge]
		var b := outline[edge + 1]
		var delta := b - a
		var face_width := delta.length()
		var midpoint := (a + b) * 0.5
		quad(a + Vector3.UP * sill, b + Vector3.UP * sill,
			a + Vector3.UP * (front_eave if edge > 0 else eave),
			b + Vector3.UP * (front_eave if edge < 2 else eave), finish)
		if edge == 1 or edge == int(bay.get("return_edge", 0)) or bay.get("both_returns", false):
			frame = wall_frame * Transform3D(Basis(Vector3.UP, atan2(-delta.z, delta.x)), midpoint)
			var sash_fraction := float(bay.get("front_sash_fraction", 0.76)) if edge == 1 else 0.65
			var sash_width := face_width * sash_fraction
			pane(0, window_sill, window_height, sash_width,
				"trim", false, false, false, "sash_glass", -0.035, true)
			if not historic_turret.is_empty():
				turret_sash_trim(window_sill, window_height, sash_width)
			if bay.has("lower_window"):
				var lower: Array = bay.lower_window
				var lower_sill := bottom + height * float(lower[0])
				var lower_height := height * float(lower[1])
				pane(0, lower_sill, lower_height, sash_width * 0.89,
					"trim", false, false, false, "sash_glass", -0.035, true)
				if not historic_turret.is_empty():
					turret_sash_trim(lower_sill, lower_height, sash_width * 0.89)
			frame = wall_frame
	for edge in [1, 2]:
		face([outline[0] + Vector3.UP * sill, outline[edge] + Vector3.UP * sill,
			outline[edge + 1] + Vector3.UP * sill], finish)
	var ridge := bottom + height
	if bay.has("hood_rise_m"):
		var roof_y := eave + 0.02
		var roof_overhang := 0.14
		var apex := Vector3(center, roof_y + float(bay.hood_rise_m), -0.39)
		for edge in range(outline.size() - 1):
			var a := outline[edge]
			var b := outline[edge + 1]
			var eave_a := Vector3(a.x, roof_y, a.z + roof_overhang)
			var eave_b := Vector3(b.x, roof_y, b.z + roof_overhang)
			shingle_slope(eave_a, eave_b, apex - Vector3.RIGHT * 0.03, apex + Vector3.RIGHT * 0.03, true)
			quad(eave_a - Vector3.UP * 0.18, eave_b - Vector3.UP * 0.18, eave_a, eave_b, cap)
			detail_rod(eave_a, eave_b, cap, 0.12)
			detail_rod(eave_a - Vector3.UP * 0.095, eave_b - Vector3.UP * 0.095, cap, 0.07)
		band(length, ridge - 0.09, cap, 0.11, 0.14)
		return
	if cone_rise > 0.0:
		var rim_y := front_eave + 0.025
		var axis_z := -0.14
		var rim := PackedVector3Array()
		for point: Vector3 in outline:
			rim.append(Vector3(point.x + signf(point.x - center) * 0.04, rim_y, point.z + 0.105))
		# Continue the octagon behind the street-facing half, into the main roof.
		for edge in range(outline.size() - 1, -1, -1):
			var point := rim[edge]
			rim.append(Vector3(point.x, rim_y, 2.0 * axis_z - point.z))
		shingle_cone(rim, Vector3(center, rim_y + cone_rise, axis_z))
		for edge in range(outline.size() - 1):
			var a := rim[edge] - Vector3(0, 0.048, 0.032)
			var b := rim[edge + 1] - Vector3(0, 0.048, 0.032)
			detail_rod(a, b, "roof_trim", 0.094)
			detail_rod(a - Vector3.UP * 0.041, b - Vector3.UP * 0.041, "roof_trim", 0.052)
	elif bay.has("turret_rise_m"):
		bay_turret(outline, center, ridge, depth, float(bay.turret_rise_m), bay.get("shingled_turret", false))
	elif not historic_turret.is_empty():
		flared_turret(center, ridge - 0.18, span, depth, historic_turret)
	var wall_start := Vector3(-length * 0.5, 0, 0.03)
	var wall_end := Vector3(length * 0.5, 0, 0.03)
	if cone_rise > 0.0:
		# Carry the main roof behind the cone so shingles reach both valleys.
		outline = PackedVector3Array([wall_start, wall_end])
	else:
		outline.insert(0, wall_start)
		outline.append(wall_end)
	for edge in range(outline.size() - 1):
		var a := outline[edge]
		var b := outline[edge + 1]
		var foot_a := Vector3(a.x, front_eave if edge in [2, 3] else eave, a.z + 0.22)
		var foot_b := Vector3(b.x, front_eave if edge in [1, 2] else eave, b.z + 0.22)
		var ridge_a := Vector3(a.x, ridge + (0.17 if edge in [2, 3] else 0.05), a.z + 0.015)
		var ridge_b := Vector3(b.x, ridge + (0.17 if edge in [1, 2] else 0.05), b.z + 0.015)
		if historic_turret.is_empty():
			shingle_slope(foot_a, foot_b, ridge_a, ridge_b)
		else:
			var middle_a := foot_a.lerp(ridge_a, 0.38)
			var middle_b := foot_b.lerp(ridge_b, 0.38)
			quad(foot_a, foot_b, middle_a, middle_b, "turret_copper")
			quad(middle_a, middle_b, ridge_a, ridge_b, "turret_slate")
			var lip := Vector3(0, 0.04, 0.055)
			quad(middle_a + lip - Vector3.UP * 0.075, middle_b + lip - Vector3.UP * 0.075,
				middle_a + lip, middle_b + lip, "turret_copper")
			for band_lift: float in [0.02, 0.086, 0.145]:
				var molding := Vector3(0, band_lift, 0.034)
				detail_rod(foot_a + molding, foot_b + molding, "turret_copper_edge", 0.035)
			if edge == int(historic_turret.get("crest_edge", 0)):
				turret_crest(ridge_a, ridge_b)
		var coping_lip := Vector3(0, 0, 0.027)
		quad(ridge_a + coping_lip - Vector3.UP * 0.05, ridge_b + coping_lip - Vector3.UP * 0.05,
			ridge_a + coping_lip + Vector3.UP * 0.028, ridge_b + coping_lip + Vector3.UP * 0.028, cap)
		quad(foot_a - Vector3.UP * 0.095, foot_b - Vector3.UP * 0.095, foot_a, foot_b, cap)
		quad(a + Vector3.UP * (foot_a.y - 0.095), b + Vector3.UP * (foot_b.y - 0.095),
			foot_a - Vector3.UP * 0.095, foot_b - Vector3.UP * 0.095, cap)
		quad(ridge_a, ridge_b, Vector3(a.x, ridge, -0.42), Vector3(b.x, ridge, -0.42), cap)
		if edge == 0:
			face([foot_a, ridge_a, Vector3(a.x, eave, 0.02)], cap)
		if edge == outline.size() - 2:
			face([foot_b, ridge_b, Vector3(b.x, eave, 0.02)], cap)


func shingle_cone(rim: PackedVector3Array, peak: Vector3) -> void:
	const COURSE_HEIGHT_M := 0.115
	const SHINGLE_WIDTH_M := 0.24
	const JOINT_WIDTH_M := 0.008
	var courses := maxi(2, roundi((peak.y - rim[0].y) / COURSE_HEIGHT_M))
	for side in rim.size():
		var start := rim[side]
		var end := rim[(side + 1) % rim.size()]
		var normal := (end - start).cross(peak - start).normalized()
		# The backing closes the fine joints and keeps the hip lines continuous.
		if not flat_triangles.has("cone_shingle_joint"):
			flat_triangles["cone_shingle_joint"] = []
		flat_triangles["cone_shingle_joint"].append_array([frame * start, frame * peak, frame * end])
		for course in range(courses - 1):
			var lower := float(course) / courses
			var upper := (course + 0.95) / courses
			var lower_a := start.lerp(peak, lower)
			var lower_b := end.lerp(peak, lower)
			var upper_a := start.lerp(peak, upper)
			var upper_b := end.lerp(peak, upper)
			var width := lower_a.distance_to(lower_b)
			var tabs := maxi(1, roundi(width / SHINGLE_WIDTH_M))
			var stagger := 0.5 * (course % 2) if tabs > 1 else 0.0
			for tab in range(tabs + 1):
				var left := (tab - stagger) / tabs
				var right := (tab + 1.0 - stagger) / tabs
				var gap := JOINT_WIDTH_M * 0.5 / width
				left = left + gap if left > 0.0 else 0.0
				right = right - gap if right < 1.0 else 1.0
				if right <= left:
					continue
				var tone := (side * 11 + course * 3 + tab * 5) % 13
				var finish := "cone_shingle_clay"
				if tone < 3:
					finish = "cone_shingle_warm"
				elif tone > 10:
					finish = "cone_shingle_faded"
				quad(lower_a.lerp(lower_b, left) + normal * 0.005, lower_a.lerp(lower_b, right) + normal * 0.005,
					upper_a.lerp(upper_b, left) + normal * 0.002, upper_a.lerp(upper_b, right) + normal * 0.002, finish)
		# Finish the last course with one fitted piece per face at the peak.
		var cap_start := float(courses - 1) / courses
		if not flat_triangles.has("cone_shingle_clay"):
			flat_triangles["cone_shingle_clay"] = []
		flat_triangles["cone_shingle_clay"].append_array([
			frame * (start.lerp(peak, cap_start) + normal * 0.005),
			frame * (peak + normal * 0.002),
			frame * (end.lerp(peak, cap_start) + normal * 0.005)])
	turned_detail(peak + Vector3.UP * 0.045, 0.10, 0.029, 0.019, "roof_trim")


func bay_turret(outline: PackedVector3Array, center: float, ridge: float, depth: float, rise: float,
		shingled := false) -> void:
	var rim := PackedVector3Array()
	for point: Vector3 in outline:
		rim.append(point + Vector3.UP * (ridge + 0.14))
	rim.append(Vector3(center, ridge + 0.10, -0.70))
	var peak := Vector3(center, ridge + rise, depth * 0.18)
	for edge in range(rim.size()):
		var a := rim[edge]
		var b := rim[(edge + 1) % rim.size()]
		if shingled:
			shingle_slope(a, b, peak - Vector3.RIGHT * 0.008, peak + Vector3.RIGHT * 0.008)
		else:
			face([a, b, peak], "roof")


func flared_turret(center: float, base: float, span: float, depth: float, profile: Dictionary) -> void:
	var shoulder := float(profile.shoulder_m)
	var peak := shoulder + float(profile.spire_m)
	var z_center := depth * 0.22
	var front_radius := depth * 0.79
	# Radius scale and height for the skirt, rolled lip and slate spire.
	var levels := [Vector2(1.0, 0.0), Vector2(0.76, shoulder * 0.60),
		Vector2(0.66, shoulder), Vector2(0.53, shoulder + 0.25),
		Vector2(0.035, peak)]
	for stage in range(levels.size() - 1):
		for edge in range(8):
			var a := TAU * (float(edge) - 0.5) / 8.0
			var b := a + TAU / 8.0
			var low: Vector2 = levels[stage]
			var high: Vector2 = levels[stage + 1]
			var ridge_color := "turret_copper" if stage < 2 else "turret_slate"
			var from_a := Vector3(center + sin(a) * span * 0.47 * low.x, base + low.y, z_center + cos(a) * front_radius * low.x)
			var from_b := Vector3(center + sin(b) * span * 0.47 * low.x, base + low.y, z_center + cos(b) * front_radius * low.x)
			var to_a := Vector3(center + sin(a) * span * 0.47 * high.x, base + high.y, z_center + cos(a) * front_radius * high.x)
			var to_b := Vector3(center + sin(b) * span * 0.47 * high.x, base + high.y, z_center + cos(b) * front_radius * high.x)
			quad(from_a, from_b, to_a, to_b, ridge_color)
			if stage < 2:
				detail_rod(to_a, to_b, "turret_copper_edge", 0.055)
			elif stage == 3:
				detail_rod(from_a, to_a, "turret_slate_seam", 0.023)
	turned_detail(Vector3(center, base + peak + 0.06, z_center), 0.15, 0.085, 0.047, "turret_copper_edge")
	turned_detail(Vector3(center, base + peak + 0.17, z_center), 0.12, 0.047, 0.012, "turret_copper")


func turret_crest(a: Vector3, b: Vector3) -> void:
	var run := a.distance_to(b)
	var count := maxi(2, roundi(run / 0.17))
	detail_rod(a + Vector3.UP * 0.09, b + Vector3.UP * 0.09, "turret_copper_edge", 0.026)
	for i in range(count + 1):
		var foot := a.lerp(b, float(i) / count)
		var point_height := 0.15 if i % 2 else 0.22
		box("turret_copper_edge", foot + Vector3.UP * (point_height * 0.5),
			Vector3(0.032, point_height, 0.036))


func turret_sash_trim(sill: float, height: float, width: float) -> void:
	var trim_width := width + 0.26
	box("turret_stone", Vector3(0, sill + height + 0.075, 0.065), Vector3(trim_width, 0.13, 0.15))
	box("turret_stone", Vector3(0, sill - 0.055, 0.115), Vector3(trim_width + 0.06, 0.10, 0.21))
	for side: float in [-1.0, 1.0]:
		box("turret_stone", Vector3(side * (width * 0.5 + 0.085), sill + height * 0.5, 0.04),
			Vector3(0.07, height, 0.09))


func quad(lower_left: Vector3, lower_right: Vector3, upper_left: Vector3, upper_right: Vector3, finish: String) -> void:
	# Use one outward winding on solids so coincident backfaces cannot distort lighting.
	if not flat_triangles.has(finish):
		flat_triangles[finish] = []
	for point: Vector3 in [lower_left, upper_left, lower_right, upper_left, upper_right, lower_right]:
		flat_triangles[finish].append(frame * point)


func shingle_slope(eave_a: Vector3, eave_b: Vector3, ridge_a: Vector3, ridge_b: Vector3, slate := false) -> void:
	quad(eave_a, eave_b, ridge_a, ridge_b, "turret_slate_seam" if slate else "shingle_joint")
	var courses := maxi(1, roundi(eave_a.distance_to(ridge_a) / 0.16))
	var tabs := maxi(1, roundi(eave_a.distance_to(eave_b) / 0.27))
	var normal := (eave_b - eave_a).cross(ridge_a - eave_a).normalized() * 0.012
	for course in range(courses):
		var lower := float(course) / courses
		var upper := float(course + 0.92) / courses
		var lower_a := eave_a.lerp(ridge_a, lower)
		var lower_b := eave_b.lerp(ridge_b, lower)
		var upper_a := eave_a.lerp(ridge_a, upper)
		var upper_b := eave_b.lerp(ridge_b, upper)
		var stagger := 0.5 * (course % 2)
		for tab in range(tabs + 1):
			var left := clampf((tab - stagger + 0.022) / tabs, 0., 1.)
			var right := clampf((tab - stagger + 0.978) / tabs, 0., 1.)
			if right <= left:
				continue
			var accent := (tab + course * 3) % 7 == 0
			var finish := "shingle_warm" if accent else "shingle_clay"
			if slate:
				finish = "roof_slate_light" if accent else "turret_slate"
			quad(lower_a.lerp(lower_b, left) + normal, lower_a.lerp(lower_b, right) + normal,
				upper_a.lerp(upper_b, left) + normal * 0.5, upper_a.lerp(upper_b, right) + normal * 0.5, finish)


func industrial_annex(length: float, bottom: float, top: float, wall: Dictionary) -> void:
	var observation: Dictionary = wall.get("visual_observation", {})
	skin(length, bottom, top, "stucco")
	band(length, top - 0.10, "iron", 0.13, 0.16)
	var height := top - bottom
	for opening: Dictionary in observation.get("openings", []):
		var bounds: Dictionary = opening.bounds_fraction
		var width := float(bounds.width) * length
		var x := (float(bounds.left) + float(bounds.width) * 0.5 - 0.5) * length
		var sill := bottom + float(bounds.bottom) * height
		var opening_height := float(bounds.height) * height
		pane(x, sill, opening_height, width, "iron", opening.kind == "door", false,
			false, "factory_glass")
		if opening.get("pattern", "") == "industrial_grid":
			for divider: float in [-0.25, 0.0, 0.25]:
				box("iron", Vector3(x + width * divider, sill + opening_height * 0.5, 0.178),
					Vector3(0.032, opening_height, 0.04))
			for divider: float in [0.25, 0.50, 0.75]:
				box("iron", Vector3(x, sill + opening_height * divider, 0.203),
					Vector3(width, 0.032, 0.035))
	var canopy: Dictionary = observation.get("canopy", {})
	if canopy.is_empty():
		return
	var left := (float(canopy.left) - 0.5) * length
	var right := (float(canopy.right) - 0.5) * length
	var underside := bottom + height * float(canopy.height_fraction)
	var depth := float(canopy.depth_m)
	box("roof", Vector3((left + right) * 0.5, underside + 0.12, depth * 0.5),
		Vector3(right - left, 0.24, depth))
	box("iron", Vector3((left + right) * 0.5, underside + 0.04, depth),
		Vector3(right - left, 0.24, 0.11))
	for fraction: float in [0.05, 0.51, 0.95]:
		var post_x := lerpf(left, right, fraction)
		var grade := lerpf(wall.ground_left_m, wall.ground_right_m, post_x / length + 0.5) - 0.18
		box("iron", Vector3(post_x, (grade + underside) * 0.5, depth - 0.16),
			Vector3(0.14, underside - grade, 0.14))


func industrial_segmental_sash(x: float, sill: float, height: float, width: float,
		is_door: bool, is_double: bool) -> void:
	var spring := sill + height
	var glazed_bottom := sill + height * 0.47 if is_door else sill
	var glazed_height := spring - glazed_bottom
	var surround := "iron"
	box(surround, Vector3(x, (sill + spring) * 0.5, 0.085), Vector3(width + 0.14, height, 0.11))
	box("industrial_window_glass", Vector3(x, (glazed_bottom + spring) * 0.5, 0.145),
		Vector3(width, glazed_height, 0.03))
	var previous := Vector3(x - width * 0.5, spring, 0.16)
	var previous_lintel := Vector3(x - width * 0.55, spring + 0.06, 0.09)
	for index in range(1, 9):
		var u := index / 8.0
		var point := Vector3(x + width * (u - 0.5), spring + width * 0.15 * 4.0 * u * (1.0 - u), 0.16)
		var lintel := Vector3(x + width * 1.1 * (u - 0.5), point.y + 0.06, 0.09)
		face([Vector3(x, spring - 0.025, 0.16), previous, point], "industrial_window_glass")
		bar(previous, point, surround, 0.075, 0.09)
		bar(previous_lintel, lintel, "industrial_stone", 0.075, 0.085)
		previous = point
		previous_lintel = lintel
	for divisor: float in [-0.25, 0.0, 0.25]:
		box(surround, Vector3(x + divisor * width, (glazed_bottom + spring) * 0.5, 0.181),
			Vector3(0.032, glazed_height, 0.043))
	for row: float in [0.2, 0.4, 0.6, 0.8]:
		box(surround, Vector3(x, glazed_bottom + row * glazed_height, 0.187),
			Vector3(width, 0.032, 0.042))
	if is_door:
		var leaves := 2 if is_double else 1
		for leaf in range(leaves):
			var leaf_width := width / leaves
			var center := x - width * 0.5 + leaf_width * (leaf + 0.5)
			box("industrial_door_panel", Vector3(center, sill + height * 0.22, 0.149),
				Vector3(leaf_width * 0.82, height * 0.34, 0.025))
			box("industrial_stone", Vector3(center + leaf_width * (0.28 if leaf == 0 else -0.28),
				sill + height * 0.43, 0.168), Vector3(0.035, 0.10, 0.025))
		if is_double:
			box(surround, Vector3(x, sill + height * 0.5, 0.195), Vector3(0.085, height, 0.06))
	else:
		box("industrial_stone", Vector3(x, sill - 0.06, 0.125), Vector3(width + 0.20, 0.105, 0.23))


func industrial_entry_light(x: float, arch: float) -> void:
	var mount := Vector3(x, arch + 0.31, 0.066)
	box("iron", mount, Vector3(0.14, 0.18, 0.055))
	var arm := [mount, mount + Vector3(0, 0.03, 0.20), mount + Vector3(0, 0.19, 0.32),
		mount + Vector3(0, 0.20, 0.49), mount + Vector3(0, 0.11, 0.59),
		mount + Vector3(0, -0.01, 0.60)]
	for index in range(arm.size() - 1):
		detail_rod(arm[index], arm[index + 1], "iron", 0.047)
	var tip: Vector3 = arm.back()
	turned_detail(tip - Vector3.UP * 0.055, 0.12, 0.155, 0.055, "iron")
	turned_detail(tip - Vector3.UP * 0.12, 0.025, 0.119, 0.123, "lamp_glass")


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


func row_house(length: float, base: float, bottom: float, top: float, entrance: bool,
		observation: Dictionary = {}) -> void:
	var observed_openings: Array = observation.get("openings", [])
	var painted_sash: bool = observation.get("window_trim", "") == "painted_sash"
	skin(length, bottom, top, "deep_red_brick" if painted_sash else "red_brick")
	band(length, top - 0.24, "stone", 0.18, 0.30)
	band(length, top - 0.06, "roof_trim", 0.12, 0.40)
	if not observed_openings.is_empty():
		var wall_height := top - bottom
		for opening: Dictionary in observed_openings:
			var bounds: Dictionary = opening.get("bounds_fraction", {})
			if opening.get("kind", "") not in ["window", "door"] or bounds.is_empty():
				continue
			var x := (float(bounds.get("left", 0.5)) + float(bounds.get("width", 0.0)) * 0.5 - 0.5) * length
			var sill := bottom + float(bounds.get("bottom", 0.0)) * wall_height
			var height := float(bounds.get("height", 0.0)) * wall_height
			var width := float(bounds.get("width", 0.0)) * length
			if height > 0.1 and width > 0.1 and sill + height < top - 0.08:
				var door: bool = opening.get("kind") == "door"
				var glazing := "sash_glass" if painted_sash and not door else "glass"
				pane(x, sill, height, width, "trim" if painted_sash else "stone", door,
					opening.get("head", "") in ["round_arch", "segmental_arch"], false, glazing)
				if painted_sash and not door:
					box("trim", Vector3(x, sill + height * 0.5, 0.18), Vector3(0.03, height, 0.035))
					box("trim", Vector3(x, sill + height * 0.53, 0.20), Vector3(width, 0.045, 0.035))
		return
	var floors := clampi(roundi((top - base) / 3.1), 2, 3)
	var story_height := (top - base - 0.45) / floors
	var columns := 2 if length < 5.5 else 3
	for floor_index in range(floors):
		for column in range(columns):
			var x := (column - (columns - 1) * 0.5) * length / columns
			var door := entrance and floor_index == 0 and column == columns / 2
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


func bake_franklin_trees(site: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "EastFranklinCanopy"
	root.set_meta("mapillary_images", site.mapillary_images)
	var crown := MATURE_CROWN.instantiate()
	var shade_groups := {}
	var foliage := {}
	for i in site.trees.size():
		var tree: Dictionary = site.trees[i]
		var p: Array = tree.position
		var s: Array = tree.scale
		var foot := Vector3(p[0], p[1], p[2])
		var size := Vector3(s[0], s[1], s[2])
		plant_maple(foot, size, i)
		var placed := Transform3D(Basis(Vector3.UP, i * 2.37).scaled_local(size), foot + Vector3.UP * .45)
		for tuft: MeshInstance3D in crown.get_node("Canopy").get_children():
			var shade: Material = tuft.material_override
			if not shade_groups.has(shade):
				shade_groups[shade] = []
				foliage[shade] = tuft.mesh
			shade_groups[shade].append(placed * tuft.transform)
	crown.free()
	for shade: ShaderMaterial in shade_groups:
		var transforms: Array = shade_groups[shade]
		var cluster := MultiMesh.new()
		cluster.transform_format = MultiMesh.TRANSFORM_3D
		cluster.mesh = foliage[shade]
		cluster.instance_count = transforms.size()
		for i in transforms.size():
			cluster.set_instance_transform(i, transforms[i])
		var mat := shade.duplicate() as ShaderMaterial
		var color := Color("535e3c") if shade.resource_path.ends_with("leaf_ochre.tres") else Color("394c34")
		mat.set_shader_parameter("albedo", color)
		var leaves := MultiMeshInstance3D.new()
		leaves.name = "MatureCrown"
		leaves.multimesh = cluster
		leaves.material_override = mat
		own(leaves)
	return root


func plant_maple(foot: Vector3, size: Vector3, index: int) -> void:
	var tree := (preload("res://assets/shockoe_props/maple-detailed.glb") as PackedScene).instantiate() as Node3D
	tree.name = "SidewalkMaple"
	tree.position = foot
	tree.rotation.y = index * 2.37
	tree.scale = size
	own(tree)


func paneled_apartments(length: float, base: float, bottom: float, top: float,
		observation: Dictionary = {}) -> void:
	skin(length, bottom, top, "iron")
	var plinth := base + (top - base) * 0.18
	var story := (top - plinth - 0.55) / 4.0
	var bays := maxi(3, roundi(length / 4.1))
	var width := length / bays
	var observed_regions: Array = observation.get("panel_regions", [])
	var observed_balconies: Array = observation.get("balcony_regions", [])
	var observed_opening_rows: Array = observation.get("opening_rows", [])
	if not observed_regions.is_empty():
		# Photo-reviewed vertical color/material bands replace the generic repeating
		# panel palette while keeping the existing shell and opening geometry.
		for region: Dictionary in observed_regions:
			var left := clampf(float(region.get("left", 0.0)), 0.0, 1.0)
			var right := clampf(left + float(region.get("width", 0.0)), left, 1.0)
			var region_width := (right - left) * length
			if region_width <= 0.05:
				continue
			var center_x := ((left + right) * 0.5 - 0.5) * length
			var finish: String = str(region.get("finish", "silver_panel"))
			box(finish, Vector3(center_x, (top + plinth) * 0.5, 0.14),
				Vector3(region_width, top - plinth, 0.24))
	for region: Dictionary in observed_balconies:
		var left := clampf(float(region.get("left", 0.0)), 0.0, 1.0)
		var right := clampf(left + float(region.get("width", 0.0)), left, 1.0)
		var balcony_width := (right - left) * length
		if balcony_width > 0.2:
			for row in 4:
				apartment_balcony(((left + right) * 0.5 - 0.5) * length,
					plinth + row * story, balcony_width)
	for col in bays:
		var x := (col + 0.5) * width - length * 0.5
		var balcony := observed_balconies.is_empty() and col % 4 == 2
		var finish := "silver_panel" if col % 4 == 1 else "terracotta_panel"
		if observed_regions.is_empty() and not balcony:
			box(finish, Vector3(x, (top + plinth) * 0.5, 0.14), Vector3(width - 0.03, top - plinth, 0.24))
		for row in 4:
			var floor_y := plinth + row * story
			if balcony:
				apartment_balcony(x, floor_y, width)
			else:
				box("panel_joint", Vector3(x, floor_y + 0.12, 0.272), Vector3(width, 0.028, 0.021))
			if observed_opening_rows.is_empty():
				var glazing_depth := 0.13 if balcony else 0.282
				box("iron", Vector3(x, floor_y + story * 0.58, glazing_depth), Vector3(width * 0.58, story * 0.49, 0.08))
				box("factory_glass", Vector3(x, floor_y + story * 0.58, glazing_depth + 0.06),
					Vector3(width * 0.53, story * 0.44, 0.047))
				box("iron", Vector3(x, floor_y + story * 0.58, glazing_depth + 0.093), Vector3(0.044, story * 0.44, 0.04))
	if not observed_opening_rows.is_empty():
		var wall_height := top - plinth
		for opening_row: Dictionary in observed_opening_rows:
			var sill := plinth + float(opening_row.get("bottom", 0.0)) * wall_height
			var opening_height := float(opening_row.get("height", 0.0)) * wall_height
			var opening_width := float(opening_row.get("width", 0.0)) * length
			for center_value: float in opening_row.get("centers", []):
				var x := (center_value - 0.5) * length
				# The photo-derived bays sit on top of the observed wall panel material.
				pane(x, sill, opening_height, opening_width, "iron", false, false,
					false, "factory_glass", 0.18)
	var roof_core: Dictionary = observation.get("roof_core", {})
	if not roof_core.is_empty():
		# The source shows a narrow stone stair/elevator tower above the main roof.
		# Keep it as a visual detail: the LiDAR shell remains the collision roof.
		var core_center := (float(roof_core.get("left", 0.5)) + float(roof_core.get("width", 0.08)) * 0.5 - 0.5) * length
		var core_width := float(roof_core.get("width", 0.08)) * length
		var extension := (top - bottom) * float(roof_core.get("extension_fraction", 0.15))
		var glass_width := core_width * float(roof_core.get("glazing_fraction", 0.5))
		box("stone", Vector3(core_center, top + extension * 0.5, 0.34),
			Vector3(core_width, extension, 0.42))
		var glass_top := top + extension * 0.83
		var glass_height := glass_top - base
		box("factory_glass", Vector3(core_center, base + glass_height * 0.5, 0.59),
			Vector3(glass_width, glass_height, 0.055))
		var crossbars := maxi(1, int(roof_core.get("crossbars", 12)))
		for bar_index in range(1, crossbars):
			var bar_y := base + glass_height * float(bar_index) / float(crossbars)
			box("iron", Vector3(core_center, bar_y, 0.64), Vector3(glass_width, 0.035, 0.035))
		box("iron", Vector3(core_center, base + glass_height * 0.5, 0.64),
			Vector3(0.045, glass_height, 0.035))
		box("stone", Vector3(core_center, top + extension - 0.02, 0.37),
			Vector3(core_width + 0.18, 0.08, 0.48))
	band(length, top - 0.18, "silver_panel", 0.35, 0.30)


func apartment_balcony(x: float, floor_y: float, width: float) -> void:
	box("roof", Vector3(x, floor_y + 0.08, 0.28), Vector3(width, 0.16, 0.55))
	box("iron", Vector3(x, floor_y + 0.78, 0.52), Vector3(width * 0.91, 0.065, 0.061))
	for post in [-0.40, 0.0, 0.40]:
		box("iron", Vector3(x + post * width, floor_y + 0.46, 0.52), Vector3(0.045, 0.74, 0.06))


func brick_lofts(length: float, base: float, bottom: float, top: float, stories: int,
		observation: Dictionary) -> void:
	var blue_brick: bool = observation.get("wall_surface", "") == "blue_painted_brick"
	skin(length, bottom, top, "blue_painted_brick" if blue_brick else "old_brick")
	var floors := stories if stories > 0 else clampi(roundi((top - base) / 3.25), 3, 7)
	var story := (top - base - 0.4) / floors
	band(length, top - 0.16, "coping", 0.24, 0.19)
	if observation.has("openings"):
		for opening: Dictionary in observation.openings:
			var bounds: Dictionary = opening.bounds_fraction
			var width := float(bounds.width) * length
			var x := (float(bounds.left) + float(bounds.width) * 0.5 - 0.5) * length
			var sill := bottom + float(bounds.bottom) * (top - bottom)
			var height := float(bounds.height) * (top - bottom)
			var door: bool = opening.kind == "door"
			var glazing := "dark_store_glass" if opening.kind == "display" or door else "factory_glass"
			pane(x, sill, height, width, "iron", door, false, false, glazing)
			if opening.kind == "display":
				box("iron", Vector3(x, sill + height * 0.52, 0.19), Vector3(0.07, height, 0.045))
			if blue_brick and opening.kind == "window":
				for split in [0.32, 0.68]:
					box("iron", Vector3(x, sill + height * split, 0.179),
						Vector3(width, 0.035, 0.035))
				box("iron", Vector3(x, sill + height * 0.5, 0.182), Vector3(0.05, height, 0.035))
		return
	var bays := maxi(2, roundi(length / 4.0))
	var width := length / bays
	for col in bays:
		var x := (col + 0.5) * width - length * 0.5
		box("iron", Vector3(x, base + story * 0.45, 0.065), Vector3(width * 0.79, story * 0.77, 0.11))
		for row in range(1, floors):
			for half in [-0.17, 0.17]:
				pane(x + half * width, base + (row + 0.24) * story, story * 0.53,
					width * 0.25, "iron", false, false)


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
		arch: bool, shutters := false, glazing := "glass", depth_offset := 0.0, painted_sash := false) -> void:
	var y := sill + height * 0.5
	box(trim, Vector3(x, y, 0.085 + depth_offset), Vector3(width + 0.13, height + 0.13, 0.12))
	box(glazing, Vector3(x, y, 0.15 + depth_offset), Vector3(width, height - 0.04, 0.028))
	box(trim, Vector3(x, sill - 0.03, 0.14 + depth_offset), Vector3(width + 0.22, 0.11, 0.22))
	box(trim if painted_sash else "iron",
		Vector3(x, y + height * (0.02 if painted_sash else 0.10), 0.178 + depth_offset),
		Vector3(width, 0.05 if painted_sash else 0.035, 0.04))
	if door or shutters:
		box(trim, Vector3(x, y, 0.18 + depth_offset), Vector3(0.055, height, 0.035))
	if shutters:
		for side: float in [-1.0, 1.0]:
			box("shutter", Vector3(x + side * (width * 0.5 + 0.17), y, 0.118 + depth_offset),
				Vector3(0.25, height, 0.055))
	if arch:
		var spring := sill + height
		var last := Vector3(x + width * 0.59, spring, 0.16)
		for i: int in range(1, 9):
			var angle := PI * i / 8.0
			var point := Vector3(x + cos(angle) * width * 0.59, spring + sin(angle) * width * 0.24, 0.16 + depth_offset)
			bar(last, point, trim, 0.10, 0.14)
			face([Vector3(x, spring - 0.03, 0.15), last, point], glazing)
			last = point


func skin(length: float, bottom: float, top: float, finish: String) -> void:
	box(finish, Vector3(0, (bottom + top) * 0.5, 0.008), Vector3(length, top - bottom, 0.072))


func mural_wall(length: float, bottom: float, top: float, observation: Dictionary) -> void:
	skin(length, bottom, top, "mural_blue")
	# Reconstruct broad mural color fields from the reviewed elevation without
	# copying its recognizable character artwork or signage.
	for shape: Dictionary in observation.get("paint_shapes", []):
		var points: Array = shape.get("points", [])
		if points.size() < 3:
			continue
		var vertices: Array[Vector3] = []
		for point: Array in points:
			vertices.append(Vector3((float(point[0]) - 0.5) * length,
				bottom + float(point[1]) * (top - bottom), 0.15))
		var finish: String = str(shape.get("finish", "mural_cream"))
		for index in range(1, vertices.size() - 1):
			face([vertices[0], vertices[index], vertices[index + 1]], finish)


func band(length: float, y: float, finish: String, height: float, depth: float) -> void:
	box(finish, Vector3(0, y, depth * 0.5), Vector3(length, height, depth))


func bar(a: Vector3, b: Vector3, finish: String, width: float, depth: float) -> void:
	var vector := b - a
	box(finish, (a + b) * 0.5, Vector3(vector.length() + 0.027, width, depth), atan2(vector.y, vector.x))


func detail_rod(a: Vector3, b: Vector3, finish: String, width: float) -> void:
	var vector := b - a
	if not boxes.has(finish):
		boxes[finish] = []
	var up := Vector3.RIGHT if absf(vector.normalized().y) > 0.97 else Vector3.UP
	var basis := Basis.looking_at(vector, up).scaled_local(Vector3(width, width, vector.length() + width * 0.6))
	boxes[finish].append(frame * Transform3D(basis, (a + b) * 0.5))


func turned_detail(at: Vector3, height: float, bottom: float, top: float, finish: String) -> void:
	var node := MeshInstance3D.new()
	var shape := turned_shape(height, bottom, top, 10)
	shape.material = material(finish)
	node.mesh = shape
	node.transform = frame * Transform3D(Basis.IDENTITY, at)
	node.visibility_range_end = 75.0
	own(node)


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


func masonry_uv(finish: String) -> bool:
	return finish in ["old_brick", "red_brick", "painted_brick", "deep_red_brick", "blue_painted_brick",
		"oxide", "stucco", "industrial_masonry", "broad_bay_brick"] or finish.begins_with("paint:") or finish.begins_with("brick:")


static var _painted_brick_cache := {}


func painted_brick_albedo(source: Texture2D, strength: float) -> Texture2D:
	# The painted albedo only depends on the immutable source texture and the
	# strength; share it across builder instances and materials.
	var key := [source.get_instance_id(), strength]
	if _painted_brick_cache.has(key):
		return _painted_brick_cache[key]
	var tile := source.get_image()
	if tile.is_empty() or (tile.is_compressed() and tile.decompress() != OK):
		return null
	tile.clear_mipmaps()
	tile.resize(320, 320, Image.INTERPOLATE_LANCZOS)
	tile.convert(Image.FORMAT_RGB8)
	for row in range(tile.get_height()):
		for col in range(tile.get_width()):
			var lightness := tile.get_pixel(col, row).get_luminance()
			var tone := 0.96 - (1.0 - lightness) * strength
			tile.set_pixel(col, row, Color(tone, tone, tone))
	tile.generate_mipmaps()
	var texture := ImageTexture.create_from_image(tile)
	_painted_brick_cache[key] = texture
	return texture


## Bake any collected geometry immediately, or hand each finish group to the
## streamer's staged visual queue. Geometry buffers are snapshotted and cleared
## synchronously so the builder can keep collecting the next lot.
func _queue_finish_bakes(stage: Node, owner: Node3D) -> void:
	if stage != null:
		# Bound Callables do not keep a RefCounted builder alive; the output node
		# carries it until its queued visual jobs have run.
		owner.set_meta("_staged_builder", self)
	var box_sets := {}
	for key: String in boxes:
		box_sets[key] = (boxes[key] as Array).duplicate()
	var tri_sets := {}
	for key: String in triangles:
		tri_sets[key] = (triangles[key] as Array).duplicate()
	var flat_sets := {}
	for key: String in flat_triangles:
		flat_sets[key] = (flat_triangles[key] as Array).duplicate()
	boxes.clear()
	triangles.clear()
	flat_triangles.clear()
	for key: String in box_sets:
		var transforms: Array = box_sets[key]
		if stage == null:
			bake_boxes(key, transforms)
		else:
			stage.queue_visual(owner, bake_boxes.bind(key, transforms))
	for key: String in tri_sets:
		var faces: Dictionary = {key: tri_sets[key]}
		if stage == null:
			bake_triangles(faces, false)
		else:
			stage.queue_visual(owner, bake_triangles.bind(faces, false))
	for key: String in flat_sets:
		var faces: Dictionary = {key: flat_sets[key]}
		if stage == null:
			bake_triangles(faces, true)
		else:
			stage.queue_visual(owner, bake_triangles.bind(faces, true))


func material(finish: String) -> StandardMaterial3D:
	if not materials.has(finish):
		var palette := {"old_brick": "a36851", "red_brick": "a85747", "deep_red_brick": "884b44",
			"stone": "b9aa95", "blue_painted_brick": "659aa7",
			"wood": "e2d6bc", "wood_joint": "c3b599", "trim": "ede3ce", "shutter": "343e36",
			"iron": "383c3b", "glass": "4d5d61", "sash_glass": "697c80", "roof": "3d4345", "canvas": "302e30",
			"oxide": "964e47", "stucco": "c9c5b9", "street_green": "305c4c", "lamp_glass": "d9cbb0",
			"pole": "696255", "cable": "302e2b", "roof_trim": "a79b85", "painted_brick": "b16558",
			"aluminum": "a4a9a5", "factory_glass": "3b515a", "coping": "9f9a8e",
			"dark_store_glass": "263439",
			"silver_panel": "898984", "terracotta_panel": "a9574c", "panel_joint": "af8d80"}
		palette["mural_blue"] = "1c4b5a"
		palette["mural_cream"] = "d6cdb9"
		palette["mural_teal"] = "50b5a8"
		palette["mural_yellow"] = "e7b74f"
		palette["mural_coral"] = "c76565"
		palette["mural_dark"] = "303a4e"
		palette["shingle_joint"] = "6c4d45"
		palette["shingle_clay"] = "845d51"
		palette["shingle_warm"] = "896155"
		palette["cone_shingle_joint"] = "765049"
		palette["cone_shingle_clay"] = "915e53"
		palette["cone_shingle_warm"] = "9c6557"
		palette["cone_shingle_faded"] = "9b7063"
		palette["turret_copper"] = "687d70"
		palette["turret_slate"] = "5c6269"
		palette["turret_copper_edge"] = "829485"
		palette["turret_slate_seam"] = "484e56"
		palette["roof_slate_light"] = "696d72"
		palette["turret_stone"] = "9d8273"
		palette["industrial_stone"] = "8c8c81"
		palette["industrial_window_glass"] = "4a6570"
		palette["industrial_door_panel"] = "434440"
		palette["industrial_masonry"] = "c1c0b9"
		palette["broad_bay_brick"] = "9a5747"
		palette["sash_reflection_low"] = "42535d"
		palette["sash_reflection_high"] = "647b8c"
		var mat := StandardMaterial3D.new()
		if finish.begins_with("brick:") or finish.begins_with("paint:"):
			mat.albedo_color = Color.from_string(finish.get_slice(":", 1), Color.GRAY)
		else:
			mat.albedo_color = Color(palette[finish])
		mat.roughness = 0.16 if finish == "glass" else 0.88
		if finish == "glass":
			mat.metallic = 0.53
		elif finish in ["factory_glass", "dark_store_glass", "industrial_window_glass",
				"sash_reflection_low", "sash_reflection_high"]:
			mat.roughness = 0.26
			mat.metallic = 0.37
		elif finish == "aluminum":
			mat.roughness = 0.38
			mat.metallic = 0.35
		if finish in ["old_brick", "red_brick", "painted_brick", "deep_red_brick"]:
			mat = preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate()
			mat.albedo_color = Color("e6d4c5" if finish == "old_brick" else "fff0df")
			if finish == "deep_red_brick":
				mat.albedo_color = Color("b57067")
			if finish == "painted_brick":
				mat.albedo_color = Color(1.03, 0.75, 0.72)
				mat.normal_scale = 0.44
		if finish in ["oxide", "stucco"] or finish.begins_with("paint:"):
			var masonry := preload("res://assets/shockoe_materials/warehouse_brick.tres")
			mat.normal_enabled = true
			mat.normal_texture = masonry.normal_texture
			mat.normal_scale = 0.52 if finish == "oxide" else 0.23
			mat.roughness_texture = masonry.roughness_texture
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if finish in ["industrial_masonry", "broad_bay_brick"] or finish.begins_with("brick:"):
			var masonry := preload("res://assets/shockoe_materials/warehouse_brick.tres")
			var is_mill := finish == "industrial_masonry"
			mat.albedo_texture = painted_brick_albedo(masonry.albedo_texture, 0.12 if is_mill else 0.26)
			mat.normal_enabled = true
			mat.normal_texture = masonry.normal_texture
			mat.normal_scale = 0.36 if is_mill else 0.58
			mat.roughness_texture = masonry.roughness_texture
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if finish == "blue_painted_brick":
			var masonry := preload("res://assets/shockoe_materials/warehouse_brick.tres")
			mat.normal_enabled = true
			mat.normal_texture = masonry.normal_texture
			mat.normal_scale = 0.62
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		materials[finish] = mat
	return materials[finish]


func own(node: Node3D) -> void:
	root.add_child(node, true)
	node.owner = root


static func flat(point: Array) -> Vector3:
	return Vector3(point[0], 0, point[1])
