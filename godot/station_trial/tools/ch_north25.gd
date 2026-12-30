extends RefCounted

# Opening in a stepped brick garden wall, with recessed boarded gate.
static func add(g,face):
	var c=face.court
	var y=c.top
	var z=c.depth
	var center=g.span*c.gate
	var wood=Color(c.wood)
	var iron=Color("292828")
	for segment in [[0.,center-.56],[center+.56,g.span]]:
		var w=segment[1]-segment[0]
		var x=segment[0]+w*.5
		g.block(x,(y-2.45)*.5,z,w,y+2.45,.29,g.wall,"brick")
		g.block(x,y,z,w,.09,.34,g.wall.darkened(.17),"brick")
	g.block(center,y-1.21,z,1.12,2.23,.09,wood)
	if g.lod<2:
		for i in 9:
			g.block(center+(i-4)*.122,y-1.21,z+.054,.113,2.22,.028,wood.lightened(.037*(i%3)))
		for dy in [.42,1.56]:
			g.block(center-.38,y-dy,z+.08,.31,.055,.03,iron)
		g.block(center+.39,y-1.04,z+.095,.06,.18,.06,iron)
	if c.get("end",false):
		g.block(.1,-.94,z*.5,.23,2.65,z,g.wall,"brick")
		g.block(.1,.4,z*.5,.28,.08,z,g.wall.darkened(.2),"brick")
		g.block(.1,1.12,z*.5,.06,.06,z,iron)
		if g.lod<2:
			for i in 24:g.block(.1,.76,z*i/24.,.032,.72,.032,iron)
