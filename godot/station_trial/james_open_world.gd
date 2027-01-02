extends "res://james_river.gd"

# North channel, x = -1450 to -400, at 50 m intervals.
const NORTH = [-206,-204,-200,-246,-214,-184,-148,-108,-38,-4,16,40,82,120,158,194,230,272,302,338,374,412]
const SOUTH = [420,414,180,130,138,136,128,126,132,146,166,192,224,256,288,536,576,614,670,696,732,772]
const DOCKS = [Vector3(-1000,.85,15),Vector3(-1000,.85,128)]
var obstacles: Array[Vector3] = []
var elapsed := 0.0
var marker: Label3D
var marker_want := false
var marker_alpha := 0.0
var guiding := false
var boat_vel := Vector2.ZERO
var water_mat: ShaderMaterial
const WEST_PROFILE = preload("res://belle_profile.gd")
var crossing
var play_park
var habitat: Node3D
var heave := 0.0
var heave_velocity := 0.0
var helm := 0.0
# Natural shoreline landing probes.
const LAND_X_PROBES = [0.0, 1.2, -1.2, 2.4, -2.4, 3.6, -3.6]
const LAND_REACH := 16.0
const LAND_MIN_DRY := 0.22
const LAND_MAX_RISE := 1.8
const LAND_MIN_NORMAL := 0.74
const LAND_STEP_SPAN := 0.75
const LAND_OFFSET_MIN := -8.0
const LAND_OFFSET_MAX := 12.0
const LAND_MASK := 1 | 2 | 4 | 8 | 16 | 32
const LAND_CAPSULE_RADIUS := 0.30
const LAND_CAPSULE_HEIGHT := 1.72
# Kayak hull footprint used to follow the real water edge and solid geometry.
const HULL_RADIUS := 1.02
const HULL_HEIGHT := 1.25
const HULL_CENTER_LIFT := 0.725
const HULL_DRAFT := 0.10
const TERRAIN_MASK := 1
var approach_cache := {}
var approach_step := 0
var _hull_shape: CylinderShape3D
var beached := false
var beach_pos := Vector3.INF
var beach_yaw := 0.0
var beach_land_pos := Vector3.INF
var beach_land_yaw := 0.0
var beach_is_north := true
var landing_cache := {}
var landing_cache_pos := Vector3.INF
var landing_cache_t := 0.0

func _process(delta: float) -> void:
	if not afloat:elapsed += delta
	water_mat.set_shader_parameter("clock",elapsed)
	preload("res://james_water_shader.gd").sync_day_night(water_mat, self)
	var camera := get_viewport().get_camera_3d()
	if camera == null or (DisplayServer.get_name()=="headless" and not render_for_test):return
	var pos := camera.global_position
	var near := pos.x > -3250 and pos.x < -345 and absf(pos.z-clampf(pos.z,bank(NORTH,pos.x),bank(SOUTH,pos.x))) < 245.
	if near and habitat == null:
		habitat = preload("res://river_garden.gd").new()
		add_child(habitat)
		habitat.build(self)
	if habitat:
		habitat.visible=near
		if near:habitat.animate(self,pos,delta)

var render_for_test := false
var launch_yaw := 0.0
var return_pos := Vector3.INF
var return_yaw := 0.0
var boat_shake := 0.0
var _splashes: Array[Dictionary] = []
var _splash_mesh: SphereMesh
var _splash_timer := 0.0

func _ready() -> void:
	set_physics_process(false)
	set_process_unhandled_key_input(false)
	cam.free()
	hud.free()
	rng.seed = 1409
	build_rig()
	ren.hide()
	boat.hide()
	pack.reparent(get_parent().walker,false)
	for i in DOCKS.size(): dock(i)
	bridge(Vector3(-1038,9,-35),Vector3(-1092,9,137),8,16)
	bridge(Vector3(-1120,9,225),Vector3(-1196,10,466),11,16)
	# Short vegetated bars and the longer split in the channel above Mayo.
	for j in 10:
		islet(-1310+j*23,-54+j*10,13)
	islet(-939,114,10)
	islet(-843,167,8)
	islet(-1274,92,7)
	for j in 82:
		var x := rng.randf_range(-1370,-1100)
		var z := rng.randf_range(bank(NORTH,x)+16,bank(SOUTH,x)-16)
		if absf(z-(-54+(x+1310)*.435))<20: continue
		rock(x,z,rng.randf_range(.65,2.6))
	for j in 88:
		var x := rng.randf_range(-1070,-755)
		if absf(x+1000)>9:
			var tree_z=bank(SOUTH,x)+rng.randf_range(12,37)
			if x > -1008 or tree_z<156:tree(Vector3(x,7,tree_z))
	horizon()
	crossing = preload("res://belle_isle.gd").new()
	add_child(crossing)
	crossing.build(self)
	_mayo_walks()
	_rail_span(Vector3(-1107,14.5,-142),Vector3(-1405,14.5,170),19)
	_rail_span(Vector3(-879,13.8,-86),Vector3(-895,13.8,412),23)
	_south_bank()
	play_park=preload("res://mayo_play_park.gd").new()
	add_child(play_park)
	play_park.build(self)
	channel() # All piers and shoals must exist before sampling flow.
	_batch_static_pieces()
	marker = Label3D.new()
	add_child(marker)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = DOCKS[0]+Vector3.UP*4
	marker.modulate.a = 0.0
	marker.outline_modulate.a = 0.0
	marker.hide()

func step_marker_fade(delta: float) -> void:
	if marker == null:
		return
	var target := 1.0 if marker_want else 0.0
	var rate := 8.5 if marker_want else 6.0
	marker_alpha = lerpf(marker_alpha, target, 1.0 - exp(-rate * delta))
	if marker_alpha <= 0.008 and not marker_want:
		marker_alpha = 0.0
		marker.hide()
	else:
		marker.show()
		var c := marker.modulate
		c.a = marker_alpha
		marker.modulate = c
		var oc := marker.outline_modulate
		oc.a = marker_alpha
		marker.outline_modulate = oc

func bank(edge: Array,x: float) -> float:
	if x < -1450.:
		var samples: Array = WEST_PROFILE.NORTH if edge==NORTH else WEST_PROFILE.SOUTH
		return west_sample(samples,x)
	var u := clampf((x+1450)/50,0,edge.size()-.001-1)
	return lerpf(edge[int(u)],edge[int(u)+1],u-int(u))

func west_sample(samples:Array,x:float) -> float:
	var u:=clampf((-1450.-x)/50.,0.,samples.size()-1.001)
	return lerpf(samples[int(u)],samples[int(u)+1],u-int(u))

func level(x: float) -> float:
	if x < -1450.:return west_sample(WEST_PROFILE.LEVEL,x)
	return .85+2.65*smoothstep(1090,1440,-x)

