extends SceneTree
## Phase 2 Validation, Uncapped Performance Benchmark & Visual Review Generator.
## Keeps Phase 1 untouched for matched before/after comparison.
## Outputs to outputs/church_hill_pilot_v2/:
##   - validation_report_v2.json
##   - renders/frontage_orientation_map.png
##   - renders/before_after_pilot_10.png
##   - renders/v2_street_overview.png
##   - renders/v2_corner_property.png
##   - renders/v2_narrow_rowhouse.png
##   - renders/v2_rear_alley.png
##   - renders/walkthrough_01.png .. walkthrough_04.png
##   - renders/v2_walkthrough_strip.png

const KitV1 := preload("res://tools/church_hill_component_kit.gd")
const GenV1 := preload("res://tools/church_hill_building_generator.gd")
const KitV2 := preload("res://tools/church_hill_component_kit_v2.gd")
const GenV2 := preload("res://tools/church_hill_building_generator_v2.gd")

const RENDER_W := 1280
const RENDER_H := 720
const WARMUP_FRAMES := 10
const BENCH_FRAMES := 40

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# Attempt to disable VSync and frame rate caps for meaningful uncapped benchmarks
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var actual_vsync := DisplayServer.window_get_vsync_mode()

	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var v1_path := repo_root.path_join("data/church_hill_pilot_10.json")
	var v2_path := repo_root.path_join("data/church_hill_pilot_v2.json")
	var bench_path := repo_root.path_join("data/church_hill_bench_500.json")
	var out_dir := repo_root.path_join("outputs/church_hill_pilot_v2")
	var render_dir := out_dir.path_join("renders")
	DirAccess.make_dir_recursive_absolute(render_dir)

	var v1_data := _load_json(v1_path)
	var v2_data := _load_json(v2_path)
	var bench_data := _load_json(bench_path)
	var v1_bldgs: Array = v1_data.get("buildings", [])
	var v2_bldgs: Array = v2_data.get("buildings", [])
	var bench_bldgs: Array = bench_data.get("buildings", [])
	var map_roads: Array = v2_data.get("map_roads", [])

	var mats_v1 := KitV1.create_shared_materials()
	var mats_v2 := KitV2.create_shared_materials()

	# 1. Determinism verification on CH-01 v2
	var spec0: Dictionary = v2_bldgs[0]
	var da := GenV2.generate(spec0, mats_v2, 0)
	var db := GenV2.generate(spec0, mats_v2, 0)
	var det_ok := (
		int(da.get_meta("triangles")) == int(db.get_meta("triangles"))
		and int(da.get_meta("vertices")) == int(db.get_meta("vertices"))
		and int(da.get_meta("materials")) == int(db.get_meta("materials"))
	)
	da.free()
	db.free()

	# 2. Generate Top-Down Frontage Orientation Diagnostic Map (no 3D viewport needed)
	var map_path := render_dir.path_join("frontage_orientation_map.png")
	_render_orientation_map(v2_bldgs, map_roads, map_path)

	# 3. Setup shared 3D viewport & environment for renders + benchmarks
	var vp := get_root()
	vp.size = Vector2i(RENDER_W, RENDER_H)
	var stage := Node3D.new()
	stage.name = "Phase2ValidationStage"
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
		var sky_mat := ProceduralSkyMaterial.new()
		sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.58
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, 34.0, 0.0)
	sun.light_energy = 1.48
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	stage.add_child(sun)

	var ground := _make_ground_plane(Vector3(95.0, -0.1, 15.0), Vector3(480.0, 0.2, 480.0), Color(0.28, 0.29, 0.30))
	stage.add_child(ground)
	var walk := _make_ground_plane(Vector3(95.0, 0.02, 7.0), Vector3(260.0, 0.14, 14.0), Color(0.68, 0.66, 0.62))
	stage.add_child(walk)

	var cam := Camera3D.new()
	cam.fov = 52.0
	cam.current = true
	stage.add_child(cam)

	var dynamic_root := Node3D.new()
	dynamic_root.name = "DynamicContent"
	stage.add_child(dynamic_root)

	# 4. Render Phase 1 pilot 10 row for matched Before/After left panel
	_clear_children(dynamic_root)
	var cur_x := 0.0
	for i in range(v1_bldgs.size()):
		var sb: Dictionary = v1_bldgs[i]
		var n1 := GenV1.generate(sb, mats_v1, 0)
		var nrm := _longest_edge_normal(sb.get("pts_xz_local", []))
		var h := Node3D.new()
		h.position = Vector3(cur_x, 0.0, 0.0)
		h.rotation.y = -atan2(nrm.x, nrm.y)
		h.add_child(n1)
		dynamic_root.add_child(h)
		cur_x += 22.0
	cam.look_at_from_position(Vector3(98.0, 24.0, 84.0), Vector3(98.0, 4.5, 0.0), Vector3.UP)
	var img_before := await _capture_frame(vp, WARMUP_FRAMES)

	# 5. Render Phase 2 pilot 10 row for matched Before/After right panel + street overview + walkthrough
	_clear_children(dynamic_root)
	var pilot10_v2: Array = []
	var showcase_map: Dictionary = {}
	for b in v2_bldgs:
		if String(b.get("group", "")) == "pilot_10":
			pilot10_v2.append(b)
		else:
			showcase_map[String(b.get("id", ""))] = b

	var per_bldg_stats: Array = []
	cur_x = 0.0
	for i in range(pilot10_v2.size()):
		var sb: Dictionary = pilot10_v2[i]
		var n0 := GenV2.generate(sb, mats_v2, 0)
		var n1 := GenV2.generate(sb, mats_v2, 1)
		var n2 := GenV2.generate(sb, mats_v2, 2)
		per_bldg_stats.append({
			"id": sb["id"],
			"label": sb["label"],
			"osm_id": int(sb["osm_id"]),
			"front_edge_idx": int(sb["front_edge_idx"]),
			"front_edge_len_m": float(sb["front_edge_len_m"]),
			"front_confidence": float(sb["front_confidence"]),
			"front_road_name": sb["front_road_name"],
			"is_corner": bool(sb["is_corner"]),
			"party_wall_edges": sb["party_wall_edges"],
			"eave_height_m": float(sb["eave_height_m"]),
			"max_roof_height_m": float(sb["max_roof_height_m"]),
			"height_source": sb["height_source"],
			"roof_shape": sb["roof_shape"],
			"lod0_tris": int(n0.get_meta("triangles")),
			"lod1_tris": int(n1.get_meta("triangles")),
			"lod2_tris": int(n2.get_meta("triangles")),
		})
		n1.free(); n2.free()

		var fn: Array = sb["front_normal"]
		var h := Node3D.new()
		h.position = Vector3(cur_x, 0.0, 0.0)
		h.rotation.y = -atan2(float(fn[0]), float(fn[1]))
		h.add_child(n0)
		dynamic_root.add_child(h)
		cur_x += 22.0

	cam.look_at_from_position(Vector3(98.0, 24.0, 84.0), Vector3(98.0, 4.5, 0.0), Vector3.UP)
	var img_after := await _capture_frame(vp, WARMUP_FRAMES)
	img_after.save_png(render_dir.path_join("v2_street_overview.png"))

	# Stitch side-by-side before/after sheet (2560x720)
	var ba := Image.create(RENDER_W * 2, RENDER_H, false, Image.FORMAT_RGBA8)
	ba.blit_rect(img_before, Rect2i(0, 0, RENDER_W, RENDER_H), Vector2i(0, 0))
	ba.blit_rect(img_after, Rect2i(0, 0, RENDER_W, RENDER_H), Vector2i(RENDER_W, 0))
	# White vertical divider
	for y in range(RENDER_H):
		for dx in range(-2, 3):
			ba.set_pixel(RENDER_W + dx, y, Color.WHITE)
	ba.save_png(render_dir.path_join("before_after_pilot_10.png"))

	# 4-frame street-level walkthrough along the upgraded pilot 10 row
	var wt_imgs: Array[Image] = []
	var wt_xs := [10.0, 52.0, 108.0, 162.0]
	for wi in range(wt_xs.size()):
		var cx := float(wt_xs[wi])
		cam.look_at_from_position(Vector3(cx, 3.2, 23.0), Vector3(cx + 12.0, 4.2, 0.0), Vector3.UP)
		var wimg := await _capture_frame(vp, 6)
		wimg.save_png(render_dir.path_join("walkthrough_0%d.png" % (wi + 1)))
		wt_imgs.append(wimg)
	# Contact strip (2x2 grid at 1280x720)
	var strip := Image.create(RENDER_W, RENDER_H, false, Image.FORMAT_RGBA8)
	var hw := int(RENDER_W / 2)
	var hh := int(RENDER_H / 2)
	for wi in range(wt_imgs.size()):
		var sc: Image = wt_imgs[wi].duplicate()
		sc.resize(hw, hh, Image.INTERPOLATE_BILINEAR)
		var ox := (wi % 2) * hw
		var oy := int(wi / 2) * hh
		strip.blit_rect(sc, Rect2i(0, 0, hw, hh), Vector2i(ox, oy))
	strip.save_png(render_dir.path_join("v2_walkthrough_strip.png"))

	# 6. Targeted Showcases: Corner Property, Narrow Rowhouse, Rear Alley
	if showcase_map.has("CORNER-01"):
		_clear_children(dynamic_root)
		var cs: Dictionary = showcase_map["CORNER-01"]
		var cn := GenV2.generate(cs, mats_v2, 0)
		var cfn: Array = cs["front_normal"]
		var ch := Node3D.new()
		ch.rotation.y = -atan2(float(cfn[0]), float(cfn[1]))
		ch.add_child(cn)
		dynamic_root.add_child(ch)
		cam.look_at_from_position(Vector3(24.0, 8.5, 24.0), Vector3(0.0, 4.8, 0.0), Vector3.UP)
		(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v2_corner_property.png"))

	if showcase_map.has("ROW-01"):
		_clear_children(dynamic_root)
		var rs: Dictionary = showcase_map["ROW-01"]
		var rn := GenV2.generate(rs, mats_v2, 0)
		var rfn: Array = rs["front_normal"]
		var rh := Node3D.new()
		rh.rotation.y = -atan2(float(rfn[0]), float(rfn[1]))
		rh.add_child(rn)
		dynamic_root.add_child(rh)
		cam.look_at_from_position(Vector3(16.0, 6.2, 20.0), Vector3(0.0, 4.5, 0.0), Vector3.UP)
		(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v2_narrow_rowhouse.png"))

	if showcase_map.has("ALLEY-01"):
		_clear_children(dynamic_root)
		var al_s: Dictionary = showcase_map["ALLEY-01"]
		var an := GenV2.generate(al_s, mats_v2, 0)
		var afn: Array = al_s["front_normal"]
		var ah := Node3D.new()
		ah.rotation.y = -atan2(float(afn[0]), float(afn[1]))
		ah.add_child(an)
		dynamic_root.add_child(ah)
		# Camera positioned behind the building (-Z) looking at rear elevation
		cam.look_at_from_position(Vector3(-12.0, 5.2, -22.0), Vector3(0.0, 4.2, 0.0), Vector3.UP)
		(await _capture_frame(vp, WARMUP_FRAMES)).save_png(render_dir.path_join("v2_rear_alley.png"))

	# 7. Uncapped Scaling Benchmarks: 10, 50, 200, 500 buildings (individual vs consolidated batch)
	walk.visible = false
	var bench_results: Array = []
	for count in [10, 50, 200, 500]:
		for batched in [false, true]:
			var res := await _run_benchmark(vp, dynamic_root, cam, bench_bldgs, count, batched, mats_v2)
			bench_results.append(res)
			print("BENCH n=%d batched=%s gen=%dms draws=%d prims=%d p50=%.2fms p95=%.2fms p99=%.2fms mem_mb=%.1f" % [
				count, str(batched), int(res["gen_time_ms"]),
				int(res["draw_calls"]), int(res["primitives"]),
				float(res["p50_ms"]), float(res["p95_ms"]), float(res["p99_ms"]),
				float(res["static_mem_mb"])
			])

	var report := {
		"timestamp_utc": Time.get_datetime_string_from_system(true, false),
		"renderer": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"vsync_requested": "VSYNC_DISABLED",
		"vsync_actual_mode": actual_vsync,
		"engine_max_fps": Engine.max_fps,
		"determinism_pass": det_ok,
		"shared_material_count": mats_v2.size(),
		"estimated_shared_texture_memory_mb": snappedf(float(KitV2.estimate_texture_memory_bytes()) / (1024.0 * 1024.0), 0.01),
		"ground_elevation_source": v2_data.get("ground_elevation_source", ""),
		"lidar_reference_note": v2_data.get("lidar_reference_note", ""),
		"pilot_10_v2": per_bldg_stats,
		"benchmarks": bench_results,
	}
	var rf := FileAccess.open(out_dir.path_join("validation_report_v2.json"), FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "  "))
	rf.close()

	print("PHASE2_VALIDATION_DONE determinism=%s vsync_mode=%d" % [str(det_ok), actual_vsync])
	quit(0 if det_ok else 2)

func _run_benchmark(vp: Viewport, root: Node3D, cam: Camera3D, pool: Array, count: int, batched: bool, shared_mats: Dictionary) -> Dictionary:
	_clear_children(root)
	var t_gen0 := Time.get_ticks_usec()
	var nodes: Array = []
	var cols := int(ceil(sqrt(float(count))))
	var spacing := 22.0
	var half_span := float(cols) * spacing * 0.5
	var lod_counts := [0, 0, 0]
	var total_tris := 0

	for i in range(mini(count, pool.size())):
		var sb: Dictionary = pool[i]
		# Realistic LOD distribution: 20% LOD0 (near), 35% LOD1 (mid), 45% LOD2 (far)
		var lod := 0 if count <= 10 else (0 if i < int(count * 0.20) else (1 if i < int(count * 0.55) else 2))
		lod_counts[lod] += 1
		var bn := GenV2.generate(sb, shared_mats, lod)
		var gx := (float(i % cols) * spacing) - half_span
		var gz := (float(int(i / cols)) * spacing) - half_span
		bn.position = Vector3(gx, 0.0, gz)
		total_tris += int(bn.get_meta("triangles"))
		nodes.append(bn)

	if batched:
		var batch_node := GenV2.consolidate_batch(nodes, shared_mats, "Batch_%d" % count)
		for bn in nodes:
			bn.free()
		root.add_child(batch_node)
	else:
		for bn in nodes:
			root.add_child(bn)
	var gen_ms := float(Time.get_ticks_usec() - t_gen0) / 1000.0

	var cam_dist := maxf(70.0, half_span * 1.45)
	cam.look_at_from_position(Vector3(0.0, cam_dist * 0.42, cam_dist), Vector3(0.0, 4.0, 0.0), Vector3.UP)
	for _w in range(WARMUP_FRAMES):
		await process_frame

	var frame_ms: Array[float] = []
	var draw_calls := 0
	var prims := 0
	for _s in range(BENCH_FRAMES):
		var t0 := Time.get_ticks_usec()
		await process_frame
		frame_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		draw_calls = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

	frame_ms.sort()
	var p50 := frame_ms[int(frame_ms.size() * 0.50)]
	var p95 := frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.95))]
	var p99 := frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.99))]
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	return {
		"building_count": count,
		"batched": batched,
		"mode": "consolidated_batch" if batched else "individual_nodes",
		"lod_distribution": {"lod0": lod_counts[0], "lod1": lod_counts[1], "lod2": lod_counts[2]},
		"total_triangles": total_tris,
		"gen_time_ms": snappedf(gen_ms, 0.1),
		"draw_calls": draw_calls,
		"primitives": prims,
		"p50_ms": snappedf(p50, 0.01),
		"p95_ms": snappedf(p95, 0.01),
		"p99_ms": snappedf(p99, 0.01),
		"static_mem_mb": snappedf(mem_mb, 0.1),
		"video_mem_mb": snappedf(vram_mb, 0.1),
	}

