extends Node3D
## Configurable neighborhood traffic system driven by real GIS road geometry.
## Default config: res://data/church_hill_traffic.json (3 connected Church Hill intersections:
## N 21st x E Franklin, N 21st x E Grace, N 21st x E Broad; two-way lanes, stop/yield control,
## crosswalk pedestrian yielding, deterministic ART-04 model/color pools, and distance-based recycling).

const DEFAULT_CONFIG_PATH := "res://data/church_hill_traffic.json"
const ART := preload("res://assets/shockoe_props/east-main-sedan.glb")
const CAMRY := preload("res://art_style/camry_2004.gd")
const PRIUS := preload("res://art_style/prius_2004.gd")

const FALLBACK_MODELS := [&"sedan", &"camry_2004", &"prius_2004"]
const FALLBACK_PALETTE := [
	Color(0.24, 0.34, 0.44),
	Color(0.55, 0.16, 0.18),
	Color(0.29, 0.39, 0.31),
	Color(0.66, 0.69, 0.72),
	Color(0.76, 0.72, 0.64),
	Color(0.19, 0.21, 0.24),
	Color(0.62, 0.48, 0.22),
	Color(0.18, 0.38, 0.40),
]

@export var config_path: String = DEFAULT_CONFIG_PATH

# Loaded configuration state
var config: Dictionary = {}
var corridor_id := "church_hill_n21_3int"
var corridor_center := Vector3(-150.34, 25.5, -168.75)
var spawn_radius := 175.0
var despawn_radius := 205.0
var spawn_min_player_dist := 12.0
var exit_clearance := 14.0
var target_speed := 5.5
var respawn_delay_cfg := 4.0
var model_names: Array[StringName] = []
var paint_palette: Array[Color] = []
var intersections_by_id: Dictionary = {}
var routes: Array[Dictionary] = []

# Active pooled vehicles (one Node3D + hull + model pool per configured slot)
var vehicles: Array[Dictionary] = []
var total_completions := 0
var total_respawns := 0
var total_intersection_stops := 0
var _shared_mats: Dictionary = {}

# Compatibility aliases mirroring the lead northbound/southbound vehicles
var START := Vector3(-166.667709350586, 23.6655197143555, -151.065612792969)
var END := Vector3(-111.91544, 27.34680, -220.09982)
var STOP_DISTANCE := 16.0
var JUNCTION_DISTANCE := 24.0
var JUNCTION_CLEARANCE := 10.0
var STOP_SECONDS := 1.25
var axis := Vector3.FORWARD
var length := 100.0
var collider: AnimatableBody3D = null
var completed := false
var junction_cleared := false
var stopped_seconds := 0.0
var respawn_delay := 0.0
var travel := 0.0
var speed := 0.0
var _opp_root: Node3D = null
var _opp_collider: AnimatableBody3D = null


func _ready() -> void:
	_load_config()
	_shared_mats = _build_shared_materials()
	_build_vehicles()
	_sync_compat_aliases()


func _load_config() -> void:
	var path := OS.get_environment("RVA_TRAFFIC_CONFIG")
	if path.is_empty():
		path = config_path
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			config = parsed
	corridor_id = String(config.get("corridor_id", corridor_id))
	var cxz: Array = config.get("center_xz", [-150.34, -168.75])
	corridor_center = Vector3(float(cxz[0]), 25.5, float(cxz[1]))
	spawn_radius = float(config.get("spawn_radius_m", 175.0))
	despawn_radius = float(config.get("despawn_radius_m", 205.0))
	spawn_min_player_dist = float(config.get("spawn_min_player_dist_m", 12.0))
	exit_clearance = float(config.get("exit_clearance_m", 14.0))
	target_speed = float(config.get("target_speed_mps", 5.5))
	respawn_delay_cfg = float(config.get("respawn_delay_s", 4.0))

	model_names.clear()
	for m in config.get("models", []):
		model_names.append(StringName(String(m)))
	if model_names.is_empty():
		model_names.assign(FALLBACK_MODELS)

	paint_palette.clear()
	for hex in config.get("paint_palette", []):
		paint_palette.append(Color.from_string(String(hex), FALLBACK_PALETTE[0]))
	if paint_palette.is_empty():
		paint_palette.assign(FALLBACK_PALETTE)

	intersections_by_id.clear()
	for raw in config.get("intersections", []):
		if raw is Dictionary:
			intersections_by_id[String(raw.get("id", ""))] = raw

	routes.clear()
	for raw_route in config.get("routes", []):
		if raw_route is Dictionary:
			routes.append(raw_route)


func _build_vehicles() -> void:
	var slot_index := 0
	for route_idx in range(routes.size()):
		var route: Dictionary = routes[route_idx]
		var s_xz: Array = route.get("start_xz", [-166.67, -151.07])
		var e_xz: Array = route.get("end_xz", [-111.92, -220.10])
		var start_pos := Vector3(float(s_xz[0]), 25.0, float(s_xz[1]))
		var end_pos := Vector3(float(e_xz[0]), 25.0, float(e_xz[1]))
		var r_vec := Vector3(end_pos.x - start_pos.x, 0.0, end_pos.z - start_pos.z)
		var r_len := r_vec.length()
		var r_axis := r_vec.normalized() if r_len > 0.01 else Vector3.FORWARD

		# Project each configured intersection along this route in travel order.
		var stops: Array[Dictionary] = []
		for raw_id in route.get("intersections", []):
			var iid := String(raw_id)
			if not intersections_by_id.has(iid):
				continue
			var inter: Dictionary = intersections_by_id[iid]
			var ixz: Array = inter.get("xz", [0.0, 0.0])
			var icenter := Vector3(float(ixz[0]), 25.0, float(ixz[1]))
			var along := (icenter - start_pos).dot(r_axis)
			var setback := float(inter.get("stop_setback_m", 7.5))
			var stop_at := clampf(along - setback, 4.0, maxf(4.0, r_len - 4.0))
			stops.append({
				"id": iid,
				"center": icenter,
				"stop_at": stop_at,
				"control": String(inter.get("control", "stop")),
				"stop_seconds": float(inter.get("stop_seconds", 1.25)),
				"clearance_radius": float(inter.get("clearance_radius_m", 10.0)),
			})
		stops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.stop_at) < float(b.stop_at)
		)

		var count := maxi(1, int(route.get("vehicles", 1)))
		var delays: Array = route.get("initial_delays_s", [])
		for local_i in range(count):
			var node := Node3D.new()
			node.name = "Traffic_%s_%d" % [String(route.get("id", "route")), local_i]
			add_child(node)

			var paint := _make_paint_material(paint_palette[slot_index % paint_palette.size()])
			var pool := _build_vehicle_pool(node, paint)
			var body := AnimatableBody3D.new()
			var query := PhysicsShapeQueryParameters3D.new()
			_setup_collider(body, query, node)
			node.global_position = start_pos
			node.hide()

			var init_delay := float(delays[local_i]) if local_i < delays.size() else float(local_i) * 18.0
			var model_idx := posmod(slot_index + 1, model_names.size()) # Start with Camry/Prius variety visible
			var cleared: Array[bool] = []
			for _s in stops:
				cleared.append(false)

			var entry := {
				"slot": slot_index,
				"route_id": String(route.get("id", "route")),
				"direction": String(route.get("direction", "northbound")),
				"node": node,
				"collider": body,
				"query": query,
				"pool": pool,
				"paint": paint,
				"start": start_pos,
				"end": end_pos,
				"axis": r_axis,
				"length": r_len,
				"stops": stops,
				"cleared": cleared,
				"travel": 0.0,
				"speed": 0.0,
				"wait_secs": 0.0,
				"completed": false,
				"respawn_delay": init_delay,
				"spawn_count": 0,
				"model_idx": model_idx,
				"active_model": String(model_names[model_idx]),
				"active_color": paint.albedo_color.to_html(false),
				"was_active_once": false,
				"stops_completed": 0,
				"completions": 0,
				"respawns": 0,
			}
			_apply_variant(entry, model_idx)
			vehicles.append(entry)
			slot_index += 1

	# Wire compatibility aliases to the first northbound and first southbound slots.
	if not vehicles.is_empty():
		var lead: Dictionary = vehicles[0]
		START = lead.start
		END = lead.end
		axis = lead.axis
		length = float(lead.length)
		collider = lead.collider
		var lead_stops: Array = lead.stops
		if not lead_stops.is_empty():
			STOP_DISTANCE = float(lead_stops[0].stop_at)
			JUNCTION_DISTANCE = (lead_stops[0].center - START).dot(axis)
			JUNCTION_CLEARANCE = float(lead_stops[0].clearance_radius)
			STOP_SECONDS = float(lead_stops[0].stop_seconds)
	for v: Dictionary in vehicles:
		if String(v.direction) == "southbound":
			_opp_root = v.node
			_opp_collider = v.collider
			break


