extends Node3D
## Generic world interaction target. Attach one to a door, sign, switch,
## pickup or contextual action. The component owns availability, hold time,
## cooldown and an optional effect callback. It contains no story, dialogue,
## rewards or campaign rules.

enum Kind { DOOR, SIGN, SWITCH, PICKUP, CONTEXTUAL }

signal state_changed(interactable: Node)

const SCRIPT_PATH := "res://world_interaction/world_interactable.gd"
const GROUP := &"world_interactables"
const REGISTRY_GROUP := &"world_interaction_registry"
const BINDINGS := preload("res://world_interaction/interaction_bindings.gd")
const COOLDOWN_EPSILON := 0.00001

@export var interaction_id: StringName = &""
@export var kind: Kind = Kind.CONTEXTUAL
@export var display_name: String = ""
@export var focus_offset := Vector3(0, 1.0, 0)
@export var max_distance := 2.4
@export var max_angle_deg := 65.0
@export var requires_facing := true
@export var require_line_of_sight := true
@export var sight_mask := 1
@export var available := true
@export var hold_seconds := 0.0
@export var cooldown_seconds := 0.0
@export var default_verb := "Use"

var dynamic_focus: Callable = Callable()
var registry: Node = null
var actions: Array[Dictionary] = []

var _conditions: Array[Callable] = []
var _invoke: Callable = Callable()
var _cooldowns: Dictionary = {}
var _registered := false


func _enter_tree() -> void:
	add_to_group(GROUP)
	_try_register()


func _exit_tree() -> void:
	if is_instance_valid(registry):
		registry.unregister_interactable(self)
	registry = null
	_registered = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(registry):
		registry.unregister_interactable(self)


func is_world_interactable() -> bool:
	return true


func _try_register() -> bool:
	if _registered and is_instance_valid(registry) and registry.get_interactable(interaction_id) == self:
		return true
	if not is_inside_tree():
		return false
	var found: Node = null
	if is_instance_valid(registry) and registry.has_method("register_interactable"):
		found = registry
	else:
		found = get_tree().get_first_node_in_group(REGISTRY_GROUP)
	if found == null or not found.has_method("register_interactable"):
		return false
	if found.register_interactable(self):
		registry = found
		_registered = true
		return true
	return false


func register_with(registry_node: Node) -> bool:
	if not is_instance_valid(registry_node):
		return false
	if registry_node.register_interactable(self):
		registry = registry_node
		_registered = true
		return true
	return false


# --- Identity and geometry -------------------------------------------------

func kind_name() -> String:
	return Kind.keys()[kind].to_lower()


func focus_position() -> Vector3:
	if dynamic_focus.is_valid():
		var point: Variant = dynamic_focus.call()
		if point is Vector3:
			return point
	return global_transform * focus_offset


# --- Actions ---------------------------------------------------------------

func add_action(action_id: StringName, settings: Dictionary = {}) -> Dictionary:
	var spec: Dictionary = settings.duplicate(true)
	spec["id"] = action_id
	var normalized := _normalize_action(spec)
	for index: int in range(actions.size()):
		if actions[index].get("id", &"") == normalized["id"]:
			actions[index] = normalized
			return normalized
	actions.append(normalized)
	return normalized


func _normalize_action(spec: Dictionary) -> Dictionary:
	spec["id"] = StringName(spec.get("id", &"primary"))
	spec["input_action"] = StringName(spec.get("input_action", BINDINGS.PRIMARY_ACTION))
	spec["verb"] = str(spec.get("verb", default_verb))
	spec["text"] = str(spec.get("text", ""))
	spec["enabled"] = bool(spec.get("enabled", true))
	if not spec.has("payload") or not (spec["payload"] is Dictionary):
		spec["payload"] = {}
	if not spec.has("conditions") or not (spec["conditions"] is Array):
		spec["conditions"] = []
	if spec.has("hold_seconds"):
		spec["hold_seconds"] = float(spec["hold_seconds"])
	if spec.has("cooldown_seconds"):
		spec["cooldown_seconds"] = float(spec["cooldown_seconds"])
	return spec


func set_actions(list: Array) -> void:
	actions.clear()
	for entry: Variant in list:
		if entry is Dictionary:
			add_action(StringName((entry as Dictionary).get("id", &"primary")), entry as Dictionary)


func get_actions() -> Array[Dictionary]:
	return actions


