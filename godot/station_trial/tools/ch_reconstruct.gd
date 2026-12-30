extends RefCounted

const U = Vector3.UP
const F = Vector3.BACK
const R = Vector3.RIGHT
const DARK = Color("34383c")
const STONE = Color("998571")
static var mats = {}
var surfaces = {}
var xf = Transform3D.IDENTITY
var lod = 0
var wall
var trim
var door
var material
var e
var span
var spec
var root = Node3D.new()
var pts = []
var orientation = 1
var tris = 0

const ExteriorGate = preload("res://tools/ch_exterior_gate.gd")
static func build(b:Dictionary, s:Dictionary, level:int=0) -> Node3D:
	return new().generate(b,s,level)

static func palette():
	if mats.size(): return
	for k in ["brick","trim","glass","roof","clapboard","stucco"]:
		var m = StandardMaterial3D.new()
		m.resource_name = "CH_"+k
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.28 if k=="glass" else (0.62 if k=="trim" else 0.91)
		if k=="glass": m.metallic=0.24
		if k in ["brick","clapboard"]:
			var im = Image.create(512,512,false,Image.FORMAT_RGB8)
			var rng = RandomNumberGenerator.new()
			rng.seed=1721
			im.fill(Color("bdb5a9"))
			for row in (32 if k=="brick" else 16):
				if k=="brick":
					for j in range(-1,12):
						var x = j*42+(row%2)*21
						var tone = rng.randf_range(.76,1.0)
						var rect = Rect2i(x,16*row,40 if j!=11 else 48,14).intersection(Rect2i(0,0,512,512))
						if rect.has_area(): im.fill_rect(rect,Color(tone,tone*rng.randf_range(.92,1),tone*.95))
				else:
					im.fill_rect(Rect2i(0,row*32,512,29),Color("f6f5f3"))
					im.fill_rect(Rect2i(0,row*32+29,512,3),Color("9d9993"))
			im.generate_mipmaps()
			m.albedo_texture=ImageTexture.create_from_image(im)
		mats[k]=m

func tri(a,b,c,col,k="trim"):
	# Tint exposed roof faces only. Keep cap flashing and soffits separate.
	if k=="roof" and spec is Dictionary and spec.has("roof_tint") and col==DARK and not spec.has("east_profile"):
		col=Color.html(spec.roof_tint)
	var normal = (b-a).cross(c-a).normalized()
	if normal.length_squared()<.5:return
	if not surfaces.has(k):
		var st=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[k]=st
	var t=surfaces[k]
	for p in [a,c,b]:
		t.set_color(col)
		t.set_normal(xf.basis*normal)
		t.set_uv(Vector2(p.x if abs(normal.z)>.5 else p.z,-p.y)/2.5)
		t.add_vertex(xf*p)
	tris+=1

func quad(a,b,c,d,col,k="trim"):
	tri(a,b,c,col,k)
	tri(a,c,d,col,k)

func block(x,y,z,w,h,d,col,k="trim"):
	var a=Vector3(x-w*.5,y-h*.5,z+d*.5)
	var b=a+R*w
	var c=b+U*h
	var g=a+U*h
	var v=F*d
	quad(a,b,c,g,col,k)
	if d<=.001:return
	quad(b,b-v,c-v,c,col,k)
	quad(a-v,a,g,g-v,col,k)
	quad(g,c,c-v,g-v,col,k)
	quad(a-v,b-v,b,a,col,k)
	quad(b-v,a-v,g-v,c-v,col,k)

func beam(a,b,w,h,col,k="trim"):
	var old=xf
	var dir=(b-a).normalized()
	var z=dir.cross(U).normalized()
	if z.length_squared()<.1:z=F
	xf=old*Transform3D(Basis(dir,z.cross(dir),z),(a+b)*.5)
	block(0,0,0,a.distance_to(b)+.01,h,w,col,k)
	xf=old

func frame(i):
	var a=pts[i]
	var face=spec.get("faces",{}).get(str(i),spec if i==int(spec.edge) else {})
	var b=pts[int(face.front_end)] if face.has("front_end") else pts[(i+1)%pts.size()]
	var x=(a-b).normalized()*orientation
	span=a.distance_to(b)
	xf=Transform3D(Basis(x,U,x.cross(U)),b if orientation==1 else a)

