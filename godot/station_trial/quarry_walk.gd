extends Node3D
# Photo-inspired quarry walk. Local +X follows the loop, +Z faces the pond.
const FRAME=Transform3D(Basis(Vector3(.8,0,-.6),Vector3.UP,Vector3(.6,0,.8)),Vector3(-3117.34,17.65,253.17))
const ROUTE=[Vector3.ZERO,Vector3(0,0,15),Vector3(22,0,15),Vector3(22,0,19),Vector3(22,0,15),Vector3(44,0,15),Vector3(44,0,0)]
var body=StaticBody3D.new()
var pieces=[]
var rng=RandomNumberGenerator.new()

static func reserved(p:Vector3) -> bool:
	var q=FRAME.affine_inverse()*p
	return (absf(q.x-22.)<24. and absf(q.z-15.)<2.1) or (absf(absf(q.x-22.)-22.)<2.1 and q.z>0. and q.z<16.) or (absf(q.x-22.)<5. and q.z>=15. and q.z<21.)

func solid(at:Vector3,size:Vector3):
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=size
	shape.position=at
	body.add_child(shape)

func timber(at:Vector3,size:Vector3,tint:String):
	pieces.append([Transform3D(Basis.from_scale(size),at),Color(tint)*rng.randf_range(.89,1.04)])

func deck(x,z,width,length,along_x):
	var at=Vector3(x,-.102,z)
	solid(at,Vector3(width,.204,length))
	timber(at-Vector3.UP*.035,Vector3(width,.125,length),"544235")
	var count=roundi((width if along_x else length)/.18)
	var span=(width if along_x else length)/count
	for i in count:
		var d=(i+.5-count*.5)*span
		var size=Vector3(span-.007,.075,length) if along_x else Vector3(width,.075,span-.007)
		var pos=Vector3(x,-.0375,z)+(Vector3.RIGHT if along_x else Vector3.BACK)*d
		timber(pos,size,"927b61")
	for sign_side in [-1,1]:
		var side=Vector3(0,0,length*.43) if along_x else Vector3(width*.43,0,0)
		var beam=Vector3(width,.24,.15) if along_x else Vector3(.15,.24,length)
		timber(at+side*sign_side-Vector3.UP*.19,beam,"775537")

func apron(x:float,z_start:float,z_end:float,width:float,y_end:float):
	var mid_z=(z_start+z_end)*.5
	var run=absf(z_end-z_start)
	var dy=0.-y_end
	var slope=atan2(dy,run)*(1. if z_end>z_start else -1.)
	var length=sqrt(run*run+dy*dy)
	var at=Vector3(x,(y_end)*.5-.08,mid_z)
	var basis=Basis(Vector3.RIGHT,-slope)
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=Vector3(width,.18,length+.16)
	shape.transform=Transform3D(basis,at)
	body.add_child(shape)
	var count=maxi(6,roundi(run/.22))
	var dz=(z_end-z_start)/count
	for i in count:
		var t=(i+.5)/count
		var pz=lerpf(z_start,z_end,t)
		var py=lerpf(y_end,0.,t)-.045
		pieces.append([Transform3D(basis.scaled_local(Vector3(width,.09,absf(dz)-.008)),Vector3(x,py,pz)),Color("937d63")*rng.randf_range(.90,1.03)])
	for sign_side in [-1,1]:
		var px=x+sign_side*(width*.5-.07)
		pieces.append([Transform3D(basis.scaled_local(Vector3(.12,.095,length+.1)),Vector3(px,y_end*.5+.025,mid_z)),Color("6e553b")])

func edge(a:Vector3,b:Vector3):
	var mid=(a+b)*.5
	var run=(b-a).abs()
	var bays=ceili(a.distance_to(b)/2.3)
	solid(mid+Vector3.UP*.52,run+Vector3(.096,1.04,.096))
	for i in bays+1:
		var pos=a.lerp(b,float(i)/bays)
		timber(pos+Vector3.UP*.42,Vector3(.14,1.43,.14),"8c6a4a")
		timber(pos+Vector3.UP*1.15,Vector3(.164,.041,.164),"454c47")
		if pos.z>4.5:
			var pile_len=5.8 if pos.z>9. else 3.2
			var pile_top=pos.y-.16
			timber(Vector3(pos.x,pile_top-pile_len*.5,pos.z),Vector3(.22,pile_len,.22),"604837")
			if pos.z>9.:
				timber(pos-Vector3.UP*2.49,Vector3(.227,.38,.227),"394635")
	for y in [.23,.47,.71]:
		timber(mid+Vector3.UP*y,run+Vector3(.02,.02,.02),"7d8682")
	timber(mid+Vector3.UP*1.02,run+Vector3(.14,.085,.14),"b3895d")
	timber(mid+Vector3.UP*.058,run+Vector3(.096,.116,.096),"795a3d")

func seat(x):
	for i in 4:
		timber(Vector3(x,.44,17.4+i*.128),Vector3(2.1,.067,.115),"ba824e")
	for i in 3:
		timber(Vector3(x,.59+i*.128,17.34),Vector3(2.1,.114,.065),"b58054")
	for side in [-.79,.79]:
		timber(Vector3(x+side,.45,17.31),Vector3(.07,.9,.06),"34423e")
		timber(Vector3(x+side,.21,17.76),Vector3(.07,.42,.06),"34423e")
		timber(Vector3(x+side,.385,17.55),Vector3(.07,.065,.55),"34423e")
	solid(Vector3(x,.24,17.55),Vector3(2.1,.48,.55))
	solid(Vector3(x,.68,17.34),Vector3(2.1,.42,.08))

func build():
	name="QuarryWalk"
	transform=FRAME
	rng.seed=14083
	body.collision_layer=8
	add_child(body)
	for x in [0.,44.]:
		deck(x,8.,2.4,11.6,false)
		# Tapered entry aprons close the z=0..2.2 deck gap and flush west (-0.18m) & east (+0.20m) lips to terrain.
		var y_entry=0.04 if x==0. else -0.22
		apron(x,0.,2.25,2.4,y_entry)
		var side=1. if x==0. else -1.
		edge(Vector3(x-side*1.13,0,2.4),Vector3(x-side*1.13,0,16.13))
		edge(Vector3(x+side*1.13,0,2.4),Vector3(x+side*1.13,0,13.87))
	deck(22.,15.,46.4,2.4,true)
	deck(22.,18.2,8.,4.,true)
	edge(Vector3(1.13,0,13.87),Vector3(42.87,0,13.87))
	edge(Vector3(-1.13,0,16.13),Vector3(18.07,0,16.13))
	edge(Vector3(25.93,0,16.13),Vector3(45.13,0,16.13))
	for x in [18.07,25.93]:edge(Vector3(x,0,16.13),Vector3(x,0,20.13))
	edge(Vector3(18.07,0,20.13),Vector3(25.93,0,20.13))
	seat(19.65)
	seat(24.35)
	var mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
varying vec3 local;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){
	vec3 size=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	vec3 p=VERTEX*size;
	local=(size.y>max(size.x,size.z)?p.yxz:(size.z>size.x?p.zxy:p))+float(INSTANCE_ID)*.713;
}
void fragment(){
	vec2 uv=vec2(local.x,local.y+local.z);
	float grainline=grain(uv*vec2(2.,88.)+grain(uv*3.)*1.6);
	vec3 wood=COLOR.rgb*(.84+.22*grainline+.11*grain(uv*vec2(.7,14.)));
	ALBEDO=OUTPUT_IS_SRGB?wood:pow(wood,vec3(2.2));
	ROUGHNESS=.83;
}"""
	var mesh=MultiMesh.new()
	mesh.transform_format=MultiMesh.TRANSFORM_3D
	mesh.use_colors=true
	mesh.mesh=BoxMesh.new()
	mesh.mesh.material=mat
	mesh.instance_count=pieces.size()
	for i in pieces.size():
		mesh.set_instance_transform(i,pieces[i][0])
		mesh.set_instance_color(i,pieces[i][1])
	var visual=MultiMeshInstance3D.new()
	visual.multimesh=mesh
	visual.visibility_range_end=360.
	add_child(visual)
	pieces.clear()
