extends "res://tools/grace_crossing.gd"
## Jefferson Park upper edge. Endpoints run left to right as seen from the street.
const HitchProbe := preload("res://tools/hitch_probe.gd")
## XZ, entrance grade, cooked shell top, finish. See docs/Jefferson_Crest.md.
const BUFF := "brick:#bc9171"
const ROSE := "brick:#aa6453"
const SLATE := "turret_slate"
const PALE := "paint:#c6cecb"
const LOTS := {
	"em001_np001": [
		[1910,-49.86,-532.74,-42.1,-532.46,45.6,52.43,RED],
		[1912,-40.44,-534.77,-28.92,-534.19,45.65,52.91,RED],
		[1914,-28.61,-532.14,-21.05,-531.87,45.6,52.84,RED],
		[1916,-17.81,-531.76,-11.55,-531.68,45.85,53.0,BUFF],
		[1920,-9.71,-532.06,-1.75,-531.75,46.05,53.0,BUFF]],
	"ep000_np001": [
		[1922,1.09,-533.14,8.71,-532.89,46.1,53.1,PALE],
		[1926,20.62,-529.98,28.64,-529.72,45.78,53.0,RED],
		[2008,67.89,-497.12,74.44,-497.05,44.25,54.4,"brick:#a73a2e"],
		[2010,77.23,-495.19,83.03,-495.11,43.76,54.1,BUFF],
		[507,59.59,-530.26,59.76,-536.14,48.03,54.9,PALE],
		[509,60.21,-539.71,60.46,-545.71,48.25,55.2,"paint:#e2d6bd"],
		[513,52.72,-550.08,52.99,-555.88,45.3,55.3,PALE],
		[517,60.58,-556.7,60.94,-563.62,46.65,54.6,"paint:#b5c5c0"],
		[519,60.94,-563.62,61.29,-570.56,46.05,54.3,PALE]],
	"ep000_np000": [
		[2012,86.87,-494.99,93.07,-494.64,43.5,54.02,BUFF],
		[2014,94.41,-494.31,101.29,-494.07,43.25,53.69,BUFF],
		[2016,103.35,-494.04,109.6,-493.75,43.05,53.47,ROSE]]
}

static func install(stream: Node) -> void:
	var apply := func(path: String, layer: Node3D):
		var probe_started := Time.get_ticks_usec()
		var cell := path.get_file().trim_prefix("buildings_rva_church_hill_").trim_suffix(".scn")
		if cell in LOTS and not layer.has_node("JeffersonCrest"):
			var group := new().build_cell(cell, stream)
			layer.add_child(group)
			group.global_transform = Transform3D.IDENTITY
		HitchProbe.mark("cb.jefferson_crest", probe_started)
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path,stream.resident_layer(path))

func build_cell(cell: String, stage: Node = null) -> Node3D:
	root = Node3D.new()
	root.name = "JeffersonCrest"
	if cell == "ep000_np001":
		root.add_child(preload("res://tools/princess_anne_corner.gd").new().build_corner(stage))
	for lot in LOTS[cell]:
		var h: float = lot[6]-lot[5]
		var a := Vector2(lot[1],lot[2])
		var b := Vector2(lot[3],lot[4])
		var west: bool = lot[0] < 600
		var w := _wall(b if west else a,a if west else b,lot[5],h,lot[7])
		_house(lot[0],w,h,lot[7])
		_returns(lot[0],lot[5],h,lot[7])
	_queue_finish_bakes(stage, root)
	return root

