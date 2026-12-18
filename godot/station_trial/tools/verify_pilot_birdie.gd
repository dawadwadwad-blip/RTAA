extends SceneTree
## Deterministic end-to-end check for the Miss Birdie's House production slice.
##
##   godot --headless --path godot/station_trial --script res://tools/verify_pilot_birdie.gd
##
## Drives Birdie through its public interaction methods, records the authored
## receipt through pilot_campaign.gd, then reloads the real Pilot save in a
## fresh instance and replays it. Temporary profiles only; no direct campaign
## state injection is used for any outcome.

const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const DT := 1.0 / 30.0
const MAX_TICKS := 6000
const FOLDER := "user://sp03_birdie_profiles"
const EXISTING := "user://sp03_birdie_existing.cfg"
const OUTCOMES := [
		{"choice": "condemn", "outcome": "condemned", "trust": -12, "displacement": 1,
		"rail_alignment": "approved", "scandal": 2, "calendar": 1},
	{"choice": "refuse", "outcome": "refused", "trust": 10, "displacement": 0,
		"rail_alignment": "refused", "scandal": 0, "calendar": 1},
	{"choice": "relocate", "outcome": "relocated", "trust": 4, "displacement": 0,
		"rail_alignment": "approved_with_relocation", "scandal": 0, "calendar": 2},

]

var checks := 0
var failures: Array = []
var Birdie: GDScript
var Ledger: GDScript
var evidence := {"runs": [], "premature": {}, "duplicate_conflict": {}, "existing_save": {}}


func _initialize() -> void:
	Birdie = load("res://../gameplay_core/setpieces/rva_setpiece_birdie.gd")
	Ledger = load("res://../gameplay_core/setpieces/rva_setpiece_ledger.gd")
	_cleanup()
	if not _loaded():
		_finish()
		return
	_existing_save_case()
	_save_failure_case()
	var receipts := {}
	for spec: Dictionary in OUTCOMES:
		receipts[spec.outcome] = _outcome_run(spec)
	if not failures.is_empty():
		_finish()
		return
	_premature_case()
	if not failures.is_empty():
		_finish()
		return
	_duplicate_conflict_case(receipts)
	_cleanup()
	_finish()


func _loaded() -> bool:
	if Birdie == null or Ledger == null:
		return check("set-piece sources load in the production project", false)
	return check("set-piece sources load in the production project", true)


