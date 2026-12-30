extends SceneTree
## Phase 3 Geographically Accurate Real Neighborhood Validation & Spatial Batching Harness.
## Loads 152 contiguous real Church Hill buildings & 285 real GIS road segments (NO synthetic grid).
## Benchmarks unbatched vs 32m, 64m, and 128m spatial chunks with VSync OFF / uncapped FPS.

const KitV2 := preload("res://tools/church_hill_component_kit_v2.gd")
const GenV2 := preload("res://tools/church_hill_building_generator_v2.gd")
const GenV3 := preload("res://tools/church_hill_building_generator_v3.gd")

const RENDER_W := 1280
const RENDER_H := 720
const WARMUP_FRAMES := 8
const BENCH_FRAMES := 36

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var actual_vsync := DisplayServer.window_get_vsync_mode()

	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var v2_path := repo_root.path_join("data/church_hill_pilot_v2.json")
	var v3_path := repo_root.path_join("data/church_hill_pilot_v3.json")
	var audit_path := repo_root.path_join("data/church_hill_frontage_audit_v3.json")
	var out_dir := repo_root.path_join("outputs/church_hill_pilot_v3")
	var render_dir := out_dir.path_join("renders")
	DirAccess.make_dir_recursive_absolute(render_dir)

	var v2_data := _load_json(v2_path)
	var v3_data := _load_json(v3_path)
	var audit_data := _load_json(audit_path)
	var v3_bldgs: Array = v3_data.get("buildings", [])
	var v3_roads: Array = v3_data.get("roads", [])
	var low_conf: Array = v3_data.get("low_confidence_sample", [])

	var mats := KitV2.create_shared_materials()

	# 1. Determinism check on CH-01 v3
	var d_a := GenV3.generate(v3_bldgs[0], mats, 0)
	var d_b := GenV3.generate(v3_bldgs[0], mats, 0)
	var det_ok := (
		int(d_a.get_meta("triangles")) == int(d_b.get_meta("triangles"))
		and int(d_a.get_meta("vertices")) == int(d_b.get_meta("vertices"))
		and int(d_a.get_meta("materials")) == int(d_b.get_meta("materials"))
	)
	d_a.free(); d_b.free()

	# 2. Top-down frontage & confidence map covering all 152 contiguous real buildings
	_render_confidence_map(v3_bldgs, v3_roads, render_dir.path_join("v3_frontage_confidence_map.png"))

	# 3. Setup shared 3D viewport
	var vp := get_root()
	vp.size = Vector2i(RENDER_W, RENDER_H)
	var stage := Node3D.new()
	stage.name = "Phase3RealNeighborhood"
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

	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 1.50
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	stage.add_child(sun)

	var cam := Camera3D.new()
	cam.fov = 56.0
	cam.far = 1200.0
	cam.current = true
	stage.add_child(cam)

	var dynamic_root := Node3D.new()
	stage.add_child(dynamic_root)

	# Compute neighborhood elevation base & center
	var avg_cx := 0.0; var avg_cz := 0.0; var avg_gy := 0.0
	for b in v3_bldgs:
		avg_cx += float(b["world_cx"]); avg_cz += float(b["world_cz"]); avg_gy += float(b["ground_y"])
	avg_cx /= maxf(1.0, float(v3_bldgs.size()))
	avg_cz /= maxf(1.0, float(v3_bldgs.size()))
	avg_gy /= maxf(1.0, float(v3_bldgs.size()))

	# Simple base ground plane slightly below lowest pilot ground_y
	var base_ground := _make_box(Vector3(avg_cx, avg_gy - 3.0, avg_cz), Vector3(700.0, 0.6, 700.0), Color(0.24, 0.30, 0.22))
	stage.add_child(base_ground)

	# Real GIS street ribbons, sidewalk strips, and simple street trees
	var ctx_node := _build_real_street_context(v3_roads, avg_gy)
	stage.add_child(ctx_node)

	# 4. Matched Before/After Comparison (Phase 2 vs Phase 3) on the real pilot 10 street strip
	ctx_node.visible = false
	base_ground.position = Vector3(95.0, -0.35, 0.0)
	var p10_v2: Array = []
	for b in v2_data.get("buildings", []):
		if String(b.get("group", "")) == "pilot_10": p10_v2.append(b)
	var p10_v3: Array = []
	for b in v3_bldgs:
		if bool(b.get("is_pilot_10", false)): p10_v3.append(b)

	_clear_children(dynamic_root)
	var bx := 0.0
	for b in p10_v2:
		var bn := GenV2.generate(b, mats, 0)
		var fn: Array = b["front_normal"]
		var h := Node3D.new(); h.position = Vector3(bx, 0.0, 0.0); h.rotation.y = -atan2(float(fn[0]), float(fn[1]))
		h.add_child(bn); dynamic_root.add_child(h)
		bx += 22.0
	cam.look_at_from_position(Vector3(98.0, 22.0, 82.0), Vector3(98.0, 4.5, 0.0), Vector3.UP)
	var img_p2 := await _capture_frame(vp, WARMUP_FRAMES)

	_clear_children(dynamic_root)
	bx = 0.0
	for b in p10_v3:
		var bn := GenV3.generate(b, mats, 0)
		var fn: Array = b["front_normal"]
		var h := Node3D.new(); h.position = Vector3(bx, 0.0, 0.0); h.rotation.y = -atan2(float(fn[0]), float(fn[1]))
		h.add_child(bn); dynamic_root.add_child(h)
		bx += 22.0
	cam.look_at_from_position(Vector3(98.0, 22.0, 82.0), Vector3(98.0, 4.5, 0.0), Vector3.UP)
	var img_p3 := await _capture_frame(vp, WARMUP_FRAMES)
	var ba := Image.create(RENDER_W * 2, RENDER_H, false, Image.FORMAT_RGBA8)
	ba.blit_rect(img_p2, Rect2i(0, 0, RENDER_W, RENDER_H), Vector2i(0, 0))
	ba.blit_rect(img_p3, Rect2i(0, 0, RENDER_W, RENDER_H), Vector2i(RENDER_W, 0))
	for y in range(RENDER_H):
		for dx in range(-2, 3): ba.set_pixel(RENDER_W + dx, y, Color.WHITE)
	ba.save_png(render_dir.path_join("v3_before_after_phase2.png"))

	# 5. Low-confidence sample contact sheet (6 real flagged buildings, 3x2 grid)
	var lc_imgs: Array[Image] = []
	for lc in low_conf:
		_clear_children(dynamic_root)
		var ln := GenV3.generate(lc, mats, 0)
		var lfn: Array = lc.get("front_normal", [0.0, 1.0])
		var lh := Node3D.new(); lh.rotation.y = -atan2(float(lfn[0]), float(lfn[1]))
		lh.add_child(ln); dynamic_root.add_child(lh)
		cam.look_at_from_position(Vector3(16.0, 8.0, 22.0), Vector3(0.0, 4.2, 0.0), Vector3.UP)
		lc_imgs.append(await _capture_frame(vp, 5))
	if lc_imgs.size() > 0:
		_save_grid(lc_imgs, 3, 2, RENDER_W, RENDER_H, render_dir.path_join("v3_low_confidence_sample.png"))

	# 6. 15 real buildings matched reference metadata vs render sheet (5x3 grid)
	var ref_entries: Array = []
	var ref_imgs: Array[Image] = []
	var count_15 := mini(15, v3_bldgs.size())
	for ri in range(count_15):
		var rb: Dictionary = v3_bldgs[ri]
		_clear_children(dynamic_root)
		var rn := GenV3.generate(rb, mats, 0)
		var rfn: Array = rb.get("front_normal", [0.0, 1.0])
		var rh := Node3D.new(); rh.rotation.y = -atan2(float(rfn[0]), float(rfn[1]))
		rh.add_child(rn); dynamic_root.add_child(rh)
		cam.look_at_from_position(Vector3(14.0, 5.5, 22.0), Vector3(0.0, 4.6, 0.0), Vector3.UP)
		ref_imgs.append(await _capture_frame(vp, 4))
		ref_entries.append({
			"id": rb["id"],
			"osm_id": int(rb["osm_id"]),
			"road": rb["front_road_name"],
			"ground_y_m_3dep": float(rb["ground_y"]),
			"eave_h_m": float(rb["eave_height_m"]),
			"roof_shape": rb["roof_shape"],
			"height_source": rb["height_source"],
			"mapillary_pano_id": rb.get("ref_mapillary_pano_id", ""),
			"mapillary_dist_m": float(rb.get("ref_mapillary_dist_m", -1.0)),
			"mapillary_compass_deg": float(rb.get("ref_mapillary_compass_deg", 0.0)),
			"verified_features": ["gis_footprint_polygon", "3dep_ground_elevation", "street_facing_front_edge", "party_wall_adjacency"],
			"inferred_features": ["eave_ridge_height", "roof_shape_style", "window_muntin_pattern", "facade_color_palette"],
		})
	_save_grid(ref_imgs, 5, 3, 1600, 720, render_dir.path_join("v3_ref_vs_render_15.png"))

	# 7. Real Contiguous Neighborhood Pilot (152 real buildings at real world coordinates + real streets/sidewalks/trees)
	ctx_node.visible = true
	base_ground.position = Vector3(avg_cx, avg_gy - 3.0, avg_cz)

	var chunk_benchmarks: Array = []
	for mode in [0, 32, 64, 128]:
		var res := await _benchmark_real_neighborhood(vp, dynamic_root, cam, v3_bldgs, mode, mats, Vector3(avg_cx, avg_gy, avg_cz))
		chunk_benchmarks.append(res)
		print("CHUNK_BENCH mode=%dm chunks=%d gen=%.1fms draws=%d prims=%d tris=%d p50=%.2fms p95=%.2fms p99=%.2fms mem=%.1fMB" % [
			mode, int(res["chunk_count"]), float(res["gen_time_ms"]),
			int(res["draw_calls"]), int(res["primitives"]), int(res["total_triangles"]),
			float(res["p50_ms"]), float(res["p95_ms"]), float(res["p99_ms"]),
			float(res["static_mem_mb"])
		])

	# Keep the 64m chunked neighborhood active for real visual captures
	_clear_children(dynamic_root)
	var bnodes := []
	for b in v3_bldgs:
		var bn := GenV3.generate(b, mats, 0)
		bn.position = Vector3(float(b["world_cx"]), float(b["ground_y"]), float(b["world_cz"]))
		bnodes.append(bn)
	var chunks64 := GenV3.consolidate_spatial_chunks(bnodes, mats, 64.0)
	for bn in bnodes: bn.free()
	dynamic_root.add_child(chunks64)

	# Aerial overview of contiguous real neighborhood
	cam.look_at_from_position(Vector3(avg_cx + 150.0, avg_gy + 125.0, avg_cz + 185.0), Vector3(avg_cx, avg_gy + 4.0, avg_cz), Vector3.UP)
	(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v3_neighborhood_aerial.png"))

	# Pedestrian (1.7m AGL) & Vehicle (1.4m AGL) street-level views down a real corridor near anchor buildings
	var p_ref: Dictionary = v3_bldgs[0]
	var px := float(p_ref["world_cx"]); var pz := float(p_ref["world_cz"]); var py := float(p_ref["ground_y"])
	var pfn: Array = p_ref["front_normal"]
	var fwd := Vector3(-float(pfn[1]), 0.0, float(pfn[0])).normalized()
	var out_n := Vector3(float(pfn[0]), 0.0, float(pfn[1])).normalized()

	var ped_pos := Vector3(px, py + 1.7, pz) + out_n * 11.0 - fwd * 18.0
	var ped_tgt := Vector3(px, py + 3.2, pz) + out_n * 6.0 + fwd * 30.0
	cam.look_at_from_position(ped_pos, ped_tgt, Vector3.UP)
	(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v3_street_pedestrian.png"))

	var veh_pos := Vector3(px, py + 1.4, pz) + out_n * 15.0 - fwd * 30.0
	var veh_tgt := Vector3(px, py + 2.8, pz) + out_n * 10.0 + fwd * 35.0
	cam.look_at_from_position(veh_pos, veh_tgt, Vector3.UP)
	(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v3_street_vehicle.png"))

	# 4-frame continuous real street-level walkthrough
	var wt_imgs: Array[Image] = []
	for wi in range(4):
		var t_pos := Vector3(px, py + 1.9, pz) + out_n * 13.0 + fwd * (-28.0 + float(wi) * 18.0)
		var t_tgt := t_pos + fwd * 32.0 - out_n * 4.0 + Vector3(0.0, 2.2, 0.0)
		cam.look_at_from_position(t_pos, t_tgt, Vector3.UP)
		var wimg := await _capture_frame(vp, 6)
		wimg.save_png(render_dir.path_join("v3_walkthrough_0%d.png" % (wi + 1)))
		wt_imgs.append(wimg)
	_save_grid(wt_imgs, 2, 2, RENDER_W, RENDER_H, render_dir.path_join("v3_walkthrough_strip.png"))

	var report := {
		"timestamp_utc": Time.get_datetime_string_from_system(true, false),
		"renderer": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"vsync_actual_mode": actual_vsync,
		"engine_max_fps": Engine.max_fps,
		"determinism_pass": det_ok,
		"real_neighborhood_building_count": v3_bldgs.size(),
		"real_road_segment_count": v3_roads.size(),
		"frontage_audit_summary": audit_data,
		"spatial_chunk_benchmarks": chunk_benchmarks,
		"reference_vs_render_15": ref_entries,
		"asset_inventory": {
			"component_count": KitV2.COMPONENT_CATALOG.size(),
			"shared_material_count": mats.size(),
			"estimated_shared_texture_memory_mb": snappedf(float(KitV2.estimate_texture_memory_bytes()) / (1024.0 * 1024.0), 0.01),
		},
	}
	var rf := FileAccess.open(out_dir.path_join("validation_report_v3.json"), FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "  "))
	rf.close()

	print("PHASE3_VALIDATION_DONE det=%s buildings=%d" % [str(det_ok), v3_bldgs.size()])
	quit(0 if det_ok else 2)

func _benchmark_real_neighborhood(vp: Viewport, root: Node3D, cam: Camera3D, bldgs: Array, chunk_size: int, mats: Dictionary, center: Vector3) -> Dictionary:
	_clear_children(root)
	var t0 := Time.get_ticks_usec()
	var nodes: Array = []
	var total_tris := 0
	for i in range(bldgs.size()):
		var b: Dictionary = bldgs[i]
		var dist := Vector2(float(b["world_cx"]) - center.x, float(b["world_cz"]) - center.z).length()
		var lod := 0 if dist < 85.0 else (1 if dist < 165.0 else 2)
		var bn := GenV3.generate(b, mats, lod)
		bn.position = Vector3(float(b["world_cx"]), float(b["ground_y"]), float(b["world_cz"]))
		total_tris += int(bn.get_meta("triangles"))
		nodes.append(bn)

	var chunk_count := nodes.size()
	if chunk_size > 0:
		var chunk_root := GenV3.consolidate_spatial_chunks(nodes, mats, float(chunk_size))
		chunk_count = int(chunk_root.get_meta("chunk_count"))
		for bn in nodes: bn.free()
		root.add_child(chunk_root)
	else:
		for bn in nodes: root.add_child(bn)
	var gen_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	cam.look_at_from_position(center + Vector3(135.0, 95.0, 155.0), center + Vector3(0.0, 4.0, 0.0), Vector3.UP)
	for _w in range(WARMUP_FRAMES): await process_frame

	var frame_ms: Array[float] = []
	var draw_calls := 0
	var prims := 0
	for _s in range(BENCH_FRAMES):
		var f0 := Time.get_ticks_usec()
		await process_frame
		frame_ms.append(float(Time.get_ticks_usec() - f0) / 1000.0)
		draw_calls = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

	frame_ms.sort()
	return {
		"chunk_size_m": chunk_size,
		"mode": "unbatched_individual" if chunk_size == 0 else "spatial_chunk_%dm" % chunk_size,
		"chunk_count": chunk_count,
		"total_triangles": total_tris,
		"gen_time_ms": snappedf(gen_ms, 0.1),
		"draw_calls": draw_calls,
		"primitives": prims,
		"p50_ms": snappedf(frame_ms[int(frame_ms.size() * 0.50)], 0.01),
		"p95_ms": snappedf(frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.95))], 0.01),
		"p99_ms": snappedf(frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.99))], 0.01),
		"static_mem_mb": snappedf(float(OS.get_static_memory_usage()) / (1024.0 * 1024.0), 0.1),
		"video_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / (1024.0 * 1024.0), 0.1),
	}

