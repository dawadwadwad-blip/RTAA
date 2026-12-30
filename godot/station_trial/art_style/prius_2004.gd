extends RefCounted
## Second-generation Prius exterior. +X runs from nose to liftback.

const LENGTH := 4.445
const WIDTH := 1.725
const HEIGHT := 1.475
const WHEELBASE := 2.70
const AXLES := [-1.385, 1.315]
const TIRE_RADIUS := .307
const QUARTER_GLASS := Vector2(1.42,1.69)

# Side and plan stations drawn from the 2004 reference views.
# Each row is (longitudinal position, half-width, belt height, crown height).
const PROFILE := [
	Vector4(-LENGTH*.5,.560,.514,.603), Vector4(-2.17,.677,.574,.661),
	Vector4(-2.06,.753,.646,.719), Vector4(-1.90,.811,.712,.778),
	Vector4(-1.68,.845,.752,.833), Vector4(-1.385,WIDTH*.5,.790,.892),
	Vector4(-1.15,.858,.831,.968), Vector4(-.88,.853,.868,1.118),
	Vector4(-.61,.852,.890,1.270), Vector4(-.35,.852,.903,1.388),
	Vector4(-.10,.852,.912,1.447), Vector4(.17,.854,.921,1.472),
	Vector4(.36,.856,.927,HEIGHT), Vector4(.61,.854,.932,1.459),
	Vector4(.88,.854,.936,1.416), Vector4(1.12,.860,.938,1.361),
	Vector4(1.315,.861,.935,1.303), Vector4(1.55,.855,.928,1.227),
	Vector4(1.82,.839,.914,1.142), Vector4(2.00,.802,.893,1.085),
	Vector4(2.13,.747,.869,1.047), Vector4(LENGTH*.5,.645,.812,.981),
]


static func build(root: Node3D, materials: Dictionary) -> void:
	var stations: Array[float] = [-1.20,-.47,-.405,.035,.110,.807,.875,.96,
		QUARTER_GLASS.x,QUARTER_GLASS.y,2.065]
	for row: Vector4 in PROFILE:
		stations.append(row.x)
	for axle: float in AXLES:
		for shift: float in [-.36,-.33,-.29,-.24,-.14,0.0,.14,.24,.29,.33,.36]:
			stations.append(axle+shift)
	stations.sort()
	var paint := surface(materials.paint)
	var glass := surface(materials.glass)
	var black := surface(materials.trim)
	for index in range(stations.size()-1):
		var a := stations[index]
		var b := stations[index+1]
		var x := (a+b)*.5
		if b-a < 0.00001:
			continue
		var ra := profile_ring(a)
		var rb := profile_ring(b)
		for side: float in [-1.0,1.0]:
			var mirror := Vector3(1,1,side)
			for j in range(ra.size()-1):
				var out := Vector3(0,.38 if j >= 4 else -.18,side)
				var target := paint
				if j in [5,6] and x > QUARTER_GLASS.x and x < QUARTER_GLASS.y:
					quarter_window(paint,glass,ra,rb,j,mirror,out)
					continue
				if j in [5,6] and x > -1.20 and x < QUARTER_GLASS.x:
					target = black if x > .035 and x < .110 or x > .807 and x < .875 else glass
				if j >= 7 and ((x > -1.20 and x < -.405) or (x > .96 and x < 2.065)):
					target = glass
				panel(target,[ra[j]*mirror,ra[j+1]*mirror,rb[j+1]*mirror,rb[j]*mirror],out)
	# Close the rounded bumper sections into the same outer shell.
	for end: float in [-1.0,1.0]:
		var ring := profile_ring(end*LENGTH*.5)
		for j in range(ring.size()-1):
			var a := ring[j]
			var b := ring[j+1]
			if b.y <= a.y:
				continue
			for strip in range(20):
				var u0 := -1.0+strip*.1
				var u1 := u0+.1
				panel(paint,[Vector3(a.x,a.y,a.z*u0),Vector3(a.x,a.y,a.z*u1),
					Vector3(b.x,b.y,b.z*u1),Vector3(b.x,b.y,b.z*u0)],Vector3(end,0,0))
	attach(root,paint,"Prius liftback body")
	attach(root,glass,"Windshield, side windows and hatch glass")
	attach(root,black,"Window pillars")
	trim(root,materials)
	wheels(root,materials)


