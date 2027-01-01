extends SceneTree
## Multi-process validation harness for the actual playable cooked city
## (`res://pilot_start.tscn`) using an explicitly isolated disposable save profile.
##
## Run with APPDATA redirected to a disposable temp folder so real user saves
## are never touched:
##   RVA_VAL_PHASE=phase1|phase2|phase3
##   RVA_VAL_PROFILE=user://pilot_saves/game_disposable_validation.cfg
##   RVA_VAL_RESULTS=user://cooked_city_validation_results.json

const START_SCENE := preload("res://pilot_start.tscn")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const WATCHDOG_SECONDS := 180.0

var phase := ""
var profile_path := ""
var results_path := ""
var passed := 0
var failed := 0
var checks: Array[Dictionary] = []
var finished := false
var session: Node


func _initialize() -> void:
	phase = OS.get_environment("RVA_VAL_PHASE").strip_edges()
	profile_path = OS.get_environment("RVA_VAL_PROFILE").strip_edges()
	results_path = OS.get_environment("RVA_VAL_RESULTS").strip_edges()
	if results_path.is_empty():
		results_path = "user://cooked_city_validation_%s.json" % (phase if not phase.is_empty() else "unknown")
	_watchdog()
	_run.call_deferred()


func _watchdog() -> void:
	await create_timer(WATCHDOG_SECONDS).timeout
	if not finished:
		_check("watchdog_completed", false, "Timed out in phase " + phase)
		_finish()


func _check(label: String, cond: bool, detail := "") -> void:
	if cond:
		passed += 1
		print("[PASS][%s] %s%s" % [phase, label, (" — " + detail) if not detail.is_empty() else ""])
		checks.append({"phase": phase, "test": label, "status": "PASS", "detail": detail})
	else:
		failed += 1
		push_error("[FAIL][%s] %s%s" % [phase, label, (" — " + detail) if not detail.is_empty() else ""])
		checks.append({"phase": phase, "test": label, "status": "FAIL", "detail": detail})


func _wait_frames(count: int = 4) -> void:
	for _i in range(count):
		await physics_frame


func _read_text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _verify_wilson_and_gladys(driver: Node, expect_parcel: bool, prefix: String) -> void:
	var truck: Node3D = driver.get("truck")
	var gladys: Node3D = driver.get("gladys")
	var walker: Node3D = driver.get("walker")
	var recovery: RefCounted = driver.get("recovery_system")
	var space: PhysicsDirectSpaceState3D = driver.get_world_3d().direct_space_state if driver.get_world_3d() != null else null

	# Gladys (SUAV truck physics body + gladys.gd mesh node)
	_check(prefix + "_gladys_exists", truck != null and gladys != null)
	if truck != null and gladys != null:
		var tpos: Vector3 = truck.global_position
		var upright: bool = truck.global_transform.basis.y.y > 0.7
		var wheels_ok: bool = gladys.wheels.size() == 4 and gladys.pivots.size() == 2
		_check(prefix + "_gladys_finite_upright",
			tpos.is_finite() and tpos.y > -20.0 and upright and wheels_ok,
			"pos=%s up_y=%.3f wheels=%d pivots=%d" % [str(tpos), truck.global_transform.basis.y.y, gladys.wheels.size(), gladys.pivots.size()])
		if recovery != null and space != null:
			var vres: Dictionary = recovery.validate_vehicle(space, tpos, truck.rotation.y)
			_check(prefix + "_gladys_valid_support", bool(vres.get("ok", false)), str(vres))

	# Wilson White (on-foot character)
	_check(prefix + "_wilson_exists", walker != null)
	if walker != null:
		var wpos: Vector3 = walker.global_position
		var rig_ok: bool = walker.rig != null and walker.rig.feet.size() == 2
		_check(prefix + "_wilson_finite_rig",
			wpos.is_finite() and wpos.y > -20.0 and rig_ok,
			"pos=%s rig_ok=%s visible=%s" % [str(wpos), str(rig_ok), str(walker.visible)])
		_check(prefix + "_wilson_parcel_matches",
			bool(driver.campaign.data.opening.parcel) == expect_parcel,
			"parcel=%s expected=%s" % [str(driver.campaign.data.opening.parcel), str(expect_parcel)])
		if recovery != null and space != null:
			if walker.visible:
				var pres: Dictionary = recovery.validate_player(space, wpos, walker.rotation.y)
				_check(prefix + "_wilson_valid_ground_pose", bool(pres.get("ok", false)), str(pres))
			else:
				_check(prefix + "_wilson_seated_in_gladys",
					gladys != null and gladys.driver.visible,
					"walker_visible=false gladys_driver_visible=%s" % [str(gladys.driver.visible if gladys != null else false)])