func generate(b,s,level):
	if s.get("shell_only",false) or not ExteriorGate.verified(b,s):
		s=ExteriorGate.shell(b,s)
	palette()
	spec=s
	lod=level
	e=float(s.eave)
	wall=Color.html(s.wall).darkened(.12)
	trim=Color.html(s.trim).darkened(.1)
	door=Color.html(s.door)
	material=s.material
	var area=0.
	for p in b.pts_xz_local:pts.append(Vector3(p[0],0,p[1]))
	# At 1106 the survey splits a straight porch line across edges 5, 0 and 1.
	if s.has("street_front") and int(s.street_front.n)==1106:
		pts=[pts[5],pts[2],pts[3],pts[4]]
	if s.has("street_front") and s.has("porch"):
		# Only the front edge is recessed. Stop just before an existing footprint return.
		var j=int(s.edge)
		var front=Vector3(b.front_normal[0],0,b.front_normal[1])
		var inset=float(s.porch.d)
		for pair in [[j,(j-1+pts.size())%pts.size()],[(j+1)%pts.size(),(j+2)%pts.size()]]:
			var available=front.dot(pts[pair[0]]-pts[pair[1]])
			if available>.1:inset=minf(inset,available-.035)
		pts[j]-=front*inset
		pts[(j+1)%pts.size()]-=front*inset
	if s.has("block12") and s.has("porch"):
		# The surveyed outline includes the deck.
		for idx in [int(s.edge),(int(s.edge)+1)%pts.size()]:
			pts[idx]-=Vector3(b.front_normal[0],0,b.front_normal[1])*float(s.porch.d)
	if s.has("lower_wing"):
		load("res://tools/ch_franklin05.gd").wing(self,s.lower_wing)
	for i in pts.size():area+=pts[i].cross(pts[(i+1)%pts.size()]).y
	orientation=1 if area<0 else -1
	var drop=maxf(1.25,b.ground_y-b.get("ground_y_min",b.ground_y)+1.1)
	for i in pts.size():
		if s.has("east_profile") and (s.get("mass_only",false) or (i!=int(s.edge) and not s.get("faces",{}).has(str(i)))):continue
		if i>int(s.edge) and i<int(s.get("front_end",0)):continue
		frame(i)
		var face=s if i==int(s.edge) else (s.side if s.has("side") and i==int(s.side.edge) else {})
		face=s.get("faces",{}).get(str(i),face)
		var original=wall
		if face.has("wall"):wall=Color.html(face.wall)
		var ops=face.get("openings",[])
		if s.has("cottage"):
			var house=int(s.cottage.number)
			# Recessed landing outlines in these footprints are not full-height walls.
			if house==1502 and i in [3,4,5,6,7,8]:continue
			if house==1506 and i in [1,2,3,4]:continue
			var top=e
			if int(s.cottage.number)==1501 and i in [0,5]:e=2.94
			if i==int(s.edge) and s.cottage.has("porch"):
				xf.origin-=xf.basis.z*s.cottage.porch[1]
			if i==int(s.edge) and house in [1502,1506]:
				var w=10.88 if house==1502 else 11.62
				block(w*.5,(e-drop)*.5,0,w,e+drop,.07,wall,material)
			elif i==int(s.edge) and int(s.cottage.number)==1501:
				block(1.17,.47,0,2.34,4.94,0,wall,material)
				block((span+2.34)*.5,(e-2)*.5,0,span-2.34,e+2,0,wall,material)
				quad(Vector3(2.34,2.94,0),Vector3(2.34,e,0),Vector3(2.34,e,-3.25),Vector3(2.34,2.94,-3.25),wall,material)
			else:panel(-drop,[])
			e=top
			continue
		panel(-4. if s.roof=="factory" else minf(-drop,s.get("min_grade",0)-.6),ops)
		if s.get("shell_only",false):continue
		if face.size():
			for o in ops:
				if (face.has("north26_house") or face.has("street_front")) and o[4]=="sash":
					load("res://tools/north26_house.gd").sash(self,o,0.)
				else:opening(o)
			if face.has("street_front"):load("res://tools/ch_north26_front.gd").add(self,face)
			elif face.has("block12"):load("res://tools/ch_north26_block12.gd").add(self,face)
			elif face.has("north26_house"):load("res://tools/north26_house.gd").add(self,face)
			if face.has("profile"):parapet(face.profile)
			if face.has("porch"):load("res://tools/ch_detail.gd").porch(self,face.porch,ops)
			for deck in face.get("porches",[]):load("res://tools/ch_detail.gd").porch(self,deck,ops)
			if face.has("bay"):load("res://tools/ch_detail.gd").bay(self,face.bay)
			if face.has("sign"):signboard(face.sign)
			for sign_spec in face.get("signs",[]):signboard(sign_spec)
			cornice(face.get("cornice",s.get("cornice","plain")))
			load("res://tools/ch_detail.gd").extras(self,face)
			if face.has("court"):load("res://tools/ch_north25.gd").add(self,face)
			if face.has("pavilions") or face.has("seams"):load("res://tools/ch_franklin03.gd").add(self,face)
			if face.has("transom"):
				for o in ops:
					if o[4]!="door":continue
					var head=o[1]+o[3]
					var dx=o[0]*span
					block(dx,head-.26,-.085,o[2]-.07,.4,.045,Color("334346"),"glass")
					block(dx,head-.49,-.04,o[2],.084,.135,trim)
					for n in [-1,1]:block(dx+o[2]*n*.17,head-.26,-.052,.027,.42,.041,trim)
			for stack in face.get("stacks",[]):
				var cx=span*stack[0]
				block(cx,e+stack[1]*.5,-.42,.51,stack[1],.72,Color.html(face.stack_color) if face.has("stack_color") else wall,"brick")
				block(cx,e+stack[1],-.42,.62,.13,.85,DARK)
			if face.has("terrace"):
				var y=face.terrace
				block(span*.5,y,.32,span,.19,.75,STONE)
				block(span*.5,y+1,.62,span,.07,.07,DARK)
				if lod<2:
					for n in 33:block(span*n/32.,y+.5,.62,.034,1,.04,DARK)
			if face.has("survey26"):survey_details(face)
			if face.has("pair_detail"):load("res://tools/ch_pair_details.gd").add(self,face)
		elif not s.has("survey26") and not s.has("north26_house") and not s.has("street_front") and i<b.get("edge_roles",[]).size() and b.edge_roles[i]!="party_wall" and span>3 and s.roof!="factory":
			var count=maxi(1,int(span/3.8))
			for j in count:
				for h in range(1,int(e-1.6),3):opening([(j+.5)/count,h,.84,1.47,"window"],true)
		wall=original
	frame(int(s.edge))
	var wall_top=e
	e=s.get("roof_base",wall_top)
	roof(s)
	if s.has("cottage"):load("res://tools/ch_north26_cottage.gd").add(self,s)
	if s.has("franklin_detail"):load("res://tools/ch_franklin05.gd").add(self,s)
	e=wall_top
	for k in surfaces:
		var mi=MeshInstance3D.new()
		mi.mesh=surfaces[k].commit()
		mi.name="Surf_"+k
		mi.material_override=mats[k]
		root.add_child(mi)
	root.name=b.id+"_survey"
	root.set_meta("id",b.id)
	root.set_meta("triangles",tris)
	return root