func channel() -> void:
	# Indexed sheets. Fine spacing across the navigable channel, coarse beyond it.
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var currents := PackedVector2Array()
	var flow_attrs := PackedColorArray()
	var idx := PackedInt32Array()
	var other := [420,414,418,422,432,452,452,454,456,460,466,480,486,492,510,536,576,614,670,696,732,772]
	const STEPS = 128
	const STRIDE = STEPS + 2
	for column in 2001:
		var x := -3250.+column*1.5
		var north := bank(NORTH,x)-7.
		var south := bank(SOUTH,x)+7.
		var width_m := maxf(south - north, 55.0)
		var shift := maxf(0,x+400)*.72
		var tangent := channel_tangent(x)
		var nearby_bars: Array[Vector3] = []
		for bar in obstacles:
			if absf(x-bar.x)<maxf(1.,bar.z)*4.5+8.:nearby_bars.append(bar)
		var rate := .85+whitewater(x)*1.95
		var drop_slope := clampf(absf(level(x + 8.0) - level(x - 8.0)) / 0.22, 0.0, 1.0)
		var narrow := clampf(185.0 / width_m, 0.30, 1.0)
		for row in STRIDE:
			var f := minf(1.,float(row)/STEPS)
			var z := lerpf(north,south,f) if row<=STEPS else (550. if x < -1450. else bank(other,x)+7.)
			var at := vertices.size()
			var vz := z + shift
			vertices.append(Vector3(x,level(x),vz))
			var prof := flow_profile(vz,north+7.,south-7.)
			var base := rate*prof
			var current := tangent*base
			var rock_prox := 0.0
			var eddy_val := 0.0
			var normal_t := Vector2(-tangent.y, tangent.x)
			for bar in nearby_bars:
				if absf(vz-bar.y)<maxf(1.,bar.z)*4.5+8.:
					current+=bar_delta(Vector2(x,vz),bar,tangent,base)
					var rel := Vector2(x - bar.x, vz - bar.y)
					var rad := maxf(bar.z, 1.0)
					var dist := rel.length()
					if dist < rad * 3.8 + 5.5:
						rock_prox += 1.0 - smoothstep(rad * 0.75, rad * 3.4 + 4.5, dist)
					var u_b := rel.dot(tangent)
					var v_b := absf(rel.dot(normal_t))
					if u_b > -rad * 0.2 and u_b < rad * 4.4 + 6.5 and v_b < rad * 1.65 + 2.2:
						var wake_l := smoothstep(-rad * 0.1, rad * 0.85, u_b) * (1.0 - smoothstep(rad * 1.2, rad * 4.4 + 6.5, u_b))
						var wake_w := 1.0 - smoothstep(rad * 0.35, rad * 1.55 + 1.8, v_b)
						eddy_val = maxf(eddy_val, wake_l * wake_w)
			var chute := clampf(rock_prox * (0.65 + 0.55 * drop_slope + 0.45 * narrow), 0.0, 1.0)
			var accel := clampf(narrow * prof * (0.75 + 0.5 * drop_slope), 0.0, 1.0)
			currents.append(current)
			flow_attrs.append(Color(drop_slope, chute, eddy_val, accel))
			uv.append(Vector2(x*.01,f if row<=STEPS else 2.0))
			if row and column:
				idx.append(at-STRIDE-1)
				idx.append(at-1)
				idx.append(at-STRIDE)
				idx.append(at-STRIDE)
				idx.append(at-1)
				idx.append(at)
	# Extend the river seamlessly around the east bend into the downtown / Rocketts channel
	# (from x=-250, z=513..887, y=0.85m to x=247..413, z=990, y=0.64m).
	const BRIDGE_COLS = 80
	var n_p0 := Vector2(-250.0, bank(NORTH, -250.0) - 7.0 + maxf(0.0, -250.0 + 400.0) * 0.72)
	var n_p1 := Vector2(40.0, 565.0)
	var n_p2 := Vector2(413.0, 720.0)
	var n_p3 := Vector2(413.0, 990.0)
	var s_p0 := Vector2(-250.0, bank(SOUTH, -250.0) + 7.0 + maxf(0.0, -250.0 + 400.0) * 0.72)
	var s_p1 := Vector2(-40.0, 915.0)
	var s_p2 := Vector2(247.0, 935.0)
	var s_p3 := Vector2(247.0, 990.0)
	for b_step in range(1, BRIDGE_COLS + 1):
		var t := float(b_step) / float(BRIDGE_COLS)
		var omt := 1.0 - t
		var left_pt: Vector2 = omt*omt*omt*n_p0 + 3.0*omt*omt*t*n_p1 + 3.0*omt*t*t*n_p2 + t*t*t*n_p3
		var right_pt: Vector2 = omt*omt*omt*s_p0 + 3.0*omt*omt*t*s_p1 + 3.0*omt*t*t*s_p2 + t*t*t*s_p3
		var mid_pt := (left_pt + right_pt) * 0.5
		var t2 := minf(1.0, t + 0.01)
		var omt2 := 1.0 - t2
		var left_pt2: Vector2 = omt2*omt2*omt2*n_p0 + 3.0*omt2*omt2*t2*n_p1 + 3.0*omt2*t2*t2*n_p2 + t2*t2*t2*n_p3
		var right_pt2: Vector2 = omt2*omt2*omt2*s_p0 + 3.0*omt2*omt2*t2*s_p1 + 3.0*omt2*t2*t2*s_p2 + t2*t2*t2*s_p3
		var tan_vec := ((left_pt2 + right_pt2) * 0.5 - mid_pt).normalized()
		if tan_vec.length_squared() < 0.001:
			tan_vec = Vector2(0.0, 1.0)
		var y_bend := lerpf(0.85, 0.64, smoothstep(0.0, 1.0, t))
		var rate_bend := lerpf(0.85, 0.52, t)
		for row in STRIDE:
			var f := minf(1.0, float(row) / STEPS)
			var pt := left_pt.lerp(right_pt, f)
			var at := vertices.size()
			vertices.append(Vector3(pt.x, y_bend, pt.y))
			var edge_f := minf(f, 1.0 - f) * 2.0
			var prof := 0.35 + 0.65 * sqrt(clampf(edge_f, 0.0, 1.0))
			currents.append(tan_vec * (rate_bend * prof))
			flow_attrs.append(Color(0.0, 0.0, 0.0, lerpf(0.38, 0.22, t) * prof))
			uv.append(Vector2((pt.x + pt.y) * 0.005, f if row <= STEPS else 2.0))
			if row:
				idx.append(at-STRIDE-1)
				idx.append(at-1)
				idx.append(at-STRIDE)
				idx.append(at-STRIDE)
				idx.append(at-1)
				idx.append(at)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_TEX_UV2]=currents
	arrays[Mesh.ARRAY_COLOR]=flow_attrs
	arrays[Mesh.ARRAY_INDEX]=idx
	var water := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	water.mesh=mesh
	water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.extra_cull_margin=1.
	add_child(water)
	var bed=MeshInstance3D.new()
	bed.name="JamesSandAndGravel"
	var sediment=ShaderMaterial.new()
	sediment.shader=Shader.new()
	sediment.shader.code=preload("res://james_sand.gd").SOURCE
	bed.material_override=sediment
	bed.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bed.mesh=mesh
	bed.extra_cull_margin=4.
	add_child(bed)
	water_mat = preload("res://james_water_shader.gd").create_material({
		"boat_pos": Vector3(-1000.0, 0.0, 15.0),
		"use_flow_attrs": true,
	})
	water.material_override = water_mat

