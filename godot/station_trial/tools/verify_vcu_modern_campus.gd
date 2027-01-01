extends SceneTree
## Combined validation harness for validation/vcu-modern-campus:
##   1. Adult Outpatient Pavilion (783435525)
##   2. Children's Hospital of Richmond Tower & Pavilion (224510149, 224510150)
##   3. Main Hospital, Gateway Building & Critical Care Hospital (224601746, 224601747, 224510152)
##
## Features:
##   - Uncapped frame timing (Engine.max_fps = 0, VSYNC_DISABLED) after streaming settles
##   - Verifies each modern package is mounted exactly once with zero duplicates
##   - Verifies collision on all 6 target buildings and 12 campus-wide perimeter raycasts
##   - Captures 6 matched before/after skyline & hero views
##   - Captures a 16-frame continuous campus-wide street-level walkthrough

const FOCUS := Vector3(-760.0, 48.0, -1040.0)
const BASE_ORIGIN := Vector3(-700.0, 0.0, -1000.0)
const U_EAST := Vector3(0.7926, 0.0, 0.6097)
const V_SOUTH := Vector3(-0.6097, 0.0, 0.7926)

var _out_dir := ""
var _label := "after"
var _do_walk := false
var _wt_root := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr(6)
		elif arg.begins_with("--label="):
			_label = arg.substr(8)
		elif arg.begins_with("--wt="):
			_wt_root = arg.substr(5)
		elif arg == "--walk":
			_do_walk = true
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://../../outputs/vcu_modern_campus/" + _label)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	call_deferred("_run")

func _local(lx: float, ly: float, lz: float) -> Vector3:
	return BASE_ORIGIN + U_EAST * lx + Vector3.UP * ly + V_SOUTH * lz

