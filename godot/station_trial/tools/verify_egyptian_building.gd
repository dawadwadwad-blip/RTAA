extends SceneTree
## Multi-elevation verification, screenshot capture, walkthrough recording, and
## performance/collision harness for the Egyptian Building (GIS ID 224530980,
## 1223 E Marshall St, Richmond, VA).
##
## Uses the live cooked city (richmond_free_drive.tscn) automatically when
## res://assets/rva_gis/pilot/richmond_free_drive.tscn is available; otherwise
## builds an isolated studio stage at the exact GIS transform, lighting, and
## mean elevation (38.55 m) so verification stays fast and self-contained.
##
## Usage:
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
##     -s res://tools/verify_egyptian_building.gd -- --mode=before
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
##     -s res://tools/verify_egyptian_building.gd -- --mode=after --walkthrough

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const EGYPT_SCRIPT := "res://tools/egyptian_building.gd"
const BASE_OUT := "res://outputs/egyptian_building_detail"

var _mode := "after"
var _walkthrough := false
var _force_standalone := false
var _pass := 0
var _fail := 0
var _metrics: Dictionary = {}
var _checks: Array[Dictionary] = []

var _world: Node3D
var _egypt: Node3D
var _cam: Camera3D
var _space: PhysicsDirectSpaceState3D
var _frame_base := Transform3D.IDENTITY
var _live_city := false


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.substr(7)
		elif arg == "--walkthrough":
			_walkthrough = true
		elif arg == "--standalone":
			_force_standalone = true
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


func _wait_physics(n: int = 4) -> void:
	for _i in n:
		await physics_frame


func _save_shot(out_dir: String, fname: String) -> void:
	await _wait_frames(10)
	var img := root.get_texture().get_image()
	var full_path := ProjectSettings.globalize_path(out_dir.path_join(fname))
	var err := img.save_png(full_path)
	if err != OK:
		printerr("Failed to save %s (err=%d)" % [full_path, err])


func _load_site_dict() -> Dictionary:
	var path := ProjectSettings.globalize_path("res://").path_join("../../data/vcu_health_campus_buildings.json")
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		for b_var in parsed.get("buildings", []):
			if b_var is Dictionary and int(b_var.get("id", -1)) == 224530980:
				return b_var
	return {}


func _compute_building_frame(site: Dictionary) -> Transform3D:
	var y_avg := float(site.get("y_avg", 38.55))
	var pts: Array = site.get("pts", [])
	var a := Vector3(float(pts[0][0]), y_avg, float(pts[0][1]))
	var b := Vector3(float(pts[4][0]), y_avg, float(pts[4][1]))
	var axis := a.direction_to(b)
	var basis := Basis(axis, Vector3.UP, axis.cross(Vector3.UP))
	return Transform3D(basis, (a + b) * 0.5 + basis.z * 9.48)


func _measure_node(n: Node3D) -> Dictionary:
	var meshes := 0
	var tris := 0
	var verts := 0
	var cols := 0
	var shadowed_omnis := 0
	var mats := {}
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.mesh != null:
			meshes += 1
			var m: Mesh = cur.mesh
			for si in m.get_surface_count():
				var arr := m.surface_get_arrays(si)
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
					var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					verts += v.size()
					if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null and arr[Mesh.ARRAY_INDEX].size() > 0:
						tris += int(arr[Mesh.ARRAY_INDEX].size() / 3)
					else:
						tris += int(v.size() / 3)
				var mat: Material = cur.material_override if cur.material_override != null else m.surface_get_material(si)
				if mat != null:
					mats[mat.get_instance_id()] = true
		elif cur is CollisionShape3D:
			cols += 1
		elif cur is OmniLight3D and cur.shadow_enabled:
			shadowed_omnis += 1
		for ch in cur.get_children():
			stack.append(ch)
	return {
		"draw_meshes": meshes,
		"unique_materials": mats.size(),
		"triangles": tris,
		"vertices": verts,
		"collision_shapes": cols,
		"shadowed_omnis": shadowed_omnis,
	}