func _house(n: int,w: float,h: float,wall: String) -> void:
	var hill := n < 600
	var deck := 2.85 if n == 513 else (0.68 if hill else (1.16 if n >= 2000 else 0.81))
	var eave := h if hill else minf(h+0.54,8.52)
	var level := (eave-deck-0.3)*0.5
	var bay := n in [1916,1920,2008,2010,2012,2014]
	var entry := w*0.28 if bay or n==509 else -w*0.28
	if hill or n == 1922:
		for i in int(h/0.18):
			band(w,h-i*0.18,"paint:#acaca1",0.021,0.064)
	if eave > h: box(wall,Vector3(0,h+0.24,-0.12),Vector3(w,0.55,0.32))
	band(w,deck-0.82,STONE,1.62,0.105)
	band(w,deck,WHITE,0.13,0.19)
	var count := 2 if n in [513,1926] else (4 if w>8 else 3)
	for i in count:
		var x := lerpf(-w*0.28,w*0.28,float(i)/(count-1))
		if bay and x < 0.25: continue
		for floor_index in 2:
			if floor_index == 0 and absf(x-entry)<1.15: continue
			var y := deck+level*floor_index+0.58
			_sash(x,y,level-1.11,1.28 if count==2 else 0.92,n in [2010,2014],false)
			if n==1926:
				for dx in [-0.45,0.0,0.45]:
					box(WHITE,Vector3(x+dx,y+(level-1.1)/2,0.2),Vector3(0.05,level-1.1,0.05))
	pane(entry,deck,level-0.38,1.1,WHITE,true,false,false,"street_green")
	box("dark_store_glass",Vector3(entry,deck+level-0.63,0.2),Vector3(1.06,0.35,0.06))
	for dx in [-0.24,0.24]:
		box("shutter",Vector3(entry+dx,deck+0.91,0.2),Vector3(0.36,1.43,0.06))
	_cornice(w,eave)
	if not hill or n in [507,509]:
		var rise := maxf(1.35,h-eave+0.2)
		if hill:
			box(SLATE,Vector3(0,eave+0.52,-0.4),Vector3(w,1.05,0.84))
		quad(Vector3(-w/2,eave,0.31),Vector3(w/2,eave,0.31),
			Vector3(-w/2,eave+rise,-1.22),Vector3(w/2,eave+rise,-1.22),SLATE)
		for side: float in [-w/2,w/2]:
			face([Vector3(side,eave,0.3),Vector3(side,eave+rise,-1.22),Vector3(side,eave,-1.22)],wall)
		if h>eave: box(SLATE,Vector3(0,(h+eave)/2,0.06),Vector3(w,h-eave,0.07))
		if n in [1922,1926,1912,1910]:
			for x: float in [-w*0.245,w*0.245]:
				box(WHITE,Vector3(x,eave+0.64,-0.46),Vector3(1.78,1.28,1.12))
				pane(x,eave+0.23,0.9,1.25,WHITE,false,n==1922)
				box(WHITE,Vector3(x,eave+1.28,-0.42),Vector3(2.02,0.13,1.32))
				if n!=1926: trimmed_pediment(x,2,eave+1.3,0.6,0.2,PALE,WHITE)
		if n in [2008,2010,2012,2014]:
			var dx := w*0.248
			box(wall,Vector3(dx,eave+0.69,0.08),Vector3(1.55,1.42,0.34))
			pane(dx,eave+0.36,0.83,0.78,WHITE,false,true,false,"shutter",0.26)
			trimmed_pediment(dx,1.84,eave+1.36,0.56,0.29,wall,WHITE)
		if not hill:
			box(wall,Vector3(w/2-0.42,h+0.53,-3.1),Vector3(0.72,2.1,0.89))
			box(STONE,Vector3(w/2-0.42,h+1.52,-3.1),Vector3(0.83,0.16,1.01))
	if bay: _bow(n,-w*0.222,w*0.52,deck,level,eave,wall)
	var short_porch := n in [2008,2010,1916,1920]
	_veranda(n,0.04 if short_porch else -w/2,w/2,deck,level,entry,1.91)

func _cornice(w: float,y: float) -> void:
	band(w,y-0.21,WHITE,0.26,0.26)
	band(w+0.14,y,WHITE,0.14,0.44)
	for i in int(w/0.31):
		box(WHITE,Vector3(-w/2+0.15+i*0.31,y-0.17,0.3),Vector3(0.11,0.17,0.18))

func _bow(n: int,x: float,w: float,deck: float,level: float,eave: float,wall: String) -> void:
	var saved := frame
	var rim := PackedVector3Array()
	var radius := w/2
	for i in 4:
		var angle := PI*i/3
		rim.append(Vector3(x-radius*cos(angle),eave,radius*sin(angle)))
	for i in 3:
		var a := rim[i]
		var b := rim[i+1]
		var axis := (b-a).normalized()
		frame = saved*Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),(a+b)/2-Vector3.UP*eave)
		var span := a.distance_to(b)
		skin(span,-1,eave,wall)
		band(span,deck-0.89,STONE,1.8,0.07)
		for j in 2:
			_sash(0,deck+0.58+j*level,level-1.16,minf(span-0.42,0.99),false,false)
		_cornice(span,eave)
	frame = saved
	face([rim[0],rim[1],rim[2]],SLATE)
	face([rim[0],rim[2],rim[3]],SLATE)
	for i in [4,5]:
		rim.append(Vector3(x-radius*cos(PI*i/3),eave,radius*sin(PI*i/3)))
	var peak := Vector3(x,eave+2.65,0)
	for i in 6:
		face([rim[i],rim[(i+1)%6],peak],wall if n==2008 else SLATE)
		detail_rod(rim[i],peak,"iron",0.032)
	box("iron",peak,Vector3(0.07,0.52,0.07))

