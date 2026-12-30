extends RefCounted
const F=Vector3.BACK
const R=Vector3.RIGHT
const U=Vector3.UP
const Cottage=preload("res://tools/ch_north26_cottage.gd")
const Details=preload("res://tools/ch_detail.gd")
const Iron=Color("353639")

static func add(g,s):
	var n=int(s.north26_house)
	var t=g.trim
	var w=g.span
	var h=g.e
	if n==1223:
		stoop(g,s)
		return
	var p=s.porch
	if n in [1211,1215,1221]:
		load("res://tools/north26_house.gd").add(g,s)
		return
	if n>=1227:
		g.block(w*.5,h*.5,.06,.124,h,.128,t)
		g.block(w*.5,h-.32,.092,w+.14,.68,.21,t)
		g.block(w*.5,h+.033,.17,w+.28,.109,.48,t)
		g.block(w*.5,h-.625,.21,w+.16,.068,.1,t)
		for j in 13:
			var x=.13+(w-.26)*j/12.
			g.beam(Vector3(x,h-.49,.204),Vector3(x,h-.013,.352),.087,.113,t)
			if not g.lod:
				g.block(x,h-.1,.304,.165,.104,.214,t)
				g.block(x,h-.485,.24,.128,.094,.12,t)
				if j<12:
					g.block(x+(w-.26)/24.,h-.36,.174,(w-.26)/12.-.18,.265,.065,t.darkened(.13))
		if g.lod<2:
			for o in s.openings:
				var x=o[0]*w
				if o[4]=="door":
					# Glazed upper leaf below the separate transom.
					g.block(x,p.y+1.48,-.143,.84,1.01,.056,g.door)
					g.block(x,p.y+1.48,-.109,.705,.884,.024,Color("889ca8"),"glass")
				elif o[4]=="sash" and not g.lod:
					g.block(x,o[1]+o[3]*.5,.046,.023,o[3]-.09,.022,t)
			for side in [-1,1]:
				g.block(w*.5+side*1.68,p.y+1.22,.07,.31,.235,.147,Iron)
			Details._rail(g,Vector3(w*.5,p.y,.04),Vector3(w*.5,p.y,p.d-.14),t)
		for x in p.post_x:
			g.block(x,p.y*.5-.17,p.d-.125,.27,p.y+.36,.25,Color("804337"),"brick")
		if not g.lod:Details._rail(g,Vector3(w*.5,p.y,p.d),Vector3(w*.5,p.grade+.16,p.d+(p.steps-.6)*.274),t)
	else:
		var slate=Color("493438") if n==1203 else Color("434247")
		var crest=h+1.36
		g.quad(Vector3(-.08,h,.13),Vector3(w+.08,h,.13),Vector3(w+.08,crest,-.54),Vector3(-.08,crest,-.54),slate,"roof")
		g.block(w*.5,h,.068,w+.23,.143,.26,t)
		g.block(w*.5,crest,-.55,w+.22,.108,.22,t)
		for x in [0.,w]:
			g.tri(Vector3(x,h,.13),Vector3(x,crest,-.54),Vector3(x,h,-.54),g.wall,"clapboard")
			g.beam(Vector3(x,h,.16),Vector3(x,crest,-.54),.121,.15,t)
		Cottage.hood(g,w*.5,h+.02,.22,2.34,1.04,.98,slate)
		var center=Vector3(w*.5,h+.411,.24)
		if n==1203:
			for i in 4:
				var a=R.rotated(F,i*PI*.5)*.235
				var b=R.rotated(F,(i+1)*PI*.5)*.235
				g.tri(center,center+a,center+b,Iron)
				g.beam(center,center+a,.029,.032,t)
		if n==1201:
			var width=1.46
			var depth=4.55
			var u=w+width*.5
			g.block(u,p.y-.11,p.d-depth*.5,width,.213,depth,Color("928a80"))
			g.block(u,p.y+p.h-.091,p.d-depth*.5,width+.11,.19,depth+.19,t)
			g.quad(Vector3(w-.04,p.y+p.h+.48,p.d+.13),Vector3(w+width+.12,p.y+p.h,p.d+.13),Vector3(w+width+.12,p.y+p.h,p.d-depth),Vector3(w-.04,p.y+p.h+.48,p.d-depth),slate,"roof")
			for j in 3:
				g.block(w+width-.1,p.y+p.h*.5,p.d-.1-j*2.14,.13,p.h,.13,t)
				g.block(w+width-.1,p.y*.5-.15,p.d-.1-j*2.14,.27,p.y+.31,.27,Color("794539"),"brick")
			Details._rail(g,Vector3(w-.15,p.y,p.d-.1),Vector3(w+width-.1,p.y,p.d-.1),t)
			Details._rail(g,Vector3(w+width-.1,p.y,p.d-.1),Vector3(w+width-.1,p.y,p.d-4.38),t)
	for j in int(p.steps):
		var y=lerpf(p.y,p.grade,float(j)/p.steps)
		g.block(p.stair_center,y-.103,p.d+.276+j*.274,p.stair_width,.15,.024,t)

static func stoop(g,s):
	var t=g.trim
	var x=-1.39
	var roof=Color("655f58")
	Cottage.pitch(g,-8.65,5.82,.16,13.53,g.e,1.75,roof)
	for u in [-6.85,-3.87,1.11,4.02]:
		Cottage.window(g,[u,1.32,1.89,1.18,2,""],.17 if u<0 else .012)
	g.block(x,1.7,1.01,1.16,2.21,.128,t)
	g.block(x,1.7,1.1,.98,2.12,.081,g.door)
	g.block(x,1.76,1.15,.85,1.96,.031,Color("314879"))
	g.block(x+.36,1.59,1.17,.068,.137,.084,Iron)
	Cottage.hood(g,x,3.05,2.18,3.25,3.5,.72,roof)
	g.block(x,.12,1.5,2.94,.96,1.147,Color("766861"))
	for j in 4:
		var y=.61-j*.15
		g.block(x,y*.5,2.21+j*.29,1.61,y,.293,Color("80665a"))
	for side in [-1,1]:
		var u=x+side*1.31
		g.block(u,1.81,2.02,.078,2.51,.078,Iron)
		Details._rail(g,Vector3(u,.61,1.03),Vector3(u,.61,2.02),Iron)
		Details._rail(g,Vector3(x+side*.79,.61,2.03),Vector3(x+side*.79,.14,3.11),Iron)
