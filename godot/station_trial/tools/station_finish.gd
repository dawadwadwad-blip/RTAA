extends Node3D
const HitchProbe := preload("res://tools/hitch_probe.gd")
## Station details in the authored headhouse frame (X along Main, +Z toward street).
## The Franklin paving and curbs share the lifetime of this streamed instance.
const IRON := "242e30"
const WOOD := "69402c"
const PANEL := "442922"
const BRASS := "c29454"
const CLAY := "93513b"
const BUFF := "c68760"
const SHADOW := "683827"
const MASONRY := {
	"Roman brick": ["814936","996654",0.302,0.077,0.009],
	"Rusticated foundation stone": ["918577","756854",0.91,0.456,0.018],
	"Red clay roof tile": ["9e492e","6f372b",0.205,0.31,0.016],
	"Plaza brick": ["865346","694036",0.225,0.112,0.009]
}
const PAINT := {
	"Dark painted joinery":"563328", "Dim glazing":"354046", "Cool sash glazing":"4b606b",
	"Stone tread":"968c7f", "Cream arch stone":"b19f86", "Pale cut stone":"b9a68c",
	"Sunlit arch stone":"beae96", "Weathered arch stone":"9c8c76",
	"Terra cotta":"995838", "Deep terra cotta":"723d2c", "Buff terra cotta":"be805e",
	"Opal blue clock glass":"76a5b6", "Painted iron":IRON
}

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var frame := Transform3D.IDENTITY

static func install(stream: Node) -> void:
	var apply := func(path: String, layer: Node3D):
		if path.get_file() != "main_street_station.scn":
			return
		var house := layer.find_child("MSS Headhouse",true,false) as MeshInstance3D
		if not house or house.has_node("StationFinish"):
			return
		var probe_started := Time.get_ticks_usec()
		var detail := new()
		detail.name = "StationFinish"
		house.add_child(detail)
		detail._franklin(layer)
		probe_started = HitchProbe.mark("cb.station_finish_franklin", probe_started)
		detail._surfaces(layer)
		probe_started = HitchProbe.mark("cb.station_finish_surfaces", probe_started)
		stream.queue_visual(detail, detail._entrance.bind())
		stream.queue_visual(detail, detail._roof_finials.bind())
		stream.queue_visual(detail, detail._roof_ridge.bind())
		for face: int in 4:
			stream.queue_visual(detail, detail._roof_face.bind(face))
		stream.queue_visual(detail, detail._plaza.bind())
		stream.queue_visual(detail, detail._garden.bind())
		stream.queue_visual(detail, detail._bake.bind())
		detail._paving.call_deferred(stream)
		detail._soffit.call_deferred(stream.get_parent())
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path,stream.resident_layer(path))

func _surfaces(layer: Node3D) -> void:
	var finishes := {}
	for part: MeshInstance3D in layer.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var original := part.get_active_material(i) as StandardMaterial3D
			if not original:
				continue
			var key := original.resource_name.trim_prefix("MSS ")
			if not finishes.has(key):
				if MASONRY.has(key):
					var data: Array = MASONRY[key]
					var surface := ShaderMaterial.new()
					surface.shader = preload("res://tools/station_masonry.gdshader")
					surface.set_shader_parameter("body",Color(data[0]))
					surface.set_shader_parameter("joint",Color(data[1]))
					surface.set_shader_parameter("course",Vector2(data[2],data[3]))
					surface.set_shader_parameter("gap",data[4])
					surface.set_shader_parameter("roof",key == "Red clay roof tile")
					finishes[key] = surface
				elif PAINT.has(key):
					var paint := original.duplicate() as StandardMaterial3D
					paint.albedo_color = Color(PAINT[key])
					finishes[key] = paint
				else:
					continue
			part.set_surface_override_material(i,finishes[key])

func _piece(mesh: PrimitiveMesh,at: Vector3,tint: String,basis := Basis.IDENTITY) -> void:
	var transform_local := frame*Transform3D(basis,at)
	var arrays := mesh.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var dirs: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var offset := vertices.size()
	var shade := Color(tint)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		indices.append(offset+index)
	for i in points.size():
		vertices.append(transform_local*points[i])
		normals.append(transform_local.basis*dirs[i])
		colors.append(shade)

