class_name WickhamHouseStreamer
extends Node3D
## Production-ready proximity streamer & integration adapter for Wickham House
## (1015 East Clay Street, Richmond, VA 23219 — GIS ID 224601769).
##
## Replaces only GIS footprint 224601769 inside vcu_health_campus.gd while
## preserving adjacent buildings (224601768 The Valentine, 822816386, 224601770),
## terrain, sidewalks, and road collision.
##
## Reuses the production world's Wilson White controller (on_foot.gd + ren.glb),
## camera, interaction framework, day-night cycle, and pause lifecycle.

signal interior_loaded(instance: Node3D)
signal interior_unloaded()
signal doorway_proximity_changed(near_door: bool)

const BUILDER := preload("res://interiors/wickham_house/wickham_house_builder.gd")
const VIS_CTRL_SCRIPT := preload("res://interiors/common/interior_visibility_controller.gd")
const SCENE_PATH := "res://interiors/wickham_house/wickham_house.tscn"

# Streaming radii with hysteresis to avoid thrashing near the boundary
const LOAD_RADIUS_M := 65.0
const UNLOAD_RADIUS_M := 90.0
const DOOR_HINT_RADIUS_M := 4.5
const CHECK_INTERVAL_SEC := 0.20

# Local footprint AABB in Wickham House coordinates (for safe occupancy lock)
const OCCUPANCY_BOUNDS := AABB(Vector3(-11.2, -0.5, -2.8), Vector3(22.4, 12.0, 22.8))

@export var auto_stream := true
@export var load_radius_m := LOAD_RADIUS_M
@export var unload_radius_m := UNLOAD_RADIUS_M
@export var enable_visibility_culling := false  # Opt-in interior culling

var _interior: Node3D
var _vis_ctrl: Node
var _is_loaded := false
var _collision_ready := false
var _near_door := false
var _check_accum := 0.0
var _base_light_energies: Dictionary = {}  # light node path -> float
var _night_factor := 0.0
var _day_night_connected := false
var _last_hint_shown := false


func _ready() -> void:
	name = "WickhamHouseStreamer_224601769"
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
	# Prefer active production FreeDrive walker / vehicle if present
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

	var door_pos := Vector3(0.0, 0.0, -2.5)
	var near := local_pos.distance_to(door_pos) <= DOOR_HINT_RADIUS_M
	if near != _near_door:
		_near_door = near
		doorway_proximity_changed.emit(near)
		if near and not _last_hint_shown:
			_last_hint_shown = true
			_notify_host_interaction("Wickham House (1812) · Walk up the steps to enter")
		elif not near:
			_last_hint_shown = false


func load_interior() -> Node3D:
	if _is_loaded and is_instance_valid(_interior):
		return _interior
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		printerr("WickhamHouseStreamer: Failed to load ", SCENE_PATH)
		return null

	var inst := packed.instantiate() as Node3D
	inst.name = "WickhamHouse_224601769"
	inst.process_mode = Node.PROCESS_MODE_INHERIT
	# Disable standalone systems so host FreeDrive / DayNight / Pause own the world
	inst.set("standalone_mode", false)
	inst.set("include_streetscape", false)
	inst.set("spawn_player", false)
	add_child(inst)
	_build_city_sidewalk_apron(inst)
	_attach_visibility_controller(inst)

	_interior = inst
	_is_loaded = true
	_collision_ready = _count_collision_bodies(inst) > 0
	_capture_base_lights(inst)
	set_day_night_factor(_night_factor)
	interior_loaded.emit(inst)
	return inst


func _attach_visibility_controller(inst: Node3D) -> void:
	var vc := VIS_CTRL_SCRIPT.new()
	vc.name = "InteriorVisibilityController"
	vc.enabled = enable_visibility_culling
	inst.add_child(vc)
	vc.setup(inst, _build_wickham_zones())
	_vis_ctrl = vc


