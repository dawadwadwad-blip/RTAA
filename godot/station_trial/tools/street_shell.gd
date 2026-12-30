extends RefCounted
## Mesh construction shared by the evidence preview and the Free Drive cook.


static func build(surfaces: Dictionary) -> MeshInstance3D:
	var baked := ArrayMesh.new()
	for color: String in surfaces:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(color)
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.roughness = 0.92
		tool.set_material(material)
		for triangle: Array in surfaces[color]:
			if triangle.size() != 3:
				return null
			for xyz: Array in triangle:
				if xyz.size() != 3:
					return null
				var point := Vector3(xyz[0], xyz[1], xyz[2])
				if not point.is_finite():
					return null
				tool.add_vertex(point)
		tool.generate_normals()
		tool.commit(baked)
	if baked.get_surface_count() == 0:
		return null
	var result := MeshInstance3D.new()
	result.mesh = baked
	return result


static func complete(target: Dictionary) -> bool:
	var area: float = target.record.area_m2
	return (absf(target.roof_area - area) <= maxf(.04, area * .002)
		and not target.edges.any(func(edge: Dictionary) -> bool: return absf(edge.seen - edge.length) > .03)
		and target.wall_triangles >= 2 * target.edges.size()
		and not target.shell_path.is_empty())
