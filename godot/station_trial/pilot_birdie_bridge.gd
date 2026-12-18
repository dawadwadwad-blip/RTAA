extends Node
## Connects the production map/world to the playable Miss Birdie scene.
##
## Pauses the host world, opens the Birdie overlay with the live Pilot campaign,
## and restores the host (and optionally the map page) when the scene exits.

const ENTRY := preload("res://pilot_birdie_entry.gd")
const RELEASE_ACTIONS := ["gas", "brake", "left", "right", "permit_keep", "permit_close", "retry"]
signal returned(outcome: String)

var host: Node
var campaign: Node
var map: Node
var entry: Node
var return_to_map := false
var pause_target: Node
var hidden_hud: Array[CanvasLayer] = []


func enter(return_to_map_screen := false) -> bool:
	if is_instance_valid(entry):
		return false
	if campaign == null or not campaign.writable:
		if host != null and host.has_method("show_save_message"):
			host.show_save_message(campaign.error if campaign != null else "The profile could not be loaded.")
		return false
	var story: Variant = host.get("story")
	if story != null and story.opened:
		story.close()
	var tour: Variant = host.get("tour")
	if tour != null and tour.map != null and tour.map.is_open:
		tour.map.close()
	return_to_map = return_to_map_screen
	pause_target = host.get_parent() if host.get_parent() != null else host
	pause_target.process_mode = Node.PROCESS_MODE_DISABLED
	_hide_host_hud()
	if host.get("session_locked") != null:
		host.set("session_locked", true)
	entry = ENTRY.launch_from_map(host, campaign, _finished)
	return true


func _finished(outcome: String) -> void:
	entry = null
	for action: String in RELEASE_ACTIONS:
		if InputMap.has_action(action):
			Input.action_release(action)
	if pause_target != null:
		pause_target.process_mode = Node.PROCESS_MODE_INHERIT
	_restore_host_hud()
	if host.get("session_locked") != null:
		host.set("session_locked", false)
	if host.get("input_resume_frame") != null:
		host.set("input_resume_frame", Engine.get_physics_frames() + 2)
	var camera: Variant = host.get("camera")
	if camera is Camera3D:
		camera.current = true
	if host.has_method("update_hud"):
		host.update_hud()
	if not outcome.is_empty() and host.has_method("show_save_message") and campaign != null:
		host.show_save_message("Miss Birdie's House · " + campaign.summary("Church Hill"))
	if return_to_map and map != null and is_instance_valid(map):
		map.open()
		map.select("Church Hill")
	return_to_map = false
	returned.emit(outcome)


func _hide_host_hud() -> void:
	hidden_hud.clear()
	# Hide every HUD layer already on screen (the world HUD, the map and the
	# session menu hint). The Birdie overlay is created after this call.
	for node in host.get_tree().root.find_children("*", "CanvasLayer", true, false):
		var layer := node as CanvasLayer
		if layer != null and layer.visible:
			layer.visible = false
			hidden_hud.append(layer)


func _restore_host_hud() -> void:
	for layer: CanvasLayer in hidden_hud:
		if is_instance_valid(layer):
			layer.visible = true
	hidden_hud.clear()
