extends "res://tools/verify_pilot_opening.gd"
## Verify Church Hill drive-to-walk transition, approach visibility, walking line,
## return re-entry, and second parking pose on East Grace Street.

var mobility := {}


func verify() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await ticks(14)
	opening = driver.opening
	story = driver.story
	campaign = driver.campaign
	if not require(opening != null and not opening.spec.is_empty(), "Missing cooked Church Hill opening"):
		return
	var park_xz: Vector3 = opening.parking()
	var outward := Vector3(opening.spec.outward_xz[0], 0, opening.spec.outward_xz[1]).normalized()
	var west := Vector3(-outward.z, 0, outward.x).normalized()
	var east := -west
	var porch_pos: Vector3 = opening.contacts.porch.global_position

	# S2-655: Capture approach visibility from both East Grace travel directions.
	mobility.approach_visibility = []
	for dir_spec: Dictionary in [
		{"label": "westbound", "dir": west, "distances": [35.0, 15.0]},
		{"label": "eastbound", "dir": east, "distances": [35.0, 15.0]},
	]:
		var dir_vec: Vector3 = dir_spec.dir
		for dist: float in dir_spec.distances:
			var pos: Vector3 = park_xz - dir_vec * dist
			stream.load_now(pos)
			await ticks(4)
			var ground: float = driver.road_height(pos)
			if not require(is_finite(ground), "Missing road height on approach " + dir_spec.label):
				return
			var eye := Vector3(pos.x, ground + 1.45, pos.z)
			var los_porch := sight_blocked(eye, porch_pos + Vector3.UP * 1.4, driver.STREET_MASK)
			var sign_pos := Vector3(opening.spec.parking_sign[0], opening.spec.parking_sign[1], opening.spec.parking_sign[2])
			var los_sign := sight_blocked(eye, sign_pos + Vector3.UP * 1.4, driver.STREET_MASK)
			if dist == 15.0:
				await capture_driver_view("approach-%s-15m" % dir_spec.label, pos, dir_vec)
			mobility.approach_visibility.append({
				"direction": dir_spec.label,
				"distance_m": dist,
				"eye_xyz": vec_arr(eye),
				"porch_line_clear": not los_porch,
				"sign_line_clear": not los_sign,
			})

	# S2-657 / S2-659 / S2-661: Westbound stop at Birdie's curb, exit, walk to porch/work, return & drive.
	var wb := await exercise_stop("westbound_curb", park_xz, west, outward, porch_pos, true)
	if wb.is_empty():
		return
	mobility.westbound_stop = wb

	# S2-662: Second parking position — opposite (eastbound) lane ~12 m west of Birdie's curb.
	var second_xz: Vector3 = park_xz + west * 12.0 + outward * 3.0
	var eb := await exercise_stop("eastbound_opposite", second_xz, east, outward, porch_pos, false)
	if eb.is_empty():
		return
	mobility.eastbound_stop = eb

	mobility.passed = true
	var out_path := OS.get_environment("RVA_CHURCH_MOBILITY_REPORT")
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(mobility, "  ") + "\n")
	print("PASS: ", JSON.stringify(mobility))
	quit()


