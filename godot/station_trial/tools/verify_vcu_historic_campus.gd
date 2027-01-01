extends SceneTree
## Independent live cooked-city validation, matched uncapped performance benchmark,
## overlap/collision check suite, and continuous E Broad–College–E Marshall Street
## walkthrough for the combined VCU Historic Campus detail candidate:
##   - Monumental Church (GIS ID 224530979, fc34c2e)
##   - Egyptian Building (GIS ID 224530980, e8bebc2)
##
## Usage:
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
##     -s res://tools/verify_vcu_historic_campus.gd --rendering-driver opengl3 \
##     --resolution 1280x720 -- --mode=before
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
##     -s res://tools/verify_vcu_historic_campus.gd --rendering-driver opengl3 \
##     --resolution 1280x720 -- --mode=after --walkthrough

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const BASE_OUT := "res://outputs/vcu_historic_campus_detail"

var _mode := "after"
var _walkthrough := false
var _pass := 0
var _fail := 0
var _checks: Array[Dictionary] = []

func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.substr(7)
		elif arg == "--walkthrough":
			_walkthrough = true
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	_checks.append({"label": label, "pass": ok, "detail": detail})
	if ok:
		_pass += 1
		print("[PASS] %s %s" % [label, detail])
	else:
		_fail += 1
		printerr("[FAIL] %s %s" % [label, detail])


func _wait_frames(n: int = 8) -> void:
	for _i in n:
		await process_frame


func _wait_physics(n: int = 6) -> void:
	for _i in n:
		await physics_frame


func _percentile(sorted_arr: Array[float], p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * sorted_arr.size())) - 1, 0, sorted_arr.size() - 1)
	return sorted_arr[idx]