func survey_details(s):
	var detail=s.survey26
	if s.has("block_row"):street_row(s)
	for band in detail.get("bands",[]):
		block(span*.5,band[0],.031,span,band[1],.08,Color.html(band[2]))
	for peak in detail.get("peaks",[]):
		var center=Vector3(peak[0]*span,peak[3] if peak.size()>3 else e,peak[4] if peak.size()>4 else .25)
		var ridge=center+U*peak[2]
		var l=center-R*peak[1]*.5
		var r=center+R*peak[1]*.5
		tri(l,r,ridge,wall,material)
		for a in [l,r]:
			var run=2.5 if center.y>=e else center.z
			if s.get("roof","")!="return_hip":quad(a,ridge,ridge-F*run,a-F*run,DARK,"roof")
			beam(a,ridge,.17,.14,trim)
		beam(l,r,.18,.12,trim)
	for u in detail.get("ovals",[]):
		var center=Vector3(u*span,e-1.43,.04)
		for j in 16:
			var a=center+Vector3(.24*cos(j*TAU/16.),.39*sin(j*TAU/16.),0)
			var b=center+Vector3(.24*cos((j+1)*TAU/16.),.39*sin((j+1)*TAU/16.),0)
			tri(center,a,b,DARK,"glass")
			beam(a,b,.07,.06,trim)
	if detail.has("balconies"):
		for x in detail.balconies:
			for floor_index in range(1,5):
				var y=.84+floor_index*3.14
				var u=x*span
				block(u,y,.76,3.74,.17,1.56,DARK)
				if lod<2:
					block(u,y+.59,1.51,3.74,1.,.058,Color("556977"),"glass")
					block(u,y+1.11,1.51,3.8,.06,.08,DARK)
					for sign_x in [-1,1]:
						block(u+sign_x*1.84,y+.59,.76,.058,1.,1.55,DARK)
	if lod==2:return
	for o in s.openings:
		var u=o[0]*span
		var y=o[1]+o[3]*.5
		if o[4]=="arch":
			block(u,y,-.015,.105,o[3],.126,trim)
			for side in [-1,1]:
				block(u+side*o[2]*.5,y,.052,.11,o[3],.122,trim)
		if o[4]!="window":continue
		if detail.has("awnings") and o[1]>3:
			var a=Vector3(u-o[2]*.6,o[1]+o[3]+.12,.1)
			var b=a+R*o[2]*1.2
			var drop=F*.62-U*.42
			quad(a,b,b+drop,a+drop,Color("e8e4d6"))
			beam(a+drop,b+drop,.08,.11,Color("ddd9cf"))
		if detail.has("shutter"):
			for side in [-1,1]:
				block(u+side*(o[2]*.5+.2),y,.055,.34,o[3],.09,Color.html(detail.shutter))
		if o[2]>1.46:block(u,y,-.018,.074,o[3],.096,trim)
		if detail.has("divided") and not lod:
			block(u,y,-.048,.025,o[3],.035,trim)
			for side in [-1,1]:block(u,y+side*o[3]*.25,-.048,o[2],.028,.035,trim)

