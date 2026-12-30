extends Node3D
## The two sides of the entrance share a sill. Keep the vault below the
## streamed DEM so walking over its roof never selects an underground floor.
const DEPTH := 75.0
const ENTRY := Vector3(-1149.12,35.65,-780.89)
const Plan := preload("res://tools/capitol_plan.gd")
var approach := Plan.CENTER + Plan.basis().z*15.5 - ENTRY
var forward := Vector3(approach.x,0,approach.z).normalized()
var hall := Transform3D.IDENTITY
var axes := Basis(forward.cross(Vector3.UP),Vector3.UP,-forward)
const STONE := "c4ab89"
const CAP := "e1d1b5"
const IRON := "253735"
const STEEL := "35454e"
const BLACK := "101c24"
const GOLD := "d69c49"
const LIGHT := "fff1bf"
const RED := "8c1935"
const MARBLE := "e1ceb2"
const RISE := 15.86
var run_length := Vector2(approach.x,approach.z).length()-4.
var frame := Transform3D.IDENTITY
var batches := {}
var solids := StaticBody3D.new()
var vault := Node3D.new()
var cube := BoxMesh.new()
var cylinder := CylinderMesh.new()
var sphere := SphereMesh.new()
var shader := Shader.new()

func _ready() -> void:
	name = "CapitolPassage"
	transform = Transform3D(axes,ENTRY)
	sphere.radial_segments = 16
	sphere.rings = 10
	cylinder.top_radius = 0.5
	cylinder.bottom_radius = 0.5
	cylinder.height = 1
	cylinder.radial_segments = 24
	solids.collision_layer = 8
	add_child(solids)
	add_child(vault)
	vault.name = "Vault"
	shader.code = """
shader_type spatial;
render_mode unshaded;
uniform vec4 tint : source_color;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform bool luminous;
uniform bool metal;
varying vec3 p;
void vertex(){
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment(){
	vec3 n = mat3(INV_VIEW_MATRIX)*NORMAL;
	vec2 uv = abs(n.y)>.6 ? p.xz : vec2(dot(p.xz,vec2(n.z,-n.x)),p.y);
	float m = texture(grain,uv*.37).r;
	float edge = pow(1.-max(0.,dot(NORMAL,VIEW)),3.);
	float light = .58 + .26*dot(n,vec3(.7,.7,-.2));
	float s = dot(p.xz-vec2(-1149.12,-780.89),vec2(.89874,-.43848));
	float x = dot(p.xz-vec2(-1149.12,-780.89),vec2(.43848,.89874));
	float h = p.y+39.35-clamp((s-4.)/102.,0.,1.)*15.86;
	float lamp = exp(-.42*length(vec3(abs(x)-3.,h-2.3,mod(s-4.,6.)-3.)));
	vec2 q = p.xz-vec2(-1044.6,-839.36);
	vec2 room = vec2(dot(q,vec2(.785,.62)),dot(q,vec2(-.62,.785))+2.);
	if(room.y<17.55 && s>84.){
		lamp = .52+.47*exp(-.19*abs(h-5.))+.21*cos(room.y*1.44);
		if(h<.19) lamp *= .82+.17*cos(room.x*.85);
		light = .74+.23*dot(n,normalize(vec3(.75,1.,.53)));
	}
	vec3 lit = tint.rgb*(.76+.47*m)*light*(vec3(.52,.67,.86)+vec3(1.95,1.43,.85)*lamp);
	if(metal) lit += tint.rgb*(edge*.45+.26*pow(abs(sin(n.x*7.+n.y*3.)),12.));
	if(tint.r>.7 && tint.b>.37 && !luminous) lit *= .92+.08*sin(uv.x*4.+uv.y*6.+m*12.);
	if(room.y<17.55 && s>84.){
		float indirect = .53+.08*cos(h*.96)+.08*sin(uv.x*.51);
		float spec = pow(max(0.,dot(reflect(-VIEW,NORMAL),normalize(vec3(-.55,.74,.53)))),12.);
		lit *= indirect;
		if(metal) lit += .36*spec*tint.rgb;
		if(h<.22 && abs(n.y)>.8){
			float d = length(mod(room+vec2(2.175),4.35)-2.175);
			lit *= .96-.18*exp(-d);
		}
	}
	if(luminous) lit = tint.rgb*(tint.b>tint.r ? .88 : 1.09);
	ALBEDO = lit;
}"""
	preload("res://tools/capitol_lawn.gd").install(get_node("../../GISLayers"),self)
	_frontage()
	_pavilion()
	_flush(self)
	frame.origin.y = -DEPTH
	_passage()
	_gallery()
	_flush(vault)

