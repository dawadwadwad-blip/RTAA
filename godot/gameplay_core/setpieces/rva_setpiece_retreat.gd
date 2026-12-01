class_name RVASetPieceRetreat
extends RefCounted

## The Donor Retreat — James River rafting with a pursuing flood.
##
## Fixed-step, input-driven, deterministic. The flood is a real pursuer with a
## position along the same route, not a countdown: slowing down, steering wide or
## spending time on a rescue all cost distance to it.
##
## Controls are two axes, so a replay and a keyboard produce identical results:
##   steer   -1..1   lateral movement, scaled by how much control speed gives
##   thrust   0..1   forward effort against the current
##   interact        attempt a rescue or throw the floodgate lever

const Core := preload("res://setpieces/rva_setpiece_core.gd")
const Route := preload("res://setpieces/rva_raft_route.gd")

const MAX_COLLISIONS := 3
const GATE_INTERACT_RANGE := 12.0
const RESCUE_RANGE := 9.0
const RESCUE_SECONDS := 2.4
const SYNERGY_PER_RESCUE := 14
const SYNERGY_PER_MISS := -6

var core: RVASetPiece
var route: RVARaftRoute
var sections: Array = []
var obstacles: Array = []
var coworkers: Array = []
var raft_s := 0.0
var raft_lateral := 0.0
var speed := 0.0
var flood_s := 0.0
var collisions := 0
var synergy := 60
var rescue_timer := 0.0
var rescue_target := ""
var gate_ready := false
var elapsed := 0.0
var last_event := ""
var outcome := ""
var checkpoint_s := 0.0
var receipt_data := {}

var _config := {}
var _shove := 0.0
var _section_index := 0


func configure(options: Dictionary = {}) -> bool:
	_config = options.duplicate(true)
	core = Core.new()
	route = Route.new()
	sections = options.get("sections", Route.default_sections())
	if not route.configure(options.get("points", Route.default_points()), int(options.get("subdivisions", 2))):
		return false
	var world := {
		"id": String(options.get("id", "setpiece_retreat")),
		"title": String(options.get("title", "The Donor Retreat")),
		"difficulty": String(options.get("difficulty", "normal")),
		"seed": int(options.get("seed", 7)),
		"objectives": [
			{"id": "reach_the_gate", "kind": "reach", "required": true},
			{"id": "throw_the_lever", "kind": "interact", "required": true},
		],
	}
	for entry in options.get("coworkers", default_coworkers()):
		if not entry is Dictionary:
			continue
		var worker: Dictionary = entry.duplicate(true)
		worker["rescued"] = false
		coworkers.append(worker)
		world["objectives"].append({"id": "rescue_" + String(worker["id"]),
			"kind": "rescue", "required": false})
	if not core.configure(world):
		return false
	obstacles = []
	for entry in options.get("obstacles", default_obstacles()):
		if entry is Dictionary:
			obstacles.append(entry.duplicate(true))
	reset()
	return true


func reset() -> void:
	core.restart()
	raft_s = float(_config.get("start_s", 0.0))
	raft_lateral = 0.0
	speed = float(_config.get("start_speed", 6.0))
	rails_reset_flood()
	collisions = 0
	synergy = int(_config.get("start_synergy", 60))
	rescue_timer = 0.0
	rescue_target = ""
	gate_ready = false
	elapsed = 0.0
	last_event = ""
	outcome = ""
	checkpoint_s = raft_s
	_section_index = 0
	_shove = 0.0
	for worker in coworkers:
		worker["rescued"] = false


func rails_reset_flood() -> void:
	flood_s = float(_config.get("flood_start_s", -85.0))


func finish_distance() -> float:
	return route.length()


func max_speed() -> float:
	return float(_config.get("max_speed", 19.0)) * core.difficulty_value("speed")


func flood_speed() -> float:
	return float(_config.get("flood_speed", 15.0)) * core.difficulty_value("speed")


func section() -> Dictionary:
	return route.section_at(raft_s, sections)