func _load_script_from_path(abs_path: String) -> GDScript:
	var sf := FileAccess.open(abs_path, FileAccess.READ)
	if sf == null:
		printerr("MODERN_CAMPUS_OPEN_ERR ", abs_path)
		return null
	var gd := GDScript.new()
	gd.source_code = sf.get_as_text()
	sf.close()
	var err := gd.reload()
	if err != OK:
		printerr("MODERN_CAMPUS_RELOAD_ERR err=", err, " path=", abs_path)
		return null
	return gd

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var world: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	driver.on_foot = true

	var stream: Node = world.get_node("GISLayers")
	stream.load_now(FOCUS)
	if driver.facades != null:
		driver.facades.set_focus(FOCUS)
	for _i in 10:
		await process_frame
		await physics_frame

	# Check existing campus node or mount the integrated validation packages cleanly
	var mount_parent: Node = world.get_node_or_null("VCUHealthCampus")
	if mount_parent == null:
		mount_parent = Node3D.new()
		mount_parent.name = "VCUModernCampusValidationMount"
		world.add_child(mount_parent)

	var mounted_modules := {}
	if _label == "after" and _wt_root != "":
		var data_path := _wt_root.path_join("data/vcu_health_campus_buildings.json")
		var df := FileAccess.open(data_path, FileAccess.READ)
		var aop_b := {}
		if df != null:
			var parsed = JSON.parse_string(df.get_as_text())
			df.close()
			if parsed is Dictionary:
				for b in parsed.get("buildings", []):
					if int(b.get("id", 0)) == 783435525:
						aop_b = b
						break
		var tools := _wt_root.path_join("godot/station_trial/tools")
		for spec in [
			["VCUAdultOutpatientPavilion", tools.path_join("vcu_adult_outpatient_pavilion.gd"), true],
			["VCUChildrensCampus", tools.path_join("vcu_childrens_campus.gd"), false],
			["VCUMainHospitalCampus", tools.path_join("vcu_main_hospital_campus.gd"), false],
		]:
			var existing := mount_parent.get_node_or_null(spec[0])
			if existing != null:
				existing.free()
			var gd := _load_script_from_path(spec[1])
			if gd != null:
				var inst: Variant = gd.new()
				var node: Node3D = inst.build(aop_b) if spec[2] else inst.build()
				mount_parent.add_child(node)
				print("MODERN_MOUNTED ", spec[0], " under ", mount_parent.name)
		for _j in 6:
			await process_frame
			await physics_frame

	for mod_name in ["VCUAdultOutpatientPavilion", "VCUChildrensCampus", "VCUMainHospitalCampus"]:
		var found := world.find_children(mod_name, "Node3D", true, false)
		mounted_modules[mod_name] = found.size()
	print("MODERN_MODULE_COUNTS ", JSON.stringify(mounted_modules))

	var cam := Camera3D.new()
	cam.near = 0.4
	cam.far = 2800.0
	cam.fov = 50.0
	world.add_child(cam)
	cam.current = true

	var state: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var edge_samples := _sample_perimeter(state)
	var roof_hits := _sample_roof_colliders(state)
	print("MODERN_ROOF_HITS ", JSON.stringify(roof_hits))
	print("MODERN_EDGE_SAMPLES ", JSON.stringify(edge_samples))

	# 6 matched before/after skyline & hero views
	var shots := [
		["01_skyline_se_i95", _local(255.0, 148.0, -210.0), _local(-35.0, 76.0, -28.0), 48.0],
		["02_skyline_sw_broad", _local(-295.0, 132.0, 175.0), _local(-55.0, 78.0, -18.0), 48.0],
		["03_skyline_nw_leigh", _local(-175.0, 142.0, -265.0), _local(-35.0, 76.0, -20.0), 48.0],
		["04_aop_childrens_junction", _local(-148.0, 68.0, -96.0), _local(-115.0, 82.0, -108.0), 54.0],
		["05_gateway_main_marshall", _local(-32.0, 62.0, 132.0), _local(-12.0, 72.0, 26.0), 52.0],
		["06_critical_care_clay", _local(-28.0, 64.0, -52.0), _local(36.0, 78.0, -46.0), 52.0],
	]

	var shot_metrics := {}
	for s in shots:
		var sname: String = s[0]
		cam.global_position = s[1]
		cam.look_at(s[2], Vector3.UP)
		cam.fov = float(s[3])
		for _f in 4:
			await process_frame
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(_out_dir.path_join(sname + ".png"))
		shot_metrics[sname] = {
			"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		}

	# 16-frame continuous campus-wide street-level walkthrough:
	# E Leigh St (AOP) -> Children's -> E Marshall (Gateway -> Main) -> E Clay (Critical Care)
	var walk_dir := _out_dir.path_join("walk")
	DirAccess.make_dir_recursive_absolute(walk_dir)
	var walk_waypoints := [
		Vector3(-210.0, 52.0, -180.0), Vector3(-165.0, 52.0, -165.0),
		Vector3(-125.0, 52.0, -145.0), Vector3(-95.0, 52.0, -105.0),
		Vector3(-125.0, 52.0, -50.0),  Vector3(-120.0, 52.0, 10.0),
		Vector3(-100.0, 52.0, 62.0),   Vector3(-70.0, 52.0, 62.0),
		Vector3(-42.0, 52.0, 62.0),    Vector3(-12.0, 52.0, 62.0),
		Vector3(18.0, 52.0, 62.0),     Vector3(48.0, 52.0, 62.0),
		Vector3(-8.0, 52.0, -24.0),    Vector3(8.0, 52.0, -40.0),
		Vector3(12.0, 52.0, -58.0),    Vector3(8.0, 52.0, -78.0),
	]
	var walk_targets := [
		Vector3(-140.0, 82.0, -185.0), Vector3(-120.0, 86.0, -160.0),
		Vector3(-150.0, 82.0, -110.0), Vector3(-150.0, 80.0, -60.0),
		Vector3(-150.0, 76.0, 10.0),   Vector3(-135.0, 74.0, 50.0),
		Vector3(-50.0, 72.0, 34.0),    Vector3(-46.0, 68.0, 34.0),
		Vector3(-34.0, 68.0, 34.0),    Vector3(8.0, 74.0, 28.0),
		Vector3(28.0, 76.0, 26.0),     Vector3(54.0, 74.0, 18.0),
		Vector3(38.0, 76.0, -42.0),    Vector3(38.0, 78.0, -46.0),
		Vector3(38.0, 80.0, -48.0),    Vector3(38.0, 74.0, -46.0),
	]
	var w_ft: Array[float] = []
	var w_dc: Array[int] = []
	if _do_walk:
		for i in walk_waypoints.size():
			var wp: Vector3 = walk_waypoints[i]
			var pos := _local(wp.x, wp.y, wp.z)
			var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 30.0, pos - Vector3.UP * 30.0, 17))
			if not hit.is_empty():
				pos.y = hit.position.y + 1.7
			cam.global_position = pos
			cam.look_at(_local(walk_targets[i].x, walk_targets[i].y, walk_targets[i].z), Vector3.UP)
			cam.fov = 58.0
			var fs := Time.get_ticks_usec()
			await process_frame
			await process_frame
			w_ft.append(float(Time.get_ticks_usec() - fs) / 2000.0)
			w_dc.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			root.get_viewport().get_texture().get_image().save_png(walk_dir.path_join("walk_%02d.png" % i))
	w_ft.sort()
	w_dc.sort()
	var walk_metrics := {}
	if not w_ft.is_empty():
		walk_metrics = {
			"frames": w_ft.size(),
			"frame_ms_p50": snappedf(w_ft[w_ft.size() / 2], 0.01),
			"frame_ms_p95": snappedf(w_ft[mini(w_ft.size() - 1, int(w_ft.size() * 0.95))], 0.01),
			"draw_calls_median": w_dc[w_dc.size() / 2],
			"draw_calls_max": w_dc[-1],
		}

	# Settled UNCAPPED live-city benchmark (60 frames after 16 warm-up frames)
	cam.global_position = shots[0][1]
	cam.look_at(shots[0][2], Vector3.UP)
	cam.fov = float(shots[0][3])
	for _w in 16:
		await process_frame
	var bench_ft: Array[float] = []
	for _b in 60:
		var ts := Time.get_ticks_usec()
		await process_frame
		bench_ft.append(float(Time.get_ticks_usec() - ts) / 1000.0)
	bench_ft.sort()
	var p50: float = bench_ft[bench_ft.size() / 2]

	var report := {
		"label": _label,
		"elapsed_ms": Time.get_ticks_msec() - t0,
		"uncapped": true,
		"vsync_mode": int(DisplayServer.window_get_vsync_mode()),
		"mounted_modules": mounted_modules,
		"roof_hits": roof_hits,
		"edge_samples": edge_samples,
		"shot_metrics": shot_metrics,
		"walk_metrics": walk_metrics,
		"live_bench": {
			"view": "01_skyline_se_i95",
			"frames": bench_ft.size(),
			"frame_ms_p50": snappedf(p50, 0.01),
			"frame_ms_p95": snappedf(bench_ft[mini(bench_ft.size() - 1, int(bench_ft.size() * 0.95))], 0.01),
			"frame_ms_p99": snappedf(bench_ft[-1], 0.01),
			"fps_median": snappedf(1000.0 / maxf(p50, 0.01), 0.1),
			"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
			"static_mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		}
	}
	var rf := FileAccess.open(_out_dir.path_join("metrics.json"), FileAccess.WRITE)
	if rf != null:
		rf.store_string(JSON.stringify(report, "\t"))
		rf.close()
	print("MODERN_VERIFY_DONE label=", _label, " out=", _out_dir)
	print("MODERN_BENCH ", JSON.stringify(report.live_bench))
	quit(0)

func _sample_roof_colliders(state: PhysicsDirectSpaceState3D) -> Dictionary:
	var out := {}
	var probes := {
		"aop_roof": Vector3(-729.8, 150.0, -1240.9),
		"childrens_tower_roof": Vector3(-901.6, 150.0, -1030.5),
		"gateway_roof": _local(-50.8, 130.0, 24.5),
		"main_roof": _local(11.7, 130.0, 11.6),
		"main_east_roof": _local(60.9, 130.0, 23.1),
		"critical_care_roof": _local(41.4, 140.0, -40.1),
	}
	for k in probes.keys():
		var p: Vector3 = probes[k]
		var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p - Vector3.UP * 120.0, 17))
		out[k] = {
			"hit": not hit.is_empty(),
			"y": snappedf(hit.position.y, 0.01) if not hit.is_empty() else null,
			"collider": String(hit.collider.name) if not hit.is_empty() else "",
		}
	return out

func _sample_perimeter(state: PhysicsDirectSpaceState3D) -> Dictionary:
	var out := {}
	var probes := {
		"aop_leigh": Vector3(-752.0, 60.0, -1272.0),
		"childrens_marshall": Vector3(-925.0, 60.0, -1025.0),
		"gateway_marshall_west": _local(-68.0, 56.0, 56.0),
		"gateway_marshall_center": _local(-46.0, 56.0, 56.0),
		"gateway_marshall_east": _local(-24.0, 56.0, 56.0),
		"main_marshall_west": _local(4.0, 56.0, 58.0),
		"main_marshall_east": _local(46.0, 56.0, 58.0),
		"critical_clay_south": _local(16.0, 56.0, -28.0),
		"critical_clay_center": _local(16.0, 56.0, -48.0),
		"critical_clay_north": _local(16.0, 56.0, -68.0),
		"east_i95_slope": _local(84.0, 48.0, 12.0),
		"critical_east_slope": _local(64.0, 48.0, -56.0),
	}
	for k in probes.keys():
		var p: Vector3 = probes[k]
		var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 25.0, p - Vector3.UP * 35.0, 17))
		out[k] = snappedf(hit.position.y, 0.01) if not hit.is_empty() else null
	return out
