extends RefCounted
# Each animal is one shared vertex-painted mesh, nose along local +Z.
var st: SurfaceTool
var mat: ShaderMaterial

const TAU_STEP=TAU/10.
const EYE="101b22"

func start(kind:int):
	st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	mat=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""
shader_type spatial;
render_mode cull_disabled, unshaded;
uniform int species;
uniform float clock;
varying vec3 pigment;
void vertex(){
	vec3 c=VERTEX;
	float t=clock;
	if(species==1){
		float tail=1.-smoothstep(-.40,.13,c.z);
		VERTEX.x+=sin(t*10.5+c.z*9.+INSTANCE_CUSTOM.x*6.28)*.128*tail;
	}else if(species==2){
		VERTEX.x+=sin(5.*t+5.*c.z)*.16*(1.-smoothstep(-.9,.13,c.z));
	}else if(species==3 && abs(c.x)>.10){
		float a=sin(4.8*t+abs(c.x)*1.1)*.58;
		VERTEX.y+=abs(c.x)*sin(a);
		VERTEX.x*=cos(a);
	}
	vec3 n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
	pigment=COLOR.rgb*(.63+.32*dot(n,normalize(vec3(.3,.91,.42)))+.10*n.y);
}
void fragment(){
	ALBEDO=pigment;
}
"""
	mat.set_shader_parameter("species",kind)
	st.set_material(mat)

func point(p:Vector3,n:Vector3,c:Color):
	st.set_color(c)
	st.set_normal(n)
	st.add_vertex(p)

func leaf(a:Vector3,b:Vector3,c:Vector3,shade:String):
	var n=(b-a).cross(c-a).normalized()
	if n.y<0:n=-n
	for p in [a,b,c]:point(p,n,Color(shade))

func oval(pos:Vector3,size:Vector3,col:String,tilt:=0.,steps:=8):
	var rot=Basis(Vector3.RIGHT,tilt)
	var c=Color(col)
	var rows=5
	for i in rows:
		for j in steps:
			for k in [0,1,2,2,1,3]:
				var lat=PI*((i+float(k>>1))/rows-.5)
				var lon=TAU*(j+k%2)/steps
				var v=Vector3(cos(lat)*cos(lon),sin(lat),cos(lat)*sin(lon))
				point(pos+rot*(v*size),rot*(v/size).normalized(),c)

func fish(gold:bool):
	start(1)
	var back="ed9c39" if gold else "93ba52"
	var fin="ffc757" if gold else "ee8838"
	oval(Vector3.ZERO,Vector3(.078,.117,.30),back)
	oval(Vector3(0,-.043,.027),Vector3(.079,.08,.266),"ffe6a3" if gold else "b6e1c3")
	oval(Vector3(0,.027,-.19),Vector3(.047,.062,.16),back)
	for j in 4:
		oval(Vector3(0,.106-.007*abs(j-1),.125-.079*j),Vector3(.039,.013,.018),"aa5526" if gold else "416436",0,5)
	leaf(Vector3(0,0,-.25),Vector3(0,.138,-.462),Vector3(0,.011,-.391),fin)
	leaf(Vector3(0,0,-.25),Vector3(0,.011,-.391),Vector3(0,-.115,-.45),fin)
	leaf(Vector3(0,.08,.09),Vector3(0,.177,-.06),Vector3(0,.068,-.23),fin)
	for s in [-1,1]:
		leaf(Vector3(.063*s,0,.1),Vector3(.154*s,-.042,-.056),Vector3(.058*s,-.035,-.038),fin)
		oval(Vector3(.055*s,.023,.206),Vector3(.012,.019,.019),EYE,0,5)
		for i in 4:oval(Vector3(.077*s,.017,.087-i*.057),Vector3(.004,.024,.009),"fdd977" if gold else "72c9ba",0,4)
	return st.commit()

func otter():
	start(2)
	oval(Vector3(0,-.036,-.093),Vector3(.183,.168,.499),"69432c",-.05,12)
	oval(Vector3(0,.018,.24),Vector3(.139,.152,.24),"845234",-.35)
	oval(Vector3(0,.135,.405),Vector3(.173,.154,.18),"895538",0.,14)
	oval(Vector3(0,.073,.51),Vector3(.149,.098,.107),"e2b781")
	for s in [-1,1]:
		oval(Vector3(.14*s,.225,.338),Vector3(.047,.049,.025),"553323")
		oval(Vector3(.087*s,.188,.547),Vector3(.023,.024,.022),EYE)
		oval(Vector3(.09*s,.198,.566),Vector3(.006,.006,.005),"ffffff",0,5)
		oval(Vector3(.049*s,.127,.563),Vector3(.071,.056,.07),"ecd1a1")
		oval(Vector3(.134*s,-.11,-.43),Vector3(.062,.042,.17),"533626")
		for k in 3:
			var p=Vector3(.071*s,.131-k*.016,.619)
			leaf(p,p+Vector3(.003,.005,0),p+Vector3(.144*s,.036-k*.027,-.055),"fbead0")
	oval(Vector3(0,.154,.628),Vector3(.047,.029,.027),"281e1b")
	oval(Vector3(0,-.09,-.61),Vector3(.082,.076,.305),"624027",-.16)
	oval(Vector3(0,-.125,-.88),Vector3(.04,.04,.165),"533321")
	return st.commit()

func egret(flying:bool):
	start(3 if flying else 4)
	oval(Vector3.ZERO,Vector3(.126,.152,.35),"f6f4df")
	oval(Vector3(0,.025,-.105),Vector3(.116,.097,.351),"cedcd9")
	if flying:
		oval(Vector3(0,.064,.252),Vector3(.09,.103,.206),"eeeedd")
	else:
		oval(Vector3(0,.218,.214),Vector3(.066,.288,.072),"fff9e9",.28)
		oval(Vector3(0,.481,.236),Vector3(.053,.148,.06),"fff9eb",-.9)
	var h=Vector3(0,.13,.39) if flying else Vector3(0,.567,.36)
	oval(h,Vector3(.075,.078,.131),"fffaea")
	leaf(h+Vector3(0,.024,.095),h+Vector3(0,-.035,.084),h+Vector3(0,-.025,.391),"e89527")
	for s in [-1,1]:
		leaf(h+Vector3(.043*s,0,.088),h+Vector3(0,.024,.095),h+Vector3(0,-.025,.391),"ffc349")
		oval(h+Vector3(.065*s,.017,.052),Vector3(.012,.014,.014),EYE)
		if flying:
			oval(Vector3(.046*s,-.038,-.429),Vector3(.013,.012,.414),"3c3831")
			for j in 12:
				var a=j/12.
				var b=(j+1)/12.
				var l=Vector3(s*(.068+a*.947),.05+.16*sin(PI*a),.183-.273*a*a)
				var r=Vector3(s*(.068+b*.947),.05+.16*sin(PI*b),.183-.273*b*b)
				var q=l-Vector3(0,.065,.48-.195*a)
				var t=r-Vector3(0,.065,.48-.195*b)
				leaf(l,r,q,"fffdf0")
				leaf(q,r,t,"e2e8df")
				leaf(q,t,q+Vector3(.109*s,-.018,-.12),"f5f6ed")
		else:
			oval(Vector3(.057*s,-.343,-.027),Vector3(.014,.351,.016),"483e31",.09)
			oval(Vector3(.094*s,.028,-.102),Vector3(.056,.125,.276),"fffef5",-.12)
	return st.commit()