func _build_shared_materials() -> Dictionary:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.11, 0.16, 0.21)
	glass.roughness = 0.12
	glass.metallic = 0.35

	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.12, 0.12, 0.13)
	trim.roughness = 0.72

	var chrome := StandardMaterial3D.new()
	chrome.albedo_color = Color(0.76, 0.78, 0.80)
	chrome.metallic = 0.85
	chrome.roughness = 0.24

	var hub := StandardMaterial3D.new()
	hub.albedo_color = Color(0.42, 0.44, 0.47)
	hub.metallic = 0.65
	hub.roughness = 0.38

	var headlights := StandardMaterial3D.new()
	headlights.albedo_color = Color(0.95, 0.93, 0.84)
	headlights.emission_enabled = true
	headlights.emission = Color(0.95, 0.90, 0.72)
	headlights.emission_energy_multiplier = 0.45
	headlights.roughness = 0.18

	var taillights := StandardMaterial3D.new()
	taillights.albedo_color = Color(0.72, 0.08, 0.08)
	taillights.emission_enabled = true
	taillights.emission = Color(0.85, 0.10, 0.08)
	taillights.emission_energy_multiplier = 0.35
	taillights.roughness = 0.22

	var reflectors := StandardMaterial3D.new()
	reflectors.albedo_color = Color(0.86, 0.48, 0.08)
	reflectors.roughness = 0.28

	return {
		"glass": glass,
		"trim": trim,
		"chrome": chrome,
		"hub": hub,
		"headlights": headlights,
		"taillights": taillights,
		"reflectors": reflectors,
	}


func _make_paint_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.28
	mat.roughness = 0.34
	return mat


func _build_vehicle_pool(parent: Node3D, paint_mat: StandardMaterial3D) -> Array[Node3D]:
	var pool: Array[Node3D] = []
	var mats := _shared_mats.duplicate()
	mats["paint"] = paint_mat
	mats["roof"] = paint_mat

	var sedan := Node3D.new()
	sedan.name = "Model_Sedan"
	var sedan_art := ART.instantiate()
	sedan.add_child(sedan_art)
	_tint_sedan_body(sedan_art, paint_mat)
	parent.add_child(sedan)
	pool.append(sedan)

	var camry := Node3D.new()
	camry.name = "Model_Camry2004"
	CAMRY.build(camry, mats)
	parent.add_child(camry)
	pool.append(camry)

	var prius := Node3D.new()
	prius.name = "Model_Prius2004"
	PRIUS.build(prius, mats)
	parent.add_child(prius)
	pool.append(prius)

	return pool


func _tint_sedan_body(root: Node, paint_mat: StandardMaterial3D) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat == null:
				continue
			var mname := mat.resource_name.to_lower()
			if mname.contains("glass") or mname.contains("window") or mname.contains("tire") or mname.contains("wheel") or mname.contains("light") or mname.contains("lamp"):
				continue
			mi.set_surface_override_material(s, paint_mat)


