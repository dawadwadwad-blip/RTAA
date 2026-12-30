extends RefCounted
## Details from the two owner-supplied front views. All coordinates in facade space.
const U=Vector3.UP
const R=Vector3.RIGHT
const F=Vector3.BACK
const INK=Color("22252a")
const WHITE=Color("e9e4d7")

static func add(g,s):
	match s.pair_detail:
		"vestibule":vestibule(g,s.openings[0])
		"porch_wing":
			var w=g.span
			g.block(w*.5,g.e-.12,.102,w,.21,.23,g.trim)
			g.block(w*.5,g.e,.15,w,.095,.35,WHITE)
			g.block(w*.5,3.84,1.09,w,.16,2.3,Color("81978a"),"roof")
			if g.lod<2:
				g.block(w*.5,1.52,2.04,w-.29,.08,.09,WHITE)
				g.block(w*.5,.68,2.04,w-.29,.06,.07,WHITE)
				for n in 25:g.block(.24+n*(w-.48)/24,1.1,2.04,.042,.84,.042,WHITE)
			fence(g,.04,w-.03,2.57,1.04)
		"pediment":pediment(g,s)
		"gable":
			for j in [-1,1]:
				var end=Vector3(g.span*.5+j*2.83,g.e,.29)
				g.beam(end,Vector3(g.span*.5,g.e+2.21,.29),.32,.19,WHITE)
				g.block(end.x-j*.32,g.e,.28,.77,.21,.49,WHITE)
				if g.lod==0:
					for i in 16:
						var v=end.lerp(Vector3(g.span*.5,g.e+2.21,.29),(i+.5)/16)
						g.block(v.x,v.y-.139,.27,.092,.096,.198,g.trim)

static func vestibule(g,o):
	var x=g.span*o[0]
	var r=o[2]*.5
	var y=o[1]
	var h=y+o[3]-r
	var z=.69
	var center=Vector3(x,h,0)
	var stone=Color("c1a17a")
	var count=20 if g.lod==0 else 12
	var shade=g.wall.darkened(.39)
	# The blind opening cuts the panel. Fill only the spandrels above the arch.
	for j in count:
		var a=PI*j/count
		var b=PI*(j+1)/count
		var va=R*cos(a)+U*sin(a)
		var vb=R*cos(b)+U*sin(b)
		var p=center+va*r
		var q=center+vb*r
		g.quad(p,q,Vector3(q.x,h+r,0),Vector3(p.x,h+r,0),g.wall,"brick")
		g.quad(p,p-F*z,q-F*z,q,shade,"brick")
		g.quad(p+F*.026,q+F*.026,q+vb*.2+F*.026,p+va*.2+F*.026,g.wall.lightened(.045 if j%2 else .012),"brick")
		if g.lod==0:g.beam(p+F*.036,p+va*.2+F*.036,.012,.012,shade)
	g.quad(center+Vector3(-.087,r-.02,.06),center+Vector3(.087,r-.02,.06),center+Vector3(.15,r+.32,.06),center+Vector3(-.15,r+.32,.06),stone)
	g.block(x,y-.04,-z*.5,2*r,.09,z,stone)
	g.block(x,(y+h+r)*.5,-z,2*r,h+r-y,.06,shade)
	g.block(x,y+1.19,-z+.045,1.07,2.38,.069,INK)
	g.block(x,y+1.68,-z+.09,.84,1.07,.025,Color("617077"),"glass")
	g.block(x,y+2.61,-z+.05,1.68,.46,.06,Color("303c41"),"glass")
	g.block(x,y+2.38,-z+.106,1.8,.097,.12,WHITE)
	for sign_x in [-1,1]:
		g.block(x+sign_x*(r+.008),(y+h)*.5,-z*.5,.027,h-y,z,shade,"brick")
		g.block(x+sign_x*(r+.127),h,.035,.256,.212,.144,stone)
		g.block(x+sign_x*.724,y+1.18,-z+.05,.322,2.35,.09,g.trim)
		g.block(x+sign_x*.724,y+1.54,-z+.112,.238,1.33,.03,Color("44535a"),"glass")
		g.block(x+sign_x*.556,y+1.19,-z+.115,.086,2.38,.148,WHITE)
		if g.lod==0:
			g.block(x+sign_x*1.215,h-.49,.109,.123,.31,.189,INK)
			g.block(x+sign_x*1.215,h-.49,.212,.086,.2,.044,stone)
	g.block(x,g.e-.1,.095,g.span,.2,.22,g.trim)
	g.block(x,g.e,.15,g.span,.084,.35,WHITE)

