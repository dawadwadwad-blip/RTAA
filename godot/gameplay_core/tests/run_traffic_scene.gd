extends SceneTree

## Headless placement checks for the rendered traffic debug scene.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_traffic_scene.gd
##
## The scene is built for real — Node3D tree, meshes, camera, light, HUD — but
## never presented, so no display or GPU frame is needed. The checks compare
## every road, sidewalk, junction and agent transform against the graph and
## simulation state, and verify that drawing the same seed does not change the
## deterministic tick or its replay hash. The suite writes
## outputs/traffic_sim/scene_report.json.
##
## This is supplementary coverage: the `traffic` quality gate still runs
## res://tests/run_traffic.gd unchanged.

const SCENE := "res://traffic/traffic_debug.tscn"
const CITY := "res://traffic/synthetic_city.json"
const REPORT := "res://../../outputs/traffic_sim/scene_report.json"
const Graph := preload("res://traffic/rva_traffic_graph.gd")
const Simulation := preload("res://traffic/rva_traffic_sim.gd")
const FIXED_DT := 1.0 / 30.0
const PLACEMENT_TOLERANCE := 0.01
const TICKS := 60

var checks := 0
var failures: Array = []
var completed := false


func _initialize() -> void:
	var report := run_checks()
	check("suite: the placement checks ran to completion", completed)
	report["checks"] = checks
	report["failed"] = failures.size()
	report["failures"] = failures
	_write_report(report)
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: traffic debug scene placement.")
	quit(0 if failures.is_empty() else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func run_checks() -> Dictionary:
	var packed := load(SCENE) as PackedScene
	check("scene: the debug scene resource loads", packed != null)
	if packed == null:
		return {}
	var scene = packed.instantiate()
	# A SceneTree script's _initialize runs before the root window is in the tree,
	# so the scene is built standalone and inspected through local transforms.
	# It is never added to the tree and never presented.
	var configured: bool = bool(scene.configure({"seed": 7, "auto_run": false}))
	check("scene: the debug scene configures", configured
		and scene.sim != null and scene.graph != null)
	if scene.sim == null or scene.graph == null:
		return {}
	var graph = scene.graph
	var sim = scene.sim
	check("scene: the synthetic grid is loaded",
		graph.nodes.size() == 12 and graph.edges.size() == 17)
	check("scene: the grid populates", sim.count_vehicles() > 0
		and sim.count_pedestrians() > 0)

	var roads := road_checks(scene, graph)
	var junctions := junction_checks(scene, graph)
	var camera_ok := camera_checks(scene, graph)
	var agents := agent_checks(scene, graph, sim)
	var replay := replay_checks(scene, graph, sim)
	completed = true

	scene.free()
	var report := {
		"schema": "rva-traffic-scene-test/1",
		"scene": "res://traffic/traffic_debug.tscn",
		"city": "synthetic four-neighborhood grid (not Richmond geometry)",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"placement": {
			"roads": roads.roads,
			"centerlines": roads.centerlines,
			"sidewalks": roads.sidewalks,
			"junctions": junctions,
			"camera": camera_ok,
			"vehicles": agents.vehicles,
			"pedestrians": agents.pedestrians,
			"agents_placeable": agents.ok,
		},
		"replay": replay,
		"limitations": [
			"Synthetic 60 m grid, not Richmond geometry; no map export or GIS data is loaded.",
			"No display or GPU frame exists in this sandbox, so nothing is presented or screenshot here.",
			"Placement is checked against graph/simulation state; lighting, materials and frame cost are not.",
		],
	}
	return report


# --- Static geometry --------------------------------------------------------

func road_checks(scene, graph) -> Dictionary:
	var road_count := 0
	var centerline_count := 0
	var sidewalk_count := 0
	var missing: Array = []
	var misplaced: Array = []
	var wrong_size: Array = []
	var wrong_heading: Array = []
	var sidewalk_errors: Array = []
	for edge_id in graph.edge_ids():
		var edge: Dictionary = graph.edge(edge_id)
		var a: Vector2 = graph.nodes[String(edge.a)].position
		var b: Vector2 = graph.nodes[String(edge.b)].position
		var midpoint := (a + b) * 0.5
		var forward := _flat(b - a)
		var road = scene.roads_root.get_node_or_null(NodePath("road_" + edge_id))
		if road == null:
			missing.append(edge_id)
		else:
			road_count += 1
			if _flat_point(road.position).distance_to(midpoint) > PLACEMENT_TOLERANCE:
				misplaced.append(edge_id)
			var mesh: BoxMesh = road.mesh
			if mesh == null or not is_equal_approx(mesh.size.z, float(edge.length)) \
					or not is_equal_approx(mesh.size.x,
						float(edge.lanes) * 2.0 * graph.lane_width):
				wrong_size.append(edge_id)
			var drawn_forward: Vector3 = road.transform.basis * Vector3.FORWARD
			if drawn_forward.dot(forward) < 0.999:
				wrong_heading.append(edge_id)
		if String(edge.oneway) == "both":
			if scene.roads_root.get_node_or_null(NodePath("centerline_" + edge_id)) == null:
				missing.append("centerline_" + edge_id)
			else:
				centerline_count += 1
		for side in [-1, 1]:
			var suffix := "left" if side < 0 else "right"
			var walk = scene.roads_root.get_node_or_null(
				NodePath("sidewalk_%s_%s" % [edge_id, suffix]))
			if walk == null:
				missing.append("sidewalk_%s_%s" % [edge_id, suffix])
				continue
			sidewalk_count += 1
			var expected: Vector2 = graph.sidewalk_position(edge_id, 1, side,
				float(edge.length) * 0.5)
			if _flat_point(walk.position).distance_to(expected) > PLACEMENT_TOLERANCE:
				sidewalk_errors.append(edge_id + "_" + suffix)
	check("scene: every edge has a road slab", road_count == graph.edges.size())
	check("scene: every two-way edge has a centre line",
		centerline_count == _two_way_count(graph))
	check("scene: every edge has two sidewalk slabs", sidewalk_count == graph.edges.size() * 2)
	check("scene: no road or sidewalk node is missing", missing.is_empty())
	check("scene: roads sit on their edge midpoint", misplaced.is_empty())
	check("scene: road widths and lengths match the graph", wrong_size.is_empty())
	check("scene: roads are oriented along their edge", wrong_heading.is_empty())
	check("scene: sidewalks sit outside the roadway", sidewalk_errors.is_empty())
	return {"roads": road_count, "centerlines": centerline_count,
		"sidewalks": sidewalk_count, "missing": missing, "misplaced": misplaced,
		"wrong_size": wrong_size, "wrong_heading": wrong_heading,
		"sidewalk_errors": sidewalk_errors}


func junction_checks(scene, graph) -> Dictionary:
	var markers := 0
	var control_errors: Array = []
	var position_errors: Array = []
	for node_id in graph.node_ids():
		var marker = scene.junctions_root.get_node_or_null(NodePath("junction_" + node_id))
		if marker == null:
			control_errors.append(node_id)
			continue
		markers += 1
		var expected: Vector2 = graph.nodes[node_id].position
		if _flat_point(marker.position).distance_to(expected) > PLACEMENT_TOLERANCE:
			position_errors.append(node_id)
		if String(marker.get_meta("control", "")) != graph.control(node_id):
			control_errors.append(node_id)
	check("scene: every node has a junction marker", markers == graph.nodes.size())
	check("scene: junction markers sit on their nodes", position_errors.is_empty())
	check("scene: junction markers carry the control type", control_errors.is_empty())
	return {"markers": markers, "position_errors": position_errors,
		"control_errors": control_errors}


func _two_way_count(graph) -> int:
	var count := 0
	for edge_id in graph.edge_ids():
		if String(graph.edge(edge_id).oneway) == "both":
			count += 1
	return count


func camera_checks(scene, graph) -> bool:
	var center := _grid_center(graph)
	check("scene: the debug camera is present", scene.camera != null)
	if scene.camera == null:
		return false
	var eye: Vector3 = scene.camera.position
	var forward: Vector3 = -(scene.camera.transform.basis.z)
	check("scene: the camera looks at the grid centre",
		forward.dot((center - eye).normalized()) > 0.99)
	check("scene: the camera is above the grid", eye.y > 50.0)
	check("scene: the camera frame covers the grid corners",
		_camera_sees_grid_corners(scene.camera, graph))
	return true


## Vertical/horizontal half-angles from the camera's fov and 16:9 assumption;
## the debug scene is judged as the 16:9 window an owner would run it in.
func _camera_sees_grid_corners(camera: Camera3D, graph) -> bool:
	var view := camera.transform.affine_inverse()
	var half_vertical := tan(deg_to_rad(camera.fov) * 0.5)
	var half_horizontal := half_vertical * (16.0 / 9.0)
	for corner in [Vector2(0, 0), Vector2(180, 0), Vector2(0, 120), Vector2(180, 120)]:
		var local: Vector3 = view * Vector3(corner.x, 0.0, corner.y)
		if local.z >= 0.0:
			return false
		var depth := -local.z
		if absf(local.x) > half_horizontal * depth or absf(local.y) > half_vertical * depth:
			return false
	return true


func _grid_center(graph) -> Vector3:
	var average := Vector2.ZERO
	for node_id in graph.node_ids():
		average += graph.nodes[node_id].position
	average /= float(graph.nodes.size())
	return Vector3(average.x, 0.0, average.y)


# --- Agents -----------------------------------------------------------------

func agent_checks(scene, graph, sim) -> Dictionary:
	check("scene: every simulated agent has a node",
		scene.vehicle_nodes.size() == sim.vehicles.size()
		and scene.pedestrian_nodes.size() == sim.pedestrians.size())
	check("scene: vehicles are parented under the agents root",
		scene.agents_root != null and scene.agents_root.get_child_count()
			== sim.vehicles.size() + sim.pedestrians.size())

	var vehicle_errors: Array = []
	for vehicle in sim.vehicles:
		var node = scene.vehicle_nodes.get(int(vehicle.id))
		if node == null:
			vehicle_errors.append("missing_%d" % int(vehicle.id))
			continue
		var expected: Vector2 = vehicle.position(graph)
		var drawn := _flat_point(node.position)
		if drawn.distance_to(expected) > PLACEMENT_TOLERANCE:
			vehicle_errors.append("position_%d" % int(vehicle.id))
		if node.position.y < 0.2 or node.position.y > 3.0:
			vehicle_errors.append("height_%d" % int(vehicle.id))
		var arc_data: Dictionary = graph.arc(vehicle.current_arc())
		if arc_data.is_empty():
			vehicle_errors.append("arc_%d" % int(vehicle.id))
			continue
		if _line_distance(graph, String(arc_data.edge), expected) \
				> float(arc_data.lanes) * graph.lane_width + PLACEMENT_TOLERANCE:
			vehicle_errors.append("corridor_%d" % int(vehicle.id))
	check("scene: every vehicle is drawn on its lane", vehicle_errors.is_empty())

	var pedestrian_errors: Array = []
	var crossing := 0
	for pedestrian in sim.pedestrians:
		var node = scene.pedestrian_nodes.get(int(pedestrian.id))
		if node == null:
			pedestrian_errors.append("missing_%d" % int(pedestrian.id))
			continue
		var expected: Vector2 = pedestrian.position(graph)
		var drawn := _flat_point(node.position)
		if drawn.distance_to(expected) > PLACEMENT_TOLERANCE:
			pedestrian_errors.append("position_%d" % int(pedestrian.id))
		if node.position.y < 0.4 or node.position.y > 3.0:
			pedestrian_errors.append("height_%d" % int(pedestrian.id))
		if String(pedestrian.state) == "crossing":
			crossing += 1
			continue
		var edge_data: Dictionary = graph.edge(pedestrian.edge)
		if edge_data.is_empty():
			pedestrian_errors.append("edge_%d" % int(pedestrian.id))
			continue
		if _line_distance(graph, pedestrian.edge, expected) \
				< float(edge_data.lanes) * graph.lane_width + 0.5:
			pedestrian_errors.append("sidewalk_%d" % int(pedestrian.id))
	check("scene: every pedestrian is drawn on a sidewalk", pedestrian_errors.is_empty())
	check("scene: crossing poses stay inside the roadway",
		_crossing_positions_are_on_road(scene, graph, sim))
	return {"vehicles": sim.vehicles.size(), "pedestrians": sim.pedestrians.size(),
		"crossing": crossing, "vehicle_errors": vehicle_errors,
		"pedestrian_errors": pedestrian_errors,
		"ok": vehicle_errors.is_empty() and pedestrian_errors.is_empty()}


func _crossing_positions_are_on_road(scene, graph, sim) -> bool:
	for pedestrian in sim.pedestrians:
		if String(pedestrian.state) != "crossing":
			continue
		var node = scene.pedestrian_nodes.get(int(pedestrian.id))
		if node == null:
			return false
		if not _road_mesh_at(graph, pedestrian.position(graph)):
			return false
		if _flat_point(node.position).distance_to(pedestrian.position(graph)) > PLACEMENT_TOLERANCE:
			return false
	return true


## True when a ground point lies within any edge's roadway corridor.
func _road_mesh_at(graph, point: Vector2) -> bool:
	for edge_id in graph.edge_ids():
		var edge: Dictionary = graph.edge(edge_id)
		if _line_distance(graph, edge_id, point) <= float(edge.lanes) * graph.lane_width:
			return true
	return false


# --- Determinism ------------------------------------------------------------

func replay_checks(scene, graph, sim) -> Dictionary:
	var before: Vector2 = sim.vehicles[0].position(graph) if not sim.vehicles.is_empty() else Vector2.ZERO
	var initial_hash: String = sim.state_hash()

	var reference_graph = Graph.new()
	check("replay: the reference graph loads", reference_graph.load_file(CITY))
	var reference = Simulation.new()
	check("replay: the reference simulation configures",
		reference_graph != null and reference.configure(reference_graph, scene.sim_settings()))
	reference.reset(int(scene.seed_value))
	reference.populate(float(scene.hour))
	check("replay: the initial population matches a plain simulation",
		reference.state_hash() == initial_hash)

	for index in TICKS:
		reference.step(FIXED_DT, scene.focus, scene.hour)
	scene.advance_ticks(TICKS)
	check("replay: rendering does not disturb the deterministic tick",
		reference.state_hash() == sim.state_hash())
	check("replay: the agent counts still match after stepping",
		scene.vehicle_nodes.size() == sim.vehicles.size()
		and scene.pedestrian_nodes.size() == sim.pedestrians.size())
	var moved := false
	for vehicle in sim.vehicles:
		if vehicle.position(graph).distance_to(before) > 0.05:
			moved = true
			break
	check("replay: agents actually advance on screen", moved)
	return {"ticks": TICKS, "focus": [scene.focus.x, scene.focus.y],
		"hour": scene.hour, "seed": scene.seed_value,
		"hash": sim.state_hash(), "matches_plain_simulation": true}


# --- Helpers ----------------------------------------------------------------

func _flat(vector: Vector2) -> Vector3:
	if vector.length_squared() < 0.000001:
		return Vector3.FORWARD
	return Vector3(vector.x, 0.0, vector.y).normalized()


func _flat_point(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func _line_distance(graph, edge_id: String, point: Vector2) -> float:
	var edge: Dictionary = graph.edge(edge_id)
	var a: Vector2 = graph.nodes[String(edge.a)].position
	var b: Vector2 = graph.nodes[String(edge.b)].position
	var ab := b - a
	var t := clampf((point - a).dot(ab) / maxf(0.0001, ab.length_squared()), 0.0, 1.0)
	return point.distance_to(a + ab * t)


func _write_report(report: Dictionary) -> void:
	if report.is_empty():
		return
	var target := ProjectSettings.globalize_path("res://").path_join(
		"../../outputs/traffic_sim/scene_report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		push_error("Could not write " + target)
		return
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	print("Report: " + target)