func _build_real_street_context(roads: Array, base_y: float) -> Node3D:
	var root := Node3D.new()
	root.name = "RealStreetContext"
	var road_mat := StandardMaterial3D.new()
	road_mat.albedo_color = Color(0.22, 0.23, 0.25)
	road_mat.roughness = 0.94
	var asp_path := "res://assets/shockoe_materials/Asphalt033_Color.jpg"
	if ResourceLoader.exists(asp_path):
		road_mat.albedo_texture = load(asp_path)
		road_mat.uv1_scale = Vector3(0.25, 0.25, 0.25)

	var sw_mat := StandardMaterial3D.new()
	sw_mat.albedo_color = Color(0.68, 0.66, 0.62)
	sw_mat.roughness = 0.88

	var trunk_mat := StandardMaterial3D.new(); trunk_mat.albedo_color = Color(0.32, 0.24, 0.18); trunk_mat.roughness = 0.95
	var leaf_mat := StandardMaterial3D.new(); leaf_mat.albedo_color = Color(0.24, 0.42, 0.22); leaf_mat.roughness = 0.85

	var st_r := SurfaceTool.new(); st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_s := SurfaceTool.new(); st_s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tree_idx := 0

	for r in roads:
		var a := Vector2(float(r["a"][0]), float(r["a"][1]))
		var b := Vector2(float(r["b"][0]), float(r["b"][1]))
		var d := b - a; var l := d.length()
		if l < 1.0: continue
		var dir := d / l; var perp := Vector2(-dir.y, dir.x)
		var rc := String(r["road_class"])
		var hw := 5.2 if rc in ["primary_street", "secondary_street"] else (3.8 if rc == "residential_street" else 2.2)
		var y_r := base_y - 0.12
		var p0 := Vector3(a.x - perp.x * hw, y_r, a.y - perp.y * hw)
		var p1 := Vector3(a.x + perp.x * hw, y_r, a.y + perp.y * hw)
		var p2 := Vector3(b.x + perp.x * hw, y_r, b.y + perp.y * hw)
		var p3 := Vector3(b.x - perp.x * hw, y_r, b.y - perp.y * hw)
		KitV2.add_quad_xf(st_r, Transform3D.IDENTITY, p0, p1, p2, p3, Vector3.UP, Color.WHITE, 0.25)

		if rc != "alley":
			var sw_w := hw + 2.0
			var y_s := base_y - 0.22
			var s0 := Vector3(a.x - perp.x * sw_w, y_s, a.y - perp.y * sw_w)
			var s1 := Vector3(a.x + perp.x * sw_w, y_s, a.y + perp.y * sw_w)
			var s2 := Vector3(b.x + perp.x * sw_w, y_s, b.y + perp.y * sw_w)
			var s3 := Vector3(b.x - perp.x * sw_w, y_s, b.y - perp.y * sw_w)
			KitV2.add_quad_xf(st_s, Transform3D.IDENTITY, s0, s1, s2, s3, Vector3.UP, Color.WHITE, 0.25)

			if l >= 18.0 and tree_idx < 55:
				var tm := (a + b) * 0.5 + perp * (hw + 1.4)
				var tr := MeshInstance3D.new()
				var cm := CylinderMesh.new(); cm.top_radius = 0.22; cm.bottom_radius = 0.28; cm.height = 3.2
				tr.mesh = cm; tr.position = Vector3(tm.x, base_y + 1.5, tm.y); tr.material_override = trunk_mat
				root.add_child(tr)
				var lf := MeshInstance3D.new()
				var sm := SphereMesh.new(); sm.radius = 2.6; sm.height = 4.2; sm.radial_segments = 8; sm.rings = 5
				lf.mesh = sm; lf.position = Vector3(tm.x, base_y + 4.4, tm.y); lf.material_override = leaf_mat
				root.add_child(lf)
				tree_idx += 1

	var rm := MeshInstance3D.new(); rm.mesh = st_r.commit(); rm.material_override = road_mat; root.add_child(rm)
	var smi := MeshInstance3D.new(); smi.mesh = st_s.commit(); smi.material_override = sw_mat; root.add_child(smi)
	return root

