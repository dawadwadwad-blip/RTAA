extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d=w.get_node("FreeDrive")
	d.campaign_path="user://river_atlas_qa.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	var out=ProjectSettings.globalize_path("res://../../outputs/river-garden/")
	DirAccess.make_dir_recursive_absolute(out)
	if d.tour==null or d.tour.map==null:
		print("NO MAP")
		quit(1)
		return
	var map=d.tour.map
	for code in [KEY_M,KEY_4]:
		var key=InputEventKey.new()
		key.physical_keycode=code
		key.pressed=true
		map._unhandled_key_input(key)
	for i in 6:await RenderingServer.frame_post_draw
	if not map.is_open or not map.drawing.show_river:
		quit(1)
		return
	root.get_texture().get_image().save_png(out+"field_map.png")
	map.guide_to_river()
	if not d.river.guiding or map.is_open:
		quit(1)
		return
	for layer in w.find_children("*","CanvasLayer",true,false):layer.hide()
	d.survey_stream.load_now(Vector3(-2850,26,165))
	await physics_frame
	await physics_frame
	for shot in [["ridge_trail",Vector3(-2921,34.42,254),Vector3(-2903,30,253)],["isle_walk",Vector3(-2857,23,294),Vector3(-2857,22,284)],["ridge_view",Vector3(-2937,57,53),Vector3(-2912,24,184)],["ridge_top",Vector3(-2834,121,225),Vector3(-2856,22,190)]]:
		d.update_daylight(shot[1])
		d.camera.look_at_from_position(shot[1],shot[2])
		for j in 6:await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out+shot[0]+".png")
	print("RIVER MAP PASS")
	quit()