func _flush(parent: Node3D) -> void:
	for key: String in batches:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sphere if key.ends_with("s") else (cylinder if key.ends_with("c") else cube)
		mm.instance_count = batches[key].size()
		for i in mm.instance_count: mm.set_instance_transform(i,batches[key][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.visibility_range_end = 320 if parent == self else 178
		var tint := key.left(6)
		if parent == vault:
			var finish := ShaderMaterial.new()
			finish.shader = shader
			finish.set_shader_parameter("tint",Color(tint))
			finish.set_shader_parameter("grain",preload("res://assets/shockoe_materials/Concrete025_Color.jpg"))
			finish.set_shader_parameter("luminous",tint in [LIGHT,"ff5329","71ffbe","c4e6fa"])
			finish.set_shader_parameter("metal",tint in [GOLD,STEEL,MARBLE])
			node.material_override = finish
		else:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(tint).darkened(.21)
			mat.roughness = .86
			node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
	batches.clear()

func part(tint:String, p:Vector3, size:Vector3, solid:=false, round_part:=false, rot:=Basis.IDENTITY) -> void:
	var t := frame * Transform3D(rot,p)
	var key := tint+("c" if round_part else "b")
	if not batches.has(key): batches[key] = []
	batches[key].append(t.scaled_local(size))
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var id := solids.create_shape_owner(solids)
		solids.shape_owner_set_transform(id,t)
		solids.shape_owner_add_shape(id,shape)

func b(t:String,x:float,y:float,z:float,w:float,h:float,d:float,solid:=false) -> void:
	part(t,Vector3(x,y,z),Vector3(w,h,d),solid)

func col(t:String,x:float,y:float,z:float,w:float,h:float,solid:=false) -> void:
	part(t,Vector3(x,y,z),Vector3(w,h,w),solid,true)

func bar(t:String,a:Vector3,end:Vector3,w:float,d:float) -> void:
	var dir := (end-a).normalized()
	part(t,(a+end)*.5,Vector3(w,a.distance_to(end)+.012,d),false,false,Basis(Quaternion(Vector3.UP,dir)))

func _pavilion() -> void:
	# Pitched plaza between the street and the level portico.
	b("b6aa99",0,-.18,.5,9,.36,5,true)
	part("bdb19f",Vector3(0,-.405,7.25),Vector3(12,.27,8.55),true,false,Basis(Vector3.RIGHT,.064))
	for i in range(-4,5):
		var x := 1.36*i+.68
		col(IRON,x,.18,8.3,.23,1.06,true)
		for y:float in [-.31,.59,.71]: col(IRON,x,y,8.3,.30,.072)
		col(IRON,x,.77,8.3,.16,.12)
	b(IRON,4.2,.8,7.4,.86,2.32,.115,true)
	b("244867",4.2,.82,7.47,.75,2.12,.04)
	for y:float in [1.7,1.58,1,.94,.88,.82]: b(CAP,4.2,y,7.5,.51,.028,.02)
	b(STONE,0,3.47,.42,7.42,.83,4.9,true)
	b(CAP,0,3.94,.42,7.73,.16,5.15)
	b(CAP,0,3.2,2.9,7.6,.14,.27)
	b("253333",0,1.55,-1.75,7.36,3.1,.25,true)
	for i in range(-3,4): b("937e5b",i,1.49,-1.59,.068,3,.1)
	b(CAP,0,2.66,-1.56,7,.11,.12)
	for side:float in [-1,1]:
		b(STONE,side*3.32,1.54,.4,.62,3.08,4.4,true)
		b(STONE,side*2.4,4.15,.45,2.48,.35,4.94)
		b(CAP,side*2.4,4.35,.45,2.6,.11,5.04)
		col(CAP,side*1.07,1.55,2.49,.49,3.1,true)
		for x:float in [1.07,3.28]:
			for y:float in [.12,2.99]: b(CAP,side*x,y,2.49,.71,.24,.76)
			col(CAP,side*x,2.79,2.49,.62,.18)
		# Stepped ashlar, stone coping and spear railings on the splayed walls.
		var base := frame
		frame = frame.translated_local(Vector3(side*3.58,0,-.62)).rotated_local(Vector3.UP,-side*.93)
		for j in 12:
			var h := 3.61-.247*j
			var x := side*(j+.5)*.94
			b(STONE,x,h*.5-.5,0,.945,h+1,.65,true)
			for k in int((h+.45)/.26):
				b(["b69f83","cab495","bfa483"][(j+k*7)%3],x,h-.14-k*.26,.329,.93,.252,.045)
			bar(CAP,Vector3(x-side*.48,h+.14,0),Vector3(x+side*.48,h-.11,0),.15,.83)
			for k in 5:
				var u := (k-2)*.188
				b(IRON,x+side*u,h+.56-u*.26,0,.031,1.17,.031)
				col(IRON,x+side*u,h+1.13-u*.26,0,.056,.12)
			for y:float in [.18,.95]:
				bar(IRON,Vector3(x-side*.48,h+.13+y,0),Vector3(x+side*.48,h-.12+y,0),.056,.056)
		frame = base

func _passage() -> void:
	b(BLACK,0,-.2,-.5,7,.4,9,true)
	b(STEEL,0,2,3,7,4,.5,true)
	b(BLACK,0,4.15,-.5,7,.3,9,true)
	b(STEEL,0,3.5,-2.8,3.14,1,.8)
	for side:float in [-1,1]:
		b(STEEL,side*3.22,2,-.5,.44,4,9,true)
		b(GOLD,side*1.65,1.52,2.72,.12,3,.1)
		b("71ffbe",side*.75,2.9,2.72,1.45,.07,.08)
		b(STEEL,side*2.34,2,-2.8,1.56,4,.8,true)
		for i in 5:
			b(GOLD,side*1.64,.45+i*.7,-2.8,.22,.09,1)
		b("ff5329",side*1.56,1.8,-2.8,.06,2.7,.21)
	var base := frame
	var length := Vector2(run_length,RISE).length()
	frame = base.translated_local(Vector3(0,0,-4)).rotated_local(Vector3.RIGHT,atan(RISE/run_length))
	b(STEEL,0,-.24,-length/2,7,.48,length+.09,true)
	b(RED,0,.012,-length/2,3.08,.022,length)
	b(BLACK,0,5.36,-length/2,7,.42,length+.5,true)
	for side:float in [-1,1]:
		b(BLACK,side*3.35,2.6,-length/2,.27,5.3,length+1,true)
		for x:float in [1.29,1.43,2.88]:
			b(GOLD,side*x,.03,-length/2,.033,.018,length)
		b(GOLD,side*2.72,1,-length/2,.083,.092,length)
		b(STEEL,side*3.03,.52,-length/2,.43,1.04,length,true)
		for i in 3:
			b([STEEL,GOLD,STEEL][i],side*(1.72+.22*i),4.36-.16*i,-length/2,.17,.17,length)
	for i in 18:
		var z := -length*i/17
		for side:float in [-1,1]:
			b(STEEL,side*3,1.19,z,.48,2.42,.45)
			b(GOLD,side*2.74,1.44,z,.052,1.99,.27)
			for j in 5: col(BLACK,side*2.70,.66+j*.36,z,.082,.09)
			if i == 17: continue
			var mid := z-length/34
			b("52616a",side*3.19,1.95,mid,.11,1.89,5.54)
			b(GOLD,side*3.08,1.95,mid,.14,1.59,.56)
			b(LIGHT,side*2.97,1.95,mid,.13,1.31,.33)
			for j in 5: b(BLACK,side*2.89,1.39+j*.28,mid,.05,.032,.39)
			b(LIGHT,side*2.8,.29,mid,.044,.062,4.8)
		for j in 20:
			var a := PI*j/20
			var end := PI*(j+1)/20
			var u := Vector3(cos(a),sin(a),0)
			var v := Vector3(cos(end),sin(end),0)
			var c := Vector3(0,2.38,z)
			bar(STEEL,c+u*2.93,c+v*2.93,.38,.48)
			bar(GOLD,c+u*2.72,c+v*2.72,.07,.09)
			if i<17:
				var shift := Vector3.BACK*length/34
				bar("27323e",c+u*3.14-shift,c+v*3.14-shift,.13,length/17+.01)
	hall = global_transform.affine_inverse()*Transform3D(Plan.basis(),Plan.CENTER-Vector3.UP*DEPTH)
	hall = hall.translated_local(Vector3(0,0,-2))
	frame = hall

func oval(t:String,p:Vector3,size:Vector3,tilt:=0.) -> void:
	var key := t+"s"
	if not batches.has(key): batches[key] = []
	batches[key].append((frame*Transform3D(Basis(Vector3.BACK,tilt),p)).scaled_local(size))

func ring(x:float,y:float,z:float,r:float,w:float,t:String) -> void:
	for i in 64:
		var a := TAU*i/64
		var p := Vector3(x,y,z)
		bar(t,p+r*Vector3(sin(a),0,cos(a)),p+r*Vector3(sin(a+TAU/64),0,cos(a+TAU/64)),w,w)

func _window(slot:Vector3) -> void:
	var x := slot.x
	var y := slot.y
	var h := slot.z
	b(GOLD,x,y,-.32,2.2,h+.6,.14)
	b(BLACK,x,y,-.42,1.94,h+.32,.12)
	b("c4e6fa",x,y,-.5,1.52,h,.06)
	for i in range(-1,2):
		b(STEEL,x+.4*i,y,-.55,.044,h,.08)
		b(STEEL,x,y+i*h/4,-.55,1.57,.06,.08)
	for s:float in [-1,1]:
		b(MARBLE,x,y+s*(h/2+.19),-.53,2.31,.19,.48)
		for j in 5:
			col(["630e25",RED,"ad2842"][j%3],x+s*(1.06+j*.105),y,-.65+.064*(j%2),.19,h+.8)
		b(GOLD,x+s*1.28,y-.35,-.74,.63,.11,.2)
	b(GOLD,x,y+h/2+.53,-.56,3.35,.12,.4)
	oval(GOLD,Vector3(x,y+h/2+.51,-.8),Vector3(.35,.37,.16))

func _door() -> void:
	for s:float in [-1,1]:
		b(MARBLE,1.6*s,2.52,-.4,.29,5.04,.64)
		b(GOLD,1.39*s,2.5,-.65,.09,5,.17)
	b(GOLD,0,5.22,-.45,3.95,.34,.86)
	b(MARBLE,0,5.53,-.45,4.26,.28,1.)

func _gallery() -> void:
	b("c0ad99",0,-.25,0,27,.5,35,true)
	b("142636",0,13.81,0,27,.42,35,true)
	# Close the oblique intersection between the brickwork and tunnel.
	b(STEEL,0,-.265,18.1,7,.53,2.8,true)
	for side in 4:
		var end := side%2==0
		var half := Plan.HALF_WIDTH if end else Plan.HALF_DEPTH
		frame = hall.rotated_local(Vector3.UP,side*PI/2).translated_local(Vector3.BACK*(Plan.HALF_DEPTH if end else Plan.HALF_WIDTH))
		var gap := 1.425 if end else 2.25
		var center := 0. if end else (-2. if side==1 else 2.)
		for s:float in [-1,1]:
			var width := half-gap-s*center
			b("304252",s*(half-width/2),6.8,-.13,width,13.6,.26,true)
		b("304252",center,9.35,-.13,2*gap,8.5,.26,true)
		if end: _door()
		if side==2:
			b("3a201e",0,2.55,-.15,2.85,5.1,.3,true)
			for s:float in [-1,1]:
				for y:float in [1.32,3.73]:
					b(GOLD,s*.69,y,-.33,1.21,2.17,.13)
					b("502d23",s*.69,y,-.42,1.09,2.02,.1)
					part(GOLD,Vector3(s*.69,y,-.52),Vector3(.62,.62,.054),false,false,Basis(Vector3.BACK,PI/4))
					oval("875129",Vector3(s*.69,y,-.55),Vector3(.47,.47,.08))
				col(GOLD,s*.17,2.32,-.54,.11,.65)
		for y:float in [5.98,6.51,12.94,13.41]:
			b(GOLD,0,y,-.32,half*2,.16,.46)
		for slot in Plan.openings(side): _window(slot)
	frame = hall
	for s:float in [-1,1]:
		_wing(s)
		_stair(s)
		for z:float in [-14.36,-8.7,-4.35,0,4.35,8.7,14.36]:
			_pillar(s*7.45,z)
		for z:float in [-10.7,10.7]:
			frame = hall.translated_local(Vector3(s*5.18,0,z)).rotated_local(Vector3.UP,-s*(.91 if z>0 else .46))
			_bust()
			frame = hall
		# Full-width landings bridge the side galleries.
		b(MARBLE,0,6.56,s*14.6,16.4,.52,5.8,true)
		frame = hall.translated_local(Vector3(0,0,s*11.8))
		_rail(16.2)
		frame = hall
		b(GOLD,0,6.29,s*11.64,16.6,.14,.31)
		b(RED,0,.018,s*11.72,2.83,.033,11.5)
		for x:float in [1.22,1.34]: b(GOLD,s*x,.045,0,.041,.03,35)
		for i in range(-8,9):
			b("625653",s*9.53,.01,i*2.,7.45,.014,.022)
		for x:float in [6.,8.,10.,12.]: b("625653",s*x,.009,0,.021,.012,35)
	_ceiling()
	_compass()

func _rail(width:float) -> void:
	for y:float in [6.87,7.86]: b(GOLD,0,y,0,width,.13,.18)
	b("4c3021",0,7.99,0,width,.14,.24)
	var count := int(width/.31)
	for i in count+1:
		var x := width*(float(i)/count-.5)
		col(MARBLE,x,7.38,0,.118,.93)
		col(GOLD,x,7.41,0,.184,.23)
	# A slim continuous collider keeps walkers and the chase camera on the gallery.
	b(GOLD,0,7.05,0,width,.25,.14,true)
	b(GOLD,0,7.81,0,width,.09,.14,true)

func _stair(s:float) -> void:
	var level := Plan.LEVEL
	b(MARBLE,s*12.12,level-.26,0,2.76,.52,35,true)
	for z:float in [-11.35,14.35]:
		b(MARBLE,s*9.42,level-.26,z,2.66,.52,12.3 if z<0 else 6.3,true)
	# 36 risers with one smooth walking surface. Bottom at +11.2, top at -5.2.
	var pitch := atan(level/16.4)
	part(MARBLE,Vector3(s*9.42,level/2-.24,3.),Vector3(2.72,.43,Vector2(16.4,level).length()),true,false,Basis(Vector3.RIGHT,pitch))
	for i in 36:
		var z := 11.2-(i+.5)*16.4/36
		var y := (i+1)*level/36
		b(MARBLE,s*9.42,y-.14,z,2.72,.28,.46)
		b(RED,s*9.42,y-.12,z,1.83,.27,.468)
		b(GOLD,s*9.42,y+.01,z+.22,2.74,.046,.049)
		if i%2==0:
			for x:float in [8.19,10.68]: col(GOLD,s*x,y+.45,z,.085,.96)
	for x:float in [8.19,10.68]:
		var a := Vector3(s*x,1,11.2)
		var c := Vector3(s*x,level+1,-5.2)
		bar(GOLD,a,c,.12,.14)
		part("572e20",(a+c)*.5+Vector3.UP*.09,Vector3(.16,.15,a.distance_to(c)),true,false,Basis(Vector3.RIGHT,pitch))
	for pair:Vector2 in [Vector2(-8.45,6.5),Vector2(3.,16.4)]:
		frame = hall.translated_local(Vector3(s*(8.12 if pair.x<0 else 10.8),0,pair.x)).rotated_local(Vector3.UP,PI/2)
		_rail(pair.y)
	frame = hall.translated_local(Vector3(s*9.42,0,11.24))
	_rail(2.7)
	frame = hall

func _wing(s:float) -> void:
	var base := hall.translated_local(Vector3(Plan.WING*s,0,2))
	frame = hall.translated_local(Vector3(Plan.LINK*s,0,2))
	b(MARBLE,0,-.22,0,6.34,.44,15.8,true)
	b("334353",0,7.58,0,6.34,.36,15.8,true)
	for z:float in [-7.78,7.78]: b(STEEL,0,3.71,z,6.34,7.42,.24,true)
	b(RED,0,.02,0,6.34,.032,2.84)
	frame = frame.translated_local(Vector3.BACK*7.9)
	_window(Vector3(0,3.3,3.6))
	frame = base
	b(MARBLE,0,-.25,0,18,.5,24.6,true)
	b(STEEL,0,9.47,0,18,.42,24.6,true)
	b(RED,0,.018,0,12,.032,16)
	for side in 4:
		var depth := 12.3 if side%2==0 else 9.
		var w := 18. if side%2==0 else 24.6
		frame = base.rotated_local(Vector3.UP,side*PI/2).translated_local(Vector3.BACK*depth)
		if side==2+int(s):
			for k:float in [-1,1]: b(STEEL,k*7.275,4.7,-.13,10.05,9.4,.26,true)
			b(STEEL,0,7.25,-.13,4.5,4.3,.26,true)
		else: b(STEEL,0,4.7,-.13,w,9.4,.26,true)
		for slot in Plan.openings(side,int(s)): _window(slot)
		for y:float in [8.46,9.]: b(GOLD,0,y,-.4,w,.18,.52)
	for z:float in [-7.,0.,7.]:
		b(GOLD,0,9.18,z,16.64,.16,6.64)
		b("142636",0,9.07,z,16.34,.14,6.35)
		ring(0,8.94,z,2.54,.11,GOLD)
		for j in 16:
			var angle := TAU*j/16
			col(LIGHT,2.26*sin(angle),8.94,z+2.26*cos(angle),.19,.19)
	for x:float in [-5.24,5.24]:
		for z:float in [-7.3,0,7.3]:
			frame = base.translated_local(Vector3(x,0,z)).rotated_local(Vector3.UP,-signf(x)*1.1)
			_bust()
	frame = hall

func _pillar(x:float,z:float) -> void:
	b("213039",x,.54,z,1.42,1.08,1.42,true)
	col("2c514a",x,6.55,z,1.02,11.45,true)
	for i in 16:
		var a := TAU*i/16
		col("426960",x+.5*cos(a),6.6,z+.5*sin(a),.092,11.35)
		oval(GOLD,Vector3(x+.55*cos(a),12.3,z+.55*sin(a)),Vector3(.21,.83,.24),.25*cos(a))
	for y:float in [.15,.92,1.12,1.32,6.24,6.74,11.88,12.7,12.94]:
		col(GOLD,x,y,z,1.25 if y<12 else 1.64,.16)
	b(MARBLE,x,13.2,z,1.71,.32,1.71)

func _bust() -> void:
	var stone := "ddcfb4"
	b("183832",0,.81,0,1.48,1.62,1.39,true)
	for y:float in [.1,1.54,1.73]: b(GOLD,0,y,0,1.64,.115,1.55)
	b(GOLD,0,.96,.71,.96,.58,.08)
	b(BLACK,0,.96,.76,.85,.49,.07)
	for h:float in [.88,.97,1.06]: b(GOLD,0,h,.805,.52,.026,.023)
	col(stone,0,1.96,0,.79,.38)
	oval(stone,Vector3(0,2.52,0),Vector3(1.45,1.07,.91))
	oval(stone,Vector3(0,2.73,0),Vector3(1.78,.62,.82))
	col(stone,0,3.09,0,.52,.67)
	oval(stone,Vector3(0,3.63,.055),Vector3(.797,1.21,.94))
	oval(stone,Vector3(0,3.36,.21),Vector3(.608,.72,.65))
	oval(stone,Vector3(0,3.51,.537),Vector3(.114,.316,.181))
	oval("bcab96",Vector3(0,3.294,.534),Vector3(.265,.042,.054))
	oval(stone,Vector3(0,3.25,.505),Vector3(.22,.067,.083))
	for s:float in [-1,1]:
		oval(stone,Vector3(s*.397,3.51,0),Vector3(.135,.27,.16))
		oval("a89c89",Vector3(s*.182,3.61,.48),Vector3(.206,.092,.066))
		oval(stone,Vector3(s*.18,3.605,.506),Vector3(.156,.053,.061))
		oval(stone,Vector3(s*.19,3.695,.465),Vector3(.38,.105,.135),s*.113)
		oval(stone,Vector3(s*.205,3.443,.412),Vector3(.267,.211,.178))
	for i in 22:
		var a := TAU*i/22
		oval("c8b69e",Vector3(.389*sin(a),3.87+.097*cos(a)+.04*sin(5*a),.04+.39*cos(a)),Vector3(.236,.327,.228))
		oval(GOLD,Vector3(.485*sin(a),3.81+.074*cos(a),.045+.47*cos(a)),Vector3(.076,.133,.075),.45)
	for i in 5:
		oval("dac7ab",Vector3(-.08,2.29+i*.119,.36),Vector3(1.41-i*.099,.148,.21),.51)
	oval(GOLD,Vector3(.56,2.79,.43),Vector3(.31,.31,.14))

func _compass() -> void:
	col("183832",0,.038,0,11.6,.058)
	for r:float in [1.14,1.32,4.65,4.82,5.58,5.76]: ring(0,.086,0,r,.052,GOLD)
	for i in 32:
		var a := TAU*i/32
		var dir := Vector3(sin(a),0,cos(a))
		var right := Vector3(cos(a),0,-sin(a))
		var p := Vector3.UP*.093
		var tip := p+dir*(4.55 if i%2==0 else 3.42)
		for s:float in [-1,1]:
			bar(GOLD,p+dir*1.32+s*right*.13,tip,.054,.054)
		part(MARBLE,p+dir*5.19,Vector3(.46,.057,.46),false,false,Basis(Vector3.UP,a+PI/4))
	col(GOLD,0,.087,0,1.87,.059)

func _ceiling() -> void:
	for i in range(-3,4):
		for j in range(-4,5):
			if i*i+j*j<4: continue
			var x := 3.77*i
			var z := 3.82*j
			b(GOLD,x,13.53,z,3.58,.14,3.66)
			b("203648",x,13.43,z,3.37,.12,3.43)
			b("895321",x,13.36,z,2.96,.11,3.02)
			b("163130",x,13.29,z,2.81,.1,2.89)
			col(GOLD,x,13.19,z,.68,.13)
			col(LIGHT,x,13.11,z,.35,.065)
	col("172b40",0,13.05,0,14.02,.27)
	for r:float in [1.5,2.,3.7,5.8,6.22,6.9]: ring(0,12.88,0,r,.124,GOLD)
	for i in 64:
		var a := TAU*i/64
		var u := Vector3(cos(a),0,sin(a))
		var v := Vector3(cos(a+TAU/64),0,sin(a+TAU/64))
		var p := Vector3.UP*12.85
		bar(GOLD,p+u*1.5,p+u*5.8,.093,.11)
		bar(GOLD,p+u*3.7,p+v*5.8,.068,.087)
		col(LIGHT,6.55*u.x,12.82,6.55*u.z,.17,.09)
		for j in 4:
			var r := 2.76-.627*j
			var c := Vector3.UP*(9.82-j*.82)
			bar(GOLD,c+u*r,c+v*r,.19,.22)
			oval(LIGHT,c+u*r-Vector3.UP*.46,Vector3(.094,.91 if i%2==0 else .59,.094))
			if i%8==0:
				bar(GOLD,c+u*r,Vector3.UP*12.8,.06,.06)
				oval(LIGHT,c+u*r+Vector3.UP*.31,Vector3(.153,.38,.153))
	col(GOLD,0,10,0,.18,5.48)
	oval(LIGHT,Vector3(0,6.84,0),Vector3(.57,1.17,.57))


func cross_sill(walker: CharacterBody3D) -> void:
	var p := to_local(walker.global_position)
	if absf(p.x)>2.98: return
	var dy := 0.
	if absf(p.y)<.45 and p.z<-.48 and p.z> -1.66:
		dy = -DEPTH
	elif absf(p.y+DEPTH)<.45 and p.z>.02 and p.z<2.8:
		dy = DEPTH
	if dy:
		walker.global_position.y += dy
		walker.last_floor.y += dy
		walker.reset_physics_interpolation()

func _sign(words:String, pos:Vector3, scale_m:float, color:Color, reverse:=false) -> void:
	var label := Label3D.new()
	label.text = words
	label.font_size = 64
	label.pixel_size = scale_m
	label.position = pos
	label.rotation.y = PI if reverse else 0.
	label.modulate = color
	label.outline_size = 0
	label.visibility_range_end = 75
	add_child(label)

func _frontage() -> void:
	_sign("V I R G I N I A    S T A T E    C A P I T O L",Vector3(0,3.57,2.89),.00276,Color("443326"))
	_sign("CAPITOL\nVisitor Entrance",Vector3(4.2,1.33,7.526),.00135,Color.WHITE)
	_sign("BANK STREET    /    EXIT",Vector3(0,3.32,-3.23)+Vector3.DOWN*DEPTH,.003,Color(LIGHT),true)
	_sign("C A P I T O L",Vector3(0,3.34,-2.36)+Vector3.DOWN*DEPTH,.003,Color(LIGHT))
	var base := frame
	var along := Vector3(.785,0,.62).normalized()
	var wall_origin := Vector3(-1169.7,35.13,-774.2)+along*19.1-along.cross(Vector3.UP)*10.45
	frame = global_transform.affine_inverse()*Transform3D(Basis(along,Vector3.UP,along.cross(Vector3.UP)),wall_origin)
	for j in 24:
		var x := 1.25+2.5*j
		b("907c67",x,.14,0,2.5,1.29,.48,true)
		for k in 3:
			for i in 4:
				b(["9d8b78","958472","ab9882"][(i+2*j+k)%3],x+(i-1.5)*.625,.103+k*.222,.246,.61,.212,.082)
		b(CAP,x,.8,0,2.51,.14,.63)
		for h:float in [1.,2.03]: b(IRON,x,h,0,2.51,.05,.05)
		for i in 16:
			var u := x+(i-7.5)*.15625
			b(IRON,u,1.54,0,.028,1.39,.028)
			col(IRON,u,2.23,0,.062,.11)
		if j%4==0:
			b(STONE,x-1.25,1,0,.4,2.38,.47)
			b(CAP,x-1.25,2.25,0,.51,.18,.58)
	frame = base
