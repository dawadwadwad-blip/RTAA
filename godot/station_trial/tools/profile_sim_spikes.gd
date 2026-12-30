extends SceneTree
## Isolates the ~397 ms simulation-step spike seen in verify_r_tr_02.gd:
## separates tick 0 (initialization) from ticks 1..1199 (steady-state),
## and attributes cost between ambient_pedestrians.update_population and ambient_traffic.update_traffic.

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

	var focus := Vector3(-128, 28, -196)
	world.get_node("GISLayers").load_now(focus)
	var camera := world.get_viewport().get_camera_3d()
	camera.look_at_from_position(focus, focus + car.axis * 8.0)

	var dt := 1.0 / 30.0
	var spikes: Array[Dictionary] = []
	var steady_total: Array[float] = []
	var steady_ped: Array[float] = []
	var steady_car: Array[float] = []
	var tick0 := {}

	for i in range(1200):
		if i % 6 == 0:
			await physics_frame
		var t0 := Time.get_ticks_usec()
		ped.update_population(dt, focus)
		var t1 := Time.get_ticks_usec()
		car.update_traffic(dt, driver, focus)
		var t2 := Time.get_ticks_usec()

		var ped_ms := float(t1 - t0) / 1000.0
		var car_ms := float(t2 - t1) / 1000.0
		var total_ms := float(t2 - t0) / 1000.0

		if i == 0:
			tick0 = {"tick": 0, "total_ms": total_ms, "ped_ms": ped_ms, "car_ms": car_ms}
		else:
			steady_total.append(total_ms)
			steady_ped.append(ped_ms)
			steady_car.append(car_ms)
		if total_ms >= 15.0:
			spikes.append({
				"tick": i,
				"total_ms": snappedf(total_ms, 0.001),
				"ped_ms": snappedf(ped_ms, 0.001),
				"car_ms": snappedf(car_ms, 0.001),
				"car_visible": car.visible,
				"opp_visible": (car._opp_root != null and car._opp_root.visible),
				"walkers": ped.walkers.size(),
			})

	steady_total.sort()
	steady_ped.sort()
	steady_car.sort()
	var n := steady_total.size()
	var sum_t := 0.0
	for v in steady_total:
		sum_t += v
	var report := {
		"tick0_init": tick0,
		"steady_state_ticks": n,
		"steady_total_ms": {
			"mean": snappedf(sum_t / maxf(float(n), 1.0), 0.001),
			"p50": snappedf(steady_total[int(n * 0.50)], 0.001),
			"p95": snappedf(steady_total[int(n * 0.95)], 0.001),
			"p99": snappedf(steady_total[int(n * 0.99)], 0.001),
			"max": snappedf(steady_total[n - 1], 0.001),
		},
		"steady_ped_ms": {
			"p50": snappedf(steady_ped[int(n * 0.50)], 0.001),
			"p99": snappedf(steady_ped[int(n * 0.99)], 0.001),
			"max": snappedf(steady_ped[n - 1], 0.001),
		},
		"steady_car_ms": {
			"p50": snappedf(steady_car[int(n * 0.50)], 0.001),
			"p99": snappedf(steady_car[int(n * 0.99)], 0.001),
			"max": snappedf(steady_car[n - 1], 0.001),
		},
		"spikes_over_15ms": spikes,
	}
	var out_path := OS.get_environment("RVA_SPIKE_REPORT")
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "  "))
	print("SPIKE_PROFILE: " + JSON.stringify(report))
	world.queue_free()
	await process_frame
	quit(0)