func solid(obj: MeshInstance3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 8
	add_child(body)
	body.transform = Transform3D(obj.basis.orthonormalized(),obj.position)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = obj.scale
	body.add_child(shape)

func dock(i: int) -> void:
	var sign_z := -1 if i==0 else 1
	var tip: Vector3 = DOCKS[i]
	var base := Vector3(tip.x,8.67 if i==0 else 8.45,tip.z+sign_z*24)
	solid(piece(self,base+Vector3(0,-.13,sign_z*5.22),Vector3(3.6,.26,11.8),"986744"))
	var end := tip+Vector3(0,.42,sign_z*3)
	var ramp := piece(self,(base+end)*.5-Vector3.UP*.13,Vector3(3.6,.26,end.distance_to(base)+.06),"986744")
	ramp.rotation.x = -sign_z*atan2(base.y-end.y,21)
	solid(ramp)
	solid(piece(self,tip+Vector3(0,.27,sign_z*1.4),Vector3(4,.3,3.6),"b48051"))
	for s in [-1,1]:
		for j in 9:
			var pos := end.lerp(base,j/8.)+Vector3(s*1.69,0,0)
			piece(self,pos,Vector3(.14,2.15,.14),"564335")
		var rail := piece(self,ramp.position+Vector3(s*1.69,1.16,0),Vector3(.15,.13,ramp.scale.z),"684637")
		rail.rotation.x = ramp.rotation.x
		solid(rail)
	piece(self,tip+Vector3(1.8,2,0),Vector3(.1,4,.1),"59382a")
	piece(self,tip+Vector3(2.5,3.6,0),Vector3(1.5,.78,.08),"ff7018")

func bridge(a: Vector3,b: Vector3,count: int,width: float) -> void:
	var length := a.distance_to(b)
	var axis := (b-a).normalized()
	var right := Vector3(axis.z,0,-axis.x).normalized()
	var angle := atan2(axis.x,axis.z)
	var deck := piece(self,(a+b)*.5-Vector3.UP*.57,Vector3(width,1.14,length),"928575")
	deck.rotation.y = angle
	deck.rotation.x = -asin(axis.y)
	solid(deck)
	for s in [-1,1]:

		piece(self,(a+b)*.5+right*s*(width/2-.6)-Vector3.UP*1.23,Vector3(.62,.6,length),"564737").rotation = deck.rotation
	for j in range(1,count):
		var at := a.lerp(b,float(j)/count)
		piece(self,at-Vector3.UP*5.7,Vector3(width-1,9,2.7),"8e8172").rotation.y = angle
		piece(self,at-Vector3.UP*1.65,Vector3(width,1.2,4),"ae9e89").rotation.y = angle
		for k in range(-6,7,2):
			var p := at+right*k
			obstacles.append(Vector3(p.x,p.z,2.2))

func tree(at: Vector3) -> void:
	var h := rng.randf_range(4,11)
	piece(self,at+Vector3.UP*(h*.19),Vector3(.37,h*.82,.38),"604735")
	for j in 3:
		var crown := at+Vector3(rng.randf_range(-2,2),h*.65+j*.52,rng.randf_range(-2,2))
		piece(self,crown,Vector3(5,h*.61,5),["485d2e","718333","9e992e","c9892c","567339"][rng.randi_range(0,4)],8)

func rock(x: float,z: float,r: float) -> void:
	var pos := Vector3(x,level(x),z)
	var stone := piece(self,pos,Vector3(r*2,r*.88,r*1.6),["70685e","8a847a","9c886e"][rng.randi_range(0,2)],7)
	stone.rotation = Vector3(.18,rng.randf_range(-1,1),.14)
	obstacles.append(Vector3(x,z,r))
	piece(self,pos+Vector3(r*.75,.05,0),Vector3(r*2,.14,r*1.6),"ceded5",9)

func islet(x: float,z: float,r: float) -> void:
	var at := Vector3(x,level(x),z)
	piece(self,at,Vector3(r*2,4,r*2),"887646",14)
	obstacles.append(Vector3(x,z,r))
	for j in 12:
		var a := j*TAU/12
		rock(x+cos(a)*r,z+sin(a)*r,rng.randf_range(.65,1.6))
		tree(at+Vector3(cos(a)*r*.64,1.45,sin(a)*r*.64))

func horizon() -> void:
	# Distant silhouettes outside the western edge of the detailed pilot.
	for j in 50:
		var at := Vector3(-3410-j*6,0,-470+j*19)
		piece(self,at,Vector3(230,rng.randf_range(27,58),85),"405936",10)
	for j in 13:
		var at := Vector3(-1460-j*33,0,-458+rng.randf_range(-55,30))
		var h := rng.randf_range(45,105)
		if j==4 or j==6: h = 130
		var tint: String = ["95543e","4a7083","bea684","664841"][j%4]
		piece(self,at+Vector3.UP*h*.5,Vector3(32,h,39),tint)
		for k in range(24,int(h),4):
			piece(self,at+Vector3.UP*k,Vector3(32.2,2.3,39.2),"344c58")
		for k in range(-15,16,5):
			piece(self,at+Vector3(k,h*.5,19.65),Vector3(1.1,h,.65),tint)
		piece(self,at+Vector3.UP*(h+2),Vector3(25,6,30),"887d71")
	for j in 130:
		var x := rng.randf_range(-1350,-600)
		if absf(x+1000)<15 or absf(x+1040)<13: continue
		var z := bank(NORTH,x)
		var pos := Vector3(x,level(x)+.5,z+3)
		piece(self,pos,Vector3(14,4,10),"636339",9)
		tree(pos)
	for j in 110:
		var x := rng.randf_range(-1250,-1090)
		var z := -13+(x+1200)*.35+rng.randf_range(-6,23)
		tree(Vector3(x,4.2,z))
	for j in 48:
		var x := rng.randf_range(-1350,-1080)
		var z := rng.randf_range(42,118)
		rock(x,z,rng.randf_range(1.1,3.2))

func landing(i: int) -> Vector3:
	return DOCKS[i]

func nearby() -> int:
	for i in DOCKS.size():
		if boat.position.distance_to(DOCKS[i])<6: return i
	return -1

func shore_info(pos: Vector3) -> Dictionary:
	if pos.x < -3030.0 or pos.x > -540.0:
		return {"valid": false}
	var z_n := bank(NORTH, pos.x)
	var z_s := bank(SOUTH, pos.x)
	var water_y := level(pos.x)
	var d_n := absf(pos.z - z_n)
	var d_s := absf(pos.z - z_s)
	var inside_water := pos.z >= z_n and pos.z <= z_s
	if not inside_water and minf(d_n, d_s) > 18.0:
		return {"valid": false}
	if pos.x < -1450. and (pos.y-water_y>4. or (not afloat and minf(d_n,d_s)>16.)):
		return {"valid":false}
	if absf(pos.y - water_y) > 12.0:
		return {"valid": false}
	var is_north := d_n <= d_s
	var bank_z := z_n if is_north else z_s
	var water_z := clampf(z_n + 10.5 if is_north else z_s - 10.5, z_n + 10.0, z_s - 10.0)
	var land_z := z_n - 2.0 if is_north else z_s + 2.0
	return {
		"valid": true,
		"is_north": is_north,
		"launch_pos": Vector3(pos.x, water_y, water_z),
		"launch_yaw": 0.0 if is_north else PI,
		"land_pos": Vector3(pos.x, maxf(pos.y, water_y + 0.5), land_z if inside_water else pos.z),
		"land_yaw": PI if is_north else 0.0,
		"bank_dist": absf(pos.z - bank_z),
	}


func near_any_shore(pos: Vector3) -> bool:
	if nearby() >= 0:
		return true
	var z_n := bank(NORTH, pos.x)
	var z_s := bank(SOUTH, pos.x)
	return pos.z <= z_n + 18.0 or pos.z >= z_s - 18.0


func _shore_ground_ray(space: PhysicsDirectSpaceState3D, x: float, z: float, water_y: float, mask: int) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(Vector3(x, water_y + 30.0, z), Vector3(x, water_y - 2.5, z), mask)
	return space.intersect_ray(ray)


func _hull_blocked(space: PhysicsDirectSpaceState3D, x: float, z: float, water_y: float) -> bool:
	if _hull_shape == null:
		_hull_shape = CylinderShape3D.new()
		_hull_shape.radius = HULL_RADIUS
		_hull_shape.height = HULL_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _hull_shape
	query.collision_mask = LAND_MASK
	query.transform = Transform3D(Basis.IDENTITY, Vector3(x, water_y + HULL_CENTER_LIFT, z))
	return not space.intersect_shape(query, 1).is_empty()


func _terrain_blocked(space: PhysicsDirectSpaceState3D, x: float, z: float, water_y: float) -> bool:
	var hit := _shore_ground_ray(space, x, z, water_y, TERRAIN_MASK)
	if hit.is_empty():
		return false
	return hit.position.y > water_y - HULL_DRAFT


func _approach_blocked(space: PhysicsDirectSpaceState3D, x: float, z: float, water_y: float) -> bool:
	return _terrain_blocked(space, x, z, water_y) or _hull_blocked(space, x, z, water_y)


func _side_approach(space: PhysicsDirectSpaceState3D, x: float, water_y: float, mid_z: float, bank_z: float, inland_sign: float) -> float:
	var far: float = bank_z + inland_sign * 45.0
	if not _terrain_blocked(space, x, far, water_y):
		return NAN
	# Start in adjacent open water and move riverward if a bar sits there.
	var start: float = bank_z - inland_sign * 30.0
	var toward_river: float = -inland_sign
	var clear_start := false
	for i in 140:
		if not _terrain_blocked(space, x, start, water_y):
			clear_start = true
			break
		start += toward_river * 2.0
	if not clear_start:
		return NAN
	# Scan from open water toward the bank and stop at the first collision.
	var max_dist := absf(far - start)
	var prev := start
	var dist := 1.0
	while dist <= max_dist + 0.001:
		var probe: float = start + inland_sign * dist
		if _terrain_blocked(space, x, probe, water_y):
			var lo := prev
			var hi := probe
			for i in 6:
				var mid := (lo + hi) * 0.5
				if _terrain_blocked(space, x, mid, water_y):
					hi = mid
				else:
					lo = mid
			var limit := lo - inland_sign * HULL_RADIUS
			for i in 60:
				if not _hull_blocked(space, x, limit, water_y):
					break
				limit -= inland_sign * 0.15
			return limit
		prev = probe
		dist += 1.0
	return NAN


## Farthest collision-free hull position at this x for each bank.
## NAN means no loaded shore collision on that side, so the caller keeps the
## old 10 m channel guard until the streamed terrain arrives.
func shore_limits_at(x: float) -> Dictionary:
	var key := roundi(x * 2.0)
	var cached: Dictionary = approach_cache.get(key, {})
	if not cached.is_empty():
		var ttl := 90 if bool(cached.get("terrain", false)) else 8
		if approach_step - int(cached.get("step", -1000)) < ttl:
			return cached
	var result := {"north": NAN, "south": NAN, "terrain": false, "step": approach_step}
	if is_inside_tree() and get_world_3d() != null:
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		if space != null:
			var water_y := level(x)
			var north_bank := bank(NORTH, x)
			var south_bank := bank(SOUTH, x)
			var mid_z := (north_bank + south_bank) * 0.5
			result.north = _side_approach(space, x, water_y, mid_z, north_bank, -1.0)
			result.south = _side_approach(space, x, water_y, mid_z, south_bank, 1.0)
			result.terrain = not is_nan(float(result.north)) or not is_nan(float(result.south))
	if approach_cache.size() > 4096:
		approach_cache.clear()
	approach_cache[key] = result
	return result


func _landing_obstacle_at(x: float, z: float) -> bool:
	for bar: Vector3 in obstacles:
		if Vector2(x - bar.x, z - bar.y).length() < bar.z + 0.65:
			return true
	return false


func _landing_patch_ok(space: PhysicsDirectSpaceState3D, x: float, z: float, water_y: float, mask: int, center_y: float) -> bool:
	for offset: Vector2 in [Vector2(0.8, 0.0), Vector2(-0.8, 0.0), Vector2(0.0, 0.8), Vector2(0.0, -0.8)]:
		var px := x + offset.x
		var pz := z + offset.y
		var hit := _shore_ground_ray(space, px, pz, water_y, mask)
		if hit.is_empty():
			return false
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		if p.y < water_y + LAND_MIN_DRY or n.y < LAND_MIN_NORMAL or absf(p.y - center_y) > 0.6:
			return false
		if _landing_obstacle_at(px, pz):
			return false
	return true


func landing_assessment(d: Node, pos: Vector3) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return {"possible": false, "reason": "Shore is not ready"}
	if pos.x < -3030.0 or pos.x > -540.0:
		return {"possible": false, "reason": "Outside the river route"}
	var water_y := level(pos.x)
	var zn := bank(NORTH, pos.x)
	var zs := bank(SOUTH, pos.x)
	var side_north := absf(pos.z - zn) <= absf(pos.z - zs)
	var inland := -1.0 if side_north else 1.0
	var mask: int = LAND_MASK
	var exclude: Array = []
	var probe_capsule := CapsuleShape3D.new()
	probe_capsule.radius = LAND_CAPSULE_RADIUS
	probe_capsule.height = LAND_CAPSULE_HEIGHT
	var capsule: CapsuleShape3D = probe_capsule
	if d != null:
		var dw = d.get("walker")
		if dw is CollisionObject3D:
			exclude.append((dw as CollisionObject3D).get_rid())
			var shape = (dw as Node).get("capsule")
			if shape is CapsuleShape3D:
				capsule = shape
		var db = d.get("body")
		if db is CollisionObject3D:
			exclude.append((db as CollisionObject3D).get_rid())
	var candidates: Array = []
	var boat_offsets: Array = []
	var reach_off := 0.0
	while reach_off <= LAND_REACH + 0.001:
		boat_offsets.append(reach_off)
		reach_off += LAND_STEP_SPAN
	for xo: float in LAND_X_PROBES:
		var cx := pos.x + xo
		if cx < -3030.0 or cx > -540.0:
			continue
		var bz := bank(NORTH if side_north else SOUTH, cx)
		var off := LAND_OFFSET_MIN
		while off <= LAND_OFFSET_MAX + 0.001:
			var cz: float = bz + inland * off
			var horiz := Vector2(cx - pos.x, cz - pos.z).length()
			if horiz <= LAND_REACH:
				candidates.append([horiz, cx, cz, mask])
			off += LAND_STEP_SPAN
		# Boat-relative probes reach dry ground when the collision shoreline
		# differs from the modeled bank line, for example on wide shelves.
		for reach: float in boat_offsets:
			var cz2: float = pos.z + inland * reach
			var horiz2 := Vector2(cx - pos.x, cz2 - pos.z).length()
			if horiz2 <= LAND_REACH:
				candidates.append([horiz2, cx, cz2, TERRAIN_MASK])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var flags := {"ground": false, "dry": false, "slope": false, "height": false, "obstacle": false, "blocked": false, "approach": false}
	for cand: Array in candidates:
		var cx: float = cand[1]
		var cz: float = cand[2]
		var cand_mask: int = cand[3]
		var hit := _shore_ground_ray(space, cx, cz, water_y, cand_mask)
		if hit.is_empty():
			continue
		flags.ground = true
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		if p.y < water_y + LAND_MIN_DRY:
			continue
		flags.dry = true
		if n.y < LAND_MIN_NORMAL:
			flags.slope = true
			continue
		if p.y - water_y > LAND_MAX_RISE:
			flags.height = true
			continue
		if _landing_obstacle_at(cx, cz):
			flags.obstacle = true
			continue
		if not _landing_patch_ok(space, cx, cz, water_y, cand_mask, p.y):
			flags.blocked = true
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = capsule
		query.collision_mask = mask
		query.exclude = exclude
		query.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * (0.06 + capsule.height * 0.5))
		if not space.intersect_shape(query, 1).is_empty():
			flags.blocked = true
			continue
		var eye_from := pos + Vector3.UP * 1.15
		var eye_to := p + Vector3.UP * 0.95
		var sight := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye_from, eye_to, mask, exclude))
		if not sight.is_empty() and sight.position.distance_to(eye_from) < eye_from.distance_to(eye_to) - 0.35:
			flags.approach = true
			continue
		return {
			"possible": true,
			"reason": "",
			"land_pos": p + Vector3.UP * 0.05,
			"land_yaw": PI if side_north else 0.0,
			"is_north": side_north,
			"water_y": water_y,
			"bank_dist": absf(cz - (zn if side_north else zs)),
			"distance": cand[0],
			"land_height": p.y - water_y,
			"normal_y": n.y,
		}
	var reason := "No walkable ground at shore"
	if flags.approach:
		reason = "Cliff or pier blocks the bank"
	elif flags.blocked:
		reason = "Shore is blocked"
	elif flags.obstacle:
		reason = "Rocks or pier in the way"
	elif flags.slope:
		reason = "Bank too steep"
	elif flags.height:
		reason = "Bank too high"
	elif flags.ground and not flags.dry:
		reason = "No dry ground at water's edge"
	return {"possible": false, "reason": reason, "is_north": side_north}


