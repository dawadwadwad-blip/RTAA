extends Node3D
## Configurable Church Hill pedestrian population linked to real GIS intersections
## from res://data/church_hill_traffic.json:
## - Two surveyed North 21st St sidewalk patrol tracks
## - Crosswalk pedestrians at each configured intersection (Franklin, Grace, Broad)
## - Deterministic ART-04 outfit tint & height variation on worker.glb (zero new meshes)
## - Distance-based spawning/despawning and traffic-aware crosswalk safety.

const DEFAULT_CONFIG_PATH := "res://data/church_hill_traffic.json"
const WALKER := preload("res://on_foot.gd")
const WALK_MASK := 1 | 2 | 4 | 8
const PLAYER_COLLISION_LAYER := 1
const WAIT_CURB_SECONDS := 0.85
const MAX_CROSS_SECONDS := 14.0

const FALLBACK_TRACKS := [
	[Vector3(-145.03339, 25.45129, -185.10210), Vector3(-115.20610, 27.28415, -222.70970)],
	[Vector3(-105.80420, 27.63904, -215.25288), Vector3(-135.63147, 25.81927, -177.64528)],
]

const OUTFIT_TINTS := [
	Color(0.76, 0.84, 0.94), # Cool denim blue
	Color(0.95, 0.78, 0.66), # Warm ochre / brick
	Color(0.72, 0.88, 0.78), # Sage / park green
	Color(0.86, 0.74, 0.82), # Muted plum
]
const HEIGHT_SCALES := [0.94, 0.98, 1.02]

@export var config_path: String = DEFAULT_CONFIG_PATH

var center_2d := Vector2(-150.34, -168.75)
var enter_radius := 175.0
var exit_radius := 205.0
var tracks: Array = []
var crosswalk_specs: Array[Dictionary] = []

var walkers: Array[WALKER] = []
var directions: Array[float] = []
var crossers: Array[Dictionary] = []
var traffic_ref: Node = null

# Backward-compatible references to the primary East Grace crosswalk pedestrian
var crosser: WALKER = null
var CROSS_A := Vector3(-135.63147, 25.81927, -177.64528)
var CROSS_B := Vector3(-145.03339, 25.45129, -185.10210)
var CROSS_CENTER := Vector3(-140.33243, 25.63528, -181.37369)
var cross_state := &"wait"
var cross_wait := 0.0
var cross_target := 1


func _ready() -> void:
	_load_config()


func _load_config() -> void:
	var path := OS.get_environment("RVA_TRAFFIC_CONFIG")
	if path.is_empty():
		path = config_path
	var cfg: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			cfg = parsed
	var cxz: Array = cfg.get("center_xz", [-150.34, -168.75])
	center_2d = Vector2(float(cxz[0]), float(cxz[1]))
	enter_radius = float(cfg.get("spawn_radius_m", 175.0))
	exit_radius = float(cfg.get("despawn_radius_m", 205.0))

	tracks.clear()
	for raw_t in cfg.get("sidewalk_tracks", []):
		if raw_t is Array and raw_t.size() == 2:
			var a: Array = raw_t[0]
			var b: Array = raw_t[1]
			tracks.append([
				Vector3(float(a[0]), float(a[1]), float(a[2])),
				Vector3(float(b[0]), float(b[1]), float(b[2])),
			])
	if tracks.is_empty():
		tracks.assign(FALLBACK_TRACKS)
	else:
		# Anchor pedestrian cluster center to the actual sidewalk tracks so expanded traffic configs
		# spanning multiple districts don't despawn Church Hill pedestrians.
		var sum_xz := Vector2.ZERO
		var cnt := 0
		for t in tracks:
			for p: Vector3 in t:
				sum_xz += Vector2(p.x, p.z)
				cnt += 1
		if cnt > 0:
			center_2d = sum_xz / float(cnt)

	crosswalk_specs.clear()
	for raw_inter in cfg.get("intersections", []):
		if raw_inter is Dictionary and raw_inter.has("crosswalk"):
			var cw: Dictionary = raw_inter.crosswalk
			var a_xz: Array = cw.get("a_xz", [0.0, 0.0])
			var b_xz: Array = cw.get("b_xz", [0.0, 0.0])
			var c_xz: Array = cw.get("center_xz", [0.0, 0.0])
			var cp := Vector3(float(c_xz[0]), 25.5, float(c_xz[1]))
			if Vector2(cp.x, cp.z).distance_to(center_2d) > 190.0:
				continue
			crosswalk_specs.append({
				"id": String(raw_inter.get("id", "cw")),
				"a": Vector3(float(a_xz[0]), 25.5, float(a_xz[1])),
				"b": Vector3(float(b_xz[0]), 25.5, float(b_xz[1])),
				"center": cp,
			})


