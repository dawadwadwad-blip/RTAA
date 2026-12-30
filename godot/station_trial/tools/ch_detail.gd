extends RefCounted
## Authored porch and projection dimensions in the owning wall's local frame.
const UP = Vector3.UP
const OUT = Vector3.BACK
const IRON = Color("373832")
const STONE = Color("907e70")

static func _rail(g, a, b, col, crossed=false):
	var run = a.distance_to(b)
	if run < .1: return
	for level in [.16,.88]:
		g.beam(a+UP*level,b+UP*level,.065,.061,col)
	if crossed and g.lod==0:
		var cells=maxi(1,roundi(run/.29))
		for i in cells:
			var left=a.lerp(b,float(i)/cells)
			var right=a.lerp(b,float(i+1)/cells)
			g.beam(left+UP*.16,right+UP*.88,.034,.037,col)
			g.beam(left+UP*.88,right+UP*.16,.034,.037,col)
		return
	var count = maxi(1,int(run/.146))
	if g.lod==0:
		for i in range(1,count):
			var point = a.lerp(b,float(i)/count)
			g.block(point.x,point.y+.52,point.z,.037,.72,.037,col)

static func _post(g,p,x,z,y):
	var style=p.style
	var col=IRON if style=="iron" else g.trim
	var size=.084 if style=="iron" else (.235 if style=="round" else .168)
	if style in ["round","turned"] and g.lod==0:
		var levels=[[0.,1.],[.8,.96],[1.,.86]]
		if style=="turned":
			levels=[[0.,1.],[.29,1.],[.32,.66],[.36,1.04],[.43,.72],[.73,.64],[.77,1.05],[.81,.66],[.85,1.],[1.,1.]]
		for i in 8:
			var a=Vector3(cos(i*PI*.25),0,sin(i*PI*.25))*size*.56
			var b=Vector3(cos((i+1)*PI*.25),0,sin((i+1)*PI*.25))*size*.56
			for j in range(1,levels.size()):
				var low=levels[j-1]
				var high=levels[j]
				var u=Vector3(x,y+low[0]*p.h,z)
				var v=Vector3(x,y+high[0]*p.h,z)
				g.quad(u+b*low[1],u+a*low[1],v+a*high[1],v+b*high[1],col)
	else:
		g.block(x,y+p.h*.5,z,size,p.h,size,col)
	if g.lod==2:return
	for off in [.085,p.h-.085]:
		g.block(x,y+off,z,size*1.47,.17,size*1.47,col)
	if style=="turned" and g.lod==0:
		for s in [-1,1]:
			if abs(x+s*.37-p.x*g.span)<p.w*.5:
				g.beam(Vector3(x,y+p.h-.55,z),Vector3(x+s*.37,y+p.h-.11,z),.079,.073,col)