func panel(base,ops):
	var ys=[base,e]
	for o in ops:
		for y in [o[1],o[1]+o[3]]:
			if y>base and y<e and not ys.has(y):ys.append(y)
	ys.sort()
	for i in ys.size()-1:
		var y=ys[i]
		var h=ys[i+1]-y
		var holes=[]
		for o in ops:
			if y+h*.5>o[1] and y+h*.5<o[1]+o[3]:holes.append(Vector2(span*o[0]-o[2]*.5,span*o[0]+o[2]*.5))
		holes.sort()
		var left=0.
		holes.append(Vector2(span,span))
		for v in holes:
			if v.x>left:
				if spec.get("survey26",{}).get("panel",false) and not ops.is_empty():
					var low=clampf(span*.392,left,v.x)
					var high=clampf(span*.608,left,v.x)
					if low>left:block((left+low)*.5,y+h*.5,0,low-left,h,0,wall,material)
					if high>low:block((low+high)*.5,y+h*.5,0,high-low,h,0,Color("b5a89b"),"clapboard")
					if v.x>high:block((high+v.x)*.5,y+h*.5,0,v.x-high,h,0,wall,material)
				elif spec.has("pair_color") and not ops.is_empty():
					var split=clampf(span*.5,left,v.x)
					if split>left:block((left+split)*.5,y+h*.5,0,split-left,h,0,Color.html(spec.pair_color),material)
					if v.x>split:block((split+v.x)*.5,y+h*.5,0,v.x-split,h,0,wall,material)
				else:block((left+v.x)*.5,y+h*.5,0,v.x-left,h,0,wall,material)
			left=maxf(left,v.y)

func opening(o,flat=false):
	if o[4]=="blind":return
	var x=span*o[0]
	var w=o[2]
	var h=o[3]
	var y=o[1]+h*.5
	var kind=o[4]
	var factory=kind=="industrial"
	var entry=kind=="door"
	var deep=kind in ["garage","door","store"]
	var depth=.29 if deep else .105
	var col=Color("617687").lerp(Color("363f48"),.35+.31*sin(x*13+y*3))
	if kind=="garage":col=Color("232932")
	if entry:col=door
	var t=.039 if factory else .074
	
	if o[1]+h>e+.05:
		block(x,y,.04,w,h,0,col,"glass")
		for side in [-1,1]:
			block(x+w*.5*side,y,.065,.062,h,.07,trim)
			block(x,y+h*.5*side,.065,w,.081,.07,trim)
		for j in range(1,4):block(x,y+(j/4.-.5)*h,.062,w,.032,.035,trim)
		block(x,y,.066,.032,h,.035,trim)
		return
	if lod==2 or flat:
		block(x,y,.012,w,h,0,col,"glass")
		return
	block(x,y,-depth,w+.008,h+.008,0,col,"trim" if entry else "glass")
	for j in [-1,1]:
		block(x+j*(w*.5+.015),y,-depth*.5,.035,h,depth+.01,wall.darkened(.3))
		block(x+j*(w*.5-t*.5),y,-.015,t,h,.09,trim)
		block(x,y+j*(h*.5-t*.5),-.015,w,t,.09,trim)
		if kind=="shutters":block(x+j*w*.72,y,.038,w*.38,h,.064,door)
	block(x,o[1]-.045,.03,w+.17,.105,.22,STONE if spec.get("segmental",false) else trim)
	if kind=="arch" or (factory and (y>8 or spec.get("segmental",false))):
		for j in 10:
			var a=PI*j/10
			var b=PI*(j+1)/10
			beam(Vector3(x+w*.55*cos(a),y+h*.5+.14*sin(a),.045),Vector3(x+w*.55*cos(b),y+h*.5+.14*sin(b),.045),.14,.12,wall.darkened(.15) if spec.get("segmental",false) else STONE)
	else:block(x,y+h*.5+.073,.034,w+.22,.15,.135,STONE if factory or deep else trim)
	if entry:
		block(x,y+h*.32,-depth+.01,w*.8,h*.28,0,Color("657a80"),"glass")
		for j in [-1,1]:block(x+j*w*.206,y-h*.16,-depth+.02,w*.345,h*.51,.055,door.lightened(.1))
		block(x+w*.3,y,-depth+.09,.062,.23,.08,STONE)
		return
	if kind=="garage":
		for j in [-1,0,1]:block(x+j*w*.25,y,-.08,.051,h,.056,DARK)
		for j in [-1,1]:block(x,y+j*h*.18,-.08,w,.053,.056,DARK)
		return
	block(x,y,-.035,w,.053,.06,trim)
	if lod==1 or (factory and spec.get("school_base",false)):return
	if spec.has("block_row") and not spec.block_row.get("panes",false):return
	var nx=4 if factory else (5 if deep else 2)
	var ny=6 if factory else (3 if deep else 4)
	for j in range(1,nx):block(x+w*(float(j)/nx-.5),y,-.047,.021 if factory else .034,h,.018,trim)
	for j in range(1,ny):block(x,y+h*(float(j)/ny-.5),-.048,w,.022,.021,trim)
	if factory and y<3 and y>0:
		for j in range(1,8):block(x+w*(j/8.-.5),y,.05,.018,h,.02,DARK)