func _veranda(n: int,left: float,right: float,y: float,level: float,entry: float,d: float) -> void:
	var w := right-left
	var mid := (left+right)/2
	var top := y+level+0.08
	var trim := STONE if n==2010 else (RED if n==2014 else WHITE)
	if n==513:
		for x: float in [left+0.2,mid,right-0.2]:
			box(RED,Vector3(x,y/2-0.8,d-0.23),Vector3(0.37,y+1.6,0.37))
	else:
		box(STONE,Vector3(mid,y*0.5-0.56,d/2),Vector3(w,y+1.02,d))
	box(trim,Vector3(mid,y,d/2),Vector3(w+0.12,0.17,d+0.12))
	box(trim,Vector3(mid,top,d/2),Vector3(w+0.31,0.26,d+0.41))
	box(SLATE,Vector3(mid,top+0.18,d/2),Vector3(w+0.35,0.12,d+0.45))
	var spans := 1 if w<2 else (2 if w<5 else (4 if w>8 else 3))
	var pitch := (w-0.42)/spans
	for i in spans+1:
		var x := left+0.21+i*pitch
		var thick := 0.29 if n==2010 else 0.16
		box(trim,Vector3(x,(top+y)/2,d-0.12),Vector3(thick,level,thick))
		for cap in [y+0.16,top-0.23]:
			box(trim,Vector3(x,cap,d-0.12),Vector3(thick+0.14,0.3,thick+0.14))
		if i==spans: continue
		if n==2010:
			for j in 12:
				var a := PI*j/12
				var b := PI*(j+1)/12
				var center := Vector3(x+pitch/2,top-1.02,d-0.12)
				bar(center+Vector3(cos(a)*pitch/2,sin(a)*0.78,0),center+Vector3(cos(b)*pitch/2,sin(b)*0.78,0),STONE,0.26,0.43)
		if absf(x+pitch/2-entry)>pitch*0.5:
			for height in [0.21,0.89]:
				box(trim,Vector3(x+pitch/2,y+height,d-0.13),Vector3(pitch,0.1,0.12))
			for j in range(1,int(pitch/0.15)):
				box(trim,Vector3(x+j*0.15,y+0.55,d-0.13),Vector3(0.056,0.65,0.06))
		if n==2008:
			for j in int(pitch/0.11):
				box(trim,Vector3(x+j*0.11,top-0.32,d-0.11),Vector3(0.044,0.41,0.05))
	if entry<left: return
	var count := ceili(y/0.17)+2
	var step := clampf(entry,left+0.76,right-0.76)
	for i in count:
		var h := y-(i+1)*0.17
		box(STONE,Vector3(step,h/2-0.61,d+0.14+i*0.28),Vector3(1.52,h+1.22,0.31))
	for dx in [-0.73,0.73]:
		var start := Vector3(step+dx,y+0.84,d)
		var end := start+Vector3(0,-count*0.17,count*0.28)
		detail_rod(start,end,"iron",0.054)
		for p in [start,end]:
			detail_rod(p,p-Vector3.UP*1.03,"iron",0.047)

func _returns(n: int,grade: float,h: float,wall: String) -> void:
	if n==1926:
		var side := _wall(Vector2(21.42,-552.72),Vector2(20.62,-530.02),grade,h,wall)
		_cornice(side,h)
		for x in [-7.8,-4.2,1.8,6.5]:
			for y in [1.53,4.73]:
				_sash(x,y,1.69,0.88,false,false)
	var pts := []
	match n:
		2012: pts = [Vector2(86.87,-494.99),Vector2(87.5,-506.35)]
		2014: pts = [Vector2(94.41,-494.31),Vector2(94.85,-506.73)]
		2016: pts = [Vector2(103.35,-494.04),Vector2(103.93,-506.46)]
		509: pts = [Vector2(76.59,-539.04),Vector2(60.21,-539.71)]
		2008: pts = [Vector2(67.89,-497.12),Vector2(67.98,-506.44),Vector2(66.24,-506.45),Vector2(66.28,-510.78)]
		2010: pts = [Vector2(77.23,-495.19),Vector2(77.54,-517.97)]
		1926: pts = [Vector2(31.88,-552.35),Vector2(31.5,-541.33),Vector2(29.04,-541.42),Vector2(28.64,-530.01)]
		1922: pts = [Vector2(11.29,-549.68),Vector2(11.06,-542.15),Vector2(9,-542.21),Vector2(8.71,-532.89)]
		507: pts = [Vector2(74.59,-529.84),Vector2(59.59,-530.26)]
		513: pts = [Vector2(65.59,-549.49),Vector2(52.72,-550.08)]
	for i in range(1,pts.size()):
		var w := _wall(pts[i],pts[i-1],grade,h,wall)
		var eave := minf(h,8.52)
		_cornice(w,eave)
		if h>eave: box(SLATE,Vector3(0,(h+eave)/2,0.07),Vector3(w,h-eave,0.08))
		if n==1922 and i==3:
			_veranda(n,-w/2,w/2,0.81,2.95,-20,1.88)
		if w<3: continue
		var count := maxi(1,int(w/3.45))
		for j in count:
			var x := w*((j+0.5)/count-0.5)
			for y in [1.63,5.12]:
				if y+1.63<h: _sash(x,y,1.62,0.86,false,false)
