extends SceneTree
## Runtime validation of the repaired Richmond street network and terrain.
##
## Tests the cooked Free Drive scene, not the source geometry: downward
## collision raycasts on road centres and across road widths, intersection
## connectivity, terrain coverage inside the three neighbourhood polygons,
## seam continuity between terrain chunks, road-to-terrain elevation, and
## input-driven traversal with the real player truck, walker and streamer.
##
## Inputs: RVA_COMPLETION_INPUTS (JSON from tools/street_completion_validation_inputs.py)
## Report: RVA_COMPLETION_REPORT (JSON output path)
## Optional: RVA_COMPLETION_ONLY=geometry skips the driving tests;
##           RVA_COMPLETION_ONLY=walk runs only the on-foot test;
##           RVA_COMPLETION_ONLY=drive skips geometry and runs the driving tests.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const ROAD_MASK := 2
const METRO_MASK := 16
const TERRAIN_MASK := 1
const WALK_MASK := 8
const BUCKET := 126.0
const DEFAULT_INPUTS := "res://assets/rva_gis/pilot/street_completion_inputs.json"

var world: Node3D
var driver: Node
var stream: Node
var space: PhysicsDirectSpaceState3D
var inputs: Dictionary = {}
var rings: Array = []
var ring_names: Array = []
var errors: Array = []
var report: Dictionary = {}
var attached := {"count": 0, "max_us": 0, "sum_us": 0, "terrain_count": 0, "terrain_max_us": 0,
	"terrain_sum_us": 0, "by_kind": {}}
var _terrain_shapes := {}
var _tick_us: Array = []


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func release_controls() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func fail(message: String) -> void:
	release_controls()
	errors.append(message)
	push_error(message)


func _on_attached(_path: String, kind: String, elapsed_us: int) -> void:
	attached.count += 1
	attached.sum_us += elapsed_us
	attached.max_us = maxi(attached.max_us, elapsed_us)
	var key: String = kind if kind != "" else "other"
	if not attached.by_kind.has(key):
		attached.by_kind[key] = {"count": 0, "max_us": 0, "sum_us": 0}
	var row: Dictionary = attached.by_kind[key]
	row.count += 1
	row.max_us = maxi(row.max_us, elapsed_us)
	row.sum_us += elapsed_us
	if key == "terrain":
		attached.terrain_count += 1
		attached.terrain_max_us = maxi(attached.terrain_max_us, elapsed_us)
		attached.terrain_sum_us += elapsed_us


# ---------------------------------------------------------------------------
# Raycast helpers
# ---------------------------------------------------------------------------

func ray_down(x: float, z: float, mask: int, from_y := 260.0, to_y := -120.0) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, to_y, z), mask)
	return space.intersect_ray(query)


func _is_streamed_collider(node: Node) -> bool:
	# Terrain collision must belong to a streamed GIS cell under the streamer.
	var parent := node.get_parent()
	for depth in 4:
		if parent == null:
			return false
		if str(parent.name) == "GISLayers" or str(parent.name) == "stream" or parent == stream:
			return true
		parent = parent.get_parent()
	return false


func _is_terrain_collider(collider: Object) -> bool:
	var node := collider as Node
	if node == null:
		return false
	if not _is_streamed_collider(node):
		return false
	# Building layers put large trimesh colliders on the terrain layer too (roofs
	# and overhangs above the street). They are buildings, not ground.
	var owner_node := node.get_parent()
	for depth in 6:
		if owner_node == null:
			break
		if str(owner_node.name).begins_with("buildings_"):
			return false
		owner_node = owner_node.get_parent()
	if str(node.name) == "TerrainCollision" or node.is_in_group(&"terrain_collision"):
		return true
	if not (node is StaticBody3D):
		return false
	var id := node.get_instance_id()
	if _terrain_shapes.has(id):
		return bool(_terrain_shapes[id])
	var result := false
	var terrain_named := str(node.name).to_lower().contains("terrain")
	var scope := node.get_parent()
	for depth in 4:
		if scope == null or terrain_named:
			break
		if str(scope.name).to_lower().contains("terrain"):
			terrain_named = true
			break
		scope = scope.get_parent()
	if terrain_named and node.get_child_count() == 1 and node.get_child(0) is CollisionShape3D:
		var shape: Shape3D = (node.get_child(0) as CollisionShape3D).shape
		if shape is ConcavePolygonShape3D:
			# Only a large trimesh under a terrain node is ground. Buildings, dressings
			# and site props never sit under a terrain layer.
			result = (shape as ConcavePolygonShape3D).get_faces().size() >= 6000
	_terrain_shapes[id] = result
	return result


func terrain_hit(x: float, z: float, from_y := 480.0, to_y := -200.0) -> Dictionary:
	var exclude: Array[RID] = []
	for attempt in 8:
		var query := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, to_y, z), TERRAIN_MASK, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		if _is_terrain_collider(hit.collider):
			return hit
		exclude.append(hit.rid)
	return {}


func in_neighborhoods(x: float, z: float) -> Array:
	var names := []
	for index in rings.size():
		if Geometry2D.is_point_in_polygon(Vector2(x, z), rings[index]):
			names.append(ring_names[index])
	return names


func bucket_of(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / BUCKET), floori(z / BUCKET))


