extends SceneTree
## Reproducible 15-minute (900 s) simulated driving and walking soak on the real
## assembled Richmond Free Drive city geometry (richmond_free_drive.tscn).
## Exercises production ambient_traffic.gd, ambient_pedestrians.gd, gps_router.gd,
## and GISLayers streaming across Church Hill, Shockoe Bottom, and Downtown for
## Low (0.40), Balanced (0.75), and High (1.00) traffic densities.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const GPS_GRAPH_PATH := "res://assets/rva_gis/pilot/rva_gps_graph.json"
const OUTPUT_JSON := "res://outputs/combined_traffic_soak_telemetry.json"

const SOAK_SEED := 68092
const DT := 1.0 / 30.0
const PHASE_SECONDS := 300.0 # 5 min per density x 3 = 15 min total (900 s, 27,000 ticks)
const WARMUP_FRAMES := 90
const PHASE_SETTLE_FRAMES := 15
const SAMPLE_INTERVAL_S := 60.0

const DENSITY_PHASES := [
	{"name": "low", "density": 0.40},
	{"name": "balanced", "density": 0.75},
	{"name": "high", "density": 1.00},
]

func _init() -> void:
	call_deferred("_run")

func _percentile(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(round((p / 100.0) * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return sorted[idx]

func _district_bucket(dl: String) -> String:
	if dl.begins_with("church_hill") or dl == "shockoe_church_hill":
		return "church_hill"
	if dl.begins_with("shockoe"):
		return "shockoe_bottom"
	if dl.begins_with("downtown"):
		return "downtown"
	return "other"

func _build_tour(cfg: Dictionary) -> Array[Dictionary]:
	# Ordered driving tour visiting Church Hill, Shockoe Bottom, Downtown, and one-way corridors
	var route_order := [
		"nb_n21",
		"ch_grace_wb",
		"ch_sb_broad_wb",
		"sb_main_wb",
		"sb_cary_oneway",
		"dt_broad_wb",
		"dt_9th_oneway",
		"dt_canal_oneway",
		"dt_slip_oneway",
		"dt_broad_eb",
		"sb_main_eb",
		"sb_ch_turn_loop",
		"ch_sb_turn_return",
		"ch_sb_broad_eb",
		"sb_n21",
	]
	var by_id := {}
	for r in cfg.get("routes", []):
		by_id[String(r.get("id", ""))] = r
	var pts: Array[Dictionary] = []
	for rid in route_order:
		if not by_id.has(rid):
			continue
		var r: Dictionary = by_id[rid]
		var wps: Array = r.get("waypoints_xz", [])
		for wp in wps:
			if wp is Array and wp.size() >= 2:
				var p := Vector2(float(wp[0]), float(wp[1]))
				if pts.is_empty() or (pts[pts.size() - 1].pos as Vector2).distance_to(p) > 2.0:
					pts.append({"pos": p, "route_id": rid, "district": String(r.get("district", ""))})
	return pts

func _compute_tour_length(pts: Array[Dictionary]) -> PackedFloat64Array:
	var cum := PackedFloat64Array()
	cum.resize(pts.size())
	if pts.is_empty():
		return cum
	cum[0] = 0.0
	for i in range(1, pts.size()):
		cum[i] = cum[i - 1] + (pts[i - 1].pos as Vector2).distance_to(pts[i].pos as Vector2)
	return cum

func _sample_tour(pts: Array[Dictionary], cum: PackedFloat64Array, dist: float) -> Dictionary:
	var total := cum[cum.size() - 1]
	var s := fposmod(dist, maxf(1.0, total))
	var lo := 0
	var hi := cum.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	var a: Vector2 = pts[lo].pos
	var b: Vector2 = pts[lo + 1].pos
	var seg := maxf(0.001, cum[lo + 1] - cum[lo])
	var t := clampf((s - cum[lo]) / seg, 0.0, 1.0)
	var dir := (b - a).normalized()
	return {
		"pos": a.lerp(b, t),
		"dir": dir,
		"route_id": String(pts[lo].route_id),
		"district": String(pts[lo].district),
	}

func _verify_gps_routing(router: RefCounted) -> Dictionary:
	var pairs := [
		{"name": "church_hill_to_shockoe", "from": Vector2(-135.0, -180.0), "to": Vector2(-580.0, -350.0)},
		{"name": "shockoe_to_downtown", "from": Vector2(-580.0, -350.0), "to": Vector2(-1100.0, -1100.0)},
		{"name": "downtown_to_church_hill", "from": Vector2(-1100.0, -1100.0), "to": Vector2(-135.0, -180.0)},
		{"name": "church_hill_to_downtown_walk", "from": Vector2(-140.0, -181.0), "to": Vector2(-1100.0, -1100.0), "mode": "foot"},
	]
	var results: Array[Dictionary] = []
	var ok_count := 0
	for pair: Dictionary in pairs:
		var opts := {"mode": String(pair.get("mode", "car"))}
		var route: Dictionary = router.compute_route(pair.from, pair.to, opts)
		var ok := bool(route.get("ok", false))
		var dist_m := float(route.get("total_m", 0.0))
		var edge_path: PackedInt32Array = route.get("edges", PackedInt32Array())
		var finite_ok := is_finite(dist_m) and dist_m > 0.0
		if ok and finite_ok:
			ok_count += 1
		results.append({
			"name": String(pair.name),
			"mode": opts.mode,
			"ok": ok,
			"distance_m": snappedf(dist_m, 0.1),
			"edges": edge_path.size(),
			"turns": (route.get("turns", []) as Array).size(),
			"error": String(route.get("error", "")),
		})
	return {"passed": ok_count == pairs.size(), "ok_count": ok_count, "total": pairs.size(), "routes": results}

func _run() -> void:
	var soak_seed := SOAK_SEED
	var seed_env := OS.get_environment("RVA_SOAK_SEED")
	if not seed_env.is_empty() and seed_env.is_valid_int():
		soak_seed = seed_env.to_int()
	seed(soak_seed)
	var wall_start_ms := Time.get_ticks_msec()

	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("Failed to load " + SCENE_PATH)
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)

	var driver: Node = scene.find_child("Driver", true, false)
	if driver == null:
		driver = scene.get_node_or_null("FreeDrive")
	if driver == null:
		push_error("Driver / FreeDrive node not found")
		quit(1)
		return

	# Wait for session unlock if pilot_start wrapper is active
	var wait_s := 0
	while bool(driver.get("session_locked")) and wait_s < 120:
		await process_frame
		wait_s += 1

	var traffic: Node = driver.get("traffic")
	var ambient: Node = driver.get("ambient")
	var survey_stream: Node = driver.get("survey_stream")
	var body: Node3D = driver.get("body") as Node3D
	var walker: Node3D = driver.get("walker") as Node3D

	if traffic == null:
		push_error("Production traffic node not found on driver")
		quit(1)
		return
	if ambient == null:
		push_error("Production ambient pedestrians node not found on driver")
		quit(1)
		return

	# Load real GPS router
	var gps_script := load("res://gps_router.gd")
	var router: RefCounted = gps_script.new()
	var gps_loaded: bool = bool(router.load_from_file(GPS_GRAPH_PATH))
	var gps_checks := _verify_gps_routing(router) if gps_loaded else {"passed": false, "ok_count": 0, "total": 0, "routes": []}

	# Warmup camera & streaming around Church Hill start
	var cam := Camera3D.new()
	cam.fov = 68.0
	cam.far = 1200.0
	root.add_child(cam)
	cam.current = true

	var tour := _build_tour(traffic.config)
	var tour_cum := _compute_tour_length(tour)
	var tour_total := tour_cum[tour_cum.size() - 1]

	var start_pose := _sample_tour(tour, tour_cum, 0.0)
	var sp0: Vector2 = start_pose.pos
	var last_y := 25.0
	var ry0: float = float(driver.road_height(Vector3(sp0.x, 25.0, sp0.y)))
	if is_finite(ry0):
		last_y = ry0
	if body != null:
		body.global_position = Vector3(sp0.x, last_y + 0.9, sp0.y)
	if survey_stream != null and survey_stream.has_method("load_now"):
		survey_stream.load_now(Vector3(sp0.x, last_y, sp0.y))
	for _w in range(WARMUP_FRAMES):
		if survey_stream != null and survey_stream.has_method("set_focus"):
			survey_stream.set_focus(Vector3(sp0.x, last_y, sp0.y))
		traffic.update_traffic(DT, driver, Vector3(sp0.x, last_y + 0.9, sp0.y))
		ambient.update_population(DT, Vector3(sp0.x, last_y + 0.9, sp0.y))
		await process_frame

	# Memory baseline after warmup
	var mem_baseline := {
		"static_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC)) / (1024.0 * 1024.0), 0.01),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"loaded_chunks": (survey_stream.loaded_paths() as Array).size() if survey_stream != null else 0,
	}
	print("WARMUP_DONE tour_pts=%d tour_len=%.1fm gps_loaded=%s gps_ok=%d/%d mem_mb=%.2f nodes=%d chunks=%d" % [
		tour.size(), tour_total, str(gps_loaded),
		int(gps_checks.ok_count), int(gps_checks.total),
		float(mem_baseline.static_mb), int(mem_baseline.nodes), int(mem_baseline.loaded_chunks)
	])

	var phase_reports: Array[Dictionary] = []
	var all_memory_samples: Array[Dictionary] = []
	var stress_checks: Array[Dictionary] = []
	var sim_elapsed_total := 0.0

	var phase_frames := int(round(PHASE_SECONDS / DT))
	var ch_walk_center := Vector3(-140.33, 25.63, -181.37)

	var phase_filter_env := OS.get_environment("RVA_SOAK_PHASES").strip_edges()
	var phase_filter: PackedStringArray = phase_filter_env.split(",", false) if not phase_filter_env.is_empty() else PackedStringArray()
	var log_ped_overlaps := OS.get_environment("RVA_SOAK_LOG_PED_OVERLAPS") == "1"

	for phase in DENSITY_PHASES:
		var pname: String = String(phase.name)
		if not phase_filter.is_empty() and not phase_filter.has(pname):
			continue
		var pdensity: float = float(phase.density)
		print("STARTING_PHASE %s density=%.2f frames=%d (%.0fs)" % [pname, pdensity, phase_frames, PHASE_SECONDS])

		traffic.set_density(pdensity)
		for _sf in range(PHASE_SETTLE_FRAMES):
			await process_frame

		# Snapshot baseline counters
		var c_completions_0 := int(traffic.total_completions)
		var c_respawns_0 := int(traffic.total_respawns)
		var c_stops_0 := int(traffic.total_intersection_stops)
		var c_gridlock_0 := int(traffic.total_gridlock_recoveries)
		var c_chunk_holds_0 := int(traffic.total_chunk_holds)
		var c_turns_0 := int(traffic.total_turns_completed)
		var c_deferred_0 := int(traffic.total_collision_deferred_overlaps)
		var c_path_blocks_0 := int(traffic.total_spawn_path_blocks)

		# Phase telemetry accumulators
		var step_times_ms := PackedFloat64Array()
		var max_vis := 0
		var sum_vis := 0
		var max_near := 0
		var max_mid := 0
		var max_phys := 0
		var max_rays := 0
		var max_peds := 0
		var max_chunks := 0
		var min_chunks := 999999
		var chunk_transitions := 0
		var prev_chunk_count := (survey_stream.loaded_paths() as Array).size() if survey_stream != null else 0

		var one_way_violations := 0
		var one_way_samples := 0
		var heading_violations := 0
		var non_finite_positions := 0
		var max_visible_step_jump := 0.0
		var max_vertical_jump := 0.0
		var immediate_path_spawn_defects := 0
		var lod_enable_overlap_defects := 0
		var moving_box_overlap_events := 0
		var player_box_violation_events := 0
		var ped_vehicle_overlap_events := 0
		var ped_obb_conflicts := 0
		var ped_crossings_completed := 0
		var ped_cross_transitions := 0
		var prev_ped_states := {}
		var prev_ped_crossings := {}

		var stalled_outside_stop_events := 0
		var stalled_timers := {}
		var prev_vis := {}
		var prev_pos := {}
		var prev_travel := {}
		var prev_col_layer := {}
		var prev_route_id := {}

		var districts_seen := {}
		var routes_seen := {}
		var player_dist := 0.0
		var next_mem_sample := SAMPLE_INTERVAL_S
		var phase_elapsed := 0.0
		var walking_frames := 0
		var driving_frames := 0

		var last_mem := {}
		var orig_walker_pos := walker.global_position if walker != null else Vector3.ZERO
		var orig_on_foot := bool(driver.get("on_foot"))

		for f in range(phase_frames):
			var t_phase := float(f) * DT
			phase_elapsed += DT
			sim_elapsed_total += DT

			# Walking window: seconds [120, 155) in each 300 s phase, on Church Hill N 21st & Grace
			var is_walking := (t_phase >= 120.0 and t_phase < 155.0)
			var focus_pos := Vector3.ZERO
			var fwd_2d := Vector2.RIGHT

			if is_walking and walker != null:
				walking_frames += 1
				driver.set("on_foot", true)
				# Park Gladys 32m away on the block while Wilson walks back and forth across Grace St crosswalk
				var walk_t := t_phase - 120.0
				var wx := ch_walk_center.x + sin(walk_t * 0.45) * 9.0
				var wz := ch_walk_center.z + cos(walk_t * 0.45) * 6.0
				var wy := float(driver.road_height(Vector3(wx, 25.5, wz)))
				if not is_finite(wy):
					wy = last_y
				walker.global_position = Vector3(wx, wy + 0.05, wz)
				if body != null:
					body.global_position = ch_walk_center + Vector3(32.0, 0.9, 10.0)
				focus_pos = walker.global_position
				fwd_2d = Vector2(cos(walk_t * 0.45), -sin(walk_t * 0.45)).normalized()
				cam.look_at_from_position(
					focus_pos - Vector3(fwd_2d.x, 0.0, fwd_2d.y) * 8.0 + Vector3.UP * 4.5,
					focus_pos + Vector3(fwd_2d.x, 0.0, fwd_2d.y) * 12.0 + Vector3.UP * 1.0
				)
			else:
				driving_frames += 1
				driver.set("on_foot", false)
				var spd := 2.5 if fposmod(t_phase, 90.0) > 78.0 else 19.0
				player_dist += spd * DT
				var pose := _sample_tour(tour, tour_cum, player_dist)
				var p2: Vector2 = pose.pos
				fwd_2d = pose.dir
				var ry := float(driver.road_height(Vector3(p2.x, last_y, p2.y)))
				if is_finite(ry):
					last_y = ry
				focus_pos = Vector3(p2.x, last_y + 0.9, p2.y)
				if body != null:
					body.global_position = focus_pos
					body.rotation = Vector3(0.0, atan2(-fwd_2d.x, -fwd_2d.y), 0.0)
				var fwd3 := Vector3(fwd_2d.x, 0.0, fwd_2d.y)
				cam.look_at_from_position(
					focus_pos - fwd3 * 9.5 + Vector3.UP * 4.2,
					focus_pos + fwd3 * 22.0 + Vector3.UP * 1.2
				)

			# Stream actual city geometry around focus
			if survey_stream != null and survey_stream.has_method("set_focus"):
				survey_stream.set_focus(focus_pos)

			# Snapshot pre-step state
			for v: Dictionary in traffic.vehicles:
				var slot := int(v.slot)
				var n: Node3D = v.node
				var col: AnimatableBody3D = v.collider
				prev_vis[slot] = n.visible
				prev_pos[slot] = n.global_position
				prev_travel[slot] = float(v.travel)
				prev_col_layer[slot] = int(col.collision_layer)
				prev_route_id[slot] = String(v.route_id)

			# Measure CPU simulation step time (traffic + pedestrians + streaming focus)
			var t0_us := Time.get_ticks_usec()
			ambient.update_population(DT, focus_pos)
			traffic.update_traffic(DT, driver, focus_pos)
			var step_ms := float(Time.get_ticks_usec() - t0_us) / 1000.0
			step_times_ms.append(step_ms)

			# Active entity counts
			var st: Dictionary = traffic.perf_stats()
			var vis_now := int(st.tier_near) + int(st.tier_mid)
			sum_vis += vis_now
			max_vis = maxi(max_vis, vis_now)
			max_near = maxi(max_near, int(st.tier_near))
			max_mid = maxi(max_mid, int(st.tier_mid))
			max_phys = maxi(max_phys, int(st.physics_queries_last_frame))
			max_rays = maxi(max_rays, int(st.raycasts_last_frame))

			var ped_count: int = ambient.walkers.size() + ambient.crossers.size()
			max_peds = maxi(max_peds, ped_count)
			var active_crossers: Array[Vector3] = ambient.crossing_positions()

			if survey_stream != null:
				var cur_chunks: int = (survey_stream.loaded_paths() as Array).size()
				max_chunks = maxi(max_chunks, cur_chunks)
				min_chunks = mini(min_chunks, cur_chunks)
				if cur_chunks != prev_chunk_count:
					chunk_transitions += 1
					prev_chunk_count = cur_chunks

			# Track pedestrian crosswalk state transitions & completed crossings
			for c_entry: Dictionary in ambient.crossers:
				var cid := String(c_entry.id)
				var st_name := String(c_entry.state)
				if prev_ped_states.has(cid) and prev_ped_states[cid] != st_name:
					ped_cross_transitions += 1
				prev_ped_states[cid] = st_name
				var c_cnt := int(c_entry.crossings)
				var old_cnt := int(prev_ped_crossings.get(cid, 0))
				if c_cnt > old_cnt:
					ped_crossings_completed += (c_cnt - old_cnt)
				prev_ped_crossings[cid] = c_cnt

			# Per-vehicle invariant checks
			var moving_in_boxes := []
			for v: Dictionary in traffic.vehicles:
				var slot := int(v.slot)
				var n: Node3D = v.node
				var col: AnimatableBody3D = v.collider
				if not n.visible:
					stalled_timers[slot] = 0.0
					continue
				districts_seen[_district_bucket(String(v.district))] = true
				routes_seen[String(v.route_id)] = true

				var p := n.global_position
				if not is_finite(p.x) or not is_finite(p.y) or not is_finite(p.z):
					non_finite_positions += 1
					continue

				var was_vis: bool = bool(prev_vis.get(slot, false))
				if not was_vis:
					var rel := Vector2(p.x - focus_pos.x, p.z - focus_pos.z)
					var dist_p := rel.length()
					var along := rel.dot(fwd_2d)
					var lat := absf(rel.dot(Vector2(-fwd_2d.y, fwd_2d.x)))
					if dist_p < float(traffic.spawn_min_player_dist) or (along > 0.0 and along < float(traffic.spawn_forward_clear_m) and lat < 22.0):
						immediate_path_spawn_defects += 1
					stalled_timers[slot] = 0.0
				else:
					var old_p: Vector3 = prev_pos[slot]
					var jump := (p - old_p).length()
					var y_jump := absf(p.y - old_p.y)
					if jump > max_visible_step_jump:
						max_visible_step_jump = jump
					if y_jump > max_vertical_jump:
						max_vertical_jump = y_jump

					# One-way compliance check
					if bool(v.one_way) and String(prev_route_id.get(slot, "")) == String(v.route_id):
						one_way_samples += 1
						if float(v.travel) + 0.001 < float(prev_travel.get(slot, 0.0)):
							one_way_violations += 1
						var pose_v: Dictionary = traffic._sample_route_pose(v.geom, float(v.travel))
						var rdir: Vector3 = pose_v.dir
						var v_fwd := -n.global_transform.basis.x # vehicle forward is -back along basis.x
						var h_dot := Vector2(v_fwd.x, v_fwd.z).normalized().dot(Vector2(rdir.x, rdir.z).normalized())
						if h_dot < 0.85:
							heading_violations += 1

				# Collision enable while overlapping player
				if col.collision_layer != 0 and int(prev_col_layer.get(slot, 0)) == 0:
					var dxz := Vector2(p.x - focus_pos.x, p.z - focus_pos.z).length()
					var dy := absf(p.y - focus_pos.y)
					if dxz < 3.5 and dy < 1.8:
						lod_enable_overlap_defects += 1

				# Pedestrian-vehicle overlap check (distinguish actual OBB conflict vs 2.6m proximity circle)
				for cp: Vector3 in active_crossers:
					var dy_ped := absf(p.y - cp.y)
					var d_xz_ped := Vector2(p.x - cp.x, p.z - cp.z).length()
					if dy_ped < 2.2 and d_xz_ped < 2.6:
						ped_vehicle_overlap_events += 1
						var vf := -n.global_transform.basis.x
						var vfwd := Vector2(vf.x, vf.z).normalized()
						var vright := Vector2(-vfwd.y, vfwd.x)
						var rel_p := Vector2(cp.x - p.x, cp.z - p.z)
						var along_p := rel_p.dot(vfwd)
						var lat_p := rel_p.dot(vright)
						var in_obb := (absf(along_p) <= 2.35 and absf(lat_p) <= 1.05)
						if in_obb:
							ped_obb_conflicts += 1
						if log_ped_overlaps:
							print("PED_OVL_DETAIL phase=%s f=%d slot=%d route=%s lod=%d spd=%.2f dist=%.2f dy=%.2f along=%.2f lat=%.2f in_obb=%s ped=(%.2f,%.2f,%.2f) veh=(%.2f,%.2f,%.2f) wait=%.2f" % [
								pname, f, slot, String(v.route_id), int(v.lod), float(v.speed),
								d_xz_ped, dy_ped, along_p, lat_p, str(in_obb),
								cp.x, cp.y, cp.z, p.x, p.y, p.z, float(v.wait_secs)
							])

				# Moving vehicle inside intersection box check (detects slot-priority blind spot)
				if float(v.speed) > 0.5 and int(v.lod) == int(traffic.LOD_NEAR):
					for stop_d: Dictionary in v.stops:
						var sc: Vector3 = stop_d.center
						var sr: float = float(stop_d.clearance_radius)
						if Vector2(p.x - sc.x, p.z - sc.z).length() <= sr * 0.72:
							moving_in_boxes.append({"slot": slot, "route": String(v.route_id), "box": String(stop_d.id), "pos": p})
							if Vector2(focus_pos.x - sc.x, focus_pos.z - sc.z).length() <= sr * 0.55 and absf(p.y - focus_pos.y) < 2.0:
								player_box_violation_events += 1

				# Stalled route check: speed < 0.1 outside valid stop wait for > 12s
				if float(v.speed) < 0.1 and not bool(v.completed) and float(v.wait_secs) <= 0.01:
					var st_t := float(stalled_timers.get(slot, 0.0)) + DT
					stalled_timers[slot] = st_t
					if st_t >= 12.0:
						stalled_outside_stop_events += 1
						stalled_timers[slot] = 0.0
				else:
					stalled_timers[slot] = 0.0

			# Check pairs of moving vehicles sharing the exact same intersection box
			for i in range(moving_in_boxes.size()):
				for j in range(i + 1, moving_in_boxes.size()):
					var a: Dictionary = moving_in_boxes[i]
					var b: Dictionary = moving_in_boxes[j]
					if a.box == b.box and a.route != b.route:
						var sep := (a.pos as Vector3).distance_to(b.pos as Vector3)
						if sep < 4.8:
							moving_box_overlap_events += 1

			# Periodic memory sample
			if phase_elapsed >= next_mem_sample:
				next_mem_sample += SAMPLE_INTERVAL_S
				last_mem = {
					"phase": pname,
					"sim_time_s": snappedf(sim_elapsed_total, 0.1),
					"static_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC)) / (1024.0 * 1024.0), 0.01),
					"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
					"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
					"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
					"loaded_chunks": (survey_stream.loaded_paths() as Array).size() if survey_stream != null else 0,
					"visible_vehicles": vis_now,
					"pedestrians": ped_count,
				}
				all_memory_samples.append(last_mem)

			# Let Godot process streaming & scene tree periodically without paying full render frame overhead every tick
			if f % 60 == 0:
				await process_frame

		# Restore walker/on_foot
		driver.set("on_foot", orig_on_foot)
		if walker != null:
			walker.global_position = orig_walker_pos

		step_times_ms.sort()
		var p_report := {
			"phase": pname,
			"density": pdensity,
			"duration_s": PHASE_SECONDS,
			"frames": phase_frames,
			"driving_frames": driving_frames,
			"walking_frames": walking_frames,
			"player_distance_m": snappedf(player_dist, 0.1),
			"districts_seen": districts_seen.keys(),
			"routes_seen_count": routes_seen.size(),
			"completions": int(traffic.total_completions) - c_completions_0,
			"respawns": int(traffic.total_respawns) - c_respawns_0,
			"intersection_stops": int(traffic.total_intersection_stops) - c_stops_0,
			"turns_completed": int(traffic.total_turns_completed) - c_turns_0,
			"gridlock_recoveries": int(traffic.total_gridlock_recoveries) - c_gridlock_0,
			"chunk_holds": int(traffic.total_chunk_holds) - c_chunk_holds_0,
			"collision_deferred_overlaps": int(traffic.total_collision_deferred_overlaps) - c_deferred_0,
			"spawn_path_blocks": int(traffic.total_spawn_path_blocks) - c_path_blocks_0,
			"step_time_ms": {
				"p50": snappedf(_percentile(step_times_ms, 50.0), 0.001),
				"p95": snappedf(_percentile(step_times_ms, 95.0), 0.001),
				"p99": snappedf(_percentile(step_times_ms, 99.0), 0.001),
				"max": snappedf(step_times_ms[step_times_ms.size() - 1] if not step_times_ms.is_empty() else 0.0, 0.001),
			},
			"entities": {
				"avg_visible_vehicles": snappedf(float(sum_vis) / float(maxi(1, phase_frames)), 0.1),
				"max_visible_vehicles": max_vis,
				"max_tier_near": max_near,
				"max_tier_mid": max_mid,
				"max_pedestrians": max_peds,
				"max_physics_queries": max_phys,
				"max_raycasts": max_rays,
				"min_loaded_chunks": 0 if min_chunks == 999999 else min_chunks,
				"max_loaded_chunks": max_chunks,
				"chunk_transitions": chunk_transitions,
			},
			"checks": {
				"one_way_samples": one_way_samples,
				"one_way_violations": one_way_violations,
				"heading_violations": heading_violations,
				"non_finite_positions": non_finite_positions,
				"max_visible_step_jump_m": snappedf(max_visible_step_jump, 0.001),
				"max_vertical_jump_m": snappedf(max_vertical_jump, 0.001),
				"immediate_path_spawn_defects": immediate_path_spawn_defects,
				"lod_enable_overlap_defects": lod_enable_overlap_defects,
				"moving_box_overlap_events": moving_box_overlap_events,
				"player_box_violation_events": player_box_violation_events,
				"ped_vehicle_overlap_events": ped_vehicle_overlap_events,
				"ped_obb_conflicts": ped_obb_conflicts,
				"ped_cross_transitions": ped_cross_transitions,
				"ped_crossings_completed": ped_crossings_completed,
				"stalled_outside_stop_events": stalled_outside_stop_events,
			},
		}
		phase_reports.append(p_report)
		print("PHASE_DONE %s p50=%.3fms p95=%.3fms p99=%.3fms max_vis=%d completions=%d respawns=%d stops=%d ped_crossings=%d one_way_v=%d heading_v=%d ped_ovl=%d ped_obb=%d box_ovl=%d stall=%d jump=%.3f" % [
			pname,
			float(p_report.step_time_ms.p50),
			float(p_report.step_time_ms.p95),
			float(p_report.step_time_ms.p99),
			max_vis,
			int(p_report.completions),
			int(p_report.respawns),
			int(p_report.intersection_stops),
			ped_crossings_completed,
			one_way_violations,
			heading_violations,
			ped_vehicle_overlap_events,
			ped_obb_conflicts,
			moving_box_overlap_events,
			stalled_outside_stop_events,
			max_visible_step_jump,
		])

	# --- Dedicated reproducible regression probes for player-on-foot & intersection yielding ---
	var test_pos := Vector3(-140.33, 25.63, -181.37)
	if body != null and walker != null:
		# Probe 1: on_foot player standing at test_pos while Gladys (body) is parked 45m away
		driver.set("on_foot", true)
		body.global_position = test_pos + Vector3(45.0, 0.9, 0.0)
		walker.global_position = test_pos + Vector3(0.0, 0.05, 0.0)
		var overlap_on_foot: bool = bool(traffic._overlaps_player_body(driver, test_pos, Vector3.RIGHT))
		var path_block_on_foot: bool = bool(traffic._is_in_player_immediate_path(driver, test_pos + Vector3(5.0, 0.0, 0.0)))
		stress_checks.append({
			"name": "on_foot_overlap_checks_walker_not_parked_car",
			"passed": overlap_on_foot,
			"detail": "overlap_on_foot=%s (walker at target, Gladys 45m away)" % str(overlap_on_foot),
		})
		stress_checks.append({
			"name": "on_foot_spawn_path_checks_walker_not_parked_car",
			"passed": path_block_on_foot,
			"detail": "path_block_on_foot=%s (spawn 5m from walker, Gladys 45m away)" % str(path_block_on_foot),
		})
		driver.set("on_foot", false)

	# Probe 2: Intersection occupied check when HIGHER-slot vehicle (slot=1) is already moving in the box
	if traffic.vehicles.size() >= 2:
		var v0: Dictionary = traffic.vehicles[0]
		var v1: Dictionary = traffic.vehicles[1]
		var box_center := Vector3(-140.0, 25.6, -181.0)
		var saved_vis1 := (v1.node as Node3D).visible
		var saved_pos1 := (v1.node as Node3D).global_position
		var saved_spd1 := float(v1.speed)
		(v1.node as Node3D).visible = true
		(v1.node as Node3D).global_position = box_center
		v1.speed = 5.0
		if body != null:
			body.global_position = box_center + Vector3(80.0, 0.9, 0.0)
		var v0_yields_to_moving_v1: bool = bool(traffic._intersection_occupied(driver, box_center, 12.0, int(v0.slot)))
		(v1.node as Node3D).visible = saved_vis1
		(v1.node as Node3D).global_position = saved_pos1
		v1.speed = saved_spd1
		stress_checks.append({
			"name": "slot0_yields_to_moving_higher_slot_in_box",
			"passed": v0_yields_to_moving_v1,
			"detail": "slot0_sees_moving_slot1=%s" % str(v0_yields_to_moving_v1),
		})

	for sc: Dictionary in stress_checks:
		print("[%s] %s — %s" % ["PASS" if bool(sc.passed) else "FAIL", String(sc.name), String(sc.detail)])

	var mem_final := {
		"static_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC)) / (1024.0 * 1024.0), 0.01),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"loaded_chunks": (survey_stream.loaded_paths() as Array).size() if survey_stream != null else 0,
	}
	var mem_delta_mb := snappedf(float(mem_final.static_mb) - float(mem_baseline.static_mb), 0.01)
	var wall_elapsed_s := snappedf(float(Time.get_ticks_msec() - wall_start_ms) / 1000.0, 0.1)

	var report := {
		"suite": "combined_traffic_soak",
		"commit_base": "68bfb92",
		"seed": soak_seed,
		"dt": DT,
		"total_sim_seconds": sim_elapsed_total,
		"wall_elapsed_s": wall_elapsed_s,
		"scene": SCENE_PATH,
		"gps_loaded": gps_loaded,
		"gps_checks": gps_checks,
		"memory_baseline": mem_baseline,
		"memory_final": mem_final,
		"memory_delta_mb": mem_delta_mb,
		"memory_samples": all_memory_samples,
		"phases": phase_reports,
		"stress_checks": stress_checks,
	}

	var out_path := OS.get_environment("RVA_SOAK_OUT")
	if out_path.is_empty():
		out_path = OUTPUT_JSON
	var abs_out := ProjectSettings.globalize_path("res://outputs")
	DirAccess.make_dir_recursive_absolute(abs_out)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("COMBINED_SOAK_DONE wall_s=%.1f mem_delta_mb=%.2f json=%s" % [wall_elapsed_s, mem_delta_mb, out_path])
	quit(0)
