extends Node3D
## Selects the best nearby interactable and runs its actions.
## Input uses existing InputMap actions so keyboard and controller share one path.
## Hold actions are cancelable on release, lost focus, loss of availability,
## line-of-sight loss, or when input becomes inactive.

signal focus_changed(interactable_id: StringName, prompt: String)
signal prompt_changed(prompt: String)
signal interaction_started(interactable_id: StringName, action_id: StringName)
signal interaction_progress(interactable_id: StringName, action_id: StringName, progress: float)
signal interaction_completed(interactable_id: StringName, action_id: StringName, payload: Dictionary)
signal interaction_cancelled(interactable_id: StringName, action_id: StringName, reason: StringName)
signal interaction_failed(interactable_id: StringName, action_id: StringName, reason: StringName)

const REGISTRY_GROUP := &"world_interaction_registry"
const BINDINGS := preload("res://world_interaction/interaction_bindings.gd")

@export var actor_eye_offset := Vector3(0, 1.1, 0)
@export var obstacle_mask := 1
@export var focus_angle_weight := 0.75
@export var direction_weight := 1.5
@export var auto_step := false

var registry: Node = null
var actor_position: Callable = Callable()
var actor_forward: Callable = Callable()
var active_check: Callable = Callable()
var sight_exclude: Callable = Callable()
var input_enabled := true
var device: StringName = &"keyboard"
var focus: Node = null
var preferred_direction := Vector2.ZERO

var _hold: Dictionary = {}
var _held_actions: Dictionary = {}
var _consumed: Dictionary = {}
var _succeeded: Dictionary = {}
var _last_prompt := ""
var _focus_id: StringName = &""


func _ready() -> void:
	if registry == null:
		registry = _find_registry()


func setup(registry_node: Node = null) -> void:
	BINDINGS.ensure_existing_bindings()
	if registry != null and is_instance_valid(registry) and registry.has_signal("interactable_unregistered") \
			and registry.interactable_unregistered.is_connected(_on_interactable_unregistered):
		registry.interactable_unregistered.disconnect(_on_interactable_unregistered)
	if registry_node != null:
		registry = registry_node
	elif registry == null:
		registry = _find_registry()
	if registry != null and is_instance_valid(registry) and registry.has_signal("interactable_unregistered") \
			and not registry.interactable_unregistered.is_connected(_on_interactable_unregistered):
		registry.interactable_unregistered.connect(_on_interactable_unregistered)


func _physics_process(delta: float) -> void:
	if auto_step:
		step(delta)


func _input(event: InputEvent) -> void:
	handle_input_event(event)


func handle_input_event(event: InputEvent) -> void:
	var next: StringName = BINDINGS.device_for_event(event)
	if next != &"" and next != device:
		device = next
		refresh_prompt()


func set_actor(position_source: Callable, forward_source: Callable, active_source: Callable = Callable()) -> void:
	actor_position = position_source
	actor_forward = forward_source
	active_check = active_source


func set_input_enabled(enabled: bool) -> void:
	if input_enabled == enabled:
		return
	input_enabled = enabled
	if not enabled:
		_cancel_hold(&"disabled")
		_set_focus(null)


func reset_input_state() -> void:
	_cancel_hold(&"cancelled")
	_held_actions.clear()
	_consumed.clear()
	_succeeded.clear()
	preferred_direction = Vector2.ZERO
	_set_focus(null)


