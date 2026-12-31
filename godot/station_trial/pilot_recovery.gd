extends RefCounted
## Validated safe-position history and recovery rules for The Pilot.
##
## Free Drive owns movement and streaming. This helper validates positions
## against real collision, keeps a short history for the vehicle and for the
## player, and decides whether a restore is safe. It never changes campaign,
## mission or inventory state.
##
## Log entries distinguish:
## - event "recovery": an actual recovery action (manual, stuck, overturned,
##   inaccessible or a fall) with outcome and restored position.
## - event "geometry_defect": missing or broken collision or clearance at a
##   specific location, so broken roads can be found and repaired.

const MAX_HISTORY := 24
const MIN_HISTORY_SPACING_M := 1.5
const VOID_Y := -25.0
const OVERTURNED_UP_DOT := 0.55
const SLOPE_LIMIT_DEGREES := 42.0
const SUPPORT_MASK_DEFAULT := 1 | 2 | 16 | 8
const OBSTACLE_MASK_DEFAULT := 1 | 32
const SEAM_PROBES := [Vector3(0.004, 0, 0), Vector3(-0.004, 0, 0),
	Vector3(0, 0, 0.004), Vector3(0, 0, -0.004)]
const VEHICLE_WHEEL_ALONG := [-1.35, 1.35]
const VEHICLE_WHEEL_SIDE := [-0.72, 0.72]
const VEHICLE_GROUND_TOLERANCE := 0.55
const VEHICLE_AXLE_TOLERANCE := 0.85
const VEHICLE_LIFT := 0.25
const VEHICLE_WIDTH := 1.8
const VEHICLE_HEIGHT := 1.6
const VEHICLE_LENGTH := 4.0
## Legacy XZ-circle radii for traffic APIs that expose no vehicle list. Free
## Drive uses oriented, height-aware footprints and keeps these as fallback.
const VEHICLE_TRAFFIC_RADIUS := 4.6
const PLAYER_RADIUS := 0.32
const PLAYER_HEIGHT := 1.75
const PLAYER_LIFT := 0.12
const PLAYER_GROUND_TOLERANCE := 0.45
const PLAYER_TRAFFIC_RADIUS := 2.6

const REASON_MANUAL := "manual"
const REASON_STUCK := "stuck"
const REASON_OVERTURNED := "overturned"
const REASON_FELL_THROUGH := "fell_through_terrain"
const REASON_INACCESSIBLE := "inaccessible"
const REASON_INVALID_POSITION := "invalid_position"
const REASON_UNAVAILABLE_COLLISION := "unavailable_collision"
const REASON_UNSUPPORTED_SLOPE := "unsupported_slope"
const REASON_WHEEL_UNSUPPORTED := "wheel_unsupported"
const REASON_OBSTRUCTED := "obstructed"
const REASON_TRAFFIC := "traffic"
const REASON_NO_SAFE_POSITION := "no_safe_position"

const GEOMETRY_DEFECT_REASONS := [
	REASON_FELL_THROUGH, REASON_INVALID_POSITION, REASON_UNAVAILABLE_COLLISION,
	REASON_UNSUPPORTED_SLOPE, REASON_WHEEL_UNSUPPORTED, REASON_OBSTRUCTED,
]

var support_mask := SUPPORT_MASK_DEFAULT
var obstacle_mask := OBSTACLE_MASK_DEFAULT
var void_y := VOID_Y
## Optional Callable(at: Vector3, yaw: float, mode: String) -> bool. True means
## traffic occupies the pose footprint around `at`.
var traffic_query: Callable
var log_path := "user://pilot_recovery.jsonl"
var logging_enabled := true
var vehicle_history: Array[Dictionary] = []
var player_history: Array[Dictionary] = []
var events: Array[Dictionary] = []
var recoveries := 0
var failed_recoveries := 0
var geometry_defects := 0
var _vehicle_shape: BoxShape3D
var _player_shape: CapsuleShape3D


func _init() -> void:
	_vehicle_shape = BoxShape3D.new()
	_vehicle_shape.size = Vector3(VEHICLE_WIDTH, VEHICLE_HEIGHT, VEHICLE_LENGTH)
	_player_shape = CapsuleShape3D.new()
	_player_shape.radius = PLAYER_RADIUS
	_player_shape.height = PLAYER_HEIGHT


func configure(options: Dictionary) -> void:
	if options.has("support_mask"):
		support_mask = int(options.support_mask)
	if options.has("obstacle_mask"):
		obstacle_mask = int(options.obstacle_mask)
	if options.has("void_y"):
		void_y = float(options.void_y)
	if options.has("traffic_query"):
		traffic_query = options.traffic_query
	if options.has("log_path"):
		log_path = String(options.log_path)
	if options.has("logging_enabled"):
		logging_enabled = bool(options.logging_enabled)


func clear_history() -> void:
	vehicle_history.clear()
	player_history.clear()


func clear_events() -> void:
	events.clear()
	recoveries = 0
	failed_recoveries = 0
	geometry_defects = 0


func history_for(mode: String) -> Array[Dictionary]:
	return player_history if mode == "player" else vehicle_history


static func is_geometry_defect_reason(reason: String) -> bool:
	return reason in GEOMETRY_DEFECT_REASONS


## Returns true only when a new safe entry is appended to the history.
func record_vehicle(space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array = []) -> bool:
	return _record("vehicle", space, at, yaw, exclude)


## Returns true only when a new safe entry is appended to the history.
func record_player(space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array = []) -> bool:
	return _record("player", space, at, yaw, exclude)


func _record(mode: String, space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array) -> bool:
	var check := validate(mode, space, at, yaw, exclude)
	if not bool(check.get("ok", false)):
		return false
	var snapped: Vector3 = check.snapped
	var history := history_for(mode)
	if not history.is_empty():
		var previous: Vector3 = history[history.size() - 1].position
		if Vector2(previous.x - snapped.x, previous.z - snapped.z).length() < MIN_HISTORY_SPACING_M \
				and absf(previous.y - snapped.y) < 1.0:
			return false
	history.append({"position": snapped, "yaw": wrapf(yaw, -PI, PI), "frame": Engine.get_physics_frames()})
	while history.size() > MAX_HISTORY:
		history.pop_front()
	return true


func validate(mode: String, space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array = []) -> Dictionary:
	if space == null:
		return {"ok": false, "reason": REASON_UNAVAILABLE_COLLISION}
	if mode == "player":
		return validate_player(space, at, yaw, exclude)
	return validate_vehicle(space, at, yaw, exclude)


func validate_vehicle(space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array = []) -> Dictionary:
	if not at.is_finite() or not is_finite(yaw):
		return {"ok": false, "reason": REASON_INVALID_POSITION}
	if at.y < void_y:
		return {"ok": false, "reason": REASON_FELL_THROUGH}
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(-forward.z, 0.0, forward.x)
	var min_ground := INF
	var max_ground := -INF
	var sum_ground := 0.0
	var wheels := 0
	var support_ok := true
	var ground_rids := {}
	var minimum_normal := cos(deg_to_rad(SLOPE_LIMIT_DEGREES))
	for along: float in VEHICLE_WHEEL_ALONG:
		for side: float in VEHICLE_WHEEL_SIDE:
			var wheel := at + forward * along + right * side
			var hit := _ground_hit(space, wheel, at.y + 1.3, at.y - 1.6)
			if hit.is_empty():
				# Collision below the pose means the pose floats; nothing below
				# means the chunk is unloaded or the road collision is missing.
				if not _ground_hit(space, wheel, at.y + 1.3, at.y - 40.0).is_empty():
					return {"ok": false, "reason": REASON_INVALID_POSITION}
				return {"ok": false, "reason": REASON_UNAVAILABLE_COLLISION}
			if not _is_support_surface(hit):
				support_ok = false
			if float(hit.normal.y) < minimum_normal:
				return {"ok": false, "reason": REASON_UNSUPPORTED_SLOPE}
			var ground := float(hit.position.y)
			if absf(ground - at.y) > VEHICLE_GROUND_TOLERANCE:
				return {"ok": false, "reason": REASON_WHEEL_UNSUPPORTED}
			min_ground = minf(min_ground, ground)
			max_ground = maxf(max_ground, ground)
			sum_ground += ground
			wheels += 1
			ground_rids[hit.rid] = true
	if max_ground - min_ground > VEHICLE_AXLE_TOLERANCE:
		return {"ok": false, "reason": REASON_WHEEL_UNSUPPORTED}
	if not support_ok:
		# A roof, dock or other building body is never wheel support.
		return {"ok": false, "reason": REASON_OBSTRUCTED}
	var ground_y := sum_ground / float(wheels)
	if _traffic_blocked(Vector3(at.x, ground_y, at.z), yaw, "vehicle"):
		return {"ok": false, "reason": REASON_TRAFFIC}
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _vehicle_shape
	query.collision_mask = obstacle_mask
	query.exclude = exclude
	query.margin = 0.02
	query.transform = Transform3D(Basis(Vector3.UP, yaw),
		Vector3(at.x, ground_y + VEHICLE_LIFT + VEHICLE_HEIGHT * 0.5, at.z))
	for hit: Dictionary in space.intersect_shape(query, 8):
		# Sloped terrain under the wheels can touch the clearance box. It is
		# support, not an obstruction; any other collider blocks the pose.
		if ground_rids.has(hit.get("rid")):
			continue
		return {"ok": false, "reason": REASON_OBSTRUCTED}
	return {"ok": true, "reason": "", "ground_y": ground_y,
		"snapped": Vector3(at.x, ground_y + 0.04, at.z)}


func validate_player(space: PhysicsDirectSpaceState3D, at: Vector3, yaw: float, exclude: Array = []) -> Dictionary:
	if not at.is_finite() or not is_finite(yaw):
		return {"ok": false, "reason": REASON_INVALID_POSITION}
	if at.y < void_y:
		return {"ok": false, "reason": REASON_FELL_THROUGH}
	var hit := _ground_hit(space, at, at.y + 1.0, at.y - 1.2)
	if hit.is_empty():
		# Collision far below the feet means a floating pose; no collision at
		# all means an unloaded chunk or missing ground collision.
		if not _ground_hit(space, at, at.y - 1.2, at.y - 40.0).is_empty():
			return {"ok": false, "reason": REASON_INVALID_POSITION}
		return {"ok": false, "reason": REASON_UNAVAILABLE_COLLISION}
	if float(hit.normal.y) < cos(deg_to_rad(SLOPE_LIMIT_DEGREES)):
		return {"ok": false, "reason": REASON_UNSUPPORTED_SLOPE}
	var ground_y := float(hit.position.y)
	if absf(ground_y - at.y) > PLAYER_GROUND_TOLERANCE:
		return {"ok": false, "reason": REASON_INVALID_POSITION}
	if _traffic_blocked(Vector3(at.x, ground_y, at.z), yaw, "player"):
		return {"ok": false, "reason": REASON_TRAFFIC}
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _player_shape
	query.collision_mask = obstacle_mask
	query.exclude = exclude
	query.margin = 0.02
	query.transform = Transform3D(Basis.IDENTITY,
		Vector3(at.x, ground_y + PLAYER_LIFT + PLAYER_HEIGHT * 0.5, at.z))
	if not space.intersect_shape(query, 1).is_empty():
		return {"ok": false, "reason": REASON_OBSTRUCTED}
	return {"ok": true, "reason": "", "ground_y": ground_y,
		"snapped": Vector3(at.x, ground_y + 0.025, at.z)}


## Layer 1 also carries building collision. Only dedicated road/sidewalk
## layers or named terrain bodies may supply wheel support and be exempt from
## the vehicle clearance box.
func _is_support_surface(hit: Dictionary) -> bool:
	var collider: Variant = hit.get("collider")
	if not collider is CollisionObject3D:
		return false
	var body := collider as CollisionObject3D
	var layer := body.collision_layer
	if layer & (2 | 8) != 0 or layer == 16:
		return true
	if layer & 1 == 0:
		return false
	var node := body as Node
	if String(node.name) == "TerrainCollision":
		return true
	var current: Node = node
	while current != null:
		var current_name := String(current.name)
		if current_name.begins_with("terrain_") or current_name.begins_with("ModeledSiteTerrain"):
			return true
		current = current.get_parent()
	return false