func _outcome_run(spec: Dictionary) -> Dictionary:
	var profiles = PROFILES.new(FOLDER, EXISTING)
	var path: String = profiles.create()
	if not check("profile created for " + String(spec.outcome), not path.is_empty()):
		return {}
	var campaign = CAMPAIGN.new(path)
	if not check("new profile loads cleanly for " + String(spec.outcome),
			campaign.writable and campaign.data.version == CAMPAIGN.VERSION):
		campaign.free()
		return {}
	var base: Dictionary = campaign.data.duplicate(true)
	var receipt: Dictionary = _play_birdie(String(spec.choice))
	if not check(String(spec.outcome) + ": the authored interaction produced a completed receipt",
			not receipt.is_empty() and String(receipt.get("set_piece", "")) == "setpiece_birdie"
			and String(receipt.get("outcome", "")) == String(spec.outcome)
			and String(receipt.get("decision", "")) == String(spec.choice)
			and bool(receipt.get("house_delivered", false)) == (spec.choice == "relocate")):
		campaign.free()
		return {}
	var reference = Ledger.new()
	check(String(spec.outcome) + ": the reference ledger accepts the receipt", reference.record(receipt))
	var recorded: bool = campaign.record_birdie(receipt)
	check(String(spec.outcome) + ": the campaign records the receipt", recorded and campaign.error.is_empty())
	check(String(spec.outcome) + ": the ledger payload and accumulated effects match RVASetPieceLedger",
		campaign.setpiece_ledger() == reference.save())
	check(String(spec.outcome) + ": the receipt is preserved in the Pilot save",
		campaign.setpiece_receipt("setpiece_birdie") == receipt)
	check(String(spec.outcome) + ": Church Hill Trust applies the authored effect once",
		int(campaign.data.trust["Church Hill"]) == clampi(int(base.trust["Church Hill"]) + int(spec.trust), 0, 100))
	check(String(spec.outcome) + ": Scandal applies the authored effect once",
		int(campaign.data.scandal) == clampi(int(base.scandal) + int(spec.scandal), 0, 100))
	check(String(spec.outcome) + ": calendar cost applies the authored effect once",
		int(campaign.data.month) == clampi(int(base.month) + int(spec.calendar), 0, 11))
	var authored: Dictionary = receipt.get("effects", {})
	var saved_effects: Dictionary = campaign.setpiece_ledger().get("effects", {})
	check(String(spec.outcome) + ": every authored effect reaches campaign state",
		_ledger_matches_authored(saved_effects, authored)
		and int(saved_effects.get("displacement", -1)) == int(spec.displacement)
		and String(saved_effects.get("project", {}).get("rail_alignment", "")) == String(spec.rail_alignment))
	var config := ConfigFile.new()
	check(String(spec.outcome) + ": the production ConfigFile save exists",
		config.load(path) == OK and config.has_section_key("pilot", "state"))
	var stored: Dictionary = config.get_value("pilot", "state", {})
	check(String(spec.outcome) + ": the save stays version 4 and contains the ledger",
		int(stored.get("version", 0)) == 4 and stored.get("setpieces") == reference.save())
	var saved_bytes := FileAccess.get_file_as_bytes(path)
	var snapshot: Dictionary = campaign.data.duplicate(true)
	campaign.free()

	var fresh = CAMPAIGN.new(path)
	check(String(spec.outcome) + ": a fresh instance reloads the saved outcome",
		fresh.writable and fresh.data.duplicate(true) == snapshot
		and fresh.setpiece_receipt("setpiece_birdie") == receipt)
	var reloaded_effects: Dictionary = fresh.setpiece_ledger().get("effects", {})
	check(String(spec.outcome) + ": every authored effect survives relaunch in campaign state",
		_ledger_matches_authored(reloaded_effects, authored)
		and int(fresh.data.trust["Church Hill"]) == int(snapshot.trust["Church Hill"])
		and int(fresh.data.scandal) == int(snapshot.scandal)
		and int(fresh.data.month) == int(snapshot.month))
	var replay := fresh.record_birdie(receipt)
	check(String(spec.outcome) + ": replaying the same receipt is rejected",
		not replay and not fresh.error.is_empty() and fresh.data == snapshot)
	check(String(spec.outcome) + ": replaying the receipt does not rewrite the save",
		FileAccess.get_file_as_bytes(path) == saved_bytes)
	evidence.duplicate_conflict[spec.outcome] = {"duplicate_rejected": not replay, "error": fresh.error}
	evidence.runs.append({
		"outcome": spec.outcome, "choice": spec.choice, "checks": checks,
		"saved_version": int(stored.get("version", 0)),
		"trust_church_hill": int(fresh.data.trust["Church Hill"]),
		"scandal": int(fresh.data.scandal), "month": int(fresh.data.month),
		"authored_effects": authored.duplicate(true),
		"campaign_state_after_relaunch": {
			"trust_church_hill": int(fresh.data.trust["Church Hill"]),
			"scandal": int(fresh.data.scandal), "month": int(fresh.data.month),
			"ledger_effects": reloaded_effects.duplicate(true),
		},
		"duplicate_rejected": not replay,
	})
	fresh.free()
	return receipt


func _duplicate_conflict_case(receipts: Dictionary) -> void:
	var conflicts := {
		"condemned": "refused",
		"refused": "relocated",
		"relocated": "condemned",
	}
	var profiles = PROFILES.new(FOLDER, EXISTING)
	for outcome: String in conflicts:
		var other: String = conflicts[outcome]
		var path: String = _path_for_outcome(outcome)
		if path.is_empty():
			check("conflict profile exists for " + outcome, false)
			continue
		var campaign = CAMPAIGN.new(path)
		var snapshot: Dictionary = campaign.data.duplicate(true)
		var saved_bytes := FileAccess.get_file_as_bytes(path)
		var conflict_receipt: Dictionary = receipts.get(other, {})
		var rejected: bool = not campaign.record_birdie(conflict_receipt)
		check(outcome + ": a conflicting outcome is rejected", rejected and not campaign.error.is_empty())
		check(outcome + ": a conflicting outcome leaves campaign state unchanged", campaign.data == snapshot)
		check(outcome + ": a conflicting outcome leaves the save bytes unchanged",
			FileAccess.get_file_as_bytes(path) == saved_bytes)
		evidence.duplicate_conflict[outcome]["conflict_with"] = other
		evidence.duplicate_conflict[outcome]["conflict_rejected"] = rejected
		evidence.duplicate_conflict[outcome]["conflict_error"] = campaign.error
		campaign.free()


func _path_for_outcome(outcome: String) -> String:
	var directory := DirAccess.open(FOLDER)
	if directory == null:
		return ""
	for name in directory.get_files():
		if not name.begins_with("game_") or not name.ends_with(".cfg"):
			continue
		var path := FOLDER.path_join(name)
		var campaign = CAMPAIGN.new(path)
		var stored: String = String(campaign.setpiece_receipt("setpiece_birdie").get("outcome", ""))
		campaign.free()
		if stored == outcome:
			return path
	return ""


func _premature_case() -> void:
	var wait_profile: String = PROFILES.new(FOLDER, EXISTING).create()
	var campaign = CAMPAIGN.new(wait_profile)
	var snapshot: Dictionary = campaign.data.duplicate(true)
	var premature = Birdie.new()
	var options: Dictionary = Birdie.default_options()
	options["seed"] = 7
	premature.configure(options)
	var early_refused: bool = not premature.decide("refuse")
	for topic: String in Birdie.TOPICS.slice(0, 4):
		premature.review(topic)
	var partial_refused: bool = not premature.decide("condemn") and not premature.decide("relocate")
	check("premature: a decision before evidence is refused", early_refused and partial_refused)
	check("premature: no receipt exists before completion", premature.receipt_data.is_empty())
	var empty_rejected: bool = not campaign.record_birdie(premature.receipt_data)
	check("premature: an empty receipt is rejected by the campaign", empty_rejected and not campaign.error.is_empty())
	var base_receipt: Dictionary = _play_birdie("refuse")
	var tampered: Dictionary = base_receipt.duplicate(true)
	for entry: Dictionary in tampered.objectives:
		if entry.id in ["decide", "resolve"]:
			entry.done = false
	var incomplete_rejected: bool = not campaign.record_birdie(tampered)
	check("premature: a receipt with incomplete required objectives is rejected",
		incomplete_rejected and not campaign.error.is_empty())
	var failed_receipt: Dictionary = base_receipt.duplicate(true)
	failed_receipt.outcome = "failed"
	failed_receipt.decision = "refuse"
	var failed_rejected: bool = not campaign.record_birdie(failed_receipt)
	check("premature: a failed outcome receipt is rejected", failed_rejected and not campaign.error.is_empty())
	var wrong_piece: Dictionary = base_receipt.duplicate(true)
	wrong_piece.set_piece = "setpiece_retreat"
	var wrong_rejected: bool = not campaign.record_birdie(wrong_piece)
	check("premature: another set piece receipt is rejected by this adapter",
		wrong_rejected and not campaign.error.is_empty())
	# Relocation delivery before the destination stays refused by the authored rules.
	var haul = Birdie.new()
	haul.configure(Birdie.default_options())
	for topic: String in Birdie.TOPICS:
		haul.review(topic)
	haul.decide("relocate")
	var early_delivery: bool = not haul.deliver() and haul.receipt_data.is_empty()
	check("premature: delivery away from the destination is rejected", early_delivery)
	check("premature: rejected receipts leave the campaign unchanged", campaign.data == snapshot)
	evidence.premature = {
		"decision_before_evidence_rejected": early_refused and partial_refused,
		"incomplete_receipt_rejected": incomplete_rejected,
		"failed_receipt_rejected": failed_rejected,
		"foreign_setpiece_rejected": wrong_rejected,
		"early_delivery_rejected": early_delivery,
		"campaign_unchanged": campaign.data == snapshot,
	}
	campaign.free()