func _run() -> void:
	if profile_path.is_empty():
		_check("profile_path_provided", false, "Set RVA_VAL_PROFILE")
		_finish()
		return
	var user_dir := OS.get_user_data_dir()
	print("[INFO][%s] user_data_dir=%s" % [phase, user_dir])
	_check("isolated_user_data_dir",
		user_dir.to_lower().contains("rtaa_validation_appdata"),
		user_dir)
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")

	session = START_SCENE.instantiate()
	root.add_child(session)
	await _wait_frames(3)
	_check("session_main_menu_ready", session.mode == "main", "mode=" + str(session.mode))

	match phase:
		"phase1":
			await _run_phase1()
		"phase2":
			await _run_phase2()
		"phase3":
			await _run_phase3()
		_:
			_check("valid_phase", false, "Unknown phase: " + phase)
	_finish()


func _run_phase1() -> void:
	var save_dir := profile_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(save_dir)
	var seed := CAMPAIGN.new(profile_path)
	var init_data: Dictionary = seed.data.duplicate(true)
	init_data.session.label = "Disposable Validation Profile"
	init_data.session.checkpoint = "church_hill"
	init_data.opening.stage = "meet"
	init_data.events.opening_begin = true
	var seeded := seed.persist(init_data)
	_check("phase1_create_disposable_profile", seeded and FileAccess.file_exists(profile_path), seed.error)
	seed.free()

	var loaded: bool = await session.load_profile(profile_path)
	_check("phase1_load_cooked_city", loaded and session.world != null, "mode=" + str(session.mode))
	if not loaded or session.world == null:
		return
	var driver: Node = session.world.get_node("FreeDrive")
	await _wait_frames(6)
	_check("phase1_driver_initialized", driver.initialized)

	# Verify initial Wilson & Gladys state in cooked city.
	_verify_wilson_and_gladys(driver, false, "phase1_initial")

	# Advance campaign progress through opening milestones.
	var actions := ["opening_meet", "opening_inspect", "opening_cables", "opening_start", "porch_character", "opening_load"]
	var all_ok := true
	for act_name: String in actions:
		if not driver.campaign.act(act_name):
			all_ok = false
			push_error("Action failed: %s err=%s" % [act_name, driver.campaign.error])
	_check("phase1_campaign_actions_applied", all_ok and driver.campaign.data.opening.stage == "loaded"
		and bool(driver.campaign.data.opening.parcel) and bool(driver.campaign.data.day_one_pledge),
		str(driver.campaign.data.opening) + " cp=" + str(driver.campaign.data.session.checkpoint) + " pledge=" + str(driver.campaign.data.day_one_pledge))

	# Test failed-write behavior inside the live cooked city session.
	var failed_msgs: Array[String] = []
	var fail_cb := func(msg: String) -> void: failed_msgs.append(msg)
	driver.campaign.save_failed.connect(fail_cb)
	var main_before := _read_text(profile_path)
	var bak_before := _read_text(profile_path + ".bak")
	var data_before := JSON.stringify(driver.campaign.data)
	var tmp_path: String = driver.campaign.temporary_path()
	DirAccess.make_dir_recursive_absolute(tmp_path)

	var blocked_commit: bool = driver.campaign.commit_outcome("keep")
	_check("phase1_failed_write_returns_false", not blocked_commit, driver.campaign.error)
	_check("phase1_failed_write_emits_signal", failed_msgs.size() == 1 and not driver.campaign.error.is_empty(),
		"signals=%d err=%s" % [failed_msgs.size(), driver.campaign.error])
	_check("phase1_failed_write_keeps_memory", JSON.stringify(driver.campaign.data) == data_before
		and driver.campaign.data.outcome.is_empty() and int(driver.campaign.data.trust["Shockoe Bottom"]) == 50)
	_check("phase1_failed_write_keeps_disk", _read_text(profile_path) == main_before and _read_text(profile_path + ".bak") == bak_before)

	# Unblock temporary path and retry.
	var parent_dir := DirAccess.open(tmp_path.get_base_dir())
	if parent_dir != null:
		parent_dir.remove(tmp_path.get_file())
	var retried: bool = driver.campaign.commit_outcome("keep")
	_check("phase1_retry_commit_succeeds", retried and driver.campaign.error.is_empty(), driver.campaign.error)
	_check("phase1_retry_trust_reward_once", int(driver.campaign.data.trust["Shockoe Bottom"]) == 54
		and driver.campaign.data.outcome == "keep" and driver.campaign.data.events.has("franklin_bay"))
	# Duplicate reward prevention.
	var dup_commit: bool = driver.campaign.commit_outcome("keep")
	var dup_commit_close: bool = driver.campaign.commit_outcome("close")
	var listen1: bool = driver.campaign.listen("evt_val_unique")
	var seen_size: int = driver.campaign.data.seen.size()
	var listen2: bool = driver.campaign.listen("evt_val_unique")
	_check("phase1_duplicate_reward_prevented",
		dup_commit and not dup_commit_close and int(driver.campaign.data.trust["Shockoe Bottom"]) == 54
		and listen1 and listen2 and driver.campaign.data.seen.size() == seen_size,
		"trust=%s seen=%d" % [str(driver.campaign.data.trust["Shockoe Bottom"]), driver.campaign.data.seen.size()])
	driver.campaign.save_failed.disconnect(fail_cb)

	# Verify Pause menu & persist Audio / Graphics / Input settings.
	session.pause_menu()
	await _wait_frames(2)
	_check("phase1_pause_menu_opened", session.mode == "pause" and session.world.process_mode == Node.PROCESS_MODE_DISABLED)

	session.audio_settings.set_channel_volume("master", 0.72, false)
	session.audio_settings.set_channel_volume("vehicle", 0.45, false)
	session.audio_settings.set_muted(true, false)
	var audio_saved: bool = session.audio_settings.save_to_disk()
	_check("phase1_audio_settings_saved", audio_saved)

	session.graphics_settings.apply_preset(&"balanced")
	session.graphics_settings.set_traffic_density(0.40)
	var gfx_err: Error = session.graphics_settings.save_to_disk()
	_check("phase1_graphics_settings_saved", gfx_err == OK, "err=" + str(gfx_err))

	session.input_settings.set_controller_deadzone(0.28)
	session.input_settings.set_controller_sensitivity(1.35)
	var input_err: Error = session.input_settings.save_to_disk()
	_check("phase1_input_settings_saved", input_err == OK, "err=" + str(input_err))

	# Persist main save & verify backup matches main before process exit.
	var persisted: bool = driver.campaign.persist(driver.campaign.data.duplicate(true))
	_check("phase1_final_persist_ok", persisted and FileAccess.file_exists(profile_path + ".bak"))
	_check("phase1_backup_matches_main", _read_text(profile_path) == _read_text(profile_path + ".bak"))


