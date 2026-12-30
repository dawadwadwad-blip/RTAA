extends SceneTree
## Downward collision checks between the three entrance sills and existing lanes.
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
	stream.load_now(Vector3(-741,48,-994))
	driver.facades.set_focus(Vector3(-741,48,-994))
	await physics_frame
	await physics_frame
	var state = world.get_world_3d().direct_space_state
	var failed := 0
	for route in [
		[Vector3(-765.585,0,-990.235),Vector3(41.25,0,32.25),[Vector2(-6.7,1.01),Vector2(-6.7,13.2)]],
		[Vector3(-765.585,0,-990.235),Vector3(41.25,0,32.25),[Vector2(4.84,1.01),Vector2(4.84,13.2)]],
		[Vector3(-651.93,0,-1021.735),Vector3(-34.18,0,42.75),[Vector2(0,1.1),Vector2(0,8),Vector2(-11.5,10),Vector2(-11.5,25)]]]:
		var axis: Vector3 = route[1].normalized()
		var xf := Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),route[0])
		var prev = null
		var jump := 0.0
		var misses := 0
		var samples := 0
		for j in range(1,route[2].size()):
			var a: Vector2 = route[2][j-1]
			var b: Vector2 = route[2][j]
			var count := ceili(a.distance_to(b)/0.18)
			for k in count+1:
				var p := a.lerp(b,float(k)/count)
				var q := xf*Vector3(p.x,65,p.y)
				var hit=state.intersect_ray(PhysicsRayQueryParameters3D.create(q,q-Vector3.UP*39,17))
				samples+=1
				if hit.is_empty():
					misses+=1
					continue
				if prev!=null: jump=maxf(jump,absf(hit.position.y-prev))
				prev=hit.position.y
		print("Entrance ",route[2][0]," samples ",samples," misses ",misses," largest change ",jump)
		if misses or jump>0.17: failed+=1
	quit(failed)