func parapet(profile):
	for i in profile.size()-1:
		var a=Vector3(profile[i][0]*span,e+profile[i][1],0)
		var b=Vector3(profile[i+1][0]*span,e+profile[i+1][1],0)
		quad(Vector3(a.x,e,0),Vector3(b.x,e,0),b,a,wall,material)
		quad(a,b,b-F*.31,a-F*.31,wall)
		quad(a-F*.31,b-F*.31,Vector3(b.x,e,-.31),Vector3(a.x,e,-.31),wall,material)
		beam(a-F*.15,b-F*.15,.43,.095,STONE)

func cornice(style):
	if style=="none":return
	block(span*.5,e-.12,.07,span+.09,.25,.24,trim)
	block(span*.5,e+.015,.16,span+.2,.1,.38,trim.darkened(.12))
	if lod or style=="plain":return
	var n=maxi(2,int(span/(.78 if style=="brackets" else .24)))
	for j in n:
		var x=(j+.5)*span/n
		block(x,e-.31,.105,.128,.29 if style=="brackets" else .127,.23,trim)
		if style=="brackets":beam(Vector3(x,e-.55,0),Vector3(x,e-.24,.31),.12,.11,trim)

func signboard(s):
	var x=s.x*span
	var dz=s.get("z",0.)
	block(x,s.y,dz+.069,s.w,s.h,.045,Color("cfc7b4"))
	block(x,s.y,dz+.095,s.w-.05,s.h-.069,.015,Color("282a32"))
	if lod==2:return
	var mesh=TextMesh.new()
	mesh.text=s.text
	mesh.depth=0
	mesh.font_size=64
	mesh.curve_step=4
	var arr=mesh.surface_get_arrays(0)
	var box=mesh.get_aabb()
	var scale3=Vector3((s.w-minf(.25,s.w*.46))/box.size.x,s.h*.67/box.size.y,1)
	var idx=arr[Mesh.ARRAY_INDEX]
	var vertices=arr[Mesh.ARRAY_VERTEX]
	var center=box.get_center()
	var origin=Vector3(x,s.y,dz+.112)
	for i in range(0,idx.size(),3):
		tri(origin+(vertices[idx[i]]-center)*scale3,origin+(vertices[idx[i+2]]-center)*scale3,origin+(vertices[idx[i+1]]-center)*scale3,Color("e2d9c4"))

