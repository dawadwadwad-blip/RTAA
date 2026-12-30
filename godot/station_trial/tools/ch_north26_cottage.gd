extends RefCounted
# Frontage coordinates in metres, relative to the mapped front edge.
const IRON=Color("292d2b")
const GLASS=Color("344149")
const WHITE=Color("c9cac4")
const U=Vector3.UP
const F=Vector3.BACK
const R=Vector3.RIGHT

static func pitch(g,l,r,z,depth,h,rise,col):
	var a=Vector3(l,h,z)
	var b=a-F*depth
	var peak=(a+b)*.5+U*rise
	var across=R*(r-l)
	g.tri(a,b,peak,g.wall,g.material)
	g.tri(b+across,a+across,peak+across,g.wall,g.material)
	for end in [a,b]:
		var p=end+(end-peak).normalized()*.18
		g.quad(p-R*.14,p+across+R*.14,peak+across+R*.14,peak-R*.14,col,"roof")
		g.beam(p-R*.14,p+across+R*.14,.126,.122,g.trim)
		for edge in [-.14,r-l+.14]:g.beam(p+R*edge,peak+R*edge,.113,.11,g.trim)

static func hood(g,x,y,z,w,d,rise,col):
	var peak=Vector3(x,y+rise,z)
	for side in [-1,1]:
		var pt=Vector3(x+side*w*.5,y,z)
		g.tri(pt,peak,Vector3(x,y,z),g.wall,g.material)
		g.quad(pt,peak,peak-F*d,pt-F*d,col,"roof")
		g.beam(pt,peak,.11,.11,g.trim)
	g.block(x,y,z,w,.09,.115,g.trim)

static func shade(g,x,y,z,w,d,col,stripe=false):
	var count=int(w/.089) if stripe and g.lod<2 else 1
	for i in count:
		var x0=x-w*.5+i*w/count
		var c=WHITE if stripe and i%2 and count>1 else col
		var a=Vector3(x0,y,z)
		var b=a+F*d-U*minf(.44,d*.47)
		var dx=R*w/count
		g.quad(a,a+dx,b+dx,b,c,"trim")
		g.quad(b,b+dx,b+dx-U*.105,b-U*.105,c,"trim")
	for side in [-1,1]:
		var a=Vector3(x+side*w*.47,y-.54,z)
		g.beam(a,a+Vector3(0,.54-minf(.44,d*.47),d),.033,.033,IRON)

static func window(g,o,z):
	var x=o[0]
	var y=o[1]+o[3]*.5
	var w=o[2]
	var h=o[3]
	var style=o[5]
	var n=int(o[4])
	g.block(x,y,z+.047,w+.13,h+.13,.105,g.trim)
	g.block(x,y,z+.108,w,h,.03,GLASS,"glass")
	if g.lod<2:
		g.block(x,y,z+.141,w,.051,.046,g.trim)
		for j in range(1,n):g.block(x-w*.5+j*w/n,y,z+.14,.077,h,.065,g.trim)
		g.block(x,y-h*.5-.045,z+.084,w+.21,.074,.214,g.trim)
	if style in ["white","green","black"]:
		var c={"white":WHITE,"green":Color("29443b"),"black":IRON}[style]
		for side in [-1,1]:
			var u=x+side*(w*.5+.3)
			g.block(u,y,z+.056,.395,h+.097,.069,c)
			if not g.lod:
				for j in 12:g.block(u,y+h*(j-5.5)/13,z+.095,.32,.019,.023,c.darkened(.21))
	if style in ["shade","stripe"]:shade(g,x,y+h*.5+.14,z+.055,w+.3,.69,Color("a34b39") if style=="stripe" else Color("929b9d"),style=="stripe")