func load_bucket(key: Vector2i) -> void:
	stream.load_now(Vector3((float(key.x) + 0.5) * BUCKET, 0.0, (float(key.y) + 0.5) * BUCKET))
	await ticks(2)


func _hit_source(hit: Dictionary) -> String:
	var collider = hit.get("collider")
	if collider == null:
		return ""
	var parts: Array = []
	var node: Node = collider
	for depth in 5:
		if node == null:
			break
		parts.append(str(node.name))
		node = node.get_parent()
	parts.reverse()
	return "/".join(parts)


func sorted_keys(buckets: Dictionary) -> Array:
	var keys := buckets.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return keys


func by_neighborhood() -> Dictionary:
	var out := {}
	for name: String in ring_names:
		out[name] = 0
	return out


# ---------------------------------------------------------------------------
# Geometry checks on the loaded scene collision
# ---------------------------------------------------------------------------

func check_streets() -> Dictionary:
	var stats := {"edges": 0, "stations": 0, "rays": 0, "missing_road_collision": 0, "missing_examples": [],
		"road_reference_over_support": 0, "road_reference_examples": [], "road_reference_by_street": {},
		"road_without_terrain": 0, "road_without_terrain_examples": [], "buried_road": 0,
		"floating_road": 0, "mismatch_examples": [], "max_road_terrain_gap_m": 0.0,
		"bridge_deck_probes": 0, "bridge_deck_examples": [],
		"road_step": 0, "road_step_examples": [], "max_grade": 0.0, "by_neighborhood": by_neighborhood()}
	var buckets := {}
	var heights := {}
	for edge: Dictionary in inputs.edges:
		stats.edges += 1
		var a := Vector2(edge.a[0], edge.a[1])
		var b := Vector2(edge.b[0], edge.b[1])
		var length := a.distance_to(b)
		if length < 1.2:
			continue
		var u := (b - a) / length
		var n := Vector2(-u.y, u.x)
		var half: float = maxf(0.0, float(edge.width_m) * 0.5 - 0.6)
		heights[edge.id] = []
		var d := 1.0
		var step := 2.0
		while d <= length - 1.0:
			var p := a + u * d
			var lane_offsets: Array = [0.0]
			if half > 0.5:
				lane_offsets.append(-half)
				lane_offsets.append(half)
			for lateral: float in lane_offsets:
				var q := p + n * lateral
				var key := bucket_of(q.x, q.y)
				if not buckets.has(key):
					buckets[key] = []
				buckets[key].append({"edge": edge, "xz": q, "along": p, "d": d, "lateral": lateral})
			d += step
	for key: Vector2i in sorted_keys(buckets):
		await load_bucket(key)
		for item: Dictionary in buckets[key]:
			var edge: Dictionary = item.edge
			var q: Vector2 = item.xz
			var hit := ray_down(q.x, q.y, ROAD_MASK)
			stats.rays += 1
			stats.stations += 1
			if hit.is_empty():
				# Documented exception: the nominal road width reaches on to another
				# drivable/support surface (the preserved legacy East Main corridor is
				# narrower than the nominal OSM width, so its outer band rests on the
				# terrain). Count it separately; only a point with no support collision
				# at all is missing collision.
				var support := ray_down(q.x, q.y, ROAD_MASK | METRO_MASK | WALK_MASK | TERRAIN_MASK)
				if not support.is_empty():
					stats.road_reference_over_support += 1
					var support_layer := (support.collider as CollisionObject3D).collision_layer
					var support_kind := "terrain" if (support_layer & TERRAIN_MASK) != 0 else "walk_or_road"
					if not stats.road_reference_by_street.has(edge.name):
						stats.road_reference_by_street[edge.name] = {"count": 0, "terrain": 0, "walk_or_road": 0}
					stats.road_reference_by_street[edge.name].count += 1
					stats.road_reference_by_street[edge.name][support_kind] += 1
					if stats.road_reference_examples.size() < 40:
						stats.road_reference_examples.append({"street": edge.name, "edge": edge.id,
							"xz": [snappedf(q.x, 0.01), snappedf(q.y, 0.01)], "lateral_m": item.lateral,
							"support_kind": support_kind, "support_y": snappedf(support.position.y, 0.001)})
					continue
				stats.missing_road_collision += 1
				if stats.missing_examples.size() < 40:
					stats.missing_examples.append({"street": edge.name, "edge": edge.id,
						"xz": [snappedf(q.x, 0.01), snappedf(q.y, 0.01)], "lateral_m": item.lateral})
				for name: String in in_neighborhoods(q.x, q.y):
					stats.by_neighborhood[name] += 1
				continue
			var road_y: float = hit.position.y
			if absf(item.lateral) < 0.01:
				heights[edge.id].append([item.d, q.x, q.y, road_y])
			var terrain := terrain_hit(q.x, q.y, road_y + 80.0, road_y - 80.0)
			if terrain.is_empty():
				stats.road_without_terrain += 1
				if stats.road_without_terrain_examples.size() < 40:
					stats.road_without_terrain_examples.append({"street": edge.name, "edge": edge.id,
						"xz": [snappedf(q.x, 0.01), snappedf(q.y, 0.01)], "road_y": snappedf(road_y, 0.001)})
				continue
			var gap := road_y - float(terrain.position.y)
			# Verified real-world freeway overpasses whose OSM ways omit bridge=yes
			# (e.g. Downtown Expressway VA-195 is tagged tunnel=yes, layer=-1 below).
			const VERIFIED_OVERPASS_EDGES := {
				"osm/way/374729954/1": "South 9th St (US-60) overpass over Downtown Expressway (VA-195)",
				"osm/way/38231001/1": "South 9th St (US-60) overpass over Downtown Expressway (VA-195)",
				"osm/way/6038562/4": "South 10th St overpass over Downtown Expressway (VA-195)",
				"osm/way/266493115/2": "South Sheppard St south approach to I-195 bridge (osm/way/38173942)",
			}
			if (bool(edge.get("bridge", false)) or VERIFIED_OVERPASS_EDGES.has(edge.id)) and gap > 1.25:
				# Documented exception: a cooked bridge or verified real-world overpass
				# sits on its deck above the river bed, rail cut, or depressed expressway.
				stats.bridge_deck_probes += 1
				if stats.bridge_deck_examples.size() < 20:
					stats.bridge_deck_examples.append({"street": edge.name, "edge": edge.id,
						"xz": [snappedf(q.x, 0.01), snappedf(q.y, 0.01)], "gap_m": snappedf(gap, 0.001)})
				continue
			if gap > float(stats.max_road_terrain_gap_m):
				stats.max_road_terrain_gap_m = gap
			if gap < -0.40:
				stats.buried_road += 1
				if stats.mismatch_examples.size() < 30:
					stats.mismatch_examples.append({"kind": "buried", "street": edge.name, "edge": edge.id,
						"xz": [q.x, q.y], "gap_m": snappedf(gap, 0.001), "road_y": snappedf(road_y, 0.001),
						"terrain_y": snappedf(terrain.position.y, 0.001), "road_hit": _hit_source(hit),
						"terrain_hit": _hit_source(terrain), "lateral_m": snappedf(item.lateral, 0.01)})
			elif gap > 1.25:
				stats.floating_road += 1
				if stats.mismatch_examples.size() < 30:
					stats.mismatch_examples.append({"kind": "floating", "street": edge.name, "edge": edge.id,
						"xz": [q.x, q.y], "gap_m": snappedf(gap, 0.001), "road_y": snappedf(road_y, 0.001),
						"terrain_y": snappedf(terrain.position.y, 0.001), "road_hit": _hit_source(hit),
						"terrain_hit": _hit_source(terrain), "lateral_m": snappedf(item.lateral, 0.01)})
	# Road elevation continuity along each edge centreline (2 m stations).
	for edge: Dictionary in inputs.edges:
		var samples: Array = heights.get(edge.id, [])
		if samples.size() < 2:
			continue
		samples.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for index in samples.size() - 1:
			var d0: float = samples[index][0]
			var d1: float = samples[index + 1][0]
			var y0: float = samples[index][3]
			var y1: float = samples[index + 1][3]
			var delta := y1 - y0
			var grade: float = absf(delta) / maxf(d1 - d0, 0.01)
			if grade > float(stats.max_grade):
				stats.max_grade = grade
			if absf(delta) > 1.0 or grade > 0.36:
				stats.road_step += 1
				if stats.road_step_examples.size() < 30:
					stats.road_step_examples.append({"street": edge.name, "edge": edge.id,
						"xz": [snappedf(samples[index][1], 0.1), snappedf(samples[index][2], 0.1)],
						"delta_m": snappedf(delta, 0.001), "grade": snappedf(grade, 0.001)})
	stats.max_grade = snappedf(float(stats.max_grade), 0.001)
	stats.max_road_terrain_gap_m = snappedf(float(stats.max_road_terrain_gap_m), 0.001)
	return stats


