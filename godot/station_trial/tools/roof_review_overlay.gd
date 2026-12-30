extends Node3D
## A sample marker lies at the median sample coordinate and measured elevation.
signal key_pressed(event: InputEvent)
var catalog: Dictionary
var active: Node3D
var proposal: Node3D
var show_proposal := false
var solid: Node3D
var show_solid := false
var show_samples := true
var residuals: Node3D
var show_residuals := false
var plateaus: Node3D
var show_plateaus := false
const RESIDUAL_COLORS := {"within": "72d5a8", "above": "ff754d", "below": "62c7ff", "edge": "d6bd8d"}


func show_building(row: Dictionary) -> void:
	if active != null:
		active.free()
	active = Node3D.new()
	add_child(active)
	if proposal != null:
		proposal.free()
	proposal = Node3D.new()
	add_child(proposal)
	proposal.visible = show_proposal and not show_solid
	if solid != null:
		solid.free()
	solid = Node3D.new()
	add_child(solid)
	solid.visible = show_solid
	active.visible = show_samples and not show_solid
	proposal.visible = show_proposal and not show_solid
	for shell: Dictionary in row.get("fitted_shells",[]):
		if shell.status!="fitted_review":
			continue
		var frame := Node3D.new()
		solid.add_child(frame)
		for key: String in ["roof","walls","base"]:
			var material := StandardMaterial3D.new()
			material.albedo_color = Color("596268") if key=="roof" else Color("a77561")
			material.roughness = .85
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surface.set_material(material)
			for triangle: Array in shell.surfaces[key]:
				# Godot uses clockwise front faces. The export catalog follows glTF CCW.
				for vertex: int in [2,1,0]:
					var raw: Array = triangle[vertex]
					surface.set_uv(Vector2(raw[0],raw[2] if key=="roof" else -raw[1])/2.1)
					surface.add_vertex(Vector3(raw[0],raw[1],raw[2]))
			surface.generate_normals()
			var instance := MeshInstance3D.new()
			instance.mesh = surface.commit()
			frame.add_child(instance)
	for candidate: Dictionary in row.get("proposals",[]):
		if candidate.status!="preview":
			continue
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(candidate.color)
		material.albedo_color.a = .65
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.no_depth_test = true
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(material)
		for triangle: Array in candidate.triangles_xyz:
			for raw: Array in triangle:
				surface.add_vertex(Vector3(raw[0],raw[1]+.035,raw[2]))
		var instance := MeshInstance3D.new()
		instance.mesh = surface.commit()
		proposal.add_child(instance)
	for group: Dictionary in row.groups:
		var mesh := ImmediateMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(group.color)
		material.no_depth_test = true
		mesh.surface_begin(Mesh.PRIMITIVE_LINES,material)
		for sample: Array in group.cells_xzy_m:
			var at := Vector3(sample[0],sample[2]+.075,sample[1])
			for offset in [Vector3(.30,0,0),Vector3(0,0,.30),Vector3(0,.3,0)]:
				mesh.surface_add_vertex(at-offset)
				mesh.surface_add_vertex(at+offset)
		mesh.surface_end()
		var marker := MeshInstance3D.new()
		marker.mesh = mesh
		active.add_child(marker)
	build_residual_markers(row.get("residual_review", {}).get("preview_xzy_residual_m", {}))
	build_plateau_preview(row.get("plateau_review", {}))
	update_visibility()


func build_residual_markers(groups: Dictionary) -> void:
	if residuals != null:
		residuals.free()
	residuals = Node3D.new()
	add_child(residuals)
	for key: String in RESIDUAL_COLORS:
		var samples: Array = groups.get(key, [])
		if samples.is_empty():
			continue
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(RESIDUAL_COLORS[key])
		material.no_depth_test = true
		var mesh := ImmediateMesh.new()
		mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
		for sample: Array in samples:
			var at := Vector3(sample[0], sample[2] + .08, sample[1])
			mesh.surface_add_vertex(at - Vector3(.28, 0, 0))
			mesh.surface_add_vertex(at + Vector3(.28, 0, 0))
			mesh.surface_add_vertex(at - Vector3(0, 0, .28))
			mesh.surface_add_vertex(at + Vector3(0, 0, .28))
			if key == "above" or key == "below":
				mesh.surface_add_vertex(at)
				mesh.surface_add_vertex(at - Vector3(0, sample[3], 0))
		mesh.surface_end()
		var marker := MeshInstance3D.new()
		marker.mesh = mesh
		residuals.add_child(marker)


func update_visibility() -> void:
	var preview := show_plateaus and plateaus.get_child_count() > 0
	solid.visible = show_solid
	active.visible = show_samples and not show_solid and not show_residuals and not preview
	proposal.visible = show_proposal and not show_solid and not show_residuals and not preview
	residuals.visible = show_residuals and not show_solid and not preview
	plateaus.visible = preview and not show_solid


func build_plateau_preview(study: Dictionary) -> void:
	if plateaus != null:
		plateaus.free()
	plateaus = Node3D.new()
	add_child(plateaus)
	for row: Dictionary in study.get("candidate_patches", []):
		var polygon := PackedVector2Array()
		for raw: Array in row.outline_xz:
			polygon.append(Vector2(raw[0], raw[1]))
		var triangles := Geometry2D.triangulate_polygon(polygon)
		if triangles.is_empty():
			continue
		var cap := StandardMaterial3D.new()
		cap.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cap.cull_mode = BaseMaterial3D.CULL_DISABLED
		cap.albedo_color = Color(row.color)
		cap.albedo_color.a = .76
		cap.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var top := float(row.roof_m) + .045
		var mesh := ImmediateMesh.new()
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, cap)
		for index: int in triangles:
			var point := polygon[index]
			mesh.surface_add_vertex(Vector3(point.x, top, point.y))
		mesh.surface_end()
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.set_meta("review_patch_id", row.id)
		plateaus.add_child(instance)
	var holds: Array = study.get("hold_groups", [])
	if not holds.is_empty():
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.no_depth_test = true
		material.albedo_color = Color("f3deeb")
		var marks := ImmediateMesh.new()
		marks.surface_begin(Mesh.PRIMITIVE_LINES, material)
		for group: Dictionary in holds:
			var xyz: Array = group.position_xyz
			var at := Vector3(xyz[0], xyz[1] + 1.0, xyz[2])
			for axis: Vector3 in [Vector3(1.8, 0, 1.8), Vector3(-1.8, 0, 1.8), Vector3(0, 2.5, 0)]:
				marks.surface_add_vertex(at - axis)
				marks.surface_add_vertex(at + axis)
		marks.surface_end()
		var marker := MeshInstance3D.new()
		marker.mesh = marks
		marker.set_meta("review_holds", holds.size())
		plateaus.add_child(marker)


func _unhandled_key_input(event: InputEvent) -> void:
	key_pressed.emit(event)


func toggle_proposal() -> void:
	show_plateaus = false
	show_proposal = not show_proposal
	update_visibility()


func toggle_solid() -> void:
	show_solid = not show_solid
	update_visibility()


func toggle_samples() -> void:
	show_plateaus = false
	show_samples = not show_samples
	update_visibility()


func toggle_residuals() -> void:
	show_plateaus = false
	show_residuals = not show_residuals
	update_visibility()


func toggle_plateaus() -> void:
	show_plateaus = not show_plateaus and plateaus.get_child_count() > 0
	update_visibility()
