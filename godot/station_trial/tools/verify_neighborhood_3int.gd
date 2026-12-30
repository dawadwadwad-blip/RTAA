extends SceneTree
## Neighborhood 3-intersection traffic verifier & 5-minute continuous drive benchmark
## Corridor: Church Hill North 21st St (E Franklin -> E Grace -> E Broad)
## Tests: two-way lanes, 3 connected intersections, stop/yield behavior, pedestrian safety,
## blocked intersections, blocked-lane recovery, vehicle recycling, distance-based despawn/respawn,
## deterministic ART-04 model variety, and steady-state sim step timings.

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

	var config_ok: bool = (car.intersections_by_id.size() == 3 and car.routes.size() == 2 and car.vehicles.size() == 4)
	var traffic_ref_ok: bool = (ped.traffic_ref == car)

	var p_franklin := Vector3(-227.36, 26.0, -73.54)
	var p_grace := Vector3(-150.34, 26.0, -168.75)
	var p_broad := Vector3(-74.95, 26.0, -263.63)
	var corridor_dir := (p_broad - p_franklin).normalized()

	# Warm GIS layers across all 3 intersections
	world.get_node("GISLayers").load_now(p_franklin)
	world.get_node("GISLayers").load_now(p_grace)
	world.get_node("GISLayers").load_now(p_broad)

	var camera := world.get_viewport().get_camera_3d()
	camera.look_at_from_position(p_grace + Vector3(0.0, 2.5, 0.0), p_grace + corridor_dir * 12.0)

	# 1. Continuous 5-minute drive (300 s @ 30 Hz = 9000 ticks)
	var dt := 1.0 / 30.0
	var all_ms: Array[float] = []
	var steady_ms: Array[float] = []
	var steady_car_ms: Array[float] = []
	var steady_ped_ms: Array[float] = []
	var models_seen := {}
	var nb_seen := false
	var sb_seen := false
	var hulls_ok := true
	var ped_layers_ok := true
	var crosser_crossed_any := false
	var max_visible_vehicles := 0
	var max_speed_seen := 0.0

	for i in range(9000):
		if i % 10 == 0:
			await physics_frame
		# Smoothly patrol player focus between Franklin, Grace, and Broad (5-minute drive)
		var phase := sin(float(i) * dt * 0.06)
		var focus := p_grace + corridor_dir * (phase * 70.0)
		camera.look_at_from_position(focus + Vector3(0.0, 3.0, 0.0), focus + corridor_dir * 18.0)

		var t0 := Time.get_ticks_usec()
		ped.update_population(dt, focus)
		var t1 := Time.get_ticks_usec()
		car.update_traffic(dt, driver, focus)
		var t2 := Time.get_ticks_usec()

		var p_ms := float(t1 - t0) / 1000.0
		var c_ms := float(t2 - t1) / 1000.0
		var tot_ms := float(t2 - t0) / 1000.0
		all_ms.append(tot_ms)
		if i >= 12:
			steady_ms.append(tot_ms)
			steady_ped_ms.append(p_ms)
			steady_car_ms.append(c_ms)

		var vis_now := 0
		for v: Dictionary in car.vehicles:
			var node: Node3D = v.node
			if node.visible:
				vis_now += 1
				models_seen[String(v.active_model)] = true
				if String(v.direction) == "northbound":
					nb_seen = true
				elif String(v.direction) == "southbound":
					sb_seen = true
				if (v.collider as AnimatableBody3D).collision_layer != 1:
					hulls_ok = false
				max_speed_seen = maxf(max_speed_seen, float(v.speed))
		max_visible_vehicles = maxi(max_visible_vehicles, vis_now)

		if i == 30:
			for w in ped.walkers:
				if w.collision_layer != 1:
					ped_layers_ok = false
			for cw: Dictionary in ped.crossers:
				if (cw.walker as CharacterBody3D).collision_layer != 1:
					ped_layers_ok = false
		for cw: Dictionary in ped.crossers:
			if cw.state == &"cross" or int(cw.crossings) > 0:
				crosser_crossed_any = true

	var status_after_5min: Dictionary = car.route_status()
	var recycling_ok := int(status_after_5min.total_completions) >= 6 and int(status_after_5min.total_respawns) >= 4
	var stops_ok := int(status_after_5min.total_intersection_stops) >= 18
	var variety_ok := models_seen.size() >= 3

	# Reset crosswalk states before isolated vehicle-only tests
	for cw: Dictionary in ped.crossers:
		cw.state = &"wait"
		cw.wait = 0.0
	# 2. Explicit blocked-intersection test (player truck staged inside N 21st x E Grace)
	var saved_body_pos: Vector3 = driver.body.global_position
	var lead: Dictionary = car.vehicles[0]
	var grace_stop: Dictionary = {}
	var grace_idx := -1
	for idx in range(lead.stops.size()):
		if String(lead.stops[idx].id) == "n21_grace":
			grace_stop = lead.stops[idx]
			grace_idx = idx
			break
	var held_at_blocked_int := false
	var released_after_int_clear := false
	if grace_idx >= 0:
		driver.body.global_position = grace_stop.center
		car._reset_vehicle(lead, 0.0)
		var lead_node: Node3D = lead.node
		lead_node.show()
		(lead.collider as AnimatableBody3D).collision_layer = 1
		# Mark prior stop (Franklin) cleared so we test Grace directly
		for j in range(grace_idx):
			lead.cleared[j] = true
		lead.travel = float(grace_stop.stop_at) - 10.0
		lead_node.global_position = lead.start + lead.axis * float(lead.travel)
		held_at_blocked_int = true
		for i in range(240):
			car._step_vehicle(lead, dt, driver)
			if float(lead.travel) > float(grace_stop.stop_at) + 0.15:
				held_at_blocked_int = false
				break
		driver.body.global_position = saved_body_pos
		for i in range(240):
			car._step_vehicle(lead, dt, driver)
			if float(lead.travel) > float(grace_stop.stop_at) + 1.5:
				released_after_int_clear = true
				break
	var blocked_int_ok := held_at_blocked_int and released_after_int_clear

	# 3. Explicit blocked-lane recovery test
	var blocker_body := StaticBody3D.new()
	blocker_body.collision_layer = 1
	var bshape := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(2.4, 2.0, 2.4)
	bshape.shape = bbox
	blocker_body.add_child(bshape)
	var block_pos: Vector3 = lead.start + lead.axis * 12.0
	var bh: float = driver.road_height(block_pos)
	block_pos.y = (bh if is_finite(bh) else p_franklin.y) + 1.0
	world.add_child(blocker_body)
	blocker_body.global_position = block_pos
	await physics_frame
	await physics_frame

	car._reset_vehicle(lead, 0.0)
	(lead.node as Node3D).show()
	(lead.collider as AnimatableBody3D).collision_layer = 1
	for j in range(lead.cleared.size()):
		lead.cleared[j] = true
	var stopped_before_blocker := true
	for i in range(180):
		car._step_vehicle(lead, dt, driver)
		if float(lead.travel) > 11.4:
			stopped_before_blocker = false
			break
	blocker_body.queue_free()
	await physics_frame
	await physics_frame
	var recovered_after_unblock := false
	for i in range(300):
		car._step_vehicle(lead, dt, driver)
		if float(lead.travel) > 15.0:
			recovered_after_unblock = true
			break
	var block_recovery_ok := stopped_before_blocker and recovered_after_unblock

	# 4. Explicit pedestrian crossing safety test at N 21st x E Grace
	var crossing_safe := false
	if ped.crosser != null and not ped.crossers.is_empty():
		var grace_cw: Dictionary = {}
		for cw: Dictionary in ped.crossers:
			if String(cw.id) == "n21_grace":
				grace_cw = cw
				break
		if not grace_cw.is_empty():
			grace_cw.state = &"wait"
			grace_cw.wait = 0.0
			(grace_cw.walker as CharacterBody3D).global_position = grace_cw.a
			(lead.node as Node3D).global_position = grace_cw.center
			(lead.node as Node3D).show()
			(lead.collider as AnimatableBody3D).collision_layer = 1
			var held_safe := true
			for i in range(60):
				ped._update_crosser(grace_cw, dt, p_grace + Vector3(20.0, 0.0, 0.0))
				if grace_cw.state == &"cross":
					held_safe = false
					break
			(lead.node as Node3D).hide()
			(lead.collider as AnimatableBody3D).collision_layer = 0
			var resumed_safe := false
			for i in range(60):
				ped._update_crosser(grace_cw, dt, p_grace + Vector3(20.0, 0.0, 0.0))
				if grace_cw.state == &"cross":
					resumed_safe = true
					break
			crossing_safe = held_safe and resumed_safe

	# 5. Explicit distance-based despawn and respawn test
	var far_focus := p_grace + Vector3(260.0, 0.0, 260.0) # > 205 m despawn radius
	car.update_traffic(dt, driver, far_focus)
	ped.update_population(dt, far_focus)
	var despawn_vis := 0
	for v: Dictionary in car.vehicles:
		if (v.node as Node3D).visible:
			despawn_vis += 1
	var despawn_ok: bool = (despawn_vis == 0 and ped.walkers.is_empty() and ped.crossers.is_empty())

	for v: Dictionary in car.vehicles:
		v.respawn_delay = 0.0
	car.update_traffic(dt, driver, p_grace)
	ped.update_population(dt, p_grace)
	var respawn_vis := 0
	for v: Dictionary in car.vehicles:
		if (v.node as Node3D).visible:
			respawn_vis += 1
	var distance_recycle_ok: bool = despawn_ok and respawn_vis >= 1 and ped.walkers.size() == 2 and ped.crossers.size() == 3

	all_ms.sort()
	steady_ms.sort()
	steady_car_ms.sort()
	steady_ped_ms.sort()

	var ok: bool = config_ok and traffic_ref_ok and nb_seen and sb_seen and hulls_ok and ped_layers_ok \
		and crosser_crossed_any and recycling_ok and stops_ok and variety_ok \
		and blocked_int_ok and block_recovery_ok and crossing_safe and distance_recycle_ok

	var report := {
		"passed": ok,
		"corridor_id": car.corridor_id,
		"simulated_seconds": 300.0,
		"ticks": 9000,
		"config_ok": config_ok,
		"traffic_ref_ok": traffic_ref_ok,
		"intersections": car.intersections_by_id.size(),
		"routes": car.routes.size(),
		"nb_seen": nb_seen,
		"sb_seen": sb_seen,
		"max_visible_vehicles": max_visible_vehicles,
		"hulls_ok": hulls_ok,
		"ped_layers_ok": ped_layers_ok,
		"crosser_crossed_any": crosser_crossed_any,
		"models_seen": models_seen.keys(),
		"variety_ok": variety_ok,
		"max_speed_mps": snappedf(max_speed_seen, 0.01),
		"route_status": status_after_5min,
		"recycling_ok": recycling_ok,
		"stops_ok": stops_ok,
		"blocked_int_held": held_at_blocked_int,
		"blocked_int_released": released_after_int_clear,
		"blocked_int_ok": blocked_int_ok,
		"stopped_before_blocker": stopped_before_blocker,
		"recovered_after_unblock": recovered_after_unblock,
		"block_recovery_ok": block_recovery_ok,
		"crossing_safe": crossing_safe,
		"despawn_ok": despawn_ok,
		"distance_recycle_ok": distance_recycle_ok,
		"sim_step_ms_all": _stats(all_ms),
		"sim_step_ms_steady": _stats(steady_ms),
		"car_ms_steady": _stats(steady_car_ms),
		"ped_ms_steady": _stats(steady_ped_ms),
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

func _stats(arr: Array[float]) -> Dictionary:
	var n := arr.size()
	if n == 0:
		return {"mean": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
	var sum := 0.0
	for v in arr:
		sum += v
	return {
		"mean": snappedf(sum / float(n), 0.001),
		"p50": snappedf(arr[int(n * 0.50)], 0.001),
		"p95": snappedf(arr[int(n * 0.95)], 0.001),
		"p99": snappedf(arr[int(n * 0.99)], 0.001),
		"max": snappedf(arr[n - 1], 0.001),
	}
