extends SceneTree
func _initialize():
	check.call_deferred()

func check():
	var scene=ProjectSettings.get_setting("application/run/main_scene")
	if scene!="res://pilot_start.tscn":
		quit(1);return
	var session=load(scene).instantiate()
	session.profiles.folder="user://street26_test"
	session.profiles.legacy_path="user://street26_test/legacy.cfg"
	root.add_child(session)
	await process_frame
	await session.new_game()
	if not session.world:
		push_error("No profile loaded "+session.profiles.error+" "+session.description.text)
		quit(1);return
	var driver=session.world.get_node("FreeDrive")
	var layer=driver.get_node_or_null("ChurchHill")
	if not driver.initialized or not layer or not layer.has_node("North26Surface") or not layer.active.has("26th"):
		push_error("26th missing from normal session")
		quit(1);return
	for frame in 200:
		if layer.pending.is_empty():break
		await process_frame
	print("PILOT_READY ",session.mode," layers ",layer.active.keys()," buildings ",layer.active["26th"].get_child_count())
	var track=JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../data/ch_26_track.json").simplify_path()))
	if DisplayServer.get_name()!="headless":
		var pos=track[232][6]
		var eye=Vector3(pos[0],pos[1]+5,pos[2])
		driver.set_physics_process(false)
		driver.walker.set_physics_process(false)
		driver.walker.global_position=eye-Vector3.UP*4.9
		driver.body.global_position=eye-Vector3.UP*4.9-Vector3(7,0,-9)
		driver.survey_stream.load_now(eye)
		var cam=Camera3D.new()
		session.world.add_child(cam)
		cam.global_position=eye
		cam.look_at(eye+Vector3(16,-4,-20))
		cam.make_current()
		for frame in 90:
			driver.survey_stream.set_focus(eye)
			await process_frame
		await RenderingServer.frame_post_draw
		var out=ProjectSettings.globalize_path("res://").path_join("../../outputs/ch-photo-live/Pilot26.png").simplify_path()
		root.get_texture().get_image().save_png(out)
	var missing=[]
	var probes=0
	driver.set_physics_process(false)
	for i in range(track.size()-1):
		var start=track[i][6]
		var end=track[i+1][6]
		var a=Vector3(start[0],0,start[2])
		var b=Vector3(end[0],0,end[2])
		if i%60==0:
			driver.survey_stream.load_now(a)
			await physics_frame
			await physics_frame
		var right=(b-a).normalized().cross(Vector3.UP)
		for offset in [-2.0,0.0,2.0]:
			for sub in [0.,.125,.25,.375,.5,.625,.75,.875]:
				var at=a.lerp(b,sub)+right*offset
				if not is_finite(driver.road_height(at)):missing.append([i,offset,sub])
				probes+=1
	print("PILOT_ROAD ",probes," missing ",missing.size()," ",missing.slice(0,12))
	var failed=not missing.is_empty() or layer.active["26th"].get_child_count()!=layer.manifest.extension.size()
	session.queue_free()
	await process_frame
	quit(1 if failed else 0)
