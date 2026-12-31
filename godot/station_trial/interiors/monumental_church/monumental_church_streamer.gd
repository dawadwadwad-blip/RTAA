class_name MonumentalChurchStreamer
extends Node3D
## Production-ready proximity streamer & GIS placement adapter for Monumental Church
## (1224 East Broad Street, Richmond, VA 23219 — GIS ID 224530979).
##
## Replaces only GIS footprint 224530979 inside vcu_health_campus.gd while
## preserving adjacent buildings (224530980 Egyptian Building, 224530981
## Beers-Newton House, 224530982 Molecular Medicine Building, 224530983
## Hermes A. Kontos Medical Sciences Building), terrain, sidewalks, and roads.

signal interior_loaded(instance: Node3D)
signal interior_unloaded()
signal doorway_proximity_changed(near_door: bool)

const BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const VIS_CTRL := preload("res://interiors/common/interior_visibility_controller.gd")
const SCENE_PATH := "res://interiors/monumental_church/monumental_church.tscn"

# Streaming radii with hysteresis to avoid thrashing near the boundary
const LOAD_RADIUS_M := 65.0
const UNLOAD_RADIUS_M := 90.0
const DOOR_HINT_RADIUS_M := 5.0
const CHECK_INTERVAL_SEC := 0.20

# Local footprint AABB in Monumental Church coordinates (for safe occupancy lock)
const OCCUPANCY_BOUNDS := AABB(Vector3(-17.8, -0.5, -1.2), Vector3(35.6, 22.0, 41.8))

@export var auto_stream := true
@export var load_radius_m := LOAD_RADIUS_M
@export var unload_radius_m := UNLOAD_RADIUS_M
@export var interior_visibility_enabled := false  # Opt-in interior culling

var _interior: Node3D
var _vis_ctrl: Node
var _is_loaded := false
var _collision_ready := false
var _near_door := false
var _check_accum := 0.0
var _base_light_energies: Dictionary = {}
var _night_factor := 0.0
var _day_night_connected := false
var _last_hint_shown := false


func _ready() -> void:
	name = "MonumentalChurchStreamer_224530979"
	process_mode = Node.PROCESS_MODE_INHERIT
	transform = BUILDER.world_transform()
	_try_connect_day_night()


func _process(delta: float) -> void:
	if not auto_stream:
		return
	_check_accum += delta
	if _check_accum < CHECK_INTERVAL_SEC:
		return
	_check_accum = 0.0

	var focus: Variant = _resolve_focus_world_pos()
	if focus == null:
		return
	evaluate_streaming(focus as Vector3)


func _resolve_focus_world_pos() -> Variant:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var fd := tree.root.find_child("FreeDrive", true, false)
	if fd != null:
		var on_foot := bool(fd.get("on_foot"))
		if on_foot:
			var w: Node3D = fd.get("walker") as Node3D
			if is_instance_valid(w):
				return w.global_position
		var b: Node3D = fd.get("body") as Node3D
		if is_instance_valid(b):
			return b.global_position
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if is_instance_valid(cam):
		return cam.global_position
	return null


func evaluate_streaming(world_pos: Vector3) -> void:
	var local_pos := to_local(world_pos)
	var dist := global_position.distance_to(world_pos)
	var occupied := OCCUPANCY_BOUNDS.has_point(local_pos)

	if not _is_loaded and (dist <= load_radius_m or occupied):
		load_interior()
	elif _is_loaded and not occupied and dist >= unload_radius_m:
		unload_interior()

	var door_pos := Vector3(0.0, 0.45, 0.0)
	var near := local_pos.distance_to(door_pos) <= DOOR_HINT_RADIUS_M
	if near != _near_door:
		_near_door = near
		doorway_proximity_changed.emit(near)
		if near and not _last_hint_shown:
			_last_hint_shown = true
			_notify_host_interaction("Monumental Church (1814) · Walk up the steps to enter")
		elif not near:
			_last_hint_shown = false


func load_interior() -> Node3D:
	if _is_loaded and is_instance_valid(_interior):
		return _interior
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		printerr("MonumentalChurchStreamer: Failed to load ", SCENE_PATH)
		return null

	var inst := packed.instantiate() as Node3D
	inst.name = "MonumentalChurch_224530979"
	inst.process_mode = Node.PROCESS_MODE_INHERIT
	inst.set("standalone_mode", false)
	inst.set("include_streetscape", false)
	inst.set("spawn_player", false)
	add_child(inst)

	_interior = inst
	_is_loaded = true
	_collision_ready = _count_collision_bodies(inst) > 0
	_capture_base_lights(inst)
	set_day_night_factor(_night_factor)
	_setup_visibility_controller(inst)
	interior_loaded.emit(inst)
	return inst


func unload_interior() -> void:
	if not _is_loaded:
		return
	if is_instance_valid(_vis_ctrl):
		_vis_ctrl.call("restore_all_outdoor")
		_vis_ctrl.queue_free()
	_vis_ctrl = null
	if is_instance_valid(_interior):
		_interior.queue_free()
	_interior = null
	_is_loaded = false
	_collision_ready = false
	_base_light_energies.clear()
	interior_unloaded.emit()


func _exit_tree() -> void:
	if is_instance_valid(_vis_ctrl):
		_vis_ctrl.call("restore_all_outdoor")