func _existing_save_case() -> void:
	var seed = CAMPAIGN.new(EXISTING)
	var old: Dictionary = seed.fresh()
	seed.free()
	old.erase("setpieces")
	old.trust["Church Hill"] = 57
	old.trust["Shockoe Bottom"] = 63
	old.outcome = "keep"
	old.events["franklin_bay"] = true
	old.session.checkpoint = "franklin"
	var config := ConfigFile.new()
	config.set_value("pilot", "state", old)
	config.set_value("franklin_loading_bay", "outcome", "keep")
	check("existing save: version-4 fixture without the set-piece field is written", config.save(EXISTING) == OK)
	var loaded = CAMPAIGN.new(EXISTING)
	var loaded_ok: bool = loaded.writable and loaded.error.is_empty() \
		and loaded.data.version == 4 and loaded.data.outcome == "keep" \
		and int(loaded.data.trust["Church Hill"]) == 57 \
		and int(loaded.data.trust["Shockoe Bottom"]) == 63 \
		and bool(loaded.data.events.get("franklin_bay", false))
	check("existing save: an existing Pilot save still loads with the new adapter", loaded_ok)
	check("existing save: the loaded save receives an empty ledger default",
		loaded.setpiece_ledger().get("schema", "") == "rva-setpiece-ledger/1"
		and loaded.setpiece_ledger().get("receipts", null) == {})
	var profiles = PROFILES.new(FOLDER, EXISTING)
	var rows: Array = profiles.list()
	var legacy_compatible := false
	for row: Dictionary in rows:
		if row.path == EXISTING:
			legacy_compatible = bool(row.compatible)
	check("existing save: profiles list the retained save as compatible", legacy_compatible)
	var receipt: Dictionary = _play_birdie("refuse")
	var recorded: bool = loaded.record_birdie(receipt)
	check("existing save: Birdie records on the existing save without losing progress",
		recorded and loaded.error.is_empty() and loaded.data.outcome == "keep"
		and int(loaded.data.trust["Shockoe Bottom"]) == 63
		and int(loaded.data.trust["Church Hill"]) == 67)
	var check_config := ConfigFile.new()
	check("existing save: saving keeps version 4 and preserves the legacy bay outcome",
		check_config.load(EXISTING) == OK
		and int(check_config.get_value("pilot", "state", {}).get("version", 0)) == 4
		and String(check_config.get_value("franklin_loading_bay", "outcome", "")) == "keep")
	var reloaded = CAMPAIGN.new(EXISTING)
	check("existing save: a fresh instance reloads the updated legacy save",
		reloaded.writable and int(reloaded.data.trust["Church Hill"]) == 67
		and reloaded.setpiece_receipt("setpiece_birdie") == receipt)
	evidence.existing_save = {
		"loaded": loaded_ok, "version": int(reloaded.data.version),
		"legacy_bay_outcome": "keep", "birdie_outcome": "refused",
		"trust_church_hill_after_birdie": int(reloaded.data.trust["Church Hill"]),
		"profiles_legacy_compatible": legacy_compatible,
	}
	reloaded.free()
	loaded.free()