func _run_phase2() -> void:
	# Fresh process restart! Load the disposable profile via pilot_session.
	var loaded: bool = await session.load_profile(profile_path)
	_check("phase2_restart_load_cooked_city", loaded and session.world != null, "mode=" + str(session.mode))
	if not loaded or session.world == null:
		return
	var driver: Node = session.world.get_node("FreeDrive")
	await _wait_frames(6)
	_check("phase2_driver_initialized", driver.initialized)

	# Verify campaign progress survived full restart.
	var d: Dictionary = driver.campaign.data
	var detail := "stage=%s first=%s parcel=%s pledge=%s cp=%s outcome=%s trust=%s has_evt=%s" % [
		str(d.opening.stage), str(d.opening.first), str(d.opening.parcel),
		str(d.day_one_pledge), str(d.session.checkpoint), str(d.outcome),
		str(d.trust["Shockoe Bottom"]), str(d.seen.has("evt_val_unique"))]
	_check("phase2_campaign_progress_survived",
		d.opening.stage == "loaded"
		and d.opening.first == "character"
		and bool(d.opening.parcel)
		and bool(d.day_one_pledge)
		and d.session.checkpoint == "franklin"
		and d.outcome == "keep"
		and int(d.trust["Shockoe Bottom"]) == 54
		and d.seen.has("evt_val_unique"),
		detail)

	# Duplicate reward prevention after full restart.
	var trust_before := int(d.trust["Shockoe Bottom"])
	var seen_before: int = d.seen.size()
	driver.campaign.commit_outcome("keep")
	driver.campaign.listen("evt_val_unique")
	_check("phase2_duplicate_reward_prevented_post_restart",
		int(d.trust["Shockoe Bottom"]) == trust_before
		and d.seen.size() == seen_before,
		"trust=%s seen=%d" % [str(d.trust["Shockoe Bottom"]), d.seen.size()])

	# Verify pause/menu settings persisted across full restart.
	_check("phase2_audio_settings_persisted",
		is_equal_approx(session.audio_settings.master_volume, 0.72)
		and is_equal_approx(session.audio_settings.vehicle_volume, 0.45)
		and session.audio_settings.muted == true,
		"master=%.2f vehicle=%.2f muted=%s" % [session.audio_settings.master_volume, session.audio_settings.vehicle_volume, str(session.audio_settings.muted)])
	_check("phase2_graphics_settings_persisted",
		is_equal_approx(session.graphics_settings.render_scale, 0.85)
		and is_equal_approx(session.graphics_settings.traffic_density, 0.40),
		"scale=%.2f traffic=%.2f" % [session.graphics_settings.render_scale, session.graphics_settings.traffic_density])
	_check("phase2_input_settings_persisted",
		is_equal_approx(session.input_settings.controller_deadzone, 0.28)
		and is_equal_approx(session.input_settings.controller_sensitivity, 1.35),
		"deadzone=%.2f sens=%.2f" % [session.input_settings.controller_deadzone, session.input_settings.controller_sensitivity])

	# Verify Wilson White & Gladys resume in valid gameplay states.
	_verify_wilson_and_gladys(driver, true, "phase2_resumed")

	# Pause and resume cleanly.
	session.pause_menu()
	await _wait_frames(2)
	session.resume()
	await _wait_frames(4)
	_check("phase2_pause_resume_unlocks", session.mode == "playing" and not driver.session_locked)


