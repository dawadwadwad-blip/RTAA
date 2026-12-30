extends Node
## Connects the production free-drive world and map to Miss Birdie's House.
##
## Mission 12 entry/exit flow. Captures the player, vehicle and camera state,
## pauses the host world, opens the Birdie overlay with the live Pilot campaign,
## and restores the host state exactly when the mission exits. A completed
## outcome pays once through pilot_campaign.record_birdie; cancellation returns
## to the world without a receipt.

const ENTRY := preload("res://pilot_birdie_entry.gd")
const MISSION_ID := "M12"
const RELEASE_ACTIONS := ["gas", "brake", "left", "right", "permit_keep", "permit_close", "retry"]
signal returned(outcome: String)

var host: Node
var campaign: Node
var map: Node
var entry: Node
var return_to_map := false
var pause_target: Node
var hidden_hud: Array[CanvasLayer] = []
var snapshot := {}
var pause_mode_before := Node.PROCESS_MODE_INHERIT
var session_locked_before := false


func enter(return_to_map_screen := false) -> bool:
	if is_instance_valid(entry):
		return false
	if host == null or not is_instance_valid(host):
		return false
	if campaign == null or not campaign.writable:
		if host.has_method("show_save_message"):
			host.show_save_message(campaign.error if campaign != null else "The profile could not be loaded.")
		return false
	var story: Variant = host.get("story")
	if story != null and story.opened:
		story.close()
	var tour: Variant = host.get("tour")
	if tour != null and tour.map != null and tour.map.is_open:
		tour.map.close()
	snapshot = _capture_host_state()
	var locked: Variant = host.get("session_locked")
	session_locked_before = bool(locked) if locked != null else false
	return_to_map = return_to_map_screen
	pause_target = host.get_parent() if host.get_parent() != null else host
	pause_mode_before = pause_target.process_mode
	pause_target.process_mode = Node.PROCESS_MODE_DISABLED
	_hide_host_hud()
	if host.get("session_locked") != null:
		host.set("session_locked", true)
	entry = ENTRY.launch_from_map(host, campaign, _finished)
	return true


## Cancels an active mission safely. Nothing is saved for an unfinished run.
func cancel() -> bool:
	if is_instance_valid(entry) and entry.has_method("cancel"):
		return bool(entry.cancel())
	return false


func active() -> bool:
	return is_instance_valid(entry)


func _finished(outcome: String) -> void:
	entry = null
	for action: String in RELEASE_ACTIONS:
		if InputMap.has_action(action):
			Input.action_release(action)
	_restore_host_state()
	_restore_host_hud()
	if host != null and is_instance_valid(host):
		if host.get("session_locked") != null:
			host.set("session_locked", session_locked_before)
		if host.get("input_resume_frame") != null:
			host.set("input_resume_frame", Engine.get_physics_frames() + 2)
		var camera: Variant = host.get("camera")
		if camera is Camera3D:
			(camera as Camera3D).current = true
		if host.has_method("update_hud"):
			host.update_hud()
		if not outcome.is_empty() and host.has_method("show_save_message") and campaign != null:
			host.show_save_message("Miss Birdie's House · " + campaign.summary("Church Hill"))
		if return_to_map and map != null and is_instance_valid(map):
			map.open()
			map.select("Church Hill")
	if pause_target != null and is_instance_valid(pause_target):
		pause_target.process_mode = pause_mode_before
	snapshot = {}
	return_to_map = false
	returned.emit(outcome)


## Captures the free-drive player, vehicle and camera state before the host
## pauses. Restoring the snapshot proves exact player and vehicle preservation.
func _capture_host_state() -> Dictionary:
	var state := {}
	if host == null or not is_instance_valid(host):
		return state
	var body: Variant = host.get("body")
	if body is Node3D:
		state["body_transform"] = (body as Node3D).global_transform
	if body is CharacterBody3D:
		state["body_velocity"] = (body as CharacterBody3D).velocity
	var walker: Variant = host.get("walker")
	if walker is Node3D:
		state["walker_transform"] = (walker as Node3D).global_transform
	if walker is CharacterBody3D:
		state["walker_velocity"] = (walker as CharacterBody3D).velocity
	if walker is CanvasItem:
		state["walker_visible"] = (walker as CanvasItem).visible
	var camera: Variant = host.get("camera")
	if camera is Camera3D:
		state["camera_transform"] = (camera as Camera3D).global_transform
		state["camera_current"] = (camera as Camera3D).current
	for key: String in ["on_foot", "walk_yaw", "speed", "yaw", "last_road",
			"checkpoint_index", "completed_laps", "road_poll", "interaction_time"]:
		var value: Variant = host.get(key)
		if value != null:
			state[key] = value
	return state


func _restore_host_state() -> void:
	if snapshot.is_empty() or host == null or not is_instance_valid(host):
		return
	for key: String in snapshot:
		if key in ["body_transform", "body_velocity", "walker_transform",
				"walker_velocity", "walker_visible", "camera_transform", "camera_current"]:
			continue
		host.set(key, snapshot[key])
	var body: Variant = host.get("body")
	if body is Node3D and snapshot.has("body_transform"):
		(body as Node3D).global_transform = snapshot["body_transform"]
	if body is CharacterBody3D and snapshot.has("body_velocity"):
		(body as CharacterBody3D).velocity = snapshot["body_velocity"]
	var walker: Variant = host.get("walker")
	if walker is Node3D and snapshot.has("walker_transform"):
		(walker as Node3D).global_transform = snapshot["walker_transform"]
	if walker is CharacterBody3D and snapshot.has("walker_velocity"):
		(walker as CharacterBody3D).velocity = snapshot["walker_velocity"]
	if walker is CanvasItem and snapshot.has("walker_visible"):
		(walker as CanvasItem).visible = snapshot["walker_visible"]
	var camera: Variant = host.get("camera")
	if camera is Camera3D:
		if snapshot.has("camera_transform"):
			(camera as Camera3D).global_transform = snapshot["camera_transform"]
		if snapshot.has("camera_current"):
			(camera as Camera3D).current = snapshot["camera_current"]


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
