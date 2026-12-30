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
	var expected={Vector2(-778,-787):59.365,Vector2(-734,-773):35.12,Vector2(-768,-801):38.71,Vector2(-747,-757.9):46.59,Vector2(-635,-401):9.073,Vector2(-637,-399):8.476,Vector2(206,151):53.9}
	var tested={}
	var failures=0
	var shots=[
		["vdot",Vector3(-748,41,-825),Vector3(-770,46,-790),51],
		["link",Vector3(-723,40,-797),Vector3(-738,49,-762),61],
		["inside",Vector3(-623,10.2,-388),Vector3(-643,10.65,-405),65],
		["walk",Vector3(-612,10.6,-384),Vector3(-635,11,-401),60],
		["shed",Vector3(-682,11,-437),Vector3(-635,14,-401),48],
		["stoop",Vector3(215,48,137),Vector3(211,49,146),60],
		["porch",Vector3(203,47.4,123),Vector3(193,49,135),47],
		["row",Vector3(213,48,123),Vector3(200,49,141),64],
		["shops",Vector3(-508,10,-304),Vector3(-514,11,-294),54]]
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
		if shot[0]=="inside":
			var station=w.find_child("StationFinish",true,false)
			if not station:failures+=1
			else:
				for z in [-100.7,-97.82,-94.92]:
					var last=INF
					for j in 209:
						var p=station.to_global(Vector3(-9+j*.25,0,z))
						var ground=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.5,p-Vector3.UP*5,1))
						if not ground or (last!=INF and absf(ground.position.y-last)>.12):
							push_error("Franklin paving discontinuity "+str(p))
							failures+=1
							break
						last=ground.position.y
				for z in [-96.8,-98.84]:
					var a=station.to_global(Vector3(-6,1,z))
					var b=station.to_global(Vector3(36,1,z))
					if space.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,1)):
						push_error("Blocked Franklin lane")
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
