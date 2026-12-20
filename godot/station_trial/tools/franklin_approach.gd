extends "res://tools/grace_crossing.gd"
## Street faces only. See docs/Franklin_Approach.md for image matches.
const FRONTS := [
	[215,Vector2(219.994,35.657),Vector2(211.15,46.25),46.96,61.485],
	[125,Vector2(143.013,126.718),Vector2(136.711,134.14),38.88,46.254],
	[2604,Vector2(204.956,254.401),Vector2(210.172,258.589),46.64,56.455],
	[2700,Vector2(259.85,303.073),Vector2(264.659,306.939),46.59,57.34],
	[2702,Vector2(264.659,306.939),Vector2(269.65,310.954),46.71,57.25],
	[2800,Vector2(339.19,364.089),Vector2(344.409,367.843),47.57,55.38],
	[2802,Vector2(344.409,367.843),Vector2(349.236,371.332),47.80,55.34]
]
const TILE := "paint:#8c4432"
const INK := "dark_store_glass"

func build() -> Node3D:
	root = Node3D.new()
	root.name = "FranklinApproach"
	for lot in FRONTS:
		var n: int = lot[0]
		var h: float = lot[4]-lot[3]
		var w := _wall(lot[1],lot[2],lot[3],h,WHITE if n == 125 else RED)
		match n:
			215: _church(w,h)
			125: _cottage(w,h)
			_: _row(n,w,h)
		# The kit culls by mesh bounds. Keep each lot within its own range.
		_flush_lot()
	_east_block()
	_park_corner()
	return root

func _flush_lot() -> void:
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	boxes.clear()
	triangles.clear()
	flat_triangles.clear()

func _door(x: float,y: float,height: float) -> void:
	box(WHITE,Vector3(x,y+height/2,0.1),Vector3(1.21,height,0.14))
	box("street_green",Vector3(x,y+height/2-0.18,0.19),Vector3(1.02,height-0.36,0.09))
	box(INK,Vector3(x,y+height-0.22,0.20),Vector3(1.01,0.28,0.07))
	for dx in [-0.23,0.23]:
		for dy in [0.45,1.36]:
			box("shutter",Vector3(x+dx,y+dy,0.25),Vector3(0.35,0.57 if dy<1 else 0.96,0.03))

func _cottage(w: float,h: float) -> void:
	for j in 43:
		band(w,h-0.12-j*0.17,"paint:#c6c3b8",0.022,0.071)
	for i in 4:
		var x := w*(i-1.5)*0.25
		for y in [1.01,4.16]:
			if i == 0 and y<2: continue
			_sash(x,y,1.57,0.89,false,false)
			for offset in [-0.145,0.145]:
				box(WHITE,Vector3(x+offset,y+0.78,0.18),Vector3(0.027,1.55,0.03))
			for lift in [0.39,1.17]:
				box(WHITE,Vector3(x,y+lift,0.18),Vector3(0.88,0.025,0.03))
	_door(-0.375*w,0.60,2.27)
	band(w,6.38,WHITE,0.19,0.36)
	quad(Vector3(-w/2,6.45,0.28),Vector3(w/2,6.45,0.28),
		Vector3(-w/2,h+0.12,0.06),Vector3(w/2,h+0.12,0.06),TILE)
	box(RED,Vector3(1.02,h+0.39,-0.67),Vector3(0.69,1.07,0.67))
	box("coping",Vector3(1.02,h+0.94,-0.67),Vector3(0.81,0.14,0.76))
	_wall(Vector2(136.711,134.14),Vector2(140.546,137.37),38.88,h,WHITE)

