extends "res://tools/vcu_arrivals.gd"
## East Broad studies on the existing campus shells. Use source winding before triangulation.
const PRECAST := "paint:#c9c3b7"
const PLINTH := "paint:#514843"
const SCREEN := "paint:#41424a"
const INK := "paint:#292d31"
const ZINC := "paint:#515b60"
const LEDGE := "paint:#ded7ca"

func _init() -> void:
	root = Node3D.new()
	root.name = "BroadCivicFronts"

func finish() -> Node3D:
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	for child in root.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 480.0
	Finish.dress(root,materials,{
		PRECAST: Finish.stone("bcb6ab",Vector2(1.41,3.68),0.009,0.038,0.25,false),
		PLINTH: Finish.stone("544d48",Vector2(0.23,0.12),0.012,0.56,0.88),
		SCREEN: Finish.glass("42434b",0.22),
		STONE: Finish.stone("b7af9f",Vector2(1.3,0.54),0.008,0.065,0.4),
		PANEL: Finish.panels("958e82"), LEDGE: Finish.cut_stone("d3cbbb"),
		GLASS: Finish.glass("243543",0.31), TEAL: Finish.glass("28576d",0.57),
		PALE: Finish.glass("507f91",0.59)
	})
	return root

func frontage(site: Dictionary) -> bool:
	var id := int(site.id)
	if id not in [206436980,224510150,224601754]: return false
	for i in site.pts.size():
		var w := _edge(site.pts,i,site.y_avg)
		match id:
			206436980: _assembly(w,site.h,i==4)

			224601754: _sanger(w,site.h,i==7)
			224510150: _pavilion(w,site.h,i==3)
	return true

# Two long, shallow roadside footprints with no level count in the survey.
func shelter(site: Dictionary) -> void:
	var w := _edge(site.pts,1,site.y_avg)
	frame = frame.translated_local(Vector3(0,0,-1.32))
	_b(ZINC,0,3.83,0,w,0.22,2.67)
	_b(LEDGE,0,3.66,0,w-0.2,0.13,2.49)
	for i in 4:
		_b(INK,(i-1.5)*(w-2)/3,1.31,-0.82,0.16,4.8,0.23)

func _entry(w: float,title: String) -> void:
	_b(GLASS,0,2.14,0.54,w,5.9,0.23)
	for i in range(-3,4):
		_b(ALLOY,i*w/6,2.1,0.73,0.10,5.74,0.22)
	_b(ALLOY,0,2.62,0.76,w,0.14,0.19)
	_b(ZINC,0,4.3,1.44,w+1.1,0.72,2.94)
	_b(LEDGE,0,3.91,1.43,w+0.98,0.08,2.8)
	_sign(title,0,4.29,2.94,0.005,Color.WHITE)

func _assembly(w: float,h: float,front: bool) -> void:
	var bays := roundi(w/4.15)
	if bays%2==0: bays+=1
	var pitch := w/bays
	_b(STONE,0,4.6,0.07,w,14.5,0.21)
	_b(PANEL,0,-0.36,0.21,w,2.69,0.3)
	for i in bays:
		var x := (i-(bays-1)*0.5)*pitch
		_b(GLASS,x,6.06,0.22,pitch*0.73,9.7,0.19)
		_b(ZINC,x,6.11,0.36,pitch*0.73,0.93,0.18)
		_b(ALLOY,x,6.06,0.38,0.1,9.7,0.21)
		_b(LEDGE,x,1.15,0.4,pitch*0.79,0.19,0.53)
		_b(GLASS,x,31.74,0.09,pitch*0.75,38.9,0.16)
		_b(ZINC,x,31.74,0.19,0.12,38.9,0.18)
	for i in bays+1:
		var x := (i-bays*0.5)*pitch
		if front and absf(x)<4.4:
			_b(STONE,x,8.17,0.41,0.87,6.96,0.88)
		else:
			_b(STONE,x,6,0.41,0.87,11.3,0.88)
		_b(LEDGE,x,31.96,0.25,0.72,39.4,0.6)
	for i in 11:
		_b(PANEL,0,12.1+i*3.55,0.22,w,1.08,0.22)
	for y: float in [11.48,11.94,43.85,h-0.75,h+0.86]:
		_b(LEDGE,0,y,0.44,w+0.8,0.35,1.28)
	if front: _entry(8.8,"GENERAL ASSEMBLY BUILDING")

