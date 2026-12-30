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

	var data=JSON.parse_string(FileAccess.get_file_as_string("res://../../outputs/broad_probe.json"))
	var failures=0
	var tested={}
	var shots=[]
	for v in data[1]:
		shots.append([str(int(v[0])),Vector3(v[1][0],v[1][1],v[1][2]),Vector3(v[2][0],v[2][1],v[2][2]),48])
	for shot in shots:
		stream.load_now(shot[2])
		for j in 5:await physics_frame
		for t in 450:
			if d.church_hill.pending.is_empty():break
			await process_frame
		print("Pending ",shot[0]," ",d.church_hill.pending.size())
		if not d.church_hill.pending.is_empty():failures+=1
		for j in 2:await physics_frame
		for row in data[0]:
			var p=Vector3(row[1],0,row[2])
			if tested.has(row[0]) or p.distance_to(shot[2])>95:continue
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*130,p-Vector3.UP*5,1))
			var curb=Vector3(row[4],0,row[5])+Vector3(-.62,0,.78)*(3 if int(row[0])%2==0 else -3)
			var foot=space.intersect_ray(PhysicsRayQueryParameters3D.create(curb+Vector3.UP*(row[3]+3),curb-Vector3.UP*5,1))
			if hit:print("SITE ",int(row[0])," ",hit.position.y," ",foot.position.y if foot else 0," ",hit.collider.get_path())
			tested[row[0]]=true
		if shot[0]=="2204":
			for c in stream.get_children():
				if "Broad" in c.name or "Grace" in c.name:print("OVERLAY ",c.name)
		if DisplayServer.get_name()=="headless":continue
		d.update_daylight(shot[1])
		d.daylight.fog_enabled=false
		d.daylight.tonemap_exposure=.49
		d.camera.fov=shot[3]
		d.camera.look_at_from_position(shot[1],shot[2])
		d.camera.make_current()
		for j in 9:await RenderingServer.frame_post_draw
		print("SHOT ",shot[0],root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../outputs/broad_before_"+shot[0]+".jpg"),.95))
	print("Facade probes ",tested.size()," failures ",failures)
	quit(1 if failures or tested.size()!=data[0].size() else 0)
