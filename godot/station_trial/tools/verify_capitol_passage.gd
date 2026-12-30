extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var site
	var walker
	var isolated := "--isolated" in OS.get_cmdline_user_args()
	if isolated:
		var stream := preload("res://tools/gis_pilot_stream.gd").new()
		stream.name = "GISLayers"
		root.add_child(stream)
		var campus := Node3D.new()
		root.add_child(campus)
		site = preload("res://tools/capitol_passage.gd").new()
		campus.add_child(site)
		walker = preload("res://on_foot.gd").new(preload("res://assets/ren/ren.glb"))
		walker.collision_mask = 15
		root.add_child(walker)
	else:
		var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
		root.add_child(world)
		var driver = world.get_node("FreeDrive")
		if not driver.has_signal("session_ready"):
			quit(1)
			return
		await driver.session_ready
		driver.set_physics_process(false)
		driver.on_foot = true
		site = world.get_node("VCUHealthCampus/CapitolPassage")
		world.get_node("GISLayers").load_now(site.global_position)
		walker = driver.walker
	var start_z := 10. if isolated else 14.
	walker.step_out(site.to_global(Vector3(0,0,start_z)),0)
	await physics_frame
	await physics_frame
	for sign_dir:float in [1,-1]:
		var reached := false
		for i in 2800:
			await physics_frame
			walker.walk_direction(1./60.,site.forward*sign_dir,3.5)
			site.cross_sill(walker)
			var pos:Vector3 = site.to_local(walker.global_position)
			if (sign_dir>0 and pos.z< -118 and absf(pos.y+59.14)<.25) or (sign_dir<0 and pos.z>start_z-1 and absf(pos.y)<1):
				reached = true
				print("Reached ",pos)
				break
		if not reached:
			push_error("Blocked at "+str(site.to_local(walker.global_position)))
			quit(1)
			return
	print("PASS Bank Street round trip")
	# Check each gallery and wing from the central aisle using the player capsule.
	for side:float in [-1,1]:
		for route in [[Vector3(0,0,2),Vector3(28.6*side,0,2),Vector3(0,0,2)],
				[Vector3(0,0,12.5),Vector3(9.42*side,0,12.5),Vector3(9.42*side,6.82,-7),
				Vector3(9.42*side,0,12.5)]]:
			var start:Vector3 = site.to_global(site.hall*route[0])
			walker.step_out(start+Vector3.UP*.12,0)
			walker.velocity = Vector3.ZERO
			for dest:Vector3 in route.slice(1):
				var goal:Vector3 = site.to_global(site.hall*dest)
				for i in 750:
					await physics_frame
					var delta:Vector3 = goal-walker.global_position
					delta.y = 0
					if delta.length()<.15: break
					walker.walk_direction(1./60.,delta.normalized(),3.5)
				var at:Vector3 = site.hall.affine_inverse()*site.to_local(walker.global_position)
				print("Goal ",dest," reached ",at)
				if goal.distance_to(walker.global_position)>.38:
					push_error("Blocked Capitol route")
					quit(1)
					return
	print("PASS wings and upper galleries")
	quit()