func _row(n: int,w: float,h: float) -> void:
	var paired := n >= 2800
	var east := n in [2702,2802]
	var sign_x := -1.0 if east else 1.0
	var entry := sign_x*w*0.315
	var deck := 1.05 if paired else 1.23
	var eave := h-0.35 if paired else h-1.6
	var upper := 4.57 if paired else 5.39
	var wh := 1.83 if paired else 2.17
	if n in [2700,2702]:
		var bay := {"center":0.5-sign_x*0.217,"width":0.53,"bottom":4.4/h,
			"eave":eave/h,"front_eave_offset_m":0.0,"front_width_fraction":0.43,
			"depth_m":0.94,"window_sill":upper/h,"window_height":wh/h,
			"front_sash_fraction":0.68,"both_returns":true,"cornice":"#ad7961"}
		if n == 2700: bay.cone_rise_m = 2.38
		storefront_bay(w,0,h,RED,bay)
		_sash(entry,upper,wh,0.96,false,false)
	else:
		for i in 3:
			_sash(w*(i-1)*0.315,upper,wh,0.91,false,false)
		for y in [eave-0.13,eave+0.12]:
			band(w,y,WHITE,0.14,0.37)
		for i in 16:
			box(STONE,Vector3((i-7.5)*w/16,eave,0.15),Vector3(0.09,0.23,0.24))
		if n == 2604:
			shingle_slope(Vector3(-w/2,eave,0.29),Vector3(w/2,eave,0.29),
				Vector3(-w/2,h,0.07),Vector3(w/2,h,0.07),true)
			_gable(0,eave,1.55,1.78,0.39,WHITE)
			_rose(eave+0.63,0.30,0.43)
	for x in [-sign_x*w*0.315,0.0]:
		_sash(x,deck+0.19,2.07 if paired else 2.45,0.94,false,false)
	_door(entry,deck,2.52 if paired else 2.89)
	var span := [0.62,1.0] if paired else [0.01,0.99]
	if paired and east: span = [0.0,0.38]
	var depth := 1.52 if paired else 2.06
	var porch := {"porch_span":span,"deck_rise_m":deck,"porch_depth_m":depth,
		"porch_eave_m":3.85 if paired else 4.31,"built_up_porch":true,"hip_porch":paired,
		"post_count":2 if paired else 4,"entry_steps":entry/w+0.5,
		"entry_width_m":1.86,"stair_rails":true,"porch_fretwork":paired}
	if not paired: porch.rail_span = [0.34,0.97] if east else [0.03,0.66]
	profile_porch(w,0,porch)
	var base_w := w*(0.37 if paired else 0.98)
	box(RED,Vector3(entry if paired else 0,-0.58,depth/2),Vector3(base_w,1.24,depth))
	box("coping",Vector3(entry,-0.58,depth+0.46),Vector3(1.86,1.20,0.94))
	_solid(Vector3(entry if paired else 0,deck/2-0.35,depth/2),Vector3(w*(0.37 if paired else 0.98),deck+0.7,depth))

