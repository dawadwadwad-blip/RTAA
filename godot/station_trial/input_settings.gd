extends RefCounted
## Centralized, persistent input settings for RVA: The Pilot.
## Owns the default bindings for movement, camera, interaction, GPS, and
## developer tools. Supports reassignment, conflict detection, reset to
## defaults, and controller deadzone/sensitivity adjustments.

const DEFAULT_CONFIG_PATH := "user://input_settings.cfg"
const SECTION := "input"
const FORMAT_VERSION := 1

const DEVICE_KEYBOARD := &"keyboard"
const DEVICE_CONTROLLER := &"controller"

const DEFAULT_CONTROLLER_DEADZONE := 0.20
const DEFAULT_CONTROLLER_SENSITIVITY := 1.00
const CONTROLLER_DEADZONE_MIN := 0.00
const CONTROLLER_DEADZONE_MAX := 0.90
const CONTROLLER_SENSITIVITY_MIN := 0.25
const CONTROLLER_SENSITIVITY_MAX := 3.00

# Static singleton used by gameplay code so one binding set is shared.
static var _instance: RefCounted = null
# Tracks whether input settings has applied bindings to the InputMap.
static var _bindings_applied: bool = false

static func get_instance() -> RefCounted:
	if _instance == null:
		_instance = load("res://input_settings.gd").new()
		_instance.load_from_disk()
		_instance.apply_to_input_map()
	return _instance


# Human-readable labels for each action.
const ACTION_LABELS := {
	&"gas": "Accelerate / Walk forward",
	&"brake": "Brake / Walk back",
	&"left": "Steer left / Strafe left",
	&"right": "Steer right / Strafe right",
	&"run": "Run",
	&"jump": "Jump",
	&"roll": "Roll",
	&"interact": "Interact",
	&"vehicle_interact": "Enter / exit vehicle",
	&"permit_keep": "Keep delivery bay",
	&"permit_close": "Close delivery bay",
	&"stripe": "Arm striper",
	&"recover": "Recover safely",
	&"retry": "Reset spawn",
	&"quality": "Graphics quality",
	&"station_view": "Station views",
	&"camera_left": "Camera left",
	&"camera_right": "Camera right",
	&"camera_up": "Camera up",
	&"camera_down": "Camera down",
	&"camera_zoom_in": "Camera zoom in",
	&"camera_zoom_out": "Camera zoom out",
	&"map_toggle": "Open map",
	&"gps_toggle": "GPS navigation",
	&"journal": "Open journal",
	&"talk": "Talk",
	&"facade_toggle": "Facade debug",
	&"menu": "Open menu",
	&"pause": "Pause",
	&"dev_console": "Developer console",
}

# Category grouping for menus and tests.
const ACTION_CATEGORIES := {
	&"movement": [&"gas", &"brake", &"left", &"right", &"run", &"jump", &"roll"],
	&"camera": [&"camera_left", &"camera_right", &"camera_up", &"camera_down", &"camera_zoom_in", &"camera_zoom_out"],
	&"interaction": [&"interact", &"vehicle_interact", &"permit_keep", &"permit_close", &"stripe"],
	&"gps": [&"map_toggle", &"gps_toggle"],
	&"developer": [&"recover", &"retry", &"quality", &"station_view", &"journal", &"talk", &"facade_toggle", &"menu", &"pause", &"dev_console"],
}

var config_path: String = DEFAULT_CONFIG_PATH
var controller_deadzone: float = DEFAULT_CONTROLLER_DEADZONE
var controller_sensitivity: float = DEFAULT_CONTROLLER_SENSITIVITY
var last_input_device: StringName = DEVICE_KEYBOARD
var controller_connected: bool = false

# action -> Array of event descriptor dictionaries.
var bindings: Dictionary = {}

# Edit state for canceled remapping.
var editing_action: StringName = &""
var editing_slot: int = -1
var _edit_backup: Array = []
var pending_conflict: StringName = &""

var _actions: Array[StringName] = []
var has_saved_config: bool = false


func _init() -> void:
	_actions = _all_actions()
	if bindings.is_empty():
		bindings = _default_bindings()
	refresh_controllers()


static func _all_actions() -> Array[StringName]:
	var result: Array[StringName] = []
	for key: Variant in ACTION_LABELS.keys():
		result.append(StringName(key))
	# Ensure defaults below are included even without labels.
	for action: StringName in [&"gas", &"brake", &"left", &"right"]:
		if not result.has(action):
			result.append(action)
	return result


static func _default_bindings() -> Dictionary:
	var out := {}
	# Movement / driving
	out[&"gas"] = [
		_ev_key(KEY_W, DEVICE_KEYBOARD), _ev_key(KEY_UP, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_TRIGGER_RIGHT, 1.0, DEVICE_CONTROLLER),
		_ev_joy_button(JOY_BUTTON_DPAD_UP, DEVICE_CONTROLLER)]
	out[&"brake"] = [
		_ev_key(KEY_S, DEVICE_KEYBOARD), _ev_key(KEY_DOWN, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_TRIGGER_LEFT, 1.0, DEVICE_CONTROLLER),
		_ev_joy_button(JOY_BUTTON_DPAD_DOWN, DEVICE_CONTROLLER)]
	out[&"left"] = [
		_ev_key(KEY_A, DEVICE_KEYBOARD), _ev_key(KEY_LEFT, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_LEFT_X, -1.0, DEVICE_CONTROLLER),
		_ev_joy_button(JOY_BUTTON_DPAD_LEFT, DEVICE_CONTROLLER)]
	out[&"right"] = [
		_ev_key(KEY_D, DEVICE_KEYBOARD), _ev_key(KEY_RIGHT, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_LEFT_X, 1.0, DEVICE_CONTROLLER),
		_ev_joy_button(JOY_BUTTON_DPAD_RIGHT, DEVICE_CONTROLLER)]
	out[&"run"] = [
		_ev_key(KEY_SHIFT, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_LEFT_SHOULDER, DEVICE_CONTROLLER)]
	out[&"jump"] = [
		_ev_key(KEY_SPACE, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_X, DEVICE_CONTROLLER)]
	out[&"roll"] = [
		_ev_key(KEY_Z, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_B, DEVICE_CONTROLLER)]

	# Interaction
	out[&"interact"] = [
		_ev_key(KEY_E, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_A, DEVICE_CONTROLLER)]
	out[&"vehicle_interact"] = [
		_ev_key(KEY_E, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_A, DEVICE_CONTROLLER)]
	out[&"permit_keep"] = [
		_ev_key(KEY_1, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_DPAD_UP, DEVICE_CONTROLLER)]
	out[&"permit_close"] = [
		_ev_key(KEY_2, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_DPAD_DOWN, DEVICE_CONTROLLER)]
	out[&"stripe"] = [
		_ev_key(KEY_E, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_A, DEVICE_CONTROLLER)]

	# Camera
	out[&"camera_left"] = [
		_ev_key(KEY_J, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_RIGHT_X, -1.0, DEVICE_CONTROLLER)]
	out[&"camera_right"] = [
		_ev_key(KEY_L, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_RIGHT_X, 1.0, DEVICE_CONTROLLER)]
	out[&"camera_up"] = [
		_ev_key(KEY_I, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_RIGHT_Y, -1.0, DEVICE_CONTROLLER)]
	out[&"camera_down"] = [
		_ev_key(KEY_K, DEVICE_KEYBOARD),
		_ev_joy_motion(JOY_AXIS_RIGHT_Y, 1.0, DEVICE_CONTROLLER)]
	out[&"camera_zoom_in"] = [
		_ev_key(KEY_EQUAL, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_RIGHT_SHOULDER, DEVICE_CONTROLLER)]
	out[&"camera_zoom_out"] = [
		_ev_key(KEY_MINUS, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_LEFT_SHOULDER, DEVICE_CONTROLLER)]

	# GPS / map
	out[&"map_toggle"] = [
		_ev_key(KEY_M, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_BACK, DEVICE_CONTROLLER)]
	out[&"gps_toggle"] = [
		_ev_key(KEY_G, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_BACK, DEVICE_CONTROLLER)]

	# Developer tools
	out[&"recover"] = [_ev_key(KEY_T, DEVICE_KEYBOARD)]
	out[&"retry"] = [
		_ev_key(KEY_R, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_Y, DEVICE_CONTROLLER)]
	out[&"quality"] = [
		_ev_key(KEY_F2, DEVICE_KEYBOARD)]
	out[&"station_view"] = [
		_ev_key(KEY_C, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_RIGHT_STICK, DEVICE_CONTROLLER)]
	out[&"journal"] = [
		_ev_key(KEY_V, DEVICE_KEYBOARD),
		_ev_joy_button(JOY_BUTTON_Y, DEVICE_CONTROLLER)]
	out[&"talk"] = [
		_ev_key(KEY_Q, DEVICE_KEYBOARD)]
	out[&"facade_toggle"] = [
		_ev_key(KEY_F6, DEVICE_KEYBOARD)]
	out[&"menu"] = [
		_ev_key(KEY_F10, DEVICE_KEYBOARD)]
	out[&"pause"] = [
		_ev_key(KEY_ESCAPE, DEVICE_KEYBOARD)]
	out[&"dev_console"] = [
		_ev_key(KEY_F1, DEVICE_KEYBOARD)]
	return out