func _render_confidence_map(bldgs: Array, roads: Array, out_path: String) -> void:
	var w := 1280; var h := 960
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.10, 0.12, 0.15))
	var min_x := 99999.0; var max_x := -99999.0; var min_z := 99999.0; var max_z := -99999.0
	for b in bldgs:
		min_x = minf(min_x, float(b["world_cx"])); max_x = maxf(max_x, float(b["world_cx"]))
		min_z = minf(min_z, float(b["world_cz"])); max_z = maxf(max_z, float(b["world_cz"]))
	var pad := 35.0; min_x -= pad; max_x += pad; min_z -= pad; max_z += pad
	var sc := minf(float(w - 50) / maxf(1.0, max_x - min_x), float(h - 50) / maxf(1.0, max_z - min_z))
	var ox := (float(w) - (max_x - min_x) * sc) * 0.5
	var oy := (float(h) - (max_z - min_z) * sc) * 0.5
	var to_px := func(x: float, z: float) -> Vector2i: return Vector2i(int(ox + (x - min_x) * sc), int(oy + (z - min_z) * sc))

	for r in roads:
		var a: Vector2i = to_px.call(float(r["a"][0]), float(r["a"][1]))
		var c: Vector2i = to_px.call(float(r["b"][0]), float(r["b"][1]))
		var rc := String(r["road_class"])
		var col := Color(0.72, 0.62, 0.34) if rc == "primary_street" else (Color(0.50, 0.52, 0.56) if rc in ["secondary_street", "residential_street"] else Color(0.28, 0.24, 0.24))
		_draw_line(img, a, c, col, 2 if rc != "alley" else 1)

	for b in bldgs:
		var pts: Array = b.get("pts_xz_world", [])
		var roles: Array = b.get("edge_roles", [])
		var n := pts.size()
		for i in range(n):
			var a: Vector2i = to_px.call(float(pts[i][0]), float(pts[i][1]))
			var c: Vector2i = to_px.call(float(pts[(i + 1) % n][0]), float(pts[(i + 1) % n][1]))
			var role := String(roles[i]) if i < roles.size() else "exposed_side"
			var col := Color(0.20, 0.92, 0.45) if role == "front_primary" else (Color(0.20, 0.78, 0.95) if role == "front_secondary" else (Color(0.95, 0.28, 0.42) if role == "party_wall" else Color(0.70, 0.72, 0.76)))
			_draw_line(img, a, c, col, 2)
		var conf := float(b.get("front_confidence", 0.5))
		var cc := Color(0.20, 0.92, 0.45) if conf >= 0.80 else (Color(0.95, 0.82, 0.20) if conf >= 0.55 else Color(0.95, 0.28, 0.25))
		var cpt: Vector2i = to_px.call(float(b["world_cx"]), float(b["world_cz"]))
		_draw_disc(img, cpt, 3, cc)
	img.save_png(out_path)

func _save_grid(imgs: Array[Image], cols: int, rows: int, out_w: int, out_h: int, path: String) -> void:
	var sheet := Image.create(out_w, out_h, false, Image.FORMAT_RGBA8)
	var cw := int(out_w / cols); var ch := int(out_h / rows)
	for i in range(mini(imgs.size(), cols * rows)):
		var copy: Image = imgs[i].duplicate()
		copy.resize(cw, ch, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(copy, Rect2i(0, 0, cw, ch), Vector2i((i % cols) * cw, int(i / cols) * ch))
	sheet.save_png(path)

func _draw_disc(img: Image, c: Vector2i, r: int, col: Color) -> void:
	var w := img.get_width(); var h := img.get_height()
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var px := c.x + dx; var py := c.y + dy
				if px >= 0 and px < w and py >= 0 and py < h: img.set_pixel(px, py, col)

func _draw_line(img: Image, a: Vector2i, b: Vector2i, col: Color, thick: int) -> void:
	var w := img.get_width(); var h := img.get_height()
	var steps := maxi(1, maxi(absi(b.x - a.x), absi(b.y - a.y)))
	var r := int(thick / 2)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var px := int(round(lerpf(float(a.x), float(b.x), t)))
		var py := int(round(lerpf(float(a.y), float(b.y), t)))
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var xx := px + dx; var yy := py + dy
				if xx >= 0 and xx < w and yy >= 0 and yy < h: img.set_pixel(xx, yy, col)

func _capture_frame(vp: Viewport, warmup: int) -> Image:
	for _w in range(warmup): await process_frame
	return vp.get_texture().get_image()

func _make_box(pos: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm; mi.position = pos
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.roughness = 0.94; mi.material_override = m; return mi

func _clear_children(node: Node) -> void:
	for ch in node.get_children(): node.remove_child(ch); ch.free()

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var p: Variant = JSON.parse_string(f.get_as_text()); f.close()
	return p if typeof(p) == TYPE_DICTIONARY else {}