func _solid(pos: Vector3,size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.transform = frame*Transform3D(Basis.IDENTITY,pos)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	own(body)

func _gable(x: float,y: float,r: float,rise: float,z: float,trim: String) -> void:
	var peak := Vector3(x,y+rise,z)
	var l := Vector3(x-r,y,z)
	var b := Vector3(x+r,y,z)
	face([l,b,peak],RED)
	bar(l,peak,trim,0.15,0.21)
	bar(peak,b,trim,0.15,0.21)

func _rose(y: float,r: float,z: float) -> void:
	var center := Vector3(0,y,z)
	for i in 20:
		var a := center+Vector3(cos(i*PI/10),sin(i*PI/10),0)*r
		var b := center+Vector3(cos((i+1)*PI/10),sin((i+1)*PI/10),0)*r
		face([center,a,b],INK)
		bar(a,b,STONE,0.07,0.09)
		if i%5 == 0: bar(center,a,STONE,0.035,0.04)

func _lancet(x: float,y: float,r: float,h: float,z: float) -> void:
	box(INK,Vector3(x,y+h/2,z),Vector3(2*r,h,0.08))
	var peak := Vector3(x,y+h+r*1.44,z)
	var spring := Vector3(x,y+h,z)
	box("iron",Vector3(x,y+h/2,z+0.08),Vector3(0.07,h,0.08))
	for side: float in [-1.0,1.0]:
		var a := spring+Vector3.RIGHT*r*side
		var b := spring+Vector3(side*r*0.74,r*0.80,0)
		face([spring,a,b],INK)
		face([spring,b,peak],INK)
		bar(a,b,"iron",0.11,0.19)
		bar(b,peak,"iron",0.11,0.19)
		bar(a,a-Vector3.UP*h,"iron",0.11,0.19)
		bar(spring,a,"iron",0.08,0.16)
		bar(spring,b,"iron",0.08,0.16)
	box(STONE,Vector3(x,y-0.05,z),Vector3(2*r+0.19,0.15,0.23))

func _church(w: float,h: float) -> void:
	var half := w/2
	_gable(0,h-0.17,half,4.24,0.09,"coping")
	_lancet(0,3.65,1.01,2.67,0.27)
	_lancet(0,9.23,0.89,2.82,0.27)
	_gable(0,7.09,1.59,1.77,0.42,"coping")
	_tower(w,h)
	_church_joinery()
	# A cross flight on each side rises to the shared upper doorway.
	var deck := 3.59
	# A gallery behind the descending flights links all three portals.
	var gallery := Vector3(0,deck/2-0.17,0.55)
	var support := Vector3(10.66,deck+0.34,1.10)
	box(RED,gallery,support)
	_solid(gallery,support)
	box(STONE,Vector3(0,deck-0.08,0.55),Vector3(10.74,0.16,1.14))
	for side: float in [-1.0,1.0]:
		var edge := Vector3(side*5.3,deck,1.08)
		var top := edge+Vector3.UP*0.94
		detail_rod(top,top-Vector3.RIGHT*side*2.66,"iron",0.067)
		detail_rod(top,top+Vector3.FORWARD*1.02,"iron",0.067)
		for i in 14:
			var foot := edge-Vector3.RIGHT*side*i*0.20
			detail_rod(foot,foot+Vector3.UP*0.94,"iron",0.035)
	box(RED,Vector3(0,1.55,1.25),Vector3(5.04,4.0,2.50))
	box(STONE,Vector3(0,deck-0.09,1.29),Vector3(5.17,0.18,2.58))
	_solid(Vector3(0,1.55,1.25),Vector3(5.04,4.09,2.50))
	box(STONE,Vector3(0,0.11,2.52),Vector3(5.16,0.22,0.16))
	for side: float in [-1.0,1.0]:
		_lancet(side*4.28,3.83,0.78,2.09,0.19)
		_lancet(side*4.28,10.29,0.43,0.55,0.19)
		for offset: float in [1.58,half-0.24]:
			var x: float = offset*side
			var top := h+3.82-offset*0.58
			box(RED,Vector3(x,top/2,0.25),Vector3(0.54,top,0.54))
			for y in [7.12,12.06,top]:
				box("coping",Vector3(x,y,0.31),Vector3(0.65,0.22,0.66))
			turned_detail(Vector3(x,top+0.66,0.23),1.23,0.24,0.023,"roof")
		detail_rod(Vector3(side*2.46,deck+0.92,1.05),Vector3(side*2.46,deck+0.92,2.41),"iron",0.064)
		for j in 18:
			var rise := deck*(18-j)/18
			var x: float = side*(2.64+j*0.24)
			var size := Vector3(0.24,rise+0.46,1.35)
			var center := Vector3(x,rise/2-0.23,1.78)
			box(RED,center,size)
			box(STONE,Vector3(x,rise-0.035,1.78),Vector3(0.255,0.08,1.46))
			if j%3 == 0:
				_solid(center+Vector3.RIGHT*side*0.24,Vector3(0.72,rise+0.46,1.35))
			detail_rod(Vector3(x,rise,2.42),Vector3(x,rise+0.94,2.42),"iron",0.038)
		var elbow := Vector3(side*2.64,deck+0.94,2.42)
		detail_rod(elbow,Vector3(side*6.72,1.14,2.42),"iron",0.069)
		detail_rod(elbow,Vector3(0,deck+0.94,2.42),"iron",0.069)
		for i in 11:
			var p := Vector3(side*i*0.24,deck,2.42)
			detail_rod(p,p+Vector3.UP*0.94,"iron",0.04)

func _tower(w: float,h: float) -> void:
	var slate := "turret_slate"
	# The front gable continues into the short stepped belfry.
	var y := h+2.85
	for level in 3:
		var width := 3.20-level*0.36
		var top := y+level*0.99
		box(RED,Vector3(0,top,-0.58),Vector3(width,1.52,1.66))
		box(slate,Vector3(0,top+0.76,-0.58),Vector3(width+0.1,0.085,1.77))
	_gable(0,y+2.72,1.28,1.37,0.28,slate)
	for side: float in [-1.0,1.0]:
		var a := Vector3(side*1.39,y+2.62,0.42)
		var b := Vector3(0,y+4.12,0.42)
		quad(a,b,a+Vector3.FORWARD*1.94,b+Vector3.FORWARD*1.94,slate)
		var lip := Vector3(side*w/2,h-0.12,0.04)
		var peak := Vector3(0,h+4.06,0.04)
		quad(lip,peak,lip+Vector3.FORWARD*31.9,peak+Vector3.FORWARD*31.9,slate)
		# Retain the cooked footprint under both roof slopes.
		var end := Vector3(0,h+4.06,-31.86)
		face([end,Vector3(0,h-0.12,-31.86),lip+Vector3.FORWARD*31.9],RED)
		for i in 6:
			var x := side*(1.97+i*0.81)
			var crest := h+3.45-absf(x)*0.61
			var a1 := Vector3(x-0.30,crest-0.34,0.19)
			var b1 := Vector3(x,crest,0.19)
			var c1 := Vector3(x+0.30,crest-0.34,0.19)
			bar(a1,b1,RED,0.11,0.16)
			bar(b1,c1,RED,0.11,0.16)
			bar(c1,c1-Vector3.UP*0.38,RED,0.12,0.16)
	for j in 2:
		var low := h-0.36 if j == 0 else y+1.72
		var height := 0.46 if j == 0 else 1.11
		_lancet(0,low,0.52,height,0.36)
		for i in range(10 if j == 0 else 16):
			var t := i*0.105
			box("iron",Vector3(0,low+t,0.50),Vector3(0.95-maxf(0,t-height)*1.22,0.046,0.075))
	var metal := "paint:#c6ad77"
	box(metal,Vector3(0,y+4.93,0.42),Vector3(0.12,1.71,0.13))
	box(metal,Vector3(0,y+5.21,0.42),Vector3(1.05,0.12,0.13))

func _church_joinery() -> void:
	# Three dark double doors with separate pointed transoms.
	for x: float in [-4.28,0.0,4.28]:
		var z := 0.39 if x == 0 else 0.30
		var height := 2.64 if x == 0 else 2.32
		for side: float in [-1.0,1.0]:
			var px := x+side*0.386
			box("iron",Vector3(px,3.61+height/2,z),Vector3(0.747,height,0.11))
			box(INK,Vector3(px,3.60+height/2,z+0.063),Vector3(0.55,height-0.39,0.04))
			box("iron",Vector3(x+side*0.12,4.64,z+0.137),Vector3(0.043,0.23,0.063))
		box("paint:#f7c16b",Vector3(x,4.14+height+1.06,z+0.09),Vector3(0.12,0.21,0.13))
	for i in 3:
		for j in 4:
			var x := (i-1)*0.54
			var y := 9.58+j*0.66
			box("paint:#60798b" if (i+j)%2 else "paint:#667c71",Vector3(x,y,0.35),Vector3(0.50,0.60,0.03))
			detail_rod(Vector3(x-0.21,y-0.27,0.39),Vector3(x+0.21,y+0.27,0.39),"iron",0.02)
			detail_rod(Vector3(x+0.21,y-0.27,0.39),Vector3(x-0.21,y+0.27,0.39),"iron",0.02)
	for side: float in [-1.0,1.0]:
		box("iron",Vector3(side*0.41,1.27,2.57),Vector3(0.80,2.32,0.12))
		box(INK,Vector3(side*0.41,1.13,2.65),Vector3(0.56,1.70,0.05))
		box(STONE,Vector3(side*1.61,1.58,2.55),Vector3(0.77,1.21,0.11))
		box("iron",Vector3(side*1.61,0.92,2.58),Vector3(0.90,0.09,0.18))
		for i in 8:
			var a := i*PI/8
			var b := (i+1)*PI/8
			var p := Vector3(side*1.61,2.18,2.61)
			face([p,p+Vector3(cos(a),sin(a),0)*0.38,p+Vector3(cos(b),sin(b),0)*0.38],STONE)
	for i in 14:
		var a := i*PI/14
		var b := (i+1)*PI/14
		var p := Vector3(0,2.42,2.56)
		var left := p+Vector3(cos(a)*0.91,sin(a)*0.24,0)
		var right := p+Vector3(cos(b)*0.91,sin(b)*0.24,0)
		face([p,left,right],INK)
		bar(left,right,RED,0.18,0.23)
	box("paint:#ffbb62",Vector3(0,2.98,2.67),Vector3(0.22,0.21,0.26))

# East Franklin, N 28th toward N 29th. See docs/Franklin_East.md.
func _east_block() -> void:
	var corner := Vector2(349.236,371.332)
	var joint := Vector2(354.264,374.948)
	var next := Vector2(358.926,378.321)
	_terrace(corner,joint,48.07,55.55,"street_green")
	_terrace(joint,next,48.28,55.59,"paint:#734537")
	var w := _wall(next,Vector2(365.204,382.836),48.42,9.72,"broad_bay_brick")
	_fretwork_house(w)
	# The alley reveals the east masonry return. Keep its openings unspecified.
	_wall(Vector2(365.204,382.836),Vector2(381.115,360.770),48.42,9.72,"broad_bay_brick")
	_flush_lot()
	_duplex()

func _cornice(w: float,h: float,brackets: bool) -> void:
	var drop := 0.76 if brackets else 0.32
	band(w,h-drop,STONE,0.09,0.22)
	band(w,h-0.11,WHITE,0.16,0.46)
	band(w,h,STONE,0.06,0.54)
	var count := ceili(w/0.29)
	for i in count:
		box(WHITE,Vector3(w*((i+0.5)/count-0.5),h-0.24,0.24),Vector3(0.094,0.12,0.18))
	if brackets:
		for i in 8:
			var x := (i-3.5)*w/7.33
			box(WHITE,Vector3(x,h-0.47,0.16),Vector3(0.145,0.56,0.25))
			bar(Vector3(x,h-0.66,0.17),Vector3(x,h-0.20,0.41),STONE,0.105,0.14)

func _raised_porch(w: float,profile: Dictionary) -> void:
	var span: Array = profile.porch_span
	var width := w*(float(span[1])-float(span[0]))
	var x := w*((float(span[0])+float(span[1]))/2-0.5)
	var depth: float = profile.porch_depth_m
	var rise: float = profile.deck_rise_m
	profile.built_up_porch = true
	profile.stair_rails = true
	profile.porch_post_caps = true
	profile_porch(w,0,profile)
	box(RED,Vector3(x,-0.48,depth/2),Vector3(width,0.94,depth))
	_solid(Vector3(x,rise/2-0.48,depth/2),Vector3(width,rise+0.96,depth))
	var run := ceili(rise/0.18)*0.21
	for stair: float in profile.entry_stairs:
		var sx := w*(stair-0.5)
		box("coping",Vector3(sx,-0.48,depth+run/2),Vector3(profile.entry_width_m,0.9,run))
		_solid(Vector3(sx,rise/2-0.5,depth+run/2),Vector3(profile.entry_width_m,rise+1.0,run))

func _terrace(a: Vector2,b: Vector2,grade: float,roof: float,door_paint: String) -> void:
	var h := roof-grade
	var w := _wall(a,b,grade,h,RED)
	var entry := -w*0.32
	box(RED,Vector3(entry,h/2,0.08),Vector3(w*0.329,h,0.145))
	_cornice(w,h,false)
	for i in 3:
		var x := (i-1)*0.32*w
		for sill in [1.19,4.30]:
			if i == 0 and sill<2: continue
			var height := 1.96 if sill<2 else 1.86
			var offset := 0.125 if i == 0 else 0.0
			pane(x,sill,height,0.91,"turret_stone",false,false,false,"sash_reflection_low",offset,true)
			box("paint:#c9ae85",Vector3(x,sill+height+0.10,0.145+offset),Vector3(1.12,0.17,0.16))
			box(STONE,Vector3(x,sill-0.055,0.14+offset),Vector3(1.06,0.11,0.23))
	var old := frame
	frame = old.translated_local(Vector3(0,0,0.13))
	_door(entry,0.91,2.46)
	box(door_paint,Vector3(entry,1.92,0.29),Vector3(0.94,2.01,0.04))
	for y in [1.43,2.37]:
		box("wood_joint",Vector3(entry,y,0.311),Vector3(0.76,0.81,0.021))
		box(door_paint,Vector3(entry,y,0.33),Vector3(0.67,0.72,0.025))
	frame = old
	_raised_porch(w,{"porch_span":[0.013,0.347],"porch_depth_m":1.47,
		"porch_eave_m":3.66,"deck_rise_m":0.91,"porch_rise_m":0.52,"hip_porch":true,
		"post_count":2,"entry_stairs":[0.18],"entry_width_m":1.56,
		"curved_porch_brackets":true,"porch_fretwork":true})

func _fretwork_house(w: float) -> void:
	_cornice(w,9.72,true)
	for i in 3:
		var x := w*0.31*(i-1)
		_sash(x,5.36,2.25,1.07,false,false)
		box(WHITE,Vector3(x,7.76,0.17),Vector3(1.57,0.26,0.25))
		if i<2: _sash(x,1.42,2.58,1.06,false,false)
	var entry := w*0.31
	box(WHITE,Vector3(entry,2.69,0.11),Vector3(1.68,3.10,0.18))
	box(INK,Vector3(entry,3.98,0.23),Vector3(1.42,0.34,0.09))
	for side: float in [-1.0,1.0]:
		var x := entry+side*0.35
		box("wood_joint",Vector3(x,2.44,0.22),Vector3(0.68,2.52,0.08))
		box(INK,Vector3(x,2.92,0.28),Vector3(0.46,1.26,0.052))
		box(WHITE,Vector3(x,1.77,0.28),Vector3(0.47,0.73,0.05))
	_raised_porch(w,{"porch_span":[0.01,0.99],"porch_depth_m":2.08,
		"porch_eave_m":4.49,"deck_rise_m":1.16,"porch_rise_m":0.37,
		"porch_posts":[0.04,0.34,0.66,0.96],"entry_stairs":[0.81],"entry_width_m":1.88,
		"rail_span":[0.04,0.66],"curved_porch_brackets":true,"porch_fretwork":true,
		"turned_porch_posts":true,"standing_seam_porch":true})
	for x in [-0.46*w,-0.16*w,0.16*w,0.46*w]:
		for side: float in [-1.0,1.0]:
			if absf(x+side*0.62)>w/2: continue
			for i in 5:
				var px: float = x+side*(0.12+i*0.105)
				var drop := 0.49-0.082*i
				box(WHITE,Vector3(px,4.24-drop/2,2.025),Vector3(0.044,drop,0.064))
			bar(Vector3(x,3.69,2.02),Vector3(x+side*0.59,4.19,2.02),WHITE,0.057,0.07)

func _duplex() -> void:
	# Both fronts lie on one line. A continuous porch and roof bridge the split
	# in the source footprints. Only the front of 2814 needs a height correction.
	var west := Vector2(379.668,393.279)
	var east := Vector2(388.395,399.566)
	var w := _wall(west,east,48.55,9.55,RED)
	var half := w/2
	var split := west.distance_to(Vector2(383.489,396.020))-half
	band(w,7.92,"paint:#876654",0.115,0.32)
	box(RED,Vector3((split-half)/2,8.25,-1.57),Vector3(half+split,2.60,3.14))
	shingle_slope(Vector3(-half,7.94,0.25),Vector3(half,7.94,0.25),
		Vector3(-half,9.64,0.08),Vector3(half,9.64,0.08),true)
	for side: float in [-1.0,1.0]:
		var center := side*(half-1.75)
		storefront_bay(w,0,9.55,RED,{"center":0.5+center/w,"width":3.31/w,
			"bottom":0.442,"eave":0.832,"front_width_fraction":0.415,
			"depth_m":0.96,"window_sill":0.55,"window_height":0.205,
			"front_eave_offset_m":0.0,"both_returns":true,"front_sash_fraction":0.68,
			"cornice":"#977260","hood_rise_m":1.83})
		_sash(side*1.01,5.25,1.96,0.97,false,false)
		_sash(side*2.76,1.36,2.41,0.89,false,false)
		_door(side*1.08,1.01,2.89)
	_raised_porch(w,{"porch_span":[0.24,0.76],"porch_depth_m":2.01,"porch_eave_m":4.18,
		"deck_rise_m":1.01,"porch_posts":[0.25,0.5,0.75],"entry_stairs":[0.40,0.60],
		"entry_width_m":1.61,"rail_spans":[[0.25,0.32],[0.68,0.75]],"hip_porch":true})
	_wall(east,Vector2(401.18,381.84),48.55,9.55,RED)
	_flush_lot()

# The three lots east of the previous pair have terrain but no baked shell.
# Use the projected front edge as the porch edge, inset the living volume.
func _park_corner() -> void:
	var a := Vector2(385.78,403.20)
	var b := Vector2(391.27,407.15)
	var c := Vector2(395.52,410.22)
	var d := Vector2(400.90,414.09)
	var axis := (c-a).normalized()
	var inset := Vector2(axis.y,-axis.x)*2.14
	var width := _wall(a+inset,c+inset,48.32,9.56,RED)
	var split := a.distance_to(b)-width/2
	# The shallower east rear wing steps in at the yard.
	_mass(-width/2,split,24.17,9.56,RED)
	_mass(split,width/2,11.88,9.56,RED)
	_mass(split,width/2-1.56,24.17,9.56,RED,11.88)
	_cornice(width,9.56,true)
	band(width,9.18,"paint:#c0aa8e",0.41,0.24)
	for side in 2:
		var lo := -width/2 if side==0 else split
		var hi := split if side==0 else width/2
		for i in 3:
			var x := lerpf(lo,hi,0.16+i*0.34)
			_sash(x,5.23,2.25,0.91,false,false)
			box(STONE,Vector3(x,7.58,0.14),Vector3(1.15,0.16,0.16))
			if i == (2 if side==0 else 0):
				_door(x,1.28,2.89)
			else:
				_sash(x,1.56,2.46,0.95,false,false)
	var joint := (split+width/2)/width
	_raised_porch(width,{"porch_span":[0.005,0.995],"porch_depth_m":2.14,
		"porch_eave_m":4.51,"deck_rise_m":1.28,"porch_rise_m":0.42,
		"porch_posts":[0.02,0.27,joint-0.175,joint,joint+0.15,0.98],
		"entry_stairs":[joint-0.093,joint+0.071],"entry_width_m":1.67,
		"rail_spans":[[0.02,joint-0.175],[joint+0.15,0.98]],
		"curved_porch_brackets":true,"standing_seam_porch":true})
	_front_garden(-width/2,split-2.05,2.04)
	_front_garden(split+1.92,width/2,2.04)
	for x: float in [-width/2+0.26,split,width/2-0.26]:
		for i in 6:
			var px := x+0.1*i
			bar(Vector3(px,4.05+i*0.055,2.11),Vector3(px,4.44,2.11),WHITE,0.048,0.075)
	_flush_lot()

	var w := _wall(c+inset,d+inset,48.22,7.24,"broad_bay_brick")
	_mass(-w/2,w/2,11.88,7.24,"broad_bay_brick")
	band(w,7.19,STONE,0.18,0.41)
	var half := w/2+0.14
	for edge: float in [0.21,-12.09]:
		shingle_slope(Vector3(-half,7.24,edge),Vector3(half,7.24,edge),
			Vector3(-half,8.89,-2.92),Vector3(half,8.89,-2.92),true)
	for side: float in [-1,1]:
		var x := side*w/2
		face([Vector3(x,7.22,0),Vector3(x,8.89,-2.92),Vector3(x,7.22,-11.88)],"broad_bay_brick")
	var offset := -w*0.21
	_gable(offset,7.2,1.38,1.4,0.235,WHITE)
	for side: float in [-1,1]:
		var eave := Vector3(offset+side*1.38,7.22,0.23)
		face([eave,Vector3(offset,8.6,0.23),Vector3(offset,8.6,-2.32)],"turret_slate")
	var hub := Vector3(offset,7.76,0.276)
	for i in 16:
		var v := Vector3(cos(i*PI/8),sin(i*PI/8),0)*0.286
		var u := v.rotated(Vector3.BACK,PI/8)
		face([hub,hub+v,hub+u],INK)
		bar(hub+v,hub+u,WHITE,0.065,0.065)
		if i%2==0: bar(hub,hub+v,WHITE,0.03,0.03)
	for x: float in [offset-0.48,offset+0.48,2.17]:
		_sash(x,4.95,1.65,0.87,false,false)
	for x: float in [-2.08,0]:
		_sash(x,1.85,1.95,1.08,false,false)
	_door(2.16,1.41,2.51)
	_raised_porch(w,{"porch_span":[0.018,0.982],"porch_depth_m":2.14,
		"porch_eave_m":4.18,"deck_rise_m":1.41,"porch_rise_m":0.38,
		"porch_posts":[0.04,0.72,0.96],"entry_stairs":[0.826],"entry_width_m":1.63,
		"rail_span":[0.04,0.72],"hip_porch":true})
	for x: float in [-w*0.46,w*0.22,w*0.46]:
		box(RED,Vector3(x,1.74,2.05),Vector3(0.42,0.78,0.44))
		box(STONE,Vector3(x,2.17,2.05),Vector3(0.48,0.12,0.48))
		box(WHITE,Vector3(x,3.17,2.05),Vector3(0.29,1.94,0.28))
	_gable(2.16,4.14,1.02,0.63,2.25,WHITE)
	face([Vector3(1.18,4.14,2.28),Vector3(3.14,4.14,2.28),Vector3(2.16,4.74,2.28)],STONE)
	_front_garden(-w/2,1.26,2.04)
	for i in 6:
		box(RED,Vector3(3.11,1.24-i*0.18,2.31+i*0.25),Vector3(0.22,0.53,0.28))
	_wall(d+inset,Vector2(409.1,402.72),48.22,7.24,"broad_bay_brick")
	for x in [1.42,3.32]:
		_sash(x,4.85,1.41,0.91,false,false)
	_sash(3.32,2.23,1.25,0.96,false,false)
	box(STONE,Vector3(0.13,0.87,0.12),Vector3(1.08,2.25,0.14))
	box("street_green",Vector3(0.13,0.79,0.21),Vector3(0.91,2.1,0.07))
	_flush_lot()

func _mass(left: float,right: float,depth: float,height: float,finish: String,start := 0.0) -> void:
	var center := Vector3((left+right)/2,height/2-0.51,-(start+depth)/2)
	var size := Vector3(right-left,height+1,depth-start)
	box(finish,center,size)
	box("turret_slate",Vector3(center.x,height,center.z),Vector3(size.x,0.07,size.z))
	_solid(center,size)

func _front_garden(left: float,right: float,depth: float) -> void:
	var length := right-left
	var x := (left+right)/2
	box(RED,Vector3(x,0.48,2.16),Vector3(length,1.45,0.12))
	box("paint:#546538",Vector3(x,-0.25,2.14+depth/2),Vector3(length,0.54,depth))
	box(RED,Vector3(x,-0.15,2.14+depth),Vector3(length,0.43,0.15))
	box("coping",Vector3(x,0.075,2.14+depth),Vector3(length,0.07,0.17))
	var n := ceili(length/0.79)
	for i in n:
		var px := left+length*(i+0.5)/n
		var radius := 0.49+0.1*cos(i*1.9)
		preload("res://tools/libby_planting.gd").mound(self,Vector3(px,0.2,2.78+0.18*sin(i)),
			Vector3(0.56,radius,0.51),"paint:#395634" if i%3 else "paint:#68763a")
	_solid(Vector3(x,-0.18,2.14+depth/2),Vector3(length,0.51,depth))
