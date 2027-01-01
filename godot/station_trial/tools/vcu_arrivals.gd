extends "res://tools/richmond_street_details.gd"
const Finish := preload("res://tools/downtown_materials.gd")
## Street elevations use the clockwise XZ footprints from the campus survey.
const WEST := "brick:#824c3e"
const CLAY := "brick:#965744"
const BUFF := "paint:#bfaa8e"
const PANEL := "paint:#b7b2a8"
const TEAL := "paint:#487483"
const PALE := "paint:#729aa5"
const GLASS := "dark_store_glass"
const ALLOY := "aluminum"
const STONE := "stone"
const PATINA := "turret_copper"
const TRIM := "trim"

var pavement := PackedVector3Array()

func build(sites: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "HospitalFrontages"
	var west: Dictionary = sites["West Hospital"]
	var loop: Array = west.pts
	for i in loop.size():
		var width := _edge(loop,i,west.y_avg)
		_wing(width,west.h,i)
	_crown(Vector3(-783.9,west.y_avg+west.h,-897.45))
	# Facades for Gateway, Critical Care & Main Hospital signage are replaced by
	# vcu_main_hospital_campus.gd; preserve forecourt/sidewalk collision only.
	_edge(sites["Gateway Building"].pts,10,46.89)
	_gateway_walk()
	_edge(sites["Critical Care Hospital"].pts,0,47.18)
	_clay_walk()
	if sites.has("White House of the Confederacy"):
		_clay_neighbor(sites["White House of the Confederacy"])
	var body := StaticBody3D.new()
	body.name = "HospitalForecourts"
	body.collision_layer = 17
	body.collision_mask = 0
	var surface := ConcavePolygonShape3D.new()
	surface.backface_collision = true
	surface.set_faces(pavement)
	var collider := CollisionShape3D.new()
	collider.shape = surface
	body.add_child(collider)
	root.add_child(body)
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	for child in root.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 480.0
	Finish.dress(root,materials,{
		BUFF: Finish.panels("b99875"), PANEL: Finish.panels("a59f94"),
		TEAL: Finish.glass("2e5264",0.61), PALE: Finish.glass("446777",0.63),
		GLASS: Finish.glass("192b37",0.24), "sash_glass": Finish.glass("334959",0.44),
		STONE: Finish.cut_stone("ab9e8a"), PATINA: Finish.copper(),
		WEST: Finish.brick("c6a593"), CLAY: Finish.brick("e1b59c")
	})
	return root

func _edge(loop: Array,i: int,grade: float) -> float:
	var p: Array = loop[i]
	var q: Array = loop[(i+1)%loop.size()]
	var a := Vector3(p[0],grade,p[1])
	var b := Vector3(q[0],grade,q[1])
	var axis := a.direction_to(b)
	frame = Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),(a+b)*0.5)
	return a.distance_to(b)

func _b(key: String,x: float,y: float,z: float,w: float,h: float,d: float) -> void:
	box(key,Vector3(x,y,z),Vector3(w,h,d))

