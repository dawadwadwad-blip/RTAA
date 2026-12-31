extends Node
## One transaction owns both the legacy curb outcome and campaign progress.

const SAVE_PATH := "user://franklin_permit.cfg"
signal saved
signal save_failed(message: String)

const VERSION := 4
const TOUR := preload("res://pilot_tour_rules.gd")
const MONTHS := ["September", "October", "November", "December", "January", "February",
	"March", "April", "May", "June", "July", "August"]
const DISTRICTS := ["Church Hill", "Shockoe Bottom", "Downtown", "Jackson Ward",
	"VCU and Monroe Park", "The Fan", "Museum District", "Carytown",
	"Scott's Addition", "Manchester", "Belle Isle and the James"]
var data: Dictionary
var error := ""
var writable := true
var save_path := SAVE_PATH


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
		"day_one_pledge": false,
		"opening": {"stage": "unstarted", "first": "", "parcel": false},
		"session": {"label": "Legacy game", "checkpoint": "east_main", "saved_unix": 0},
		"tour": TOUR.fresh()}


func reload() -> void:
	data = fresh()
	error = ""
	writable = true
	if not _ensure_loadable():
		writable = false
		error = "The local save could not be read. Progress is protected."
		return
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
		var state: Variant = _decode_stored(stored)
		if state == null:
			writable = false
			error = "This save needs a compatible campaign version."
			return
		data = state
	else:
		# Legacy outcomes deterministically receive one Trust effect, including on reload.
		var outcome: String = config.get_value("franklin_loading_bay", "outcome", "")
		if outcome in ["keep", "close"]:
			data.outcome = outcome
			data.trust["Shockoe Bottom"] += 4 if outcome == "keep" else 2
			data.events["franklin_bay"] = true


## Last known good backup path of the main save.
func backup_path() -> String:
	return save_path + ".bak"


## Temporary file used for atomic writes. The temporary file lives
## next to the main save so the final rename stays on one volume.
func temporary_path() -> String:
	return save_path + ".tmp"


## Returns true when the config file at path holds a campaign record
## the reload path accepts: a parseable file with a decodable state.
func _save_usable(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return false
	if config.has_section_key("pilot", "state"):
		var stored: Variant = config.get_value("pilot", "state")
		return _decode_stored(stored) != null
	# Legacy save before the pilot state section: accepted only with the
	# curb outcome record the reload path reads. Empty and unrelated files
	# are not usable records.
	return config.has_section("franklin_loading_bay")


## Returns true when the main save can be used.
func _main_save_usable() -> bool:
	return _save_usable(save_path)


## Returns true when the last known good backup can be used.
func _backup_save_usable() -> bool:
	return _save_usable(backup_path())


## Makes sure the main save holds a usable record.
## A missing, truncated or corrupt main save is replaced with the
## last known good backup when the backup exists. Returns false only
## when the main save exists but cannot be read and no backup exists.
func _ensure_loadable() -> bool:
	if _main_save_usable():
		return true
	if not _backup_save_usable():
		return not FileAccess.file_exists(save_path)
	_restore_backup()
	return _main_save_usable()


## Thin wrappers around the file operations. Tests override these to
## inject failures at a single step.
func _copy(from: String, to: String) -> Error:
	return DirAccess.copy_absolute(from, to)


func _rename(from: String, to: String) -> Error:
	return DirAccess.rename_absolute(from, to)


## Copies the last known good backup over the main save path.
func _restore_backup() -> void:
	if not FileAccess.file_exists(backup_path()):
		return
	var temp := temporary_path()
	if _copy(backup_path(), temp) != OK:
		return
	if _rename(temp, save_path) != OK:
		_remove_file(temp)


## Normalizes a stored campaign state. Returns null when the record
## cannot be decoded.
func _decode_stored(stored: Variant) -> Variant:
	if not stored is Dictionary:
		return null
	var previous_version: Variant = stored.get("version")
	if not stored.has("day_one_pledge"):
		# Existing version 4 records predate the Day One Pledge. Leave their
		# progress untouched and default the additive field to false.
		stored = stored.duplicate(true)
		stored["day_one_pledge"] = false
	if stored.get("version") in [1, 2]:
		stored = stored.duplicate(true)
		if stored.version == 1:
			stored.opening = fresh().opening
		if stored.get("opening") is Dictionary:
			stored.session = fresh().session
			if stored.opening.get("stage", "unstarted") != "unstarted":
				stored.session.checkpoint = "church_hill"
	stored.version = VERSION
	if previous_version in [1, 2, 3]:
		stored = stored.duplicate(true)
		stored.tour = TOUR.fresh()
		stored.version = VERSION
	if not valid(stored):
		return null
	return stored.duplicate(true)


## Removes a file. Returns true when the file was removed.
func _remove_file(path: String) -> bool:
	return DirAccess.remove_absolute(path) == OK


## Checks that a written temporary save is complete and decodable.
func _save_written_usable(path: String) -> bool:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return false
	if not config.has_section_key("pilot", "state"):
		return false
	var stored: Variant = config.get_value("pilot", "state")
	return _decode_stored(stored) != null


## Installs a fully written temporary save as the main save.
## The old main save is kept aside until the new one is in place, so a
## failed swap never removes the last readable record.
func _install_save(temporary: String) -> bool:
	if _rename(temporary, save_path) == OK:
		return true
	if not FileAccess.file_exists(save_path):
		return false
	# Some platforms refuse to replace an existing file.
	var aside := save_path + ".old"
	_remove_file(aside)
	if _rename(save_path, aside) != OK:
		return false
	if _rename(temporary, save_path) == OK:
		_remove_file(aside)
		return true
	# Put the old main save back when the swap failed.
	_rename(aside, save_path)
	return false


## Copies the main save to the backup so the backup always holds the
## last known good record.
func _refresh_backup() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var temp := backup_path() + ".tmp"
	if _copy(save_path, temp) != OK:
		return
	if _rename(temp, backup_path()) != OK:
		_remove_file(temp)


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
	if not _ensure_loadable():
		error = "Could not read the local record. Try again."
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
	var temporary := temporary_path()
	if config.save(temporary) != OK:
		_remove_file(temporary)
		error = "Could not save the local record. Try again."
		save_failed.emit(error)
		return false
	if not _save_written_usable(temporary):
		_remove_file(temporary)
		error = "The local save was interrupted. No progress was recorded."
		save_failed.emit(error)
		return false
	if not _install_save(temporary):
		_remove_file(temporary)
		# Put the last known good record back if the swap failed.
		if _backup_save_usable():
			_restore_backup()
		error = "Could not save the local record. Try again."
		save_failed.emit(error)
		return false
	data = candidate
	_refresh_backup()
	error = ""
	saved.emit()
	return true


func listen(id: String) -> bool:
	if data.seen.has(id):
		return true
	var next := data.duplicate(true)
	next.seen[id] = true
	return persist(next)


func record_day_one_pledge() -> bool:
	if data.day_one_pledge:
		return false
	var next := data.duplicate(true)
	next.day_one_pledge = true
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
			if id == "opening_start":
				next.day_one_pledge = true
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
				error = "Deliver the parcel and hear both Church Hill neighbors before returning to Wilma."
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
				error = "Meet Wilma and file the hearing before closing a month. August ends the prototype calendar."
				return false
			next.month += 1
			if int(next.month) % 3 == 0:
				next.waivers = 2
		"advance_milestone":
			# P5-02 milestone-gated calendar advance; preserves manual act("month") rehearsal.
			var ms := TOUR.calendar_milestone(data)
			event = "milestone_%s" % ms.id
			if not ms.ready or data.month >= 11:
				error = "Complete ratification and both post-covenant return visits before advancing the milestone month."
				return false
			next.month += 1
			if int(next.month) % 3 == 0:
				next.waivers = 2
			next.tour.ledger.append({"month": next.month, "text": "Post-covenant return milestone"})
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