func _build_wickham_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	# First-floor piano nobile zones (y = 1.25 .. 5.70)
	zones.append(VIS_CTRL_SCRIPT.make_zone("entry_stair_hall", AABB(Vector3(-3.55, 1.25, 0.25), Vector3(7.10, 4.45, 6.55)), [
		VIS_CTRL_SCRIPT.make_portal("north_front_door", Vector3(0.0, 2.75, 0.0), Vector3(0, 0, -1), Vector2(1.0, 1.35), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("oval_saloon", AABB(Vector3(-3.55, 1.25, 6.80), Vector3(7.10, 4.45, 11.80)), [
		VIS_CTRL_SCRIPT.make_portal("south_bow_window_c", Vector3(0.0, 3.20, 18.60), Vector3(0, 0, 1), Vector2(1.1, 1.3), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("east_drawing_room", AABB(Vector3(3.55, 1.25, 0.25), Vector3(6.60, 4.45, 14.50)), [
		VIS_CTRL_SCRIPT.make_portal("east_north_window", Vector3(6.80, 3.20, 0.0), Vector3(0, 0, -1), Vector2(0.85, 1.2), ["mid_city"]),
		VIS_CTRL_SCRIPT.make_portal("east_south_window", Vector3(6.80, 3.20, 15.0), Vector3(0, 0, 1), Vector2(0.85, 1.2), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("west_dining_room", AABB(Vector3(-10.15, 1.25, 0.25), Vector3(6.60, 4.45, 14.50)), [
		VIS_CTRL_SCRIPT.make_portal("west_north_window", Vector3(-6.80, 3.20, 0.0), Vector3(0, 0, -1), Vector2(0.85, 1.2), ["mid_city"]),
		VIS_CTRL_SCRIPT.make_portal("west_street_window", Vector3(-10.44, 3.20, 7.5), Vector3(-1, 0, 0), Vector2(0.85, 1.2), ["mid_city"]),
	]))
	# Second-floor zones (y = 5.70 .. 9.60)
	zones.append(VIS_CTRL_SCRIPT.make_zone("upper_gallery", AABB(Vector3(-3.55, 5.70, 0.25), Vector3(7.10, 3.90, 6.55)), [
		VIS_CTRL_SCRIPT.make_portal("upper_north_tripartite", Vector3(0.0, 7.50, 0.0), Vector3(0, 0, -1), Vector2(1.4, 1.25), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("upper_oval_room", AABB(Vector3(-3.55, 5.70, 6.80), Vector3(7.10, 3.90, 11.80)), [
		VIS_CTRL_SCRIPT.make_portal("upper_south_bow", Vector3(0.0, 7.50, 18.60), Vector3(0, 0, 1), Vector2(1.1, 1.2), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("upper_east_chamber", AABB(Vector3(3.55, 5.70, 0.25), Vector3(6.60, 3.90, 14.50)), [
		VIS_CTRL_SCRIPT.make_portal("upper_east_north_win", Vector3(6.80, 7.50, 0.0), Vector3(0, 0, -1), Vector2(0.85, 1.2), ["mid_city"]),
	]))
	zones.append(VIS_CTRL_SCRIPT.make_zone("upper_west_chamber", AABB(Vector3(-10.15, 5.70, 0.25), Vector3(6.60, 3.90, 14.50)), [
		VIS_CTRL_SCRIPT.make_portal("upper_west_north_win", Vector3(-6.80, 7.50, 0.0), Vector3(0, 0, -1), Vector2(0.85, 1.2), ["mid_city"]),
	]))
	return zones


func set_visibility_culling_enabled(v: bool) -> void:
	enable_visibility_culling = v
	if is_instance_valid(_vis_ctrl):
		_vis_ctrl.set("enabled", v)


func get_visibility_stats() -> Dictionary:
	if is_instance_valid(_vis_ctrl) and _vis_ctrl.has_method("get_stats"):
		return _vis_ctrl.call("get_stats")
	return {"enabled": enable_visibility_culling, "active_zone": "", "culled_groups": []}


func _build_city_sidewalk_apron(parent: Node3D) -> void:
	## Bridges local grade (y = 0.0, GIS y_avg = 51.98 m) down to the cooked
	## East Clay Street sidewalk (measured at ~51.36 m, delta = -0.62 m) without
	## altering the standalone scene or lowering the main historic block.
	var apron := Node3D.new()
	apron.name = "CitySidewalkApron"
	parent.add_child(apron)

	var granite := StandardMaterial3D.new()
	granite.albedo_color = Color("7b7d7c")
	granite.roughness = 0.88

	var stone_base := StandardMaterial3D.new()
	stone_base.albedo_color = Color("a69e8e")
	stone_base.roughness = 0.90

	var base_y := -1.05
	# Portico plinth skirt beneath PorticoDeck (z = 0.0 .. -2.35)
	_add_apron_box(apron, "PorticoPlinthSkirt", Vector3(5.6, 0.0 - base_y, 2.35), Vector3(0.0, base_y * 0.5, -1.175), granite)
	# Under-stair masonry skirt so side views never show a gap below EntryStep_0..5
	_add_apron_box(apron, "EntryStepsSkirt", Vector3(3.40, 0.0 - base_y, 2.18), Vector3(0.0, base_y * 0.5, -3.44), granite)

	# 3 uniform granite threshold steps stepping down from y=0.0 to ~-0.62 m (0.21 m rise <= 0.29 m STEP_HEIGHT)
	var top_ys := [0.0, -0.21, -0.42]
	var step_run := 0.36
	var start_z := -4.51
	for i in range(top_ys.size()):
		var top_y: float = top_ys[i]
		var h: float = top_y - base_y
		var cz: float = start_z - (i + 0.5) * step_run
		_add_apron_box(apron, "ApronStep_%d" % i, Vector3(3.40, h, step_run + 0.04), Vector3(0.0, base_y + h * 0.5, cz), granite)

	# Extended lower stone cheek walls flanking the apron steps
	for side in [-1.0, 1.0]:
		var cheek_top := 0.0
		var cheek_h := cheek_top - base_y
		_add_apron_box(apron, "ApronCheek_%d" % int(side), Vector3(0.42, cheek_h, 3.30), Vector3(side * 1.92, base_y + cheek_h * 0.5, -3.98), stone_base)


func _add_apron_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)

	var sb := StaticBody3D.new()
	sb.name = node_name + "_Col"
	sb.position = pos
	if node_name.begins_with("ApronStep_") or node_name == "PorticoPlinthSkirt" or node_name == "EntryStepsSkirt":
		sb.collision_layer = 1 | 8  # Solid + PAVEMENT_LAYER for Wilson's step_up()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	parent.add_child(sb)


func unload_interior() -> void:
	if not _is_loaded:
		return
	if is_instance_valid(_vis_ctrl) and _vis_ctrl.has_method("restore_all_outdoor"):
		_vis_ctrl.call("restore_all_outdoor")
	_vis_ctrl = null
	if is_instance_valid(_interior):
		_interior.queue_free()
	_interior = null
	_is_loaded = false
	_collision_ready = false
	_base_light_energies.clear()
	interior_unloaded.emit()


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
	# Gently brighten interior sconces/chandeliers & portico lantern at dusk/night
	# while keeping zero shadow-casting OmniLights for GL Compatibility / Arc 140V.
	for path_str in _base_light_energies:
		var o := _interior.get_node_or_null(NodePath(path_str)) as OmniLight3D
		if o != null:
			var base_e: float = float(_base_light_energies[path_str])
			var scale := lerpf(1.0, 1.55 if o.name.contains("Portico") else 1.40, _night_factor)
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
	# Smooth dusk/night curve: 0.0 between 08:00-17:30, 1.0 between 20:00-05:00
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