func _sign(text: String,x: float,y: float,z: float,scale_m: float,color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 80
	label.pixel_size = scale_m
	label.outline_size = 0
	label.modulate = color
	label.transform = frame.translated_local(Vector3(x,y,z))
	label.visibility_range_end = 155
	own(label)

func _wing(w: float,h: float,i: int) -> void:
	skin(w,-5.0,h+1.13,WEST)
	band(w,-0.66,STONE,3.3,0.17)
	for y in [1.1,5.21,h-8.1,h-1.46,h+1.14]:
		band(w,y,STONE,0.15,0.22)
	var count := maxi(1,roundi(w/3.13))
	var pitch := w/count
	for j in count:
		var x := (j+0.5)*pitch-w/2
		var portal := i==8 and j==count/2
		_b(WEST,x-pitch/2+0.16,h/2,0.14,0.38,h+1.43,0.3)
		if not portal: _sash_pair(x,2.86,1.58,2.91)
		for k in 16:
			if portal and k==0: continue
			var cy := 6.95+k*3.58
			var width := 1.32 if k<14 else 1.5
			_b("iron",x,cy,0.08,width+0.19,2.1,0.12)
			_b("sash_glass" if (i*11+j*7+k*3)%8<3 else GLASS,x,cy,0.155,width,1.91,0.045)
			_b(ALLOY,x,cy+0.13,0.195,width,0.055,0.05)
			_b(STONE,x,cy-1.09,0.16,width+0.31,0.14,0.22)
			if k<4:
				for side: float in [-1,1]:
					_b(WEST,x+side*(width/2+0.135),cy,0.17,0.2,2.15,0.4)
				_b("iron",x,cy+0.98,0.23,width+0.07,0.15,0.28)
				_b(STONE,x,cy-1.13,0.29,width+0.48,0.15,0.42)
			if k>=14: _b(STONE,x,cy+1.11,0.18,width+0.35,0.17,0.28)
		if i%4==0:
			_b(WEST,x,h+1.47,0,1.23,1.02,0.7)
			_b(STONE,x,h+2.0,0,1.32,0.13,0.78)
	if i==8:
		_b(STONE,0,4.65,0.29,5.2,9.42,0.59)
		_b("iron",0,4.35,0.62,3.55,8.45,0.12)
		for side: float in [-1,1]:
			_b(TRIM,2.11*side,4.44,0.69,0.43,8.87,0.46)
			_b(GLASS,0.8*side,1.85,0.73,1.46,2.97,0.1)
			for k in 7:
				detail_rod(Vector3(0,4.63+k*0.54,0.79),Vector3(1.59*side,3.75+k*0.54,0.79),"wood_joint",0.071)
		for k in 5:
			_b(STONE,0,0.28-k*0.15,1.08+k*0.33,4.71,0.27,0.4)
		_sign("1200",0,8.93,0.83,0.008,Color("302620"))

func _sash_pair(x: float,y: float,w: float,h: float) -> void:
	_b("iron",x,y,0.11,w+0.14,h+0.15,0.13)
	for side: float in [-1,1]:
		_b(STONE,x+side*(w/2+0.13),y,0.18,0.18,h+0.26,0.42)
	_b(STONE,x,y-h/2-0.08,0.27,w+0.52,0.18,0.54)
	_b("iron",x,y+h/2,0.21,w+0.09,0.13,0.29)
	_b("sash_glass",x,y,0.2,w,h,0.07)
	_b(ALLOY,x,y,0.25,0.064,h,0.056)
	_b(ALLOY,x,y+0.06,0.25,w,0.061,0.056)

func _crown(base: Vector3) -> void:
	var axis := Vector3(0.788,0,0.616).normalized()
	var basis := Basis(axis,Vector3.UP,axis.cross(Vector3.UP))
	frame = Transform3D(basis,base)
	for step in [[20.4,1.68,3.36],[17.2,5.22,3.72],[14.8,9.19,4.23]]:
		var w: float = step[0]
		var y: float = step[1]
		var h: float = step[2]
		_b(WEST,0,y,0,w,h,w)
		_b(PATINA,0,y+h/2,0,w+0.53,0.31,w+0.53)
		for side in 4:
			frame = Transform3D(basis.rotated(Vector3.UP,side*PI/2),base)
			for j in 5:
				var x := (j-2)*2.57
				_b(GLASS,x,y,w/2+0.07,1.27,1.98,0.18)
				_b(STONE,x,y-1.06,w/2+0.13,1.56,0.14,0.33)
				_b(WEST,x-1.03,y,w/2+0.11,0.44,h,0.36)
			frame = Transform3D(basis,base)
	for side in 4:
		frame = Transform3D(basis.rotated(Vector3.UP,side*PI/2),base)
		quad(Vector3(-7.73,11.36,7.73),Vector3(7.73,11.36,7.73),Vector3(-3,15.1,3),Vector3(3,15.1,3),PATINA)
		for k in 13:
			var t := k/6.0-1.0
			detail_rod(Vector3(t*7.73,11.36,7.73),Vector3(t*3,15.1,3),"turret_copper_edge",0.093)
	_b("roof",0,15.59,0,5.96,1.0,5.96)
	_b(PATINA,0,16.2,0,6.43,0.36,6.43)
	_b("iron",0,17.02,0,0.12,1.5,0.12)

# Projected curtain wall with inset transoms and distinct glass units.
func _grid(x: float,y: float,z: float,w: float,h: float,n: int,levels: int) -> void:
	_b("iron",x,y+h/2,z-0.17,w,h,0.34)
	var pitch := w/n
	var dy := h/levels
	for i in n:
		for j in levels:
			var cx := x-w/2+(i+0.5)*pitch
			var cy := y+(j+0.5)*dy
			_b(PALE if (i+2*j)%5==1 else TEAL,cx,cy,z+0.03,pitch-0.07,dy-0.08,0.07)
		_b(ALLOY,x-w/2+i*pitch,y+h/2,z+0.11,0.093,h,0.17)
	for j in levels+1:
		_b(ALLOY,x,y+j*dy,z+0.11,w,0.1,0.17)
		if j>0:
			_b("iron",x,y+j*dy-0.12,z+0.076,w,0.15,0.055)
			_b("roof_trim",x,y+j*dy+0.07,z+0.16,w,0.038,0.21)

func _doors(x: float,z: float) -> void:
	_b("iron",x,1.61,z,4.8,3.44,0.28)
	for i in 4:
		var dx := x+(i-1.5)*1.13
		_b(GLASS,dx,1.56,z+0.18,1.06,3.05,0.09)
		_b(ALLOY,dx,1.13,z+0.26,1.11,0.11,0.064)
		_b(TEAL,dx,1.43,z+0.26,1.11,0.12,0.064)
		for side: float in [-1,1]:
			_b(ALLOY,dx+side*0.51,1.58,z+0.26,0.053,3.06,0.094)
		_b("iron",dx,0.11,z+0.26,1.08,0.16,0.1)
	_b(ALLOY,x,3.32,z+0.22,4.89,0.22,0.26)

func _gateway(w: float) -> void:
	_gateway_walk()
	skin(w,-4.6,47.6,PANEL)
	for i in 24: band(w,1.94*i,"roof_trim",0.048,0.118)
	for x in [-23.2,-15.6,16.3,23.1]:
		_grid(x,0,0.36,4.12,10.65,3,4)
		_grid(x,12,0.37,4.12,31.5,3,16)
	_grid(-0.7,-0.14,0.43,24.2,6.38,16,3)
	_grid(-0.7,7.21,0.5,24.2,10.82,16,6)
	for x in [-6.7,4.84]: _doors(x,0.72)
	_grid(-0.7,18.27,1.24,37.6,23.42,22,12)
	_grid(-0.7,42.12,0.58,37.6,4.19,22,2)
	for x in [-19.65,-11.9,10.5,18.23]:
		_b(PANEL,x,31.68,0.74,0.51,29.15,1.71)
	for y in [18.12,41.89,46.56]:
		_b(ALLOY,-0.7,y,1.02,38.44,0.38,2.82)
	# Glass lift bay beside the east pier.
	_grid(16.3,11.96,1.61,4.37,27.44,3,14)
	for side: float in [-1,1]:
		_b(TEAL,16.3+side*2.2,25.68,0.86,0.12,27.44,1.56)
	_b(ALLOY,16.3,11.89,0.79,4.66,0.31,1.85)
	_b(PANEL,-0.7,6.65,0.59,25.5,1.17,1.19)
	_sign("VCU Health    |    Gateway Building",-0.7,6.7,1.23,0.013,Color("1a3039"))
	for j in 17:
		var x := -15.9+j*1.91
		_b(ALLOY,x,5.74,3.03,0.16,0.31,6.11)
		if j<16: _b("sash_glass",x+0.955,5.84,3.03,1.77,0.08,5.92)
		if j%2==0: detail_rod(Vector3(x,7.82,0.77),Vector3(x,5.86,5.91),ALLOY,0.076)
	_b(TRIM,-0.62,5.71,6.02,30.94,0.37,0.24)
	_b(TEAL,-0.62,5.29,6.02,30.94,0.54,0.17)
	_sign("MAIN ENTRANCE",-0.62,5.29,6.14,0.0066,Color.WHITE)
	for x in [-20.3,20.2]:
		_b(STONE,x,0.03,1.5,5.6,1.69,2.32)
		_b(TRIM,x,0.91,1.5,5.82,0.2,2.48)
	for x in [-11.3,-9.4,-3.5,1.3,8.8,10.7]:
		_b("iron",x,0.42,4.41,0.16,1.44,0.16)
		_b("wood",x,1.06,4.41,0.17,0.12,0.17)

func _critical(w: float) -> void:
	# East Clay approach falls away at the end of the block.
	_clay_walk()
	skin(w,-14.0,37.21,BUFF)
	band(w,6.77,CLAY,13.65,0.21)
	for j in 3:
		var y := 15.63+4.18*j
		for k in 17:
			var x := (k-8)*3.04
			if absf(x)<4.8: continue
			_sash_pair(x,y,1.54,1.56)
		band(w,y-1.62,"roof_trim",0.063,0.23)
	_grid(0,13.22,0.59,9.73,13.12,6,6)
	_grid(0,26.57,0.51,w-0.16,10.51,32,6)
	for y in [13.69,26.52,37.11]: band(w,y,TRIM,0.28,0.66)
	for i in range(-5,6):
		var x := i*4.86
		_grid(x,-0.05,0.49,4.36,5.86,3,3)
		_b(CLAY,x-2.31,4.79,0.47,0.51,14.73,1.02)
		if abs(i)>1: _grid(x,7.17,0.34,2.63,4.14,2,2)
	for x in [-6.88,6.88]:
		_b(CLAY,x,5.21,1.01,1.58,17.12,2.11)
		_b(STONE,x,0.41,1.07,1.78,1.75,2.32)
	_b(CLAY,0,9.73,0.99,13.1,7.91,2.02)
	_grid(0,7.68,2.08,5.93,3.92,4,2)
	_b(PANEL,0,12.79,2.08,14.03,1.83,0.27)
	_sign("VCU Health    MCV Medical Center",0,12.83,2.29,0.0098,Color("242c31"))
	_sign("CRITICAL CARE HOSPITAL",0,7.04,2.08,0.0091,Color("fff5d7"))
	_doors(0,0.79)
	_b("roof",0,5.76,2.95,13.38,0.25,5.97)
	_b("paint:#a92426",0,5.47,5.91,13.42,0.62,0.21)
	_sign("EMERGENCY",0,5.47,6.06,0.0067,Color.WHITE)
	for x in [-5.72,-4.57,4.57,5.72]:
		_b("iron",x,0.21,4.48,0.19,1.89,0.19)
		_b("wood",x,1.04,4.48,0.21,0.12,0.21)

func _main_signs(main: Dictionary) -> void:
	for i in [32,34]:
		var w := _edge(main.pts,i,main.y_avg+main.h-5.03)
		_b("iron",0,0,0.27,w*0.74,3.51,0.37)
		_b("paint:#e7ac20",0,-1.57,0.51,w*0.74,0.22,0.15)
		_sign("VCU Health",0,0.19,0.57,0.031,Color("ffc341"))

func _strip(x0: float,x1: float,z0: float,z1: float,y0: float,y1: float,y2: float,y3: float,key: String) -> void:
	var a := Vector3(x0,y0,z0)
	var b := Vector3(x1,y1,z0)
	var c := Vector3(x0,y2,z1)
	var d := Vector3(x1,y3,z1)
	quad(c,d,a,b,key)
	for point: Vector3 in [c,a,d,a,b,d]:
		pavement.append(frame*point)

func _gateway_walk() -> void:
	# From the entrance sill to the surveyed Marshall Street road edge.
	var offsets := [-28.0,-22.0,-15.0,-11.0,-6.0,0.0,6.0,12.0,18.0,26.5]
	var levels := [47.54,47.4,47.16,47.02,46.89,46.78,46.78,46.62,46.0,45.52]
	for i in range(offsets.size()-1):
		var a: float = offsets[i]
		var b: float = offsets[i+1]
		var u: float = levels[i]-46.89
		var v: float = levels[i+1]-46.89
		_strip(a,b,-0.2,4.98,-0.025,-0.025,u*0.52,v*0.52,"coping")
		_strip(a,b,4.98,10.14,u*0.52,v*0.52,u-0.016,v-0.016,"brick:#925e47")
	for x in [-20.3,20.2]:
		_b("street_green",x,1.12,1.52,5.39,0.37,1.97)
		for j in 6:
			_b("shutter",x-2.05+0.82*j,1.34+(j%2)*0.065,1.41,0.79,0.32,1.19)

func _clay_walk() -> void:
	# Clay ends diagonally across the drop-off. Keep the landing level at the doors.
	for interval in [[-27.5,-17.2],[-17.2,-7.2],[-7.2,7.2],[7.2,19.0],[19.0,27.5]]:
		var a: float = interval[0]
		var b: float = interval[1]
		_strip(a,b,-0.21,5.14,-0.02,-0.02,0.015,0.015,"coping")
		_strip(a,b,5.14,12.55,0.015,0.015,0.175,0.175,"roof" if a<7 and b> -17 else CLAY)
		_strip(a,b,12.55,18.97,0.175,0.175,0.302,0.302,"roof" if a == -17.2 else CLAY)
	# The base terrain ends before Clay. Tie the two verges to the road profile
	# without spanning either traffic lane or crossing North 12th.
	for run in [[18.97,29.6,0.302,0.94],[29.6,49.51,0.94,2.16]]:
		for span in [[-27.5,-16.37],[-6.7,0.4],[0.4,17.2]]:
			_strip(span[0],span[1],run[0],run[1],run[2],run[2],run[3],run[3],"paint:#5b6943" if span[0]!=-6.7 else CLAY)
	for x in [-5.7,5.7]:
		_b("paint:#ebba38",x,0.055,6.27,0.14,0.036,2.16)
	for x in [11.5,20.6,-22.3]:
		_b("industrial_stone",x,0.49,4.58,5.43,1.0,2.87)
		_b("street_green",x,1.12,4.58,5.27,0.43,2.75)
		_b("iron",x,2.98,4.58,0.14,4.21,0.14)
		_b("lamp_glass",x,5.12,4.58,0.43,0.61,0.43)
		_b("iron",x,5.47,4.58,0.6,0.14,0.6)

# The pale historic building flanks the East Clay approach.
func _clay_neighbor(site: Dictionary) -> void:
	for side in 4:
		var w := _edge(site.pts,side,site.y_avg)
		skin(w,-3.1,site.h+0.84,"paint:#d1c9b8")
		for y in [0.6,5.27,14.78,16.53,17.4]:
			band(w,y,TRIM,0.19,0.39)
		for j in int(w/0.45):
			_b(TRIM,-w/2+0.2+j*0.45,16.31,0.21,0.18,0.32,0.29)
		var bays := 5 if w>20 else 3
		for j in bays:
			var x := (j+0.5)*w/bays-w/2
			for k in 3:
				var door := side==1 and j==2 and k==0
				var y := 1.04+k*4.47
				var h := 3.49 if door else 2.62
				pane(x,y,h,1.57,TRIM,door,false,false,"shutter" if door else "sash_glass",0.02,true)
				_b(TRIM,x,y+h+0.22,0.16,2.08,0.21,0.35)
				if not door:
					for dx in [-0.26,0.26]: _b(TRIM,x+dx,y+h/2,0.23,0.038,h,0.036)
					for dy in [0.64,1.95]: _b(TRIM,x,y+dy,0.23,1.58,0.042,0.036)
		if side!=1: continue
		_b(TRIM,0,4.97,1.05,4.27,0.47,2.42)
		_b(STONE,0,0.18,1.01,4.04,1.76,2.16)
		for dx in [-1.62,1.62]:
			turned_detail(Vector3(dx,2.93,1.85),3.87,0.205,0.159,TRIM)
			for y in [1.17,4.63]: _b(TRIM,dx,y,1.85,0.54,0.27,0.54)
			detail_rod(Vector3(dx,1.92,2.08),Vector3(dx,1.37,3.5),"iron",0.063)
		for j in 5:
			_b(STONE,0,0.82-j*0.146,2.22+j*0.29,3.52,0.29,0.32)