func _apply_variant(entry: Dictionary, model_idx: int) -> void:
	var pool: Array = entry.pool
	var paint: StandardMaterial3D = entry.paint
	var slot := int(entry.slot)
	var idx := posmod(model_idx, pool.size())
	var color_idx := posmod(slot * 3 + model_idx * 2, paint_palette.size())
	var color: Color = paint_palette[color_idx]
	paint.albedo_color = color
	for i in range(pool.size()):
		(pool[i] as Node3D).visible = (i == idx)
	entry.model_idx = idx
	entry.active_model = String(model_names[posmod(idx, model_names.size())])
	entry.active_color = color.to_html(false)


func _setup_collider(body: AnimatableBody3D, query: PhysicsShapeQueryParameters3D, parent: Node3D) -> void:
	body.sync_to_physics = false
	body.collision_layer = 0
	body.collision_mask = 0
	parent.add_child(body)
	var hull := BoxShape3D.new()
	hull.size = Vector3(4.1, 1.28, 1.75)
	var hull_node := CollisionShape3D.new()
	hull_node.shape = hull
	hull_node.position.y = 0.76
	body.add_child(hull_node)
	query.exclude = [body.get_rid()]
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.75, 1.28, 4.1)
	query.shape = shape
	query.collision_mask = 1 | 4 | 8


func is_crossing_clear(point: Vector3, radius: float) -> bool:
	var p2 := Vector2(point.x, point.z)
	for v: Dictionary in vehicles:
		var node: Node3D = v.node
		if node.visible and Vector2(node.global_position.x, node.global_position.z).distance_to(p2) < radius:
			return false
	return true


func active_variants() -> Dictionary:
	var out: Array[Dictionary] = []
	for v: Dictionary in vehicles:
		out.append({
			"route_id": String(v.route_id),
			"model": String(v.active_model),
			"color": String(v.active_color),
			"visible": (v.node as Node3D).visible,
		})
	return {
		"corridor_id": corridor_id,
		"vehicle_count": vehicles.size(),
		"models_available": model_names.size(),
		"palette_size": paint_palette.size(),
		"vehicles": out,
	}


func route_status() -> Dictionary:
	var visible_count := 0
	var per_vehicle: Array[Dictionary] = []
	for v: Dictionary in vehicles:
		var node: Node3D = v.node
		if node.visible:
			visible_count += 1
		per_vehicle.append({
			"route_id": String(v.route_id),
			"slot": int(v.slot),
			"visible": node.visible,
			"travel_m": snappedf(float(v.travel), 0.1),
			"speed_mps": snappedf(float(v.speed), 0.1),
			"completions": int(v.completions),
			"respawns": int(v.respawns),
			"stops_completed": int(v.stops_completed),
			"model": String(v.active_model),
		})
	return {
		"corridor_id": corridor_id,
		"intersections": intersections_by_id.size(),
		"total_vehicles": vehicles.size(),
		"visible_vehicles": visible_count,
		"total_completions": total_completions,
		"total_respawns": total_respawns,
		"total_intersection_stops": total_intersection_stops,
		"vehicles": per_vehicle,
	}


func _reset_vehicle(v: Dictionary, delay: float) -> void:
	var node: Node3D = v.node
	var body: AnimatableBody3D = v.collider
	node.hide()
	body.collision_layer = 0
	node.global_position = v.start
	v.travel = 0.0
	v.speed = 0.0
	v.wait_secs = 0.0
	v.completed = false
	v.respawn_delay = delay
	var cleared: Array = v.cleared
	for i in range(cleared.size()):
		cleared[i] = false


func _reset_opp() -> void:
	for v: Dictionary in vehicles:
		if String(v.direction) == "southbound":
			_reset_vehicle(v, 2.5)


func update_traffic(delta: float, driver: Node, focus: Vector3) -> void:
	var dist_to_corridor := Vector2(focus.x - corridor_center.x, focus.z - corridor_center.z).length()
	if dist_to_corridor > despawn_radius:
		for v: Dictionary in vehicles:
			_reset_vehicle(v, float(v.respawn_delay) if float(v.respawn_delay) > 0.0 else 0.0)
		_sync_compat_aliases()
		return

	var camera: Camera3D = get_viewport().get_camera_3d()
	for v: Dictionary in vehicles:
		_update_vehicle(v, delta, driver, focus, dist_to_corridor, camera)
	_sync_compat_aliases()


func _update_vehicle(v: Dictionary, delta: float, driver: Node, focus: Vector3, dist_to_corridor: float, camera: Camera3D) -> void:
	var node: Node3D = v.node
	var body: AnimatableBody3D = v.collider
	var query: PhysicsShapeQueryParameters3D = v.query
	var start: Vector3 = v.start
	var dir: Vector3 = v.axis
	var r_len: float = float(v.length)

	if bool(v.completed):
		if node.visible and focus.distance_to(node.global_position) > exit_clearance and outside_view_node(node, camera):
			node.hide()
			body.collision_layer = 0
			v.respawn_delay = respawn_delay_cfg
		if node.visible:
			return
		v.respawn_delay = maxf(0.0, float(v.respawn_delay) - delta)
		if float(v.respawn_delay) > 0.0 or not outside_view_node(node, camera, start - node.global_position):
			return

	if not node.visible:
		v.respawn_delay = maxf(0.0, float(v.respawn_delay) - delta)
		if float(v.respawn_delay) > 0.0 or dist_to_corridor > spawn_radius:
			return
		if focus.distance_to(start) < spawn_min_player_dist:
			return
		if not _spawn_clear(query, start, dir):
			return
		if bool(v.was_active_once):
			v.respawns = int(v.respawns) + 1
			total_respawns += 1
		v.was_active_once = true
		v.spawn_count = int(v.spawn_count) + 1
		_apply_variant(v, int(v.slot) + int(v.spawn_count))
		node.global_position = start
		v.travel = 0.0
		v.speed = 0.0
		v.wait_secs = 0.0
		v.completed = false
		var cleared: Array = v.cleared
		for i in range(cleared.size()):
			cleared[i] = false
		node.show()
		body.collision_layer = 1

	_step_vehicle(v, delta, driver)
	if float(v.travel) >= r_len - 0.05:
		v.speed = 0.0
		v.completed = true
		v.completions = int(v.completions) + 1
		total_completions += 1


