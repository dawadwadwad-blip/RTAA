extends SceneTree
## Use independent user data folders for each choice. Set RVA_PERMIT_RELOAD
## to test a fresh launch, and RVA_PERMIT_CAPTURE for optional HUD-on frames.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CORNER := Vector3(-305.7197, 0, -138.1128)
const NORTH := Vector3(0.628157, 0, -0.778087)
const EAST := Vector3(0.778087, 0, 0.628157)
const INTERACT := &"vehicle_interact"
var driver: Node
var permit: Node
var report := {}


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	var world := (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	permit = driver.permit
	await ticks(12)
	if not require(driver.initialized and permit.available, "The city did not load the permit desk and bay"):
		return
	var close := OS.get_environment("RVA_PERMIT_CHOICE") == "close"
	var choice := &"permit_close" if close else &"permit_keep"
	var expected := "CLOSED" if close else "OPEN"
	if OS.get_environment("RVA_PERMIT_RELOAD") == "1":
		if not require(has_receipt(expected), "A new session did not restore " + expected):
			return
		if not OS.get_environment("RVA_PERMIT_CAPTURE").is_empty():
			driver.set_physics_process(false)
			var bay_at: Vector3 = permit.bay.global_position
			driver.camera.look_at_from_position(bay_at - EAST * 5.2 + NORTH * 3.4 + Vector3.UP * 3.2,
				bay_at - EAST * 1.35 + Vector3.UP * 0.35)
			driver.status.text = "North 20th Street · Loading bay"
			driver.speedometer.hide()
			driver.controls.hide()
			await capture("05-curb-" + expected.to_lower())
		report.restored_on_launch = expected
		finish()
		return
	if not require(permit.phase == permit.Phase.OFFERED, "Use a fresh user data directory for a new work order"):
		return
	var at := CORNER + EAST * 2.15
	var y: float = driver.road_height(at)
	if not require(is_finite(y), "Fixture approach has no drivable road"):
		return
	driver.body.global_position = Vector3(at.x, y + 0.04, at.z)
	driver.yaw = atan2(NORTH.x, NORTH.z)
	driver.body.rotation.y = driver.yaw
	driver.update_drive_camera(1.0)
	await ticks(8)
	await drive_and_stop(98, 80)
	print("DESK ", driver.body.global_position, " target ",permit.desk.global_position," speed ",driver.speed," displacement ", NORTH.dot(driver.body.global_position-at))
	if not require(driver.body.global_position.distance_to(permit.desk.global_position) < 6.5, "Parked beyond desk approach"):
		return
	await tap(choice)
	if not require(permit.phase == permit.Phase.OFFERED, "Work order resolved from inside the truck"):
		return
	await tap(INTERACT)
	if not require(driver.on_foot, "Couldn't step out at the desk parking approach"):
		return
	var start: Vector3 = driver.walker.global_position
	var parked: Vector3 = driver.body.global_position
	var north_of_cab := start + NORTH * 3.1
	var step_approach := CORNER + NORTH * NORTH.dot(north_of_cab - CORNER) + EAST * 3.18
	var sidewalk := step_approach + EAST * 1.82
	var desk_approach: Vector3 = permit.desk.global_position - EAST * 0.88
	for destination in [north_of_cab, step_approach]:
		if not await walk_to(destination):
			return
	var curb_base: Vector3 = driver.walker.global_position
	if not await walk_to(sidewalk):
		return
	var step_rise: float = driver.walker.global_position.y - curb_base.y
	if not require(step_rise > 0.06 and step_rise < 0.27, "Curb ascent was outside the expected range: %s m" % step_rise):
		return
	if not await walk_to(desk_approach):
		return
	var walker_at: Vector3 = driver.walker.global_position
	var ray := PhysicsRayQueryParameters3D.create(walker_at + Vector3.UP, walker_at - Vector3.UP, 8)
	var sidewalk_hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	if not require(not sidewalk_hit.is_empty() and absf(walker_at.y - sidewalk_hit.position.y) < 0.065
			and driver.walker.is_on_floor() and driver.body.global_position.distance_to(parked) < 0.002,
			"Walker did not reach the raised, rendered sidewalk while the truck stayed parked"):
		return
	report.curb_step_m = snappedf(step_rise, 0.001)
	report.feet_above_sidewalk_m = snappedf(walker_at.y - sidewalk_hit.position.y, 0.001)
	report.walkable_sidewalk = true
	await picture("01-permit-desk")
	await tap(INTERACT)
	if not require(permit.phase == permit.Phase.ISSUED and driver.on_foot, "E did not pick up a work order on foot"):
		return
	await tap(choice)
	if not require(permit.phase == permit.Phase.ISSUED, "Choice resolved before supplies or at the wrong location"):
		return
	await picture("02-work-order")
	var door: Vector3 = driver.door_position(1.0)
	for destination in [sidewalk, north_of_cab, door]:
		if not await walk_to(destination):
			return
	await tap(INTERACT)
	if not require(not driver.on_foot and permit.phase == permit.Phase.READY, "Re-entry did not supply the work order"):
		return
	await drive_and_stop(110, 90)
	var truck_travel: float = driver.body.global_position.distance_to(parked)
	if not require(truck_travel >= 14.0, "Truck did not move from the desk to the loading bay"):
		return
	report.desk_to_bay_drive_m = snappedf(truck_travel, 0.01)
	await tap(INTERACT)
	if not require(driver.on_foot, "Couldn't step out at the bay"):
		return
	await tap(choice)
	if not require(permit.phase == permit.Phase.READY, "Choice resolved from the street outside interaction range"):
		return
	var next_start: Vector3 = driver.walker.global_position
	var clearance := next_start + NORTH * 3.3
	var next_sidewalk := CORNER + NORTH * NORTH.dot(clearance - CORNER) + EAST * 5.03
	var bay_approach: Vector3 = permit.bay.global_position - EAST * 0.67
	for destination in [clearance, next_sidewalk, bay_approach]:
		if not await walk_to(destination):
			return
	await picture("03-loading-bay-choice")
	await tap(choice)
	if not require(has_receipt(expected), "The choice produced no saved receipt or pavement marking"):
		return
	await picture("04-" + expected.to_lower())
	var stream: Node = world.get_node("GISLayers")
	var bay_location: Vector3 = permit.bay.global_position
	var pavement_ray := PhysicsRayQueryParameters3D.create(bay_location + Vector3.UP * 0.5,
		bay_location - Vector3.UP * 0.5, 8)
	var space := world.get_world_3d().direct_space_state
	driver.set_physics_process(false)
	stream.load_now(bay_location + Vector3(1900, 0, 0))
	await ticks(5)
	if not require(space.intersect_ray(pavement_ray).is_empty(), "The loading bay pavement did not unload"):
		return
	stream.load_now(bay_location)
	await ticks(5)
	if not require(not space.intersect_ray(pavement_ray).is_empty() and has_receipt(expected),
			"The receipt or curb mark was lost after the pavement reloaded"):
		return
	driver.set_physics_process(true)
	report.survived_pavement_reload = true
	await tap(&"retry")
	await ticks(12)
	if not require(not driver.on_foot and has_receipt(expected), "Reset changed the completed work order"):
		return
	report.outcome = expected
	report.survived_vehicle_reset = true
	finish()


func has_receipt(expected: String) -> bool:
	return (is_instance_valid(permit.outcome_mark) and permit.bay_sign.text.ends_with(expected)
		and driver.permit_objective.text.begins_with("Receipt"))


func drive_and_stop(gas_ticks: int, brake_ticks: int) -> void:
	Input.action_press("gas")
	await ticks(gas_ticks)
	Input.action_release("gas")
	Input.action_press("brake")
	for tick in range(brake_ticks):
		if absf(driver.speed) <= 0.12:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(56)


func walk_to(at: Vector3) -> bool:
	var ahead := Vector3(sin(driver.walk_yaw), 0, cos(driver.walk_yaw))
	var right := ahead.cross(Vector3.UP)
	for tick in range(220):
		var offset: Vector3 = at - driver.walker.global_position
		offset.y = 0.0
		release_walk()
		if offset.length() < 0.20:
			await ticks(10)
			return true
		var direction := offset.normalized()
		var forward := direction.dot(ahead)
		var across := direction.dot(right)
		Input.action_press("gas" if forward > 0.0 else "brake", absf(forward))
		Input.action_press("right" if across > 0.0 else "left", absf(across))
		await ticks(1)
	release_walk()
	return require(false, "Could not walk to %s from %s" % [at, driver.walker.global_position])


func release_walk() -> void:
	for action in [&"gas", &"brake", &"left", &"right"]:
		Input.action_release(action)


func tap(action: StringName) -> void:
	Input.action_press(action)
	await ticks(2)
	Input.action_release(action)
	await ticks(2)


func ticks(count: int) -> void:
	for index in range(count):
		await physics_frame


func picture(name: String) -> void:
	if OS.get_environment("RVA_PERMIT_CAPTURE").is_empty():
		return
	var yaw: float = driver.walk_yaw
	var facing := EAST + NORTH * 0.42
	driver.walk_yaw = atan2(facing.x, facing.z)
	await ticks(3)
	await capture(name)
	driver.walk_yaw = yaw


func capture(name: String) -> void:
	var directory := OS.get_environment("RVA_PERMIT_CAPTURE")
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "Capture failed")


func finish() -> void:
	report.passed = true
	var path := OS.get_environment("RVA_PERMIT_REPORT")
	if not path.is_empty():
		var output := FileAccess.open(path, FileAccess.WRITE)
		if not require(output != null, "Could not open the requested report path"):
			return
		output.store_string(JSON.stringify(report, "  ") + "\n")
	print("PASS: ", JSON.stringify(report))
	quit()


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition
