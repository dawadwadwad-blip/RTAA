extends SceneTree
func _initialize(): run.call_deferred()
func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d=w.get_node("FreeDrive")
	await d.session_ready
	d.set_physics_process(false)
	d.set_process(false)
	var stream=d.survey_stream
	stream.load_now(Vector3(-558,15,-551))
	for j in 5:await physics_frame
	var space=w.get_world_3d().direct_space_state
	var rail=d.get_node("EastEndScenery/StationRailStructure")
	var failures=0
	var probes=0
	var minimum=100.
	for id in [44703334]:
		var points=preload("res://tools/metro_network.gd").by_id[id]
		for j in range(1,points.size()):
			var a=Vector3(points[j-1][0],points[j-1][1],points[j-1][2])
			var b=Vector3(points[j][0],points[j][1],points[j][2])
			var right=Vector3.UP.cross(a.direction_to(b)).normalized()
			for step in ceili(a.distance_to(b)*2):
				for lane in [-6,-3,0,3,6]:
					var p=a.lerp(b,float(step)/ceili(a.distance_to(b)*2))+right*lane
					var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*14,p+Vector3.UP*.3,1))
					if hit and hit.collider==rail:
						probes+=1
						minimum=minf(minimum,hit.position.y-p.y-1.31)
						if hit.position.y-p.y<5.81:failures+=1
	print("Broad rail probes ",probes," girder clearance ",minimum," failures ",failures)
	for c in rail.get_children():
		if not c.shape is BoxShape3D:continue
		var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(c.global_position+Vector3.UP*25,c.global_position-Vector3.UP*25,16))
		if hit:
			print("Pier intersects road ",hit.position)
			failures+=1
	var trees=JSON.parse_string(FileAccess.get_file_as_string("res://assets/east_canopy.json"))
	var checked=0
	for center in [Vector3(-75,40,-490),Vector3(90,45,-100),Vector3(90,45,115)]:
		stream.load_now(center)
		for j in 5:await physics_frame
		for row in trees:
			if (row[5]=="ortho")!=(center.z < -300):continue
			if center.z > -300 and (row[2]<0)!=(center.z<0):continue
			var p=Vector3(row[0],row[1],row[2])
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*16,p-Vector3.UP*18,1))
			if not hit or hit.collider.name!="TerrainCollision":
				print("Unresolved base ",p, " ",hit.get("collider"))
				continue
			checked+=1
			if hit.position.y<p.y-.96 or hit.position.y>p.y+row[3]*.3:
				print("Check trunk ",p," actual ",hit.position.y)
				failures+=1
	print("Terrain bases ",checked," of ",trees.size())
	quit(1 if failures or probes<70 or checked!=trees.size() else 0)
