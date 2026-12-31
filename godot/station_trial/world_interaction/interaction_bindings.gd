extends RefCounted
## Shared input bindings and prompt labels for the world interaction framework.
## Reuses the existing Pilot InputMap actions and adds controller buttons
## without replacing keyboard bindings that the game already registered.

const PRIMARY_ACTION := &"vehicle_interact"
const EXISTING_BINDINGS := {
	&"vehicle_interact": {"keys": [KEY_E], "buttons": [JOY_BUTTON_A]},
	&"permit_keep": {"keys": [KEY_1], "buttons": [JOY_BUTTON_X]},
	&"permit_close": {"keys": [KEY_2], "buttons": [JOY_BUTTON_Y]},
}
const BUTTON_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-Up", JOY_BUTTON_DPAD_DOWN: "D-Down",
	JOY_BUTTON_DPAD_LEFT: "D-Left", JOY_BUTTON_DPAD_RIGHT: "D-Right",
}


static func ensure_existing_bindings() -> void:
	# Centralized input settings owns saved/custom bindings. Once it has applied
	# bindings (including intentionally cleared ones), do not restore defaults.
	var settings_script: Script = load("res://input_settings.gd") as Script
	if settings_script != null and settings_script.has_method("bindings_applied") \
			and bool(settings_script.bindings_applied()):
		return
	for action: StringName in EXISTING_BINDINGS:
		var spec: Dictionary = EXISTING_BINDINGS[action]
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var has_key := false
		var has_button := false
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				has_key = true
			elif event is InputEventJoypadButton:
				has_button = true
		if not has_key:
			for key: int in spec["keys"]:
				_add_key(action, key as Key)
		if not has_button:
			for button: int in spec["buttons"]:
				_add_button(action, button as JoyButton)


static func _add_key(action: StringName, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	InputMap.action_add_event(action, event)


static func _add_button(action: StringName, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.device = -1
	InputMap.action_add_event(action, event)


static func prompt_label(action: StringName, device: StringName = &"keyboard") -> String:
	if not InputMap.has_action(action):
		return "?"
	var events := InputMap.action_get_events(action)
	if device == &"controller":
		for event: InputEvent in events:
			if event is InputEventJoypadButton:
				var button := (event as InputEventJoypadButton).button_index
				return str(BUTTON_NAMES.get(button, "Pad"))
	for event: InputEvent in events:
		if event is InputEventKey:
			var key := event as InputEventKey
			var code: int = key.physical_keycode if key.physical_keycode != 0 else key.keycode
			return OS.get_keycode_string(code)
	if device == &"controller":
		for event: InputEvent in events:
			if event is InputEventKey:
				var key := event as InputEventKey
				return OS.get_keycode_string(key.physical_keycode if key.physical_keycode != 0 else key.keycode)
	return "?"


static func device_for_event(event: InputEvent) -> StringName:
	if event is InputEventJoypadButton:
		return &"controller"
	if event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= 0.35:
			return &"controller"
		return &""
	if event is InputEventKey or event is InputEventMouseButton:
		return &"keyboard"
	return &""
