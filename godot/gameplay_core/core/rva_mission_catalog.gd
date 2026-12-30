class_name RVAMissionCatalog
extends RefCounted

## Loads engine-independent mission definitions. The thorough contract audit
## lives in tools/mission_contract.py; this guard exists so an invalid definition
## fails loudly at runtime instead of producing a half-configured order.

const WorkOrderSchema := preload("res://core/rva_work_order.gd")
const RoadState := preload("res://core/rva_road_state.gd")

const MISSION_DIR := "res://missions"
const REQUIRED := ["schema_version", "mission_id", "title", "district", "verb",
	"offered_methods", "objectives", "zone", "verb_config"]
const OBJECTIVE_KINDS := {
	"stripe": ["paint_span"],
	"deliver": ["reach_warning", "deliver"],
	"swap": ["mark_site"],
	"patch": ["fill_pothole", "reopen_approach"],
	"tow": ["hitch", "tow_through_gate", "sign_receipt"],
	"block": ["block_segment", "commit_junction"],
	"tail": ["acquire_tail", "tail_gate", "tail_destination"],
}


static func load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


static func load_missions(directory: String = MISSION_DIR) -> Dictionary:
	var missions := {}
	for file in DirAccess.get_files_at(directory):
		if not file.begins_with("M") or not file.ends_with(".json"):
			continue
		var mission = load_json(directory.path_join(file))
		if not (mission is Dictionary):
			push_error("Mission file is not a JSON object: " + file)
			continue
		var problems := validate(mission)
		if not problems.is_empty():
			push_error("%s: %s" % [file, ", ".join(problems)])
			continue
		missions[String(mission["mission_id"])] = mission
	return missions


static func validate(mission: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	for key in REQUIRED:
		if not mission.has(key):
			problems.append("missing " + key)
	if not problems.is_empty():
		return problems
	if int(mission["schema_version"]) != 1:
		problems.append("unsupported schema_version")
	if not WorkOrderSchema.VERBS.has(String(mission["verb"])):
		problems.append("unknown verb " + String(mission["verb"]))
	var methods: Array = mission["offered_methods"]
	if methods.is_empty():
		problems.append("no offered methods")
	for method in methods:
		if not WorkOrderSchema.METHODS.has(String(method)):
			problems.append("unknown method " + String(method))
	var objective_kinds: Array = OBJECTIVE_KINDS.get(String(mission["verb"]), [])
	var objectives: Array = mission["objectives"]
	if objectives.is_empty():
		problems.append("no objectives")
	var objective_ids := PackedStringArray()
	for objective in objectives:
		var objective_id := String(objective.get("id", ""))
		if objective_id.is_empty():
			problems.append("objective without an id")
		elif objective_ids.has(objective_id):
			problems.append("duplicate objective id " + objective_id)
		else:
			objective_ids.append(objective_id)
		var kind := String(objective.get("kind", ""))
		if not objective_kinds.has(kind):
			problems.append("objective kind %s is not valid for %s" % [kind, mission["verb"]])
		if kind == "paint_span" and float(objective.get("length_m", 0.0)) <= 0.0:
			problems.append("paint_span objective length must be positive")
		if kind == "mark_site" and String(objective.get("site", "")).is_empty():
			problems.append("mark_site objective needs its site id")
		if kind == "fill_pothole" and String(objective.get("hole", "")).is_empty():
			problems.append("fill_pothole objective needs its hole id")
		if kind == "hitch" and String(objective.get("target", "")).is_empty():
			problems.append("hitch objective needs its target id")
		if kind == "block_segment" and String(objective.get("segment", "")).is_empty():
			problems.append("block_segment objective needs its segment id")
		if kind == "commit_junction" and String(objective.get("junction", "")).is_empty():
			problems.append("commit_junction objective needs its junction id")
		if kind == "acquire_tail" and String(objective.get("target", "")).is_empty():
			problems.append("acquire_tail objective needs its target id")
		if kind == "tail_gate" and String(objective.get("gate", "")).is_empty():
			problems.append("tail_gate objective needs its gate id")
	var zone: Dictionary = mission["zone"]
	if String(zone.get("id", "")).is_empty():
		problems.append("zone without an id")
	var shape := String(zone.get("shape", "circle"))
	if shape == "corridor":
		var from_along := float(zone.get("from_along_m", 0.0))
		var to_along := float(zone.get("to_along_m", 0.0))
		if not is_finite(from_along) or not is_finite(to_along) or to_along <= from_along:
			problems.append("corridor zone must run from a lower to a higher along")
		if not is_finite(float(zone.get("center_lateral_m", 0.0))):
			problems.append("corridor zone needs a numeric lateral centre")
		var half_width := float(zone.get("half_width_m", 0.0))
		var degraded_width := float(zone.get("degraded_half_width_m", 0.0))
		if not is_finite(half_width) or half_width <= 0.0:
			problems.append("corridor half width must be positive")
		if not is_finite(degraded_width) or degraded_width <= 0.0 or degraded_width > half_width:
			problems.append("degraded corridor half width must be positive and at most the full width")
	elif shape == "circle":
		var radius := float(zone.get("radius_m", 0.0))
		var degraded := float(zone.get("degraded_radius_m", 0.0))
		if not is_finite(radius) or radius <= 0.0:
			problems.append("zone radius must be positive")
		if not is_finite(degraded) or degraded <= 0.0 or degraded > radius:
			problems.append("degraded zone radius must be positive and at most the full radius")
	else:
		problems.append("unknown zone shape " + shape)
	var config: Dictionary = mission["verb_config"]
	var mission_verb := String(mission["verb"])
	if mission_verb == "stripe":
		problems.append_array(_stripe_problems(config))
	elif mission_verb == "deliver":
		problems.append_array(_deliver_problems(config, methods))
	elif mission_verb == "swap":
		problems.append_array(_swap_problems(config, methods, objectives))
	elif mission_verb == "patch":
		problems.append_array(_patch_problems(config, objectives))
	elif mission_verb == "tow":
		problems.append_array(_tow_problems(config, objectives))
	elif mission_verb == "block":
		problems.append_array(_block_problems(config, methods, objectives))
	elif mission_verb == "tail":
		problems.append_array(_tail_problems(config, objectives))
	return problems


static func _stripe_problems(config: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	var start_along := float(config.get("start_along_m", 0.0))
	var finish_along := float(config.get("finish_along_m", 0.0))
	var stroke := float(config.get("stroke_length_m", 0.0))
	if not (finish_along < start_along):
		problems.append("stripe span must finish below its start")
	if not is_finite(stroke) or stroke <= 0.0:
		problems.append("stroke length must be positive")
	if float(config.get("lane_tolerance_m", 0.0)) <= 0.0:
		problems.append("lane tolerance must be positive")
	return problems


static func _deliver_problems(config: Dictionary, methods: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	if String(config.get("direction", "")) != "ascending_along":
		problems.append("a delivery climb must ascend")
	var spawn := float(config.get("spawn_along_m", 0.0))
	var warning := float(config.get("warning_along_m", 0.0))
	var pull_off := float(config.get("pull_off_along_m", 0.0))
	var delivery := float(config.get("delivery_along_m", 0.0))
	if not (spawn < warning and warning < pull_off and pull_off < delivery):
		problems.append("landmarks must ascend: spawn < warning < pull-off < delivery")
	for prefix in ["pull_off", "delivery"]:
		if float(config.get(prefix + "_radius_m", 0.0)) <= 0.0:
			problems.append(prefix + " radius must be positive")
	var stop_speed := float(config.get("stop_speed_mps", 0.0))
	if stop_speed <= 0.0:
		problems.append("stop speed must be positive")
	if float(config.get("max_speed_mps", 0.0)) <= stop_speed:
		problems.append("max speed must exceed the stop speed")
	var grades: Dictionary = config.get("route_grades", {})
	if grades.size() != methods.size():
		problems.append("route grades must name exactly the offered methods")
	for method in methods:
		if not grades.has(String(method)):
			problems.append("missing route grade for " + String(method))
	return problems


static func _swap_problems(config: Dictionary, methods: Array, objectives: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	var speed := float(config.get("interact_speed_mps", 0.0))
	if speed <= 0.0 or speed > 2.0:
		problems.append("interact speed must be a slow walking speed")
	if methods.has("Hard"):
		var limit := float(config.get("hard_time_limit_s", 0.0))
		if limit < 5.0 or limit > 300.0:
			problems.append("hard time limit must be 5 to 300 seconds")
	var sites: Array = config.get("sites", [])
	if sites.is_empty():
		problems.append("no survey sites")
	var site_ids := PackedStringArray()
	for site in sites:
		if String(site.get("id", "")).is_empty():
			problems.append("survey site without an id")
		else:
			site_ids.append(String(site["id"]))
		if float(site.get("radius_m", 0.0)) <= 0.0:
			problems.append("survey site radius must be positive")
	var marked := PackedStringArray()
	for objective in objectives:
		if String(objective.get("kind", "")) == "mark_site":
			marked.append(String(objective.get("site", "")))
	site_ids.sort()
	marked.sort()
	if marked != site_ids:
		problems.append("every configured survey site needs exactly one mark_site objective")
	return problems


static func _patch_problems(config: Dictionary, objectives: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	var stop_speed := float(config.get("stop_speed_mps", 0.0))
	if stop_speed <= 0.0:
		problems.append("patch stop speed must be positive")
	var holes: Array = config.get("holes", [])
	if holes.is_empty():
		problems.append("no potholes")
	var hole_ids := PackedStringArray()
	for hole in holes:
		if String(hole.get("id", "")).is_empty():
			problems.append("pothole without an id")
		else:
			hole_ids.append(String(hole["id"]))
		if float(hole.get("radius_m", 0.0)) <= 0.0:
			problems.append("pothole radius must be positive")
	var filled := PackedStringArray()
	for objective in objectives:
		if String(objective.get("kind", "")) == "fill_pothole":
			filled.append(String(objective.get("hole", "")))
	hole_ids.sort()
	filled.sort()
	if filled != hole_ids:
		problems.append("every configured pothole needs exactly one fill_pothole objective")
	var reopened := 0
	for objective in objectives:
		if String(objective.get("kind", "")) == "reopen_approach":
			reopened += 1
	if reopened != 1:
		problems.append("a patch mission needs exactly one reopen_approach objective")
	var approach: Dictionary = config.get("approach", {})
	if float(approach.get("radius_m", 0.0)) <= 0.0:
		problems.append("approach radius must be positive")
	return problems


static func _tow_problems(config: Dictionary, objectives: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	if String(config.get("direction", "")) != "ascending_along":
		problems.append("a tow run must ascend to the yard gate")
	var stop_speed := float(config.get("stop_speed_mps", 0.0))
	var tow_speed := float(config.get("max_tow_speed_mps", 0.0))
	if stop_speed <= 0.0:
		problems.append("tow stop speed must be positive")
	if tow_speed <= stop_speed:
		problems.append("max tow speed must exceed the stop speed")
	var target: Dictionary = config.get("target", {})
	var gate: Dictionary = config.get("gate", {})
	var receipt: Dictionary = config.get("receipt", {})
	if String(target.get("id", "")).is_empty():
		problems.append("tow target without an id")
	if float(config.get("hitch_radius_m", 0.0)) <= 0.0:
		problems.append("hitch radius must be positive")
	if float(gate.get("half_width_m", 0.0)) <= 0.0:
		problems.append("gate half width must be positive")
	if float(receipt.get("radius_m", 0.0)) <= 0.0:
		problems.append("receipt radius must be positive")
	var spawn := float(config.get("spawn_along_m", 0.0))
	var target_along := float(target.get("along_m", 0.0))
	var gate_along := float(gate.get("along_m", 0.0))
	var receipt_along := float(receipt.get("along_m", 0.0))
	if not (spawn < target_along and target_along < gate_along and gate_along < receipt_along):
		problems.append("landmarks must ascend: spawn < target < gate < receipt")
	var hitched := 0
	var through := 0
	var signed := 0
	for objective in objectives:
		match String(objective.get("kind", "")):
			"hitch":
				hitched += 1
				if String(objective.get("target", "")) != String(target.get("id", "")):
					problems.append("the hitch objective must name the configured tow target")
			"tow_through_gate":
				through += 1
			"sign_receipt":
				signed += 1
	if hitched != 1:
		problems.append("a tow mission needs exactly one hitch objective")
	if through != 1:
		problems.append("a tow mission needs exactly one tow_through_gate objective")
	if signed != 1:
		problems.append("a tow mission needs exactly one sign_receipt objective")
	return problems


static func _tail_problems(config: Dictionary, objectives: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	if String(config.get("direction", "")) != "ascending_along":
		problems.append("a tail run must ascend with its load")
	var stop_speed := float(config.get("stop_speed_mps", 0.0))
	var convoy_speed := float(config.get("convoy_speed_mps", 0.0))
	var tail_speed := float(config.get("max_tail_speed_mps", 0.0))
	if stop_speed <= 0.0:
		problems.append("tail stop speed must be positive")
	if convoy_speed <= stop_speed:
		problems.append("the escorted load must move above the stop speed")
	if tail_speed <= convoy_speed:
		problems.append("max tail speed must exceed the escorted load's speed")
	if float(config.get("lost_wait_s", 0.0)) <= 0.0:
		problems.append("the lost escort wait must be positive")
	var min_gap := float(config.get("min_gap_m", 0.0))
	var max_gap := float(config.get("max_gap_m", 0.0))
	if min_gap <= 0.0:
		problems.append("the closest following gap must be positive")
	if max_gap <= min_gap:
		problems.append("the farthest following gap must exceed the closest")
	if float(config.get("acquire_lateral_m", 0.0)) <= 0.0:
		problems.append("the tail pickup lane must be positive")
	var target: Dictionary = config.get("target", {})
	if String(target.get("id", "")).is_empty():
		problems.append("tail target without an id")
	var gates: Array = config.get("gates", [])
	if gates.is_empty():
		problems.append("no observation gates")
	var gate_ids := PackedStringArray()
	var previous_along := float(target.get("along_m", 0.0))
	for gate in gates:
		var gate_id := String(gate.get("id", ""))
		if gate_id.is_empty():
			problems.append("observation gate without an id")
		elif gate_ids.has(gate_id):
			problems.append("duplicate observation gate " + gate_id)
		else:
			gate_ids.append(gate_id)
		var gate_along := float(gate.get("along_m", 0.0))
		if gate_along <= previous_along:
			problems.append("observation gates must ascend after the load")
		previous_along = gate_along
	var destination: Dictionary = config.get("destination", {})
	if float(destination.get("along_m", 0.0)) <= previous_along:
		problems.append("the destination must sit beyond the last observation gate")
	var acquired := 0
	var arrived := 0
	var observed := PackedStringArray()
	for objective in objectives:
		match String(objective.get("kind", "")):
			"acquire_tail":
				acquired += 1
				if String(objective.get("target", "")) != String(target.get("id", "")):
					problems.append("the acquire_tail objective must name the configured load")
			"tail_gate":
				observed.append(String(objective.get("gate", "")))
			"tail_destination":
				arrived += 1
	if acquired != 1:
		problems.append("a tail mission needs exactly one acquire_tail objective")
	observed.sort()
	gate_ids.sort()
	if observed != gate_ids:
		problems.append("every observation gate needs exactly one tail_gate objective")
	if arrived != 1:
		problems.append("a tail mission needs exactly one tail_destination objective")
	return problems


static func _block_problems(config: Dictionary, methods: Array, objectives: Array) -> PackedStringArray:
	var problems := PackedStringArray()
	if float(config.get("stop_speed_mps", 0.0)) <= 0.0:
		problems.append("block stop speed must be positive")
	var junction: Dictionary = config.get("junction", {})
	if String(junction.get("id", "")).is_empty():
		problems.append("decision junction without an id")
	if float(junction.get("radius_m", 0.0)) <= 0.0:
		problems.append("junction radius must be positive")
	var segments: Array = config.get("segments", [])
	if segments.is_empty():
		problems.append("no approach segments")
	var segment_ids := PackedStringArray()
	var junction_along := float(junction.get("along_m", 0.0))
	for segment in segments:
		var segment_id := String(segment.get("id", ""))
		if segment_id.is_empty():
			problems.append("approach segment without an id")
		elif segment_ids.has(segment_id):
			problems.append("duplicate approach segment " + segment_id)
		else:
			segment_ids.append(segment_id)
		if float(segment.get("radius_m", 0.0)) <= 0.0:
			problems.append("approach segment radius must be positive")
		var states: Dictionary = segment.get("states", {})
		if states.size() != methods.size():
			problems.append("approach segment states must name exactly the offered methods")
		for method in methods:
			if not states.has(String(method)):
				problems.append("missing %s state for %s" % [String(method), segment_id])
			elif not RoadState.STATES.has(String(states[String(method)])):
				problems.append("unknown road state " + String(states[String(method)]))
		if not (float(segment.get("along_m", 0.0)) < junction_along):
			problems.append("approach segments must sit before the decision junction")
	var blocked := PackedStringArray()
	var commits := 0
	for objective in objectives:
		match String(objective.get("kind", "")):
			"block_segment":
				blocked.append(String(objective.get("segment", "")))
			"commit_junction":
				commits += 1
				if String(objective.get("junction", "")) != String(junction.get("id", "")):
					problems.append("the commit_junction objective must name the configured junction")
	segment_ids.sort()
	blocked.sort()
	if blocked != segment_ids:
		problems.append("every configured approach segment needs exactly one block_segment objective")
	if commits != 1:
		problems.append("a block mission needs exactly one commit_junction objective")
	return problems
