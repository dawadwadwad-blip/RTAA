extends "res://tools/civic_landmarks.gd"
## Former Virginia State Library, 1111 East Broad. Local +Z faces Capitol Street.
const LIMESTONE := "paint:#c7bca8"
const BASE := "paint:#968376"
const STEEL := "paint:#26282b"
const ROOF := "paint:#666568"

func build(site: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "PatrickHenryBuilding"
	var a := Vector3(site.pts[0][0],site.y_avg,site.pts[0][1])
	var b := Vector3(site.pts[6][0],site.y_avg,site.pts[6][1])
	var axis := a.direction_to(b)
	var basis := Basis(axis,Vector3.UP,axis.cross(Vector3.UP))
	var base := Transform3D(basis,(a+b)*0.5+basis.z*19.32)
	var w := a.distance_to(b)
	frame = base
	# Keep the projecting jambs, piers and glass inside the surveyed perimeter.
	_mass(LIMESTONE,Vector3(0,9.6,0),Vector3(w-1.6,25.4,37.04))
	_b(BASE,0,-0.6,0,w-1.35,5.4,37.29)
	_b(EDGE,0,2.14,0,w-1.18,0.18,37.46)
	_b(EDGE,0,11.58,0,w+0.24,0.36,38.88)
	_b(ROOF,0,22.3,0,w-0.5,0.14,38.12)
	for side in 4:
		var long_wall := side%2==0
		frame = _wall(base,side,18.52 if long_wall else w/2-0.8)
		_wall_detail(w if long_wall else 38.64,side)
	frame = base
	# Feb 2025 point returns at 68.3, 73.9, 79.5 and 82.1 m plus local grade offset.
	_tier(0,22.3,27.9,60.3,31.8)
	_tier(0.55,27.9,33.5,50.9,22.4)
	_mass(ASH,Vector3(0,34.79,-5.6),Vector3(29.5,2.6,9.65))
	_b(ROOF,0,36.13,-5.6,29.9,0.16,10.05)
	for x: float in [-20.0,20.0]:
		_b(ASH,x,34.12,-5.5,5.5,1.26,7.65)
		for i in 3:
			_b(DARK,x,34.83,-7.9+2.4*i,4.66,0.19,1.8)
	for key: String in boxes: bake_boxes(key,boxes[key])
	for child in root.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 720
	Finish.dress(root,materials,{
		LIMESTONE: Finish.stone("bcb09c",Vector2(1.49,0.72),0.008,0.065,0.38,false),
		EDGE: Finish.cut_stone("c7bca8"), BASE: Finish.panels("8c786c"),
		ASH: Finish.panels("918d84"), WINDOW: Finish.glass("455462",0.45),
		ROOF: Finish.panels("655f59")
	})
	return root

func _mass(key: String,pos: Vector3,size: Vector3) -> void:
	box(key,pos,size)
	_solid(pos,size)

func _tier(z: float,low: float,high: float,w: float,d: float) -> void:
	_mass(LIMESTONE,Vector3(0,(low+high)/2,z),Vector3(w,high-low,d))
	_b(ROOF,0,high,z,w+0.18,0.16,d+0.18)
	_b(EDGE,0,high-0.24,z,w+0.42,0.29,d+0.42)
	for s: float in [-1,1]:
		_b(LIMESTONE,0,high+0.34,z+s*(d/2-0.12),w,0.72,0.26)
		_b(LIMESTONE,s*(w/2-0.12),high+0.34,z,0.26,0.72,d)
		_b(ROOF,0,high+0.73,z+s*(d/2-0.12),w+0.1,0.09,0.39)
		_b(ROOF,s*(w/2-0.12),high+0.73,z,0.39,0.09,d+0.1)

func _wall_detail(w: float,side: int) -> void:
	var entry := side%2==0
	var count := 21 if entry else 12
	var pitch := (w-2.0)/count
	_b(LIMESTONE,0,21.42,0.38,w,2.46,0.84)
	_b(EDGE,0,22.72,0.42,w+0.18,0.19,0.95)
	_b(EDGE,0,20.23,0.44,w,0.16,0.87)
	for s: float in [-1,1]:
		_b(LIMESTONE,s*(w/2-0.75),15.96,0.4,1.5,8.66,0.8)
	for j in count:
		var x := (j-(count-1)*0.5)*pitch
		_steel_window(x,15.97,8.43,pitch-0.85)
		if j>0: _b(LIMESTONE,x-pitch/2,15.97,0.41,1.04,8.47,0.85)
	var lower := 11 if entry else 6
	for j in lower:
		if entry and j==5: continue
		var x := (j-(lower-1)*0.5)*(w-1.8)/lower
		if entry and absf(x)<7: x+=signf(x)*0.7
		_steel_window(x,5.52,6.56,2.95)
		_b(EDGE,x,2.25,0.22,3.2,0.17,0.55)
		_b(STEEL,x,8.85,0.17,3.06,0.1,0.27)
		if side==1: _b(STEEL,x,0.32,0.16,1.39,1.02,0.11)
	if entry:
		_portal(side==2)
	if side==2:
		lettering("THE JUDICIAL DEPARTMENT COMES HOME IN ITS EFFECTS TO EVERY MANS FIRESIDE    •    JOHN MARSHALL",20.65,72,0.008,0.84,Color("635649"))

func _steel_window(x: float,y: float,h: float,width: float) -> void:
	_b(WINDOW,x,y,0.055,width,h,0.09)
	_b(STEEL,x,y,0.125,width,h*0.19,0.09)
	for j in range(-2,3):
		_b(STEEL,x+j*width/4,y,0.17,0.066,h,0.12)
	for f: float in [-0.47,-0.29,-0.1,0.1,0.31,0.47]:
		_b(STEEL,x,y+f*h,0.18,width,0.073,0.14)

func _portal(north: bool) -> void:
	var sill := 0.85 if north else -0.12
	var cap := 9.66
	_b(WINDOW,0,(cap+sill)/2,0.22,5.14,cap-sill,0.08)
	for s: float in [-1,1]:
		_b(ASH,s*3.03,4.67,0.56,0.97,11.46,1.18)
		_b(BRONZE,s*2.49,4.76,0.4,0.17,10.0,0.52)
	_b(ASH,0,10.1,0.58,7,1.14,1.19)
	_b(BASE,0,10.77,0.64,7.22,0.21,1.32)
	_b(EDGE,0,10.96,0.66,7.39,0.16,1.37)
	for j in range(-3,4):
		_b(BRONZE,j*0.81,(cap+sill)/2,0.38,0.09,cap-sill,0.18)
	for level: float in [sill+2.54,5.82,8.42]:
		_b(BRONZE,0,level,0.38,5.0,0.18,0.24)
	for x: float in [-1.47,-0.15,0.15,1.47]:
		_b(ASH,x,sill+1.12,0.56,0.06,0.73,0.18)
	lettering("SUPREME COURT OF APPEALS" if north else "PATRICK HENRY BUILDING",9.99,72,0.0045,1.2,Color("4a4037"))
	if north:
		var wall := frame
		frame = frame.translated_local(Vector3(-4.46,0,0))
		lettering("1111",3.46,72,0.007,0.2,Color("342b24"))
		frame = wall
