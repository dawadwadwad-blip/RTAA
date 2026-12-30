extends "res://tools/grace_crossing.gd"
## OSM 753714185. Local origin at the projected intersection of the two street walls.
const BASE := Vector3(53.16,44.70,-497.10)
const SAND := "brick:#bfae94"
const SLATE := "turret_slate"
const LIME := "paint:#daccac"
const EAVE := 9.42
const FLOOR := 1.18
const BEAM := 4.94

func build_corner() -> Node3D:
	root = Node3D.new()
	root.name = "PrincessAnneCorner"
	_front()
	_mosby()
	_roof()
	_porch()
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	return root

func _reset() -> void:
	frame = Transform3D(Basis.IDENTITY,BASE)

func _edge(a: Vector2,b: Vector2) -> float:
	var axis := Vector3(b.x-a.x,0,b.y-a.y).normalized()
	frame = Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),BASE+Vector3(a.x,0,a.y))
	return a.distance_to(b)

func _brick(a: Vector2,b: Vector2) -> float:
	var w := _edge(a,b)
	box(SAND,Vector3(w/2,4.48,0),Vector3(w+0.025,11.1,0.105))
	box(STONE,Vector3(w/2,0.29,0.07),Vector3(w,1.72,0.1))
	box(LIME,Vector3(w/2,FLOOR,0.1),Vector3(w,0.13,0.19))
	_eaves(w,EAVE)
	return w

func _eaves(w: float,y: float) -> void:
	for part in [[-0.37,0.16,0.2],[-0.11,0.14,0.46],[0.01,0.09,0.54]]:
		box(LIME,Vector3(w/2,y+part[0],part[2]/2),Vector3(w+0.045,part[1],part[2]))
	var count := maxi(1,roundi(w/0.52))
	for i in count:
		box(WHITE,Vector3(w*(i+0.5)/count,y-0.24,0.25),Vector3(0.14,0.21,0.32))

func _light(x: float,y: float,w: float,h: float) -> void:
	pane(x,y,h,w,LIME,false,false,false,"sash_reflection_low",0.015,true)
	box(STONE,Vector3(x,y-0.085,0.15),Vector3(w+0.26,0.13,0.23))
	box(LIME,Vector3(x,y+h+0.1,0.12),Vector3(w+0.24,0.14,0.19))
	box("sash_glass",Vector3(x,y+h*0.76,0.19),Vector3(w-0.06,h*0.43,0.025))

func _entry(x: float,y: float) -> void:
	box(LIME,Vector3(x,y+1.52,0.1),Vector3(1.62,3.04,0.21))
	box("shutter",Vector3(x,y+1.49,0.22),Vector3(1.35,2.95,0.09))
	for dx in [-0.31,0.31]:
		box("dark_store_glass",Vector3(x+dx,y+1.67,0.28),Vector3(0.53,1.49,0.055))
		box("street_green",Vector3(x+dx,y+0.48,0.28),Vector3(0.5,0.64,0.05))
	box("glass",Vector3(x,y+2.74,0.28),Vector3(1.23,0.31,0.05))
	box("wood_joint",Vector3(x+0.1,y+1.08,0.35),Vector3(0.06,0.24,0.09))

func _front() -> void:
	_brick(Vector2(2.18,-0.035),Vector2(10.5,0.11))
	_entry(6.55,FLOOR)
	_light(4.98,1.56,0.84,2.53)
	for i in 3:
		_light(5.32+i*0.91,5.83,0.72,1.98)
	for i in 18:
		var a := PI*i/18
		var b := PI*(i+1)/18
		var c := Vector3(6.23,7.88,0.18)
		bar(c+Vector3(cos(a)*1.5,sin(a)*1.07,0),c+Vector3(cos(b)*1.5,sin(b)*1.07,0),LIME,0.17,0.23)
		face([c,c+Vector3(cos(a)*1.4,sin(a)*0.96,0),c+Vector3(cos(b)*1.4,sin(b)*0.96,0)],"glass")
		if i%3==0: detail_rod(c,c+Vector3(cos(a)*1.45,sin(a),0),LIME,0.045)
	_brick(Vector2(0,-2.37),Vector2(0.57,-1.03))
	_brick(Vector2(0.57,-1.03),Vector2(2.23,-0.035))
	# Three full-height sash faces below a curved cornice.
	var bow := [Vector2(1.27,-0.49),Vector2(2.67,1.08),Vector2(4.52,1.08),Vector2(6.08,0.01)]
	for i in 3:
		var w := _brick(bow[i],bow[i+1])
		_light(w/2,1.56,1.04,2.63)
		_light(w/2,5.72,1.08,2.57)
		for y in [5.41,8.66]:
			box(LIME,Vector3(w/2,y,0.1),Vector3(w+0.09,0.13,0.22))
	_reset()
	_gable(3.62,5.96,1.67,2.42,5.8)
	_brick(Vector2(10.5,0.11),Vector2(10.63,-7.2))
	for x in [2.5,5.43]:
		_light(x,5.78,0.95,2.32)