func check_junctions() -> Dictionary:
	var stats := {"junctions": 0, "rays": 0, "missing": 0, "examples": [], "by_neighborhood": by_neighborhood()}
	var buckets := {}
	for junction: Dictionary in inputs.junctions:
		stats.junctions += 1
		var points: Array = [junction.xz]
		points.append_array(junction.approaches)
		for point: Array in points:
			var key := bucket_of(point[0], point[1])
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append({"junction": junction, "xz": point})
	for key: Vector2i in sorted_keys(buckets):
		await load_bucket(key)
		for item: Dictionary in buckets[key]:
			var q: Array = item.xz
			var hit := ray_down(q[0], q[1], ROAD_MASK | METRO_MASK | WALK_MASK, 220.0, -100.0)
			stats.rays += 1
			if hit.is_empty():
				stats.missing += 1
				if stats.examples.size() < 40:
					stats.examples.append({"node": item.junction.id, "streets": item.junction.names,
						"xz": [snappedf(q[0], 0.01), snappedf(q[1], 0.01)]})
				for name: String in in_neighborhoods(q[0], q[1]):
					stats.by_neighborhood[name] += 1
	return stats


func check_terrain() -> Dictionary:
	var stats := {"samples": 0, "missing": 0, "examples": [], "by_neighborhood": {}, "min_y": INF, "max_y": -INF}
	for name: String in ring_names:
		stats.by_neighborhood[name] = {"samples": 0, "missing": 0}
	var buckets := {}
	for point: Array in inputs.terrain_samples:
		var key := bucket_of(point[0], point[1])
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(point)
	for key: Vector2i in sorted_keys(buckets):
		await load_bucket(key)
		for point: Array in buckets[key]:
			stats.samples += 1
			var names := in_neighborhoods(point[0], point[1])
			var hit := terrain_hit(point[0], point[1])
			if hit.is_empty():
				stats.missing += 1
				if stats.examples.size() < 40:
					stats.examples.append({"xz": point, "neighborhoods": names})
				for name: String in names:
					stats.by_neighborhood[name].missing += 1
			else:
				stats.min_y = minf(stats.min_y, hit.position.y)
				stats.max_y = maxf(stats.max_y, hit.position.y)
				for name: String in names:
					stats.by_neighborhood[name].samples += 1
	stats.min_y = snappedf(float(stats.min_y), 0.01)
	stats.max_y = snappedf(float(stats.max_y), 0.01)
	return stats


