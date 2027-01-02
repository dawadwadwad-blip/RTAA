extends Node3D

const Species=preload("res://river_species.gd")
const HitchProbe:=preload("res://tools/hitch_probe.gd")

var rand=RandomNumberGenerator.new()
var schools:Array=[]
var swimmers:Array=[]
var flock:Array=[]
var materials:Array=[]
var reeds:Mesh
var stones:Mesh
var grass_batches:=0
var pods:Array=[]

func build(r):
	var _probe_t:=Time.get_ticks_usec() if HitchProbe.enabled else 0
	rand.seed=73117
	name="JamesRiverGarden"
	reeds=tuft()
	stones=SphereMesh.new()
	stones.radial_segments=8
	stones.rings=4
	var rockmat=StandardMaterial3D.new()
	rockmat.vertex_color_use_as_albedo=true
	rockmat.roughness=.84
	stones.material=rockmat
	var artist=Species.new()
	var silver=artist.fish(false)
	var gold=artist.fish(true)
	var otter=artist.otter()
	var egret=artist.egret(false)
	var flight=artist.egret(true)
	for m in [silver,gold,otter,flight]:materials.append(m.surface_get_material(0))
	if HitchProbe.enabled:
		_probe_t=HitchProbe.mark("garden.species",_probe_t)
	# Low banks, island tails and two sheltered coves at the landings.
	for x in range(-1350,-571,32):
		for side in [-1,1]:
			var xx=x+rand.randf_range(-8.,8.)
			if abs(xx+1000)<18 or abs(xx+1048.+.315*r.bank(r.NORTH,xx))<12:continue
			var z=r.bank(r.NORTH if side==-1 else r.SOUTH,xx)-side*rand.randf_range(4.,10.)
			if abs(xx+1048.+.315*z)<11:continue
			patch(r,Vector2(xx,z),rand.randf_range(2.1,4.6))
	for p in [Vector2(-995.4,18.5),Vector2(-988.1,21.65),Vector2(-996,28.8),Vector2(-1007,18),Vector2(-1009,25),Vector2(-1007,124),Vector2(-993,121),Vector2(-937,102),Vector2(-950,110),Vector2(-930,123),Vector2(-843,157),Vector2(-853,169),Vector2(-1273,102)]:
		patch(r,p,2.12)
	for site in [Vector2(-991,24.5),Vector2(-1006,24),Vector2(-1004,117),Vector2(-939,98),Vector2(-841,151),Vector2(-1264,102),Vector2(-898,97),Vector2(-748,201),Vector2(-631,294)]:
		shoal(r,site,silver,11)
		shoal(r,site+Vector2(.2,-.46),gold,6)
	for site in [Vector2(-992.7,22.1),Vector2(-936,97),Vector2(-1008,114),Vector2(-838,151),Vector2(-754,200)]:
		for i in 2:
			var animal=model(otter,85)
			swimmers.append([animal,site+Vector2(0,1.38*i),rand.randf_range(0,TAU),i])
	for site in [Vector2(-994.2,18.1),Vector2(-988.7,22.65),Vector2(-1006,124),Vector2(-938,101),Vector2(-854,168),Vector2(-1009,26),Vector2(-1274,101)]:
		var bird=model(egret,104)
		bird.position=Vector3(site.x,r.level(site.x)+.56,site.y)
		bird.rotation.y=rand.randf_range(-2.,2.)
		pods.append([bird,bird.rotation.y])
	for j in 3:
		for i in 5:
			var bird=model(flight,285)
			flock.append([bird,[Vector2(-994,57),Vector2(-918,133),Vector2(-1228,48)][j],i,j])
	if HitchProbe.enabled:
		_probe_t=HitchProbe.mark("garden.patches_shoals",_probe_t)
	spring_beds(r)
	if HitchProbe.enabled:
		_probe_t=HitchProbe.mark("garden.spring_beds",_probe_t)
	for site in [Vector2(-3112,268),Vector2(-3084,252),Vector2(-3066,243),Vector2(-3099,285),Vector2(-3130,300)]:
		shoal(r,site,gold if schools.size()%2 else silver,9)
		schools.back()[0].position.y=15.08
	for site in [Vector2(-2560,-93),Vector2(-2626,-86),Vector2(-2450,-329),Vector2(-2390,-340)]:
		patch(r,site,4.)
		shoal(r,site+Vector2(2,-3),silver,11)
	for i in 2:
		swimmers.append([model(otter,85),Vector2(-2556,-96-1.5*i),i*1.33,i])
	if HitchProbe.enabled:
		_probe_t=HitchProbe.mark("garden.sites_tail",_probe_t)
	animate(r,r.DOCKS[0],0.)
	if HitchProbe.enabled:
		HitchProbe.mark("garden.final_animate",_probe_t)

