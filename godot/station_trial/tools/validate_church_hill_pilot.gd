extends SceneTree
## Phase 4 Validation & Benchmark Harness for the Church Hill Modular Pilot.
## Generates all 10 Church Hill buildings at LOD0, LOD1, LOD2, verifies determinism,
## renders 4 comparison/inspection PNGs at 1280x720 (gl_compatibility), measures
## draw calls & frame times (p50/p95), and writes outputs/church_hill_pilot/validation_report.json.

const Kit := preload("res://tools/church_hill_component_kit.gd")
const Gen := preload("res://tools/church_hill_building_generator.gd")

const OUT_SUBDIR := "outputs/church_hill_pilot"
const RENDER_W := 1280
const RENDER_H := 720
const WARMUP_FRAMES := 8
const SAMPLE_FRAMES := 24

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var data_path := repo_root.path_join("data/church_hill_pilot_10.json")
	var out_dir := repo_root.path_join(OUT_SUBDIR)
	var render_dir := out_dir.path_join("renders")
	DirAccess.make_dir_recursive_absolute(render_dir)

	var f := FileAccess.open(data_path, FileAccess.READ)
	if f == null:
		push_error("Cannot open pilot dataset: " + data_path)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("buildings"):
		push_error("Invalid pilot JSON structure")
		quit(1)
		return

	var buildings: Array = parsed["buildings"]
	var shared_mats := Kit.create_shared_materials()
	var tex_mem_bytes := Kit.estimate_texture_memory_bytes()

	# Determinism verification on CH-01
	var spec0: Dictionary = buildings[0]
	var det_a := Gen.generate(spec0, shared_mats, 0)
	var det_b := Gen.generate(spec0, shared_mats, 0)
	var det_ok := (
		int(det_a.get_meta("triangles")) == int(det_b.get_meta("triangles"))
		and int(det_a.get_meta("vertices")) == int(det_b.get_meta("vertices"))
		and int(det_a.get_meta("materials")) == int(det_b.get_meta("materials"))
	)
	det_a.free()
	det_b.free()

	# Build scene
	var scene_root := Node3D.new()
	scene_root.name = "ChurchHillPilotValidation"
	get_root().add_child(scene_root)

	# Environment & lighting
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.56, 0.85)
	sky_mat.sky_horizon_color = Color(0.76, 0.84, 0.92)
	sky_mat.ground_bottom_color = Color(0.32, 0.30, 0.28)
	sky_mat.ground_horizon_color = Color(0.68, 0.72, 0.75)
	var hdr_path := "res://assets/shockoe_materials/kloofendal_48d_partly_cloudy_puresky_1k.hdr"
	if ResourceLoader.exists(hdr_path):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(hdr_path)
		sky.sky_material = pano
	else:
		sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var we := WorldEnvironment.new()
	we.environment = env
	scene_root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	scene_root.add_child(sun)

	# Street ground plane + sidewalk strip
	var ground := MeshInstance3D.new()
	var gbox := BoxMesh.new()
	gbox.size = Vector3(260.0, 0.2, 160.0)
	ground.mesh = gbox
	ground.position = Vector3(95.0, -0.1, 20.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.30, 0.31, 0.32)
	gmat.roughness = 0.94
	ground.material_override = gmat
	scene_root.add_child(ground)

	var walk := MeshInstance3D.new()
	var wbox := BoxMesh.new()
	wbox.size = Vector3(240.0, 0.14, 14.0)
	walk.mesh = wbox
	walk.position = Vector3(95.0, 0.02, 7.0)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.68, 0.66, 0.62)
	wmat.roughness = 0.88
	walk.material_override = wmat
	scene_root.add_child(walk)

	# Place all 10 LOD0 buildings along a sunlit street row, rotating each so its primary dressed facade faces +Z
	var per_building: Array = []
	var totals := {
		"lod0_tris": 0, "lod1_tris": 0, "lod2_tris": 0,
		"lod0_verts": 0, "lod1_verts": 0, "lod2_verts": 0,
	}

	var cur_x := 0.0
	var placed_centers: Array = []
	for i in range(buildings.size()):
		var spec: Dictionary = buildings[i]
		var n0 := Gen.generate(spec, shared_mats, 0)
		var n1 := Gen.generate(spec, shared_mats, 1)
		var n2 := Gen.generate(spec, shared_mats, 2)

		var rec := {
			"id": String(spec.get("id", "")),
			"label": String(spec.get("label", "")),
			"osm_id": int(spec.get("osm_id", 0)),
			"arch_class": String(spec.get("arch_class", "")),
			"seed": int(spec.get("seed", 0)),
			"height_m": float(spec.get("height_m", 0.0)),
			"area_m2": float(spec.get("area_m2", 0.0)),
			"lod0": {"triangles": int(n0.get_meta("triangles")), "vertices": int(n0.get_meta("vertices")), "materials": int(n0.get_meta("materials"))},
			"lod1": {"triangles": int(n1.get_meta("triangles")), "vertices": int(n1.get_meta("vertices")), "materials": int(n1.get_meta("materials"))},
			"lod2": {"triangles": int(n2.get_meta("triangles")), "vertices": int(n2.get_meta("vertices")), "materials": int(n2.get_meta("materials"))},
		}
		per_building.append(rec)
		totals["lod0_tris"] += rec["lod0"]["triangles"]
		totals["lod1_tris"] += rec["lod1"]["triangles"]
		totals["lod2_tris"] += rec["lod2"]["triangles"]
		totals["lod0_verts"] += rec["lod0"]["vertices"]
		totals["lod1_verts"] += rec["lod1"]["vertices"]
		totals["lod2_verts"] += rec["lod2"]["vertices"]

		# Compute longest-edge outward normal so we rotate the dressed facade to face +Z
		var f_nrm := _front_edge_normal(spec.get("pts_xz_local", []))
		var yaw := atan2(f_nrm.x, f_nrm.y) # rotates f_nrm to (0, 1) == +Z
		var holder := Node3D.new()
		holder.name = "Row_" + rec["id"]
		holder.position = Vector3(cur_x, 0.0, 0.0)
		holder.rotation.y = -yaw
		holder.add_child(n0)
		scene_root.add_child(holder)

		placed_centers.append(Vector3(cur_x, float(spec.get("height_m", 8.4)) * 0.5, 0.0))
		cur_x += 22.0

		n1.free()
		n2.free()

	# Second strip behind (z = -46): CH-01 side-by-side LOD0 / LOD1 / LOD2 comparison
	var lod_x_base := 20.0
	var ch01_nrm := _front_edge_normal(spec0.get("pts_xz_local", []))
	var ch01_yaw := atan2(ch01_nrm.x, ch01_nrm.y)
	for lod_idx in range(3):
		var ln := Gen.generate(spec0, shared_mats, lod_idx)
		var lh := Node3D.new()
		lh.name = "Compare_CH01_LOD%d" % lod_idx
		lh.position = Vector3(lod_x_base + float(lod_idx) * 28.0, 0.0, -48.0)
		lh.rotation.y = -ch01_yaw
		lh.add_child(ln)
		scene_root.add_child(lh)

	# Configure viewport & camera
	var vp := get_root()
	vp.size = Vector2i(RENDER_W, RENDER_H)
	var cam := Camera3D.new()
	cam.fov = 52.0
	cam.current = true
	scene_root.add_child(cam)

	var captures := [
		{
			"name": "pilot_street_overview.png",
			"pos": Vector3(98.0, 26.0, 88.0),
			"target": Vector3(98.0, 4.5, 0.0),
		},
		{
			"name": "pilot_rowhouse_closeup.png",
			"pos": Vector3(44.0, 5.2, 27.0),
			"target": Vector3(44.0, 4.2, 0.0),
		},
		{
			"name": "pilot_porch_bay_detail.png",
			"pos": Vector3(8.5, 3.6, 17.5),
			"target": Vector3(0.0, 3.8, 0.0),
		},
		{
			"name": "pilot_lod_comparison.png",
			"pos": Vector3(48.0, 8.5, -16.0),
			"target": Vector3(48.0, 4.2, -48.0),
		},
	]

	var render_stats: Array = []
	for cap in captures:
		cam.look_at_from_position(cap["pos"], cap["target"], Vector3.UP)
		for _w in range(WARMUP_FRAMES):
			await process_frame

		var frame_ms: Array[float] = []
		var draw_calls := 0
		var prims := 0
		for _s in range(SAMPLE_FRAMES):
			var t0 := Time.get_ticks_usec()
			await process_frame
			var dt := float(Time.get_ticks_usec() - t0) / 1000.0
			frame_ms.append(dt)
			draw_calls = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			prims = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

		frame_ms.sort()
		var p50 := frame_ms[int(frame_ms.size() * 0.5)]
		var p95 := frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.95))]

		var img := vp.get_texture().get_image()
		var save_path := render_dir.path_join(cap["name"])
		var err := img.save_png(save_path)
		render_stats.append({
			"file": cap["name"],
			"saved_ok": (err == OK),
			"width": img.get_width(),
			"height": img.get_height(),
			"draw_calls": draw_calls,
			"primitives": prims,
			"p50_ms": snappedf(p50, 0.01),
			"p95_ms": snappedf(p95, 0.01),
		})

	var report := {
		"timestamp_utc": Time.get_datetime_string_from_system(true, false),
		"renderer": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"component_count": Kit.COMPONENT_CATALOG.size(),
		"shared_material_count": shared_mats.size(),
		"estimated_shared_texture_memory_mb": snappedf(float(tex_mem_bytes) / (1024.0 * 1024.0), 0.01),
		"determinism_pass": det_ok,
		"building_count": buildings.size(),
		"totals": totals,
		"buildings": per_building,
		"renders": render_stats,
	}

	var report_path := out_dir.path_join("validation_report.json")
	var rf := FileAccess.open(report_path, FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "  "))
	rf.close()

	print("VALIDATION_DONE determinism=%s buildings=%d lod0_tris=%d lod1_tris=%d lod2_tris=%d tex_mb=%.2f" % [
		str(det_ok), buildings.size(),
		int(totals["lod0_tris"]), int(totals["lod1_tris"]), int(totals["lod2_tris"]),
		float(tex_mem_bytes) / (1024.0 * 1024.0)
	])
	for rs in render_stats:
		print("RENDER %s ok=%s %dx%d draws=%d p50=%.2fms p95=%.2fms" % [
			rs["file"], str(rs["saved_ok"]), int(rs["width"]), int(rs["height"]),
			int(rs["draw_calls"]), float(rs["p50_ms"]), float(rs["p95_ms"])
		])
	quit(0 if det_ok else 2)

func _front_edge_normal(pts_raw: Array) -> Vector2:
	var poly := PackedVector2Array()
	for p in pts_raw:
		poly.append(Vector2(float(p[0]), float(p[1])))
	if poly.size() < 3:
		return Vector2(0, 1)
	var area := 0.0
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
	if area < 0.0:
		poly.reverse()
	var best_len := 0.0
	var best_nrm := Vector2(0, 1)
	for i in range(poly.size()):
		var a := poly[i]
		var c := poly[(i + 1) % poly.size()]
		var e := c - a
		var l := e.length()
		if l > best_len:
			best_len = l
			best_nrm = Vector2(e.y, -e.x) / l
	return best_nrm
