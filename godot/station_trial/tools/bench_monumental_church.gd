extends SceneTree
## A/B performance benchmark: Unbatched vs. Batched Monumental Church
## on GL Compatibility / Intel Arc 140V at 1280x720 (VSync disabled).
## Usage:
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial -s res://tools/bench_monumental_church.gd

const BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")

const VIEWS := [
	{"name": "Exterior_SW", "pos": Vector3(-18.5, 9.2, -16.5), "look": Vector3(0.0, 6.2, 16.0)},
	{"name": "Portico_Urn", "pos": Vector3(-3.8, 3.0, -1.8), "look": Vector3(0.0, 3.2, 5.4)},
	{"name": "Sanctuary_Apse", "pos": Vector3(0.0, 2.5, 12.6), "look": Vector3(0.0, 4.6, 33.0)},
	{"name": "Gallery_View", "pos": Vector3(0.0, 6.4, 13.8), "look": Vector3(0.0, 3.8, 32.5)},
	{"name": "Sacristy_NE", "pos": Vector3(14.5, 10.5, 50.5), "look": Vector3(0.0, 7.5, 32.0)},
]

const WARMUP_FRAMES := 8
const MEASURE_FRAMES := 24


func _init() -> void:
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for i in n:
		await process_frame


func _bench_mode(use_batching: bool) -> Dictionary:
	var holder := Node3D.new()
	holder.name = "BenchRoot_%s" % ("batched" if use_batching else "unbatched")
	root.add_child(holder)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("9ab0c7")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dbd7ce")
	env.ambient_light_energy = 0.64
	we.environment = env
	holder.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-44.0, 28.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 72.0
	holder.add_child(sun)

	var t0 := Time.get_ticks_usec()
	var builder := BUILDER.new()
	var stats := builder.build_into(holder, true, use_batching)
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0

	var cam := Camera3D.new()
	cam.current = true
	cam.fov = 67.0
	holder.add_child(cam)

	await _wait_frames(4)
	var per_view := []
	var total_ms := 0.0
	var total_draws := 0.0
	for v: Dictionary in VIEWS:
		cam.look_at_from_position(v["pos"], v["look"], Vector3.UP)
		await _wait_frames(WARMUP_FRAMES)
		var f_start := Time.get_ticks_usec()
		var draws_sum := 0.0
		for i in MEASURE_FRAMES:
			await process_frame
			draws_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var elapsed_ms := (Time.get_ticks_usec() - f_start) / 1000.0
		var avg_ms := elapsed_ms / float(MEASURE_FRAMES)
		var avg_draws := draws_sum / float(MEASURE_FRAMES)
		total_ms += avg_ms
		total_draws += avg_draws
		per_view.append({"view": v["name"], "avg_ms": snappedf(avg_ms, 0.01), "fps": snappedf(1000.0 / maxf(avg_ms, 0.01), 0.1), "draw_calls": snappedf(avg_draws, 0.1)})

	var mem_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var result := {
		"mode": "batched" if use_batching else "unbatched",
		"build_ms": snappedf(build_ms, 0.1),
		"draw_meshes": stats["draw_meshes"],
		"logical_primitives": stats["logical_primitives"],
		"triangles": stats["triangles"],
		"avg_ms_all_views": snappedf(total_ms / VIEWS.size(), 0.01),
		"avg_fps_all_views": snappedf(1000.0 / maxf(total_ms / VIEWS.size(), 0.01), 0.1),
		"avg_draw_calls": snappedf(total_draws / VIEWS.size(), 0.1),
		"static_mem_mb": snappedf(mem_mb, 0.1),
		"views": per_view,
	}
	holder.queue_free()
	await _wait_frames(4)
	return result


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var unbatched := await _bench_mode(false)
	var batched := await _bench_mode(true)
	print("BENCH_UNBATCHED: ", JSON.stringify(unbatched))
	print("BENCH_BATCHED: ", JSON.stringify(batched))
	quit(0)