func roof(s):
	if s.has("east_profile"):
		var saved=xf
		xf=Transform3D.IDENTITY
		var profile=s.east_profile
		for surface in ["faces","walls","caps","light"]:
			for row in profile.get(surface,[]):
				if surface=="walls" and s.has("faces") and _replaced_wall(row,s.faces):continue
				var color=wall if surface=="walls" else (Color("e5dfc9") if surface=="light" else DARK)
				if surface=="faces":color=Color.html(s.get("roof_tint",profile.color))
				var kind=material if surface=="walls" else ("trim" if surface=="light" else "roof")
				var v=[]
				for p in row:v.append(Vector3(p[0],p[1],p[2]))
				tri(v[0],v[1],v[2],color,kind)
		xf=saved
		return
	if s.has("courtyard"):
		var saved=xf
		xf=Transform3D.IDENTITY
		for row in s.roof_triangles:
			tri(Vector3(row[0][0],e,row[0][1]),Vector3(row[1][0],e,row[1][1]),Vector3(row[2][0],e,row[2][1]),DARK,"roof")
		for i in s.courtyard.size():
			var a=Vector3(s.courtyard[i][0],0,s.courtyard[i][1])
			var b=Vector3(s.courtyard[i-1][0],0,s.courtyard[i-1][1])
			quad(a-U*9,b-U*9,b+U*e,a+U*e,wall,material)
		xf=saved
		return
	if s.has("sanctuary"):
		var lights=s.openings.filter(func(o):return o[4]=="arch") if s.has("survey26") else s.openings
		for i in range(lights.size()+1):
			var x=span*i/lights.size()
			block(x,e*.44,.22,.63,e*.88,.59,wall,"brick")
			block(x,e*.88,.22,.77,.17,.72,STONE)
		for o in lights:
			var x=o[0]*span
			var y=o[1]+o[3]
			for sign_x in [-1,1]:
				beam(Vector3(x+sign_x*1.14,y,.12),Vector3(x,y+1.53,.12),.17,.18,trim)
				tri(Vector3(x+sign_x*1.07,y,0),Vector3(x,y+1.47,0),Vector3(x,y,0),DARK,"glass")
		if s.sanctuary:
			var x=span-2.3
			block(x,e+2,-2.3,4.65,6.4,4.65,wall,"brick")
			for z in [-.12,-4.45]:
				for dx in [-2.,2.]:block(x+dx,e+5.66,z,.64,1.16,.64,wall,"brick")
			for i in 3:block(x+(i-1)*.91,e+3.27,.078,.59,2.64,.13,DARK)
			block(x,e+5.11,-2.3,4.92,.24,4.92,trim)
	if s.has("twin_gables"):
		for u in [.25,.75]:
			var a=Vector3(span*(u-.24),e,.16)
			var b=Vector3(span*(u+.24),e,.16)
			var c=(a+b)*.5+U*1.95
			tri(a,b,c,wall,material)
			for foot in [a,b]:
				beam(foot,c,.14,.16,trim)
				quad(foot,c,c-F*3.,foot-F*3.,DARK,"roof")

	var poly=PackedVector2Array()
	var depth=0.
	var wide=0.
	for p in pts:
		var v=xf.affine_inverse()*p
		poly.append(Vector2(v.x,-v.z))
		depth=maxf(depth,-v.z)
		wide=maxf(wide,v.x)
	var ix=Geometry2D.triangulate_polygon(poly)
	for j in range(0,ix.size(),3):
		var vs=[]
		for k in 3:
			var p=poly[ix[j+k]]
			vs.append(Vector3(p.x,e,-p.y))
		if not s.has("cottage") or int(s.cottage.number)!=1501:tri(vs[0],vs[1],vs[2],DARK,"roof")
	if s.roof=="factory":
		gable(0,14.9,depth,4.,false)
		gable(0,10.7,span-14.9,1.04,true,14.9)
		for x in [5.25,9.65]:block(x,e+2.08,-.49,.55,4.40,.78,wall,material)
		for i in 3:
			var old=xf
			xf=xf*Transform3D(Basis(U,-PI*.5),Vector3(1.12,e+.64,-6.45-i*5.96))
			load("res://tools/ch_detail.gd").dormer(self)
			xf=old
		awning(7.45,2.69)
		for x in [14.88,29.67,34.22]:
			block(x,e*.5,.145,.094,e,.105,DARK)
		for x in [4.23,10.67]:
			block(x,11.14,.055,.83,1.39,.13,STONE)
			block(x,11.14,.131,.64,1.23,.055,DARK)
		block(7.45,12.8,.035,4.55,.42,.07,Color("603d32"))
		signboard({"x":7.45/span,"y":12.79,"w":4.21,"h":.36,"text":"POHLIG BROTHERS"})
		block(23.96,2.58,.076,.78,.59,.13,DARK)
		signboard({"x":23.96/span,"y":2.69,"w":.81,"h":.21,"text":"POHLIG","z":.08})
		for x in [24.44,27.56]:
			block(x,3.41,.14,.135,.42,.27,DARK)
			block(x,3.49,.29,.16,.2,.15,STONE)
		for i in 6:
			var x=15.65+i*1.05
			block(x,e+.21,-.94,.18,.58,1.68,Color("483e35"))
		return
	var rise=s.get("rise",0.)
	if s.roof in ["side","front","cross"]:
		if s.roof!="side":gable(0,span,depth,rise,false)
		if s.has("roof_run"):
			gable(s.roof_run[0],s.main_roof_depth,s.roof_run[1],rise,true,s.roof_run[2])
		elif s.roof!="front":gable(0,s.get("main_roof_depth",depth),s.get("frontage_m",wide),rise,true,span-s.get("frontage_m",span))
	elif s.roof=="return_hip":
		load("res://tools/ch_pair_details.gd").hip(self,poly)
	elif s.roof in ["hip","mansard","shed"]:
		var inset=minf(span,depth)*(.485 if s.roof=="hip" else .19)
		var top=[]
		for p in poly:
			var v=Vector3(p.x,e,-p.y)
			if s.roof=="shed":v.y+=rise*p.y/depth
			else:
				v.x=lerpf(p.x,span*.5,2*inset/span)
				v.z=lerpf(-p.y,-depth*.5,2*inset/depth)
				v.y+=rise
			top.append(v)
		for i in poly.size():
			var a=poly[i-1]
			var b=poly[i]
			quad(Vector3(a.x,e,-a.y),Vector3(b.x,e,-b.y),top[i],top[i-1],wall if s.roof=="shed" else DARK,material if s.roof=="shed" else "roof")
		for j in range(0,ix.size(),3):tri(top[ix[j]],top[ix[j+1]],top[ix[j+2]],DARK,"roof")
	if s.has("chimney") and s.chimney:
		var x=span*s.chimney[0]
		block(x,e+s.chimney[1]*.5,-depth*.37,.67,s.chimney[1],.86,Color("835041"),"brick")
		block(x,e+s.chimney[1],-depth*.37,.78,.16,.98,STONE)
	for x in s.get("dormers",[]):
		var old=xf
		xf=xf*Transform3D(Basis.IDENTITY,Vector3(span*x,e+.18,-float(s.get("dormer_setback",.85))))
		load("res://tools/ch_detail.gd").dormer(self)
		xf=old

