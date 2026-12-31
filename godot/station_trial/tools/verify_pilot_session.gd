extends "res://tools/verify_pilot_opening.gd"
## Exercise the normal entry scene and every opening checkpoint using isolated saves.

const PROFILES := preload("res://pilot_profiles.gd")
var session: Node
var checked_stages := 0


func verify() -> void:
	if not require(ProjectSettings.get_setting("application/run/main_scene") == "res://pilot_start.tscn",
			"Normal entry does not use the Pilot menu"):
		return
	session = (load("res://pilot_start.tscn") as PackedScene).instantiate()
	root.add_child(session)
	await ticks(4)
	if OS.get_environment("RVA_SESSION_RELOAD") == "1":
		await key(KEY_1)
		if not await playing():
			return
		bind_current()
		if not require(driver.on_foot and campaign.data.opening.stage == "loaded"
				and driver.walker.parcel.visible and opening.in_district(),
				"Fresh Continue failed to restore the carried parcel checkpoint"):
			return
		evidence.restored_on_launch = true
		finish()
		return
	if not require(session.mode == "main" and not session.buttons[1].disabled, "Entry menu is unavailable"):
		return
	await capture_menu("01-entry")
	if not profile_cases():
		return
	if not require(session.buttons[1].has_focus(), "First enabled menu action did not receive focus"):
		return
	await key(KEY_ENTER)
	if not await playing():
		return
	bind_current()
	if not require(driver.session_mode and driver.on_foot and opening.in_district()
			and campaign.data.opening.stage == "meet", "New Game did not start at Wilma's porch"):
		return
	await capture_menu("02-new-game")
	var first_path: String = session.active_path
	await key(KEY_F10)
	var before: Vector3 = driver.walker.global_position
	Input.action_press("gas")
	await ticks(12)
	if not require(session.mode == "pause" and before.distance_to(driver.walker.global_position) < 0.001,
			"Pause allowed gameplay movement"):
		return
	await capture_menu("03-pause")
	await key(KEY_1)
	if not require(session.mode == "playing" and not Input.is_action_pressed("gas"), "Resume retained held movement input"):
		return
	# Exercise the live map through InputMap without writing player preferences.
	var bindings: Dictionary = session.input_settings.bindings.duplicate(true)
	var settings := preload("res://input_settings.gd")
	session.input_settings.force_rebind(&"map_toggle", settings._ev_key(KEY_U, settings.DEVICE_KEYBOARD), 0)
	await key(KEY_M)
	if not require(not driver.tour.map.is_open, "Old map key remained active"):
		return
	await key(KEY_U)
	if not require(driver.tour.map.is_open and driver.tour.map.help.text.contains("U / Esc"), "Field Map ignored rebinding"):
		return
	await key(KEY_F10)
	await key(KEY_1)
	if not require(session.mode == "playing" and driver.tour.map.is_open, "Pause lost Field Map"):
		return
	await key(KEY_ESCAPE)
	if not require(session.mode == "playing" and not driver.tour.map.is_open, "Map Escape leaked into pause"):
		return
	session.input_settings.bindings = bindings
	session.input_settings.apply_to_input_map()
	story.show_journal()
	await key(KEY_F10)
	if not require(session.mode == "pause", "F10 failed inside a conversation"):
		return
	await key(KEY_1)
	if not require(story.opened, "Pause discarded the open conversation"):
		return
	story.close()
	# Resume with 1 while in range of a ready bay. That menu key must not decide it.
	driver.set_physics_process(false)
	stream.load_now(driver.permit.bay.global_position)
	await ticks(4)
	driver.walker.step_out(driver.permit.bay.global_position - driver.permit.EAST * 0.67, driver.walk_yaw)
	driver.on_foot = true
	driver.permit.phase = driver.permit.Phase.READY
	driver.set_physics_process(true)
	await ticks(6)
	if not require(driver.permit.choose_at(driver.walker.global_position, driver.STREET_MASK | driver.TRUCK_LAYER),
			"Resume regression did not reach the ready loading bay"):
		return
	session.pause_menu()
	await key(KEY_1)
	await ticks(4)
	if not require(driver.permit.phase == driver.permit.Phase.READY and campaign.data.outcome.is_empty(),
			"Resume key leaked into the loading-bay decision"):
		return
	driver.permit.phase = driver.permit.Phase.OFFERED
	await driver.reset_spawn()
	var loaded_path := ""
	var delivered_path := ""
	var actions := ["opening_meet", "opening_inspect", "opening_cables", "opening_start",
		"porch_character", "opening_load", "deliver_character"]
	for stage in ["meet", "battery", "inspected", "cables", "started", "chosen", "loaded", "delivered"]:
		var path: String = session.profiles.create()
		var record := CAMPAIGN.new(path)
		for action: String in actions:
			if record.data.opening.stage == stage:
				break
			if not require(record.act(action), "Could not prepare checkpoint " + stage):
				record.free()
				return
		record.free()
		if not await session.load_profile(path):
			fail("Session did not load checkpoint " + stage)
			return
		bind_current()
		await ticks(10)
		if not require(driver.on_foot and driver.walker.is_on_floor() and opening.in_district()
				and driver.walker.parcel.visible == (stage == "loaded"), "Unsafe or incomplete checkpoint " + stage):
			return
		var snapshot: Dictionary = campaign.data.duplicate(true)
		await tap(&"retry")
		await ticks(8)
		if not require(driver.on_foot and driver.walker.is_on_floor() and snapshot == campaign.data
				and driver.walker.parcel.visible == (stage == "loaded"), "R lost checkpoint " + stage):
			return
		if stage in ["battery", "inspected", "cables"] and not require(opening.engine_blocked(), "Stalled state was lost"):
			return
		if stage == "loaded":
			loaded_path = path
		if stage == "delivered":
			delivered_path = path
		checked_stages += 1
	# A failed live write must display failure and leave the in-memory record unchanged.
	var path: String = campaign.save_path
	var snapshot: Dictionary = campaign.data.duplicate(true)
	campaign.save_path = "user://absent-p3-directory/save.cfg"
	if not require(not campaign.listen("p3_retry") and campaign.data == snapshot
			and driver.save_notice.text.contains("Could not save"), "Failure feedback or rollback failed"):
		return
	campaign.save_path = path
	if not require(campaign.listen("p3_retry") and driver.save_notice.text == "Progress saved", "Live save retry failed"):
		return
	# An incompatible save remains selectable for explanation, with its bytes retained.
	var future_path := "user://pilot_saves/game_future.cfg"
	var future := ConfigFile.new()
	future.set_value("pilot", "state", {"version": 999})
	future.save(future_path)
	var retained := FileAccess.get_file_as_bytes(future_path)
	if not require(not await session.load_profile(future_path) and session.mode == "error"
			and retained == FileAccess.get_file_as_bytes(future_path), "Protected profile was overwritten"):
		return
	session.resume()
	await key(KEY_F10)
	session.browse(0)
	await ticks(3)
	if not require(session.mode == "profiles" and session.buttons.size() > 0, "Profile browser failed"):
		return
	session.browse(1)
	if not require(session.page == 1, "Profile pagination failed"):
		return
	await capture_menu("04-profiles")
	await key(KEY_ESCAPE)
	if not await session.load_profile(delivered_path):
		return
	bind_current()
	if not await approach("porch"):
		return
	await key(KEY_1)
	if not require(not campaign.data.seen.has("opening_debrief"), "Debrief skipped the listening requirement"):
		return
	story.close()
	for id in ["character", "affordable"]:
		if not await approach(id):
			return
		if not require(campaign.data.seen.has("church_" + id), "Conversation left no saved note"):
			return
		story.close()
	if not await approach("porch"):
		return
	await key(KEY_1)
	if not require(campaign.data.seen.has("opening_debrief") and campaign.data.session.checkpoint == "franklin",
			"Wilma did not direct the player to Franklin"):
		return
	await capture_menu("05-debrief")
	story.close()
	var trust: int = campaign.data.trust["Church Hill"]
	if not require(not campaign.act("opening_debrief") and campaign.data.trust["Church Hill"] == trust,
			"Debrief repeated a reward"):
		return
	if not await session.load_profile(delivered_path):
		return
	bind_current()
	await ticks(8)
	if not require(not driver.on_foot and driver.body.global_position.distance_to(driver.permit.desk.global_position) < 15,
			"Continue did not use the Franklin checkpoint"):
		return
	# A new run gets a separate file while the completed game retains its record.
	await session.new_game()
	if not await playing():
		return
	if not require(session.active_path != first_path and session.active_path != delivered_path,
			"New Game reused an existing save file"):
		return
	var retained_game := CAMPAIGN.new(delivered_path)
	var intact: bool = retained_game.data.seen.has("opening_debrief") and retained_game.data.trust["Church Hill"] == trust
	retained_game.free()
	if not require(intact, "New Game discarded old progress"):
		return
	if not await session.load_profile(loaded_path):
		return
	bind_current()
	if not require(session.profiles.latest() == loaded_path, "Continue did not select the most recent compatible profile"):
		return
	await capture_menu("06-loaded-checkpoint")
	await key(KEY_J)
	await ticks(4)
	var screen := root.get_visible_rect()
	if not require(screen.encloses(story.panel.get_global_rect()), "Journal extends beyond the screen " + str([screen, story.panel.get_global_rect()])):
		return
	await capture_menu("07-journal")
	await key(KEY_ESCAPE)
	evidence.session_entry = true
	evidence.profile_isolation = true
	evidence.checkpoint_stages = checked_stages
	evidence.save_failure_retry = true
	evidence.debrief = true
	evidence.resume_input_isolated = true
	finish()


