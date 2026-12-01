class_name RVATrafficDebugScene
extends Node3D

## Rendered debug view of the synthetic traffic grid.
##
##   godot --path godot/gameplay_core res://traffic/traffic_debug.tscn
##
## The scene draws the road slabs, sidewalks, junction markers, cars and
## pedestrians straight from simulation state every fixed 30 Hz tick. It only
## reads that state: no transform, spawn or signal decision is written back, so
## the deterministic suite and its replay hash are untouched. Placement is
## checked headlessly by res://tests/run_traffic_scene.gd.
##
## Controls: Space pauses/resumes, R reseeds the simulation.
## This is a synthetic grid for inspecting behaviour, not Richmond geometry.

const Graph := preload("res://traffic/rva_traffic_graph.gd")
const Simulation := preload("res://traffic/rva_traffic_sim.gd")

const CITY := "res://traffic/synthetic_city.json"
const FIXED_DT := 1.0 / 30.0
const MAX_SUBSTEPS := 6
const ROAD_Y := -0.06
const ROAD_THICKNESS := 0.12
const SIDEWALK_WIDTH := 1.2
const CAR_HEIGHT := 1.4
const PED_HEIGHT := 1.7
const DISTRICT_COLORS := {
	"church_hill": Color(0.42, 0.44, 0.40),
	"shockoe_bottom": Color(0.38, 0.40, 0.45),
	"downtown": Color(0.33, 0.35, 0.39),
	"carytown": Color(0.45, 0.41, 0.35),
}

@export var seed_value := 7
@export var max_vehicles := 48
@export var max_pedestrians := 60
@export var hour := 8.0
@export var focus := Vector2(90.0, 60.0)
@export var auto_run := true

var graph
var sim
var options := {}
var roads_root: Node3D
var junctions_root: Node3D
var agents_root: Node3D
var camera: Camera3D
var hud: Label

var vehicle_nodes := {}
var pedestrian_nodes := {}

var _accum := 0.0
var _car_mesh: BoxMesh
var _ped_mesh: BoxMesh
var _car_material: StandardMaterial3D
var _ped_material: StandardMaterial3D


func _ready() -> void:
	if sim == null:
		configure({"seed": seed_value, "auto_run": auto_run})


## Builds the graph, simulation, static geometry, camera and first agent pass.
## Safe to call once from _ready or directly from a test with auto_run off.
func configure(settings: Dictionary = {}) -> bool:
	var merged := {
		"seed": seed_value,
		"max_vehicles": max_vehicles,
		"max_pedestrians": max_pedestrians,
		"hour": hour,
		"focus": focus,
		"auto_run": auto_run,
		"detail_radius": 400.0,
		"far_radius": 600.0,
		"cull_radius": 900.0,
	}
	for key in settings:
		merged[key] = settings[key]
	seed_value = int(merged.seed)
	max_vehicles = int(merged.max_vehicles)
	max_pedestrians = int(merged.max_pedestrians)
	hour = float(merged.hour)
	focus = merged.focus
	auto_run = bool(merged.auto_run)
	options = merged.duplicate(true)

	graph = Graph.new()
	if not graph.load_file(CITY):
		push_error("Traffic debug scene: " + graph.error)
		return false
	sim = Simulation.new()
	if not sim.configure(graph, sim_settings()):
		push_error("Traffic debug scene: " + sim.error)
		return false
	sim.reset(seed_value)
	sim.populate(hour)

	_build_environment()
	_build_roads()
	_build_camera()
	_build_hud()
	_sync_agents()
	_update_hud()
	return true


## The subset of options the simulation itself accepts, without scene-only keys.
func sim_settings() -> Dictionary:
	return {
		"max_vehicles": int(options.max_vehicles),
		"max_pedestrians": int(options.max_pedestrians),
		"detail_radius": float(options.detail_radius),
		"far_radius": float(options.far_radius),
		"cull_radius": float(options.cull_radius),
	}


func _process(delta: float) -> void:
	if not auto_run or sim == null:
		return
	_accum += minf(delta, 0.25)
	var steps := 0
	while _accum >= FIXED_DT and steps < MAX_SUBSTEPS:
		_accum -= FIXED_DT
		steps += 1
		_step_sim()
	if steps == MAX_SUBSTEPS:
		_accum = 0.0


## Advances exactly `count` deterministic ticks, independent of frame time.
func advance_ticks(count: int) -> void:
	for index in count:
		_step_sim()


func _step_sim() -> void:
	if sim == null:
		return
	sim.step(FIXED_DT, focus, hour)
	_sync_agents()
	_update_hud()


func reset_scene(new_seed: int = -1) -> void:
	if sim == null:
		return
	if new_seed >= 0:
		seed_value = new_seed
	sim.reset(seed_value)
	sim.populate(hour)
	_accum = 0.0
	_sync_agents()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_SPACE:
			auto_run = not auto_run
			_update_hud()
		KEY_R:
			reset_scene()


# --- Static geometry --------------------------------------------------------

func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	light.light_energy = 1.1
	add_child(light)
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.09, 0.11, 0.14)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.62, 0.72)
	environment.ambient_light_energy = 0.8
	world.environment = environment
	add_child(world)


func _build_roads() -> void:
	roads_root = Node3D.new()
	roads_root.name = "Roads"
	add_child(roads_root)
	junctions_root = Node3D.new()
	junctions_root.name = "Junctions"
	add_child(junctions_root)

	for edge_id in graph.edge_ids():
		var edge: Dictionary = graph.edge(edge_id)
		var a: Vector2 = graph.nodes[String(edge.a)].position
		var b: Vector2 = graph.nodes[String(edge.b)].position
		var midpoint := (a + b) * 0.5
		var forward := _flat(b - a)
		var width: float = float(edge.lanes) * 2.0 * graph.lane_width
		var color: Color = DISTRICT_COLORS.get(String(edge.district),
			Color(0.36, 0.38, 0.40))
		_add_slab("road_" + edge_id, roads_root,
			Vector3(midpoint.x, ROAD_Y, midpoint.y),
			Vector3(width, ROAD_THICKNESS, float(edge.length)), forward, color)
		if String(edge.oneway) == "both":
			_add_slab("centerline_" + edge_id, roads_root,
				Vector3(midpoint.x, 0.01, midpoint.y),
				Vector3(0.14, 0.02, maxf(1.0, float(edge.length) - 1.0)), forward,
				Color(0.78, 0.74, 0.46))
		for side in [-1, 1]:
			var walk: Vector2 = graph.sidewalk_position(edge_id, 1, side, float(edge.length) * 0.5)
			_add_slab("sidewalk_%s_%s" % [edge_id, "left" if side < 0 else "right"],
				roads_root, Vector3(walk.x, -0.02, walk.y),
				Vector3(SIDEWALK_WIDTH, 0.1, float(edge.length)), forward,
				Color(0.52, 0.52, 0.50))

	for node_id in graph.node_ids():
		var node: Dictionary = graph.nodes[node_id]
		var position: Vector2 = node.position
		var marker := _add_slab("junction_" + node_id, junctions_root,
			Vector3(position.x, 0.03, position.y), Vector3(7.0, 0.04, 7.0),
			Vector3.RIGHT, _junction_color(String(node.signal), String(node.stop)))
		marker.set_meta("control", graph.control(node_id))


func _add_slab(node_name: String, parent: Node3D, center: Vector3, size: Vector3,
		forward: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	node.material_override = material
	node.transform = Transform3D(Basis.looking_at(forward, Vector3.UP), center)
	parent.add_child(node)
	return node


func _junction_color(signal_id: String, stop: String) -> Color:
	if not signal_id.is_empty():
		return Color(0.25, 0.62, 0.78)
	if stop == "all":
		return Color(0.82, 0.48, 0.22)
	return Color(0.55, 0.56, 0.58)


func _build_camera() -> void:
	var center := _grid_center()
	camera = Camera3D.new()
	camera.name = "DebugCamera"
	camera.fov = 55.0
	camera.far = 2000.0
	var eye := center + Vector3(0.0, 150.0, 140.0)
	# Set the basis directly so the scene also builds outside the tree, which is
	# how the headless placement check exercises it.
	camera.transform = Transform3D(Basis.looking_at((center - eye).normalized(), Vector3.UP), eye)
	add_child(camera)
	if is_inside_tree():
		camera.current = true


func _grid_center() -> Vector3:
	var average := Vector2.ZERO
	for node_id in graph.node_ids():
		average += graph.nodes[node_id].position
	if graph.nodes.is_empty():
		return Vector3.ZERO
	average /= float(graph.nodes.size())
	return Vector3(average.x, 0.0, average.y)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	hud = Label.new()
	hud.name = "Status"
	hud.position = Vector2(16.0, 12.0)
	hud.add_theme_font_size_override("font_size", 15)
	hud.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96))
	hud.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	hud.add_theme_constant_override("shadow_offset_x", 1)
	hud.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(hud)


func _update_hud() -> void:
	if hud == null or sim == null:
		return
	hud.text = "Traffic debug — synthetic grid, not Richmond\n" \
		+ "seed %d   hour %04.1f   tick %d   %.1f s\n" % [seed_value, hour, sim.tick, sim.time] \
		+ "vehicles %d   pedestrians %d\n" % [sim.vehicles.size(), sim.pedestrians.size()] \
		+ ("running" if auto_run else "paused") + " — Space pause, R reseed"


# --- Agents -----------------------------------------------------------------

func _sync_agents() -> void:
	if agents_root == null:
		agents_root = Node3D.new()
		agents_root.name = "Agents"
		add_child(agents_root)
	if _car_mesh == null:
		_car_mesh = BoxMesh.new()
		_car_mesh.size = Vector3(1.8, CAR_HEIGHT, 4.4)
		_car_material = StandardMaterial3D.new()
		_car_material.albedo_color = Color(0.76, 0.26, 0.20)
		_car_material.roughness = 0.6
		_car_mesh.material = _car_material
		_ped_mesh = BoxMesh.new()
		_ped_mesh.size = Vector3(0.5, PED_HEIGHT, 0.5)
		_ped_material = StandardMaterial3D.new()
		_ped_material.albedo_color = Color(0.86, 0.80, 0.62)
		_ped_material.roughness = 0.9
		_ped_mesh.material = _ped_material

	var live_vehicles := {}
	for vehicle in sim.vehicles:
		var key := int(vehicle.id)
		live_vehicles[key] = true
		var node: MeshInstance3D = vehicle_nodes.get(key)
		if node == null:
			node = _make_agent_node("vehicle_%d" % key, _car_mesh)
			vehicle_nodes[key] = node
		_place_vehicle(node, vehicle)
	for key in vehicle_nodes.keys():
		if not live_vehicles.has(key):
			vehicle_nodes[key].queue_free()
			vehicle_nodes.erase(key)

	var live_pedestrians := {}
	for pedestrian in sim.pedestrians:
		var key := int(pedestrian.id)
		live_pedestrians[key] = true
		var node: MeshInstance3D = pedestrian_nodes.get(key)
		if node == null:
			node = _make_agent_node("pedestrian_%d" % key, _ped_mesh)
			pedestrian_nodes[key] = node
		_place_pedestrian(node, pedestrian)
	for key in pedestrian_nodes.keys():
		if not live_pedestrians.has(key):
			pedestrian_nodes[key].queue_free()
			pedestrian_nodes.erase(key)


func _make_agent_node(node_name: String, mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	agents_root.add_child(node)
	return node


func _place_vehicle(node: MeshInstance3D, vehicle) -> void:
	var point: Vector2 = vehicle.position(graph)
	var heading := float(graph.arc(vehicle.current_arc()).get("heading", 0.0))
	node.transform = Transform3D(Basis.looking_at(_flat_from_heading(heading), Vector3.UP),
		Vector3(point.x, CAR_HEIGHT * 0.5, point.y))


func _place_pedestrian(node: MeshInstance3D, pedestrian) -> void:
	var point: Vector2 = pedestrian.position(graph)
	var heading := _pedestrian_heading(pedestrian)
	node.transform = Transform3D(Basis.looking_at(_flat_from_heading(heading), Vector3.UP),
		Vector3(point.x, PED_HEIGHT * 0.5, point.y))


func _pedestrian_heading(pedestrian) -> float:
	if String(pedestrian.state) == "crossing":
		return (pedestrian.cross_to - pedestrian.cross_from).angle()
	var edge_data: Dictionary = graph.edge(pedestrian.edge)
	if edge_data.is_empty():
		return 0.0
	var a: Vector2 = graph.nodes[String(edge_data.a)].position
	var b: Vector2 = graph.nodes[String(edge_data.b)].position
	return ((b - a) * float(pedestrian.direction)).angle()


## Graph coordinates are x east, z south; Godot's ground plane uses the same
## axes, so a graph point maps to Vector3(x, height, z) without a swap.
func _flat(vector: Vector2) -> Vector3:
	if vector.length_squared() < 0.000001:
		return Vector3.FORWARD
	return Vector3(vector.x, 0.0, vector.y).normalized()


func _flat_from_heading(heading: float) -> Vector3:
	return Vector3(cos(heading), 0.0, sin(heading))