func _ground_hit(space: PhysicsDirectSpaceState3D, at: Vector3, top_y: float, bottom_y: float) -> Dictionary:
	for offset: Vector3 in [Vector3.ZERO] + SEAM_PROBES:
		var from := Vector3(at.x, top_y, at.z) + offset
		var to := Vector3(at.x, bottom_y, at.z) + offset
		var query := PhysicsRayQueryParameters3D.create(from, to, support_mask)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			return hit
	return {}


func _traffic_blocked(at: Vector3, yaw: float, mode: String) -> bool:
	if not traffic_query.is_valid():
		return false
	return bool(traffic_query.call(at, yaw, mode))


## Restores the newest validated entry for `mode`. Before each validation the
## collision-first stream load runs (when the streamer offers it) and two
## physics frames pass. Failed, unloaded or blocked candidates are skipped.
## Returns {ok, position, yaw, failure, attempts, mode, reason, entry}.
func restore(tree: SceneTree, space_provider: Callable, stream: Object, mode: String, reason: String,
		from_position: Vector3, from_yaw: float, exclude: Array = []) -> Dictionary:
	if is_geometry_defect_reason(reason):
		_log_defect(mode, reason, from_position, "current_position")
	var history := history_for(mode)
	var attempts := 0
	var failure := REASON_NO_SAFE_POSITION
	var chosen: Dictionary = {}
	for index in range(history.size() - 1, -1, -1):
		var candidate: Dictionary = history[index]
		var candidate_position: Vector3 = candidate.get("position", Vector3.INF)
		var candidate_yaw := float(candidate.get("yaw", from_yaw))
		if not candidate_position.is_finite() or not is_finite(candidate_yaw):
			failure = REASON_INVALID_POSITION
			_log_defect(mode, failure, candidate_position, "restore_candidate")
			continue
		attempts += 1
		if stream != null:
			if stream.has_method("load_now_critical"):
				stream.call("load_now_critical", candidate_position)
			elif stream.has_method("load_now"):
				stream.call("load_now", candidate_position)
		if tree != null:
			await tree.physics_frame
			await tree.physics_frame
		var space: PhysicsDirectSpaceState3D = null
		if space_provider.is_valid():
			space = space_provider.call()
		var check := validate(mode, space, candidate_position, candidate_yaw, exclude)
		if bool(check.get("ok", false)):
			chosen = candidate.duplicate(true)
			break
		failure = String(check.get("reason", REASON_UNAVAILABLE_COLLISION))
		if is_geometry_defect_reason(failure):
			_log_defect(mode, failure, candidate_position, "restore_candidate")
	var ok := not chosen.is_empty()
	var entry := {
		"event": "recovery",
		"mode": mode,
		"reason": reason,
		"location": _json_position(from_position),
		"outcome": "restored" if ok else "failed",
		"attempts": attempts,
		"frame": Engine.get_physics_frames(),
		"time_ms": Time.get_ticks_msec(),
	}
	if ok:
		entry["restored_to"] = _json_position(chosen.position)
		recoveries += 1
	else:
		entry["failed_reason"] = failure
		entry["restored_to"] = []
		failed_recoveries += 1
	_log(entry)
	var result := {
		"ok": ok, "mode": mode, "reason": reason, "failure": "" if ok else failure,
		"attempts": attempts, "position": Vector3.INF, "yaw": from_yaw, "entry": {},
	}
	if ok:
		result.position = chosen.position
		result.yaw = float(chosen.get("yaw", from_yaw))
		result.entry = chosen
	return result


func _log_defect(mode: String, defect_reason: String, location: Vector3, context: String) -> void:
	geometry_defects += 1
	_log({
		"event": "geometry_defect",
		"reason": defect_reason,
		"mode": mode,
		"location": _json_position(location),
		"context": context,
		"frame": Engine.get_physics_frames(),
		"time_ms": Time.get_ticks_msec(),
	})


func _log(entry: Dictionary) -> void:
	events.append(entry)
	if not logging_enabled:
		return
	var line := JSON.stringify(entry)
	print("[pilot_recovery] ", line)
	if log_path.is_empty():
		return
	var file := FileAccess.open(log_path, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(log_path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(line)
	file.close()


static func _json_position(at: Vector3) -> Array:
	if not at.is_finite():
		return [str(at.x), str(at.y), str(at.z)]
	return [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)]