func _render_orientation_map(bldgs: Array, roads: Array, out_path: String) -> void:
	var w := 1280
	var h := 960
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.11, 0.13, 0.16))

	var min_x := 99999.0; var max_x := -99999.0
	var min_z := 99999.0; var max_z := -99999.0
	for b in bldgs:
		for p in b.get("pts_xz_world", []):
			min_x = minf(min_x, float(p[0])); max_x = maxf(max_x, float(p[0]))
			min_z = minf(min_z, float(p[1])); max_z = maxf(max_z, float(p[1]))
	var pad := 45.0
	min_x -= pad; max_x += pad; min_z -= pad; max_z += pad
	var sx := float(w - 60) / maxf(1.0, max_x - min_x)
	var sz := float(h - 60) / maxf(1.0, max_z - min_z)
	var sc := minf(sx, sz)
	var ox := (float(w) - (max_x - min_x) * sc) * 0.5
	var oy := (float(h) - (max_z - min_z) * sc) * 0.5

	var to_px := func(x: float, z: float) -> Vector2i:
		return Vector2i(int(ox + (x - min_x) * sc), int(oy + (z - min_z) * sc))

	# Draw road segments
	for r in roads:
		var a: Array = r["a"]
		var b_pt: Array = r["b"]
		var rc := String(r["road_class"])
		var col := Color(0.28, 0.30, 0.34)
		var thick := 1
		if rc == "primary_street": col = Color(0.75, 0.65, 0.35); thick = 3
		elif rc == "secondary_street": col = Color(0.58, 0.58, 0.62); thick = 2
		elif rc == "residential_street": col = Color(0.42, 0.44, 0.48); thick = 2
		elif rc == "alley": col = Color(0.28, 0.24, 0.24); thick = 1
		_draw_line(img, to_px.call(float(a[0]), float(a[1])), to_px.call(float(b_pt[0]), float(b_pt[1])), col, thick)

	# Draw building footprints + edge roles + frontage arrows + confidence dots
	for b in bldgs:
		var pts: Array = b.get("pts_xz_world", [])
		var roles: Array = b.get("edge_roles", [])
		var n := pts.size()
		if n < 3: continue
		for i in range(n):
			var p0: Array = pts[i]
			var p1: Array = pts[(i + 1) % n]
			var a: Vector2i = to_px.call(float(p0[0]), float(p0[1]))
			var c: Vector2i = to_px.call(float(p1[0]), float(p1[1]))
			var role := String(roles[i]) if i < roles.size() else "exposed_side"
			var col := Color(0.75, 0.78, 0.82)
			var thick := 2
			if role == "front_primary": col = Color(0.20, 0.92, 0.45); thick = 4
			elif role == "front_secondary": col = Color(0.20, 0.78, 0.95); thick = 3
			elif role == "party_wall": col = Color(0.95, 0.28, 0.42); thick = 3
			elif role == "rear": col = Color(0.95, 0.68, 0.25); thick = 2
			_draw_line(img, a, c, col, thick)

			# Outward arrow on primary & secondary street-facing edges
			if role == "front_primary" or role == "front_secondary":
				var mid: Vector2i = (a + c) / 2
				var dx := float(p1[0]) - float(p0[0])
				var dz := float(p1[1]) - float(p0[1])
				var l := maxf(0.01, sqrt(dx * dx + dz * dz))
				var nx := dz / l
				var nz := -dx / l
				var tip := Vector2i(mid.x + int(nx * 24.0), mid.y + int(nz * 24.0))
				_draw_line(img, mid, tip, col, 3)
				_draw_disc(img, tip, 4, col)

		var conf := float(b.get("front_confidence", 0.5))
		var c_col := Color(0.20, 0.92, 0.45) if conf >= 0.80 else (Color(0.95, 0.82, 0.20) if conf >= 0.55 else Color(0.95, 0.30, 0.25))
		var cpt: Vector2i = to_px.call(float(b["world_cx"]), float(b["world_cz"]))
		_draw_disc(img, cpt, 6, c_col)

	# Legend bar (color swatches top-left)
	var legend_cols := [
		Color(0.20, 0.92, 0.45), # primary front / high conf
		Color(0.20, 0.78, 0.95), # secondary corner front
		Color(0.95, 0.28, 0.42), # blank party wall
		Color(0.95, 0.68, 0.25), # rear elevation
		Color(0.75, 0.65, 0.35), # primary street centerline
	]
	for li in range(legend_cols.size()):
		for yy in range(18 + li * 22, 32 + li * 22):
			for xx in range(18, 42):
				img.set_pixel(xx, yy, legend_cols[li])

	img.save_png(out_path)

