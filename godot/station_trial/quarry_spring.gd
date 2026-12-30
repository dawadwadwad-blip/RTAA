extends Node3D

const Walk=preload("res://quarry_walk.gd")
const Profile=preload("res://belle_profile.gd")
const Pool=Vector3(-3094,15.08,282)
const ROCK_NOISE=preload("res://river_garden.gd").BED_NOISE
var b
var r
var rng=RandomNumberGenerator.new()
var leaves=SurfaceTool.new()
var cliff=SurfaceTool.new()

func build(site):
	name="QuarrySpring"
	b=site
	r=b.r
	rng.seed=32174
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	cliff.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf=StandardMaterial3D.new()
	leaf.cull_mode=BaseMaterial3D.CULL_DISABLED
	leaf.vertex_color_use_as_albedo=true
	leaf.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	leaves.set_material(leaf)
	var rock=ShaderMaterial.new()
	rock.shader=Shader.new()
	rock.shader.code="""shader_type spatial;
render_mode cull_disabled,unshaded;
varying vec3 world;
"""+ROCK_NOISE+"""
void vertex(){world=VERTEX;}
void fragment(){
	vec2 p=vec2(world.z+world.x*.43,world.y*2.+world.z*.17);
	float n=grain(p*.23)*.39+grain(p*1.8)*.28+grain(p*5.)*.16+grain(p*20.)*.17;
	vec3 stone=mix(vec3(.145,.172,.16),vec3(.67,.59,.45),smoothstep(.23,.83,n));
	float moss=smoothstep(.55,.68,grain(p*.38)+n*.23);
	ALBEDO=mix(stone,vec3(.26,.46,.125)*n*1.7,moss)*COLOR.r*mix(.52,1.,smoothstep(15.,19.,world.y));
}"""
	cliff.set_material(rock)
	for i in range(5,10):
		var a=point(i)
		var c=point(i+1)
		var n=ceili(a.distance_to(c)/4.4)
		for j in n:
			var p=a.lerp(c,float(j)/n)
			var next=a.lerp(c,float(j+1)/n)
			var top=lerpf(10.,20.,smoothstep(215.,260.,p.z))
			if i==9:top*=1.-.45*float(j)/n
			column(p,next,top)
	for i in Profile.RIM.size():
		var a=point(i)
		var c=point((i+1)%Profile.RIM.size())
		for j in ceili(a.distance_to(c)*1.25):
			var p=a.lerp(c,rng.randf())
			var dir=(p-Pool).normalized()
			p+=dir*rng.randf_range(-2.,2.)
			if b.on_path(p.x,p.z) or Walk.reserved(p):continue
			p.y=maxf(14.65,b.ground(p.x,p.z)-.35)
			var size=rng.randf_range(.52,2.75)
			r.piece(r,p,Vector3(size*1.65,size*.86,size),["515c40","657455","726950"][j%3],8)
			fern(p+Vector3.UP*size*.32,size)
			if j%3==0:
				var q=p-dir*rng.randf_range(2.,5.)
				for k in 7:
					var pos=q+Vector3(rng.randf_range(-1.2,1.2),0,rng.randf_range(-1.2,1.2))
					pos.y=Pool.y+.046
					var w=rng.randf_range(.22,.63)
					r.piece(r,pos,Vector3(w,.035,w),"629942",9)
					if k==0:r.piece(r,pos+Vector3.UP*.075,Vector3(.22,.17,.22),"ffb7ad",6)
	for i in 155:
		var a=rng.randf()*TAU
		var p=Pool+Vector3(cos(a),0,sin(a))*rng.randf_range(62.,83.)
		if b.on_path(p.x,p.z) or Walk.reserved(p):continue
		p.y=b.ground(p.x,p.z)-.65
		if p.y<14.65:continue
		var h=rng.randf_range(6.,14.)
		b.tree_sites.append(Vector4(p.x,p.y+.65,p.z,h))
		for j in 5:
			var q=p+Vector3(cos(j*2.4)*.29,.75+j*.096,sin(j*2.4)*.29)*h
			b.foliage(q,Vector3(.91,.65,.85)*h,Color(["294524","25442d","385d24","4b7329","69903a"][j]).srgb_to_linear())
		fern(p+Vector3.UP*.65,2.1)
	# A few spreading trees shade the landward side of the walk.
	for station in [6.,11.,25.,35.,39.]:
		var foot=Walk.FRAME*Vector3(station,0,6.+sin(station))
		foot.y=b.ground(foot.x,foot.z)
		if b.on_path(foot.x,foot.z):continue
		var height=6.5+1.25*cos(station)
		b.tree_sites.append(Vector4(foot.x,foot.y,foot.z,height))
		for j in 9:
			var angle=j*2.4+station
			var center=foot+Walk.FRAME.basis*Vector3(3.*cos(angle),height+.42*j,3.4*sin(angle)+1.)
			b.foliage(center,Vector3(6.,4.7,6.5),Color(["2b501f","395625","547531"][j%3]).srgb_to_linear())
	lagoon()
	lilies()
	finish(leaves)
	finish(cliff)
	pool()
	var walk=Walk.new()
	add_child(walk)
	walk.build()

