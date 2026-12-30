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
	var expected=[157.76,35.56,19.68,17.096,14.4,15.09,14.4,14.4,18.675,17.,10.68]
	var failures=0
	for p in [Vector3(-749,0,-549),Vector3(-714,0,-629),Vector3(-678,0,-466),Vector3(-654,0,-498),Vector3(-531,0,-290),Vector3(-515,0,-289),Vector3(-519,0,-293),Vector3(-525,0,-295),Vector3(-490,0,-310),Vector3(-473,0,-298),Vector3(-408,0,-318)]:
		var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*220,p-Vector3.UP*5,1))
		var target=expected.pop_front()
		if not hit or absf(hit.position.y-target)>.18:failures+=1
		if hit:print("BUILD ",hit.position," ",hit.collider.get_path())
	print("Station geometry failures ",failures)
	if DisplayServer.get_name()=="headless" or failures:
		quit(1 if failures else 0)
		return
	for shot in [["monroe",Vector3(-390,142,-837),Vector3(-745,68,-560),52],["street",Vector3(-813,23,-521),Vector3(-745,66,-550),86],["freight",Vector3(-679,12.5,-436),Vector3(-678,14,-461),65],["market",Vector3(-508,9.8,-304),Vector3(-484,13,-304),70],["loading",Vector3(-591,12,-520),Vector3(-653,15,-487),65],["stores",Vector3(-508,9.8,-304),Vector3(-515,11,-293),78],["plaza",Vector3(-773,46,-634),Vector3(-751,43,-545),65]]:
		d.survey_stream.load_now(shot[2])
		d.update_daylight(shot[1])
		d.daylight.fog_enabled=false
		d.daylight.tonemap_exposure=.49
		d.camera.fov=shot[3]
		d.camera.look_at_from_position(shot[1],shot[2])
		d.camera.make_current()
		for j in 9:await RenderingServer.frame_post_draw
		print("SHOT ",shot[0],root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../outputs/finish_"+shot[0]+".jpg"),.95))
	quit()
