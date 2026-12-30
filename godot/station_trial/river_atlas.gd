extends RefCounted
const P=preload("res://belle_profile.gd")

static func overview(at:Vector2)->Vector2:
	return Vector2(15.+(at.x+3230.)*.179,99.+at.y*.179)

static func inset(at:Vector2)->Vector2:
	return Vector2(18.+(at.x+3200)*.57,226.+at.y*.57)

static func pin(panel:Control,at:Vector2,title:String,offset:Vector2,font:Font):
	panel.draw_circle(at,4.,Color("ffc877"))
	panel.draw_string(font,at+offset,title,HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("fff6db"))

static func terrain(samples:PackedFloat32Array):
	var image=Image.create_empty(164,104,false,Image.FORMAT_RGB8)
	for j in 104:
		for i in 164:
			var k=(102+j)*377+10+i
			var h=samples[k]
			var slope=clampf((samples[k+1]-samples[k-1])*.038+(samples[k+377]-samples[k-377])*.041,-.26,.26)
			var tint=Color("344b38").lerp(Color("8c9250"),smoothstep(12.,36.,h))
			if h<10.8:tint=Color("14585d")
			image.set_pixel(i,j,tint.lightened(slope) if slope>0 else tint.darkened(-slope))
	return ImageTexture.create_from_image(image)

static func draw(panel:Control,river,player:Vector2,relief:Texture2D,font:Font):
	panel.draw_rect(Rect2(0,0,520,462),Color("172a27"))
	var banks=PackedVector2Array()
	for i in 110:
		var x=-3190.+i*25.
		banks.append(overview(Vector2(x,river.bank(river.NORTH,x))))
	for i in range(109,-1,-1):
		var x=-3190.+i*25.
		banks.append(overview(Vector2(x,river.bank(river.SOUTH,x))))
	panel.draw_colored_polygon(banks,Color("16636b"))
	for pair in [[Vector2(-2440,-390),Vector2(-2610,175)],[Vector2(-1700,-320),Vector2(-2100,177)],[Vector2(-1038,-35),Vector2(-1120,225)]]:
		panel.draw_line(overview(pair[0]),overview(pair[1]),Color("abab9e"),3.,true)
	pin(panel,overview(Vector2(-2460,-389)),"Lee footbridge",Vector2(-43,20),font)
	pin(panel,overview(Vector2(-3094,282)),"Quarry",Vector2(-12,-11),font)
	pin(panel,overview(Vector2(-1000,15)),"North launch",Vector2(-56,-13),font)
	pin(panel,overview(Vector2(-1022,207)),"Stone Run",Vector2(-24,19),font)
	panel.draw_string(font,Vector2(12,19),"JAMES RIVER",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("91d7ca"))
	panel.draw_rect(Rect2(0,166,520,296),Color("14585d"))
	panel.draw_texture_rect(relief,Rect2(inset(Vector2(-3200,-100)),Vector2(467.4,296.4)),false)
	var pond=PackedVector2Array()
	for a in P.RIM:pond.append(inset(Vector2(a[0],a[1])))
	panel.draw_colored_polygon(pond,Color("48c6bc"))
	for id in P.TRACKS:
		var pts=PackedVector2Array()
		for a in P.TRACKS[id]:pts.append(inset(Vector2(a[0],a[1])))
		var main=id in [76131180,294875025,1515659802,281597010]
		panel.draw_polyline(pts,Color("eed394") if main else Color("aab18a"),2.3 if main else 1.,true)
	var route=PackedVector2Array()
	for a in P.PATH:
		if a[1]>-110:route.append(inset(Vector2(a[0],a[1])))
	for a in P.LOOP.slice(1,4):route.append(inset(Vector2(a[0],a[2])))
	panel.draw_polyline(route,Color("ffda90"),2.7,true)
	panel.draw_string(font,Vector2(12,188),"BELLE ISLE    /    NORTH UP",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("c8f2e9"))
	pin(panel,inset(Vector2(-3117,253)),"Spring",Vector2(-42,-12),font)
	pin(panel,inset(Vector2(-2543,-58)),"Footbridge",Vector2(9,5),font)
	pin(panel,inset(Vector2(-2990,287)),"Ridge",Vector2(-19,-12),font)
	if Rect2(0,0,520,166).has_point(overview(player)):panel.draw_circle(overview(player),5,Color("52fafd"))
	if Rect2(0,166,520,296).has_point(inset(player)):panel.draw_circle(inset(player),5,Color("52fafd"))

