extends "res://tools/civic_landmarks.gd"
## Street views and survey controls in docs/Bank_Street_Infill.md.
const SAND="paint:#c1ad8d"
const PIER="paint:#393338"
const METAL="paint:#a4a4a0"
const BLUE="paint:#526575"
const VENT="paint:#3f4140"
const CREAM="paint:#d1c3ac"
const COPPER="paint:#9a7364"

static func install(stream:Node):
	# Replace the Madison extrusion to recess the lobby within the shell.
	var site={"pts":[[-908.7,-674.9],[-902.9,-626.0],[-878.1,-629.0],[-883.9,-677.8]]}
	_replace_shell(stream,site,"rva_shockoe_slip_em002_np001",10,99,"Madison")

func assemble()->Node3D:
	root=Node3D.new()
	root.name="BankStreetFronts"
	_madison()
	_annex()
	_general()
	for key in boxes:bake_boxes(key,boxes[key])
	for c in root.get_children():
		if c is MeshInstance3D:c.visibility_range_end=1600
	Finish.dress(root,materials,{
		SAND:Finish.stone("c2b299",Vector2(1.52,1.91),.009,.062,.4,false),
		CREAM:Finish.stone("cbbda6",Vector2(2.44,1.06),.01,.052,.39,false),
		BLUE:Finish.glass("7e97a3",.42),WINDOW:Finish.glass("567784",.36),
		METAL:Finish.panels("a4a099")})
	return root

func _mass(key:String,p:Vector3,s:Vector3):
	box(key,p,s)
	_solid(p,s)

func _madison():
	var x=Vector3(24.8,0,-2.95).normalized()
	var base=Transform3D(Basis(x,Vector3.UP,x.cross(Vector3.UP)),Vector3(-893.4,0,-651.93))
	frame=base
	_mass(ASH,Vector3(0,30.5,0),Vector3(24.98,12.8,49.17))
	_mass(BLUE,Vector3(0,39.08,0),Vector3(19.48,4.4,43.68))
	_mass(SAND,Vector3(0,69.33,0),Vector3(24.98,56.2,49.17))
	_b(ASH,0,97.46,0,25.07,.16,49.31)
	_b(DARK,0,97.57,0,24.46,.1,48.7)
	# Short ends in views 16 and 30. The long window grid is seen from the east.
	for side in 4:
		var wide=side%2==1
		var width=49.17 if wide else 24.98
		frame=_wall(base,side,12.49 if wide else 24.585)
		var n=8 if wide else 4
		for j in n+1:
			var u=(width-.92)*(float(j)/n-.5)
			_mass(PIER,Vector3(u,39.08,-.44),Vector3(.72,4.36,.72))
		if side==3:continue
		for j in 2*n+1:_b(PIER,(width-5.5)*(float(j)/(2*n)-.5),39.03,-2.7,.105,4.23,.18)
		if side==2:
			for j in [-1,1]:
				_b(WINDOW,j*.72,38.34,-2.59,1.38,2.86,.12)
				_b(EDGE,j*.14,38.1,-2.47,.045,.78,.1)
			_b(METAL,0,39.83,-2.46,3.47,.17,.64)
		var pitch=(width-.74)/(n*4)
		for i in n*4:
			var u=pitch*(i+.5-n*2)
			for j in 13:
				var y=44.15+j*3.83
				_b(PIER,u,y,.038,1.05,1.94,.118)
				_b(BLUE if (i+j*7)%9>1 else WINDOW,u,y,.104,.947,1.827,.036)
			_b(VENT,u,95.5,.044,.87,2.25,.14)
			for k in 3:_b(DARK,u-.25+k*.25,95.5,.131,.044,2.23,.067)
		for i in n*4+1:
			var group=i%4==0
			_b(SAND,pitch*(i-n*2),69.34,.126 if group else .073,.32 if group else .165,56.09,.41 if group else .224)
	frame=base
	for j in [-1,1]:_b(METAL,j*7,100.57,0,.085,6.1,.085)

