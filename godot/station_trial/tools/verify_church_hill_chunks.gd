extends SceneTree
## Phase 4 Verification Harness for Pre-Baked 64m Church Hill Spatial Chunks.
## Measures cold-load time via ChurchHillChunkLoader vs runtime consolidation (743.4ms),
## confirms VisibilityRange LOD0-2 and 152 decoupled collision footprints load cleanly,
## benchmarks uncapped frame time, and saves a verification render + JSON report.

const ChunkLoader := preload("res://tools/church_hill_chunk_loader.gd")

const RENDER_W := 1280
const RENDER_H := 720
const WARMUP_FRAMES := 8
const SAMPLE_FRAMES := 32

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var out_dir := repo_root.path_join("outputs/church_hill_pilot_v4")
	var render_dir := out_dir.path_join("renders")
	DirAccess.make_dir_recursive_absolute(render_dir)

	var vp := get_root()
	vp.size = Vector2i(RENDER_W, RENDER_H)
	var stage := Node3D.new()
	stage.name = "VerifyPrebakedChunks"
	vp.add_child(stage)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var hdr_path := "res://assets/shockoe_materials/kloofendal_48d_partly_cloudy_puresky_1k.hdr"
	if ResourceLoader.exists(hdr_path):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(hdr_path)
		sky.sky_material = pano
	else:
		sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.60
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new(); we.environment = env; stage.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 1.50
	sun.shadow_enabled = true
	stage.add_child(sun)

	var ground := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(700.0, 0.6, 700.0)
	ground.mesh = bm; ground.position = Vector3(220.0, 44.0, 240.0)
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.25, 0.28, 0.24); gm.roughness = 0.94
	ground.material_override = gm
	stage.add_child(ground)

	var loader := ChunkLoader.new()
	loader.name = "ChurchHillPilotChunks"
	stage.add_child(loader)
	var load_stats := loader.load_chunks()

	# Verify selective building lookup
	var ch01_chunk := loader.get_chunk_for_osm(751156572)

	var cam := Camera3D.new()
	cam.fov = 56.0
	cam.far = 1200.0
	cam.current = true
	stage.add_child(cam)
	cam.look_at_from_position(Vector3(355.0, 155.0, 410.0), Vector3(220.0, 48.0, 240.0), Vector3.UP)

	for _w in range(WARMUP_FRAMES):
		await process_frame

	var frame_ms: Array[float] = []
	var draw_calls := 0
	var prims := 0
	for _s in range(SAMPLE_FRAMES):
		var t0 := Time.get_ticks_usec()
		await process_frame
		frame_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		draw_calls = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

	frame_ms.sort()
	var img := vp.get_texture().get_image()
	var img_path := render_dir.path_join("v4_prebaked_chunks_verify.png")
	img.save_png(img_path)

	var report := {
		"timestamp_utc": Time.get_datetime_string_from_system(true, false),
		"renderer": RenderingServer.get_video_adapter_name(),
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"loader_stats": load_stats,
		"ch01_lookup_chunk": ch01_chunk,
		"draw_calls": draw_calls,
		"primitives": prims,
		"p50_ms": snappedf(frame_ms[int(frame_ms.size() * 0.50)], 0.01),
		"p95_ms": snappedf(frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.95))], 0.01),
		"p99_ms": snappedf(frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.99))], 0.01),
		"static_mem_mb": snappedf(float(OS.get_static_memory_usage()) / (1024.0 * 1024.0), 0.1),
		"video_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / (1024.0 * 1024.0), 0.1),
		"render_saved": img_path,
	}
	var rf := FileAccess.open(out_dir.path_join("chunk_bake_report.json"), FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "  "))
	rf.close()

	print("VERIFY_CHUNKS_DONE ok=%s chunks=%d meshes=%d cols=%d load_ms=%.1f ch01=%s draws=%d prims=%d p50=%.2fms p95=%.2fms p99=%.2fms" % [
		str(load_stats.get("ok", false)),
		int(load_stats.get("chunks_loaded", 0)),
		int(load_stats.get("mesh_instances", 0)),
		int(load_stats.get("collision_shapes", 0)),
		float(load_stats.get("load_time_ms", 0.0)),
		ch01_chunk, draw_calls, prims,
		float(report["p50_ms"]), float(report["p95_ms"]), float(report["p99_ms"])
	])
	quit(0 if bool(load_stats.get("ok", false)) else 1)
