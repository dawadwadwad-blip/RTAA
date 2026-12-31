extends SceneTree
## Deterministic regression tests for the world interaction framework.
## Run with:
##   godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_world_interaction.gd

const SCENE := "res://world_interaction/test_scene.tscn"
const CHUNK_A := "res://world_interaction/chunks/chunk_a.tscn"
const CHUNK_B := "res://world_interaction/chunks/chunk_b.tscn"
const BINDINGS := preload("res://world_interaction/interaction_bindings.gd")
const ADAPTER := preload("res://world_interaction/pilot_world_adapter.gd")
const INTERACT := &"vehicle_interact"
const KEEP := &"permit_keep"
const CLOSE := &"permit_close"
const EVENT_KEYS := ["type", "interactable_id", "action_id", "kind", "position", "payload"]
const OPTIONAL_EVENT_KEYS := ["progress", "reason"]

var scene: Node3D
var registry: Node
var controller: Node3D
var checks := 0
var failures: Array[String] = []
var events: Array[Dictionary] = []
var chunk_registered: Array = []
var chunk_unregistered := 0
var completed_by_id: Dictionary = {}
var cell_removals: Array[String] = []


class StubDriver extends Node3D:
	const STREET_MASK := 1
	const TRUCK_LAYER := 4
	const ENTRY_DISTANCE := 1.05
	var body: CharacterBody3D
	var walker: Node3D
	var on_foot := true
	var initialized := true
	var session_locked := false
	var input_resume_frame := 0
	var story: Variant = null
	var tour: Variant = null
	var command_wheel: Variant = null
	var river: Variant = null
	var survey_stream: Variant = null
	var walk_yaw := 0.0
	var speed := 0.0
	var truck_calls := 0
	var allow_interaction := true

	func heading() -> Vector3:
		return Vector3(0, 0, -1)

	func door_position(side: float) -> Vector3:
		return body.global_position + Vector3(side * 1.2, 0, 0)

	func interact_with_truck() -> bool:
		truck_calls += 1
		if not allow_interaction:
			return false
		on_foot = not on_foot
		return true


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, label: String) -> bool:
	checks += 1
	if not condition:
		failures.append(label)
		push_error("FAIL: " + label)
	return condition


func step(delta: float = 0.0) -> void:
	controller.step(delta)


func release_all() -> void:
	for action: StringName in [INTERACT, KEEP, CLOSE]:
		Input.action_release(action)


func goto_zone(origin: Vector3, forward: Vector3 = Vector3(0, 0, -1)) -> Node:
	release_all()
	controller.reset_input_state()
	scene.set_actor(origin, forward)
	controller.step(0.0)
	return controller.focus


func press(action: StringName, delta: float = 0.0) -> void:
	Input.action_press(action)
	controller.step(delta)


func release(action: StringName) -> void:
	Input.action_release(action)
	controller.step(0.0)


func tap(action: StringName, delta: float = 0.0) -> void:
	Input.action_press(action)
	controller.step(delta)
	Input.action_release(action)
	controller.step(0.0)


func focus_id() -> StringName:
	return controller.get_focus_id()


func prompt() -> String:
	return controller.get_prompt()


func make_key(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	return event


func make_pad(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	event.pressure = 1.0 if pressed else 0.0
	return event


func send_key(code: Key, pressed: bool) -> InputEventKey:
	var event := make_key(code, pressed)
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	return event


func send_pad(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event := make_pad(button, pressed)
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	return event


func completed_count(id: StringName) -> int:
	return int(completed_by_id.get(id, 0))


func count_events(type: StringName, id: StringName, reason: StringName = &"") -> int:
	var total := 0
	for event: Dictionary in events:
		if event.get("type", &"") != type or event.get("interactable_id", &"") != id:
			continue
		if reason != &"" and event.get("reason", &"") != reason:
			continue
		total += 1
	return total


func last_event(type: StringName, id: StringName) -> Dictionary:
	for index in range(events.size() - 1, -1, -1):
		var event: Dictionary = events[index]
		if event.get("type", &"") == type and event.get("interactable_id", &"") == id:
			return event
	return {}


func _on_event(event: Dictionary) -> void:
	events.append(event)
	if event.get("type", &"") == &"completed":
		var id: StringName = event.get("interactable_id", &"")
		completed_by_id[id] = int(completed_by_id.get(id, 0)) + 1


func _on_registered(id: StringName, interactable: Node) -> void:
	if id == &"chunk_gate":
		chunk_registered.append(interactable.get_instance_id())


func _on_unregistered(id: StringName) -> void:
	if id == &"chunk_gate":
		chunk_unregistered += 1


func _on_cell_removed(path: String, _layer: Node3D) -> void:
	cell_removals.append(path)


func _on_cell_detached(path: String, _kind: String) -> void:
	cell_removals.append(path)


func run() -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	await process_frame
	await physics_frame
	await physics_frame
	registry = scene.registry
	controller = scene.controller
	registry.interaction_event.connect(_on_event)
	registry.interactable_registered.connect(_on_registered)
	registry.interactable_unregistered.connect(_on_unregistered)
	check(scene.streamer.has_signal("cell_removed") or scene.streamer.has_signal("cell_detached"),
		"Streamer exposes a chunk removal notification")
	if scene.streamer.has_signal("cell_removed"):
		scene.streamer.cell_removed.connect(_on_cell_removed)
	elif scene.streamer.has_signal("cell_detached"):
		scene.streamer.cell_detached.connect(_on_cell_detached)
	if registry.get_interactable(&"chunk_gate") != null:
		chunk_registered.append(registry.get_interactable(&"chunk_gate").get_instance_id())

	_test_registration()
	await _test_door_and_inputs()
	_test_sign()
	_test_switch_hold_and_cooldown()
	_test_pickup_and_context()
	_test_multi_action_panel()
	_test_directional_selection()
	await _test_line_of_sight()
	await _test_streamed_chunks()
	_test_adapter_reuses_vehicle_api()
	_test_events_are_generic()
	_finish()


func _test_registration() -> void:
	var kinds := {}
	for id: StringName in scene.objects:
		kinds[String(id)] = scene.objects[id].kind_name()
	check(kinds.get("front_door", "") == "door", "Door kind registered")
	check(kinds.get("parking_notice", "") == "sign", "Sign kind registered")
	check(kinds.get("breaker_switch", "") == "switch", "Switch kind registered")
	check(kinds.get("supply_crate", "") == "pickup", "Pickup kind registered")
	check(kinds.get("roof_latch", "") == "contextual", "Contextual kind registered")
	check(scene.static_count == 9, "Nine static representative objects registered")
	check(registry.count() == scene.static_count + 1, "Streamed chunk object registered on load")
	check(registry.get_interactable(&"chunk_gate") != null, "Chunk gate is registered")
	check(BINDINGS.prompt_label(INTERACT, &"keyboard") == "E", "Primary keyboard prompt uses existing E binding")
	check(BINDINGS.prompt_label(INTERACT, &"controller") == "A", "Primary controller prompt uses face button A")
	check(BINDINGS.prompt_label(KEEP, &"keyboard") == "1" and BINDINGS.prompt_label(KEEP, &"controller") == "X",
		"Keep action reuses existing 1 binding with controller X")
	check(BINDINGS.prompt_label(CLOSE, &"keyboard") == "2" and BINDINGS.prompt_label(CLOSE, &"controller") == "Y",
		"Close action reuses existing 2 binding with controller Y")


func _test_door_and_inputs() -> void:
	var door: Node3D = scene.objects[&"front_door"]
	check(goto_zone(Vector3.ZERO) == door, "Nearest faced object becomes focus")
	check(prompt() == "E  Open front door", "Keyboard prompt shows binding, verb and name: " + prompt())

	check(goto_zone(Vector3(0, 0, 0.6)) == null, "Object beyond interaction distance is ignored")
	check(prompt() == "", "Prompt clears out of range")
	check(goto_zone(Vector3.ZERO, Vector3(0, 0, 1)) == null, "Object behind the player is ignored")
	check(goto_zone(Vector3.ZERO, Vector3(1, 0, 0)) == null, "Object outside the facing cone is ignored")
	check(goto_zone(Vector3.ZERO) == door, "Turning back restores focus")

	door.set_available(false)
	controller.refresh_focus()
	check(controller.focus == null and prompt() == "", "Availability flag hides an otherwise valid target")
	door.set_available(true)
	controller.refresh_focus()
	check(controller.focus == door, "Availability flag restores focus")

	# Keyboard: real physical E event through the existing InputMap binding.
	send_key(KEY_E, true)
	check(Input.is_action_pressed(INTERACT), "Keyboard E maps to vehicle_interact")
	check(controller.device == &"keyboard", "Keyboard event selects the keyboard prompt device")
	controller.step(0.0)
	check(scene.door_open, "Keyboard E completes the door action")
	check(completed_count(&"front_door") == 1, "Door completion emitted once for keyboard input")
	check(controller.was_consumed(INTERACT), "Consumed primary action is reported to the legacy handler")
	check(count_events(&"completed", &"front_door") == 1, "Registry emitted one door completion event")
	send_key(KEY_E, false)
	controller.step(0.0)
	check(not Input.is_action_pressed(INTERACT), "Keyboard E release clears the action")
	check(prompt() == "E  Close front door", "Verb and prompt update after state change: " + prompt())

	# Controller: real joypad A event through the added controller binding.
	var pad_press := make_pad(JOY_BUTTON_A, true)
	check(InputMap.event_is_action(pad_press, INTERACT), "Controller A event maps to vehicle_interact")
	send_pad(JOY_BUTTON_A, true)
	check(Input.is_action_pressed(INTERACT), "Controller A press drives the existing action")
	check(controller.device == &"controller", "Controller event selects the controller prompt device")
	controller.step(0.0)
	check(not scene.door_open, "Controller A completes the door action")
	check(completed_count(&"front_door") == 2, "Door completion emitted once for controller input")
	check(prompt() == "A  Open front door", "Controller prompt shows A binding: " + prompt())
	send_pad(JOY_BUTTON_A, false)
	controller.step(0.0)
	check(not Input.is_action_pressed(INTERACT), "Controller A release clears the action")

	send_key(KEY_E, false)
	controller.step(0.0)
	check(prompt() == "E  Open front door", "Keyboard event restores the keyboard prompt")
	check(not controller.was_consumed(INTERACT), "Idle step consumes no action")

	# Controller prompt through the pure event handler, without touching action state.
	controller.handle_input_event(make_pad(JOY_BUTTON_A, true))
	check(prompt() == "A  Open front door", "Prompt handler follows controller input")
	controller.handle_input_event(make_key(KEY_E, true))
	check(prompt() == "E  Open front door", "Prompt handler follows keyboard input")


func _test_sign() -> void:
	var notice: Node3D = scene.objects[&"parking_notice"]
	check(goto_zone(Vector3(20, 0, 0)) == notice, "Sign becomes focus")
	check(prompt() == "E  Read parking notice", "Sign prompt: " + prompt())
	tap(INTERACT)
	check(scene.sign_reads == 1, "Sign action invoked")
	check(prompt() == "E  Read parking notice", "Instant action without cooldown remains available")
	tap(INTERACT)
	check(scene.sign_reads == 2 and completed_count(&"parking_notice") == 2, "Sign action repeated cleanly")


func _test_switch_hold_and_cooldown() -> void:
	var breaker: Node3D = scene.objects[&"breaker_switch"]
	check(goto_zone(Vector3(40, 0, 0)) == breaker, "Switch becomes focus")
	check(prompt() == "E  Hold: Flip breaker switch", "Hold prompt: " + prompt())
	check(breaker.is_action_available(&"primary"), "Switch action starts available")

	# Cancelable hold: release before completion.
	press(INTERACT, 0.2)
	check(not scene.switch_on and scene.switch_flips == 0, "Hold does not complete early")
	check(prompt() == "E  Hold: Flip breaker switch  40%", "Hold prompt shows progress: " + prompt())
	check(count_events(&"started", &"breaker_switch") == 1, "Hold start event emitted")
	check(count_events(&"progress", &"breaker_switch") == 1, "Hold progress event emitted")
	release(INTERACT)
	check(not scene.switch_on and scene.switch_flips == 0, "Released hold is canceled before effect")
	check(count_events(&"cancelled", &"breaker_switch", &"released") == 1, "Hold release emits cancelled(released)")
	check(prompt() == "E  Hold: Flip breaker switch", "Prompt clears hold progress after cancel")

	# Cancelable hold: focus lost while holding.
	press(INTERACT, 0.2)
	scene.set_actor(Vector3(40, 0, 8), Vector3(0, 0, -1))
	controller.step(0.1)
	check(not scene.switch_on, "Lost-focus hold is canceled before effect")
	check(count_events(&"cancelled", &"breaker_switch", &"lost_focus") == 1, "Hold lost focus emits cancelled(lost_focus)")
	release(INTERACT)

	# Cancelable hold: controller inactive or input disabled.
	goto_zone(Vector3(40, 0, 0))
	press(INTERACT, 0.2)
	scene.set_actor_active(false)
	controller.step(0.1)
	check(not scene.switch_on, "Inactive controller cancels a hold")
	check(count_events(&"cancelled", &"breaker_switch", &"disabled") == 1, "Inactive hold emits cancelled(disabled)")
	release(INTERACT)
	scene.set_actor_active(true)
	controller.refresh_focus()

	# Full hold completes, then cooldown blocks immediate reuse.
	press(INTERACT, 0.25)
	check(prompt() == "E  Hold: Flip breaker switch  50%", "Second fixed step reaches half hold: " + prompt())
	scene.controller.step(0.25)
	check(scene.switch_on and scene.switch_flips == 1, "Completed hold invokes its effect once")
	check(completed_count(&"breaker_switch") == 1, "Hold completion emitted once")
	check(breaker.cooldown_remaining(&"primary") > 0.99, "Cooldown starts after completion")
	check(controller.focus == null and prompt() == "", "Cooling-down action is not focusable")

	controller.step(0.1)
	check(not controller.was_consumed(INTERACT), "Held input does not retrigger after completion")
	release(INTERACT)
	press(INTERACT, 0.1)
	check(scene.switch_flips == 1, "Action is blocked during cooldown")
	check(not controller.was_consumed(INTERACT), "Cooldown attempt consumes no action")
	release(INTERACT)
	controller.step(0.5)
	check(controller.focus == null and breaker.cooldown_remaining(&"primary") > 0.0, "Cooldown still active before expiry")
	controller.step(0.3)
	check(breaker.cooldown_remaining(&"primary") <= 0.0, "Cooldown expires after its duration")
	check(controller.focus == breaker, "Action becomes focusable again after cooldown")
	check(prompt() == "E  Hold: Flip breaker switch", "Prompt returns after cooldown: " + prompt())

	press(INTERACT, 0.5)
	check(not scene.switch_on and scene.switch_flips == 2, "Action completes again after cooldown")
	release(INTERACT)


func _test_pickup_and_context() -> void:
	var crate: Node3D = scene.objects[&"supply_crate"]
	check(goto_zone(Vector3(60, 0, 0)) == crate, "Pickup becomes focus")
	check(prompt() == "E  Take supply crate", "Pickup prompt: " + prompt())
	check(crate.is_available(), "Pickup condition starts true")
	tap(INTERACT)
	check(scene.picked_up, "Pickup invoked")
	check(not (crate.get_node("Visual") as Node3D).visible, "Pickup visual hides on invoke")
	check(completed_count(&"supply_crate") == 1, "Pickup completed once")
	check(not crate.is_action_available(&"primary") and not crate.has_available_action(),
		"Pickup availability condition blocks reuse")
	check(controller.focus == null and prompt() == "", "Unavailable pickup is not focusable")
	press(INTERACT, 0.0)
	release(INTERACT)
	check(scene.sign_reads == 2 and completed_count(&"supply_crate") == 1, "Blocked pickup press triggers no other action")

	var latch: Node3D = scene.objects[&"roof_latch"]
	check(goto_zone(Vector3(80, 0, 0)) == null, "Contextual action is hidden while its condition is false")
	scene.context_ready = true
	controller.refresh_focus()
	check(controller.focus == latch, "Contextual action appears when its condition becomes true")
	check(prompt() == "E  Hold: Release roof latch", "Contextual hold prompt: " + prompt())
	press(INTERACT, 0.2)
	check(prompt() == "E  Hold: Release roof latch  50%", "Contextual hold progress: " + prompt())
	scene.context_ready = false
	controller.step(0.1)
	check(scene.context_releases == 0, "Lost availability cancels a hold before effect")
	check(count_events(&"cancelled", &"roof_latch", &"unavailable") == 1,
		"Lost availability emits cancelled(unavailable)")
	release(INTERACT)
	check(controller.focus == null, "Canceled hold target stays hidden while unavailable")
	scene.context_ready = true
	controller.refresh_focus()
	check(controller.focus == latch, "Contextual target returns when condition is true")
	press(INTERACT, 0.2)
	controller.step(0.2)
	check(scene.context_releases == 1, "Contextual hold completes")
	check(not scene.context_ready and controller.focus == null, "Contextual action effect updates availability")
	release(INTERACT)


func _test_multi_action_panel() -> void:
	var panel: Node3D = scene.objects[&"junction_panel"]
	check(goto_zone(Vector3(90, 0, 0)) == panel, "Multi-action panel becomes focus")
	check(prompt() == "1  Keep junction panel    2  Close junction panel", "Multi-action keyboard prompt: " + prompt())
	controller.handle_input_event(make_pad(JOY_BUTTON_X, true))
	check(prompt() == "X  Keep junction panel    Y  Close junction panel", "Multi-action controller prompt: " + prompt())
	controller.handle_input_event(make_key(KEY_1, true))
	tap(KEEP)
	check(scene.panel_choice == &"keep" and scene.panel_calls == 1, "First existing choice binding runs its action")
	check(last_event(&"completed", &"junction_panel").get("payload", {}).get("choice", "") == "keep",
		"Action payload is carried in the generic completion event")
	tap(CLOSE)
	check(scene.panel_choice == &"close" and scene.panel_calls == 2, "Second existing choice binding runs its action")


func _test_directional_selection() -> void:
	check(goto_zone(Vector3(100, 0, 0)) == scene.objects[&"left_plaque"],
		"Tie break is deterministic when two faced targets have equal score")
	check(controller.select_direction(Vector2(1, 0)) == scene.objects[&"right_plaque"],
		"Directional selection chooses the right-hand target")
	check(prompt() == "E  Inspect right plaque", "Directional focus drives the prompt: " + prompt())
	tap(INTERACT)
	check(scene.plaques["right"] == 1 and scene.plaques["left"] == 0, "Right-hand target received the action")
	check(controller.select_direction(Vector2(-1, 0)) == scene.objects[&"left_plaque"],
		"Directional selection chooses the left-hand target")
	tap(INTERACT)
	check(scene.plaques["left"] == 1 and scene.plaques["right"] == 1, "Left-hand target received the action")
	controller.clear_preferred_direction()

	check(goto_zone(Vector3(100, 0, 0), Vector3(0.5145, 0, -0.8575)) == scene.objects[&"right_plaque"],
		"Facing the right target selects it from the cone")
	check(goto_zone(Vector3(100, 0, 0), Vector3(-0.5145, 0, -0.8575)) == scene.objects[&"left_plaque"],
		"Facing the left target selects it from the cone")
	check(goto_zone(Vector3(100, 0, 0), Vector3(0, 0, 1)) == null,
		"Both directional targets leave focus when facing away")


func _test_line_of_sight() -> void:
	check(goto_zone(Vector3(140, 0, 0)) == null, "Occluded target has no focus despite being in range and faced")
	check(registry.get_interactable(&"hidden_beacon") != null, "Occluded target stays registered")
	check(prompt() == "", "Occluded target shows no prompt")
	scene.set_occluder_enabled(false)
	await physics_frame
	await physics_frame
	await process_frame
	controller.refresh_focus()
	check(controller.focus == scene.objects[&"hidden_beacon"], "Target becomes focus when line of sight clears")
	check(prompt() == "E  Check beacon", "Unoccluded prompt: " + prompt())
	tap(INTERACT)
	check(scene.beacon_checks == 1, "Unoccluded target action invoked")
	scene.set_occluder_enabled(true)
	await physics_frame
	await physics_frame
	await process_frame
	controller.refresh_focus()
	check(controller.focus == null, "Returning occluder blocks focus again")
	check(scene.beacon_checks == 1, "Blocked target received no extra action")


func _test_streamed_chunks() -> void:
	release_all()
	controller.reset_input_state()
	# Double install must not duplicate stream listeners or registrations.
	scene.install_stream_bridge()
	scene.install_stream_bridge()
	var chunk_a_before: Node3D = scene.streamer.resident_layer(CHUNK_A) as Node3D
	var chunk_b_before: Node3D = scene.streamer.resident_layer(CHUNK_B) as Node3D
	check(chunk_a_before != null and chunk_b_before == null, "Chunk A starts resident and chunk B is unloaded")
	var gate_a: Node3D = chunk_a_before.get_node("ChunkGate") as Node3D
	check(registry.get_interactable(&"chunk_gate") == gate_a, "Chunk A interactable is the registered instance")
	check(chunk_registered.size() == 1 and int(chunk_registered[0]) == gate_a.get_instance_id(),
		"Chunk A registered exactly once despite auto-register and bridge scan")
	check(goto_zone(Vector3(200, 0, 0)) == gate_a, "Chunk A interactable becomes focus")
	check(prompt() == "E  Open chunk gate", "Chunk A prompt: " + prompt())
	tap(INTERACT)
	check(chunk_a_before.invocations == 1, "Chunk A action invoked once")
	check(completed_count(&"chunk_gate") == 1, "Chunk A completion emitted once")
	check(scene.streamer.resident_layer(CHUNK_A) == chunk_a_before, "Chunk A stays resident during use")

	# Stream to chunk B. The streamer unloads A and attaches B.
	scene.streamer.load_now(Vector3(260, 0, 0))
	await process_frame
	await physics_frame
	check(scene.streamer.resident_layer(CHUNK_A) == null, "Chunk A unloaded at distant focus")
	check(scene.streamer.resident_layer(CHUNK_B) != null, "Chunk B loaded at new focus")
	check(cell_removals == [CHUNK_A], "Streamer notified chunk A removal: " + str(cell_removals))
	check(chunk_unregistered >= 1, "Chunk A interactable unregistered on unload")
	check(not is_instance_valid(chunk_a_before), "Unloaded chunk A instance was freed")
	var chunk_b: Node3D = scene.streamer.resident_layer(CHUNK_B) as Node3D
	var gate_b: Node3D = chunk_b.get_node("ChunkGate") as Node3D
	check(registry.get_interactable(&"chunk_gate") == gate_b, "Chunk B gate replaces chunk A gate under the same id")
	check(not is_instance_valid(chunk_a_before) or gate_a != registry.get_interactable(&"chunk_gate"),
		"No stale chunk A reference remains after unload")
	check(registry.count() == scene.static_count + 1, "Registry holds one chunk gate after swap")
	check(chunk_registered.size() == 2 and int(chunk_registered[1]) == gate_b.get_instance_id(),
		"Chunk B registered exactly once")
	check(goto_zone(Vector3(260, 0, 0)) == gate_b, "Chunk B interactable becomes focus")
	tap(INTERACT)
	check(chunk_b.invocations == 1 and completed_count(&"chunk_gate") == 2, "Chunk B action emitted once")
	var payload_b: Dictionary = last_event(&"completed", &"chunk_gate").get("payload", {})
	check(payload_b.get("chunk", "") == "B", "Chunk B payload identifies its fixture")

	# Unload everything with no replacement.
	scene.streamer.load_now(Vector3(1000, 0, 0))
	await process_frame
	await physics_frame
	check(scene.streamer.resident_layer(CHUNK_B) == null, "Chunk B unloaded at far focus")
	check(cell_removals == [CHUNK_A, CHUNK_B], "Streamer notified chunk B removal: " + str(cell_removals))
	check(chunk_unregistered >= 2, "Chunk B interactable unregistered on unload")
	check(not is_instance_valid(chunk_b), "Unloaded chunk B instance was freed")
	check(registry.get_interactable(&"chunk_gate") == null, "No chunk gate remains registered after unload")
	check(registry.count() == scene.static_count, "Only static interactables remain registered")
	check(goto_zone(Vector3(1000, 0, 0)) == null and prompt() == "", "No stale chunk target is focusable after unload")

	# Restore chunk A and verify single listeners and fresh state.
	scene.streamer.load_now(Vector3(200, 0, 0))
	await physics_frame
	var chunk_a_restored: Node3D = scene.streamer.resident_layer(CHUNK_A) as Node3D
	check(chunk_a_restored != null and chunk_a_restored != chunk_a_before, "Chunk A reload creates a fresh instance")
	var gate_a_restored: Node3D = chunk_a_restored.get_node("ChunkGate") as Node3D
	check(gate_a_restored != gate_a, "Restored chunk A has a fresh interactable instance")
	check(registry.get_interactable(&"chunk_gate") == gate_a_restored, "Restored chunk A registers the fresh instance")
	check(registry.count() == scene.static_count + 1, "Restored chunk registers exactly once")
	check(chunk_registered.size() == 3 and int(chunk_registered[2]) == gate_a_restored.get_instance_id(),
		"Restored chunk A registered exactly once with double-installed bridge")
	check(goto_zone(Vector3(200, 0, 0)) == gate_a_restored, "Restored chunk A interactable becomes focus")
	check(prompt() == "E  Open chunk gate", "Restored chunk prompt: " + prompt())
	tap(INTERACT)
	check(chunk_a_restored.invocations == 1, "Restored chunk A action invoked once on the new instance")
	check(completed_count(&"chunk_gate") == 3, "Restored chunk completion emitted exactly once")
	var chunk_sequence: Array = []
	for event: Dictionary in events:
		if event.get("type", &"") == &"completed" and event.get("interactable_id", &"") == &"chunk_gate":
			chunk_sequence.append(event.get("payload", {}).get("chunk", ""))
	check(chunk_sequence == ["A", "B", "A"], "Chunk completion sequence has no duplicate events: " + str(chunk_sequence))
	for entry: Variant in registry.get_interactables():
		check(entry != gate_a and entry != gate_b, "Registry has no stale chunk gate reference")
	check(count_events(&"completed", &"chunk_gate") == 3, "Registry events contain one completion per chunk use")


func _test_adapter_reuses_vehicle_api() -> void:
	release_all()
	var stub := StubDriver.new()
	stub.name = "StubPilotDriver"
	stub.body = CharacterBody3D.new()
	stub.body.name = "Truck"
	stub.add_child(stub.body)
	stub.walker = Node3D.new()
	stub.walker.name = "Wilson"
	stub.walker.position = Vector3(1.7, 0, 0)
	stub.add_child(stub.walker)
	root.add_child(stub)
	var adapter: Node = ADAPTER.new()
	stub.add_child(adapter)
	adapter.install(stub)
	adapter.step(0.0)
	check(adapter.registry.count() == 1 and adapter.focus_id() == &"pilot.suav", "Adapter registers the SUAV entry target")
	check(adapter.prompt() == "E  Enter SUAV", "Adapter prompt reuses the primary binding: " + adapter.prompt())
	check(adapter.owns_input(INTERACT), "Adapter claims the primary input while the SUAV target is focused")
	stub.walker.position = Vector3(12, 0, 0)
	adapter.step(0.0)
	check(adapter.focus_id() == &"" and not adapter.owns_input(INTERACT),
		"On foot away from a clear door, the adapter releases focus to the legacy path")
	stub.walker.position = Vector3(1.7, 0, 0)
	adapter.step(0.0)
	check(adapter.focus_id() == &"pilot.suav", "Walking back to a clear door restores SUAV focus")
	Input.action_press(INTERACT)
	adapter.step(0.0)
	check(stub.truck_calls == 1 and not stub.on_foot, "Adapter invoke calls the existing interact_with_truck API")
	check(adapter.was_consumed(INTERACT), "Adapter reports consumed input to the legacy E handler")
	check(adapter.action_succeeded(INTERACT), "Adapter reports a successful vehicle action to the driver")
	Input.action_release(INTERACT)
	adapter.step(0.0)
	check(adapter.focus_id() == &"pilot.suav" and adapter.prompt().begins_with("E  ") and adapter.prompt().contains("SUAV"),
		"Adapter keeps the SUAV target focused after entry: " + adapter.prompt())
	stub.allow_interaction = false
	Input.action_press(INTERACT)
	adapter.step(0.0)
	check(stub.truck_calls == 2 and not stub.on_foot, "Rejected vehicle action leaves player state unchanged")
	check(adapter.was_consumed(INTERACT), "Rejected vehicle action still consumes the primary input")
	check(not adapter.action_succeeded(INTERACT), "Adapter reports a rejected vehicle action to the driver")
	Input.action_release(INTERACT)
	adapter.step(0.0)
	stub.allow_interaction = true
	Input.action_press(INTERACT)
	adapter.step(0.0)
	check(stub.truck_calls == 3 and stub.on_foot, "Adapter exits through the existing vehicle API")
	check(adapter.action_succeeded(INTERACT), "Successful exit reports success to the driver")
	Input.action_release(INTERACT)
	adapter.step(0.0)
	stub.queue_free()
	await process_frame


func _test_events_are_generic() -> void:
	var allowed := {}
	for key: String in EVENT_KEYS:
		allowed[key] = true
	for key: String in OPTIONAL_EVENT_KEYS:
		allowed[key] = true
	var shape_ok := true
	var extra_keys := {}
	for event: Dictionary in events:
		for key: String in EVENT_KEYS:
			if not event.has(key):
				shape_ok = false
		for key: Variant in event.keys():
			if not allowed.has(String(key)):
				extra_keys[String(key)] = true
	check(shape_ok, "Every interaction event has the generic base fields")
	check(extra_keys.is_empty(), "Interaction events contain no narrative fields: " + str(extra_keys.keys()))
	var completed_ids := {}
	for id: StringName in completed_by_id:
		completed_ids[String(id)] = completed_count(id)
	check(completed_count(&"front_door") == 2, "Door completion count")
	check(completed_count(&"parking_notice") == 2, "Sign completion count")
	check(completed_count(&"breaker_switch") == 2, "Switch completion count")
	check(completed_count(&"supply_crate") == 1, "Pickup completion count")
	check(completed_count(&"roof_latch") == 1, "Contextual completion count")
	check(completed_count(&"junction_panel") == 2, "Multi-action completion count")
	check(completed_count(&"left_plaque") == 1 and completed_count(&"right_plaque") == 1, "Directional completion counts")
	check(completed_count(&"hidden_beacon") == 1, "Line-of-sight completion count")
	check(count_events(&"focus_changed", &"hidden_beacon") >= 1, "Focus changes emit generic events")
	check(count_events(&"started", &"breaker_switch") == 5, "Every completed or canceled hold emitted one start event")
	print("PASS: completed counts ", JSON.stringify(completed_ids))


func _finish() -> void:
	release_all()
	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("PASS: ", checks, " world interaction checks passed, 0 failed.")
		quit(0)
	else:
		print("FAIL: ", failures.size(), " of ", checks, " world interaction checks failed.")
		for failure: String in failures:
			print("  - ", failure)
		quit(1)