func _run_phase3() -> void:
	# Primary save was corrupted before process launch; backup must recover cleanly!
	var bak_before := _read_text(profile_path + ".bak")
	var loaded: bool = await session.load_profile(profile_path)
	_check("phase3_corrupt_primary_recovers_and_loads", loaded and session.world != null, "mode=" + str(session.mode))
	if not loaded or session.world == null:
		return
	var driver: Node = session.world.get_node("FreeDrive")
	await _wait_frames(6)
	_check("phase3_recovered_profile_writable", driver.campaign.writable and driver.campaign.error.is_empty(), driver.campaign.error)
	_check("phase3_recovered_campaign_intact",
		driver.campaign.data.opening.stage == "loaded"
		and bool(driver.campaign.data.opening.parcel)
		and driver.campaign.data.outcome == "keep"
		and int(driver.campaign.data.trust["Shockoe Bottom"]) == 54
		and driver.campaign.data.seen.has("evt_val_unique"))
	var main_cfg := ConfigFile.new()
	_check("phase3_primary_restored_on_disk", main_cfg.load(profile_path) == OK)
	_check("phase3_backup_preserved", not bak_before.is_empty() and FileAccess.file_exists(profile_path + ".bak"))

	# Verify Wilson White & Gladys resume in valid gameplay states after backup recovery.
	_verify_wilson_and_gladys(driver, true, "phase3_recovered")


func _finish() -> void:
	finished = true
	print("PHASE_SUMMARY[%s]: %d/%d passed (%d failed)" % [phase, passed, passed + failed, failed])
	var f := FileAccess.open(results_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"phase": phase,
			"passed": passed,
			"failed": failed,
			"total": passed + failed,
			"checks": checks,
		}, "  "))
		f.close()
	quit(0 if failed == 0 else 1)
