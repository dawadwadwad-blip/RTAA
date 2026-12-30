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
	var expected={Vector2(-894,-651):97.43,Vector2(-720,-737):94.165,Vector2(-962,-660):97.36,Vector2(-530,-299):16.11,Vector2(-535,-308):16.39,Vector2(218,313):52.42,Vector2(196,136):53.05,Vector2(80,-164):53.02}
	var tested={}
	var failures=0
	var shots=[
		["madison",Vector3(-787.66,51,-633.07),Vector3(-893,61,-652),48],
		["bank",Vector3(-875,40,-724),Vector3(-894,57,-667),69],
		["annex",Vector3(-875,40,-724),Vector3(-720,55,-737),42],
		["annex_side",Vector3(-767,58,-755),Vector3(-720,60,-737),59],["shock",Vector3(-508,10,-304),Vector3(-533,12,-303),62],
		["grace",Vector3(203,48,116),Vector3(200,49,133),60],
		["stepped",Vector3(253.17,47.7,313),Vector3(218,49,313),51],["broad",Vector3(68.84,47,-142.47),Vector3(76,49,-158),62]]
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