func gable(left,width,length,rise,side,start=0.):
	var old=xf
	if side:xf=xf*Transform3D(Basis(U,PI*.5),Vector3(length+start,0,0))
	var a=Vector3(left,e,0)
	var b=Vector3(left+width,e,0)
	var c=(a+b)*.5+U*rise
	var back=-F*length
	if spec.roof!="factory" or side:tri(a,b,c,wall,material)
	tri(b+back,a+back,c+back,wall,material)
	for pt in [a,b]:
		var p=pt+(pt-c).normalized()*.11
		var cap=-.22 if spec.roof=="factory" and not side else .12
		quad(p+F*cap,c+F*cap,c+back,p+back,Color.html(spec.get("roof_tint","#525357")),"roof")
		if spec.roof!="factory":beam(p+F*.12,c+F*.12,.13,.145,trim)
		beam(p,p+back,.16,.14,DARK if spec.roof=="factory" else trim)
		if not lod:
			for i in int(length/.54):
				var z=-F*(i+.5)*.54
				beam(p+z,c+z,.025,.035,Color("656466"))
	xf=old

func awning(x,y):
	for i in 18:
		var a=i*PI/18.
		var b=(i+1)*PI/18.
		var p=Vector3(x+1.69*cos(a),y+1.49*sin(a),0)
		var q=Vector3(x+1.69*cos(b),y+1.49*sin(b),0)
		var col=Color("16543c").lightened(.027*(i%2))
		quad(q,p,p+F*1.02,q+F*1.02,col)
		for j in 6:
			var t=PI*j/12.
			var v=PI*(j+1)/12.
			var center=Vector3(x,y,0)
			var u=center+F*(1.02+sin(t)*.83)
			var w=center+F*(1.02+sin(v)*.83)
			quad(u+(p-center)*cos(t),u+(q-center)*cos(t),w+(q-center)*cos(v),w+(p-center)*cos(v),col)
	block(x,y,1,3.38,.15,1.83,Color("134832"))






