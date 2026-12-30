extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	var w = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d = w.get_node("FreeDrive")
	await d.session_ready
	d.survey_stream.load_now(Vector3(-1000,0,20))
	await physics_frame
	await physics_frame
	d.on_foot = true
	d.walk_yaw = 0
	d.walker.step_out(Vector3(-1000,9,-35),0)
	if "--play" in OS.get_cmdline_user_args():
		d.update_walk_camera()
		return
	Input.action_press("gas")
	for j in 850:
		await physics_frame
		if j%100==0: print("walking ",d.walker.position)
		if d.walker.position.z>13: break
	Input.action_release("gas")
	print("tip ",d.walker.position)
	Input.action_press("kayak")
	await physics_frame
	Input.action_release("kayak")
	for j in 105: await physics_frame
	print("launch ",d.river.afloat," ",d.river.boat.position)
	if not d.river.afloat: quit(1); return
	for i in [1,0]:
		Input.action_press("gas")
		for j in 1600:
			var diff: Vector3 = d.river.DOCKS[i]-d.river.boat.position
			if diff.length()<4.0: break
			var turn := wrapf(atan2(diff.x,diff.z)-d.river.yaw,-PI,PI)
			Input.action_release("left")
			Input.action_release("right")
			Input.action_press("left" if turn>0 else "right",minf(absf(turn)*5,1))
			await physics_frame
		Input.action_release("gas")
		Input.action_release("left")
		Input.action_release("right")
		print("target ",i," ",d.river.boat.position)
		if d.river.nearby()!=i: quit(1); return
		Input.action_press("kayak")
		await physics_frame
		Input.action_release("kayak")
		await physics_frame
		print("land ", d.river.afloat,d.walker.position)
		if d.river.afloat: quit(1); return
		Input.action_press("gas")
		for j in 760: await physics_frame
		Input.action_release("gas")
		print("bank ",d.walker.position)
		if d.walker.position.y<8 or (i==0 and d.walker.position.z>-24) or (i==1 and d.walker.position.z<165): quit(1); return
		if i==1:
			Input.action_press("brake")
			for j in 810:
				await physics_frame
				if d.walker.position.z<130: break
			Input.action_release("brake")
			Input.action_press("kayak")
			await physics_frame
			Input.action_release("kayak")
			for j in 105: await physics_frame
			if not d.river.afloat: quit(1); return
	print("RIVER ACCESS PASS")
	quit()
