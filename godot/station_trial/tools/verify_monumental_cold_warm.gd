extends SceneTree
## Verifies Monumental Church static cache (cold vs warm attach latency & memory),
## day/night lighting scaling, and GIS 224530979 hook in vcu_health_campus.gd.

const BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const STREAMER := preload("res://interiors/monumental_church/monumental_church_streamer.gd")

var _pass := 0
var _fail := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("PASS: ", msg)
	else:
		_fail += 1
		printerr("FAIL: ", msg)


func _init() -> void:
	call_deferred("_run")


func _settle(frames: int = 3) -> void:
	for _i in frames:
		await process_frame


func _run() -> void:
	BUILDER.clear_static_cache()
	await _settle(3)
	var mem_base := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	var streamer := STREAMER.new()
	streamer.auto_stream = false
	root.add_child(streamer)
	await _settle(2)

	# 1. Cold attach
	var t0 := Time.get_ticks_usec()
	var inst1 := streamer.load_interior()
	var cold_ms := (Time.get_ticks_usec() - t0) / 1000.0
	await _settle(3)
	var stats1: Dictionary = streamer.get_build_stats()
	var mem_cold_load := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	_check(inst1 != null and streamer.is_interior_ready(), "Cold attach instantiated Monumental Church with collision")
	_check(not bool(stats1.get("mesh_cached", true)), "Cold attach built fresh meshes (mesh_cached=false)")
	_check(int(stats1.get("draw_meshes", 0)) >= 24 and int(stats1.get("draw_meshes", 0)) <= 32, "Cold attach preserved batched draw meshes (%d, streetscape=false)" % int(stats1.get("draw_meshes", 0)))
	_check(int(stats1.get("shadowed_omnis", 1)) == 0, "Cold attach has 0 shadowed OmniLight3Ds")

	# 2. Day/Night lighting hook check
	var lights := inst1.find_children("*", "OmniLight3D", true, false)
	_check(lights.size() == 6, "Found 6 OmniLight3D nodes in Monumental Church")
	var portico_day := 0.0
	var sanctuary_day := 0.0
	for l in lights:
		var o := l as OmniLight3D
		if o.name.contains("Portico"):
			portico_day = o.light_energy
		elif o.name.contains("Sanctuary"):
			sanctuary_day = o.light_energy
	streamer.set_day_night_factor(1.0)
	var portico_night := 0.0
	var sanctuary_night := 0.0
	var all_unshadowed := true
	for l in lights:
		var o := l as OmniLight3D
		if o.shadow_enabled:
			all_unshadowed = false
		if o.name.contains("Portico"):
			portico_night = o.light_energy
		elif o.name.contains("Sanctuary"):
			sanctuary_night = o.light_energy
	_check(all_unshadowed, "All 6 OmniLight3Ds remain shadow_enabled=false at night")
	_check(absf((portico_night / maxf(portico_day, 0.001)) - 1.55) < 0.02, "Portico light scales 1.55x at night (%.3f -> %.3f)" % [portico_day, portico_night])
	_check(absf((sanctuary_night / maxf(sanctuary_day, 0.001)) - 1.38) < 0.02, "Sanctuary light scales 1.38x at night (%.3f -> %.3f)" % [sanctuary_day, sanctuary_night])
	streamer.set_day_night_factor(0.0)

	# 3. Cold unload
	streamer.unload_interior()
	await _settle(5)
	var mem_cold_unload := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	_check(not streamer.is_loaded(), "Cold unload freed Monumental Church instance")

	# 4. Warm re-entry attach
	var t1 := Time.get_ticks_usec()
	var inst2 := streamer.load_interior()
	var warm_ms := (Time.get_ticks_usec() - t1) / 1000.0
	await _settle(3)
	var stats2: Dictionary = streamer.get_build_stats()
	var mem_warm_load := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	_check(inst2 != null and streamer.is_interior_ready(), "Warm re-entry attached Monumental Church with collision")
	_check(bool(stats2.get("mesh_cached", false)), "Warm re-entry reused static cache (mesh_cached=true)")
	_check(warm_ms < cold_ms * 0.25, "Warm attach significantly faster than cold (%.2f ms vs %.2f ms)" % [warm_ms, cold_ms])
	_check(int(stats2.get("collision_shapes", 0)) == int(stats1.get("collision_shapes", -1)), "Warm re-entry preserved exact collision shape count (%d)" % int(stats2.get("collision_shapes", 0)))

	# 5. Warm unload
	streamer.unload_interior()
	await _settle(5)
	var mem_warm_unload := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	# 6. Check vcu_health_campus.gd hook
	var f := FileAccess.open("res://tools/vcu_health_campus.gd", FileAccess.READ)
	var src := f.get_as_text() if f != null else ""
	_check(src.contains("survey_id == 224530979") and src.contains("MonumentalChurchStreamer_224530979"), "vcu_health_campus.gd hooks GIS 224530979 to MonumentalChurchStreamer")
	_check(src.contains("survey_id == 224530980"), "Egyptian Building (224530980) hook preserved untouched")

	print("COLD_WARM_BENCH: cold_total_ms=%.2f (mats=%.2f build=%.2f flush=%.2f) warm_total_ms=%.2f (mats=%.2f build=%.2f flush=%.2f) speedup=%.1fx" % [
		cold_ms, float(stats1.get("mats_ms", 0.0)), float(stats1.get("build_ms", 0.0)), float(stats1.get("flush_ms", 0.0)),
		warm_ms, float(stats2.get("mats_ms", 0.0)), float(stats2.get("build_ms", 0.0)), float(stats2.get("flush_ms", 0.0)),
		cold_ms / maxf(warm_ms, 0.01)
	])
	print("MEMORY_MB: base=%.2f cold_load=%.2f cold_unload=%.2f warm_load=%.2f warm_unload=%.2f retained=%.2f" % [
		mem_base, mem_cold_load, mem_cold_unload, mem_warm_load, mem_warm_unload, mem_warm_unload - mem_base
	])
	print("COLD_WARM SUMMARY: pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
