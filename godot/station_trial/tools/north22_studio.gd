extends RefCounted
## Applies the surveyed North 22nd replacement to streamed visual meshes.
## The GIS collision bodies keep their pre-existing shape and ownership.

const SITE := "res://assets/north22_studio/"

var footprints: Array = []
var meshes := {}


func _init(outlines: Array) -> void:
	for raw: PackedVector2Array in outlines:
		var bounds := Rect2(raw[0], Vector2.ZERO)
		for point in raw:
			bounds = bounds.expand(point)
		footprints.append({"polygon": raw, "bounds": bounds.grow(0.7)})


static func assemble() -> Dictionary:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SITE + "site-plan.json"))
	var imported := GLTFState.new()
	var document := GLTFDocument.new()
	if document.append_from_file(SITE + "wrva_studio.glb", imported) != OK:
		return {}
	var site := document.generate_scene(imported) as Node3D
	if site == null:
		return {}
	var ink := load("res://art_style/clear_line_fill.gdshader") as Shader
	var finishes := {}
	for piece: MeshInstance3D in site.find_children("*", "MeshInstance3D", true, false):
		for index: int in piece.mesh.get_surface_count():
			var finish := piece.mesh.surface_get_material(index) as StandardMaterial3D
			if not finishes.has(finish):
				var paper := ShaderMaterial.new()
				paper.shader = ink
				paper.set_shader_parameter("pigment", finish.albedo_color)
				finishes[finish] = paper
			piece.set_surface_override_material(index, finishes[finish])
	var at: Array = plan.placement_godot_xyz
	site.name = "North22StudioAndTower"
	site.position = Vector3(at[0], at[1], at[2])
	site.set_meta("street_address", plan.address)
	var outlines := []
	var bounds := Rect2(Vector2(at[0], at[2]), Vector2.ZERO)
	for part: String in ["studio", "tower"]:
		var polygon := PackedVector2Array()
		for point: Array in plan[part].outline_xz:
			var local := Vector2(at[0] + point[0], at[2] + point[1])
			bounds = bounds.expand(local)
			polygon.append(local)
		outlines.append(polygon)
	return {"root": site, "bounds": bounds.grow(5.0), "outlines": outlines}


static func contains(point: Vector2, polygon: PackedVector2Array, margin: float) -> bool:
	if Geometry2D.is_point_in_polygon(point, polygon):
		return true
	for i in polygon.size():
		if point.distance_to(Geometry2D.get_closest_point_to_segment(
				point, polygon[i], polygon[(i + 1) % polygon.size()])) <= margin:
			return true
	return false


func overlaps(bounds: AABB, margin := 0.0) -> bool:
	var flat := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
	return footprints.any(func(f: Dictionary) -> bool: return f.bounds.intersects(flat.grow(margin), true))


func hide_source_shell(layer: Node3D) -> void:
	for node: MeshInstance3D in layer.find_children("*", "MeshInstance3D", true, false):
		# Only cut the streamed source shell. Props and rebuilds added by
		# builders (trees, entries, park meshes) are not scene-owned by the layer.
		if node.owner != layer:
			continue
		var original := node.mesh as ArrayMesh
		if original == null or not overlaps(node.global_transform * node.get_aabb()):
			continue
		var key := [node.get_path(), original.get_instance_id()]
		if not meshes.has(key):
			var margin := 0.08 if str(node.name).ends_with("_signs") else 0.025
			var result := cut_mesh(original, node.global_transform, margin)
			meshes[key] = result
			if result != null:
				meshes[[node.get_path(), result.get_instance_id()]] = result
		node.mesh = meshes[key]


func cut_mesh(mesh: ArrayMesh, placement: Transform3D, margin: float) -> ArrayMesh:
	var output := ArrayMesh.new()
	var changed := false
	for surface: int in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var primitive := mesh.surface_get_primitive_type(surface)
		if primitive == Mesh.PRIMITIVE_TRIANGLES:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var original := PackedInt32Array(arrays[Mesh.ARRAY_INDEX]) if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var count := vertices.size() if original.is_empty() else original.size()
			var indices := PackedInt32Array()
			var flat := PackedVector2Array()
			for vertex: Vector3 in vertices:
				var at := placement * vertex
				flat.append(Vector2(at.x, at.z))
			for start: int in range(0, count, 3):
				var a := start if original.is_empty() else original[start]
				var b := start + 1 if original.is_empty() else original[start + 1]
				var c := start + 2 if original.is_empty() else original[start + 2]
				var middle := (flat[a] + flat[b] + flat[c]) / 3.0
				var inside := false
				for footprint: Dictionary in footprints:
					if footprint.bounds.has_point(middle) and contains(middle, footprint.polygon, margin) \
							and contains(flat[a], footprint.polygon, margin) \
							and contains(flat[b], footprint.polygon, margin) \
							and contains(flat[c], footprint.polygon, margin):
						inside = true
						break
				if not inside:
					indices.append(a)
					indices.append(b)
					indices.append(c)
			if indices.size() != count:
				changed = true
				if indices.is_empty():
					continue
				arrays[Mesh.ARRAY_INDEX] = indices
		output.add_surface_from_arrays(primitive, arrays)
		var index := output.get_surface_count() - 1
		output.surface_set_material(index, mesh.surface_get_material(surface))
		output.surface_set_name(index, mesh.surface_get_name(surface))
	return mesh if not changed else output if output.get_surface_count() else null


func hide_facade_overlays(_path: String, layer: Node3D) -> void:
	for node: GeometryInstance3D in layer.find_children("*", "GeometryInstance3D", true, false):
		var bounds := node.global_transform * node.get_aabb()
		if not overlaps(bounds):
			continue
		if node is MultiMeshInstance3D:
			var original: MultiMesh = node.multimesh
			var selected: Array[int] = []
			for i: int in original.instance_count:
				var point := node.global_transform * original.get_instance_transform(i).origin
				if not near_site(point):
					selected.append(i)
			if selected.size() == original.instance_count:
				continue
			var filtered: MultiMesh = original.duplicate()
			filtered.instance_count = selected.size()
			for i in selected.size():
				var prior: int = selected[i]
				filtered.set_instance_transform(i, original.get_instance_transform(prior))
				if filtered.use_colors:
					filtered.set_instance_color(i, original.get_instance_color(prior))
				if filtered.use_custom_data:
					filtered.set_instance_custom_data(i, original.get_instance_custom_data(prior))
			node.multimesh = filtered
		elif near_site(bounds.get_center()):
			node.hide()


func near_site(at: Vector3) -> bool:
	var point := Vector2(at.x, at.z)
	return footprints.any(func(f: Dictionary) -> bool:
		return f.bounds.has_point(point) and contains(point, f.polygon, 0.55))