func land_on_shore(d: Node, landing: Dictionary) -> void:
	beach_pos = boat.position
	beach_pos.y = level(beach_pos.x) + 0.06
	beach_yaw = yaw
	beach_land_pos = landing.land_pos
	beach_land_yaw = float(landing.land_yaw)
	beach_is_north = bool(landing.is_north)
	beached = true
	afloat = false
	inflation = 0
	speed = 0
	boat_vel = Vector2.ZERO
	heave = 0.0
	heave_velocity = 0.0
	helm = 0.0
	landing_cache = {}
	landing_cache_pos = Vector3.INF
	if water_mat != null:
		water_mat.set_shader_parameter("boat_speed", 0.0)
	boat.position = beach_pos
	boat.rotation = Vector3(0, beach_yaw, 0)
	boat.scale = Vector3.ONE
	boat.show()
	ren.hide()
	pack.show()
	stop = 0 if beach_is_north else 1
	return_pos = beach_land_pos
	return_yaw = beach_land_yaw
	d.walk_yaw = beach_land_yaw
	d.walker.step_out(beach_land_pos, d.walk_yaw)
	d.walker.animation.get_parent().show()
	d.camera.fov = 67.0
	d.survey_stream.set_focus(d.walker.position)
	d.update_walk_camera()
	d.update_hud()