static func porch(g,p,ops):
	var x=p.x*g.span
	var l=x-p.w*.5+.14
	var r=x+p.w*.5-.14
	var z=p.d-.14
	var cx=x
	var sw=minf(p.w-.28,1.5)
	sw=minf(p.w-.28,p.get("stair_width",sw))
	var steps=int(p.steps)
	var tread=Color.html(p.get("tread_color","#907e70"))
	var fascia=IRON if p.style=="iron" else g.trim
	var col=IRON if p.style in ["iron","steps_only"] else g.trim
	if p.style=="steps_only":
		sw=p.w-.28
	else:
		for o in ops:
			if o[4]=="door" and abs(o[0]*g.span-x)<p.w*.5:
				cx=clampf(o[0]*g.span,l+sw*.5,r-sw*.5)
				break
	cx=p.get("stair_center",cx)
	if p.get("sidelights",false) and not g.lod:
		for sign_x in [-1,1]:
			var u=cx+sign_x*.79
			g.block(u,p.y+1.34,.067,.318,2.69,.128,g.trim)
			g.block(u,p.y+1.49,.141,.21,2.23,.043,Color("354043"))
			for j in 4:g.block(u,p.y+.8+.46*j,.169,.24,.032,.043,g.trim)
	var ground=p.get("grade",0.)
	var base=minf(ground-.64,-2.25 if g.spec.has("franklin_detail") else -.66)
	if p.get("pier_base",false):
		# Leave the deck open between the authored brick supports.
		g.block(x,p.y-.175,p.d-.038,p.w-.012,.22,.13,g.trim)
	else:
		g.block(x,(p.y+base)*.5,p.d*.5,p.w-.11,p.y-base,p.d-.07,g.wall.darkened(.24))
	g.block(x,p.y-.089,p.d*.5,p.w,.178,p.d+.03,tread)
	if p.get("lattice",false) and g.lod==0:
		var width=p.w-.22
		var h=p.y-.23-ground
		g.block(x,h*.5+ground,p.d+.005,width,h,.022,IRON)
		for s in [-1,1]:
			for i in int((width+h)/.21):
				var k=i*.21-h
				var a=maxf(0.,-k)
				var b=minf(h,width-k)
				if b>a:
					g.beam(Vector3(x+s*(k+a-width*.5),a+ground,p.d+.047),Vector3(x+s*(k+b-width*.5),b+ground,p.d+.047),.033,.052,g.trim)
	if p.get("cross_rail",false) and not g.lod:
		for i in int(p.w/.15):
			g.block(l+i*.15,p.y+p.h-.22,p.d+.09,.064,.11,.08,g.trim)
	var stairs=[cx]
	if p.get("two_entries",false):stairs.append(2*x-cx)
	for center in stairs:
		if steps<=0:continue
		for i in steps:
			var h=ground+(p.y-ground)*(1.-float(i)/steps)
			g.block(center,(h+base)*.5,p.d+.137+i*.274,sw,h-base,.276,tread)
			if not g.lod:g.block(center,h-.023,p.d+.15+i*.274,sw+.044,.048,.3,tread.lightened(.12))
		if p.get("step_rail",p.rail) and g.lod<2:
			for s in [-1,1]:
				var a=Vector3(center+s*(sw*.5-.039),p.y,p.d)
				var b=Vector3(a.x,ground+(p.y-ground)/steps,p.d+(steps-.6)*.274)
				_rail(g,a,b,col)
				for u in [a,b]:
					g.block(u.x,u.y+.41,u.z,.087,1.,.087,col)
	for j in (2 if p.get("double",false) else 1):
		var y=p.y+j*p.h
		if j:g.block(x,y-.08,p.d*.5,p.w,.16,p.d,g.trim)
		if p.rail and g.lod<2:
			for xx in [l,r]:
				_rail(g,Vector3(xx,y,.02),Vector3(xx,y,z),col)
			if j:_rail(g,Vector3(l,y,z),Vector3(r,y,z),col)
			else:
				var cursor=l
				for center in stairs:
					_rail(g,Vector3(cursor,y,z),Vector3(center-sw*.5,y,z),col,p.get("cross_rail",false))
					cursor=center+sw*.5
				_rail(g,Vector3(cursor,y,z),Vector3(r,y,z),col,p.get("cross_rail",false))
		if p.style=="steps_only":return
		for i in int(p.posts):
			var u=lerpf(l,r,i/float(maxi(1,p.posts-1)))
			if p.has("post_x"):u=p.post_x[i]
			var post_z=z
			if p.style=="round" and p.posts==4:
				u=[l,l,r,r][i]
				if i in [1,2]:post_z=.155
			elif not p.has("post_x") and i>0 and i<p.posts-1 and abs(u-cx)<sw*.47:
				u=cx+(-1 if u<cx else 1)*sw*.5
			_post(g,p,u,post_z,y)
		if p.style=="turned" and g.lod==0 and p.get("frieze",false):
			g.block(x,y+p.h-.35,z,p.w,.064,.087,col)
			for i in int(p.w/.148):
				g.block(x-p.w*.5+.075+i*.148,y+p.h-.19,z,.039,.31,.042,col)
	var h=p.y+p.h*(2 if p.get("double",false) else 1)
	var left=x-p.w*.5-.135
	var right=x+p.w*.5+.135
	var near=p.d+.17
	g.block(x,h-.087,p.d*.5,p.w+.26,.207,p.d+.27,fascia)
	if p.style=="round":
		g.block(x,h-.318,p.d*.5,p.w+.124,.34,p.d+.125,g.trim)
		g.block(x,h-.458,p.d*.5,p.w+.2,.068,p.d+.18,g.trim)
		for i in 6:
			g.block(x+p.w*(i/5.-.5),h-.29,p.d+.126,.085,.32,.195,g.trim)
		for s in [-1,1]:
			for i in 4:
				g.block(x+s*(p.w*.5+.085),h-.29,p.d*i/4.,.185,.32,.092,g.trim)
	if p.get("upper_rail",false):
		_rail(g,Vector3(l,h+.04,z),Vector3(r,h+.04,z),col)
		for u in [l,r]:_rail(g,Vector3(u,h+.04,.045),Vector3(u,h+.04,z),col)
	var peak=Vector3(x,h+p.pitch+.036,0)
	var a=Vector3(left,h+.03,near)
	var b=Vector3(right,h+.03,near)
	var c=Vector3(right,h+.03,0)
	var d=Vector3(left,h+.03,0)
	var u=peak-Vector3.RIGHT*maxf(0,p.w*.5-.59)
	var v=peak+Vector3.RIGHT*maxf(0,p.w*.5-.59)
	var color=Color.html(p.get("roof_color","#4a5252"))
	g.quad(a,b,v,u,color)
	g.quad(d,a,u,d,color)
	g.quad(b,c,v,b,color)
	g.beam(a,b,.15,.081,fascia)

static func bay(g,p):
	var x=p.x*g.span
	var base=p.get("base",0.)
	var top=p.h
	var outer=p.w*.5
	var inner=outer*.46
	var save=g.xf
	var span=g.span
	var pts=[Vector3(x-outer,0,0),Vector3(x-inner,0,p.d),Vector3(x+inner,0,p.d),Vector3(x+outer,0,0)]
	for j in 3:
		var a=pts[j]
		var b=pts[j+1]
		var axis=(b-a).normalized()
		g.xf=save*Transform3D(Basis(axis,UP,axis.cross(UP)),a)
		g.span=a.distance_to(b)
		var w=g.span
		var low=base
		for o in p.openings:
			var width=minf(w-.238,o[1])
			g.block(w*.5,(o[0]+low)*.5,-.045,w,o[0]-low,.09,g.wall)
			for s in [-1,1]:
				g.block(w*.5+s*(w+width)*.25,o[0]+o[2]*.5,-.045,(w-width)*.5,o[2],.09,g.wall if p.get("masonry",false) else g.trim)
			g.opening([.5,o[0],width,o[2],"window"])
			low=o[0]+o[2]
		g.block(w*.5,(top+low)*.5,-.045,w,top-low,.09,g.wall)
		for h in [base+.1,top-.1]:
			g.block(w*.5,h,.034,w+.089,.19,.166,g.trim)
	g.xf=save
	g.span=span
	for h in [base,top]:
		g.quad(pts[0]+UP*h,pts[1]+UP*h,pts[2]+UP*h,pts[3]+UP*h,g.trim)

static func dormer(g):
	g.block(0,.72,-1.12,1.37,1.44,2.25,g.trim)
	g.block(0,.72,.019,1.08,1.22,.032,Color("48535e"))
	if g.lod<2:
		for j in [-1,0,1]:
			g.block(j*.27,.72,.053,.035,1.2,.04,g.trim)
			g.block(0,.72+j*.312,.05,1.05,.038,.043,g.trim)
	var ridge=Vector3(0,1.96,.126)
	var a=Vector3(-.779,1.44,.126)
	var b=Vector3(.779,1.44,.126)
	g.quad(a,b,ridge,a,g.trim)
	for p in [a,b]:
		g.quad(p,ridge,ridge-OUT*2.57,p-OUT*2.57,Color("494e50"))
		g.beam(p,ridge,.13,.1,g.trim)
