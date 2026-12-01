class_name RVASetPieceBirdie
extends RefCounted

## Miss Birdie's House — eminent domain decision, lawsuit boss and relocation.
##
## Three mutually exclusive resolutions share one encounter: condemn the house
## and fight the lawsuit, refuse the rail project, or move the whole house on a
## flatbed. The decision is gated on examining every piece of evidence first, so
## a player cannot reach an outcome without having seen the argument.
##
## Nothing here is a shooter: the boss is procedural, resolved with evidence and
## one injunction per phase, and the relocation is an arcade manoeuvre job.

const Core := preload("res://setpieces/rva_setpiece_core.gd")

const TOPICS := ["alignment", "statistics", "birdie", "objections", "alternatives"]
const DECISIONS := ["condemn", "refuse", "relocate"]
const OUTCOMES := {"condemn": "condemned", "refuse": "refused", "relocate": "relocated"}
const BOSS_HEALTH := 100.0
const RELOCATION_COLLISION_LIMIT := 3

var core: RVASetPiece
var mode := "decision"
var reviewed := {}
var chosen := ""
var outcome := ""

# Boss state.
var phase := 1
var bureaucracy := BOSS_HEALTH
var standing := 100.0
var attack_index := 0
var telegraph := 0.0
var attack_name := ""
var pending_attack := false
var injunction_used := {}
var boss_defeated := false
var strikes_taken := 0
var telegraph_window := 0.0
var _defended := false

# Relocation state.
var haul_s := 0.0
var haul_lateral := 0.0
var haul_speed := 0.0
var haul_collisions := 0
var clearance_hits := 0
var checkpoints_passed := {}
var delivered := false
var last_event := ""
var receipt_data := {}

var _config := {}


func configure(options: Dictionary = {}) -> bool:
	_config = options.duplicate(true)
	core = Core.new()
	var objectives: Array = []
	for topic in TOPICS:
		objectives.append({"id": "review_%s" % topic, "kind": "review", "required": false})
	objectives.append({"id": "decide", "kind": "decision", "required": true})
	objectives.append({"id": "resolve", "kind": "outcome", "required": true})
	var world := {
		"id": String(options.get("id", "setpiece_birdie")),
		"title": String(options.get("title", "Miss Birdie's House")),
		"difficulty": String(options.get("difficulty", "normal")),
		"seed": int(options.get("seed", 7)),
		"objectives": objectives,
	}
	if not core.configure(world):
		return false
	reset()
	return true


func reset() -> void:
	core.restart()
	mode = "decision"
	reviewed = {}
	chosen = ""
	outcome = ""
	phase = 1
	bureaucracy = BOSS_HEALTH
	standing = 100.0
	attack_index = 0
	telegraph = 0.0
	attack_name = ""
	pending_attack = false
	injunction_used = {}
	boss_defeated = false
	strikes_taken = 0
	_defended = false
	haul_s = 0.0
	haul_lateral = 0.0
	haul_speed = 0.0
	haul_collisions = 0
	clearance_hits = 0
	checkpoints_passed = {}
	delivered = false
	last_event = ""


func review(topic: String) -> bool:
	if mode != "decision" or core.status == "completed":
		return false
	if not TOPICS.has(topic):
		return false
	if reviewed.has(topic):
		core.count_input(false)
		return false
	reviewed[topic] = true
	core.count_input(true)
	core.complete("review_" + topic)
	return true


func all_reviewed() -> bool:
	return reviewed.size() == TOPICS.size()


## The decision is refused until every piece of evidence has been examined.
func decide(choice: String) -> bool:
	if mode != "decision" or core.status != "active":
		if mode != "decision":
			core.count_input(false)
		return false
	if not DECISIONS.has(choice) or not all_reviewed():
		core.count_input(false)
		return false
	chosen = choice
	core.complete("decide")
	core.count_input(true)
	match choice:
		"condemn":
			mode = "boss"
			core.start()
			_begin_attack()
		"refuse":
			outcome = "refused"
			_finish("refused")
		"relocate":
			mode = "relocation"
			core.start()
	return true


