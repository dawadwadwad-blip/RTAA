extends SceneTree
## Deterministic save-integrity regression suite for The Pilot campaign
## profile saves. Every case uses a temporary profile folder under
## user://, so real player saves are never touched.

const CAMPAIGN := preload("res://pilot_campaign.gd")

## Fixture text that ConfigFile.load() rejects as unparseable.
const UNPARSEABLE := "[pilot\nstate=1"

var _passed := 0
var _failed := 0
var _results: Array[Dictionary] = []
var _base := ""


## Test double that injects failures at one file step at a time.
class InjectingCampaign extends "res://pilot_campaign.gd":
	var fail_copy_to := ""
	var fail_rename_from := ""

	func _copy(from: String, to: String) -> Error:
		if not fail_copy_to.is_empty() and to == fail_copy_to:
			return FAILED
		return super._copy(from, to)

	func _rename(from: String, to: String) -> Error:
		if not fail_rename_from.is_empty() and from == fail_rename_from:
			return FAILED
		return super._rename(from, to)


func _assert(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [name, (" — " + detail) if not detail.is_empty() else ""])
		_results.append({"test": name, "status": "PASS", "detail": detail})
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [name, (" — " + detail) if not detail.is_empty() else ""])
		_results.append({"test": name, "status": "FAIL", "detail": detail})


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_base = "user://save_integrity_%d" % randi()
	var root := DirAccess.open("user://")
	if root == null:
		print("Could not open the user data folder")
		quit(1)
		return
	root.make_dir_recursive_absolute(_base)
	var cases := ["missing", "persist", "truncated", "missing_main", "corrupt", "invalid_state",
		"empty", "invalid_state_alone", "tmp", "older", "cycles", "duplicate",
		"inject_temp", "inject_rename", "inject_backup"]
	for case in cases:
		root.make_dir_recursive_absolute(_base + "/" + case)
	_case_missing_file()
	_case_persist_creates_backup()
	_case_truncated_main_recovers()
	_case_missing_main_restores_backup()
	_case_unparseable_main_without_backup()
	_case_invalid_state_main_recovers()
	_case_empty_main_without_backup()
	_case_invalid_state_without_backup()
	_case_leftover_truncated_tmp()
	_case_older_version_save()
	_case_repeated_save_load_cycles()
	_case_duplicate_action()
	_case_temp_write_failure()
	_case_final_rename_failure()
	_case_backup_refresh_failure()
	_report()


func _temp_path(case: String) -> String:
	return _base + "/" + case + "/game.cfg"


