@tool
extends RefCounted
## Assemble the authored, already terrain-split East Main surface package.

const ROAD_LAYER := 2
const WALK_LAYER := 8
const ROAD_FINISHES := ["approach_asphalt", "approach_brick", "approach_white", "approach_yellow", "corridor_road"]
const ASPHALT_NOISE := 64


static func read_package(path: String, snapshot_sha: String, station_y: Variant) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("The authored East Main surface package is missing.")
		return {}
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if (not doc is Dictionary or doc.get("schema") != "rva-gis-east-main/1"
			or doc.get("snapshot_sha256") != snapshot_sha or doc.get("station_y_m") != station_y
			or not doc.get("parts") is Dictionary or not doc.get("vertices") is Array):
		push_error("The East Main package must match the GIS snapshot and station alignment.")
		return {}
	return doc


static func vertices(doc: Dictionary) -> PackedVector3Array:
	var points := PackedVector3Array()
	for p: Array in doc.vertices:
		points.append(Vector3(p[0], p[1], p[2]))
	return points


static func materials(palette: Dictionary) -> Dictionary:
	var finishes := {}
	var asphalt := _asphalt_texture()
	var brick := _brick_texture()
	for key: String in palette:
		var material := StandardMaterial3D.new()
		material.resource_name = key
		material.albedo_color = Color(palette[key])
		material.roughness = 0.9
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if key in ["approach_asphalt", "corridor_road"]:
			material.albedo_texture = asphalt
		elif key == "approach_brick":
			material.albedo_texture = brick
		elif key == "corridor_setts":
			material.albedo_texture = _sett_texture()
		finishes[key] = material
	return finishes


static func layer(group: String, parts: Dictionary, points: PackedVector3Array, finishes: Dictionary,
		terrain: Rect2, bake_walks := false) -> Dictionary:
	var bounds := Rect2()
	var has_bounds := false
	var visual := ArrayMesh.new()
	var collider := PackedVector3Array()
	var walk_collider := PackedVector3Array()
	for key: String in parts:
		if not finishes.has(key):
			return {}
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uv := PackedVector2Array()
		var curb_projection := key in ["corridor_curb", "corridor_walk", "corridor_curb_ramp", "corridor_brick_walk"]
		for face: Array in parts[key]:
			if face.size() not in [3, 4]:
				return {}
			for index: float in face:
				if index < 0 or index >= points.size():
					return {}
			var p := points[int(face[0])]
			for i: int in range(1, face.size() - 1):
				var q := points[int(face[i])]
				var r := points[int(face[i + 1])]
				var normal := (q - p).cross(r - p).normalized()
				if normal.is_zero_approx():
					continue
				var tri := [p, r, q]
				for position: Vector3 in tri:
					var xz := Vector2(position.x, position.z)
					if not terrain.has_point(xz) or not position.is_finite():
						return {}
					bounds = bounds.expand(xz) if has_bounds else Rect2(xz, Vector2.ZERO)
					has_bounds = true
					if curb_projection and absf(normal.y) < 0.01:
						var tangent := Vector3.UP.cross(normal)
						uv.append(Vector2(tangent.dot(position), -position.y) / 4.0)
					else:
						uv.append(xz / (1.15 if key == "approach_brick" else 4.0))
				verts.append_array(tri)
				normals.append_array([normal, normal, normal])
				if ((group == "East_Main_Approach_Road" and key in ROAD_FINISHES)
						or key in ["corridor_road", "corridor_setts", "corridor_crossing", "corridor_border"]) and normal.y > 0.1:
					collider.append_array(tri)
				if bake_walks and curb_projection and normal.y >= -0.001:
					walk_collider.append_array(tri)
		if verts.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		if (finishes[key] as StandardMaterial3D).normal_enabled:
			arrays[Mesh.ARRAY_TANGENT] = road_tangents(normals, curb_projection)
		visual.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		visual.surface_set_material(visual.get_surface_count() - 1, finishes[key])
	if not has_bounds:
		return {}
	var root := Node3D.new()
	var surface := MeshInstance3D.new()
	surface.mesh = visual
	root.add_child(surface)
	surface.owner = root
	if not collider.is_empty():
		add_surface_collision(root, "EastMainRoad", ROAD_LAYER, collider)
	if not walk_collider.is_empty():
		add_surface_collision(root, "PedestrianPavement", WALK_LAYER, walk_collider)
	return {"root": root, "bounds": bounds}


static func add_surface_collision(root: Node3D, label: String, layer_mask: int, faces: PackedVector3Array) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.collision_layer = layer_mask
	root.add_child(body)
	body.owner = root
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var polygon := CollisionShape3D.new()
	polygon.shape = shape
	body.add_child(polygon)
	polygon.owner = root


static func road_tangents(normals: PackedVector3Array, curb_projection := false) -> PackedFloat32Array:
	var tangents := PackedFloat32Array()
	for n: Vector3 in normals:
		var u := n.cross(Vector3.BACK).normalized()
		if curb_projection and absf(n.y) < 0.01:
			u = Vector3.UP.cross(n)
		elif u.is_zero_approx():
			u = Vector3.RIGHT
		tangents.append_array(PackedFloat32Array([u.x, u.y, u.z, -1.0]))
	return tangents


static func _asphalt_texture() -> ImageTexture:
	var image := Image.create_empty(ASPHALT_NOISE, ASPHALT_NOISE, false, Image.FORMAT_RGB8)
	var random := RandomNumberGenerator.new()
	random.seed = 1462
	for y: int in range(ASPHALT_NOISE):
		for x: int in range(ASPHALT_NOISE):
			var value := random.randf_range(0.68, 1.0)
			image.set_pixel(x, y, Color(value, value, value))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _brick_texture() -> ImageTexture:
	var image := Image.create_empty(128, 128, false, Image.FORMAT_RGB8)
	for y: int in range(128):
		var row := y / 16
		for x: int in range(128):
			var column := (x + (row % 2) * 16) / 32
			var mortar := y % 16 < 2 or (x + (row % 2) * 16) % 32 < 2
			var surface := Color(0.64, 0.61, 0.55) if mortar else Color.WHITE.lerp(
				Color(0.51, 0.42, 0.37), float((row * 13 + (column % 4) * 7) % 11) / 11.0)
			image.set_pixel(x, y, surface)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _sett_texture() -> ImageTexture:
	# Original staggered granite pattern. One 4 m UV tile repeats cleanly.
	var image := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
	for y: int in range(256):
		var row := y >> 4
		for x: int in range(256):
			var shifted := (x + (row % 2) * 8) % 256
			var column := shifted >> 4
			var grout := y % 16 < 2 or shifted % 16 < 2
			var variation := float((row * 13 + column * 29 + row * column * 7) % 23) / 100.0
			var grain := float((x * 47 + y * 91 + x * y * 3) % 51) / 255.0
			var tone := 0.35 + grain * 0.4 if grout else 0.64 + variation + grain * 0.45
			if not grout and (y % 16 == 2 or shifted % 16 == 2):
				tone *= 0.8
			image.set_pixel(x, y, Color(tone, tone, tone))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
