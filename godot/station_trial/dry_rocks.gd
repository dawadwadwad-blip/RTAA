extends Node3D
# South channel. OSM 76131179 endpoints, 3DEP bank elevations. Joint lines,
# individual granite shelves and truss bay spacing are artistic approximations.
const START=Vector3(-2786,14.29,334)
const END=Vector3(-2856,17.43,511)
const ORIGIN=Vector2(-2990,355)
const DX=.625
const W=513
const D=241
const WALK=[Vector2(-2856,370),Vector2(-2856,382),Vector2(-2861,393),Vector2(-2865,405),Vector2(-2851,417),Vector2(-2839,428)]
var heights=PackedFloat32Array()
var site
var river
var tufts=[]
var rng=RandomNumberGenerator.new()

func build(island):
	name="DryRocks"
	site=island
	river=site.r
	rng.seed=77199
	granite()
	crossing()
	banks()

func height(p:Vector2):
	var q=(p-ORIGIN)/DX
	var i=clampi(roundi(q.x),0,W-1)
	var j=clampi(roundi(q.y),0,D-1)
	return maxf(heights[j*W+i],site.ground(p.x,p.y))

func granite():
	var joints=FastNoiseLite.new()
	joints.seed=2743
	joints.noise_type=FastNoiseLite.TYPE_CELLULAR
	joints.cellular_return_type=FastNoiseLite.RETURN_DISTANCE2_SUB
	joints.cellular_distance_function=FastNoiseLite.DISTANCE_EUCLIDEAN
	joints.fractal_type=FastNoiseLite.FRACTAL_NONE
	joints.frequency=.089
	var flow=FastNoiseLite.new()
	flow.seed=4382
	flow.frequency=.048
	flow.fractal_octaves=3
	var stone=SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode cull_disabled;
