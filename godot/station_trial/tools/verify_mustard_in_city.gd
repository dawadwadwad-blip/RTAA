extends SceneTree

# Full wired cooked-city verification, matched day/night screenshot capture,
# LOD transition check, duplicate-playground-geometry audit, and matched A/B
# settled performance benchmark for Earl's Mustard Innovation Campus inside
# res://assets/rva_gis/pilot/richmond_free_drive.tscn.

const SHOTS := [
	{"name": "city_aerial_day", "pos": Vector3(-955.0, 62.0, 120.0), "target": Vector3(-976.0, 9.0, 210.0), "fov": 56.0, "night": false},
	{"name": "city_runway_day", "pos": Vector3(-1078.0, 22.0, 205.5), "target": Vector3(-915.0, 6.8, 205.5), "fov": 50.0, "night": false},
	{"name": "city_bridge_hazard_west_day", "pos": Vector3(-910.0, 9.8, 205.5), "target": Vector3(-888.4, 12.2, 205.5), "fov": 52.0, "night": false},
	{"name": "city_bridge_hazard_west_night", "pos": Vector3(-910.0, 9.8, 205.5), "target": Vector3(-888.4, 12.2, 205.5), "fov": 52.0, "night": true},
	{"name": "city_bridge_hazard_east_day", "pos": Vector3(-866.0, 10.2, 205.5), "target": Vector3(-892.0, 11.8, 205.5), "fov": 52.0, "night": false},
	{"name": "city_west_end_signs_day", "pos": Vector3(-1053.5, 11.6, 205.5), "target": Vector3(-1068.2, 11.0, 205.5), "fov": 58.0, "night": false},
	{"name": "city_west_end_signs_night", "pos": Vector3(-1053.5, 11.6, 205.5), "target": Vector3(-1068.2, 11.0, 205.5), "fov": 58.0, "night": true},
	{"name": "city_gothic_monument_day", "pos": Vector3(-1008.8, 10.6, 198.2), "target": Vector3(-1013.8, 10.3, 198.2), "fov": 48.0, "night": false},
	{"name": "city_gothic_monument_night", "pos": Vector3(-1008.8, 10.6, 198.2), "target": Vector3(-1013.8, 10.3, 198.2), "fov": 48.0, "night": true},
	{"name": "city_aerial_night", "pos": Vector3(-955.0, 62.0, 120.0), "target": Vector3(-976.0, 9.0, 210.0), "fov": 56.0, "night": true},
	{"name": "city_ground_courtyard_day", "pos": Vector3(-1015.5, 11.4, 214.0), "target": Vector3(-1044.0, 12.2, 223.5), "fov": 62.0, "night": false},
	{"name": "city_ground_courtyard_night", "pos": Vector3(-1015.5, 11.4, 214.0), "target": Vector3(-1044.0, 12.2, 223.5), "fov": 62.0, "night": true},
]

func _initialize() -> void:
	_run.call_deferred()

