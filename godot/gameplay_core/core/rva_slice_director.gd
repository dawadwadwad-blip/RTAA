class_name RVASliceDirector
extends RefCounted

## Sequences a vertical slice of Work Orders.
##
## The Church Hill playtest rule is the contract: only the current job accepts
## objectives, a filing advances the slice, and retries never advance it. The
## director owns sequencing only; the order owns objectives and the ledger owns
## once-only totals.

signal job_unlocked(mission_id: String)
signal job_filed(mission_id: String)
signal slice_completed()

var slice: Dictionary = {}
var index: int = 0

var _missions: Dictionary = {}
var _filed := PackedStringArray()


func configure(definition: Dictionary, missions: Dictionary) -> bool:
	if definition.is_empty() or missions.is_empty():
		return false
	if int(definition.get("schema_version", 0)) != 1:
		return false
	if String(definition.get("slice_id", "")).is_empty():
		return false
	var jobs: Array = definition.get("jobs", [])
	if jobs.is_empty():
		return false
	for job in jobs:
		if not missions.has(String(job)):
			return false
	slice = definition.duplicate(true)
	_missions = missions
	index = 0
	_filed = PackedStringArray()
	return true


func job_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for job in slice.get("jobs", []):
		ids.append(String(job))
	return ids


func current_mission_id() -> String:
	if slice.is_empty() or is_complete():
		return ""
	return String(slice["jobs"][index])


func current_mission() -> Dictionary:
	var mission_id := current_mission_id()
	if mission_id.is_empty():
		return {}
	return _missions.get(mission_id, {})


func is_complete() -> bool:
	return not slice.is_empty() and index >= job_ids().size()


func completed_count() -> int:
	return _filed.size()


func is_filed(mission_id: String) -> bool:
	return _filed.has(mission_id)


## True only for the current, unresolved job whose dependencies are recorded.
func can_begin(mission_id: String, campaign) -> bool:
	if campaign == null or mission_id.is_empty():
		return false
	if mission_id != current_mission_id():
		return false
	if campaign.is_resolved(mission_id):
		return false
	var mission: Dictionary = _missions.get(mission_id, {})
	for dependency in mission.get("depends_on", []):
		if not campaign.is_resolved(String(dependency)):
			return false
	return true


func begin_current(order, campaign) -> bool:
	if order == null:
		return false
	var mission := current_mission()
	if mission.is_empty():
		return false
	return order.begin(mission, campaign)


## Advances after the ledger recorded a filing. A job that is not the current,
## recorded job cannot advance the slice, so a stray objective cannot skip ahead.
func note_filed(mission_id: String, campaign) -> bool:
	if campaign == null or mission_id.is_empty():
		return false
	if mission_id != current_mission_id() or _filed.has(mission_id):
		return false
	if not campaign.is_resolved(mission_id):
		return false
	_filed.append(mission_id)
	index += 1
	job_filed.emit(mission_id)
	skip_resolved(campaign)
	if is_complete():
		slice_completed.emit()
	else:
		job_unlocked.emit(current_mission_id())
	return true


## In-session retry: abandons the active attempt and reoffers the same job.
## Filed jobs stay filed, so a retry can never re-earn a reward.
func restart_current(order, campaign) -> bool:
	if order == null or is_complete():
		return false
	order.abandon()
	return begin_current(order, campaign)


## A loaded save may already contain later jobs; step over them once.
func skip_resolved(campaign) -> void:
	if campaign == null:
		return
	while not is_complete() and campaign.is_resolved(current_mission_id()):
		if not _filed.has(current_mission_id()):
			_filed.append(current_mission_id())
		index += 1


func snapshot() -> Dictionary:
	var filed: Array[String] = []
	for mission_id in _filed:
		filed.append(mission_id)
	return {"slice_id": String(slice.get("slice_id", "")), "index": index, "filed": filed}


## Restores sequencing state. Rejected input leaves the director untouched, and a
## filed entry must already be resolved in the campaign it claims to describe.
func restore(data: Dictionary, campaign) -> bool:
	if slice.is_empty() or campaign == null:
		return false
	if String(data.get("slice_id", "")) != String(slice.get("slice_id", "")):
		return false
	var saved_index = _whole(data.get("index"))
	var saved_filed = data.get("filed")
	if saved_index == null or typeof(saved_filed) != TYPE_ARRAY:
		return false
	if saved_index < 0 or saved_index > job_ids().size():
		return false
	var filed := PackedStringArray()
	for item in saved_filed:
		if typeof(item) != TYPE_STRING or item.is_empty() or filed.has(item):
			return false
		if not job_ids().has(item) or not campaign.is_resolved(item):
			return false
		filed.append(item)
	if filed.size() > int(saved_index):
		return false
	index = int(saved_index)
	_filed = filed
	skip_resolved(campaign)
	return true


static func _whole(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(value) and value == floorf(value):
		return int(value)
	return null
