extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d=w.get_node("FreeDrive")
	d.campaign_path="user://belle_view_only.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	d.survey_stream.load_now(Vector3(-2480,12,-180))
	await physics_frame
	await physics_frame
	for layer in w.find_children("*","CanvasLayer",true,false):layer.hide()
	var prefix=OS.get_cmdline_user_args()[0]
	var output=ProjectSettings.globalize_path("res://../../outputs/river-garden/")
	DirAccess.make_dir_recursive_absolute(output)
	d.camera.fov=67
	var board=w.get_node("FreeDrive").river.crossing.get_node("QuarrySpring/QuarryWalk")
	for shot in [["rills",Vector3(-2851,12.45,417),Vector3(-2866,10.6,407)],["stones",Vector3(-2882,15,403),Vector3(-2820,10,429)],["rocks",Vector3(-2865,13.1,405),Vector3(-2831,11,419)],["shelf",Vector3(-2834,13.9,434),Vector3(-2860,11,430)],["crossing",Vector3(-2819,19.8,418),Vector3(-2872,10,428)],["truss",Vector3(-2803.5,16.8,378.25),Vector3(-2856,18,511)],["south",Vector3(-2901,46,485),Vector3(-2819,11,408)],["walk",board.to_global(Vector3(1,1.69,15)),board.to_global(Vector3(21,1.15,18))],["lookout",board.to_global(Vector3(14,4.8,11)),board.to_global(Vector3(23,0,19))],["pond",board.to_global(Vector3(36,2,34)),board.to_global(Vector3(22,.4,17))],["arrival",Vector3(-2544,15,-58),Vector3(-2562,13,-63)],["bank",Vector3(-2583,12,-93),Vector3(-2595,12,-72)],["glints",Vector3(-3119,20,267),Vector3(-3109,15,272)],["lagoon",Vector3(-3116,22,264),Vector3(-3098,14,279)],["clear",Vector3(-3085,20,247),Vector3(-3081,14,255)],["spring",Vector3(-3118,18.9,263),Vector3(-3040,20,276)],["ridge",Vector3(-3160,78,201),Vector3(-3094,15,282)],["water",Vector3(-3078,17.2,254),Vector3(-3046,17,273)],["park",Vector3(-990,29,209),Vector3(-1036,9,224)],["mayo",Vector3(-1130,82,255),Vector3(-1020,0,185)],["west",Vector3(-2710,104,50),Vector3(-2480,10,-160)],["under",Vector3(-2522,15,-97),Vector3(-2487,19,-185)],["deck",Vector3(-2472.61,20.8,-216.6),Vector3(-2487.33,20.6,-171.05)],["island",Vector3(-2535,27,-104),Vector3(-2533,12,-45)],["rapids",Vector3(-2860,23,-79),Vector3(-2583,11,-130)],["upstream",Vector3(-1610,13,25),Vector3(-2140,10,-170)]]:
		if shot[0]=="park":
			d.survey_stream.load_now(Vector3(-1030,8,188))
			await physics_frame
		if shot[0]=="west":
			d.survey_stream.load_now(Vector3(-2480,12,-180))
			await physics_frame
		d.update_daylight(shot[1])
		d.camera.look_at_from_position(shot[1],shot[2])
		for j in 6:await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output+prefix+"_"+shot[0]+".png")
		print("Captured ",shot[0])
	quit()





