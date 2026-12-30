extends SceneTree
## R-TR-02 traffic quality gate on North 21st St x East Grace St:
## - Two-way traffic lifecycle & collision hulls
## - Explicit vehicle yielding (truck + on-foot player in intersection)
## - Explicit pedestrian crossing safety (curb hold when car near, car yield when crossing)
## - Explicit blocked-lane recovery (stop behind blocker, resume when cleared)
## - Frame-time benchmark JSON export (RVA_TRAFFIC_REPORT)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	var car: Node3D = driver.traffic
	var ped: Node3D = driver.ambient
	if car == null or ped == null:
		push_error("Traffic or pedestrians failed to load by default")
		quit(1)
		return
	if ped.traffic_ref != car:
		push_error("ambient.traffic_ref is not linked to driver.traffic")
		quit(1)
		return

	var focus := Vector3(-128, 28, -196)
	world.get_node("GISLayers").load_now(focus)
	var camera := world.get_viewport().get_camera_3d()
	camera.look_at_from_position(focus, focus + car.axis * 8.0)

	var nb_seen := false
	var sb_seen := false
	var nb_hull_ok := true
	var sb_hull_ok := true
	var crosser_crossed := false
	var max_walkers := 0
	var crosser_layer_ok := false
	var nb_completed := false
	var sb_completed := false
	var max_speed := 0.0

	# 1. General lifecycle & frame-time sample (40 simulated seconds)
	var dt := 1.0 / 30.0
	var step_ms: Array[float] = []
	for i in range(1200):
		if i % 6 == 0:
			await physics_frame
		var t0 := Time.get_ticks_usec()
		ped.update_population(dt, focus)
		car.update_traffic(dt, driver, focus)
		step_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		if car.visible:
			nb_seen = true
			if car.collider.collision_layer != 1:
				nb_hull_ok = false
		if car._opp_root != null and car._opp_root.visible:
			sb_seen = true
			if car._opp_collider.collision_layer != 1:
				sb_hull_ok = false
		if car.completed:
			nb_completed = true
		if car._opp_completed:
			sb_completed = true
		max_walkers = maxi(max_walkers, ped.walkers.size())
		max_speed = maxf(max_speed, car.speed)
		if ped.crosser != null:
			crosser_layer_ok = (ped.crosser.collision_layer == 1)
			if ped.cross_state == &"cross":
				crosser_crossed = true

	# 2. Explicit check: Vehicle yielding to player truck staged in intersection
	var saved_body_pos: Vector3 = driver.body.global_position
	var junction_center: Vector3 = car.START + car.axis * car.JUNCTION_DISTANCE
	driver.body.global_position = junction_center
	car.completed = false
	car.junction_cleared = false
	car.stopped_seconds = 0.0
	car.travel = 0.0
	car.speed = 0.0
	car.global_position = car.START
	car.show()
	car.collider.collision_layer = 1
	car._reset_opp()
	var held_at_junction := true
	for i in range(240): # 8 s
		car.update_traffic(dt, driver, focus)
		if car.travel > car.STOP_DISTANCE + 0.05:
			held_at_junction = false
			break
	driver.body.global_position = saved_body_pos
	var released_after_clear := false
	for i in range(180): # 6 s
		car.update_traffic(dt, driver, focus)
		if car.travel > car.STOP_DISTANCE + 1.0:
			released_after_clear = true
			break
	var yield_ok := held_at_junction and released_after_clear

	# 3. Explicit check: Pedestrian crossing safety (must NOT step off curb while car is near)
	var crossing_safe := true
	if ped.crosser != null:
		ped.cross_state = &"wait"
		ped.cross_wait = 0.0
		ped.crosser.global_position = ped.CROSS_A + Vector3.UP * 0.04
		car.global_position = ped.CROSS_CENTER
		car.show()
		car.collider.collision_layer = 1
		for i in range(60): # 2 s with car sitting right in crosswalk
			ped.update_population(dt, focus)
			if ped.cross_state == &"cross":
				crossing_safe = false
				break
		# Now clear the car and confirm pedestrian resumes crossing safely
		car.hide()
		car.collider.collision_layer = 0
		var crosser_resumed := false
		for i in range(60):
			ped.update_population(dt, focus)
			if ped.cross_state == &"cross":
				crosser_resumed = true
				break
		crossing_safe = crossing_safe and crosser_resumed
	else:
		crossing_safe = false

	# 4. Explicit check: Blocked-lane recovery
	var blocker_body := StaticBody3D.new()
	blocker_body.collision_layer = 1
	var bshape := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(2.4, 2.0, 2.4)
	bshape.shape = bbox
	blocker_body.add_child(bshape)
	var block_pos: Vector3 = car.START + car.axis * 9.0
	var bh: float = driver.road_height(block_pos)
	block_pos.y = (bh if is_finite(bh) else car.START.y) + 1.0
	world.add_child(blocker_body)
	blocker_body.global_position = block_pos
	await physics_frame
	await physics_frame

	car.completed = false
	car.junction_cleared = true
	car.stopped_seconds = 0.0
	car.travel = 0.0
	car.speed = 0.0
	car.global_position = car.START
	car.show()
	car.collider.collision_layer = 1
	var stopped_before_blocker := true
	for i in range(180): # 6 s
		car.update_traffic(dt, driver, focus)
		if car.travel > 8.6:
			stopped_before_blocker = false
			break
	blocker_body.queue_free()
	await physics_frame
	await physics_frame
	var recovered_after_unblock := false
	for i in range(300): # 10 s
		car.update_traffic(dt, driver, focus)
		if car.travel > 12.0:
			recovered_after_unblock = true
			break
	var block_recovery_ok := stopped_before_blocker and recovered_after_unblock

	step_ms.sort()
	var n := step_ms.size()
	var sum := 0.0
	for v in step_ms:
		sum += v
	var mean_ms := sum / maxf(float(n), 1.0)
	var p50_ms := step_ms[int(n * 0.50)] if n > 0 else 0.0
	var p95_ms := step_ms[int(n * 0.95)] if n > 0 else 0.0
	var p99_ms := step_ms[int(n * 0.99)] if n > 0 else 0.0
	var max_ms := step_ms[n - 1] if n > 0 else 0.0

	var ok := nb_seen and sb_seen and nb_hull_ok and sb_hull_ok and max_walkers == 2 \
		and crosser_layer_ok and nb_completed and sb_completed and yield_ok \
		and crossing_safe and block_recovery_ok and max_speed <= 5.01

	var report := {
		"passed": ok,
		"nb_seen": nb_seen,
		"sb_seen": sb_seen,
		"nb_completed": nb_completed,
		"sb_completed": sb_completed,
		"nb_hull_ok": nb_hull_ok,
		"sb_hull_ok": sb_hull_ok,
		"max_walkers": max_walkers,
		"crosser_layer_ok": crosser_layer_ok,
		"crosser_crossed": crosser_crossed,
		"yield_held_at_junction": held_at_junction,
		"yield_released_after_clear": released_after_clear,
		"yield_ok": yield_ok,
		"crossing_safe": crossing_safe,
		"stopped_before_blocker": stopped_before_blocker,
		"recovered_after_unblock": recovered_after_unblock,
		"block_recovery_ok": block_recovery_ok,
		"max_speed_mps": max_speed,
		"sim_step_ms": {"mean": mean_ms, "p50": p50_ms, "p95": p95_ms, "p99": p99_ms, "max": max_ms},
		"traffic_ref_linked": (ped.traffic_ref == car),
	}
	var out_path := OS.get_environment("RVA_TRAFFIC_REPORT")
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "  "))
	print(("PASS: " if ok else "FAIL: ") + JSON.stringify(report))
	world.queue_free()
	await process_frame
	quit(0 if ok else 1)
