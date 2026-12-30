extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	var car: Node3D = driver.traffic
	var p_broad := Vector3(-74.95, 26.0, -263.63)
	world.get_node("GISLayers").load_now(Vector3(-227.36, 26.0, -73.54))
	world.get_node("GISLayers").load_now(Vector3(-150.34, 26.0, -168.75))
	world.get_node("GISLayers").load_now(p_broad)
	await physics_frame
	for test in [[0, 264.6], [2, 44.1]]:
		var v: Dictionary = car.vehicles[test[0]]
		var t: float = test[1]
		var s: Vector3 = v.start
		var d: Vector3 = v.axis
		var at: Vector3 = s + d * t
		var f: float = driver.road_height(at + d * 1.35)
		var r: float = driver.road_height(at - d * 1.35)
		at.y = (f + r) * 0.5
		var q: PhysicsShapeQueryParameters3D = v.query
		q.transform = Transform3D(Basis.looking_at(d, Vector3.UP), at + Vector3.UP * 0.95)
		q.motion = d * 3.0
		var sp := car.get_world_3d().direct_space_state
		var cm := sp.cast_motion(q)
		var hits := sp.intersect_shape(q, 5)
		print("SLOT ", test[0], " @", t, "m road_h=(", f, ",", r, ") cast=", cm, " hits=", hits.map(func(h): return h.collider.name + "(L" + str(h.collider.collision_layer) + ")"))
	world.queue_free()
	await process_frame
	quit(0)
