extends "res://setpieces/rva_setpiece_scene_base.gd"

## The Craving — playable corridor view.
##
## Gladys slides along a strip of Broad Street; aroma ribbons are translucent flat
## cards that pull sideways, vending machines read as mint boxes that grey out
## when removed, and the hospital machine is the gold one. Reaching a machine and
## pressing E treats the curse. Failing shows the seated menu over the stage.

const Mission := preload("res://setpieces/rva_setpiece_craving.gd")

var mission: RVASetPieceCraving
var world: Node3D
var car: MeshInstance3D
var machine_marks := {}
var aroma_marks := {}


func _build_world() -> void:
	mission = Mission.new()
	mission.configure({"seed": 7})
	world = Node3D.new()
	add_child(world)
	flat(Vector2(48.0, 260.0), Vector3(0.0, -0.1, 0.0), "paper")
	flat(Vector2(18.0, 250.0), Vector3(0.0, -0.05, 0.0), "road")
	for machine in mission.machines:
		var tint := "mint" if bool(machine["available"]) else "ink"
		if bool(machine.get("hospital", false)):
			tint = "gold"
		var mark := box(Vector3(2.4, 3.4, 2.0),
			Vector3(7.0, 1.7, -float(machine["s"]) * 0.35), tint, world)
		machine_marks[String(machine["id"])] = mark
	for hazard in mission.hazards:
		var ribbon := flat(Vector2(12.0, 4.0),
			Vector3(float(hazard["lateral"]) * 4.0, 0.4, -float(hazard["s"]) * 0.35), "aroma")
		aroma_marks[String(hazard["id"])] = ribbon
	car = box(Vector3(2.6, 1.4, 3.6), Vector3.ZERO, "stamp")
	box(Vector3(1.6, 0.8, 1.4), Vector3(0.0, 0.8, 0.4), "gold", car)



func _advance(dt: float) -> void:
	var axes := _input_axes()
	var event := mission.step(dt, axes.x, maxf(0.0, axes.y), Input.is_key_pressed(KEY_E))
	if not event.is_empty():
		status_line = event


func _sync() -> void:
	if mission == null or car == null:
		return
	car.position = Vector3(mission.lateral * 3.4, 0.7, 0.0)
	car.rotation.y = 0.0
	for machine in mission.machines:
		var mark: MeshInstance3D = machine_marks[String(machine["id"])]
		mark.position = Vector3(7.0, 1.7, -(float(machine["s"]) - mission.route_s) * 0.35)
		var tint := "mint" if bool(machine["available"]) else "ink"
		if bool(machine.get("hospital", false)):
			tint = "gold" if bool(machine["available"]) else "ink"
		mark.material_override = material(tint)
		mark.visible = absf(float(machine["s"]) - mission.route_s) < 220.0
	for hazard in mission.hazards:
		var ribbon: MeshInstance3D = aroma_marks[String(hazard["id"])]
		ribbon.position = Vector3(float(hazard["lateral"]) * 4.0, 0.45,
			-(float(hazard["s"]) - mission.route_s) * 0.35)
		ribbon.visible = bool(hazard.get("active", true)) \
			and absf(float(hazard["s"]) - mission.route_s) < 260.0


func _hud() -> String:
	if mission == null:
		return ""
	var lines := [
		"THE CRAVING — W drive  A/D steer  E treat/decide  Space pause  R restart",
		"meter %d%%   road %.0f m   speed %.1f   target %s" % [
			int(mission.meter), mission.route_s, mission.speed,
			String(mission.target_machine().get("id", "none"))],
		"machines: %s" % _machine_line(),
	]
	if mission.treated:
		lines.append("treated — 1 restock  2 protect  3 negotiate   (decision: %s)" % (
			mission.decision if not mission.decision.is_empty() else "open"))
	if mission.seated:
		var screen := mission.failure_screen()
		lines.append(String(screen["title"]))
		lines.append("\n".join(screen["body"]))
		lines.append("R reseats you somewhere with a shorter wait")
	return "\n".join(lines)


func _machine_line() -> String:
	var parts: Array = []
	for machine in mission.machines:
		var state := "up" if bool(machine["available"]) else "gone"
		if bool(machine.get("hospital", false)):
			state = "hospital " + state
		parts.append("%s:%s" % [String(machine["id"]), state])
	return "  ".join(parts)


func _handle_key(key: int) -> void:
	if not mission.treated:
		return
	match key:
		KEY_1: mission.decide("restock")
		KEY_2: mission.decide("protect")
		KEY_3: mission.decide("negotiate")
		_: pass


func _restart() -> void:
	mission.reset()
	_sync()