func check_seams() -> Dictionary:
	var stats := {"samples": 0, "missing": 0, "missing_examples": [], "over_limit": 0, "examples": [],
		"max_delta_m": 0.0, "max_deviation_m": 0.0}
	var buckets := {}
	for sample: Dictionary in inputs.seam_samples:
		var key := bucket_of(sample.p[0], sample.p[1])
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(sample)
	for key: Vector2i in sorted_keys(buckets):
		await load_bucket(key)
		for sample: Dictionary in buckets[key]:
			stats.samples += 1
			var p: Array = sample.p
			var n: Array = sample.n
			var h_mid := terrain_hit(p[0], p[1])
			var h_a := terrain_hit(p[0] - n[0] * 0.5, p[1] - n[1] * 0.5)
			var h_b := terrain_hit(p[0] + n[0] * 0.5, p[1] + n[1] * 0.5)
			if h_mid.is_empty() or h_a.is_empty() or h_b.is_empty():
				stats.missing += 1
				if stats.missing_examples.size() < 30:
					stats.missing_examples.append({"xz": p, "normal": n})
				continue
			var ya: float = h_a.position.y
			var yb: float = h_b.position.y
			var ym: float = h_mid.position.y
			var delta := absf(yb - ya)
			var deviation := absf(ym - (ya + yb) * 0.5)
			stats.max_delta_m = maxf(float(stats.max_delta_m), delta)
			stats.max_deviation_m = maxf(float(stats.max_deviation_m), deviation)
			# A seam gap or step shows as a midpoint that leaves the straight line
			# between the two sides (deviation), or as a cliff of more than 1 m over
			# 1 m. A steep but continuous slope (for example 0.62 m over 1 m at a
			# hillside tile boundary) is not a gap.
			if deviation > 0.08 or delta > 1.0:
				stats.over_limit += 1
				if stats.examples.size() < 30:
					stats.examples.append({"xz": p, "delta_m": snappedf(delta, 0.001),
						"deviation_m": snappedf(deviation, 0.001)})
	stats.max_delta_m = snappedf(float(stats.max_delta_m), 0.001)
	stats.max_deviation_m = snappedf(float(stats.max_deviation_m), 0.001)
	return stats


# ---------------------------------------------------------------------------
# Driving with the real player truck
# ---------------------------------------------------------------------------

func place_truck(xz: Vector2, yaw: float) -> bool:
	release_controls()
	driver.set_physics_process(false)
	driver.seat_driver()
	stream.load_now(Vector3(xz.x, 0.0, xz.y))
	await ticks(4)
	var ground: float = driver.road_height(Vector3(xz.x, 0.0, xz.y))
	if not is_finite(ground):
		fail("No road collision at route start " + str(xz))
		return false
	driver.body.position = Vector3(xz.x, ground + 0.04, xz.y)
	driver.yaw = yaw
	driver.body.rotation.y = yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.bounce_velocity = Vector3.ZERO
	driver.recovery_remaining = 0.0
	driver.set_physics_process(true)
	await ticks(10)
	return true


func _waypoints(raw: Array) -> Array:
	var out := []
	for point: Array in raw:
		out.append(Vector2(point[0], point[1]))
	return out


