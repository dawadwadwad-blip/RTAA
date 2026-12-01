class_name RVASetPiece
extends RefCounted

## Shared scaffold for the signature set pieces.
##
## One set piece owns its objectives, difficulty, checkpoints, outcome and a
## completion receipt. It holds no node references and no engine singletons, so
## the same object drives an interactive scene and a headless replay.
##
## Lifecycle: ready -> active -> completed | failed. `restart()` returns to the
## configured initial state without changing the seed or difficulty, so a replay
## of the same inputs reaches the same outcome.

const RECEIPT_SCHEMA := "rva-setpiece-receipt/1"
const DIFFICULTIES := {
	"easy": {"speed": 0.85, "hazard": 0.7, "patience": 1.3},
	"normal": {"speed": 1.0, "hazard": 1.0, "patience": 1.0},
	"hard": {"speed": 1.15, "hazard": 1.35, "patience": 0.8},
}

var id := ""
var title := ""
var difficulty := "normal"
var seed_value := 7
var status := "ready"
var outcome := ""
var reason := ""
var tick := 0
var objectives: Array = []
var telemetry := {"ticks": 0, "inputs": 0, "restarts": 0, "rejected": 0}
var config := {}

var _initial := {}


func configure(options: Dictionary) -> bool:
	# Validate everything before mutating, so a rejected call cannot poison the
	# next one with a half-applied identity or difficulty.
	var new_id := String(options.get("id", id))
	var new_difficulty := String(options.get("difficulty", "normal"))
	if new_id.is_empty() or not DIFFICULTIES.has(new_difficulty):
		return false
	id = new_id
	title = String(options.get("title", title))
	difficulty = new_difficulty
	seed_value = int(options.get("seed", seed_value))
	config = options.duplicate(true)
	objectives = []
	for entry in options.get("objectives", []):
		if not entry is Dictionary:
			continue
		objectives.append({
			"id": String(entry.get("id", "")),
			"kind": String(entry.get("kind", "objective")),
			"required": bool(entry.get("required", true)),
			"done": false,
		})
	status = "ready"
	outcome = ""
	reason = ""
	tick = 0
	telemetry = {"ticks": 0, "inputs": 0, "restarts": 0, "rejected": 0}
	_initial = save()
	return true


func start() -> bool:
	if status == "active":
		return true
	if status == "completed":
		return false
	status = "active"
	return true


func advance(count: int = 1) -> void:
	tick += maxi(0, count)
	telemetry["ticks"] = int(telemetry["ticks"]) + maxi(0, count)


## Notes one player input for telemetry. Rejected inputs are inputs arriving in a
## state that cannot use them, which the replay assertions rely on.
func count_input(accepted: bool) -> void:
	if accepted:
		telemetry["inputs"] = int(telemetry["inputs"]) + 1
	else:
		telemetry["rejected"] = int(telemetry["rejected"]) + 1


func complete(objective_id: String) -> bool:
	for objective in objectives:
		if String(objective["id"]) != objective_id:
			continue
		if bool(objective["done"]):
			return false
		objective["done"] = true
		return true
	return false


func objective_done(objective_id: String) -> bool:
	for objective in objectives:
		if String(objective["id"]) == objective_id:
			return bool(objective["done"])
	return false


func required_done() -> bool:
	for objective in objectives:
		if bool(objective["required"]) and not bool(objective["done"]):
			return false
	return true


func optional_done() -> int:
	var count := 0
	for objective in objectives:
		if not bool(objective["required"]) and bool(objective["done"]):
			count += 1
	return count


func open_objectives() -> Array:
	var result: Array = []
	for objective in objectives:
		if not bool(objective["done"]):
			result.append(String(objective["id"]))
	return result


func finish(result: String, effects: Dictionary = {}) -> Dictionary:
	if status == "completed":
		return {}
	if not required_done():
		return {}
	status = "completed"
	outcome = result
	return {
		"schema": RECEIPT_SCHEMA,
		"set_piece": id,
		"title": title,
		"outcome": result,
		"difficulty": difficulty,
		"seed": seed_value,
		"tick": tick,
		"objectives": objectives.duplicate(true),
		"effects": effects.duplicate(true),
	}


func fail(why: String) -> Dictionary:
	if status == "completed":
		return {}
	status = "failed"
	reason = why
	outcome = "failed"
	return {
		"schema": RECEIPT_SCHEMA,
		"set_piece": id,
		"title": title,
		"outcome": "failed",
		"reason": why,
		"difficulty": difficulty,
		"seed": seed_value,
		"tick": tick,
		"objectives": objectives.duplicate(true),
		"effects": {},
	}


func save() -> Dictionary:
	return {
		"schema": "rva-setpiece-state/1",
		"id": id,
		"difficulty": difficulty,
		"seed": seed_value,
		"status": status,
		"outcome": outcome,
		"reason": reason,
		"tick": tick,
		"objectives": objectives.duplicate(true),
		"telemetry": telemetry.duplicate(true),
	}


func restore(data: Dictionary) -> bool:
	if String(data.get("id", "")) != id:
		return false
	var saved_status := String(data.get("status", ""))
	if not saved_status in ["ready", "active", "completed", "failed"]:
		return false
	var saved_objectives: Variant = data.get("objectives", [])
	if not saved_objectives is Array:
		return false
	status = saved_status
	outcome = String(data.get("outcome", ""))
	reason = String(data.get("reason", ""))
	tick = maxi(0, int(data.get("tick", 0)))
	objectives = (saved_objectives as Array).duplicate(true)
	var saved_telemetry: Variant = data.get("telemetry", {})
	if saved_telemetry is Dictionary:
		for key in telemetry:
			telemetry[key] = int((saved_telemetry as Dictionary).get(key, telemetry[key]))
	return true


func checkpoint() -> Dictionary:
	return save()


## Back to the configured start. Telemetry keeps counting restarts, because a
## restart is a fact about the session, not about the mission state.
func restart() -> void:
	var restarts := int(telemetry["restarts"]) + 1
	var inputs := int(telemetry["inputs"])
	var rejected := int(telemetry["rejected"])
	restore(_initial)
	status = "active"
	telemetry["restarts"] = restarts
	telemetry["inputs"] = inputs
	telemetry["rejected"] = rejected


func difficulty_value(key: String, fallback: float = 1.0) -> float:
	var profile: Dictionary = DIFFICULTIES.get(difficulty, DIFFICULTIES["normal"])
	return float(profile.get(key, fallback))


func state_hash() -> int:
	return int(JSON.stringify(save()).hash())


func summary() -> Dictionary:
	return {
		"id": id,
		"title": title,
		"status": status,
		"outcome": outcome,
		"reason": reason,
		"tick": tick,
		"difficulty": difficulty,
		"seed": seed_value,
		"open_objectives": open_objectives(),
		"optional_done": optional_done(),
		"telemetry": telemetry.duplicate(true),
	}
