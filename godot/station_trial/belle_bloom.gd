extends Node3D
# Ornamental spring planting, independent of the surveyed terrain and collision.
var rng := RandomNumberGenerator.new()
var surface := SurfaceTool.new()
var island
var batches := {}
var trunks := PackedVector2Array()

func radial(angle: float) -> Vector3:
	return Vector3(cos(angle),0,sin(angle))

func tri(a,b,c,tint):
	surface.set_color(tint)
	for v in [a,b,c]: surface.add_vertex(v)

func limb(a,b,width):
	var side=(b-a).normalized()
	var u=side.cross(Vector3.FORWARD).normalized()
	var v=side.cross(u)
	for i in 5:
		var p=(u*cos(i*TAU/5)+v*sin(i*TAU/5))*width
		var q=(u*cos((i+1)*TAU/5)+v*sin((i+1)*TAU/5))*width
		var bark=Color("634838")*(.78+.09*i)
		tri(a+p,a+q,b+p*.57,bark)
		tri(b+p*.57,a+q,b+q*.57,bark)

func dogwood():
	var fork=Vector3(.16,1.47,.12)
	limb(Vector3.DOWN*.38,fork,.15)
	for i in 9:
		var out=radial(2.4*i)
		var elbow=fork+out*.76+Vector3.UP*(.28+i*.19)
		limb(fork,elbow,.071)
		for j in [-1,1]:
			var tip=elbow+out.rotated(Vector3.UP,j*.51)*(1.13-.087*i)+Vector3.UP*.55
			limb(elbow,tip,.039)
			# Layers of cupped sprays break up the edges of the flowering crown.
			for k in 13:
				var offset=radial(k*2.4)*sqrt(k/12.)*.86
				var p=tip+offset+Vector3.UP*(.27-.031*k+rng.randf_range(-.14,.14))
				var color=Color("fff6ec").lerp(Color("de8b99"),rng.randf()*.84)
				if k%5==0: color=Color("849842")
				var r=rng.randf_range(.23,.47)
				for l in 5:
					var a=p+radial(l*TAU/5)*r+Vector3.UP*r*.42
					var b=p+radial((l+1)*TAU/5)*r+Vector3.UP*r*.42
					tri(p,a,b,color*rng.randf_range(.86,1.09))
					tri(a,b,p-Vector3.UP*r*.56,color*.66)

func meadow():
	for i in 42:
		var out=radial(i*2.4)
		var p=out*rng.randf_range(0.,.63)
		var tip=p+out*.19+Vector3.UP*rng.randf_range(.21,.54)
		tri(p-Vector3.UP*.09,p+out.cross(Vector3.UP)*.068-Vector3.UP*.09,tip,Color("8cb845")*rng.randf_range(.47,1.15))
		if i%3:continue
		for j in 6:
			var d=radial(j*TAU/6)
			var end=tip+d*.091+Vector3.UP*.04
			var wide=d.cross(Vector3.UP)*.043
			tri(tip,end-wide,end+wide,Color.WHITE)
		tri(tip+Vector3.LEFT*.037,tip+Vector3.UP*.058,tip+Vector3.RIGHT*.037,Color("ffb620"))

func plant(p:Vector2,tree:bool):
	var y=island.ground(p.x,p.y)
	if y<island.r.level(p.x)+.29 or island.on_path(p.x,p.y):return
	if abs(island.ground(p.x+1.,p.y)-y)>.45 or abs(island.ground(p.x,p.y+1.)-y)>.45:return
	if tree:
		for v in trunks:
			if v.distance_squared_to(p)<22.:return
		for i in range(1,island.trail.size()):
			var a=island.trail[i-1]
			var b=island.trail[i]
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)))<5.5:return
		trunks.append(p)
	var key=Vector3i(floori(p.x/80.),int(tree),floori(p.y/80.))
	if not batches.has(key):batches[key]=[]
	var s=rng.randf_range(.81,1.34)
	var pose=Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*s),Vector3(p.x,y,p.y))
	var tint=Color.WHITE.lerp(Color("ff92ba"),rng.randf()) if tree else Color(["ffcc48","fff5dd","aba3ff","ff9691"][int(abs(sin(p.x*.21+p.y*.4))*3.99)])
	batches[key].append([pose,tint])

func rushes():
	for i in 54:
		var out=radial(i*2.4)
		var p=out*rng.randf_range(.0,.44)
		var side=out.cross(Vector3.UP)*.034
		var h=rng.randf_range(.36,1.03)
		var knee=p+out*.09+Vector3.UP*h*.53
		var tip=p+out*(1.15-h)*.71+Vector3.UP*h
		var base=p-Vector3.UP*.21
		tri(base-side,base+side,knee+side,Color("496535"))
		tri(base-side,knee+side,knee-side,Color("688745"))
		tri(knee-side,knee+side,tip,Color("b7ca62"))

