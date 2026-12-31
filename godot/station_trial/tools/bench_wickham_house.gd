extends SceneTree
## Benchmarks standalone Wickham House frame times, draw calls, nodes & meshes
## on the active renderer (GL Compatibility / Intel Arc 140V).
## Usage: godot --path . --script tools/bench_wickham_house.gd

const SCENE_PATH := "res://interiors/wickham_house/wickham_house.tscn"

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		print("[FAIL] Could not load ", SCENE_PATH)
		quit(1)
		return
	var scene: Node3D = packed.instantiate() as Node3D
	root.add_child(scene)

	# Warm up frames & physics
	for i in range(12):
		await process_frame

	var uses_on_foot: bool = bool(scene.get("_uses_on_foot"))
	var stats: Dictionary = scene.get("build_stats")
	var mesh_nodes := scene.find_children("*", "MeshInstance3D", true, false).size()
	var static_bodies := scene.find_children("*", "StaticBody3D", true, false).size()
	var lights := scene.find_children("*", "Light3D", true, false).size()

	var adapter := RenderingServer.get_video_adapter_name()
	var api := RenderingServer.get_video_adapter_api_version()
	var driver: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method"))

	print("=== WICKHAM BENCHMARK ===")
	print("GPU=%s | API=%s | Renderer=%s" % [adapter, api, str(driver)])
	print("WilsonOnFoot=%s | SourcePrims=%d | BatchedMeshes=%d | SceneMeshNodes=%d | StaticBodies=%d | Lights=%d" % [
		str(uses_on_foot),
		int(stats.get("source_primitive_count", stats.get("mesh_count", -1))),
		int(stats.get("batched_mesh_count", -1)),
		mesh_nodes,
		static_bodies,
		lights,
	])

	var shots := [
		["north_exterior", Vector3(-6.8, 3.8, -11.8), Vector3(0.0, 3.9, 1.0)],
		["staircase", Vector3(-1.85, 3.0, 1.05), Vector3(0.4, 3.8, 4.4)],
		["oval_saloon", Vector3(-1.95, 3.05, 8.1), Vector3(0.2, 2.75, 17.5)],
		["drawing_room", Vector3(-4.1, 3.0, 2.2), Vector3(-8.4, 2.6, 11.8)],
	]
	var all_ms: Array[float] = []
	var draw_calls_max := 0
	var primitives_max := 0
	var objects_max := 0

	for s in shots:
		scene.call("set_showcase_view", s[1], s[2])
		# Settle 5 frames
		for k in range(5):
			await process_frame
		var shot_ms: Array[float] = []
		var last_t := Time.get_ticks_usec()
		for k in range(30):
			await process_frame
			var now := Time.get_ticks_usec()
			var dt_ms := float(now - last_t) / 1000.0
			last_t = now
			shot_ms.append(dt_ms)
			all_ms.append(dt_ms)
		var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var prim := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var obj := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		draw_calls_max = maxi(draw_calls_max, dc)
		primitives_max = maxi(primitives_max, prim)
		objects_max = maxi(objects_max, obj)
		shot_ms.sort()
		var avg_s := 0.0
		for v in shot_ms:
			avg_s += v
		avg_s /= float(shot_ms.size())
		var p95_s := shot_ms[mini(shot_ms.size() - 1, int(floor(shot_ms.size() * 0.95)))]
		print("  %-15s avg=%.2f ms (%.1f fps) | p95=%.2f ms | draw_calls=%d | objs=%d | prims=%d" % [
			s[0], avg_s, 1000.0 / maxf(avg_s, 0.001), p95_s, dc, obj, prim
		])

	all_ms.sort()
	var total := 0.0
	for v in all_ms:
		total += v
	var avg := total / float(all_ms.size())
	var p95 := all_ms[mini(all_ms.size() - 1, int(floor(all_ms.size() * 0.95)))]
	var mem_static := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	print("OVERALL: avg=%.2f ms (%.1f fps) | p95=%.2f ms | max_draw_calls=%d | max_objs=%d | max_prims=%d | static_mem=%.2f MB" % [
		avg, 1000.0 / maxf(avg, 0.001), p95, draw_calls_max, objects_max, primitives_max, mem_static
	])
	quit(0)
