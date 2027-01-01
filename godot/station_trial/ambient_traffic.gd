extends Node3D
## Expanded neighborhood traffic system driven by validated cooked GIS road geometry.
## Reuses the Church Hill three-intersection pilot's vehicle pools, paint palette,
## pedestrian yielding, intersection-safety logic, and compatibility API while adding:
## - Multi-segment polyline routes with smooth corner turning across Church Hill, Shockoe Bottom & Downtown
## - One-way and two-way route support derived strictly from rva_gps_graph.json
## - Per-route distance-based spawning, frustum-safe recycling, and configurable traffic density
## - Proximity-bounded tiered simulation LOD (Tier 0 Near physics, Tier 1 Mid kinematic, Tier 2 Far dormant)
## - Chunk-transition height hold (no freezing/vanishing on unloaded chunks)
## - Deterministic gridlock recovery & right-of-way arbitration

const EXPANDED_CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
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

const LOD_NEAR := 0
const LOD_MID := 1
const LOD_FAR := 2

@export var config_path: String = ""
@export var traffic_density: float = 1.0

# Loaded configuration state
var config: Dictionary = {}
var corridor_id := "richmond_expanded_ch_sb_dt"
var corridor_center := Vector3(-150.34, 25.5, -168.75)
var spawn_radius := 260.0
var despawn_radius := 320.0
var near_physics_radius := 95.0
var mid_kinematic_radius := 220.0
var near_hysteresis_m := 8.0
var mid_hysteresis_m := 12.0
var spawn_min_player_dist := 28.0
var spawn_forward_clear_m := 45.0
var exit_clearance := 16.0
var target_speed := 6.2
var turn_speed := 3.8
var turn_blend_m := 6.5
var respawn_delay_cfg := 3.5
var gridlock_timeout_s := 9.0
var model_names: Array[StringName] = []
var paint_palette: Array[Color] = []
var intersections_by_id: Dictionary = {}
var routes: Array[Dictionary] = []

# Active pooled vehicles (one Node3D + hull + model pool per configured slot)
var vehicles: Array[Dictionary] = []
var total_completions := 0
var total_respawns := 0
var total_intersection_stops := 0
var total_gridlock_recoveries := 0
var total_chunk_holds := 0
var total_turns_completed := 0
var total_collision_deferred_overlaps := 0
var total_spawn_path_blocks := 0
var total_reservation_waits := 0
var total_active_crossing_yields := 0
var _box_reservations: Dictionary = {}
var _sim_time := 0.0
const SPATIAL_CELL_M := 24.0
var _tick_cache_valid := false
var _veh_by_slot: Dictionary = {}
var _veh_grid: Dictionary = {}
var _route_visible_vehicles: Dictionary = {}
var _tick_crossing_positions: Array[Vector3] = []
var _ped_grid: Dictionary = {}
var _tick_box_player_or_ped: Dictionary = {}
var _tick_box_moving_slots: Dictionary = {}
var _shared_mats: Dictionary = {}
var _frame_counter := 0
var _physics_queries_last_frame := 0
var _raycasts_last_frame := 0
var _tier_near_count := 0
var _tier_mid_count := 0
var _tier_far_count := 0
var _active_slot_budget := 999
var traffic_generation_verified := false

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
	_apply_density_budget()
	_sync_compat_aliases()


func _load_config() -> void:
	var path := OS.get_environment("RVA_TRAFFIC_CONFIG")
	if path.is_empty():
		path = config_path
	if path.is_empty():
		path = EXPANDED_CONFIG_PATH if FileAccess.file_exists(EXPANDED_CONFIG_PATH) else DEFAULT_CONFIG_PATH
	config_path = path
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			config = parsed
	corridor_id = String(config.get("corridor_id", corridor_id))
	var cxz: Array = config.get("center_xz", [-150.34, -168.75])
	corridor_center = Vector3(float(cxz[0]), 25.5, float(cxz[1]))
	near_physics_radius = float(config.get("near_physics_radius_m", 95.0))
	mid_kinematic_radius = maxf(near_physics_radius + 20.0, float(config.get("mid_kinematic_radius_m", 220.0)))
	spawn_radius = minf(float(config.get("spawn_radius_m", 205.0)), mid_kinematic_radius - 10.0)
	despawn_radius = maxf(mid_kinematic_radius + 25.0, float(config.get("despawn_radius_m", 260.0)))
	spawn_min_player_dist = maxf(28.0, float(config.get("spawn_min_player_dist_m", 28.0)))
	spawn_forward_clear_m = maxf(spawn_min_player_dist, float(config.get("spawn_forward_clear_m", 45.0)))
	exit_clearance = float(config.get("exit_clearance_m", 16.0))
	target_speed = float(config.get("target_speed_mps", 6.2))
	turn_speed = float(config.get("turn_speed_mps", 3.8))
	respawn_delay_cfg = float(config.get("respawn_delay_s", 3.5))
	gridlock_timeout_s = float(config.get("gridlock_timeout_s", 9.0))
	traffic_density = float(config.get("traffic_density", traffic_density))
	var env_density := OS.get_environment("RVA_TRAFFIC_DENSITY")
	if not env_density.is_empty() and env_density.is_valid_float():
		traffic_density = clampf(env_density.to_float(), 0.0, 2.0)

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

	traffic_generation_verified = false
	var config_generation := str(config.get("source_scene_generation", ""))
	var config_manifest := str(config.get("source_scene_manifest_sha256", ""))
	var host := get_parent()
	var scene_root: Node = host.get_parent() if host != null else null
	if scene_root != null and scene_root.has_meta("free_drive_generation"):
		var scene_generation := str(scene_root.get_meta("free_drive_generation", ""))
		var scene_manifest := str(scene_root.get_meta("source_manifest_sha256", ""))
		traffic_generation_verified = not scene_generation.is_empty() and config_generation == scene_generation and config_manifest == scene_manifest
		if not traffic_generation_verified:
			push_warning("Expanded traffic config generation does not match the active scene.")


func set_density(new_density: float) -> void:
	traffic_density = clampf(new_density, 0.0, 2.0)
	_apply_density_budget()


func _apply_density_budget() -> void:
	var total := vehicles.size()
	if total == 0:
		_active_slot_budget = 0
		return
	if traffic_density <= 0.0:
		_active_slot_budget = 0
	else:
		_active_slot_budget = clampi(int(round(float(total) * traffic_density)), 1, total)
	# Spread enabled slots evenly across routes so every district remains represented at lower density.
	var route_counts := {}
	for v: Dictionary in vehicles:
		var rid: String = v.route_id
		route_counts[rid] = int(route_counts.get(rid, 0))
		var local_i: int = int(v.local_idx)
		var r_total: int = int(v.route_vehicle_count)
		var allow := int(ceil(float(r_total) * minf(1.0, traffic_density)))
		var enabled: bool = traffic_density > 0.0 and local_i < allow
		v.density_enabled = enabled
		if not enabled and (v.node as Node3D).visible:
			_reset_vehicle(v, 0.0)


func _compile_route_geometry(route: Dictionary) -> Dictionary:
	var raw_wps: Array = route.get("waypoints_xz", [])
	var wps: Array[Vector3] = []
	if raw_wps.size() >= 2:
		for pt in raw_wps:
			if pt is Array and pt.size() >= 2:
				var p := Vector3(float(pt[0]), 25.0, float(pt[1]))
				if wps.is_empty() or Vector2(p.x - wps[wps.size() - 1].x, p.z - wps[wps.size() - 1].z).length() > 0.5:
					wps.append(p)
	if wps.size() < 2:
		var s_xz: Array = route.get("start_xz", [-166.67, -151.07])
		var e_xz: Array = route.get("end_xz", [-111.92, -220.10])
		wps = [
			Vector3(float(s_xz[0]), 25.0, float(s_xz[1])),
			Vector3(float(e_xz[0]), 25.0, float(e_xz[1])),
		]
	var seg_starts := PackedFloat32Array()
	var seg_lens := PackedFloat32Array()
	var seg_dirs: Array[Vector3] = []
	var turn_angles := PackedFloat32Array()
	var total_len := 0.0
	for i in range(wps.size() - 1):
		var v := Vector3(wps[i + 1].x - wps[i].x, 0.0, wps[i + 1].z - wps[i].z)
		var l := v.length()
		seg_starts.append(total_len)
		seg_lens.append(l)
		seg_dirs.append(v / l if l > 0.001 else Vector3.FORWARD)
		total_len += l
	turn_angles.resize(wps.size())
	turn_angles[0] = 0.0
	turn_angles[wps.size() - 1] = 0.0
	for i in range(1, wps.size() - 1):
		var d0: Vector3 = seg_dirs[i - 1]
		var d1: Vector3 = seg_dirs[i]
		turn_angles[i] = rad_to_deg(acos(clampf(d0.dot(d1), -1.0, 1.0)))

	# Bounding box center/radius for fast per-route proximity checks
	var min_x := wps[0].x
	var max_x := wps[0].x
	var min_z := wps[0].z
	var max_z := wps[0].z
	for p in wps:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.z)
		max_z = maxf(max_z, p.z)
	var center := Vector2((min_x + max_x) * 0.5, (min_z + max_z) * 0.5)
	var radius := Vector2(max_x - min_x, max_z - min_z).length() * 0.5

	return {
		"waypoints": wps,
		"seg_starts": seg_starts,
		"seg_lens": seg_lens,
		"seg_dirs": seg_dirs,
		"turn_angles": turn_angles,
		"length": total_len,
		"start": wps[0],
		"end": wps[wps.size() - 1],
		"axis": seg_dirs[0],
		"bbox_center": center,
		"bbox_radius": radius,
	}


func _project_onto_route(geom: Dictionary, target_xz: Vector2) -> float:
	var wps: Array = geom.waypoints
	var seg_starts: PackedFloat32Array = geom.seg_starts
	var seg_lens: PackedFloat32Array = geom.seg_lens
	var seg_dirs: Array = geom.seg_dirs
	var best_dist_sq := INF
	var best_along := 0.0
	for i in range(seg_lens.size()):
		var a: Vector3 = wps[i]
		var d: Vector3 = seg_dirs[i]
		var l: float = seg_lens[i]
		var rel := Vector2(target_xz.x - a.x, target_xz.y - a.z)
		var proj := clampf(rel.x * d.x + rel.y * d.z, 0.0, l)
		var px := a.x + d.x * proj
		var pz := a.z + d.z * proj
		var dsq := (target_xz.x - px) * (target_xz.x - px) + (target_xz.y - pz) * (target_xz.y - pz)
		if dsq < best_dist_sq:
			best_dist_sq = dsq
			best_along = seg_starts[i] + proj
	return best_along


func _sample_route_pose(geom: Dictionary, s: float) -> Dictionary:
	var wps: Array = geom.waypoints
	var seg_starts: PackedFloat32Array = geom.seg_starts
	var seg_lens: PackedFloat32Array = geom.seg_lens
	var seg_dirs: Array = geom.seg_dirs
	var turn_angles: PackedFloat32Array = geom.turn_angles
	var total_len: float = float(geom.length)
	var clamped_s := clampf(s, 0.0, total_len)

	var seg_idx := seg_lens.size() - 1
	for i in range(seg_lens.size()):
		if clamped_s <= seg_starts[i] + seg_lens[i]:
			seg_idx = i
			break

	var local_s := clamped_s - seg_starts[seg_idx]
	var cur_len := seg_lens[seg_idx]
	var cur_dir: Vector3 = seg_dirs[seg_idx]
	var pos: Vector3 = wps[seg_idx] + cur_dir * local_s

	# Smooth tangent interpolation across corners so vehicles turn naturally instead of snapping.
	var blended_dir := cur_dir
	var turn_deg := 0.0
	if seg_idx > 0 and local_s < turn_blend_m and turn_angles[seg_idx] > 1.0:
		var t := 0.5 + 0.5 * (local_s / maxf(0.1, turn_blend_m))
		blended_dir = (seg_dirs[seg_idx - 1] as Vector3).lerp(cur_dir, t)
		turn_deg = maxf(turn_deg, turn_angles[seg_idx])
	elif seg_idx < seg_lens.size() - 1 and (cur_len - local_s) < turn_blend_m and turn_angles[seg_idx + 1] > 1.0:
		var dist_to_end := cur_len - local_s
		var t := 0.5 * (1.0 - dist_to_end / maxf(0.1, turn_blend_m))
		blended_dir = cur_dir.lerp(seg_dirs[seg_idx + 1] as Vector3, t)
		turn_deg = maxf(turn_deg, turn_angles[seg_idx + 1])

	blended_dir.y = 0.0
	if blended_dir.length_squared() < 0.0001:
		blended_dir = cur_dir
	else:
		blended_dir = blended_dir.normalized()

	return {"pos": pos, "dir": blended_dir, "turn_deg": turn_deg, "seg_idx": seg_idx}


func _distance_to_route_xz(geom: Dictionary, focus_xz: Vector2) -> float:
	var c: Vector2 = geom.bbox_center
	var r: float = float(geom.bbox_radius)
	var rough := focus_xz.distance_to(c) - r
	if rough > despawn_radius + 40.0:
		return rough
	var wps: Array = geom.waypoints
	var seg_lens: PackedFloat32Array = geom.seg_lens
	var seg_dirs: Array = geom.seg_dirs
	var best_sq := INF
	for i in range(seg_lens.size()):
		var a: Vector3 = wps[i]
		var d: Vector3 = seg_dirs[i]
		var rel := Vector2(focus_xz.x - a.x, focus_xz.y - a.z)
		var proj := clampf(rel.x * d.x + rel.y * d.z, 0.0, seg_lens[i])
		var px := a.x + d.x * proj
		var pz := a.z + d.z * proj
		var dsq := (focus_xz.x - px) * (focus_xz.x - px) + (focus_xz.y - pz) * (focus_xz.y - pz)
		if dsq < best_sq:
			best_sq = dsq
	return sqrt(best_sq)


func _build_vehicles() -> void:
	var slot_index := 0
	for route_idx in range(routes.size()):
		var route: Dictionary = routes[route_idx]
		var geom := _compile_route_geometry(route)
		var start_pos: Vector3 = geom.start
		var end_pos: Vector3 = geom.end
		var r_len: float = float(geom.length)
		var r_axis: Vector3 = geom.axis

		# Project each configured intersection along this route polyline in travel order.
		var stops: Array[Dictionary] = []
		for raw_id in route.get("intersections", []):
			var iid := String(raw_id)
			if not intersections_by_id.has(iid):
				continue
			var inter: Dictionary = intersections_by_id[iid]
			var ixz: Array = inter.get("xz", [0.0, 0.0])
			var icenter := Vector3(float(ixz[0]), 25.0, float(ixz[1]))
			var along := _project_onto_route(geom, Vector2(icenter.x, icenter.z))
			var setback := float(inter.get("stop_setback_m", 9.0))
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

			var init_delay := float(delays[local_i]) if local_i < delays.size() else float(local_i) * 14.0
			var model_idx := posmod(slot_index + 1, model_names.size())
			var cleared: Array[bool] = []
			for _s in stops:
				cleared.append(false)

			var entry := {
				"slot": slot_index,
				"local_idx": local_i,
				"route_vehicle_count": count,
				"route_id": String(route.get("id", "route")),
				"district": String(route.get("district", "church_hill")),
				"direction": String(route.get("direction", "northbound")),
				"one_way": bool(route.get("one_way", false)),
				"geom": geom,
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
				"stuck_secs": 0.0,
				"last_y": NAN,
				"last_seg_idx": 0,
				"lod": LOD_FAR,
				"collision_deferred": false,
				"density_enabled": true,
				"completed": false,
				"respawn_delay": init_delay,
				"spawn_count": 0,
				"model_idx": model_idx,
				"active_model": String(model_names[model_idx]),
				"active_color": paint.albedo_color.to_html(false),
				"was_active_once": false,
				"stops_completed": 0,
				"turns_completed": 0,
				"completions": 0,
				"respawns": 0,
				"gridlock_recoveries": 0,
				"chunk_holds": 0,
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
			JUNCTION_DISTANCE = float(lead_stops[0].stop_at) + 10.5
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
			"district": String(v.district),
			"model": String(v.active_model),
			"color": String(v.active_color),
			"visible": (v.node as Node3D).visible,
			"lod": int(v.lod),
		})
	return {
		"corridor_id": corridor_id,
		"vehicle_count": vehicles.size(),
		"models_available": model_names.size(),
		"palette_size": paint_palette.size(),
		"density": traffic_density,
		"vehicles": out,
	}


func perf_stats() -> Dictionary:
	return {
		"corridor_id": corridor_id,
		"total_vehicles": vehicles.size(),
		"density": traffic_density,
		"active_budget": _active_slot_budget,
		"tier_near": _tier_near_count,
		"tier_mid": _tier_mid_count,
		"tier_far": _tier_far_count,
		"physics_queries_last_frame": _physics_queries_last_frame,
		"raycasts_last_frame": _raycasts_last_frame,
		"total_collision_deferred_overlaps": total_collision_deferred_overlaps,
		"total_spawn_path_blocks": total_spawn_path_blocks,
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
			"district": String(v.district),
			"one_way": bool(v.one_way),
			"slot": int(v.slot),
			"visible": node.visible,
			"lod": int(v.lod),
			"travel_m": snappedf(float(v.travel), 0.1),
			"speed_mps": snappedf(float(v.speed), 0.1),
			"completions": int(v.completions),
			"respawns": int(v.respawns),
			"stops_completed": int(v.stops_completed),
			"turns_completed": int(v.turns_completed),
			"gridlock_recoveries": int(v.gridlock_recoveries),
			"chunk_holds": int(v.chunk_holds),
			"model": String(v.active_model),
		})
	return {
		"corridor_id": corridor_id,
		"config_path": config_path,
		"density": traffic_density,
		"intersections": intersections_by_id.size(),
		"routes": routes.size(),
		"total_vehicles": vehicles.size(),
		"visible_vehicles": visible_count,
		"tier_near": _tier_near_count,
		"tier_mid": _tier_mid_count,
		"tier_far": _tier_far_count,
		"physics_queries_last_frame": _physics_queries_last_frame,
		"raycasts_last_frame": _raycasts_last_frame,
		"total_completions": total_completions,
		"total_respawns": total_respawns,
		"total_intersection_stops": total_intersection_stops,
		"total_turns_completed": total_turns_completed,
		"total_gridlock_recoveries": total_gridlock_recoveries,
		"total_chunk_holds": total_chunk_holds,
		"total_collision_deferred_overlaps": total_collision_deferred_overlaps,
		"total_spawn_path_blocks": total_spawn_path_blocks,
		"vehicles": per_vehicle,
	}


func _reset_vehicle(v: Dictionary, delay: float) -> void:
	_release_vehicle_reservations(int(v.slot))
	var node: Node3D = v.node
	var body: AnimatableBody3D = v.collider
	node.hide()
	body.collision_layer = 0
	node.global_position = v.start
	v.travel = 0.0
	v.speed = 0.0
	v.wait_secs = 0.0
	v.stuck_secs = 0.0
	v.last_seg_idx = 0
	v.lod = LOD_FAR
	v.collision_deferred = false
	v.completed = false
	v.respawn_delay = delay
	var cleared: Array = v.cleared
	for i in range(cleared.size()):
		cleared[i] = false


func _reset_opp() -> void:
	for v: Dictionary in vehicles:
		if String(v.direction) == "southbound":
			_reset_vehicle(v, 2.5)


func _begin_tick_cache(driver: Node) -> void:
	_veh_by_slot.clear()
	_veh_grid.clear()
	_route_visible_vehicles.clear()
	_tick_crossing_positions.clear()
	_ped_grid.clear()
	_tick_box_player_or_ped.clear()
	_tick_box_moving_slots.clear()

	for v: Dictionary in vehicles:
		_veh_by_slot[int(v.slot)] = v
		var n: Node3D = v.node
		if not n.visible:
			continue
		var p: Vector3 = n.global_position
		var key := Vector2i(int(floor(p.x / SPATIAL_CELL_M)), int(floor(p.z / SPATIAL_CELL_M)))
		var bucket: Variant = _veh_grid.get(key, null)
		if bucket == null:
			_veh_grid[key] = [v]
		else:
			(bucket as Array).append(v)
		var rid: String = String(v.route_id)
		var rlist: Variant = _route_visible_vehicles.get(rid, null)
		if rlist == null:
			_route_visible_vehicles[rid] = [v]
		else:
			(rlist as Array).append(v)

	if driver != null and driver.ambient != null and driver.ambient.has_method(&"crossing_positions"):
		var raw_cps: Array = driver.ambient.crossing_positions()
		for cp: Vector3 in raw_cps:
			_tick_crossing_positions.append(cp)
			var pkey := Vector2i(int(floor(cp.x / SPATIAL_CELL_M)), int(floor(cp.z / SPATIAL_CELL_M)))
			var pbucket: Variant = _ped_grid.get(pkey, null)
			if pbucket == null:
				_ped_grid[pkey] = [cp]
			else:
				(pbucket as Array).append(cp)

	_tick_cache_valid = true


func _end_tick_cache() -> void:
	_tick_cache_valid = false


func update_traffic(delta: float, driver: Node, focus: Vector3) -> void:
	_sim_time += maxf(0.0, delta)
	_begin_tick_cache(driver)
	_prune_reservations()
	_frame_counter += 1
	_physics_queries_last_frame = 0
	_raycasts_last_frame = 0
	_tier_near_count = 0
	_tier_mid_count = 0
	_tier_far_count = 0

	var focus_xz := Vector2(focus.x, focus.z)
	var camera: Camera3D = get_viewport().get_camera_3d()
	for v: Dictionary in vehicles:
		_update_vehicle(v, delta, driver, focus, focus_xz, camera)
		var lod: int = int(v.lod)
		if lod == LOD_NEAR:
			_tier_near_count += 1
		elif lod == LOD_MID:
			_tier_mid_count += 1
		else:
			_tier_far_count += 1
	_end_tick_cache()
	_sync_compat_aliases()


func _update_vehicle(v: Dictionary, delta: float, driver: Node, focus: Vector3, focus_xz: Vector2, camera: Camera3D) -> void:
	var node: Node3D = v.node
	var body: AnimatableBody3D = v.collider
	var query: PhysicsShapeQueryParameters3D = v.query
	var geom: Dictionary = v.geom
	var start: Vector3 = v.start
	var dir: Vector3 = v.axis
	var r_len: float = float(v.length)

	if not bool(v.density_enabled):
		if node.visible:
			_reset_vehicle(v, 0.0)
		v.lod = LOD_FAR
		return

	var dist_to_route := _distance_to_route_xz(geom, focus_xz)

	# Recycle vehicles far away from the player (zero physics & rendering beyond despawn radius).
	if node.visible:
		var dist_to_car := Vector2(node.global_position.x - focus_xz.x, node.global_position.z - focus_xz.y).length()
		if dist_to_car > despawn_radius and (outside_view_node(node, camera) or dist_to_car > despawn_radius * 1.15):
			_reset_vehicle(v, respawn_delay_cfg)
			return

	if bool(v.completed):
		if node.visible and focus.distance_to(node.global_position) > exit_clearance and outside_view_node(node, camera):
			node.hide()
			body.collision_layer = 0
			v.lod = LOD_FAR
			v.respawn_delay = respawn_delay_cfg
		if node.visible:
			return
		v.respawn_delay = maxf(0.0, float(v.respawn_delay) - delta)
		if float(v.respawn_delay) > 0.0 or not outside_view_node(node, camera, start - node.global_position):
			return

	if not node.visible:
		v.lod = LOD_FAR
		v.respawn_delay = maxf(0.0, float(v.respawn_delay) - delta)
		if float(v.respawn_delay) > 0.0 or dist_to_route > spawn_radius:
			return
		var spawn_s := 0.0
		var spawn_pose := _sample_route_pose(geom, spawn_s)
		var spawn_pos: Vector3 = spawn_pose.pos
		var spawn_dir: Vector3 = spawn_pose.dir
		# If the route start is beyond spawn_radius (common on long multi-block corridors),
		# project onto a validated road point near the player (outside camera frustum) so vehicles
		# never spawn past despawn_radius and thrash.
		if Vector2(spawn_pos.x - focus_xz.x, spawn_pos.z - focus_xz.y).length() > spawn_radius:
			var proj_s := _project_onto_route(geom, focus_xz)
			var candidate_s := clampf(proj_s - 95.0 - float(v.local_idx) * 32.0, 0.0, maxf(0.0, r_len - 40.0))
			spawn_s = candidate_s
			spawn_pose = _sample_route_pose(geom, spawn_s)
			spawn_pos = spawn_pose.pos
			spawn_dir = spawn_pose.dir
		var spawn_dist := Vector2(spawn_pos.x - focus_xz.x, spawn_pos.z - focus_xz.y).length()
		if spawn_dist < spawn_min_player_dist or spawn_dist > spawn_radius:
			return
		if _is_in_player_immediate_path(driver, spawn_pos):
			total_spawn_path_blocks += 1
			return
		# Sample actual road elevation BEFORE frustum and physics overlap checks (fixes hardcoded y=25 bug).
		var init_y: float = driver.road_height(spawn_pos)
		_raycasts_last_frame += 1
		if not is_finite(init_y):
			return
		spawn_pos.y = init_y
		if not outside_view_at_pose(camera, spawn_pos, spawn_dir):
			total_spawn_path_blocks += 1
			return
		if not _spawn_clear(query, spawn_pos, spawn_dir) or _overlaps_player_body(driver, spawn_pos, spawn_dir):
			total_collision_deferred_overlaps += 1
			return
		if bool(v.was_active_once):
			v.respawns = int(v.respawns) + 1
			total_respawns += 1
		v.was_active_once = true
		v.spawn_count = int(v.spawn_count) + 1
		_apply_variant(v, int(v.slot) + int(v.spawn_count))
		v.last_y = init_y
		var back := -spawn_dir
		var side := back.cross(Vector3.UP).normalized()
		node.global_transform = Transform3D(Basis(back, side.cross(back), side), spawn_pos)
		v.travel = spawn_s
		v.speed = 0.0
		v.wait_secs = 0.0
		v.stuck_secs = 0.0
		v.last_seg_idx = int(spawn_pose.seg_idx)
		v.completed = false
		v.collision_deferred = false
		var cleared: Array = v.cleared
		for i in range(cleared.size()):
			cleared[i] = (float(v.stops[i].stop_at) < spawn_s)
		node.show()
		body.collision_layer = 0

	var prev_lod: int = int(v.lod)
	var dist_now := Vector2(node.global_position.x - focus_xz.x, node.global_position.z - focus_xz.y).length()
	var near_cutoff := near_physics_radius + (near_hysteresis_m if prev_lod == LOD_NEAR else 0.0)
	var mid_cutoff := mid_kinematic_radius + (mid_hysteresis_m if prev_lod <= LOD_MID else 0.0)
	var new_lod := LOD_NEAR if dist_now <= near_cutoff else (LOD_MID if dist_now <= mid_cutoff else LOD_FAR)
	v.lod = new_lod
	if new_lod == LOD_FAR:
		node.hide()
		body.collision_layer = 0
		v.collision_deferred = false
		return
	if new_lod == LOD_NEAR:
		if body.collision_layer == 0:
			var cur_pose := _sample_route_pose(geom, float(v.travel))
			var cur_dir: Vector3 = cur_pose.dir
			if _overlaps_player_body(driver, node.global_position, cur_dir) or not _spawn_clear(query, node.global_position, cur_dir):
				v.collision_deferred = true
				total_collision_deferred_overlaps += 1
				body.collision_layer = 0
			else:
				v.collision_deferred = false
				body.collision_layer = 1
	else:
		v.collision_deferred = false
		body.collision_layer = 0

	_step_vehicle(v, delta, driver, new_lod, camera)
	if float(v.travel) >= r_len - 0.05:
		v.speed = 0.0
		v.completed = true
		v.completions = int(v.completions) + 1
		total_completions += 1


func _step_vehicle(v: Dictionary, delta: float, driver: Node, lod: int, camera: Camera3D) -> void:
	var node: Node3D = v.node
	var query: PhysicsShapeQueryParameters3D = v.query
	var geom: Dictionary = v.geom
	var r_len: float = float(v.length)
	var lane_travel: float = float(v.travel)
	var lane_speed: float = float(v.speed)
	var wait_secs: float = float(v.wait_secs)
	var stuck_secs: float = float(v.stuck_secs)
	var stops: Array = v.stops
	var cleared: Array = v.cleared

	var cur_pose := _sample_route_pose(geom, lane_travel)
	var dir: Vector3 = cur_pose.dir
	var turn_deg: float = float(cur_pose.turn_deg)
	var cur_seg_idx: int = int(cur_pose.seg_idx)
	if cur_seg_idx > int(v.last_seg_idx):
		var t_angles: PackedFloat32Array = geom.turn_angles
		if cur_seg_idx < t_angles.size() and t_angles[cur_seg_idx] >= 25.0:
			v.turns_completed = int(v.turns_completed) + 1
			total_turns_completed += 1
		v.last_seg_idx = cur_seg_idx

	var blocked := false
	var overlaps := false
	var allowed := 100.0
	var lookahead := 2.2 + lane_speed * lane_speed / 8.0

	# Tier 0 (Near): Full physics sweep + overlap detection (player, cars, pedestrians)
	if lod == LOD_NEAR:
		var space := get_world_3d().direct_space_state
		query.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), node.global_position + Vector3.UP * 0.95)
		query.motion = dir * lookahead
		var clearance := space.cast_motion(query)
		overlaps = not space.intersect_shape(query, 1).is_empty()
		_physics_queries_last_frame += 2
		blocked = overlaps or clearance[0] < 0.999
		allowed = 0.0 if overlaps else maxf(0.0, clearance[0] * lookahead - 0.08)
	else:
		# Tier 1 (Mid): Zero physics sweeps! Lightweight same-route headway spacing only.
		var route_list: Array
		if _tick_cache_valid:
			var r_bucket: Variant = _route_visible_vehicles.get(String(v.route_id), null)
			route_list = (r_bucket as Array) if r_bucket != null else []
		else:
			route_list = vehicles
		for other: Dictionary in route_list:
			if other == v or not (other.node as Node3D).visible:
				continue
			if not _tick_cache_valid and String(other.route_id) != String(v.route_id):
				continue
			var gap := float(other.travel) - lane_travel
			if gap > 0.0 and gap < 8.5:
				blocked = true
				allowed = maxf(0.0, gap - 6.0)
				break

	# Active crossing pedestrian yield applies to ALL visible vehicles (LOD_NEAR and LOD_MID).
	var ped_clearance := _active_crossing_clearance(driver, node.global_position, dir, maxf(lookahead, 8.5))
	if ped_clearance >= 0.0:
		blocked = true
		allowed = minf(allowed, ped_clearance)
		total_active_crossing_yields += 1

	# Find the next uncleared intersection stop/yield along this route.
	var next_idx := -1
	for i in range(stops.size()):
		if not bool(cleared[i]):
			next_idx = i
			break

	var limit := r_len
	if next_idx >= 0:
		var inter: Dictionary = stops[next_idx]
		var inter_id: String = String(inter.get("id", ""))
		var stop_at: float = float(inter.stop_at)
		var control: String = String(inter.control)
		var need_wait: float = float(inter.stop_seconds)
		var clear_r: float = float(inter.clearance_radius)
		var occupied := _intersection_occupied(driver, inter.center, clear_r, int(v.slot), inter_id)
		var reserved_by_other := _is_reserved_by_other(inter_id, int(v.slot))

		if control == "yield" and not occupied and not reserved_by_other and lane_travel >= stop_at - 10.0:
			_reserve_intersection(inter_id, int(v.slot), inter.center, clear_r, stop_at)
			cleared[next_idx] = true
			v.stops_completed = int(v.stops_completed) + 1
			total_intersection_stops += 1
		else:
			limit = stop_at
			if lane_travel >= stop_at - 0.05:
				lane_speed = 0.0
				wait_secs += delta
				var player_or_ped_in_box := _player_or_ped_in_box(driver, inter.center, clear_r, inter_id)
				var box_busy := occupied or reserved_by_other
				if reserved_by_other:
					total_reservation_waits += 1
				# Gridlock recovery: only release if no player/pedestrian and no other active reservation or moving car in box.
				var force_release := (wait_secs >= gridlock_timeout_s and not player_or_ped_in_box and not box_busy)
				if (wait_secs >= need_wait and not box_busy) or force_release:
					if force_release:
						v.gridlock_recoveries = int(v.gridlock_recoveries) + 1
						total_gridlock_recoveries += 1
					_reserve_intersection(inter_id, int(v.slot), inter.center, clear_r, stop_at)
					cleared[next_idx] = true
					wait_secs = 0.0
					stuck_secs = 0.0
					v.stops_completed = int(v.stops_completed) + 1
					total_intersection_stops += 1
				v.speed = lane_speed
				v.wait_secs = wait_secs
				return

	var desired_speed := turn_speed if turn_deg >= 25.0 else target_speed
	var remaining := maxf(0.0, limit - lane_travel)
	var terminal_speed := sqrt(2.0 * 3.0 * remaining)
	lane_speed = move_toward(
		lane_speed,
		0.0 if blocked else minf(desired_speed, terminal_speed),
		delta * (5.0 if blocked else (3.0 if lane_speed > terminal_speed else 2.2))
	)

	# Track obstacle-induced gridlock recovery (never despawns right in front of the player).
	if blocked and lane_speed < 0.25:
		stuck_secs += delta
		var dist_from_player := 999.0
		if driver.body != null:
			var bp: Vector3 = driver.body.global_position
			dist_from_player = Vector2(node.global_position.x - bp.x, node.global_position.z - bp.z).length()
		if stuck_secs >= gridlock_timeout_s * 1.5 and dist_from_player > exit_clearance and outside_view_node(node, camera):
			v.gridlock_recoveries = int(v.gridlock_recoveries) + 1
			total_gridlock_recoveries += 1
			_reset_vehicle(v, respawn_delay_cfg)
			return
	else:
		stuck_secs = 0.0

	var next := minf(limit, lane_travel + minf(lane_speed * delta, allowed))
	var next_pose := _sample_route_pose(geom, next)
	var at: Vector3 = next_pose.pos
	var move_dir: Vector3 = next_pose.dir

	var front: float = float(v.last_y)
	var rear: float = float(v.last_y)
	var sample_now := (lod == LOD_NEAR) or (not is_finite(front)) or ((_frame_counter + int(v.slot)) % 6 == 0)
	if sample_now:
		var rf: float = driver.road_height(at + move_dir * 1.35)
		var rr: float = driver.road_height(at - move_dir * 1.35)
		_raycasts_last_frame += 2
		if is_finite(rf) and is_finite(rr):
			front = rf
			rear = rr
			v.last_y = (rf + rr) * 0.5
		elif is_finite(float(v.last_y)):
			# Chunk transition guard: hold smooth elevation instead of freezing or dropping through terrain.
			front = float(v.last_y)
			rear = float(v.last_y)
			v.chunk_holds = int(v.chunk_holds) + 1
			total_chunk_holds += 1
		else:
			v.speed = 0.0
			v.chunk_holds = int(v.chunk_holds) + 1
			total_chunk_holds += 1
			return

	at.y = (front + rear) * 0.5
	var heading := Vector3(move_dir.x, (front - rear) / 2.70, move_dir.z).normalized()
	var back := -heading
	var side := back.cross(Vector3.UP).normalized()
	node.global_transform = Transform3D(Basis(back, side.cross(back), side), at)
	v.travel = next
	v.speed = lane_speed
	v.wait_secs = wait_secs
	v.stuck_secs = stuck_secs


func _spawn_clear(query: PhysicsShapeQueryParameters3D, pos: Vector3, dir: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	query.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), pos + Vector3.UP * 0.95)
	query.motion = Vector3.ZERO
	_physics_queries_last_frame += 1
	return space.intersect_shape(query, 1).is_empty()


func _point_overlaps_actor(pos: Vector3, dir: Vector3, check_pos: Vector3) -> bool:
	var dy := absf(pos.y - check_pos.y)
	if dy > 2.6:
		return false
	var d_xz := Vector2(pos.x - check_pos.x, pos.z - check_pos.z).length()
	if d_xz < 5.6:
		return true
	var rel := Vector2(check_pos.x - pos.x, check_pos.z - pos.z)
	var fwd := Vector2(dir.x, dir.z).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	return absf(rel.dot(fwd)) < 4.9 and absf(rel.dot(right)) < 2.8


func _overlaps_player_body(driver: Node, pos: Vector3, dir: Vector3) -> bool:
	var hit := false
	if bool(driver.get("on_foot")) and driver.walker != null:
		hit = _point_overlaps_actor(pos, dir, (driver.walker as Node3D).global_position)
	if not hit and driver.body != null:
		hit = _point_overlaps_actor(pos, dir, (driver.body as Node3D).global_position)
	return hit


func _is_in_player_immediate_path(driver: Node, spawn_pos: Vector3) -> bool:
	var player_node: Node3D = null
	if bool(driver.get("on_foot")) and driver.walker != null:
		player_node = driver.walker as Node3D
	elif driver.body != null:
		player_node = driver.body as Node3D
	if player_node == null:
		return false
	var p_pos := player_node.global_position
	var rel_xz := Vector2(spawn_pos.x - p_pos.x, spawn_pos.z - p_pos.z)
	var dist := rel_xz.length()
	if dist < spawn_min_player_dist:
		return true
	var fwd3 := -player_node.global_transform.basis.z
	var fwd_xz := Vector2(fwd3.x, fwd3.z)
	if fwd_xz.length_squared() > 0.001:
		fwd_xz = fwd_xz.normalized()
		var along := rel_xz.dot(fwd_xz)
		var lateral := absf(rel_xz.dot(Vector2(-fwd_xz.y, fwd_xz.x)))
		if along > 0.0 and along < spawn_forward_clear_m and lateral < 22.0:
			return true
	return false


func outside_view_at_pose(camera: Camera3D, pos: Vector3, dir: Vector3) -> bool:
	if camera == null:
		return true
	var back := -dir
	var side := back.cross(Vector3.UP).normalized()
	var xform := Transform3D(Basis(back, side.cross(back), side), pos)
	for along: float in [-2.6, 0.0, 2.6]:
		for across: float in [-1.25, 1.25]:
			for up: float in [0.2, 1.5]:
				var point := xform * Vector3(along, up, across)
				if camera.is_position_in_frustum(point):
					return false
	return true


func outside_view(camera: Camera3D, offset := Vector3.ZERO) -> bool:
	if vehicles.is_empty():
		return true
	return outside_view_node(vehicles[0].node, camera, offset)


func outside_view_node(node: Node3D, camera: Camera3D, offset := Vector3.ZERO) -> bool:
	if camera == null:
		return true
	for along: float in [-2.05, 0.0, 2.05]:
		for across: float in [-0.875, 0.875]:
			var point := node.global_transform * Vector3(along, 0.76, across)
			if camera.is_position_in_frustum(point + offset):
				return false
	return true


func _player_or_ped_in_box(driver: Node, center: Vector3, radius: float, inter_id: String = "") -> bool:
	if _tick_cache_valid and not inter_id.is_empty() and _tick_box_player_or_ped.has(inter_id):
		return bool(_tick_box_player_or_ped[inter_id])
	var result := false
	var c2 := Vector2(center.x, center.z)
	if driver.body != null:
		var t: Vector3 = driver.body.global_position
		if Vector2(t.x - c2.x, t.z - c2.y).length() <= radius:
			result = true
	if not result and bool(driver.get("on_foot")) and driver.walker != null:
		var w: Vector3 = driver.walker.global_position
		if Vector2(w.x - c2.x, w.z - c2.y).length() <= radius:
			result = true
	if not result:
		var ped_r := radius + 2.0
		var ped_r2 := ped_r * ped_r
		if _tick_cache_valid:
			if not _tick_crossing_positions.is_empty():
				var min_cx := int(floor((c2.x - ped_r) / SPATIAL_CELL_M))
				var max_cx := int(floor((c2.x + ped_r) / SPATIAL_CELL_M))
				var min_cz := int(floor((c2.y - ped_r) / SPATIAL_CELL_M))
				var max_cz := int(floor((c2.y + ped_r) / SPATIAL_CELL_M))
				for cx in range(min_cx, max_cx + 1):
					for cz in range(min_cz, max_cz + 1):
						var bucket: Variant = _ped_grid.get(Vector2i(cx, cz), null)
						if bucket == null:
							continue
						for cp: Vector3 in (bucket as Array):
							var dx := cp.x - c2.x
							var dz := cp.z - c2.y
							if dx * dx + dz * dz <= ped_r2:
								result = true
								break
						if result:
							break
					if result:
						break
		elif driver.ambient != null and driver.ambient.has_method(&"crossing_positions"):
			for cp: Vector3 in driver.ambient.crossing_positions():
				var dx := cp.x - c2.x
				var dz := cp.z - c2.y
				if dx * dx + dz * dz <= ped_r2:
					result = true
					break
	if _tick_cache_valid and not inter_id.is_empty():
		_tick_box_player_or_ped[inter_id] = result
	return result


func _intersection_occupied(driver: Node, center: Vector3, radius: float, my_slot: int, inter_id: String = "") -> bool:
	if _player_or_ped_in_box(driver, center, radius, inter_id):
		return true
	var c2 := Vector2(center.x, center.z)
	var occ_r := radius * 0.72
	var occ_r2 := occ_r * occ_r
	if _tick_cache_valid and not inter_id.is_empty():
		var moving_slots: Array
		if _tick_box_moving_slots.has(inter_id):
			moving_slots = _tick_box_moving_slots[inter_id]
		else:
			moving_slots = []
			var min_cx := int(floor((c2.x - occ_r) / SPATIAL_CELL_M))
			var max_cx := int(floor((c2.x + occ_r) / SPATIAL_CELL_M))
			var min_cz := int(floor((c2.y - occ_r) / SPATIAL_CELL_M))
			var max_cz := int(floor((c2.y + occ_r) / SPATIAL_CELL_M))
			for cx in range(min_cx, max_cx + 1):
				for cz in range(min_cz, max_cz + 1):
					var bucket: Variant = _veh_grid.get(Vector2i(cx, cz), null)
					if bucket == null:
						continue
					for other: Dictionary in (bucket as Array):
						if float(other.speed) <= 0.3:
							continue
						var op: Vector3 = (other.node as Node3D).global_position
						var dx := op.x - c2.x
						var dz := op.z - c2.y
						if dx * dx + dz * dz <= occ_r2:
							moving_slots.append(int(other.slot))
			_tick_box_moving_slots[inter_id] = moving_slots
		for slot_i: int in moving_slots:
			if slot_i != my_slot:
				return true
		return false
	# Fallback for direct unit-test calls outside update_traffic().
	for other: Dictionary in vehicles:
		var onode: Node3D = other.node
		if not onode.visible or int(other.slot) == my_slot:
			continue
		var dx := onode.global_position.x - c2.x
		var dz := onode.global_position.z - c2.y
		if dx * dx + dz * dz <= occ_r2 and float(other.speed) > 0.3:
			return true
	return false


func _active_crossing_clearance(driver: Node, pos: Vector3, dir: Vector3, lookahead_m: float) -> float:
	if _tick_cache_valid and _tick_crossing_positions.is_empty():
		return -1.0
	if not _tick_cache_valid and (driver.ambient == null or not driver.ambient.has_method(&"crossing_positions")):
		return -1.0
	var fwd := Vector2(dir.x, dir.z)
	if fwd.length_squared() < 0.0001:
		return -1.0
	fwd = fwd.normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var best_allowed := -1.0
	if _tick_cache_valid:
		var reach := maxf(lookahead_m, 1.5) + 3.5
		var min_cx := int(floor((pos.x - reach) / SPATIAL_CELL_M))
		var max_cx := int(floor((pos.x + reach) / SPATIAL_CELL_M))
		var min_cz := int(floor((pos.z - reach) / SPATIAL_CELL_M))
		var max_cz := int(floor((pos.z + reach) / SPATIAL_CELL_M))
		for cx in range(min_cx, max_cx + 1):
			for cz in range(min_cz, max_cz + 1):
				var bucket: Variant = _ped_grid.get(Vector2i(cx, cz), null)
				if bucket == null:
					continue
				for cp: Vector3 in (bucket as Array):
					if absf(cp.y - pos.y) > 2.4:
						continue
					var rel := Vector2(cp.x - pos.x, cp.z - pos.z)
					var along := rel.dot(fwd)
					var lat := absf(rel.dot(right))
					if along >= -1.5 and along <= lookahead_m and lat <= 3.4:
						var hold := maxf(0.0, along - 3.8)
						if best_allowed < 0.0 or hold < best_allowed:
							best_allowed = hold
		return best_allowed
	for cp: Vector3 in driver.ambient.crossing_positions():
		if absf(cp.y - pos.y) > 2.4:
			continue
		var rel := Vector2(cp.x - pos.x, cp.z - pos.z)
		var along := rel.dot(fwd)
		var lat := absf(rel.dot(right))
		if along >= -1.5 and along <= lookahead_m and lat <= 3.4:
			var hold := maxf(0.0, along - 3.8)
			if best_allowed < 0.0 or hold < best_allowed:
				best_allowed = hold
	return best_allowed


func _is_reserved_by_other(inter_id: String, my_slot: int) -> bool:
	if inter_id.is_empty() or not _box_reservations.has(inter_id):
		return false
	var rec: Dictionary = _box_reservations[inter_id]
	if int(rec.get("slot", -1)) == my_slot:
		return false
	return _sim_time < float(rec.get("expires_s", 0.0))


func _reserve_intersection(inter_id: String, slot: int, center: Vector3, clear_r: float, stop_at: float) -> void:
	if inter_id.is_empty():
		return
	_box_reservations[inter_id] = {
		"slot": slot,
		"center": center,
		"clear_r": clear_r,
		"stop_at": stop_at,
		"expires_s": _sim_time + maxf(gridlock_timeout_s, 6.0),
	}


func _release_vehicle_reservations(slot: int) -> void:
	var to_erase: Array[String] = []
	for k in _box_reservations.keys():
		var rec: Dictionary = _box_reservations[k]
		if int(rec.get("slot", -1)) == slot:
			to_erase.append(String(k))
	for k: String in to_erase:
		_box_reservations.erase(k)


func _prune_reservations() -> void:
	if _box_reservations.is_empty():
		return
	var to_erase: Array[String] = []
	for k in _box_reservations.keys():
		var rec: Dictionary = _box_reservations[k]
		if _sim_time >= float(rec.get("expires_s", 0.0)):
			to_erase.append(String(k))
			continue
		var owner_slot: int = int(rec.get("slot", -1))
		var owner_valid := false
		var owner_v: Variant = null
		if _tick_cache_valid:
			owner_v = _veh_by_slot.get(owner_slot, null)
		else:
			for v: Dictionary in vehicles:
				if int(v.slot) == owner_slot:
					owner_v = v
					break
		if owner_v is Dictionary:
			var ov: Dictionary = owner_v
			var onode: Node3D = ov.node
			if onode.visible and not bool(ov.completed):
				var c: Vector3 = rec.get("center", Vector3.ZERO)
				var cr: float = float(rec.get("clear_r", 10.0))
				var d_xz := Vector2(onode.global_position.x - c.x, onode.global_position.z - c.z).length()
				var past_stop := float(ov.travel) > float(rec.get("stop_at", 0.0)) + cr * 0.45
				if not (d_xz > cr * 0.95 and past_stop):
					owner_valid = true
		if not owner_valid:
			to_erase.append(String(k))
	for k: String in to_erase:
		_box_reservations.erase(k)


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
