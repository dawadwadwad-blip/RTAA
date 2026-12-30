extends RefCounted
## Tessellate photo coverage during the offline facade bake.

static func bake(mesh: Mesh, source: StandardMaterial3D, mask_width: int = 256) -> ArrayMesh:
	var image := source.albedo_texture.get_image()
	if image == null or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	var width := mini(mask_width, image.get_width())
	var height := maxi(1, roundi(float(image.get_height()) * width / image.get_width()))
	image.resize(width, height, Image.INTERPOLATE_BILINEAR)
	var material := source.duplicate() as StandardMaterial3D
	material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		indices = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		for i in positions.size():
			indices.append(i)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	var active := {}
	for y in range(height + 1):
		var next := {}
		var start := -1
		for x in range(width + 1):
			if y < height and x < width and image.get_pixel(x, y).a >= .5:
				if start < 0:
					start = x
			elif start >= 0:
				var span := Vector2i(start, x)
				next[span] = active.get(span, y)
				start = -1
		for span: Vector2i in active:
			if next.has(span):
				continue
			var left := float(span.x) / width
			var right := float(span.y) / width
			var top := float(active[span]) / height
			var bottom := float(y) / height
			var rectangle := PackedVector2Array([Vector2(left, top), Vector2(right, top),
				Vector2(right, bottom), Vector2(left, bottom)])
			clip_run(tool, positions, normals, uv, indices, rectangle)
		active = next
	tool.index()
	return tool.commit()


static func clip_run(tool: SurfaceTool, positions: PackedVector3Array, normals: PackedVector3Array,
		uv: PackedVector2Array, indices: PackedInt32Array, rectangle: PackedVector2Array) -> void:
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var ab := uv[b] - uv[a]
		var ac := uv[c] - uv[a]
		var determinant := ab.cross(ac)
		if absf(determinant) < 0.0000001:
			continue
		for polygon in Geometry2D.intersect_polygons(PackedVector2Array([uv[a], uv[b], uv[c]]), rectangle):
			for corner in range(1, polygon.size() - 1):
				var j := corner
				var k := corner + 1
				if determinant * (polygon[j] - polygon[0]).cross(polygon[k] - polygon[0]) < 0:
					var swap := j
					j = k
					k = swap
				for point: Vector2 in [polygon[0], polygon[j], polygon[k]]:
					var delta := point - uv[a]
					tool.set_uv(point)
					tool.set_normal(normals[a])
					tool.add_vertex(positions[a] + (positions[b] - positions[a]) * (delta.cross(ac) / determinant)
						+ (positions[c] - positions[a]) * (ab.cross(delta) / determinant))
