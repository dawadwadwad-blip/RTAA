extends "res://tools/richmond_street_details.gd"
## Local +X follows Broad southeast. +Z faces Capitol Square.
const Plan := preload("res://tools/capitol_plan.gd")
const Finish := preload("res://tools/downtown_materials.gd")
const HitchProbe := preload("res://tools/hitch_probe.gd")
const SOFFIT := "paint:#353137"
const CAP := "Virginia State Capitol"
const OLD := "Old City Hall"
const CITY := "Richmond City Hall"
const WHITE := "paint:#f6f4ee"
const IVORY := "paint:#dedbd0"
const ASH := "paint:#a7a39c"
const EDGE := "paint:#cbc7bd"
const DARK := "paint:#383d43"
const GREEN := "paint:#527b74"
const WINDOW := "dark_store_glass"
const SLATE := "turret_slate"
const BRONZE := "paint:#57473e"

func build(sites: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "CivicLandmarks"
	for landmark: String in [CAP, OLD, CITY]:
		if not sites.has(landmark): continue
		var site: Dictionary = sites[landmark]
		var bounds := Rect2(Vector2(site.pts[0][0],site.pts[0][1]),Vector2.ZERO)
		for pt: Array in site.pts:
			bounds = bounds.expand(Vector2(pt[0],pt[1]))
		var center := bounds.get_center()
		var axis := Vector3(0.785,0,0.62).normalized()
		frame = Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),Vector3(center.x,site.y_avg,center.y))
		match landmark:
			CAP: _capitol()
			OLD: root.add_child(preload("res://tools/old_city_hall.gd").new().build(frame))
			CITY: _city_hall()
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	for child in root.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 850.0
	Finish.dress(root,materials,{
		SLATE: Finish.stone("333e4a",Vector2(0.38,0.25),0.011,0.24,0.54),
		WHITE: Finish.stone("e2dfd9",Vector2(2.7,1.55),0,0.042,0.28),
		IVORY: Finish.cut_stone("beb6ab"), ASH: Finish.panels("938c80"),
		EDGE: Finish.panels("b7b1a7"), BRONZE: Finish.panels("544338"),
		WINDOW: Finish.glass("1b2933",0.21), "sash_reflection_low": Finish.glass("2c3a42",0.36)
	})
	return root

func _b(key: String,x: float,y: float,z: float,w: float,h: float,d: float) -> void:
	box(key,Vector3(x,y,z),Vector3(w,h,d))

func _wall(base: Transform3D,side: int,depth: float) -> Transform3D:
	return (base * Transform3D(Basis(Vector3.UP,side*PI/2),Vector3.ZERO)).translated_local(Vector3.BACK*depth)

func _solid(pos: Vector3,size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.transform = frame.translated_local(pos)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	root.add_child(body)

func _gable(x: float,y: float,z: float,r: float,h: float,fill: String,rim: String) -> void:
	var top := Vector3(x,y+h,z)
	face([Vector3(x-r,y,z),Vector3(x+r,y,z),top],fill)
	for s: float in [-1,1]:
		detail_rod(Vector3(x+s*r,y,z),top,rim,0.32)
	_b(rim,x,y,z,2*r+0.22,0.38,0.54)

func _column(x: float,z: float,base: float,h: float) -> void:
	var r := h*0.065
	_b(WHITE,x,base+0.18,z,r*2.65,0.36,r*2.65)
	_shaft(Vector3(x,base+0.45,z),0.25,r*1.24,r,WHITE)
	_shaft(Vector3(x,base+h/2,z),h-0.92,r,r*0.84,WHITE)
	for ring in [[0.38,1.28,0.11],[0.59,1.13,0.14],[0.72,1.04,0.08],[h-0.89,0.92,0.1],[h-0.77,0.98,0.11]]:
		_shaft(Vector3(x,base+ring[0],z),ring[2],r*ring[1],r*ring[1],IVORY)
	_shaft(Vector3(x,base+h-0.48,z),0.32,r*0.86,r*1.22,IVORY)
	_b(WHITE,x,base+h-0.18,z,r*2.8,0.38,r*2.6)
	for s: float in [-1,1]:
		_disc(x+s*r*1.13,base+h-0.39,z+r*1.3,r*0.43,WHITE)
		_disc(x+s*r*1.13,base+h-0.39,z+r*1.32,r*0.21,IVORY)
		var center := Vector3(x+s*r*1.13,base+h-0.39,z+r*1.34)
		var prev := center+Vector3.UP*r*0.36
		for j in range(1,25):
			var a := j*TAU/16
			var pt := center+Vector3(s*sin(a),cos(a),0)*r*(0.36-j*0.013)
			detail_rod(prev,pt,"paint:#9f9686",0.042)
			prev = pt

func _disc(x: float,y: float,z: float,r: float,key: String) -> void:
	var p := Vector3(x,y,z)
	for i in 24:
		face([p,p+Vector3(cos(i*TAU/24),sin(i*TAU/24),0)*r,p+Vector3(cos((i+1)*TAU/24),sin((i+1)*TAU/24),0)*r],key)

func _sash(x: float,y: float,h: float) -> void:
	_b(SOFFIT,x,y,0.06,1.85,h+0.32,0.23)
	for s: float in [-1,1]:
		_b(WHITE,x+s*0.94,y,0.22,0.2,h+0.49,0.51)
		_b(IVORY,x+s*0.83,y,0.35,0.07,h+0.23,0.15)
		_b(IVORY,x+s*0.4,y,0.28,0.042,h,0.04)
	_b(WHITE,x,y-h/2-0.14,0.28,2.19,0.24,0.65)
	_b(IVORY,x,y+h/2+0.1,0.23,2.07,0.22,0.46)
	_b(WINDOW,x,y,0.2,1.52,h,0.12)
	_b(IVORY,x,y,0.27,0.08,h,0.06)
	for i in range(-1,2):
		_b(IVORY,x,y+i*h/4,0.27,1.52,0.07,0.06)
	_b(WHITE,x,y+h/2+0.31,0.32,2.24,0.21,0.65)

func _capitol() -> void:
	var origin := frame
	_solid(Vector3(0,0,22.25),Vector3(27.8,5.4,13.5))
	frame = origin.translated_local(Vector3(0,0.04,34.05)) * Transform3D(Basis(Vector3.RIGHT,atan(0.19/0.43)),Vector3.ZERO)
	_solid(Vector3.ZERO,Vector3(23.8,1.0,11.25))
	frame = origin
	_b(IVORY,0,0,4.5,27.8,5.4,49)
	_b(WHITE,0,9.7,-2,27,14.2,35)
	# Shade the recessed porch wall beneath the 14 m overhang.
	_b("paint:#aaa9a4",0,9.55,15.52,26.95,13.7,0.065)
	_solid(Vector3(0,6,-2),Vector3(27,20,35))
	_b(IVORY,0,17.5,4.5,27.8,2.2,49)
	_b(WHITE,0,18.8,4.5,29,0.56,50)
	_b("paint:#948b7b",0,18.45,4.5,28.54,0.16,49.98)
	_b(WHITE,0,18.18,4.5,28.32,0.16,49.8)
	_b(IVORY,0,16.91,4.5,28.36,0.14,49.78)
	# Recessed coffer panels under the projecting portico ceiling.
	_b("paint:#817b75",0,16.31,22.2,26.5,0.19,12.7)
	for j in range(-2,3):
		for z: float in [17.92,22.34,26.76]:
			_b("paint:#a59f95",j*4.96,16.21,z,4.41,0.14,3.65)
			_b("paint:#8f897e",j*4.96,16.11,z,3.93,0.1,3.19)
	for j in 6: _b(IVORY,(j-2.5)*4.96,16.06,22.2,0.32,0.53,12.88)
	for z: float in [15.86,20.12,24.54,28.96]: _b(IVORY,0,16.05,z,27.5,0.52,0.35)
	_b(WHITE,0,16.62,4.5,28.2,0.32,49.6)
	for side in 4:
		var front := side%2==0
		frame = _wall(origin.translated_local(Vector3(0,0,-2)),side,Plan.HALF_DEPTH if front else Plan.HALF_WIDTH)
		for j in (6 if front else 8):
			var x := (j-(2.5 if front else 3.5))*4.35
			if side != 0: _b(WHITE,x,9.6,0.12,1.48,13.9,0.48)
		if front:
			_b(BRONZE,0,5.23,0.13,2.85,5.1,0.28)
			_b(WHITE,0,8,0.24,3.8,0.47,0.66)
		for slot in Plan.openings(side):
			_sash(slot.x,slot.y+Plan.FLOOR,slot.z)
	for side in [0,2]:
		frame = _wall(origin.translated_local(Vector3(0,0,4.5)),side,24.95)
		_gable(0,19,0,14.55,5.08,IVORY,WHITE)
		for s: float in [-1,1]:
			detail_rod(Vector3(13.55*s,19.12,0.09),Vector3(0,23.77,0.09),WHITE,0.14)
			detail_rod(Vector3(13.03*s,19.12,0.11),Vector3(0,23.55,0.11),"paint:#a39c91",0.069)
		for j in range(-22,23):
			_b(WHITE,j*0.62,18.31,-0.28,0.31,0.38,0.64)
			_b(WHITE,j*0.62,23.52-abs(j)*0.217,0,0.29,0.35,0.33)
	frame = origin
	for s: float in [-1,1]:
		quad(Vector3(14.5*s,19,4.5+24.96*s),Vector3(14.5*s,19,4.5-24.96*s),Vector3(0,24.08,4.5+24.96*s),Vector3(0,24.08,4.5-24.96*s),SLATE)
		for z in [17.5,22.5]: _column(s*12.4,z,2.7,13.92)
		_b(IVORY,s*Plan.LINK,4,-0.1,6,13,16)
		_b(WHITE,s*Plan.LINK,10.57,0,6.3,0.53,16.6)
		frame = origin.translated_local(Vector3(s*Plan.LINK,0,7.9))
		_sash(0,6,3.6)
		frame = origin.translated_local(Vector3(s*Plan.WING,0,0))
		_wing(int(s))
		frame = origin
	for i in 6: _column((i-2.5)*4.96,27.35,2.7,13.92)
	for i in 24:
		_b(IVORY,0,0.4-i*0.095,29.2+i*0.43,23.8,4.6-i*0.19,0.46)
	for s: float in [-1,1]:
		detail_rod(Vector3(s*12.26,3,29),Vector3(s*12.26,-1.3,39.4),WHITE,0.92)
		_b(WHITE,s*0.3,28,s*3.4,0.13,8.5,0.13)
		_b("paint:#233d71",s*0.3-1.53,31,s*3.4,3,1.77,0.07)
		if s<0:
			for j in 7: _b("paint:#ae4042",-1.83,30.22+j*0.26,-3.4,3,0.13,0.09)
			_b("paint:#254272",-0.98,31.4,-3.4,1.38,1,0.1)

func _wing(sign_x:int) -> void:
	var base := frame
	_b(IVORY,0,0,0,18.6,5.3,29)
	_b(WHITE,0,7.4,0,18,10,24.6)
	_solid(Vector3(0,5,0),Vector3(18,15,24.6))
	_b(IVORY,0,12.7,0,18.7,1.4,25.2)
	_b(WHITE,0,13.5,0,19,0.35,25.6)
	_b(SLATE,0,14,0,16,0.65,22)
	for side in 4:
		frame = _wall(base,side,12.3 if side%2==0 else 9)
		for slot in Plan.openings(side,sign_x):
			_sash(slot.x,slot.y+Plan.FLOOR,slot.z)
		if side%2==0:
			for i in 4: _column((i-1.5)*3.86,1.55,2.6,9.58)
			_b(WHITE,0,12.9,1.3,14,1.6,3)
			_gable(0,13.7,2.8,7,2.65,IVORY,WHITE)
			_b(IVORY,0,14.48,-4,11,1.65,12)
	frame = base

# A deep, dark reveal sits behind two stepped orders of dressed stone.
# Schematic podium study. Keep storefront parts in the existing material batches.
func _podium_windows(width: float,front: bool) -> void:
	var pitch := width/16.0
	for j in 16:
		if front and j in [6,7,8,9]: continue
		var x := (j-7.5)*pitch
		var clear := pitch-0.87
		_b("sash_reflection_low",x,2.28,0.26,clear,3.32,0.08)
		_b("aluminum",x,2.28,0.34,0.07,3.32,0.12)
		_b(BRONZE,x,3.16,0.34,clear,0.11,0.14)
		_b(EDGE,x,0.58,0.36,clear,0.16,0.42)
		_b(DARK,x,4.0,0.39,clear,0.16,0.37)
	_b(ASH,0,-0.26,0.24,width,1.27,0.54)
	_b(BRONZE,0,4.77,0.32,width,0.47,0.73)

func _broad_entry() -> void:
	# Front wall datum 51.82 m. Match Broad's cross-block fall at the curb.
	var wall := frame
	frame = wall.rotated_local(Vector3.BACK,-0.014)
	_b(ASH,0,-0.84,7.65,61.5,0.72,15.5)
	_b(BRONZE,0,-3.58,7.65,61.46,4.76,15.46)
	_solid(Vector3(0,-0.84,7.65),Vector3(61.5,0.72,15.5))
	for x: float in [-7.5,7.5]:
		_b(BRONZE,x,-0.47,7.65,0.48,0.026,15.5)
	frame = wall
	_b(WINDOW,0,1.9,0.54,15.36,4.84,0.12)
	for sign_x: float in [-1,1]:
		_b(EDGE,sign_x*7.32,1.97,0.76,0.72,5.18,1.18)
		_b(BRONZE,sign_x*5.27,1.75,0.65,0.13,4.55,0.26)
		_b("sash_reflection_low",sign_x*5.27,0.94,0.63,3.31,2.8,0.05)
	_b(IVORY,0,4.22,1.53,15.65,0.68,3.36)
	_b(BRONZE,0,4.21,3.23,15.66,0.53,0.09)
	lettering("R I C H M O N D     C I T Y     H A L L",4.21,72,0.005,3.29,Color("f8ebcf"))
	_b(SOFFIT,0,3.84,1.69,14.0,0.09,2.9)
	_b("aluminum",0,2.43,0.72,14,0.15,0.24)
	for i in range(-3,4):
		_b("aluminum",i*1.16,1.69,0.74,0.095,4.37,0.24)
		if i==3: continue
		var x := (i+0.5)*1.16
		_b("sash_reflection_low",x,0.95,0.65,1.06,2.8,0.08)
		_b(BRONZE,x,-0.29,0.74,1.08,0.33,0.12)
		var pull := x+(0.37 if i%2!=0 else -0.37)
		_b("aluminum",pull,0.71,0.94,0.046,0.92,0.06)
		for y: float in [0.32,1.10]:
			_b("aluminum",pull,y,0.82,0.045,0.045,0.28)

func _city_hall() -> void:
	_b(BRONZE,0,0,0,61.5,10.8,76)
	_b(ASH,0,5.4,0,62,0.56,76.5)
	_solid(Vector3.ZERO,Vector3(61.5,10.8,76))
	# Recessed openings in the dark podium below the observation tower.
	var plaza := frame
	for i in 4:
		frame = _wall(plaza,i,38 if i%2==0 else 30.75)
		var width := 61.5 if i%2==0 else 76.0
		_b(DARK,0,2.25,0.1,width,3.4,0.25)
		for j in 17:
			_b(BRONZE,(j/16.0-0.5)*width,2.35,0.22,0.87,4.45,0.54)
		_podium_windows(width,i==0)
		if i==0: _broad_entry()
	frame = plaza
	var base := frame.translated_local(Vector3(-1.2,0,1.5))
	frame = base
	_b(DARK,0,10,0,31,12,53.5)
	_b(WINDOW,0,47,0,29.5,65,52.5)
	for level in 16:
		_b(EDGE,0,15+4.15*level,0,33.9,0.52,56.7)
	_b(IVORY,0,82,0,34.6,1.27,57.6)
	_b(ASH,0,85.7,0,19.4,6.6,33)
	for i in range(-2,3):
		_b(DARK,3.58*i,89.28,0,2.66,0.6,25)
		_b(IVORY,3.58*i,89.75,0,0.18,1,24)
	_b(DARK,0,94,0,0.27,11,0.27)
	for side in 4:
		var count := 8 if side%2==0 else 14
		var span := 31.2 if count==8 else 53.8
		frame = _wall(base,side,26.25 if count==8 else 14.75)
		for j in count+1:
			var x := (float(j)/count-0.5)*span
			_b(EDGE,x,46.19,0.48,0.66,62.65,1.45)
			_b(ASH,x,46.19,1.24,0.43,62.65,0.13)
			for side_sign: float in [-1,1]:
				_b(DARK,x+side_sign*0.39,46.19,0.23,0.13,62.65,0.5)
			_b(ASH,x,79.6,0.32,0.64,4.6,1)
			_b(BRONZE,x,10,0.58,1.56,10,1.46)
			if j<count:
				_b("aluminum",x+span/count/2,47,0.06,0.104,65,0.22)
		for i in 15:
			_b(DARK,0,15.64+i*4.15,0.11,span,0.92,0.26)
			_b("aluminum",0,16.15+i*4.15,0.24,span,0.11,0.22)
			_b(SOFFIT,0,18.77+i*4.15,0.24,span,0.23,0.56)
			_b(ASH,0,15.26+i*4.15,1.79,span+2,0.12,0.23)
		_b(WINDOW,0,8.4,0.07,span,5.36,0.36)
		_b(EDGE,0,14.4,0.66,span+1,0.62,1.5)
		if side==0:
			_b(IVORY,0,10.1,4,15,0.66,7)
			for s: float in [-1,1]: _b(ASH,s*6.4,7.8,6.4,0.55,4.6,0.55)
			lettering("RICHMOND   CITY   HALL",12.37,84,0.015,1.55,Color.WHITE)

func _shaft(center: Vector3,height: float,low: float,high: float,key: String) -> void:
	var a := center - Vector3.UP*height/2
	var b := center + Vector3.UP*height/2
	for i in 16:
		var left := Vector3(sin(i*TAU/16),0,cos(i*TAU/16))
		var right := Vector3(sin((i+1)*TAU/16),0,cos((i+1)*TAU/16))
		quad(a+left*low,a+right*low,b+left*high,b+right*high,key)

# The older Shockoe tile includes an independent 7 m Capitol extrusion.
# Filter its indexed faces on each load without changing the imported GLB.
static func connect_square(stream: Node, site: Dictionary) -> void:
	_replace_shell(stream,site,"rva_shockoe_slip_em003_np001",46,57,"Capitol Square")

static func connect_henry(stream: Node, site: Dictionary) -> void:
	_replace_shell(stream,site,"rva_shockoe_slip_em002_np001",43,67,"Patrick Henry")

static func connect_monumental(stream: Node, site: Dictionary) -> void:
	_replace_shell(stream,site,"rva_shockoe_slip_em002_np001",34,58,"Monumental Church")

static func _replace_shell(stream: Node,site: Dictionary,tile: String,low: float,high: float,label: String) -> void:
	var ring := PackedVector2Array()
	for p: Array in site.pts: ring.append(Vector2(p[0],p[1]))
	var outline: PackedVector2Array = Geometry2D.offset_polygon(ring,0.55)[0]
	var patch := func(path: String,layer: Node3D): _clear_shell(path,layer,outline,tile,low,high,label)
	stream.cell_ready.connect(patch)
	for path: String in stream.loaded_paths():
		patch.call(path,stream.resident_layer(path))

static func _clear_shell(path: String,layer: Node3D,outline: PackedVector2Array,tile: String,low: float,high: float,label: String) -> void:
	if not path.ends_with("buildings_"+tile+".scn"): return
	var node := layer.get_node_or_null(tile+"/"+tile) as MeshInstance3D
	if not node: return
	var probe_begin := Time.get_ticks_usec()
	var source := node.mesh
	if source == null or outline.is_empty(): return
	# Precompute the outline AABB and world vertices once. The old pass ran
	# Geometry2D.is_point_in_polygon for every vertex of the merged building
	# cell (each callback independently) even when nothing was inside.
	var outline_min := outline[0]
	var outline_max := outline[0]
	for corner in outline:
		outline_min.x = minf(outline_min.x, corner.x)
		outline_min.y = minf(outline_min.y, corner.y)
		outline_max.x = maxf(outline_max.x, corner.x)
		outline_max.y = maxf(outline_max.y, corner.y)
	var xf := node.global_transform
	var identity_xf := xf.is_equal_approx(Transform3D.IDENTITY)
	var surfaces: Array = []
	var removed := 0
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		if arrays == null or arrays.is_empty(): return
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty(): return
		var inside := PackedByteArray()
		inside.resize(vertices.size())
		var any_inside := false
		for vi in vertices.size():
			var p: Vector3 = vertices[vi] if identity_xf else xf * vertices[vi]
			if p.y >= high or p.y <= low:
				continue
			var xz := Vector2(p.x, p.z)
			if xz.x < outline_min.x or xz.x > outline_max.x or xz.y < outline_min.y or xz.y > outline_max.y:
				continue
			if Geometry2D.is_point_in_polygon(xz, outline):
				inside[vi] = 1
				any_inside = true
		if not any_inside:
			surfaces.append({"arrays": null, "source": i})
			continue
		var keep := PackedInt32Array()
		keep.resize(indices.size())
		var kept_count := 0
		for j in range(0,indices.size(),3):
			if inside[indices[j]] and inside[indices[j+1]] and inside[indices[j+2]]:
				removed += 1
				continue
			keep[kept_count] = indices[j]
			keep[kept_count + 1] = indices[j+1]
			keep[kept_count + 2] = indices[j+2]
			kept_count += 3
		if kept_count == 0: return
		keep.resize(kept_count)
		var out_arrays := arrays.duplicate()
		out_arrays[Mesh.ARRAY_INDEX] = keep
		surfaces.append({"arrays": out_arrays, "source": i})
	if not removed: return
	var mesh := ArrayMesh.new()
	for item: Dictionary in surfaces:
		var s: int = item["source"]
		if item["arrays"] == null:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source.surface_get_arrays(s))
		else:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, item["arrays"])
		mesh.surface_set_material(s, source.surface_get_material(s))
	HitchProbe.mark("civic.clear_shell_build_mesh", probe_begin)
	node.mesh = mesh
	var shape_started := Time.get_ticks_usec()
	for collider: CollisionShape3D in node.find_children("*","CollisionShape3D",true,false):
		if collider.shape is ConcavePolygonShape3D:
			var shape := mesh.create_trimesh_shape()
			shape.backface_collision = collider.shape.backface_collision
			collider.shape = shape
	HitchProbe.mark("civic.clear_shell_shape", shape_started)
	HitchProbe.mark("cb.civic_clear_shell", probe_begin)
	print(label," replaced ",removed," imported triangles")