static func quarter_window(paint: SurfaceTool, glass: SurfaceTool, a: PackedVector3Array,
		b: PackedVector3Array, band: int, mirror: Vector3, normal: Vector3) -> void:
	var at_a := inverse_lerp(QUARTER_GLASS.x,QUARTER_GLASS.y,a[band].x)
	var at_b := inverse_lerp(QUARTER_GLASS.x,QUARTER_GLASS.y,b[band].x)
	var edge := band if band == 5 else band+1
	var cut_a := a[edge].lerp(a[6],at_a)*mirror
	var cut_b := b[edge].lerp(b[6],at_b)*mirror
	panel(paint,[a[edge]*mirror,b[edge]*mirror,cut_b,cut_a],normal)
	panel(glass,[cut_a,cut_b,b[6]*mirror,a[6]*mirror],normal)


static func profile_ring(x: float) -> PackedVector3Array:
	var k := profile_at(x)
	var bottom := .221+.14*smoothstep(1.73,LENGTH*.5,absf(x))
	var arch := bottom
	for axle: float in AXLES:
		var delta := absf(x-axle)
		if delta < .351:
			arch = maxf(arch,TIRE_RADIUS+sqrt(.351*.351-delta*delta))
	var width := k.y
	var belt := k.z
	var crown := k.w
	return PackedVector3Array([
		Vector3(x,bottom,0), Vector3(x,bottom,width*.70),
		Vector3(x,arch,width*.911),
		Vector3(x,maxf(belt-.173,arch+.015),width),
		Vector3(x,belt-.052,width*.983), Vector3(x,belt,width*.922),
		Vector3(x,lerpf(belt,crown,.62),width*.819),
		Vector3(x,crown-.025,width*.710),
		Vector3(x,crown-.006,width*.407), Vector3(x,crown,0),
	])


static func profile_at(x: float) -> Vector4:
	for i in range(1,PROFILE.size()):
		var right: Vector4 = PROFILE[i]
		if x <= right.x:
			var left: Vector4 = PROFILE[i-1]
			return left.lerp(right,inverse_lerp(left.x,right.x,x))
	return PROFILE.back()