func resume_beached(d: Node) -> void:
	beached = false
	landing_cache = {}
	landing_cache_pos = Vector3.INF
	var pos := beach_pos
	var yaw_saved := beach_yaw
	inflation = 0
	boat_vel = Vector2.ZERO
	heave = 0.0
	heave_velocity = 0.0
	helm = 0.0
	super.launch()
	boat.position = pos
	yaw = yaw_saved
	boat.rotation = Vector3(0, yaw, 0)
	boat.scale = Vector3.ONE
	boat.show()
	ren.show()
	pack.show()
	d.walker.animation.get_parent().hide()
	d.camera.fov = 67.0


func _ground_land_pos(d: Node, target: Vector3, is_north := true) -> Vector3:
	var inland_z := -1.0 if is_north else 1.0
	var water_y := level(target.x)
	if target.x < -1450.:
		target.y=water_y+.5
	if d.get_world_3d() != null:
		var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
		for step_m: float in [0.0, 2.5, 5.0]:
			var probe := target + Vector3(0.0, 0.0, inland_z * step_m)
			var ray := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 10.0, probe - Vector3.UP * 6.0, d.WALK_MASK)
			var hit: Dictionary = space.intersect_ray(ray)
			if not hit.is_empty() and hit.normal.y >= 0.72 and hit.position.y >= water_y + 0.15:
				return hit.position + Vector3.UP * 0.06
	return Vector3(target.x, water_y + 0.55, target.z)


func leave_water(d: Node, i: int, custom_pos := Vector3.INF, custom_yaw := 0.0, is_north := true) -> void:
	beached = false
	landing_cache = {}
	landing_cache_pos = Vector3.INF
	afloat = false
	inflation = 0
	speed = 0
	boat_vel = Vector2.ZERO
	heave = 0.0
	heave_velocity = 0.0
	helm = 0.0
	if water_mat != null:
		water_mat.set_shader_parameter("boat_speed", 0.0)
	boat.hide()
	ren.hide()
	pack.show()
	if custom_pos.is_finite():
		d.walk_yaw = custom_yaw
		d.walker.step_out(_ground_land_pos(d, custom_pos, is_north), d.walk_yaw)
	else:
		d.walk_yaw = PI if i==0 else 0.0
		d.walker.step_out(DOCKS[i]+Vector3(0,.47,-1 if i==0 else 1),d.walk_yaw)
	d.walker.animation.get_parent().show()
	d.camera.fov = 67.0
	d.survey_stream.set_focus(d.walker.position)
	d.update_walk_camera()
	d.update_hud()

func guide_marker(at:Vector3):
	var offset:Vector3=DOCKS[0]+Vector3.UP*4.-at
	marker_want=true
	marker.position=at+offset.limit_length(180.)
	marker.pixel_size=clampf(minf(offset.length(),180.)*.0008,.006,.145)
	marker.text="JAMES RIVER   /   North launch   %d m"%offset.length()

