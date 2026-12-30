extends SceneTree
## Offline East End scenery. Horizontal controls follow rva_aerial_albedo;
## grades tie into the cooked shed, street clearances and northern DEM.
const TRACKS = [
	[Vector3(-605.3,15.41,-475.1),Vector3(-499,24,-606),Vector3(-430,22,-693),Vector3(-393,20.5,-742),Vector3(-368,18,-782),Vector3(-355,15,-820),Vector3(-350,12.65,-860)],
	[Vector3(-570.5,15.41,-447.7),Vector3(-465,21.6,-578),Vector3(-392,20.6,-668),Vector3(-344,20,-734),Vector3(-318,17.5,-784),Vector3(-300,14.7,-819),Vector3(-291,13.05,-860)]
]
var area=Node3D.new()
var batches={}
var ballast=BoxMesh.new()
var collision=PackedVector3Array()
var grid=FileAccess.get_file_as_bytes("res://../../outputs/rva_gis/rva_heightmap.r16")
var piers=[]
func terrain(p):
	var x=clampi(int((p.x+1378.806)/2),0,916)
	var z=clampi(int((p.z+939.609)/2),0,721)
	return grid.decode_u16((917*z+x)*2)*.000814348834-.09

func put(batch,pose,tint):
	if not batches.has(batch):batches[batch]=[]
	batches[batch].append([pose,Color.html(tint)])

func beam(batch,a,b,width,height,tint):
	var along=a.direction_to(b)
	var side=Vector3.UP.cross(along).normalized()
	if side.length_squared()<.5:side=Vector3.RIGHT
	var frame=Basis(side,along.cross(side),along)
	put(batch,Transform3D(frame.scaled_local(Vector3(width,height,a.distance_to(b)+.012)),(a+b)/2),tint)

func build_track(index):
	var name="Approach"+str(index)
	var path=Curve3D.new()
	path.bake_interval=.35
	var control=TRACKS[index]
	for j in control.size():
		var a=control[maxi(j-1,0)]
		var b=control[mini(j+1,control.size()-1)]
		var p=control[j]
		var dir=a.direction_to(b)
		path.add_point(p,-dir*p.distance_to(a)*.32,dir*p.distance_to(b)*.32)
	var length=path.get_baked_length()
	var count=ceili(length/4.0)
	for j in count:
		var d=j*length/count
		var a=path.sample_baked(d)
		var b=path.sample_baked((j+1)*length/count)
		var right=Vector3.UP.cross(a.direction_to(b)).normalized()
		var up=Vector3.UP
		beam(name,a-up*.19,b-up*.19,5.74,.38,"544f49")
		for side in [-1,1]:
			var r=right*side
			beam(name,a+r*.7175+up*.21,b+r*.7175+up*.21,.105,.15,"99958c")
			beam(name,a+r*2.68-up*.6,b+r*2.68-up*.6,.21,1.33,"563930")
			for y in [-1.26,.08]:
				beam(name,a+r*2.68+up*y,b+r*2.68+up*y,.38,.1,"332d2b")
			beam(name,a+r*2.76+up*1.14,b+r*2.76+up*1.14,.06,.06,"433a33")
			for f in [0.,.5]:
				var at=a.lerp(b,f)+r*2.76
				beam(name,at,at+up*1.14,.066,.066,"443a34")
			var end=a+r*2.54
			beam(name,end-up*1.26,end,.13,.12,"725347")
		for k in 6:
			var at=a.lerp(b,k/6.)+up*.073
			beam(name+"Sleepers",at-right*1.31,at+right*1.31,.21,.14,"443932" if k%3 else "594538")
		var l=a-right*2.8
		var r=a+right*2.8
		var l2=b-right*2.8
		var r2=b+right*2.8
		collision.append_array(PackedVector3Array([l,r2,l2,l,r,r2]))
	# Keep Broad, Marshall and the narrow service lanes open.
	for distance in [7,28,58,80,103,125,145,199,219,241,262,310,331,368,389,411]:
		var p=path.sample_baked(distance)
		var right=Vector3.UP.cross(p.direction_to(path.sample_baked(distance+1))).normalized()
		var top=p-Vector3.UP*1.36
		var ground=terrain(p)
		if top.y<ground+.3:continue
		piers.append(p)
		beam(name,top-right*3.2,top+right*3.2,.99,.67,"746b5e")
		for side in [-1,1]:
			var foot=top+right*side*1.99
			var low=Vector3(foot.x,terrain(foot)-1.25,foot.z)
			beam(name,low,foot,.8,.89,"84796a")
			beam(name,foot-Vector3.UP*.7,foot,1.2,1.16,"696256")
			if ground+4<top.y:
				beam(name,foot-Vector3.UP*.74,Vector3(top.x,ground+1,top.z)-right*side*1.99,.19,.16,"4e3930")
			var shape=BoxShape3D.new()
			shape.size=Vector3(.8,foot.distance_to(low),.89)
			attach_shape(shape,Transform3D(Basis(right,Vector3.UP,right.cross(Vector3.UP)),(foot+low)/2))