func half_width() -> float:
	var entry := section()
	return float(entry.get("half_width", 7.0))


## One fixed simulation step. Returns a short event string for the HUD or replay
## log: "", "rescue_started", "rescued:<id>", "collision", "gate_ready",
## "lever", "caught", "finished".
func step(dt: float, steer: float, thrust: float, interact: bool = false) -> String:
	last_event = ""
	if core.status == "completed" or core.status == "failed":
		return last_event
	if core.status == "ready":
		core.start()
	var clamped_steer := clampf(steer, -1.0, 1.0)
	var clamped_thrust := clampf(thrust, 0.0, 1.0)
	core.advance(1)
	elapsed += dt

	var current := float(section().get("current", 1.0)) * float(_config.get("current_scale", 5.5))
	var accel := float(_config.get("accel", 7.5)) * clamped_thrust
	var drag := float(_config.get("drag", 0.55)) * speed
	speed = clampf(speed + (accel - drag) * dt, 0.0, max_speed())
	raft_s += (speed + current) * dt

	if rescue_timer > 0.0:
		speed = maxf(0.0, speed - speed * 1.6 * dt)
		raft_s -= speed * dt * 0.35
		rescue_timer = maxf(0.0, rescue_timer - dt)
		if rescue_timer <= 0.0:
			_complete_rescue()
	_track_checkpoint()
	if rescue_timer <= 0.0:
		var control := clampf(speed / maxf(1.0, max_speed()), 0.15, 1.0)
		raft_lateral += clamped_steer * float(_config.get("steer_rate", 9.0)) * control * dt
	raft_lateral += _shove * dt
	_shove = lerpf(_shove, 0.0, clampf(dt * 3.0, 0.0, 1.0))

	var limit := half_width() - 0.6
	if absf(raft_lateral) > limit:
		raft_lateral = clampf(raft_lateral, -limit, limit)
		speed = maxf(0.0, speed - float(_config.get("bank_scrub", 2.6)) * dt * 6.0)
		if last_event.is_empty():
			last_event = "bank"

	_check_obstacles()
	flood_s += flood_speed() * dt
	if flood_s >= raft_s:
		core.fail("flood")
		return "caught"

	if interact:
		_try_interact()

	if raft_s >= finish_distance():
		raft_s = finish_distance()
		speed = minf(speed, 2.0)
		if not gate_ready:
			gate_ready = true
			last_event = "gate_ready"
		elif not core.objective_done("reach_the_gate"):
			last_event = "gate_ready"
	if core.objective_done("throw_the_lever") and core.required_done():
		if core.status == "active":
			last_event = "finished"
		_finish()
	if last_event.is_empty() and not core.objective_done("reach_the_gate") \
			and core.status == "ready":
		last_event = "started"
	return last_event


## A section boundary is a recovery anchor. Recovering costs ground to the flood
## and reopens the objectives that were not reached at that anchor.
func _track_checkpoint() -> void:
	var index := 0
	for position in sections.size():
		if raft_s > float(sections[position].get("until", INF)):
			index = position + 1
	if index != _section_index:
		_section_index = index
		checkpoint_s = raft_s


func recover() -> bool:
	if core.status != "failed":
		return false
	core.restart()
	raft_s = checkpoint_s
	raft_lateral = 0.0
	speed = float(_config.get("start_speed", 6.0))
	collisions = 0
	rescue_timer = 0.0
	rescue_target = ""
	_shove = 0.0
	gate_ready = false
	last_event = "recovered"
	return true


func _check_obstacles() -> void:
	for obstacle in obstacles:
		var distance := absf(raft_s - float(obstacle.get("s", 0.0)))
		if distance > 4.5:
			continue
		var lateral_gap := absf(raft_lateral - float(obstacle.get("lateral", 0.0)))
		var radius := float(obstacle.get("radius", 1.6)) + 0.9
		if lateral_gap > radius:
			continue
		if bool(obstacle.get("hit", false)):
			continue
		obstacle["hit"] = true
		collisions += 1
		speed *= float(_config.get("bump_speed_factor", 0.45))
		var push := signf(raft_lateral - float(obstacle.get("lateral", 0.0)))
		_shove = (push if push != 0.0 else 1.0) * float(_config.get("bump_shove", 5.5))
		last_event = "collision"
		if collisions >= MAX_COLLISIONS:
			core.fail("capsize")