# --- Lawsuit boss -----------------------------------------------------------

func _begin_attack() -> void:
	attack_index += 1
	var cycle := ["legal_notice", "environmental_review", "procedural_objection",
		"impact_statement"]
	attack_name = String(cycle[(attack_index - 1) % cycle.size()])
	var scale := core.difficulty_value("speed") * (1.0 - 0.12 * float(phase - 1))
	telegraph = maxf(0.45, (1.35 - 0.18 * float(phase - 1)) / scale)
	telegraph_window = telegraph
	pending_attack = true
	_defended = false


func boss_step(dt: float, action: String = "", target: String = "") -> String:
	last_event = ""
	if mode != "boss" or core.status != "active":
		return last_event
	core.advance(1)
	if action == "injunction":
		if injunction_used.has(phase):
			core.count_input(false)
			last_event = "injunction_already_used"
			return last_event
		if pending_attack:
			injunction_used[phase] = true
			core.count_input(true)
			pending_attack = false
			telegraph = 0.0
			last_event = "injunction"
			_begin_attack()
			return last_event
		core.count_input(false)
		return last_event
	if action == "evidence":
		if pending_attack and target == attack_name:
			pending_attack = false
			telegraph = 0.0
			bureaucracy -= float(_config.get("evidence_damage", 14.0))
			core.count_input(true)
			last_event = "objection_sustained"
			_advance_phase()
			if bureaucracy <= 0.0:
				_defeat_boss()
			elif not pending_attack:
				_begin_attack()
			return last_event
		core.count_input(false)
		if pending_attack:
			last_event = "wrong_evidence"
		return last_event
	if pending_attack:
		telegraph -= dt
		if telegraph <= 0.0:
			pending_attack = false
			strikes_taken += 1
			standing -= float(_config.get("strike_damage", 22.0))
			last_event = "struck:" + attack_name
			if standing <= 0.0:
				core.fail("dismissed")
				return "dismissed"
			_begin_attack()
		else:
			last_event = "telegraph:" + attack_name
	return last_event


func _advance_phase() -> void:
	var next_phase := 3 if bureaucracy <= BOSS_HEALTH * 0.33 else 2 if bureaucracy <= BOSS_HEALTH * 0.66 else 1
	if next_phase != phase:
		phase = next_phase
		_begin_attack()


func _defeat_boss() -> void:
	boss_defeated = true
	bureaucracy = 0.0
	outcome = "condemned"
	_finish("condemned")


func attack_telegraph() -> float:
	return maxf(0.0, telegraph)


# --- House relocation -------------------------------------------------------

func relocation_route_length() -> float:
	return float(_config.get("haul_length", 420.0))


func relocation_clearance_at(s: float) -> Dictionary:
	for gate in _config.get("clearances", []):
		if absf(s - float(gate.get("s", 0.0))) <= 12.0:
			return gate
	return {}


