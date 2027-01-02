extends Node
## Local mono effects. Bake once at scene load and let Godot mix at device rate.
const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const HitchProbe := preload("res://tools/hitch_probe.gd")
const RATE := 16000
enum Cue { MOTOR, ROAD, SKID, STEP, HIT }

var motor: AudioStreamPlayer
var road: AudioStreamPlayer
var skid: AudioStreamPlayer
var step: AudioStreamPlayer
var hit: AudioStreamPlayer
var settings: AUDIO_SETTINGS
var muted := false
var stride := 0.0
var left := false
var hit_delay := 0.0
var driving := false
var rolling := 0.0
var sliding := 0.0
var revs := 1.0
var _voices_ready := false


func _ready() -> void:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	AUDIO_SETTINGS.ensure_buses()
	if not _voices_ready:
		_voices_ready = true
		motor = _voice(Cue.MOTOR, AUDIO_SETTINGS.BUS_VEHICLE)
		road = _voice(Cue.ROAD, AUDIO_SETTINGS.BUS_VEHICLE)
		skid = _voice(Cue.SKID, AUDIO_SETTINGS.BUS_VEHICLE)
		step = _voice(Cue.STEP, AUDIO_SETTINGS.BUS_SFX)
		hit = _voice(Cue.HIT, AUDIO_SETTINGS.BUS_SFX)
	if settings != null:
		_sync_from_settings()
	if HitchProbe.enabled:
		HitchProbe.note("audio.movement_ready", Time.get_ticks_usec() - _probe_t)


func _exit_tree() -> void:
	stop_all()
	if settings != null and settings.changed.is_connected(_sync_from_settings):
		settings.changed.disconnect(_sync_from_settings)


func bind_settings(target_settings: AUDIO_SETTINGS) -> void:
	if settings != null and settings.changed.is_connected(_sync_from_settings):
		settings.changed.disconnect(_sync_from_settings)
	settings = target_settings
	if settings != null:
		AUDIO_SETTINGS.ensure_buses()
		if not settings.changed.is_connected(_sync_from_settings):
			settings.changed.connect(_sync_from_settings)
		_sync_from_settings()


func _sync_from_settings() -> void:
	if settings == null:
		return
	var next_muted := settings.muted
	if next_muted != muted:
		muted = next_muted
		if muted:
			stop_all()


func _voice(cue: Cue, bus_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name
	player.stream = _sample(cue)
	add_child(player)
	return player


func _sample(cue: Cue) -> AudioStreamWAV:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 804 + cue
	var count := RATE
	if cue == Cue.STEP:
		count = 2400
	elif cue == Cue.HIT:
		count = 5600
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	var low := 0.0
	var mid := 0.0
	for i in count:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low += 0.045 * (noise - low)
		mid += 0.38 * (noise - mid)
		var value := 0.0
		match cue:
			Cue.MOTOR:
				# Whole cycles at the seam, with uneven firing and exhaust rumble.
				var phase := TAU * 36.0 * t + 0.19 * sin(TAU * 5.0 * t)
				value = 0.34 * sin(phase) + 0.22 * sin(phase * 2.0) + 0.13 * sin(phase * 3.0 + 0.6)
				value *= 0.85 + 0.15 * sin(phase * 0.5)
			Cue.ROAD:
				value = 1.4 * low + 0.22 * mid
			Cue.SKID:
				value = 0.46 * (noise - mid) + 0.18 * sin(TAU * 713.0 * t + 2.0 * sin(TAU * 17.0 * t) + mid)
			Cue.STEP:
				var toe := maxf(t - 0.046, 0.0)
				value = (0.44 * sin(TAU * 112.0 * t) + 0.44 * mid) * exp(-49.0 * t)
				value += 0.23 * noise * toe * 125.0 * exp(-50.0 * toe)
			Cue.HIT:
				value = 0.48 * sin(TAU * (104.0 - 120.0 * t) * t) * exp(-18.0 * t)
				value += 0.48 * noise * exp(-42.0 * t) + low * exp(-10.0 * t)
		if cue != Cue.MOTOR:
			value *= minf(1.0, minf(i, count - 1 - i) / 32.0)
		pcm.encode_s16(i * 2, roundi(clampf(value, -1.0, 1.0) * 32767.0))
	if HitchProbe.enabled:
		var cue_name: String = str(Cue.keys()[int(cue)]).to_lower()
		HitchProbe.note("audio.movement_synth_" + cue_name, Time.get_ticks_usec() - _probe_t)
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = pcm
	if cue <= Cue.SKID:
		sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sound.loop_end = count
	return sound


func stop_all() -> void:
	driving = false
	rolling = 0.0
	sliding = 0.0
	stride = 0.0
	for voice: AudioStreamPlayer in [motor, road, skid, step, hit]:
		if is_instance_valid(voice):
			voice.stop()
			voice.volume_linear = 0.0


func pause_audio() -> void:
	stop_all()


func toggle() -> void:
	if settings != null:
		settings.toggle_mute(true)
		_sync_from_settings()
		return
	muted = not muted
	if muted:
		stop_all()


# Only active movement ticks refresh these targets. Early returns (map, dialogue,
# reset, kayak, disabled truck) automatically fade out the previous driving mix.
func _clear_targets(delta: float) -> void:
	driving = false
	rolling = 0.0
	sliding = 0.0
	hit_delay = maxf(0.0, hit_delay - delta)


func drive(speed: float, throttle: float, drift: bool, grounded: bool) -> void:
	stride = 0.0
	driving = true
	var pace := absf(speed)
	var gear := 1.0 if pace < 7.0 else (1.42 if pace < 15.0 else 1.9)
	revs = 1.0 + minf(1.9, 0.135 * pace / gear) + 0.19 * throttle
	if grounded:
		rolling = clampf(pace / 26.8, 0.0, 1.0)
		sliding = clampf((pace - 4.0) / 8.0, 0.0, 1.0) if drift else 0.0


func _physics_process(delta: float) -> void:
	if muted:
		_clear_targets(delta)
		return
	motor.pitch_scale = lerpf(motor.pitch_scale, revs, 1.0 - exp(-9.0 * delta))
	road.pitch_scale = 0.8 + 0.5 * rolling
	_mix(motor, 0.14 + 0.045 * (revs - 1.0) if driving else 0.0, delta)
	_mix(road, 0.44 * rolling, delta)
	_mix(skid, 0.34 * sliding, delta)
	_clear_targets(delta)


func _mix(player: AudioStreamPlayer, target: float, delta: float) -> void:
	if not player.playing and target == 0.0:
		return
	if not player.playing:
		player.volume_linear = 0.0
		player.play()
	player.volume_linear = lerpf(player.volume_linear, target, 1.0 - exp(-18.0 * delta))
	if target == 0.0 and player.volume_linear < 0.001:
		player.stop()


func walk(distance: float, delta: float, planted: bool, footfall: int = -1) -> void:
	var pace := distance / delta
	if muted or not planted or pace < 0.18 or pace > 10.0:
		stride = 0.0
		return
	if footfall >= 0:
		stride = float(footfall)
	else:
		stride += distance / (0.72 + 0.15 * pace)
	if stride >= 1.0:
		stride -= 1.0
		left = not left
		step.pitch_scale = 0.95 if left else 1.04
		step.volume_linear = 0.26 + 0.035 * pace
		step.play()


func impact(normal_speed: float) -> void:
	if muted or hit_delay > 0.0 or normal_speed < 1.8:
		return
	hit_delay = 0.25
	hit.volume_linear = clampf(normal_speed / 24.0, 0.16, 0.65)
	hit.play()