static func extras(g,face):
	if face.get("grace_gallery",false):_gallery(g)
	if face.get("school_entry",false):_school_entry(g)
	if face.get("school_base",false):
		for o in face.openings:
			if o[1]<1:
				var x=o[0]*g.span
				for sign_x in [-1,1]:
					g.block(x+.994*sign_x,1.04,.042,.53,1.97,.081,Color("b7ae9c"))
		g.block(g.span*.5,.02,.066,g.span,.88,.14,Color("bbb3a0"))
		var cursor=0.
		for o in face.openings:
			if o[1]>1:continue
			var u=o[0]*g.span
			g.block((cursor+u-.72)*.5,1.04,.028,u-.72-cursor,1.97,.05,Color("b7ae9c"))
			cursor=u+.72
		g.block((g.span+cursor)*.5,1.04,.028,g.span-cursor,1.97,.05,Color("b7ae9c"))
	if g.spec.get("picket",false) and not g.lod:
		for i in int(g.span/.12):
			var u=.06+i*.12
			if absf(u-g.span*.75)<.64:continue
			g.block(u,.32,2.15,.086,1.32,.065,g.trim)
			g.block(u,1.,2.15,.045,.055,.05,g.trim)
			for y in [.14,.76]:g.block(u,y,2.09,.121,.07,.06,g.trim)
	# Above the eave the stepped parapet has no panel cutout.
	if face.has("attic_sash"):
		var a=face.attic_sash
		var x=g.span*a[0]
		var y=g.e+a[1]
		g.block(x,y,.038,a[2],a[3],.056,Color("34454a"),"glass")
		for sign_x in [-1,1]:
			g.block(x+sign_x*a[2]*.5,y,.09,.088,a[3],.09,g.trim)
			g.block(x,y+sign_x*a[3]*.5,.1,a[2]+.25,.126,.18,g.trim)
		g.block(x,y,.1,a[2],.068,.074,g.trim)
		g.block(x,y,.092,.04,a[3],.052,g.trim)
	if face.has("hood"):
		var p=face.hood
		var x=p.x*g.span
		var col=Color.html(p.color)
		for i in 10:
			var a=Vector3(x-p.w*.5+i*p.w*.1,p.y,0)
			var b=a+Vector3.RIGHT*p.w*.1
			var v=Vector3(0,-.47,p.d)
			g.quad(a,a+v,b+v,b,col.lightened(.037*(i%2)))
			g.block(a.x+p.w*.05,a.y-.513,p.d,p.w*.1,.121,.032,col)
		g.block(g.span*.5,p.y+.22,.093,g.span,.146,.196,g.trim)
		g.block(g.span*.5,p.y+.34,.094,g.span,.069,.199,Color("a5504b"))
	if face.has("blind"):
		var p=face.blind
		var x=p.x*g.span
		g.block(x,p.y+p.h*.5,-.09,p.w,p.h,.02,g.wall.darkened(.11),"brick")
		for s in [-1,1]:
			g.block(x+s*p.w*.5,p.y+p.h*.5,0,.11,p.h,.25,g.wall.darkened(.18),"brick")
		for i in 16:
			var a=i*PI/16.
			var b=(i+1)*PI/16.
			var center=Vector3(x,p.y+p.h,0)
			var u=Vector3(cos(a),sin(a),0)*p.w*.5
			var v=Vector3(cos(b),sin(b),0)*p.w*.5
			g.quad(center+u,center+v,center,center,g.wall.darkened(.12),"brick")
			g.beam(center+u,center+v,.23,.12,g.wall.darkened(.15))
	if face.has("belt"):
		var p=face.belt
		g.block(g.span*.5,p.y,.049,g.span,p.h,.13,Color.html(p.color))
		if p.get("panels",false):
			for j in 4:
				var x=g.span*(j+.5)/4.
				g.block(x,p.y,.117,g.span*.204,p.h*.68,.047,IRON)
				g.block(x,p.y,.145,g.span*.187,p.h*.49,.029,Color("6c7881"))
				if g.lod==0:
					for k in range(-3,4):g.block(x+k*g.span*.022,p.y,.176,.044,p.h*.46,.052,Color.html(p.color))
	if face.has("double_leaf"):
		for o in face.openings:
			if o[4]!="door":continue
			var x=o[0]*g.span
			var y=o[1]+o[3]*.52
			var w=o[2]*.85
			var h=o[3]*.79
			g.block(x,y,-.173,w,h,.05,Color("3c4649"))
			for i in range(-2,3):
				g.block(x+i*w*.25,y,-.102,.063,h,.078,g.trim)
			for i in range(-2,3):
				g.block(x,y+i*h*.25,-.091,w,.043,.078,g.trim)

