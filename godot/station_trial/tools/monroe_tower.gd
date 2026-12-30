extends "res://tools/civic_landmarks.gd"
## 101 N 14th. Local z runs downhill from Broad. Separate GIS garage and tower footprints.
const PANEL="paint:#c8b69c"
const RIB="paint:#292328"
const VOID="paint:#201e20"
const SEAM="paint:#998979"
const AXIS=Vector3(.7959,0,.6054)
const DECK=35.57
const CROWN=154.5

static func install(stream:Node)->void:
	var site={"pts":[[-703.8,-668.4],[-800.8,-541.1],[-749.8,-502.5],[-652.8,-629.8]]}
	_replace_shell(stream,site,"rva_shockoe_slip_em002_np001",0,38,"Monroe garage")

func assemble()->Node3D:
	root=Node3D.new()
	root.name="JamesMonroeBuilding"
	var x=AXIS.normalized()
	var base=Transform3D(Basis(x,Vector3.UP,x.cross(Vector3.UP)),Vector3(-703.8,0,-668.4))
	frame=base
	# Inset the opaque garage core behind perimeter beams and piers.
	_b(VOID,32,22,80,59,26,155)
	_solid(Vector3(32,22.28,80),Vector3(63.85,26.56,159.8))
	_b(PANEL,32,35.18,80,64,.78,160)
	_b(SEAM,32,35.58,80,63.8,.06,159.8)
	for i in 9:
		_b(EDGE,4+7*i,35.63,80,.28,.04,159)
	for i in 20:
		_b(EDGE,32,35.63,4+8*i,63,.04,.26)
	for side in 4:
		var wide=side%2==1
		var w=160. if wide else 64.
		frame=_wall(base.translated_local(Vector3(32,0,80)),side,32 if wide else 80)
		_garage(w,20 if wide else 8,side)
	frame=base
	# Five-bay lower office wing beside the interstate.
	_b(PANEL,36,43,77,55,15,46)
	_solid(Vector3(36,43,77),Vector3(55,15,46))
	_b(EDGE,36,50.72,77,56.5,1,47.5)
	_b(ASH,36,51.25,77,55.64,.09,46.6)
	for side in 4:
		frame=_wall(base.translated_local(Vector3(36,0,77)),side,27.5 if side%2 else 23)
		_bays(5 if side%2 else 6,45 if side%2 else 54,35.6,50.23,3)
	var tower=base.translated_local(Vector3(37.45,0,123.55))
	frame=tower
	# Cross-shaped core. Concave corner returns are fitted to way 365155749.
	for size in [Vector3(27,118.93,44.8),Vector3(43.6,118.93,27.1)]:
		_b(PANEL,0,(CROWN+DECK)/2,0,size.x,size.y,size.z)
		_solid(Vector3(0,(CROWN+DECK)/2,0),size)
	for side in 4:
		var a=21.8 if side%2 else 22.4
		frame=_wall(tower,side,a)
		_bays(3,26.65,35.64,48.1,3)
		_b(PANEL,0,48.36,.48,26.9,.64,1.38)
		_bays(3,26.65,48.69,153.1,25)
		_b(PANEL,0,153.8,.35,27,1.4,.78)
		for i in 3:
			_b(SEAM,(i-1)*8.88,152.6,.43,8.1,.11,.28)
	# Each corner has a cylindrical cutout, not an outward round bullnose.
	frame=tower
	for sx in [-1,1]:
		for sz in [-1,1]:
			var pivot=Vector3(sx*13.49,CROWN,sz*13.54)
			for j in 16:
				var t=j*PI/32
				var u=(j+1)*PI/32
				var a=Vector3(sx*(21.8-8.3*cos(t)),DECK,sz*(22.4-8.85*sin(t)))
				var b=Vector3(sx*(21.8-8.3*cos(u)),DECK,sz*(22.4-8.85*sin(u)))
				if sx*sz<0:
					var tmp=a
					a=b
					b=tmp
				var high=Vector3.UP*(CROWN-DECK)
				face([a,b,b+high,a+high],PANEL)
				face([pivot,a+high,(a+b)*.5+high,b+high],PANEL)
	bake_triangles(triangles,true)
	_b(DARK,0,156.1,0,21,3.2,22)
	_b(ASH,0,157.78,0,21.3,.16,22.3)
	_solid(Vector3(0,156.16,0),Vector3(21,3.2,22))
	for i in 7:
		_b(VOID,0,157.92,-9+3*i,18,.22,1.65)
	for key in boxes:bake_boxes(key,boxes[key])
	for c in root.get_children():
		if c is MeshInstance3D:c.visibility_range_end=2600
	Finish.dress(root,materials,{PANEL:Finish.stone("bcae96",Vector2(3.4,2.09),.012,.045,.3,false),WINDOW:Finish.glass("8491a0",.43),EDGE:Finish.panels("ded2bd")})
	return root

func _bays(count:int,w:float,y0:float,y1:float,floors:int):
	var bay=w/count
	var h=y1-y0
	var pitch=h/floors
	_b(RIB,0,y0+h/2,.08,w,h,.22)
	for i in count:
		var x=(i-(count-1)*.5)*bay
		for j in floors:
			_b(WINDOW,x,y0+(j+.62)*pitch,.21,bay-.64,pitch*.55,.17)
		for k in 6:
			_b(VOID,x+(k/5.-.5)*(bay-.58),y0+h/2,.39,.155,h,.29)
		_b(PANEL,x,y0+.18,.42,bay-.51,.36,1.03)
	for k in count+1:
		_b(PANEL,k*bay-w/2,y0+h/2,.41,.58,h,1.0)

func _garage(w:float,count:int,side:int):
	var span=w/count
	_b(PANEL,0,15.7,-.55,w,13.4,1.05)
	for i in 5:
		_b(PANEL,0,22.8+i*2.99,-.51,w,1.28,1.02)
	for i in count+1:
		var x=i*span-w/2
		_b(PANEL,clampf(x,-w/2+1.2,w/2-1.2),22.1,-.62,2.4 if i==0 or i==count else .91,26.2,1.2)
	for i in count:
		var x=(i+.5)*span-w/2
		if side==0 and i>=2 and i<=5:
			_b(SEAM,x,18.4,.01,6.9,5.15,.09)
			_b(WINDOW,x,21.55,.06,6.88,1.02,.13)
			for k in 6:_b(RIB,x-2.5+k,21.54,.15,.09,1.07,.08)
		elif side==1:
			_b(DARK,x,21.24,.01,6.94,1.72,.09)
			for k in 6:_b(VOID,x,20.6+k*.26,.08,6.91,.08,.14)
		if i>0 and i%5==0 and side%2:_b(PANEL,x,29,-.2,2.65,12.4,.54)