func was_consumed(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	return bool(_consumed.get(input_action, false))


func action_succeeded(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	return bool(_succeeded.get(input_action, true))


func owns_input(input_action: StringName = BINDINGS.PRIMARY_ACTION) -> bool:
	if focus == null or not is_instance_valid(focus) or not focus.is_inside_tree():
		return false
	if not focus.has_method("get_actions"):
		return false
	for action: Dictionary in focus.get_actions():
		var action_id: StringName = action.get("id", &"")
		if StringName(action.get("input_action", BINDINGS.PRIMARY_ACTION)) == input_action \
				and focus.is_action_available(action_id):
			return true
	return false


func get_focus_id() -> StringName:
	if focus == null or not is_instance_valid(focus) or not focus.is_inside_tree():
		return &""
	return _focus_id


func hold_progress() -> float:
	if _hold.is_empty():
		return 0.0
	var hold_time := maxf(float(_hold.get("hold_seconds", 0.0)), 0.0001)
	return clampf(float(_hold.get("elapsed", 0.0)) / hold_time, 0.0, 1.0)


# --- Selection -------------------------------------------------------------

func find_focus(direction: Vector2 = Vector2.INF) -> Node:
	if registry == null or not is_instance_valid(registry):
		registry = _find_registry()
	if registry == null or not is_instance_valid(registry):
		return null
	if not actor_position.is_valid() or not actor_forward.is_valid():
		return null
	var position_value: Variant = actor_position.call()
	if not (position_value is Vector3):
		return null
	var forward := Vector3.FORWARD
	if actor_forward.is_valid():
		var forward_value: Variant = actor_forward.call()
		if forward_value is Vector3:
			var raw := forward_value as Vector3
			var flat_raw := Vector3(raw.x, 0.0, raw.z)
			if flat_raw.length_squared() > 0.0001:
				forward = flat_raw.normalized()
	var right := forward.cross(Vector3.UP)
	if right.length_squared() > 0.0001:
		right = right.normalized()
	var origin: Vector3 = (position_value as Vector3) + actor_eye_offset
	var use_direction: Vector2 = preferred_direction if direction == Vector2.INF else direction
	var dir_ready := use_direction.length_squared() > 0.0001
	var desired := Vector3.ZERO
	if dir_ready:
		desired = (right * use_direction.x + forward * use_direction.y).normalized()
	var best: Node = null
	var best_score := INF
	for entry: Variant in registry.get_interactables():
		if not is_instance_valid(entry) or not (entry is Node) or not (entry as Node).is_inside_tree():
			continue
		var target := entry as Node
		if not target.has_method("is_world_interactable") or not target.has_method("has_available_action"):
			continue
		if not target.has_available_action():
			continue
		var target_pos: Vector3 = target.focus_position()
		var to_target := target_pos - origin
		var distance := to_target.length()
		if distance > float(target.max_distance):
			continue
		var flat := Vector3(to_target.x, 0.0, to_target.z)
		var flat_len := flat.length()
		var flat_dir := flat / flat_len if flat_len > 0.0001 else forward
		var angle := 0.0
		if bool(target.requires_facing) and flat_len > 0.0001:
			angle = acos(clampf(forward.dot(flat_dir), -1.0, 1.0))
			var limit := deg_to_rad(clampf(float(target.max_angle_deg), 0.0, 180.0))
			if limit < PI and angle > limit:
				continue
		if bool(target.require_line_of_sight) and not _has_line_of_sight(target, origin, target_pos):
			continue
		var angle_limit := deg_to_rad(maxf(clampf(float(target.max_angle_deg), 1.0, 180.0), 1.0))
		var score := distance + (angle / angle_limit) * focus_angle_weight
		if dir_ready:
			score += (1.0 - flat_dir.dot(desired)) * direction_weight
		var target_id: StringName = target.interaction_id
		if best == null or score < best_score - 0.000001 or (absf(score - best_score) <= 0.000001 \
				and String(target_id) < String(best.interaction_id)):
			best = target
			best_score = score
	return best


func select_direction(direction: Vector2) -> Node:
	preferred_direction = direction
	if not _hold.is_empty():
		_cancel_hold(&"lost_focus")
	_set_focus(find_focus())
	_refresh_prompt()
	return focus


func clear_preferred_direction() -> Node:
	preferred_direction = Vector2.ZERO
	refocus()
	return focus


func refocus() -> Node:
	if not _hold.is_empty():
		_cancel_hold(&"lost_focus")
	_set_focus(find_focus())
	_refresh_prompt()
	return focus


func refresh_focus() -> Node:
	return refocus()


func _has_line_of_sight(target: Node, from: Vector3, to: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var world := get_world_3d()
	if world == null:
		return true
	var space := world.direct_space_state
	if space == null:
		return true
	var mask := int(target.sight_mask)
	if mask == 0:
		mask = obstacle_mask
	var exclude: Array[RID] = []
	if sight_exclude.is_valid():
		var extra: Variant = sight_exclude.call()
		if extra is Array:
			for rid: Variant in extra:
				if rid is RID:
					exclude.append(rid as RID)
	var query := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return true
	var collider: Variant = hit.get("collider")
	if collider is Node:
		var node := collider as Node
		if node == target or target.is_ancestor_of(node) or node.is_ancestor_of(target):
			return true
	var hit_position: Vector3 = hit.get("position", to)
	return from.distance_to(hit_position) >= from.distance_to(to) - 0.05


# --- Step and actions ------------------------------------------------------

func step(delta: float) -> void:
	_consumed.clear()
	_succeeded.clear()
	if registry == null or not is_instance_valid(registry):
		registry = _find_registry()
	var active := input_enabled and _is_active()
	if registry == null or not is_instance_valid(registry):
		_cancel_hold(&"unavailable")
		_set_focus(null)
		_update_edges()
		_refresh_prompt()
		return
	registry.advance(delta)
	if not active:
		_cancel_hold(&"disabled")
		_set_focus(null)
		_update_edges()
		_refresh_prompt()
		return
	var candidate: Node = find_focus()
	if not _hold.is_empty():
		_step_hold(candidate, delta)
		_update_edges()
		if _hold.is_empty():
			_set_focus(find_focus())
		_refresh_prompt()
		return
	_set_focus(candidate)
	if focus != null:
		for action: Dictionary in focus.get_actions():
			var action_id: StringName = action.get("id", &"")
			var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
			if _consumed.has(input_action):
				continue
			if not focus.is_action_available(action_id):
				continue
			if not Input.is_action_pressed(input_action) and not Input.is_action_just_pressed(input_action):
				continue
			if bool(_held_actions.get(input_action, false)):
				continue
			_consumed[input_action] = true
			_begin_action(focus, action, delta)
			break
	_update_edges()
	if _hold.is_empty():
		_set_focus(find_focus())
	_refresh_prompt()


func _begin_action(target: Node, action: Dictionary, delta: float) -> void:
	var action_id: StringName = action.get("id", &"")
	var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
	var hold_time: float = target.effective_hold(action)
	if hold_time <= 0.0:
		_complete_action(target, action_id)
		return
	_hold = {
		"target": target,
		"action_id": action_id,
		"input_action": input_action,
		"elapsed": 0.0,
		"hold_seconds": hold_time,
	}
	var target_id: StringName = target.interaction_id
	interaction_started.emit(target_id, action_id)
	_publish(&"started", target, action_id, {})
	_hold["elapsed"] = maxf(delta, 0.0)
	var progress := clampf(float(_hold["elapsed"]) / hold_time, 0.0, 1.0)
	if progress >= 1.0:
		_finish_hold(target, action_id)
	elif progress > 0.0:
		interaction_progress.emit(target_id, action_id, progress)
		_publish(&"progress", target, action_id, {"progress": progress})


func _step_hold(candidate: Node, delta: float) -> void:
	var target: Variant = _hold.get("target")
	var action_id: StringName = _hold.get("action_id", &"")
	var input_action: StringName = _hold.get("input_action", BINDINGS.PRIMARY_ACTION)
	if not is_instance_valid(target) or not (target as Node).is_inside_tree():
		_cancel_hold(&"removed")
		return
	if not Input.is_action_pressed(input_action):
		_cancel_hold(&"released")
		return
	if not target.is_action_available(action_id):
		_cancel_hold(&"unavailable")
		return
	if candidate != target:
		_cancel_hold(&"lost_focus")
		return
	var hold_time := maxf(float(_hold.get("hold_seconds", 0.0)), 0.0001)
	_hold["elapsed"] = float(_hold.get("elapsed", 0.0)) + maxf(delta, 0.0)
	var progress := clampf(float(_hold["elapsed"]) / hold_time, 0.0, 1.0)
	var target_id: StringName = target.interaction_id
	if progress < 1.0:
		interaction_progress.emit(target_id, action_id, progress)
		_publish(&"progress", target, action_id, {"progress": progress})
		return
	_finish_hold(target, action_id)


func _finish_hold(target: Node, action_id: StringName) -> void:
	_hold.clear()
	_complete_action(target, action_id)


func _complete_action(target: Node, action_id: StringName) -> void:
	if not is_instance_valid(target) or not target.is_action_available(action_id):
		if is_instance_valid(target) and target.has_method("is_world_interactable"):
			var failed_id: StringName = target.interaction_id
			_record_outcome(target, action_id, false)
			interaction_failed.emit(failed_id, action_id, &"unavailable")
			_publish(&"failed", target, action_id, {"reason": &"unavailable"})
		return
	var target_id: StringName = target.interaction_id
	var action: Dictionary = target.get_action(action_id)
	var payload: Dictionary = {}
	var raw_payload: Variant = action.get("payload", {})
	if raw_payload is Dictionary:
		payload = (raw_payload as Dictionary).duplicate(true)
	var context := {
		"position": _actor_position(),
		"forward": _actor_forward(),
		"controller": self,
	}
	var ok: bool = target.invoke(action_id, context)
	_record_outcome(target, action_id, ok)
	if not ok:
		interaction_failed.emit(target_id, action_id, &"invoke_failed")
		_publish(&"failed", target, action_id, {"reason": &"invoke_failed"})
		return
	target.start_cooldown(action_id)
	interaction_completed.emit(target_id, action_id, payload)
	_publish(&"completed", target, action_id, {"payload": payload})


func _record_outcome(target: Node, action_id: StringName, ok: bool) -> void:
	if not is_instance_valid(target) or not target.has_method("get_action"):
		return
	var action: Dictionary = target.get_action(action_id)
	var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
	_succeeded[input_action] = ok


func _cancel_hold(reason: StringName) -> void:
	if _hold.is_empty():
		return
	var target: Variant = _hold.get("target")
	var action_id: StringName = _hold.get("action_id", &"")
	_hold.clear()
	var target_id: StringName = &""
	if is_instance_valid(target) and target.has_method("is_world_interactable"):
		target_id = target.interaction_id
	interaction_cancelled.emit(target_id, action_id, reason)
	_publish(&"cancelled", target if is_instance_valid(target) else null, action_id, {"reason": reason})


func _update_edges() -> void:
	var seen: Dictionary = {}
	if registry != null and is_instance_valid(registry):
		for entry: Variant in registry.get_interactables():
			if not is_instance_valid(entry):
				continue
			for action: Dictionary in entry.get_actions():
				var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
				if not seen.has(input_action):
					seen[input_action] = true
					_held_actions[input_action] = Input.is_action_pressed(input_action)
	for input_action: StringName in _held_actions.keys():
		if not seen.has(input_action):
			seen[input_action] = true
			_held_actions[input_action] = Input.is_action_pressed(input_action)


# --- Focus, prompt, events -------------------------------------------------

func _set_focus(target: Node) -> void:
	var current_valid := focus != null and is_instance_valid(focus) and focus.is_inside_tree()
	if not current_valid:
		focus = null
	if target != null and (not is_instance_valid(target) or not target.is_inside_tree()):
		target = null
	if focus == target:
		if not current_valid:
			_focus_id = &""
		return
	if not _hold.is_empty():
		_cancel_hold(&"lost_focus")
	focus = target
	_focus_id = &""
	if target != null:
		_focus_id = target.interaction_id
	var text := get_prompt()
	focus_changed.emit(_focus_id, text)
	_publish(&"focus_changed", target, &"", {})
	if text != _last_prompt:
		_last_prompt = text
		prompt_changed.emit(text)


func _on_interactable_unregistered(id: StringName) -> void:
	if id != _focus_id:
		return
	_cancel_hold(&"removed")
	_set_focus(null)
	_refresh_prompt()


func _refresh_prompt() -> void:
	refresh_prompt()


func refresh_prompt() -> void:
	var text := get_prompt()
	if text != _last_prompt:
		_last_prompt = text
		prompt_changed.emit(text)


func _resolved_device(device_override: StringName) -> StringName:
	return device if device_override == &"auto" else device_override


func get_prompt(device_override: StringName = &"auto") -> String:
	if focus == null or not is_instance_valid(focus) or not focus.is_inside_tree():
		return ""
	if not focus.has_method("has_available_action"):
		return ""
	var resolved := _resolved_device(device_override)
	var parts: Array[String] = []
	for action: Dictionary in focus.get_actions():
		var action_id: StringName = action.get("id", &"")
		if not focus.is_action_available(action_id):
			continue
		var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
		var label := BINDINGS.prompt_label(input_action, resolved)
		var text := "%s  %s" % [label, focus.action_body_text(action)]
		if not _hold.is_empty() and _hold.get("target") == focus and _hold.get("action_id", &"") == action_id:
			var hold_time := maxf(float(_hold.get("hold_seconds", 0.0)), 0.0001)
			var progress := int(round(clampf(float(_hold.get("elapsed", 0.0)) / hold_time, 0.0, 1.0) * 100.0))
			text += "  %d%%" % progress
		parts.append(text)
	return "    ".join(parts)


func _is_active() -> bool:
	if active_check.is_valid():
		return bool(active_check.call())
	return true


func _actor_position() -> Vector3:
	if actor_position.is_valid():
		var value: Variant = actor_position.call()
		if value is Vector3:
			return value
	return Vector3.ZERO


func _actor_forward() -> Vector3:
	if actor_forward.is_valid():
		var value: Variant = actor_forward.call()
		if value is Vector3:
			return value
	return Vector3.FORWARD


func _find_registry() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(REGISTRY_GROUP)


func _publish(type: StringName, target: Variant, action_id: StringName, extra: Dictionary = {}) -> void:
	if registry == null or not is_instance_valid(registry):
		return
	var event := {
		"type": type,
		"interactable_id": &"",
		"action_id": action_id,
		"kind": "",
		"position": Vector3.ZERO,
		"payload": {},
	}
	if is_instance_valid(target) and target is Node and target.has_method("is_world_interactable"):
		var node := target as Node
		event["interactable_id"] = node.interaction_id
		event["kind"] = node.kind_name()
		if node.is_inside_tree():
			event["position"] = node.focus_position()
		var action: Dictionary = node.get_action(action_id)
		if not action.is_empty():
			var payload: Variant = action.get("payload", {})
			event["payload"] = (payload as Dictionary).duplicate(true) if payload is Dictionary else {}
	for key: Variant in extra:
		event[key] = extra[key]
	registry.publish(event)
