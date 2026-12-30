extends RefCounted
## Original stylized 2004 Camry LE exterior. Local +X faces the trunk.

const LENGTH := 4.805
const WIDTH := 1.795
const HEIGHT := 1.49
const WHEELBASE := 2.72
const AXLES := [-1.39, 1.33]
const TIRE_RADIUS := 0.324

# Longitudinal stations list half-width, belt height and center-of-panel height.
const BODY := [
	Vector4(-LENGTH/2.0, .657, .686, .735),
	Vector4(-2.33, .774, .769, .803),
	Vector4(-2.16, .853, .820, .856),
	Vector4(-1.85, .884, .862, .904),
	Vector4(-1.39, WIDTH/2.0, .902, .957),
	Vector4(-.92, .883, .950, 1.008),
	Vector4(-.52, .890, .965, 1.014),
	Vector4(.44, .899, .963, 1.010),
	Vector4(.96, .896, .967, 1.013),
	Vector4(1.33, .894, .970, 1.014),
	Vector4(1.78, .881, .951, 1.000),
	Vector4(2.13, .854, .930, .976),
	Vector4(2.32, .809, .886, .946),
	Vector4(LENGTH/2.0, .696, .814, .875),
]


static func build(parent: Node3D, mats: Dictionary) -> void:
	var stations: Array[float] = []
	for key: Vector4 in BODY:
		stations.append(key.x)
	for axle: float in AXLES:
		for offset: float in [-.365,-.34,-.28,-.20,-.10,.10,.20,.28,.34,.365]:
			stations.append(axle+offset)
	stations.sort()
	var body_rings: Array[PackedVector3Array] = []
	for x: float in stations:
		var profile := section_for(x)
		# Side rings rise around the tires without narrowing the fender shoulder.
		var lower := .263+.12*smoothstep(1.94,LENGTH/2.0,absf(x))
		for axle: float in AXLES:
			var delta := absf(x-axle)
			if delta < .365:
				lower = maxf(lower,.319+sqrt(.365*.365-delta*delta))
		var w := profile.y
		var belt := profile.z
		body_rings.append(PackedVector3Array([
			Vector3(x,lower,w-.052), Vector3(x,maxf(belt-.22,lower+.012),w),
			Vector3(x,belt-.052,w-.025), Vector3(x,belt,w-.106),
			Vector3(x,profile.w,w*.46), Vector3(x,profile.w+.008,0),
			Vector3(x,profile.w,-w*.46), Vector3(x,belt,-w+.106),
			Vector3(x,belt-.052,-w+.025), Vector3(x,maxf(belt-.22,lower+.012),-w),
			Vector3(x,lower,-w+.052),
		]))
	var shell := part(mats.paint)
	for i in range(body_rings.size()-1):
		var a := body_rings[i]
		var b := body_rings[i+1]
		for j in range(a.size()-1):
			shell.add_triangle_fan(PackedVector3Array([a[j],a[j+1],b[j+1],b[j]]))
		shell.add_triangle_fan(PackedVector3Array([a[-1],a[0],b[0],b[-1]]))
	var front := body_rings.front() as PackedVector3Array
	front.reverse()
	shell.add_triangle_fan(front)
	shell.add_triangle_fan(body_rings.back())
	attach(parent,shell,"Body")

	# Lower anchors give the sedan a raked windshield, short rear screen and raised roof.
	var roof := PackedVector3Array([
		Vector3(-.54,1.406,.564), Vector3(-.35,1.461,.587), Vector3(.22,1.478,.594),
		Vector3(.64,1.451,.580), Vector3(.88,1.396,.551),
	])
	var sill := PackedVector3Array([
		Vector3(-1.13,.993,.713), Vector3(-.65,.997,.731), Vector3(.06,1.003,.732),
		Vector3(.78,1.013,.730), Vector3(1.37,1.020,.717),
	])
	var greenhouse := part(mats.glass)
	var crown := part(mats.roof)
	var detail := part(mats.trim)
	var bright := part(mats.chrome)
	for sign_z: float in [-1.0,1.0]:
		var side := Vector3(1,1,sign_z)
		var face := Vector3(0,0,sign_z)
		for index in range(roof.size()-1):
			panel(greenhouse,[sill[index]*side,sill[index+1]*side,roof[index+1]*side,roof[index]*side],face)
			var upper_a := roof[index]*side
			var upper_b := roof[index+1]*side
			var center_a := Vector3(upper_a.x,upper_a.y+.012,0)
			var center_b := Vector3(upper_b.x,upper_b.y+.012,0)
			panel(crown,[upper_a,upper_b,center_b,center_a],Vector3.UP)
		for index: int in [0,2,4]:
			stroke(detail,sill[index]*side+face*.003,roof[index]*side+face*.003,face,.054 if index == 2 else .035)
		for index in range(roof.size()-1):
			stroke(detail,roof[index]*side+face*.004,roof[index+1]*side+face*.004,face,.018)
			stroke(bright,sill[index]*side+face*.004,sill[index+1]*side+face*.004,face,.020)
		for x: float in [-1.02,.62]:
			stroke(bright,tail_point(x,.886,sign_z,.013),tail_point(x+.135,.886,sign_z,.013),face,.024)
		for door_edge: Vector2 in [Vector2(.06,.34),Vector2(1.16,.655)]:
			var high := .929
			var low := door_edge.y
			for index in range(5):
				var t0 := index/5.0
				var t1 := (index+1)/5.0
				var a := tail_point(door_edge.x-.04*t0,lerpf(high,low,t0),sign_z,.008)
				var b := tail_point(door_edge.x-.04*t1,lerpf(high,low,t1),sign_z,.008)
				stroke(detail,a,b,face,.009)
	for index: int in [0,4]:
		var top := roof[index]
		var low := sill[index]
		var face := Vector3(-1 if index == 0 else 1,1,0).normalized()
		panel(greenhouse,[low,low*Vector3(1,1,-1),top*Vector3(1,1,-1),top],face)
		stroke(detail,top,top*Vector3(1,1,-1),face,.026)
		stroke(detail,low,low*Vector3(1,1,-1),face,.032)
	attach(parent,greenhouse,"Glass")
	attach(parent,crown,"Roof")

	# Pre-refresh lamps wrap the front corners. The trunk has separate red clusters.
	var front_lamps := part(mats.headlights)
	var rear_lamps := part(mats.taillights)
	var reflectors := part(mats.reflectors)
	for sign_z: float in [-1.0,1.0]:
		var side := Vector3(1,1,sign_z)
		hood_lamp(front_lamps,sign_z,[Vector3(-2.395,.378,.647),Vector3(-2.33,.414,.739),
			Vector3(-2.255,.476,.795),Vector3(-2.16,.583,.817),Vector3(-2.075,.72,.826)])
		hood_lamp(reflectors,sign_z,[Vector3(-2.27,.790,.802),Vector3(-2.16,.814,.839),
			Vector3(-2.075,.817,.848),Vector3(-2.045,.828,.838)])
		var tail_x := LENGTH/2.0+.010
		panel(rear_lamps,[Vector3(tail_x,.745,.445)*side,Vector3(tail_x,.745,.704)*side,
			Vector3(tail_x,.849,.698)*side,Vector3(tail_x,.865,.453)*side],Vector3.RIGHT)
		panel(front_lamps,[Vector3(tail_x+.002,.790,.458)*side,Vector3(tail_x+.002,.786,.692)*side,
			Vector3(tail_x+.002,.811,.691)*side,Vector3(tail_x+.002,.814,.459)*side],Vector3.RIGHT)
		tail_lamp(rear_lamps,sign_z,[Vector3(2.11,.832,.892),Vector3(2.21,.776,.903),
			Vector3(2.32,.746,.866),Vector3(LENGTH/2.0,.745,.846)])
		tail_lamp(front_lamps,sign_z,[Vector3(2.16,.826,.839),Vector3(2.23,.817,.840),
			Vector3(2.32,.802,.827),Vector3(LENGTH/2.0,.785,.808)],.018)
	var nose := -LENGTH/2.0-.007
	panel(detail,[Vector3(nose,.741,-.401),Vector3(nose,.741,.401),
		Vector3(nose+.063,.849,.339),Vector3(nose+.063,.849,-.339)],Vector3.LEFT)
	for y: float in [.764,.792,.824]:
		var px := nose+(y-.74)*.55-.003
		stroke(bright,Vector3(px,y,-.342),Vector3(px,y,.342),Vector3.LEFT,.015)
	panel(detail,[Vector3(nose+.006,.42,-.371),Vector3(nose+.006,.42,.371),
		Vector3(nose+.003,.535,.436),Vector3(nose+.003,.535,-.436)],Vector3.LEFT)
	var tail := LENGTH/2.0+.008
	panel(detail,[Vector3(tail,.504,-.201),Vector3(tail,.504,.201),
		Vector3(tail,.692,.201),Vector3(tail,.692,-.201)],Vector3.RIGHT)
	panel(bright,[Vector3(tail+.001,.529,-.158),Vector3(tail+.001,.529,.158),
		Vector3(tail+.001,.662,.158),Vector3(tail+.001,.662,-.158)],Vector3.RIGHT)
	stroke(bright,Vector3(tail,.742,-.22),Vector3(tail,.742,.22),Vector3.RIGHT,.024)
	attach(parent,detail,"Panel lines and grille")
	attach(parent,bright,"Chrome and plate")
	attach(parent,front_lamps,"Clear lamp lenses")
	attach(parent,rear_lamps,"Red taillights")
	attach(parent,reflectors,"Amber reflectors")


