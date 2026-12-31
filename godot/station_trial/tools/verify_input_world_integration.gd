extends SceneTree
## Integration regression test for input settings and world interaction bindings.

const INPUT_SETTINGS := preload("res://input_settings.gd")
const BINDINGS := preload("res://world_interaction/interaction_bindings.gd")

const TEST_CFG_PATH := "user://test_input_world_integration.cfg"
const INTERACT := &"vehicle_interact"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", label)
	else:
		_failed += 1
		push_error("[FAIL] " + label)

func _cleanup() -> void:
	if FileAccess.file_exists(TEST_CFG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG_PATH))

func _run() -> void:
	_cleanup()

	# Remap vehicle interaction and persist.
	var s := INPUT_SETTINGS.new()
	s.config_path = TEST_CFG_PATH
	s.load_from_disk()
	s.set_events(INTERACT, [
		INPUT_SETTINGS._ev_key(KEY_T, INPUT_SETTINGS.DEVICE_KEYBOARD),
		INPUT_SETTINGS._ev_joy_button(JOY_BUTTON_B, INPUT_SETTINGS.DEVICE_CONTROLLER),
	])
	s.set_controller_deadzone(0.35)
	_check(s.save_to_disk() == OK, "integration save succeeds")

	# Reload in a fresh instance and apply to InputMap.
	var reloaded := INPUT_SETTINGS.new()
	reloaded.config_path = TEST_CFG_PATH
	reloaded.load_from_disk()
	reloaded.apply_to_input_map()
	_check(reloaded.has_saved_config, "integration config loaded")
	_check(InputMap.event_is_action(_key_event(KEY_T), INTERACT), "rebound keyboard T maps to interact")
	_check(InputMap.event_is_action(_pad_event(JOY_BUTTON_B), INTERACT), "rebound controller B maps to interact")
	_check(not InputMap.event_is_action(_key_event(KEY_E), INTERACT), "old keyboard E no longer maps")
	_check(not InputMap.event_is_action(_pad_event(JOY_BUTTON_A), INTERACT), "old controller A no longer maps")
	_check(BINDINGS.prompt_label(INTERACT, &"keyboard") == "T", "keyboard prompt matches rebound key")
	_check(BINDINGS.prompt_label(INTERACT, &"controller") == "B", "controller prompt matches rebound button")
	_check(is_equal_approx(InputMap.action_get_deadzone(INTERACT), 0.35), "controller deadzone applied to InputMap")

	# Adapter initialization must not overwrite saved custom bindings.
	BINDINGS.ensure_existing_bindings()
	_check(InputMap.event_is_action(_key_event(KEY_T), INTERACT), "ensure_existing_bindings keeps T")
	_check(not InputMap.event_is_action(_key_event(KEY_E), INTERACT), "ensure_existing_bindings does not restore E")

	# Reset to defaults restores original bindings.
	reloaded.reset_to_defaults(true)
	reloaded.apply_to_input_map()
	_check(InputMap.event_is_action(_key_event(KEY_E), INTERACT), "reset restores keyboard E")
	_check(InputMap.event_is_action(_pad_event(JOY_BUTTON_A), INTERACT), "reset restores controller A")

	_cleanup()
	print("INPUT_WORLD_INTEGRATION_VERIFY: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _key_event(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	return e

func _pad_event(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	return e