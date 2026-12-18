extends Node
## One transaction owns both the legacy curb outcome and campaign progress.

const SAVE_PATH := "user://franklin_permit.cfg"
signal saved
signal save_failed(message: String)

const VERSION := 4
const TOUR := preload("res://pilot_tour_rules.gd")
const BIRDIE := preload("res://pilot_birdie.gd")
const MONTHS := ["September", "October", "November", "December", "January", "February",
	"March", "April", "May", "June", "July", "August"]
const DISTRICTS := ["Church Hill", "Shockoe Bottom", "Downtown", "Jackson Ward",
	"VCU and Monroe Park", "The Fan", "Museum District", "Carytown",
	"Scott's Addition", "Manchester", "Belle Isle and the James"]
var data: Dictionary
var error := ""
var writable := true
var save_path := SAVE_PATH
# Optional test hook for the final rename; production uses DirAccess directly.
var rename_file := Callable()


func _init(path: String = SAVE_PATH) -> void:
	save_path = path
	reload()


func fresh() -> Dictionary:
	var trust := {}
	for district in DISTRICTS:
		trust[district] = 50
	return {"version": VERSION, "trust": trust, "scandal": 0, "month": 0,
		"waivers": 2, "waiver_until": -1, "seen": {}, "events": {},
		"outcome": "", "hearing": "", "point": false, "point_used": false,
		"opening": {"stage": "unstarted", "first": "", "parcel": false},
		"session": {"label": "Legacy game", "checkpoint": "east_main", "saved_unix": 0},
		"tour": TOUR.fresh(), "setpieces": BIRDIE.fresh_ledger()}


func reload() -> void:
	data = fresh()
	error = ""
	writable = true
	var config := ConfigFile.new()
	var result := config.load(save_path)
	if result == ERR_FILE_NOT_FOUND:
		return
	if result != OK:
		writable = false
		error = "The local save could not be read. Progress is protected."
		return
	if config.has_section_key("pilot", "state"):
		var stored: Variant = config.get_value("pilot", "state")
		var previous_version: Variant = stored.get("version") if stored is Dictionary else null
		if stored is Dictionary and stored.get("version") in [1, 2]:
			stored = stored.duplicate(true)
			if stored.version == 1:
				stored.opening = fresh().opening
			if stored.get("opening") is Dictionary:
				stored.session = fresh().session
				if stored.opening.get("stage", "unstarted") != "unstarted":
					stored.session.checkpoint = "church_hill"
			stored.version = VERSION
		if stored is Dictionary and previous_version in [1, 2, 3]:
			stored = stored.duplicate(true)
			stored.tour = TOUR.fresh()
			stored.version = VERSION
		if stored is Dictionary and not stored.has("setpieces"):
			# Older version-4 saves predate the optional set-piece ledger.
			stored = stored.duplicate(true)
			stored.setpieces = BIRDIE.fresh_ledger()
		if not valid(stored):
			writable = false
			error = "This save needs a compatible campaign version."
			return
		data = stored.duplicate(true)
	else:
		# Legacy outcomes deterministically receive one Trust effect, including on reload.
		var outcome: String = config.get_value("franklin_loading_bay", "outcome", "")
		if outcome in ["keep", "close"]:
			data.outcome = outcome
			data.trust["Shockoe Bottom"] += 4 if outcome == "keep" else 2
			data.events["franklin_bay"] = true


func valid(value: Variant) -> bool:
	if not value is Dictionary or value.get("version") != VERSION:
		return false
	var defaults := fresh()
	for key in defaults:
		if not value.has(key) or typeof(value[key]) != typeof(defaults[key]):
			return false
	if value.month < 0 or value.month > 11 or value.scandal < 0 or value.scandal > 100:
		return false
	if value.waivers < 0 or value.waivers > 2 or value.waiver_until < -1 or value.waiver_until > 12:
		return false
	if value.outcome not in ["", "keep", "close"] or value.hearing not in ["", "deliveries", "walking", "both"]:
		return false
	for district in DISTRICTS:
		var score: Variant = value.trust.get(district)
		if not score is int or score < 0 or score > 100:
			return false
	if value.opening.get("stage") not in ["unstarted", "meet", "battery", "inspected",
			"cables", "started", "chosen", "loaded", "delivered"]:
		return false
	if value.opening.get("first") not in ["", "character", "affordable"] or not value.opening.get("parcel") is bool:
		return false
	if (value.opening.stage == "loaded") != value.opening.parcel:
		return false
	if (value.opening.stage in ["chosen", "loaded", "delivered"]) != (not value.opening.first.is_empty()):
		return false
	if not value.session.get("label") is String or value.session.label.length() > 120:
		return false
	if value.session.get("checkpoint") not in ["east_main", "church_hill", "franklin"]:
		return false
	if not value.session.get("saved_unix") is int or value.session.saved_unix < 0:
		return false
	if not TOUR.valid(value.tour) or (value.opening.parcel and not value.tour.cargo.is_empty()):
		return false
	if value.has("setpieces") and not BIRDIE.valid_ledger(value.setpieces):
		return false
	return true


