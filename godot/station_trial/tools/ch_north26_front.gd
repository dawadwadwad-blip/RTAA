extends RefCounted

const House=preload("res://tools/ch_north26_cottage.gd")
const Detail=preload("res://tools/ch_detail.gd")
const F=Vector3.BACK
const U=Vector3.UP
const R=Vector3.RIGHT
const Iron=Color("34363a")

static func add(g,s):
	var f=s.street_front
	var n=int(f.n)
	var w=g.span
	var e=g.e
	var t=g.trim
	var cap=Color("56585a")
	for o in s.openings:
		var x=o[0]*w
		var y=o[1]+o[3]*.5
		if o[4]=="door":
			if f.has("oval"):
				for j in 16:
					var a=TAU*j/16.
					var b=TAU*(j+1)/16.
					var v=Vector3(x,y+.21,.002)
					g.tri(v,v+Vector3(.277*cos(a),.52*sin(a),0),v+Vector3(.277*cos(b),.52*sin(b),0),Color("817e72"),"glass")
			if f.has("second") and x>w*.5:
				g.block(x,o[1]+1.02,.01,.89,2.03,.04,Color.html(f.second))
			if f.has("sidelights"):
				for side in [-1,1]:
					g.block(x+side*.69,y,.04,.36,2.18,.104,t)
					g.block(x+side*.69,y+.13,.11,.22,1.67,.03,Iron,"glass")
			continue
		if f.has("shutters") and (n!=1517 or o[0]<.6):
			for side in [-1,1]:
				var u=x+side*(o[2]*.5+.225)
				if u<.15 or u>w-.15:continue
				if n==1311 and ((o[0]>.5 and o[0]<.7 and side>0) or (o[0]>.7 and side<0)):continue
				var shade=Color.html(f.shutters)
				g.block(u,y,.051,.327,o[3]+.057,.065,shade)
				if not g.lod:
					for j in 11:g.block(u,y+(j-5)*o[3]/13.,.091,.26,.021,.016,shade.darkened(.27))
		if f.has("divided"):
			g.block(x,y,.056,.031,o[3],.026,t)
			g.block(x,y+.375,.056,o[2],.034,.031,t)
	if f.has("vent"):
		var vent_h=1.14 if f.has("high") else .57
		var cy=e+s.rise*.345
		g.block(w*.5,cy,.06,.82,vent_h+.16,.14,t)
		g.block(w*.5,cy,.14,.64,vent_h,.044,Iron)
		if f.has("high"):g.block(w*.5,cy,.17,.043,vent_h,.05,t)
		elif g.lod<2:
			for j in 5:g.block(w*.5,cy-.21+j*.1,.18,.63,.044,.06,t)
	if f.has("battens"):
		for j in range(-6,7):
			if abs(j)<2:continue
			var height=s.rise*(1.-abs(j)/7.)-.08
			g.block(w*(.5+j/14.),e+height*.5,.04,.061,height,.072,t)
	if f.has("peak"):House.hood(g,f.peak[0]*w,e,.17,f.peak[1],2.45,f.peak[2],cap)
	if f.has("frieze"):g.block(w*.5,e-f.frieze*.5,.04,w,f.frieze,.077,t)
	if f.has("chim"):g.block(w*f.chim[0],e+.2,-2.3,.5,f.chim[1],.61,Color("874936"),"brick")
	if f.has("band"):
		g.quad(Vector3(0,e,.12),Vector3(w,e,.12),Vector3(w,e+s.rise,-.58),Vector3(0,e+s.rise,-.58),cap,"roof")
		for x in [0.,w*.5,w]:
			g.beam(Vector3(x,e,.12),Vector3(x,e+s.rise,-.58),.144,.167,t)
			g.tri(Vector3(x,e,.12),Vector3(x,e,-.58),Vector3(x,e+s.rise,-.58),t)
		g.block(w*.5,e+s.rise,-.58,w,.104,.18,t)
	if f.kind=="low":
		low(g,s,n)
		return
	var p=s.porch
	var top=p.y+p.h
	if f.kind=="hood":House.hood(g,p.stair_center,top,p.d+.24,p.w+.33,p.d+.38,.57,cap)
	if f.has("skirt"):g.block(w*.5,p.y*.5-.14,p.d+.006,p.w-.08,p.y+.22,.048,Color.html(f.skirt),"brick")
	if f.has("canopy"):House.shade(g,w*.5,top+.018,p.d+.21,w+.25,.57,t)
	if f.has("ginger") and g.lod<2:
		for u in p.post_x:
			for side in [-1,1]:
				if u+side*.45<0 or u+side*.45>w:continue
				g.beam(Vector3(u,top-.59,p.d-.137),Vector3(u+side*.44,top-.17,p.d-.137),.089,.076,t)
	if f.kind=="pair":
		g.block(w*.5,e*.5,.04,.115,e,.13,t)
		Detail._rail(g,Vector3(w*.5,p.y,p.d),Vector3(w*.5,p.grade+.16,p.d+(p.steps-.6)*.274),t)
	if f.kind=="double":
		for u in p.post_x:g.block(u,p.y*.5-.17,p.d-.135,.25,p.y+.34,.26,Color("814037"),"brick")

static func low(g,s,n):
	var f=s.street_front
	var t=g.trim
	var w=g.span
	var x=s.openings[0][0]*w if s.openings.size() else 0.
	var y=f.deck[0]
	var z=f.deck[2]
	var steps=int(f.deck[1])
	if n==1408:
		House.pitch(g,-5.55,5.73,.14,9.27,g.e,1.63,Color("494645"))
		x=-1.02
		for u in [-3.59,1.58]:
			House.window(g,[u,1.36,1.05,1.24,1,""],.18)
			House.shade(g,u,2.72,.24,1.37,.53,Color("8e8171"))
		g.block(x,1.81,.68,1.17,2.22,.159,t)
		g.block(x,1.82,.781,.99,2.095,.055,g.door)
		House.hood(g,x,3.05,1.79,2.51,2.57,.65,Iron)
		for side in [-1,1]:g.block(x+side*.86,1.92,1.55,.086,2.38,.091,Iron)
		z=1.72
	if n==1513:
		House.pitch(g,8.87,10.79,-.6,3.59,g.e,.72,Color("69685f"))
		House.window(g,[9.8,1.57,.91,1.12,1,""],-.568)
		House.shade(g,4.64,2.93,.051,1.9,.87,t)
		x=4.64
		g.block(x,2.37,.072,.86,.79,.06,Color("265568"))
		for side in [-1,1]:
			for offset in [.74,.91]:
				g.block(x+side*offset,1.81,.79,.042,2.21,.045,Iron)
	if n==1406:
		g.block(9.62,1.63,.043,1.57,1.54,.071,Iron,"glass")
		g.block(9.62,1.63,.096,.067,1.54,.041,t)
	if n==1327:House.shade(g,w*.5,3.01,.047,w+.09,1.19,t)
	if n==1517:
		for u in [.08,.93]:g.block(w*u,g.e+1.28,-4.4,.53,1.93,.55,Color("734032"),"brick")
	var sw=1.69 if n!=1517 else 2.13
	g.block(x,(y-.44)*.5,z*.5,sw,y+.44,z,Color("857367"))
	for j in steps:
		var top=lerpf(y,s.grade,float(j)/steps)
		g.block(x,(top-.45)*.5,z+.14+j*.28,sw,top+.45,.287,Color("817569"))
	if n in [1406,1408,1327] and g.lod<2:
		for side in [-1,1]:Detail._rail(g,Vector3(x+side*.782,y,z),Vector3(x+side*.782,s.grade+.15,z+.28*(steps-1)),Iron)
