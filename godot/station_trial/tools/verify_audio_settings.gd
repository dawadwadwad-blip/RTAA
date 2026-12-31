extends SceneTree
## Deterministic regression tests for unified audio settings, bus routing,
## persistence, pause/resume, menu integration, and scene reload lifecycle.

const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const AUDIO_MENU := preload("res://audio_settings_menu.gd")
const MOVEMENT_AUDIO := preload("res://movement_audio.gd")
const TEST_CFG := "user://test_audio_settings_verify.cfg"

var failures := 0
var checks := 0
var skipped := 0


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _count_players(node: Node) -> int:
	var count := 0
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		count += 1
	for child in node.get_children():
		count += _count_players(child)
	return count


func _cleanup_test_cfg() -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_CFG)
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(abs_path)


func _send_key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	await process_frame
	await ticks(2)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)
	await process_frame
	await ticks(2)


func run() -> void:
	_cleanup_test_cfg()

	# 1. Idempotent bus setup and default values
	AUDIO_SETTINGS.ensure_buses()
	var bus_count_initial := AudioServer.bus_count
	AUDIO_SETTINGS.ensure_buses()
	AUDIO_SETTINGS.ensure_buses()
	check(AudioServer.bus_count == bus_count_initial, "ensure_buses is idempotent")
	for bus_name: String in ["Vehicle", "Ambience", "SFX", "Dialogue"]:
		var idx := AudioServer.get_bus_index(bus_name)
		check(idx > 0 and AudioServer.get_bus_send(idx) == "Master",
			"bus %s exists and sends to Master" % bus_name)

	# 2. Fresh defaults from missing file
	var s := AUDIO_SETTINGS.new()
	var loaded := s.load_from_disk(TEST_CFG)
	check(not loaded, "missing config returns false")
	check(is_equal_approx(s.master_volume, 1.0)
		and is_equal_approx(s.vehicle_volume, 1.0)
		and is_equal_approx(s.ambience_volume, 1.0)
		and is_equal_approx(s.sfx_volume, 1.0)
		and is_equal_approx(s.dialogue_volume, 1.0)
		and not s.muted, "defaults preserve 1.0 volumes and unmuted state")

	# 3. Independent channel controls & bus dB mapping
	s.set_channel_volume("vehicle", 0.5, true)
	s.set_channel_volume("ambience", 0.25, true)
	s.set_channel_volume("sfx", 0.75, true)
	s.set_channel_volume("dialogue", 0.0, true)
	s.set_channel_volume("master", 0.8, true)
	var v_idx := AudioServer.get_bus_index("Vehicle")
	var a_idx := AudioServer.get_bus_index("Ambience")
	var x_idx := AudioServer.get_bus_index("SFX")
	var d_idx := AudioServer.get_bus_index("Dialogue")
	var m_idx := AudioServer.get_bus_index("Master")
	check(is_equal_approx(AudioServer.get_bus_volume_db(v_idx), linear_to_db(0.5)) and not AudioServer.is_bus_mute(v_idx),
		"vehicle bus volume matches 0.5 linear")
	check(is_equal_approx(AudioServer.get_bus_volume_db(a_idx), linear_to_db(0.25)),
		"ambience bus volume matches 0.25 linear")
	check(is_equal_approx(AudioServer.get_bus_volume_db(x_idx), linear_to_db(0.75)),
		"sfx bus volume matches 0.75 linear")
	check(AudioServer.is_bus_mute(d_idx) and AudioServer.get_bus_volume_db(d_idx) <= -79.0,
		"dialogue bus mutes cleanly at 0.0 without NaN")
	check(is_equal_approx(AudioServer.get_bus_volume_db(m_idx), linear_to_db(0.8)) and not AudioServer.is_bus_mute(m_idx),
		"master bus volume matches 0.8 linear")

	# 4. Persistence across fresh instance
	var s2 := AUDIO_SETTINGS.new()
	check(s2.load_from_disk(TEST_CFG), "persisted config loads successfully")
	check(is_equal_approx(s2.master_volume, 0.8)
		and is_equal_approx(s2.vehicle_volume, 0.5)
		and is_equal_approx(s2.ambience_volume, 0.25)
		and is_equal_approx(s2.sfx_volume, 0.75)
		and is_equal_approx(s2.dialogue_volume, 0.0)
		and not s2.muted, "persisted values survive reload")

	# 5. Mute & unmute persistence
	s2.toggle_mute(true)
	check(s2.muted and AudioServer.is_bus_mute(m_idx), "mute toggles master bus mute")
	var s3 := AUDIO_SETTINGS.new()
	s3.load_from_disk(TEST_CFG)
	check(s3.muted, "muted state persists across reload")

	# 6. Corrupt / out-of-range config safety
	var bad_cfg := ConfigFile.new()
	bad_cfg.set_value("audio", "master", 9.5)
	bad_cfg.set_value("audio", "vehicle", -2.0)
	bad_cfg.set_value("audio", "sfx", "invalid")
	bad_cfg.set_value("audio", "muted", "nope")
	bad_cfg.save(TEST_CFG)
	var s4 := AUDIO_SETTINGS.new()
	s4.load_from_disk(TEST_CFG)
	check(is_equal_approx(s4.master_volume, 1.0)
		and is_equal_approx(s4.vehicle_volume, 0.0)
		and is_equal_approx(s4.sfx_volume, 1.0)
		and not s4.muted, "out-of-range and invalid config values clamp/fallback safely")

	# 7. Reset defaults
	s4.reset_defaults(true)
	check(is_equal_approx(s4.master_volume, 1.0)
		and is_equal_approx(s4.vehicle_volume, 1.0)
		and is_equal_approx(s4.ambience_volume, 1.0)
		and is_equal_approx(s4.sfx_volume, 1.0)
		and is_equal_approx(s4.dialogue_volume, 1.0)
		and not s4.muted
		and not AudioServer.is_bus_mute(m_idx)
		and not AudioServer.is_bus_mute(d_idx), "reset restores all defaults and unmutes buses")

	# 8. MovementAudio routing, idempotency, mute sync, pause & cleanup
	var fx := MOVEMENT_AUDIO.new()
	fx.bind_settings(s4)
	root.add_child(fx)
	await ticks(2)
	check(_count_players(fx) == 5, "movement_audio creates exactly 5 players")
	check(fx.motor.bus == "Vehicle" and fx.road.bus == "Vehicle" and fx.skid.bus == "Vehicle",
		"vehicle voices route to Vehicle bus")
	check(fx.step.bus == "SFX" and fx.hit.bus == "SFX",
		"footstep and impact voices route to SFX bus")
	fx._ready()
	check(_count_players(fx) == 5, "repeated _ready does not duplicate players")
	fx.drive(14.0, 0.5, true, true)
	fx._physics_process(0.016)
	check(fx.motor.playing and fx.road.playing and fx.skid.playing, "driving voices play before pause")
	fx.pause_audio()
	check(not fx.motor.playing and not fx.road.playing and not fx.skid.playing, "pause_audio stops all active loops")
	fx.drive(10.0, 0.3, false, true)
	fx._physics_process(0.016)
	check(fx.motor.playing, "driving voices resume cleanly after pause")
	fx.toggle()
	check(fx.muted and s4.muted and not fx.motor.playing, "F4 toggle syncs mute to AudioSettings and stops voices")
	fx.toggle()
	check(not fx.muted and not s4.muted, "F4 toggle unmutes AudioSettings")
	fx.queue_free()
	await process_frame

	# 8b. Standalone AudioSettingsMenu UI checks (always runs even without cooked world assets)
	var menu := AUDIO_MENU.new()
	var closed_flag := [false]
	menu.closed.connect(func() -> void: closed_flag[0] = true)
	root.add_child(menu)
	menu.setup(s4)
	menu.open()
	await ticks(2)
	check(menu.is_open() and menu.sliders.size() == 5, "audio menu opens with all 5 channel sliders")
	(menu.sliders["vehicle"] as HSlider).value = 60.0
	await ticks(1)
	check(is_equal_approx(s4.vehicle_volume, 0.6), "vehicle slider updates AudioSettings")
	await _send_key(KEY_M)
	check(s4.muted and menu.mute_button.text == "Mute: On",
		"M shortcut toggles mute in audio menu (muted=%s text=%s)" % [s4.muted, menu.mute_button.text])
	await _send_key(KEY_R)
	check(not s4.muted and is_equal_approx(s4.vehicle_volume, 1.0) and menu.mute_button.text == "Mute: Off",
		"R shortcut resets all sliders and mute in audio menu")
	await _send_key(KEY_ESCAPE)
	check(not menu.is_open() and closed_flag[0], "Esc closes audio menu and emits closed signal")
	menu.queue_free()
	await process_frame

	# 9. Full playable scene & pause menu integration (pilot_start.tscn)
	if not ResourceLoader.exists("res://assets/rva_gis/pilot/richmond_free_drive.tscn"):
		skipped += 1
		print("SKIP playable world integration (assets/rva_gis/pilot/richmond_free_drive.tscn not linked in this worktree)")
	else:
		var session := (load("res://pilot_start.tscn") as PackedScene).instantiate()
		root.add_child(session)
		await ticks(4)
		session.audio_settings.save_path = TEST_CFG
		session.audio_settings.reset_defaults(true)

		check(session.mode == "main" and session.buttons.size() == 7 and session.buttons[5].tooltip_text == "Audio", "main menu includes Audio alongside Graphics and Controls")
		await _send_key(KEY_6)
		check(session.audio_menu.is_open(), "main menu opens Audio settings submenu")
		await _send_key(KEY_M)
		check(session.audio_settings.muted, "M shortcut toggles mute in Audio menu")
		await _send_key(KEY_R)
		check(not session.audio_settings.muted and is_equal_approx(session.audio_settings.master_volume, 1.0),
			"R shortcut resets defaults in Audio menu")
		await _send_key(KEY_ESCAPE)
		check(not session.audio_menu.is_open() and session.mode == "main", "Esc closes Audio menu back to main menu")

		var profile_path: String = session.profiles.create()
		var ok_load: bool = await session.load_profile(profile_path)
		check(ok_load and session.mode == "playing", "playable world loads cleanly from pilot_start")
		var driver: Node = session.world.get_node("FreeDrive")
		var world_fx: Node = driver.movement_audio
		check(driver.audio_settings == session.audio_settings, "world shares session AudioSettings instance")
		check(_count_players(world_fx) == 5, "loaded world has exactly 5 movement audio players")
		check(AudioServer.bus_count == bus_count_initial, "world load does not duplicate audio buses")

		world_fx.drive(12.0, 0.4, false, true)
		world_fx._physics_process(0.016)
		await _send_key(KEY_F10)
		check(session.mode == "pause", "F10 pauses playable session")
		check(not world_fx.motor.playing and not world_fx.road.playing, "pause stops vehicle audio loops")
		check(session.buttons.size() == 8 and session.buttons[5].tooltip_text == "Audio" and session.buttons[6].tooltip_text == "Lighting", "pause menu includes Audio and Lighting")
		await _send_key(KEY_6)
		check(session.audio_menu.is_open(), "pause menu opens Audio submenu")
		await _send_key(KEY_ESCAPE)
		check(not session.audio_menu.is_open() and session.mode == "pause",
			"Esc from Audio submenu returns to pause menu without resuming")
		var lighting: Node = driver.get_node("DevTimeControl")
		var clock: Node = driver.day_night
		await _send_key(KEY_7)
		check(lighting.visible and driver.environmental_ambience.paused, "Lighting retains pause and silence")
		lighting._apply_preset("night")
		clock.paused = true
		await _send_key(KEY_ESCAPE)
		check(not lighting.visible and session.mode == "pause", "Escape returns from Lighting to pause")
		await _send_key(KEY_1)
		check(session.mode == "playing", "Resume returns cleanly to gameplay")
		await ticks(12)
		var state: Dictionary = clock.sample_state(clock.time_of_day)
		check(is_equal_approx(driver.daylight.tonemap_exposure, state.exposure)
			and is_equal_approx(driver.daylight.ambient_light_energy, state.ambient_energy)
			and is_equal_approx(driver.daylight.fog_density, state.fog_density),
			"Fixed night lighting survives daytime adaptation ticks")
		check(not driver.environmental_ambience.paused and driver.gladys.headlight_beam.visible,
			"Resume restores ambience and night headlights")
		await _send_key(KEY_F8)
		check(lighting.visible and session.mode == "pause", "F8 opens Lighting through session pause")
		await _send_key(KEY_ESCAPE)
		await _send_key(KEY_1)

		var profile_path_2: String = session.profiles.create()
		var ok_reload: bool = await session.load_profile(profile_path_2)
		check(ok_reload and session.mode == "playing", "reloading profile succeeds cleanly")
		var driver2: Node = session.world.get_node("FreeDrive")
		check(_count_players(driver2.movement_audio) == 5, "reloaded world has exactly 5 audio players")
		check(AudioServer.bus_count == bus_count_initial, "profile reload does not duplicate buses")

		session.audio_settings.reset_defaults(false)
		session.queue_free()
		await process_frame

	_cleanup_test_cfg()
	print("=== verify_audio_settings: %d checks, %d failures, %d skipped ===" % [checks, failures, skipped])
	quit(1 if failures else 0)
