extends SceneTree
## Automated headless tests for the optional day-night cycle system.
## Covers default baseline preservation, smooth transitions, midnight wraparound,
## independent save/load, streamed-light cleanup, and vehicle headlight response.

const CYCLE := preload("res://day_night_cycle.gd")
const GLADYS := preload("res://gladys.gd")

var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		push_error("FAIL: " + msg)


func _approx(a: float, b: float, tol := 0.001) -> bool:
	return absf(a - b) <= tol


func _run() -> void:
	_test_wraparound()
	_test_phases_and_darkness()
	_test_smooth_transitions()
	_test_default_baseline_preserved()
	_test_save_load_roundtrip()
	await _test_streamed_light_cleanup()
	_test_gladys_headlights()
	if failures.is_empty():
		print("DAY_NIGHT_TESTS_PASSED checks=all")
		quit(0)
	else:
		print("DAY_NIGHT_TESTS_FAILED count=%d" % failures.size())
		quit(1)


func _test_wraparound() -> void:
	_check(_approx(CYCLE.wrap_time(0.0), 0.0), "wrap_time(0.0)")
	_check(_approx(CYCLE.wrap_time(24.0), 0.0), "wrap_time(24.0) should wrap to 0.0")
	_check(_approx(CYCLE.wrap_time(25.25), 1.25), "wrap_time(25.25) should wrap to 1.25")
	_check(_approx(CYCLE.wrap_time(-1.5), 22.5), "wrap_time(-1.5) should wrap to 22.5")
	_check(_approx(CYCLE.wrap_time(-24.0), 0.0), "wrap_time(-24.0) should wrap to 0.0")
	_check(_approx(CYCLE.wrap_time(48.75), 0.75), "wrap_time(48.75) should wrap to 0.75")
	_check(CYCLE.format_clock(23.999) == "00:00", "format_clock wraps 23:59:56 to 00:00")
	_check(CYCLE.format_clock(7.5) == "07:30", "format_clock(7.5) == 07:30")
	_check(CYCLE.format_clock(18.75) == "18:45", "format_clock(18.75) == 18:45")
	# Check continuity across midnight.
	var late: Dictionary = CYCLE.sample_state(23.95)
	var early: Dictionary = CYCLE.sample_state(0.05)
	_check(_approx(late.sun_energy, early.sun_energy, 0.03), "Midnight wrap sun_energy continuity")
	_check(_approx(late.fog_density, early.fog_density, 0.0002), "Midnight wrap fog continuity")
	_check(_approx(late.darkness, early.darkness, 0.01), "Midnight wrap darkness continuity")


func _test_phases_and_darkness() -> void:
	_check(CYCLE.phase_name(7.5) == "morning", "07:30 is morning")
	_check(CYCLE.phase_name(13.5) == "afternoon", "13:30 is afternoon")
	_check(CYCLE.phase_name(18.75) == "sunset", "18:45 is sunset")
	_check(CYCLE.phase_name(22.5) == "night", "22:30 is night")
	_check(CYCLE.phase_name(2.0) == "night", "02:00 is night")
	_check(_approx(CYCLE.darkness_factor(13.5), 0.0), "Noon darkness is 0.0")
	_check(_approx(CYCLE.darkness_factor(22.5), 1.0), "Night darkness is 1.0")
	_check(_approx(CYCLE.darkness_factor(0.0), 1.0), "Midnight darkness is 1.0")
	# Dusk ramp monotonic increasing 17.5 -> 20.0
	var prev := 0.0
	for i in range(11):
		var h := 17.5 + float(i) * 0.25
		var d := CYCLE.darkness_factor(h)
		_check(d >= prev - 0.0001, "Dusk darkness monotonic at %.2f" % h)
		prev = d
	# Dawn ramp monotonic decreasing 5.25 -> 7.5
	prev = 1.0
	for i in range(10):
		var h := 5.25 + float(i) * 0.25
		var d := CYCLE.darkness_factor(h)
		_check(d <= prev + 0.0001, "Dawn darkness monotonic at %.2f" % h)
		prev = d


func _test_smooth_transitions() -> void:
	var prev_e := -1.0
	var max_jump := 0.0
	for step in range(96):
		var h := float(step) * 0.25
		var st: Dictionary = CYCLE.sample_state(h)
		if prev_e >= 0.0:
			max_jump = maxf(max_jump, absf(st.sun_energy - prev_e))
		prev_e = st.sun_energy
		_check(st.fog_density > 0.0005 and st.fog_density < 0.01, "Fog density in sensible band at %.2f" % h)
		_check(st.ambient_energy > 0.1 and st.ambient_energy < 1.2, "Ambient energy in sensible band at %.2f" % h)
	_check(max_jump < 0.16, "Quarter-hour sun_energy transition stays smooth (max_jump=%.3f)" % max_jump)
	var sunset: Dictionary = CYCLE.sample_state(18.75)
	var night: Dictionary = CYCLE.sample_state(22.5)
	var day: Dictionary = CYCLE.sample_state(13.5)
	_check(sunset.sun_color.r > sunset.sun_color.b + 0.2, "Sunset sun is warm")
	_check(night.sun_energy < day.sun_energy * 0.72, "Night directional light dimmer than day")
	_check(night.star_strength > 0.5 and day.star_strength == 0.0, "Stars visible only at night")


func _test_default_baseline_preserved() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://art_style/richmond_day.gdshader")
	sky.sky_material = sky_mat
	env.sky = sky
	env.tonemap_exposure = CYCLE.BASELINE_EXPOSURE
	env.ambient_light_color = CYCLE.BASELINE_AMBIENT_COLOR
	env.ambient_light_energy = CYCLE.BASELINE_AMBIENT_ENERGY
	env.fog_light_color = CYCLE.BASELINE_FOG_COLOR
	env.fog_density = CYCLE.BASELINE_FOG_DENSITY
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = CYCLE.BASELINE_SUN_ROT
	sun.light_color = CYCLE.BASELINE_SUN_COLOR
	sun.light_energy = CYCLE.BASELINE_SUN_ENERGY
	host.add_child(sun)
	var cycle := CYCLE.new()
	host.add_child(cycle)
	cycle.setup(host, env, sun, null, null)
	_check(not cycle.enabled, "Day-night cycle defaults to disabled (baseline preserved)")
	_check(sun.rotation_degrees.is_equal_approx(CYCLE.BASELINE_SUN_ROT), "Baseline sun rotation preserved")
	_check(sun.light_color.is_equal_approx(CYCLE.BASELINE_SUN_COLOR), "Baseline sun color preserved")
	_check(_approx(env.fog_density, CYCLE.BASELINE_FOG_DENSITY, 0.00001), "Baseline fog density preserved")
	_check(_approx(env.ambient_light_energy, CYCLE.BASELINE_AMBIENT_ENERGY, 0.001), "Baseline ambient preserved")
	# Enable -> night -> reset to baseline restores exact values.
	cycle.set_preset("night")
	_check(cycle.enabled, "Setting night preset enables cycle")
	_check(sun.light_energy < 0.65, "Night reduces directional light energy")
	cycle.reset_to_baseline()
	_check(not cycle.enabled, "reset_to_baseline disables cycle")
	_check(sun.rotation_degrees.is_equal_approx(CYCLE.BASELINE_SUN_ROT), "reset_to_baseline restores sun rotation")
	_check(_approx(env.fog_density, CYCLE.BASELINE_FOG_DENSITY, 0.00001), "reset_to_baseline restores fog density")
	host.queue_free()


func _test_save_load_roundtrip() -> void:
	var cycle := CYCLE.new()
	var tmp_path := "user://test_day_night_settings.cfg"
	cycle.set_time(18.75, true)
	cycle.paused = false
	cycle.speed_multiplier = 6.0
	cycle.day_length_seconds = 300.0
	var err := cycle.save_settings(tmp_path)
	_check(err == OK, "save_settings returns OK")

	var loaded := CYCLE.new()
	_check(loaded.load_settings(tmp_path), "load_settings returns true")
	_check(loaded.enabled == true, "Loaded enabled state matches")
	_check(loaded.paused == false, "Loaded paused state matches")
	_check(_approx(loaded.time_of_day, 18.75), "Loaded time_of_day matches")
	_check(_approx(loaded.speed_multiplier, 6.0), "Loaded speed_multiplier matches")
	_check(_approx(loaded.day_length_seconds, 300.0), "Loaded day_length_seconds matches")

	# Verify cross-launch persistence: setup() auto-loads settings when the file exists.
	var relaunched := CYCLE.new()
	relaunched.settings_path = tmp_path
	root.add_child(relaunched)
	var env2 := Environment.new()
	var sun2 := DirectionalLight3D.new()
	root.add_child(sun2)
	relaunched.setup(relaunched, env2, sun2, null, null)
	_check(relaunched.enabled == true, "setup() auto-loads saved enabled state across launch")
	_check(_approx(relaunched.time_of_day, 18.75), "setup() auto-loads saved time_of_day across launch")
	_check(_approx(relaunched.speed_multiplier, 6.0), "setup() auto-loads saved speed_multiplier across launch")
	relaunched.free()
	sun2.free()

	# Reject malformed state payloads safely.
	_check(not loaded.load_state({"version": 999}), "Rejects wrong version")
	_check(not loaded.load_state({"version": CYCLE.VERSION, "time_of_day": "bad"}), "Rejects bad types")
	_check(not loaded.load_state("not_a_dict"), "Rejects non-dictionary")
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

	# Verify fresh launch with no settings file preserves daytime default.
	var fresh := CYCLE.new()
	fresh.settings_path = tmp_path
	root.add_child(fresh)
	var env3 := Environment.new()
	var sun3 := DirectionalLight3D.new()
	root.add_child(sun3)
	fresh.setup(fresh, env3, sun3, null, null)
	_check(not fresh.enabled, "Fresh launch with no settings file keeps daytime default")
	_check(_approx(fresh.time_of_day, 13.5), "Fresh launch keeps 13:30 baseline hour")
	fresh.free()
	sun3.free()

	cycle.free()
	loaded.free()