func travel(d: Node,dt: float) -> bool:
	var pressed := Input.is_action_just_pressed("kayak")
	if not afloat and inflation==0:
		if beached:
			var near_beach := Vector2(d.walker.position.x - beach_land_pos.x, d.walker.position.z - beach_land_pos.z).length() < 3.2
			if near_beach:
				guiding = false
				marker_want = true
				marker.position = boat.position + Vector3.UP * 2.0
				marker.pixel_size = 0.008
				marker.text = "◆  K  REBOARD KAYAK"
				d.show_interaction("K  Reboard kayak · James River")
				if pressed:
					marker_want = false
					resume_beached(d)
					return true
				return false
			# Away from the beached kayak: keep it marked and recoverable.
			guiding = false
			marker_want = true
			marker.position = boat.position + Vector3.UP * 2.0
			marker.pixel_size = 0.008
			marker.text = "◆  KAYAK BEACHED  ·  %d m" % roundi(Vector2(d.walker.position.x - boat.position.x, d.walker.position.z - boat.position.z).length())
			return false
		var near := -1
		for i in DOCKS.size():
			if d.walker.position.distance_to(DOCKS[i])<4: near = i
		var shore := {} if near >= 0 else shore_info(d.walker.position)
		if near < 0 and not shore.get("valid", false):
			if pressed: guiding = not guiding
			marker_want = guiding or d.walker.position.distance_to(DOCKS[0])<120
			if marker_want:
				guide_marker(d.walker.position)
			return false
		guiding = false
		var launch_at: Vector3 = (DOCKS[near] + Vector3(0, 0, 3 if near == 0 else -3)) if near >= 0 else shore.launch_pos
		marker_want = true
		marker.position = launch_at + Vector3.UP * 2.2
		marker.pixel_size = 0.008
		marker.text = "◆  K  LAUNCH KAYAK"
		d.show_interaction("K  Unpack kayak from satchel · James River")
		if not pressed: return false
		marker_want = false
		beached = false
		inflation = .01
		if near >= 0:
			stop = near
			boat.position = launch_at
			launch_yaw = 0 if stop==0 else PI
			return_pos = Vector3.INF
			return_yaw = PI if stop==0 else 0.0
		else:
			stop = 0 if shore.is_north else 1
			boat.position = shore.launch_pos
			launch_yaw = float(shore.launch_yaw)
			return_pos = shore.land_pos
			return_yaw = float(shore.land_yaw)
		yaw = launch_yaw
		boat.rotation.y = yaw
		boat.scale = Vector3.ONE*.05
		pack.show()
		boat.show()
	if Input.is_action_just_pressed("retry"):
		leave_water(d, stop, return_pos, return_yaw, stop == 0)
		return true
	if not afloat:
		inflation = minf(1,inflation+dt*.7)
		boat.scale = Vector3.ONE*maxf(.05,smoothstep(0,1,inflation))
		d.status.text = "Inflating kayak…"
		if inflation<1: return true
		var pos := boat.position
		super.launch()
		boat.position = pos
		yaw = launch_yaw
		ren.show()
		d.walker.animation.get_parent().hide()
	elif pressed:
		var dock_i := nearby()
		if dock_i >= 0:
			leave_water(d, dock_i)
		elif near_any_shore(boat.position):
			var landing := landing_assessment(d, boat.position)
			landing_cache = landing
			landing_cache_pos = boat.position
			landing_cache_t = 0.15
			if landing.get("possible", false):
				land_on_shore(d, landing)
			else:
				d.show_interaction("Cannot land here · %s" % str(landing.get("reason", "Shore is blocked")))
		else:
			d.show_interaction("Cannot land here · no shore within reach")
		return true
	advance(dt,Input.get_axis("brake","gas"),Input.get_axis("right","left"))
	d.walker.position = boat.position
	d.survey_stream.set_focus(boat.position)
	d.camera.position = boat.position-boat.basis.z*4.8+Vector3.UP*2.48
	if boat_shake > 0.001:
		var mag := boat_shake * boat_shake * 0.34
		d.camera.position += Vector3(sin(elapsed * 55.0) * mag, cos(elapsed * 69.0) * mag * 0.7, sin(elapsed * 43.0) * mag * 0.45)
		boat_shake = maxf(0.0, boat_shake - dt * 2.2)
	d.camera.look_at(boat.position+Vector3.UP*.58+boat.basis.z*1.2)
	d.location_label.text = "JAMES RIVER   /   BELLE ISLE" if boat.position.x < -2320 else ("JAMES RIVER   /   MANCHESTER" if boat.position.x < -1450 else "JAMES RIVER   /   MAYO ISLAND")
	d.speedometer.text = "Kayak  ·  %.1f m/s" % absf(speed)
	d.controls.text = "W / S  Paddle    A / D  Steer    K  Land on shore    R  Return to launch"
	var dock_near := nearby() >= 0
	var shore_near := near_any_shore(boat.position)
	if dock_near:
		d.status.text = "K  Land at dock"
	elif shore_near:
		landing_cache_t -= dt
		if landing_cache.is_empty() or landing_cache_pos.distance_to(boat.position) > 0.6 or landing_cache_t <= 0.0:
			landing_cache = landing_assessment(d, boat.position)
			landing_cache_pos = boat.position
			landing_cache_t = 0.15
		if landing_cache.get("possible", false):
			d.status.text = "K  Land on shore"
		else:
			d.status.text = "No landing · %s" % str(landing_cache.get("reason", "Shore is blocked"))
	else:
		d.status.text = "Rapids" if boat.position.x < -1100 else "East · downstream    West · upstream"
	if boat.position.x<=-3029 or boat.position.x>=-541: d.status.text = "End of river route · Turn around"
	return true

func wave_height(x: float, z: float, t: float, fast: float) -> float:
	var s1 := sin(x * 0.28 + z * 0.14 - t * (2.18))
	var s2 := cos(x * 0.52 - z * 0.31 - t * (3.03))
	var s3 := sin(x * 1.15 + z * 0.88 - t * (4.57))
	return (s1 * 0.14 + s2 * 0.08 + s3 * 0.04) * (0.28 + fast * 1.35)


func whitewater(x:float) -> float:
	return smoothstep(1080.,1220.,-x)*(1.-.88*smoothstep(1840.,2130.,-x)*(1.-smoothstep(2590.,2810.,-x)))

func surface_height(point: Vector2) -> float:
	return level(point.x)+wave_height(point.x,point.y,elapsed,whitewater(point.x))

func channel_tangent(x:float) -> Vector2:
	var upstream := (bank(NORTH,x-20.)+bank(SOUTH,x-20.))*.5
	var downstream := (bank(NORTH,x+20.)+bank(SOUTH,x+20.))*.5
	return Vector2(40.,downstream-upstream).normalized()

func flow_profile(z:float,north:float,south:float) -> float:
	return .35+.65*sqrt(clampf(minf(z-north,south-z)*2./maxf(south-north,20.),0.,1.))

# Local steady wake model in channel coordinates. Opposite vortices draw
# water inward downstream and return it toward the sheltered face of the rock.
func bar_delta(point:Vector2,bar:Vector3,tangent:Vector2,base:float) -> Vector2:
	var rel := point-Vector2(bar.x,bar.y)
	var radius := maxf(bar.z,1.)
	var reach := radius*4.5+8.
	if rel.length_squared()>=reach*reach:return Vector2.ZERO
	var normal := Vector2(-tangent.y,tangent.x)
	var u := rel.dot(tangent)
	var v := rel.dot(normal)
	var bow := (1.-smoothstep(0.,radius*2.4+4.,absf(u)))*(1.-smoothstep(0.,radius*2.2+3.,absf(v)))
	var delta := normal*clampf(v/radius,-1.,1.)*.55*bow*(1.-smoothstep(0.,radius,u))
	if u>0.:
		var width := radius+.9
		var wake := smoothstep(0.,radius,u)*(1.-smoothstep(radius,radius*3.8+6.,u))
		var lateral := v/width
		var axial := (u-radius*2.-1.)/(1.35*width)
		var core := exp(-lateral*lateral-axial*axial)
		delta-=tangent*(.76*wake*exp(-lateral*lateral)+.47*core*(1.-2.*lateral*lateral))
		delta-=normal*(.70*axial*lateral*core)
	return delta*base*(1.-smoothstep(.82*reach,reach,rel.length()))

func river_flow(x:float,z:float) -> Vector2:
	var tangent := channel_tangent(x)
	var base := (.85+whitewater(x)*1.95)*flow_profile(z,bank(NORTH,x),bank(SOUTH,x))
	var flow := tangent*base
	for bar in obstacles:
		if absf(x-bar.x)<maxf(bar.z,1.)*4.5+8.:
			flow+=bar_delta(Vector2(x,z),bar,tangent,base)
	return flow

