extends RefCounted

static func add(g,face):
	if face.has("seams") and g.lod==0:
		var p=face.porch
		var y=p.y+p.h
		for i in range(1,int(face.seams)):
			var u=i/float(face.seams)-.5
			g.beam(Vector3(g.span*p.x+u*(p.w-.99),y+p.pitch+.047,0),Vector3(g.span*p.x+u*(p.w+.26)*.81,y+.048,p.d+.17),.024,.027,Color("72786e"))
	if not face.has("balcony"):return
	var dark=Color("28292d")
	var stone=Color("a99a80")
	var b=face.balcony
	var x=g.span*b[0]
	var y=b[1]
	var w=b[2]
	var d=b[3]
	g.block(x,y,d*.5,w,.16,d,dark)
	g.block(x,y+1.02,d,w,.057,.058,dark)
	for side in [-1,1]:
		var u=x+side*w*.5
		g.block(u,y+1.02,d*.5,.063,.06,d,dark)
		g.block(u,y+.52,d,.071,1.06,.071,dark)
		g.block(u,y*.5+.82,.102,.43,y+2.74,.22,g.wall,"brick")
		if g.lod<2:
			g.beam(Vector3(u,y-.75,.1),Vector3(u,y-.05,d),.08,.08,dark)
			for j in 7:g.block(u,y+.51,d*j/7.,.026,.98,.025,dark)
	if g.lod<2:
		for j in range(1,24):g.block(x+w*(j/24.-.5),y+.52,d,.024,.97,.024,dark)
		for j in [-1,1]:
			g.beam(Vector3(x+j*.17,y+.08,d),Vector3(x+j*w*.48,y+.98,d),.036,.036,dark)
	for o in face.openings:
		g.block(o[0]*g.span,o[1]+o[3]+.144,.095,o[2]+.28,.238,.18,Color("d2c5ac"))
	for i in 64:
		var t=(i+.5)/64.
		if (t>.43 and t<.56) or (t>.83 and t<.998):continue
		var bottom=1.17-1.9*t
		g.block(t*g.span,bottom-.07,.04,g.span/64.,1.28,.11,stone)
	for tower in face.pavilions:
		var cx=tower[0]*g.span
		var width=tower[1]
		var depth=tower[2]
		var height=tower[3]
		var mid=g.e+height*.5
		var metal=Color("989e9f")
		# Narrow glass returns join each upper pavilion to the street elevation.
		var pier=(.209 if tower[0]<.5 else .821)*g.span
		g.block(pier,g.e-1.27,.085,.94,4.17,.23,Color("526475"),"glass")
		for offset in [-.46,0.,.46]:
			g.block(pier+offset,g.e-1.27,.207,.065,4.21,.08,metal)
		for level in [7.42,8.74,10.13,11.51]:
			g.block(pier,level,.207,.96,.071,.074,metal)
		g.block(cx,mid,-depth*.5-.5,width,height,depth,Color("526677"),"glass")
		for j in 6:g.block(cx+width*(j/5.-.5),mid,-.47,.099,height,.124,metal)
		for sign_x in [-1,1]:
			for j in 5:g.block(cx+sign_x*width*.5,mid,-.5-depth*j/4.,.125,height,.113,metal)
		for j in 8:
			var t=j/8.
			var v=(j+1)/8.
			var a=Vector3(cx+(t-.5)*(width+.65),g.e+height+.32*sin(t*PI),.26)
			var z=Vector3(0,0,-depth-1.34)
			var c=Vector3(cx+(v-.5)*(width+.65),g.e+height+.32*sin(v*PI),.26)
			g.quad(a,c,c+z,a+z,metal,"roof")
			g.beam(a,c,.14,.18,metal)