func _write_file(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not open " + path + " for writing")
		return
	file.store_string(text)
	file.close()


func _write_state(path: String, state: Variant) -> void:
	var config := ConfigFile.new()
	config.set_value("pilot", "state", state)
	config.save(path)


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _block_path(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path)


func _unblock_path(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		var parent := DirAccess.open(path.get_base_dir())
		if parent != null:
			parent.remove(path.get_file())


func _case_missing_file() -> void:
	var path := _temp_path("missing")
	var campaign := CAMPAIGN.new(path)
	_assert("missing_save_starts_fresh",
		campaign.data.session.checkpoint == "east_main" and campaign.writable and campaign.error == "",
		"checkpoint=%s writable=%s error=%s" % [campaign.data.session.checkpoint, campaign.writable, campaign.error])
	campaign.free()


func _case_persist_creates_backup() -> void:
	var path := _temp_path("persist")
	var campaign := CAMPAIGN.new(path)
	var recorded := campaign.listen("evt_persist")
	_assert("persist_records_event", recorded and campaign.data.seen.has("evt_persist"),
		"recorded=%s error=%s" % [recorded, campaign.error])
	_assert("persist_creates_main_file", FileAccess.file_exists(path))
	_assert("persist_creates_backup_file", FileAccess.file_exists(path + ".bak"))
	var main_text := _read(path)
	var backup_text := _read(path + ".bak")
	_assert("backup_matches_last_known_good", main_text == backup_text,
		"main=%s backup=%s" % [main_text.length(), backup_text.length()])
	var reloaded := CAMPAIGN.new(path)
	_assert("reload_restores_recorded_event", reloaded.data.seen.has("evt_persist"))
	reloaded.free()
	campaign.free()


func _case_truncated_main_recovers() -> void:
	var path := _temp_path("truncated")
	var campaign := CAMPAIGN.new(path)
	campaign.listen("evt_keep")
	var backup_before := _read(path + ".bak")
	_write_file(path, UNPARSEABLE)
	var reloaded := CAMPAIGN.new(path)
	_assert("truncated_main_recovers_from_backup",
		reloaded.writable and reloaded.data.seen.has("evt_keep") and reloaded.error == "",
		"writable=%s seen=%s error=%s" % [reloaded.writable, reloaded.data.seen.has("evt_keep"), reloaded.error])
	var config := ConfigFile.new()
	_assert("truncated_main_restored_on_disk", config.load(path) == OK)
	_assert("truncated_recovery_keeps_backup", _read(path + ".bak") == backup_before)
	reloaded.free()
	campaign.free()


func _case_missing_main_restores_backup() -> void:
	var path := _temp_path("missing_main")
	var campaign := CAMPAIGN.new(path)
	campaign.listen("evt_missing")
	DirAccess.remove_absolute(path)
	var reloaded := CAMPAIGN.new(path)
	_assert("missing_main_restores_backup",
		reloaded.writable and reloaded.data.seen.has("evt_missing") and FileAccess.file_exists(path))
	reloaded.free()
	campaign.free()


func _case_unparseable_main_without_backup() -> void:
	var path := _temp_path("corrupt")
	_write_file(path, UNPARSEABLE)
	var campaign := CAMPAIGN.new(path)
	_assert("unparseable_main_without_backup_is_rejected",
		not campaign.writable and not campaign.error.is_empty(),
		"writable=%s error=%s" % [campaign.writable, campaign.error])
	_assert("unparseable_main_is_kept_for_inspection", _read(path) == UNPARSEABLE)
	campaign.free()


func _case_invalid_state_main_recovers() -> void:
	# A parseable config file whose pilot state is not a valid campaign record.
	var path := _temp_path("invalid_state")
	var campaign := CAMPAIGN.new(path)
	campaign.listen("evt_seed")
	var backup_before := _read(path + ".bak")
	_write_state(path, {"version": 4})
	var reloaded := CAMPAIGN.new(path)
	_assert("invalid_state_main_recovers_from_backup",
		reloaded.writable and reloaded.data.seen.has("evt_seed") and reloaded.error == "",
		"writable=%s seen=%s error=%s" % [reloaded.writable, reloaded.data.seen.has("evt_seed"), reloaded.error])
	_assert("invalid_state_main_restored_on_disk", _read(path) == backup_before)
	reloaded.free()
	campaign.free()


func _case_empty_main_without_backup() -> void:
	# An empty file parses as an empty ConfigFile, but it is not a save.
	var path := _temp_path("empty")
	_write_file(path, "")
	var campaign := CAMPAIGN.new(path)
	_assert("empty_main_without_backup_is_rejected",
		not campaign.writable and not campaign.error.is_empty(),
		"writable=%s error=%s" % [campaign.writable, campaign.error])
	_assert("rejected_save_refuses_to_write", not campaign.listen("evt_new") and not FileAccess.file_exists(path + ".tmp"))
	campaign.free()


func _case_invalid_state_without_backup() -> void:
	var path := _temp_path("invalid_state_alone")
	_write_state(path, {"version": 4})
	var campaign := CAMPAIGN.new(path)
	_assert("invalid_state_without_backup_is_rejected",
		not campaign.writable and not campaign.error.is_empty(),
		"writable=%s error=%s" % [campaign.writable, campaign.error])
	campaign.free()


func _case_leftover_truncated_tmp() -> void:
	var path := _temp_path("tmp")
	var campaign := CAMPAIGN.new(path)
	campaign.listen("evt_tmp")
	_write_file(path + ".tmp", "partial")
	var reloaded := CAMPAIGN.new(path)
	_assert("leftover_truncated_tmp_is_ignored",
		reloaded.data.seen.has("evt_tmp") and FileAccess.file_exists(path))
	var recorded := reloaded.listen("evt_after")
	_assert("persist_replaces_stale_tmp", recorded and not FileAccess.file_exists(path + ".tmp"))
	reloaded.free()
	campaign.free()


func _case_older_version_save() -> void:
	var path := _temp_path("older")
	var seed := CAMPAIGN.new(path)
	var stored: Dictionary = seed.data.duplicate(true)
	stored.version = 3
	_write_state(path, stored)
	var reloaded := CAMPAIGN.new(path)
	_assert("older_version_save_loads",
		reloaded.writable and reloaded.data.version == CAMPAIGN.VERSION,
		"version=%s writable=%s" % [reloaded.data.version, reloaded.writable])
	reloaded.free()
	seed.free()


func _case_repeated_save_load_cycles() -> void:
	var path := _temp_path("cycles")
	for i in range(3):
		var campaign := CAMPAIGN.new(path)
		var recorded := campaign.listen("evt_cycle_%d" % i)
		_assert("cycle_%d_records_event" % i, recorded and campaign.data.seen.has("evt_cycle_%d" % i),
			"recorded=%s error=%s" % [recorded, campaign.error])
		campaign.free()
	var reloaded := CAMPAIGN.new(path)
	for i in range(3):
		_assert("cycle_%d_survives_reload" % i,
			reloaded.data.seen.has("evt_cycle_%d" % i))
	reloaded.free()


func _case_duplicate_action() -> void:
	var path := _temp_path("duplicate")
	var campaign := CAMPAIGN.new(path)
	campaign.listen("evt_dup")
	var count: int = campaign.data.seen.size()
	var again := campaign.listen("evt_dup")
	_assert("duplicate_action_not_recorded_twice", again and campaign.data.seen.size() == count,
		"again=%s size=%d" % [again, campaign.data.seen.size()])
	campaign.free()


func _case_temp_write_failure() -> void:
	var path := _temp_path("inject_temp")
	var campaign := InjectingCampaign.new(path)
	var failed: Array[String] = []
	campaign.save_failed.connect(func(message: String) -> void: failed.append(message))
	campaign.listen("evt_seed")
	var main_before := _read(path)
	var backup_before := _read(path + ".bak")
	var data_before := JSON.stringify(campaign.data)
	# A directory at the temporary path makes config.save() fail.
	_block_path(campaign.temporary_path())
	var changed := campaign.commit_outcome("keep")
	_assert("temp_write_failure_returns_false", not changed, "error=" + campaign.error)
	_assert("temp_write_failure_reports_error", not campaign.error.is_empty() and failed.size() == 1,
		"error=%s failed=%d" % [campaign.error, failed.size()])
	_assert("temp_write_failure_keeps_memory",
		JSON.stringify(campaign.data) == data_before and campaign.data.outcome.is_empty()
			and int(campaign.data.trust["Shockoe Bottom"]) == 50,
		"outcome=%s trust=%s" % [campaign.data.outcome, campaign.data.trust["Shockoe Bottom"]])
	_assert("temp_write_failure_keeps_disk",
		_read(path) == main_before and _read(path + ".bak") == backup_before)
	_unblock_path(campaign.temporary_path())
	var retried := campaign.commit_outcome("keep")
	_assert("temp_write_retry_succeeds", retried and campaign.error == "",
		"retried=%s error=%s" % [retried, campaign.error])
	_assert("temp_write_retry_applies_reward_once",
		campaign.data.outcome == "keep" and int(campaign.data.trust["Shockoe Bottom"]) == 54
			and campaign.data.events.has("franklin_bay"),
		"trust=%s" % campaign.data.trust["Shockoe Bottom"])
	var repeated := campaign.commit_outcome("keep")
	_assert("temp_write_retry_reward_not_repeated",
		repeated and int(campaign.data.trust["Shockoe Bottom"]) == 54)
	_assert("temp_write_retry_refreshes_backup", _read(path) == _read(path + ".bak"))
	var reloaded := CAMPAIGN.new(path)
	_assert("temp_write_retry_saved_on_disk",
		reloaded.writable and reloaded.data.outcome == "keep"
			and int(reloaded.data.trust["Shockoe Bottom"]) == 54,
		"trust=%s" % reloaded.data.trust["Shockoe Bottom"])
	reloaded.free()
	campaign.free()


func _case_final_rename_failure() -> void:
	var path := _temp_path("inject_rename")
	var campaign := InjectingCampaign.new(path)
	var failed: Array[String] = []
	campaign.save_failed.connect(func(message: String) -> void: failed.append(message))
	campaign.listen("evt_seed")
	var main_before := _read(path)
	var backup_before := _read(path + ".bak")
	var data_before := JSON.stringify(campaign.data)
	# Every rename that installs a temporary save fails.
	campaign.fail_rename_from = campaign.temporary_path()
	var changed := campaign.commit_outcome("keep")
	_assert("final_rename_failure_returns_false", not changed, "error=" + campaign.error)
	_assert("final_rename_failure_reports_error", not campaign.error.is_empty() and failed.size() == 1,
		"error=%s failed=%d" % [campaign.error, failed.size()])
	_assert("final_rename_failure_keeps_memory",
		JSON.stringify(campaign.data) == data_before and campaign.data.outcome.is_empty()
			and int(campaign.data.trust["Shockoe Bottom"]) == 50,
		"outcome=%s trust=%s" % [campaign.data.outcome, campaign.data.trust["Shockoe Bottom"]])
	_assert("final_rename_failure_keeps_disk",
		_read(path) == main_before and _read(path + ".bak") == backup_before)
	_assert("final_rename_failure_removes_temp_and_aside",
		not FileAccess.file_exists(campaign.temporary_path())
			and not FileAccess.file_exists(path + ".old"))
	var reloaded_after_failure := CAMPAIGN.new(path)
	_assert("final_rename_failure_main_still_loads",
		reloaded_after_failure.writable and reloaded_after_failure.data.seen.has("evt_seed")
			and reloaded_after_failure.data.outcome.is_empty(),
		"writable=%s error=%s" % [reloaded_after_failure.writable, reloaded_after_failure.error])
	reloaded_after_failure.free()
	campaign.fail_rename_from = ""
	var retried := campaign.commit_outcome("keep")
	_assert("final_rename_retry_succeeds", retried and campaign.error == "",
		"retried=%s error=%s" % [retried, campaign.error])
	_assert("final_rename_retry_applies_reward_once",
		campaign.data.outcome == "keep" and int(campaign.data.trust["Shockoe Bottom"]) == 54
			and campaign.data.events.has("franklin_bay"),
		"trust=%s" % campaign.data.trust["Shockoe Bottom"])
	_assert("final_rename_retry_refreshes_backup", _read(path) == _read(path + ".bak"))
	var reloaded := CAMPAIGN.new(path)
	_assert("final_rename_retry_saved_on_disk",
		reloaded.writable and reloaded.data.outcome == "keep"
			and int(reloaded.data.trust["Shockoe Bottom"]) == 54,
		"trust=%s" % reloaded.data.trust["Shockoe Bottom"])
	reloaded.free()
	campaign.free()


func _case_backup_refresh_failure() -> void:
	var path := _temp_path("inject_backup")
	var campaign := InjectingCampaign.new(path)
	campaign.listen("evt_seed")
	var backup_before := _read(path + ".bak")
	var config_before := ConfigFile.new()
	_assert("backup_refresh_setup_usable", config_before.load(path + ".bak") == OK)
	# The backup copy fails; the main save still installs normally.
	campaign.fail_copy_to = path + ".bak.tmp"
	var changed := campaign.listen("evt_second")
	_assert("backup_refresh_failure_keeps_new_main",
		changed and campaign.data.seen.has("evt_second") and _read(path).contains("evt_second"),
		"changed=%s error=%s" % [changed, campaign.error])
	_assert("backup_refresh_failure_keeps_last_known_good_backup",
		_read(path + ".bak") == backup_before,
		"backup_changed=%s" % [_read(path + ".bak") != backup_before])
	var backup_after := ConfigFile.new()
	_assert("backup_refresh_failure_backup_still_loads", backup_after.load(path + ".bak") == OK)
	_assert("backup_refresh_failure_no_partial_tmp",
		not FileAccess.file_exists(path + ".bak.tmp"))
	campaign.fail_copy_to = ""
	var recorded := campaign.listen("evt_third")
	_assert("backup_refresh_retry_refreshes_backup",
		recorded and _read(path + ".bak") == _read(path))
	var reloaded := CAMPAIGN.new(path)
	_assert("backup_refresh_retry_saved_on_disk",
		reloaded.writable and reloaded.data.seen.has("evt_third"))
	reloaded.free()
	campaign.free()


func _report() -> void:
	print("")
	print("SUMMARY: %d/%d passed (%d failed)" % [_passed, _passed + _failed, _failed])
	var file := FileAccess.open("user://save_integrity_results.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"passed": _passed,
			"failed": _failed,
			"total": _passed + _failed,
			"tests": _results,
		}, "  "))
		file.close()
	quit(0 if _failed == 0 else 1)
