extends SceneTree
## Deterministic lifecycle, spatial transition, bus-routing, and night-state
## regression suite for environmental_ambience.gd.

const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const AMBIENCE := preload("res://environmental_ambience.gd")
const TEST_CFG := "user://test_env_ambience_verify.cfg"

var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _cleanup_cfg() -> void:
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG))


func _sample_avg(stream: AudioStreamWAV, seconds_offset: float, frames: int) -> float:
	if stream == null or stream.data.is_empty():
		return 0.0
	var total_samples := stream.data.size() / 2
	var start := int(seconds_offset * stream.mix_rate) % total_samples
	var sum_sq := 0.0
	for i in frames:
		var idx := (start + i) % total_samples
		var s := float(stream.data.decode_s16(idx * 2)) / 32767.0
		sum_sq += s * s
	return sqrt(sum_sq / maxf(float(frames), 1.0))


func _write_wav(path: String, pcm: PackedByteArray, rate: int) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var data_size := pcm.size()
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(36 + data_size)
	f.store_buffer("WAVE".to_ascii_buffer())
	f.store_buffer("fmt ".to_ascii_buffer())
	f.store_32(16)
	f.store_16(1) # PCM
	f.store_16(1) # Mono
	f.store_32(rate)
	f.store_32(rate * 2)
	f.store_16(2)
	f.store_16(16)
	f.store_buffer("data".to_ascii_buffer())
	f.store_32(data_size)
	f.store_buffer(pcm)
	f.close()
	return true


func run() -> void:
	_cleanup_cfg()
	var settings := AUDIO_SETTINGS.new()
	settings.load_from_disk(TEST_CFG)
	AUDIO_SETTINGS.ensure_buses()
	var initial_buses := AudioServer.bus_count

	# 1. Fixed emitter pool, Ambience bus routing, idempotent _ready()
	var amb := AMBIENCE.new()
	amb.bind_settings(settings)
	root.add_child(amb)
	await process_frame
	check(amb.player_count() == 8, "ambience creates fixed pool of 8 players")
	check(AudioServer.bus_count == initial_buses, "no duplicate audio buses created")
	var all_on_ambience := true
	for p in amb._all_players():
		if p.bus != AUDIO_SETTINGS.BUS_AMBIENCE:
			all_on_ambience = false
	check(all_on_ambience, "all 8 environmental players route through Ambience bus")
	amb._ready()
	check(amb.player_count() == 8, "repeated _ready does not duplicate emitters")

	# 2. Geographic zone weights derived from map data
	var w_ch := AMBIENCE.compute_zone_weights(Vector3(862.0, 51.0, -623.65), 0.0)
	check(w_ch["church_hill"] > 0.95 and w_ch["river"] < 0.05 and w_ch["downtown"] < 0.05,
		"Church Hill (N 26th) strongly activates church_hill weight")
	var w_dt := AMBIENCE.compute_zone_weights(Vector3(-1054.0, 52.0, -1058.0), 0.0)
	check(w_dt["downtown"] > 0.95 and w_dt["church_hill"] < 0.05,
		"Downtown/Broad strongly activates downtown weight")
	var w_sb := AMBIENCE.compute_zone_weights(Vector3(-615.9, 0.0, -230.6), 0.0)
	check(w_sb["shockoe"] > 0.95 and w_sb["rail"] > 0.2,
		"Shockoe Bottom activates shockoe and nearby rail weights")
	var w_rail := AMBIENCE.compute_zone_weights(Vector3(-887.0, 13.8, 163.0), 0.0)
	check(w_rail["rail"] > 0.95,
		"Rail viaduct midpoint strongly activates rail weight")
	var w_bi := AMBIENCE.compute_zone_weights(Vector3(-3117.34, 17.79, 253.17), 0.0)
	check(w_bi["river"] > 0.95 and w_bi["downtown"] < 0.05,
		"Belle Isle strongly activates river weight")

	# Smooth blend check between Jefferson Park (Church Hill) and Broad St / I-95 (Downtown)
	var mid := Vector3(-82.71, 40.21, -471.76).lerp(Vector3(-630.0, 30.0, -708.0), 0.5)
	var w_mid := AMBIENCE.compute_zone_weights(mid, 0.0)
	check(w_mid["church_hill"] > 0.05 and w_mid["church_hill"] < 0.99
		and w_mid["downtown"] > 0.05 and w_mid["downtown"] < 0.99,
		"midpoint blends Church Hill and Downtown smoothly (ch=%.2f dt=%.2f)" % [w_mid["church_hill"], w_mid["downtown"]])

	# 3. Teleport transition smoothness (no sudden volume jumps)
	amb.set_listener_position(Vector3(862.0, 51.0, -623.65))
	amb.set_night_factor(0.0, true)
	for i in 120:
		amb.step_ambience(0.05)
	var breeze_ch: float = amb.breeze_player.volume_linear
	var urban_ch: float = amb.urban_player.volume_linear
	check(breeze_ch > 0.08 and urban_ch < 0.01, "Church Hill day steady mix favors breeze over urban")

	# Instant teleport to Downtown / Broad
	amb.set_listener_position(Vector3(-1054.0, 52.0, -1058.0))
	var prev_urban: float = amb.urban_player.volume_linear
	var max_jump := 0.0
	for i in 120:
		amb.step_ambience(0.05)
		max_jump = maxf(max_jump, absf(amb.urban_player.volume_linear - prev_urban))
		prev_urban = amb.urban_player.volume_linear
	var urban_dt: float = amb.urban_player.volume_linear
	check(max_jump < 0.02, "teleport Church Hill -> Downtown produces smooth bounded fade (max_jump=%.4f)" % max_jump)
	check(urban_dt > 0.12, "Downtown steady mix raises urban bed cleanly")

	# Instant teleport to Belle Isle / James River
	amb.set_listener_position(Vector3(-3117.34, 17.79, 253.17))
	var prev_river: float = amb.river_player.volume_linear
	var max_river_jump := 0.0
	for i in 120:
		amb.step_ambience(0.05)
		max_river_jump = maxf(max_river_jump, absf(amb.river_player.volume_linear - prev_river))
		prev_river = amb.river_player.volume_linear
	var river_bi: float = amb.river_player.volume_linear
	check(max_river_jump < 0.03, "teleport Downtown -> Belle Isle produces smooth bounded fade (max_jump=%.4f)" % max_river_jump)
	check(river_bi > 0.18, "Belle Isle steady mix raises flowing water emitter")

	# 4. Nighttime state quiets urban/traffic and raises nocturnal wildlife bed
	amb.set_listener_position(Vector3(-615.9, 0.0, -230.6))
	amb.set_night_factor(0.0, true)
	for i in 120:
		amb.step_ambience(0.05)
	var day_urban: float = amb.urban_player.volume_linear
	var day_night_bed: float = amb.night_bed_player.volume_linear
	amb.set_night_factor(1.0, false)
	for i in 150:
		amb.step_ambience(0.05)
	var night_urban: float = amb.urban_player.volume_linear
	var night_bed_val: float = amb.night_bed_player.volume_linear
	check(night_urban < day_urban * 0.5, "nighttime quiets Shockoe urban bed (day=%.3f night=%.3f)" % [day_urban, night_urban])
	check(night_bed_val > day_night_bed + 0.03, "nighttime raises nocturnal wildlife bed (day=%.3f night=%.3f)" % [day_night_bed, night_bed_val])

	# 5. Pause/resume, Ambience bus volume & Mute sync
	amb.pause_audio()
	check(amb.paused and not amb.urban_player.playing and not amb.river_player.playing and not amb.breeze_player.playing,
		"pause_audio stops all active ambient loops")
	amb.resume_audio()
	amb.step_ambience(0.05)
	check(not amb.paused and amb.urban_player.playing, "resume_audio allows ambient loops to fade back in")

	settings.set_channel_volume("ambience", 0.5, true)
	var amb_idx := AudioServer.get_bus_index(AUDIO_SETTINGS.BUS_AMBIENCE)
	check(is_equal_approx(AudioServer.get_bus_volume_db(amb_idx), linear_to_db(0.5)),
		"Ambience bus responds to AudioSettings volume control")
	settings.toggle_mute(true)
	check(amb.muted and not amb.urban_player.playing and not amb.river_player.playing,
		"mute sync stops all environmental ambience players")
	settings.reset_defaults(true)

	# 6. Render deterministic 12-second audio demonstration WAV across 4 environments
	#    (Church Hill Day 3s -> Downtown/Broad 3s -> Belle Isle/River 3s -> Shockoe Night 3s)
	var demo_rate := AMBIENCE.RATE
	var total_frames := demo_rate * 12
	var pcm := PackedByteArray()
	pcm.resize(total_frames * 2)
	var seg_rms: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var stops := [
		{"pos": Vector3(862.0, 51.0, -623.65), "night": 0.0},      # Church Hill Day
		{"pos": Vector3(-1054.0, 52.0, -1058.0), "night": 0.0},    # Downtown & Broad Day
		{"pos": Vector3(-3117.34, 17.79, 253.17), "night": 0.0},   # Belle Isle & James River
		{"pos": Vector3(-615.9, 0.0, -230.6), "night": 1.0},       # Shockoe Bottom Night
	]
	amb.set_listener_position(stops[0]["pos"])
	amb.set_night_factor(0.0, true)
	var dt_tick := 1.0 / 60.0
	var frames_per_tick := int(demo_rate * dt_tick)
	var s_breeze := amb.breeze_player.stream as AudioStreamWAV
	var s_urban := amb.urban_player.stream as AudioStreamWAV
	var s_traffic := amb.traffic_player.stream as AudioStreamWAV
	var s_river := amb.river_player.stream as AudioStreamWAV
	var s_night := amb.night_bed_player.stream as AudioStreamWAV
	var write_idx := 0
	var tick := 0
	while write_idx < total_frames:
		var sec := float(write_idx) / demo_rate
		var seg := clampi(int(sec / 3.0), 0, 3)
		amb.set_listener_position(stops[seg]["pos"])
		amb.set_night_factor(stops[seg]["night"], false)
		amb.step_ambience(dt_tick)
		var b_v: float = amb.breeze_player.volume_linear
		var u_v: float = amb.urban_player.volume_linear
		var t_v: float = amb.traffic_player.volume_linear
		var r_v: float = amb.river_player.volume_linear
		var n_v: float = amb.night_bed_player.volume_linear
		var count_here := mini(frames_per_tick, total_frames - write_idx)
		for k in count_here:
			var abs_i := write_idx + k
			var val := 0.0
			val += b_v * _sample_at(s_breeze, abs_i)
			val += u_v * _sample_at(s_urban, abs_i)
			val += t_v * _sample_at(s_traffic, abs_i)
			val += r_v * _sample_at(s_river, abs_i)
			val += n_v * _sample_at(s_night, abs_i)
			val = clampf(val * 2.2, -1.0, 1.0)
			seg_rms[seg] += val * val
			pcm.encode_s16(abs_i * 2, roundi(val * 32767.0))
		write_idx += count_here
		tick += 1
	var seg_frames := float(demo_rate * 3)
	for seg in 4:
		seg_rms[seg] = sqrt(seg_rms[seg] / seg_frames)
	print("DEMO RMS [CH=%.4f, DT=%.4f, BI=%.4f, SB_Night=%.4f]" % [seg_rms[0], seg_rms[1], seg_rms[2], seg_rms[3]])
	check(seg_rms[0] > 0.01 and seg_rms[1] > 0.01 and seg_rms[2] > 0.01 and seg_rms[3] > 0.01,
		"all 4 environment transitions produce audible non-zero audio")
	var demo_path := ProjectSettings.globalize_path("res://../../ambience_demo_transitions.wav")
	check(_write_wav(demo_path, pcm, demo_rate), "wrote deterministic demonstration WAV: " + demo_path)

	# 7. Cleanup (_exit_tree stops all voices)
	amb.queue_free()
	await process_frame
	_cleanup_cfg()
	print("=== verify_environmental_ambience: %d checks, %d failures ===" % [checks, failures])
	quit(1 if failures else 0)


func _sample_at(stream: AudioStreamWAV, index: int) -> float:
	if stream == null or stream.data.is_empty():
		return 0.0
	var total := stream.data.size() / 2
	var i := index % total
	return float(stream.data.decode_s16(i * 2)) / 32767.0
