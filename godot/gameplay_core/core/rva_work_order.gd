class_name RVAWorkOrder
extends RefCounted

## One v2 Work Order: begin, load or choose, work the authored objectives, file
## the outcome once.
##
## Two verb drivers are ported from the local builds:
##   stripe  - the shipped East Main pass (godot/station_trial)
##   deliver - Hill Climb hauling, ported from ChurchHillJobProgress.h
## Other verbs keep their definition in design/v2_campaign.json until authored.

enum Phase { IDLE, OFFERED, LOADED, ARMED, WORKING, STOP_TO_SECURE, COMPLETE, FILED }

const VERBS := ["stripe", "patch", "tow", "deliver", "swap", "block", "tail"]
const METHODS := ["Kind", "Pointed", "Hard"]
const SUPPORTED_VERBS := ["stripe", "deliver", "swap"]
## A larger jump between stripe samples is treated as a teleport, not a move.
const MAX_ALONG_STEP := 0.002

var mission: Dictionary = {}
var phase: int = Phase.IDLE
var chosen_method := ""
## Metres of completed stripe inside the authored span.
var progress_m := 0.0
## Fixed-length road segments the striper has laid.
var pieces := 0
var last_along_m := 0.0
var last_lateral_m := 0.0

var _slip := 0.0
var _warning_seen := false
var _delivered := false
var _route_grade := 0.0
var _marked_sites: Array = []
var _seconds_left := 0.0


func phase_name() -> String:
	return String(Phase.keys()[phase])


func verb() -> String:
	return String(mission.get("verb", ""))


## Activates a mission definition. Refuses a second active order, an already
## resolved mission, an unsupported verb or unmet prerequisites.
func begin(definition: Dictionary, campaign) -> bool:
	if definition.is_empty() or campaign == null or phase != Phase.IDLE:
		return false
	var mission_id := String(definition.get("mission_id", ""))
	var district := String(definition.get("district", ""))
	var mission_verb := String(definition.get("verb", ""))
	var methods: Array = definition.get("offered_methods", [])
	if mission_id.is_empty() or district.is_empty():
		return false
	if not VERBS.has(mission_verb) or not SUPPORTED_VERBS.has(mission_verb):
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
	_reset_state()
	var config: Dictionary = mission["verb_config"]
	last_along_m = float(config.get("spawn_along_m", config.get("start_along_m", 0.0)))
	return true


## Attaches the cargo. Hill Climb only; a stripe pass has nothing to load.
func load_cargo() -> bool:
	if phase != Phase.OFFERED or verb() != "deliver":
		return false
	phase = Phase.LOADED
	return true


func select_method(method: String) -> bool:
	if mission.is_empty() or not METHODS.has(method):
		return false
	var offered: Array = mission["offered_methods"]
	if not offered.has(method):
		return false
	if verb() == "deliver":
		# The route gate is the Method Dial for Hill Climb.
		if phase != Phase.LOADED:
			return false
		_route_grade = float(mission["verb_config"]["route_grades"][method])
		chosen_method = method
		phase = Phase.WORKING
		return true
	if verb() == "swap":
		# Taking a brief. The Hard brief starts its countdown here.
		if phase != Phase.OFFERED:
			return false
		chosen_method = method
		_seconds_left = 0.0
		if method == "Hard":
			_seconds_left = float(mission["verb_config"]["hard_time_limit_s"])
		phase = Phase.WORKING
		return true
	if phase != Phase.OFFERED:
		return false
	chosen_method = method
	phase = Phase.ARMED
	return true


## Drives the line-striper from one sampled vehicle pose. `along_m` and
## `lateral_m` are corridor coordinates; `west_dot` is the heading alignment
## with the required travel direction.
func advance_stripe(along_m: float, lateral_m: float, west_dot: float) -> Dictionary:
	if mission.is_empty() or verb() != "stripe":
		return snapshot()
	if phase != Phase.ARMED and phase != Phase.WORKING:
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

	var previous := last_along_m
	var on_line := absf(lateral_m - lane) <= tolerance and west_dot >= heading_min

	if phase == Phase.ARMED and on_line and previous >= start_along and along_m < start_along:
		phase = Phase.WORKING

	if phase == Phase.WORKING:
		if not on_line or along_m > previous + MAX_ALONG_STEP:
			_reset_progress()
			phase = Phase.ARMED
		else:
			var span := start_along - finish_along
			var distance := clampf(start_along - along_m, 0.0, span)
			while progress_m + stroke <= distance + 0.000001:
				progress_m += stroke
				pieces += 1
			if along_m <= finish_along and objectives_met():
				phase = Phase.COMPLETE

	last_along_m = along_m
	return snapshot()


## Advances the Hill Climb haul. Slip grows only on grade steeper than the
## authored threshold, exactly like ChurchHillJobProgress::RecordDrive.
func advance_delivery(along_m: float, lateral_m: float, speed_mps: float,
		delta_s: float) -> Dictionary:
	if mission.is_empty() or verb() != "deliver":
		return snapshot()
	if phase != Phase.WORKING and phase != Phase.STOP_TO_SECURE:
		return snapshot()
	if not is_finite(along_m) or not is_finite(lateral_m) \
			or not is_finite(speed_mps) or not is_finite(delta_s):
		return snapshot()
	if delta_s <= 0.0:
		return snapshot()
	var config: Dictionary = mission["verb_config"]
	last_along_m = along_m
	last_lateral_m = lateral_m

	if phase == Phase.WORKING:
		var excess := maxf(0.0, absf(_route_grade) - float(config["grade_threshold"]))
		var speed := clampf(speed_mps, 0.0, float(config["max_speed_mps"]))
		var step := minf(delta_s, float(config["slip_step_s"]))
		_slip = clampf(_slip + excess * speed * float(config["slip_gain"]) * step, 0.0, 1.0)
		if along_m >= float(config["warning_along_m"]) and not _warning_seen:
			_warning_seen = true
			phase = Phase.STOP_TO_SECURE
		elif _slip >= 1.0:
			phase = Phase.STOP_TO_SECURE
	return snapshot()


## Re-secures the load at the pull-off. Requires the truck to be stopped inside
## the pull-off, exactly like HillClimbProgress::Secure.
func secure_load(along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "deliver" or phase != Phase.STOP_TO_SECURE:
		return false
	if not is_finite(speed_mps) or speed_mps < 0.0:
		return false
	var config: Dictionary = mission["verb_config"]
	if speed_mps > float(config["stop_speed_mps"]):
		return false
	if not _in_zone(config, "pull_off", along_m, lateral_m):
		return false
	_slip = 0.0
	phase = Phase.WORKING
	return true


## Delivers the cargo, stopped inside the delivery zone, after the final warning.
func deliver_cargo(along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "deliver" or phase != Phase.WORKING:
		return false
	if not _warning_seen or not is_finite(speed_mps) or speed_mps < 0.0:
		return false
	var config: Dictionary = mission["verb_config"]
	if speed_mps > float(config["stop_speed_mps"]):
		return false
	if not _in_zone(config, "delivery", along_m, lateral_m):
		return false
	_delivered = true
	if not objectives_met():
		_delivered = false
		return false
	phase = Phase.COMPLETE
	return true


## Marks one authored survey site on foot. Mirrors SurveyStakesProgress::MarkSite
## plus the graybox interaction limit: no marking from a moving vehicle.
func mark_site(site_id: String, along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "swap" or phase != Phase.WORKING:
		return false
	if not is_finite(speed_mps) or speed_mps < 0.0:
		return false
	if speed_mps > float(mission["verb_config"]["interact_speed_mps"]):
		return false
	if _marked_sites.has(site_id):
		return false
	var site := _site(site_id)
	if site.is_empty():
		return false
	var center := Vector2(float(site["along_m"]), float(site["lateral_m"]))
	if Vector2(along_m, lateral_m).distance_to(center) > float(site["radius_m"]) + 0.000001:
		return false
	_marked_sites.append(site_id)
	if objectives_met():
		phase = Phase.COMPLETE
	return true


## Ticks the Hard countdown. Returns true the moment it expires, which resets the
## attempt to its briefing like SurveyStakesProgress::Tick. Kind never expires.
func tick_swap(delta_s: float) -> bool:
	if mission.is_empty() or verb() != "swap" or phase != Phase.WORKING:
		return false
	if chosen_method != "Hard" or not is_finite(delta_s) or delta_s <= 0.0:
		return false
	_seconds_left = maxf(0.0, _seconds_left - delta_s)
	if _seconds_left > 0.0:
		return false
	phase = Phase.OFFERED
	chosen_method = ""
	_marked_sites.clear()
	_seconds_left = 0.0
	return true


## The authored Hard consequence: the moved stakes keep the loading approach shut.
func delivery_diverted() -> bool:
	return verb() == "swap" and phase == Phase.COMPLETE and chosen_method == "Hard"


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
	return true


## Dismisses the order object. A filed outcome stays in the ledger, so this is
## safe for a director handing the next job to a reused order instance.
func abandon() -> bool:
	if phase == Phase.IDLE:
		return false
	mission = {}
	phase = Phase.IDLE
	chosen_method = ""
	last_along_m = 0.0
	last_lateral_m = 0.0
	_reset_state()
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


func snapshot() -> Dictionary:
	return {
		"mission_id": String(mission.get("mission_id", "")),
		"verb": verb(),
		"phase": phase_name(),
		"chosen_method": chosen_method,
		"progress_m": progress_m,
		"pieces": pieces,
		"objectives_met": objectives_met(),
		"slip": _slip,
		"warning_seen": _warning_seen,
		"needs_resecure": phase == Phase.STOP_TO_SECURE,
		"sites_marked": _marked_sites.size(),
		"seconds_left": _seconds_left,
		"delivery_diverted": delivery_diverted(),
	}


func to_dict() -> Dictionary:
	return {
		"mission_id": String(mission.get("mission_id", "")),
		"phase": phase_name(),
		"chosen_method": chosen_method,
		"progress_m": progress_m,
		"pieces": pieces,
		"last_along_m": last_along_m,
		"slip": _slip,
		"warning_seen": _warning_seen,
		"delivered": _delivered,
		"marked_sites": _marked_sites.duplicate(),
		"seconds_left": _seconds_left,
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
	var progress = _number(data.get("progress_m"))
	var piece_count = _number(data.get("pieces"))
	var along = _number(data.get("last_along_m"))
	var slip = _number(data.get("slip", 0.0))
	if progress == null or piece_count == null or along == null or slip == null:
		return false
	if progress < 0.0 or piece_count < 0.0 or slip < 0.0 or slip > 1.0:
		return false
	if verb() == "stripe":
		var config: Dictionary = mission["verb_config"]
		var span := float(config["start_along_m"]) - float(config["finish_along_m"])
		if progress > span + 0.000001:
			return false

	phase = phase_index
	chosen_method = method
	progress_m = progress
	pieces = int(piece_count)
	last_along_m = along
	_slip = slip
	if verb() == "deliver":
		_warning_seen = bool(data.get("warning_seen", false))
		_delivered = bool(data.get("delivered", false))
		if not chosen_method.is_empty():
			_route_grade = float(mission["verb_config"]["route_grades"][chosen_method])
	if verb() == "swap":
		var sites = data.get("marked_sites", [])
		var seconds = _number(data.get("seconds_left", 0.0))
		if typeof(sites) != TYPE_ARRAY or seconds == null or seconds < 0.0:
			return false
		var config: Dictionary = mission["verb_config"]
		if chosen_method == "Hard" and seconds > float(config["hard_time_limit_s"]) + 0.000001:
			return false
		var known := []
		for row in config["sites"]:
			known.append(String(row["id"]))
		var marked := []
		for value in sites:
			var site_id := String(value)
			if not known.has(site_id) or marked.has(site_id):
				return false
			marked.append(site_id)
		_marked_sites = marked
		_seconds_left = seconds
	return true


func _in_zone(config: Dictionary, prefix: String, along_m: float, lateral_m: float) -> bool:
	var center := Vector2(float(config.get(prefix + "_along_m", 0.0)),
		float(config.get(prefix + "_lateral_m", 0.0)))
	var extent := Vector2(along_m, lateral_m).distance_to(center)
	return extent <= float(config.get(prefix + "_radius_m", 0.0)) + 0.000001


func _site(site_id: String) -> Dictionary:
	if mission.is_empty():
		return {}
	var config: Dictionary = mission["verb_config"]
	for row in config.get("sites", []):
		if String(row.get("id", "")) == site_id:
			return row
	return {}


func _objective_met(objective: Dictionary) -> bool:
	match String(objective.get("kind", "")):
		"paint_span":
			return progress_m + 0.000001 >= float(objective.get("length_m", 0.0))
		"reach_warning":
			return _warning_seen
		"deliver":
			return _delivered
		"mark_site":
			return _marked_sites.has(String(objective.get("site", "")))
	return false


func _reset_progress() -> void:
	progress_m = 0.0
	pieces = 0


func _reset_state() -> void:
	_reset_progress()
	_slip = 0.0
	_warning_seen = false
	_delivered = false
	_route_grade = 0.0
	_marked_sites.clear()
	_seconds_left = 0.0


static func _number(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(value):
		return value
	return null
