extends "res://tools/civic_landmarks.gd"
## Exposed faces only. Coordinates are from the cooked footprint rings.
const RED="paint:#9b4c37"
const DARKRED="paint:#783f32"
const BLUE="paint:#637080"
const SASH="paint:#d5c9b3"
const FRAME="paint:#332823"
const GLASS="paint:#32404b"
const IRON="paint:#343232"

func facade(a:Vector2,b:Vector2,y:float)->float:
	var axis=Vector3(b.x-a.x,0,b.y-a.y).normalized()
	frame=Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),Vector3(a.x+b.x,2*y,a.y+b.y)*.5)
	return a.distance_to(b)

func assemble()->Node3D:
	root=Node3D.new()
	root.name="FranklinStationFronts"
	_freight()
	_corner()
	_market_end()
	_shop(Vector2(-509.8,-290.7),Vector2(-514.5,-294.4),7.19,true)
	_shop(Vector2(-514.5,-294.4),Vector2(-518.9,-298),7.03,false)
	for key in boxes:bake_boxes(key,boxes[key])
	for child in root.get_children():
		if child is MeshInstance3D:child.visibility_range_end=580
	Finish.dress(root,materials,{RED:Finish.stone("935c4d",Vector2(.223,.078),.007,.15,.49),DARKRED:Finish.stone("774437",Vector2(.222,.078),.007,.14,.44),BLUE:Finish.stone("637181",Vector2(.218,.079),.006,.08,.3),GLASS:Finish.glass("859093",.39)})
	return root

func _window(x:float,y:float,w:float,h:float,trim:String,sill:String):
	_b(IRON,x,y,.154,w+.16,h+.13,.12)
	_b(GLASS,x,y,.226,w,h,.046)
	for side in [-1,1]:
		_b(trim,x+side*w*.5,y,.26,.065,h,.09)
		_b(trim,x,y+side*h*.5,.26,w+.07,.08,.09)
	_b(trim,x,y,.266,w,.065,.092)
	_b(sill,x,y-h*.5-.098,.23,w+.34,.124,.32)

func _door(x:float,y:float,w:float,h:float):
	_b(FRAME,x,y+h*.5,.2,w,h,.14)
	_b(GLASS,x,y+h*.69,.282,w*.78,h*.51,.04)
	for side in [-1,1]:
		_b(IRON,x+w*.21*side,y+h*.22,.28,w*.33,h*.31,.054)
		_b(FRAME,x+w*.52*side,y+h*.5,.28,.085,h+.09,.15)
	_b(BRONZE,x+w*.34,y+1,.36,.047,.4,.09)

func _cornice(w:float,h:float,key:String):
	_b(key,0,h,.26,w+.14,.16,.52)
	_b(key,0,h-.29,.185,w,.12,.37)
	for i in 17:_b(key,(i-8)*w/17,h-.153,.276,.112,.16,.235)