# Front roof screens and returns are independent of the unseen rear roof.
func street_row(s):
	var data=s.block_row
	var ht=data.get("screen",0.)
	var slate=Color.html(data.get("slate","#4b5057"))
	var apex=Vector3(0,ht,-.66)
	if ht>0:
		var a=Vector3(0,e,.12)
		var b=a+R*span
		quad(a,b,b+apex,a+apex,slate,"roof")
		beam(a+apex,b+apex,.16,.19,trim)
		for v in [a,b]:
			tri(v,v+apex,v-F*.66,wall,material)
			beam(v,v+apex,.09,.14,trim)
		if not lod:
			for j in range(1,9):beam(a+apex*j/9.,b+apex*j/9.,.025,.035,slate.lightened(.13))
		if data.has("eye"):
			var mid=Vector3(span*data.eye,e+ht*.5,-.13)
			for j in 20:
				var p=mid+Vector3(.28*cos(j*PI/10),.31*sin(j*PI/10),-.31*.66/ht*sin(j*PI/10))
				var q=mid+Vector3(.28*cos((j+1)*PI/10),.31*sin((j+1)*PI/10),-.31*.66/ht*sin((j+1)*PI/10))
				tri(mid,p,q,DARK,"glass")
				beam(p,q,.087,.092,trim)
	if s.has("bay") and data.has("crown"):
		var bay=s.bay
		var m=Vector3(bay.x*span,e,0)
		var w=bay.w*.5
		var d=F*bay.d
		var ring=[m-R*w,m-R*w*.46+d,m+R*w*.46+d,m+R*w]
		var peak=m+U*data.crown+F*.19
		var taper=data.get("taper",0.)
		var cap=[]
		for v in ring:
			cap.append(peak+(v-m-F*.19)*taper)
		for j in 3:
			if taper>0:
				quad(ring[j],ring[j+1],cap[j+1],cap[j],slate,"roof")
				beam(cap[j],cap[j+1],.12,.14,trim)
			else:
				tri(ring[j],ring[j+1],peak,slate,"roof")
			beam(ring[j],ring[j+1],.16,.22,trim)
			beam(ring[j],cap[j],.045,.05,trim)
		beam(ring[3],cap[3],.05,.05,trim)
		if taper>0:
			quad(cap[0],cap[1],cap[2],cap[3],slate,"roof")
			quad(ring[3],ring[0],cap[0],cap[3],slate,"roof")
		else:
			tri(ring[3],ring[0],peak,slate,"roof")
		if data.get("crest",false) and not lod:
			var rail=Vector3(0,e+ht+.26,-.54)
			beam(rail,rail+R*span,.035,.035,DARK)
			var n=ceili(span/.19)
			for k in n:
				var base=rail+R*(k+.5)*span/n
				beam(base-U*.26,base+U*(.17 if k%5==0 else .055),.026,.026,DARK)
	if data.has("finial"):
		var pin=Vector3(s.bay.x*span,e+data.crown,.19)
		beam(pin,pin+U*.31,.055,.055,trim)
		block(pin.x,pin.y+.23,pin.z,.13,.13,.13,trim)
	if data.has("gable_vent"):
		var center=Vector3(span*.5,e+data.gable_vent,.3)
		for j in 20:
			var a=center+R*.31*cos(j*PI/10)+U*.31*sin(j*PI/10)
			var b=center+R*.31*cos((j+1)*PI/10)+U*.31*sin((j+1)*PI/10)
			tri(center,a,b,DARK,"glass")
			beam(a,b,.069,.06,trim)
		for j in range(-3,4):block(center.x,center.y+j*.07,.34,.57-abs(j)*.045,.03,.04,trim)
	if data.has("frieze_panel") and lod<2:
		var width=span/5.
		for j in 5:
			block(width*(j+.5),e-.48,.075,width-.18,.26,.088,Color.html(data.frieze_panel))
			block(width*j+.044,e-.48,.143,.098,.43,.26,trim)
		block(span*.5,e-.66,.092,span,.09,.16,trim)
	if data.get("fanlight",false) and lod<2:
		for opening in s.openings:
			if opening[4]!="door":continue
			var c=Vector3(opening[0]*span,opening[1]+opening[3]-.21,.095)
			var r=opening[2]*.52
			for k in 16:
				var a=c+R*r*cos(k*PI/16)+U*r*sin(k*PI/16)
				var b=c+R*r*cos((k+1)*PI/16)+U*r*sin((k+1)*PI/16)
				tri(c,a,b,DARK,"glass")
				beam(a,b,.089,.09,trim)
				if k%4==0:beam(c+F*.02,a+F*.02,.032,.03,trim)
	if data.has("balcony"):
		var y=data.balcony
		block(span*.5,y,.57,span,.16,1.21,DARK)
		block(span*.5,y+1.,1.14,span,.07,.09,DARK)
		for u in [.05,span-.05]:block(u,y+1.,.57,.07,.07,1.14,DARK)
		if lod<2:
			for j in 36:block(span*(j+.5)/36,y+.52,1.14,.033,1.,.035,DARK)
	if lod==2:return
	if data.get("quoins",false):
		for sign_x in [-1,1]:
			for j in int(e/.34):
				var w=.31+.16*(j%2)
				block(span*.5+sign_x*(span-w)*.5,j*.34,.063,w,.26,.14,trim)
	if not lod and s.cornice=="brackets":
		var count=int(span/.144)
		for j in count:block((j+.5)*span/count,e-.27,.18,.066,.107,.092,trim)

# Only remove the old lower wall triangles along an authored secondary frontage.
func _replaced_wall(row,faces):
	if minf(row[0][1],minf(row[1][1],row[2][1]))>=0:return false
	for key in faces:
		var i=int(key)
		var j=int(faces[key].get("front_end",(i+1)%pts.size()))
		var aligned=true
		for p in row:
			var point=Vector3(p[0],0,p[2])
			if Geometry3D.get_closest_point_to_segment(point,pts[i],pts[j]).distance_to(point)>.065:aligned=false
		if aligned:return true
	return false
