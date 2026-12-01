class_name RVAPublicComment
extends RefCounted

## Deterministic public-comment rehearsal for the Block Party Permit hearing.
##
## Three authored Carytown challenges (the ordinance, the curfew, the record).
## Each round procedurally picks one evidence and one testimony variant and
## shuffles the response order from a seed, so two runs with the same seed are
## identical and two runs with different seeds differ without changing the
## authored facts. Points of Order are allowed once per session and only when
## the campaign offers one.
##
## This is provisional comedy, not policy: thresholds and effects stay in data.

const VERSION := 1
const SCANDAL_MAX := 10

var definition: Dictionary = {}
var error := ""
var state: Dictionary = {}


func _init(source: Dictionary = {}) -> void:
	definition = source
	state = _fresh()


func _fresh() -> Dictionary:
	return {"version": VERSION, "seed": 0, "order": [], "index": 0,
		"point_available": false, "point_used": false,
		"trust": {}, "scandal": 0, "transcript": []}


func challenges() -> Array:
	return definition.get("challenges", [])


func challenge(challenge_id: String) -> Dictionary:
	for row in challenges():
		if String(row.get("id", "")) == challenge_id:
			return row
	return {}


func start(seed_value: int = 0, point_available: bool = false) -> bool:
	error = ""
	var ids: Array = []
	for row in challenges():
		ids.append(String(row.get("id", "")))
	if ids.is_empty():
		error = "No public-comment challenges are authored."
		return false
	state = _fresh()
	state.seed = seed_value
	state.order = ids
	state.point_available = point_available
	return true


## Opens one authored challenge directly. Used when a scene interaction maps to
## a specific hearing beat; the round still varies by seed.
func start_round(challenge_id: String, seed_value: int = 0, point_available: bool = false) -> bool:
	error = ""
	if challenge(challenge_id).is_empty():
		error = "Unknown hearing challenge: " + challenge_id
		return false
	state = _fresh()
	state.seed = seed_value
	state.order = [challenge_id]
	state.point_available = point_available
	return true


func finished() -> bool:
	return int(state.index) >= state.order.size()


func current() -> Dictionary:
	if finished():
		return {}
	var row := challenge(String(state.order[state.index]))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(state.seed) * 131 + int(state.index) * 17
	var evidence: Array = row.get("evidence", [])
	var testimony: Array = row.get("testimony", [])
	var responses: Array = row.get("responses", []).duplicate()
	_shuffle(responses, rng)
	return {"index": int(state.index), "challenge": row, "id": String(row.get("id", "")),
		"prompt": String(row.get("prompt", "")),
		"evidence": String(evidence[rng.randi() % evidence.size()]) if not evidence.is_empty() else "",
		"testimony": String(testimony[rng.randi() % testimony.size()]) if not testimony.is_empty() else "",
		"responses": responses,
		"point_of_order": row.get("point_of_order", {}),
		"can_point": _can_point()}


func _can_point() -> bool:
	if not bool(state.point_available) or bool(state.point_used):
		return false
	var row: Dictionary = current_raw()
	return row.has("point_of_order") and not row.get("point_of_order", {}).is_empty()


func current_raw() -> Dictionary:
	if finished():
		return {}
	return challenge(String(state.order[state.index]))


func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for index in range(items.size() - 1, 0, -1):
		var swap_with := rng.randi_range(0, index)
		var held = items[index]
		items[index] = items[swap_with]
		items[swap_with] = held


func respond(response_id: String) -> Dictionary:
	if finished():
		return {"ok": false, "error": "The hearing is over."}
	var row: Dictionary = current_raw()
	for response in row.get("responses", []):
		if String(response.get("id", "")) != response_id:
			continue
		_apply(response.get("trust", {}), int(response.get("scandal", 0)))
		state.transcript.append({"round": int(state.index), "challenge": String(row.get("id", "")),
			"response": response_id, "trust": response.get("trust", {}).duplicate(),
			"scandal": int(response.get("scandal", 0)), "flag": String(response.get("flag", "")),
			"campaign_choice": String(response.get("campaign_choice", ""))})
		state.index = int(state.index) + 1
		return {"ok": true, "response": response, "done": finished()}
	return {"ok": false, "error": "Unknown response: " + response_id}


func point_of_order() -> Dictionary:
	if not _can_point():
		return {"ok": false, "error": "No Point of Order is available."}
	var row: Dictionary = current_raw()
	var point: Dictionary = row.get("point_of_order", {})
	_apply(point.get("trust", {}), int(point.get("scandal", 0)))
	state.point_used = true
	state.transcript.append({"round": int(state.index), "challenge": String(row.get("id", "")),
		"response": "point_of_order", "trust": point.get("trust", {}).duplicate(),
		"scandal": int(point.get("scandal", 0)), "flag": "point_used", "campaign_choice": "point"})
	return {"ok": true, "point": point}


func _apply(trust: Dictionary, scandal: int) -> void:
	for district in trust:
		var key := String(district)
		var held := int(state.trust.get(key, 0))
		state.trust[key] = clampi(held + int(trust[district]), -10, 10)
	state.scandal = clampi(int(state.scandal) + scandal, 0, SCANDAL_MAX)


func summary() -> Dictionary:
	return {"seed": int(state.seed), "rounds": state.order.size(),
		"answered": int(state.index), "finished": finished(),
		"trust_delta": state.trust.duplicate(), "scandal_delta": int(state.scandal),
		"point_available": bool(state.point_available), "point_used": bool(state.point_used),
		"transcript": state.transcript.duplicate(true)}


func reset() -> void:
	state = _fresh()


func valid() -> bool:
	if int(state.get("version", -1)) != VERSION:
		return false
	if not state.get("order") is Array or not state.get("transcript") is Array:
		return false
	if int(state.get("index", -1)) < 0 or int(state.index) > state.order.size():
		return false
	for challenge_id in state.order:
		if challenge(String(challenge_id)).is_empty():
			return false
	for entry in state.transcript:
		if not entry is Dictionary or not entry.get("round") is int:
			return false
		if String(entry.get("challenge", "")).is_empty():
			return false
	if bool(state.get("point_used", false)) and not bool(state.get("point_available", false)):
		return false
	return true


func save_state() -> Dictionary:
	return state.duplicate(true)


func restore(saved: Dictionary) -> bool:
	state = saved.duplicate(true)
	if valid():
		error = ""
		return true
	state = _fresh()
	error = "Rejected an invalid public-comment record."
	return false
