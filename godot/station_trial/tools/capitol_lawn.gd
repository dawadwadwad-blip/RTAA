extends RefCounted
## Follow the terrain tile triangles exactly, including on stream reload.
const HitchProbe := preload("res://tools/hitch_probe.gd")
const CORNER := Vector3(-1169.7,0,-774.2)
const RIGHT := Vector3(.785,0,.62)
const UPHILL := Vector3(.62,0,-.785)

static func install(stream:Node, site:Node3D) -> void:
	stream.cell_ready.connect(_surface)
	for path:String in stream.loaded_paths():
		_surface(path,stream.resident_layer(path))
	var trees := []
	for t:Vector4 in [Vector4(-7,24,37,1.34),Vector4(-12,37,38.8,1.15),
			Vector4(2,54,40.6,1.47),Vector4(7,64,42.5,1.24),Vector4(89,36,40.6,1.43),
			Vector4(94,73,46,1.22),Vector4(29,65,44.8,.62),Vector4(-2,14,36,.76)]:
		var p := site.to_local(CORNER+RIGHT*t.x+UPHILL*t.y+Vector3.UP*t.z)
		trees.append({"position":[p.x,p.y,p.z],"scale":[t.w,t.w,t.w]})
	site.add_child(preload("res://tools/richmond_street_details.gd").new().bake_franklin_trees({"trees":trees,"mapillary_images":[]}))

static func _surface(_path:String,layer:Node3D) -> void:
	var probe_started := Time.get_ticks_usec()
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if not ground or ground.has_node("CapitolLawn"): return
	var bounds := ground.global_transform*ground.get_aabb()
	if not bounds.intersects(AABB(Vector3(-1202,29,-880),Vector3(205,28,190))): return
	var arrays := ground.mesh.surface_get_arrays(0)
	var vertices:PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices:PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for i in range(0,indices.size(),3):
		var p := ground.to_global(vertices[indices[i]])-CORNER
		if not Rect2(-37,-17,161,140).has_point(Vector2(p.dot(RIGHT),p.dot(UPHILL))): continue
		for k in 3:
			var v := vertices[indices[i+k]]
			var q := ground.to_global(v)-CORNER
			st.set_uv(Vector2(q.dot(RIGHT),q.dot(UPHILL)))
			st.add_vertex(v+Vector3.UP*.056)
		count += 1
	if count == 0: return
	var lawn := MeshInstance3D.new()
	lawn.name = "CapitolLawn"
	lawn.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://tools/capitol_lawn.gdshader")
	mat.set_shader_parameter("grain",preload("res://assets/shockoe_materials/Concrete025_Color.jpg"))
	lawn.material_override = mat
	lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.add_child(lawn)
	HitchProbe.mark("cb.capitol_lawn_surface", probe_started)