static func _ev_key(keycode: int, device: StringName) -> Dictionary:
	return {"kind": "key", "keycode": keycode, "physical": true, "device": String(device)}

static func _ev_joy_button(button: int, device: StringName) -> Dictionary:
	return {"kind": "joy_button", "button": button, "device": String(device)}

static func _ev_joy_motion(axis: int, axis_value: float, device: StringName) -> Dictionary:
	return {"kind": "joy_motion", "axis": axis, "axis_value": axis_value, "device": String(device)}


func get_actions() -> Array[StringName]:
	return _actions.duplicate()


func get_action_label(action: StringName) -> String:
	return String(ACTION_LABELS.get(action, String(action)))


func get_events(action: StringName) -> Array:
	return bindings.get(action, []).duplicate(true)


func get_keyboard_events(action: StringName) -> Array:
	var result := []
	for ev: Dictionary in get_events(action):
		if String(ev.get("device", "")) == String(DEVICE_KEYBOARD):
			result.append(ev)
	return result


func get_controller_events(action: StringName) -> Array:
	var result := []
	for ev: Dictionary in get_events(action):
		if String(ev.get("device", "")) == String(DEVICE_CONTROLLER):
			result.append(ev)
	return result


func event_signature(ev: Dictionary) -> String:
	var kind := String(ev.get("kind", ""))
	if kind == "key":
		return "key:%d" % int(ev.get("keycode", 0))
	if kind == "joy_button":
		return "joy_button:%d" % int(ev.get("button", 0))
	if kind == "joy_motion":
		return "joy_motion:%d:%d" % [int(ev.get("axis", 0)), signi(int(round(float(ev.get("axis_value", 0.0)) * 10.0)))]
	return "unknown"


func find_conflict(ev: Dictionary, exclude_action: StringName = &"") -> StringName:
	var sig := event_signature(ev)
	for action: StringName in _actions:
		if action == exclude_action:
			continue
		for existing: Dictionary in get_events(action):
			if event_signature(existing) == sig:
				return action
	return &""


func set_events(action: StringName, events: Array) -> void:
	if not _actions.has(action):
		_actions.append(action)
	bindings[action] = events.duplicate(true)
	apply_to_input_map()


func add_event(action: StringName, ev: Dictionary) -> bool:
	if find_conflict(ev, action) != &"":
		pending_conflict = find_conflict(ev, action)
		return false
	if not bindings.has(action):
		bindings[action] = []
	bindings[action].append(ev.duplicate(true))
	apply_to_input_map()
	return true


func remove_event(action: StringName, ev: Dictionary) -> void:
	if not bindings.has(action):
		return
	var sig := event_signature(ev)
	var filtered := []
	for existing: Dictionary in bindings[action]:
		if event_signature(existing) != sig:
			filtered.append(existing)
	bindings[action] = filtered
	apply_to_input_map()


func replace_event(action: StringName, old_ev: Dictionary, new_ev: Dictionary) -> bool:
	var conflict := find_conflict(new_ev, action)
	if conflict != &"":
		pending_conflict = conflict
		return false
	if not bindings.has(action):
		bindings[action] = []
	var sig_old := event_signature(old_ev)
	var replaced := false
	for i in range(bindings[action].size()):
		if event_signature(bindings[action][i]) == sig_old:
			bindings[action][i] = new_ev.duplicate(true)
			replaced = true
			break
	if not replaced:
		bindings[action].append(new_ev.duplicate(true))
	apply_to_input_map()
	return true


# Remapping transaction API.
func begin_rebind(action: StringName, slot: int = -1) -> bool:
	if not _actions.has(action):
		return false
	editing_action = action
	editing_slot = slot
	_edit_backup = get_events(action).duplicate(true)
	pending_conflict = &""
	return true


func commit_rebind(new_ev: Dictionary) -> bool:
	if editing_action == &"":
		return false
	var conflict := find_conflict(new_ev, editing_action)
	if conflict != &"":
		pending_conflict = conflict
		return false
	if editing_slot >= 0 and editing_slot < bindings[editing_action].size():
		bindings[editing_action][editing_slot] = new_ev.duplicate(true)
	else:
		bindings[editing_action].append(new_ev.duplicate(true))
	apply_to_input_map()
	editing_action = &""
	editing_slot = -1
	_edit_backup = []
	pending_conflict = &""
	return true