static func section_for(x: float) -> Vector4:
	for i in range(1,BODY.size()):
		var right: Vector4 = BODY[i]
		if x <= right.x:
			var left: Vector4 = BODY[i-1]
			return left.lerp(right,inverse_lerp(left.x,right.x,x))
	return BODY.back()


static func hood_lamp(tool: SurfaceTool, sign_z: float, rows: Array[Vector3]) -> void:
	# Each row follows the same shoulder section as the body, including the outer crease.
	for index in range(rows.size()-1):
		var a := rows[index]
		var b := rows[index+1]
		for i in range(5):
			var t0 := i/5.0
			var t1 := (i+1)/5.0
			panel(tool,[hood_point(a.x,lerpf(a.y,a.z,t0),sign_z),
				hood_point(a.x,lerpf(a.y,a.z,t1),sign_z),
				hood_point(b.x,lerpf(b.y,b.z,t1),sign_z),
				hood_point(b.x,lerpf(b.y,b.z,t0),sign_z)],Vector3.UP)


static func hood_point(x: float, lateral: float, sign_z: float) -> Vector3:
	var k := section_for(x)
	var z := minf(lateral,k.y-.007)
	var point := Vector2(z,k.w)
	if z <= k.y*.46:
		point.y = lerpf(k.w+.008,k.w,z/(k.y*.46))
	elif z <= k.y-.106:
		point.y = lerpf(k.w,k.z,inverse_lerp(k.y*.46,k.y-.106,z))
	else:
		point.y = lerpf(k.z,k.z-.052,clampf(inverse_lerp(k.y-.106,k.y-.025,z),0.0,1.0))
	return Vector3(x,point.y+.015,sign_z*point.x)


