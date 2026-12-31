extends SceneTree
## Exercise the real Free Drive input bindings at 20th and Franklin.
## Set RVA_WALK_REPORT for JSON and RVA_WALK_CAPTURE for HUD-on screenshots.
## Use `-- --negative-control=<fault>` to install a test-only fault for
## verify_vehicle_interaction_negative.gd.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const INTERACT := &"vehicle_interact"
const FAULTS := preload("res://tools/vehicle_interaction_faults.gd")
const NEGATIVE_PREFIX := "--negative-control="
const ADAPTER_TARGET := &"pilot.suav"
const ADAPTER_ACTION := &"enter_exit"
var world: Node3D
var driver: Node
var adapter: Node = null
var report := {}
var adapter_outcomes: Array[Dictionary] = []


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	var fault := negative_control()
	if not fault.is_empty():
		var node := world.get_node("FreeDrive")
		var saved_network: Dictionary = node.get("network")
		node.set_script(FAULTS)
		node.set("network", saved_network)
		node.set("fault", fault)
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	await ticks(10)
	if not require(driver.initialized and world.get_meta("offline_only", false), "Free Drive failed to initialize"):
		return
	if "world_interactions" in driver and driver.world_interactions != null:
		adapter = driver.world_interactions
		adapter.registry.interaction_event.connect(_on_adapter_event)
		report.world_interaction_adapter = true
	else:
		report.world_interaction_adapter = false
	var spawn: Vector3 = driver.body.position
	var truck_id: int = driver.body.get_instance_id()
	var walker_id: int = driver.walker.get_instance_id()
	if adapter != null:
		if not require(InputMap.event_is_action(key_event(KEY_E, true), INTERACT)
				and InputMap.event_is_action(pad_event(JOY_BUTTON_A, true), INTERACT),
				"Keyboard E and controller A must both map to vehicle_interact"):
			return
		if not require(adapter.owns_input(INTERACT) and adapter.focus_id() == ADAPTER_TARGET,
				"Driving must be owned by the world interaction adapter"):
			return

	var junction := intersection("49619592")
	var ahead := (junction - intersection("49624344")).normalized()
	var shoulder := ahead.cross(Vector3.UP) * 1.2
	var approach := junction - ahead * 27.0 + shoulder
	if not await position_truck(approach, ahead):
		return

	# Moving truck rejects exit through the real keyboard binding.
	Input.action_press("gas")
	await ticks(90)
	var moving_state := await tap_key(KEY_E)
	if not require(not driver.on_foot, "A moving truck allowed exit"):
		return
	if not require(await feedback_shown("Stop the truck"), "A moving truck did not show the stop restriction"):
		return
	if adapter != null:
		if not require(moving_state.owned and moving_state.consumed and not moving_state.succeeded
				and moving_state.outcomes == 1,
				"Moving-truck rejection did not stay owned and single-shot in the adapter: %s" % moving_state):
			return
		report.rejected_moving_exit_owned = true
	await ticks(37)

	# Brake until stopped instead of a fixed duration that overshoots the approach speed.
	Input.action_release("gas")
	Input.action_press("brake")
	for tick in range(240):
		if absf(driver.speed) <= 0.12:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(12)
	var parked: Vector3 = driver.body.position
	var junction_distance := Vector2(parked.x - junction.x, parked.z - junction.z).length()
	if not require(junction_distance < 18.0 and parked.distance_to(approach) > 10.0 and absf(driver.speed) < 0.1,
			"Input-driven park missed the Franklin junction: %s (%s m away, speed %s)" % [parked, junction_distance, driver.speed]):
		return
	report.parked_within_m = snappedf(junction_distance, 0.01)
	report.park_speed = snappedf(driver.speed, 0.001)
	await picture("01-parked")

	var driver_door: Vector3 = driver.door_position(1.0)
	var passenger_door: Vector3 = driver.door_position(-1.0)
	if not require(driver_door.is_finite() and passenger_door.is_finite(), "Parking fixture needs two clear doors"):
		return
	var left := obstruction(driver_door)
	var right := obstruction(passenger_door)
	await ticks(3)

	# Blocked exits: controller A and keyboard E must both stay inside and report it.
	var first_blocked: Dictionary
	if adapter != null:
		first_blocked = await tap_pad(JOY_BUTTON_A)
	else:
		first_blocked = await tap_key(KEY_E)
	if not require(not driver.on_foot, "The player exited with both doors obstructed"):
		return
	if not require(await feedback_shown("Both truck exits are blocked"),
			"Blocked exits did not show interaction feedback"):
		return
	var second_blocked := await tap_key(KEY_E)
	if not require(not driver.on_foot, "The player exited with both doors obstructed on a repeated press"):
		return
	if not require(await feedback_shown("Both truck exits are blocked"),
			"Repeated blocked exit did not show interaction feedback"):
		return
	if adapter != null:
		for state: Dictionary in [first_blocked, second_blocked]:
			if not require(state.owned and state.consumed and not state.succeeded and state.outcomes == 1,
					"Blocked exit did not stay owned and single-shot in the adapter: %s" % state):
				return
		report.blocked_exit_inputs_owned = true
	await picture("02-doors-blocked")

	# Free the passenger door. Controller A exits there when the adapter is active.
	right.queue_free()
	await ticks(4)
	var exit_state: Dictionary
	if adapter != null:
		exit_state = await tap_pad(JOY_BUTTON_A)
	else:
		exit_state = await tap_key(KEY_E)
	await ticks(12)
	if not require(driver.on_foot and driver.walker.position.distance_to(passenger_door) < 0.17,
			"The alternate door did not produce a supported exit"):
		return
	if adapter != null:
		if not require(exit_state.owned and exit_state.consumed and exit_state.succeeded
				and exit_state.outcomes == 1,
				"Exit did not complete once through the adapter: %s" % exit_state):
			return
		report.controller_exit_supported = true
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

	# Remote entry: on foot away from the doors the adapter must hand input to the legacy path.
	var remote_state := await tap_key(KEY_E)
	if not require(driver.on_foot, "Remote entry was allowed"):
		return
	if not require(await feedback_shown("Move beside"), "Remote entry did not show interaction feedback"):
		return
	if adapter != null:
		if not require(not remote_state.owned and not remote_state.consumed and remote_state.outcomes == 0,
				"Remote rejection should fall through to the legacy handler without adapter ownership: %s" % remote_state):
			return
		report.remote_rejection_handed_to_legacy = true
	report.rejected_remote_entry = true

	Input.action_press("brake")
	for tick in range(450):
		if driver.walker.position.distance_to(passenger_door) < 0.45:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(12)
	var reentry_state := await tap_key(KEY_E)
	if not require(not driver.on_foot and not driver.walker.visible
			and driver.body.get_instance_id() == truck_id, "Walking back missed re-entry into the original truck"):
		return
	if adapter != null:
		if not require(reentry_state.owned and reentry_state.consumed and reentry_state.succeeded
				and reentry_state.outcomes == 1,
				"Re-entry did not complete once through the adapter: %s" % reentry_state):
			return
		report.keyboard_reentry_supported = true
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

	# Repeated interactions after the driving reset: exit (controller when available),
	# re-enter (keyboard), exit (controller when available).
	var second_exit: Dictionary
	if adapter != null:
		second_exit = await tap_pad(JOY_BUTTON_A)
	else:
		second_exit = await tap_key(KEY_E)
	if not require(driver.on_foot, "The second exit failed after driving reset"):
		return
	var second_reentry := await tap_key(KEY_E)
	if not require(not driver.on_foot, "The second re-entry failed"):
		return
	var third_exit: Dictionary
	if adapter != null:
		third_exit = await tap_pad(JOY_BUTTON_A)
	else:
		third_exit = await tap_key(KEY_E)
	if not require(driver.on_foot, "The repeated exit failed"):
		return
	if adapter != null:
		for state: Dictionary in [second_exit, second_reentry, third_exit]:
			if not require(state.owned and state.consumed and state.succeeded and state.outcomes == 1,
					"Repeated interaction was duplicated or lost in the adapter: %s" % state):
				return
		var completed := 0
		var failed := 0
		for event: Dictionary in adapter_outcomes:
			if event.get("type", &"") == &"completed":
				completed += 1
			elif event.get("type", &"") == &"failed":
				failed += 1
		if not require(completed == 5 and failed == 3,
				"Adapter outcome count disagrees with repeated inputs: %d completed, %d failed" % [completed, failed]):
			return
		report.adapter_outcomes = {"completed": completed, "failed": failed}
		report.repeated_interaction_ownership = true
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