func cancel_rebind() -> void:
	if editing_action != &"" and _edit_backup.size() > 0:
		bindings[editing_action] = _edit_backup.duplicate(true)
		apply_to_input_map()
	editing_action = &""
	editing_slot = -1
	_edit_backup = []
	pending_conflict = &""


# Aliases for alternate naming.
func begin_edit(action: StringName, slot: int = -1) -> bool:
	return begin_rebind(action, slot)

func commit_edit(new_ev: Dictionary) -> bool:
	return commit_rebind(new_ev)

func cancel_edit() -> void:
	cancel_rebind()

func abort_rebind() -> void:
	cancel_rebind()

func abort_edit() -> void:
	cancel_rebind()


func force_rebind(action: StringName, new_ev: Dictionary, slot: int = -1) -> void:
	# Replaces conflicting binding in the other action first.
	var conflict := find_conflict(new_ev, action)
	if conflict != &"":
		remove_event(conflict, new_ev)
	if slot >= 0 and slot < bindings.get(action, []).size():
		bindings[action][slot] = new_ev.duplicate(true)
	else:
		if not bindings.has(action):
			bindings[action] = []
		bindings[action].append(new_ev.duplicate(true))
	apply_to_input_map()


func reset_action(action: StringName) -> void:
	var defaults := _default_bindings()
	if defaults.has(action):
		bindings[action] = defaults[action].duplicate(true)
		apply_to_input_map()


func reset_to_defaults(remove_file: bool = true) -> void:
	bindings = _default_bindings()
	controller_deadzone = DEFAULT_CONTROLLER_DEADZONE
	controller_sensitivity = DEFAULT_CONTROLLER_SENSITIVITY
	last_input_device = DEVICE_KEYBOARD
	apply_to_input_map()
	if remove_file and FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
	has_saved_config = false


func set_controller_deadzone(value: float) -> void:
	controller_deadzone = clampf(value, CONTROLLER_DEADZONE_MIN, CONTROLLER_DEADZONE_MAX)
	apply_to_input_map()


func set_controller_sensitivity(value: float) -> void:
	controller_sensitivity = clampf(value, CONTROLLER_SENSITIVITY_MIN, CONTROLLER_SENSITIVITY_MAX)


func refresh_controllers() -> void:
	var pads := Input.get_connected_joypads()
	controller_connected = not pads.is_empty()
	if not controller_connected:
		last_input_device = DEVICE_KEYBOARD


func handle_joy_connection_changed(device: int, connected: bool) -> void:
	refresh_controllers()
	if not connected and Input.get_connected_joypads().is_empty():
		controller_connected = false
		last_input_device = DEVICE_KEYBOARD


# Aliases.
func on_joy_connection_changed(device: int, connected: bool) -> void:
	handle_joy_connection_changed(device, connected)

func on_controller_connected(device: int = 0) -> void:
	controller_connected = true
	last_input_device = DEVICE_CONTROLLER

func on_controller_disconnected(device: int = 0) -> void:
	handle_joy_connection_changed(device, false)


func set_last_input_device(device: StringName) -> void:
	last_input_device = device


func record_input_event(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		last_input_device = DEVICE_CONTROLLER
	elif event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		last_input_device = DEVICE_KEYBOARD


static func bindings_applied() -> bool:
	return _bindings_applied


func apply_to_input_map() -> void:
	_bindings_applied = true
	for action: StringName in _actions:
		if not InputMap.has_action(action):
			InputMap.add_action(action, controller_deadzone)
		else:
			InputMap.action_set_deadzone(action, controller_deadzone)
		InputMap.action_erase_events(action)
		for ev: Dictionary in get_events(action):
			var ie := _dict_to_event(ev)
			if ie != null:
				InputMap.action_add_event(action, ie)


func to_dict() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"controller_deadzone": controller_deadzone,
		"controller_sensitivity": controller_sensitivity,
		"last_input_device": String(last_input_device),
		"bindings": bindings.duplicate(true),
	}


