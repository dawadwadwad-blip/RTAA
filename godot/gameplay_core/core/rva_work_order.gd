class_name RVAWorkOrder
extends RefCounted

## One v2 Work Order: begin, choose a method, work the authored objectives,
## file the outcome once.
##
## The lifecycle mirrors UCivicWorkOrderSubsystem (begin -> select method ->
## complete, one resolution per mission ID). The objective driver is the
## line-striper pass that the shipped Godot trial implemented with constants;
## here every measurement comes from the mission definition instead.

signal objective_completed(objective_id: String)
signal stripe_stalled()
signal work_order_filed(mission_id: String)

enum Phase { IDLE, OFFERED, ARMED, WORKING, COMPLETE, FILED }

const VERBS := ["stripe", "patch", "tow", "deliver", "swap", "block", "tail"]
const METHODS := ["Kind", "Pointed", "Hard"]
## Verbs with an objective driver in this module. Other verbs keep their
## definition data in design/v2_campaign.json until their parameters are authored.
const SUPPORTED_VERBS := ["stripe"]
## A larger jump between samples is treated as a teleport, not a driven move.
const MAX_ALONG_STEP := 0.002

var mission: Dictionary = {}
var phase: int = Phase.IDLE
var chosen_method := ""
## Metres of completed stripe inside the authored span.
var progress_m := 0.0
## Fixed-length road segments the striper has laid.
var pieces := 0
var last_along_m := 0.0

var _met_objectives := PackedStringArray()


func phase_name() -> String:
	return String(Phase.keys()[phase])


## Activates a mission definition. Refuses a second active order, an already
## resolved mission, an unsupported verb or unmet prerequisites.
func begin(definition: Dictionary, campaign) -> bool:
	if definition.is_empty() or campaign == null or phase != Phase.IDLE:
		return false
	var mission_id := String(definition.get("mission_id", ""))
	var district := String(definition.get("district", ""))
	var verb := String(definition.get("verb", ""))
	var methods: Array = definition.get("offered_methods", [])
	if mission_id.is_empty() or district.is_empty():
		return false
	if not VERBS.has(verb) or not SUPPORTED_VERBS.has(verb):
		return false
	if methods.is_empty():
		return false
	for method in methods:
		if not METHODS.has(String(method)):
			return false
	if campaign.is_resolved(mission_id):
		return false
	var dependencies: Array = definition.get("depends_on", [])
	for dependency in dependencies:
		if not campaign.is_resolved(String(dependency)):
			return false

	mission = definition.duplicate(true)
	phase = Phase.OFFERED
	chosen_method = ""
	_reset_progress()
	var config: Dictionary = mission["verb_config"]
	last_along_m = float(config.get("spawn_along_m", config["start_along_m"]))
	return true


func select_method(method: String) -> bool:
	if phase != Phase.OFFERED or not METHODS.has(method):
		return false
	var offered: Array = mission["offered_methods"]
	if not offered.has(method):
		return false
	chosen_method = method
	phase = Phase.ARMED
	return true


## Drives the line-striper objective from one sampled vehicle pose. `along_m` and
## `lateral_m` are corridor coordinates; `west_dot` is the heading alignment with
## the required travel direction.
func advance(along_m: float, lateral_m: float, west_dot: float) -> Dictionary:
	if mission.is_empty() or (phase != Phase.ARMED and phase != Phase.WORKING):
		return snapshot()
	if not is_finite(along_m) or not is_finite(lateral_m) or not is_finite(west_dot):
		return snapshot()
	var config: Dictionary = mission["verb_config"]
	var start_along := float(config["start_along_m"])
	var finish_along := float(config["finish_along_m"])
	var lane := float(config["lane_offset_m"])
	var tolerance := float(config["lane_tolerance_m"])
	var heading_min := float(config["heading_alignment_min"])
	var stroke := float(config["stroke_length_m"])
	var span := start_along - finish_along

	var previous := last_along_m
	var on_line := absf(lateral_m - lane) <= tolerance and west_dot >= heading_min

	if phase == Phase.ARMED and on_line and previous >= start_along and along_m < start_along:
		phase = Phase.WORKING

	if phase == Phase.WORKING:
		if not on_line or along_m > previous + MAX_ALONG_STEP:
			_reset_progress()
			phase = Phase.ARMED
			stripe_stalled.emit()
		else:
			var distance := clampf(start_along - along_m, 0.0, span)
			while progress_m + stroke <= distance + 0.000001:
				progress_m += stroke
				pieces += 1
			if along_m <= finish_along:
				_mark_met_objectives()

	last_along_m = along_m
	return snapshot()


## Files the authored outcome. Requires a completed order, a chosen method and an
## unresolved mission ID; the campaign records it exactly once.
func file(campaign, outcome: Dictionary) -> bool:
	if phase != Phase.COMPLETE or chosen_method.is_empty() or mission.is_empty():
		return false
	if campaign == null:
		return false
	var mission_id := String(mission["mission_id"])
	if not campaign.apply_outcome(mission_id, String(mission["district"]), outcome):
		return false
	phase = Phase.FILED
	work_order_filed.emit(mission_id)
	return true


## Dismisses the order object. A filed outcome stays in the ledger, so this is
## safe for a director handing the next job to a reused order instance.
func abandon() -> bool:
	if phase == Phase.IDLE:
		return false
	mission = {}
	phase = Phase.IDLE
	chosen_method = ""
	_reset_progress()
	last_along_m = 0.0
	return true


## Hi-Vis permission: an active work order with a chosen method, the vest, the
## cones and a point inside this mission's work zone. The radius shrinks with
## district Strain, so the same pose stops being authorized as an area degrades.
func zone_check(zone_id: String, wearing_vest: bool, cones_deployed: bool,
		point: Vector2, district_strain: int) -> bool:
	if mission.is_empty() or chosen_method.is_empty():
		return false
	if phase == Phase.IDLE or phase == Phase.FILED:
		return false
	var zone: Dictionary = mission["zone"]
	if zone_id != String(zone.get("id", "")):
		return false
	if bool(zone.get("requires_vest", true)) and not wearing_vest:
		return false
	if bool(zone.get("requires_cones", true)) and not cones_deployed:
		return false
	var center := Vector2(float(zone["center_along_m"]), float(zone["center_lateral_m"]))
	return point.distance_to(center) <= effective_radius(district_strain) + 0.000001


func effective_radius(district_strain: int) -> float:
	if mission.is_empty():
		return 0.0
	var zone: Dictionary = mission["zone"]
	var full := float(zone["radius_m"])
	var reduced := float(zone["degraded_radius_m"])
	var share := float(clampi(district_strain, 0, 3)) / 3.0
	return lerpf(full, reduced, share)


func objectives_met() -> bool:
	if mission.is_empty():
		return false
	for objective in mission["objectives"]:
		if not _objective_met(objective):
			return false
	return true


func objective_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	if mission.is_empty():
		return ids
	for objective in mission["objectives"]:
		ids.append(String(objective.get("id", "")))
	return ids


func snapshot() -> Dictionary:
	return {
		"mission_id": String(mission.get("mission_id", "")),
		"phase": phase_name(),
		"chosen_method": chosen_method,
		"progress_m": progress_m,
		"pieces": pieces,
		"objectives_met": objectives_met(),
	}


func to_dict() -> Dictionary:
	return {
		"mission_id": String(mission.get("mission_id", "")),
		"phase": phase_name(),
		"chosen_method": chosen_method,
		"progress_m": progress_m,
		"pieces": pieces,
		"last_along_m": last_along_m,
	}


## Resumes an in-progress order inside the same mission. Rejects a different
## mission, an unknown phase or a progress value outside the authored span.
func restore(data: Dictionary) -> bool:
	if mission.is_empty():
		return false
	if String(data.get("mission_id", "")) != String(mission.get("mission_id", "")):
		return false
	var phase_index: int = Phase.keys().find(String(data.get("phase", "")))
	if phase_index < 0:
		return false
	var method := String(data.get("chosen_method", ""))
	if not method.is_empty() and not METHODS.has(method):
		return false
	var config: Dictionary = mission["verb_config"]
	var span := float(config["start_along_m"]) - float(config["finish_along_m"])
	var progress = _whole(data.get("progress_m"))
	var piece_count = _whole(data.get("pieces"))
	var along = _whole(data.get("last_along_m"))
	if progress == null or piece_count == null or along == null:
		return false
	if progress < 0.0 or progress > span + 0.000001 or piece_count < 0:
		return false

	phase = phase_index
	chosen_method = method
	progress_m = progress
	pieces = int(piece_count)
	last_along_m = along
	_met_objectives = PackedStringArray()
	if objectives_met():
		for objective_id in objective_ids():
			_met_objectives.append(objective_id)
	return true


static func _whole(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(value):
		return value
	return null


func _objective_met(objective: Dictionary) -> bool:
	var kind := String(objective.get("kind", ""))
	if kind != "paint_span":
		return false
	return progress_m + 0.000001 >= float(objective.get("length_m", 0.0))


func _mark_met_objectives() -> void:
	for objective in mission["objectives"]:
		var objective_id := String(objective.get("id", ""))
		if _met_objectives.has(objective_id) or not _objective_met(objective):
			continue
		_met_objectives.append(objective_id)
		objective_completed.emit(objective_id)
	if objectives_met():
		phase = Phase.COMPLETE


func _reset_progress() -> void:
	progress_m = 0.0
	pieces = 0
	_met_objectives = PackedStringArray()