func _save_failure_case() -> void:
	var profile_path: String = PROFILES.new(FOLDER, EXISTING).create()
	var campaign = CAMPAIGN.new(profile_path)
	var receipt: Dictionary = _play_birdie("refuse")
	var before_data: Dictionary = campaign.data.duplicate(true)
	var before_bytes := FileAccess.get_file_as_bytes(profile_path)
	var real_path: String = campaign.save_path
	campaign.save_path = "user://sp03_birdie_fail_case/missing/save.cfg"
	var failed: bool = not campaign.record_birdie(receipt)
	var campaign_error: String = campaign.error
	var state_unchanged: bool = campaign.data == before_data
	var bytes_unchanged: bool = FileAccess.get_file_as_bytes(profile_path) == before_bytes
	var no_receipt: bool = campaign.setpiece_receipt("setpiece_birdie").is_empty()
	check("save failure: a failed write returns false and reports an error",
		failed and not campaign.error.is_empty())
	check("save failure: a failed write leaves campaign state unchanged", state_unchanged)
	check("save failure: a failed write leaves the existing profile bytes unchanged", bytes_unchanged)
	check("save failure: a failed write leaves no receipt in memory", no_receipt)
	campaign.save_path = real_path
	var retried: bool = campaign.record_birdie(receipt)
	check("save failure: retrying the same receipt saves successfully",
		retried and campaign.error.is_empty())
	check("save failure: the retry applies the authored reward exactly once",
		int(campaign.data.trust["Church Hill"]) == 60 and int(campaign.data.scandal) == 0
		and int(campaign.data.month) == 1 and campaign.setpiece_receipt("setpiece_birdie") == receipt)
	campaign.free()
	var fresh = CAMPAIGN.new(profile_path)
	check("save failure: a fresh instance reloads the once-only outcome",
		fresh.writable and fresh.setpiece_receipt("setpiece_birdie") == receipt
		and int(fresh.data.trust["Church Hill"]) == 60)
	var snapshot: Dictionary = fresh.data.duplicate(true)
	var saved_bytes := FileAccess.get_file_as_bytes(profile_path)
	var replay: bool = not fresh.record_birdie(receipt)
	check("save failure: replay after the successful retry is rejected",
		replay and fresh.data == snapshot
		and FileAccess.get_file_as_bytes(profile_path) == saved_bytes)
	evidence["save_failure_retry"] = {
		"failed_write_rejected": failed, "failed_write_state_unchanged": state_unchanged,
		"failed_write_bytes_unchanged": bytes_unchanged, "failed_write_no_receipt": no_receipt,
		"retry_saved": retried, "trust_after_retry": int(fresh.data.trust["Church Hill"]),
		"replay_rejected_after_retry": replay, "error": campaign_error,
		"modes": {},
	}
	fresh.free()
	# Unreadable target: a directory at the save path makes ConfigFile.load fail before any write.
	var unreadable := "user://sp03_birdie_unreadable_target"
	DirAccess.make_dir_recursive_absolute(unreadable)
	_save_failure_mode_case("unreadable_target", unreadable)
	# Failed final rename: the temp file saves, but the final rename is forced to fail.
	_save_failure_mode_case("rename_failure", "", true)


func _save_failure_mode_case(label: String, bad_path: String, fail_rename := false) -> void:
	var profile_path: String = PROFILES.new(FOLDER, EXISTING).create()
	var campaign = CAMPAIGN.new(profile_path)
	var receipt: Dictionary = _play_birdie("refuse")
	var before_data: Dictionary = campaign.data.duplicate(true)
	var before_bytes := FileAccess.get_file_as_bytes(profile_path)
	var real_path: String = campaign.save_path
	if fail_rename:
		campaign.rename_file = func(_from: String, _to: String) -> int: return FAILED
	else:
		campaign.save_path = bad_path
	var failed: bool = not campaign.record_birdie(receipt)
	var error_text: String = campaign.error
	var temp_written := FileAccess.file_exists(real_path + ".tmp") if fail_rename else false
	var unchanged: bool = campaign.data == before_data \
		and FileAccess.get_file_as_bytes(profile_path) == before_bytes \
		and campaign.setpiece_receipt("setpiece_birdie").is_empty()
	campaign.save_path = real_path
	campaign.rename_file = Callable()
	var retried: bool = campaign.record_birdie(receipt)
	var once: bool = int(campaign.data.trust["Church Hill"]) == 60 \
		and int(campaign.data.scandal) == 0 and int(campaign.data.month) == 1 \
		and campaign.setpiece_receipt("setpiece_birdie") == receipt
	campaign.free()
	var fresh = CAMPAIGN.new(profile_path)
	var reloaded: bool = fresh.writable and int(fresh.data.trust["Church Hill"]) == 60 \
		and fresh.setpiece_receipt("setpiece_birdie") == receipt
	var saved_bytes := FileAccess.get_file_as_bytes(profile_path)
	var replay_rejected: bool = not fresh.record_birdie(receipt) \
		and FileAccess.get_file_as_bytes(profile_path) == saved_bytes
	fresh.free()
	check("save failure (" + label + "): failed write is rejected without changing state or bytes",
		failed and not error_text.is_empty() and unchanged)
	if fail_rename:
		check("save failure (" + label + "): the temp write completed before the forced rename failure",
			temp_written)
	check("save failure (" + label + "): retry applies the reward once and replay is rejected",
		retried and once and reloaded and replay_rejected)
	evidence["save_failure_retry"]["modes"][label] = {
		"failed": failed, "error": error_text, "state_and_bytes_unchanged": unchanged,
		"temp_written_before_failure": temp_written,
		"retry_saved": retried, "reward_once": once, "reloaded": reloaded,
		"replay_rejected": replay_rejected,
	}


func _play_birdie(choice: String) -> Dictionary:
	var mission = Birdie.new()
	var options: Dictionary = Birdie.default_options()
	options["seed"] = 7
	mission.configure(options)
	for topic: String in Birdie.TOPICS:
		mission.review(topic)
	mission.decide(choice)
	if choice == "condemn":
		var guard := 0
		while mission.core.status == "active" and guard < 600:
			mission.boss_step(DT, "evidence", mission.attack_name)
			guard += 1
	elif choice == "relocate":
		var guard := 0
		while mission.core.status == "active" and guard < MAX_TICKS:
			var gate: Dictionary = mission.relocation_clearance_at(mission.haul_s + 16.0)
			var target := float(gate.get("lateral", 0.0)) if not gate.is_empty() else 0.0
			var steer := clampf((target - float(mission.haul_lateral)) * 1.6, -1.0, 1.0)
			mission.haul_thrust(DT, steer, 1.0)
			guard += 1
		mission.deliver()
	return (mission.receipt_data as Dictionary).duplicate(true) if mission.receipt_data is Dictionary else {}


func _ledger_matches_authored(saved: Dictionary, authored: Dictionary) -> bool:
	for key: Variant in authored:
		var name := String(key)
		if name in ["scandal", "displacement", "calendar"]:
			if int(saved.get(name, -99999)) != int(authored[key]):
				return false
		elif name == "trust":
			for neighborhood: Variant in authored[key]:
				if int(saved.get("trust", {}).get(String(neighborhood), -99999)) != int(authored[key][neighborhood]):
					return false
		elif name == "project" or name == "flood":
			for entry: Variant in authored[key]:
				if saved.get(name, {}).get(String(entry)) != authored[key][entry]:
					return false
		else:
			return false
	return true


func _cleanup() -> void:
	var directory := DirAccess.open(FOLDER)
	if directory != null:
		for name in directory.get_files():
			DirAccess.remove_absolute(FOLDER.path_join(name))
	if FileAccess.file_exists(EXISTING):
		DirAccess.remove_absolute(EXISTING)
	if FileAccess.file_exists(EXISTING + ".tmp"):
		DirAccess.remove_absolute(EXISTING + ".tmp")
	if FileAccess.file_exists("user://sp03_birdie_unreadable_target.tmp"):
		DirAccess.remove_absolute("user://sp03_birdie_unreadable_target.tmp")
	if DirAccess.dir_exists_absolute("user://sp03_birdie_unreadable_target"):
		DirAccess.remove_absolute("user://sp03_birdie_unreadable_target")


func check(label: String, condition: bool) -> bool:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: " + label)
	return condition


func _finish() -> void:
	var report := {
		"schema": "rva-sp03-birdie-test/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"evidence": evidence,
		"limitations": [
			"Headless only: no rendered frame or real-map playthrough.",
			"Birdie interaction is driven through the same public methods the set-piece scene calls; it is not OS-level key input.",
			"The Birdie scene itself is not yet placed in the production Richmond world.",
		],
	}
	var target := OS.get_environment("RVA_BIRDIE_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/sp03_birdie/report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: Miss Birdie's House production slice.")
	quit(0 if failures.is_empty() else 1)