func _freight():
	var w=facade(Vector2(-689.4,-459.5),Vector2(-679.2,-449.9),10.14)
	_b(RED,0,4.32,.007,w,10.48,.235)
	_b(DARKRED,0,.33,.133,w,.4,.21)
	for i in 8:
		_b(RED,0,.73+.473*i,.151,w,.41,.125)
	_b(DARKRED,0,4.35,.22,w+.07,.21,.35)
	_b(RED,0,8.66,.159,w-.95,.83,.19)
	_b(DARKRED,0,8.19,.203,w-.9,.145,.22)
	for k in [-1,0,1]:
		for side in [-1,1]:
			var x=k*4.06+side*.57
			_window(x,6.38,.79,2.12,SASH,SASH)
			if k!=0:
				_window(x,2.24,.79,2.01,SASH,SASH)
				_b(RED,x,3.65,.24,1.12,.69,.16)
	_door(0,.59,1.52,2.95)
	_b(RED,0,3.94,.24,2.2,.67,.14)
	for i in 4:
		var step=Vector3(0,.075*i,1.16-.27*i)
		var size=Vector3(2.18,.16+.15*i,.35)
		box(SASH,step,size)
		_solid(step,size)
	for s in [-1,1]:
		detail_rod(Vector3(s*1.04,1.48,.31),Vector3(s*1.04,.99,1.39),IRON,.057)
		for j in 2:_b(IRON,s*1.04,.99-j*.45,.35+j,.055,.97,.055)
	for i in 3:
		_b(RED,0,9.54+i*.41,.016,w-2.6-i*3.42,.49,.3)
		_b(FRAME,0,9.81+i*.41,.03,w-2.52-i*3.42,.09,.39)
	_b(SASH,0,9.86,.204,2.65,.57,.08)
	w=facade(Vector2(-679.2,-449.9),Vector2(-672.1,-461.9),10.14)
	_b(RED,0,4.21,0,w,10.65,.26)
	for i in 4:_window((i-1.5)*3.3,6.38,.83,2.12,SASH,SASH)
	_window(1.65,2.23,.82,2.02,SASH,SASH)
	_b(DARKRED,0,8.33,.15,w,.47,.23)
	_b(FRAME,0,9.54,.04,w,.14,.34)
	# The office front is oblique to the loading wall. Fit the actual four corners.
	frame=Transform3D.IDENTITY
	var ring=[Vector3(-689.4,19.68,-459.5),Vector3(-679.2,19.68,-449.9),Vector3(-672.1,19.68,-461.9),Vector3(-679.8,19.68,-474.5)]
	face([ring[3],ring[2],ring[1],ring[0]],DARK)
	var hull=PackedVector3Array()
	for j in 4:
		var a=ring[j]
		var b=ring[(j+1)%4]
		var drop=Vector3.UP*2.66
		face([a-drop,b-drop,b,a],RED)
		hull.append(a)
		hull.append(a-drop)
	var body=StaticBody3D.new()
	var col=CollisionShape3D.new()
	body.position=Vector3(-680,18,-463)
	for i in hull.size():hull[i]-=body.position
	var solid=ConvexPolygonShape3D.new()
	solid.points=hull
	col.shape=solid
	body.add_child(col)
	root.add_child(body)
	bake_triangles(triangles,true)
	w=facade(Vector2(-670.3,-460.9),Vector2(-627.6,-527.6),9.27)
	_b(RED,0,3.28,0,w,9.08,.27)
	_b(ASH,0,.32,.42,w,2.53,1.18)
	_b(IRON,0,7.84,0,w,.17,.47)
	_b(ASH,0,6.01,1.63,w,.165,3.47)
	_b(SASH,0,5.94,3.33,w,.28,.16)
	for i in 11:
		var x=(i-5)*w/11
		_b(IRON,x,3.26,.19,5.84,3.53,.14)
		_b(SEAL,x,3.22,.28,5.58,3.38,.07)
		for j in 13:_b(DARK,x,1.71+j*.25,.33,5.58,.027,.028)
		for j in 12:
			var t=(j-6)*.45
			var u=t+.45
			detail_rod(Vector3(x+t,5.26-t*t*.056,.27),Vector3(x+u,5.26-u*u*.056,.27),DARKRED,.26)
		var post=x-w/22
		_b(SASH,post,5.21,.32,.14,1.59,.17)
		detail_rod(Vector3(post,4.46,.33),Vector3(post,5.94,2.97),SASH,.125)
const PARCHMENT="paint:#9d8972"
const SEAL="paint:#686968"

func _corner():
	var w=facade(Vector2(-496.7,-305.8),Vector2(-492.5,-302),7.49)
	var front=frame
	_b(RED,0,5.07,.008,w,12,.25)
	for i in [-1,0,1]:
		for j in 3:
			if i==0 and j==0:continue
			_window(i*1.79,1.88+3.42*j,.97,2.19,FRAME,ASH)
			_b(DARKRED,i*1.79,3.15+3.42*j,.175,1.33,.24,.22)
	_door(0,.08,1.22,2.99)
	_b(IRON,0,3.26,.59,1.65,.14,1.07)
	_cornice(w,11.13,IRON)
	for i in 4:_b(ASH,(i-1.5)*1.75,10.62,.24,.2,.89,.48)
	w=facade(Vector2(-485,-320.2),Vector2(-496.7,-305.8),7.49)
	_b(RED,0,5.05,0,w,12,.25)
	_b(PARCHMENT,0,1.24,.13,w,3.95,.07)
	for i in 3:_window(.45,1.83+3.42*i,1.03,2.18,FRAME,ASH)
	_window(-6.15,1.88,1.13,2.2,FRAME,ASH)
	_b(IRON,5.14,6.28,.18,5.87,4.49,.09)
	for i in [-1,1]:
		_b(SASH,5.14+i*2.91,6.28,.239,.06,4.48,.04)
		_b(SASH,5.14,6.28+i*2.22,.239,5.88,.06,.04)
	frame=frame.translated_local(Vector3(5.14,0,0))
	lettering("1710",7.32,96,.015,.264,Color("dad4c4"))
	lettering("EAST",6.1,66,.014,.264,Color("dad4c4"))
	lettering("FRANKLIN",4.98,66,.014,.264,Color("dad4c4"))
	frame=front.translated_local(Vector3(0,9.21,-9.31))
	_b(RED,0,0,0,5.63,3.85,18.59)
	_b(DARK,0,1.96,0,5.72,.12,18.65)
	_solid(Vector3.ZERO,Vector3(5.63,3.95,18.59))

