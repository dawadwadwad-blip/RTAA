class_name RVAAutumnCampaign
extends RefCounted

## Portable Autumn campaign: mission availability, interactions, choices,
## objectives, the journal, the rehearsal calendar and a versioned save.
##
## The Pilot story is authoritative and the production campaign keeps its own
## version-4 save. This object is a portable fixture: it never loads the
## Richmond scene and it never writes the production profile.

const VERSION := 1
const MONTHS := ["September", "October", "November", "December", "January", "February",
	"March", "April", "May", "June", "July", "August"]
const SEASONS := ["Autumn", "Winter", "Spring", "Summer"]
const TRUST_DEFAULT := 50
const WAIVER_MAX := 2

var definition: Dictionary
var data: Dictionary
var error := ""

var _missions := {}
var _interactions := {}
var _objectives := {}
var _objective_for_interaction := {}


func _init(source: Dictionary = {}) -> void:
	definition = source
	_index()
	data = fresh()


func _index() -> void:
	_missions.clear()
	_interactions.clear()
	_objectives.clear()
	_objective_for_interaction.clear()
	for mission in definition.get("missions", []):
		var mission_id := String(mission.get("id", ""))
		if mission_id.is_empty():
			continue
		_missions[mission_id] = mission
		for objective in mission.get("objectives", []):
			var objective_id := String(objective.get("id", ""))
			_objectives[objective_id] = objective
			_objective_for_interaction[String(objective.get("interaction", ""))] = objective_id
	for interaction in definition.get("interactions", []):
		_interactions[String(interaction.get("id", ""))] = interaction


func fresh() -> Dictionary:
	var trust := {}
	for district in definition.get("districts", []):
		trust[String(district)] = TRUST_DEFAULT
	return {"version": VERSION, "month": int(definition.get("start_month", 0)),
		"season": SEASONS[0], "trust": trust, "scandal": 0, "waivers": WAIVER_MAX,
		"waiver_until": -1, "missions": {}, "flags": {}, "choices": {},
		"journal": []}


func mission_definition(mission_id: String) -> Dictionary:
	return _missions.get(mission_id, {})


func interaction_definition(interaction_id: String) -> Dictionary:
	return _interactions.get(interaction_id, {})


func mission_state(mission_id: String) -> Dictionary:
	if not data.missions.has(mission_id):
		data.missions[mission_id] = {"started": false, "completed": false,
			"objectives": {}, "started_month": -1, "completed_month": -1}
	return data.missions[mission_id]


func active_mission() -> String:
	for mission_id in data.missions:
		var state: Dictionary = data.missions[mission_id]
		if state.get("started", false) and not state.get("completed", false):
			return String(mission_id)
	return ""


## The next mission in authored order that prerequisites allow.
func available() -> Array:
	var result: Array = []
	for mission_id in _missions:
		if is_available(String(mission_id)):
			result.append(String(mission_id))
	result.sort_custom(func(a: String, b: String) -> bool:
		return int(_missions[a].get("order", 0)) < int(_missions[b].get("order", 0)))
	return result


func is_available(mission_id: String) -> bool:
	var mission: Dictionary = _missions.get(mission_id, {})
	if mission.is_empty():
		return false
	var state: Dictionary = mission_state(mission_id)
	if state.get("completed", false):
		return false
	if not active_mission().is_empty() and active_mission() != mission_id:
		return false
	for required in mission.get("requires_missions", []):
		if not mission_state(String(required)).get("completed", false):
			return false
	for flag in mission.get("requires_flags", []):
		if not bool(data.flags.get(String(flag), false)):
			return false
	return true


func start(mission_id: String) -> Dictionary:
	if not _missions.has(mission_id):
		return _fail("Unknown mission.")
	if mission_state(mission_id).get("completed", false):
		return _fail("That mission is already recorded.")
	var active := active_mission()
	if not active.is_empty() and active != mission_id:
		return _fail("Finish %s before starting another mission." % active)
	var state := mission_state(mission_id)
	if state.get("started", false):
		return _fail("That mission is already underway.")
	if not is_available(mission_id):
		return _fail(_unavailable_reason(mission_id))
	state.started = true
	state.started_month = data.month
	return _ok("Started %s." % String(_missions[mission_id].get("title", mission_id)))


func _unavailable_reason(mission_id: String) -> String:
	var mission: Dictionary = _missions[mission_id]
	for required in mission.get("requires_missions", []):
		if not mission_state(String(required)).get("completed", false):
			return "Requires %s to be completed first." % String(required)
	for flag in mission.get("requires_flags", []):
		if not bool(data.flags.get(String(flag), false)):
			return "Requires the earlier record: " + String(flag).replace("_", " ") + "."
	return "That mission is not available yet."


## Shows or records one interaction. A choice interaction without a choice_id
## returns the menu; repeating a recorded interaction never applies its effects
## twice.
func interact(interaction_id: String, choice_id: String = "") -> Dictionary:
	var interaction: Dictionary = _interactions.get(interaction_id, {})
	if interaction.is_empty():
		return _fail("Unknown interaction.")
	var mission_id := String(interaction.get("mission", ""))
	var state := mission_state(mission_id)
	if not state.get("started", false) or state.get("completed", false):
		return _fail("That encounter is not active.")
	var blocked := _missing(interaction.get("requires", {}))
	if not blocked.is_empty():
		return _fail(blocked)
	var objective_id := String(_objective_for_interaction.get(interaction_id, ""))
	var choices := _choices(interaction)
	if choices.is_empty():
		if not objective_id.is_empty() and state.objectives.has(objective_id):
			return _fail("Already recorded with this contact.")
		_apply(interaction.get("effects", {}))
		_record_objective(mission_id, objective_id)
		return {"ok": true, "message": "Recorded.", "speaker": String(interaction.get("speaker", "")),
			"lines": interaction.get("lines", []), "choices": [], "mission": mission_id}
	if not choice_id.is_empty():
		var choice := _choice(interaction, choice_id)
		if choice.is_empty():
			return _fail("That response is not available.")
		if not String(data.choices.get(interaction_id, "")).is_empty():
			return _fail("That response is already recorded.")
		var reason := _missing(choice.get("requires", {}))
		if not reason.is_empty():
			return _fail(reason)
		_apply(choice.get("effects", {}))
		data.choices[interaction_id] = choice_id
		_record_objective(mission_id, objective_id)
		return {"ok": true, "message": "Response recorded.", "speaker": String(interaction.get("speaker", "")),
			"lines": interaction.get("lines", []), "choice": choice_id, "mission": mission_id}
	return {"ok": true, "message": "Choose a response.", "speaker": String(interaction.get("speaker", "")),
		"lines": interaction.get("lines", []), "choices": _choice_views(interaction), "mission": mission_id}


func _choices(interaction: Dictionary) -> Array:
	return interaction.get("choices", [])


func _choice(interaction: Dictionary, choice_id: String) -> Dictionary:
	for choice in _choices(interaction):
		if String(choice.get("id", "")) == choice_id:
			return choice
	return {}


func _choice_views(interaction: Dictionary) -> Array:
	var views: Array = []
	for choice in _choices(interaction):
		var reason := _missing(choice.get("requires", {}))
		views.append({"id": String(choice.get("id", "")), "label": String(choice.get("label", "")),
			"available": reason.is_empty(), "reason": reason})
	return views


func chosen(interaction_id: String) -> String:
	return String(data.choices.get(interaction_id, ""))


## Records a mission completion receipt once every required objective is done.
func finish(mission_id: String) -> Dictionary:
	var mission: Dictionary = _missions.get(mission_id, {})
	if mission.is_empty():
		return _fail("Unknown mission.")
	var state := mission_state(mission_id)
	if state.get("completed", false):
		return _fail("That mission already has its receipt.")
	if not state.get("started", false):
		return _fail("That mission has not started.")
	var missing: Array = []
	for objective in mission.get("objectives", []):
		if bool(objective.get("optional", false)):
			continue
		if not state.objectives.has(String(objective.get("id", ""))):
			missing.append(String(objective.get("label", objective.get("id", ""))))
	if not missing.is_empty():
		return _fail("Unfinished objectives: " + ", ".join(missing))
	state.completed = true
	state.completed_month = data.month
	_apply(mission.get("on_complete", {}))
	data.journal.append({"month": data.month,
		"mission": mission_id, "text": String(mission.get("journal", "Mission complete."))})
	return _ok("Completed %s." % String(mission.get("title", mission_id)))


func _record_objective(mission_id: String, objective_id: String) -> void:
	if objective_id.is_empty():
		return
	mission_state(mission_id).objectives[objective_id] = true


func _missing(requirements: Dictionary) -> String:
	for objective_id in requirements.get("objectives", []):
		if not bool(_objectives.has(String(objective_id))):
			return "Unknown requirement."
		var owner := ""
		for mission_id in _missions:
			if mission_state(String(mission_id)).objectives.has(String(objective_id)):
				owner = String(mission_id)
				break
		if owner.is_empty():
			return "Finish the earlier objective first."
	for flag in requirements.get("flags", []):
		if not bool(data.flags.get(String(flag), false)):
			return "The earlier record is missing: " + String(flag).replace("_", " ") + "."
	if requirements.has("waivers_min") and int(data.waivers) < int(requirements["waivers_min"]):
		return "No Waiver remains this season."
	if requirements.has("month_min") and int(data.month) < int(requirements["month_min"]):
		return "That date has not arrived."
	return ""


func _apply(effects: Dictionary) -> void:
	for district in effects.get("trust", {}):
		var key := String(district)
		data.trust[key] = clampi(int(data.trust.get(key, TRUST_DEFAULT)) + int(effects["trust"][district]), 0, 100)
	data.scandal = clampi(int(data.scandal) + int(effects.get("scandal", 0)), 0, 100)
	data.waivers = clampi(int(data.waivers) + int(effects.get("waivers", 0)), 0, WAIVER_MAX)
	if effects.has("waiver_months"):
		data.waiver_until = clampi(int(data.month) + int(effects["waiver_months"]), -1, 12)
	for flag in effects.get("flags", {}):
		data.flags[String(flag)] = effects["flags"][flag]
	if effects.has("month"):
		data.month = clampi(int(effects["month"]), 0, 11)
	data.season = season()


func season() -> String:
	return SEASONS[clampi(int(data.month) / 3, 0, 3)]


func trust(district: String) -> int:
	return int(data.trust.get(district, TRUST_DEFAULT))


func calendar() -> Dictionary:
	var milestone := ""
	for mission_id in ["A1", "A2", "A3", "A4", "A5"]:
		if mission_state(mission_id).get("completed", false):
			milestone = mission_id
	return {"month": int(data.month), "month_name": MONTHS[int(data.month)],
		"season": season(), "waivers": int(data.waivers), "waiver_until": int(data.waiver_until),
		"waiver_active": int(data.month) < int(data.waiver_until), "milestone": milestone}


func journal() -> Array:
	return data.journal


func progress() -> Dictionary:
	var mission_id := active_mission()
	if mission_id.is_empty():
		return {"mission": "", "done": 0, "total": 0}
	var mission: Dictionary = _missions[mission_id]
	var done := 0
	var total := 0
	for objective in mission.get("objectives", []):
		if bool(objective.get("optional", false)):
			continue
		total += 1
		if mission_state(mission_id).objectives.has(String(objective.get("id", ""))):
			done += 1
	return {"mission": mission_id, "done": done, "total": total}


## A corrupt or foreign save is rejected without changing the live record.
func valid(state: Variant) -> bool:
	if not state is Dictionary or int(state.get("version", -1)) != VERSION:
		return false
	if not state.get("month") is int or int(state.month) < 0 or int(state.month) > 11:
		return false
	if not state.get("scandal") is int or int(state.scandal) < 0 or int(state.scandal) > 100:
		return false
	if not state.get("waivers") is int or int(state.waivers) < 0 or int(state.waivers) > WAIVER_MAX:
		return false
	if not state.get("waiver_until") is int or int(state.waiver_until) < -1 or int(state.waiver_until) > 12:
		return false
	if not state.get("trust") is Dictionary or not state.get("flags") is Dictionary \
			or not state.get("choices") is Dictionary or not state.get("missions") is Dictionary \
			or not state.get("journal") is Array:
		return false
	for district in definition.get("districts", []):
		var score = state.trust.get(String(district))
		if not score is int or int(score) < 0 or int(score) > 100:
			return false
	for mission_id in state.missions:
		if not _missions.has(String(mission_id)):
			return false
		var saved: Variant = state.missions[mission_id]
		if not saved is Dictionary or not saved.get("started") is bool or not saved.get("completed") is bool:
			return false
		if not saved.get("objectives") is Dictionary:
			return false
		for objective_id in saved.objectives:
			if not _objectives.has(String(objective_id)):
				return false
	for interaction_id in state.choices:
		var interaction: Dictionary = _interactions.get(String(interaction_id), {})
		if interaction.is_empty() or _choice(interaction, String(state.choices[interaction_id])).is_empty():
			return false
	for entry in state.journal:
		if not entry is Dictionary or not entry.get("text") is String or not entry.get("month") is int:
			return false
	return true


## Old fixture records gain the current fields instead of being discarded.
func migrate(state: Variant) -> Variant:
	if not state is Dictionary:
		return null
	var version := int(state.get("version", 0))
	if version > VERSION:
		return null
	var next: Dictionary = state.duplicate(true)
	var defaults := fresh()
	for key in defaults:
		if not next.has(key):
			next[key] = defaults[key]
	for district in defaults.trust:
		if not next.trust.has(district):
			next.trust[district] = TRUST_DEFAULT
	next.version = VERSION
	next.season = SEASONS[clampi(int(next.month) / 3, 0, 3)]
	return next


func save(path: String) -> bool:
	error = ""
	if not valid(data):
		error = "The campaign record is invalid and was not written."
		return false
	var config := ConfigFile.new()
	config.set_value("autumn", "state", data)
	var temporary := path + ".tmp"
	if config.save(temporary) != OK or DirAccess.rename_absolute(temporary, path) != OK:
		error = "Could not write the portable campaign record."
		return false
	return true


func load_file(path: String) -> bool:
	error = ""
	var config := ConfigFile.new()
	var result := config.load(path)
	if result == ERR_FILE_NOT_FOUND:
		error = "No portable campaign record exists yet."
		return false
	if result != OK:
		error = "The portable campaign record could not be read."
		return false
	var stored: Variant = config.get_value("autumn", "state", null)
	if not stored is Dictionary:
		error = "The portable campaign record has no state."
		return false
	var migrated: Variant = migrate(stored)
	if migrated == null or not valid(migrated):
		error = "The portable campaign record needs a compatible version."
		return false
	data = migrated
	return true


func clone():
	var copy = get_script().new(definition)
	copy.data = data.duplicate(true)
	return copy


func _ok(message: String) -> Dictionary:
	return {"ok": true, "message": message}


func _fail(message: String) -> Dictionary:
	error = message
	return {"ok": false, "message": message}
