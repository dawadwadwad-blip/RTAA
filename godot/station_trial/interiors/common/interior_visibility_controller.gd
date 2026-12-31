class_name InteriorVisibilityController
extends Node
## Reusable GL-Compatibility-safe interior visibility & portal culling system
## for The Pilot (Wickham House, Monumental Church, and future Monroe Hotel).
##
## Godot 4.7 on GL Compatibility (OpenGL 3.3) does not enable hardware/software
## OccluderInstance3D culling in this project (use_occlusion_culling=false).
## Instead, this controller uses explicit room visibility zones and doorway /
## window / balcony portals to toggle ONLY `Node3D.visible` on pure outdoor
## geometry containers.
##
## Guarantees:
##   - Collision, navigation, ambient traffic, DayNightCycle, and streaming
##     keep running unmodified (process_mode and PhysicsBodies are never touched).
##   - Exterior scenery genuinely visible through windows, open doors, balconies,
##     or rooftop observation galleries stays visible via portal sightline checks.
##   - Near-portal proximity hysteresis prevents popping when approaching exits.
##   - Exiting, unloading, disabling, or teleporting immediately restores all
##     outdoor visibility (visible = true).

signal zone_changed(zone_id: String, culled_groups: Array[String])

const DEFAULT_PORTAL_PROXIMITY_M := 1.80
const DEFAULT_PORTAL_FOV_DOT := 0.22

## Whether active culling is enabled (disable for A/B benchmarking or fallback).
@export var enabled := true:
	set(v):
		if enabled == v:
			return
		enabled = v
		if not enabled:
			restore_all_outdoor()
		else:
			evaluate_now()

@export var portal_proximity_m := DEFAULT_PORTAL_PROXIMITY_M

var _interior_root: Node3D
var _zones: Array[Dictionary] = []
var _groups: Dictionary = {}        # group_name -> Array[Node3D]
var _group_visible: Dictionary = {} # group_name -> bool
var _registered := false
var _active_zone_id := ""
var _visible_portals: Array[String] = []
var _culled_groups: Array[String] = []
var _culled_mesh_estimate := 0
var _last_eval_hash := ""


func setup(interior_root: Node3D, zones: Array[Dictionary]) -> void:
	_interior_root = interior_root
	_zones = zones
	_registered = false
	_discover_outdoor_groups()


func _exit_tree() -> void:
	restore_all_outdoor()


func _process(_delta: float) -> void:
	if not enabled or not is_instance_valid(_interior_root):
		return
	var cam := _get_active_camera()
	if cam == null:
		return
	evaluate_camera(cam.global_position, -cam.global_basis.z)


func evaluate_now() -> void:
	if not enabled or not is_instance_valid(_interior_root):
		return
	var cam := _get_active_camera()
	if cam != null:
		evaluate_camera(cam.global_position, -cam.global_basis.z)


func _get_active_camera() -> Camera3D:
	var vp := get_viewport()
	if vp == null:
		return null
	return vp.get_camera_3d()


func _discover_outdoor_groups() -> void:
	_groups = {
		"far_viaduct": [] as Array[Node3D],
		"mid_city": [] as Array[Node3D],
	}
	_group_visible = {
		"far_viaduct": true,
		"mid_city": true,
	}

	var tree := get_tree()
	if tree == null or tree.root == null:
		return

	# Find the host city root (parent containing FreeDrive / GISLayers)
	var fd := tree.root.find_child("FreeDrive", true, false)
	var city_root: Node = fd.get_parent() if fd != null else tree.root
	var far_list: Array = _groups["far_viaduct"]
	var mid_list: Array = _groups["mid_city"]

	# Far-field infrastructure containers completely outside enclosed interiors
	for far_name in ["I95ShockoeViaduct", "BroadStUS250Bridge"]:
		var n := city_root.get_node_or_null(far_name)
		if n is Node3D and not _is_ancestor_of_interior(n):
			far_list.append(n)

	# Mid-field city containers (GISLayers, roads) — ONLY flip .visible so
	# collision, navigation, traffic & chunk streaming continue uninterrupted!
	for mid_name in ["GISLayers", "TargetAreaRoads"]:
		var n := city_root.get_node_or_null(mid_name)
		if n is Node3D and not _is_ancestor_of_interior(n):
			mid_list.append(n)

	# Pure outdoor scenery children inside FreeDrive (never touch Truck, Wilson,
	# camera, HUD, DayNightCycle, or any node containing the active interior!)
	if fd != null:
		var protected := [
			"Truck", "Wilson", "Camera3D", "DayNightCycle", "HUD",
			"HUDLayer", "CanvasLayer", "FreeDriveCamera",
		]
		for child in fd.get_children():
			if not (child is Node3D):
				continue
			if child.name in protected or _is_ancestor_of_interior(child):
				continue
			if child.name == "EastEndScenery":
				far_list.append(child)
			elif child.name in ["BankStreetFronts", "JamesMonroeBuilding", "FranklinStationFronts", "FranklinPermit"]:
				mid_list.append(child)
			else:
				# High-mesh unnamed procedural outdoor groups (e.g. campus/world chunks)
				if child.name.begins_with("@Node3D@"):
					var mc := child.find_children("*", "MeshInstance3D", true, false).size()
					var mmc := child.find_children("*", "MultiMeshInstance3D", true, false).size()
					if mc + mmc >= 15:
						mid_list.append(child)

	_registered = true