func advance(dt: float,thrust: float,steer: float) -> void:
	elapsed += dt
	var fwd := Vector2(sin(yaw), cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var p := boat.position
	var fast := whitewater(p.x)
	var flow := river_flow(p.x, p.z)
	# Weathercocking: sideways current slightly nudges yaw toward downstream.
	# Differential drift across the hull turns a kayak entering an eddy.
	var nose_flow := river_flow(p.x+fwd.x*1.22,p.z+fwd.y*1.22)
	var tail_flow := river_flow(p.x-fwd.x*1.22,p.z-fwd.y*1.22)
	var shear := clampf((nose_flow-tail_flow).dot(right)/2.44,-.55,.55)
	var rel_water := boat_vel - flow
	var fwd_rel := rel_water.dot(fwd)
	var lat_rel := rel_water.dot(right)
	var turn_authority := clampf(0.45 + absf(fwd_rel) * 0.14, 0.45, 1.35)
	helm = lerpf(helm,steer,1.-exp(-9.*dt))
	yaw += (helm * 1.72 * turn_authority + .65*shear - clampf(lat_rel, -2.0, 2.0) * 0.14 * fast) * dt
	fwd = Vector2(sin(yaw), cos(yaw))
	right = Vector2(cos(yaw), -sin(yaw))
	rel_water = boat_vel - flow
	fwd_rel = rel_water.dot(fwd)
	lat_rel = rel_water.dot(right)
	# Paddle stroke surge + anisotropic keel drag (glides forward, resists sliding sideways).
	var stroke_pulse := 1.0 + 0.18 * sin(stroke * 2.0) * absf(thrust)
	var thrust_accel := thrust * (7.2 if thrust > 0.0 else 4.4) * stroke_pulse
	var shoal := 1.-smoothstep(10.,24.,minf(p.z-bank(NORTH,p.x),bank(SOUTH,p.x)-p.z))
	var drag_fwd := (1.+.23*shoal)*fwd_rel * (1.05 + 0.08 * absf(fwd_rel))
	var drag_lat := lat_rel * (4.4 + 0.35 * absf(lat_rel))
	boat_vel += (fwd * (thrust_accel - drag_fwd) - right * drag_lat) * dt
	speed = boat_vel.dot(fwd)
	p.x += boat_vel.x * dt
	p.z += boat_vel.y * dt
	# Glancing hydrodynamic deflection off rocks, islets, and bridge piers.
	for bar: Vector3 in obstacles:
		var offset := Vector2(p.x - bar.x, p.z - bar.y)
		var min_d := bar.z + 1.38
		var d_sq := offset.length_squared()
		if d_sq < min_d * min_d:
			var n := offset / maxf(sqrt(d_sq), 0.001)
			p.x = bar.x + n.x * min_d
			p.z = bar.y + n.y * min_d
			var vn := boat_vel.dot(n)
			if vn < 0.0:
				boat_vel -= 1.35 * vn * n
				if vn < -0.25:
					boat_shake = maxf(boat_shake, clampf(-vn / 5.5, 0.12, 0.42))
					for s_i in range(3):
						var s_off := Vector3(n.x * -0.9 + randf_range(-0.4, 0.4), 0.12, n.y * -0.9 + randf_range(-0.4, 0.4))
						var s_vel := Vector3(n.x * randf_range(0.8, 2.2), randf_range(1.2, 2.4), n.y * randf_range(0.8, 2.2))
						_spawn_splash(p + s_off, s_vel, randf_range(0.55, 0.85), randf_range(0.35, 0.55))
	_splash_timer = maxf(0.0, _splash_timer - dt)
	if absf(thrust) > 0.1 and absf(speed) > 0.8 and _splash_timer <= 0.0:
		_splash_timer = 0.11
		var side_sign := -1.0 if sin(stroke) < 0.0 else 1.0
		var bow_off := Vector3(fwd.x * 0.7 + right.x * side_sign * 0.65, 0.08, fwd.y * 0.7 + right.y * side_sign * 0.65)
		var spray_vel := Vector3(-fwd.x * 0.8 + right.x * side_sign * 0.9, randf_range(0.7, 1.3), -fwd.y * 0.8 + right.y * side_sign * 0.9)
		_spawn_splash(p + bow_off, spray_vel, randf_range(0.42, 0.62), randf_range(0.32, 0.48))
	_step_splashes(dt)
	p.x = clampf(p.x, -3030.0, -540.0)
	approach_step += 1
	var limits := shore_limits_at(p.x)
	var z_min := float(limits.get("north", NAN))
	if is_nan(z_min):
		z_min = bank(NORTH, p.x) + 10.0
	var z_max := float(limits.get("south", NAN))
	if is_nan(z_max):
		z_max = bank(SOUTH, p.x) - 10.0
	if p.z < z_min:
		p.z = z_min
		boat_vel.y = maxf(boat_vel.y, 0.0)
	elif p.z > z_max:
		p.z = z_max
		boat_vel.y = minf(boat_vel.y, 0.0)
	if absf(p.x + 1000.0) < 4.0:
		p.z = clampf(p.z, 17.4, 125.6)
	# Match boat elevation, pitch, and roll to local wave height & slope.
	# Four hull samples act on a damped buoyancy spring, with a small
	# steering heel. Substep the spring independently of render frame rate.
	var center := Vector2(p.x,p.z)
	var bow := surface_height(center+fwd*1.22)
	var stern := surface_height(center-fwd*1.22)
	var port := surface_height(center-right*.46)
	var starboard := surface_height(center+right*.46)
	var target := (bow+stern+port+starboard)*.25-level(p.x)
	var steps := maxi(1,ceili(dt*90.))
	var step := dt/steps
	for i in steps:
		heave_velocity += ((target-heave)*118.-heave_velocity*15.)*step
		heave += heave_velocity*step
	var pitch := -atan2(bow-stern,2.44)
	var roll := atan2(starboard-port,.92)*.78 + .035*sin(stroke)*absf(thrust) - helm*clampf(absf(speed)/5.,0.,1.)*.078
	p.y=level(p.x)+heave
	boat.position=p
	var blend := 1.-exp(-8.*dt)
	boat.rotation=Vector3(lerpf(boat.rotation.x,pitch,blend),yaw,lerpf(boat.rotation.z,roll,blend))
	if water_mat:
		var through_water := boat_vel-flow
		water_mat.set_shader_parameter("boat_pos",p)
		water_mat.set_shader_parameter("boat_dir",through_water.normalized() if through_water.length_squared()>.01 else fwd)
		water_mat.set_shader_parameter("boat_speed",through_water.length())
	animate_stroke(dt, thrust)

func _spawn_splash(at: Vector3, vel: Vector3, start_scale: float, life: float) -> void:
	if _splashes.size() >= 24:
		return
	if _splash_mesh == null:
		_splash_mesh = SphereMesh.new()
		_splash_mesh.radius = 0.22
		_splash_mesh.height = 0.44
		_splash_mesh.radial_segments = 6
		_splash_mesh.rings = 4
	var node := MeshInstance3D.new()
	node.mesh = _splash_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.86, 0.96, 0.99, 0.65)
	node.material_override = mat
	node.position = at
	node.scale = Vector3.ONE * start_scale
	add_child(node)
	_splashes.append({"node": node, "mat": mat, "vel": vel, "life": life, "max_life": life, "start_scale": start_scale})