# Find damp shelves on both banks, leaving open stretches between clumps.
func fringe():
	for i in 255:
		var x=rng.randf_range(-3100.,-2450.)
		var sign_z=1 if i%2 else -1
		var edge=island.r.bank(island.r.SOUTH if sign_z==1 else island.r.NORTH,x)
		for j in 14:
			var px=x+rng.randf_range(-5.,5.)
			var z=edge+sign_z*rng.randf_range(.3,7.)
			var h=island.ground(px,z)
			var dry=h-island.r.level(px)
			if dry<-.12 or dry>1.35 or island.on_path(px,z):continue
			var key=Vector3i(floori(px/80.),2,floori(z/80.))
			if not batches.has(key):batches[key]=[]
			var scale_blade=rng.randf_range(.46,1.18)
			var pose=Transform3D(Basis.from_scale(Vector3.ONE*scale_blade),Vector3(px,h,z))
			batches[key].append([pose,Color.WHITE*rng.randf_range(.76,1.)])

# One branching tree in local metres, scaled and rotated per surveyed stand.
func hardwood():
	var crotch=Vector3(.12,2.12,.04)
	limb(Vector3.DOWN*.42,crotch,.34)
	limb(crotch,Vector3(-.16,5.64,.19),.22)
	for i in 7:
		var out=radial(i*2.4)
		limb(Vector3.UP*.43,out*.79-Vector3.UP*.12,.19)
		var start=crotch.lerp(Vector3(-.16,5.64,.19),i*.061)
		var elbow=start+out*(.79+i*.06)+Vector3.UP*.62
		limb(start,elbow,.14)
		for side in [-1,1]:
			var end=elbow+out.rotated(Vector3.UP,side*.47)*1.17+Vector3.UP*(1.+.11*i)
			limb(elbow,end,.085)
			limb(end,end+out*.64+Vector3.UP*.95,.048)

func woodland_trunks():
	for t in island.tree_sites:
		var key=Vector3i(floori(t.x/80.),3,floori(t.z/80.))
		if not batches.has(key):batches[key]=[]
		var s=t.w/5.8
		var pose=Transform3D(Basis(Vector3.UP,t.x*2.42).scaled(Vector3.ONE*s),Vector3(t.x,t.y,t.z))
		batches[key].append([pose,Color.WHITE*(.81+.18*sin(t.z))])

func build(site):
	island=site
	rng.seed=72843
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode cull_disabled;
varying vec3 world;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){
	vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	world=p;
	float wind=sin(p.x*.72+p.z*.33+TIME*1.7)+.36*sin(3.2*TIME+p.z);
	VERTEX.x+=wind*min(.043,max(0.,VERTEX.y)*.046)*smoothstep(.41,.65,COLOR.g);
}
void fragment(){
	vec3 c=COLOR.rgb;
	if(c.r>.52 && c.r>c.g*1.03 && c.b>.32){
		vec2 q=world.xz+world.y*vec2(.74,-.91);
		float petals=.61*grain(q*12.)+.39*grain(world.xy*6.);
		if(petals<.39)discard;
		c=mix(c*.77,vec3(1.,.87,.81),smoothstep(.38,.78,petals)*.77);
	}
	ALBEDO=OUTPUT_IS_SRGB ? c : pow(c,vec3(2.2));
	EMISSION=ALBEDO*.17;
	ROUGHNESS=.91;
}"""
	var meshes=[]
	for i in 4:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(mat)
		if i==3:hardwood()
		elif i==2:rushes()
		elif i==1:dogwood()
		else:meadow()
		surface.generate_normals()
		meshes.append(surface.commit())
		surface.clear()
	for i in 196:
		var x=rng.randf_range(-3080,-2440)
		var z=island.r.bank(island.r.SOUTH,x)+rng.randf_range(3.,29.)
		if i<70:
			x=rng.randf_range(-2590,-2490)
			z=rng.randf_range(-76.,-18.)
		elif i<116:
			z=island.r.bank(island.r.NORTH,x)-rng.randf_range(4.,22.)
		var p=Vector2(x,z)
		plant(p,true)
		for j in 24:
			plant(p+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(.7,5.)*Vector2(1.6,.61),false)
	fringe()
	for pos in island.dry_rocks.tufts:
		var key=Vector3i(floori(pos.x/80.),2,floori(pos.z/80.))
		if not batches.has(key):batches[key]=[]
		for j in 5:
			var root=pos+radial(j*2.4)*.24
			root.y=island.dry_rocks.height(Vector2(root.x,root.z))-.045
			var size=rng.randf_range(.39,.89)
			batches[key].append([Transform3D(Basis.from_scale(Vector3.ONE*size),root),Color.WHITE*rng.randf_range(.76,1.)])
	woodland_trunks()
	for key in batches:
		var group=batches[key]
		var mesh=MultiMesh.new()
		mesh.transform_format=MultiMesh.TRANSFORM_3D
		mesh.use_colors=true
		mesh.mesh=meshes[key.y]
		mesh.instance_count=group.size()
		for i in group.size():
			mesh.set_instance_transform(i,group[i][0])
			mesh.set_instance_color(i,group[i][1])
		var stand=MultiMeshInstance3D.new()
		stand.multimesh=mesh
		stand.visibility_range_end=[93,285,93,480][key.y]
		stand.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(stand)
	batches.clear()