static func trim(root: Node3D, materials: Dictionary) -> void:
	var dark := surface(materials.trim)
	var lens := surface(materials.headlights)
	var silver := surface(materials.chrome)
	var red := surface(materials.taillights)
	var amber := surface(materials.reflectors)
	var details := surface(materials.paint)
	for side: float in [-1.0,1.0]:
		var out := Vector3(0,0,side)
		shoulder_lamp(dark,side,[Vector3(-2.196,.384,.568),Vector3(-2.06,.451,.712),
			Vector3(-1.90,.523,.782),Vector3(-1.68,.641,.825),Vector3(-1.50,.802,.807)],.006)
		shoulder_lamp(lens,side,[Vector3(-2.184,.399,.565),Vector3(-2.06,.464,.698),
			Vector3(-1.90,.536,.765),Vector3(-1.68,.655,.809),Vector3(-1.516,.800,.804)],.012)
		lens_reflector(silver,Vector2(-2.02,.552),Vector2(.057,.044),side)
		lens_reflector(silver,Vector2(-1.86,.644),Vector2(.051,.043),side)
		shoulder_lamp(amber,side,[Vector3(-1.755,.745,.789),Vector3(-1.68,.769,.799),
			Vector3(-1.60,.795,.795)],.018)
		# Dark window trim follows the continuous roof instead of a second canopy shell.
		var sill: Array[float] = [-1.18,-.88,-.61,-.35,-.10,.17,.36,.61,.88,1.12,1.315,1.42]
		for i in range(sill.size()-1):
			var a := profile_ring(sill[i])[5]
			var b := profile_ring(sill[i+1])[5]
			stroke(dark,Vector3(a.x,a.y,a.z*side)+out*.006,
				Vector3(b.x,b.y,b.z*side)+out*.006,out,.015)
		var windshield: Array[float] = [-1.20,-1.15,-.88,-.61,-.47,-.405]
		var hatch: Array[float] = [.96,1.12,1.315,1.42,1.55,1.69,1.82,2.00,2.065]
		painted_pillar(details,side,windshield,.042)
		painted_pillar(details,side,hatch,.074)
		for x: float in [-.45,.43]:
			stroke(silver,side_point(x,.844,side,.014),side_point(x+.144,.844,side,.014),out,.024)
		for x: float in [.04,1.10]:
			for band in range(6):
				var t0 := band/6.0
				var t1 := (band+1)/6.0
				var bottom := .32 if x < 1.0 else .663
				stroke(dark,side_point(x-.043*t0,lerpf(.89,bottom,t0),side,.008),
					side_point(x-.043*t1,lerpf(.89,bottom,t1),side,.008),out,.010)
		# The early XW20's clear vertical tail lamp has red bands over a silver reflector.
		var tail_x := LENGTH*.5
		side_lamp(lens,side,Vector2(1.88,tail_x),Vector2(.681,.95),.009)
		side_lamp(red,side,Vector2(1.952,tail_x),Vector2(.687,.726),.014)
		side_lamp(silver,side,Vector2(1.948,tail_x),Vector2(.787,.813),.014)
		var flip := Vector2(side,side)
		bumper_insert(lens,1.0,.681,.95,Vector2(.489,.645)*flip,Vector2(.489,.645)*flip,.012)
		bumper_insert(red,1.0,.687,.726,Vector2(.497,.645)*flip,Vector2(.497,.645)*flip,.018)
		bumper_insert(silver,1.0,.787,.813,Vector2(.499,.645)*flip,Vector2(.499,.645)*flip,.018)
	bumper_insert(dark,-1.0,.530,.570,Vector2(-.335,.335),Vector2(-.374,.374),.009)
	bumper_insert(silver,-1.0,.549,.560,Vector2(-.321,.321),Vector2(-.346,.346),.015)
	bumper_insert(dark,-1.0,.409,.493,Vector2(-.421,.421),Vector2(-.484,.484),.009)
	# Split rear window and its painted spoiler are the main liftback landmarks.
	bumper_insert(dark,1.0,.835,.955,Vector2(-.475,.475),Vector2(-.492,.492),.012)
	bumper_insert(dark,1.0,.478,.613,Vector2(-.197,.197),Vector2(-.207,.207),.010)
	bumper_insert(silver,1.0,.492,.596,Vector2(-.160,.160),Vector2(-.160,.160),.017)
	panel(details,[Vector3(2.081,1.036,-.646),Vector3(2.213,1.008,-.678),
		Vector3(2.213,1.008,.678),Vector3(2.081,1.036,.646)],Vector3.UP)
	panel(details,[Vector3(2.216,.967,-.676),Vector3(2.216,.967,.676),
		Vector3(2.213,1.008,.678),Vector3(2.213,1.008,-.678)],Vector3.RIGHT)
	attach(root,details,"Painted pillars and hatch spoiler")
	attach(root,dark,"Grille, lower hatch glass and panel seams")
	attach(root,lens,"Clear headlamp and taillight lenses")
	attach(root,silver,"Handles, grille bars and plate")
	attach(root,red,"Red tail lamp bands")
	attach(root,amber,"Amber corner reflectors")


