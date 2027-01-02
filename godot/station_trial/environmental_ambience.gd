extends Node3D
## Geographically dynamic procedural environmental ambience for The Pilot.
## All sounds are synthesized deterministically at startup (original procedural
## audio, zero external/paid assets) and routed through the Ambience audio bus.
##
## Provenance:
##   Original procedural synthesis in GDScript (seed 1804+): filtered noise,
##   soft harmonic sweeps, and amplitude-modulated chirps. No samples, music,
##   or external copyrighted audio files are used.

const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const HitchProbe := preload("res://tools/hitch_probe.gd")
const RATE := 16000
const MAX_DELTA := 0.1

# Coordinates derived directly from dev_teleport.gd and james_open_world.gd.
const CHURCH_HILL_ANCHORS: Array[Vector3] = [
	Vector3(-82.71, 40.21, -471.76),    # Jefferson Park
	Vector3(294.0, 42.0, 391.0),        # Libby Hill
	Vector3(862.0, 51.0, -623.65),      # North 26th St
	Vector3(1292.94, 50.0, -838.31),    # North 28th St
]
const DOWNTOWN_ANCHORS: Array[Vector3] = [
	Vector3(-1054.0, 52.0, -1058.0),    # Downtown / Broad
	Vector3(-630.0, 30.0, -708.0),      # Broad St / I-95
]
const SHOCKOE_ANCHORS: Array[Vector3] = [
	Vector3(-615.9, 0.0, -230.6),       # Shockoe Bottom
]
# Rail viaduct corridor derived directly from james_open_world.gd _rail_span() calls.
const RAIL_ANCHORS: Array[Vector3] = [
	Vector3(-1107.0, 14.5, -142.0),     # span 1 north
	Vector3(-1256.0, 14.5, 14.0),       # span 1 mid
	Vector3(-1405.0, 14.5, 170.0),      # span 1 south
	Vector3(-879.0, 13.8, -86.0),       # span 2 north (near Shockoe Bottom)
	Vector3(-887.0, 13.8, 163.0),       # span 2 mid
	Vector3(-895.0, 13.8, 412.0),       # span 2 south
]
const RIVER_ANCHORS: Array[Vector3] = [
	Vector3(-1000.0, 9.0, -35.0),       # James River / Ramp
	Vector3(-1013.0, 9.2, 204.0),       # Mayo Island
	Vector3(-3117.34, 17.79, 253.17),   # Belle Isle / Trail & Quarry Spring
	Vector3(-2865.0, 11.4, 405.0),      # Dry Rocks
	Vector3(-2803.5, 15.1, 378.25),     # South Footbridge
]

enum Layer { BREEZE, URBAN, TRAFFIC, RIVER, NIGHT_BED, BIRD_CHIRP, RAIL_PASS, NIGHT_CHIRP }

var settings: AUDIO_SETTINGS
var muted := false
var paused := false
var night_factor := 0.0
var target_night_factor := 0.0
var listener_position := Vector3.ZERO
var active_weights := {
	"church_hill": 0.0,
	"downtown": 0.0,
	"shockoe": 0.0,
	"rail": 0.0,
	"river": 0.0,
	"night": 0.0,
}

# Continuous loop players (fixed pool — zero dynamic spawning).
var breeze_player: AudioStreamPlayer
var urban_player: AudioStreamPlayer
var traffic_player: AudioStreamPlayer
var night_bed_player: AudioStreamPlayer
var river_player: AudioStreamPlayer3D

# Non-repetitive spatial one-shot players (fixed pool).
var bird_player: AudioStreamPlayer3D
var rail_player: AudioStreamPlayer3D
var night_chirp_player: AudioStreamPlayer3D

var _built := false
var _rng := RandomNumberGenerator.new()
var _elapsed := 0.0
var _bird_cooldown := 2.4
var _rail_cooldown := 8.5
var _night_chirp_cooldown := 3.2
var _driver_ref: Node = null


func _ready() -> void:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	AUDIO_SETTINGS.ensure_buses()
	_rng.seed = 20261231
	if not _built:
		_built = true
		breeze_player = _make_2d(Layer.BREEZE)
		urban_player = _make_2d(Layer.URBAN)
		traffic_player = _make_2d(Layer.TRAFFIC)
		night_bed_player = _make_2d(Layer.NIGHT_BED)
		river_player = _make_3d(Layer.RIVER, 180.0, 750.0)
		bird_player = _make_3d(Layer.BIRD_CHIRP, 28.0, 220.0)
		rail_player = _make_3d(Layer.RAIL_PASS, 120.0, 620.0)
		night_chirp_player = _make_3d(Layer.NIGHT_CHIRP, 24.0, 180.0)
	if settings != null:
		_sync_from_settings()
	if HitchProbe.enabled:
		HitchProbe.note("audio.ambience_ready", Time.get_ticks_usec() - _probe_t)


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


