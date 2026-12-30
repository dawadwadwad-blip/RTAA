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
	var vehicles: Array = car.vehicles
	if vehicles.is_empty():
		push_error("Expanded traffic has no vehicles")
		quit(1)
		return
	var focus := Vector3(-248, 28, -169)
	world.get_node("GISLayers").load_now(focus)
	var camera := world.get_viewport().get_camera_3d()
	var heading: Vector3 = (vehicles[0] as Dictionary).axis
	camera.look_at_from_position(focus, focus + heading * 8.0)
	var speed_limit := float(car.config.get("target_speed_mps", 5.0)) + 0.01
	var hull_mismatches := 0
	var maximum_walkers := 0
	var max_speed := 0.0
	var initial_crossings := 0
	for entry: Dictionary in driver.ambient.crossers:
		initial_crossings += int(entry.crossings)
	for tick in range(18000):
		await physics_frame
		driver.ambient.update_population(1.0 / 60.0, focus)
		car.update_traffic(1.0 / 60.0, driver, focus)
		for v: Dictionary in vehicles:
			var node: Node3D = v.node
			var body: AnimatableBody3D = v.collider
			# Near vehicles (lod 0) carry the solid hull unless a spawn is deferred.
			var expect_hull: bool = node.visible and int(v.lod) == 0 and not bool(v.collision_deferred)
			if expect_hull:
				if body.collision_layer != 1:
					hull_mismatches += 1
			elif body.collision_layer != 0:
				hull_mismatches += 1
			max_speed = maxf(max_speed, float(v.speed))
		maximum_walkers = maxi(maximum_walkers, driver.ambient.walkers.size())
	var completions := int(car.total_completions)
	var respawns := int(car.total_respawns)
	var crosser_crossings := -initial_crossings
	for entry: Dictionary in driver.ambient.crossers:
		crosser_crossings += int(entry.crossings)
	var passed := completions >= 6 and respawns >= 6 and hull_mismatches == 0 and maximum_walkers == 2 and crosser_crossings > 0 and max_speed <= speed_limit
	var result := {"passed":passed,"physics_frames":18000,"simulated_seconds":300,
		"route_scope":"all_active","completed_passes":completions,"spawn_events":respawns,
		"hull_visibility_mismatches":hull_mismatches,"maximum_pedestrians":maximum_walkers,
		"crosser_crossings":crosser_crossings,"maximum_speed_mps":max_speed,"speed_limit_mps":speed_limit,
		"total_intersection_stops":car.total_intersection_stops,
		"total_gridlock_recoveries":car.total_gridlock_recoveries,"vehicles":vehicles.size()}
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
