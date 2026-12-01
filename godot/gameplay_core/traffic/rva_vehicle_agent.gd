class_name RVAVehicleAgent
extends RefCounted

## One ambient car or truck. It owns only motion state; the simulation supplies
## routes, leader gaps and junction permission. The controller is deliberately
## simple, GTA-III-era traffic: accelerate toward the lower of the segment speed
## and the safe speed for the gap ahead, brake for a red light or stop line, slow
## for turns, then hand off to the next arc at the junction.

const LENGTH := 4.4
const MAX_ACCEL := 3.0
const MAX_BRAKE := 6.5
const STOP_LINE := 1.6
const STOP_MARGIN := 0.5
const STOPPED_SPEED := 0.25
const TURN_SPEED := 5.5

var id := 0
var district := ""
var route: Array = []
var route_lanes: Array = []
var step_index := 0
var lane := 0
var distance := 0.0
var speed := 0.0
var odometer := 0.0
var wait_time := 0.0
var granted := false
var done := false
var arrived := false
var lod := "near"
var spawn_tick := 0
var blocked_ticks := 0


func configure(vehicle_id: int, path: Array, lanes: Array, start_lane: int, tick: int,
		home: String) -> void:
	id = vehicle_id
	route = path.duplicate()
	route_lanes = lanes.duplicate()
	step_index = 0
	lane = start_lane
	district = home
	spawn_tick = tick
	distance = 1.0
	speed = 0.0


func current_arc() -> String:
	if step_index < 0 or step_index >= route.size():
		return ""
	return String(route[step_index])


func next_arc() -> String:
	if step_index + 1 >= route.size():
		return ""
	return String(route[step_index + 1])


func remaining(graph) -> float:
	var arc_data: Dictionary = graph.arc(current_arc())
	return maxf(0.0, float(arc_data.get("length", 0.0)) - distance)


func position(graph) -> Vector2:
	var arc_id := current_arc()
	return graph.position_on(arc_id, lane, distance)


func heading(graph) -> float:
	var arc_data: Dictionary = graph.arc(current_arc())
	return float(arc_data.get("heading", 0.0))


func step(sim, dt: float) -> void:
	if done:
		return
	var graph = sim.graph
	var arc_id := current_arc()
	var arc_data: Dictionary = graph.arc(arc_id)
	if arc_data.is_empty():
		done = true
		return
	var left := float(arc_data.length) - distance
	var desired := float(arc_data.speed)
	if not next_arc().is_empty():
		var turn: String = graph.turn_kind(arc_id, next_arc())
		if turn != "straight" and left < 20.0:
			desired = minf(desired, TURN_SPEED)
	var gap: float = sim.leader_gap(self)
	if gap < INF and gap < 45.0:
		# Stop a car length plus a small buffer behind the leader, so a braking
		# follower never integrates into the body ahead of it.
		var safe := sqrt(2.0 * MAX_BRAKE * maxf(0.0, gap - (LENGTH + 1.5)))
		desired = minf(desired, safe)
	if not granted:
		sim.request_entry(self)
	# A grant is not permission to block the junction: hold at the line if the
	# downstream lane has filled since the light turned green.
	var cleared: bool = granted and bool(sim.entry_clear(self))
	if not cleared:
		var to_line := left - STOP_LINE
		if to_line < 30.0:
			desired = minf(desired, sqrt(2.0 * MAX_BRAKE * maxf(0.0, to_line)))
		blocked_ticks += 1
	else:
		blocked_ticks = 0
	var accel := clampf((desired - speed) * 2.0, -MAX_BRAKE, MAX_ACCEL)
	speed = maxf(0.0, speed + accel * dt)
	var next_distance := distance + speed * dt
	# A car that has not been cleared holds the stop line instead of rolling
	# through the junction when the integrator overshoots.
	if not cleared and next_distance >= float(arc_data.length) - STOP_MARGIN:
		distance = minf(float(arc_data.length) - STOP_MARGIN, distance)
		speed = 0.0
	else:
		distance = next_distance
	odometer += speed * dt
	if speed < STOPPED_SPEED:
		wait_time += dt
	else:
		wait_time = 0.0
	if distance >= float(arc_data.length):
		sim.cross_arc(self)