static func bumper_insert(tool: SurfaceTool, end: float, low: float, high: float,
		lower_edges: Vector2, upper_edges: Vector2, lift: float) -> void:
	var x := end*LENGTH*.5
	var ring := profile_ring(x)
	# Follow the cap's cross sections so grille and lamp edges stay flush.
	var rows: Array[float] = [low]
	for vertex in ring:
		if vertex.y > low and vertex.y < high:
			rows.append(vertex.y)
	rows.append(high)
	for i in range(rows.size()-1):
		var y0 := rows[i]
		var y1 := rows[i+1]
		var edge0 := lower_edges.lerp(upper_edges,inverse_lerp(low,high,y0))
		var edge1 := lower_edges.lerp(upper_edges,inverse_lerp(low,high,y1))
		var limit0 := side_point(x,y0,1.0,0.0).z-.006
		var limit1 := side_point(x,y1,1.0,0.0).z-.006
		for strip in range(12):
			var t0 := strip/12.0
			var t1 := (strip+1)/12.0
			var z00 := clampf(lerpf(edge0.x,edge0.y,t0),-limit0,limit0)
			var z01 := clampf(lerpf(edge0.x,edge0.y,t1),-limit0,limit0)
			var z10 := clampf(lerpf(edge1.x,edge1.y,t0),-limit1,limit1)
			var z11 := clampf(lerpf(edge1.x,edge1.y,t1),-limit1,limit1)
			panel(tool,[Vector3(x+end*lift,y0,z00),Vector3(x+end*lift,y0,z01),
				Vector3(x+end*lift,y1,z11),Vector3(x+end*lift,y1,z10)],Vector3(end,0,0))


static func lens_reflector(tool: SurfaceTool, center: Vector2, size: Vector2, side: float) -> void:
	var points: Array[Vector3] = []
	for index in range(14):
		var angle := TAU*index/14.0
		var p := center+Vector2(cos(angle),sin(angle))*size
		points.append(top_point(p.x,p.y,side,.019))
	panel(tool,points,Vector3.UP)


static func wheels(root: Node3D, materials: Dictionary) -> void:
	var rubber := surface(materials.trim)
	var alloy := surface(materials.chrome)
	var brake := surface(materials.hub)
	var segments := 32
	for x: float in AXLES:
		for side: float in [-1.0,1.0]:
			var center := Vector3(x,TIRE_RADIUS,.742*side)
			var face := Vector3(0,0,side)
			var section := [Vector2(.183,-.098),Vector2(.271,-.097),Vector2(.302,-.067),
				Vector2(TIRE_RADIUS,-.040),Vector2(TIRE_RADIUS,.045),
				Vector2(.298,.077),Vector2(.255,.100),Vector2(.183,.105)]
			for index in range(section.size()-1):
				wheel_band(rubber,center,side,section[index],section[index+1],segments)
			wheel_band(alloy,center,side,Vector2(.183,.106),Vector2(.157,.112),segments)
			wheel_band(brake,center,side,Vector2(.159,.101),Vector2(.001,.101),segments)
			wheel_band(alloy,center,side,Vector2(.060,.116),Vector2(.001,.118),segments)
			for spoke in range(6):
				var angle := TAU*spoke/6.0
				panel(alloy,[rim_point(center,side,.051,.119,angle-.22),
					rim_point(center,side,.167,.112,angle-.10),rim_point(center,side,.167,.112,angle+.11),
					rim_point(center,side,.051,.119,angle+.19)],face)
	attach(root,rubber,"Rounded tire shoulders")
	attach(root,alloy,"Six-spoke alloy wheel faces")
	attach(root,brake,"Recessed wheel centers")


static func wheel_band(tool: SurfaceTool, center: Vector3, side: float, a: Vector2,
		b: Vector2, segments: int) -> void:
	for i in range(segments):
		var first := TAU*i/segments
		var next := TAU*(i+1)/segments
		var mid := (first+next)*.5
		var direction := Vector3(cos(mid)*(b.y-a.y),sin(mid)*(b.y-a.y),side*(a.x-b.x))
		panel(tool,[rim_point(center,side,a.x,a.y,first),rim_point(center,side,a.x,a.y,next),
			rim_point(center,side,b.x,b.y,next),rim_point(center,side,b.x,b.y,first)],direction)


static func rim_point(center: Vector3, side: float, radius: float, lip: float, angle: float) -> Vector3:
	return center+Vector3(cos(angle)*radius,sin(angle)*radius,side*lip)


static func painted_pillar(tool: SurfaceTool, side: float, stations: Array[float], width: float) -> void:
	var face := Vector3(0,.7,.7*side)
	var mirror := Vector3(1,1,side)
	for index in range(stations.size()-1):
		var a := profile_ring(stations[index])[7]*mirror+face*.012
		var b := profile_ring(stations[index+1])[7]*mirror+face*.012
		stroke(tool,a,b,face,width)


