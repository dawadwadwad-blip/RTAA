extends SceneTree
func _initialize(): run.call_deferred()
func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d=w.get_node("FreeDrive")
	await d.session_ready
	d.set_physics_process(false)
	d.set_process(false)
	for layer in w.find_children("*","CanvasLayer",true,false):layer.hide()
	var stream=d.survey_stream
	stream.load_now(Vector3(-696,23,-505))
	for j in 5:await physics_frame
	var space=w.get_world_3d().direct_space_state
	var expected={Vector2(185,82):51.27,Vector2(239,119):58.23,Vector2(244,122):58.13,Vector2(272.857,139.721):62.28}
	var tested={}
	var failures=0
	var shots=[
		["grace17",Vector3(220,48.5,135),Vector3(212,49.7,145),49],
		["gallery",Vector3(173,47.6,96),Vector3(183,49.2,84),50],
		["gracerow",Vector3(225,50,139),Vector3(236,52,123),44],
		["school",Vector3(238,51,144),Vector3(266,55,135),43],
		["pediment",Vector3(252,51,166),Vector3(265,55,150),49],
		["corner",Vector3(253,51,137),Vector3(241,52,123),55]]
	for shot in shots:
		stream.load_now(shot[2])
		for j in 5:await physics_frame
		for t in 450:
			if d.church_hill.pending.is_empty():break
			await process_frame
		print("Pending ",shot[0]," ",d.church_hill.pending.size())
		if not d.church_hill.pending.is_empty():failures+=1
		for j in 2:await physics_frame
		for pos in expected:
			var p=Vector3(pos.x,0,pos.y)
			if p.distance_to(shot[2])>93:continue
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*220,p-Vector3.UP*5,1))
			tested[pos]=true
			if not hit or absf(hit.position.y-expected[pos])>.09:
				push_error("Unexpected height at "+str(pos))
				failures+=1
			if hit:print("HIT ",hit.position," ",hit.collider.get_path())
		if shot[0]=="school":
			for name in ["2518 East Grace Street","2600 East Grace Street"]:
				var legacy=stream.get_node_or_null(name)
				if legacy and legacy.visible:
					push_error("Duplicate street facade "+name)
					failures+=1
			for pt in [Vector3(230.48,50.22,119.73),Vector3(237.43,50.33,125.04),Vector3(242.48,50.51,129.19)]:
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(pt+Vector3.UP*2,pt,1)):
					push_error("Solid porch remains "+str(pt))
					failures+=1
		if DisplayServer.get_name()=="headless":continue
		d.update_daylight(shot[1])
		d.daylight.fog_enabled=false
		d.daylight.tonemap_exposure=.49
		d.camera.fov=shot[3]
		d.camera.look_at_from_position(shot[1],shot[2])
		d.camera.make_current()
		for j in 9:await RenderingServer.frame_post_draw
		print("SHOT ",shot[0],root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../outputs/finish_"+shot[0]+".jpg"),.95))
	print("Facade probes ",tested.size()," failures ",failures)
	quit(1 if failures or tested.size()!=expected.size() else 0)
