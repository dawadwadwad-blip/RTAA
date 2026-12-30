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
	var house=w.find_child("MSS Headhouse",true,false)
	print("HOUSE ",house.global_transform)
	for x in [-3.8,33.54]:
		print("EDGE ",house.to_global(Vector3(x,6.67,-177.58)))
	for m in stream.find_children("*","MeshInstance3D",true,false):
		if "Station" in str(m.get_path()) and not "Finish" in str(m.get_path()):print(m.get_path()," ",m.global_transform*m.get_aabb())
	var space=w.get_world_3d().direct_space_state
	for a in [Vector2(-598,-495),Vector2(-561,-462)]:
		for j in range(0,361,5):
			var p=a+Vector2(.63,-.777)*j
			var q=Vector3(p.x,0,p.y)
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(q+Vector3.UP*48,q-Vector3.UP*10,17))
			if hit: print("PROBE ",a.x," ",j," ",hit.position," ",hit.collider.name)
	quit()