func _annex():
	# Clad the existing 50.15 x 24.1 m Annex, preserving collision and Broad grade.
	var x=Vector3(39.9,0,30.35).normalized()
	var base=Transform3D(Basis(x,Vector3.UP,x.cross(Vector3.UP)),Vector3(-720.45,0,-736.25))
	frame=base
	_b(ASH,0,90.92,0,50.6,.29,24.54)
	_mass(CREAM,Vector3(0,92.56,0),Vector3(39.7,3.21,14.3))
	_b(METAL,0,94.21,0,40.2,.19,14.85)
	for side in 4:
		var end=side%2==1
		var width=24.46 if end else 50.44
		frame=_wall(base,side,25.13 if end else 12.17)
		_b(CREAM,0,58.9,-.08,width,64,.45)
		_b(ASH,0,32.5,.14,width,6,.18)
		if side==1:continue
		var strips=1 if end else 8
		for i in strips:
			var u=0 if end else (i-3.5)*5.19
			var w=1.83 if end else 2.91
			_b(METAL,u,62.22,.21,w+.22,53.64,.16)
			for j in 17:
				var y=37.02+j*3.15
				_b(BLUE,u,y+.75,.33,w,1.47,.116)
				_b("paint:#46575a" if side in [2,3] else (COPPER if i==1 or i==2 else ASH),u,y-.78,.326,w,1.48,.11)
			for j in [-1,0,1]:_b(METAL,u+j*w*.5,62.22,.427,.082,53.63,.14)
			if side==2:
				_b(CREAM,u,88.45,.52,w+.33,2.64,.21)
				for sign_side in [-1,1]:
					_b(BLUE,u+sign_side*.43,88.36,.65,.75,1.05,.08)
					_b(METAL,u+sign_side*.43,88.36,.7,.75,.07,.08)
			elif not end:
				for sign_side in [-1,1]:
					_b(CREAM,u+sign_side*(w*.5+.35),62.84,.38,.57,56.12,.6)


func _general():
	# OSM 113038406, Broad frontage. Datum is shared with the Annex.
	var axis=Vector3(56.93,0,44.25).normalized()
	var base=Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),Vector3(-804.49,0,-815.86))
	frame=base
	_mass(CREAM,Vector3(36.055,58.85,9.7),Vector3(72.11,1.03,19.4))
	_b(SAND,36.055,59.42,9.7,72.18,.14,19.45)
	_b(CREAM,72.18,46.2,9.7,.42,24.6,19.41)
	_b(CREAM,72.34,57.5,9.7,1.44,.46,19.55)
	frame=_wall(base.translated_local(Vector3(36.055,0,0)),2,0)
	_b(CREAM,0,46.4,.13,72.14,25.9,.47)
	_b(SAND,0,38.63,.46,72.2,6.46,.36)
	for y in [41.74,42.05,55.9,57.15,59.32]:
		_b(CREAM,0,y,.6,72.44,.23,.76)
	_b(CREAM,0,57.5,.64,73.56,.46,1.97)
	for i in 49:_b(SAND,(i-24)*1.48,57.11,1,.32,.38,.76)
	for sign_side in [-1,1]:
		_b(CREAM,sign_side*35.35,58.63,.24,1,2.22,.87)
	for i in range(-8,9):
		var u=i*4.06
		var center=absi(i)<2
		_b(VENT,u,48.94,.415,2.5,13.54,.1)
		for side in [-1,1]:
			_b(CREAM,u+side*1.62,48.94,.68,.89,13.6,.95 if center else .64)
		if center:
			_b(WINDOW,u,48.86,.5,2.16,13.25,.07)
			_b(BRONZE,u,43.51,.55,.095,2.91,.11)
			_b(BRONZE,u,45,.56,2.21,.15,.11)
			continue
		_b(BLUE,u,40.18,.69,2.12,1.99,.13)
		for j in 3:
			var y=43.82+4.49*j
			_b(BLUE,u,y,.51,2.22,3.36,.1)
			for k in [-1,0,1]:_b(METAL,u,y+k*1.34,.61,2.25,.058,.09)
		for k in [-1,0,1]:
			_b(METAL,u+k*.81,48.92,.64,.068,13.47,.13)
			_b(METAL,u+k*.74,40.18,.79,.065,2,.08)
		_b(METAL,u,40.18,.79,2.15,.072,.08)
	for j in 19:
		var top=42.16-.175*j
		_mass(SAND,Vector3(0,(top+36)*.5,1.29+j*.32),Vector3(13,top-36,.33))
	for k in [-1,0,1]:
		detail_rod(Vector3(k*6.25,43.13,1.26),Vector3(k*6.25,39.98,7.03),BRONZE,.046)
		for j in [0,6,12,18]:_b(BRONZE,k*6.25,42.63-.175*j,1.29+j*.32,.065,1,.065)
	# Enclosed pedestrian link over Old 14th.
	frame=base.translated_local(Vector3(81,44.68,10.5))
	_b(BLUE,0,0,0,18.64,3.46,3.12)
	_solid(Vector3.ZERO,Vector3(18.77,3.82,3.45))
	for side in [-1,1]:
		_b(METAL,0,side*1.43,0,18.77,.96,3.45)
		for j in range(-12,13):
			_b(METAL,j*.738,0,side*1.61,.076,2.02,.13)
		_b(METAL,0,.65,side*1.61,18.47,.078,.13)
