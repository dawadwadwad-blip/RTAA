class_name RVARoadState
extends RefCounted

## Authored Line-Striper road-segment states.
##
## One stroke targets exactly one segment. The new state stays pending until
## traffic reaches that segment's downstream junction, so a marking and the AI
## route choice that reads it change at a junction instead of mid-block.

signal segment_state_changed(segment_id: String, state: String)

const STATES := ["normal", "bike_lane", "closed", "reversed"]
const MODES := ["car", "bike", "foot"]

var _segments := {}
var _pending := {}
var _history: Array = []


## Graph shape: {"segments": [{"id", "junction", "state"?}]}. `junction` is the
## downstream junction where a pending change becomes visible to traffic.
func configure(graph: Dictionary) -> bool:
	if graph.is_empty():
		return false
	var segments: Array = graph.get("segments", [])
	if segments.is_empty():
		return false
	var built := {}
	for entry in segments:
		if typeof(entry) != TYPE_DICTIONARY:
			return false
		var segment_id := String(entry.get("id", ""))
		var junction := String(entry.get("junction", ""))
		var state := String(entry.get("state", "normal"))
		if segment_id.is_empty() or junction.is_empty():
			return false
		if built.has(segment_id) or not STATES.has(state):
			return false
		built[segment_id] = {"junction": junction, "state": state}
	_segments = built
	_pending = {}
	_history = []
	return true


func segment_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for segment_id in _segments:
		ids.append(String(segment_id))
	return ids


func state(segment_id: String) -> String:
	var segment = _segments.get(segment_id)
	return "" if segment == null else String(segment["state"])


func pending_state(segment_id: String) -> String:
	return String(_pending.get(segment_id, ""))


## Arms one authored change. A segment with a pending change is refused until the
## junction applies it, so a stroke cannot be silently overwritten.
func set_state(segment_id: String, next_state: String) -> bool:
	if not _segments.has(segment_id) or not STATES.has(next_state):
		return false
	if _pending.has(segment_id):
		return false
	if next_state == String(_segments[segment_id]["state"]):
		return false
	_pending[segment_id] = next_state
	return true


## Applies every pending change for this junction and returns how many landed.
func commit(junction_id: String) -> int:
	var applied := 0
	for segment_id in _pending.keys():
		var segment: Dictionary = _segments[segment_id]
		if String(segment["junction"]) != junction_id:
			continue
		var next_state := String(_pending[segment_id])
		segment["state"] = next_state
		_pending.erase(segment_id)
		_history.append({"segment": segment_id, "junction": junction_id, "state": next_state})
		applied += 1
		segment_state_changed.emit(segment_id, next_state)
	return applied


## Access by mode. A closed segment refuses everything; a bike lane refuses cars.
func allows(segment_id: String, mode: String) -> bool:
	if not _segments.has(segment_id) or not MODES.has(mode):
		return false
	match String(_segments[segment_id]["state"]):
		"closed":
			return false
		"bike_lane":
			return mode != "car"
	return true


## Vehicle traversal in the stored direction. Reversed only allows the reverse.
func traversable(segment_id: String, forward: bool) -> bool:
	if not _segments.has(segment_id):
		return false
	match String(_segments[segment_id]["state"]):
		"closed":
			return false
		"reversed":
			return not forward
	return true


func history() -> Array:
	return _history.duplicate(true)


func snapshot() -> Dictionary:
	var states := {}
	for segment_id in _segments:
		states[segment_id] = String(_segments[segment_id]["state"])
	return {"states": states, "pending": _pending.duplicate(true), "history": _history.duplicate(true)}


## Restores authored state. Unknown segments, unknown states or an incomplete
## set are rejected without changing the current graph.
func restore(data: Dictionary) -> bool:
	var states = data.get("states")
	var pending = data.get("pending")
	if typeof(states) != TYPE_DICTIONARY or typeof(pending) != TYPE_DICTIONARY:
		return false
	if states.size() != _segments.size():
		return false
	for segment_id in states:
		if not _segments.has(String(segment_id)):
			return false
		if not STATES.has(String(states[segment_id])):
			return false
	for segment_id in pending:
		if not _segments.has(String(segment_id)):
			return false
		if not STATES.has(String(pending[segment_id])):
			return false
	for segment_id in states:
		_segments[segment_id]["state"] = String(states[segment_id])
	_pending = pending.duplicate(true)
	_history = []
	var saved = data.get("history", [])
	if typeof(saved) == TYPE_ARRAY:
		_history = saved.duplicate(true)
	return true
