extends Node
## Installs the world interaction framework in FreeDrive and reuses the
## existing player interaction and vehicle entry/exit API (interact_with_truck).
## The adapter owns no story, dialogue, rewards or campaign rules.

const REGISTRY := preload("res://world_interaction/world_interaction_registry.gd")
const CONTROLLER := preload("res://world_interaction/world_interaction_controller.gd")
const BRIDGE := preload("res://world_interaction/world_interaction_stream.gd")
const INTERACTABLE := preload("res://world_interaction/world_interactable.gd")
const BINDINGS := preload("res://world_interaction/interaction_bindings.gd")

const VEHICLE_ID := &"pilot.suav"
const VEHICLE_ACTION := &"enter_exit"
const VEHICLE_MAX_DISTANCE := 3.2

var driver: Node = null
var registry: Node
var controller: Node3D
var bridge: Node
var vehicle: Node3D


func install(owner_driver: Node) -> void:
	driver = owner_driver
	BINDINGS.ensure_existing_bindings()
	registry = REGISTRY.new()
	registry.name = "WorldInteractionRegistry"
	add_child(registry)
	controller = CONTROLLER.new()
	controller.name = "WorldInteractionController"
	controller.auto_step = false
	add_child(controller)
	controller.setup(registry)
	controller.set_actor(Callable(self, "_actor_position"), Callable(self, "_actor_forward"), Callable(self, "_is_active"))
	controller.sight_exclude = Callable(self, "_sight_exclude")
	controller.obstacle_mask = int(driver.STREET_MASK) | int(driver.TRUCK_LAYER)
	controller.actor_eye_offset = Vector3(0, 1.1, 0)
	bridge = BRIDGE.new()
	bridge.name = "WorldInteractionStream"
	add_child(bridge)
	if driver.survey_stream != null and driver.survey_stream.has_method("loaded_paths"):
		bridge.install(driver.survey_stream, registry)
	_register_vehicle()


func _exit_tree() -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.release()


func _register_vehicle() -> void:
	vehicle = INTERACTABLE.new()
	vehicle.name = "PilotVehicle"
	vehicle.interaction_id = VEHICLE_ID
	vehicle.kind = INTERACTABLE.Kind.CONTEXTUAL
	vehicle.display_name = "SUAV"
	vehicle.requires_facing = false
	vehicle.require_line_of_sight = false
	vehicle.max_distance = VEHICLE_MAX_DISTANCE
	vehicle.focus_offset = Vector3(0, 0.9, 0)
	vehicle.dynamic_focus = Callable(self, "_vehicle_focus")
	vehicle.add_condition(Callable(self, "_vehicle_available"))
	vehicle.add_action(VEHICLE_ACTION, {
		"input_action": BINDINGS.PRIMARY_ACTION,
		"text": "Enter SUAV",
	})
	vehicle.set_invoke(Callable(self, "_invoke_vehicle"))
	vehicle.registry = registry
	add_child(vehicle)
	_sync_vehicle_prompt()


func step(delta: float) -> void:
	if controller == null or not is_instance_valid(controller):
		return
	_sync_vehicle_prompt()
	controller.step(delta)


func was_consumed(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	if controller == null or not is_instance_valid(controller):
		return false
	return controller.was_consumed(input_action)


func action_succeeded(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	if controller == null or not is_instance_valid(controller):
		return true
	return controller.action_succeeded(input_action)


func owns_input(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	if controller == null or not is_instance_valid(controller):
		return false
	return controller.owns_input(input_action)


func prompt() -> String:
	if controller == null or not is_instance_valid(controller):
		return ""
	return controller.get_prompt()


func focus_id() -> StringName:
	if controller == null or not is_instance_valid(controller):
		return &""
	return controller.get_focus_id()


func _vehicle_focus() -> Vector3:
	if driver == null or driver.body == null:
		return Vector3.ZERO
	return driver.body.global_position + Vector3.UP * 0.9


func _vehicle_available() -> bool:
	if driver == null:
		return false
	if not driver.on_foot:
		return true
	var feet: Vector3 = driver.walker.global_position
	var reach := float(driver.ENTRY_DISTANCE)
	for side: float in [1.0, -1.0]:
		var door: Vector3 = driver.door_position(side)
		if door.is_finite() and feet.distance_to(door) <= reach:
			return true
	return false


func _actor_position() -> Vector3:
	if driver.on_foot:
		return driver.walker.global_position
	return driver.body.global_position


func _actor_forward() -> Vector3:
	if driver.on_foot:
		return Vector3(sin(driver.walk_yaw), 0.0, cos(driver.walk_yaw))
	return driver.heading()


func _sight_exclude() -> Array:
	var excluded: Array = []
	if not driver.on_foot and driver.body != null:
		excluded.append(driver.body.get_rid())
	return excluded


func _is_active() -> bool:
	if driver == null or not driver.initialized or driver.session_locked:
		return false
	if Engine.get_physics_frames() < int(driver.input_resume_frame):
		return false
	if driver.story != null and driver.story.opened:
		return false
	if driver.tour != null and driver.tour.map != null and driver.tour.map.is_open:
		return false
	if driver.command_wheel != null and driver.command_wheel.is_open:
		return false
	if driver.river != null and driver.river.afloat:
		return false
	return true


func _sync_vehicle_prompt() -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var text := "Enter SUAV"
	if not driver.on_foot:
		var stopped: bool = absf(float(driver.speed)) <= 0.1 and driver.body.is_on_floor()
		text = "Exit SUAV" if stopped else "Stop SUAV to exit"
	vehicle.set_action_text(VEHICLE_ACTION, text)


func _invoke_vehicle(_target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	var handled := bool(driver.interact_with_truck())
	_sync_vehicle_prompt()
	return handled