func _pavilion(w: float,h: float,front: bool) -> void:
	var panes := maxi(2,roundi(w/1.62))
	var pitch := w/panes
	_b(GLASS,0,2.41,0.09,w,7.9,0.24)
	for i in panes:
		var x := (i-(panes-1)*0.5)*pitch
		_b(PALE if i%7 in [0,1,4] else TEAL,x,(h+6)/2,0.1,pitch,h-6,0.22)
		_b(ALLOY,x-pitch/2,h/2,0.26,0.063,h+1,0.18)
		if i%5==0 and (not front or absf(x-pitch/2)>5.5):
			_b(LEDGE,x-pitch/2,2.35,0.34,0.52,8.03,0.75)
	for i in 10:
		var y := 6.4+i*(h-6.4)/10
		_b(TEAL,0,y,0.26,w,0.86,0.09)
		_b(ALLOY,0,y+0.45,0.31,w,0.072,0.17)
	for y: float in [6.12,6.63,h-0.22,h+0.86]:
		_b(LEDGE,0,y,0.38,w+0.41,0.23,0.87)
	if front: _entry(10.2,"CHILDREN’S PAVILION")

# Keep the narrow survey jogs solid between the long laboratory wings.
func _sanger(w: float,h: float,front: bool) -> void:
	_b(PANEL,0,h/2-1,0.08,w,h+4.8,0.2)
	if front:
		_sanger_broad(w,h)
		return
	if w<7: return
	var bays := maxi(2,roundi((w-2)/3.16))
	var pitch := (w-2)/bays
	_b(GLASS,0,2.06,0.26,w-1.9,6.4,0.24)
	for i in 12:
		var y := 6.7+i*3.62
		_b(GLASS,0,y,0.23,w-2,2.11,0.18)
		_b(LEDGE,0,y-1.13,0.41,w-1.68,0.19,0.68)
		_b(ZINC,0,y+0.54,0.36,w-2,0.096,0.15)
	for i in bays+1:
		var x := (i-bays*0.5)*pitch
		_b(STONE,x,26.79,0.4,0.36,43.62,0.71)
		if i<bays: _b(ALLOY,x+pitch/2,26.79,0.34,0.067,43.62,0.1)
		_b(STONE,x,1.85,0.37,0.52,7.0,0.8)
	_b(LEDGE,0,5.12,0.42,w,0.48,1.07)
	_b(STONE,0,h+0.15,0.38,w,1.91,0.86)

# Mapillary 586554527821132 and 679776488268296, November 2024.
# The south end is blind above the three screened ground-floor openings.
func _sanger_broad(w: float,h: float) -> void:
	var pitch := (w-1.16)/3
	var top := h+1.17
	var sill := 1.04
	var head := 5.18
	var course := (top-head)/12
	_b(PLINTH,0,-0.67,0.62,w+0.24,3.38,1.36)
	_b(ZINC,0,1.01,0.68,w+0.26,0.14,1.38)
	for i in 4:
		var x := (i-1.5)*pitch
		_b(PRECAST,x,(sill+top)/2,0.6,1.16,top-sill,1.19)
		_b(LEDGE,x,(sill+top)/2+0.16,1.22,0.83,top-sill+0.32,0.17)
	for i in range(-1,2):
		var x := i*pitch
		var clear := pitch-1.16
		_b(SCREEN,x,(head+sill)/2,0.27,clear,head-sill,0.15)
		for j in range(1,6):
			_b(ZINC,x+clear*(j/6.0-0.5),3.11,0.4,0.07,4.14,0.16)
		_b(INK,x,head-0.12,0.45,clear,0.24,0.39)
		for row in 12:
			var y := head+(row+0.5)*course
			_b(PRECAST,x,y,0.37,clear,course-0.07,0.54)
			_b(PANEL,x,y-course/2,0.34,clear,0.08,0.19)
		_b(LEDGE,x,top,0.38,clear,0.15,0.65)
	var ink := Color("29272a")
	_sign("VCU Medical Center",-pitch,7.92,0.68,0.0069,ink)
	_sign("VIRGINIA COMMONWEALTH UNIVERSITY",-pitch,7.42,0.68,0.00255,ink)
	_sign("MCV Campus",-pitch,6.96,0.68,0.0045,ink)
	_sign("Sanger Hall",-pitch,6.03,0.68,0.005,ink)