func persist(candidate: Dictionary) -> bool:
	if not writable:
		error = "This local save needs a compatible campaign version before progress can be recorded."
		save_failed.emit(error)
		return false
	if not valid(candidate):
		error = "The requested record is invalid."
		save_failed.emit(error)
		return false
	var config := ConfigFile.new()
	var loaded := config.load(save_path)
	if loaded not in [OK, ERR_FILE_NOT_FOUND]:
		error = "Could not read the local record. Try again."
		save_failed.emit(error)
		return false
	# Session ordering uses Unix milliseconds, including multiple saves in one second.
	candidate.session.saved_unix = int(Time.get_unix_time_from_system() * 1000)
	config.set_value("pilot", "state", candidate)
	if not candidate.outcome.is_empty():
		config.set_value("franklin_loading_bay", "outcome", candidate.outcome)
	var temporary := save_path + ".tmp"
	if config.save(temporary) != OK:
		error = "Could not save the local record. Try again."
		save_failed.emit(error)
		return false
	var renamed: int
	if rename_file.is_valid():
		renamed = int(rename_file.call(temporary, save_path))
	else:
		renamed = DirAccess.rename_absolute(temporary, save_path)
	if renamed != OK:
		error = "Could not save the local record. Try again."
		save_failed.emit(error)
		return false
	data = candidate
	error = ""
	saved.emit()
	return true


func listen(id: String) -> bool:
	if data.seen.has(id):
		return true
	var next := data.duplicate(true)
	next.seen[id] = true
	return persist(next)


func tour_action(action: String, district := "", value := "") -> bool:
	if action == "track" and data.tour.active == district:
		return true
	var next := data.duplicate(true)
	error = TOUR.change(next, action, district, value)
	if not error.is_empty():
		return false
	return persist(next)


func commit_outcome(outcome: String) -> bool:
	if outcome not in ["keep", "close"]:
		return false
	if data.events.has("franklin_bay"):
		return data.outcome == outcome
	var next := data.duplicate(true)
	next.outcome = outcome
	next.events.franklin_bay = true
	next.session.checkpoint = "franklin"
	next.trust["Shockoe Bottom"] = clampi(next.trust["Shockoe Bottom"] + (4 if outcome == "keep" else 2), 0, 100)
	return persist(next)


## Records Miss Birdie's House through the authored receipt/effect path once.
## The Pilot save stays authoritative and keeps its existing version 4 format.
func record_birdie(receipt: Dictionary) -> bool:
	error = ""
	var next := data.duplicate(true)
	var problem: String = BIRDIE.record(next, receipt)
	if not problem.is_empty():
		error = problem
		return false
	return persist(next)


func setpiece_receipt(id: String) -> Dictionary:
	var ledger: Dictionary = data.get("setpieces", {})
	var receipts: Dictionary = ledger.get("receipts", {})
	var receipt: Variant = receipts.get(id, {})
	return (receipt as Dictionary).duplicate(true) if receipt is Dictionary else {}


func setpiece_ledger() -> Dictionary:
	var ledger: Variant = data.get("setpieces", {})
	return (ledger as Dictionary).duplicate(true) if ledger is Dictionary else {}


func act(id: String) -> bool:
	error = ""
	var next := data.duplicate(true)
	var event := id
	match id:
		"opening_begin", "opening_meet", "opening_inspect", "opening_cables", "opening_start", \
				"porch_character", "porch_affordable", "opening_load", "deliver_character", "deliver_affordable":
			var transitions := {
				"opening_begin": ["unstarted", "meet"], "opening_meet": ["meet", "battery"],
				"opening_inspect": ["battery", "inspected"], "opening_cables": ["inspected", "cables"],
				"opening_start": ["cables", "started"], "porch_character": ["started", "chosen"],
				"porch_affordable": ["started", "chosen"], "opening_load": ["chosen", "loaded"],
				"deliver_character": ["loaded", "delivered"], "deliver_affordable": ["loaded", "delivered"]}
			if data.opening.stage != transitions[id][0]:
				error = "Follow the current opening objective before taking this action."
				return false
			next.opening.stage = transitions[id][1]
			next.session.checkpoint = "church_hill"
			if id == "opening_meet":
				next.seen.birdie = true
			if id.begins_with("porch_"):
				event = "opening_first_porch"
				next.opening.first = id.trim_prefix("porch_")
			if id == "opening_load":
				next.opening.parcel = true
			if id.begins_with("deliver_"):
				if id.trim_prefix("deliver_") != data.opening.first:
					error = "Deliver to the porch you promised first."
					return false
				event = "opening_delivery"
				next.opening.parcel = false
				next.trust["Church Hill"] = mini(100, next.trust["Church Hill"] + (4 if data.opening.first == "character" else 6))
		"opening_debrief":
			if data.opening.stage != "delivered" or not data.seen.has("church_character") or not data.seen.has("church_affordable"):
				error = "Deliver the parcel and hear both Church Hill neighbors before returning to Birdie."
				return false
			next.seen.opening_debrief = true
			next.session.checkpoint = "franklin"
		"hearing_deliveries", "hearing_walking", "hearing_both":
			if data.outcome.is_empty() or not data.seen.has("delivery") or not data.seen.has("walking"):
				error = "Hear both neighbors and mark the bay before the hearing."
				return false
			event = "hearing"
			next.hearing = id.trim_prefix("hearing_")
			next.trust["Shockoe Bottom"] = clampi(next.trust["Shockoe Bottom"] + (-3 if next.hearing == "both" else 2), 0, 100)
			if next.hearing == "both":
				next.scandal = mini(100, next.scandal + 15)
		"birdie":
			next.seen.birdie = true
		"june", "marcus", "dee":
			next.seen[id] = true
			if id == "dee":
				next.scandal = maxi(0, next.scandal - 5)
		"waiver":
			event = "waiver_%d_%d" % [int(data.month / 3), data.waivers]
			if data.hearing.is_empty() or data.waivers == 0 or not data.seen.has("june") or data.scandal >= 10:
				error = "Bring June's access endorsement and a hearing record. A Waiver must be available."
				return false
			next.waivers -= 1
			next.waiver_until = data.month + 1
			next.trust["Shockoe Bottom"] = mini(100, next.trust["Shockoe Bottom"] + 3)
			next.scandal = mini(100, next.scandal + 5)
		"month":
			event = "month_%d" % (data.month + 1)
			if data.hearing.is_empty() or not data.seen.has("birdie") or data.month >= 11:
				error = "Meet Birdie and file the hearing before closing a month. August ends the prototype calendar."
				return false
			next.month += 1
			if int(next.month) % 3 == 0:
				next.waivers = 2
		"reporter":
			event = "reporter_%d" % data.month
			if data.scandal < 10:
				error = "No outstanding press request."
				return false
			next.scandal = maxi(0, next.scandal - 10)
		"clue":
			next.point = true
		"point":
			if not data.point or data.hearing.is_empty():
				error = "Find the ordinance clue and file a hearing first."
				return false
			next.point = false
			next.point_used = true
			next.scandal = maxi(0, next.scandal - 5)
		_:
			error = "Unknown program action."
			return false
	if data.events.has(event):
		error = "Already entered in the local record."
		return false
	next.events[event] = true
	return persist(next)


func waiver_active() -> bool:
	return data.month < data.waiver_until


func calendar_milestone() -> Dictionary:
	"""P5-01 milestone readiness; read-only. Manual act("month") remains."""
	return TOUR.calendar_milestone(data)


func summary(district: String = "Shockoe Bottom") -> String:
	var season: String = ["Autumn", "Winter", "Spring", "Summer"][int(data.month / 3)]
	return "%s · %s · %s Trust %d · Scandal %d · Waivers %d" % [
		MONTHS[data.month], season, district.trim_suffix(" Bottom"), data.trust[district], data.scandal, data.waivers]