func _try_interact() -> void:
	if gate_ready and absf(raft_s - finish_distance()) <= GATE_INTERACT_RANGE:
		if not core.objective_done("reach_the_gate"):
			core.complete("reach_the_gate")
		if core.complete("throw_the_lever"):
			core.count_input(true)
			last_event = "lever"
			return
		core.count_input(false)
		return
	if rescue_timer > 0.0:
		core.count_input(false)
		return
	var target := nearest_coworker()
	if target.is_empty():
		core.count_input(false)
		return
	rescue_timer = RESCUE_SECONDS
	rescue_target = String(target["id"])
	core.count_input(true)
	last_event = "rescue_started"


func nearest_coworker() -> Dictionary:
	var best := {}
	var best_distance := INF
	for worker in coworkers:
		if bool(worker["rescued"]):
			continue
		if absf(raft_s - float(worker.get("s", 0.0))) > RESCUE_RANGE:
			continue
		var gap := absf(raft_lateral - float(worker.get("lateral", 0.0)))
		if gap > float(worker.get("reach", 4.0)):
			continue
		if gap < best_distance:
			best_distance = gap
			best = worker
	return best


func _complete_rescue() -> void:
	for worker in coworkers:
		if String(worker["id"]) != rescue_target:
			continue
		if bool(worker["rescued"]):
			return
		worker["rescued"] = true
		core.complete("rescue_" + String(worker["id"]))
		synergy = mini(100, synergy + SYNERGY_PER_RESCUE)
		last_event = "rescued:" + rescue_target
		rescue_target = ""
		return


func rescued_count() -> int:
	var count := 0
	for worker in coworkers:
		if bool(worker["rescued"]):
			count += 1
	return count


func missed_count() -> int:
	return coworkers.size() - rescued_count()


func flood_ahead_by() -> float:
	return raft_s - flood_s


func timely_margin() -> float:
	return float(_config.get("timely_margin", 8.0))


func is_timely() -> bool:
	return flood_ahead_by() >= timely_margin()


## Floodgate result: a timely lever keep Shockoe Bottom dry; a late one floods it
## for the rest of the campaign. Crew and Synergy are recorded either way.
func _finish() -> Dictionary:
	if core.status != "active":
		return {}
	var timely := is_timely()
	var result := "gate_held" if timely else "gate_late"
	outcome = result
	var missed := missed_count()
	if missed > 0:
		synergy = maxi(0, synergy + SYNERGY_PER_MISS * missed)
	var effects := {
		"flood": {"Shockoe Bottom": not timely, "Manchester": false},
		"trust": {"Manchester": 4 if timely else -6, "Shockoe Bottom": 2 if timely else -10},
		"displacement": 0 if timely else 2,
		"calendar": 1,
	}
	var receipt := core.finish(result, effects)
	receipt_data = receipt
	if not receipt.is_empty():
		receipt["crew_rescued"] = rescued_count()
		receipt["crew_total"] = coworkers.size()
		receipt["synergy"] = synergy
		receipt["flood_margin_m"] = snappedf(flood_ahead_by(), 0.01)
		receipt["timely"] = timely
	return receipt


func receipt() -> Dictionary:
	return core.save()


func save_state() -> Dictionary:
	var workers := {}
	for worker in coworkers:
		workers[String(worker["id"])] = bool(worker["rescued"])
	var hits := {}
	for obstacle in obstacles:
		hits[String(obstacle["id"])] = bool(obstacle.get("hit", false))
	return {
		"schema": "rva-setpiece-retreat-state/1",
		"core": core.save(),
		"raft_s": raft_s,
		"raft_lateral": raft_lateral,
		"speed": speed,
		"flood_s": flood_s,
		"collisions": collisions,
		"synergy": synergy,
		"rescue_timer": rescue_timer,
		"rescue_target": rescue_target,
		"gate_ready": gate_ready,
		"elapsed": elapsed,
		"outcome": outcome,
		"checkpoint_s": checkpoint_s,
		"section": _section_index,
		"workers": workers,
		"obstacles": hits,
	}