func _bake() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.74
	mesh.surface_set_material(0,mat)
	var item := MeshInstance3D.new()
	item.mesh = mesh
	add_child(item)
	vertices.clear()
	indices.clear()
	normals.clear()
	colors.clear()

func _box(at: Vector3,size: Vector3,color: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_piece(mesh,at,color)

func _rod(a: Vector3,b: Vector3,r: float,color: String,top := -1.0) -> void:
	var mesh := CylinderMesh.new()
	mesh.height = a.distance_to(b)
	mesh.bottom_radius = r
	mesh.top_radius = r if top<0 else top
	mesh.radial_segments = 10
	mesh.rings = 0
	_piece(mesh,(a+b)*0.5,color,Basis(Quaternion(Vector3.UP,a.direction_to(b))))

func _ball(at: Vector3,r: float,color: String) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r*2
	mesh.radial_segments = 12
	mesh.rings = 6
	_piece(mesh,at,color)

func _entrance() -> void:
	for bay in 5:
		var x := 8.42+3.65*bay
		# Recessed timber stiles, panel mouldings and brass pulls.
		for side: float in [-1,1]:
			var u := x+side*0.515
			_box(Vector3(u,0.69,-1.49),Vector3(1,0.91,0.085),WOOD)
			_box(Vector3(u,0.69,-1.431),Vector3(0.78,0.65,0.04),PANEL)
			_box(Vector3(u,0.69,-1.40),Vector3(0.67,0.54,0.035),WOOD)
			for dx: float in [-0.46,0.46]:
				_box(Vector3(u+dx,1.45,-1.483),Vector3(0.115,2.45,0.13),WOOD)
			for y: float in [1.14,2.23,2.61]:
				_box(Vector3(u,y,-1.49),Vector3(1.05,0.115,0.13),WOOD)
			var handle := Vector3(x+side*0.15,1.21,-1.32)
			_box(handle,Vector3(0.10,0.48,0.05),PANEL)
			_rod(handle-Vector3.UP*0.14,handle+Vector3.UP*0.14,0.035,BRASS)
			_box(Vector3(x+side*0.98,6.05,-2.75),Vector3(0.12,2.88,0.12),WOOD)
		_box(Vector3(x,6.45,-2.73),Vector3(2.04,0.14,0.13),WOOD)
		for j in range(-2,3):
			var pt := Vector3(x+j*0.072,7.22,-2.7)
			_rod(pt,pt+Vector3(j*0.34,0.78-j*j*0.08,0),0.027,WOOD)
		_box(Vector3(x,8.7,0.28),Vector3(0.23,0.33,0.22),BUFF)
		for j in 7:
			var post := Vector3(x-1.32+j*0.44,4.88,0.215)
			_rod(post-Vector3.UP*0.27,post,0.058,CLAY,0.114)
			_rod(post,post+Vector3.UP*0.27,0.114,CLAY,0.047)
	for i in 6:
		var x := 6.595+i*3.65
		for y: float in [4.65,7.10,7.24]:
			_box(Vector3(x,y,0.19),Vector3(0.54,0.117,0.43),BUFF)
		_box(Vector3(x,7.37,0.23),Vector3(0.65,0.11,0.45),CLAY)

func _roof_finials() -> void:
	for x: float in [7.27,14.90,22.55,2.1815,27.72]:
		var high := x > 5 and x < 25
		var base := Vector3(x,16.94,-0.90) if high else Vector3(x,7.3,0.52 if x<5 else 0.36)
		var span := Vector3(1.09,0.66,0) if high else Vector3(0.91,0.54,0)
		var last := base+Vector3.RIGHT*span.x
		for i in range(1,17):
			var t := PI*i/16
			var pt := base+span*Vector3(cos(t),sin(t),0)
			_rod(last,pt,0.06,CLAY)
			if i%2 == 0 and i<16:
				_rod(base,base.lerp(pt,0.79),0.043,BUFF)
			last = pt
		_ball(base,0.15,BUFF)
		_ball(base+Vector3.UP*(span.y+0.10),0.105,BUFF)

func _roof_ridge() -> void:
	for i in 14:
		var x := 6.885+i*1.67
		_box(Vector3(x,12.24,0.28),Vector3(0.32,0.4,0.34),CLAY)
		_box(Vector3(x,12.45,0.33),Vector3(0.43,0.13,0.48),BUFF)
		_ball(Vector3(x,12.23,0.46),0.107,BUFF)

func _roof_face(face: int) -> void:
	frame = Transform3D(Basis(Vector3.UP,face*PI*0.5),Vector3(2.411,0,-3.261))
	var center := Vector3(0,4.23+(23.04-4.23)*1.105,3.27)
	var last := center+Vector3.UP*1.49
	for i in range(1,49):
		var t := TAU*i/48
		var pt := center+Vector3(sin(t),cos(t),0)*1.49
		_rod(last,pt,0.045,SHADOW)
		if i%4 == 0:
			_ball(pt+Vector3.BACK*0.035,0.066,BRASS)
		last = pt
	for i in range(-4,5):
		_box(Vector3(i*0.66,27.84,3.08),Vector3(0.22,0.37,0.47),BUFF)
	for angle: float in [-0.52,0,0.52]:
		for i in 11:
			var t := i*PI/20
			var pt := Vector3(sin(angle),0,cos(angle))*3.06*cos(t)
			pt.y = 4.23+(26.25+3.62*sin(t)-4.23)*1.105
			if i>0:
				_rod(last,pt,0.05,SHADOW)
			last = pt
	frame = Transform3D.IDENTITY

func _plaza() -> void:
	for i in 15:
		_box(Vector3(15.72,-2.608+i*0.2,10.365-i*0.283),Vector3(19.53,0.037,0.022),"73685b")
	for x: float in [6.28,11.26,16.22,21.16,25.14]:
		var last := Vector3(x,-1.78,10.15)
		for i in range(1,11):
			var t := PI*i/10
			var pt := Vector3(x,-1.935+0.155*cos(t),10.15+0.155*sin(t))
			_rod(last,pt,0.031,IRON)
			last = pt
		_ball(last,0.046,IRON)
	frame.origin = Vector3(16.22,-2.77,10.56)
	_box(Vector3(0,0.21,0),Vector3(0.52,0.42,0.52),"95816e")
	_rod(Vector3.UP*0.42,Vector3.UP*0.59,0.24,IRON,0.16)
	_rod(Vector3.UP*0.59,Vector3.UP*1.12,0.143,IRON,0.085)
	_rod(Vector3.UP,Vector3.UP*3.04,0.092,IRON,0.057)
	for y: float in [0.63,1.14,2.25,2.54,2.94]:
		_rod(Vector3.UP*y,Vector3.UP*(y+0.07),0.117,IRON)
	for side: float in [-1,0,1]:
		var stem := Vector3(side*0.395,3.04 if side==0 else 2.77,0)
		if side!=0:
			var last := Vector3.UP*2.29
			for i in range(1,9):
				var t := PI*i/16
				var pt := Vector3(stem.x*sin(t),2.29+0.48*(1-cos(t)),0)
				_rod(last,pt,0.042,IRON)
				last = pt
		_rod(stem-Vector3.UP*0.045,stem+Vector3.UP*0.084,0.064,IRON,0.14)
		_ball(stem+Vector3.UP*0.235,0.19,"fff1d6")
	frame = Transform3D.IDENTITY
	_box(Vector3(31.55,0.34,2.6),Vector3(2.6,0.39,5.8),"776857")
	for i in 8:
		_ball(Vector3(31.45+sin(i)*0.28,0.77,0.26+i*0.68),0.77+0.14*cos(i),"405036" if i%2 else "52633c")

# Retain the local viaduct slab contours. Only duplicate downward faces over
# the station approach, with an underside finish visible from either side.
func _soffit(world: Node) -> void:
	if not is_inside_tree(): return
	var viaduct := world.get_node_or_null("I95ShockoeViaduct") as Node3D
	if not viaduct:
		return
	var area := AABB(Vector3(-762, 0, -375), Vector3(65, 60, 95))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for deck in viaduct.get_children():
		if not deck.has_meta(&"deck_slab") or not area.intersects(deck.get_aabb()):
			continue
		var data: Array = deck.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var dirs: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		for i in range(0, points.size(), 3):
			if dirs[i].y > -0.85 or not area.has_point(points[i]):
				continue
			for j in 3:
				st.set_normal(Vector3.DOWN)
				st.add_vertex(points[i+j] + Vector3.DOWN * 0.018)
			count += 1
	if not count:
		return
	var item := MeshInstance3D.new()
	var finish := StandardMaterial3D.new()
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	finish.albedo_color = Color("61675f")
	st.set_material(finish)
	item.mesh = st.commit()
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(item)
	item.global_transform = viaduct.global_transform

func _garden() -> void:
	for base: Vector3 in [Vector3(32,0.44,1),Vector3(31.9,0.44,4.46)]:
		var fork := base+Vector3(0.1,2.4,0)
		_rod(base,fork,0.185,"483931",0.118)
		for j in 7:
			var t := j*2.4
			var tip := fork+Vector3(cos(t)*1.36,0.96+j*0.32,sin(t)*1.36)
			_rod(fork,tip,0.073,"483931",0.035)
			for k in 5:
				var center := tip+Vector3(cos(t+k*2),k*0.35,sin(t+k*2))*0.79
				_ball(center,0.88+sin(t+k)*0.21,["364529","46582e","546838","40532f","596735"][k])

# Follow the cooked terrain triangles without modifying their material or physics.
func _paving(stream: Node) -> void:
	if not is_inside_tree(): return
	for child in stream.get_children():
		if child.name in ["EastMain_East_Main_Approach_East_Station_Walk","EastMain_East_Main_Approach_North_Walk"]:
			for walk: MeshInstance3D in child.find_children("*","MeshInstance3D",true,false):
				_walk_surface(walk)
	for path: String in stream.loaded_paths():
		var layer: Node = stream.resident_layer(path)
		var ground := layer.get_node_or_null("Ground") as MeshInstance3D
		if not ground or not (ground.global_transform*ground.get_aabb()).grow(8).has_point(global_position):
			continue
		var source := ground.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = source[Mesh.ARRAY_INDEX]
		var local := global_transform.affine_inverse()*ground.global_transform
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(0,ids.size(),3):
			var pt := local*v[ids[i]]
			if pt.x < -10 or pt.x > 48 or pt.z < -26 or pt.z > 18:
				continue
			for j in 3:
				st.set_normal(Vector3.UP)
				st.add_vertex(local*v[ids[i+j]]+Vector3.UP*0.009)
		var paving := ShaderMaterial.new()
		paving.shader = preload("res://tools/station_apron.gdshader")
		st.set_material(paving)
		var apron := MeshInstance3D.new()
		apron.mesh = st.commit()
		apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(apron)
		break

func _walk_surface(walk: MeshInstance3D) -> void:
	var local := global_transform.affine_inverse()*walk.global_transform
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for surface in walk.mesh.get_surface_count():
		var source := walk.mesh.surface_get_arrays(surface)
		var pts: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = source[Mesh.ARRAY_INDEX] if source[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		for i in range(0,pts.size() if ids.is_empty() else ids.size(),3):
			var a := local*pts[i if ids.is_empty() else ids[i]]
			var b := local*pts[i+1 if ids.is_empty() else ids[i+1]]
			var c := local*pts[i+2 if ids.is_empty() else ids[i+2]]
			if abs((b-a).cross(c-a).normalized().y)<0.6:
				continue
			for pt: Vector3 in [a,b,c]:
				st.set_normal(Vector3.UP)
				st.add_vertex(pt+Vector3.UP*0.013)
			count += 1
	if count:
		var paving := ShaderMaterial.new()
		paving.shader = preload("res://tools/station_apron.gdshader")
		paving.set_shader_parameter("walk",true)
		st.set_material(paving)
		var item := MeshInstance3D.new()
		item.mesh = st.commit()
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(item)

# Local bay 12-14 opens onto Franklin. Older cooked cells have diagonal rods
# in every bay. Keep the shared scene immutable and omit only these four rods.
func _franklin(layer:Node3D):
	var shed=layer.find_child("MSS Restored train shed",true,false) as MeshInstance3D
	if not shed:return
	var mesh=shed.mesh
	for i in mesh.get_surface_count():
		if shed.get_active_material(i).resource_name!="MSS Riveted trestle steel":continue
		var a=mesh.surface_get_arrays(i)
		var pts:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var ids:PackedInt32Array=a[Mesh.ARRAY_INDEX]
		var kept=PackedInt32Array()
		for j in range(0,ids.size(),3):
			var drop=true
			for k in 3:
				var p=pts[ids[j+k]]
				if p.y<-.05 or p.y>5.84 or p.z< -103.38 or p.z> -92.25:drop=false
			if not drop:kept.append_array(ids.slice(j,j+3))
		if ids.size()-kept.size()!=192:break # already open or unfamiliar topology
		print("Franklin trestle triangles removed ",(ids.size()-kept.size())/3)
		a[Mesh.ARRAY_INDEX]=kept
		var revised=ArrayMesh.new()
		for j in mesh.get_surface_count():
			revised.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a if j==i else mesh.surface_get_arrays(j))
			revised.surface_set_material(j,mesh.surface_get_material(j))
		shed.mesh=revised
		break
	var z=-97.82
	var brick=ShaderMaterial.new()
	brick.shader=preload("res://tools/station_masonry.gdshader")
	brick.set_shader_parameter("body",Color("955d49"))
	brick.set_shader_parameter("joint",Color("786055"))
	brick.set_shader_parameter("course",Vector2(.225,.112))
	brick.set_shader_parameter("gap",.009)
	# Terrain probes in the headhouse frame. Carry the western rise into the
	# passage, clear the old slab at -.32 and feather into the eastern lot.
	var levels=[Vector2(-7.1,.33),Vector2(10,-.267),Vector2(33.67,-.267),Vector2(41.67,-1.61)]
	for i in range(1,levels.size()):
		var a:Vector2=levels[i-1]
		var b:Vector2=levels[i]
		var angle=(b-a).angle()
		var at=Vector3((a.x+b.x)*.5,(a.y+b.y)*.5,z)
		var depth=1.38
		at-=Basis(Vector3.BACK,angle)*Vector3.UP*(depth*.5)
		_walk_block(at,Vector3(a.distance_to(b),depth,6.32),brick,angle)
	for i in 20:
		var x=-3.41+1.92*i
		_box(Vector3(x,5.61,z),Vector3(.18,.76,10.75),IRON)
		_box(Vector3(x,5.24,z),Vector3(.35,.088,10.75),"423c39")
	for side in [-1,1]:
		var edge=z+side*3.29
		var curb=StandardMaterial3D.new()
		curb.albedo_color=Color("948675")
		_walk_block(Vector3(14.87,.01,edge),Vector3(37.22,.64,.36),curb,0.)
		for i in 8:
			var x=-3.3+5.19*i
			_box(Vector3(x,2.94,edge),Vector3(.28,5.39,.29),IRON)
			_box(Vector3(x,.65,edge),Vector3(.39,.86,.385),"a29889")
			if i<7:
				_box(Vector3(x+2.595,5.23,edge),Vector3(5.2,.71,.31),"473c36")
				for k in [-1,1]:
					_rod(Vector3(x,.38 if k==1 else 4.91,edge),Vector3(x+5.19,4.91 if k==1 else .38,edge),.068,"74523e")
		var face=14.87+side*18.67
		for i in [-1,0,1]:
			var p=Vector3(face,.19 if side<0 else -.28,z+i*2.04)
			_rod(p,p+Vector3.UP*.98,.079,IRON)
			_ball(p+Vector3.UP*.98,.099,IRON)
		for level in [6.91,7.66]:
			_box(Vector3(face,level,-103.14),Vector3(.09,.083,148.88),IRON)
		for i in 141:
			_box(Vector3(face,7.19,-28.7-1.0634*i),Vector3(.052,.98,.052),IRON)

func _walk_block(at:Vector3,size:Vector3,finish:Material,angle:float):
	var body=StaticBody3D.new()
	body.transform=Transform3D(Basis(Vector3.BACK,angle),at)
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=size
	body.add_child(shape)
	var surface=MeshInstance3D.new()
	surface.mesh=BoxMesh.new()
	surface.mesh.size=size
	surface.material_override=finish
	body.add_child(surface)
	add_child(body)