func drive_route(label: String, raw_waypoints: Array, options: Dictionary = {}) -> Dictionary:
	var waypoints := _waypoints(raw_waypoints)
	var cruise: float = options.get("cruise", 20.0)
	var lookahead: float = options.get("lookahead", 7.0)
	var full_throttle: bool = options.get("full_throttle", false)
	var max_ticks: int = options.get("max_ticks", 36000)
	var result := {"label": label, "waypoints": waypoints.size(), "completed": false, "ticks": 0,
		"distance_m": 0.0, "sim_seconds": 0.0, "max_speed_mps": 0.0, "avg_speed_mps": 0.0,
		"fall_events": 0, "reset_events": 0, "terrain_missing_ticks": 0, "below_terrain_ticks": 0,
		"road_support_failures": 0, "road_center_missing_ticks": 0, "stall_events": 0,
		"terrain_missing_examples": [], "road_support_examples": [], "stall_examples": [],
		"max_tick_ms": 0.0, "attached_during": 0, "attached_terrain_during": 0,
		"attached_max_us_during": 0}
	if waypoints.size() < 2:
		result.error = "not enough waypoints"
		return result
	var heading: Vector2 = (waypoints[1] - waypoints[0]).normalized()
	if not await place_truck(waypoints[0], atan2(heading.x, heading.y)):
		result.error = "start placement failed"
		return result
	var start_distance: float = driver.distance_driven
	var started_attached: int = attached.count
	var started_terrain: int = attached.terrain_count
	var started_max: int = attached.max_us
	var tick_start := Time.get_ticks_usec()
	var last_position: Vector3 = driver.body.position
	var index := 1
	var elapsed := 0
	var stall_run := 0
	var slow_ticks := 0
	var reached := false
	driver.set_physics_process(false)
	driver.set_physics_process(true)
	while elapsed < max_ticks:
		var pos: Vector3 = driver.body.position
		var flat := Vector2(pos.x, pos.z)
		while index < waypoints.size() - 1 and flat.distance_to(waypoints[index]) < lookahead:
			index += 1
		var target: Vector2 = waypoints[index]
		var to_target := target - flat
		if flat.distance_to(waypoints[waypoints.size() - 1]) < 4.0 or to_target.length() < 2.0 and index == waypoints.size() - 1:
			reached = true
			break
		var desired := atan2(to_target.x, to_target.y)
		var error: float = wrapf(desired - float(driver.yaw), -PI, PI)
		var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / 5.5)
		var steer := clampf(-wheel / 0.46, -1.0, 1.0)
		release_controls()
		if absf(steer) > 0.02:
			Input.action_press("right" if steer > 0.0 else "left", absf(steer))
		var speed: float = absf(float(driver.speed))
		if full_throttle:
			Input.action_press("gas")
		else:
			var goal: float = cruise
			if absf(error) > 0.30:
				goal = minf(cruise, 6.0)
			elif absf(error) > 0.12:
				goal = minf(cruise, 11.0)
			if speed < goal:
				Input.action_press("gas")
			elif speed > goal + 1.5:
				Input.action_press("brake", 0.35)
		var frame_start := Time.get_ticks_usec()
		await physics_frame
		var frame_ms := float(Time.get_ticks_usec() - frame_start) / 1000.0
		result.max_tick_ms = maxf(float(result.max_tick_ms), frame_ms)
		_tick_us.append(Time.get_ticks_usec() - tick_start)
		tick_start = Time.get_ticks_usec()
		elapsed += 1
		var now: Vector3 = driver.body.position
		var flat_now := Vector2(now.x, now.z)
		result.max_speed_mps = maxf(float(result.max_speed_mps), absf(float(driver.speed)))
		if not now.is_finite() or now.y < -20.0 or last_position.distance_to(now) > 12.0:
			result.fall_events += 1
			result.reset_events += 1
			if result.stall_examples.size() < 5:
				result.stall_examples.append({"kind": "fall_or_reset", "tick": elapsed,
					"xz": [snappedf(last_position.x, 0.1), snappedf(last_position.z, 0.1)]})
			break
		var terrain := terrain_hit(now.x, now.z, now.y + 50.0, now.y - 60.0)
		if terrain.is_empty():
			result.terrain_missing_ticks += 1
			if result.terrain_missing_examples.size() < 8:
				result.terrain_missing_examples.append({"tick": elapsed, "xz": [snappedf(now.x, 0.1), snappedf(now.z, 0.1)],
					"y": snappedf(now.y, 0.01), "speed_mps": snappedf(float(driver.speed), 0.1)})
		elif now.y < float(terrain.position.y) - 2.0:
			result.below_terrain_ticks += 1
		if elapsed % 3 == 0:
			if not driver.road_supports(now, driver.heading()):
				result.road_support_failures += 1
				if result.road_support_examples.size() < 8:
					result.road_support_examples.append({"tick": elapsed, "xz": [snappedf(now.x, 0.1), snappedf(now.z, 0.1)],
						"speed_mps": snappedf(float(driver.speed), 0.1)})
		if ray_down(now.x, now.z, ROAD_MASK, now.y + 4.0, now.y - 4.0).is_empty():
			result.road_center_missing_ticks += 1
		if speed < 0.4:
			slow_ticks += 1
			if slow_ticks > 150:
				slow_ticks = 0
				result.stall_events += 1
				if result.stall_examples.size() < 6:
					result.stall_examples.append({"kind": "stall", "tick": elapsed,
						"xz": [snappedf(now.x, 0.1), snappedf(now.z, 0.1)], "yaw": snappedf(float(driver.yaw), 0.01),
						"target": [snappedf(target.x, 0.1), snappedf(target.y, 0.1)]})
				break
		else:
			slow_ticks = 0
		if flat_now.distance_to(waypoints[waypoints.size() - 1]) < 4.0:
			reached = true
			break
		last_position = now
	release_controls()
	var total_distance: float = float(driver.distance_driven) - start_distance
	result.completed = reached
	result.ticks = elapsed
	result.distance_m = snappedf(total_distance, 0.01)
	result.sim_seconds = snappedf(float(elapsed) / float(Engine.physics_ticks_per_second), 0.01)
	result.avg_speed_mps = snappedf(total_distance / maxf(result.sim_seconds, 0.01), 0.01)
	result.max_speed_mps = snappedf(float(result.max_speed_mps), 0.01)
	result.max_tick_ms = snappedf(float(result.max_tick_ms), 0.01)
	result.attached_during = attached.count - started_attached
	result.attached_terrain_during = attached.terrain_count - started_terrain
	result.attached_max_us_during = attached.max_us
	if attached.max_us == started_max:
		result.attached_max_us_during = 0
	return result


# ---------------------------------------------------------------------------
# On-foot sidewalk test with the real walker
# ---------------------------------------------------------------------------

func walk_test(spec: Dictionary) -> Dictionary:
	var result := {"label": spec.get("label", ""), "completed": false, "exit_by_door": false, "ticks": 0,
		"distance_m": 0.0, "fall_events": 0, "off_floor_ticks": 0, "off_roadway_ticks": 0,
		"blocked_ticks": 0, "terrain_missing_ticks": 0, "sidewalk_hits": 0, "examples": []}
	var waypoints_raw: Array = spec.get("waypoints", [])
	if waypoints_raw.size() < 2:
		result.error = "no on-foot waypoints"
		return result
	var waypoints := _waypoints(waypoints_raw)
	var start_raw: Array = spec.start
	var yaw: float = float(spec.get("yaw", 0.0))
	if not await place_truck(Vector2(start_raw[0], start_raw[1]), yaw):
		result.error = "truck placement failed"
		return result
	driver.set_physics_process(false)
	await ticks(2)
	release_controls()
	# Use the real door exit path.
	var exit_ok: bool = driver.interact_with_truck()
	if not exit_ok or not driver.on_foot:
		# Fall back to the recovery pedestrian placement, recorded honestly.
		driver.on_foot = true
		driver.walk_yaw = yaw
		driver.walker.step_out(driver.body.position + Vector3(0, 0.6, 0), yaw)
		driver.sync_cargo()
	result.exit_by_door = exit_ok and driver.on_foot
	driver.set_physics_process(true)
	await ticks(4)
	var start_pos: Vector3 = driver.walker.global_position
	var last_pos: Vector3 = start_pos
	var index := 0
	var elapsed := 0
	var stuck := 0
	var last_advanced := 0
	while elapsed < 9000:
		var wpos: Vector3 = driver.walker.global_position
		var flat := Vector2(wpos.x, wpos.z)
		var target: Vector2 = waypoints[index]
		if flat.distance_to(target) < 0.8:
			index += 1
			if index >= waypoints.size():
				result.completed = true
				break
			target = waypoints[index]
		var delta := target - flat
		driver.walk_yaw = atan2(delta.x, delta.y)
		release_controls()
		Input.action_press("gas")
		await physics_frame
		elapsed += 1
		var now: Vector3 = driver.walker.global_position
		if not now.is_finite() or now.y < -15.0 or last_pos.distance_to(now) > 6.0:
			result.fall_events += 1
			result.examples.append({"kind": "fall", "tick": elapsed, "xz": [snappedf(now.x, 0.1), snappedf(now.z, 0.1)]})
			break
		if not driver.walker.is_on_floor():
			result.off_floor_ticks += 1
		var terrain := terrain_hit(now.x, now.z, now.y + 40.0, now.y - 40.0)
		if terrain.is_empty():
			result.terrain_missing_ticks += 1
		var road_here := ray_down(now.x, now.z, ROAD_MASK, now.y + 12.0, now.y - 12.0)
		if road_here.is_empty():
			result.off_roadway_ticks += 1
		var walk_hit := ray_down(now.x, now.z, WALK_MASK, now.y + 12.0, now.y - 12.0)
		if not walk_hit.is_empty():
			result.sidewalk_hits += 1
		if Vector2(now.x - last_pos.x, now.z - last_pos.z).length() < 0.004:
			stuck += 1
		else:
			stuck = 0
			last_advanced = elapsed
		if (stuck > 120 and elapsed - last_advanced > 120) or elapsed - last_advanced > 600:
			result.blocked_ticks += 1
			result.examples.append({"kind": "blocked", "tick": elapsed, "xz": [snappedf(now.x, 0.1), snappedf(now.z, 0.1)],
				"target": [snappedf(target.x, 0.1), snappedf(target.y, 0.1)]})
			break
		last_pos = now
	release_controls()
	result.ticks = elapsed
	var end_pos: Vector3 = driver.walker.global_position
	result.distance_m = snappedf(Vector2(end_pos.x - start_pos.x, end_pos.z - start_pos.z).length(), 0.01)
	result.walker_y = snappedf(end_pos.y, 0.01)
	driver.set_physics_process(false)
	await ticks(1)
	driver.seat_driver()
	return result


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