func restore_state(data: Dictionary) -> bool:
	if String(data.get("schema", "")) != "rva-setpiece-retreat-state/1":
		return false
	if not core.restore(data.get("core", {})):
		return false
	raft_s = float(data.get("raft_s", raft_s))
	raft_lateral = float(data.get("raft_lateral", 0.0))
	speed = float(data.get("speed", 0.0))
	flood_s = float(data.get("flood_s", flood_s))
	collisions = int(data.get("collisions", 0))
	synergy = int(data.get("synergy", synergy))
	rescue_timer = float(data.get("rescue_timer", 0.0))
	rescue_target = String(data.get("rescue_target", ""))
	gate_ready = bool(data.get("gate_ready", false))
	elapsed = float(data.get("elapsed", 0.0))
	outcome = String(data.get("outcome", ""))
	checkpoint_s = float(data.get("checkpoint_s", 0.0))
	_section_index = int(data.get("section", 0))
	var saved_workers: Dictionary = {}
	if data.get("workers", {}) is Dictionary:
		saved_workers = data.get("workers")
	for worker in coworkers:
		worker["rescued"] = bool(saved_workers.get(String(worker["id"]), false))
	var saved_hits: Dictionary = {}
	if data.get("obstacles", {}) is Dictionary:
		saved_hits = data.get("obstacles")
	for obstacle in obstacles:
		obstacle["hit"] = bool(saved_hits.get(String(obstacle["id"]), false))
	return true


func checkpoint() -> Dictionary:
	return save_state()


func state_hash() -> int:
	var payload := {
		"core": core.save(),
		"raft_s": snappedf(raft_s, 0.001),
		"lateral": snappedf(raft_lateral, 0.001),
		"speed": snappedf(speed, 0.001),
		"flood_s": snappedf(flood_s, 0.001),
		"collisions": collisions,
		"synergy": synergy,
		"rescued": rescued_count(),
		"gate_ready": gate_ready,
	}
	return int(JSON.stringify(payload).hash())


func summary() -> Dictionary:
	var summary := core.summary()
	summary["raft_m"] = snappedf(raft_s, 0.01)
	summary["flood_m"] = snappedf(flood_s, 0.01)
	summary["margin_m"] = snappedf(flood_ahead_by(), 0.01)
	summary["collisions"] = collisions
	summary["synergy"] = synergy
	summary["rescued"] = rescued_count()
	summary["crew"] = coworkers.size()
	summary["gate_ready"] = gate_ready
	return summary


static func default_obstacles() -> Array:
	return [
		{"id": "rock_a", "s": 150.0, "lateral": -2.6, "radius": 1.7},
		{"id": "rock_b", "s": 196.0, "lateral": 3.1, "radius": 1.4},
		{"id": "rock_c", "s": 300.0, "lateral": 0.6, "radius": 1.2},
		{"id": "rock_d", "s": 352.0, "lateral": -2.2, "radius": 1.5},
		{"id": "rock_e", "s": 438.0, "lateral": 2.8, "radius": 1.6},
		{"id": "rock_f", "s": 512.0, "lateral": -1.4, "radius": 1.3},
	]


static func default_coworkers() -> Array:
	return [
		{"id": "trust_fall", "name": "Priya, trust-fall lead", "s": 232.0, "lateral": 2.4, "reach": 4.2},
		{"id": "endorsements", "name": "Chad, endorsement collector", "s": 402.0, "lateral": -3.0, "reach": 4.2},
		{"id": "synergy_poster", "name": "Dana, synergy poster", "s": 574.0, "lateral": 1.2, "reach": 3.6},
	]
