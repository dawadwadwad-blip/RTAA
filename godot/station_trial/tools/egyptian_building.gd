extends "res://tools/civic_landmarks.gd"
## Virginia DHR 127-0087, 2012 and 2022 elevations. Local X runs down Broad.
const OCHRE := "paint:#c69c72"
const SAND := "paint:#dfb98f"
const RECESS := "paint:#947252"
const SEAM := "paint:#705034"

func build(site: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "EgyptianBuilding"
	var a := Vector3(site.pts[0][0],site.y_avg,site.pts[0][1])
	var b := Vector3(site.pts[4][0],site.y_avg,site.pts[4][1])
	var axis := a.direction_to(b)
	var basis := Basis(axis,Vector3.UP,axis.cross(Vector3.UP))
	var base := Transform3D(basis,(a+b)*0.5+basis.z*9.48)
	frame = base
	_b(OCHRE,0,8.02,0,24,21.12,18.96)
	_solid(Vector3(0,8.02,0),Vector3(24,21.12,18.96))
	_b(OCHRE,0,17.74,0,31.1,1.72,18.96)
	_b(ASH,0,-0.85,0,31.25,3.45,19.2)
	_solid(Vector3(0,-0.85,0),Vector3(31.25,3.45,19.2))
	for side in 4:
		var end := side%2==1
		frame = _wall(base,side,15.55 if end else 9.48)
		if end:
			_portico()
		else:
			for j in 6:
				_surround((j-2.5)*5.1,true)
		_cove(9.48 if end else 15.55)
	for key: String in boxes: bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	for child in root.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 450
	Finish.dress(root,materials,{
		OCHRE: Finish.cut_stone("997353"), SAND: Finish.cut_stone("b89069"),
		RECESS: Finish.cut_stone("78563e"), ASH: Finish.cut_stone("958875"),
		WINDOW: Finish.glass("222d31",0.19)
	})
	return root

func _cove(half: float) -> void:
	_b(SAND,0,18.49,0.12,half*2+0.44,0.23,0.46)
	for i in 9:
		var a := i/9.0
		var b := (i+1)/9.0
		var z := 0.14+0.87*a*a*a
		var next := 0.14+0.87*b*b*b
		var p := Vector3(half+z,18.56+a*1.72,z)
		var q := Vector3(half+next,18.56+b*1.72,next)
		quad(Vector3(-p.x,p.y,p.z),p,Vector3(-q.x,q.y,q.z),q,OCHRE)
	_b(SEAM,0,20.31,0.49,half*2+2.1,0.14,1.14)
	_b(SAND,0,20.18,-1.2,half*2,0.18,2.6)
	if half<10 and frame.basis.z.x>0: _b(RECESS,0,20.13,-15.55,18.95,0.24,31.1)

func _portico() -> void:
	_b(RECESS,0,8.78,-3.47,9.3,16.2,0.18)
	_b(BRONZE,0,2.42,-3.31,2.27,3.4,0.23)
	_b(SAND,0,4.24,-3.24,2.8,0.24,0.38)
	_b(BRONZE,0,9.3,-3.26,2.7,9.52,0.18)
	for j in 3: _lattice(0,6.12+j*3.26,-3.1)
	for j in 5:
		var step := Vector3(0,0.78-j*0.164,0.18+j*0.34)
		_b(ASH,0,step.y,step.z,8.64,0.18,0.38)
		_solid(step,Vector3(8.64,0.18,0.38))
	for s: float in [-1,1]:
		_b(OCHRE,6.94*s,8.83,-1.775,5.08,16.22,3.55)
		_solid(Vector3(6.94*s,8.83,-1.775),Vector3(5.08,16.22,3.55))
		_surround(s*6.94,false)
		_palm(1.65*s)
	_sun(0,17.67,0.1,1.0)

func _palm(x: float) -> void:
	var p := Vector3(x,0,-1.49)
	var body := StaticBody3D.new()
	body.transform = frame.translated_local(p+Vector3.UP*8.85)
	var collider := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 1.03
	cylinder.height = 16.0
	collider.shape = cylinder
	body.add_child(collider)
	root.add_child(body)
	_shaft(p+Vector3.UP*1.33,1.02,0.92,1.04,IVORY)
	_shaft(p+Vector3.UP*7.95,12.3,1.04,0.84,OCHRE)
	for y: float in [3.05,3.29,3.53,13.35,13.59,13.83]:
		var r := 1.12 if y<4 else 0.948
		_shaft(p+Vector3.UP*y,0.21,r,r,SAND)
	for j in 16:
		var v := Vector3(sin(j*TAU/16),0,cos(j*TAU/16))
		detail_rod(p+v*1.046+Vector3.UP*3.63,p+v*0.882+Vector3.UP*13.23,OCHRE,0.092)
		for s: float in [-1,1]:
			var prev := p+v*0.87+Vector3.UP*13.95
			for k in range(1,6):
				var t := k/5.0
				var q := p+v.rotated(Vector3.UP,s*t*0.16)*(0.87+0.56*t*t)+Vector3.UP*(13.95+2.33*t)
				detail_rod(prev,q,SAND,0.071)
				prev = q
	for j in 8:
		var t := j/8.0
		_shaft(p+Vector3.UP*(14.09+2.32*t),0.30,0.85+0.55*t*t,0.85+0.55*pow(t+0.125,2),RECESS)
	_shaft(p+Vector3.UP*16.31,0.14,1.46,1.46,SAND)
	_shaft(p+Vector3.UP*16.64,0.57,1.39,0.79,BRONZE)

func _sun(x: float,y: float,z: float,k: float) -> void:
	_disc(x,y,z+0.04,0.37*k,SAND)
	for s: float in [-1,1]:
		for row in 3:
			var prev := Vector3(x+s*0.32*k,y+(row-1)*0.15*k,z)
			for i in range(1,9):
				var t := i/8.0
				var q := Vector3(x+s*(0.32+t*(1.72-row*0.25))*k,y+((row-1)*0.15+0.6*t*t-0.29*t)*k,z)
				detail_rod(prev,q,RECESS,0.084*k)
				prev = q

func _surround(x: float,windows: bool) -> void:
	_b(RECESS,x,8.6,0.07,2.46,13.7,0.17)
	_b(OCHRE,x,8.6,0.17,2.24,13.42,0.15)
	for s: float in [-1,1]:
		detail_rod(Vector3(x+s*1.84,0.94,0.31),Vector3(x+s*1.52,15.97,0.31),OCHRE,0.63)
		_b(SAND,x+s*1.24,8.68,0.31,0.16,13.87,0.37)
	_b(SAND,x,15.52,0.31,2.74,0.23,0.47)
	_b(OCHRE,x,15.93,0.36,3.84,0.62,0.62)
	_b(SAND,x,16.29,0.45,3.98,0.16,0.84)
	_b(OCHRE,x,16.81,0.43,3.94,0.9,0.72)
	_b(GREEN,x,17.33,0.63,4.14,0.14,1.04)
	_sun(x,16.76,0.84,0.66)
	if windows:
		for j in 3: _lattice(x,4.26+4.65*j,0.32)
		for y: float in [6.58,11.23]:
			_b(RECESS,x,y,0.28,1.93,1.45,0.15)
			_b(OCHRE,x,y,0.37,1.72,1.23,0.1)

func _lattice(x: float,y: float,z: float) -> void:
	_b(WINDOW,x,y,z,1.94,2.77,0.13)
	for s: float in [-1,1]:
		_b(IVORY,x+s*0.99,y,z+0.09,0.09,2.86,0.17)
		for i in range(-5,6):
			var dx := i*0.39
			var lo := maxf(-1.38,(-0.96-dx)*2)
			var hi := minf(1.38,(0.96-dx)*2)
			if hi>lo:
				detail_rod(Vector3(x+s*(dx+lo/2),y+lo,z+0.11),Vector3(x+s*(dx+hi/2),y+hi,z+0.11),IVORY,0.033)
	for dy: float in [-1.38,0,1.38]:
		_b(IVORY,x,y+dy,z+0.1,2.05,0.082,0.14)