func model(mesh:Mesh,limit:float):
	var a=MeshInstance3D.new()
	a.mesh=mesh
	a.visibility_range_end=limit
	a.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(a)
	return a

func batch(mesh:Mesh,n:int,limit:float):
	var m=MultiMesh.new()
	m.transform_format=MultiMesh.TRANSFORM_3D
	m.use_colors=true
	m.use_custom_data=true
	m.mesh=mesh
	m.instance_count=n
	var node=MultiMeshInstance3D.new()
	node.multimesh=m
	node.visibility_range_end=limit
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin=1.2
	add_child(node)
	return node

func tuft():
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""
shader_type spatial;
render_mode unshaded,cull_disabled;
void vertex(){
	float h=clamp(VERTEX.y,0.,1.5);
	float wind=sin(TIME*1.65+MODEL_MATRIX[3].x*1.12+MODEL_MATRIX[3].z*.7);
	VERTEX.x+=h*h*(.083+.076*wind);
	VERTEX.z+=.041*h*sin(2.1*TIME+VERTEX.x+MODEL_MATRIX[3].z);
}
void fragment(){ALBEDO=COLOR.rgb;}
"""
	st.set_material(mat)
	for blade in 22:
		var a=rand.randf_range(0.,TAU)
		var dir=Vector3(cos(a),0,sin(a))
		var base=dir*rand.randf_range(.01,.23)
		var height=rand.randf_range(.41,1.36)
		var width=Vector3(-dir.z,0,dir.x)*rand.randf_range(.017,.04)
		var bend=dir*rand.randf_range(.14,.61)
		var tint=Color("689741").lerp(Color("c7d96c"),rand.randf())
		for j in 4:
			for k in [0,1,2,2,1,3]:
				var u=(j+float(k>>1))*.25
				var p=base+Vector3.UP*(u*height-.48)+bend*u*u
				st.set_color(Color("103e37").lerp(tint,u*u))
				st.add_vertex(p+width*(1.-u)*(1 if k%2 else -1))
		if blade%6==0:
			var p=base+Vector3.UP*(height-.48)+bend
			for side in [width,dir*.025]:
				for v in [p-side,p+side,p+Vector3.UP*.18]:
					st.set_color(Color("edc878"))
					st.add_vertex(v)
	return st.commit()

func patch(r,site:Vector2,radius:float):
	var count=int(11*radius)
	var grass=batch(reeds,count,102.)
	var rock=batch(stones,count*2,88.)
	grass_batches+=1
	var origin=Vector3(site.x,r.level(site.x),site.y)
	grass.position=origin
	rock.position=origin
	var rotation=rand.randf_range(-.42,.42)
	for j in count*2:
		var a=rand.randf_range(0,TAU)
		var u=sqrt(rand.randf())
		var off=Vector2(cos(a),.56*sin(a))*radius*u
		off=off.rotated(rotation)
		var size=rand.randf_range(.21,.88)*(1.2-.59*u)
		var p=Vector3(off.x,-.28-u*.18,off.y)
		rock.multimesh.set_instance_transform(j,Transform3D(Basis(Vector3.UP,a).scaled(Vector3(size,.51*size,size*.81)),p))
		rock.multimesh.set_instance_color(j,Color("596856").lerp(Color("baab88"),rand.randf()))
		if j<count:
			var h=rand.randf_range(.76,1.64)*(1.14-u*.54)
			p.y=-.054-u*.11
			grass.multimesh.set_instance_transform(j,Transform3D(Basis(Vector3.UP,a).scaled(Vector3(.94,h,.94)),p))
			grass.multimesh.set_instance_color(j,Color.WHITE.lerp(Color("93dfbf"),rand.randf()))
	# Submerged pebbles feather out beyond the reed clumps.
	var gravel=batch(stones,92,40.)
	gravel.position=origin
	for j in 92:
		var v=Vector2.from_angle(rand.randf()*TAU)*radius*rand.randf_range(.72,2.15)
		var sz=rand.randf_range(.065,.38)
		gravel.multimesh.set_instance_transform(j,Transform3D(Basis(Vector3.UP,j).scaled(Vector3(sz,sz*.45,sz*.73)),Vector3(v.x,-.52+sz*.1,v.y)))
		gravel.multimesh.set_instance_color(j,Color("53766a").lerp(Color("d9c291"),rand.randf()))

func shoal(r,center:Vector2,mesh:Mesh,n:int):
	var group=batch(mesh,n,48.)
	group.position=Vector3(center.x,r.level(center.x),center.y)
	var offsets=[]
	for i in n:
		offsets.append(Vector2(rand.randf_range(-1.7,1.7),rand.randf_range(-1.2,1.2)))
		group.multimesh.set_instance_custom_data(i,Color(rand.randf(),0,0))
		group.multimesh.set_instance_color(i,Color.WHITE)
	schools.append([group,offsets,rand.randf()*TAU])

func animate(r,camera:Vector3,delta:float):
	var t:float=r.elapsed
	for m in materials:m.set_shader_parameter("clock",t)
	var kayak=Vector2(r.boat.position.x,r.boat.position.z) if r.afloat else Vector2(1e5,1e5)
	for row in schools:
		var group:MultiMeshInstance3D=row[0]
		if camera.distance_squared_to(group.position)>2601.:continue
		var home=Vector2(group.position.x,group.position.z)
		for i in row[1].size():
			var a=t*.59+row[2]+i*.067
			var p=home+row[1][i]+Vector2(1.59*cos(a),1.12*sin(a))
			var away=p-kayak
			var flee=(1.-smoothstep(1.,4.4,away.length()))
			var dir=Vector2(-1.59*sin(a),1.12*cos(a))+away.normalized()*flee*3.
			p+=away.normalized()*flee*1.9
			var size=.65+.37*sin(i*4.7)*sin(i*4.7)
			var pos=Vector3(p.x-home.x,-.23-.095*sin(i+t*.85)-.12*flee,p.y-home.y)
			group.multimesh.set_instance_transform(i,Transform3D(Basis(Vector3.UP,atan2(dir.x,dir.y)).scaled(Vector3.ONE*size),pos))
	var nearest=42.*42.
	var pair=0
	for index in swimmers.size():
		var row=swimmers[index]
		var a=t*.44+row[2]
		var p=row[1]+Vector2(2.21*sin(a),1.07*cos(a))
		var dive=maxf(smoothstep(.80,.99,sin(a*.71)),1.-smoothstep(1.3,4.6,kayak.distance_to(p)))
		var obj:MeshInstance3D=row[0]
		obj.position=Vector3(p.x,r.surface_height(p)+.029-.47*dive,p.y)
		obj.rotation=Vector3(.047*sin(t*3.1),atan2(2.21*cos(a),-1.07*sin(a)),.04*sin(a))
		obj.scale=Vector3.ONE*(1.15 if row[3]==0 else .94)
		var distance=camera.distance_squared_to(obj.position)
		if distance<nearest:
			nearest=distance
			pair=index-index%2
	for i in 2:
		var animal=swimmers[pair+i][0]
		var pos=Vector2(animal.position.x,animal.position.z)
		var visibility=smoothstep(-.17,.015,animal.position.y-r.surface_height(pos))*(1.-smoothstep(25.,42.,sqrt(nearest)))
		var dir=animal.basis.z.normalized()*visibility
		r.water_mat.set_shader_parameter("swimmer_a" if i==0 else "swimmer_b",Vector4(pos.x,pos.y,dir.x,dir.z))
	for row in flock:
		var i=row[2]
		var a=t*.195+row[3]*1.7-i*.089
		var p=row[1]+Vector2(cos(a),sin(a))*(32.+abs(i-2)*2.4)
		row[0].position=Vector3(p.x,6.9+row[3]*1.5+sin(a*3.+i*.33)*1.4,p.y)
		row[0].rotation=Vector3(.1*cos(a*3.),-a,.23)
	for row in pods:
		row[0].rotation.y=row[1]+.32*sin(t*.67+row[1])



# Local submerged sand and stone shelves. The outer skirt sinks into the terrain.
const BED_NOISE="""
float hash(vec2 v){
	vec3 a=fract(v.xyx*vec3(.1031,.11369,.13787));
	a+=dot(a,a.yzx+19.19);
	return fract((a.x+a.y)*a.z);
}
float grain(vec2 v){
	vec2 i=floor(v),f=fract(v);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
"""

func spring_beds(r):
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""
shader_type spatial;
render_mode unshaded,cull_disabled;
uniform float clock;
varying vec2 world;
varying float radius;
"""+BED_NOISE+"""
void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	radius=UV.x;
}
void fragment(){
	float m=grain(world*.73)*.52+grain(world*2.8)*.31+grain(world*10.)*.17;
	float sand=grain(world*43.)-.5;
	vec2 q=world*2.+.44*vec2(sin(world.y*3.+clock),cos(world.x*2.1-clock*.77));
	float lens=abs(grain(q+vec2(clock*.37,0.))-grain(q.yx*1.29+clock*.21));
	float light=pow(1.-lens,14.);
	float depth=smoothstep(.17,.68,radius+.29*(m-.5));
	vec3 bed=mix(vec3(.055,.70,.66),vec3(.84,.98,.73),smoothstep(.16,.78,m));
	bed=mix(bed,vec3(.14,.50,.405),depth);
	bed+=(.13*sand+.31*light)*(1.-.78*depth);
	ALBEDO=bed;
	ALPHA=1.-smoothstep(.24,.61,radius+.12*(m-.5));
}
"""
	mat.render_priority=-12
	materials.append(mat)
	var bed=SurfaceTool.new()
	bed.begin(Mesh.PRIMITIVE_TRIANGLES)
	bed.set_material(mat)
	for j in 10:
		for k in 48:
			for pt in [0,1,2,2,1,3]:
				var f=(j+float(pt>>1))*.1
				var a=(k+pt%2)*TAU/48.
				var radius=f*(1.+.077*sin(5.*a)+.061*cos(3.*a))
				bed.set_uv(Vector2(f,0))
				bed.add_vertex(Vector3(cos(a)*radius,-.545-.06*f-1.9*pow(f,10.),sin(a)*radius))
	var sand=bed.commit()
	var slate=ShaderMaterial.new()
	slate.shader=Shader.new()
	slate.shader.code="""
shader_type spatial;
render_mode cull_disabled,unshaded;
varying vec3 rock;
varying vec3 face;
"""+BED_NOISE+"""
void vertex(){
	rock=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	face=NORMAL;
}
void fragment(){
	vec2 q=rock.xz+rock.y*vec2(1.8,.73);
	float seam=grain(q*5.)*.56+grain(q*18.)*.29+grain(q*48.)*.15;
	float sun=.58+.52*abs(dot(face,normalize(vec3(-.32,.9,.18))));
	vec3 moss=mix(vec3(.13,.22,.092),vec3(.87,.81,.59),smoothstep(.19,.82,seam));
	ALBEDO=(COLOR.rgb*.45+moss*.55)*sun;
}
"""
	for center in [Vector2(-991,24),Vector2(-1008,22),Vector2(-1004,118),Vector2(-993,121),Vector2(-938,99),Vector2(-843,153),Vector2(-1267,102),Vector2(-754,200),Vector2(-631,294)]:
		var pool=model(sand,125)
		pool.scale=Vector3(13,1,11)
		pool.position=Vector3(center.x,r.level(center.x),center.y)
		var st=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(slate)
		# Broken outcrops separated by broad sandy inlets.
		var turn=rand.randf_range(0,TAU)
		for j in 18:
			var a=turn+floor(float(j)/6.)*2.15+rand.randf_range(-.54,.54)
			var base=Vector3(cos(a)*rand.randf_range(3.7,6.6),rand.randf_range(-.45,-.16),sin(a)*rand.randf_range(3.4,5.6))
			var tint=Color("50563b").lerp(Color("c2b787"),rand.randf())
			var rim=[]
			var size=rand.randf_range(.26,1.08) if j%6 else 1.82
			for i in 9:
				var b=i*TAU/9.
				rim.append(base+Vector3(cos(b)*size,rand.randf_range(-.09,.02),sin(b)*size*.6)*rand.randf_range(.69,1.23))
			for i in 9:
				var u=rim[i]
				var v=rim[(i+1)%9]
				var lo=u+(u-base)*.35+Vector3.DOWN*.68
				var hi=v+(v-base)*.35+Vector3.DOWN*.68
				for p in [base+Vector3.UP*.045,v,u,u,v,lo,v,hi,lo]:
					st.set_color(tint.darkened(clampf((base.y-p.y)*1.7+rand.randf_range(.01,.16),0.,.82)))
					st.add_vertex(p)
		st.generate_normals()
		model(st.commit(),100).position=pool.position
	marsh(r)


func marsh(r):
	var blades=SurfaceTool.new()
	blades.begin(Mesh.PRIMITIVE_TRIANGLES)
	blades.set_material(reeds.surface_get_material(0))
	for i in 13:
		var a=i*2.4
		var dir=Vector3(cos(a),0,sin(a))
		var width=Vector3(-dir.z,0,dir.x)*rand.randf_range(.018,.034)
		var base=dir*rand.randf_range(.02,.24)
		var h=rand.randf_range(.48,1.19)
		var tip=Color("c8eb62").lerp(Color("ffe795"),rand.randf())
		var bend=dir*rand.randf_range(.18,.89)
		for j in 3:
			for k in [0,1,2,2,1,3]:
				var f=(j+float(k>>1))/3.
				var p=base+Vector3.UP*(h*(f-.36*f*f*f*bend.length())-.13)+bend*f*f
				blades.set_color(Color("476127").lerp(tip,f))
				blades.add_vertex(p+width*(1.-f*.94)*(1 if k%2 else -1))
	var mesh=blades.commit()
	for side in [-1,1]:
		var edge=r.NORTH if side<0 else r.SOUTH
		for x in range(-1320,-579,24):
			var center=x+rand.randf_range(-3.,3.)
			var z=r.bank(edge,center)
			if abs(center+1048.+.315*z)<21 or abs(center+1000)<11:continue
			var g=batch(mesh,260,91.)
			g.position=Vector3(center,r.level(center),z)
			for i in 260:
				var dx=rand.randf_range(-10.,10.)
				var f=rand.randf()
				var depth=1.+f*(5.3+1.54*sin(dx*.57)+1.3*cos(dx*.94))*(1.-.006*dx*dx)
				var pos=Vector3(dx,-.035,r.bank(edge,center+dx)-z-side*depth)
				var h=rand.randf_range(.78,1.42)*(1.93-1.45*f)
				g.multimesh.set_instance_transform(i,Transform3D(Basis(Vector3.UP,i*2.4).scaled(Vector3(1.25,h,1.25)),pos))
				g.multimesh.set_instance_color(i,Color("74973b").lerp(Color("ffedb4"),rand.randf_range(.18,1.)))
	# Short sunlit tongues extending from the tall bank into the quiet water.
	for site in [Vector2(-990,16),Vector2(-981,24),Vector2(-1012,24),Vector2(-991,126),Vector2(-936,104),Vector2(-948,110),Vector2(-850,160)]:
		var g=batch(mesh,330,80.)
		g.position=Vector3(site.x,r.level(site.x),site.y)
		for i in 330:
			var a=rand.randf()*TAU
			var f=sqrt(rand.randf())
			var pos=Vector3(4.4*cos(a)*f,-.04,2.3*sin(a)*f+.57*sin(a*4.))
			var h=rand.randf_range(.72,1.45)*(1.34-f)
			g.multimesh.set_instance_transform(i,Transform3D(Basis(Vector3.UP,a*7.).scaled(Vector3(.84,h,.84)),pos))
			g.multimesh.set_instance_color(i,Color("9eb962").lerp(Color.WHITE,rand.randf()))