static func shoulder_lamp(tool: SurfaceTool, side: float, rows: Array[Vector3], lift := .013) -> void:
	for i in range(rows.size()-1):
		var a := rows[i]
		var b := rows[i+1]
		for j in range(6):
			var t0 := j/6.0
			var t1 := (j+1)/6.0
			panel(tool,[top_point(a.x,lerpf(a.y,a.z,t0),side,lift),
				top_point(a.x,lerpf(a.y,a.z,t1),side,lift),
				top_point(b.x,lerpf(b.y,b.z,t1),side,lift),
				top_point(b.x,lerpf(b.y,b.z,t0),side,lift)],Vector3.UP)


static func top_point(x: float, lateral: float, side: float, lift: float) -> Vector3:
	var ring := profile_ring(x)
	var z := minf(lateral,ring[3].z-.008)
	for index in range(4,ring.size()):
		var a := ring[index-1]
		var b := ring[index]
		if z >= b.z:
			var y := lerpf(a.y,b.y,clampf(inverse_lerp(a.z,b.z,z),0.0,1.0))
			return Vector3(x,y+lift,z*side)
	return Vector3(x,ring[-1].y+lift,0)


static func side_lamp(tool: SurfaceTool, side: float, span: Vector2, heights: Vector2, lift: float) -> void:
	for i in range(7):
		var t0 := i/7.0
		var t1 := (i+1)/7.0
		var x0 := lerpf(span.x,span.y,t0)
		var x1 := lerpf(span.x,span.y,t1)
		var high0 := minf(heights.y,profile_at(x0).w-.032)
		var high1 := minf(heights.y,profile_at(x1).w-.032)
		for j in range(6):
			var h0 := j/6.0
			var h1 := (j+1)/6.0
			panel(tool,[side_point(x0,lerpf(heights.x,high0,h0),side,lift),
				side_point(x1,lerpf(heights.x,high1,h0),side,lift),
				side_point(x1,lerpf(heights.x,high1,h1),side,lift),
				side_point(x0,lerpf(heights.x,high0,h1),side,lift)],Vector3(0,0,side))


static func side_point(x: float, y: float, side: float, lift: float) -> Vector3:
	var ring := profile_ring(x)
	for index in range(3,ring.size()):
		var a := ring[index-1]
		var b := ring[index]
		if y <= b.y:
			var z := lerpf(a.z,b.z,clampf(inverse_lerp(a.y,b.y,y),0.0,1.0))
			return Vector3(x,y,side*(z+lift))
	return Vector3(x,y,side*lift)


static func surface(material: Material) -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	return tool


static func panel(tool: SurfaceTool, vertices: Array[Vector3], face: Vector3) -> void:
	var ring := PackedVector3Array()
	for vertex in vertices:
		var formed := rounded_bumper(vertex)
		if not ring.has(formed):
			ring.append(formed)
	if ring.size() < 3:
		return
	if (ring[1]-ring[0]).cross(ring[2]-ring[0]).dot(face) > 0:
		ring.reverse()
	tool.add_triangle_fan(ring)


static func rounded_bumper(point: Vector3) -> Vector3:
	# Curve the cheeks and roll the lower lip in. Trim uses the same transform.
	var front := point.x < 0
	var end_weight := smoothstep(1.72 if front else 1.75,LENGTH*.5,absf(point.x))
	var cheek := pow(absf(point.z)/.8625,2.0)
	var roll := 1.0-smoothstep(.33,.56,point.y)
	var tuck := (.22 if front else .157)*cheek+(.102 if front else .087)*roll
	return Vector3(point.x-signf(point.x)*tuck*end_weight,point.y,point.z)


static func stroke(tool: SurfaceTool, a: Vector3, b: Vector3, face: Vector3, width: float) -> void:
	var across := (b-a).cross(face).normalized()*width*.5
	panel(tool,[a-across,b-across,b+across,a+across],face)


static func attach(root: Node3D, tool: SurfaceTool, title: String) -> void:
	tool.index()
	tool.generate_normals()
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = tool.commit()
	root.add_child(node)