func _setup_visibility_controller(inst: Node3D) -> void:
	if is_instance_valid(_vis_ctrl):
		_vis_ctrl.call("restore_all_outdoor")
		_vis_ctrl.queue_free()
	_vis_ctrl = VIS_CTRL.new()
	_vis_ctrl.name = "MonumentalVisibilityController"
	_vis_ctrl.set("enabled", interior_visibility_enabled)
	var zones: Array[Dictionary] = [
		VIS_CTRL.make_zone(
			"sanctuary_main",
			AABB(Vector3(-10.0, 0.2, 10.63), Vector3(20.0, 14.5, 21.34)),
			[
				VIS_CTRL.make_portal("sw_front_door", Vector3(0.0, 1.8, 10.67), Vector3(0.0, 0.0, -1.0), Vector2(1.4, 1.6), ["mid_city"]),
				VIS_CTRL.make_portal("nw_side_door", Vector3(10.67, 1.8, 21.30), Vector3(1.0, 0.0, 0.0), Vector2(1.3, 1.5), ["mid_city"]),
				VIS_CTRL.make_portal("se_side_door", Vector3(-10.67, 1.8, 21.30), Vector3(-1.0, 0.0, 0.0), Vector2(1.3, 1.5), ["mid_city"]),
				VIS_CTRL.make_portal("window_se_front", Vector3(-7.3, 3.0, 13.9), Vector3(-0.707, 0.0, -0.707), Vector2(1.6, 2.0), ["mid_city"]),
				VIS_CTRL.make_portal("window_nw_front", Vector3(7.3, 3.0, 13.9), Vector3(0.707, 0.0, -0.707), Vector2(1.6, 2.0), ["mid_city"]),
			],
			false
		),
		VIS_CTRL.make_zone(
			"nw_foyer",
			AABB(Vector3(10.67, 0.2, 16.6), Vector3(4.5, 10.2, 9.4)),
			[
				VIS_CTRL.make_portal("nw_exterior_door", Vector3(15.10, 1.8, 21.30), Vector3(1.0, 0.0, 0.0), Vector2(1.3, 1.5), ["mid_city"]),
			],
			false
		),
		VIS_CTRL.make_zone(
			"se_foyer",
			AABB(Vector3(-15.10, 0.2, 16.6), Vector3(4.5, 10.2, 9.4)),
			[
				VIS_CTRL.make_portal("se_exterior_door", Vector3(-15.10, 1.8, 21.30), Vector3(-1.0, 0.0, 0.0), Vector2(1.3, 1.5), ["mid_city"]),
			],
			false
		),
	]
	add_child(_vis_ctrl)
	_vis_ctrl.call("setup", inst, zones)


func get_visibility_controller() -> Node:
	return _vis_ctrl


func set_interior_visibility_enabled(on: bool) -> void:
	interior_visibility_enabled = on
	if is_instance_valid(_vis_ctrl):
		_vis_ctrl.set("enabled", on)


func is_loaded() -> bool:
	return _is_loaded and is_instance_valid(_interior)


func is_interior_ready() -> bool:
	return is_loaded() and _collision_ready


func get_interior_node() -> Node3D:
	return _interior


func get_build_stats() -> Dictionary:
	if not is_loaded():
		return {}
	return _interior.get("build_stats")


func _count_collision_bodies(node: Node) -> int:
	return node.find_children("*", "StaticBody3D", true, false).size()


func _capture_base_lights(root_node: Node) -> void:
	_base_light_energies.clear()
	for n in root_node.find_children("*", "OmniLight3D", true, false):
		var o := n as OmniLight3D
		o.shadow_enabled = false
		_base_light_energies[str(root_node.get_path_to(o))] = o.light_energy


func set_day_night_factor(night_0_to_1: float) -> void:
	_night_factor = clampf(night_0_to_1, 0.0, 1.0)
	if not is_loaded():
		return
	for path_str in _base_light_energies:
		var o := _interior.get_node_or_null(NodePath(path_str)) as OmniLight3D
		if o != null:
			var base_e: float = float(_base_light_energies[path_str])
			var scale := lerpf(1.0, 1.55 if o.name.contains("Portico") else 1.38, _night_factor)
			o.light_energy = base_e * scale


func _try_connect_day_night() -> void:
	if _day_night_connected:
		return
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var dnc := tree.root.find_child("DayNightCycle", true, false)
	if dnc != null and dnc.has_signal("state_changed"):
		dnc.connect("state_changed", _on_day_night_changed)
		_day_night_connected = true


func _on_day_night_changed(enabled: bool, time_hours: float, _phase: String) -> void:
	if not enabled:
		set_day_night_factor(0.0)
		return
	var night := 0.0
	if time_hours >= 20.0 or time_hours <= 5.0:
		night = 1.0
	elif time_hours > 17.5 and time_hours < 20.0:
		night = (time_hours - 17.5) / 2.5
	elif time_hours > 5.0 and time_hours < 8.0:
		night = 1.0 - (time_hours - 5.0) / 3.0
	set_day_night_factor(night)


func _notify_host_interaction(msg: String) -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var fd := tree.root.find_child("FreeDrive", true, false)
	if fd != null and fd.has_method("show_interaction"):
		fd.call("show_interaction", msg)