varying vec3 p;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){p=VERTEX;}
void fragment(){
	vec2 q=p.xz+vec2(.38,.57)*p.y;
	float streak=grain(q*.43)+.4*grain(q*1.9);
	float feldspar=grain(q*13.)*.62+grain(q*42.)*.38;
	float vein=abs(sin(q.x*.87+q.y*1.36+streak*1.35));
	float dry=smoothstep(-.035,.20,UV.x+.065*(streak-.7));
	vec3 warm=mix(vec3(.27,.247,.211),vec3(.59,.497,.37),streak*.68);
	warm+=.23*(feldspar-.5)+.07*(1.-smoothstep(.0,.073,vein));
	float lichen=smoothstep(.74,.86,grain(q*.76)*.65+feldspar*.35);
	warm=mix(warm,vec3(.43,.47,.24),lichen*.69);
	vec3 rock=mix(warm*vec3(.35,.40,.45),warm,dry)*(.76+.24*UV.y);
	ALBEDO=OUTPUT_IS_SRGB?pow(rock,vec3(.93))*.82:rock*.62;
	ROUGHNESS=mix(.23,.84,dry);
	SPECULAR=mix(.52,.18,dry);
}"""
	stone.set_material(mat)
	heights.resize(W*D)
	for j in D:
		var z=ORIGIN.y+j*DX
		for i in W:
			var x=ORIGIN.x+i*DX
			var k=j*W+i
			var level=river.level(x)
			var p=Vector2(x,z)
			var warp=flow.get_noise_2d(x,z)
			var detail=flow.get_noise_2d(z*3.,x*3.)
			var basin=flow.get_noise_2d(x*.53+73.,z*.68-102.)
			var fault=flow.get_noise_2d(x*.93-z*.56,z*.44+x*.24)
			var gap=joints.get_noise_2d(.66*x-.34*z+warp*2.65,z+.38*x+detail*.82+fault*3.)+1.
			var crown=smoothstep(.01,.24,gap)
			var rise=.015+.85*warp+.23*detail+.92*basin+.36*fault+.235*crown-.32*(1.-crown)
			# A low, gently broken spine leads out from the island's mapped spur.
			if x>-2872 and x< -2833 and z<434:
				var dist=100.
				for n in range(1,WALK.size()):
					dist=minf(dist,p.distance_to(Geometry2D.get_closest_point_to_segment(p,WALK[n-1],WALK[n])))
				var approach=1.95*(1.-smoothstep(370.,390.,z))
				rise=lerpf(rise,maxf(.24+.16*warp+.11*crown+approach,rise*.55),1.-smoothstep(1.35,4.8,dist))
			var edge=minf(minf(i,W-1-i),minf(j,D-1-j))*DX
			var h=level+rise-3.*(1.-smoothstep(0.,14.,edge))
			heights[k]=h
			stone.set_uv(Vector2(h-level,crown))
			stone.add_vertex(Vector3(x,h,z))
			if j and i:
				stone.add_index(k-W-1)
				stone.add_index(k-W)
				stone.add_index(k)
				stone.add_index(k-W-1)
				stone.add_index(k)
				stone.add_index(k-1)
			if gap<.16 and h>level-.08 and h<level+.52 and rng.randf()<.108 and h>site.ground(x,z):
				tufts.append(Vector3(x,h,z))
	stone.generate_normals()
	var slab=MeshInstance3D.new()
	slab.mesh=stone.commit()
	slab.visibility_range_end=510.
	add_child(slab)
	var body=StaticBody3D.new()
	body.collision_layer=8
	var shape=HeightMapShape3D.new()
	shape.map_width=W
	shape.map_depth=D
	shape.map_data=heights
	var collider=CollisionShape3D.new()
	collider.shape=shape
	collider.scale=Vector3(DX,1,DX)
	body.position=Vector3(ORIGIN.x+DX*(W-1)*.5,0,ORIGIN.y+DX*(D-1)*.5)
	body.add_child(collider)
	add_child(body)

func crossing():
	var up=Vector3.UP
	var side=up.cross(END-START).normalized()
	var truss="593c32"
	site.beam(START-up*.14,END-up*.14,3.7,.28,"937756",true)
	# Flush approach aprons at north island trail join and south bank.
	var fwd=(END-START)
	fwd.y=0
	fwd=fwd.normalized()
	for end_pt in [[START,-fwd],[END,fwd]]:
		var p:Vector3=end_pt[0]
		var out:Vector3=end_pt[1]
		site.beam(p-out*.15-up*.09,p+out*1.1-up*.18,3.7,.18,"8e7d63",true)
	for s in [-1,1]:
		var a=START+side*s*1.79
		var b=END+side*s*1.79
		for y in [-.26,1.54]:
			site.beam(a+up*y,b+up*y,.17,.19,truss)
		for y in [.2,.4,.6,.8,1.,1.2]:
			site.beam(a+up*y,b+up*y,.038,.038,"745343")
		var guard=site.beam(a+up*.76,b+up*.76,.12,1.52,truss,true)
		guard.free()
		for i in 80:
			var u=a.lerp(b,i/80.)
			var v=a.lerp(b,(i+1)/80.)
			site.upright(u,.135,1.55,truss)
			site.beam(u+up*(1.5 if i%2 else .03),v+up*(.03 if i%2 else 1.5),.105,.12,truss)
	for i in 640:
		var p=START.lerp(END,i/640.)+up*.003
		site.beam(p-side*1.75,p+side*1.75,.014,.008,"594632")
	for i in range(1,8):
		var p=START.lerp(END,i/8.)
		var foot=p-up*(p.y-8.)
		var rows=ceili((p.y-8.9)/.48)
		var step=(p.y-8.9)/rows
		var axis=Basis.looking_at(Vector3(END.x-START.x,0,END.z-START.z),up)
		var core=river.piece(river,foot+up*(p.y-8.5)*.5,Vector3(4.8,p.y-8.5,2.45),"514939")
		core.basis=axis.scaled_local(core.scale)
		river.solid(core)
		for j in rows:
			var mid=foot+up*(j+.5)*step
			for k in 4:
				var block=mid+side*(k-1.5)*1.24
				site.beam(block-side*.61,block+side*.61,2.54,step-.021,["827666","776954","968976","766d60"][rng.randi_range(0,3)])
		var cap=p-up*.62
		site.beam(cap-side*2.73,cap+side*2.73,2.91,.54,"bcb098")

func banks():
	for i in 640:
		var x=rng.randf_range(-3130.,-2610.)
		var z=rng.randf_range(329.,541.)
		var h=site.ground(x,z)
		if h<river.level(x)+1.4 or site.on_path(x,z) or x< -2950 and z<375:continue
		if Vector2(x,z).distance_to(Geometry2D.get_closest_point_to_segment(Vector2(x,z),Vector2(START.x,START.z),Vector2(END.x,END.z)))<6.:continue
		if absf(x+2488.+(z+171.)*.33)<23.:continue
		var size=rng.randf_range(3.3,8.1)
		site.tree_sites.append(Vector4(x,h,z,size))
		for n in 6:
			var offset=Vector3(cos(n*2.4)*.34,1.+n*.12,sin(n*2.4)*.34)*size
			site.foliage(Vector3(x,h,z)+offset,Vector3(1.15,.93,1.09)*size,Color(["284523","3e592d","617837"][n/2]).srgb_to_linear())