func _shop(a:Vector2,b:Vector2,y:float,full:bool):
	var w=facade(a,b,y)
	# The shorter shop carries 1705 over the display windows in the April view.
	var top=8.69 if full else 7.83
	_b(BLUE if full else "paint:#475967",0,top*.5-.73,0,w,top+1.46,.26)
	_cornice(w,top,IRON)
	for i in [-1,0,1]:
		_window(i*w*.298,6.39 if full else 5.55,1.05,2.02,IRON,IRON)
	if not full:
		_b(IRON,0,7.23,.17,w,.63,.15)
		for i in [-1,0,1]:_b(WHITE,i*w/3,7.21,.26,w/3-.14,.39,.045)
		lettering("1705",3.99,64,.0034,.235,Color("17191c"))
	_b(GLASS,0,1.95,.174,w-.22,3.66,.105)
	var cell=(w-.28)/5
	for i in 6:
		var jamb=WHITE if full or i in [0,1,4,5] else IRON
		_b(jamb,(i-2.5)*cell,1.94,.26,.117 if jamb==WHITE else .055,3.79,.156)
	if full:_b(WHITE,0,2.62,.29,w,.135,.14)
	_b(WHITE,0,3.76,.25,w,.135,.14)
	_b(WHITE,cell*.5,.29,.277,4*cell,.58,.14)
	for i in 4:_b("paint:#bdbdb9",(i-1)*cell,.29,.359,cell-.12,.32,.032)
	_b(IRON,-2*cell,1.49,.288,cell-.05,2.96,.096)
	_b(GLASS,-2*cell,1.69,.349,cell-.23,2.16,.053)
	_b(BRONZE,-1.68*cell,1.17,.407,.032,.43,.057)
	if full:
		var length=facade(Vector2(-514.84,-284.43),a,y)
		_b(DARKRED,0,3.15,0,length,9.18,.19)
		_b(IRON,0,7.77,.08,length,.16,.21)


# 17th at Franklin. The red wall spans two footprint segments in the snapshot.
func _market_end():
	var w=facade(Vector2(-518.9,-298),Vector2(-524,-301.8),6.88)
	_b(IRON,0,3.14,.015,w,8.76,.24)
	_cornice(w,7.56,FRAME)
	for x in [-1.91,1.91]:
		_window(x,1.64,1.16,1.19,ASH,ASH)
	_window(-1.91,5.4,1.17,2.18,IRON,FRAME)
	_door(0,.16,1.16,2.35)
	# Restore the missing upper storey on the short segment under the common cornice.
	w=facade(Vector2(-524,-301.8),Vector2(-529.1,-305.9),6.69)
	_b(DARKRED,0,8.16,-10.93,w,2.52,21.98)
	_b(DARK,0,9.42,-10.93,w+.02,.1,21.98)
	_solid(Vector3(0,8.16,-10.93),Vector3(w,2.52,21.98))
	_red_end(w,[-1.84,1.15])
	_door(-1.83,.15,1.53,2.41)
	_arch(-1.83,2.63,1.96)
	w=facade(Vector2(-529.1,-305.9),Vector2(-540.1,-314.6),6.59)
	_red_end(w,[-1.58,.89])
	# Open steel landing, edge guard and braces on the exposed end wall.
	_b(IRON,-.36,3.37,.78,4.98,.14,1.54)
	_b(IRON,-.36,4.35,1.51,4.98,.055,.058)
	for i in 21:_b(IRON,-2.82+i*.246,3.86,1.51,.036,1,.037)
	for x in [-2.81,2.09]:
		_b(IRON,x,4.35,.82,.056,.058,1.43)
		detail_rod(Vector3(x,2.02,.23),Vector3(x,3.35,1.46),IRON,.082)
	for x in [-4.1,-3.42]:
		detail_rod(Vector3(x,7.02,.34),Vector3(x+2.85,3.46,1.06),IRON,.065)
	for i in 13:
		_b(IRON,-3.76+i*.2375,7.02-i*.297,.34+i*.06,.74,.047,.095)

func _red_end(w:float,centers:Array):
	_b(DARKRED,0,4.03,.005,w,10.93,.25)
	_cornice(w,9.5,IRON)
	for x in centers:
		for y in [4.63,7.67]:
			_window(x,y,1.24,2.07,FRAME,SASH)
			_arch(x,y+1.06,1.58)

func _arch(x:float,y:float,w:float):
	for j in 10:
		var a=PI*j/10
		var b=PI*(j+1)/10
		detail_rod(Vector3(x+w*.5*cos(a),y+.32*sin(a),.26),Vector3(x+w*.5*cos(b),y+.32*sin(b),.26),SASH,.17)