func _step_vehicle(v: Dictionary, delta: float, driver: Node) -> void:
	var node: Node3D = v.node
	var query: PhysicsShapeQueryParameters3D = v.query
	var origin: Vector3 = v.start
	var dir: Vector3 = v.axis
	var r_len: float = float(v.length)
	var lane_travel: float = float(v.travel)
	var lane_speed: float = float(v.speed)
	var wait_secs: float = float(v.wait_secs)
	var stops: Array = v.stops
	var cleared: Array = v.cleared

	var space := get_world_3d().direct_space_state
	query.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), node.global_position + Vector3.UP * 0.95)
	var lookahead := 2.2 + lane_speed * lane_speed / 8.0
	query.motion = dir * lookahead
	var clearance := space.cast_motion(query)
	var overlaps := not space.intersect_shape(query, 1).is_empty()
	var blocked := overlaps or clearance[0] < 0.999

	# Find the next uncleared intersection stop/yield along this route.
	var next_idx := -1
	for i in range(stops.size()):
		if not bool(cleared[i]):
			next_idx = i
			break

	var limit := r_len
	if next_idx >= 0:
		var inter: Dictionary = stops[next_idx]
		var stop_at: float = float(inter.stop_at)
		var control: String = String(inter.control)
		var need_wait: float = float(inter.stop_seconds)
		var clear_r: float = float(inter.clearance_radius)
		var occupied := _intersection_occupied(driver, inter.center, clear_r)

		if control == "yield" and not occupied and lane_travel >= stop_at - 10.0:
			# Yield intersection: clear smoothly without a full stop if unobstructed.
			cleared[next_idx] = true
			v.stops_completed = int(v.stops_completed) + 1
			total_intersection_stops += 1
		else:
			limit = stop_at
			if lane_travel >= stop_at - 0.05:
				lane_speed = 0.0
				wait_secs += delta
				if wait_secs >= need_wait and not occupied:
					cleared[next_idx] = true
					wait_secs = 0.0
					v.stops_completed = int(v.stops_completed) + 1
					total_intersection_stops += 1
				v.speed = lane_speed
				v.wait_secs = wait_secs
				return

	var remaining := maxf(0.0, limit - lane_travel)
	var terminal_speed := sqrt(2.0 * 3.0 * remaining)
	lane_speed = move_toward(
		lane_speed,
		0.0 if blocked else minf(target_speed, terminal_speed),
		delta * (5.0 if blocked else (3.0 if lane_speed > terminal_speed else 2.2))
	)
	var allowed := 0.0 if overlaps else maxf(0.0, clearance[0] * lookahead - 0.08)
	var next := minf(limit, lane_travel + minf(lane_speed * delta, allowed))
	var at := origin + dir * next
	var front: float = driver.road_height(at + dir * 1.35)
	var rear: float = driver.road_height(at - dir * 1.35)
	if not is_finite(front) or not is_finite(rear):
		v.speed = 0.0
		return
	at.y = (front + rear) * 0.5
	var heading := Vector3(dir.x, (front - rear) / 2.70, dir.z).normalized()
	var back := -heading
	var side := back.cross(Vector3.UP).normalized()
	node.global_transform = Transform3D(Basis(back, side.cross(back), side), at)
	v.travel = next
	v.speed = lane_speed
	v.wait_secs = wait_secs


func _spawn_clear(query: PhysicsShapeQueryParameters3D, pos: Vector3, dir: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	query.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), pos + Vector3.UP * 0.95)
	query.motion = Vector3.ZERO
	return space.intersect_shape(query, 1).is_empty()


func outside_view(camera: Camera3D, offset := Vector3.ZERO) -> bool:
	if vehicles.is_empty():
		return true
	return outside_view_node(vehicles[0].node, camera, offset)


func outside_view_node(node: Node3D, camera: Camera3D, offset := Vector3.ZERO) -> bool:
	if camera == null:
		return false
	for along: float in [-2.05, 0.0, 2.05]:
		for across: float in [-0.875, 0.875]:
			var point := node.global_transform * Vector3(along, 0.76, across)
			if camera.is_position_in_frustum(point + offset):
				return false
	return true


func _intersection_occupied(driver: Node, center: Vector3, radius: float) -> bool:
	var c2 := Vector2(center.x, center.z)
	if driver.body != null:
		var t: Vector3 = driver.body.global_position
		if Vector2(t.x - c2.x, t.z - c2.y).length() <= radius:
			return true
	if bool(driver.get("on_foot")) and driver.walker != null:
		var w: Vector3 = driver.walker.global_position
		if Vector2(w.x - c2.x, w.z - c2.y).length() <= radius:
			return true
	if driver.ambient != null and driver.ambient.has_method(&"crossing_positions"):
		for cp: Vector3 in driver.ambient.crossing_positions():
			if Vector2(cp.x - c2.x, cp.z - c2.y).length() <= radius + 2.0:
				return true
	return false


func _sync_compat_aliases() -> void:
	if vehicles.is_empty():
		return
	var lead: Dictionary = vehicles[0]
	travel = float(lead.travel)
	speed = float(lead.speed)
	completed = bool(lead.completed)
	respawn_delay = float(lead.respawn_delay)
	stopped_seconds = float(lead.wait_secs)
	var cleared: Array = lead.cleared
	junction_cleared = (not cleared.is_empty() and bool(cleared[0]))