func haul_thrust(dt: float, steer: float, thrust: float, brake: bool = false) -> String:
	last_event = ""
	if mode != "relocation" or core.status != "active":
		return last_event
	core.advance(1)
	var clamped_thrust := clampf(thrust, 0.0, 1.0)
	var top := float(_config.get("haul_max_speed", 9.0)) * core.difficulty_value("speed")
	if brake:
		haul_speed = maxf(0.0, haul_speed - 14.0 * dt)
	else:
		haul_speed = clampf(haul_speed + (clamped_thrust * 4.2 - 0.35 * haul_speed) * dt, 0.0, top)
	haul_s += haul_speed * dt
	var control := clampf(haul_speed / maxf(1.0, top), 0.1, 1.0)
	haul_lateral += clampf(steer, -1.0, 1.0) * 2.6 * control * dt
	haul_lateral = clampf(haul_lateral, -4.0, 4.0)

	for checkpoint in _config.get("haul_checkpoints", []):
		var checkpoint_id := String(checkpoint.get("id", ""))
		if checkpoints_passed.has(checkpoint_id):
			continue
		if haul_s >= float(checkpoint.get("s", 0.0)):
			checkpoints_passed[checkpoint_id] = true
			core.complete("checkpoint_" + checkpoint_id)
			last_event = "checkpoint:" + checkpoint_id

	var gate := relocation_clearance_at(haul_s)
	if not gate.is_empty():
		var window := float(gate.get("half_window", 1.8))
		if absf(haul_lateral - float(gate.get("lateral", 0.0))) > window:
			clearance_hits += 1
			haul_speed = maxf(0.0, haul_speed * 0.4)
			last_event = "clearance_hit"
			if clearance_hits >= RELOCATION_COLLISION_LIMIT:
				core.fail("overhead_clearance")
				return "overhead_clearance"
	if haul_s >= relocation_route_length():
		haul_s = relocation_route_length()
		haul_speed = 0.0
		last_event = "at_destination"
	return last_event


## Delivery only counts when the flatbed is actually parked at the destination
## with every waypoint satisfied.
func deliver() -> bool:
	if mode != "relocation" or core.status != "active":
		core.count_input(false)
		return false
	var at_end := haul_s >= relocation_route_length() - 1.0
	var parked := haul_speed <= 1.0
	if not at_end or not parked:
		core.count_input(false)
		last_event = "delivery_rejected"
		return false
	if checkpoints_passed.size() < _config.get("haul_checkpoints", []).size():
		core.count_input(false)
		last_event = "delivery_rejected"
		return false
	delivered = true
	outcome = "relocated"
	core.count_input(true)
	core.complete("resolve")
	_finish("relocated")
	return true


func recovery_checkpoint() -> void:
	if mode != "relocation":
		return
	haul_collisions += 1
	haul_speed = 0.0
	haul_lateral = 0.0
	var furthest := 0.0
	for checkpoint in _config.get("haul_checkpoints", []):
		if checkpoints_passed.has(String(checkpoint.get("id", ""))):
			furthest = maxf(furthest, float(checkpoint.get("s", 0.0)))
	haul_s = furthest


# --- Outcome ----------------------------------------------------------------

func _effects() -> Dictionary:
	match outcome:
		"condemned":
			return {"trust": {"Church Hill": -12}, "displacement": 1,
				"project": {"rail_alignment": "approved"}, "scandal": 2, "calendar": 1}
		"refused":
			return {"trust": {"Church Hill": 10}, "displacement": 0,
				"project": {"rail_alignment": "refused"}, "scandal": 0, "calendar": 1}
		"relocated":
			return {"trust": {"Church Hill": 4}, "displacement": 0,
				"project": {"rail_alignment": "approved_with_relocation"},
				"scandal": 0, "calendar": 2}
	return {}


func _finish(result: String) -> Dictionary:
	core.complete("resolve")
	var receipt := core.finish(result, _effects())
	receipt_data = receipt
	if not receipt.is_empty():
		receipt["decision"] = chosen
		receipt["boss_phases"] = phase
		receipt["strikes_taken"] = strikes_taken
		receipt["clearance_hits"] = clearance_hits
		receipt["house_delivered"] = delivered
	return receipt


func save_state() -> Dictionary:
	return {
		"schema": "rva-setpiece-birdie-state/1",
		"core": core.save(),
		"mode": mode,
		"reviewed": reviewed.duplicate(true),
		"chosen": chosen,
		"outcome": outcome,
		"phase": phase,
		"bureaucracy": bureaucracy,
		"standing": standing,
		"attack_index": attack_index,
		"telegraph": telegraph,
		"attack_name": attack_name,
		"pending_attack": pending_attack,
		"injunction_used": injunction_used.duplicate(true),
		"boss_defeated": boss_defeated,
		"strikes_taken": strikes_taken,
		"haul_s": haul_s,
		"haul_lateral": haul_lateral,
		"haul_speed": haul_speed,
		"haul_collisions": haul_collisions,
		"clearance_hits": clearance_hits,
		"checkpoints_passed": checkpoints_passed.duplicate(true),
		"delivered": delivered,
	}


func restore_state(data: Dictionary) -> bool:
	if String(data.get("schema", "")) != "rva-setpiece-birdie-state/1":
		return false
	if not core.restore(data.get("core", {})):
		return false
	mode = String(data.get("mode", "decision"))
	var saved_reviewed: Variant = data.get("reviewed", {})
	reviewed = (saved_reviewed as Dictionary).duplicate(true) if saved_reviewed is Dictionary else {}
	chosen = String(data.get("chosen", ""))
	outcome = String(data.get("outcome", ""))
	phase = maxi(1, int(data.get("phase", 1)))
	bureaucracy = float(data.get("bureaucracy", BOSS_HEALTH))
	standing = float(data.get("standing", 100.0))
	attack_index = int(data.get("attack_index", 0))
	telegraph = float(data.get("telegraph", 0.0))
	attack_name = String(data.get("attack_name", ""))
	pending_attack = bool(data.get("pending_attack", false))
	var saved_injunctions: Variant = data.get("injunction_used", {})
	injunction_used = (saved_injunctions as Dictionary).duplicate(true) if saved_injunctions is Dictionary else {}
	boss_defeated = bool(data.get("boss_defeated", false))
	strikes_taken = int(data.get("strikes_taken", 0))
	haul_s = float(data.get("haul_s", 0.0))
	haul_lateral = float(data.get("haul_lateral", 0.0))
	haul_speed = float(data.get("haul_speed", 0.0))
	haul_collisions = int(data.get("haul_collisions", 0))
	clearance_hits = int(data.get("clearance_hits", 0))
	var saved_waypoints: Variant = data.get("checkpoints_passed", {})
	checkpoints_passed = (saved_waypoints as Dictionary).duplicate(true) if saved_waypoints is Dictionary else {}
	delivered = bool(data.get("delivered", false))
	return true


func checkpoint() -> Dictionary:
	return save_state()


func state_hash() -> int:
	var payload := {
		"core": core.save(),
		"mode": mode,
		"chosen": chosen,
		"outcome": outcome,
		"reviewed": reviewed.keys(),
		"phase": phase,
		"bureaucracy": snappedf(bureaucracy, 0.001),
		"standing": snappedf(standing, 0.001),
		"attack_index": attack_index,
		"pending": pending_attack,
		"haul_s": snappedf(haul_s, 0.001),
		"haul_lateral": snappedf(haul_lateral, 0.001),
		"haul_speed": snappedf(haul_speed, 0.001),
		"delivered": delivered,
	}
	return int(JSON.stringify(payload).hash())


func summary() -> Dictionary:
	var summary := core.summary()
	summary["mode"] = mode
	summary["decision"] = chosen
	summary["reviewed"] = reviewed.keys()
	summary["phase"] = phase
	summary["bureaucracy"] = snappedf(bureaucracy, 0.01)
	summary["standing"] = snappedf(standing, 0.01)
	summary["delivered"] = delivered
	summary["clearance_hits"] = clearance_hits
	summary["outcome"] = outcome
	return summary


static func default_options() -> Dictionary:
	return {
		"evidence_damage": 14.0,
		"strike_damage": 22.0,
		"haul_length": 420.0,
		"haul_max_speed": 9.0,
		"haul_checkpoints": [
			{"id": "main_street", "s": 120.0},
			{"id": "the_fan", "s": 260.0},
			{"id": "staples_mill", "s": 400.0},
		],
		"clearances": [
			{"s": 180.0, "lateral": 0.0, "half_window": 2.0, "label": "rail bridge"},
			{"s": 320.0, "lateral": 0.6, "half_window": 1.5, "label": "signal gantry"},
			{"s": 396.0, "lateral": -0.4, "half_window": 1.4, "label": "tree canopy"},
		],
	}
