extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func ticks(count: int) -> void:
	for i in count:
		await physics_frame

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func run() -> void:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(0, capture)
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	await ticks(30)
	var fx = driver.movement_audio
	check(driver.initialized and fx.motor.playing and not fx.road.playing, "idle")
	capture.clear_buffer()
	Input.action_press("gas")
	await ticks(110)
	Input.action_release("gas")
	print("Speed ", driver.speed, " pitch ", fx.motor.pitch_scale, " road ", fx.road.volume_linear)
	check(fx.motor.pitch_scale > 1.2 and fx.road.playing, "acceleration")
	var samples := capture.get_buffer(capture.get_frames_available())
	var peak := 0.0
	for sample in samples:
		peak = maxf(peak, absf(sample.x))
	print("Mixed frames ", samples.size(), " peak ", peak)
	check(peak > 0.01 and peak < 1.0, "audible drive signal without clipping")
	driver.session_locked = true
	await ticks(30)
	check(not fx.motor.playing and not fx.road.playing, "session lock")
	driver.session_locked = false
	await driver.reset_spawn()
	await ticks(10)
	Input.action_press("vehicle_interact")
	await ticks(2)
	Input.action_release("vehicle_interact")
	await ticks(30)
	check(driver.on_foot and not fx.motor.playing, "exit")
	Input.action_press("gas")
	await ticks(40)
	Input.action_release("gas")
	check(fx.step.volume_linear < 0.6 and fx.step.volume_linear > 0.2, "walking")
	fx.walk(0.1, 0.016, false)
	check(fx.stride == 0.0, "airborne")
	fx.drive(14.0, 0.0, true, true)
	fx._physics_process(0.016)
	check(fx.skid.playing, "skid")
	fx.impact(0.5)
	check(not fx.hit.playing, "light brush")
	fx.impact(12.0)
	fx.impact(20.0)
	check(fx.hit.playing and is_equal_approx(fx.hit.volume_linear, 0.5), "impact cooldown")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F4
	key.pressed = true
	driver._unhandled_input(key)
	check(fx.muted and not fx.hit.playing and not fx.skid.playing and not fx.motor.playing, "mute")
	await ticks(12)
	capture.clear_buffer()
	await ticks(18)
	samples = capture.get_buffer(capture.get_frames_available())
	peak = 0.0
	for sample in samples:
		peak = maxf(peak, absf(sample.x))
	check(samples.size() > 0 and peak < 0.0001, "silent mix while muted")
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	driver._unhandled_input(key)
	check(not fx.muted, "unmute")
	world.queue_free()
	await process_frame
	quit(1 if failures else 0)