func _draw_disc(img: Image, c: Vector2i, r: int, col: Color) -> void:
	var w := img.get_width(); var h := img.get_height()
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var px := c.x + dx; var py := c.y + dy
				if px >= 0 and px < w and py >= 0 and py < h:
					img.set_pixel(px, py, col)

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
				if xx >= 0 and xx < w and yy >= 0 and yy < h:
					img.set_pixel(xx, yy, col)

func _capture_frame(vp: Viewport, warmup: int) -> Image:
	for _w in range(warmup):
		await process_frame
	return vp.get_texture().get_image()

func _make_ground_plane(pos: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.92
	mi.material_override = m
	return mi

func _clear_children(node: Node) -> void:
	for ch in node.get_children():
		node.remove_child(ch)
		ch.free()

func _longest_edge_normal(pts_raw: Array) -> Vector2:
	var poly := PackedVector2Array()
	for p in pts_raw:
		poly.append(Vector2(float(p[0]), float(p[1])))
	if poly.size() < 3: return Vector2(0, 1)
	var area := 0.0
	for i in range(poly.size()):
		area += poly[i].x * poly[(i + 1) % poly.size()].y - poly[(i + 1) % poly.size()].x * poly[i].y
	if area < 0.0: poly.reverse()
	var best_len := 0.0
	var best_nrm := Vector2(0, 1)
	for i in range(poly.size()):
		var e := poly[(i + 1) % poly.size()] - poly[i]
		var l := e.length()
		if l > best_len:
			best_len = l
			best_nrm = Vector2(e.y, -e.x) / l
	return best_nrm

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var p: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return p if typeof(p) == TYPE_DICTIONARY else {}