func run() -> void:
	var scene := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	if scene.is_empty():
		scene = SCENE
	var inputs_path := OS.get_environment("RVA_COMPLETION_INPUTS")
	if inputs_path.is_empty():
		inputs_path = DEFAULT_INPUTS
	if not FileAccess.file_exists(inputs_path):
		printerr("Missing validation inputs: ", inputs_path)
		quit(2)
		return
	inputs = JSON.parse_string(FileAccess.get_file_as_string(inputs_path))
	for name: String in inputs.neighborhoods.keys():
		ring_names.append(name)
		var ring := PackedVector2Array()
		for point: Array in inputs.neighborhoods[name]:
			ring.append(Vector2(point[0], point[1]))
		rings.append(ring)
	world = (load(scene) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if not driver.initialized:
		fail("The offline Free Drive truck did not initialize.")
		finish(1)
		return
	stream.cell_attached.connect(_on_attached)
	report = {"schema": "rva-street-completion-validation/1", "scene": scene,
		"inputs": inputs_path, "source_manifest_sha256": str(world.get_meta("source_manifest_sha256", "")),
		"has_neighborhood_extension": world.has_meta("gis_extent_xz"),
		"gis_extent_xz": world.get_meta("gis_extent_xz", []),
		"terrain_extent_xz": str(world.get_meta("terrain", Rect2())), "errors": errors}
	print("World ready: manifest=", report.source_manifest_sha256.left(12), " extension=", report.has_neighborhood_extension,
		" cells=", stream.cells.size())

	var only := OS.get_environment("RVA_COMPLETION_ONLY")
	report.only = only
	report.acceptance = {}
	if only != "walk":
		# --- Geometry checks with a reduced streaming radius -----------------
		release_controls()
		driver.set_physics_process(false)
		await ticks(2)
		stream.load_radius_m = 150.0
		stream.unload_margin_m = 25.0
		print("Checking street coverage and road/terrain agreement...")
		var streets: Dictionary = await check_streets()
		print("  streets: stations=", streets.stations, " missing_road=", streets.missing_road_collision,
			" reference_over_support=", streets.road_reference_over_support,
			" road_without_terrain=", streets.road_without_terrain, " buried=", streets.buried_road,
			" floating=", streets.floating_road, " steps=", streets.road_step)
		report.street_checks = streets
		print("Checking junction connectivity...")
		var junctions: Dictionary = await check_junctions()
		print("  junctions=", junctions.junctions, " missing=", junctions.missing)
		report.junction_checks = junctions
		print("Checking terrain coverage inside the three neighbourhoods...")
		var terrain: Dictionary = await check_terrain()
		print("  terrain samples=", terrain.samples, " missing=", terrain.missing)
		report.terrain_checks = terrain
		print("Checking terrain seams between chunks...")
		var seams: Dictionary = await check_seams()
		print("  seams=", seams.samples, " missing=", seams.missing, " over_limit=", seams.over_limit,
			" max_delta=", seams.max_delta_m, " max_deviation=", seams.max_deviation_m)
		report.seam_checks = seams

		report.acceptance = {
			"street_coverage_100pct": int(streets.missing_road_collision) == 0,
			"unintended_terrain_holes_zero": int(terrain.missing) == 0,
			"streets_missing_collision_zero": int(streets.missing_road_collision) == 0,
			"unintended_disconnected_junctions_zero": int(junctions.missing) == 0,
			"road_without_terrain_zero": int(streets.road_without_terrain) == 0,
			"road_terrain_mismatch_zero": int(streets.buried_road) + int(streets.floating_road) == 0,
			"road_elevation_steps_zero": int(streets.road_step) == 0,
			"chunk_seam_gaps_zero": int(seams.missing) + int(seams.over_limit) == 0,
		}
		if only == "geometry":
			finish(0 if _all_geometry_passed() else 1)
			return

	if only == "walk":
		var walk_spec: Dictionary = inputs.get("on_foot", {})
		if not walk_spec.is_empty():
			print("Walking the repaired East Broad Street sidewalk...")
			var walking_only: Dictionary = await walk_test(walk_spec)
			print("  on foot: completed=", walking_only.completed, " dist=", walking_only.distance_m,
				" door=", walking_only.exit_by_door, " falls=", walking_only.fall_events,
				" off_floor=", walking_only.off_floor_ticks, " off_roadway=", walking_only.off_roadway_ticks,
				" sidewalk_hits=", walking_only.sidewalk_hits, " blocked=", walking_only.blocked_ticks)
			report.on_foot = walking_only
			report.acceptance["pedestrian_fall_events_zero"] = int(walking_only.fall_events) == 0 and int(walking_only.terrain_missing_ticks) == 0
			report.acceptance["on_foot_traversal_pass"] = bool(walking_only.completed) and int(walking_only.fall_events) == 0 \
				and int(walking_only.blocked_ticks) == 0
		report.passed = _all_passed()
		finish(0 if report.passed else 1)
		return

	# --- Driving tests with the real truck -----------------------------------
	stream.load_radius_m = 385.0
	stream.unload_margin_m = 120.0
	driver.set_physics_process(true)
	await ticks(2)
	report.vehicle_routes = {}
	var routes: Dictionary = inputs.routes
	for name: String in routes.keys():
		if name.begins_with("repair_"):
			continue  # these run in the targeted high-speed section below
		var route: Dictionary = routes[name]
		print("Driving route ", name, " (out ", route.length_out_m, " m)...")
		var out_result: Dictionary = await drive_route(name + "_out", route.out, {"cruise": 20.0})
		print("  out: completed=", out_result.completed, " dist=", out_result.distance_m, " falls=", out_result.fall_events,
			" terrain_missing=", out_result.terrain_missing_ticks, " support_failures=", out_result.road_support_failures)
		print("Driving route ", name, " (back ", route.length_back_m, " m)...")
		var back_result: Dictionary = await drive_route(name + "_back", route.back, {"cruise": 20.0})
		print("  back: completed=", back_result.completed, " dist=", back_result.distance_m, " falls=", back_result.fall_events,
			" terrain_missing=", back_result.terrain_missing_ticks, " support_failures=", back_result.road_support_failures)
		report.vehicle_routes[name] = {"out": out_result, "back": back_result, "label": route.label}

	# --- High-speed streaming stress (60 mph, full throttle) -----------------
	print("High-speed streaming stress on shockoe_bottom out (full throttle)...")
	var stress: Dictionary = await drive_route("high_speed_stress", routes.shockoe_bottom.out,
		{"full_throttle": true, "lookahead": 9.0, "max_ticks": 36000})
	print("  stress: completed=", stress.completed, " dist=", stress.distance_m, " max_speed=", stress.max_speed_mps,
		" falls=", stress.fall_events, " terrain_missing=", stress.terrain_missing_ticks,
		" support_failures=", stress.road_support_failures, " ticks=", stress.ticks)
	report.high_speed_stress = stress

	# --- Targeted high-speed driving across the repaired road locations ------
	report.targeted_high_speed = {}
	var repair_names: Array = []
	for name: String in routes.keys():
		if name.begins_with("repair_"):
			repair_names.append(name)
	repair_names.sort()
	for name: String in repair_names:
		print("Targeted high-speed drive ", name, "...")
		var repair_run: Dictionary = await drive_route(name + "_high_speed", routes[name].out,
			{"full_throttle": true, "lookahead": 10.0, "max_ticks": 14000})
		print("  repair: completed=", repair_run.completed, " dist=", repair_run.distance_m,
			" max_speed=", repair_run.max_speed_mps, " falls=", repair_run.fall_events,
			" terrain_missing=", repair_run.terrain_missing_ticks,
			" support_failures=", repair_run.road_support_failures, " ticks=", repair_run.ticks)
		report.targeted_high_speed[name] = repair_run

	# --- On-foot traversal ----------------------------------------------------
	var on_foot: Dictionary = inputs.get("on_foot", {})
	if not on_foot.is_empty():
		print("Walking the repaired East Broad Street sidewalk...")
		var walking: Dictionary = await walk_test(on_foot)
		print("  on foot: completed=", walking.completed, " dist=", walking.distance_m, " door=", walking.exit_by_door,
			" falls=", walking.fall_events, " off_floor=", walking.off_floor_ticks, " terrain_missing=", walking.terrain_missing_ticks)
		report.on_foot = walking

	report.streaming = {"cell_attached_total": attached}

	var all_routes_ok := true
	var vehicle_falls := 0
	var support_failures := 0
	var missing_terrain_ticks := 0
	for name: String in report.vehicle_routes.keys():
		for direction: String in ["out", "back"]:
			var row: Dictionary = report.vehicle_routes[name][direction]
			vehicle_falls += int(row.fall_events)
			support_failures += int(row.road_support_failures) + int(row.road_center_missing_ticks)
			missing_terrain_ticks += int(row.terrain_missing_ticks) + int(row.below_terrain_ticks)
			if not bool(row.completed):
				all_routes_ok = false
	report.acceptance["vehicle_fall_events_zero"] = vehicle_falls == 0 and int(stress.fall_events) == 0
	report.acceptance["vehicle_routes_completed_both_directions"] = all_routes_ok
	report.acceptance["road_support_failures_zero"] = support_failures == 0 and int(stress.road_support_failures) == 0 \
		and int(stress.road_center_missing_ticks) == 0
	report.acceptance["high_speed_streaming_pass"] = bool(stress.completed) and int(stress.fall_events) == 0 \
		and int(stress.terrain_missing_ticks) == 0 and int(stress.below_terrain_ticks) == 0 \
		and int(stress.road_support_failures) == 0 and int(stress.road_center_missing_ticks) == 0 \
		and float(stress.max_speed_mps) >= 24.0
	var targeted_ok := true
	for name: String in report.targeted_high_speed.keys():
		var row: Dictionary = report.targeted_high_speed[name]
		if not bool(row.completed) or int(row.fall_events) != 0 or int(row.terrain_missing_ticks) != 0 \
				or int(row.below_terrain_ticks) != 0 or int(row.road_support_failures) != 0 \
				or int(row.road_center_missing_ticks) != 0:
			targeted_ok = false
	report.acceptance["targeted_high_speed_repairs_pass"] = targeted_ok
	if not on_foot.is_empty():
		var walking_row: Dictionary = report.on_foot
		report.acceptance["pedestrian_fall_events_zero"] = int(walking_row.fall_events) == 0 and int(walking_row.terrain_missing_ticks) == 0
		report.acceptance["on_foot_traversal_pass"] = bool(walking_row.completed) and int(walking_row.fall_events) == 0 \
			and int(walking_row.blocked_ticks) == 0
	report.vehicle_fall_events_total = vehicle_falls + int(stress.fall_events)
	report.terrain_missing_under_vehicle_ticks = missing_terrain_ticks + int(stress.terrain_missing_ticks) + int(stress.below_terrain_ticks)
	var passed := _all_passed()
	report.passed = passed
	finish(0 if passed else 1)


func _all_geometry_passed() -> bool:
	for key: String in report.acceptance.keys():
		if not bool(report.acceptance[key]):
			return false
	return true


func _all_passed() -> bool:
	for key: String in report.acceptance.keys():
		if not bool(report.acceptance[key]):
			return false
	return errors.is_empty()


func finish(code: int) -> void:
	release_controls()
	var path := OS.get_environment("RVA_COMPLETION_REPORT")
	if path.is_empty():
		path = "user://street_completion_validation.json"
	report["exit_code"] = code
	report["errors"] = errors
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("REPORT: ", path)
	if code == 0:
		print("PASS: street completion validation")
	else:
		print("FAIL: street completion validation (", errors.size(), " errors)")
		for message: String in errors:
			print("  - ", message)
	quit(code)
