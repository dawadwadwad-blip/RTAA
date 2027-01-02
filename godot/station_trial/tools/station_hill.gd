extends RefCounted
## Mapillary sightlines and placement uncertainty in docs/Station_Hill_Drive.md.
const HitchProbe := preload("res://tools/hitch_probe.gd")
const BANK := [
	Vector3(-193,20.99,-99), Vector3(-184,23.66,-102), Vector3(-182,22.56,-113),
	Vector3(-172,25.93,-117), Vector3(-171,23.73,-127), Vector3(-161,27.31,-131),
	Vector3(-160,24.81,-141), Vector3(-150,28.04,-145), Vector3(-148,26.31,-155),
	Vector3(-139,29.54,-159), Vector3(-137,27.19,-169), Vector3(-128,30.2,-173),
	Vector3(-126,27.64,-183), Vector3(-117,30.64,-187), Vector3(-115,28.40,-197),
	Vector3(-105,31.67,-201), Vector3(-104,28.87,-211), Vector3(-94,30.84,-215)
]
const VERGE := [
	Vector3(337,50.57,216),Vector3(297,50.37,223),
	Vector3(265,46.11,332),Vector3(286,46.54,329),Vector3(288,46.46,351),
	Vector3(310,46.82,348),Vector3(312,46.63,369),Vector3(335,46.97,388)
]

static func install(stream: Node) -> void:
	var apply := func(path: String,layer: Node3D):
		var probe_started := Time.get_ticks_usec()
		var file := path.get_file()
		if file == "buildings_rva_church_hill_ep000_nm001.scn":
			_trees(layer,VERGE,false,stream)
		elif file == "buildings_rva_shockoe_bottom_em001_np000.scn":
			stream.queue_visual(layer, func() -> void: preload("res://tools/north21_entry.gd").attach(path,layer))
			_trees(layer,BANK,true,stream)
		elif file in ["free_drive_-1_1.scn","free_drive_-2_1.scn","free_drive_2_-2.scn","free_drive_2_-3.scn"]:
			_walks(layer)
		HitchProbe.mark("cb.station_hill", probe_started)
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path,stream.resident_layer(path))

static func _trees(layer: Node3D,points: Array,bank: bool,stage: Node = null) -> void:
	if layer.has_node("StationHillCanopy"):
		return
	var grove := preload("res://tools/libby_hill.gd").new()
	grove.name = "StationHillCanopy"
	layer.add_child(grove)
	grove.global_transform = Transform3D.IDENTITY
	var tree := preload("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn")
	for i in points.size():
		var size := (1.54 if bank else 1.03)+.11*(i%4)
		var pos: Vector3 = points[i]-Vector3.UP*(.42 if bank else .12)
		if stage == null:
			grove._prop(tree,pos,i*2.37,size)
		else:
			grove._prop_block(tree,pos,i*2.37,size)
			stage.queue_visual(grove, grove._prop_visual.bind(tree,pos,i*2.37,size))
	if stage == null:
		grove._finish()
	else:
		grove._queue_finish(stage)
# Keep the existing walk geometry and UVs, including slopes and driveway cuts.
static func _walks(layer: Node3D) -> void:
	for part: MeshInstance3D in layer.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var mat := part.get_active_material(i)
			if not mat or mat.resource_name != "sidewalk_concrete": continue
			var source := part.mesh.surface_get_arrays(i)
			var pts: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
			var ids: PackedInt32Array = source[Mesh.ARRAY_INDEX] if source[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var count := 0
			for j in range(0,pts.size() if ids.is_empty() else ids.size(),3):
				var a := pts[j if ids.is_empty() else ids[j]]
				var b := pts[j+1 if ids.is_empty() else ids[j+1]]
				var c := pts[j+2 if ids.is_empty() else ids[j+2]]
				var mid := part.global_transform*((a+b+c)/3.)
				var center := Vector2(mid.x,mid.z)
				var north := center-Vector2(-109,-224)
				var offset := north.dot(Vector2(.784,.621))
				var run := north.dot(Vector2(-.621,.784))
				var grace := center.distance_to(Vector2(317,211))<23.
				var franklin := center.distance_to(Vector2(282,335))<46.
				if not (grace or franklin or (offset< -4.4 and offset> -9 and run> -8 and run<35)): continue
				if absf((b-a).cross(c-a).normalized().y)<.86: continue
				for v: Vector3 in [a,b,c]:
					var world := part.global_transform*v
					st.set_normal(Vector3.UP)
					st.set_uv(Vector2(world.x,world.z).rotated(-.674)/6.)
					st.add_vertex(v+Vector3.UP*.009)
				count += 1
			if count:
				st.generate_tangents()
				var paving_mat := preload("res://assets/shockoe_materials/red_paving.tres").duplicate() as StandardMaterial3D
				paving_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				paving_mat.albedo_color = Color("986552")
				st.set_material(paving_mat)
				var paving := MeshInstance3D.new()
				paving.mesh = st.commit()
				paving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				part.add_child(paving)
