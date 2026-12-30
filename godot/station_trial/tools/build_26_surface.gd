extends SceneTree

var tracks=[]
var surfaces=[]
var colors=[Color("4e5356"),Color("83806c"),Color("afa190"),Color("6a754c"),Color("b9b3a8"),Color("c1a45a")]

func point(i,j):
	var p=tracks[i][j]
	return Vector3(p[0],p[1],p[2])

func strip(i,j,k,col,offset=0.):
	var u=Vector3.UP*offset
	var a=point(i,j)+u
	var b=point(i,k)+u
	var c=point(i+1,k)+u
	var d=point(i+1,j)+u
	for p in [a,b,c,a,c,d]:
		surfaces[col].set_color(colors[col])
		surfaces[col].set_normal(Vector3.UP)
		surfaces[col].add_vertex(p)

func _initialize():
	tracks=JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../data/ch_26_track.json").simplify_path()))
	# Clay's original sidewalks extend across the junction at road height + 14 cm.
	# Carry the asphalt across both lips and taper the approaches into the slope.
	for i in range(234,252):
		var blend=smoothstep(234.,239.,i)*(1.-smoothstep(245.,252.,i))
		for j in range(3,10):
			var level=45.57 if j in [5,6,7] else 45.59
			tracks[i][j][1]=lerpf(tracks[i][j][1],level,blend)
	for color in colors:
		var st=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces.append(st)
	var group=Node3D.new()
	group.name="North26Surface"
	for i in range(224,tracks.size()-1):
		var cross=false
		for j in [242,302,363,423,485,545,596,656,717,777,790,837,908,929]:
			if abs(i-j)<4:cross=true
		if i>=234:
			strip(i,5,7,0,.036)
			if not cross and i%6<3:
				var p=point(i,6)+Vector3.UP*.044
				var q=point(i+1,6)+Vector3.UP*.044
				var r=(point(i,7)-point(i,6)).normalized()*.055
				for v in [p-r,p+r,q+r,p-r,q+r,q-r]:
					surfaces[5].set_normal(Vector3.UP)
					surfaces[5].set_color(colors[5])
					surfaces[5].add_vertex(v)
		for j in range(12):
			if j in [5,6]:continue
			var side=mini(j,11-j)
			var col=3 if side<3 else (2 if side==3 else 1)
			if cross and side>=2:col=1
			strip(i,j,j+1,col,.034 if side>=3 else 0.)
		if i<234:strip(i,5,7,3,-.21)
	var mat=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	for i in [0,1,2,3,5]:
		surfaces[i].index()
		var mesh=MeshInstance3D.new()
		mesh.mesh=surfaces[i].commit()
		mesh.material_override=mat
		group.add_child(mesh)
		mesh.owner=group
		if i==5:continue
		var body=StaticBody3D.new()
		body.collision_layer=2 if i==0 else 1
		group.add_child(body)
		body.owner=group
		var collider=CollisionShape3D.new()
		collider.shape=mesh.mesh.create_trimesh_shape()
		collider.shape.backface_collision=true
		body.add_child(collider)
		collider.owner=group
	var scene=PackedScene.new()
	if scene.pack(group)!=OK or ResourceSaver.save(scene,"res://assets/ch_photo/street26_surface.scn",ResourceSaver.FLAG_COMPRESS)!=OK:
		quit(1)
		return
	group.free()
	quit()