func bind_driver(driver: Node) -> void:
	_driver_ref = driver


func _sync_from_settings() -> void:
	if settings == null:
		return
	var next_muted := settings.muted
	if next_muted != muted:
		muted = next_muted
		if muted:
			stop_all()


func set_night_factor(value: float, instant := false) -> void:
	target_night_factor = clampf(value, 0.0, 1.0)
	if instant:
		night_factor = target_night_factor


func get_night_factor() -> float:
	return night_factor


func set_listener_position(pos: Vector3) -> void:
	listener_position = pos


func pause_audio() -> void:
	paused = true
	stop_all()


func resume_audio() -> void:
	paused = false


func stop_all() -> void:
	for player in _all_players():
		if is_instance_valid(player):
			player.stop()
			player.volume_linear = 0.0


func player_count() -> int:
	return _all_players().size()


func _all_players() -> Array:
	var result := []
	for p in [breeze_player, urban_player, traffic_player, night_bed_player,
			river_player, bird_player, rail_player, night_chirp_player]:
		if is_instance_valid(p):
			result.append(p)
	return result


func _make_2d(layer: Layer) -> AudioStreamPlayer:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	var p := AudioStreamPlayer.new()
	p.bus = AUDIO_SETTINGS.BUS_AMBIENCE
	p.stream = _synthesize(layer)
	if HitchProbe.enabled:
		HitchProbe.note("audio.ambience_layer_" + str(Layer.keys()[int(layer)]).to_lower(), Time.get_ticks_usec() - _probe_t)
	p.volume_linear = 0.0
	add_child(p)
	return p


func _make_3d(layer: Layer, unit_size: float, max_distance: float) -> AudioStreamPlayer3D:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	var p := AudioStreamPlayer3D.new()
	p.bus = AUDIO_SETTINGS.BUS_AMBIENCE
	p.stream = _synthesize(layer)
	if HitchProbe.enabled:
		HitchProbe.note("audio.ambience_layer_" + str(Layer.keys()[int(layer)]).to_lower(), Time.get_ticks_usec() - _probe_t)
	p.volume_linear = 0.0
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(p)
	return p


static func _nearest_dist(pos: Vector3, anchors: Array[Vector3]) -> float:
	var best := INF
	var flat_pos := Vector2(pos.x, pos.z)
	for anchor: Vector3 in anchors:
		var d := flat_pos.distance_to(Vector2(anchor.x, anchor.z))
		if d < best:
			best = d
	return best


static func _nearest_point(pos: Vector3, anchors: Array[Vector3]) -> Vector3:
	var best := anchors[0]
	var best_d := INF
	var flat_pos := Vector2(pos.x, pos.z)
	for anchor: Vector3 in anchors:
		var d := flat_pos.distance_to(Vector2(anchor.x, anchor.z))
		if d < best_d:
			best_d = d
			best = anchor
	return best


static func _falloff(distance: float, inner: float, outer: float) -> float:
	if distance <= inner:
		return 1.0
	if distance >= outer:
		return 0.0
	var t := (distance - inner) / maxf(outer - inner, 0.001)
	# Smoothstep for click-free, natural crossfades across districts.
	return 1.0 - (t * t * (3.0 - 2.0 * t))


static func compute_zone_weights(pos: Vector3, night: float = 0.0) -> Dictionary:
	var ch := _falloff(_nearest_dist(pos, CHURCH_HILL_ANCHORS), 120.0, 620.0)
	var dt := _falloff(_nearest_dist(pos, DOWNTOWN_ANCHORS), 120.0, 620.0)
	var sb := _falloff(_nearest_dist(pos, SHOCKOE_ANCHORS), 160.0, 640.0)
	var rail := _falloff(_nearest_dist(pos, RAIL_ANCHORS), 140.0, 560.0)
	var rv := _falloff(_nearest_dist(pos, RIVER_ANCHORS), 190.0, 680.0)
	# West of Mayo / Belle Isle corridor boosts river ambience naturally.
	if pos.x < -2100.0:
		rv = maxf(rv, _falloff(absf(pos.z - 280.0), 220.0, 780.0))
	return {
		"church_hill": ch,
		"downtown": dt,
		"shockoe": sb,
		"rail": rail,
		"river": rv,
		"night": clampf(night, 0.0, 1.0),
	}


