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
	shots=[shots[1],shots[4],shots[6],shots[7],shots[8],["bridge",Vector3(-562,27,-592),Vector3(-475,16,-595)],["tracks",Vector3(-436,68,-685),Vector3(-556,16,-499)],["yard",Vector3(138,56,66),Vector3(161,49,17)],["rooflight",Vector3(95,95,125),Vector3(135,50,80)]]
	for shot in shots:
		if OS.get_cmdline_user_args().size() and shot[0] not in OS.get_cmdline_user_args():continue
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
		d.camera.fov=49
		d.camera.look_at_from_position(shot[1],shot[2])
		d.camera.make_current()
		for j in 6: await RenderingServer.frame_post_draw
		print("SHOT ",shot[0],root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../outputs/finish_"+shot[0]+".jpg"),.94))
	quit()