static func _gallery(g):
	var x=g.span*.5
	var y=3.42
	var d=1.74
	var rail=Color("464a44")
	g.block(x,y-.14,d*.5,4.06,.28,d,g.trim)
	for sign_x in [-1,1]:
		var u=x+sign_x*1.87
		g.block(u,1.04,1.56,.29,4.27,.29,g.trim)
		g.block(u,4.79,1.56,.23,2.77,.23,g.trim)
		for v in [y+.07,6.12]:g.block(u,v,1.56,.36,.16,.36,g.trim)
		g.beam(Vector3(u,2.38,1.56),Vector3(u-sign_x*.75,3.22,1.56),.13,.18,g.trim)
		for j in [-1,1]:g.block(x+sign_x*g.span*.332+j*.76,4.93,.05,.41,2.02,.095,rail)
	_rail(g,Vector3(x-1.85,y,1.56),Vector3(x+1.85,y,1.56),rail)
	_rail(g,Vector3(x+1.85,y,.05),Vector3(x+1.85,y,1.56),rail)
	g.block(x,6.23,.9,4.27,.24,1.91,g.trim)
	for j in [-1,1]:
		var a=Vector3(x+j*2.16,6.34,1.91)
		var b=Vector3(x,6.87,1.91)
		g.tri(a,b,Vector3(x,6.34,1.91),g.trim)
		g.quad(a,b,b-OUT*1.95,a-OUT*1.95,Color("7e908e"),"roof")
		g.beam(a,b,.14,.12,g.trim)
	for i in 20:
		var h=y-i*.201
		var u=x-2.126-i*.216
		g.block(u,h-.106,.83,.225,.214,1.36,g.trim)
		if i>=14:g.block(u,(h-1.7)*.5,.83,.217,h+1.28,1.29,g.trim.darkened(.19))
	for z in [.19,1.47]:
		var a=Vector3(x-2.03,y,z)
		var b=Vector3(x-6.34,-.53,z)
		_rail(g,a,b,g.trim)
		g.beam(a-UP*.24,b-UP*.24,.124,.3,g.trim)
	g.block(g.span-.26,8.45,-3.51,.69,4.27,1.14,g.wall)
	g.block(g.span-.26,10.63,-3.51,.82,.17,1.25,g.trim)

static func _school_entry(g):
	var x=g.span*.5
	var stone=Color("d4c7ad")
	for i in 8:
		var h=1.61-i*.171
		g.block(x,h-1.26,2.1+i*.3,5.55,2.52,.31,stone)
	g.block(x,.38,.99,5.55,2.46,1.99,stone)
	for sign_x in [-1,1]:
		for dx in [1.95,2.55]:_post(g,{"style":"round","h":3.77},x+dx*sign_x,1.75,1.61)
		_rail(g,Vector3(x+sign_x*2.62,1.61,2.09),Vector3(x+sign_x*2.62,.36,4.3),IRON)
		var a=Vector3(x+sign_x*3.25,5.88,2.36)
		var b=Vector3(x,7.04,2.36)
		g.tri(a,b,Vector3(x,5.88,2.36),stone)
		g.quad(a,b,b-OUT*2.43,a-OUT*2.43,Color("545450"),"roof")
		g.beam(a,b,.28,.17,g.trim)
	g.block(x,5.61,1.17,6.43,.59,2.36,stone)
	for j in 16:
		var a=j*PI/16
		var b=(j+1)*PI/16
		var p=Vector3(x,4.45,.13)
		var u=p+Vector3(1.15*cos(a),.78*sin(a),0)
		var v=p+Vector3(1.15*cos(b),.78*sin(b),0)
		g.tri(p,u,v,IRON,"glass")
		g.beam(u,v,.15,.12,IRON)