static func fence(g,l,r,z,h):
	if g.lod==2:return
	var n=ceili((r-l)/.134)
	for yy in [.13,h-.32]:g.block((l+r)*.5,yy,z-.043,r-l,.063,.068,g.trim)
	for i in n:
		var x=lerpf(l,r,(i+.5)/n)
		g.block(x,h*.5-.119,z,.101,h-.064,.041,WHITE)
		if g.lod==0:
			var p=Vector3(x,h-.15,z+.021)
			g.tri(p-R*.051,p+R*.051,p+U*.068,WHITE)

static func pediment(g,s):
	var w=g.span
	var e=g.e
	var cream=g.trim
	var p=s.porch
	# A raised central step with a continuous projecting moulding.
	g.block(w*.5,e+.192,0,w,.39,.25,cream)
	var apex=Vector3(w*.5,e+.86,.153)
	var a=Vector3(w*.19,e+.168,.153)
	var b=Vector3(w*.81,e+.168,.153)
	g.tri(a,b,apex,cream)
	var line=[Vector3(0,a.y,a.z),a,apex,b,Vector3(w,a.y,a.z)]
	for j in 4:
		g.beam(line[j],line[j+1],.34,.18,cream)
		g.beam(line[j]+U*.119,line[j+1]+U*.119,.42,.093,WHITE)
		g.beam(line[j]-U*.131,line[j+1]-U*.131,.22,.074,cream)
	for u in [.5,.813]:
		var x=w*u
		for j in [-1,1]:
			g.block(x+j*.52,4.03,.063,.045,.434,.089,cream)
			g.block(x,4.03+j*.207,.063,1.08,.045,.089,cream)
	for j in [-1,1]:
		var x=p.x*w+j*(p.w*.5-.14)
		g.block(x,p.y+.19,p.d-.14,.39,.48,.41,g.wall,"brick")
		g.block(x,p.y+.45,p.d-.14,.45,.105,.46,cream)
	fence(g,.015,.488,3.12,1.09)
	fence(g,.59,1.785,3.09,1.04)
	fence(g,1.885,w-.04,3.12,1.09)
	for post in [.54,1.83]:
		g.block(post,.48,3.12,.123,1.24,.134,cream)
		g.block(post,1.1,3.12,.165,.076,.165,WHITE)
	if g.lod==2:return
	var pole=Vector3(.315,p.y+2.91,p.d-.03)
	var tip=pole+Vector3(-.24,.75,1.21)
	g.beam(pole,tip,.034,.034,WHITE)
	var blue=Color("293659")
	var red=Color("a43237")
	for i in 13:
		var p1=tip.lerp(pole,i*.062)
		var p2=tip.lerp(pole,(i+1)*.062)
		for j in 6:
			var d1=Vector3(.095*sin(j*1.45),-.21*j,.066*j)
			var d2=Vector3(.095*sin((j+1)*1.45),-.21*(j+1),.066*(j+1))
			var color=blue if i<7 and j<3 else (red if i%2==0 else WHITE)
			g.quad(p1+d1,p2+d1,p2+d2,p1+d2,color)
			g.quad(p1+d2,p2+d2,p2+d1,p1+d1,color)

# Join the forward gable to the hipped left wing without collapsing that wing
# onto the centreline of the much narrower front edge.
static func hip(g,poly):
	var a=[]
	for pt in poly:a.append(Vector3(pt.x,g.e,-pt.y))
	var m=Vector3(g.span*.5,g.e+2.21,0)
	var ridge=m-F*4.6
	var valley=Vector3(-.58,g.e+1.78,-5.61)
	var end=Vector3(-4.31,g.e+1.78,-5.83)
	var c=Color.html(g.spec.roof_tint)
	var planes=[[a[0],m,ridge],[a[0],ridge,a[7]],[m,a[1],ridge],[a[1],a[2],ridge],[a[2],a[3],ridge],[a[3],valley,ridge],[a[3],a[4],valley],[a[4],end,valley],[a[4],a[5],end],[a[5],a[6],end],[a[6],valley,end],[a[6],a[7],valley],[a[7],ridge,valley]]
	for t in planes:
		if (t[1]-t[0]).cross(t[2]-t[0]).y<0:t.reverse()
		g.tri(t[0],t[1],t[2],c,"roof")
	for pair in [[a[5],end],[a[6],end],[end,valley],[valley,ridge],[ridge,a[7]],[ridge,m],[a[4],valley]]:
		g.beam(pair[0],pair[1],.075,.082,c.lightened(.16))
	if g.lod==0:
		for i in 9:
			var t=(i+.5)/9.
			g.beam(a[5].lerp(a[4],t),end.lerp(valley,t),.038,.043,c.lightened(.18))
