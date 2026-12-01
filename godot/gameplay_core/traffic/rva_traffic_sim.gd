class_name RVATrafficSimulation
extends RefCounted

## Deterministic ambient traffic and pedestrians for a portable road graph.
##
## One fixed-timestep tick advances every vehicle and pedestrian from seeded
## state only: no frame-time input, no physics server, no Node3D. That makes the
## same seed replay identically in the headless tests and lets a future scene
## render the same agents.
##
## Responsibilities: spawning/despawning against neighborhood and time-of-day
## demand, signal and stop-all permission at junctions, lane buckets for
## car-following, pedestrian crossings, distance-based level of detail, and the
## compact statistics/hash used by the tests and benchmark.

const SignalController := preload("res://traffic/rva_traffic_signal.gd")
const Vehicle := preload("res://traffic/rva_vehicle_agent.gd")
const Pedestrian := preload("res://traffic/rva_pedestrian_agent.gd")

const STOP_DWELL := 1.2
const CROSS_GAP := 18.0
const CROSS_TRAFFIC_SPEED := 1.0
const SPAWN_CLEARANCE := 14.0
const STOP_MARGIN := 0.5

const DISTRICT_WEIGHTS := {
	"downtown": {"vehicles": 1.0, "pedestrians": 1.0},
	"shockoe_bottom": {"vehicles": 0.7, "pedestrians": 0.75},
	"church_hill": {"vehicles": 0.55, "pedestrians": 0.6},
	"carytown": {"vehicles": 0.4, "pedestrians": 0.45},
}
const TIME_OF_DAY := [[0.0, 0.15], [6.0, 0.45], [8.0, 1.0], [10.0, 0.75],
	[16.0, 1.0], [19.0, 0.7], [22.0, 0.35], [24.0, 0.15]]

var graph
var config := {}
var error := ""
var rng := RandomNumberGenerator.new()
var seed := 0
var time := 0.0
var tick := 0
var last_hour := 8.0

var vehicles: Array = []
var pedestrians: Array = []
var signals := {}
var signals_by_node := {}
var occupants := {}
var stop_queues := {}
var lane_buckets := {}
var stats := {}
var lod_counts := {}

var _next_vehicle := 1
var _next_pedestrian := 1
var _spawn_accum := 0.0
var _district_order: Array = []


func configure(road_graph, options: Dictionary = {}) -> bool:
	error = ""
	graph = road_graph
	if graph == null or graph.nodes.is_empty() or graph.edges.is_empty():
		error = "Traffic simulation needs a built road graph."
		return false
	config = {
		"max_vehicles": 60,
		"max_pedestrians": 80,
		"detail_radius": 110.0,
		"far_radius": 220.0,
		"cull_radius": 320.0,
		"spawn_interval": 0.5,
		"pedestrian_stretches": 4,
		"districts": DISTRICT_WEIGHTS.duplicate(true),
		"time_of_day": TIME_OF_DAY.duplicate(true),
	}
	for key in options:
		if key == "districts":
			var merged: Dictionary = config.districts.duplicate(true)
			var supplied: Dictionary = options[key]
			for district in supplied:
				if supplied[district] is Dictionary and merged.get(district) is Dictionary:
					var row: Dictionary = merged[district].duplicate(true)
					for field in supplied[district]:
						if field in ["vehicles", "pedestrians"]:
							row[field] = float(supplied[district][field])
					merged[district] = row
				elif supplied[district] is Dictionary:
					var fresh := {"vehicles": float(supplied[district].get("vehicles", 0.5)),
						"pedestrians": float(supplied[district].get("pedestrians", 0.5))}
					merged[district] = fresh
			config.districts = merged
		else:
			config[key] = options[key]
	if int(config.max_vehicles) < 0 or int(config.max_pedestrians) < 0:
		error = "Traffic caps cannot be negative."
		return false
	if float(config.far_radius) <= float(config.detail_radius):
		error = "The far LOD radius must exceed the detail radius."
		return false
	_build_signals()
	_district_order = _ordered_districts()
	reset(0)
	return true


func _ordered_districts() -> Array:
	var result: Array = []
	for district in config.districts:
		result.append(String(district))
	result.sort()
	return result


func _build_signals() -> void:
	signals = {}
	signals_by_node = {}
	for signal_id in graph.signals:
		signals[String(signal_id)] = SignalController.new(graph.signals[signal_id])
	for node_id in graph.node_ids():
		var signal_id := String(graph.nodes[node_id].signal)
		if not signal_id.is_empty() and signals.has(signal_id):
			signals_by_node[String(node_id)] = signals[signal_id]


func reset(seed_value: int = 0) -> void:
	seed = seed_value
	rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	time = 0.0
	tick = 0
	vehicles = []
	pedestrians = []
	occupants = {}
	stop_queues = {}
	lane_buckets = {}
	_next_vehicle = 1
	_next_pedestrian = 1
	_spawn_accum = 0.0
	stats = {"spawned_vehicles": 0, "despawned_vehicles": 0, "arrived_vehicles": 0,
		"spawned_pedestrians": 0, "despawned_pedestrians": 0, "culled": 0}
	lod_counts = {"near": 0, "mid": 0, "far": 0}


func signal_at(node_id: String):
	return signals_by_node.get(String(node_id))


func is_signalized(node_id: String) -> bool:
	return signals_by_node.has(String(node_id))


func _step_dt(dt: float) -> float:
	return maxf(0.001, dt)


func step(dt: float, focus: Vector2, hour: float = 8.0) -> void:
	dt = _step_dt(dt)
	time += dt
	tick += 1
	last_hour = hour
	_spawn_accum += dt
	if _spawn_accum >= float(config.spawn_interval):
		_spawn_accum = 0.0
		_adjust_population(hour)
	_build_lane_buckets()
	for vehicle in vehicles:
		if vehicle.done:
			continue
		var distance: float = vehicle.position(graph).distance_to(focus)
		if distance > float(config.far_radius):
			vehicle.lod = "far"
			if distance > float(config.cull_radius):
				vehicle.done = true
				stats.culled += 1
				continue
			continue
		if distance > float(config.detail_radius):
			vehicle.lod = "mid"
			if tick % 2 == 1:
				continue
			vehicle.step(self, dt * 2.0)
			continue
		vehicle.lod = "near"
		vehicle.step(self, dt)
	for pedestrian in pedestrians:
		if pedestrian.done:
			continue
		var distance: float = pedestrian.position(graph).distance_to(focus)
		if distance > float(config.far_radius):
			pedestrian.lod = "far"
			if distance > float(config.cull_radius):
				pedestrian.done = true
				stats.culled += 1
				continue
			continue
		if distance > float(config.detail_radius):
			pedestrian.lod = "mid"
			if tick % 2 == 1:
				continue
			pedestrian.step(self, dt * 2.0)
			continue
		pedestrian.lod = "near"
		pedestrian.step(self, dt)
	_reap()
	_track_lod()


func _track_lod() -> void:
	lod_counts = {"near": 0, "mid": 0, "far": 0}
	for vehicle in vehicles:
		lod_counts[String(vehicle.lod)] = int(lod_counts.get(String(vehicle.lod), 0)) + 1
	for pedestrian in pedestrians:
		lod_counts[String(pedestrian.lod)] = int(lod_counts.get(String(pedestrian.lod), 0)) + 1


func _build_lane_buckets() -> void:
	lane_buckets = {}
	for vehicle in vehicles:
		if vehicle.done:
			continue
		var key := "%s|%d" % [vehicle.current_arc(), vehicle.lane]
		if not lane_buckets.has(key):
			lane_buckets[key] = []
		lane_buckets[key].append(vehicle)
	for key in lane_buckets:
		lane_buckets[key].sort_custom(func(a, b): return float(a.distance) < float(b.distance))


func leader_gap(vehicle) -> float:
	var bucket = lane_buckets.get("%s|%d" % [vehicle.current_arc(), vehicle.lane])
	if bucket == null:
		return INF
	var index: int = bucket.find(vehicle)
	if index < 0 or index + 1 >= bucket.size():
		return INF
	var leader = bucket[index + 1]
	return maxf(0.0, float(leader.distance) - float(vehicle.distance) - Vehicle.LENGTH)


## True when the lane the car would enter has room for it. Without this a green
## light or a gap in the queue lets a car drive into a stopped or newly spawned
## car just past the junction.
func entry_clear(vehicle) -> bool:
	var next_arc := String(vehicle.next_arc())
	if next_arc.is_empty():
		return true
	var next_lane := int(vehicle.route_lanes[vehicle.step_index + 1])
	for other in vehicles:
		if other == vehicle:
			continue
		if String(other.current_arc()) != next_arc or int(other.lane) != next_lane:
			continue
		if float(other.distance) < Vehicle.LENGTH + 5.0:
			return false
	return true


func request_entry(vehicle) -> bool:
	if vehicle.granted:
		return true
	var arc_data: Dictionary = graph.arc(vehicle.current_arc())
	if arc_data.is_empty():
		return false
	var node := String(arc_data.to)
	var controller = signals_by_node.get(node)
	if controller != null:
		if controller.state_for(float(arc_data.heading), time) == "green" and entry_clear(vehicle):
			_grant(vehicle, node)
			return true
		return false
	var node_data: Dictionary = graph.nodes[node]
	if String(node_data.get("stop", "none")) == "all":
		if not entry_clear(vehicle):
			return false
		return _request_stop(vehicle, node)
	if not entry_clear(vehicle):
		return false
	_grant(vehicle, node)
	return true


func _request_stop(vehicle, node: String) -> bool:
	var queue: Array = stop_queues.get(node, [])
	var queued := false
	for item in queue:
		if int(item.id) == vehicle.id:
			queued = true
			break
	if not queued:
		queue.append({"id": vehicle.id, "at": time})
	stop_queues[node] = queue
	if occupants.has(node):
		return false
	queue.sort_custom(func(a, b):
		if absf(float(a.at) - float(b.at)) > 0.000001:
			return float(a.at) < float(b.at)
		return int(a.id) < int(b.id))
	if int(queue[0].id) != vehicle.id:
		return false
	if vehicle.wait_time < STOP_DWELL:
		return false
	_grant(vehicle, node)
	return true


func _grant(vehicle, node: String) -> void:
	vehicle.granted = true
	occupants[node] = vehicle.id


func _remove_from_queue(node: String, vehicle_id: int) -> void:
	var queue: Array = stop_queues.get(node, [])
	var kept: Array = []
	for item in queue:
		if int(item.id) != vehicle_id:
			kept.append(item)
	if kept.is_empty():
		stop_queues.erase(node)
	else:
		stop_queues[node] = kept


func cross_arc(vehicle) -> void:
	var arc_data: Dictionary = graph.arc(vehicle.current_arc())
	if arc_data.is_empty():
		vehicle.done = true
		return
	var node := String(arc_data.to)
	if int(occupants.get(node, -1)) == vehicle.id:
		occupants.erase(node)
	_remove_from_queue(node, vehicle.id)
	vehicle.granted = false
	vehicle.distance -= float(arc_data.length)
	vehicle.step_index += 1
	if vehicle.step_index >= vehicle.route.size():
		vehicle.done = true
		vehicle.arrived = true
		stats.arrived_vehicles += 1
		return
	vehicle.lane = int(vehicle.route_lanes[vehicle.step_index])


func _reap() -> void:
	var kept_vehicles: Array = []
	for vehicle in vehicles:
		if vehicle.done:
			stats.despawned_vehicles += 1
		else:
			kept_vehicles.append(vehicle)
	vehicles = kept_vehicles
	var kept_pedestrians: Array = []
	for pedestrian in pedestrians:
		if pedestrian.done:
			stats.despawned_pedestrians += 1
		else:
			kept_pedestrians.append(pedestrian)
	pedestrians = kept_pedestrians


# --- Demand, spawning and districts -----------------------------------------

func demand_scale(hour: float) -> float:
	var points: Array = config.time_of_day
	if points.is_empty():
		return 1.0
	var wrapped := clampf(hour, 0.0, 24.0)
	for index in range(points.size() - 1):
		var left: Array = points[index]
		var right: Array = points[index + 1]
		if wrapped >= float(left[0]) and wrapped <= float(right[0]):
			var width := maxf(0.0001, float(right[0]) - float(left[0]))
			var alpha := (wrapped - float(left[0])) / width
			return lerpf(float(left[1]), float(right[1]), alpha)
	return float(points[points.size() - 1][1])


func _weights(field: String) -> Dictionary:
	var result := {}
	for district in _district_order:
		var row: Dictionary = config.districts[district]
		result[district] = maxf(0.0, float(row.get(field, 0.5)))
	return result


func target_vehicles(district: String, hour: float = 8.0) -> int:
	var weights := _weights("vehicles")
	var total := 0.0
	for key in weights:
		total += float(weights[key])
	if total <= 0.0:
		return 0
	return int(round(float(config.max_vehicles) * float(weights.get(district, 0.0)) / total
		* demand_scale(hour)))


func target_pedestrians(district: String, hour: float = 8.0) -> int:
	var weights := _weights("pedestrians")
	var total := 0.0
	for key in weights:
		total += float(weights[key])
	if total <= 0.0:
		return 0
	return int(round(float(config.max_pedestrians) * float(weights.get(district, 0.0)) / total
		* demand_scale(hour)))


func count_vehicles(district: String = "") -> int:
	var count := 0
	for vehicle in vehicles:
		if district.is_empty() or String(vehicle.district) == district:
			count += 1
	return count


func count_pedestrians(district: String = "") -> int:
	var count := 0
	for pedestrian in pedestrians:
		if district.is_empty() or String(pedestrian.district) == district:
			count += 1
	return count


func populate(hour: float = 8.0) -> void:
	for district in _district_order:
		var vehicle_guard := 0
		while count_vehicles(district) < target_vehicles(district, hour) and vehicle_guard < 80:
			vehicle_guard += 1
			if not spawn_vehicle(district):
				break
		var pedestrian_guard := 0
		while count_pedestrians(district) < target_pedestrians(district, hour) and pedestrian_guard < 120:
			pedestrian_guard += 1
			if not spawn_pedestrian(district):
				break


func _adjust_population(hour: float) -> void:
	for district in _district_order:
		var available := count_vehicles(district)
		var target := target_vehicles(district, hour)
		if available < target and count_vehicles() < int(config.max_vehicles):
			spawn_vehicle(district)
		elif available > target + 2:
			_despawn_vehicle(district)
		var walkers := count_pedestrians(district)
		var walker_target := target_pedestrians(district, hour)
		if walkers < walker_target and count_pedestrians() < int(config.max_pedestrians):
			spawn_pedestrian(district)
		elif walkers > walker_target + 2:
			_despawn_pedestrian(district)


func _despawn_vehicle(district: String) -> void:
	for index in range(vehicles.size() - 1, -1, -1):
		if String(vehicles[index].district) == district:
			vehicles[index].done = true
			return


func _despawn_pedestrian(district: String) -> void:
	for index in range(pedestrians.size() - 1, -1, -1):
		if String(pedestrians[index].district) == district:
			pedestrians[index].done = true
			return


## Seeds ambient traffic on any lane of the district, keeping clearance from
## existing cars. Mid-block seeding stands in for off-screen entry points until a
## rendered scene supplies a view frustum and entry portals.
func spawn_vehicle(district: String) -> bool:
	if count_vehicles() >= int(config.max_vehicles):
		return false
	var candidates: Array = []
	for arc_id in graph.district_arcs(district):
		if graph.is_edge_closed(String(graph.arc(arc_id).edge)):
			continue
		var arc_data: Dictionary = graph.arc(arc_id)
		for lane in int(arc_data.lanes):
			candidates.append({"arc": String(arc_id), "lane": lane})
	if candidates.is_empty():
		return false
	for attempt in mini(12, candidates.size()):
		var candidate: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
		var arc_id := String(candidate.arc)
		var arc_data: Dictionary = graph.arc(arc_id)
		var start_distance := 1.0 + rng.randf() * maxf(1.0, float(arc_data.length) - 12.0)
		if _lane_occupied(arc_id, int(candidate.lane), start_distance):
			continue
		var goal := _random_goal(district, String(arc_data.to))
		var route: Dictionary = graph.route(String(arc_data.to), goal)
		if not bool(route.get("ok")):
			continue
		var path: Array = [arc_id]
		path.append_array(route.arcs)
		var lanes: Array = [int(candidate.lane)]
		lanes.append_array(route.lanes)
		var vehicle = Vehicle.new()
		vehicle.configure(_next_vehicle, path, lanes, int(candidate.lane), tick, district)
		vehicle.distance = start_distance
		_next_vehicle += 1
		vehicles.append(vehicle)
		stats.spawned_vehicles += 1
		return true
	return false


func _lane_occupied(arc_id: String, lane: int, distance: float) -> bool:
	for vehicle in vehicles:
		if String(vehicle.current_arc()) != arc_id or int(vehicle.lane) != lane:
			continue
		if absf(float(vehicle.distance) - distance) < SPAWN_CLEARANCE:
			return true
	return false


func _random_goal(district: String, exclude: String = "") -> String:
	var candidates: Array = []
	for node_id in graph.node_ids():
		if String(node_id) == exclude:
			continue
		if String(graph.nodes[node_id].district) != district:
			candidates.append(String(node_id))
	if candidates.is_empty():
		for node_id in graph.node_ids():
			if String(node_id) != exclude:
				candidates.append(String(node_id))
	if candidates.is_empty():
		return ""
	return String(candidates[rng.randi_range(0, candidates.size() - 1)])


func spawn_pedestrian(district: String) -> bool:
	if count_pedestrians() >= int(config.max_pedestrians):
		return false
	var candidates: Array = []
	for arc_id in graph.district_arcs(district):
		var arc_data: Dictionary = graph.arc(arc_id)
		if not bool(arc_data.sidewalk):
			continue
		if graph.is_edge_closed(String(arc_data.edge)):
			continue
		candidates.append(String(arc_data.edge))
	if candidates.is_empty():
		return false
	for attempt in 12:
		var edge_id := String(candidates[rng.randi_range(0, candidates.size() - 1)])
		var direction := 1 if rng.randf() < 0.5 else -1
		var side := 1 if rng.randf() < 0.5 else -1
		var edge_data: Dictionary = graph.edge(edge_id)
		var start_along := 0.5 + rng.randf() * maxf(0.5, float(edge_data.length) - 2.0)
		if _sidewalk_occupied(edge_id, start_along):
			continue
		var pedestrian = Pedestrian.new()
		pedestrian.configure(_next_pedestrian, edge_id, direction, side, district,
			1.25 + rng.randf() * 0.35)
		pedestrian.along = start_along
		_next_pedestrian += 1
		pedestrians.append(pedestrian)
		stats.spawned_pedestrians += 1
		return true
	return false


func _sidewalk_occupied(edge_id: String, along: float) -> bool:
	for pedestrian in pedestrians:
		if String(pedestrian.edge) == edge_id and absf(float(pedestrian.along) - along) < 1.5:
			return true
	return false


# --- Pedestrian junction handling -------------------------------------------

func ped_reach_node(pedestrian) -> void:
	var edge_data: Dictionary = graph.edge(pedestrian.edge)
	if edge_data.is_empty():
		pedestrian.done = true
		return
	var node := String(edge_data.b) if int(pedestrian.direction) > 0 else String(edge_data.a)
	var options: Array = []
	for arc_id in graph.outgoing.get(node, []):
		var arc_data: Dictionary = graph.arc(arc_id)
		if not bool(arc_data.sidewalk):
			continue
		if graph.is_edge_closed(String(arc_data.edge)):
			continue
		options.append(String(arc_data.edge))
	if options.is_empty():
		pedestrian.done = true
		return
	var chosen := String(options[rng.randi_range(0, options.size() - 1)])
	var next_direction := 1 if String(graph.edge(chosen).a) == node else -1
	pedestrian.next_edge = chosen
	pedestrian.next_direction = next_direction
	pedestrian.next_side = 1 if rng.randf() < 0.5 else -1
	pedestrian.cross_from = graph.sidewalk_position(pedestrian.edge, pedestrian.direction,
		pedestrian.side, float(edge_data.length))
	pedestrian.cross_to = graph.sidewalk_position(chosen, next_direction,
		pedestrian.next_side, 0.0)
	pedestrian.state = "waiting"
	pedestrian.wait_time = 0.0
	if ped_may_cross(pedestrian):
		ped_begin_crossing(pedestrian)


func ped_may_cross(pedestrian) -> bool:
	var edge_data: Dictionary = graph.edge(pedestrian.edge)
	if edge_data.is_empty():
		return false
	var node := String(edge_data.b) if int(pedestrian.direction) > 0 else String(edge_data.a)
	var controller = signals_by_node.get(node)
	if controller != null:
		return controller.walk_for(pedestrian.crossing_heading(graph), time)
	var node_position: Vector2 = graph.nodes[node].position
	for vehicle in vehicles:
		if float(vehicle.speed) < CROSS_TRAFFIC_SPEED:
			continue
		if vehicle.position(graph).distance_to(node_position) <= CROSS_GAP:
			return false
	return true


func ped_begin_crossing(pedestrian) -> void:
	pedestrian.state = "crossing"
	pedestrian.cross_progress = 0.0


func ped_finish_crossing(pedestrian) -> void:
	pedestrian.edge = pedestrian.next_edge
	pedestrian.direction = pedestrian.next_direction
	pedestrian.side = pedestrian.next_side
	pedestrian.along = 0.5
	pedestrian.state = "walking"
	pedestrian.stretches += 1
	if pedestrian.stretches >= int(config.pedestrian_stretches):
		pedestrian.done = true


# --- Reporting --------------------------------------------------------------

func state_hash() -> String:
	var parts: Array = []
	for vehicle in vehicles:
		parts.append("v%d:%s:%d:%.2f:%.2f" % [vehicle.id, vehicle.current_arc(),
			vehicle.lane, vehicle.distance, vehicle.speed])
	for pedestrian in pedestrians:
		parts.append("p%d:%s:%d:%.2f:%s:%.2f" % [pedestrian.id, pedestrian.edge,
			pedestrian.direction, pedestrian.along, pedestrian.state, pedestrian.cross_progress])
	return str("\n".join(parts).hash())


func summary() -> Dictionary:
	var districts := {}
	for district in _district_order:
		districts[district] = {"vehicles": count_vehicles(district),
			"target_vehicles": target_vehicles(district, last_hour),
			"pedestrians": count_pedestrians(district),
			"target_pedestrians": target_pedestrians(district, last_hour)}
	var waiting := 0
	for vehicle in vehicles:
		if not vehicle.granted and float(vehicle.speed) < 0.3:
			waiting += 1
	var crossing := 0
	for pedestrian in pedestrians:
		if String(pedestrian.state) == "crossing":
			crossing += 1
	return {"time": time, "tick": tick, "seed": seed, "hour": last_hour,
		"demand_scale": demand_scale(last_hour), "vehicles": vehicles.size(),
		"pedestrians": pedestrians.size(), "districts": districts,
		"lod": lod_counts.duplicate(), "waiting_vehicles": waiting,
		"crossing_pedestrians": crossing, "stats": stats.duplicate()}
