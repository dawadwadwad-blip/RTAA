extends SceneTree
## Five paths across the 10th Street pavement and its joins to Broad and Capitol.
func _initialize():
	run.call_deferred()
func run():
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	driver.on_foot=true
	var stream = world.get_node("GISLayers")
	stream.load_now(Vector3(-975,49,-936))
	driver.facades.set_focus(Vector3(-975,49,-936))
	await physics_frame
	await physics_frame
	var state = world.get_world_3d().direct_space_state
	var missed := 0
	var jumps := 0
	for route in [[Vector2(-39,-34),Vector2(-39,44)],[Vector2(-31,-34),Vector2(-31,36)],[Vector2(-40,-25),Vector2(31,-25)],[Vector2(-46,22),Vector2(29,22)],[Vector2(-46,27),Vector2(29,27)]]:
		var last = null
		var largest := 0.0
		for j in 401:
			var q: Vector2 = route[0].lerp(route[1],j/400.0)
			var p=Vector3(-975.335+0.785*q.x-0.62*q.y,54,-936.61+0.62*q.x+0.785*q.y)
			var h=state.intersect_ray(PhysicsRayQueryParameters3D.create(p,p-Vector3.UP*15,17))
			if h.is_empty():
				missed+=1
				if missed<4: print("miss ",q)
				continue
			if last!=null:
				var rise: float = absf(last-h.position.y)
				largest=maxf(largest,rise)
				if rise>0.17:
					jumps+=1
					if jumps<10: print("jump ",q," ",last," ",h.position.y)
			last=h.position.y
		print(route," max step ",largest)
	print("Old City Hall samples 2005 misses ",missed," jumps ",jumps)
	quit(int(missed+jumps>0))