func load_from_dict(values: Dictionary) -> void:
	if values.has("controller_deadzone"):
		controller_deadzone = clampf(float(values.controller_deadzone), CONTROLLER_DEADZONE_MIN, CONTROLLER_DEADZONE_MAX)
	if values.has("controller_sensitivity"):
		controller_sensitivity = clampf(float(values.controller_sensitivity), CONTROLLER_SENSITIVITY_MIN, CONTROLLER_SENSITIVITY_MAX)
	if values.has("last_input_device"):
		last_input_device = StringName(String(values.last_input_device))
	if values.has("bindings"):
		bindings = (values.bindings as Dictionary).duplicate(true)
	# Ensure all known actions exist.
	var defaults := _default_bindings()
	for action: StringName in _actions:
		if not bindings.has(action):
			bindings[action] = defaults.get(action, []).duplicate(true)
			if action == &"recover" and find_conflict(bindings[action][0],action) != &"":
				bindings[action] = []
	apply_to_input_map()


func load_from_disk() -> Dictionary:
	has_saved_config = false
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(config_path) and cfg.load(config_path) == OK:
		has_saved_config = true
		var saved_bindings = cfg.get_value(SECTION, "bindings", {})
		var saved := {
			"controller_deadzone": cfg.get_value(SECTION, "controller_deadzone", DEFAULT_CONTROLLER_DEADZONE),
			"controller_sensitivity": cfg.get_value(SECTION, "controller_sensitivity", DEFAULT_CONTROLLER_SENSITIVITY),
			"last_input_device": cfg.get_value(SECTION, "last_input_device", String(DEVICE_KEYBOARD)),
			"bindings": saved_bindings,
		}
		load_from_dict(saved)
	else:
		load_from_dict({
			"controller_deadzone": DEFAULT_CONTROLLER_DEADZONE,
			"controller_sensitivity": DEFAULT_CONTROLLER_SENSITIVITY,
			"last_input_device": String(DEVICE_KEYBOARD),
			"bindings": _default_bindings(),
		})
	refresh_controllers()
	return to_dict()


func save_to_disk() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "version", FORMAT_VERSION)
	cfg.set_value(SECTION, "controller_deadzone", controller_deadzone)
	cfg.set_value(SECTION, "controller_sensitivity", controller_sensitivity)
	cfg.set_value(SECTION, "last_input_device", String(last_input_device))
	cfg.set_value(SECTION, "bindings", bindings)
	var err := cfg.save(config_path)
	if err == OK:
		has_saved_config = true
	return err


func _dict_to_event(ev: Dictionary) -> InputEvent:
	var kind := String(ev.get("kind", ""))
	if kind == "key":
		var e := InputEventKey.new()
		# Store layout-independent physical keys to match The Pilot's existing bindings.
		e.physical_keycode = int(ev.get("keycode", 0))
		e.keycode = 0
		return e
	if kind == "joy_button":
		var b := InputEventJoypadButton.new()
		b.button_index = int(ev.get("button", 0))
		return b
	if kind == "joy_motion":
		var m := InputEventJoypadMotion.new()
		m.axis = int(ev.get("axis", 0))
		m.axis_value = float(ev.get("axis_value", 1.0))
		return m
	return null


func event_display_text(ev: Dictionary) -> String:
	var kind := String(ev.get("kind", ""))
	if kind == "key":
		return OS.get_keycode_string(int(ev.get("keycode", 0)))
	if kind == "joy_button":
		return "Button %d" % int(ev.get("button", 0))
	if kind == "joy_motion":
		var axis := int(ev.get("axis", 0))
		var val := float(ev.get("axis_value", 0.0))
		var dir := "+" if val >= 0.0 else "-"
		return "Axis %d%s" % [axis, dir]
	return "?"


func action_label(action: StringName, device: StringName = &"") -> String:
	if device == &"":
		device = last_input_device
	# Reuse world interaction prompt helpers for shared interaction actions.
	var interaction_bindings: Script = load("res://world_interaction/interaction_bindings.gd") as Script
	if interaction_bindings != null and interaction_bindings.has_method("prompt_label") \
			and action in [&"vehicle_interact", &"permit_keep", &"permit_close", &"interact"]:
		return String(interaction_bindings.prompt_label(action, device))
	var events := get_events(action)
	for ev: Dictionary in events:
		if String(ev.get("device", "")) == String(device):
			return event_display_text(ev)
	if not events.is_empty():
		return event_display_text(events[0])
	return String(action)


func action_prompt(action: StringName) -> String:
	return "[%s]" % action_label(action)


func device_name() -> String:
	return "controller" if controller_connected and last_input_device == DEVICE_CONTROLLER else "keyboard"


# Static convenience wrappers.
static func apply_defaults() -> void:
	var s := get_instance()
	s.load_from_disk()
	s.apply_to_input_map()


static func label_for(action: StringName) -> String:
	return get_instance().action_label(action)
