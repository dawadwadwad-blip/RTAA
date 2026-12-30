class_name RVAWorkOrder
extends RefCounted

## One v2 Work Order: begin, load or choose, work the authored objectives, file
## the outcome once.
##
## Three verb drivers are ported from the local builds:
##   stripe  - the shipped East Main pass (godot/station_trial)
##   deliver - Hill Climb hauling, ported from ChurchHillJobProgress.h
##   swap    - Survey Stakes marking, ported from SurveyStakesProgress
## patch and tow are authored from their mission beats. block composes
## RVARoadState instead of writing its own road-state rules. tail is authored
## from Ghost Project's escort loop: keep an escorted load in sight through
## authored observation gates.

enum Phase { IDLE, OFFERED, LOADED, ARMED, WORKING, STOP_TO_SECURE, COMPLETE, FILED }

const VERBS := ["stripe", "patch", "tow", "deliver", "swap", "block", "tail"]
const METHODS := ["Kind", "Pointed", "Hard"]
const SUPPORTED_VERBS := ["stripe", "patch", "tow", "deliver", "swap", "block", "tail"]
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
var _filled_holes: Array = []
var _approach_reopened := false
var _hitch_done := false
var _hitched := false
var _through_gate := false
var _receipt_signed := false
var _tow_failures := 0
var _armed_segments: Array = []
var _blocked_segments: Array = []
var _junction_committed := false
var _tail_started := false
var _tail_held := false
var _gates_cleared: Array = []
var _convoy_along_m := 0.0
var _tail_lost := 0
var _tail_missed: Array = []
var _tail_wait_left_s := 0.0
var _destination_reached := false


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
	if mission_verb == "tail":
		_convoy_along_m = float(config["target"]["along_m"])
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
	if verb() == "patch" or verb() == "tow" or verb() == "block" or verb() == "tail":
		# Patching, towing, blocking and escorting all start at the order,
		# not at a route gate.
		if phase != Phase.OFFERED:
			return false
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
	var site := _row("sites", site_id)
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


## Fills one authored pothole. A stopped truck is required, reusing the shared
## stop threshold from ChurchHillJobProgress::IsStopped.
func fill_pothole(hole_id: String, along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "patch" or phase != Phase.WORKING:
		return false
	if not _stopped(speed_mps) or _filled_holes.has(hole_id):
		return false
	var hole := _row("holes", hole_id)
	if hole.is_empty():
		return false
	var center := Vector2(float(hole["along_m"]), float(hole["lateral_m"]))
	if Vector2(along_m, lateral_m).distance_to(center) > float(hole["radius_m"]) + 0.000001:
		return false
	_filled_holes.append(hole_id)
	return true


## Reopens the loading approach once every pothole is filled and the truck is
## stopped inside it. The objectives decide whether that completes the order.
func reopen_approach(along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "patch" or phase != Phase.WORKING:
		return false
	if not _stopped(speed_mps):
		return false
	var config: Dictionary = mission["verb_config"]
	var approach: Dictionary = config.get("approach", {})
	var center := Vector2(float(approach.get("along_m", 0.0)), float(approach.get("lateral_m", 0.0)))
	if Vector2(along_m, lateral_m).distance_to(center) > float(approach.get("radius_m", 0.0)) + 0.000001:
		return false
	for hole in config.get("holes", []):
		if not _filled_holes.has(String(hole["id"])):
			return false
	_approach_reopened = true
	if objectives_met():
		phase = Phase.COMPLETE
	return true


## Hooks the authored stranded vehicle. Requires the truck stopped inside the
## hitch zone and the target named by the mission, exactly like the other
## verb drivers refuse an unknown object.
func attach_tow(target_id: String, along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "tow" or phase != Phase.WORKING:
		return false
	if _hitched or not _stopped(speed_mps):
		return false
	var config: Dictionary = mission["verb_config"]
	var target: Dictionary = config.get("target", {})
	if target_id != String(target.get("id", "")):
		return false
	var center := Vector2(float(target.get("along_m", 0.0)), float(target.get("lateral_m", 0.0)))
	if Vector2(along_m, lateral_m).distance_to(center) > float(config.get("hitch_radius_m", 0.0)) + 0.000001:
		return false
	_hitched = true
	_hitch_done = true
	return true


## Samples the towed pair. Too much speed, or a gatepost met outside the narrow
## opening, pops the hitch: the tow has to be reattached before the run can
## pass the gate or reach the receipt.
func advance_tow(along_m: float, lateral_m: float, speed_mps: float) -> Dictionary:
	if mission.is_empty() or verb() != "tow" or phase != Phase.WORKING:
		return snapshot()
	if not _hitched:
		return snapshot()
	if not is_finite(along_m) or not is_finite(lateral_m) or not is_finite(speed_mps):
		return snapshot()
	var config: Dictionary = mission["verb_config"]
	if speed_mps > float(config.get("max_tow_speed_mps", 0.0)):
		_detach_tow()
		return snapshot()
	var gate: Dictionary = config.get("gate", {})
	var gate_along := float(gate.get("along_m", 0.0))
	if not _through_gate and along_m >= gate_along:
		var gate_offset := absf(lateral_m - float(gate.get("lateral_m", 0.0)))
		if gate_offset > float(gate.get("half_width_m", 0.0)) + 0.000001:
			_detach_tow()
			return snapshot()
		_through_gate = true
	last_along_m = along_m
	last_lateral_m = lateral_m
	return snapshot()


## Signs the return receipt at the yard office: the towed truck must have passed
## the gate and be stopped inside the receipt zone.
func sign_receipt(along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "tow" or phase != Phase.WORKING:
		return false
	if not _hitched or not _through_gate or not _stopped(speed_mps):
		return false
	var config: Dictionary = mission["verb_config"]
	var receipt: Dictionary = config.get("receipt", {})
	var center := Vector2(float(receipt.get("along_m", 0.0)), float(receipt.get("lateral_m", 0.0)))
	if Vector2(along_m, lateral_m).distance_to(center) > float(receipt.get("radius_m", 0.0)) + 0.000001:
		return false
	_receipt_signed = true
	if objectives_met():
		phase = Phase.COMPLETE
	return true


## Arms the authored road-segment state for one bridge approach. RVARoadState
## owns the one-stroke rule and the deferred application; the order only insists
## on a stopped truck at that approach and records the arming.
func set_block(road, segment_id: String, along_m: float, lateral_m: float,
		speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "block" or phase != Phase.WORKING:
		return false
	if road == null or not _stopped(speed_mps):
		return false
	if _armed_segments.has(segment_id) or _blocked_segments.has(segment_id):
		return false
	var segment := _row("segments", segment_id)
	if segment.is_empty():
		return false
	var center := Vector2(float(segment["along_m"]), float(segment["lateral_m"]))
	if Vector2(along_m, lateral_m).distance_to(center) > float(segment["radius_m"]) + 0.000001:
		return false
	var states: Dictionary = segment.get("states", {})
	if not states.has(chosen_method):
		return false
	if not road.set_state(segment_id, String(states[chosen_method])):
		return false
	_armed_segments.append(segment_id)
	return true


## Applies the armed states at the authored decision junction, where traffic
## reroutes. The order records which authored states became authoritative; a
## junction that applies none of them is refused.
func commit_block(road, junction_id: String, along_m: float, lateral_m: float,
		speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "block" or phase != Phase.WORKING:
		return false
	if road == null or not _stopped(speed_mps) or _armed_segments.is_empty():
		return false
	var config: Dictionary = mission["verb_config"]
	var junction: Dictionary = config.get("junction", {})
	if junction_id != String(junction.get("id", "")):
		return false
	var center := Vector2(float(junction.get("along_m", 0.0)), float(junction.get("lateral_m", 0.0)))
	if Vector2(along_m, lateral_m).distance_to(center) > float(junction.get("radius_m", 0.0)) + 0.000001:
		return false
	if road.commit(junction_id) <= 0:
		return false
	var before := _blocked_segments.size()
	for segment in config.get("segments", []):
		var segment_id := String(segment["id"])
		if not _armed_segments.has(segment_id) or _blocked_segments.has(segment_id):
			continue
		var states: Dictionary = segment.get("states", {})
		if road.state(segment_id) == String(states.get(chosen_method, "")):
			_blocked_segments.append(segment_id)
	if _blocked_segments.size() == before:
		return false
	_junction_committed = true
	if objectives_met():
		phase = Phase.COMPLETE
	return true


## Picks up the escorted load. The truck must be stopped inside the authored
## following band and lane, so a dropped escort is reacquired by catching back
## up rather than by crowding the load. Mirrors the tow hook's reattach rule.
func acquire_tail(target_id: String, along_m: float, lateral_m: float, speed_mps: float) -> bool:
	if mission.is_empty() or verb() != "tail" or phase != Phase.WORKING:
		return false
	if _tail_held or not _stopped(speed_mps):
		return false
	if not is_finite(along_m) or not is_finite(lateral_m):
		return false
	var config: Dictionary = mission["verb_config"]
	var target: Dictionary = config.get("target", {})
	if target_id != String(target.get("id", "")):
		return false
	var gap := _convoy_along_m - along_m
	if gap < float(config.get("min_gap_m", 0.0)) - 0.000001:
		return false
	if gap > float(config.get("max_gap_m", 0.0)) + 0.000001:
		return false
	var lane := absf(lateral_m - float(target.get("lateral_m", 0.0)))
	if lane > float(config.get("acquire_lateral_m", 0.0)) + 0.000001:
		return false
	_tail_held = true
	_tail_started = true
	_tail_wait_left_s = 0.0
	return true


## Samples the escort. The load advances on its own beat; the tail holds while
## the gap stays inside the authored band, clearing every observation gate it
## passes, and is dropped when the truck crowds the load, falls out of sight or
## drives faster than the authored cap. A dropped load holds only for
## `lost_wait_s`; after that it carries on unescorted, so a gate it passes alone
## is missed for good.
func advance_tail(along_m: float, lateral_m: float, speed_mps: float,
		delta_s: float) -> Dictionary:
	if mission.is_empty() or verb() != "tail" or phase != Phase.WORKING:
		return snapshot()
	if not is_finite(delta_s) or delta_s <= 0.0:
		return snapshot()
	var config: Dictionary = mission["verb_config"]
	if not _tail_held:
		# The load stays parked until the first pickup, then waits out the
		# authored window before carrying on without its escort.
		if not _tail_started:
			return snapshot()
		if _tail_wait_left_s > 0.0:
			_tail_wait_left_s = maxf(0.0, _tail_wait_left_s - delta_s)
			return snapshot()
		var lone_previous := _move_convoy(config, delta_s)
		_record_tail_sample(config, lone_previous, false)
		return snapshot()
	if not is_finite(along_m) or not is_finite(lateral_m) or not is_finite(speed_mps):
		return snapshot()
	var previous := _move_convoy(config, delta_s)
	var in_band := _in_tail_band(config, along_m, speed_mps)
	_record_tail_sample(config, previous, in_band)
	if not in_band:
		_tail_held = false
		_tail_lost += 1
		_tail_wait_left_s = float(config.get("lost_wait_s", 0.0))
		last_along_m = along_m
		last_lateral_m = lateral_m
		return snapshot()
	last_along_m = along_m
	last_lateral_m = lateral_m
	if objectives_met():
		phase = Phase.COMPLETE
	return snapshot()


## Moves the escorted load one sample and returns the position it started from,
## so the caller can say which gates it crossed.
func _move_convoy(config: Dictionary, delta_s: float) -> float:
	var previous := _convoy_along_m
	var destination_along := float(config.get("destination", {}).get("along_m", 0.0))
	_convoy_along_m = minf(
		previous + float(config.get("convoy_speed_mps", 0.0)) * delta_s,
		destination_along)
	return previous


## Records every gate the load crossed on this sample. A gate counts as observed
## only when the escort held the band as the load passed it; otherwise it is
## recorded as missed and can never clear later. Arrival is only recorded on an
## observed sample, so a load that reaches the trailer alone parks there without
## completing the order.
func _record_tail_sample(config: Dictionary, previous: float, observed: bool) -> void:
	for gate in config.get("gates", []):
		var gate_id := String(gate["id"])
		if _gates_cleared.has(gate_id) or _tail_missed.has(gate_id):
			continue
		var gate_along := float(gate["along_m"])
		if previous + 0.000001 >= gate_along or _convoy_along_m + 0.000001 < gate_along:
			continue
		if observed:
			_gates_cleared.append(gate_id)
		else:
			_tail_missed.append(gate_id)
	var destination_along := float(config.get("destination", {}).get("along_m", 0.0))
	if observed and _convoy_along_m + 0.000001 >= destination_along:
		_destination_reached = true


## Sight is the authored gap band plus the speed cap; the lane is a pickup rule,
## checked by acquire_tail, not a per-sample one.
func _in_tail_band(config: Dictionary, along_m: float, speed_mps: float) -> bool:
	if speed_mps > float(config.get("max_tail_speed_mps", 0.0)) + 0.000001:
		return false
	var gap := _convoy_along_m - along_m
	return gap >= float(config.get("min_gap_m", 0.0)) - 0.000001 \
		and gap <= float(config.get("max_gap_m", 0.0)) + 0.000001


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
## cones and a point inside this mission's work zone. A circle zone shrinks its
## radius with district Strain; a corridor zone shrinks its half width, so the
## same pose stops being authorized as an area degrades.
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
	if String(zone.get("shape", "circle")) == "corridor":
		var from_along := float(zone.get("from_along_m", 0.0))
		var to_along := float(zone.get("to_along_m", 0.0))
		var lateral := absf(point.y - float(zone.get("center_lateral_m", 0.0)))
		return point.x >= from_along - 0.000001 and point.x <= to_along + 0.000001 \
			and lateral <= effective_half_width(district_strain) + 0.000001
	var center := Vector2(float(zone.get("center_along_m", 0.0)),
		float(zone.get("center_lateral_m", 0.0)))
	return point.distance_to(center) <= effective_radius(district_strain) + 0.000001


func effective_radius(district_strain: int) -> float:
	if mission.is_empty():
		return 0.0
	var zone: Dictionary = mission["zone"]
	var full := float(zone.get("radius_m", 0.0))
	var reduced := float(zone.get("degraded_radius_m", 0.0))
	var share := float(clampi(district_strain, 0, 3)) / 3.0
	return lerpf(full, reduced, share)


func effective_half_width(district_strain: int) -> float:
	if mission.is_empty():
		return 0.0
	var zone: Dictionary = mission["zone"]
	var full := float(zone.get("half_width_m", 0.0))
	var reduced := float(zone.get("degraded_half_width_m", 0.0))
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
		"holes_filled": _filled_holes.size(),
		"approach_reopened": _approach_reopened,
		"hitched": _hitched,
		"through_gate": _through_gate,
		"receipt_signed": _receipt_signed,
		"tow_failures": _tow_failures,
		"segments_blocked": _blocked_segments.size(),
		"junction_committed": _junction_committed,
		"tail_started": _tail_started,
		"tail_held": _tail_held,
		"gates_cleared": _gates_cleared.size(),
		"gates_missed": _tail_missed.size(),
		"convoy_along_m": _convoy_along_m,
		"tail_wait_left_s": _tail_wait_left_s,
		"tail_lost": _tail_lost,
		"destination_reached": _destination_reached,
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
		"filled_holes": _filled_holes.duplicate(),
		"approach_reopened": _approach_reopened,
		"hitch_done": _hitch_done,
		"hitched": _hitched,
		"through_gate": _through_gate,
		"receipt_signed": _receipt_signed,
		"tow_failures": _tow_failures,
		"armed_segments": _armed_segments.duplicate(),
		"blocked_segments": _blocked_segments.duplicate(),
		"junction_committed": _junction_committed,
		"tail_started": _tail_started,
		"tail_held": _tail_held,
		"gates_cleared": _gates_cleared.duplicate(),
		"gates_missed": _tail_missed.duplicate(),
		"convoy_along_m": _convoy_along_m,
		"tail_wait_left_s": _tail_wait_left_s,
		"tail_lost": _tail_lost,
		"destination_reached": _destination_reached,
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
		var stripe_config: Dictionary = mission["verb_config"]
		var span := float(stripe_config["start_along_m"]) - float(stripe_config["finish_along_m"])
		if progress > span + 0.000001:
			return false
	var warning_seen := bool(data.get("warning_seen", false))
	var delivered := bool(data.get("delivered", false))
	var route_grade := 0.0
	if verb() == "deliver" and not method.is_empty():
		var grades: Dictionary = mission["verb_config"]["route_grades"]
		if not grades.has(method):
			return false
		route_grade = float(grades[method])
	var seconds_left := 0.0
	var marked := []
	if verb() == "swap":
		var sites = data.get("marked_sites", [])
		var seconds = _number(data.get("seconds_left", 0.0))
		if typeof(sites) != TYPE_ARRAY or seconds == null or seconds < 0.0:
			return false
		var swap_config: Dictionary = mission["verb_config"]
		if method == "Hard" and seconds > float(swap_config["hard_time_limit_s"]) + 0.000001:
			return false
		var known := []
		for row in swap_config["sites"]:
			known.append(String(row["id"]))
		for value in sites:
			var site_id := String(value)
			if not known.has(site_id) or marked.has(site_id):
				return false
			marked.append(site_id)
		seconds_left = seconds
	var filled := []
	var reopened := false
	if verb() == "patch":
		var holes = data.get("filled_holes", [])
		if typeof(holes) != TYPE_ARRAY:
			return false
		var known_holes := []
		for row in mission["verb_config"].get("holes", []):
			known_holes.append(String(row["id"]))
		for value in holes:
			var hole_id := String(value)
			if not known_holes.has(hole_id) or filled.has(hole_id):
				return false
			filled.append(hole_id)
		reopened = bool(data.get("approach_reopened", false))
	var hitched := false
	var hitch_done := false
	var through_gate := false
	var receipt_signed := false
	var tow_failures := 0
	if verb() == "tow":
		var failures = _number(data.get("tow_failures", 0))
		if failures == null or failures < 0.0:
			return false
		hitched = bool(data.get("hitched", false))
		hitch_done = bool(data.get("hitch_done", false))
		through_gate = bool(data.get("through_gate", false))
		receipt_signed = bool(data.get("receipt_signed", false))
		# The stages only make sense in order: a gate needs the hook, a receipt
		# needs the gate. A save claiming otherwise is rejected whole.
		if (hitched or through_gate or receipt_signed) and not hitch_done:
			return false
		if receipt_signed and not through_gate:
			return false
		tow_failures = int(failures)
	var armed := []
	var blocked := []
	var junction_committed := false
	if verb() == "block":
		var armed_value = data.get("armed_segments", [])
		var blocked_value = data.get("blocked_segments", [])
		if typeof(armed_value) != TYPE_ARRAY or typeof(blocked_value) != TYPE_ARRAY:
			return false
		var known := PackedStringArray()
		for row in mission["verb_config"].get("segments", []):
			known.append(String(row["id"]))
		for value in armed_value:
			var armed_id := String(value)
			if not known.has(armed_id) or armed.has(armed_id) or blocked.has(armed_id):
				return false
			armed.append(armed_id)
		for value in blocked_value:
			var blocked_id := String(value)
			if not known.has(blocked_id) or blocked.has(blocked_id) or not armed.has(blocked_id):
				return false
			blocked.append(blocked_id)
		junction_committed = bool(data.get("junction_committed", false))
		if junction_committed and blocked.is_empty():
			return false
	var tail_started := false
	var tail_held := false
	var gates: Array = []
	var missed: Array = []
	var convoy_along := 0.0
	var tail_lost := 0
	var tail_wait_left := 0.0
	var destination_reached := false
	if verb() == "tail":
		var lost = _number(data.get("tail_lost", 0))
		var convoy = _number(data.get("convoy_along_m", 0.0))
		var wait_left = _number(data.get("tail_wait_left_s", 0.0))
		if lost == null or lost < 0.0 or convoy == null or wait_left == null or wait_left < 0.0:
			return false
		var gates_value = data.get("gates_cleared", [])
		var missed_value = data.get("gates_missed", [])
		if typeof(gates_value) != TYPE_ARRAY or typeof(missed_value) != TYPE_ARRAY:
			return false
		var tail_config: Dictionary = mission["verb_config"]
		if wait_left > float(tail_config.get("lost_wait_s", 0.0)) + 0.000001:
			return false
		var known_gates := PackedStringArray()
		var gate_along := {}
		for row in tail_config.get("gates", []):
			known_gates.append(String(row["id"]))
			gate_along[String(row["id"])] = float(row["along_m"])
		for value in gates_value:
			var gate_id := String(value)
			if not known_gates.has(gate_id) or gates.has(gate_id):
				return false
			gates.append(gate_id)
		for value in missed_value:
			var missed_id := String(value)
			if not known_gates.has(missed_id) or gates.has(missed_id) or missed.has(missed_id):
				return false
			if float(gate_along[missed_id]) > convoy + 0.000001:
				return false
			missed.append(missed_id)
		tail_started = bool(data.get("tail_started", false))
		tail_held = bool(data.get("tail_held", false))
		destination_reached = bool(data.get("destination_reached", false))
		var start_along := float(tail_config["target"]["along_m"])
		var finish_along := float(tail_config["destination"]["along_m"])
		if convoy < start_along - 0.000001 or convoy > finish_along + 0.000001:
			return false
		# The escort only makes sense in order: a held tail, an observed or a
		# missed gate and an arrival all need the pickup, and an arrival needs
		# every authored gate either observed or missed.
		if (tail_held or destination_reached or not gates.is_empty() \
				or not missed.is_empty()) and not tail_started:
			return false
		if destination_reached and gates.size() + missed.size() != known_gates.size():
			return false
		convoy_along = convoy
		tail_lost = int(lost)
		tail_wait_left = wait_left

	# Everything validated: apply in one step so a rejected save changes nothing.
	phase = phase_index
	chosen_method = method
	progress_m = progress
	pieces = int(piece_count)
	last_along_m = along
	_slip = slip
	if verb() == "deliver":
		_warning_seen = warning_seen
		_delivered = delivered
		_route_grade = route_grade
	if verb() == "swap":
		_marked_sites = marked
		_seconds_left = seconds_left
	if verb() == "patch":
		_filled_holes = filled
		_approach_reopened = reopened
	if verb() == "tow":
		_hitched = hitched
		_hitch_done = hitch_done
		_through_gate = through_gate
		_receipt_signed = receipt_signed
		_tow_failures = tow_failures
	if verb() == "block":
		_armed_segments = armed
		_blocked_segments = blocked
		_junction_committed = junction_committed
	if verb() == "tail":
		_tail_started = tail_started
		_tail_held = tail_held
		_gates_cleared = gates
		_tail_missed = missed
		_convoy_along_m = convoy_along
		_tail_wait_left_s = tail_wait_left
		_tail_lost = tail_lost
		_destination_reached = destination_reached
	return true


func _in_zone(config: Dictionary, prefix: String, along_m: float, lateral_m: float) -> bool:
	var center := Vector2(float(config.get(prefix + "_along_m", 0.0)),
		float(config.get(prefix + "_lateral_m", 0.0)))
	var extent := Vector2(along_m, lateral_m).distance_to(center)
	return extent <= float(config.get(prefix + "_radius_m", 0.0)) + 0.000001


func _row(list_key: String, row_id: String) -> Dictionary:
	if mission.is_empty():
		return {}
	var config: Dictionary = mission["verb_config"]
	for row in config.get(list_key, []):
		if String(row.get("id", "")) == row_id:
			return row
	return {}


func _detach_tow() -> void:
	_hitched = false
	_tow_failures += 1


func _stopped(speed_mps: float) -> bool:
	if not is_finite(speed_mps) or speed_mps < 0.0:
		return false
	return speed_mps <= float(mission["verb_config"]["stop_speed_mps"])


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
		"fill_pothole":
			return _filled_holes.has(String(objective.get("hole", "")))
		"reopen_approach":
			return _approach_reopened
		"hitch":
			return _hitch_done
		"tow_through_gate":
			return _through_gate
		"sign_receipt":
			return _receipt_signed
		"block_segment":
			return _blocked_segments.has(String(objective.get("segment", "")))
		"commit_junction":
			return _junction_committed
		"acquire_tail":
			return _tail_started
		"tail_gate":
			return _gates_cleared.has(String(objective.get("gate", "")))
		"tail_destination":
			return _destination_reached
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
	_filled_holes.clear()
	_approach_reopened = false
	_hitch_done = false
	_hitched = false
	_through_gate = false
	_receipt_signed = false
	_tow_failures = 0
	_armed_segments.clear()
	_blocked_segments.clear()
	_junction_committed = false
	_tail_started = false
	_tail_held = false
	_gates_cleared.clear()
	_tail_missed.clear()
	_convoy_along_m = 0.0
	_tail_wait_left_s = 0.0
	_tail_lost = 0
	_destination_reached = false


static func _number(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(value):
		return value
	return null
