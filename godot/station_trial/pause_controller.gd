extends Node
## Centralized pause and session-lifecycle controller for The Pilot.
##
## Gameplay code should ask this controller to pause or resume instead of
## changing process modes directly. The controller keeps the paused state,
## the active menu, input-release hooks and extension points for future
## save/load and mission systems.

signal pause_changed(is_paused: bool, reason: String)
signal menu_changed(menu_name: String)
signal save_requested
signal load_requested
signal mission_paused(is_paused: bool)

var _paused := false
var _reason := ""
var _active_menu := ""
var _pause_hooks: Array[Callable] = []
var _resume_hooks: Array[Callable] = []


func is_paused() -> bool:
	return _paused


func active_menu() -> String:
	return _active_menu


func pause_reason() -> String:
	return _reason


func pause(reason: String = "menu", menu_name: String = "") -> void:
	if _paused:
		_active_menu = menu_name
		menu_changed.emit(menu_name)
		return
	_paused = true
	_reason = reason
	_active_menu = menu_name
	for hook in _pause_hooks:
		if hook.is_valid():
			hook.call()
	pause_changed.emit(true, reason)
	mission_paused.emit(true)
	menu_changed.emit(menu_name)


func resume() -> void:
	if not _paused:
		return
	_paused = false
	_reason = ""
	_active_menu = ""
	for hook in _resume_hooks:
		if hook.is_valid():
			hook.call()
	pause_changed.emit(false, "")
	mission_paused.emit(false)
	menu_changed.emit("")


func register_pause_hook(hook: Callable) -> void:
	if hook.is_valid() and not _pause_hooks.has(hook):
		_pause_hooks.append(hook)


func register_resume_hook(hook: Callable) -> void:
	if hook.is_valid() and not _resume_hooks.has(hook):
		_resume_hooks.append(hook)


func unregister_pause_hook(hook: Callable) -> void:
	_pause_hooks.erase(hook)


func unregister_resume_hook(hook: Callable) -> void:
	_resume_hooks.erase(hook)


func request_save() -> void:
	save_requested.emit()


func request_load() -> void:
	load_requested.emit()


func reset() -> void:
	_paused = false
	_reason = ""
	_active_menu = ""
	pause_changed.emit(false, "")
	mission_paused.emit(false)
	menu_changed.emit("")