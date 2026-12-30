extends RefCounted

# Preserve the footprint while separating the lower rear ell from the tall house.
static func wing(g,height):
	var p=g.pts
	var end=p[7]+(p[4]-p[5])
	var shell=[p[4],p[5],p[6],p[7],end]
	for i in range(1,5):
		var a=shell[i-1]
		var b=shell[i]
		g.quad(a-Vector3.UP*2,b-Vector3.UP*2,b+Vector3.UP*height,a+Vector3.UP*height,g.wall,"brick")
		if i>1:g.tri(shell[0]+Vector3.UP*height,a+Vector3.UP*height,b+Vector3.UP*height,Color("454646"),"roof")
	p.resize(5)
	p.append(end)

static func add(g,s):
	var w=g.span
	var h=g.e
	var iron=Color("303033")
	if s.franklin_detail=="gable":
		# Steep slate front apron with a central brick gable and round vent.
		var a=Vector3(0,h+.04,.08)
		var b=Vector3(w,h+.04,.08)
		var slope=Vector3(0,2.32,-1.22)
		g.quad(a,b,b+slope,a+slope,Color("6a6764"),"roof")
		g.quad(a+slope,b+slope,Vector3(w,h,-24.95),Vector3(0,h,-24.95),iron,"roof")
		for v in [a,b]:
			g.tri(v,v+slope,Vector3(v.x,h,-1.14),g.wall,"brick")
			g.tri(v+slope,Vector3(v.x,h,-1.14),Vector3(v.x,h,-24.95),g.wall,"brick")
			g.beam(v,v+slope,.14,.14,g.trim)
		var mid=Vector3(w*.5,h,.19)
		var peak=mid+Vector3.UP*2.55
		for sign_x in [-1,1]:
			var foot=mid+Vector3.RIGHT*sign_x*1.28
			g.tri(mid,foot,peak,g.wall,"brick")
			g.tri(foot,peak,mid+slope,g.wall,"brick")
			g.beam(foot,peak,.16,.19,g.trim)
		var vent=mid+Vector3(0,.99,.045)
		for i in 12:
			var angle=TAU*i/12.
			var next=angle+TAU/12.
			var u=vent+Vector3(cos(angle),sin(angle),0)*.23
			var v=vent+Vector3(cos(next),sin(next),0)*.23
			g.tri(vent,u,v,iron)
			g.beam(u,v,.055,.055,g.trim)
	else:
		for o in s.openings:
			var x=o[0]*w
			g.block(x,o[1]+o[3]+.12,.095,o[2]+.28,.16,.18,g.trim)
		if s.franklin_detail=="garden":
			var cx=w*s.porch.x
			for bounds in [[0.,cx-.88],[cx+.88,w]]:
				var width=bounds[1]-bounds[0]
				var x=bounds[0]+width*.5
				g.block(x,-1.48,7.65,width,2.86,.37,g.wall,"brick")
				g.block(x,-.04,7.65,width,.094,.45,Color("968572"))
			for i in 6:
				var y=-.16-i*.183
				g.block(cx,y-.85,7.05+i*.31,1.76,1.7,.315,Color("968572"))
			g.block(cx,-.34,5.59,1.74,.36,2.66,Color("968572"))
		if s.franklin_detail=="gallery":
			for left in [.025,.62]:
				var width=w*.355
				var x=w*left+width*.5
				g.block(x,2.33,.57,width,.18,1.16,g.trim)
				g.block(x,3.24,1.12,width,.066,.07,iron)
				if g.lod<2:
					for j in 32:g.block(w*left+width*j/31.,2.8,1.12,.037,.9,.037,iron)
					for u in [w*left,w*left+width]:
						g.block(u,3.24,.56,.057,.06,1.12,iron)
						g.beam(Vector3(u,1.56,0),Vector3(u,2.26,1.08),.09,.1,iron)
