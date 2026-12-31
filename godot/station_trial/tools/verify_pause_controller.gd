extends SceneTree
## Headless regression fixture for the centralized pause controller.
## Does not require cooked world assets.

const PAUSE_CONTROLLER := preload("res://pause_controller.gd")

var controller: Node
var pause_events := 0
var resume_events := 0
var menu_events := []
var save_requests := 0
var load_requests := 0


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	controller = PAUSE_CONTROLLER.new()
	root.add_child(controller)
	controller.pause_changed.connect(func(is_paused: bool, _reason: String) -> void:
		if is_paused:
			pause_events += 1
		else:
			resume_events += 1
	)
	controller.menu_changed.connect(func(menu_name: String) -> void:
		menu_events.append(menu_name)
	)
	controller.save_requested.connect(func() -> void:
		save_requests += 1
	)
	controller.load_requested.connect(func() -> void:
		load_requests += 1
	)

	# Initial state.
	if not require(not controller.is_paused(), "controller starts paused"):
		return
	if not require(controller.active_menu() == "", "controller starts with an active menu"):
		return

	# Repeated pause/resume is idempotent and deterministic.
	for index in range(3):
		controller.pause("menu", "pause_%d" % index)
		if not require(controller.is_paused(), "pause did not set paused state"):
			return
		if not require(controller.active_menu() == "pause_%d" % index, "active menu mismatch"):
			return
		controller.pause("menu", "nested_%d" % index)
		if not require(controller.active_menu() == "nested_%d" % index, "nested menu did not update"):
			return
		controller.resume()
		if not require(not controller.is_paused(), "resume did not clear paused state"):
			return
		if not require(controller.active_menu() == "", "resume did not clear active menu"):
			return

	if not require(pause_events == 3, "pause signal count mismatch"):
		return
	if not require(resume_events == 3, "resume signal count mismatch"):
		return
	if not require(menu_events.size() >= 6, "menu signal count mismatch"):
		return

	# Hooks run on pause and resume.
	var hook_calls := []
	controller.register_pause_hook(func() -> void:
		hook_calls.append("pause")
	)
	controller.register_resume_hook(func() -> void:
		hook_calls.append("resume")
	)
	controller.pause("focus", "focus_loss")
	controller.resume()
	if not require(hook_calls == ["pause", "resume"], "pause/resume hooks did not run in order"):
		return

	# Save/load hooks are exposed without story logic.
	controller.request_save()
	controller.request_load()
	if not require(save_requests == 1, "save request hook did not fire"):
		return
	if not require(load_requests == 1, "load request hook did not fire"):
		return

	# Reset returns to a clean state.
	controller.pause("menu", "reset_test")
	controller.reset()
	if not require(not controller.is_paused(), "reset did not clear pause"):
		return
	if not require(controller.active_menu() == "", "reset did not clear active menu"):
		return

	print("PASS: pause controller deterministic regression checks")
	quit(0)


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition