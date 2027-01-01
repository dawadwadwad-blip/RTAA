extends SceneTree
## Reproducible capture, continuous street-level walkthrough, collision and live-city
## perf probe for Children's Tower (224510149) and Children's Pavilion (224510150).
##
## Usage:
##   godot --path godot/station_trial --script res://tools/verify_vcu_childrens.gd -- --out=<dir> [--label=before|after] [--walk] [--campus-script=<abs_path>]

const ORIGIN := Vector3(-901.60, 49.95, -1030.49)
const U_EAST := Vector3(0.7926, 0.0, 0.6097)
const V_SOUTH := Vector3(-0.6097, 0.0, 0.7926)

var _out_dir := ""
var _label := "run"
var _do_walk := false
var _campus_script := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr(6)
		elif arg.begins_with("--label="):
			_label = arg.substr(8)
		elif arg.begins_with("--campus-script="):
			_campus_script = arg.substr(16)
		elif arg == "--walk":
			_do_walk = true
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://../../outputs/vcu_childrens_verify/" + _label)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")

func _local_to_world(lx: float, ly: float, lz: float) -> Vector3:
	return ORIGIN + U_EAST * lx + Vector3.UP * ly + V_SOUTH * lz

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var world: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	driver.set_physics_process(false)
	driver.on_foot = true

	var stream: Node = world.get_node("GISLayers")
	stream.load_now(ORIGIN)
	if driver.facades != null:
		driver.facades.set_focus(ORIGIN)
	for _i in 6:
		await process_frame
		await physics_frame

	var campus: Node = world.get_node_or_null("VCUHealthCampus")
	if _campus_script != "" and campus != null:
		var sf := FileAccess.open(_campus_script, FileAccess.READ)
		if sf != null:
			var gd := GDScript.new()
			gd.source_code = sf.get_as_text()
			sf.close()
			var err := gd.reload()
			if err == OK:
				var existing := campus.get_node_or_null("VCUChildrensCampus")
				if existing != null:
					existing.free()
				var built: Node3D = gd.new().build()
				campus.add_child(built)
				for _j in 4:
					await process_frame
					await physics_frame
			else:
				printerr("CHILDRENS_SCRIPT_RELOAD_ERR ", err, " path=", _campus_script)
		else:
			printerr("CHILDRENS_SCRIPT_OPEN_ERR path=", _campus_script)

	var cam := Camera3D.new()
	cam.near = 0.4
	cam.far = 2600.0
	cam.fov = 52.0
	world.add_child(cam)
	cam.current = true

	var state: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var edge_samples := _sample_perimeter(state)

	var ch_node: Node = campus.get_node_or_null("VCUChildrensCampus") if campus != null else null
	var ch_stats := _inspect_node(ch_node)

	# Matched reference shots covering both Children's Pavilion (Broad St) and Children's Tower (Marshall St)
	var shots := [
		["01_broad_pavilion_elev", _local_to_world(-4.0, 22.0, 146.0), _local_to_world(0.0, 26.0, 56.0), 48.0],
		["02_broad_10th_corner", _local_to_world(-88.0, 16.0, 108.0), _local_to_world(-4.0, 30.0, 32.0), 50.0],
		["03_marshall_tower_34", _local_to_world(-86.0, 24.0, -96.0), _local_to_world(-4.0, 42.0, -10.0), 50.0],
		["04_nw_aerial_block", _local_to_world(-128.0, 106.0, -112.0), _local_to_world(0.0, 32.0, 14.0), 46.0],
		["05_se_aerial_block", _local_to_world(122.0, 96.0, 126.0), _local_to_world(0.0, 30.0, 18.0), 46.0],
		["06_broad_colonnade_street", _local_to_world(-34.0, 2.0, 74.0), _local_to_world(4.0, 14.0, 56.0), 56.0],
		["07_marshall_10th_street", _local_to_world(-52.0, 2.2, -48.0), _local_to_world(-8.0, 38.0, -16.0), 58.0],
		["08_distant_lod", _local_to_world(-340.0, 120.0, 520.0), _local_to_world(0.0, 34.0, 16.0), 42.0],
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

	# Continuous street-level walkthrough around Broad St -> N 10th St -> E Marshall St (14 frames)
	var walk_dir := _out_dir.path_join("walk")
	DirAccess.make_dir_recursive_absolute(walk_dir)
	var walk_waypoints := [
		Vector3(34.0, 2.0, 68.0), Vector3(14.0, 2.0, 68.0), Vector3(-6.0, 2.0, 68.0),
		Vector3(-26.0, 2.0, 68.0), Vector3(-44.0, 2.0, 64.0), Vector3(-44.0, 2.0, 44.0),
		Vector3(-44.0, 2.0, 22.0), Vector3(-44.0, 2.0, 0.0), Vector3(-44.0, 2.0, -22.0),
		Vector3(-34.0, 2.0, -34.0), Vector3(-16.0, 2.0, -34.0), Vector3(2.0, 2.0, -34.0),
		Vector3(20.0, 2.0, -34.0), Vector3(36.0, 2.0, -32.0),
	]
	var ft_ms: Array[float] = []
	var dc_samples: Array[int] = []
	if _do_walk:
		for i in walk_waypoints.size():
			var wp: Vector3 = walk_waypoints[i]
			var pos := _local_to_world(wp.x, wp.y, wp.z)
			var hit: Dictionary = state.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 30.0, pos - Vector3.UP * 30.0, 17))
			if not hit.is_empty():
				pos.y = hit.position.y + 1.7
			cam.global_position = pos
			cam.look_at(_local_to_world(wp.x * 0.2, 22.0, 20.0 if wp.z > 0.0 else -10.0), Vector3.UP)
			cam.fov = 58.0
			var f_start := Time.get_ticks_usec()
			await process_frame
			await process_frame
			ft_ms.append(float(Time.get_ticks_usec() - f_start) / 2000.0)
			dc_samples.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			var wimg := root.get_viewport().get_texture().get_image()
			wimg.save_png(walk_dir.path_join("walk_%02d.png" % i))
	ft_ms.sort()
	dc_samples.sort()
	var walk_metrics := {}
	if not ft_ms.is_empty():
		walk_metrics = {
			"frames": ft_ms.size(),
			"frame_ms_p50": snappedf(ft_ms[ft_ms.size() / 2], 0.01),
			"frame_ms_p95": snappedf(ft_ms[mini(ft_ms.size() - 1, int(ft_ms.size() * 0.95))], 0.01),
			"draw_calls_median": dc_samples[dc_samples.size() / 2],
			"draw_calls_max": dc_samples[-1],
		}

	# Live-city static benchmark (40 frames at marshall_tower_34 showing full block & skyline)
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
		"node_present": ch_node != null,
		"node_stats": ch_stats,
		"edge_samples": edge_samples,
		"shot_metrics": shot_metrics,
		"walk_metrics": walk_metrics,
		"live_bench": {
			"view": "03_marshall_tower_34",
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
	print("CHILDRENS_VERIFY_DONE label=", _label, " out=", _out_dir)
	print("CHILDRENS_METRICS ", JSON.stringify(report.live_bench))
	print("CHILDRENS_NODE_STATS ", JSON.stringify(ch_stats))
	print("CHILDRENS_EDGES ", JSON.stringify(edge_samples))
	quit(0)

func _sample_perimeter(state: PhysicsDirectSpaceState3D) -> Dictionary:
	var out := {}
	var probes := {
		"broad_west_10th": _local_to_world(-34.0, 0.0, 64.0),
		"broad_center": _local_to_world(0.0, 0.0, 64.0),
		"broad_east_11th": _local_to_world(34.0, 0.0, 64.0),
		"west_10th_seam": _local_to_world(-40.0, 0.0, 0.0),
		"east_11th_seam": _local_to_world(40.0, 0.0, 0.0),
		"marshall_center": _local_to_world(0.0, 0.0, -30.0),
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
