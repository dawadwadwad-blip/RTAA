extends "res://tools/verify_pilot_opening.gd"
## Park at two supported positions on North 21st Street and use normal movement input.

func verify() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await driver.session_ready
	var route_a := Vector3(-150.3438, 0, -168.7509)
	var route_b := Vector3(-100.4938, 0, -231.6041)
	var axis := (route_b - route_a).normalized()
	var front := Vector3(-144.76802, 0, -204.09088) # Frontage midpoint on OSM way 371544517.
	var center := route_a + axis * (front - route_a).dot(axis)
	var curbward := (front - center).normalized()
	evidence.stops = []
	for direction: float in [1.0, -1.0]:
		var start := center + curbward * 2.4 - axis * direction * 8.0
		if not await verify_stop(start, axis * direction, front, center, curbward):
			return
	finish()


func verify_stop(start: Vector3, heading: Vector3, front: Vector3, center: Vector3, curbward: Vector3) -> bool:
	stream.load_now(start)
	await ticks(5)
	var pavement: float = driver.road_height(start)
	if not require(is_finite(pavement), "Parking pavement missing"):
		return false
	driver.body.position = start + Vector3.UP * (pavement + 0.04)
	driver.yaw = atan2(heading.x, heading.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0
	await ticks(8)
	if not require(driver.ambient != null and driver.ambient.walkers.size() == 2, "North 21st ambient walkers not present"):
		return false
	var pedestrian_starts: Array[Vector3] = []
	for pedestrian in driver.ambient.walkers:
		pedestrian_starts.append(pedestrian.global_position)
	var parked: Vector3 = driver.body.position
	var truck: int = driver.body.get_instance_id()
	if not require(driver.body.is_on_floor() and driver.road_supports(parked, heading), "Four-wheel parking support missing"):
		return false
	await tap(&"vehicle_interact")
	if not require(driver.on_foot and driver.walker.is_on_floor(), "Normal exit failed"):
		return false
	var foot: Vector3 = driver.walker.global_position
	var offset := (Vector3(foot.x, 0, foot.z) - center).dot(curbward)
	var curb_gap := 4.5 - absf(offset)
	var wall_gap := (front - Vector3(foot.x, 0, foot.z)).dot(curbward)
	var side_clearance := absf(offset - (Vector3(parked.x, 0, parked.z) - center).dot(curbward)) - .86
	var waypoint := Vector3(foot.x, 0, foot.z) + heading * 8.0
	var sidewalk := center + curbward * 8.0 + heading * ((waypoint - center).dot(heading))
	var target := front - curbward * 1.4
	if not await walk_to(waypoint) or not await walk_to(sidewalk) or not await walk_to(target):
		return false
	var arrived: Vector3 = driver.walker.global_position
	var ambient_travel := []
	for index in pedestrian_starts.size():
		var pedestrian: CharacterBody3D = driver.ambient.walkers[index]
		ambient_travel.append(pedestrian_starts[index].distance_to(pedestrian.global_position))
	if not require(ambient_travel.min() > 0.75, "Ambient walking did not advance during the player approach"):
		return false
	await picture("north21-stop-%d-frontage" % (evidence.stops.size() + 1))
	if not require(driver.walker.is_on_floor() and parked.distance_to(driver.body.position) < .01, "Frontage walk lost support or moved the truck"):
		return false
	if not await walk_to(sidewalk) or not await walk_to(waypoint) or not await walk_to(foot):
		return false
	await tap(&"vehicle_interact")
	if not require(not driver.on_foot and driver.body.get_instance_id() == truck and driver.heading().dot(heading) > .99, "Original truck or heading lost on return"):
		return false
	Input.action_press("gas")
	await ticks(55)
	Input.action_release("gas")
	var recovered: Vector3 = driver.body.position
	if not require((recovered - parked).dot(heading) > 1.0 and driver.road_supports(recovered, heading), "Driving did not recover after entry"):
		return false
	evidence.stops.append({"park_xyz": [parked.x, parked.y, parked.z], "exit_xyz": [foot.x, foot.y, foot.z],
		"frontage_xyz": [arrived.x, arrived.y, arrived.z], "curb_offset_m_nominal": curb_gap,
		"wall_offset_m": wall_gap, "truck_clearance_m_nominal": side_clearance,
		"frontage_rise_m": arrived.y - foot.y, "ambient_travel_m": ambient_travel, "drive_recovery_m": (recovered - parked).dot(heading)})
	return true
