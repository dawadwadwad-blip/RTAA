extends Node3D
## Small headless test scene for the world interaction framework.
## Representative objects cover doors, signs, switches, pickups, contextual
## actions, directional selection, line of sight and streamed chunk fixtures.

const REGISTRY := preload("res://world_interaction/world_interaction_registry.gd")
const CONTROLLER := preload("res://world_interaction/world_interaction_controller.gd")
const BRIDGE := preload("res://world_interaction/world_interaction_stream.gd")
const INTERACTABLE := preload("res://world_interaction/world_interactable.gd")
const STREAMER := preload("res://tools/gis_pilot_stream.gd")

const CHUNK_A := "res://world_interaction/chunks/chunk_a.tscn"
const CHUNK_B := "res://world_interaction/chunks/chunk_b.tscn"

var registry: Node
var controller: Node3D
var bridge: Node
var streamer: Node3D
var objects: Dictionary = {}
var static_count := 0

var actor_position := Vector3.ZERO
var actor_forward := Vector3(0, 0, -1)
var actor_active := true

var door_open := false
var sign_reads := 0
var switch_on := false
var switch_flips := 0
var picked_up := false
var context_ready := false
var context_releases := 0
var panel_choice: StringName = &""
var panel_calls := 0
var plaques: Dictionary = {"left": 0, "right": 0}
var beacon_checks := 0
var occluder: StaticBody3D
var occluder_shape: CollisionShape3D


func _ready() -> void:
	_build_floor()
	registry = REGISTRY.new()
	registry.name = "InteractionRegistry"
	add_child(registry)
	controller = CONTROLLER.new()
	controller.name = "InteractionController"
	controller.auto_step = false
	add_child(controller)
	controller.setup(registry)
	controller.actor_position = Callable(self, "_actor_position")
	controller.actor_forward = Callable(self, "_actor_forward")
	controller.active_check = Callable(self, "_actor_active")
	controller.obstacle_mask = 1
	_build_static_objects()
	_build_directional_objects()
	_build_los_objects()
	static_count = registry.count()
	_build_stream()
	controller.refresh_focus()


func _actor_position() -> Vector3:
	return actor_position


func _actor_forward() -> Vector3:
	return actor_forward


func _actor_active() -> bool:
	return actor_active


func set_actor(position_at: Vector3, forward: Vector3) -> void:
	actor_position = position_at
	var flat := Vector3(forward.x, 0.0, forward.z)
	actor_forward = flat.normalized() if flat.length_squared() > 0.0001 else Vector3(0, 0, -1)


func set_actor_active(value: bool) -> void:
	actor_active = value


func set_occluder_enabled(enabled: bool) -> void:
	occluder.collision_layer = 1 if enabled else 0
	occluder_shape.set_deferred("disabled", not enabled)


func install_stream_bridge() -> void:
	bridge.install(streamer, registry)