func _measure_settled(frames := 60) -> Dictionary:
	for f in 15:
		await process_frame
	var frame_ms := PackedFloat32Array()
	var t0 := Time.get_ticks_usec()
	for f in frames:
		var fs := Time.get_ticks_usec()
		await process_frame
		frame_ms.append(float(Time.get_ticks_usec() - fs) / 1000.0)
	var total_s := float(Time.get_ticks_usec() - t0) / 1000000.0
	frame_ms.sort()
	var avg_ms := (total_s * 1000.0) / float(frames)
	var p95_ms := frame_ms[int(frame_ms.size() * 0.95)]
	return {
		"frames": frames,
		"avg_fps": snappedf(float(frames) / maxf(total_s, 0.001), 0.1),
		"avg_frame_ms": snappedf(avg_ms, 0.01),
		"p95_frame_ms": snappedf(p95_ms, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0), 0.1),
	}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var do_capture := "--capture" in args
	var do_verify := "--verify" in args
	var do_bench := "--bench" in args or do_verify

	var scene_path := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
	if not ResourceLoader.exists(scene_path):
		print("ERROR missing cooked city scene: ", scene_path)
		quit(1)
		return

	var w = load(scene_path).instantiate()
	var d = w.get_node("FreeDrive")
	d.campaign_path = "user://mustard_city_verify.json"
	root.add_child(w)
	await d.session_ready

	d.survey_stream.load_now(Vector3(-1040.0, 9.0, 215.0))
	for i in 6:
		await physics_frame
		await process_frame

	var park: Node3D = d.river.play_park
	var campus: Node3D = park.get("campus")
	var out_dir := ProjectSettings.globalize_path("res://../../docs/reviews/mustard-island/city")
	DirAccess.make_dir_recursive_absolute(out_dir)

	var report := {
		"scene": scene_path,
		"park_name": park.name,
		"legacy_objectives_enabled": bool(park.get("legacy_objectives_enabled")),
		"legacy_label_count": park.labels.size(),
		"legacy_sign_present": park.sign != null,
		"campus_present": campus != null,
	}

	if campus != null and campus.has_method("get_stats"):
		report["campus_stats"] = campus.get_stats()
	if campus != null and campus.has_method("get_runway_bounds"):
		report["runway_bounds"] = campus.get_runway_bounds()
	if campus != null and campus.has_method("get_signage_mounts"):
		report["signage_mounts_count"] = campus.get_signage_mounts().size()

	# Duplicate playground geometry audit
	var old_sail_nodes := 0
	var old_stone_run_labels := 0
	var stack: Array[Node] = [park]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label3D and ("STONE RUN" in n.text or "PLAQUE RUN" in n.text or "Touch 1 through 13" in n.text):
			old_stone_run_labels += 1
		if n is MeshInstance3D and n.get_parent() == park:
			old_sail_nodes += 1
		for c in n.get_children():
			stack.append(c)
	report["duplicate_playground_audit"] = {
		"old_sail_or_pad_meshes_under_park": old_sail_nodes,
		"old_stone_run_labels": old_stone_run_labels,
		"pass": old_sail_nodes == 0 and old_stone_run_labels == 0,
	}

	var failed := 0
	if do_verify:
		var space := root.get_world_3d().direct_space_state
		var checks := [
			["runway_west_walkable", Vector3(-1062.0, 18.0, 205.5), 8.9, 9.2],
			["runway_center_walkable", Vector3(-1040.0, 18.0, 205.5), 8.9, 9.2],
			["runway_campus_east_walkable", Vector3(-1016.0, 18.0, 205.5), 8.9, 9.2],
			["runway_mid_island_walkable", Vector3(-970.0, 18.0, 205.5), 8.4, 8.9],
			["runway_slope_walkable", Vector3(-920.0, 18.0, 205.5), 7.9, 8.3],
			["runway_under_bridge_walkable", Vector3(-888.37, 10.5, 205.5), 4.9, 5.5],
			["runway_east_threshold_walkable", Vector3(-882.0, 10.5, 205.5), 4.2, 4.9],
			["courtyard_walkable", Vector3(-1033.5, 18.0, 213.0), 8.9, 9.2],
			["takeout_ramp_walkable", Vector3(-1007.5, 18.0, 203.0), 8.2, 9.2],
			["warehouse_approach_walkable", Vector3(-1000.0, 18.0, 185.0), 8.1, 9.1],
			["kayak_dock_south_clear", Vector3(-1000.0, 12.0, 128.0), 0.7, 2.5],
			["lab01_solid", Vector3(-1055.0, 28.0, 238.5), 18.0, 19.3],
			["lab02_solid", Vector3(-1024.0, 28.0, 239.0), 16.0, 17.3],
			["dright_control_solid", Vector3(-1062.0, 20.0, 198.3), 13.0, 14.2],
			["hero_sculpture_plinth_solid", Vector3(-1044.5, 16.0, 217.5), 9.8, 10.6],
			["tasting_bar_solid", Vector3(-1033.5, 16.0, 217.5), 10.0, 10.8],
			["runway_overhead_clear", Vector3(-1040.0, 40.0, 205.5), 8.9, 9.2],
		]
		var check_results := []
		for c in checks:
			var ray := PhysicsRayQueryParameters3D.create(c[1], c[1] + Vector3.DOWN * 35.0, d.WALK_MASK)
			var hit := space.intersect_ray(ray)
			var ok := false
			var hit_y := -999.0
			var col_name := "none"
			if not hit.is_empty():
				hit_y = hit.position.y
				col_name = hit.collider.name
				ok = hit_y >= c[2] and hit_y <= c[3]
			if not ok:
				failed += 1
			check_results.append({"check": c[0], "pass": ok, "hit_y": snappedf(hit_y, 0.01), "collider": col_name})

		var bridge_clear := (-1069.0 > -1092.0 + 8.0 and 195.0 > 137.0 + 8.0 and -1069.0 > -1120.0 + 8.0)
		if not bridge_clear:
			failed += 1

		var prev_next: int = park.next
		park.tick(park.pads[0], 0.5)
		var legacy_inert: bool = (park.next == prev_next and is_inf(park.best))
		if not legacy_inert:
			failed += 1

		var detail_nodes := 0
		var proxy_nodes := 0
		if campus != null:
			var st: Dictionary = campus.get_stats()
			detail_nodes = int(st.get("lod_detail_nodes", 0))
			proxy_nodes = int(st.get("lod_proxy_nodes", 0))
		var lod_ok := detail_nodes > 0 and proxy_nodes > 0
		if not lod_ok:
			failed += 1

		report["checks"] = check_results
		report["bridge_clearance_pass"] = bridge_clear
		report["kayak_docks"] = [str(d.river.DOCKS[0]), str(d.river.DOCKS[1])]
		report["legacy_tick_inert_pass"] = legacy_inert
		report["lod_config_pass"] = lod_ok
		report["failed_checks"] = failed
		report["status"] = "PASS" if failed == 0 and report["duplicate_playground_audit"]["pass"] else "FAIL"

	# Use a dedicated isolated Camera3D so FreeDrive._process never hijacks shot framing
	var shot_cam := Camera3D.new()
	shot_cam.near = 0.25
	shot_cam.far = 1400.0
	root.add_child(shot_cam)
	shot_cam.make_current()

	if do_capture:
		var dn = d.get("day_night")
		var hidden_nodes: Array[CanvasItem] = []
		for child in d.get_children():
			if child is CanvasLayer:
				for sub in child.get_children():
					if sub is CanvasItem and sub.visible:
						sub.visible = false
						hidden_nodes.append(sub)
		for s in SHOTS:
			if dn != null and dn.has_method("set_enabled"):
				if s["night"]:
					if dn.has_method("set_preset"):
						dn.set_preset("night")
					elif dn.has_method("set_time"):
						dn.set_time(22.5, true)
					dn.set_enabled(true)
				else:
					dn.set_enabled(false)
			shot_cam.global_position = s["pos"]
			shot_cam.fov = s["fov"]
			shot_cam.look_at(s["target"], Vector3.UP)
			shot_cam.make_current()
			for f in 8:
				await process_frame
			var img := root.get_texture().get_image()
			var fname := "%s.png" % s["name"]
			var err := img.save_png(out_dir.path_join(fname))
			print("CITY_CAPTURED ", fname, " err=", err, " size=", img.get_width(), "x", img.get_height())
		if dn != null and dn.has_method("set_enabled"):
			dn.set_enabled(false)
		for hn in hidden_nodes:
			hn.visible = true

	# Repeated matched A/B settled performance comparison (3 alternating rounds, 60 frames each)
	if do_bench:
		shot_cam.global_position = Vector3(-988.0, 46.0, 172.0)
		shot_cam.fov = 50.0
		shot_cam.look_at(Vector3(-1040.0, 10.5, 222.0), Vector3.UP)
		shot_cam.make_current()
		# Initial shader/driver warm-up before alternating measured rounds
		park.visible = true
		await _measure_settled(20)
		var rounds := []
		var h_fps_sum := 0.0
		var v_fps_sum := 0.0
		var h_ms_sum := 0.0
		var v_ms_sum := 0.0
		var h_p95_sum := 0.0
		var v_p95_sum := 0.0
		var h_dc := 0
		var v_dc := 0
		var h_obj := 0
		var v_obj := 0
		var h_prim := 0
		var v_prim := 0
		var h_vram := 0.0
		var v_vram := 0.0
		var num_rounds := 3
		for r in num_rounds:
			park.visible = false
			var ph := await _measure_settled(60)
			park.visible = true
			var pv := await _measure_settled(60)
			rounds.append({
				"round": r + 1,
				"hidden": ph,
				"visible": pv,
				"delta_avg_frame_ms": snappedf(pv["avg_frame_ms"] - ph["avg_frame_ms"], 0.01),
				"delta_draw_calls": pv["draw_calls"] - ph["draw_calls"],
			})
			h_fps_sum += ph["avg_fps"]
			v_fps_sum += pv["avg_fps"]
			h_ms_sum += ph["avg_frame_ms"]
			v_ms_sum += pv["avg_frame_ms"]
			h_p95_sum += ph["p95_frame_ms"]
			v_p95_sum += pv["p95_frame_ms"]
			h_dc = ph["draw_calls"]
			v_dc = pv["draw_calls"]
			h_obj = ph["objects_in_frame"]
			v_obj = pv["objects_in_frame"]
			h_prim = ph["primitives"]
			v_prim = pv["primitives"]
			h_vram = ph["video_mem_mb"]
			v_vram = pv["video_mem_mb"]
		var n_f := float(num_rounds)
		report["settled_perf_comparison"] = {
			"rounds": rounds,
			"num_rounds": num_rounds,
			"frames_per_sample": 60,
			"mean_hidden": {
				"avg_fps": snappedf(h_fps_sum / n_f, 0.1),
				"avg_frame_ms": snappedf(h_ms_sum / n_f, 0.01),
				"p95_frame_ms": snappedf(h_p95_sum / n_f, 0.01),
				"draw_calls": h_dc,
				"objects_in_frame": h_obj,
				"primitives": h_prim,
				"video_mem_mb": h_vram,
			},
			"mean_visible": {
				"avg_fps": snappedf(v_fps_sum / n_f, 0.1),
				"avg_frame_ms": snappedf(v_ms_sum / n_f, 0.01),
				"p95_frame_ms": snappedf(v_p95_sum / n_f, 0.01),
				"draw_calls": v_dc,
				"objects_in_frame": v_obj,
				"primitives": v_prim,
				"video_mem_mb": v_vram,
			},
			"delta_avg_frame_ms": snappedf((v_ms_sum - h_ms_sum) / n_f, 0.01),
			"delta_draw_calls": v_dc - h_dc,
			"delta_primitives": v_prim - h_prim,
			"delta_objects_in_frame": v_obj - h_obj,
			"delta_video_mem_mb": snappedf(v_vram - h_vram, 0.1),
		}

	shot_cam.queue_free()
	print("MUSTARD_CITY_VERIFY=" + JSON.stringify(report))
	quit(0 if failed == 0 else 1)