func get_action(action_id: StringName) -> Dictionary:
	for action: Dictionary in actions:
		if action.get("id", &"") == action_id:
			return action
	return {}


func has_action(action_id: StringName) -> bool:
	return not get_action(action_id).is_empty()


func set_action_text(action_id: StringName, text: String) -> void:
	var action := get_action(action_id)
	if not action.is_empty():
		action["text"] = text


func set_action_verb(action_id: StringName, verb: String) -> void:
	var action := get_action(action_id)
	if not action.is_empty():
		action["verb"] = verb


func effective_hold(action: Dictionary) -> float:
	if action.has("hold_seconds"):
		return maxf(0.0, float(action["hold_seconds"]))
	return maxf(0.0, hold_seconds)


func effective_cooldown(action: Dictionary) -> float:
	if action.has("cooldown_seconds"):
		return maxf(0.0, float(action["cooldown_seconds"]))
	return maxf(0.0, cooldown_seconds)


func action_body_text(action: Dictionary) -> String:
	var override_text := str(action.get("text", ""))
	if not override_text.is_empty():
		return override_text
	var verb := str(action.get("verb", default_verb)).strip_edges()
	var target_name := display_name.strip_edges()
	var body := target_name
	if not verb.is_empty() and not target_name.is_empty():
		body = verb + " " + target_name
	elif not verb.is_empty():
		body = verb
	if effective_hold(action) > 0.0:
		body = "Hold: " + body
	return body


func action_prompt(action_id: StringName, device: StringName = &"keyboard") -> String:
	var action := get_action(action_id)
	if action.is_empty():
		return ""
	var input_action: StringName = action.get("input_action", BINDINGS.PRIMARY_ACTION)
	return "%s  %s" % [BINDINGS.prompt_label(input_action, device), action_body_text(action)]


# --- Availability ----------------------------------------------------------

func set_available(value: bool) -> void:
	if available == value:
		return
	available = value
	state_changed.emit(self)


func add_condition(condition: Callable) -> void:
	if condition.is_valid() and not _conditions.has(condition):
		_conditions.append(condition)


func clear_conditions() -> void:
	_conditions.clear()


func _evaluate_conditions(list: Array) -> bool:
	for entry: Variant in list:
		if not (entry is Callable):
			continue
		var condition := entry as Callable
		if not condition.is_valid():
			return false
		var result: Variant = condition.call(self) if condition.get_argument_count() >= 1 else condition.call()
		if not bool(result):
			return false
	return true


func is_available() -> bool:
	return available and is_inside_tree() and _evaluate_conditions(_conditions)


func cooldown_remaining(action_id: StringName) -> float:
	var left := maxf(0.0, float(_cooldowns.get(action_id, 0.0)))
	return 0.0 if left <= COOLDOWN_EPSILON else left


func is_action_available(action_id: StringName) -> bool:
	var action := get_action(action_id)
	if action.is_empty():
		return false
	if not bool(action.get("enabled", true)):
		return false
	if not is_available():
		return false
	if cooldown_remaining(action_id) > 0.0:
		return false
	var list: Variant = action.get("conditions", [])
	if list is Array and not _evaluate_conditions(list):
		return false
	return true


func has_available_action() -> bool:
	for action: Dictionary in actions:
		if is_action_available(action.get("id", &"")):
			return true
	return false


func start_cooldown(action_id: StringName) -> float:
	var action := get_action(action_id)
	if action.is_empty():
		return 0.0
	var seconds := effective_cooldown(action)
	if seconds > 0.0:
		_cooldowns[action_id] = seconds
	return seconds


func advance_cooldowns(delta: float) -> void:
	if _cooldowns.is_empty() or delta <= 0.0:
		return
	for action_id: StringName in _cooldowns.keys():
		var left := float(_cooldowns[action_id]) - delta
		if left <= COOLDOWN_EPSILON:
			_cooldowns.erase(action_id)
		else:
			_cooldowns[action_id] = left


# --- Effect ----------------------------------------------------------------

func set_invoke(callable: Callable) -> void:
	_invoke = callable


func has_invoke() -> bool:
	return _invoke.is_valid()


func invoke(action_id: StringName, actor_context: Dictionary = {}) -> bool:
	if not _invoke.is_valid():
		return true
	var result: Variant = _invoke.call(self, action_id, actor_context)
	if result is bool:
		return result
	return true


func emit_state_changed() -> void:
	state_changed.emit(self)