func bind_current() -> void:
	world = session.world
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	opening = driver.opening
	story = driver.story
	campaign = driver.campaign


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await ticks(3)
	event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	Input.parse_input_event(event)
	await ticks(3)


func playing() -> bool:
	for tick in range(180):
		if session.mode == "playing":
			await ticks(8)
			return true
		await ticks(1)
	return require(false, "Session did not finish loading; mode " + session.mode)


func profile_cases() -> bool:
	var legacy_path := "user://p3_legacy.cfg"
	var old := ConfigFile.new()
	old.set_value("franklin_loading_bay", "outcome", "keep")
	old.save(legacy_path)
	var original := FileAccess.get_file_as_bytes(legacy_path)
	var store := PROFILES.new("user://p3_profile_cases", legacy_path)
	var first: String = store.create()
	var second: String = store.create()
	if not require(not first.is_empty() and first != second and store.list().size() == 3
			and original == FileAccess.get_file_as_bytes(legacy_path), "Profile creation altered a legacy game"):
		return false
	var state := CAMPAIGN.new(legacy_path)
	var migrated: bool = state.data.trust["Shockoe Bottom"] == 54 and state.data.version == CAMPAIGN.VERSION
	state.free()
	if not require(migrated, "Legacy profile migration changed progress"):
		return false
	var version2 := CAMPAIGN.new("user://p3_version2.cfg")
	for action in ["opening_begin", "opening_meet", "opening_inspect", "opening_cables",
			"opening_start", "porch_character", "opening_load"]:
		if not require(version2.act(action), "Could not prepare the P2 save fixture"):
			version2.free()
			return false
	var earlier: Dictionary = version2.data.duplicate(true)
	earlier.version = 2
	earlier.erase("session")
	var file := ConfigFile.new()
	file.set_value("pilot", "state", earlier)
	file.save("user://p3_version2.cfg")
	version2.reload()
	var continued: bool = version2.data.opening.parcel and version2.data.session.checkpoint == "church_hill"
	version2.free()
	return require(continued, "P2 migration did not preserve the carried parcel checkpoint")


func capture_menu(name: String) -> void:
	var directory := OS.get_environment("RVA_SESSION_CAPTURE")
	if directory.is_empty():
		return
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "Session capture failed")


func finish() -> void:
	evidence.passed = true
	var path := OS.get_environment("RVA_SESSION_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(evidence, "  ") + "\n")
	print("PASS: ", JSON.stringify(evidence))
	quit()