func _build_floor() -> void:
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "TestFloor"
	var plane := BoxMesh.new()
	plane.size = Vector3(340.0, 0.05, 24.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("3d4346")
	plane.material = material
	floor_mesh.mesh = plane
	floor_mesh.position = Vector3(105.0, -0.025, 0.0)
	add_child(floor_mesh)


func _new_interactable(id: StringName, kind_value: int, label: String, at: Vector3,
		size: Vector3, tint: Color, focus: Vector3, max_dist: float, max_angle: float = 65.0) -> Node3D:
	var node: Node3D = INTERACTABLE.new()
	node.name = String(id).validate_node_name()
	node.interaction_id = id
	node.kind = kind_value
	node.display_name = label
	node.focus_offset = focus
	node.max_distance = max_dist
	node.max_angle_deg = max_angle
	node.requires_facing = true
	node.require_line_of_sight = true
	node.sight_mask = 1
	node.position = at
	var visual := MeshInstance3D.new()
	visual.name = "Visual"
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	mesh.material = material
	visual.mesh = mesh
	visual.position = focus
	node.add_child(visual)
	add_child(node)
	objects[id] = node
	return node


func _build_static_objects() -> void:
	var door := _new_interactable(&"front_door", INTERACTABLE.Kind.DOOR, "front door",
		Vector3(0, 0, -2), Vector3(0.9, 2.0, 0.16), Color("7b5b3f"), Vector3(0, 1.0, 0), 2.5)
	door.add_action(&"primary", {"verb": "Open"})
	door.set_invoke(Callable(self, "_invoke_door"))

	var notice := _new_interactable(&"parking_notice", INTERACTABLE.Kind.SIGN, "parking notice",
		Vector3(20, 0, -1.8), Vector3(0.7, 0.5, 0.08), Color("d8cba5"), Vector3(0, 1.1, 0), 2.4)
	notice.add_action(&"primary", {"verb": "Read"})
	notice.set_invoke(Callable(self, "_invoke_sign"))

	var breaker := _new_interactable(&"breaker_switch", INTERACTABLE.Kind.SWITCH, "breaker switch",
		Vector3(40, 0, -1.8), Vector3(0.4, 0.6, 0.2), Color("8c9a8f"), Vector3(0, 1.1, 0), 2.4)
	breaker.hold_seconds = 0.5
	breaker.cooldown_seconds = 1.0
	breaker.add_action(&"primary", {"verb": "Flip"})
	breaker.set_invoke(Callable(self, "_invoke_switch"))

	var crate := _new_interactable(&"supply_crate", INTERACTABLE.Kind.PICKUP, "supply crate",
		Vector3(60, 0, -1.6), Vector3(0.5, 0.5, 0.5), Color("53634c"), Vector3(0, 0.4, 0), 2.4)
	crate.add_condition(Callable(self, "_pickup_available"))
	crate.add_action(&"primary", {"verb": "Take"})
	crate.set_invoke(Callable(self, "_invoke_pickup"))

	var latch := _new_interactable(&"roof_latch", INTERACTABLE.Kind.CONTEXTUAL, "roof latch",
		Vector3(80, 0, -1.8), Vector3(0.5, 0.4, 0.2), Color("b08a4f"), Vector3(0, 1.1, 0), 2.4)
	latch.hold_seconds = 0.4
	latch.add_condition(Callable(self, "_context_available"))
	latch.add_action(&"primary", {"verb": "Release"})
	latch.set_invoke(Callable(self, "_invoke_latch"))

	var panel := _new_interactable(&"junction_panel", INTERACTABLE.Kind.CONTEXTUAL, "junction panel",
		Vector3(90, 0, -1.8), Vector3(0.6, 0.8, 0.2), Color("5a6a70"), Vector3(0, 1.1, 0), 2.4)
	panel.add_action(&"keep", {"input_action": &"permit_keep", "verb": "Keep", "payload": {"choice": "keep"}})
	panel.add_action(&"close", {"input_action": &"permit_close", "verb": "Close", "payload": {"choice": "close"}})
	panel.set_invoke(Callable(self, "_invoke_panel"))


func _build_directional_objects() -> void:
	for side: String in ["left", "right"]:
		var offset := -1.2 if side == "left" else 1.2
		var plaque := _new_interactable(StringName(side + "_plaque"), INTERACTABLE.Kind.SIGN,
			side + " plaque", Vector3(100.0 + offset, 0, -2.0), Vector3(0.4, 0.5, 0.1),
			Color("c9b27a"), Vector3(0, 1.1, 0), 2.8, 60.0)
		plaque.add_action(&"primary", {"verb": "Inspect"})
		plaque.set_invoke(Callable(self, "_invoke_plaque"))


func _build_los_objects() -> void:
	var beacon := _new_interactable(&"hidden_beacon", INTERACTABLE.Kind.CONTEXTUAL, "beacon",
		Vector3(140, 0, -2.0), Vector3(0.4, 0.4, 0.4), Color("d7a249"), Vector3(0, 1.1, 0), 3.0)
	beacon.add_action(&"primary", {"verb": "Check"})
	beacon.set_invoke(Callable(self, "_invoke_beacon"))
	occluder = StaticBody3D.new()
	occluder.name = "SightOccluder"
	occluder.collision_layer = 1
	occluder.collision_mask = 0
	occluder.position = Vector3(140, 1.2, -1.0)
	occluder_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 2.4, 0.2)
	occluder_shape.shape = box
	occluder.add_child(occluder_shape)
	add_child(occluder)


func _build_stream() -> void:
	bridge = BRIDGE.new()
	bridge.name = "InteractionStreamBridge"
	add_child(bridge)
	streamer = STREAMER.new()
	streamer.name = "GISLayers"
	var cells: Array[Dictionary] = [
		{"path": CHUNK_A, "kind": "building", "bounds": Rect2(198, -2, 4, 4), "dependencies": []},
		{"path": CHUNK_B, "kind": "building", "bounds": Rect2(258, -2, 4, 4), "dependencies": []},
	]
	streamer.cells = cells
	streamer.preview_focus = Vector3(200, 0, 0)
	streamer.load_radius_m = 4.0
	streamer.unload_margin_m = 0.0
	add_child(streamer)
	streamer.set_process(false)
	bridge.install(streamer, registry)


func _pickup_available() -> bool:
	return not picked_up


func _context_available() -> bool:
	return context_ready


func _invoke_door(target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	door_open = not door_open
	target.set_action_verb(&"primary", "Close" if door_open else "Open")
	return true


func _invoke_sign(_target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	sign_reads += 1
	return true


func _invoke_switch(_target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	switch_on = not switch_on
	switch_flips += 1
	return true


func _invoke_pickup(target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	picked_up = true
	var visual := target.get_node_or_null("Visual")
	if visual is Node3D:
		(visual as Node3D).visible = false
	return true


func _invoke_latch(_target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	context_releases += 1
	context_ready = false
	return true


func _invoke_panel(_target: Node, action_id: StringName, _context: Dictionary) -> bool:
	panel_choice = action_id
	panel_calls += 1
	return true


func _invoke_plaque(target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	var side := "left" if target.interaction_id == &"left_plaque" else "right"
	plaques[side] = int(plaques[side]) + 1
	return true


func _invoke_beacon(_target: Node, _action_id: StringName, _context: Dictionary) -> bool:
	beacon_checks += 1
	return true