func _gable(x: float,w: float,z: float,rise: float,depth: float) -> void:
	var apex := Vector3(x,EAVE+rise,z)
	var back := Vector3(0,0,-depth)
	for side: float in [-1,1]:
		var foot := Vector3(x+side*w/2,EAVE,z)
		face([foot,apex,foot+back],SLATE)
		face([apex,apex+back,foot+back],SLATE)
		detail_rod(foot,apex,WHITE,0.19)
		detail_rod(foot+Vector3.UP*0.16,apex+Vector3.UP*0.16,SLATE,0.095)
	trimmed_pediment(x,w,EAVE,rise,z,LIME,WHITE)
	trimmed_pediment(x,w*0.72,EAVE+0.17,rise*0.69,z+0.09,SLATE,WHITE)
	box(LIME,Vector3(x,EAVE-0.09,z-0.89),Vector3(w,0.28,2.04))
	box(WHITE,Vector3(x,EAVE,z),Vector3(w+0.12,0.14,0.34))
	for j in 12:
		box(LIME,Vector3(x+w*((j+0.5)/12-0.5),EAVE-0.29,z-0.12),Vector3(0.14,0.16,0.35))
	for dx in [-0.32,0.32]:
		pane(x+dx,EAVE+0.25,0.69,0.51,WHITE,false,false,false,"dark_store_glass",z+0.1)
	box("iron",apex,Vector3(0.065,0.57,0.065))

func _mosby() -> void:
	_brick(Vector2(0.74,-21.59),Vector2(-0.05,-2.36))
	for x in [8.87,12.21,15.16,17.73]:
		_light(x,5.68,1.03,2.44)
		_light(x,1.82,0.96,2.23)
	_entry(7.11,0.92)
	_light(7.11,5.36,1.16,2.78)
	box(LIME,Vector3(7.11,5.19,0.59),Vector3(2.16,0.23,1.31))
	_rail(6.1,8.12,5.29,1.14)
	for dx in [6.16,8.06]:
		box(LIME,Vector3(dx,2.96,0.97),Vector3(0.15,4.3,0.15))
		detail_rod(Vector3(dx,6.15,0.12),Vector3(dx,6.15,1.14),WHITE,0.09)
	for i in 4:
		box(STONE,Vector3(7.11,0.52-i*0.16,0.78+i*0.3),Vector3(1.98,0.79,1.44))
	_gable(11.83,5.6,1.23,2.14,5.7)
	var bay := [Vector2(0.78,-21.65),Vector2(-0.91,-20.54),Vector2(-0.99,-17.95),Vector2(0.56,-16.24)]
	for i in 3:
		var w := _brick(bay[i],bay[i+1])
		for y in [1.94,5.75]: _light(w/2,y,1.05,2.31)
	_brick(Vector2(-0.9,-25.99),Vector2(-1.12,-21.54))
	for y in [1.76,5.82]: _light(2.64,y,1.06,2.25)
	_brick(Vector2(-1.12,-21.54),Vector2(0.78,-21.65))
	_reset()
	for y in [1.1,5.15,9.24]:
		box(LIME,Vector3(-1.92,y,-23.91),Vector3(1.99,0.22,4.41))
		if y>6: continue
		_edge(Vector2(-2.72,-26.04),Vector2(-2.72,-21.76))
		_rail(0,4.28,y+0.12,0)
		for x in [0.09,2.14,4.19]:
			box(WHITE,Vector3(x,y+2.03,0),Vector3(0.16,4.07,0.16))
		_reset()

func _roof() -> void:
	_reset()
	var rim := [Vector2(-0.53,0.62),Vector2(11.07,0.62),Vector2(11.07,-25.97),Vector2(-1.53,-25.97),Vector2(-1.53,-16.97),Vector2(-0.53,-16.24)]
	var front := Vector3(5.24,12.17,-4.53)
	var rear := Vector3(5.24,12.17,-20.12)
	for i in rim.size():
		var j := (i+1)%rim.size()
		var a := Vector3(rim[i].x,EAVE,rim[i].y)
		var b := Vector3(rim[j].x,EAVE,rim[j].y)
		var peak := front if i in [0,1,5] else rear
		face([a,b,peak],SLATE)
		if i in [1,5]: face([a if i==5 else b,front,rear],SLATE)
		detail_rod(a,b,"roof",0.13)
		# Skirt covers the top of the existing flat proxy.
		var offset := (b-a).normalized().cross(Vector3.UP)*-0.39
		quad(a,b,a+offset+Vector3.UP*0.68,b+offset+Vector3.UP*0.68,SLATE)
		var prev: Vector2 = rim[(i+rim.size()-1)%rim.size()]
		var prev_dir := (a-Vector3(prev.x,EAVE,prev.y)).normalized()
		var last_offset := prev_dir.cross(Vector3.UP)*-0.39
		face([a,a+offset+Vector3.UP*0.68,a+last_offset+Vector3.UP*0.68],SLATE)
	detail_rod(front,rear,"roof",0.16)
	for p in [Vector3(-0.39,9.83,-19.54),Vector3(2.1,10.48,-6.82),Vector3(8.72,10.58,-15.07)]:
		box(SAND,p,Vector3(0.85,4.83,0.81))
		for y in [2.04,2.38]:
			box(LIME,p+Vector3.UP*y,Vector3(1.01,0.17,0.96))

func _rail(a: float,b: float,y: float,z: float) -> void:
	for dy in [0.13,0.91]:
		box(WHITE,Vector3((a+b)/2,y+dy,z),Vector3(b-a,0.105,0.14))
	var count := maxi(2,roundi((b-a)/0.157))
	for i in count:
		var x := lerpf(a,b,(i+0.5)/count)
		box(WHITE,Vector3(x,y+0.52,z),Vector3(0.053,0.74,0.061))
		box(LIME,Vector3(x,y+0.41,z),Vector3(0.078,0.17,0.078))

func _porch() -> void:
	var path := [Vector2(-1.98,-8.33),Vector2(-1.98,-5.38),Vector2(-1.98,-2.42)]
	for i in range(1,17):
		var a := PI*0.5*i/16
		path.append(Vector2(3.1-5.08*cos(a),-2.42+5.08*sin(a)))
	path.append_array([Vector2(6.86,2.66),Vector2(10.32,2.66),Vector2(10.32,0)])
	var pivot := Vector3(3.75,0,-3.2)
	for i in path.size()-1:
		_reset()
		var a := Vector3(path[i].x,0,path[i].y)
		var b := Vector3(path[i+1].x,0,path[i+1].y)
		var lip := (b-a).normalized().cross(Vector3.UP)*0.31
		var top := Vector3.UP*(BEAM+0.28)
		face([a+top+lip,b+top+lip,pivot+top+Vector3.UP*0.96],SLATE)
		face([a+Vector3.UP*FLOOR,b+Vector3.UP*FLOOR,pivot+Vector3.UP*FLOOR],"wood_joint")
		face([a+Vector3.UP*(BEAM-0.16),b+Vector3.UP*(BEAM-0.16),pivot+Vector3.UP*(BEAM-0.16)],"wood")
		var w := _edge(path[i],path[i+1])
		box(LIME,Vector3(w/2,BEAM,0),Vector3(w+0.06,0.34,0.52))
		box(WHITE,Vector3(w/2,BEAM+0.2,0.04),Vector3(w+0.11,0.12,0.67))
		box("wood_joint",Vector3(w/2,BEAM-0.19,0.03),Vector3(w+0.06,0.09,0.48))
		box(LIME,Vector3(w/2,FLOOR-0.11,0),Vector3(w+0.06,0.23,0.28))
		box("shutter",Vector3(w/2,0.36,-0.1),Vector3(w+0.03,1.23,0.1))
		_lattice(w)
		box(STONE,Vector3(w/2,0.035,0),Vector3(w+0.026,0.18,0.14))
		if i!=19: _rail(0,w,FLOOR,0)
		if i in [0,1,2,10,18,19,20]:
			box(SAND,Vector3(0,0.92,0),Vector3(0.63,2.32,0.63))
			box(LIME,Vector3(0,2.05,0),Vector3(0.73,0.15,0.73))
			for dx in [-0.166,0.166]:
				turned_detail(Vector3(dx,3.46,0),2.71,0.112,0.084,WHITE)
				for y in [2.18,4.69]:
					box(LIME,Vector3(dx,y,0),Vector3(0.27,0.17,0.27))
	_reset()
	for i in 10:
		var y := FLOOR-0.16*i
		var z := 2.75+i*0.295
		box(RED,Vector3(8.59,y/2-0.43,z),Vector3(2.46,y+0.8,0.32))
		box("brick:#a05641",Vector3(8.59,y-0.04,z),Vector3(2.48,0.086,0.33))
		for side: float in [-1,1]:
			var x := 8.59+side*1.33
			var cap := 1.37-0.34*floori(i/2.0)
			box(STONE,Vector3(x,cap/2-0.28,z),Vector3(0.32,cap+0.84,0.32))
			if i%2==0: box(LIME,Vector3(x,cap+0.17,z+0.148),Vector3(0.39,0.09,0.61))

func _lattice(w: float) -> void:
	for j in range(-5,ceili(w/0.17)+1):
		var x := j*0.17
		var a := maxf(0,-x)
		var b := minf(0.8,w-x)
		if b<=a: continue
		for sign_y: float in [-1,1]:
			detail_rod(Vector3(x+a,0.53+(a-0.4)*sign_y,0),Vector3(x+b,0.53+(b-0.4)*sign_y,0),"wood_joint",0.025)
