extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d=w.get_node("FreeDrive")
	d.campaign_path="user://river_view_only.json"
	root.add_child(w)
	await d.session_ready
	d.set_physics_process(false)
	d.survey_stream.load_now(Vector3(-1000,0,20))
	await physics_frame
	await physics_frame
	for layer in w.find_children("*","CanvasLayer",true,false):layer.hide()
	var prefix=OS.get_cmdline_user_args()[0]
	var output=ProjectSettings.globalize_path("res://../../outputs/river-garden/")
	DirAccess.make_dir_recursive_absolute(output)
	d.river.set_process(false)
	d.river.elapsed=0.
	d.camera.position=Vector3(-995,3,20)
	d.river._process(0.)
	var phase=d.river.habitat.swimmers[0][2]
	d.river.elapsed=(TAU-phase)/.44
	d.camera.fov=57
	for shot in [["midstream",Vector3(-1008,6,67),Vector3(-1003,0,72)],["lee",Vector3(-2524,16,-212),Vector3(-2515,9,-207)],["manchester",Vector3(-1780,12,-100),Vector3(-1775,6,-92)],["headwater",Vector3(-2900,17,-120),Vector3(-2893,10,-117)],["marsh",Vector3(-993,2.1,24),Vector3(-982,1.25,21)],["cove",Vector3(-987,4.7,29),Vector3(-991,.6,23)],["landing",Vector3(-1000,3.6,15),Vector3(-993,.85,22)],["pool",Vector3(-994,4.1,22),Vector3(-990,.55,25)],["channel",Vector3(-995,8,40),Vector3(-1045,1,80)],["shoal",Vector3(-942,3.4,95),Vector3(-937,.8,106)],["falls",Vector3(-1114,16,90),Vector3(-1280,9,-20)]]:
		d.update_daylight(shot[1])
		d.camera.look_at_from_position(shot[1],shot[2])
		d.river._process(0.)
		for j in 6:await RenderingServer.frame_post_draw
		var image=root.get_texture().get_image()
		image.save_png(output+prefix+"_"+shot[0]+".png")
		print("Captured ",shot[0])
	if d.river.get("habitat")!=null:
		var garden=d.river.habitat
		print("Habitat ",garden.grass_batches," patches, ",garden.schools.size()," schools")
		for shot in [["otters",garden.swimmers[0][0],Vector3(-1.62,.82,2.37)],["egret",garden.pods[1][0],Vector3(-2.4,1.15,3.1)]]:
			for j in 5:
				var aim=shot[1].global_position
				d.camera.look_at_from_position(aim+shot[1].basis.orthonormalized()*shot[2],aim)
				d.river._process(0.)
				await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(output+prefix+"_"+shot[0]+".png")
		d.river.launch()
		d.river.boat.position=Vector3(-995.4,.85,31.)
		d.river.ren.show()
		d.river.afloat=true
		d.river.yaw=2.84
		for i in 96:
			d.river.advance(1./60.,1.,0.)
		var point=d.river.boat.position
		d.camera.look_at_from_position(point+Vector3(-.5,3.75,3.7),point+Vector3(.65,0,-.95))
		d.river._process(0.)
		for j in 6:await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output+prefix+"_kayak.png")
	quit()



