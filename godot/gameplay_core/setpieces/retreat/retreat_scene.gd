extends "res://setpieces/rva_setpiece_scene_base.gd"

## The Donor Retreat — playable rafting view.
##
## The authored river is drawn as flat bands inside a river root; each frame the
## root slides so the raft stays framed and the route scrolls past. The flood is a
## stack of wave silhouettes behind the raft. The mission object and every input
## call are the same ones the headless suite drives.

const Mission := preload("res://setpieces/rva_setpiece_retreat.gd")

var mission: RVASetPieceRetreat
var river: Node3D
var raft: MeshInstance3D
var flood_bands: Array = []
var worker_marks := {}
var rock_marks := {}
var gate_mark: MeshInstance3D


func _build_world() -> void:
	mission = Mission.new()
	mission.configure({"seed": 7})
	river = Node3D.new()
	add_child(river)
	for index in range(0, int(mission.route.length()) - 10, 10):
		var point := mission.route.point_at(float(index))
		var tangent := mission.route.tangent_at(float(index))
		var band := flat(Vector2(15.0, 11.0), Vector3(point.x, -0.05, point.y), "river",
			-tangent.angle())
		reparent_to_river(band)
	for index in 5:
		var band := flat(Vector2(27.0, 3.2), Vector3(0.0, 0.2 + 0.1 * index, 0.0), "wave")
		reparent_to_river(band)
		flood_bands.append(band)
	for worker in mission.coworkers:
		var point := mission.route.position_at(float(worker["s"]), float(worker["lateral"]))
		var mark := box(Vector3(1.1, 1.1, 1.1), Vector3(point.x, 0.6, point.y), "foam", river)
		worker_marks[String(worker["id"])] = mark
	for obstacle in mission.obstacles:
		var point := mission.route.position_at(float(obstacle["s"]), float(obstacle["lateral"]))
		rock_marks[String(obstacle["id"])] = box(Vector3(2.4, 1.9, 2.4),
			Vector3(point.x, 0.95, point.y), "ink", river)
	var gate := mission.route.point_at(mission.finish_distance())
	gate_mark = box(Vector3(11.0, 4.5, 1.4), Vector3(gate.x, 2.2, gate.y), "mint", river)
	raft = box(Vector3(3.0, 0.6, 4.6), Vector3.ZERO, "stamp")
	box(Vector3(1.2, 0.5, 1.2), Vector3(0.0, 0.5, -0.6), "gold", raft)


func reparent_to_river(node: MeshInstance3D) -> void:
	var world := node.position
	node.get_parent().remove_child(node)
	river.add_child(node)
	node.position = world


func _advance(dt: float) -> void:
	var axes := _input_axes()
	var interact := Input.is_key_pressed(KEY_E)
	var event := mission.step(dt, axes.x, maxf(0.0, axes.y), interact)
	if not event.is_empty():
		status_line = event


func _sync() -> void:
	if mission == null or raft == null:
		return
	var point := mission.route.position_at(mission.raft_s, mission.raft_lateral)
	var tangent := mission.route.tangent_at(mission.raft_s)
	river.position = Vector3(0.0, 0.0, 0.0)
	raft.position = Vector3(0.0, 0.35, 0.0)
	raft.rotation.y = -tangent.angle()
	for index in flood_bands.size():
		var distance := mission.flood_s + float(index) * 1.6
		var flood_point := mission.route.point_at(distance)
		var band: MeshInstance3D = flood_bands[index]
		band.position = Vector3(flood_point.x - point.x, 0.12 + 0.1 * index, flood_point.y - point.y)
	for worker in mission.coworkers:
		var mark: MeshInstance3D = worker_marks[String(worker["id"])]
		var spot := mission.route.position_at(float(worker["s"]), float(worker["lateral"]))
		mark.position = Vector3(spot.x - point.x, 0.6, spot.y - point.y)
		mark.visible = not bool(worker["rescued"])
	for obstacle in mission.obstacles:
		var mark: MeshInstance3D = rock_marks[String(obstacle["id"])]
		var spot := mission.route.position_at(float(obstacle["s"]), float(obstacle["lateral"]))
		mark.position = Vector3(spot.x - point.x, 0.95, spot.y - point.y)
		mark.visible = not bool(obstacle.get("hit", false))
	var gate_spot := mission.route.point_at(mission.finish_distance())
	gate_mark.position = Vector3(gate_spot.x - point.x, 2.2, gate_spot.y - point.y)
	gate_mark.visible = mission.gate_ready


func _hud() -> String:
	if mission == null:
		return ""
	var lines := [
		"THE DONOR RETREAT — A/D steer  W paddle  E rescue/lever  Space pause  R restart",
		"river %.0f / %.0f m   flood %.0f m   margin %.0f m   speed %.1f" % [
			mission.raft_s, mission.finish_distance(), mission.flood_s,
			mission.flood_ahead_by(), mission.speed],
		"crew %d/%d rescued   synergy %d   bumps %d   section %s" % [
			mission.rescued_count(), mission.coworkers.size(), mission.synergy,
			mission.collisions, String(mission.section().get("name", ""))],
	]
	if mission.core.status == "completed":
		lines.append("GATE RESULT: %s — Shockoe Bottom %s" % [mission.outcome,
			"dry" if mission.is_timely() else "flooded"])
	elif mission.core.status == "failed":
		lines.append("FAILED: %s — R restarts, E recovers at the last anchor" % mission.core.reason)
	else:
		lines.append("objective: reach the floodgate and throw the lever")
	return "\n".join(lines)


func _handle_key(key: int) -> void:
	if key == KEY_E and mission.core.status == "failed":
		mission.recover()
		status_line = "recovered at the last anchor"


func _restart() -> void:
	mission.reset()
	_sync()
