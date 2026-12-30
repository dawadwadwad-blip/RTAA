extends RefCounted

static func sash(g,o,z):
	var x=o[0]*g.span
	var y=o[1]+o[3]*.5
	var w=o[2]
	var h=o[3]
	g.block(x,y,z-.055,w+.05,h+.05,.13,g.trim)
	g.block(x,y,z+.023,w-.11,h-.11,.019,Color("36484c"),"glass")
	g.block(x,y-h*.5,z+.05,w+.11,.08,.14,g.trim)
	g.block(x,y,z+.047,w,.045,.056,g.trim)
	if g.lod==0 and o.size()>5 and o[5]:
		for side in [-1,1]:
			g.block(x+side*w/6.,y,z+.04,.017,h-.11,.019,g.trim)
			g.block(x,y+side*h*.25,z+.04,w-.1,.017,.019,g.trim)

static func add(g,s):
	var w=g.span
	var t=g.trim
	var p=s.porch
	var h=p.h+p.y
	var z=p.d
	var sage=int(s.north26_house) in [1205,1221]
	var x=w*(.627 if sage else .335)
	var width=w*(.42 if sage else .556)
	var front=.345 if sage else .26
	var y0=h+.17
	var top=g.e
	var bay=g.wall if sage else g.wall.darkened(.22)
	g.block(x,(y0+top)*.5,front*.5,width,top-y0,front,bay,"clapboard")
	for sign_x in [-1,1]:
		g.block(x+sign_x*(width-.094)*.5,(y0+top)*.5,front,.111,top-y0,.095,t)
		g.block(w*.5+sign_x*(w-.11)*.5,g.e*.5,.034,.112,g.e,.078,t)
	for o in s.upper_pair:sash(g,o,front)
	if sage:
		for section in [[w*.5,w+.11,.16],[x,width+.32,front+.21]]:
			var u=section[0]
			var size=section[1]
			var depth=section[2]
			g.block(u,top-.17,depth-.14,size,.39,.27,t)
			g.block(u,top+.085,depth-.11,size+.2,.125,.59,t)
			g.block(u,top+.17,depth-.11,size+.24,.043,.61,Color("666865"))
		for pos in [.035,.22,.455,.627,.798,.964]:
			var d=front+.22 if pos>.4 and pos<.9 else .17
			g.block(w*pos,top-.174,d,.116,.4,.18,t)
			g.block(w*pos,top-.043,d+.068,.168,.146,.214,t)
			g.beam(Vector3(w*pos,top-.35,d),Vector3(w*pos,top-.06,d+.19),.083,.092,t)
		if int(s.north26_house)==1205:g.block(.365*w,p.y+1.11,.085,.296,.228,.14,Color("242827"))
		if int(s.north26_house)==1205:g.block(.365*w,p.y+2.08,.105,.13,.245,.165,Color("2a2925"))
		if int(s.north26_house)==1205:g.block(.365*w,p.y+2.08,.194,.077,.14,.035,Color("e7cf93"))
		if g.lod==0 and s.north26_house==1205:
			for i in 4:
				g.signboard({"x":p.post_x[1]/w,"y":p.y+2.36-i*.162,"z":z-.031,"w":.14,"h":.168,"text":"1205"[i]})
	else:
		var peak=Vector3(x,top+.75,front+.14)
		var a=Vector3(x-width*.5,top,front+.14)
		var b=Vector3(x+width*.5,top,front+.14)
		g.tri(a,b,peak,bay,"clapboard")
		for pt in [a,b]:
			g.quad(pt,peak,peak-Vector3.BACK*.67,pt-Vector3.BACK*.67,Color("434448"),"roof")
			g.beam(pt,peak,.17,.139,t)
		if g.lod==0:
			for i in range(1,14):
				g.block(x,y0+i*(top-y0)/14.,front+.007,width-.19,.017,.018,bay.darkened(.17))
	for u in p.post_x:
		g.block(u,p.y*.5-.19,z-.146,.295,p.y+.39,.3,Color("884336"),"brick")
	if g.lod<2:
		var center=p.stair_center
		for i in p.steps:
			var y=p.grade+(p.y-p.grade)*(1.-float(i)/p.steps)
			g.block(center,y-.078,z+.277+i*.274,p.stair_width,.155,.028,t if sage else Color("af8055"))
