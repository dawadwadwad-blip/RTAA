extends SceneTree
func _initialize():
	run.call_deferred()

func run():
	var w=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d=w.get_node("FreeDrive")
	var play="--play" in OS.get_cmdline_user_args()
	if not play:d.campaign_path="user://belle_test_only.json"
	root.add_child(w)
	await d.session_ready
	var r=d.river
	var route=r.crossing.trail.duplicate()
	var ridge="--ridge" in OS.get_cmdline_user_args()
	if ridge:
		route.clear()
		for id in [281467412,-1304198825,-281467415,281467394]:
			var points=r.crossing.Profile.TRACKS[absi(id)].duplicate()
			if id<0:points.reverse()
			for pt in points:
				var p=Vector3(pt[0],r.crossing.ground(pt[0],pt[1]),pt[1])
				if route.is_empty() or p.distance_to(route[-1])>.8:route.append(p)
	if "--spring" in OS.get_cmdline_user_args():
		route=PackedVector3Array([Vector3(-3117.34,17.79,253.17)])
	if "--boardwalk" in OS.get_cmdline_user_args():
		var walk=r.crossing.get_node("QuarrySpring/QuarryWalk")
		route.clear()
		for point in walk.ROUTE:route.append(walk.to_global(point))
	var rocks=r.crossing.dry_rocks
	if "--rocks" in OS.get_cmdline_user_args():
		route.clear()
		for point in rocks.WALK:
			route.append(Vector3(point.x,rocks.height(point),point.y))
	if "--south" in OS.get_cmdline_user_args():
		route.clear()
		for i in 9:route.append(rocks.START.lerp(rocks.END,i/8.))
	d.survey_stream.load_now(route[0])
	await physics_frame
	await physics_frame
	d.on_foot=true
	d.walk_yaw=1.16 if "--spring" in OS.get_cmdline_user_args() else PI*.5
	d.walker.step_out(route[0]+Vector3.UP*.13,d.walk_yaw)
	d.update_walk_camera()
	if play:return
	if "--trail" in OS.get_cmdline_user_args():
		d.walker.animation.get_parent().hide()
		r.launch()
		r.boat.position=Vector3(-2550,9.94,-97.65)
		r.yaw=0.
		Input.action_press("kayak")
		await physics_frame
		Input.action_release("kayak")
		for k in 15:await physics_frame
		print("Island landing ",d.walker.position)
		if r.afloat or d.walker.position.y<10.:
			quit(1)
			return
		route=PackedVector3Array([d.walker.position])
		for pt in r.crossing.Profile.LOOP:
			route.append(Vector3(pt[0],pt[1]+.12,pt[2]))
	for leg in 2:
		if leg==1 and (ridge or "--trail" in OS.get_cmdline_user_args()):break
		for i in range(1,route.size()):
			Input.action_press("gas")
			for j in 1700:
				var diff=route[i]-d.walker.position
				if Vector2(diff.x,diff.z).length()<.42:break
				d.walk_yaw=atan2(diff.x,diff.z)
				await physics_frame
				if j==1699 or d.walker.position.y<10.:
					print("WALK BLOCKED at ",d.walker.position," heading to ",route[i])
					quit(1)
					return
			Input.action_release("gas")
			print("Walk ",i," ",d.walker.position)
			if abs(d.walker.position.y-route[i].y)>(1.25 if ridge else .6):
				print("Unexpected floor height")
				quit(1)
				return
			for k in (0 if ridge else 12):await physics_frame
		route.reverse()
	print("BELLE ISLE TRAIL PASS" if "--trail" in OS.get_cmdline_user_args() else "BELLE ISLE WALK PASS")
	quit()

