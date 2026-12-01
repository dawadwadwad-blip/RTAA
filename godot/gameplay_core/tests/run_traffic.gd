extends SceneTree

## Deterministic headless checks for ambient traffic and pedestrians.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_traffic.gd
##
## Everything runs on the synthetic four-neighborhood grid in
## res://traffic/synthetic_city.json plus a pilot-export-shaped fixture. No GIS
## data, imagery, generated scene or rendering device is required. The suite
## writes a compact report with the benchmark, hashes and acceptance flags under
## outputs/traffic_sim/.

const Graph := preload("res://traffic/rva_traffic_graph.gd")
const Controller := preload("res://traffic/rva_traffic_signal.gd")
const Vehicle := preload("res://traffic/rva_vehicle_agent.gd")
const Pedestrian := preload("res://traffic/rva_pedestrian_agent.gd")
const Simulation := preload("res://traffic/rva_traffic_sim.gd")
const RoadState := preload("res://core/rva_road_state.gd")

const CITY := "res://traffic/synthetic_city.json"
const PILOT_FIXTURE := "res://tests/fixtures/pilot_graph_synthetic.json"
const RAGGED_FIXTURE := "res://tests/fixtures/pilot_graph_synthetic_ragged.json"
const SIGNAL_FIXTURE := "res://tests/fixtures/pilot_graph_synthetic_signals.json"
const REPORT := "res://../../outputs/traffic_sim/report.json"
const FIXED_DT := 1.0 / 30.0
const BENCHMARK_BUDGET_MS := 15000.0
const STOP_DWELL := 1.2

var checks := 0
var failures: Array = []
var groups := {}
var replay_summary := {}
var completed_groups: Array = []


func _initialize() -> void:
	var graph_ok := _group("graph_and_routing", graph_checks)
	var signals_ok := _group("signals", signal_checks)
	var vehicles_ok := _group("vehicles", vehicle_checks)
	var pedestrians_ok := _group("pedestrians", pedestrian_checks)
	var demand_ok := _group("density_and_time", demand_checks)
	var lod_ok := _group("level_of_detail", lod_checks)
	var replay_ok := _group("determinism", determinism_checks)
	var before_benchmark := failures.size()
	var benchmark := benchmark_checks()
	var benchmark_ok := failures.size() == before_benchmark
	groups["benchmark"] = {"checks": checks, "passed": benchmark_ok,
		"failed": failures.size() - before_benchmark}
	check("suite: every group ran to completion", completed_groups.size() == 8)
	_write_report({
		"schema": "rva-traffic-test/1",
		"city": "synthetic four-neighborhood grid (not Richmond geometry)",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"groups": groups,
		"benchmark": benchmark,
		"determinism": replay_summary,
		"acceptance": {
			"graph_and_routing": graph_ok,
			"signals": signals_ok,
			"vehicles": vehicles_ok,
			"pedestrians": pedestrians_ok,
			"density_and_time": demand_ok,
			"level_of_detail": lod_ok,
			"determinism": replay_ok,
			"benchmark": benchmark_ok,
		},
		"limitations": [
			"Synthetic 60 m grid, not Richmond geometry; the pilot-export adapter is tested on synthetic shape fixtures only, including a ragged one with one-way ways, mixed lane counts and an absent signal table, and a signal-table one.",
			"Headless simulation only: no rendered scene, navmesh, animation or audio was exercised.",
			"Pedestrian crossings use one signalised corner phase; turning-traffic conflicts and curb ramps are not modelled.",
			"Vehicles are kinematic agents, not rigid bodies; no player vehicle or collision response is simulated.",
			"Performance numbers are one cloud CPU sample; compare only on the same machine and build.",
		],
	})
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: ambient traffic and pedestrian simulation.")
	quit(0 if failures.is_empty() else 1)


func _group(name: String, body: Callable) -> bool:
	var before := failures.size()
	var before_checks := checks
	body.call()
	var passed := failures.size() == before
	groups[name] = {"checks": checks - before_checks, "passed": passed,
		"failed": failures.size() - before}
	return passed


func _finish(name: String) -> void:
	completed_groups.append(name)


func group_value(name: String) -> Dictionary:
	return groups.get(name, {})


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func read_json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func city_dict() -> Dictionary:
	var data: Variant = read_json(CITY)
	return data if data is Dictionary else {}


func city_graph():
	var graph = Graph.new()
	check("graph: the synthetic city loads", graph.load_file(CITY))
	return graph


func make_sim(options: Dictionary = {}):
	var graph = Graph.new()
	if not graph.load_file(CITY):
		check("sim: the synthetic city loads", false)
		return null
	var sim = Simulation.new()
	var merged := {"max_vehicles": 40, "max_pedestrians": 50}
	for key in options:
		merged[key] = options[key]
	if not sim.configure(graph, merged):
		check("sim: configuration succeeds", false)
		return null
	sim.reset(int(options.get("seed", 7)))
	return sim


func add_vehicle(sim, arc_id: String, distance: float, goal: String, lane: int = 0):
	var graph = sim.graph
	var arc_data: Dictionary = graph.arc(arc_id)
	var route: Dictionary = graph.route(String(arc_data.to), goal)
	var path: Array = [arc_id]
	path.append_array(route.arcs)
	var lanes: Array = [lane]
	lanes.append_array(route.lanes)
	var vehicle = Vehicle.new()
	vehicle.configure(900 + sim.vehicles.size(), path, lanes, lane, 0,
		String(arc_data.district))
	vehicle.distance = distance
	sim.vehicles.append(vehicle)
	return vehicle


func tick_until(sim, vehicle, focus: Vector2, seconds: float, dt: float = FIXED_DT) -> int:
	var steps := int(ceil(seconds / dt))
	for index in steps:
		sim.step(dt, focus, sim.last_hour)
		if vehicle.step_index > 0:
			return index + 1
	return -1


func line_distance(graph, edge_id: String, point: Vector2) -> float:
	var edge: Dictionary = graph.edge(edge_id)
	var a: Vector2 = graph.nodes[String(edge.a)].position
	var b: Vector2 = graph.nodes[String(edge.b)].position
	var ab := b - a
	var t := clampf((point - a).dot(ab) / maxf(0.0001, ab.length_squared()), 0.0, 1.0)
	return point.distance_to(a + ab * t)


# --- Graph ------------------------------------------------------------------

func graph_checks() -> void:
	var graph = city_graph()
	if graph == null:
		return
	check("graph: twelve nodes", graph.nodes.size() == 12)
	check("graph: seventeen edges", graph.edges.size() == 17)
	check("graph: one-way edges produce one arc each", graph.arcs.size() == 32)
	check("graph: the one-way street has only its legal arc",
		graph.arcs.has("h11/ab") and not graph.arcs.has("h11/ba"))
	check("graph: the reverse one-way has only its legal arc",
		graph.arcs.has("v01/ba") and not graph.arcs.has("v01/ab"))
	check("graph: lane offsets are half-lane steps", is_equal_approx(graph.lane_offset(0), 1.7)
		and is_equal_approx(graph.lane_offset(1), 5.1))
	check("graph: lane centres are one lane apart",
		is_equal_approx(graph.lane_center("h01/ab", 0).distance_to(graph.lane_center("h01/ab", 1)), 3.4))
	check("graph: sidewalks sit outside the roadway",
		line_distance(graph, "h01", graph.sidewalk_position("h01", 1, 1, 30.0)) > 6.0)

	var bad := city_dict()
	bad.nodes.append({"id": "n00", "x": 1, "z": 1})
	check("graph: duplicate node ids are rejected", not Graph.new().load_dict(bad))
	bad = city_dict()
	bad.edges[0].a = "missing"
	check("graph: unknown edge endpoints are rejected", not Graph.new().load_dict(bad))
	bad = city_dict()
	bad.edges[0].lanes = 0
	check("graph: zero lanes are rejected", not Graph.new().load_dict(bad))
	bad = city_dict()
	bad.nodes[5].signal = "sg_missing"
	check("graph: an unknown signal reference is rejected", not Graph.new().load_dict(bad))
	bad = city_dict()
	bad.edges[0].oneway = "sideways"
	check("graph: unknown one-way values are rejected", not Graph.new().load_dict(bad))
	bad = city_dict()
	bad.blocked_turns.append({"via": "n00", "from": "h11", "to": "v11"})
	check("graph: blocked turns must touch their via node", not Graph.new().load_dict(bad))

	check("graph: a blocked left turn is removed",
		not graph.legal_turns("h10/ab", "n11").has("v11/ab"))
	check("graph: a legal turn remains", graph.legal_turns("h10/ab", "n11").has("h11/ab"))

	var route: Dictionary = graph.route("n00", "n32")
	check("graph: a cross-city route exists", bool(route.get("ok")))
	var connected := true
	for index in route.arcs.size():
		var arc: Dictionary = graph.arc(String(route.arcs[index]))
		if index > 0 and String(arc.from) != String(graph.arc(String(route.arcs[index - 1])).to):
			connected = false
	check("graph: route arcs connect end to end", connected and String(graph.arc(String(route.arcs[0])).from) == "n00")
	check("graph: the route ends at the destination",
		String(graph.arc(String(route.arcs[route.arcs.size() - 1])).to) == "n32")
	check("graph: every route leg has a lane", route.lanes.size() == route.arcs.size())
	check("graph: a right turn keeps the curb lane", graph.lane_for("h10/ab", "v11/ab") == 0)
	check("graph: a left turn chooses the left lane", graph.lane_for("h10/ab", "v01/ba") == 1)

	var uturn_route: Dictionary = graph.route("n21", "n11")
	check("graph: routing respects one-way arcs",
		bool(uturn_route.get("ok")) and not uturn_route.arcs.has("h11/ab"))

	check("graph: edges close and reopen", graph.set_edge_closed("h11", true)
		and graph.is_edge_closed("h11"))
	var detour: Dictionary = graph.route("n11", "n21")
	check("graph: a closed edge is avoided", bool(detour.get("ok"))
		and not detour.arcs.has("h11/ab"))
	graph.set_edge_closed("h11", false)
	check("graph: the reopened edge is used again", bool(graph.route("n11", "n21").get("ok")))

	var state = RoadState.new()
	check("graph: the authored road state configures",
		state.configure({"segments": [{"id": "h11", "junction": "n21", "state": "normal"}]}))
	check("graph: a closure can be armed", state.set_state("h11", "closed"))
	state.commit("n21")
	var closed_graph = city_graph()
	check("graph: authored closure applies to the traffic graph",
		closed_graph.apply_road_state(state) == 1 and closed_graph.is_edge_closed("h11"))

	pilot_checks()
	_finish("graph_and_routing")


func pilot_checks() -> void:
	var fixture: Variant = read_json(PILOT_FIXTURE)
	check("pilot adapter: the shape fixture loads", fixture is Dictionary)
	var converted: Dictionary = Graph.from_pilot_export(fixture)
	var graph = Graph.new()
	check("pilot adapter: the converted graph builds", graph.load_dict(converted))
	check("pilot adapter: foot-only ways are skipped", not graph.edges.has("w3"))
	check("pilot adapter: a dropped foot-only way is counted",
		int(converted.get("dropped_edges", -1)) == 1)
	check("pilot adapter: one-way car access becomes one arc",
		graph.arcs.has("w1/ab") and not graph.arcs.has("w1/ba"))
	check("pilot adapter: two-way car access becomes two arcs",
		graph.arcs.has("w2/ab") and graph.arcs.has("w2/ba"))
	check("pilot adapter: blocked car turns carry over",
		not graph.legal_turns("w1/ab", "osm_1").has("w2/ab"))
	var route: Dictionary = graph.route("osm_3", "osm_2")
	check("pilot adapter: routing works on the converted graph",
		bool(route.get("ok")) and route.arcs == ["w2/ba", "w1/ab"])
	pilot_ragged_checks()


## Second adapter fixture: one-way ways, no signal table, mixed lane counts and
## dangling references, the gaps a real export is allowed to have.
func pilot_ragged_checks() -> void:
	var fixture: Variant = read_json(RAGGED_FIXTURE)
	check("pilot adapter: the ragged fixture loads", fixture is Dictionary)
	if not fixture is Dictionary:
		return
	var converted: Dictionary = Graph.from_pilot_export(fixture)
	var graph = Graph.new()
	check("pilot adapter: the ragged graph builds", graph.load_dict(converted))
	if not graph.error.is_empty():
		return
	check("pilot adapter: an absent signal table clears dangling references",
		String(graph.nodes["rag_2"]["signal"]).is_empty() and graph.control("rag_2") == "none")
	check("pilot adapter: an empty backward mode list makes a one-way way",
		graph.arcs.has("r1/ab") and not graph.arcs.has("r1/ba"))
	check("pilot adapter: a string lane count is parsed", int(graph.edges["r1"].lanes) == 3)
	check("pilot adapter: an invalid lane count falls back to the default",
		int(graph.edges["r7"].lanes) == 1)
	check("pilot adapter: direction lane counts resolve to the wider direction",
		int(graph.edges["r3"].lanes) == 2)
	check("pilot adapter: an explicit oneway flag makes a one-way way",
		graph.arcs.has("r4/ab") and not graph.arcs.has("r4/ba"))
	check("pilot adapter: an edge with an unknown endpoint is dropped",
		not graph.edges.has("r5"))
	check("pilot adapter: a way without car access is dropped", not graph.edges.has("r6"))
	check("pilot adapter: stop-all authoring carries over",
		String(graph.nodes["rag_3"]["stop"]) == "all" and graph.control("rag_3") == "all")
	check("pilot adapter: a blocked turn with an unknown node is dropped",
		graph.blocked_turns.size() == 1)
	check("pilot adapter: dropped edges are counted",
		int(converted.get("dropped_edges", -1)) == 2)
	check("pilot adapter: dropped blocked turns are counted",
		int(converted.get("dropped_blocked_turns", -1)) == 1)
	check("pilot adapter: the surviving blocked turn still applies",
		not graph.legal_turns("r1/ab", "rag_2").has("r2/ab"))
	var route: Dictionary = graph.route("rag_1", "rag_4")
	check("pilot adapter: routing works across the ragged graph",
		bool(route.get("ok")) and route.arcs.size() == 2)
	pilot_signal_checks()


## Third adapter fixture: a signal table that defines one usable plan, one plan
## with no green, and a node that references a signal the table never defines.
func pilot_signal_checks() -> void:
	var fixture: Variant = read_json(SIGNAL_FIXTURE)
	check("pilot adapter: the signal fixture loads", fixture is Dictionary)
	if not fixture is Dictionary:
		return
	var converted: Dictionary = Graph.from_pilot_export(fixture)
	var graph = Graph.new()
	check("pilot adapter: the signal graph builds", graph.load_dict(converted))
	if not graph.error.is_empty():
		return
	check("pilot adapter: only usable signals reach the table",
		graph.signals.size() == 1 and graph.signals.has("sg_alpha"))
	var plan: Dictionary = graph.signals["sg_alpha"]
	check("pilot adapter: signal phases and offset map across",
		is_equal_approx(float(plan.green), 9.0) and is_equal_approx(float(plan.amber), 2.0)
		and is_equal_approx(float(plan.all_red), 1.5) and is_equal_approx(float(plan.offset), 3.0))
	check("pilot adapter: a defined signal stays on its node",
		String(graph.nodes["sig_1"]["signal"]) == "sg_alpha" and graph.control("sig_1") == "sg_alpha")
	check("pilot adapter: an undefined signal reference is cleared",
		String(graph.nodes["sig_2"]["signal"]).is_empty() and graph.control("sig_2") == "none")
	check("pilot adapter: a plan without green is dropped and its reference cleared",
		not graph.signals.has("sg_beta") and String(graph.nodes["sig_3"]["signal"]).is_empty())


# --- Signals ----------------------------------------------------------------

func signal_checks() -> void:
	var controller = Controller.new({"id": "sig", "green": 8.0, "amber": 2.5,
		"all_red": 1.5, "offset": 0.0})
	check("signal: the cycle is green + amber + all-red per axis",
		is_equal_approx(controller.cycle(), 24.0))
	check("signal: east-west and north-south headings are classified",
		Controller.axis_for(0.0) == Controller.AXIS_EW
		and Controller.axis_for(PI / 2.0) == Controller.AXIS_NS)
	check("signal: east-west starts green", controller.state_for(0.0, 0.0) == "green")
	check("signal: the cross street starts red",
		controller.state_for(PI / 2.0, 0.0) == "red")
	check("signal: amber is not treated as green",
		String(controller.phase_at(8.5).state) == "amber"
		and controller.state_for(0.0, 8.5) == "red")
	check("signal: all-red clears the junction",
		String(controller.phase_at(10.75).state) == "all_red"
		and controller.state_for(0.0, 10.75) == "red")
	check("signal: the cross street gets its green",
		controller.state_for(PI / 2.0, 13.0) == "green")
	var conflict := false
	for step in range(0, 192):
		var at := step * 0.25
		if controller.state_for(0.0, at) == "green" and controller.state_for(PI / 2.0, at) == "green":
			conflict = true
	check("signal: conflicting axes are never green together", not conflict)
	check("signal: walk is allowed with the parallel green", controller.walk_for(0.0, 0.0))
	check("signal: walk is refused on red", not controller.walk_for(0.0, 13.0))
	var offset = Controller.new({"green": 8.0, "amber": 2.5, "all_red": 1.5, "offset": 12.0})
	check("signal: offset shifts the phase",
		offset.state_for(0.0, 0.0) == controller.state_for(0.0, 12.0))
	check("signal: the snapshot reports the active axis",
		int(controller.snapshot(13.0).axis) == Controller.AXIS_NS)
	_finish("signals")


# --- Vehicles ---------------------------------------------------------------

func vehicle_checks() -> void:
	var sim = make_sim({"max_vehicles": 12, "max_pedestrians": 0})
	if sim == null:
		return
	var traveller = add_vehicle(sim, "h00/ab", 2.0, "n30")
	var start: Vector2 = traveller.position(sim.graph)
	var moved := 0.0
	var lane_followed := true
	for index in 900:
		sim.step(FIXED_DT, traveller.position(sim.graph), 8.0)
		if traveller.done:
			break
		if int(traveller.lane) != int(traveller.route_lanes[traveller.step_index]):
			lane_followed = false
		moved = maxf(moved, start.distance_to(traveller.position(sim.graph)))
	check("vehicle: a spawned car follows its route", moved > 20.0)
	check("vehicle: route progress is tracked", traveller.step_index > 0)
	check("vehicle: the car holds its routed lane", lane_followed)
	if not traveller.arrived:
		print("ROUTE DEBUG: step %d of %d, distance %.1f, done=%s, speed %.1f" % [
			traveller.step_index, traveller.route.size(), traveller.distance,
			str(traveller.done), traveller.speed])
	check("vehicle: the completed route is removed from the road", traveller.arrived
		and not sim.vehicles.has(traveller))
	check("vehicle: arrival is counted", int(sim.stats.arrived_vehicles) >= 1)

	var lane_graph = city_graph()
	lane_graph.set_edge_closed("h11", true)
	lane_graph.set_edge_closed("v00", true)
	var left_route: Dictionary = lane_graph.route("n01", "n20")
	check("vehicle: a forced left turn is routed", bool(left_route.get("ok"))
		and left_route.arcs == ["h10/ab", "v01/ba", "h01/ab"])
	check("vehicle: the left-turn leg uses the left lane", int(left_route.lanes[0]) == 1)
	check("vehicle: a following right-turn leg keeps the curb lane", int(left_route.lanes[1]) == 0)

	# Car-following: a parked leader must be respected without overlap.
	var follow_sim = make_sim({"max_vehicles": 8, "max_pedestrians": 0})
	var leader = add_vehicle(follow_sim, "v00/ab", 45.0, "n10")
	leader.speed = 0.0
	var follower = add_vehicle(follow_sim, "v00/ab", 20.0, "n10")
	follower.speed = 8.0
	for index in 240:
		follow_sim.time += FIXED_DT
		follow_sim._build_lane_buckets()
		follower.step(follow_sim, FIXED_DT)
	var gap: float = leader.distance - follower.distance
	check("vehicle: the follower keeps a gap", gap >= Vehicle.LENGTH - 0.05)
	check("vehicle: the follower stops behind the leader", follower.speed < 1.5 or gap > 8.0)

	# A red light holds the line, then releases when the phase turns.
	var light_sim = make_sim({"max_vehicles": 8, "max_pedestrians": 0})
	var stopped = add_vehicle(light_sim, "h10/ab", 38.0, "n21")
	light_sim.time = 15.0
	var crossed := -1
	for index in 240:
		light_sim.step(FIXED_DT, stopped.position(light_sim.graph), 8.0)
		if stopped.step_index > 0:
			crossed = index
			break
	check("vehicle: the red light is not run", crossed == -1)
	var approach_length: float = light_sim.graph.arc("h10/ab").length
	check("vehicle: the car holds before the stop line",
		stopped.distance <= approach_length - 0.4)
	check("vehicle: the car was stopped at the line", stopped.speed < 0.5)
	for index in 150:
		light_sim.step(FIXED_DT, stopped.position(light_sim.graph), 8.0)
		if stopped.step_index > 0:
			crossed = index
			break
	check("vehicle: the green light releases the queue", stopped.step_index > 0)

	# Stop-all junction: dwell, then cross; a queue drains in arrival order.
	var stop_sim = make_sim({"max_vehicles": 8, "max_pedestrians": 0})
	var first = add_vehicle(stop_sim, "h20/ab", 42.0, "n22")
	var second = add_vehicle(stop_sim, "h20/ab", 30.0, "n22")
	var first_cross := -1
	var second_cross := -1
	for index in 420:
		stop_sim.step(FIXED_DT, first.position(stop_sim.graph), 8.0)
		if first_cross < 0 and first.step_index > 0:
			first_cross = index
		if second_cross < 0 and second.step_index > 0:
			second_cross = index
		if first_cross >= 0 and second_cross >= 0:
			break
	check("vehicle: a stop-all junction is crossed", first_cross >= 0)
	check("vehicle: the stop sign costs a dwell", first_cross > int(2.0 / FIXED_DT))
	check("vehicle: the queue drains in arrival order",
		first_cross >= 0 and second_cross > first_cross)

	# Integrated collision avoidance over a populated grid.
	var crowd = make_sim({"max_vehicles": 60, "max_pedestrians": 0, "detail_radius": 400.0,
		"far_radius": 600.0, "cull_radius": 900.0})
	crowd.populate(8.0)
	for index in 600:
		crowd.step(FIXED_DT, Vector2(90, 60), 8.0)
	var minimum_gap := INF
	var worst := ""
	for i in crowd.vehicles.size():
		var a = crowd.vehicles[i]
		for j in range(i + 1, crowd.vehicles.size()):
			var b = crowd.vehicles[j]
			if String(a.current_arc()) != String(b.current_arc()) or int(a.lane) != int(b.lane):
				continue
			var pair_gap := absf(float(a.distance) - float(b.distance)) - Vehicle.LENGTH
			if pair_gap < minimum_gap:
				minimum_gap = pair_gap
				worst = "%s lane %d: %d@%.1f %.1f m/s, %d@%.1f %.1f m/s" % [
					a.current_arc(), a.lane, a.id, a.distance, a.speed, b.id, b.distance, b.speed]
	if minimum_gap < -0.5:
		print("WORST GAP: " + worst + " -> " + str(minimum_gap))
	check("vehicle: populated lanes never overlap", minimum_gap >= -0.5)
	check("vehicle: the crowd keeps moving", crowd.count_vehicles() > 0)
	_finish("vehicles")


# --- Pedestrians ------------------------------------------------------------

func pedestrian_checks() -> void:
	var graph = city_graph()
	if graph == null:
		return
	var controller = Controller.new(graph.signals["sg_center"])
	check("pedestrian: the crossing axis walks on its green",
		controller.walk_for(PI / 2.0, 13.0))
	check("pedestrian: the crossing axis waits on red",
		not controller.walk_for(PI / 2.0, 0.0))

	var sim = make_sim({"max_vehicles": 8, "max_pedestrians": 0})
	var walker = Pedestrian.new()
	walker.configure(1, "h10", 1, 1, "church_hill")
	walker.along = 60.0
	walker.state = "waiting"
	walker.next_edge = "v11"
	walker.next_direction = 1
	walker.next_side = 1
	walker.cross_from = graph.sidewalk_position("h10", 1, 1, 60.0)
	walker.cross_to = graph.sidewalk_position("v11", 1, 1, 0.0)
	sim.time = 0.0
	check("pedestrian: a red crossing is refused", not sim.ped_may_cross(walker))
	check("pedestrian: the waiting pose is at the corner",
		line_distance(graph, "h10", walker.position(graph)) > 6.0)
	sim.time = 13.0
	check("pedestrian: a green crossing is permitted", sim.ped_may_cross(walker))
	sim.pedestrians.append(walker)
	for index in 120:
		sim.step(FIXED_DT, walker.position(graph), 8.0)
	check("pedestrian: the crossing completes", walker.stretches >= 1
		and String(walker.edge) == "v11")
	check("pedestrian: the walker is on a sidewalk after crossing",
		line_distance(graph, walker.edge, walker.position(graph)) > 6.0)

	var gap_sim = make_sim({"max_vehicles": 8, "max_pedestrians": 0})
	var waiting = Pedestrian.new()
	waiting.configure(2, "h21", 1, -1, "shockoe_bottom")
	waiting.state = "waiting"
	waiting.next_edge = "h22"
	waiting.next_direction = 1
	waiting.next_side = -1
	waiting.along = float(graph.edge("h21").length)
	waiting.cross_from = graph.sidewalk_position("h21", 1, -1, waiting.along)
	waiting.cross_to = graph.sidewalk_position("h22", 1, -1, 0.0)
	var near_traffic = add_vehicle(gap_sim, "h22/ab", 6.0, "n32")
	near_traffic.speed = 5.0
	check("pedestrian: unsignalised traffic blocks the crossing",
		not gap_sim.ped_may_cross(waiting))
	near_traffic.distance = 55.0
	check("pedestrian: a cleared street permits the crossing",
		gap_sim.ped_may_cross(waiting))

	var crowd_sim = make_sim({"max_vehicles": 10, "max_pedestrians": 40,
		"detail_radius": 400.0, "far_radius": 600.0, "cull_radius": 900.0})
	crowd_sim.populate(8.0)
	check("pedestrian: pedestrians spawn on the grid", crowd_sim.count_pedestrians() > 0)
	var red_violation := false
	var saw_waiting := false
	var saw_crossing := false
	for index in 900:
		crowd_sim.step(FIXED_DT, Vector2(90, 60), 8.0)
		for pedestrian in crowd_sim.pedestrians:
			if String(pedestrian.state) == "waiting":
				saw_waiting = true
			if String(pedestrian.state) == "crossing":
				saw_crossing = true
				if pedestrian.cross_progress < 0.05:
					var corner = crowd_sim.signal_at(String(crowd_sim.graph.edge(
						pedestrian.edge).b) if int(pedestrian.direction) > 0 else String(crowd_sim.graph.edge(
						pedestrian.edge).a))
					if corner != null and not corner.walk_for(
							pedestrian.crossing_heading(crowd_sim.graph), crowd_sim.time):
						red_violation = true
	check("pedestrian: crossings wait and then happen", saw_waiting and saw_crossing)
	check("pedestrian: nobody starts a signalised crossing on red", not red_violation)
	_finish("pedestrians")


# --- Density and time of day ------------------------------------------------

func demand_checks() -> void:
	var sim = make_sim({"max_vehicles": 100, "max_pedestrians": 100})
	if sim == null:
		return
	check("density: Downtown asks for more cars than Church Hill",
		sim.target_vehicles("downtown", 8.0) > sim.target_vehicles("church_hill", 8.0))
	check("density: Carytown asks for fewer cars than Shockoe",
		sim.target_vehicles("carytown", 8.0) < sim.target_vehicles("shockoe_bottom", 8.0))
	check("density: the morning peak exceeds the small hours",
		sim.target_vehicles("downtown", 8.0) > sim.target_vehicles("downtown", 3.0))
	check("density: pedestrian demand follows the same curve",
		sim.target_pedestrians("downtown", 8.0) > sim.target_pedestrians("downtown", 3.0))
	check("density: demand is bounded by the caps",
		sim.target_vehicles("downtown", 8.0) <= 100 and sim.target_pedestrians("downtown", 8.0) <= 100)

	sim.populate(8.0)
	var day_vehicles: int = sim.count_vehicles()
	var day_walkers: int = sim.count_pedestrians()
	check("density: the grid populates", day_vehicles > 10 and day_walkers > 5)
	check("density: no cap is exceeded", day_vehicles <= 100 and day_walkers <= 100)
	check("density: every car has a route",
		sim.vehicles[0].route.size() > 0 and not sim.vehicles[0].current_arc().is_empty())

	var night = make_sim({"max_vehicles": 100, "max_pedestrians": 100, "seed": 7})
	night.populate(3.0)
	check("density: the small hours ask for fewer cars",
		night.count_vehicles() < day_vehicles)
	check("density: the small hours ask for fewer walkers",
		night.count_pedestrians() < day_walkers)

	var capped = make_sim({"max_vehicles": 6, "max_pedestrians": 4})
	capped.populate(8.0)
	check("density: global vehicle cap holds", capped.count_vehicles() <= 6)
	check("density: global pedestrian cap holds", capped.count_pedestrians() <= 4)
	_finish("density_and_time")


# --- Level of detail --------------------------------------------------------

func lod_checks() -> void:
	var sim = make_sim({"max_vehicles": 80, "max_pedestrians": 80,
		"detail_radius": 60.0, "far_radius": 120.0, "cull_radius": 500.0})
	if sim == null:
		return
	sim.populate(8.0)
	for index in 30:
		sim.step(FIXED_DT, Vector2(0, 0), 8.0)
	check("lod: near agents exist", int(sim.lod_counts.get("near", 0)) > 0)
	check("lod: mid agents exist", int(sim.lod_counts.get("mid", 0)) > 0)
	check("lod: far agents exist", int(sim.lod_counts.get("far", 0)) > 0)
	var far_agent = null
	for vehicle in sim.vehicles:
		if String(vehicle.lod) == "far":
			far_agent = vehicle
			break
	check("lod: a far vehicle was found", far_agent != null)
	if far_agent != null:
		var before: Vector2 = far_agent.position(sim.graph)
		var distance_before := float(far_agent.distance)
		for index in 30:
			sim.step(FIXED_DT, Vector2(0, 0), 8.0)
		check("lod: far agents are frozen", far_agent.position(sim.graph).distance_to(before) < 0.01
			and is_equal_approx(float(far_agent.distance), distance_before))
	var culler = make_sim({"max_vehicles": 80, "max_pedestrians": 0,
		"detail_radius": 40.0, "far_radius": 60.0, "cull_radius": 80.0})
	culler.populate(8.0)
	var before_count: int = culler.count_vehicles()
	culler.step(FIXED_DT, Vector2(0, 0), 8.0)
	check("lod: distant agents are culled", culler.count_vehicles() < before_count
		and int(culler.stats.culled) > 0)
	_finish("level_of_detail")


# --- Determinism ------------------------------------------------------------

func determinism_checks() -> Dictionary:
	var options := {"max_vehicles": 50, "max_pedestrians": 60, "seed": 7,
		"detail_radius": 400.0, "far_radius": 600.0, "cull_radius": 900.0}
	var first = make_sim(options)
	var second = make_sim(options)
	if first == null or second == null:
		return {"replay": false}
	first.populate(8.0)
	second.populate(8.0)
	for index in 600:
		first.step(FIXED_DT, Vector2(90, 60), 8.0)
		second.step(FIXED_DT, Vector2(90, 60), 8.0)
	var same_hash := first.state_hash() == second.state_hash()
	var same_counts := first.count_vehicles() == second.count_vehicles() \
		and first.count_pedestrians() == second.count_pedestrians()
	check("determinism: the same seed replays identically", same_hash)
	check("determinism: population counts match", same_counts)

	var other = make_sim(options.duplicate())
	other.reset(9)
	other.populate(8.0)
	for index in 600:
		other.step(FIXED_DT, Vector2(90, 60), 8.0)
	check("determinism: a different seed diverges", other.state_hash() != first.state_hash())

	var replay_route: Dictionary = first.graph.route("n00", "n32")
	var repeat_route: Dictionary = second.graph.route("n00", "n32")
	check("determinism: routing is stable", replay_route.arcs == repeat_route.arcs
		and replay_route.lanes == repeat_route.lanes)
	replay_summary = {"replay": same_hash, "counts": same_counts,
		"hash": first.state_hash(), "vehicles": first.count_vehicles(),
		"pedestrians": first.count_pedestrians(), "ticks": 600}
	_finish("determinism")
	return replay_summary


# --- Benchmark --------------------------------------------------------------

func benchmark_checks() -> Dictionary:
	var sim = make_sim({"max_vehicles": 220, "max_pedestrians": 300, "seed": 11,
		"detail_radius": 900.0, "far_radius": 1200.0, "cull_radius": 1500.0})
	if sim == null:
		return {"attempted": true, "passed": false}
	sim.populate(8.0)
	var vehicles: int = sim.count_vehicles()
	var walkers: int = sim.count_pedestrians()
	var ticks := 240
	var started := Time.get_ticks_msec()
	for index in ticks:
		sim.step(FIXED_DT, Vector2(90, 60), 8.0)
	var elapsed := Time.get_ticks_msec() - started
	var per_tick := float(elapsed) / float(ticks)
	var updates := (vehicles + walkers) * ticks
	var per_update_us := float(elapsed) * 1000.0 / float(maxi(1, updates))
	var passed := elapsed < int(BENCHMARK_BUDGET_MS) and vehicles > 50 and walkers > 50
	check("benchmark: the synthetic city reaches a useful population",
		vehicles > 50 and walkers > 50)
	check("benchmark: %d agents x %d ticks under %.0f ms (observed %d ms)"
		% [vehicles + walkers, ticks, BENCHMARK_BUDGET_MS, elapsed], passed)
	_finish("benchmark")
	return {"attempted": true, "passed": passed, "vehicles": vehicles,
		"pedestrians": walkers, "ticks": ticks, "elapsed_ms": elapsed,
		"ms_per_tick": per_tick, "us_per_agent_update": per_update_us,
		"budget_ms": BENCHMARK_BUDGET_MS, "final_vehicles": sim.count_vehicles(),
		"final_pedestrians": sim.count_pedestrians()}


# --- Report -----------------------------------------------------------------

func _write_report(report: Dictionary) -> void:
	var target := ProjectSettings.globalize_path("res://").path_join("../../outputs/traffic_sim/report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		push_error("Could not write " + target)
		return
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	print("Report: " + target)