func _poll_driver_state() -> void:
	if not is_instance_valid(_driver_ref):
		return
	if _driver_ref.get("on_foot") and _driver_ref.get("walker") != null:
		listener_position = _driver_ref.walker.global_position
	elif _driver_ref.get("body") != null:
		listener_position = _driver_ref.body.global_position
	# Sync directly with DayNightCycle when attached to driver.
	var dn = _driver_ref.get("day_night")
	if dn != null and is_instance_valid(dn):
		var dn_enabled: bool = bool(dn.get("enabled"))
		var dn_hour = dn.get("time_of_day")
		if dn_enabled and (dn_hour is float or dn_hour is int) and dn.has_method("darkness_factor"):
			target_night_factor = clampf(float(dn.darkness_factor(float(dn_hour))), 0.0, 1.0)
			return
		target_night_factor = 0.0
		return
	# Auto-hook optional night_factor property if present on driver or parent.
	for candidate in [_driver_ref, _driver_ref.get_parent()]:
		if candidate == null:
			continue
		var nf = candidate.get("night_factor")
		if nf is float or nf is int:
			target_night_factor = clampf(float(nf), 0.0, 1.0)
			return


func _process(delta: float) -> void:
	var dt := minf(delta, MAX_DELTA)
	if paused or muted:
		return
	_poll_driver_state()
	step_ambience(dt)


func step_ambience(delta: float) -> void:
	var dt := minf(maxf(delta, 0.0), MAX_DELTA)
	if paused or muted or not _built:
		return
	_elapsed += dt
	night_factor = lerpf(night_factor, target_night_factor, 1.0 - exp(-1.5 * dt))
	var w := compute_zone_weights(listener_position, night_factor)
	active_weights = w
	var ch: float = w["church_hill"]
	var dt_urban: float = w["downtown"]
	var sb: float = w["shockoe"]
	var rail: float = w["rail"]
	var rv: float = w["river"]
	var n: float = w["night"]

	var urban_sum := clampf(dt_urban + 0.72 * sb, 0.0, 1.0)
	var traffic_base := clampf(0.85 * dt_urban + 0.55 * sb + 0.24 * ch, 0.0, 1.0)
	var quiet_night := lerpf(1.0, 0.36, n)

	var breeze_target := clampf(0.11 * ch + 0.14 * rv + 0.03 * (1.0 - urban_sum), 0.0, 0.22) * lerpf(1.0, 0.78, n)
	var urban_target := 0.16 * urban_sum * quiet_night
	var traffic_target := 0.13 * traffic_base * quiet_night
	var river_target := 0.24 * rv * lerpf(1.0, 0.88, n)
	var night_bed_target := 0.11 * n * clampf(0.45 + 0.55 * maxf(ch, rv), 0.0, 1.0)

	# Subtle pitch drift prevents mechanical repetition across long sessions.
	breeze_player.pitch_scale = 0.96 + 0.05 * sin(_elapsed * 0.17)
	urban_player.pitch_scale = 0.97 + 0.03 * sin(_elapsed * 0.11 + 1.2)
	traffic_player.pitch_scale = 0.95 + 0.06 * sin(_elapsed * 0.13 + 2.4)
	river_player.pitch_scale = 0.97 + 0.04 * sin(_elapsed * 0.19 + 0.7)

	# Move the single river emitter smoothly to the nearest water anchor.
	var river_anchor := _nearest_point(listener_position, RIVER_ANCHORS)
	river_player.global_position = river_player.global_position.lerp(river_anchor, 1.0 - exp(-2.2 * dt))

	_mix(breeze_player, breeze_target, dt, 1.4)
	_mix(urban_player, urban_target, dt, 1.4)
	_mix(traffic_player, traffic_target, dt, 1.4)
	_mix(river_player, river_target, dt, 1.5)
	_mix(night_bed_player, night_bed_target, dt, 1.2)

	_update_one_shots(dt, ch, rv, rail, n)


func _update_one_shots(dt: float, ch: float, rv: float, rail: float, n: float) -> void:
	# Daytime birds (Church Hill, Belle Isle & James River)
	var bird_weight := clampf(maxf(ch, rv * 1.1), 0.0, 1.0) * (1.0 - n)
	_bird_cooldown -= dt
	if bird_weight > 0.15 and _bird_cooldown <= 0.0 and not bird_player.playing:
		var angle := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(12.0, 34.0)
		bird_player.global_position = listener_position + Vector3(cos(angle) * dist, _rng.randf_range(4.0, 11.0), sin(angle) * dist)
		bird_player.pitch_scale = _rng.randf_range(0.84, 1.26)
		bird_player.volume_linear = clampf(0.16 * bird_weight * _rng.randf_range(0.75, 1.1), 0.0, 0.22)
		bird_player.play()
		_bird_cooldown = _rng.randf_range(3.2, 8.5) / maxf(bird_weight, 0.35)

	# Shockoe Bottom / riverfront railway pass-by rumble
	_rail_cooldown -= dt
	if rail > 0.18 and _rail_cooldown <= 0.0 and not rail_player.playing:
		var anchor := _nearest_point(listener_position, RAIL_ANCHORS)
		rail_player.global_position = anchor
		rail_player.pitch_scale = _rng.randf_range(0.88, 1.12)
		rail_player.volume_linear = clampf(0.24 * rail * lerpf(1.0, 0.55, n), 0.0, 0.26)
		rail_player.play()
		_rail_cooldown = _rng.randf_range(10.0, 22.0)

	# Subtle nocturnal wildlife chirps
	_night_chirp_cooldown -= dt
	if n > 0.25 and _night_chirp_cooldown <= 0.0 and not night_chirp_player.playing:
		var angle := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(8.0, 26.0)
		night_chirp_player.global_position = listener_position + Vector3(cos(angle) * dist, _rng.randf_range(0.5, 3.0), sin(angle) * dist)
		night_chirp_player.pitch_scale = _rng.randf_range(0.92, 1.14)
		night_chirp_player.volume_linear = clampf(0.10 * n * clampf(0.5 + 0.5 * maxf(ch, rv), 0.0, 1.0), 0.0, 0.14)
		night_chirp_player.play()
		_night_chirp_cooldown = _rng.randf_range(2.8, 7.2)