static func add(g,s):
	var c=s.cottage
	var n=int(c.number)
	var t=g.trim
	var h=g.e
	var roof=Color.html(c.roof_color).darkened(.20)
	var left=c.main[0]
	var right=c.main[1]
	var floor_y=c.entry[1]
	var x=c.entry[0]
	var steps=int(c.entry[2])
	var width=c.entry[3]
	var style=c.entry[4]
	var inset=c.porch[1] if c.has("porch") else 0.
	var z=-inset
	var porch_width=c.porch[0] if c.has("porch") else 0.
	pitch(g,left,right,0,c.depth,h,s.rise,roof)
	if c.has("wing") or c.has("screen"):
		var a=c.get("wing",c.get("screen"))
		var offset=a[2] if c.has("wing") else (a[3] if a.size()>3 else 0.)
		var depth=a[3] if c.has("wing") else a[2]
		var top=2.94 if n==1501 else h
		pitch(g,a[0],a[1],-offset,depth,top,.69 if n!=1510 else 1.,roof)
		if c.has("screen"):
			var w=a[1]-a[0]
			var mid=(a[0]+a[1])*.5
			g.block(mid,1.76,.04-offset,w-.08,2.19,.055,GLASS,"glass")
			for j in 4:g.block(a[0]+.04+(w-.08)*j/3,1.76,.091-offset,.061,2.31,.065,t)
			g.block(mid,1.12,.11-offset,w,.057,.065,t)
	if c.has("stack"):
		g.block(c.stack[0],h+s.rise*.5+.38,-c.stack[1],.48,s.rise+.76,.59,Color("784736"),"brick")
	if n==1501:
		g.block(6.72,4.6,.027,8.75,2.76,.06,g.wall)
		for j in 30:g.block(2.43+j*.294,4.6,.068,.024,2.77,.03,g.wall.darkened(.2))
		g.block(6.72,3.21,.077,8.76,.088,.075,t)
	if n==1505:
		for u in c.dormer:
			g.block(u,4.88,-2.31,1.44,1.36,1.8,t,"clapboard")
			hood(g,u,5.56,-1.33,1.64,2.58,.64,roof)
			window(g,[u,4.28,.68,.96,1,""],-1.39)
		for j in 10:
			var v=Vector3(4.62,2.11,.09)
			var ang=j*PI/5.
			var p=v+Vector3(sin(ang),cos(ang),0)*(.31 if j%2 else .71)
			var q=v+Vector3(sin(ang+PI/5),cos(ang+PI/5),0)*(.71 if j%2 else .31)
			g.tri(v+F*.09,p,q,Color("364647") if j%2 else Color("506164"))
	for o in c.windows:
		window(g,o,z if o[0]<porch_width else (-1.42 if n==1500 else 0.))
	g.block(x,floor_y+1.04,z+.057,1.12,2.18,.13,t)
	g.block(x,floor_y+1.027,z+.136,.939,2.052,.054,g.door)
	if g.lod<2:g.block(x+.36,floor_y+.97,z+.19,.052,.136,.058,IRON)
	if n in [1502,1506,1510]:g.block(x+(-.81 if n==1506 else .78),floor_y+1.22,.097,.36,.24,.146,IRON)
	if n==1510:g.trim=Color("274239")
	if style=="peak":hood(g,x,h-.112,.99,2.03,2.52,.52,roof)
	if style=="shade":shade(g,x,floor_y+2.34,.08,2.06,1.07,Color("818b8f"))
	if style=="frame":
		g.block(x,floor_y+2.24,.139,1.59,.183,.313,t)
		for side in [-1,1]:g.block(x+side*.65,1.63,.139,.168,2.18,.241,t)
	if n in [1500,1501,1504,1509,1510]:
		g.block(x,floor_y+1.50,z+.17,.693,.72,.04,GLASS,"glass")
		g.block(x,floor_y+1.50,z+.203,.699,.042,.031,t)
		g.block(x,floor_y+1.50,z+.203,.042,.72,.031,t)
	var landing=.97 if n!=1506 else 1.21
	var rail=WHITE if n in [1500,1504,1506,1508,1510] else IRON
	if inset:
		landing=.135
		g.block(porch_width*.5,(floor_y-.48)*.5,-inset*.5,porch_width,floor_y+.48,inset+.13,Color("785044") if n==1500 else Color("89837a"))
		shade(g,porch_width*.5,h+.13,z,porch_width+.12,inset+.38,Color.html(c.porch[2]),n==1500)
		for u in [.13,porch_width*.32,porch_width*.64,porch_width-.13]:
			g.block(u,(floor_y+h-.31)*.5,.025,.086,h-floor_y-.31,.085,rail)
		if n==1500:
			g.block(2.78,floor_y+.86,.045,5.56,.056,.066,rail)
			if g.lod<2:
				for j in 36:g.block(.08+j*.154,floor_y+.42,.044,.028,.84,.028,rail)
	else:g.block(x,(floor_y-.38)*.5,landing*.5,width,floor_y+.38,landing,Color("86827b"))
	for j in steps:
		var y=lerpf(floor_y,s.grade,float(j)/steps)
		g.block(x,(y-.37)*.5,landing+.142+j*.284,width,y+.37,.285,Color("817e73"))
		g.block(x,y-.025,landing+.155+j*.284,width+.024,.055,.312,Color("a29e92"))
	if n==1506:
		for side in [-1,1]:
			var u=x+side*width*.5
			g.block(u,.79,.6,.13,1.97,1.2,WHITE)
			g.beam(Vector3(u,1.7,1.2),Vector3(u,.64,2.88),.158,.22,WHITE)
	if n in [1505,1511]:return
	for side in [-1,1]:
		var u=x+side*(width*.5-.04)
		var a=Vector3(u,floor_y+.81,landing)
		var b=Vector3(u,s.grade+.92,landing+(steps-1)*.284)
		var w=.097 if n==1506 else .044
		for v in [a,b]:g.beam(v,v-U*.85,w,w,rail)
		g.beam(a,b,w,w,rail)
		g.beam(a,Vector3(u,a.y,z),w,w,rail)
