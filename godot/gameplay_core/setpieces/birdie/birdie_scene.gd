extends "res://setpieces/rva_setpiece_scene_base.gd"

## Miss Birdie's House — playable view.
##
## One scene serves all three resolutions. In the review the keys 1-5 open each
## piece of evidence; C, F and M take the decision. Condemning stages the lawsuit:
## E sustains an objection, P files one injunction per phase. Relocating switches
## the same stage into a flatbed strip where the house must clear three posted
## heights and every waypoint before it can be delivered.

const Mission := preload("res://setpieces/rva_setpiece_birdie.gd")

var mission: RVASetPieceBirdie
var world: Node3D
var house: MeshInstance3D
var boss_figure: MeshInstance3D
var attack_quads: Array = []
var gate_bars: Array = []
var checkpoint_marks := {}


func _build_world() -> void:
	mission = Mission.new()
	mission.configure(Mission.default_options())
	world = Node3D.new()
	add_child(world)
	flat(Vector2(90.0, 26.0), Vector3(0.0, -0.1, 0.0), "paper")
	flat(Vector2(90.0, 8.0), Vector3(0.0, -0.05, 0.0), "road")
	boss_figure = box(Vector3(3.4, 5.0, 3.4), Vector3(0.0, 2.5, -12.0), "stamp")
	house = box(Vector3(6.0, 3.0, 6.0), Vector3(0.0, 1.5, 0.0), "brick")
	box(Vector3(6.6, 0.8, 6.6), Vector3(0.0, 3.3, 0.0), "ink", house)
	for index in 4:
		var quad := flat(Vector2(7.0, 1.1), Vector3(0.0, 3.0 + 0.4 * index, -6.0), "legal")
		attack_quads.append(quad)
	for gate in Mission.default_options()["clearances"]:
		var bar := box(Vector3(11.0, 0.5, 0.7), Vector3(0.0, 4.6, -float(gate["s"]) * 0.09), "ink", world)
		gate_bars.append(bar)
	for checkpoint in Mission.default_options()["haul_checkpoints"]:
		var mark := flat(Vector2(9.0, 2.4), Vector3(0.0, 0.05, -float(checkpoint["s"]) * 0.09), "mint")
		checkpoint_marks[String(checkpoint["id"])] = mark


func _advance(dt: float) -> void:
	match mission.mode:
		"boss":
			var action := ""
			var target := ""
			if Input.is_key_pressed(KEY_E):
				action = "evidence"
				target = mission.attack_name
			elif Input.is_key_pressed(KEY_P):
				action = "injunction"
			var event := mission.boss_step(dt, action, target)
			if not event.is_empty():
				status_line = event
		"relocation":
			var axes := _input_axes()
			var event := mission.haul_thrust(dt, axes.x, maxf(0.0, axes.y), axes.y < 0.0)
			if not event.is_empty():
				status_line = event
		_:
			pass


func _sync() -> void:
	if mission == null or house == null:
		return
	var relocating := mission.mode == "relocation"
	house.position = Vector3(mission.haul_lateral * 2.4 if relocating else 0.0, 1.5, 0.0)
	boss_figure.visible = mission.mode == "boss"
	for index in attack_quads.size():
		var quad: MeshInstance3D = attack_quads[index]
		quad.visible = mission.mode == "boss" and mission.pending_attack
		quad.position.z = -6.0 - float(index) * 0.9 - mission.telegraph * 2.0
		quad.position.y = 2.2 + 0.35 * index
	for index in gate_bars.size():
		var gate: Dictionary = Mission.default_options()["clearances"][index]
		var bar: MeshInstance3D = gate_bars[index]
		var offset := (float(gate["s"]) - mission.haul_s) * 0.09 if relocating else -float(gate["s"]) * 0.09
		bar.position = Vector3(0.0, 4.6, -offset)
		bar.visible = relocating
	for key in checkpoint_marks:
		var mark: MeshInstance3D = checkpoint_marks[key]
		mark.visible = relocating and not mission.checkpoints_passed.has(key)


func _hud() -> String:
	if mission == null:
		return ""
	var lines := ["MISS BIRDIE'S HOUSE — 1-5 evidence  C condemn  F refuse  M move  E objection  P injunction  R restart"]
	match mission.mode:
		"decision":
			var reviewed: Array = mission.reviewed.keys()
			lines.append("evidence reviewed %d/%d: %s" % [reviewed.size(),
				Mission.TOPICS.size(), ", ".join(reviewed)])
			lines.append("open: 1 alignment  2 statistics  3 birdie  4 objections  5 alternatives")
			if mission.all_reviewed():
				lines.append("decision ready: C condemn / F refuse / M relocate")
			else:
				lines.append("the decision stays closed until every piece is examined")
		"boss":
			lines.append("lawsuit phase %d   bureaucracy %.0f   standing %.0f   attack %s" % [
				mission.phase, mission.bureaucracy, mission.standing, mission.attack_name])
			lines.append("telegraph %.2fs — E sustains if the attack is named" % mission.telegraph)
		"relocation":
			lines.append("flatbed %.0f / %.0f m   speed %.1f   lateral %.1f   clearances %d/3" % [
				mission.haul_s, mission.relocation_route_length(), mission.haul_speed,
				mission.haul_lateral,
				3 - mission.clearance_hits])
			lines.append("waypoints %d/3   E delivers when parked at the destination" % mission.checkpoints_passed.size())
	if String(mission.outcome) != "":
		lines.append("OUTCOME: %s" % mission.outcome)
	elif mission.core.status == "failed":
		lines.append("FAILED: %s — R restarts the encounter" % mission.core.reason)
	return "\n".join(lines)


func _handle_key(key: int) -> void:
	if mission.mode == "decision":
		match key:
			KEY_1: mission.review("alignment")
			KEY_2: mission.review("statistics")
			KEY_3: mission.review("birdie")
			KEY_4: mission.review("objections")
			KEY_5: mission.review("alternatives")
			KEY_C: mission.decide("condemn")
			KEY_F: mission.decide("refuse")
			KEY_M: mission.decide("relocate")
			_: pass
	elif mission.mode == "relocation" and key == KEY_E:
		mission.deliver()


func _restart() -> void:
	mission.reset()
	_sync()
