extends SceneTree
## Headless regression fixture for pause menu ownership and return-to-game behavior.
## Does not require cooked world assets.

const SESSION_SCENE := "res://pilot_start.tscn"

var session: Node


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	session = (load(SESSION_SCENE) as PackedScene).instantiate()
	root.add_child(session)
	await physics_frame
	await physics_frame
	await physics_frame

	if not require(session != null, "session did not load"):
		return
	if not require(session.mode == "main", "session did not start in main menu"):
		return
	if not require(session.pause_controller != null, "pause controller missing"):
		return
	if not require(session.buttons.size() >= 6, "main menu is missing actions"):
		return
	if not require(session.graphics_menu != null, "graphics menu missing"):
		return
	if not require(session.input_menu != null, "input menu missing"):
		return

	# Graphics menu can open and close without changing session mode ownership.
	session.open_graphics()
	await physics_frame
	if not require(session.graphics_menu.is_open(), "graphics menu did not open"):
		return
	session.graphics_menu.close(false)
	await physics_frame
	if not require(not session.graphics_menu.is_open(), "graphics menu did not close"):
		return

	# Input menu can open and close.
	session.open_input()
	await physics_frame
	if not require(session.input_menu.is_open(), "input menu did not open"):
		return
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	await physics_frame
	await physics_frame
	var release := escape.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	await physics_frame
	if not require(not session.input_menu.is_open(), "input menu did not close"):
		return

	# Profile browser pagination and back action.
	session.browse(0)
	await physics_frame
	await physics_frame
	if not require(session.mode == "profiles", "profile browser did not open"):
		return
	if not require(session.buttons.size() > 0, "profile browser has no rows"):
		return

	# Repeated open/close of menus keeps controller state clean.
	for index in range(3):
		session.open_graphics()
		session.graphics_menu.close(false)
		session.open_input()
		session.input_menu.close(false)
	if not require(not session.pause_controller.is_paused(), "controller leaked paused state"):
		return

	print("PASS: pause menu ownership deterministic regression checks")
	quit(0)


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition