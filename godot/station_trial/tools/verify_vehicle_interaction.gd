extends SceneTree
## Exercise the real Free Drive input bindings at 20th and Franklin.
## Set RVA_WALK_REPORT for JSON and RVA_WALK_CAPTURE for HUD-on screenshots.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const INTERACT := &"vehicle_interact"
var world: Node3D
var driver: Node
var report := {}


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	var ready_frames := 0
	while ready_frames < 1200 and not bool(driver.get("deferred_ready")):
		await process_frame
		ready_frames += 1
	await ticks(10)
	if not require(bool(driver.get("deferred_ready")) and driver.initialized and world.get_meta("offline_only", false), "Free Drive failed to initialize"):
		return
	var spawn: Vector3 = driver.body.position
	var truck_id: int = driver.body.get_instance_id()
	var walker_id: int = driver.walker.get_instance_id()

	var junction := intersection("49619592")
	var ahead := (junction - intersection("49624344")).normalized()
	var shoulder := ahead.cross(Vector3.UP) * 1.2
	var approach := junction - ahead * 27.0 + shoulder
	if not await position_truck(approach, ahead):
		return
	Input.action_press("gas")
	await ticks(90)
	await tap(INTERACT)
	if not require(not driver.on_foot and driver.interaction_hint.text.contains("Stop the truck"),
			"A moving truck allowed exit or failed to explain the restriction (on_foot=%s speed=%.2f hint=%s)" % [str(driver.on_foot), driver.speed, driver.interaction_hint.text]):
		return
	await ticks(37)
	Input.action_release("gas")
	Input.action_press("brake")
	var brake_ticks := 0
	while brake_ticks < 120 and absf(driver.speed) >= 0.1:
		await physics_frame
		brake_ticks += 1
	Input.action_release("brake")
	await ticks(46)
	var parked: Vector3 = driver.body.position
	var junction_distance := Vector2(parked.x - junction.x, parked.z - junction.z).length()
	if not require(junction_distance < 18.0 and parked.distance_to(approach) > 10.0 and absf(driver.speed) < 0.1,
			"Input-driven park missed the Franklin junction: %s (%s m away, moved %.1f m, speed %.2f m/s)" % [parked, junction_distance, parked.distance_to(approach), driver.speed]):
		return
	report.parked_within_m = snappedf(junction_distance, 0.01)
	await picture("01-parked")

	var driver_door: Vector3 = driver.door_position(1.0)
	var passenger_door: Vector3 = driver.door_position(-1.0)
	if not require(driver_door.is_finite() and passenger_door.is_finite(), "Parking fixture needs two clear doors"):
		return
	var left := obstruction(driver_door)
	var right := obstruction(passenger_door)
	await ticks(3)
	await tap(INTERACT)
	if not require(not driver.on_foot and driver.interaction_hint.text.contains("Both truck exits are blocked"),
			"The player exited with both doors obstructed"):
		return
	await picture("02-doors-blocked")
	right.queue_free()
	await ticks(4)
	await tap(INTERACT)
	await ticks(12)
	if not require(driver.on_foot and driver.walker.position.distance_to(passenger_door) < 0.17,
			"The alternate door did not produce a supported exit"):
		return
	report.blocked_exit_and_passenger_fallback = true
	left.queue_free()
	var start: Vector3 = driver.walker.global_position
	Input.action_press("gas")
	await ticks(380)
	var playing_walk: bool = driver.walker.animation.current_animation == driver.walker.walk_clip
	await picture("03-walking")
	Input.action_release("gas")
	await ticks(30)
	var end: Vector3 = driver.walker.global_position
	var walked := Vector2(end.x - start.x, end.z - start.z).length()
	if not require(walked >= 20.0 and driver.walker.is_on_floor() and playing_walk
			and driver.body.position.distance_to(parked) < 0.001,
			"Walk lacked distance, ground, animation or a stationary truck: %s m at %s" % [walked, end]):
		return
	report.walk_displacement_m = snappedf(walked, 0.01)
	report.truck_stayed_parked = true
	await tap(INTERACT)
	if not require(driver.on_foot and driver.interaction_hint.text.contains("Move beside"), "Remote entry was allowed"):
		return
	report.rejected_remote_entry = true

	Input.action_press("brake")
	for tick in range(450):
		if driver.walker.position.distance_to(passenger_door) < 0.45:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(12)
	await tap(INTERACT)
	if not require(not driver.on_foot and not driver.walker.visible
			and driver.body.get_instance_id() == truck_id, "Walking back missed re-entry into the original truck"):
		return
	Input.action_press("gas")
	await ticks(63)
	Input.action_release("gas")
	if not require(driver.body.position.distance_to(parked) > 1.6, "Truck did not accept input again"):
		return
	await picture("04-back-driving")
	await tap(&"retry")
	await ticks(10)
	if not require(not driver.on_foot and driver.initialized and driver.body.position.distance_to(spawn) < 0.25,
			"Driving reset did not return the player to the original truck spawn"):
		return

	await tap(INTERACT)
	if not require(driver.on_foot, "The second exit failed after driving reset"):
		return
	await tap(INTERACT)
	if not require(not driver.on_foot, "The second re-entry failed"):
		return
	await tap(INTERACT)
	if not require(driver.on_foot, "Walking-reset setup failed"):
		return
	await tap(&"retry")
	await ticks(10)
	if not require(not driver.on_foot and driver.initialized and not driver.walker.visible
			and driver.body.position.distance_to(spawn) < 0.25 and driver.body.get_instance_id() == truck_id
			and driver.walker.get_instance_id() == walker_id
			and world.find_children("Wilson", "CharacterBody3D", true, false).size() == 1
			and world.find_children("*", "Camera3D", true, false).filter(func(node): return node.current).size() == 1,
			"Walking reset failed or created a duplicate avatar or active camera"):
		return
	report.reset_both_modes = true
	report.second_exit_and_entry = true
	report.passed = true
	var path := OS.get_environment("RVA_WALK_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if not require(file != null, "Could not write report"):
			return
		file.store_string(JSON.stringify(report, "  ") + "\n")
	print("PASS: ", JSON.stringify(report))
	quit()


func intersection(id: String) -> Vector3:
	for node: Dictionary in driver.network.nodes:
		if str(node.id) == id:
			return Vector3(node.xz[0], 0, node.xz[1])
	return Vector3.INF


func position_truck(at: Vector3, ahead: Vector3) -> bool:
	driver.set_physics_process(false)
	world.get_node("GISLayers").load_now(at)
	await ticks(4)
	var floor: float = driver.road_height(at)
	if not require(is_finite(floor), "The Franklin parking approach has no road support"):
		return false
	driver.body.position = Vector3(at.x, floor + 0.04, at.z)
	driver.yaw = atan2(ahead.x, ahead.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.update_drive_camera(1.0)
	driver.set_physics_process(true)
	await ticks(6)
	return true


func obstruction(at: Vector3) -> StaticBody3D:
	var obstacle := StaticBody3D.new()
	obstacle.position = at + Vector3.UP * 0.85
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 1.7, 0.7)
	shape.shape = box
	obstacle.add_child(shape)
	var marker := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("b85c26")
	mesh.material = material
	marker.mesh = mesh
	obstacle.add_child(marker)
	world.add_child(obstacle)
	return obstacle


func ticks(count: int) -> void:
	for index in range(count):
		await physics_frame


func tap(action: StringName) -> void:
	Input.action_press(action)
	await ticks(2)
	Input.action_release(action)
	await ticks(2)


func picture(name: String) -> void:
	var folder := OS.get_environment("RVA_WALK_CAPTURE")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png(folder.path_join(name + ".png"))
	require(result == OK, "Could not save " + name)


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition
