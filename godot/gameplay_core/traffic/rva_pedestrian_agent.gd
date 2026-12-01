class_name RVAPedestrianAgent
extends RefCounted

## One ambient pedestrian. Peds follow sidewalk offsets on the graph's edges,
## turn at junctions and cross only when the signal (or, unsignalised, a traffic
## gap) allows it. Crossing is a short interpolated move across the corner, not a
## navmesh solve; that is the intended GTA-III-era fidelity for this layer.

const CROSS_TIME := 2.6

var id := 0
var district := ""
var edge := ""
var direction := 1
var side := 1
var along := 0.0
var speed := 1.35
var state := "walking"
var wait_time := 0.0
var stretches := 0
var next_edge := ""
var next_direction := 1
var next_side := 1
var cross_progress := 0.0
var cross_from := Vector2.ZERO
var cross_to := Vector2.ZERO
var done := false
var lod := "near"


func configure(ped_id: int, edge_id: String, travel: int, sidewalk_side: int,
		home: String, walk_speed: float = 1.35) -> void:
	id = ped_id
	edge = edge_id
	direction = travel
	side = sidewalk_side
	along = 0.5
	speed = walk_speed
	district = home
	state = "walking"


func position(graph) -> Vector2:
	if state == "crossing":
		return cross_from.lerp(cross_to, clampf(cross_progress, 0.0, 1.0))
	var edge_data: Dictionary = graph.edge(edge)
	if edge_data.is_empty():
		return Vector2.ZERO
	var length := float(edge_data.length)
	return graph.sidewalk_position(edge, direction, side, along if state == "walking" else length)


## Heading of the street the pedestrian will walk along after crossing. The walk
## phase is the green phase of that parallel axis.
func crossing_heading(graph) -> float:
	if next_edge.is_empty():
		return 0.0
	var start_node := String(graph.edge(next_edge).a) if next_direction > 0 else String(graph.edge(next_edge).b)
	var finish_node := String(graph.edge(next_edge).b) if next_direction > 0 else String(graph.edge(next_edge).a)
	var start: Vector2 = graph.nodes[start_node].position
	var finish: Vector2 = graph.nodes[finish_node].position
	return (finish - start).angle()


func step(sim, dt: float) -> void:
	if done:
		return
	match state:
		"walking":
			var edge_data: Dictionary = sim.graph.edge(edge)
			along += speed * dt
			if along >= float(edge_data.length):
				along = float(edge_data.length)
				sim.ped_reach_node(self)
		"waiting":
			wait_time += dt
			if sim.ped_may_cross(self):
				sim.ped_begin_crossing(self)
		"crossing":
			cross_progress = minf(1.0, cross_progress + dt / CROSS_TIME)
			if cross_progress >= 1.0:
				sim.ped_finish_crossing(self)