func crossing_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for entry: Dictionary in crossers:
		var w: WALKER = entry.walker
		if w != null and is_instance_valid(w) and entry.state == &"cross":
			out.append(w.global_position)
	return out


func _apply_pedestrian_variant(walker: WALKER, variant_index: int) -> void:
	var visual: Node3D = walker.get("_visual_node") as Node3D
	if visual == null:
		return
	var tint: Color = OUTFIT_TINTS[posmod(variant_index, OUTFIT_TINTS.size())]
	var scale_mult: float = HEIGHT_SCALES[posmod(variant_index, HEIGHT_SCALES.size())]
	visual.scale = Vector3.ONE * (0.95 * scale_mult)
	for child in visual.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				var mname := mat.resource_name.to_lower()
				if mname.contains("skin") or mname.contains("hair") or mname.contains("eye") or mname.contains("face"):
					continue
				var dup := mat.duplicate() as StandardMaterial3D
				dup.albedo_color = dup.albedo_color * tint
				mi.set_surface_override_material(s, dup)


func _ground_y(pos: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 25.0, pos - Vector3.UP * 25.0, 1 | 2 | 4 | 8)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return float(hit.position.y) + 0.04
	return pos.y


func update_population(delta: float, focus: Vector3) -> void:
	var distance := Vector2(focus.x, focus.z).distance_to(center_2d)
	if distance > exit_radius:
		for walker in walkers:
			walker.queue_free()
		walkers.clear()
		directions.clear()
		for entry: Dictionary in crossers:
			var w: WALKER = entry.walker
			if w != null and is_instance_valid(w):
				w.queue_free()
		crossers.clear()
		crosser = null
		cross_state = &"wait"
		cross_wait = 0.0
		return

	if walkers.is_empty():
		if distance > enter_radius:
			return
		for index in range(tracks.size()):
			var track: Array = tracks[index]
			var walker := WALKER.new()
			walker.collision_mask = WALK_MASK
			add_child(walker)
			walker.collision_layer = PLAYER_COLLISION_LAYER
			_apply_pedestrian_variant(walker, index)
			var heading: Vector3 = track[1] - track[0]
			walker.step_out(track[0] + Vector3.UP * 0.04, atan2(heading.x, heading.z))
			walkers.append(walker)
			directions.append(1.0)

		for cw_idx in range(crosswalk_specs.size()):
			var spec: Dictionary = crosswalk_specs[cw_idx]
			var a_pos: Vector3 = spec.a
			var b_pos: Vector3 = spec.b
			var c_pos: Vector3 = spec.center
			a_pos.y = _ground_y(a_pos)
			b_pos.y = _ground_y(b_pos)
			c_pos.y = (a_pos.y + b_pos.y) * 0.5
			var cw_walker := WALKER.new()
			cw_walker.collision_mask = WALK_MASK
			add_child(cw_walker)
			cw_walker.collision_layer = PLAYER_COLLISION_LAYER
			_apply_pedestrian_variant(cw_walker, tracks.size() + cw_idx)
			var c_dir := b_pos - a_pos
			cw_walker.step_out(a_pos, atan2(c_dir.x, c_dir.z))
			crossers.append({
				"id": String(spec.id),
				"walker": cw_walker,
				"a": a_pos,
				"b": b_pos,
				"center": c_pos,
				"target": 1,
				"state": &"wait",
				"wait": 0.0,
				"cross_elapsed": 0.0,
				"crossings": 0,
			})
		# Link primary Grace crosswalk alias for compatibility.
		for entry: Dictionary in crossers:
			if String(entry.id) == "n21_grace":
				crosser = entry.walker
				CROSS_A = entry.a
				CROSS_B = entry.b
				CROSS_CENTER = entry.center
				break
		if crosser == null and not crossers.is_empty():
			crosser = crossers[0].walker
			CROSS_A = crossers[0].a
			CROSS_B = crossers[0].b
			CROSS_CENTER = crossers[0].center

	for index in range(walkers.size()):
		var walker := walkers[index]
		var track: Array = tracks[index]
		var start: Vector3 = track[0]
		var span: Vector3 = track[1] - start
		span.y = 0.0
		var axis := span.normalized()
		var across := Vector3.UP.cross(axis)
		var travel := walker.global_position - start
		var advance := travel.dot(axis)
		if advance > span.length() - 0.85:
			directions[index] = -1.0
		elif advance < 0.85:
			directions[index] = 1.0
		var steering := (axis * directions[index] - across * clampf(travel.dot(across) * 2.0, -0.5, 0.5)).normalized()
		var nearby := walker.global_position.distance_squared_to(focus) < 4.0
		walker.walk_direction(delta, Vector3.ZERO if nearby else steering, 1.35)

	for entry: Dictionary in crossers:
		_update_crosser(entry, delta, focus)
		if entry.walker == crosser:
			cross_state = entry.state
			cross_wait = float(entry.wait)
			cross_target = int(entry.target)


