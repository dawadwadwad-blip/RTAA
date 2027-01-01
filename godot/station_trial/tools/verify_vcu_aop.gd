extends SceneTree
## Reproducible capture, walkthrough, collision and live-city perf probe for
## VCU Health Adult Outpatient Pavilion (GIS ID 783435525, 1001 E Leigh St).
##
## Usage:
##   godot --path godot/station_trial --script res://tools/verify_vcu_aop.gd -- --out=<dir> [--label=before|after] [--walk]

const TARGET_CENTER := Vector3(-729.81, 47.60, -1240.86)
const U_EAST := Vector3(0.7923, 0.0, 0.6100)
const V_SOUTH := Vector3(-0.6100, 0.0, 0.7923)
const AOP_HALF_W := 37.30
const AOP_HALF_D := 46.19

var _out_dir := ""
var _label := "run"
var _do_walk := false
var _skip_shots := false
var _aop_script := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr(6)
		elif arg.begins_with("--label="):
			_label = arg.substr(8)
		elif arg.begins_with("--aop-script="):
			_aop_script = arg.substr(13)
		elif arg == "--walk":
			_do_walk = true
		elif arg == "--skip-shots":
			_skip_shots = true
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://../../outputs/vcu_aop_verify/" + _label)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")

func _local_to_world(lx: float, ly: float, lz: float) -> Vector3:
	return TARGET_CENTER + U_EAST * lx + Vector3.UP * ly + V_SOUTH * lz

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var world: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	driver.on_foot = true

	var stream: Node = world.get_node("GISLayers")
	stream.load_now(TARGET_CENTER)
	if driver.facades != null:
		driver.facades.set_focus(TARGET_CENTER)
	for _i in 6:
		await process_frame
		await physics_frame

	var cam := Camera3D.new()
	cam.near = 0.4
	cam.far = 2600.0
	cam.fov = 52.0
	world.add_child(cam)
	cam.current = true

	# Sample ground elevation around all four perimeter edges (for collision check & logging)
	var state: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var edge_samples := _sample_perimeter(state)

	# Optionally inject external AOP reconstruction script without modifying baseline worktree
	var campus: Node = world.get_node_or_null("VCUHealthCampus")
	if _aop_script != "" and campus != null:
		var sf := FileAccess.open(_aop_script, FileAccess.READ)
		if sf != null:
			var gd := GDScript.new()
			gd.source_code = sf.get_as_text()
			sf.close()
			var err := gd.reload()
			if err == OK:
				var existing := campus.get_node_or_null("VCUAdultOutpatientPavilion")
				if existing != null:
					existing.free()
				var built_aop: Node3D = gd.new().build({})
				campus.add_child(built_aop)
				for _j in 4:
					await process_frame
					await physics_frame
			else:
				printerr("AOP_SCRIPT_RELOAD_ERR ", err, " path=", _aop_script)
		else:
			printerr("AOP_SCRIPT_OPEN_ERR path=", _aop_script)

	# Verify AOP node presence and draw-call / mesh stats
	var aop_node: Node = campus.get_node_or_null("VCUAdultOutpatientPavilion") if campus != null else null
	var aop_stats := _inspect_node(aop_node)

	# Matched reference camera shots
	var shots := [
		["01_north_leigh_elevation", _local_to_world(-12.0, 26.0, -142.0), _local_to_world(-2.0, 39.0, -34.0), 46.0],
		["02_nw_aerial_34", _local_to_world(-118.0, 118.0, -124.0), _local_to_world(-2.0, 34.0, -2.0), 46.0],
		["03_street_10th_leigh", _local_to_world(-76.0, 3.0, -96.0), _local_to_world(-4.0, 36.0, -30.0), 56.0],
		["04_entrance_canopy", _local_to_world(-2.0, 2.2, -74.0), _local_to_world(4.0, 7.0, -45.0), 54.0],
		["05_west_10th_walk", _local_to_world(-62.0, 2.2, -48.0), _local_to_world(-16.0, 26.0, -22.0), 56.0],
		["06_east_11th_leigh", _local_to_world(96.0, 22.0, -104.0), _local_to_world(4.0, 28.0, -18.0), 50.0],
		["07_south_clay_rear", _local_to_world(46.0, 38.0, 132.0), _local_to_world(-2.0, 36.0, 6.0), 50.0],
		["08_distant_lod", _local_to_world(-340.0, 125.0, -520.0), _local_to_world(0.0, 36.0, 0.0), 42.0],
	]

	var shot_metrics := {}
	if not _skip_shots:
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

	# Street-level walkthrough along E Leigh St (west->east) and turning down N 10th St
	var walk_metrics := {}
	if _do_walk:
		var walk_dir := _out_dir.path_join("walk")
		DirAccess.make_dir_recursive_absolute(walk_dir)
		var walk_frames := 12
		var ft_ms: Array[float] = []
		var dc_samples: Array[int] = []
		for i in walk_frames:
			var t := float(i) / float(walk_frames - 1)
			var lx := lerpf(-58.0, 48.0, t)
			var lz := -62.0
			var pos := _local_to_world(lx, 2.0, lz)
			# Raycast ground so walkthrough stays at pedestrian eye height
			var hit: Dictionary = state.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 30.0, pos - Vector3.UP * 30.0, 17))
			if not hit.is_empty():
				pos.y = hit.position.y + 1.7
			cam.global_position = pos
			cam.look_at(_local_to_world(lerpf(-18.0, 12.0, t), 16.0, -40.0), Vector3.UP)
			cam.fov = 58.0
			var f_start := Time.get_ticks_usec()
			await process_frame
			await process_frame
			ft_ms.append(float(Time.get_ticks_usec() - f_start) / 2000.0)
			dc_samples.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			if not _skip_shots:
				var wimg := root.get_viewport().get_texture().get_image()
				wimg.save_png(walk_dir.path_join("walk_%02d.png" % i))
		ft_ms.sort()
		dc_samples.sort()
		walk_metrics = {
			"frames": walk_frames,
			"frame_ms_p50": snappedf(ft_ms[ft_ms.size() / 2], 0.01),
			"frame_ms_p95": snappedf(ft_ms[mini(ft_ms.size() - 1, int(ft_ms.size() * 0.95))], 0.01),
			"draw_calls_median": dc_samples[dc_samples.size() / 2],
			"draw_calls_max": dc_samples[-1],
		}

	# Live-city static camera benchmark (60 frames at street_10th_leigh)
	cam.global_position = shots[2][1]
	cam.look_at(shots[2][2], Vector3.UP)
	cam.fov = float(shots[2][3])
	for _w in 8:
		await process_frame
	var bench_ft: Array[float] = []
	for _b in 40:
		var ts := Time.get_ticks_usec()
		await process_frame
		bench_ft.append(float(Time.get_ticks_usec() - ts) / 1000.0)
	bench_ft.sort()

	var report := {
		"label": _label,
		"elapsed_ms": Time.get_ticks_msec() - t0,
		"aop_node_present": aop_node != null,
		"aop_stats": aop_stats,
		"edge_samples": edge_samples,
		"shot_metrics": shot_metrics,
		"walk_metrics": walk_metrics,
		"live_bench": {
			"view": "03_street_10th_leigh",
			"frames": bench_ft.size(),
			"frame_ms_p50": snappedf(bench_ft[bench_ft.size() / 2], 0.01),
			"frame_ms_p95": snappedf(bench_ft[mini(bench_ft.size() - 1, int(bench_ft.size() * 0.95))], 0.01),
			"frame_ms_p99": snappedf(bench_ft[-1], 0.01),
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
	print("AOP_VERIFY_DONE label=", _label, " out=", _out_dir)
	print("AOP_METRICS ", JSON.stringify(report.live_bench))
	print("AOP_NODE_STATS ", JSON.stringify(aop_stats))
	print("AOP_EDGES ", JSON.stringify(edge_samples))
	quit(0)

func _sample_perimeter(state: PhysicsDirectSpaceState3D) -> Dictionary:
	var out := {}
	var probes := {
		"leigh_west_10th": _local_to_world(-35.0, 0.0, -52.0),
		"leigh_center": _local_to_world(0.0, 0.0, -52.0),
		"leigh_east_11th": _local_to_world(35.0, 0.0, -52.0),
		"west_10th_mid": _local_to_world(-44.0, 0.0, 0.0),
		"east_11th_mid": _local_to_world(44.0, 0.0, 0.0),
		"clay_center": _local_to_world(0.0, 0.0, 52.0),
	}
	for k in probes.keys():
		var p: Vector3 = probes[k]
		var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 50.0, p - Vector3.UP * 40.0, 17))
		out[k] = snappedf(hit.position.y, 0.01) if not hit.is_empty() else null
	return out

func _inspect_node(n: Node) -> Dictionary:
	if n == null:
		return {"present": false}
	var meshes := 0
	var multimeshes := 0
	var colliders := 0
	var labels := 0
	var verts := 0
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			meshes += 1
			var m := (cur as MeshInstance3D).mesh
			if m != null:
				verts += m.get_faces().size()
		elif cur is MultiMeshInstance3D:
			multimeshes += 1
		elif cur is CollisionShape3D:
			colliders += 1
		elif cur is Label3D:
			labels += 1
		for c in cur.get_children():
			stack.append(c)
	return {"present": true, "meshes": meshes, "multimeshes": multimeshes, "colliders": colliders, "labels": labels, "approx_tri_verts": verts}