func negative_control() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(NEGATIVE_PREFIX):
			return arg.trim_prefix(NEGATIVE_PREFIX)
	return ""


func _on_adapter_event(event: Dictionary) -> void:
	if event.get("interactable_id", &"") != ADAPTER_TARGET:
		return
	if event.get("action_id", &"") != ADAPTER_ACTION:
		return
	var type: StringName = event.get("type", &"")
	if type == &"completed" or type == &"failed":
		adapter_outcomes.append(event.duplicate())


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


func key_event(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	return event


func pad_event(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	event.pressure = 1.0 if pressed else 0.0
	return event


func tap_key(code: Key) -> Dictionary:
	return await tap_event(key_event(code, true), key_event(code, false))


func tap_pad(button: JoyButton) -> Dictionary:
	return await tap_event(pad_event(button, true), pad_event(button, false))


func tap_event(pressed: InputEvent, released: InputEvent) -> Dictionary:
	var before := adapter_outcomes.size()
	var state := {"owned": false, "consumed": false, "succeeded": true, "outcomes": 0}
	Input.parse_input_event(pressed)
	Input.flush_buffered_events()
	for tick in range(2):
		await ticks(1)
		if adapter != null:
			state.owned = state.owned or adapter.owns_input(INTERACT)
			if adapter.was_consumed(INTERACT):
				state.consumed = true
				state.succeeded = adapter.action_succeeded(INTERACT)
		state.outcomes = maxi(int(state.outcomes), adapter_outcomes.size() - before)
	Input.parse_input_event(released)
	Input.flush_buffered_events()
	await ticks(2)
	return state


func feedback_shown(text: String) -> bool:
	await process_frame
	return driver.interaction_time > 0.0 and driver.interaction_message.contains(text) \
		and driver.interaction_hint != null and driver.interaction_hint.visible \
		and driver.interaction_hint.text.contains(text)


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
		print("FAIL: " + message)
		push_error(message)
		quit(1)
	return condition