func point(i):
	return Vector3(Profile.RIM[i][0],Pool.y,Profile.RIM[i][1])

func finish(st):
	var m=MeshInstance3D.new()
	m.mesh=st.commit()
	m.visibility_range_end=330
	add_child(m)

func column(a,c,top):
	var dir=((a+c)*.5-Pool).normalized()
	var y=-2.
	var lip=0.
	while y<top:
		var h=rng.randf_range(1.1,3.6)
		var next=rng.randf_range(-1.6,1.25)+y*.13
		var low=a+Vector3.UP*y+dir*lip
		var end=c+Vector3.UP*y+dir*lip
		var u=a+Vector3.UP*(y+h)+dir*next
		var v=c+Vector3.UP*(y+h)+dir*next
		var back=dir*(7.-next)
		for pt in [low,u,v,low,v,end,u,u+back,v,v,u+back,v+back,low,low+back,u,u,low+back,u+back,end,end+back,v,v,end+back,v+back]:
			var light=rng.randf_range(.58,.94) if y>0 else .63
			cliff.set_color(Color(light,light,light))
			cliff.add_vertex(pt)
		if rng.randf()<.53:
			fern(u,rng.randf_range(.8,2.3))
		y+=h
		lip=next
	var p=a+Vector3.UP*y+dir*lip
	for k in 4:
		var q=p.lerp(c+Vector3.UP*y+dir*lip,k*.25)
		var drop=rng.randf_range(2.,y*.82)
		for j in int(drop*4):
			var bend=sin(j*.29+q.x)*.21+sin(j*.08+q.z)*.42
			var root=q-Vector3.UP*.25*j-dir*(.32+.04*j)+dir.cross(Vector3.UP)*bend
			var tip=root-Vector3.UP*.55+(c-a).normalized()*(.26 if j%2 else -.26)
			var hue=rng.randf()
			if sin(q.x*.73+q.z*.38)>.14 or j>drop*2.8:continue
			blade(root,tip,dir.cross(Vector3.UP)*(.13+.18*hue),Color("294528").lerp(Color("779636"),hue))
	fern(p,3.)

func fern(p,size):
	for j in 18:
		var dir=Vector3(cos(j*2.4),0,sin(j*2.4))
		var end=p+(dir*rng.randf_range(.52,1.3)+Vector3.UP*rng.randf_range(.11,1.18))*size
		var mid=p.lerp(end,.47)+Vector3.UP*size*.45
		var width=dir.cross(Vector3.UP)*.126*size
		var tint=Color("1d572c").lerp(Color("a3c63a"),rng.randf())
		blade(p,mid,width,tint.darkened(.18))
		blade(mid,end,width,tint)

func blade(a,c,w,color):
	var m=(a+c)*.5
	for v in [a,m-w,m+w,m-w,c,m+w]:
		leaves.set_color(color.darkened(.19 if v==a else 0.))
		leaves.add_vertex(v)

func pool():
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode cull_disabled,unshaded,depth_draw_never;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
varying vec2 p;
"""+ROCK_NOISE+"""
void vertex(){p=VERTEX.xz;VERTEX.y+=sin(p.x*.8+TIME)*.013;}
void fragment(){
	float t=TIME*.31;
	float r=UV.x+.23*(grain(p*.17)-.5);
	vec2 q=p*.91+.37*vec2(sin(p.y*1.64+t),cos(p.x*2.-t));
	float lens=pow(1.-abs(grain(q+t)-grain(q.yx*1.17-t)),14.);
	float fleck=grain(q*vec2(1.,3.)+t);
	float rim=smoothstep(.66,1.,r);
	vec3 deep=mix(vec3(.012,.167,.20),vec3(.022,.67,.62),smoothstep(.12,.69,r));
	vec3 water=mix(deep,vec3(.62,.92,.64),rim);
	water+=vec3(.4,.62,.45)*lens*(.09+.39*rim);
	vec3 eye=normalize(CAMERA_POSITION_WORLD-vec3(p.x,15.08,p.y));
	vec2 slope=vec2(fleck,grain(q.yx*vec2(2.3,1.)-t))-.5;
	vec3 n=normalize(vec3(slope.x*.42,1.,slope.y*.5));
	float sky=pow(1.-clamp(dot(n,eye),0.,1.),3.);
	float canopy=smoothstep(.49,.68,grain(q*.19+fleck*.6)+fleck*.18);
	vec3 ray=reflect(-eye,n);
	float sun=max(0.,dot(ray,normalize(vec3(.73,.54,.42))));
	float sparkle=pow(sun,460.)*2.4+pow(sun,26.)*.24;
	vec3 reflection=mix(vec3(.42,.68,.77),vec3(.14,.305,.18),canopy);
	vec3 refracted=texture(scene_color,SCREEN_UV+slope*.009*(1.-sky)).rgb;
	vec3 clear=mix(refracted,water,.16+.1*rim);
	ALBEDO=mix(clear,reflection,.055+.77*sky)+vec3(1.,.93,.69)*sparkle;
	ALPHA=.82;
}"""
	st.set_material(mat)
	for i in Profile.RIM.size():
		var a=point(i)
		var c=point((i+1)%Profile.RIM.size())
		for p in [Pool,Pool.lerp(a,1.075),Pool.lerp(c,1.075)]:
			st.set_uv(Vector2(0 if p==Pool else 1.,0))
			st.add_vertex(p)
	finish(st)

func lagoon():
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode cull_disabled,unshaded;
varying vec2 p;
"""+ROCK_NOISE+"""
void vertex(){p=VERTEX.xz;}
void fragment(){
	float t=TIME*.44;
	float sand=grain(p*28.)-.5;
	float shelf=grain(p*.17)*.63+grain(p*.74)*.23+grain(p*3.46)*.14;
	vec2 q=1.66*p+.36*vec2(sin(p.y*2.1+t),cos(p.x*2.36-t))+.24*grain(p+t);
	float focus=pow(1.-abs(grain(q+t*.62)-grain(q.yx*1.14-t*.49)),12.);
	float r=smoothstep(.01,.93,UV.x+.36*(shelf-.52));
	vec3 bottom=mix(vec3(.009,.125,.196),vec3(.086,.67,.62),smoothstep(.09,.73,r));
	bottom=mix(bottom,vec3(.9,.92,.66),smoothstep(.53,1.12,r+shelf*.21));
	bottom*=.68+.52*shelf+.15*sand;
	ALBEDO=bottom+vec3(.51,.72,.65)*focus*(.12+.42*r);
}"""
	st.set_material(mat)
	for i in Profile.RIM.size():
		var a=point(i)
		var c=point((i+1)%Profile.RIM.size())
		for j in 14:
			for k in [0,1,2,2,1,3]:
				var f=float(j+(k>>1))/14.
				var p=Pool.lerp(a if k%2==0 else c,f*1.085)
				p.y-=.38+4.65*pow(1.-f,2.)
				st.set_uv(Vector2(f,0))
				st.add_vertex(p)
	finish(st)
	# Scatter shelves, small gravel fans and low aquatic leaves in the clear band.
	var gravel=MultiMesh.new()
	gravel.transform_format=MultiMesh.TRANSFORM_3D
	gravel.use_colors=true
	var stone=SphereMesh.new()
	stone.radial_segments=11
	stone.rings=6
	var polish=ShaderMaterial.new()
	polish.shader=Shader.new()
	polish.shader.code="""shader_type spatial;
render_mode unshaded;
varying vec3 p;
varying vec3 n;
"""+ROCK_NOISE+"""
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
	float t=TIME*.44;
	vec2 q=p.xz*2.1+.42*vec2(sin(p.z*2.1+t),cos(p.x*2.36-t))+.27*n.xz;
	float lens=pow(1.-abs(grain(q+t*.62)-grain(q.yx*1.14-t*.49)),19.);
	float sun=max(0.,dot(normalize(n),normalize(vec3(.65,1.,.3))));
	vec3 col=COLOR.rgb*(.31+.65*sun+.29*grain(p.xz*21.));
	ALBEDO=col+vec3(.41,.64,.59)*lens*sun+vec3(.01,.105,.12);
}"""
	stone.material=polish
	gravel.mesh=stone
	gravel.instance_count=220*9
	var group=MultiMeshInstance3D.new()
	group.multimesh=gravel
	group.visibility_range_end=210.
	group.position=Pool
	add_child(group)
	for i in 220:
		var idx=rng.randi_range(0,Profile.RIM.size()-1)
		var edge=point(idx).lerp(point((idx+1)%Profile.RIM.size()),rng.randf())
		var f=rng.randf_range(.45,.94)
		var p=Pool.lerp(edge,f*1.085)
		p.y-=.38+4.65*pow(1.-f,2.)
		var w=rng.randf_range(.22,1.76)
		for j in 9:
			var rad=w if j==0 else rng.randf_range(.09,.56)
			var q=p+Vector3(rng.randf_range(-1.6,1.6),.015,rng.randf_range(-1.6,1.6))
			gravel.set_instance_transform(i*9+j,Transform3D(Basis(Vector3.UP,i+j).scaled(Vector3(rad*1.48,.42*rad,rad)),q-Pool))
			gravel.set_instance_color(i*9+j,Color(["496858","497e6b","9da779","638777"][j%4]))
		if i%2==0:fern(p,.37)

func lilies():
	# Broken rafts in the sheltered edges leave the center open.
	for patch in [Vector2(-3123,294),Vector2(-3088,308),Vector2(-3070,287),Vector2(-3057,248),Vector2(-3106,268)]:
		for j in 96:
			var a=rng.randf()*TAU
			var off=Vector2(cos(a)*6.,sin(a)*2.55)*sqrt(rng.randf())
			off.y+=sin(off.x*.85)
			var p=Vector3(patch.x+off.x,Pool.y+.026+rng.randf()*.016,patch.y+off.y)
			var w=rng.randf_range(.24,.84)
			r.piece(r,p,Vector3(w,.026,w*.87),["528331","85a537","426f30","769c3b"][j%4],9)
			if j%16==0:
				for k in 6:
					var dir=Vector3(cos(k*1.047),0,sin(k*1.047))
					r.piece(r,p+dir*.084+Vector3.UP*.07,Vector3(.114,.154,.135),"ffd5d5",6)
				r.piece(r,p+Vector3.UP*.12,Vector3(.12,.094,.12),"ffcc59",7)


