extends "res://tools/richmond_street_details.gd"
## Old City Hall, Richmond. Dimensions in metres from the campus survey frame.
## The west and Broad elevations follow 3711.jpg and 3709.jpg respectively.
const Finish := preload("res://tools/downtown_materials.gd")
# Photo fit for the visible shaft. Keep the street datum and floor lines.
const SHAFT_WIDTH := 6.80
const SHAFT_SCALE := SHAFT_WIDTH / 7.56
const BELFRY_LIFT := 1.45
const SPIRE_BASE := 39.51
const SPIRE_HEIGHT := 18.12
const ROCK := "paint:#665f59"
const CUT := "paint:#89827c"
const BED := "paint:#716a68"
const SHADE := "paint:#353239"
const REVEAL := "paint:#474349"
const FRAME := "paint:#393439"
const LIGHT := "paint:#b6afa3"
const PANE := "dark_store_glass"
const BLUE := "sash_reflection_low"
const SLATE := "turret_slate"
const VERDIGRIS := "turret_copper"
const BRASS := "paint:#665d46"
const DIAL := "paint:#878174"
const HAND := "paint:#24242a"
const OAK := "paint:#4c3226"

func build(site_frame: Transform3D) -> Node3D:
	root = Node3D.new()
	root.name = "OldCityHall"
	frame = site_frame
	_apron()
	frame = site_frame.translated_local(Vector3(0,0,-1.08))
	var center := frame
	# Main volumes stop short of the wall faces, leaving real recesses.
	_b(SHADE,0,8,0,51.6,23,37.7)
	_solid(Vector3(0,10,0),Vector3(54,28,40))
	_b(SLATE,0,23,0,48.2,5.86,34.4)
	_b(ROCK,0,27,0,32,4,19)
	for side in 4:
		var long_side := side%2==0
		var half := 27.48 if long_side else 20.55
		frame = _side(center,side,20.55 if long_side else 27.48)
		_front(side,half)
	for s: float in [-1,1]:
		frame = center
		_sheet(Vector3(-16,29,9.5*s),Vector3(16,29,9.5*s),Vector3(-16,33,0),Vector3(16,33,0),VERDIGRIS)
		for j in range(-10,11):
			detail_rod(Vector3(j*1.54,29,9.5*s),Vector3(j*1.54,33,0),BRASS,0.074)
		face([Vector3(s*16,29,-9.5),Vector3(s*16,29,9.5),Vector3(s*16,33,0)],ROCK)
	for corner in [Vector2(-1,1),Vector2(1,1)]:
		frame = center.translated_local(Vector3(corner.x*26.44,0,corner.y*19.52))
		_turret(atan2(corner.x,corner.y),corner.x<0)
	frame = center.translated_local(Vector3(23.63,0,-16.7))
	_east_spire()
	frame = site_frame.translated_local(Vector3(-24.13,0,-18.29))
	_tower()
	for key: String in boxes: bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	for node in root.get_children():
		if node is MeshInstance3D: node.visibility_range_end = 850.0
	Finish.dress(root,materials,{
		"paint:#434448": Finish.stone("454347",Vector2(5,5),0,0,0.55),
		"paint:#655f57": Finish.panels("918677"),
		ROCK: Finish.stone("605b59",Vector2(0.74,0.29),0.012,0.27,0.79),
		CUT: Finish.cut_stone("796f65"), BED: Finish.stone("706866",Vector2(1.05,0.46),0.009,0.17,0.55),
		SLATE: Finish.stone("2d3542",Vector2(0.35,0.23),0.009,0.26,0.58),
		VERDIGRIS: Finish.copper(), PANE: Finish.glass("1c232c",0.19), BLUE: Finish.glass("27323f",0.26)
	})
	return root

func _b(key: String,x: float,y: float,z: float,w: float,h: float,d: float) -> void:
	box(key,Vector3(x,y,z),Vector3(w,h,d))

