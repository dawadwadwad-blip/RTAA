extends RefCounted
const HitchProbe := preload("res://tools/hitch_probe.gd")
# The cooked 1709 L-shaped shell has a three-storey tag but two visible storeys.
# Restrict edits to its 17.495 m top and feather down to the unchanged rear.
const TILE="rva_shockoe_bottom_em002_np000"
static func install(stream:Node):
	stream.cell_ready.connect(_fit)
	for path in stream.loaded_paths():_fit(path,stream.resident_layer(path))

static func _fit(path:String,layer:Node3D):
	if not path.ends_with("buildings_"+TILE+".scn"):return
	var probe_started := Time.get_ticks_usec()
	var node=layer.get_node_or_null(TILE+"/"+TILE) as MeshInstance3D
	if not node or node.has_meta("shop_roof"):return
	var outline=PackedVector2Array([Vector2(-548.8,-269.1),Vector2(-535.6,-258.6),Vector2(-509.8,-290.7),Vector2(-514.5,-294.4),Vector2(-524.3,-282.2),Vector2(-532.1,-272.7),Vector2(-540.4,-279.5)])
	var ring=Geometry2D.offset_polygon(outline,.18)[0]
	var mesh=ArrayMesh.new()
	var count=0
	for i in node.mesh.get_surface_count():
		var arrays=node.mesh.surface_get_arrays(i)
		var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		for j in points.size():
			var p=node.to_global(points[j])
			var pos=Vector2(p.x,p.z)
			if absf(p.y-17.495)>.035 or not Geometry2D.is_point_in_polygon(pos,ring):continue
			var depth=(pos-Vector2(-509.8,-290.7)).dot(Vector2(-.627,.779))
			p.y-=2.61*(1.-smoothstep(12.,23.,depth))
			points[j]=node.to_local(p)
			count+=1
		arrays[Mesh.ARRAY_VERTEX]=points
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(i,node.mesh.surface_get_material(i))
	if not count:return
	node.mesh=mesh
	node.set_meta("shop_roof",true)
	for c:CollisionShape3D in node.find_children("*","CollisionShape3D",true,false):
		if c.shape is ConcavePolygonShape3D:
			var shape=mesh.create_trimesh_shape()
			shape.backface_collision=c.shape.backface_collision
			c.shape=shape
	HitchProbe.mark("cb.franklin_roof_fit", probe_started)
	print("East Franklin roof vertices ",count)
