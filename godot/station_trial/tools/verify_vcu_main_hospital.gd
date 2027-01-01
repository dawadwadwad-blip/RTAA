extends SceneTree
## Reproducible capture, continuous street-level walkthrough, perimeter collision
## checks and settled live-city performance probe for the VCU Main Hospital,
## Gateway Building & Critical Care Hospital campus cluster:
##   - Main Hospital:          survey_id = 224601746
##   - Gateway Building:       survey_id = 224601747
##   - Critical Care Hospital: survey_id = 224510152
##
## Usage:
##   godot --path godot/station_trial --script res://tools/verify_vcu_main_hospital.gd -- --out=<dir> [--label=before|after] [--walk]

const ORIGIN := Vector3(-700.0, 0.0, -1000.0)
const U_EAST := Vector3(0.7926, 0.0, 0.6097)
const V_SOUTH := Vector3(-0.6097, 0.0, 0.7926)
const FOCUS := Vector3(-698.8, 47.0, -971.7)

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
		_out_dir = ProjectSettings.globalize_path("res://../../outputs/vcu_main_hospital_verify/" + _label)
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
	stream.load_now(FOCUS)
	if driver.facades != null:
		driver.facades.set_focus(FOCUS)
	for _i in 8:
		await process_frame
		await physics_frame

	var campus: Node = world.get_node_or_null("VCUHealthCampus")
	var mount_parent: Node = campus if campus != null else world
	if _campus_script != "":
		var sf := FileAccess.open(_campus_script, FileAccess.READ)
		if sf != null:
			var gd := GDScript.new()
			gd.source_code = sf.get_as_text()
			sf.close()
			var err := gd.reload()
			if err == OK:
				var existing := mount_parent.get_node_or_null("VCUMainHospitalCampus")
				if existing != null:
					existing.free()
				var built: Node3D = gd.new().build()
				mount_parent.add_child(built)
				print("MAIN_HOSP_MOUNTED parent=", mount_parent.name, " node=", built.name)
				for _j in 4:
					await process_frame
					await physics_frame
			else:
				printerr("MAIN_HOSP_SCRIPT_RELOAD_ERR ", err, " path=", _campus_script)
		else:
			printerr("MAIN_HOSP_SCRIPT_OPEN_ERR path=", _campus_script)

	var cam := Camera3D.new()
	cam.near = 0.4
	cam.far = 2600.0
	cam.fov = 52.0
	world.add_child(cam)
	cam.current = true

	var state: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var edge_samples := _sample_perimeter(state)

	var cluster_node: Node = mount_parent.get_node_or_null("VCUMainHospitalCampus")
	var cluster_stats := _inspect_node(cluster_node)
	var building_hits := {}
	if cluster_node != null:
		var checks := {
			"gateway_roof": _local_to_world(-50.8, 120.0, 24.5),
			"main_roof": _local_to_world(11.7, 130.0, 11.6),
			"main_east_roof": _local_to_world(60.9, 130.0, 23.1),
			"critical_care_roof": _local_to_world(41.4, 135.0, -40.1),
		}
		for ck in checks.keys():
			var origin: Vector3 = checks[ck]
			var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin - Vector3.UP * 110.0, 17))
			building_hits[ck] = {"hit": not hit.is_empty(), "y": snappedf(hit.position.y, 0.01) if not hit.is_empty() else null, "collider": String(hit.collider.name) if not hit.is_empty() else ""}
		print("MAIN_HOSP_COLLISION_CHECKS ", JSON.stringify(building_hits))

	# 8 matched reference shots covering all 3 buildings, skybridges, rooftops & LOD
	var shots := [
		["01_marshall_gateway_front", _local_to_world(-46.0, 62.0, 124.0), _local_to_world(-42.0, 72.0, 28.0), 50.0],
		["02_gateway_canopy_street", _local_to_world(-48.0, 49.0, 64.0), _local_to_world(-46.0, 56.0, 42.0), 56.0],
		["03_clay_critical_care_front", _local_to_world(-30.0, 64.0, -52.0), _local_to_world(34.0, 78.0, -46.0), 52.0],
		["04_ne_aerial_cluster", _local_to_world(160.0, 118.0, -172.0), _local_to_world(8.0, 72.0, -10.0), 48.0],
		["05_sw_aerial_helipad", _local_to_world(-148.0, 158.0, 146.0), _local_to_world(18.0, 78.0, -12.0), 46.0],
		["06_east_i95_elevation", _local_to_world(186.0, 96.0, -18.0), _local_to_world(36.0, 74.0, -18.0), 46.0],
		["07_nw_gateway_main_34", _local_to_world(-118.0, 78.0, 96.0), _local_to_world(6.0, 74.0, 16.0), 50.0],
		["08_distant_lod", _local_to_world(420.0, 165.0, -390.0), _local_to_world(10.0, 74.0, -10.0), 42.0],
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

	# Continuous street-level walkthrough: E Marshall St (Gateway -> Main) -> E Clay (Critical Care)
	var walk_dir := _out_dir.path_join("walk")
	DirAccess.make_dir_recursive_absolute(walk_dir)
	var walk_waypoints := [
		Vector3(-82.0, 50.0, 62.0), Vector3(-66.0, 50.0, 62.0), Vector3(-50.0, 50.0, 62.0),
		Vector3(-34.0, 50.0, 62.0), Vector3(-18.0, 50.0, 62.0), Vector3(0.0, 50.0, 62.0),
		Vector3(20.0, 50.0, 62.0), Vector3(44.0, 50.0, 62.0), Vector3(-14.0, 50.0, -16.0),
		Vector3(-2.0, 50.0, -28.0), Vector3(8.0, 50.0, -40.0), Vector3(10.0, 50.0, -54.0),
		Vector3(10.0, 50.0, -68.0), Vector3(6.0, 50.0, -82.0),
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
			var look_target := _local_to_world(-38.0 if wp.z > 0.0 else 36.0, 68.0, 32.0 if wp.z > 0.0 else -46.0)
			cam.look_at(look_target, Vector3.UP)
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

	# Settled live-city static benchmark (40 frames at ne_aerial_cluster showing all 3 buildings)
	cam.global_position = shots[3][1]
	cam.look_at(shots[3][2], Vector3.UP)
	cam.fov = float(shots[3][3])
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
		"node_present": cluster_node != null,
		"node_stats": cluster_stats,
		"edge_samples": edge_samples,
		"shot_metrics": shot_metrics,
		"walk_metrics": walk_metrics,
		"live_bench": {
			"view": "04_ne_aerial_cluster",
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
	print("MAIN_HOSP_VERIFY_DONE label=", _label, " out=", _out_dir)
	print("MAIN_HOSP_METRICS ", JSON.stringify(report.live_bench))
	print("MAIN_HOSP_NODE_STATS ", JSON.stringify(cluster_stats))
	print("MAIN_HOSP_EDGES ", JSON.stringify(edge_samples))
	quit(0)

func _sample_perimeter(state: PhysicsDirectSpaceState3D) -> Dictionary:
	var out := {}
	var probes := {
		"gateway_marshall_west": _local_to_world(-68.0, 48.0, 56.0),
		"gateway_marshall_center": _local_to_world(-46.0, 48.0, 56.0),
		"gateway_marshall_east": _local_to_world(-24.0, 48.0, 56.0),
		"main_marshall_west": _local_to_world(4.0, 48.0, 58.0),
		"main_marshall_east": _local_to_world(46.0, 48.0, 58.0),
		"critical_clay_south": _local_to_world(16.0, 48.0, -28.0),
		"critical_clay_center": _local_to_world(16.0, 48.0, -48.0),
		"critical_clay_north": _local_to_world(16.0, 48.0, -68.0),
		"east_i95_slope": _local_to_world(84.0, 36.0, 12.0),
		"critical_east_slope": _local_to_world(64.0, 36.0, -56.0),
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