var body=StaticBody3D.new()
func attach_shape(shape,pose):
	var col=CollisionShape3D.new()
	col.shape=shape
	col.transform=pose
	body.add_child(col)
	col.owner=area

func _initialize():
	if DisplayServer.get_name()=="headless":
		push_error("Use --rendering-method gl_compatibility to serialize MultiMesh buffers.")
		quit(1)
		return
	area.name="EastEndScenery"
	body.name="StationRailStructure"
	body.collision_layer=1
	body.collision_mask=0
	area.add_child(body)
	body.owner=area
	for index in 2:build_track(index)
	var shape=ConcavePolygonShape3D.new()
	shape.set_faces(collision)
	shape.backface_collision=true
	attach_shape(shape,Transform3D.IDENTITY)
	body.set_meta("piers",piers)
	var trees=JSON.parse_string(FileAccess.get_file_as_string("res://assets/east_canopy.json"))
	var kit=preload("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn").instantiate()
	var grove_meshes={}
	for i in trees.size():
		var row=trees[i]
		var group="Crown"+str(floori(row[0]/140))+"_"+str(floori(row[2]/140))
		var foot=Vector3(row[0],row[1]-.36,row[2])
		var scale=Vector3(row[4]/4.14,row[3]/7.96,row[4]/4.14)
		var place=Transform3D(Basis(Vector3.UP,i*2.39996).scaled_local(scale),foot)
		for tuft in kit.get_node("Canopy").get_children():
			var tint=["536939","455f3c","697e42","637642","597745","3e593c"][i%6]
			var key=group+str(tuft.mesh.get_instance_id())
			grove_meshes[key]=tuft.mesh
			put(key,place*tuft.transform,tint)
		var trunk="Trunks"+group
		var crotch=foot+Vector3.UP*row[3]*.34
		beam(trunk,foot-Vector3.UP*.6,crotch,row[4]*.094,row[4]*.09,"59483c")
		for k in 6:
			var dir=Vector3.RIGHT.rotated(Vector3.UP,k*2.4+i)
			var elbow=crotch+dir*row[4]*.28+Vector3.UP*row[3]*.105
			var tip=crotch+dir*row[4]*.62+Vector3.UP*row[3]*.27
			beam(trunk,crotch,elbow,row[4]*.053,row[4]*.055,"574637")
			beam(trunk,elbow,tip,row[4]*.026,row[4]*.027,"594b3c")
	kit.free()
	var mat=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.roughness=.88
	for key in batches:
		var mm=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.use_colors=true
		mm.mesh=grove_meshes.get(key,ballast)
		mm.instance_count=batches[key].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i,batches[key][i][0])
			mm.set_instance_color(i,batches[key][i][1])
		var node=MultiMeshInstance3D.new()
		node.name=key
		node.multimesh=mm
		node.material_override=mat
		node.visibility_range_end=230. if key.ends_with("Sleepers") else (670. if key.contains("Crown") else 940.)
		area.add_child(node)
		node.owner=area
	var packed=PackedScene.new()
	var result=packed.pack(area)
	if result==OK:result=ResourceSaver.save(packed,"res://assets/east_scenery.scn",ResourceSaver.FLAG_COMPRESS)
	print("EAST SCENERY ",result," batches=",batches.size()," piers=",piers.size()," crowns=",trees.size())
	area.free()
	quit(result)