func position_truck(at: Vector3, ahead: Vector3) -> bool:
	driver.seat_driver()
	driver.set_physics_process(false)
	stream.load_now(at)
	await ticks(4)
	var ground: float = driver.road_height(at)
	if not require(is_finite(ground), "Church Hill parking approach lacks road support at " + str(at)):
		return false
	driver.body.position = Vector3(at.x, ground + 0.04, at.z)
	driver.yaw = atan2(ahead.x, ahead.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.update_drive_camera(1.0)
	driver.set_physics_process(true)
	await ticks(6)
	return true


func capture_driver_view(label: String, xz: Vector3, dir: Vector3) -> void:
	if not await position_truck(xz, dir):
		return
	await ticks(6)
	await capture_png(label)


func exercise_stop(label: String, stop_xz: Vector3, heading_dir: Vector3, outward: Vector3,
		porch_pos: Vector3, check_obstructed_fallback: bool) -> Dictionary:
	var approach_at: Vector3 = stop_xz - heading_dir * 8.0
	if not await position_truck(approach_at, heading_dir):
		return {}
	Input.action_press("gas")
	for tick in range(180):
		if driver.body.position.distance_to(Vector3(stop_xz.x, driver.body.position.y, stop_xz.z)) < 1.2:
			break
		await ticks(1)
	Input.action_release("gas")
	Input.action_press("brake")
	for tick in range(120):
		if absf(driver.speed) < 0.08:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(8)
	var parked: Vector3 = driver.body.global_position
	var truck_id: int = driver.body.get_instance_id()
	var four_wheels: bool = driver.road_supports(parked, driver.heading())
	if not require(four_wheels and absf(driver.speed) < 0.1, label + " lacked 4-wheel support or failed to stop"):
		return {}
	var door_left: Vector3 = driver.door_position(1.0)
	var door_right: Vector3 = driver.door_position(-1.0)
	if not require(door_left.is_finite() and door_right.is_finite(), label + " lacked two valid doors"):
		return {}
	await tap(&"vehicle_interact")
	await ticks(6)
	if not require(driver.on_foot, label + " failed normal exit"):
		return {}
	var exit_pos: Vector3 = driver.walker.global_position
	await capture_png(label + "-exit")
	var clearances := measure_clearances(exit_pos, parked, outward)
	var camera_clear := not sight_blocked(exit_pos + Vector3.UP * 1.4, driver.camera.global_position, driver.WALK_MASK)

	# Walk straight toward Birdie's porch and measure snags/jumps.
	var walk_target: Vector3 = porch_pos + outward * 0.9
	var walk_trace := await walk_monitored(walk_target, 900)
	if walk_trace.stuck:
		walk_trace.direct_snag = true
	var arrived_porch := Vector2(driver.walker.global_position.x - walk_target.x,
		driver.walker.global_position.z - walk_target.z).length() < 0.45
	await capture_png(label + "-porch")

	# If direct line snagged around the truck, walk around cab front and record both.
	var fallback_trace := {}
	if not arrived_porch:
		var front_clear: Vector3 = parked + driver.heading() * 2.8
		fallback_trace = await walk_monitored(front_clear, 450)
		var leg2 := await walk_monitored(walk_target, 600)
		arrived_porch = Vector2(driver.walker.global_position.x - walk_target.x,
			driver.walker.global_position.z - walk_target.z).length() < 0.45
		fallback_trace.leg2 = leg2
	if not require(arrived_porch, label + " could not reach Birdie's porch on foot"):
		return {}

	# Walk back to the truck exit point (via cab clearance if needed so we test real re-entry).
	var return_trace := await walk_monitored(exit_pos, 900)
	if driver.walker.global_position.distance_to(exit_pos) > 0.65:
		var around: Vector3 = parked + driver.heading() * 2.8
		await walk_monitored(around, 450)
		return_trace = await walk_monitored(exit_pos, 600)
	var back_dist: float = driver.walker.global_position.distance_to(exit_pos)
	if not require(back_dist < 0.65, label + " could not walk back beside door: " + str(back_dist)):
		return {}
	await tap(&"vehicle_interact")
	await ticks(6)
	if not require(not driver.on_foot and not driver.walker.visible and driver.body.get_instance_id() == truck_id,
			label + " failed re-entry into same truck"):
		return {}
	if not require(driver.camera.current and (driver.story == null or not driver.story.opened),
			label + " lost camera or focus on re-entry"):
		return {}
	var drive_start: Vector3 = driver.body.global_position
	Input.action_press("gas")
	await ticks(55)
	Input.action_release("gas")
	var driven_m: float = Vector2(driver.body.global_position.x - drive_start.x,
		driver.body.global_position.z - drive_start.z).length()
	if not require(driven_m >= 3.0 and driver.road_supports(driver.body.global_position, driver.heading()),
			label + " failed post-reentry drive control recovery: " + str(driven_m)):
		return {}
	await capture_png(label + "-recovered-drive")

	var obstructed_ok := true
	if check_obstructed_fallback:
		if not await position_truck(stop_xz, heading_dir):
			return {}
		var block := StaticBody3D.new()
		block.collision_layer = 1
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.7, 1.7, 0.7)
		shape.shape = box
		block.add_child(shape)
		world.add_child(block)
		block.global_position = driver.door_position(1.0) + Vector3.UP * 0.85
		await ticks(4)
		await tap(&"vehicle_interact")
		await ticks(6)
		obstructed_ok = driver.on_foot and driver.walker.global_position.distance_to(driver.door_position(-1.0)) < 0.25
		block.queue_free()
		await tap(&"vehicle_interact")
		await ticks(4)
		if not require(obstructed_ok and not driver.on_foot, label + " failed obstructed-door fallback"):
			return {}

	return {
		"parked_xyz": vec_arr(parked),
		"four_wheel_support": four_wheels,
		"door_left_xyz": vec_arr(door_left),
		"door_right_xyz": vec_arr(door_right),
		"selected_exit_xyz": vec_arr(exit_pos),
		"exit_step_dy_m": snappedf(exit_pos.y - parked.y, 0.001),
		"clearances": clearances,
		"walk_camera_clear": camera_clear,
		"walk_to_porch": walk_trace,
		"walk_fallback": fallback_trace,
		"walk_return": return_trace,
		"post_reentry_driven_m": snappedf(driven_m, 0.01),
		"obstructed_door_fallback": obstructed_ok,
	}


