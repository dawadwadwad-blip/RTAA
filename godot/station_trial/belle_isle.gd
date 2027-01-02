extends Node3D

const Profile=preload("res://belle_profile.gd")
const WIDTH=377
const DEPTH=233
const HEIGHTS=[15.02,17.86,18.19,20.17,20.75,20.84,20.76,20.46,20.12,19.44,19.13,19.11,19.36,17.87,16.19,15.77,12.93]
var stands={}
var canopy=SphereMesh.new()
var dry_rocks
var tree_sites: Array[Vector4]=[]
var trail=PackedVector3Array()
var r
var random=RandomNumberGenerator.new()
var heights:PackedFloat32Array
var path_mask:Image

func build(river):
	r=river
	name="BelleIsle"
	random.seed=835
	heights=FileAccess.get_file_as_bytes("res://data/belle_heights.bin").to_float32_array()
	if heights.size()!=WIDTH*DEPTH:
		push_error("Missing Belle Isle 3DEP strip")
		return
	for j in DEPTH:
		for i in WIDTH:
			var k=j*WIDTH+i
			heights[k]=preload("res://tools/freeway_clearance.gd").terrain_height(-3250.+i*5.,-610.+j*5.,heights[k])
	path_mask=Image.load_from_file("res://data/belle_paths.png")
	if path_mask==null or path_mask.is_empty():
		push_error("Missing Belle Isle trail raster")
		return
	terrain()
	for i in Profile.PATH.size():
		trail.append(Vector3(Profile.PATH[i][0],HEIGHTS[i],Profile.PATH[i][1]))
	for i in range(1,trail.size()):
		walkway(trail[i-1],trail[i],i)
	supports()
	woodland()
	shoals()
	var spring=preload("res://quarry_spring.gd").new()
	add_child(spring)
	spring.build(self)
	dry_rocks=preload("res://dry_rocks.gd").new()
	add_child(dry_rocks)
	dry_rocks.build(self)
	finish_woodland()
	var bloom=preload("res://belle_bloom.gd").new()
	add_child(bloom)
	bloom.build(self)

func ground(x:float,z:float):
	var u=clampf((x+3250.)/5.,0.,WIDTH-1.001)
	var v=clampf((z+610.)/5.,0.,DEPTH-1.001)
	var k=int(v)*WIDTH+int(u)
	return lerpf(lerpf(heights[k],heights[k+1],u-int(u)),lerpf(heights[k+WIDTH],heights[k+WIDTH+1],u-int(u)),v-int(v))

func on_path(x,z):
	var u=floori((x+3200.)*4.)
	var v=floori((z+100.)*4.)
	if u<10 or u>=3270 or v<10 or v>=2070:return false
	for dx in [-8,-4,0,4,8]:
		for dz in [-8,-4,0,4,8]:
			if path_mask.get_pixel(u+dx,v+dz).r>.1:return true
	return false

func terrain():
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode cull_disabled;
uniform sampler2D trails : filter_linear_mipmap,repeat_disable;
varying vec3 world;
varying float slope;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){
	world=VERTEX;
	slope=1.-abs(NORMAL.y);
}
void fragment(){
	vec2 p=world.xz;
	vec2 uv=(p+vec2(3200.,100.))/vec2(820.,520.);
	float path=texture(trails,uv).r;
	float grit=grain(p*12.)-.5;
	float mottling=grain(p*.57)+.45*grain(p*2.4);
	path=clamp(path+.32*(mottling-.72)*4.*path*(1.-path),0.,1.);
	float leaf=grain(p*.6)*.43+grain(p*.14)*.57;
	vec3 turf=COLOR.rgb*(.72+leaf*.48+.19*grit);
	vec3 granite=mix(vec3(.21,.207,.162),vec3(.44,.385,.294),leaf+.2*grit);
	vec3 ground=mix(turf,granite,smoothstep(.06,.36,slope));
	vec3 tread=mix(vec3(.31,.224,.135),vec3(.575,.471,.332),smoothstep(.49,.95,path));
	ALBEDO=mix(ground,tread*(.81+.27*leaf+.21*grit),smoothstep(.065,.44,path+.098*grit));
	ROUGHNESS=.94;
}"""
	path_mask.generate_mipmaps()
	mat.set_shader_parameter("trails",ImageTexture.create_from_image(path_mask))
	st.set_material(mat)
	for j in DEPTH:
		for i in WIDTH:
			var k=j*WIDTH+i
			var x=-3250.+i*5.
			var z=-610.+j*5.
			var h=heights[k]
			var dry=h-r.level(x)
			var c=Color("265451").lerp(Color("b7aa83"),smoothstep(-2.,.2,dry))
			c=c.lerp(Color("74924a"),smoothstep(.1,1.74,dry))
			st.set_color(c.darkened(random.randf_range(.25,.44)))
			# Separate the submerged bowl from the walkable wading shelf.
			var bottom=7. if x<-3030 and z>=215 and z<340 and abs(h-14.05)<.001 else h
			st.add_vertex(Vector3(x,bottom,z))
			if j and i:
				for idx in [k-WIDTH-1,k-WIDTH,k,k-WIDTH-1,k,k-1]:st.add_index(idx)
	st.generate_normals()
	var land=MeshInstance3D.new()
	land.mesh=st.commit()
	add_child(land)
	var body=StaticBody3D.new()
	body.collision_layer=8
	var shape=HeightMapShape3D.new()
	shape.map_width=WIDTH
	shape.map_depth=DEPTH
	shape.map_data=heights
	var surface=CollisionShape3D.new()
	surface.shape=shape
	surface.scale=Vector3(5,1,5)
	body.position=Vector3(-2310,0,-30)
	body.add_child(surface)
	add_child(body)

func beam(a:Vector3,b:Vector3,w:float,h:float,tint:String,solid=false,overlap=.01):
	var part=r.piece(r,(a+b)*.5,Vector3(w,h,a.distance_to(b)+overlap),tint)
	part.basis=Basis.looking_at(b-a,Vector3.UP).scaled_local(part.scale)
	if solid:r.solid(part)
	return part

func upright(p:Vector3,w:float,h:float,tint:String):
	r.piece(r,p+Vector3.UP*h*.5,Vector3(w,h,w),tint)

func walkway(a:Vector3,b:Vector3,idx:int):
	var axis=(b-a).normalized()
	var across=Vector3.UP.cross(axis).normalized()
	var under=idx>=6 and idx<=13
	var up=Vector3.UP
	var bays=ceili(a.distance_to(b)/2.35)
	beam(a-up*.105,b-up*.105,3.1,.21,"bdb8a8",true,.24)
	for s in [-1,1]:
		var side=across*1.42*s
		beam(a+side-up*.24,b+side-up*.24,.15,.34,"544d44")
		# End the rails at each inside corner to leave space for the turn.
		var start=1.49 if idx in [2,3,4,14,15,16] else 0.
		var end=1.49 if idx in [1,2,3,13,14,15] else 0.
		var p=a+side+axis*start
		var q=b+side-axis*end
		if p.distance_to(q)<.15:continue
		for h in [.23,.49,.75,1.01,1.26]:
			beam(p+up*h,q+up*h,.05,.048,"d0ccc1" if h>1. else "9b9991")
		# Continuous collider for open metal railings.
		var guard=beam(p+up*.65,q+up*.65,.115,1.3,"838178",true)
		guard.free()
		for j in bays+1:
			var foot=p.lerp(q,float(j)/bays)
			upright(foot,.085,1.31,"60564b")
			if under and j%2==0:
				upright(foot-up*.47,.071,31.1-foot.y,"605346")
				r.piece(r,foot+up*1.18,Vector3(.14,.19,.14),"8a7156")
	for j in bays:
		var p=a.lerp(b,float(j)/bays)
		beam(p-across*1.86-up*.43,p+across*1.86-up*.43,.19,.22,"4b4d47")
		if not under and j%4==0:
			upright(p-up*4.7,.46,4.3,"817866")
	if idx in [1,2,3,13,14,15]:
		r.solid(r.piece(r,b-up*.16,Vector3(3.26,.3,3.26),"bbb7a8"))
	if idx==1:
		beam(a-axis*1.1-up*.15,a+axis*.25-up*.095,3.25,.19,"afa998",true,.05)
	if idx==16:
		beam(b-axis*.25-up*.095,b+axis*1.1-up*.15,3.25,.19,"afa998",true,.05)
	# Dark deck joints and edge nosings.
	for j in range(1,bays):
		var p=a.lerp(b,float(j)/bays)+up*.006
		beam(p-across*1.4,p+across*1.4,.022,.012,"827969")

func supports():
	# Road stationing north and south of the suspended span.
	var axis=[Vector3(-2440,34.5,-455),Vector3(-2448,32,-363),Vector3(-2456,32,-301),Vector3(-2467,32,-243),Vector3(-2488,32,-172),Vector3(-2508,32,-112),Vector3(-2561,32,43),Vector3(-2651,24.7,308),Vector3(-2694,21,430)]
	for i in range(1,axis.size()):
		var a=axis[i-1]
		var b=axis[i]
		var across=Vector3.UP.cross(b-a).normalized()
		var n=roundi(a.distance_to(b)/49.)
		for s in [-1,1]:
			var off=across*s*8.25
			beam(a+off-Vector3.UP*1.48,b+off-Vector3.UP*1.48,10.2,1.37,"99958a",false,.38)
			for strip in [-4.,0.,4.]:
				var edge=off+across*strip-Vector3.UP*2.24
				beam(a+edge,b+edge,.52,.54,"696b65",false,.38)
			for j in n:
				var at=a.lerp(b,(j+.5)/n)+off
				var foot=Vector3(at.x,3.,at.z)
				beam(foot-across*2.,foot+across*2.,2.4,at.y-5., "a4a396").position.y=(at.y+1.)*.5
				beam(at-across*4.9-Vector3.UP*2.95,at+across*4.9-Vector3.UP*2.95,2.9,1.12,"aaa89f")
				var y=r.level(at.x)
				foot.y=y-.27
				beam(foot-across*2.28,foot+across*2.28,2.77,1.55,"766f5e")
				if foot.z>r.bank(r.NORTH,foot.x) and foot.z<r.bank(r.SOUTH,foot.x):r.obstacles.append(Vector3(foot.x,foot.z,2.4))
		beam(a-Vector3.UP*.95,b-Vector3.UP*.95,6.6,1.2,"454846",false,.26)


# Batch foliage in small stands so whole hillsides can be culled together.
func foliage(p:Vector3,size:Vector3,tint:Color):
	var tile=Vector2i(floori(p.x/64.),floori(p.z/64.))
	if not stands.has(tile):stands[tile]=[]
	stands[tile].append([Transform3D(Basis.from_scale(size),p),tint])

func woodland():
	canopy.radial_segments=9
	canopy.rings=6
	var leaves=ShaderMaterial.new()
	leaves.shader=Shader.new()
	leaves.shader.code="""shader_type spatial;
