extends SceneTree
## Five simulated minutes with the North 21st population and East Grace crossing.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	OS.set_environment("RVA_TRAFFIC_TRIAL", "1")
	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	var car: Node3D = driver.traffic
	if car == null or driver.ambient == null:
		push_error("Traffic trial or sidewalk population did not load")
		quit(1)
		return
	var focus := Vector3(-128, 28, -196)
	world.get_node("GISLayers").load_now(focus)
	var camera := world.get_viewport().get_camera_3d()
	var heading: Vector3 = car.axis
	camera.look_at_from_position(focus, focus + heading * 8.0)
	var completions := 0
	var respawns := 0
	var clearance_mismatches := 0
	var maximum_walkers := 0
	var max_speed := 0.0
	var completed := false
	var visible := false
	for tick in range(18000):
		await physics_frame
		driver.ambient.update_population(1.0 / 60.0, focus)
		car.update_traffic(1.0 / 60.0, driver, focus)
		if car.completed and not completed:
			completions += 1
			camera.look_at(focus + Vector3(-heading.z, 0, heading.x) * 10)
		elif not car.completed and completed:
			camera.look_at(focus + heading * 8.0)
		if car.visible and not visible:
			respawns += 1
		if car.visible != (car.collider.collision_layer == 1):
			clearance_mismatches += 1
		completed = car.completed
		visible = car.visible
		maximum_walkers = maxi(maximum_walkers, driver.ambient.walkers.size())
		max_speed = maxf(max_speed, car.speed)
	var passed := completions >= 6 and respawns >= 6 and clearance_mismatches == 0 and maximum_walkers == 2 and max_speed <= 5.01
	var result := {"passed":passed,"physics_frames":18000,"simulated_seconds":300,
		"completed_passes":completions,"spawn_events":respawns,"hull_visibility_mismatches":clearance_mismatches,
		"maximum_pedestrians":maximum_walkers,"maximum_speed_mps":max_speed}
	var target := OS.get_environment("RVA_TRAFFIC_REPORT")
	if not target.is_empty():
		var file := FileAccess.open(target, FileAccess.WRITE)
		if file == null:
			push_error("Could not write traffic soak report")
			quit(1)
			return
		file.store_string(JSON.stringify(result, "  "))
	print(("PASS" if passed else "FAIL") + ": " + JSON.stringify(result))
	world.queue_free()
	await process_frame
	quit(0 if passed else 1)
