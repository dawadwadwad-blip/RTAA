extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d=w.get_node("FreeDrive")
	var play="--play" in OS.get_cmdline_user_args()
	if not play:d.campaign_path="user://mayo_play_test.json"
	root.add_child(w)
	await d.session_ready
	var park=d.river.play_park
	d.survey_stream.load_now(Vector3(-1030,8,210))
	await physics_frame
	await physics_frame
	d.on_foot=true
	d.walk_yaw=0
	d.walker.step_out(Vector3(-1000,8.68,169),0)
	if play:
		d.walk_yaw=-1.22
		d.walker.step_out(Vector3(-1013,9.2,204),d.walk_yaw)
		d.update_walk_camera()
		return
	for target in [Vector3(-1001,8.6,203),Vector3(-1015,9.1,203)]+park.pads:
		Input.action_press("gas")
		for i in 900:
			var diff=target-d.walker.position
			if Vector2(diff.x,diff.z).length()<.51:break
			d.walk_yaw=atan2(diff.x,diff.z)
			await physics_frame
			if i==899 or d.walker.position.y<7.:
				print("BLOCKED ",d.walker.position," to ",target)
				quit(1)
				return
		print("Mayo ",d.walker.position," next ",park.next)
	Input.action_release("gas")
	if not is_finite(park.best):
		quit(1)
		return
	print("MAYO PARK PASS ",park.best)
	quit()