varying vec3 world;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float gust=.038*sin(TIME*1.4+world.x*.6+world.z*.34);
	VERTEX*=.77+.39*hash(floor(world.xz*3.)+world.y);
	VERTEX.x+=gust*.23;
}
void fragment(){
	vec2 p=world.xz+world.y*vec2(.72,-.83);
	float tuft=grain(p*1.8)*.38+grain(world.xy*3.7)*.32+grain(world.zy*5.1)*.30;
	float near_tree=1.-smoothstep(32.,115.,distance(CAMERA_POSITION_WORLD,world));
	float rim=1.-abs(dot(NORMAL,VIEW));
	float spray=grain(p*8.7+world.y*.74);
	float density=.55*tuft+.45*spray;
	if(density<near_tree*(.35+.27*rim)) discard;
	vec3 leaf=OUTPUT_IS_SRGB ? pow(COLOR.rgb,vec3(.55)) : COLOR.rgb;
	ALBEDO=leaf*(.52+tuft*.79+smoothstep(.48,.77,density)*.65);
	EMISSION=leaf*vec3(.10,.135,.055)*smoothstep(.26,.64,density);
	ROUGHNESS=1.;
}"""
	canopy.material=leaves
	for i in 2030:
		var x=random.randf_range(-3190.,-1460.)
		var edge=r.bank(r.NORTH if i%2 else r.SOUTH,x)
		var z=edge+(1 if i%2==0 else -1)*random.randf_range(4.,87.)
		if i>=1030:
			x=random.randf_range(-3160,-2500)
			z=random.randf_range(r.bank(r.SOUTH,x)+3,320)
		if x< -3010 and z>211 and x> -3155:continue
		if on_path(x,z) or abs(x+2488+(z+171)*.33)<23 or (z< -340 and abs(x+2450)<95):continue
		if abs(x+1960+z*.79)<25:continue
		var h=ground(x,z)
		if h<r.level(x)+.12:continue
		var pos=Vector3(x,h-.71,z)
		var size=random.randf_range(3.1,8.6)
		tree_sites.append(Vector4(pos.x,h,pos.z,size))
		for j in 3:
			var p=pos+Vector3(random.randf_range(-.4,.4),1.07+j*.33,random.randf_range(-.4,.4))*size
			foliage(p,Vector3(1.42,1.14,1.29)*size,Color(["193c2b","28472b","486427","507025","314925"][random.randi_range(0,4)]).srgb_to_linear())
			for side in [-1,1]:
				var offset=Vector3(.42*side,.13*j-.06,sin(i+j)*.41)*size
				foliage(p+offset,Vector3(.86,.79,.95)*size,Color("416631").srgb_to_linear()*(.77+j*.21))
	# A separate seed keeps nearby shoals and obstacles stable.
	var shrubs=RandomNumberGenerator.new()
	shrubs.seed=635
	for points in Profile.TRACKS.values():
		for pt in points:
			var x=pt[0]+shrubs.randf_range(-6,6)
			var z=pt[1]+shrubs.randf_range(-6,6)
			if on_path(x,z) or ground(x,z)<r.level(x)+.45:continue
			for n in 5:
				var p=Vector3(x+shrubs.randf_range(-1.,1.),0,z+shrubs.randf_range(-1.,1.))
				var scale_factor=shrubs.randf_range(.32,1.27)
				p.y=ground(p.x,p.z)+scale_factor*.26
				foliage(p,Vector3(1.32,.94,1.17)*scale_factor,Color("689138").srgb_to_linear()*shrubs.randf_range(.38,1.08))

func finish_woodland():
	for group in stands.values():
		var batch=MultiMeshInstance3D.new()
		var mesh=MultiMesh.new()
		mesh.transform_format=MultiMesh.TRANSFORM_3D
		mesh.use_colors=true
		mesh.mesh=canopy
		mesh.instance_count=group.size()
		for i in group.size():
			mesh.set_instance_transform(i,group[i][0])
			mesh.set_instance_color(i,group[i][1])
		batch.multimesh=mesh
		add_child(batch)
	stands.clear()

func shoals():
	# Low fractured ledges near the north edge of the island.
	for i in 42:
		var x=random.randf_range(-3020.,-2620.)
		var z=r.bank(r.SOUTH,x)-random.randf_range(2.,62.)
		var size=random.randf_range(2.,7.6)
		r.obstacles.append(Vector3(x,z,size))
		var p=Vector3(x,r.level(x),z)
		for j in 4:
			var pos=p+Vector3(random.randf_range(-.46,.46)*size,random.randf_range(-.24,.25),random.randf_range(-.35,.35)*size)
			var stone=r.piece(r,pos,Vector3(1.53*size,random.randf_range(.53,1.3),size*.88),["918779","706555","ada08c","a49b89"][j],9)
			stone.rotation=Vector3(.032,random.randf_range(-.5,.5),.037)
		if i%4==0:
			for j in 4:
				r.piece(r,p+Vector3(j*.56-.92,.81,0),Vector3(1.7,1.95,1.6),"648237",7)



