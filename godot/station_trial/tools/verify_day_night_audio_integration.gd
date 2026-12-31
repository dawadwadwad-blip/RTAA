extends SceneTree
## Integration test and CPU microbenchmark combining the real DayNightCycle,
## EnvironmentalAmbience, and AudioSettings systems.

const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const AMBIENCE := preload("res://environmental_ambience.gd")
const DAY_NIGHT := preload("res://day_night_cycle.gd")
const TEST_DN_CFG := "user://test_dn_audio_integration.cfg"
const TEST_AUDIO_CFG := "user://test_audio_dn_integration.cfg"

var failures := 0
var checks := 0


class MockDriver extends Node:
	var environmental_ambience: Node
	var day_night: Node
	var on_foot := false
	var body: Node3D
	var walker: Node3D


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _cleanup() -> void:
	for p in [TEST_DN_CFG, TEST_AUDIO_CFG]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func run() -> void:
	_cleanup()
	var settings := AUDIO_SETTINGS.new()
	settings.load_from_disk(TEST_AUDIO_CFG)

	var host := MockDriver.new()
	host.body = Node3D.new()
	host.body.position = Vector3(-615.9, 0.0, -230.6) # Shockoe Bottom
	host.add_child(host.body)

	var amb := AMBIENCE.new()
	amb.bind_settings(settings)
	amb.bind_driver(host)
	host.environmental_ambience = amb
	host.add_child(amb)

	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	host.add_child(sun)

	var dn := DAY_NIGHT.new()
	dn.settings_path = TEST_DN_CFG
	host.day_night = dn
	host.add_child(dn)
	root.add_child(host)
	await process_frame

	var initial_buses := AudioServer.bus_count
	dn.setup(host, env, sun, null, null)
	check(amb.player_count() == 8, "ambience player count stays bounded at 8")
	check(AudioServer.bus_count == initial_buses, "no duplicate audio buses after day-night setup")
	check(is_equal_approx(amb.target_night_factor, 0.0), "disabled default day-night keeps daytime ambience (0.0)")

	# Preset: afternoon (13.5) -> sunset (18.75) -> night (22.5) -> morning/dawn (6.0)
	dn.set_preset("afternoon")
	check(is_equal_approx(amb.target_night_factor, 0.0), "afternoon preset sets target_night_factor=0.0")

	dn.set_preset("sunset")
	var expected_sunset := DAY_NIGHT.darkness_factor(18.75)
	check(is_equal_approx(amb.target_night_factor, expected_sunset) and expected_sunset > 0.2 and expected_sunset < 0.8,
		"sunset preset smoothly drives partial night factor (%.3f)" % expected_sunset)

	dn.set_preset("night")
	check(is_equal_approx(amb.target_night_factor, 1.0), "night preset drives target_night_factor=1.0")
	for i in 120:
		amb.step_ambience(0.05)
	check(amb.night_bed_player.volume_linear > 0.05 and amb.get_night_factor() > 0.95,
		"night ambience converges smoothly under DayNightCycle night preset")

	# Dawn ramp check (6.0 h)
	dn.set_time(6.0, true)
	var expected_dawn := DAY_NIGHT.darkness_factor(6.0)
	check(is_equal_approx(amb.target_night_factor, expected_dawn) and expected_dawn > 0.2 and expected_dawn < 0.9,
		"dawn (06:00) drives intermediate night factor (%.3f)" % expected_dawn)

	# Saved time-of-day round-trip: save night (22.5), create fresh DayNightCycle, verify ambience receives 1.0
	dn.set_preset("night")
	dn.save_settings(TEST_DN_CFG)
	var dn2 := DAY_NIGHT.new()
	dn2.settings_path = TEST_DN_CFG
	host.day_night = dn2
	host.add_child(dn2)
	amb.set_night_factor(0.0, true)
	dn2.setup(host, env, sun, null, null)
	check(dn2.enabled and is_equal_approx(amb.target_night_factor, 1.0),
		"fresh launch with saved night settings drives ambience target_night_factor=1.0")

	# Reset to baseline restores daytime audio cleanly
	dn2.reset_to_baseline()
	check(is_equal_approx(amb.target_night_factor, 0.0) and is_equal_approx(amb.get_night_factor(), 0.0),
		"reset_to_baseline immediately restores daytime ambience (0.0)")

	# Pause / resume compatibility
	amb.pause_audio()
	check(amb.paused and not amb.urban_player.playing and not amb.breeze_player.playing,
		"pause stops active ambient loops during DayNightCycle session")
	amb.resume_audio()
	dn2.set_preset("night")
	amb.step_ambience(0.05)
	check(not amb.paused and amb.night_bed_player.playing,
		"resume restarts nocturnal bed smoothly when night is active")

	# CPU microbenchmark: 1,000 ticks across rotating districts (typical Intel Arc 140V budget check)
	var points := [
		Vector3(862.0, 51.0, -623.65),
		Vector3(-1054.0, 52.0, -1058.0),
		Vector3(-615.9, 0.0, -230.6),
		Vector3(-3117.34, 17.79, 253.17),
	]
	var t0 := Time.get_ticks_usec()
	for i in 1000:
		amb.set_listener_position(points[i % 4])
		amb.step_ambience(0.016)
	var elapsed_us := Time.get_ticks_usec() - t0
	var avg_us := float(elapsed_us) / 1000.0
	print("CPU BENCH: 1000 step_ambience ticks = %d us total (%.2f us/tick)" % [elapsed_us, avg_us])
	check(avg_us < 200.0, "step_ambience CPU overhead well under 200 us/tick (%.2f us)" % avg_us)
	check(amb.player_count() == 8, "player count remains strictly bounded at 8 after 1000 ticks")

	host.queue_free()
	await process_frame
	_cleanup()
	print("=== verify_day_night_audio_integration: %d checks, %d failures ===" % [checks, failures])
	quit(1 if failures else 0)