func _sample_perf(samples: int = 12) -> Dictionary:
	await _wait_frames(8)
	var dts: Array[float] = []
	var dcs: Array[float] = []
	var prims: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in samples:
		await process_frame
		var now_us := Time.get_ticks_usec()
		dts.append((now_us - prev_us) / 1000.0)
		prev_us = now_us
		dcs.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	dts.sort()
	var sum_dt := 0.0
	var sum_dc := 0.0
	var sum_pr := 0.0
	for v in dts: sum_dt += v
	for v in dcs: sum_dc += v
	for v in prims: sum_pr += v
	var avg_ms := sum_dt / maxf(1.0, float(dts.size()))
	return {
		"avg_ms": snappedf(avg_ms, 0.01),
		"p95_ms": snappedf(dts[int((dts.size() - 1) * 0.95)], 0.01),
		"avg_fps": snappedf(1000.0 / maxf(0.1, avg_ms), 0.1),
		"avg_draw_calls": snappedf(sum_dc / maxf(1.0, float(dcs.size())), 0.1),
		"avg_primitives": snappedf(sum_pr / maxf(1.0, float(prims.size())), 0.1),
	}


func _setup_studio_stage(site: Dictionary) -> void:
	_world = Node3D.new()
	_world.name = "EgyptianStudioStage"
	root.add_child(_world)
	current_scene = _world

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.50, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.80, 0.89)
	sky_mat.ground_horizon_color = Color(0.62, 0.60, 0.56)
	sky_mat.ground_bottom_color = Color(0.32, 0.34, 0.30)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)

	# Sun matching route_compare_egyptian.json light direction
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.05
	sun.light_color = Color(1.0, 0.96, 0.90)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.look_at_from_position(Vector3(-45.0, 72.0, -53.0), Vector3.ZERO, Vector3.UP)
	_world.add_child(sun)

	# Ground / grass / brick plaza slab aligned to building frame
	var plaza_body := StaticBody3D.new()
	plaza_body.transform = _frame_base.translated_local(Vector3(0.0, -0.5, 0.0))
	var plaza_col := CollisionShape3D.new()
	var plaza_box := BoxShape3D.new()
	plaza_box.size = Vector3(140.0, 1.0, 140.0)
	plaza_col.shape = plaza_box
	plaza_body.add_child(plaza_col)
	var plaza_mi := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(140.0, 1.0, 140.0)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.56, 0.51, 0.45)
	pmat.roughness = 0.92
	pm.material = pmat
	plaza_mi.mesh = pm
	plaza_body.add_child(plaza_mi)
	_world.add_child(plaza_body)

	# Build Egyptian Building directly
	_egypt = load(EGYPT_SCRIPT).new().build(site)
	_world.add_child(_egypt)


func _run() -> void:
	var out_dir := BASE_OUT.path_join(_mode)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var site := _load_site_dict()
	_check("site_record_loaded", not site.is_empty(), "id=224530980")
	_frame_base = _compute_building_frame(site)

	# Standalone cold build timing
	var t_build_start := Time.get_ticks_usec()
	var standalone: Node3D = load(EGYPT_SCRIPT).new().build(site)
	var standalone_ms := (Time.get_ticks_usec() - t_build_start) / 1000.0
	var standalone_stats := _measure_node(standalone)
	standalone_stats["cold_build_ms"] = snappedf(standalone_ms, 0.01)
	standalone.queue_free()
	print("[STATS][%s] %s" % [_mode, JSON.stringify(standalone_stats)])

	var load_ms := 0.0
	if not _force_standalone and ResourceLoader.exists(CITY_SCENE):
		_live_city = true
		var t0 := Time.get_ticks_usec()
		var packed := load(CITY_SCENE) as PackedScene
		var city := packed.instantiate()
		root.add_child(city)
		current_scene = city
		_world = city as Node3D
		await _wait_frames(20)
		await _wait_physics(10)
		# Move player vehicle near Egyptian Building so TerrainCollision streams in
		var truck := city.find_child("Truck", true, false) as Node3D
		if truck != null:
			truck.global_position = Vector3(-698.0, 40.5, -854.0)
			if truck is RigidBody3D:
				var rb := truck as RigidBody3D
				rb.linear_velocity = Vector3.ZERO
				rb.angular_velocity = Vector3.ZERO
		await _wait_physics(90)
		await _wait_frames(30)
		load_ms = (Time.get_ticks_usec() - t0) / 1000.0
		var vcu := city.get_node_or_null("VCUHealthCampus")
		_egypt = vcu.get_node_or_null("EgyptianBuilding") if vcu != null else null
		var monumental := vcu.get_node_or_null("MonumentalChurchStreamer_224530979") if vcu != null else null
		_check("live_vcu_campus_present", vcu != null)
		_check("neighbor_monumental_intact", monumental != null)
		for ch in city.get_children():
			if ch is CanvasLayer:
				ch.visible = false
	else:
		print("[INFO] Using standalone studio stage (live city scene not linked in worktree).")
		_setup_studio_stage(site)
		await _wait_frames(15)
		await _wait_physics(6)

	_check("egyptian_building_present", _egypt != null)
	if _egypt == null:
		quit(1)
		return

	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 1500.0
	_world.add_child(_cam)
	_cam.make_current()

	var views: Array[Dictionary] = [
		{
			"file": "01_portico_east.png",
			"name": "Portico_East",
			"pos": _frame_base * Vector3(31.5, 4.5, 0.0),
			"target": _frame_base * Vector3(13.0, 9.8, 0.0),
			"fov": 58.0,
		},
		{
			"file": "02_court_oblique.png",
			"name": "Court_Oblique",
			"pos": _frame_base * Vector3(26.5, 3.8, -19.5),
			"target": _frame_base * Vector3(3.0, 9.5, -2.5),
			"fov": 56.0,
		},
		{
			"file": "03_side_north.png",
			"name": "Side_North",
			"pos": _frame_base * Vector3(0.0, 4.5, -26.0),
			"target": _frame_base * Vector3(0.0, 9.5, -9.48),
			"fov": 58.0,
		},
		{
			"file": "04_rear_west.png",
			"name": "Portico_West",
			"pos": _frame_base * Vector3(-31.5, 4.8, 0.0),
			"target": _frame_base * Vector3(-13.0, 9.8, 0.0),
			"fov": 58.0,
		},
		{
			"file": "05_side_south.png",
			"name": "Side_South",
			"pos": _frame_base * Vector3(-10.0, 4.8, 25.0),
			"target": _frame_base * Vector3(0.0, 9.8, 9.48),
			"fov": 62.0,
		},
		{
			"file": "06_entrance_closeup.png",
			"name": "Entrance_Closeup",
			"pos": _frame_base * Vector3(21.2, 2.5, 0.0),
			"target": _frame_base * Vector3(12.2, 4.2, 0.0),
			"fov": 54.0,
		},
		{
			"file": "07_capital_cornice_closeup.png",
			"name": "Capital_Cornice",
			"pos": _frame_base * Vector3(22.5, 11.5, -3.5),
			"target": _frame_base * Vector3(13.8, 16.5, 0.0),
			"fov": 44.0,
		},
		{
			"file": "08_aerial_roof.png",
			"name": "Aerial_Roof",
			"pos": _frame_base * Vector3(26.0, 29.0, -24.0),
			"target": _frame_base * Vector3(0.0, 12.0, 0.0),
			"fov": 54.0,
		},
	]

	var view_perf := {}
	for v in views:
		_cam.global_position = v["pos"]
		_cam.fov = float(v["fov"])
		_cam.look_at(v["target"], Vector3.UP)
		var p := await _sample_perf(10)
		view_perf[v["name"]] = p
		await _save_shot(out_dir, String(v["file"]))
		print("[PERF][%s] %s: %.2f ms (p95 %.2f) / %.1f dc / %.1f fps" % [_mode, v["name"], p["avg_ms"], p["p95_ms"], p["avg_draw_calls"], p["avg_fps"]])

	# Collision & clearance checks
	_space = root.world_3d.direct_space_state
	await _wait_physics(6)
	var col_core := _space.intersect_ray(PhysicsRayQueryParameters3D.create(_frame_base * Vector3(0.0, 9.0, -14.0), _frame_base * Vector3(0.0, 9.0, 0.0)))
	_check("collision_north_core_wall", not col_core.is_empty(), str(col_core.get("position", "none")))

	var col_pylon_ne := _space.intersect_ray(PhysicsRayQueryParameters3D.create(_frame_base * Vector3(19.0, 8.0, -7.0), _frame_base * Vector3(13.0, 8.0, -7.0)))
	_check("collision_east_pylon_ne", not col_pylon_ne.is_empty(), str(col_pylon_ne.get("position", "none")))

	var col_palm_e := _space.intersect_ray(PhysicsRayQueryParameters3D.create(_frame_base * Vector3(17.5, 8.0, 1.65), _frame_base * Vector3(13.0, 8.0, 1.65)))
	_check("collision_east_palm_column", not col_palm_e.is_empty(), str(col_palm_e.get("position", "none")))

	var col_palm_w := _space.intersect_ray(PhysicsRayQueryParameters3D.create(_frame_base * Vector3(-17.5, 8.0, -1.65), _frame_base * Vector3(-13.0, 8.0, -1.65)))
	_check("collision_west_palm_column", not col_palm_w.is_empty(), str(col_palm_w.get("position", "none")))

	var col_portico_center := _space.intersect_ray(PhysicsRayQueryParameters3D.create(_frame_base * Vector3(18.0, 3.0, 0.0), _frame_base * Vector3(12.5, 3.0, 0.0)))
	var portico_dist := (_frame_base * Vector3(18.0, 3.0, 0.0)).distance_to(col_portico_center.get("position", _frame_base * Vector3(18.0, 3.0, 0.0))) if not col_portico_center.is_empty() else 99.0
	_check("portico_entry_recess_clear_between_columns", portico_dist > 3.5, "hit_dist=%.2fm" % portico_dist)

	for probe in [
		{"name": "ground_east_court", "local": Vector3(20.0, 0.0, 0.0)},
		{"name": "ground_west_plaza", "local": Vector3(-20.0, 0.0, 0.0)},
		{"name": "ground_north_side", "local": Vector3(0.0, 0.0, -14.0)},
		{"name": "ground_south_side", "local": Vector3(0.0, 0.0, 14.0)},
	]:
		var wp: Vector3 = _frame_base * probe["local"]
		var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(wp + Vector3.UP * 10.0, wp + Vector3.DOWN * 10.0))
		_check(String(probe["name"]), not hit.is_empty(), "y=%.2f" % (hit.get("position", Vector3.ZERO).y if not hit.is_empty() else -999.0))

	if _walkthrough:
		var walk_dir := BASE_OUT.path_join("walkthrough_frames")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(walk_dir))
		var keyframes: Array[Dictionary] = [
			{"pos": Vector3(29.0, 2.2, -16.0), "tgt": Vector3(13.0, 8.5, -1.0)},
			{"pos": Vector3(24.0, 2.2, -3.5), "tgt": Vector3(12.2, 5.2, 0.0)},
			{"pos": Vector3(19.5, 2.0, 0.0), "tgt": Vector3(12.2, 4.0, 0.0)},
			{"pos": Vector3(22.0, 2.6, 13.0), "tgt": Vector3(8.0, 8.0, 5.0)},
			{"pos": Vector3(0.0, 2.5, 21.0), "tgt": Vector3(0.0, 8.5, 9.5)},
			{"pos": Vector3(-24.0, 2.5, 13.0), "tgt": Vector3(-12.0, 8.5, 1.0)},
			{"pos": Vector3(-26.0, 2.3, -10.0), "tgt": Vector3(-12.0, 8.0, -2.0)},
			{"pos": Vector3(0.0, 2.5, -21.0), "tgt": Vector3(0.0, 8.5, -9.5)},
			{"pos": Vector3(24.0, 2.4, -18.0), "tgt": Vector3(4.0, 9.0, -2.0)},
		]
		var total_frames := 160
		var n_seg := keyframes.size() - 1
		for f in total_frames:
			var u := float(f) / float(total_frames - 1) * float(n_seg)
			var idx := mini(int(floor(u)), n_seg - 1)
			var t := u - float(idx)
			var s := t * t * (3.0 - 2.0 * t)
			var lp: Vector3 = keyframes[idx]["pos"].lerp(keyframes[idx + 1]["pos"], s)
			var lt: Vector3 = keyframes[idx]["tgt"].lerp(keyframes[idx + 1]["tgt"], s)
			_cam.global_position = _frame_base * lp
			_cam.fov = 58.0
			_cam.look_at(_frame_base * lt, Vector3.UP)
			await _wait_frames(2)
			var img := root.get_texture().get_image()
			var fname := "frame_%04d.png" % f
			img.save_png(ProjectSettings.globalize_path(walk_dir.path_join(fname)))
		print("[WALKTHROUGH] Saved %d frames to %s" % [total_frames, walk_dir])

	_metrics = {
		"mode": _mode,
		"live_city": _live_city,
		"load_ms": snappedf(load_ms, 0.1),
		"standalone": standalone_stats,
		"static_memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"views": view_perf,
		"checks_passed": _pass,
		"checks_failed": _fail,
		"checks": _checks,
	}
	var report_path := ProjectSettings.globalize_path(out_dir.path_join("report.json"))
	var fh := FileAccess.open(report_path, FileAccess.WRITE)
	fh.store_string(JSON.stringify(_metrics, "  "))
	fh.close()
	print("[SUMMARY][%s] pass=%d fail=%d live_city=%s report=%s" % [_mode, _pass, _fail, str(_live_city), report_path])
	quit(0 if _fail == 0 else 1)