func _bench_uncapped(samples: int = 48, warmup: int = 16) -> Dictionary:
	await _wait_frames(warmup)
	var dts: Array[float] = []
	var dcs: Array[float] = []
	var prims: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in samples:
		await process_frame
		var now_us := Time.get_ticks_usec()
		dts.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
		dcs.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		prims.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
	dts.sort()
	var sum_t := 0.0
	var sum_dc := 0.0
	var sum_p := 0.0
	for v in dts: sum_t += v
	for v in dcs: sum_dc += v
	for v in prims: sum_p += v
	var n := maxf(float(dts.size()), 1.0)
	var avg_ms := sum_t / n
	return {
		"samples": dts.size(),
		"avg_ms": snappedf(avg_ms, 0.01),
		"fps_avg": snappedf(1000.0 / maxf(avg_ms, 0.001), 0.1),
		"p50_ms": snappedf(_percentile(dts, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(dts, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(dts, 0.99), 0.01),
		"max_ms": snappedf(dts[dts.size() - 1], 0.01),
		"avg_draw_calls": snappedf(sum_dc / n, 0.1),
		"avg_primitives": int(round(sum_p / n)),
		"static_mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
	}


func _count_landmark_stats(n: Node) -> Dictionary:
	var meshes := 0
	var tris := 0
	var cols := 0
	var omnis := 0
	var shadowed_omnis := 0
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.mesh != null:
			meshes += 1
			var m: Mesh = cur.mesh
			for si in m.get_surface_count():
				var arr := m.surface_get_arrays(si)
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
					if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null and arr[Mesh.ARRAY_INDEX].size() > 0:
						tris += int(arr[Mesh.ARRAY_INDEX].size() / 3)
					else:
						tris += int(arr[Mesh.ARRAY_VERTEX].size() / 3)
		elif cur is CollisionShape3D:
			cols += 1
		elif cur is OmniLight3D:
			omnis += 1
			if cur.shadow_enabled:
				shadowed_omnis += 1
		for ch in cur.get_children():
			stack.append(ch)
	return {
		"draw_meshes": meshes,
		"triangles": tris,
		"collision_shapes": cols,
		"omnis": omnis,
		"shadowed_omnis": shadowed_omnis,
	}


func _load_site(id_num: int) -> Dictionary:
	var path := ProjectSettings.globalize_path("res://").path_join("../../data/vcu_health_campus_buildings.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		for b_var in parsed.get("buildings", []):
			if b_var is Dictionary and int(b_var.get("id", -1)) == id_num:
				return b_var
	return {}


func _egypt_frame(site: Dictionary) -> Transform3D:
	var y_avg := float(site.get("y_avg", 38.55))
	var pts: Array = site.get("pts", [])
	var a := Vector3(float(pts[0][0]), y_avg, float(pts[0][1]))
	var b := Vector3(float(pts[4][0]), y_avg, float(pts[4][1]))
	var axis := a.direction_to(b)
	var basis := Basis(axis, Vector3.UP, axis.cross(Vector3.UP))
	return Transform3D(basis, (a + b) * 0.5 + basis.z * 9.48)


func _save_shot(out_dir: String, fname: String) -> void:
	await _wait_frames(8)
	var img := root.get_texture().get_image()
	var full := ProjectSettings.globalize_path(out_dir.path_join(fname))
	var err := img.save_png(full)
	_check("shot_" + fname, err == OK, full if err != OK else "")


func _run() -> void:
	# Truly uncapped frame timing for apples-to-apples live-city perf comparison
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var out_dir := BASE_OUT.path_join(_mode)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	var t0 := Time.get_ticks_usec()
	var packed := load(CITY_SCENE) as PackedScene
	_check("city_scene_loaded", packed != null, CITY_SCENE)
	if packed == null:
		quit(1)
		return
	var city := packed.instantiate()
	root.add_child(city)
	current_scene = city
	await _wait_frames(20)
	await _wait_physics(10)
	var load_ms := (Time.get_ticks_usec() - t0) / 1000.0

	# Move player vehicle near campus midpoint so all landmark streamers settle naturally
	var truck := city.find_child("Truck", true, false) as Node3D
	var campus_mid := Vector3(-698.0, 40.5, -854.0)
	if truck != null:
		truck.global_position = campus_mid
		if truck is RigidBody3D:
			var rb := truck as RigidBody3D
			rb.linear_velocity = Vector3.ZERO
			rb.angular_velocity = Vector3.ZERO
	await _wait_physics(90)
	await _wait_frames(30)

	# Hide HUD layers for unobstructed visual review captures
	for ch in city.get_children():
		if ch is CanvasLayer:
			ch.visible = false

	var vcu := city.get_node_or_null("VCUHealthCampus")
	_check("vcu_campus_mounted", vcu != null)
	if vcu == null:
		quit(1)
		return

	var mon_count := 0
	var egy_count := 0
	var wick_count := 0
	var mon_node: Node = null
	var egy_node: Node = null
	for ch in vcu.get_children():
		if ch.name == "MonumentalChurchStreamer_224530979":
			mon_count += 1
			mon_node = ch
		elif ch.name == "EgyptianBuilding":
			egy_count += 1
			egy_node = ch
		elif ch.name == "WickhamHouseStreamer_224601769":
			wick_count += 1

	_check("monumental_count_1", mon_count == 1, "count=%d" % mon_count)
	_check("egyptian_count_1", egy_count == 1, "count=%d" % egy_count)
	_check("wickham_intact_1", wick_count == 1, "count=%d" % wick_count)

	var mon_stats := _count_landmark_stats(mon_node)
	var egy_stats := _count_landmark_stats(egy_node)
	print("[STATS][%s][monumental] %s" % [_mode, JSON.stringify(mon_stats)])
	print("[STATS][%s][egyptian] %s" % [_mode, JSON.stringify(egy_stats)])
	_check("monumental_zero_shadowed_omnis", int(mon_stats["shadowed_omnis"]) == 0, "omnis=%d" % int(mon_stats["omnis"]))
	_check("egyptian_zero_shadowed_omnis", int(egy_stats["shadowed_omnis"]) == 0, "omnis=%d" % int(egy_stats["omnis"]))

	var egy_site := _load_site(224530980)
	var eframe := _egypt_frame(egy_site)

	var cam := Camera3D.new()
	cam.near = 0.25
	cam.far = 1600.0
	city.add_child(cam)
	cam.make_current()

	var views: Array[Dictionary] = [
		{
			"file": "01_broad_both_hero.png",
			"name": "Broad_Both_Hero",
			"pos": Vector3(-692.0, 46.5, -802.0),
			"target": Vector3(-700.0, 46.5, -854.0),
			"fov": 58.0,
		},
		{
			"file": "02_college_corridor.png",
			"name": "College_Corridor",
			"pos": Vector3(-691.5, 42.0, -834.0),
			"target": Vector3(-696.0, 47.0, -866.0),
			"fov": 60.0,
		},
		{
			"file": "03_marshall_egyptian.png",
			"name": "Marshall_Egyptian",
			"pos": eframe * Vector3(14.0, 5.2, -26.5),
			"target": eframe * Vector3(-2.0, 9.5, -6.0),
			"fov": 58.0,
		},
		{
			"file": "04_monumental_portico_steps.png",
			"name": "Monumental_Portico_Steps",
			"pos": Vector3(-730.0, 42.5, -818.0),
			"target": Vector3(-715.2, 44.5, -839.9),
			"fov": 56.0,
		},
		{
			"file": "05_egyptian_portico_fence.png",
			"name": "Egyptian_Portico_Fence",
			"pos": eframe * Vector3(29.0, 4.2, -4.5),
			"target": eframe * Vector3(12.5, 9.0, 0.0),
			"fov": 58.0,
		},
		{
			"file": "06_campus_aerial_rooflines.png",
			"name": "Campus_Aerial_Rooflines",
			"pos": Vector3(-652.0, 88.0, -804.0),
			"target": Vector3(-698.0, 47.0, -854.0),
			"fov": 54.0,
		},
	]

	var view_perf := {}
	for v in views:
		cam.global_position = v["pos"]
		cam.fov = float(v["fov"])
		cam.look_at(v["target"], Vector3.UP)
		var p := await _bench_uncapped(48, 16)
		view_perf[v["name"]] = p
		await _save_shot(out_dir, String(v["file"]))
		print("[PERF][%s] %s: %.2f ms (p95 %.2f, p99 %.2f) / %.1f fps / %.1f dc / %d prims" % [
			_mode, v["name"], p["avg_ms"], p["p95_ms"], p["p99_ms"], p["fps_avg"], p["avg_draw_calls"], p["avg_primitives"]
		])

	# Targeted live-city collision, clearance & sidewalk checks
	var space := root.world_3d.direct_space_state
	await _wait_physics(8)

	# Egyptian Building core, pylon, columns & clear east portico entry
	var hit_egy_core := space.intersect_ray(PhysicsRayQueryParameters3D.create(eframe * Vector3(0.0, 9.0, -14.0), eframe * Vector3(0.0, 9.0, 0.0)))
	_check("egyptian_core_wall_solid", not hit_egy_core.is_empty(), str(hit_egy_core.get("position", "none")))

	var hit_egy_portico := space.intersect_ray(PhysicsRayQueryParameters3D.create(eframe * Vector3(19.0, 2.8, 0.0), eframe * Vector3(12.5, 2.8, 0.0)))
	var pdist := (eframe * Vector3(19.0, 2.8, 0.0)).distance_to(hit_egy_portico.get("position", eframe * Vector3(19.0, 2.8, 0.0))) if not hit_egy_portico.is_empty() else 99.0
	_check("egyptian_gate_and_portico_clear", pdist > 4.0, "hit_dist=%.2fm" % pdist)

	# College St corridor clearance between Monumental Church & Egyptian Building
	var cor_a := Vector3(-695.0, 41.0, -848.0)
	var cor_b := Vector3(-691.0, 41.0, -860.0)
	var hit_cor := space.intersect_ray(PhysicsRayQueryParameters3D.create(cor_a, cor_b))
	_check("college_corridor_no_overlap", hit_cor.is_empty(), "hit=%s" % str(hit_cor.get("position", "clear")))

	# Sidewalk/ground hits around both landmarks
	for probe in [
		{"name": "ground_broad_st_south", "pos": Vector3(-725.0, 46.0, -822.0)},
		{"name": "ground_college_corridor", "pos": Vector3(-694.0, 46.0, -852.0)},
		{"name": "ground_marshall_st_north", "pos": eframe * Vector3(0.0, 8.0, -14.5)},
		{"name": "ground_egyptian_east_court", "pos": eframe * Vector3(20.5, 8.0, 0.0)},
	]:
		var wp: Vector3 = probe["pos"]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(wp, wp + Vector3.DOWN * 18.0))
		_check(String(probe["name"]), not hit.is_empty(), "y=%.2f" % (hit.get("position", Vector3.ZERO).y if not hit.is_empty() else -999.0))

	# Continuous E Broad -> College -> E Marshall Street walkthrough
	if _walkthrough:
		var walk_dir := BASE_OUT.path_join("walkthrough_frames")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(walk_dir))
		var keyframes: Array[Dictionary] = [
			{"pos": Vector3(-738.0, 41.8, -818.0), "tgt": Vector3(-715.2, 46.0, -839.9)}, # E Broad approach SW
			{"pos": Vector3(-722.0, 41.6, -822.0), "tgt": Vector3(-715.2, 45.0, -839.9)}, # Monumental SW portico
			{"pos": Vector3(-703.0, 41.6, -828.0), "tgt": Vector3(-692.0, 46.0, -858.0)}, # Turning onto College St
			{"pos": Vector3(-688.0, 41.4, -844.0), "tgt": Vector3(-680.8, 46.5, -867.6)}, # College St looking to Egyptian
			{"pos": eframe * Vector3(23.5, 2.8, 10.5), "tgt": eframe * Vector3(13.0, 8.0, 0.0)}, # Egyptian SE corner
			{"pos": eframe * Vector3(24.0, 2.6, 0.0), "tgt": eframe * Vector3(12.2, 6.2, 0.0)}, # Egyptian East portico & obelisks
			{"pos": eframe * Vector3(21.5, 2.8, -14.0), "tgt": eframe * Vector3(8.0, 8.0, -4.0)}, # Rounding onto E Marshall St
			{"pos": eframe * Vector3(0.0, 2.9, -18.5), "tgt": eframe * Vector3(0.0, 8.5, -6.0)}, # E Marshall north elevation
			{"pos": eframe * Vector3(-20.0, 3.0, -15.5), "tgt": Vector3(-715.2, 46.0, -839.9)}, # Looking back toward Monumental Church
		]
		var total_frames := 200
		var n_seg := keyframes.size() - 1
		for f in total_frames:
			var u := float(f) / float(total_frames - 1) * float(n_seg)
			var idx := mini(int(floor(u)), n_seg - 1)
			var t := u - float(idx)
			var s := t * t * (3.0 - 2.0 * t)
			var p: Vector3 = keyframes[idx]["pos"].lerp(keyframes[idx + 1]["pos"], s)
			var tg: Vector3 = keyframes[idx]["tgt"].lerp(keyframes[idx + 1]["tgt"], s)
			cam.global_position = p
			cam.fov = 58.0
			cam.look_at(tg, Vector3.UP)
			await _wait_frames(2)
			var img := root.get_texture().get_image()
			img.save_png(ProjectSettings.globalize_path(walk_dir.path_join("frame_%04d.png" % f)))
		print("[WALKTHROUGH] Saved %d frames to %s" % [total_frames, walk_dir])

	var report := {
		"mode": _mode,
		"city_load_ms": snappedf(load_ms, 0.1),
		"vsync": "disabled",
		"monumental": mon_stats,
		"egyptian": egy_stats,
		"views": view_perf,
		"checks_passed": _pass,
		"checks_failed": _fail,
		"checks": _checks,
	}
	var report_path := ProjectSettings.globalize_path(out_dir.path_join("report.json"))
	var fh := FileAccess.open(report_path, FileAccess.WRITE)
	fh.store_string(JSON.stringify(report, "  "))
	fh.close()
	print("[SUMMARY][%s] pass=%d fail=%d city_load_ms=%.1f report=%s" % [_mode, _pass, _fail, load_ms, report_path])
	quit(0 if _fail == 0 else 1)