func _side(base: Transform3D,i: int,z: float) -> Transform3D:
	return (base*Transform3D(Basis(Vector3.UP,i*PI/2),Vector3.ZERO)).translated_local(Vector3.BACK*z)

func _solid(at: Vector3,size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.transform = frame.translated_local(at)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	root.add_child(body)

func _sheet(a: Vector3,b: Vector3,c: Vector3,d: Vector3,key: String) -> void:
	face([a,b,c],key)
	face([b,d,c],key)

# The arch is cut into the wall. Sweep from spring line to crown, joining
# the recessed glass to each voussoir and closing the masonry above it.
func _curve(x: float,y: float,z: float,r: float,h: float,t: float,pointed: bool) -> Vector3:
	if pointed:
		return Vector3(x+r*(1.0-t*t),y+h*t*(1.39-0.39*t),z)
	return Vector3(x+r*cos(t*PI/2),y+h*sin(t*PI/2),z)

func _arch(x: float,spring: float,z: float,r: float,h: float,top: float,pointed: bool,fill: String,thick: float) -> void:
	var depth := Vector3.BACK*0.38
	for s: float in [-1,1]:
		var inner := Vector3(x+s*r,spring,z)
		var outer := inner+Vector3.RIGHT*s*thick
		for i in 8:
			var t := (i+1)/8.0
			var p := _curve(x,spring,z,r*s,h,t,pointed)
			var q := _curve(x,spring,z,(r+thick)*s,h+thick,t,pointed)
			_sheet(inner,p,inner-depth,p-depth,REVEAL)
			_sheet(inner,p,outer,q,CUT if i%3 else BED)
			if fill!="":
				face([Vector3(x,spring,z-0.38),inner-depth,p-depth],fill)
			if top>spring:
				_sheet(outer,q,Vector3(outer.x,top,z),Vector3(q.x,top,z),ROCK)
			detail_rod(inner+Vector3.BACK*0.04,p+Vector3.BACK*0.04,BED,thick*0.52)
			inner = p
			outer = q

func _course(x: float,y: float,z: float,w: float) -> void:
	_b(REVEAL,x,y-0.13,z,w,0.13,0.27)
	_b(CUT,x,y,z+0.06,w,0.15,0.45)
	_b(BED,x,y+0.105,z+0.1,w,0.07,0.54)

# Window widths vary with the bay. The center mullions are stone shafts.
func _windows(x: float,low: float,high: float,z: float,w: float,count: int,style: int) -> void:
	var pitch := w/count
	var r := (pitch-0.36)*0.5
	var h := high-low
	var rise := minf(r*1.48,h*0.4) if style==2 else (r*0.72 if style==1 else 0.0)
	var sill := low+0.16
	var spring := high-0.26-rise
	for i in count:
		var cx := x+(i-(count-1)*0.5)*pitch
		var glass := BLUE if (i+int(low))%3==1 else PANE
		_b(glass,cx,(sill+spring)/2,z-0.42,2*r+0.02,spring-sill,0.08)
		_b(FRAME,cx,(sill+spring)/2,z-0.312,0.058,spring-sill,0.09)
		_b(BED,cx,sill+(spring-sill)*0.55,z-0.32,r*2,0.088,0.12)
		if rise>0:
			_arch(cx,spring,z,r,rise,high,style==2,glass,0.18)
		else:
			_b(REVEAL,cx,spring,z-0.21,2*r,0.18,0.42)
			_b(CUT,cx,high-0.14,z-0.16,pitch,0.28,0.46)
	for i in count+1:
		var cx := x+(i-count*0.5)*pitch
		_b(REVEAL,cx,(spring+sill)/2,z-0.23,0.36,spring-sill,0.48)
		_b(BED,cx,(spring+sill)/2,z-0.03,0.31,spring-sill,0.24)
		_b(CUT,cx,(spring+sill)/2,z+0.1,0.15,spring-sill,0.09)
		_b(CUT,cx,spring-0.13,z+0.01,0.52,0.26,0.44)
		_b(BED,cx,sill+0.15,z,0.48,0.31,0.4)
	_b(BED,x,low+0.08,z-0.12,w+0.6,0.18,0.77)

func _front(side: int,half: float) -> void:
	var base := frame
	var n := 7 if side%2==0 else 5
	var pitch := (2*half-15.4)/(n-2)
	var west_end := (side==2 or side==3)
	var start := -half+(7.7 if side==3 else 0.0)
	var end := half-(7.7 if side==2 else 0.0)
	# One continuous mansard behind the dormers.
	_sheet(Vector3(start,19.41,0),Vector3(end,19.41,0),Vector3(start,26.1,-3.54),Vector3(end,26.1,-3.54),SLATE)
	_b(VERDIGRIS,(start+end)/2,26.08,-3.54,end-start,0.24,0.44)
	_b(BED,(start+end)/2,-1.96,-0.72,end-start,5.32,1.9)
	for i in n:
		if west_end and ((side==2 and i==n-1) or (side==3 and i==0)): continue
		var corner := i==0 or i==n-1
		var k := i-floori(n/2.0)
		var x := signf(k)*(half-3.85) if corner else k*pitch
		var w := 7.7 if corner else pitch
		var project := 0.66 if corner else (0.43 if k==0 else -0.18)
		frame = base.translated_local(Vector3(x,0,project))
		var main := corner or k==0 or absi(k)==2
		var opening := w*0.66
		# Full-height piers close the joints between adjacent bays.
		for s: float in [-1,1]:
			var pier_w := (w-opening)/2
			_b(ROCK,s*(w-pier_w)/2,9.92,-0.94,pier_w,19.8,1.88)
			var px := s*(w/2-0.24)
			_b(BED,px,9.9,0.04,0.54,19.85,0.51)
			for y: float in [0.25,7,13.8,19.4]:
				_b(CUT,px,y,0.11,0.66,0.43,0.64)
				_b(BED,px,y+0.32,0.14,0.61,0.21,0.57)
		for band in [[0.0,0.73],[5.41,7.64],[12.02,14.37],[18.44,19.72]]:
			_b(ROCK,0,(band[0]+band[1])/2,-0.86,opening+0.01,band[1]-band[0],1.72)
		for y: float in [0.52,7,13.8,19.48]: _course(0,y,0,w)
		if k==0:
			_portal(opening)
		else:
			_windows(0,0.73,5.41,0,opening,3,1 if corner else 0)
			_arch(0,5.43,0.04,opening/2,1.14,0,false,"",0.18)
		if main:
			_windows(0,7.64,12.02,0,opening,3,0)
			_arch(0,12.04,0.03,opening/2,1.25,0,true,"",0.19)
		else:
			_windows(0,7.64,12.02,0,opening,2,1)
		_windows(0,14.37,18.44,0,opening,3 if main else 4,2)
		for j in range(-5,6): _b(BED,j*0.55,19.02,0.1,0.26,0.59,0.37)
		if (side==2 and i==0) or (side==1 and i==n-1):
			_windows(0,19.74,23.79,0,opening,3,1)
			_b(ROCK,0,24.94,-0.57,w,2.32,1.14)
			_course(0,25.94,0,w)
		elif main:
			_pavilion(w*0.415,32.03 if k==0 else 31.26)
		else:
			_dormer()
	frame = base

func _portal(w: float) -> void:
	_b(SHADE,0,1.91,-0.52,w+0.44,6,0.22)
	_arch(0,3.34,0.18,w*0.49,2.7,6.72,true,PANE,0.3)
	for s: float in [-1,1]:
		_b(OAK,s*w*0.21,1.73,-0.23,w*0.407,3.32,0.15)
		for y: float in [0.97,2.47]:
			_b(FRAME,s*w*0.21,y,-0.13,w*0.33,1.21,0.11)
			_b(OAK if y<2 else BLUE,s*w*0.21,y,-0.06,w*0.28,1.04,0.08)
		_b(BRASS,s*0.17,1.5,0,0.057,0.58,0.12)
		for j in 3:
			_round(Vector3(s*(w/2+j*0.22),1.78,0.31+j*0.12),3.68,0.16,0.16,CUT)
			_b(BED,s*(w/2+j*0.22),3.42,0.38,0.44,0.46,0.8)
		detail_rod(Vector3(s*(w/2+0.74),4.24,0.51),Vector3(0,7.68,0.51),CUT,0.34)
		_b(ROCK,s*(w/2+0.6),1.74,0.24,0.64,5.24,0.8)
	for j in 4: _b(BED,0,0.03-j*0.16,0.23+j*0.38,w+0.5,0.31,0.46)

# The roof returns into the main slate slope. Close all three exposed edges.
func _roof(r: float,y: float,peak: float,z: float,length: float) -> void:
	var ridge := Vector3(0,peak,z)
	var back := Vector3.FORWARD*length
	for s: float in [-1,1]:
		var foot := Vector3(s*r,y,z)
		_sheet(foot,ridge,foot+back,ridge+back,SLATE)
		detail_rod(foot,ridge,CUT,0.29)
		detail_rod(foot+Vector3.UP*0.24,ridge+Vector3.UP*0.24,BED,0.14)
		_sheet(foot,foot+back,Vector3(foot.x,19.6,z),Vector3(foot.x,19.6,z-length),ROCK)
	face([ridge+back,Vector3(-r,y,z-length),Vector3(r,y,z-length)],SLATE)
	detail_rod(ridge,ridge+back,VERDIGRIS,0.18)
	_finial(ridge,0.87,0.14,VERDIGRIS)

func _pavilion(r: float,peak: float) -> void:
	var inner := r*0.74
	var sill := 19.69
	var spring := 24.91
	_windows(0,sill+0.36,23.12,0,2*inner,3,0)
	_b(BED,0,19.89,-0.48,r*2,0.42,1)
	_course(0,23.27,0,r*2)
	_windows(0,23.43,26.66,-0.42,inner*1.73,2,1)
	_b(SHADE,0,25.92,-0.97,inner*2,5.22,0.24)
	_arch(0,spring,0.08,inner,2.06,26.97,false,"",0.29)
	face([Vector3(-r,26.97,0.08),Vector3(r,26.97,0.08),Vector3(0,peak,0.08)],ROCK)
	# Tapering cheeks follow the roof rake.
	for s: float in [-1,1]:
		_b(ROCK,s*(inner+r)/2,22.28,-0.62,r-inner,5.31,1.24)
		_b(BED,s*(inner+0.16),24.22,-0.12,0.31,1.62,0.53)
		_b(ROCK,s*(r+inner+0.29)/2,25.94,-0.12,r-inner-0.29,2.06,0.4)
		_b(BED,s*(r-0.16),22.08,0.16,0.51,4.9,0.63)
		_finial(Vector3(s*(r-0.16),24.37,0.18),2.25,0.36,CUT)
	_roof(r,25.35,peak,0.32,6.7)
	for s: float in [-1,1]:
		_b(BED,s*(r-0.12),25.21,0.12,0.49,2.19,0.56)
		_finial(Vector3(s*(r-0.12),26.23,0.12),1.39,0.28,CUT)
	_disc(0,28.53,0.13,0.36,BED)
	_disc(0,28.53,0.16,0.22,SHADE)

func _dormer() -> void:
	_windows(0,19.83,23.72,0,1.73,1,2)
	for s: float in [-1,1]:
		_b(ROCK,s*1.19,21.81,-0.21,0.69,4.08,0.58)
		_b(BED,s*1.44,21.55,0.18,0.34,3.76,0.4)
		_finial(Vector3(s*1.44,23.34,0.19),1.32,0.23,CUT)
	face([Vector3(-1.56,23.71,0),Vector3(1.56,23.71,0),Vector3(0,27.58,0)],ROCK)
	_roof(1.57,23.63,27.62,0.17,5.15)
	_b(ROCK,2.94,25.05,-0.93,0.83,8.1,0.97)
	_b(CUT,2.94,29.16,-0.93,1.21,0.32,1.28)

func _round(at: Vector3,h: float,low: float,high: float,key: String) -> void:
	var a := at-Vector3.UP*h/2
	var b := at+Vector3.UP*h/2
	for i in 20:
		var u := Vector3(sin(i*TAU/20),0,cos(i*TAU/20))
		var v := Vector3(sin((i+1)*TAU/20),0,cos((i+1)*TAU/20))
		quad(a+u*low,a+v*low,b+u*high,b+v*high,key)
		face([a,a+u*low,a+v*low],key)
		face([b,b+u*high,b+v*high],key)

func _finial(at: Vector3,h: float,r: float,key: String) -> void:
	_round(at+Vector3.UP*h*0.43,h*0.86,r,0.048,key)
	for i in 4:
		var radius := r*(1.1-i*0.215)
		_round(at+Vector3.UP*h*(0.08+i*0.18),0.105,radius,radius*0.9,BED)
	_round(at+Vector3.UP*h*0.94,h*0.26,0.056,0.025,BRASS)

func _turret(yaw: float,west: bool) -> void:
	var axis := frame*Transform3D(Basis(Vector3.UP,yaw),Vector3.ZERO)
	_round(Vector3(0,11.3,0),30.86,1.65,1.46,ROCK)
	for y: float in [0.52,7,13.8,19.48,24.21,26.72]:
		var r := 1.79-y*0.006
		_round(Vector3(0,y-0.15,0),0.29,r-0.17,r,BED)
		_round(Vector3(0,y+0.08,0),0.17,r+0.06,r+0.06,CUT)
	frame = axis.translated_local(Vector3.BACK*1.46)
	for y: float in [0.85,7.72,14.35,20.08,24.5]:
		var top := y+(2.05 if y>23 else (3.62 if y>19 else 3.42))
		# The oriel has one radial opening. Flush canted jambs return to the cylinder.
		var depth := 0.23-y*0.006
		var cy := (y+top)/2
		_b(SHADE,0,cy,depth,0.96,top-y,0.08)
		_b(BLUE,0,cy,depth+0.058,0.78,top-y-0.26,0.044)
		_b(FRAME,0,cy,depth+0.1,0.045,top-y,0.07)
		_b(BED,0,cy,depth+0.1,0.84,0.073,0.08)
		for s: float in [-1,1]:
			var jamb := Vector3(s*0.45,y,depth+0.11)
			var cheek := Vector3(s*0.8,y,depth-0.24)
			_sheet(jamb,cheek,jamb+Vector3.UP*(top-y),cheek+Vector3.UP*(top-y),BED)
			_b(CUT,s*0.46,cy,depth+0.04,0.096,top-y,0.2)
		_b(CUT,0,y,depth,1.13,0.18,0.43)
		_b(BED,0,top,depth,1.12,0.17,0.33)
		if y<23: _arch(0,top,depth+0.08,0.51,0.45,0,false,"",0.13)
	frame = axis
	_round(Vector3(0,27.02,0),0.34,1.81,1.64,BRASS)
	var h := 7.06 if west else 6.41
	var radius := 1.65 if west else 1.55
	_round(Vector3(0,27.12+h/2,0),h,radius,0.14,"paint:#394746")
	for i in 3:
		var r := radius*(1.05-i*0.295)
		_round(Vector3(0,27.17+i*h*0.32,0),0.14,r,r-0.05,BRASS)
	_finial(Vector3(0,27.08+h,0),1.31,0.22,VERDIGRIS)

# The 11th Street end of Broad has a four-sided slate cap with small
# gabled vents on its faces, clearly visible in the aerial reference.
func _east_spire() -> void:
	var base := frame
	_b(ROCK,0,12.66,0,7.17,26.48,7.17)
	_b(BED,0,26.05,0,8.95,0.36,8.95)
	var tip := Vector3(0,38.61,0)
	for i in 4:
		frame = _side(base,i,0)
		face([Vector3(-4.54,26.18,4.54),Vector3(4.54,26.18,4.54),tip],SLATE)
		detail_rod(Vector3(4.54,26.18,4.54),tip,VERDIGRIS,0.16)
		_louver(26.27,3.82,1.42,4.6,1.35,BED)
		_b(CUT,4.14,11.4,4.14,0.83,29.33,0.83)
	frame = base
	_finial(Vector3(0,37.94,0),1.86,0.55,VERDIGRIS)

func _louver(y: float,h: float,r: float,z: float,inset: float,trim: String) -> void:
	var ridge := Vector3(0,y+h,z-inset)
	face([Vector3(-r,y,z),Vector3(r,y,z),ridge],SHADE)
	for s: float in [-1,1]:
		var foot := Vector3(s*r,y,z)
		detail_rod(foot,ridge,trim,0.16)
		_sheet(foot,ridge,foot+Vector3.FORWARD*0.68,ridge+Vector3.FORWARD*0.68,SLATE)
	for j in 7:
		var t := 0.08+j*0.112
		_b(trim,0,y+t*h,z-t*inset+0.04,1.88*r*(1-t),0.074,0.12)

func _tower() -> void:
	_solid(Vector3(0,16,0),Vector3(SHAFT_WIDTH,39,SHAFT_WIDTH))
	# Stone returns close the two joints with the full-size street walls.
	_b(ROCK,3.83,10,-1.76,1.19,27.8,3.32)
	_b(ROCK,-1.76,10,3.83,3.32,27.8,1.19)
	var tower := frame.scaled_local(Vector3(SHAFT_SCALE,1,SHAFT_SCALE))
	frame = tower
	_b(SHADE,0,17.5+BELFRY_LIFT/2,0,6.01,43.4+BELFRY_LIFT,6.01)
	_b(ROCK,0,-1.78,0,7.62,4.86,7.62)
	for i in 4:
		frame = _side(tower,i,3.78)
		for s: float in [-1,1]:
			_b(ROCK,s*3.25,20+BELFRY_LIFT/2,-0.54,1.06,39.62+BELFRY_LIFT,1.08)
		for band in [[0.0,0.75],[5.28,7.52],[11.91,14.36],[17.99,20.62],[24.32,28.32],[32.74,34.28],[38.26+BELFRY_LIFT,39.65+BELFRY_LIFT]]:
			_b(ROCK,0,(band[0]+band[1])/2,-0.52,5.46,band[1]-band[0],1.04)
		for y: float in [0.5,7,13.8,19.55,27.89,33.83,39.48+BELFRY_LIFT]:
			_course(0,y,0,7.76)
		_windows(0,0.75,5.28,0,5.46,3,1)
		_windows(0,7.52,11.91,0,5.46,3,0)
		_windows(0,14.36,17.99,0,5.46,3,0)
		for y: float in [5.33,12,18.02]: _arch(0,y,0.04,2.72,1.16,0,false,"",0.19)
		_b(ROCK,0,22.45,-0.55,1.5,3.81,1.1)
		for s: float in [-1,1]:
			_windows(s*1.74,20.62,24.32,0,1.98,1,0)
			detail_rod(Vector3(s*2.76,24.34,0.13),Vector3(s*1.74,25.28,0.13),BED,0.22)
			detail_rod(Vector3(s*0.72,24.34,0.13),Vector3(s*1.74,25.28,0.13),BED,0.22)
		_b(REVEAL,0,27.46,0.57,5.86,0.3,1.43)
		_b(BED,0,27.94,0.65,6.02,0.72,1.68)
		for j in range(-5,6): _disc(j*0.5,27.98,1.51,0.118,SHADE)
		for x: float in [-2.47,0,2.47]:
			for step in 4:
				_b(BED,x,25.82+step*0.44,0.19+step*0.14,0.42+step*0.085,0.48,0.56+step*0.28)
			detail_rod(Vector3(x,25.44,0.14),Vector3(x,27.32,1.29),CUT,0.23)
		_windows(0,28.32,32.74,0,5.46,3,2)
		_b(SHADE,0,36.32+BELFRY_LIFT/2,-0.86,5.55,4.45+BELFRY_LIFT,0.25)
		_windows(0,34.28,37.18+BELFRY_LIFT,-0.33,5.27,3,0)
		_arch(0,34.28,0.1,2.73,4.16+BELFRY_LIFT,38.94+BELFRY_LIFT,true,"",0.26)
		for s: float in [-1,1]:
			_round(Vector3(s*0.88,35.89+BELFRY_LIFT/2,0.09),3.19+BELFRY_LIFT,0.16,0.13,CUT)
			_b(CUT,s*0.88,37.41+BELFRY_LIFT,0.09,0.42,0.29,0.51)
		frame = frame.translated_local(Vector3.UP*BELFRY_LIFT)
		_dial()
		frame = _side(tower,i,3.78)
		# Corner shafts carry the finials past the eaves.
		var post := Vector3(3.63,0,-0.15)
		_round(post+Vector3.UP*(19.16+BELFRY_LIFT/2),42.55+BELFRY_LIFT,0.51,0.32,ROCK)
		for y: float in [0.5,7,13.8,19.55,27.89,33.83,39.48+BELFRY_LIFT,40.94+BELFRY_LIFT]:
			_round(post+Vector3.UP*y,0.54,0.45,0.54,CUT)
			_round(post+Vector3.UP*(y+0.42),0.21,0.56,0.46,BED)
		_finial(post+Vector3.UP*(41.42+BELFRY_LIFT),4.03,0.49,CUT)
		frame = _side(tower,i,0).translated_local(Vector3.UP*(SPIRE_BASE+BELFRY_LIFT))
		var tip := Vector3(0,SPIRE_HEIGHT,0)
		face([Vector3(-3.91,0,3.91),Vector3(3.91,0,3.91),tip],SLATE)
		for j in range(-2,3):
			detail_rod(Vector3(j*1.956,0,3.95),tip,VERDIGRIS,0.12 if absi(j)==2 else 0.04)
		_louver(8.16,3.97,1.08,2.44,0.89,VERDIGRIS)
		_louver(12.54,2.53,0.78,1.53,0.68,VERDIGRIS)
		_b(VERDIGRIS,0,12.46,1.54,1.91,0.27,0.63)
	frame = tower
	var crown := SPIRE_BASE+BELFRY_LIFT+SPIRE_HEIGHT
	_finial(Vector3(0,crown-3.1,0),3.45,0.84,VERDIGRIS)

func _disc(x: float,y: float,z: float,r: float,key: String) -> void:
	var center := Vector3(x,y,z)
	var n := 48 if r>1 else 10
	for i in n:
		var a := TAU*i/n
		var b := TAU*(i+1)/n
		face([center,center+Vector3(sin(a),cos(a),0)*r,center+Vector3(sin(b),cos(b),0)*r],key)

func _dial() -> void:
	face([Vector3(-3.59,39.45,0.03),Vector3(3.59,39.45,0.03),Vector3(0,47.48,0.03)],ROCK)
	for s: float in [-1,1]:
		detail_rod(Vector3(s*3.55,39.47,0.09),Vector3(0,47.50,0.09),BED,0.31)
		detail_rod(Vector3(s*3.28,39.47,0.2),Vector3(0,47.07,0.2),CUT,0.096)
	for j in range(-6,7): _b(BED,j*0.46,39.04,0.11,0.28,0.53,0.24)
	_arch(0,41.8,0.23,1.78,2.34,0,true,"",0.22)
	_disc(0,41.8,0.18,1.79,BED)
	_disc(0,41.8,0.21,1.59,FRAME)
	_disc(0,41.8,0.24,1.47,DIAL)
	_disc(0,41.8,0.255,1.005,BED)
	_disc(0,41.8,0.267,0.962,DIAL)
	for i in 60:
		var a := i*TAU/60
		var major := i%5==0
		var radius := 1.22 if major else 1.39
		box(HAND,Vector3(-sin(a)*radius,41.8+cos(a)*radius,0.28),Vector3(0.14 if major else 0.04,0.37 if major else 0.095,0.04),a)
	detail_rod(Vector3(0,41.8,0.32),Vector3(-0.89,41.96,0.32),HAND,0.112)
	detail_rod(Vector3(0,41.8,0.34),Vector3(0.45,42.97,0.34),HAND,0.094)
	_disc(0,41.8,0.4,0.14,HAND)

# The terrain cuts across 10th. Tie the west apron into the survey at
# Capitol Street and drop the outer edges below the existing pavement.
func _grade(x: float,z: float) -> Vector3:
	var y := 49.11-x*0.0108-z*0.031
	if z>23: y -= (z-23)*0.028
	if x>29: y -= (x-29)*0.084
	if z>23: y -= 0.46*smoothstep(7.0,24.0,x)*smoothstep(23.0,27.0,z)
	if z<=-27:
		# Feather the small 10th Street approach to the lip of the Broad sidewalk.
		var approach := smoothstep(-48.0,-42.0,x)*(1.0-smoothstep(-29.0,-24.0,x))
		var fall := 0.058*(-27-z)
		var ramp := clampf((-z-27)/1.3,0,1)*0.14 - maxf(0,-z-31)*0.19
		y += lerpf(-fall,ramp,approach)
	return Vector3(x,y-48.85,z)

func _apron() -> void:
	var faces := PackedVector3Array()
	var xs := [-73,-46,-45.78,-34,-33.77,-33.3,-29,-26,24,29,32.8,33,36]
	var zs := [-32.7,-31,-28.3,-27,-26.8,-23,-7,7,20,23,25,25.22,32,37,44,55]
	for i in xs.size()-1:
		for j in zs.size()-1:
			var l: float = xs[i]
			var r: float = xs[i+1]
			var a: float = zs[j]
			var b: float = zs[j+1]
			if l> -26 and a>=23: continue
			if l>= -46 and a>=37: continue
			var key := "paint:#655f57"
			if i==2 or j==11: key = "paint:#434448"
			elif i==1 or i==3 or i==10 or j==3 or j==10: key = CUT
			elif i in [5,6,8,9] or j in [4,9]: key = "brick:#955d4e"
			var p := _grade(l,a)
			var q := _grade(r,a)
			var u := _grade(l,b)
			var v := _grade(r,b)
			quad(u,v,p,q,key)
			for vert in [u,p,v,p,q,v]: faces.append(frame*vert)
	var body := StaticBody3D.new()
	body.name = "OldCityHallApron"
	body.collision_layer = 17
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	root.add_child(body)

	# Trees in the 3711 view sit behind the curb, clear of both door approaches.
	var plantings := []
	for loc: Vector3 in [Vector3(-31.35,0.8,-10.6),Vector3(-31.42,0.94,6.6),Vector3(-31.51,1.06,14.73),Vector3(-17,0.84,22.04),Vector3(12,0.91,22.14)]:
		var foot := _grade(loc.x,loc.z)
		var p := frame*foot
		plantings.append({"position":[p.x,p.y,p.z],"scale":[loc.y,loc.y*1.13,loc.y]})
		_b(BED,foot.x,foot.y+0.1,foot.z,1.91,0.37,1.91)
		_b("paint:#42362b",foot.x,foot.y+0.3,foot.z,1.63,0.04,1.63)
	var trees := preload("res://tools/richmond_street_details.gd").new().bake_franklin_trees({"trees":plantings,"mapillary_images":[]})
	trees.name = "TenthStreetMaples"
	for part in trees.find_children("*","GeometryInstance3D",true,false): part.visibility_range_end = 320.0
	root.add_child(trees)
