extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	var w = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d = w.get_node("FreeDrive")
	await d.session_ready
	d.set_physics_process(false)
	d.survey_stream.load_now(Vector3(-1000,0,20))
	await physics_frame
	await physics_frame
	for layer in w.find_children("*","CanvasLayer",true,false): layer.hide()
	for shot in [["mayo",Vector3(-910,72,270),Vector3(-1130,0,-25)],["falls",Vector3(-1114,16,90),Vector3(-1280,9,-20)],["launch",Vector3(-1000,3,21),Vector3(-1080,4,66)],["interstate",Vector3(-915,30,129),Vector3(-715,0,231)]]:
		d.update_daylight(shot[1])
		d.camera.look_at_from_position(shot[1],shot[2])
		for j in 3: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../../outputs/"+shot[0]+".png"))
	quit()