func _test_streamed_light_cleanup() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var cycle := CYCLE.new()
	host.add_child(cycle)
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	host.add_child(sun)
	cycle.setup(host, env, sun, null, null)
	cycle.set_preset("night")

	# Attach two mock streamed cells with 5 MeshInstance3D lamps each plus a MultiMesh of 6 globes (16 total > MAX_ACTIVE_LAMP_LIGHTS=12).
	var cells: Array[Node3D] = []
	for c in range(2):
		var cell := Node3D.new()
		cell.name = "MockCell_%d" % c
		host.add_child(cell)
		for i in range(5):
			var lamp := MeshInstance3D.new()
			lamp.name = "lamp_globe_%d_%d" % [c, i]
			lamp.mesh = BoxMesh.new()
			var mat := StandardMaterial3D.new()
			mat.emission = Color("ffdca0")
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0
			lamp.material_override = mat
			lamp.position = Vector3(float(i * 4), 4.0, float(c * 6))
			cell.add_child(lamp)
		if c == 0:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = BoxMesh.new()
			mm.instance_count = 6
			for i in range(6):
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(i * 8), 5.6, 12.0)))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MM_lamp_globe"
			mmi.multimesh = mm
			var mm_mat := StandardMaterial3D.new()
			mm_mat.emission = Color("ffdda0")
			mm_mat.emission_enabled = true
			mm_mat.emission_energy_multiplier = 1.9
			mmi.material_override = mm_mat
			cell.add_child(mmi)
		cycle.register_cell("mock://cell_%d.scn" % c, cell)
		cells.append(cell)

	cycle._update_lamp_pool(true, true)
	_check(cycle.tracked_cell_count() == 2, "Tracks 2 streamed cells")
	_check(cycle.tracked_lamp_count() == 16, "Tracks 16 lamp fixtures (10 mesh + 6 multimesh)")
	_check(cycle.active_pool_light_count() <= CYCLE.MAX_ACTIVE_LAMP_LIGHTS, "Active pool lights capped at budget")
	_check(cycle.active_pool_light_count() == CYCLE.MAX_ACTIVE_LAMP_LIGHTS, "Pool activates up to budget at night")

	# Verify hysteresis keeps bound slots stable under small motion and smooth fades transition cleanly.
	var initial_keys: Array[String] = cycle.pool_lamp_keys()
	_check(initial_keys.size() == CYCLE.MAX_ACTIVE_LAMP_LIGHTS, "12 unique slot keys bound")
	cycle._update_lamp_pool(true, false)
	var after_keys: Array[String] = cycle.pool_lamp_keys()
	_check(after_keys == initial_keys, "Slot identities remain stable without boundary flicker")

	# Free both cells and verify complete cleanup via tree_exiting signal.
	for cell in cells:
		cell.queue_free()
	await process_frame
	await process_frame
	cycle.cleanup_stale_cells()
	_check(cycle.tracked_cell_count() == 0, "All streamed cells cleaned up after queue_free")
	_check(cycle.tracked_lamp_count() == 0, "All streamed lamp entries cleaned up")
	_check(cycle.active_pool_light_count() == 0, "All pooled OmniLight3D lights deactivated on cleanup")
	host.queue_free()


func _test_gladys_headlights() -> void:
	var truck := GLADYS.new()
	root.add_child(truck)
	truck.set_headlight_intensity(0.0)
	_check(not truck.headlight_lens.emission_enabled, "Headlight lens off in daylight")
	_check(truck.headlight_beam != null and not truck.headlight_beam.visible, "Headlight beam hidden in daylight")
	_check(truck.headlight_beam != null and not truck.headlight_beam.shadow_enabled, "Headlight beam is shadow-free")
	truck.set_headlight_intensity(1.0)
	_check(truck.headlight_lens.emission_enabled, "Headlight lens glows at night")
	_check(truck.headlight_beam.visible and truck.headlight_beam.light_energy > 2.0, "Headlight beam active at night")
	truck.set_headlight_intensity(0.0)
	_check(not truck.headlight_beam.visible, "Headlight beam turns off returning to day")
	truck.free()