func _update_crosser(entry: Dictionary, delta: float, focus: Vector3) -> void:
	var w: WALKER = entry.walker
	if w == null or not is_instance_valid(w):
		return
	var goal: Vector3 = entry.b if int(entry.target) == 1 else entry.a
	var to_goal := goal - w.global_position
	to_goal.y = 0.0
	var dist := to_goal.length()
	if entry.state == &"wait":
		entry.wait = float(entry.wait) + delta
		entry.cross_elapsed = 0.0
		w.walk_direction(delta, Vector3.ZERO, 1.35)
		if float(entry.wait) >= WAIT_CURB_SECONDS and _crosswalk_safe(entry.center, focus):
			entry.state = &"cross"
			entry.wait = 0.0
			entry.cross_elapsed = 0.0
		return
	entry.cross_elapsed = float(entry.cross_elapsed) + delta
	if dist < 0.75 or float(entry.cross_elapsed) >= MAX_CROSS_SECONDS:
		entry.target = 1 - int(entry.target)
		entry.state = &"wait"
		entry.wait = 0.0
		entry.cross_elapsed = 0.0
		if dist < 0.75:
			entry.crossings = int(entry.crossings) + 1
		w.walk_direction(delta, Vector3.ZERO, 1.35)
		return
	var blocked_by_player := w.global_position.distance_squared_to(focus) < 3.24
	var step_dir := Vector3.ZERO if blocked_by_player else to_goal.normalized()
	w.walk_direction(delta, step_dir, 1.48)


func _crosswalk_safe(center: Vector3, focus: Vector3) -> bool:
	var cross_2d := Vector2(center.x, center.z)
	if Vector2(focus.x, focus.z).distance_to(cross_2d) < 7.5:
		return false
	if traffic_ref != null and traffic_ref.has_method(&"is_crossing_clear"):
		return bool(traffic_ref.is_crossing_clear(center, 12.0))
	return true