func _step_splashes(dt: float) -> void:
	for i: int in range(_splashes.size() - 1, -1, -1):
		var sp: Dictionary = _splashes[i]
		var life := float(sp["life"]) - dt
		var node := sp["node"] as MeshInstance3D
		if life <= 0.0 or node == null:
			if node != null:
				node.queue_free()
			_splashes.remove_at(i)
			continue
		var t := 1.0 - life / float(sp["max_life"])
		var vel: Vector3 = sp["vel"]
		vel.y -= 5.8 * dt
		node.position += vel * dt
		node.scale = Vector3.ONE * lerpf(float(sp["start_scale"]), float(sp["start_scale"]) * 1.9, t)
		var mat := sp["mat"] as StandardMaterial3D
		var c := mat.albedo_color
		c.a = 0.65 * (1.0 - t)
		mat.albedo_color = c
		sp["vel"] = vel
		sp["life"] = life

# Only direct, static piece() meshes. Boat, player, water shader and collision stay separate.
func _batch_static_pieces() -> void:
	var groups := {}
	for part in get_children():
		if not part is MeshInstance3D or not part.material_override is StandardMaterial3D:
			continue
		var shape := 0
		if part.mesh is SphereMesh:
			shape = part.mesh.radial_segments
		elif not part.mesh is BoxMesh:
			continue
		var key := Vector3i(floori(part.position.x/128),shape,floori(part.position.z/128))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(part)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	for key: Vector3i in groups:
		var parts: Array = groups[key]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = parts[0].mesh
		batch.instance_count = parts.size()
		for i in parts.size():
			var item: MeshInstance3D = parts[i]
			batch.set_instance_transform(i,item.transform)
			batch.set_instance_color(i,item.material_override.albedo_color)
			item.free()
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		group.material_override = paint
		add_child(group)

# RichmondVA Mapillary 2993061970849957 and 2067913133625072.
func _parapet(a: Vector3,b: Vector3,axes: Basis) -> void:
	var length := a.distance_to(b)
	var bays := roundi(length/4.6)
	var pitch := length/bays/5.
	for height: float in [.13,.94]:
		piece(self,(a+b)*.5+Vector3.UP*height,Vector3(.39,.19,length),"b4a18b").basis = axes.scaled_local(Vector3(.39,.19,length))
	for i in bays+1:
		var pos := a.lerp(b,float(i)/bays)
		piece(self,pos+Vector3.UP*.57,Vector3.ONE,"ae9a84").basis = axes.scaled_local(Vector3(.5,1.14,.39))
		if i == bays: break
		for j in 5:
			var center := pos+axes.z*pitch*(j+.5)+Vector3.UP*.535
			for side: float in [-1.,1.]:
				var diagonal := axes*Basis(Vector3.RIGHT,side*atan2(.67,pitch))
				piece(self,center,Vector3.ONE,"a7947e").basis = diagonal.scaled_local(Vector3(.23,.135,Vector2(pitch,.67).length()))

# Southern span looking downstream. Distant masses only, outside the boat channel.
func _south_bank() -> void:
	for j in 36:
		var x := -1065.+j*5.8
		var z := bank(SOUTH,x)+14.
		tree(Vector3(x,4.1,z))
		piece(self,Vector3(x,2.8,z),Vector3(16,6,16),"526034",9)
	# Silo group, high elevator and lower outboard bins in 2067913133625072.
	var base := Vector3(-874,0,521)
	for j in 9:
		var h := 33. if j<6 else 20.
		var pos := base+Vector3(j*5.2,0,j*2.)
		piece(self,pos+Vector3.UP*h*.5,Vector3(5.4,h,11),"938b80")
		piece(self,pos+Vector3(-2.4,h*.5,-5.5),Vector3(.5,h,.5),"675e54")
	for j in [0,5]:
		var top := base+Vector3(j*5.2,0,j*2.)
		piece(self,top+Vector3.UP*22,Vector3(6,44,12),"77695d")
	piece(self,base+Vector3(13,40,5),Vector3(29,2.5,3),"504942").rotation.y = -.367

# Use the same controls as TargetRoadsBridges. The original river deck
# supplies the dock connection and its independent collision underneath.
func _rail_span(a:Vector3,b:Vector3,bays:int):
	# Visible runs in the 2 m aerial. No train simulation.
	var side:=Vector3.UP.cross(b-a).normalized()
	crossing.beam(a,b,4.15,.34,"59493e")
	for s:float in [-1.,1.]:
		var girder:=side*s*1.64-Vector3.UP*1.08
		crossing.beam(a+girder,b+girder,.32,1.91,"3f3935")
		var track:=side*s*.72+Vector3.UP*.32
		crossing.beam(a+track,b+track,.11,.18,"8e8880")
	for i in bays:
		var at:=a.lerp(b,float(i)/bays)
		for j in 19:
			var tie:=a.lerp(b,(i+j/19.)/bays)+Vector3.UP*.2
			crossing.beam(tie-side*1.48,tie+side*1.48,.21,.13,"554739")
		if i==0:continue
		var foot:=Vector3(at.x,level(at.x)-1.,at.z)
		var cap:=at-Vector3.UP*2.
		var stem:MeshInstance3D=crossing.beam(foot-side*1.93,foot+side*1.93,1.78,cap.y-foot.y,"735847")
		stem.position.y=(foot.y+cap.y)*.5
		crossing.beam(cap-side*2.42,cap+side*2.42,2.17,.68,"afa08c")
		if at.z>bank(NORTH,at.x) and at.z<bank(SOUTH,at.x):
			obstacles.append(Vector3(at.x,at.z,2.13))

func _mayo_walks() -> void:
	const Network := preload("res://tools/metro_network.gd")
	Network.load_network()
	for way in Network.ways:
		if not way.br or way.name != "Mayo Bridge": continue
		for i in range(1,way.pts.size()):
			var u: Array = way.pts[i-1]
			var v: Array = way.pts[i]
			var a := Vector3(u[0],u[1],u[2])
			var b := Vector3(v[0],v[1],v[2])
			var axis := (b-a).normalized()
			var right := Vector3(axis.z,0,-axis.x).normalized()
			var axes := Basis(right,axis.cross(right),axis)
			var length := a.distance_to(b)
			for s: float in [-1.,1.]:
				var shift := right*s*8.16+Vector3.UP*.14
				var walk := piece(self,(a+b)/2+right*s*7.57-Vector3.UP*.06,Vector3.ONE,"b5a394")
				walk.basis = axes.scaled_local(Vector3(1.64,.4,length+.15))
				_parapet(a+shift,b+shift,axes)
				var count := maxi(1,roundi(length/22.))
				for j in count:
					var foot := a.lerp(b,(j+.5)/count)+shift
					piece(self,foot+Vector3.UP*2,Vector3(.24,4,.24),"988775")
					for k in 3:
						var w := .86-.16*k
						piece(self,foot+Vector3.UP*(.65+k*.3),Vector3.ONE,"ab9983").basis = axes.scaled_local(Vector3(w,.32,w))
					piece(self,foot-right*s*.75+Vector3.UP*4,Vector3.ONE,"67655f").basis = axes.scaled_local(Vector3(1.5,.08,.08))
					piece(self,foot-right*s*1.5+Vector3.UP*3.9,Vector3(.55,.24,.34),"ded5bb",8)