static func tail_lamp(tool: SurfaceTool, sign_z: float, rows: Array[Vector3], lift := .012) -> void:
	var face := Vector3(0,0,sign_z)
	for index in range(rows.size()-1):
		for strip in range(4):
			var a := rows[index].lerp(rows[index+1],strip/4.0)
			var b := rows[index].lerp(rows[index+1],(strip+1)/4.0)
			for band in range(4):
				var t0 := band/4.0
				var t1 := (band+1)/4.0
				panel(tool,[tail_point(a.x,lerpf(a.y,a.z,t0),sign_z,lift),
					tail_point(b.x,lerpf(b.y,b.z,t0),sign_z,lift),
					tail_point(b.x,lerpf(b.y,b.z,t1),sign_z,lift),
					tail_point(a.x,lerpf(a.y,a.z,t1),sign_z,lift)],face)


static func tail_point(x: float, y: float, sign_z: float, lift: float) -> Vector3:
	var k := section_for(x)
	var z := lerpf(k.y,k.y-.025,clampf(inverse_lerp(k.z-.22,k.z-.052,y),0.0,1.0))
	if y > k.z-.052:
		z = lerpf(k.y-.025,k.y-.106,clampf(inverse_lerp(k.z-.052,k.z,y),0.0,1.0))
	return Vector3(x,y,sign_z*(z+lift))


static func part(material: Material) -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	return tool


static func panel(tool: SurfaceTool, points: Array[Vector3], facing: Vector3) -> void:
	if (points[1]-points[0]).cross(points[2]-points[0]).dot(facing) > 0.0:
		points.reverse()
	tool.add_triangle_fan(PackedVector3Array(points))


static func stroke(tool: SurfaceTool, a: Vector3, b: Vector3, face: Vector3, width: float) -> void:
	var across := (b-a).cross(face).normalized()*width*.5
	panel(tool,[a-across,b-across,b+across,a+across],face)


static func attach(parent: Node3D, tool: SurfaceTool, title: String) -> void:
	tool.index()
	tool.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.name = title
	mesh.mesh = tool.commit()
	parent.add_child(mesh)
