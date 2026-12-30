extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	var w = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d = w.get_node("FreeDrive")
	await d.session_ready
	d.set_physics_process(false)
	d.set_process(false)
	for layer in w.find_children("*","CanvasLayer",true,false): layer.hide()
	var shots = [["grace",Vector3(200,120,168),Vector3(268,48,65)],["near",Vector3(115,109,83),Vector3(166,51,2)],["terrace",Vector3(95,103,70),Vector3(67,48,-5)],["ridge",Vector3(-513,97,-588),Vector3(-612,23,-435)],["john",Vector3(55,157,133),Vector3(161,45,-5)],["rows",Vector3(160,175,25),Vector3(25,45,-157)],["park",Vector3(-200,170,-275),Vector3(-25,35,-471)],["shed",Vector3(-435,171,-680),Vector3(-617,16,-444)],["broad",Vector3(-370,266,-875),Vector3(-645,21,-533)],["hill",Vector3(-150,345,264),Vector3(100,42,-100)]]
	if "--profiles" in OS.get_cmdline_user_args():
		shots=[["school",Vector3(229,83,114),Vector3(269,57,137)],["profiles",Vector3(95,87,-104),Vector3(118,53,-134)],["returns",Vector3(162,81,106),Vector3(128,49,90)],["grace23",Vector3(12,82,-13),Vector3(38,54,-40)],["parapet",Vector3(266,71,118),Vector3(242,56,121)],["north23",Vector3(35,73,-60),Vector3(55,52,-74)],["rear",Vector3(104,75,116),Vector3(128,49,93)],["grace24",Vector3(65,82,85),Vector3(96,52,65)],shots[4]]
	for shot in shots:
		if DisplayServer.get_name()=="headless" and shot[0]!="john": continue
		d.camera.look_at_from_position(shot[1],shot[2])
		d.survey_stream.load_now(shot[2])
		for frame in 300:
			if d.church_hill.pending.is_empty(): break
			await process_frame
		print("SWAPS ",d.church_hill.pending.size())
		d.update_daylight(shot[1])
		d.daylight.fog_enabled=false
		d.daylight.tonemap_exposure=.49
		d.daylight.ambient_light_energy=.46
		await process_frame
		await process_frame
		if shot[0]=="john":
			var file = FileAccess.open("res://../../outputs/roof_triangles.bin",FileAccess.WRITE)
			for m in w.find_children("*","MeshInstance3D",true,false):
				if m.mesh==null or not m.is_visible_in_tree(): continue
				var box = m.global_transform*m.get_aabb()
				if box.end.y < 41 or box.size.x<.4 or box.size.z<.4: continue
				if not box.intersects(AABB(Vector3(-170,36,-385),Vector3(580,90,600))): continue
				var faces = m.global_transform*m.mesh.get_faces()
				file.store_buffer(faces.to_byte_array())
			for m in w.find_children("*","MultiMeshInstance3D",true,false):
				if m.multimesh==null or not m.is_visible_in_tree(): continue
				var mm=m.multimesh
				if not mm.mesh or mm.transform_format!=MultiMesh.TRANSFORM_3D: continue
				var box=m.global_transform*m.get_aabb()
				if not box.intersects(AABB(Vector3(-35,41,-185),Vector3(390,90,380))): continue
				var faces=mm.mesh.get_faces()
				for i in mm.instance_count:
					var tr=m.global_transform*mm.get_instance_transform(i)
					if Vector2(tr.origin.x-160,tr.origin.z).length()>200:continue
					if (tr*mm.mesh.get_aabb()).end.y<41: continue
					file.store_buffer((tr*faces).to_byte_array())
			file.close()
			if DisplayServer.get_name()=="headless": break
		d.camera.fov=49
		d.camera.look_at_from_position(shot[1],shot[2])
		d.camera.make_current()
		for j in 6: await RenderingServer.frame_post_draw
		print("SHOT ",shot[0],root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../outputs/east_"+shot[0]+".jpg"),.94))
	quit()
