extends Node3D

# A short, repeatable on-foot time trial. No campaign or save dependencies.
var pads=[]
var labels=[]
var next=0
var best=INF
var seconds=0.
var sign:Label3D
var driver
var colors=["08b5ae","eb6a44","fec454","2888b4"]

func label_at(p:Vector3,message:String,size:float):
	var l=Label3D.new()
	l.position=p
	l.text=message
	l.font_size=48
	l.pixel_size=size
	l.outline_size=10
	l.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	l.visibility_range_end=52.
	add_child(l)
	return l

func build(r):
	name="MayoPlayPark"
	driver=r.get_parent()
	var b=r.crossing
	var turf=r.piece(r,Vector3(-1040,8.52,223),Vector3(58,.99,56),"6e9a4e")
	r.solid(turf)
	# Gently graded approach from the takeout.
	b.beam(Vector3(-1003,8.29,203),Vector3(-1012,8.93,203),6.,.18,"c8ae7c",true)
	for side in [-1,1]:
		for j in 10:
			var p=Vector3(-1066+j*5.7,9.02,223+side*26.4)
			if j>7 and side==-1:continue
			r.piece(r,p,Vector3(7.8,1.42,3.6),"3d7137",9)
			if j%3==0:r.tree(p)
	# Paved access along the east side of the existing island warehouse.
	b.beam(Vector3(-999,8.43,167),Vector3(-1001,8.55,203),4.7,.12,"c9b490",true)
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=StandardMaterial3D.new()
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo=true
	st.set_material(mat)
	for i in 4:
		var center=Vector3(-1059,9.04,203+i*13)
		var corners=[center+Vector3(-6,5,-6),center+Vector3(6,3.8,-6),center+Vector3(6,5,6),center+Vector3(-6,3.8,6)]
		for p in corners:
			b.upright(Vector3(p.x,8.93,p.z),.16,p.y-8.78,"795333")
		for j in 4:
			for p in [corners[j],corners[(j+1)%4],center+Vector3.UP*3.6]:
				st.set_color(Color(colors[(i+j/2)%4]))
				st.add_vertex(p)
		for side in [-1,1]:
			var p=center+Vector3(0,0,side*2.75)
			for x in [-1.25,1.25]:
				b.upright(p+Vector3.RIGHT*x,.19,.79,"423b36")
			r.piece(r,p+Vector3.UP*.79,Vector3(3.5,.15,.97),"ce985f")
			for s in [-1,1]:
				r.piece(r,p+Vector3(0,.43,s*.95),Vector3(3.5,.16,.43),"a96539")
	st.generate_normals()
	var sails=MeshInstance3D.new()
	sails.mesh=st.commit()
	add_child(sails)
	for j in 13:
		var a=j*TAU/13.
		var p=Vector3(-1031+15.*cos(a-.98),9.10,221.+17.*sin(a-.98))
		var base=r.piece(r,p-Vector3.UP*.098,Vector3(4.7,.18,4.7),"c1a87c")
		r.solid(base)
		var cap=r.piece(r,p,Vector3(4.32,.14,4.32),colors[j%4],12)
		pads.append(p)
		labels.append(label_at(p+Vector3.UP*1.36,str(j+1),.011))
		if j:
			b.beam(pads[j-1]-Vector3.UP*.065,p-Vector3.UP*.065,2.1,.05,"beab75")
	for i in 14:
		var a=i*TAU/14.
		var p=Vector3(-1031+7*cos(a),9.03,221+8*sin(a))
		r.piece(r,p,Vector3(4,.35,4),"4d863a",10)
		for j in 9:
			r.piece(r,p+Vector3(1.22*cos(j*2.4),.31,1.38*sin(j*2.4)),Vector3(.62,.47,.62),["f9c548","ff8856","fff3bb"][j%3],7)
	r.tree(Vector3(-1031,9.1,221))
	sign=label_at(pads[0]+Vector3.UP*3.35,"MAYO ISLAND  /  STONE RUN\nTouch 1 through 13 in order",.008)
	labels[0].modulate=Color("ffdf40")

func tick(pos:Vector3,dt:float):
	if pos.distance_squared_to(pads[0])>55.*55.:
		if next>0:
			labels[next].modulate=Color.WHITE
			next=0
			labels[0].modulate=Color("ffdf40")
			sign.text="STONE RUN  /  Touch 1 through 13 in order"
		return
	if next>0:seconds+=dt
	if pos.distance_to(pads[next])>2.15:return
	if next==0:seconds=0.
	labels[next].modulate=Color.WHITE
	next+=1
	if next==pads.size():
		best=minf(best,seconds)
		sign.text="STONE RUN   %.2f s   /   Best %.2f s"%[seconds,best]
		next=0
	else:sign.text="STONE RUN   /   Next %d of 13"%(next+1)
	labels[next].modulate=Color("ffdf40")

func _process(delta):
	if driver.get("on_foot")==true:tick(driver.walker.position,delta)