func _mix(player: Node, target: float, delta: float, rate: float) -> void:
	if not player.playing and target <= 0.0005:
		return
	if not player.playing:
		player.volume_linear = 0.0
		player.play()
	player.volume_linear = lerpf(player.volume_linear, target, 1.0 - exp(-rate * delta))
	if target <= 0.0005 and player.volume_linear < 0.001:
		player.stop()
		player.volume_linear = 0.0


func _synthesize(layer: Layer) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1804 + int(layer) * 37
	# Distinct non-harmonic lengths prevent synchronized looping artifacts.
	var duration := 3.17
	var looping := true
	match layer:
		Layer.BREEZE:
			duration = 3.73
		Layer.URBAN:
			duration = 3.17
		Layer.TRAFFIC:
			duration = 2.71
		Layer.RIVER:
			duration = 2.41
		Layer.NIGHT_BED:
			duration = 2.93
		Layer.BIRD_CHIRP:
			duration = 0.65
			looping = false
		Layer.RAIL_PASS:
			duration = 2.80
			looping = false
		Layer.NIGHT_CHIRP:
			duration = 0.45
			looping = false

	var count := int(RATE * duration)
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	var lp := 0.0
	var bp := 0.0
	for i in count:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += 0.04 * (noise - lp)
		bp += 0.22 * (noise - bp)
		var v := 0.0
		match layer:
			Layer.BREEZE:
				var gust := 0.62 + 0.38 * sin(TAU * t / duration)
				v = (1.15 * lp + 0.25 * (bp - lp)) * gust
			Layer.URBAN:
				v = 0.95 * lp + 0.14 * sin(TAU * 60.0 * t) * 0.25 + 0.12 * bp
			Layer.TRAFFIC:
				var swell := 0.72 + 0.28 * sin(TAU * t / duration + 0.8)
				v = (1.3 * lp + 0.18 * (bp - lp)) * swell
			Layer.RIVER:
				var ripple := 0.75 + 0.25 * sin(TAU * 2.0 * t / duration)
				v = (0.7 * bp + 0.55 * lp + 0.22 * (noise - bp)) * ripple
			Layer.NIGHT_BED:
				var pulse := pow(maxf(0.0, sin(TAU * 7.5 * t)), 3.0)
				v = 0.22 * pulse * sin(TAU * 4120.0 * t) + 0.15 * lp
			Layer.BIRD_CHIRP:
				var env := sin(PI * clampf(t / duration, 0.0, 1.0))
				var chirp := maxf(0.0, sin(TAU * 3.1 * t))
				var freq := 2150.0 + 780.0 * sin(TAU * 6.0 * t)
				v = 0.42 * env * chirp * sin(TAU * freq * t)
			Layer.RAIL_PASS:
				var env := sin(PI * clampf(t / duration, 0.0, 1.0))
				var clack := 0.65 + 0.35 * pow(maxf(0.0, sin(TAU * 3.2 * t)), 8.0)
				v = env * clack * (1.25 * lp + 0.32 * sin(TAU * 48.0 * t) + 0.18 * (bp - lp))
			Layer.NIGHT_CHIRP:
				var env := sin(PI * clampf(t / duration, 0.0, 1.0))
				var gate := maxf(0.0, sin(TAU * 18.0 * t))
				v = 0.38 * env * gate * sin(TAU * 3880.0 * t)
		# Soft seam fade for click-free loops and one-shots.
		var seam := minf(1.0, minf(i, count - 1 - i) / 96.0)
		pcm.encode_s16(i * 2, roundi(clampf(v * seam, -1.0, 1.0) * 32767.0))

	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = pcm
	if looping:
		sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sound.loop_end = count
	return sound
