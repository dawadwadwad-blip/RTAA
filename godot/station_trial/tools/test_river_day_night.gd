extends SceneTree

const WATER := preload("res://james_water_shader.gd")
const DAY_NIGHT := preload("res://day_night_cycle.gd")

func _initialize() -> void:
	run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	print(("PASS " if ok else "FAIL ") + label)
	return ok

func run() -> void:
	var all_ok := true
	var mat: ShaderMaterial = WATER.create_material({})
	var dummy := Node3D.new()
	root.add_child(dummy)
	await process_frame
	# No DayNightCycle: default daytime value.
	WATER.sync_day_night(mat, dummy)
	all_ok = _check(is_equal_approx(float(mat.get_shader_parameter("light_scale")), 1.0), "no DayNightCycle keeps light_scale 1.0")
	var dn: Node = DAY_NIGHT.new()
	dn.name = "DayNightCycle"
	root.add_child(dn)
	await process_frame
	# Disabled default DayNightCycle: daytime value.
	WATER.sync_day_night(mat, dummy)
	all_ok = _check(is_equal_approx(float(mat.get_shader_parameter("light_scale")), 1.0), "disabled DayNightCycle keeps light_scale 1.0")
	# Afternoon preset enabled.
	dn.set_time(13.5, true)
	WATER.sync_day_night(mat, dummy)
	all_ok = _check(is_equal_approx(float(mat.get_shader_parameter("light_scale")), 1.0), "afternoon preset keeps light_scale 1.0")
	# Dusk preset.
	dn.set_time(18.75, true)
	WATER.sync_day_night(mat, dummy)
	var dusk := float(mat.get_shader_parameter("light_scale"))
	all_ok = _check(dusk > 0.55 and dusk < 0.68, "dusk preset dims light_scale (%.3f)" % dusk)
	# Night preset.
	dn.set_time(22.5, true)
	WATER.sync_day_night(mat, dummy)
	var night := float(mat.get_shader_parameter("light_scale"))
	all_ok = _check(is_equal_approx(night, 0.22), "night preset sets light_scale 0.22 (%.3f)" % night)
	# Baseline restore.
	dn.reset_to_baseline()
	WATER.sync_day_night(mat, dummy)
	all_ok = _check(is_equal_approx(float(mat.get_shader_parameter("light_scale")), 1.0), "reset_to_baseline restores light_scale 1.0")
	all_ok = _check(is_equal_approx(WATER.light_scale_for_darkness(0.0), 1.0) and is_equal_approx(WATER.light_scale_for_darkness(1.0), 0.22), "darkness mapping endpoints")
	print("RIVER_DAY_NIGHT_CHECK " + ("PASS" if all_ok else "FAIL"))
	quit(0 if all_ok else 1)