func measure_clearances(exit_pos: Vector3, parked: Vector3, outward: Vector3) -> Dictionary:
	var space := world.get_world_3d().direct_space_state
	var min_wall := 99.0
	for i in range(8):
		var a := TAU * i / 8.0
		var dir := Vector3(cos(a), 0, sin(a))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			exit_pos + Vector3.UP * 0.85, exit_pos + Vector3.UP * 0.85 + dir * 6.0, driver.WALK_MASK))
		if not hit.is_empty():
			min_wall = minf(min_wall, exit_pos.distance_to(Vector3(hit.position.x, exit_pos.y, hit.position.z)))
	var max_curb_rise := 0.0
	var prev_y := exit_pos.y
	for step_i in range(1, 25):
		var p := exit_pos - outward * (step_i * 0.25)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(p.x, exit_pos.y + 1.5, p.z), Vector3(p.x, exit_pos.y - 1.5, p.z), driver.WALK_MASK))
		if not hit.is_empty():
			max_curb_rise = maxf(max_curb_rise, hit.position.y - prev_y)
			prev_y = hit.position.y
	return {
		"truck_horizontal_m": snappedf(Vector2(exit_pos.x - parked.x, exit_pos.z - parked.z).length(), 0.01),
		"nearest_obstacle_m": snappedf(min_wall, 0.01),
		"curb_rise_toward_porch_m": snappedf(max_curb_rise, 0.001),
	}


func walk_monitored(at: Vector3, max_ticks: int) -> Dictionary:
	var start: Vector3 = driver.walker.global_position
	var max_dy := 0.0
	var off_floor_ticks := 0
	var stuck_ticks := 0
	var prev := start
	var prev_y := start.y
	var reached := false
	for tick in range(max_ticks):
		var cur: Vector3 = driver.walker.global_position
		var offset := at - cur
		offset.y = 0
		release_controls()
		if offset.length() < 0.28:
			reached = true
			await ticks(4)
			break
		var ahead := Vector3(sin(driver.walk_yaw), 0, cos(driver.walk_yaw))
		var right := ahead.cross(Vector3.UP)
		var direction := offset.normalized()
		Input.action_press("gas" if direction.dot(ahead) > 0 else "brake", absf(direction.dot(ahead)))
		Input.action_press("right" if direction.dot(right) > 0 else "left", absf(direction.dot(right)))
		await ticks(1)
		var after: Vector3 = driver.walker.global_position
		max_dy = maxf(max_dy, absf(after.y - prev_y))
		prev_y = after.y
		if not driver.walker.is_on_floor():
			off_floor_ticks += 1
		var moved := Vector2(after.x - prev.x, after.z - prev.z).length()
		if tick > 15 and moved < 0.005:
			stuck_ticks += 1
		else:
			stuck_ticks = 0
		prev = after
		if stuck_ticks >= 45:
			break
	release_controls()
	return {
		"reached": reached,
		"stuck": stuck_ticks >= 45,
		"distance_m": snappedf(Vector2(driver.walker.global_position.x - start.x, driver.walker.global_position.z - start.z).length(), 0.01),
		"max_tick_dy_m": snappedf(max_dy, 0.001),
		"off_floor_ticks": off_floor_ticks,
	}


func sight_blocked(from: Vector3, to: Vector3, mask: int) -> bool:
	var hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, mask))
	return not hit.is_empty()


func vec_arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func capture_png(name: String) -> void:
	var directory := OS.get_environment("RVA_CHURCH_MOBILITY_CAPTURE")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(directory)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(directory.path_join(name + ".png"))