func _is_ancestor_of_interior(candidate: Node) -> bool:
	if not is_instance_valid(_interior_root) or candidate == null:
		return false
	if candidate == _interior_root:
		return true
	return candidate.is_ancestor_of(_interior_root)


func evaluate_camera(world_pos: Vector3, world_forward: Vector3) -> void:
	if not enabled or not is_instance_valid(_interior_root):
		return
	if not _registered:
		_discover_outdoor_groups()

	var local_pos := _interior_root.to_local(world_pos)
	var local_fwd := (_interior_root.global_basis.inverse() * world_forward).normalized()

	var matched_zone: Dictionary = {}
	for z in _zones:
		var b: AABB = z["bounds"]
		if b.has_point(local_pos):
			matched_zone = z
			break

	# Outside all interior zones -> restore all outdoor groups immediately!
	if matched_zone.is_empty():
		_active_zone_id = ""
		_visible_portals.clear()
		if not _culled_groups.is_empty():
			restore_all_outdoor()
		return

	var zid := str(matched_zone.get("id", "unknown"))
	var allow_all := bool(matched_zone.get("always_show_outdoor", false))
	var wanted := {
		"far_viaduct": allow_all,
		"mid_city": allow_all,
	}
	var seen_portals: Array[String] = []

	if not allow_all:
		var portals: Array = matched_zone.get("portals", [])
		for p in portals:
			if not bool(p.get("open", true)):
				continue
			var p_center: Vector3 = p["center"]
			var p_normal: Vector3 = (p["normal"] as Vector3).normalized()
			var max_dot: float = float(p.get("max_fov_dot", DEFAULT_PORTAL_FOV_DOT))
			var to_portal := p_center - local_pos
			var dist := to_portal.length()
			var dir_to_portal := to_portal / maxf(dist, 0.0001)

			# Visible if camera is very close to the aperture (prevents popping on exit)
			# OR camera is looking roughly toward the portal opening.
			var near_portal := dist <= portal_proximity_m
			var looking_at_portal := local_fwd.dot(dir_to_portal) >= max_dot and local_fwd.dot(p_normal) > -0.15
			if near_portal or looking_at_portal:
				seen_portals.append(str(p.get("id", "portal")))
				var allows: Array = p.get("allow_groups", ["mid_city"])
				for g in allows:
					if wanted.has(str(g)):
						wanted[str(g)] = true

	var state_hash := "%s|%s|%s|%s" % [
		zid, str(wanted["far_viaduct"]), str(wanted["mid_city"]), ",".join(seen_portals)
	]
	if state_hash == _last_eval_hash:
		return
	_last_eval_hash = state_hash
	_active_zone_id = zid
	_visible_portals = seen_portals

	var new_culled: Array[String] = []
	var hidden_nodes := 0
	for gname in wanted.keys():
		var show: bool = bool(wanted[gname])
		_apply_group_visibility(gname, show)
		if not show:
			new_culled.append(gname)
			hidden_nodes += (_groups.get(gname, []) as Array).size()

	_culled_groups = new_culled
	_culled_mesh_estimate = hidden_nodes
	zone_changed.emit(_active_zone_id, _culled_groups)


func _apply_group_visibility(group_name: String, show: bool) -> void:
	if bool(_group_visible.get(group_name, true)) == show:
		return
	_group_visible[group_name] = show
	var list: Array = _groups.get(group_name, [])
	for n in list:
		if is_instance_valid(n) and n is Node3D:
			(n as Node3D).visible = show


func restore_all_outdoor() -> void:
	_last_eval_hash = ""
	_active_zone_id = ""
	_visible_portals.clear()
	_culled_groups.clear()
	_culled_mesh_estimate = 0
	for gname in _groups.keys():
		_group_visible[gname] = true
		var list: Array = _groups[gname]
		for n in list:
			if is_instance_valid(n) and n is Node3D:
				(n as Node3D).visible = true


func get_stats() -> Dictionary:
	return {
		"enabled": enabled,
		"active_zone": _active_zone_id,
		"visible_portals": _visible_portals.duplicate(),
		"culled_groups": _culled_groups.duplicate(),
		"hidden_root_count": _culled_mesh_estimate,
		"registered_far": (_groups.get("far_viaduct", []) as Array).size(),
		"registered_mid": (_groups.get("mid_city", []) as Array).size(),
	}


static func make_zone(
	id: String,
	bounds: AABB,
	portals: Array[Dictionary] = [],
	always_show_outdoor := false
) -> Dictionary:
	return {
		"id": id,
		"bounds": bounds,
		"portals": portals,
		"always_show_outdoor": always_show_outdoor,
	}


static func make_portal(
	id: String,
	center: Vector3,
	outward_normal: Vector3,
	half_size := Vector2(1.0, 1.3),
	allow_groups: Array[String] = ["mid_city"],
	open := true,
	max_fov_dot := DEFAULT_PORTAL_FOV_DOT
) -> Dictionary:
	return {
		"id": id,
		"center": center,
		"normal": outward_normal.normalized(),
		"half_size": half_size,
		"allow_groups": allow_groups,
		"open": open,
		"max_fov_dot": max_fov_dot,
	}
