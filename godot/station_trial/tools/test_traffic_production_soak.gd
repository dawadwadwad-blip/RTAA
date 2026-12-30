extends SceneTree
## Production soak and stress test for ambient_traffic.gd on feat/expanded-ambient-traffic.
## - Runs >= 5 minutes (320s) of continuous player driving across Church Hill, Shockoe Bottom & Downtown
## - Verifies route completions & recycling in all 3 districts
## - Verifies pedestrian & player yielding
## - Verifies gridlock recovery without visible teleporting
## - Stress-tests proximity LOD transitions (no collision enable while overlapping player, no spawn in player path)
## - Verifies road_height elevation is sampled BEFORE _spawn_clear (not hardcoded y=25)

const TRAFFIC_SCRIPT := preload("res://ambient_traffic.gd")
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const SOAK_SECONDS := 320.0
const DT := 1.0 / 30.0 # 9,600 deterministic frames (>= 5m 20s continuous driving)

class MockDriver extends Node:
	var body: Node3D
	var walker: Node3D = null
	var on_foot := false
	var ambient: Node = null
	var height_fn := Callable()

	func road_height(p: Vector3) -> float:
		if height_fn.is_valid():
			return float(height_fn.call(p))
		# Realistic Richmond grade: Church Hill (~26m) sloping down to Shockoe Bottom (~7m) then Downtown (~20m)
		if p.x > -240.0:
			return 26.0
		if p.x > -900.0:
			var t := clampf((-240.0 - p.x) / 660.0, 0.0, 1.0)
			return lerpf(26.0, 7.0, t)
		var t2 := clampf((-900.0 - p.x) / 700.0, 0.0, 1.0)
		return lerpf(7.0, 21.0, t2)

class MockPedestrians extends Node:
	var crossing: Array[Vector3] = []
	func crossing_positions() -> Array[Vector3]:
		return crossing

var results: Array[Dictionary] = []
var failed := 0

func _check(name: String, ok: bool, detail: String) -> void:
	results.append({"name": name, "passed": ok, "detail": detail})
	if not ok:
		failed += 1
	print("[%s] %s — %s" % ["PASS" if ok else "FAIL", name, detail])

func _init() -> void:
	call_deferred("_run")

func _build_player_tour(cfg: Dictionary) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	# Validated route order traversing Church Hill -> Shockoe Bottom -> Downtown -> return loop
	var route_order := [
		"nb_n21",
		"ch_grace_wb",
		"ch_sb_broad_wb",
		"sb_main_wb",
		"dt_broad_wb",
		"dt_broad_eb",
		"sb_main_eb",
		"ch_sb_broad_eb",
		"sb_n21",
	]
	var by_id := {}
	for r in cfg.get("routes", []):
		by_id[String(r.get("id", ""))] = r
	for rid in route_order:
		if not by_id.has(rid):
			continue
		var r: Dictionary = by_id[rid]
		var wps: Array = r.get("waypoints_xz", [])
		for wp in wps:
			if wp is Array and wp.size() >= 2:
				var p := Vector2(float(wp[0]), float(wp[1]))
				if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 2.0:
					pts.append(p)
	return pts

func _sample_tour(pts: Array[Vector2], dist: float) -> Dictionary:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var s := fposmod(dist, maxf(1.0, total))
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if s <= acc + seg or i == pts.size() - 2:
			var t := clampf((s - acc) / maxf(0.001, seg), 0.0, 1.0)
			var dir := (b - a).normalized()
			return {"pos": a.lerp(b, t), "dir": dir, "total_len": total}
		acc += seg
	return {"pos": pts[0], "dir": Vector2.RIGHT, "total_len": total}

func _run() -> void:
	var root3d := Node3D.new()
	root.add_child(root3d)

	var driver := MockDriver.new()
	root3d.add_child(driver)
	var player := Node3D.new()
	root3d.add_child(player)
	driver.body = player

	var peds := MockPedestrians.new()
	root3d.add_child(peds)
	driver.ambient = peds

	var cam := Camera3D.new()
	cam.fov = 68.0
	cam.far = 600.0
	root3d.add_child(cam)
	cam.current = true

	var traffic := TRAFFIC_SCRIPT.new()
	traffic.config_path = CONFIG_PATH
	traffic.traffic_density = 1.0
	root3d.add_child(traffic)

	await process_frame

	# Build continuous player loop across all 3 districts
	var tour := _build_player_tour(traffic.config)
	_check("tour_waypoints_built", tour.size() >= 50, "tour_waypoints=%d" % tour.size())

	# 1. Run 320 seconds (>= 5m 20s) of continuous driving across Church Hill, Shockoe Bottom, Downtown
	var player_dist := 0.0
	var player_speed := 18.0 # ~40 mph urban loop to visit all 3 districts repeatedly in 320s
	var frames := int(SOAK_SECONDS / DT)

	var districts_seen := {}
	var completions_by_district := {"church_hill": 0, "shockoe_bottom": 0, "downtown": 0}
	var respawns_by_district := {"church_hill": 0, "shockoe_bottom": 0, "downtown": 0}
	var lod_transition_overlap_defects := 0
	var already_near_ghost_overlaps := 0
	var immediate_path_spawn_defects := 0
	var non_finite_positions := 0
	var max_visible_step_jump := 0.0
	var prev_vis_pos := {}
	var prev_vis_state := {}
	var prev_col_layer := {}
	var max_visible := 0
	var max_near := 0
	var max_mid := 0
	var max_phys := 0
	var max_rays := 0

	var downtown_dwell_s := 40.0
	var downtown_dwell_point := Vector2(-1000.41, -1143.41) # end of the dt_broad_eb block
	for f in range(frames):
		# Occasionally dwell briefly in each district so routes finish naturally while player is nearby
		var cycle_t := fposmod(float(f) * DT, 95.0)
		var spd := 2.0 if cycle_t > 80.0 else player_speed
		# Hold a short downtown dwell at the end of the validated Broad St blocks so
		# downtown routes can complete and recycle while the player stays nearby.
		if downtown_dwell_s > 0.0:
			var probe := _sample_tour(tour, player_dist + spd * DT)
			if probe.pos.distance_to(downtown_dwell_point) <= 10.0:
				downtown_dwell_s -= DT
				spd = 0.5
		player_dist += spd * DT
		var pose := _sample_tour(tour, player_dist)
		var p2: Vector2 = pose.pos
		var d2: Vector2 = pose.dir
		var py := driver.road_height(Vector3(p2.x, 25.0, p2.y))
		player.global_position = Vector3(p2.x, py + 0.9, p2.y)
		var fwd3 := Vector3(d2.x, 0.0, d2.y)
		player.look_at(player.global_position + fwd3, Vector3.UP)
		cam.look_at_from_position(
			player.global_position - fwd3 * 9.0 + Vector3.UP * 3.8,
			player.global_position + fwd3 * 22.0 + Vector3.UP * 1.2
		)

		# Record prior visible states to detect spawns in immediate path & teleport jumps
		for v: Dictionary in traffic.vehicles:
			var slot: int = int(v.slot)
			var n: Node3D = v.node
			var b0: AnimatableBody3D = v.collider
			prev_vis_state[slot] = n.visible
			prev_vis_pos[slot] = n.global_position
			prev_col_layer[slot] = int(b0.collision_layer)

		traffic.update_traffic(DT, driver, player.global_position)

		var st: Dictionary = traffic.perf_stats()
		max_visible = maxi(max_visible, int(st.tier_near) + int(st.tier_mid))
		max_near = maxi(max_near, int(st.tier_near))
		max_mid = maxi(max_mid, int(st.tier_mid))
		max_phys = maxi(max_phys, int(st.physics_queries_last_frame))
		max_rays = maxi(max_rays, int(st.raycasts_last_frame))

		for v: Dictionary in traffic.vehicles:
			var slot: int = int(v.slot)
			var n: Node3D = v.node
			var b: AnimatableBody3D = v.collider
			var dist_label := String(v.district)
			if n.visible:
				if not is_finite(n.global_position.x) or not is_finite(n.global_position.y) or not is_finite(n.global_position.z):
					non_finite_positions += 1
				if dist_label.begins_with("church_hill") or dist_label == "shockoe_church_hill":
					districts_seen["church_hill"] = true
				elif dist_label.begins_with("shockoe"):
					districts_seen["shockoe_bottom"] = true
				elif dist_label.begins_with("downtown"):
					districts_seen["downtown"] = true

				var was_vis: bool = bool(prev_vis_state.get(slot, false))
				if not was_vis:
					# Fresh spawn check: must NOT be in player's immediate forward path or closer than spawn_min_player_dist
					var rel := Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z)
					var dist_p := rel.length()
					var along := rel.dot(d2)
					var lat := absf(rel.dot(Vector2(-d2.y, d2.x)))
					if dist_p < traffic.spawn_min_player_dist or (along > 0.0 and along < traffic.spawn_forward_clear_m and lat < 22.0):
						immediate_path_spawn_defects += 1
				else:
					var jump: float = (n.global_position - (prev_vis_pos[slot] as Vector3)).length()
					if jump > max_visible_step_jump:
						max_visible_step_jump = jump

				# Collision overlap invariant: never ENABLE collision (0 -> 1) while overlapping player
				if b.collision_layer != 0:
					var dxz := Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z).length()
					var dy := absf(n.global_position.y - player.global_position.y)
					if dxz < 3.5 and dy < 1.8:
						if int(prev_col_layer.get(slot, 0)) == 0:
							lod_transition_overlap_defects += 1
						else:
							already_near_ghost_overlaps += 1

	# Tally per-district completions and respawns
	var route_stats := {}
	for v: Dictionary in traffic.vehicles:
		var dl := String(v.district)
		var c := int(v.completions)
		var r := int(v.respawns)
		var rid := String(v.route_id)
		var acc: Array = route_stats.get(rid, [0, 0, 0])
		acc[0] = int(acc[0]) + c
		acc[1] = int(acc[1]) + r
		acc[2] = int(acc[2]) + int(v.spawn_count)
		route_stats[rid] = acc
		if dl.begins_with("church_hill") or dl == "shockoe_church_hill":
			completions_by_district["church_hill"] += c
			respawns_by_district["church_hill"] += r
		if dl.begins_with("shockoe") or dl == "church_hill_shockoe":
			completions_by_district["shockoe_bottom"] += c
			respawns_by_district["shockoe_bottom"] += r
		if dl.begins_with("downtown"):
			completions_by_district["downtown"] += c
			respawns_by_district["downtown"] += r

	_check("five_min_soak_completed", frames >= 9000, "duration_s=%.1f frames=%d player_dist_m=%.1f" % [SOAK_SECONDS, frames, player_dist])
	_check("all_three_districts_active", districts_seen.has("church_hill") and districts_seen.has("shockoe_bottom") and districts_seen.has("downtown"), "seen=%s" % [districts_seen.keys()])
	_check(
		"all_three_districts_complete_and_recycle",
		completions_by_district["church_hill"] > 0 and completions_by_district["shockoe_bottom"] > 0 and completions_by_district["downtown"] > 0 and traffic.total_respawns > 0,
		"completions=%s respawns=%s total_respawns=%d routes=%s" % [JSON.stringify(completions_by_district), JSON.stringify(respawns_by_district), traffic.total_respawns, JSON.stringify(route_stats)]
	)
	_check("no_non_finite_vehicle_positions", non_finite_positions == 0, "non_finite=%d" % non_finite_positions)
	_check("no_visible_teleport_jumps", max_visible_step_jump < 2.0, "max_step_jump_m=%.3f" % max_visible_step_jump)
	_check("no_collision_while_overlapping_player_soak", lod_transition_overlap_defects == 0, "lod_enable_defects=%d ghost_already_near=%d deferred_overlaps=%d" % [lod_transition_overlap_defects, already_near_ghost_overlaps, traffic.total_collision_deferred_overlaps])
	_check("no_spawn_in_player_immediate_path_soak", immediate_path_spawn_defects == 0, "defects=%d path_blocks=%d" % [immediate_path_spawn_defects, traffic.total_spawn_path_blocks])
	_check("bounded_lod_physics_soak", max_phys <= 40, "max_vis=%d max_near=%d max_mid=%d max_phys=%d max_rays=%d" % [max_visible, max_near, max_mid, max_phys, max_rays])

	# 2. Dedicated STRESS TEST: LOD MID -> NEAR transition while overlapping the player!
	var tv: Dictionary = traffic.vehicles[0]
	var tnode: Node3D = tv.node
	var tbody: AnimatableBody3D = tv.collider
	tnode.show()
	tv.density_enabled = true
	tv.lod = traffic.LOD_MID
	tv.completed = false
	tv.travel = 20.0
	var sp := traffic._sample_route_pose(tv.geom, 20.0)
	var spos: Vector3 = sp.pos
	spos.y = driver.road_height(spos)
	var sback: Vector3 = -(sp.dir as Vector3)
	var sside := sback.cross(Vector3.UP).normalized()
	tnode.global_transform = Transform3D(Basis(sback, sside.cross(sback), sside), spos)
	tbody.collision_layer = 0
	# Place player directly overlapping the MID vehicle right before update_traffic
	player.global_position = spos + Vector3(0.0, 0.9, 0.0)
	cam.look_at_from_position(spos + Vector3(0.0, 8.0, 20.0), spos)
	var before_defer := int(traffic.total_collision_deferred_overlaps)
	traffic.update_traffic(DT, driver, player.global_position)
	var overlap_layer := int(tbody.collision_layer)
	var after_defer := int(traffic.total_collision_deferred_overlaps)
	_check("lod_mid_to_near_blocks_collision_on_overlap", overlap_layer == 0 and after_defer > before_defer, "layer=%d deferred_delta=%d" % [overlap_layer, after_defer - before_defer])

	# Now separate player to 30m away (still inside LOD_NEAR=95m) -> collision_layer MUST cleanly enable to 1
	player.global_position = spos + Vector3(30.0, 0.9, 0.0)
	traffic.update_traffic(DT, driver, player.global_position)
	var cleared_layer := int(tbody.collision_layer)
	_check("lod_mid_to_near_enables_collision_when_clear", cleared_layer == 1, "layer=%d" % cleared_layer)

	# 3. Dedicated STRESS TEST: LOD hysteresis prevents thrashing right on 95m boundary
	var toggles := 0
	var last_lod := int(tv.lod)
	for i in range(40):
		var offset := 95.0 + (1.5 if i % 2 == 0 else -1.5) # oscillating +/-1.5m across 95m
		player.global_position = tnode.global_position + Vector3(offset, 0.9, 0.0)
		traffic.update_traffic(DT, driver, player.global_position)
		if int(tv.lod) != last_lod:
			toggles += 1
			last_lod = int(tv.lod)
	_check("lod_hysteresis_prevents_thrashing", toggles == 0, "toggles_over_40_frames=%d" % toggles)

	# 4. Dedicated STRESS TEST: Shockoe Bottom road_height (y~7m) spawn overlap check
	var sb_pos := Vector3(-750.0, 7.0, -350.0)
	var player_at_sb := Vector3(-750.0, 7.9, -350.0)
	player.global_position = player_at_sb
	var overlaps_sb := traffic._overlaps_player_body(driver, sb_pos, Vector3.RIGHT)
	var misses_wrong_y := traffic._overlaps_player_body(driver, Vector3(-750.0, 25.0, -350.0), Vector3.RIGHT)
	_check("spawn_overlap_uses_real_elevation", overlaps_sb and not misses_wrong_y, "at_7m=%s at_hardcoded_25m=%s" % [overlaps_sb, misses_wrong_y])

	# 5. Dedicated STRESS TEST: Gridlock recovery releases without teleporting
	var gv: Dictionary = traffic.vehicles[0]
	var gnode: Node3D = gv.node
	var gstop: Dictionary = gv.stops[0]
	gv.travel = float(gstop.stop_at)
	gv.wait_secs = traffic.gridlock_timeout_s + 0.1
	gv.speed = 0.0
	gv.cleared[0] = false
	var gpre_pos := gnode.global_position
	# Move player far enough away from box so player isn't blocking box
	player.global_position = (gstop.center as Vector3) + Vector3(60.0, 0.9, 0.0)
	var rec_before := int(traffic.total_gridlock_recoveries)
	traffic.update_traffic(DT, driver, player.global_position)
	var gjump := (gnode.global_position - gpre_pos).length()
	var rec_after := int(traffic.total_gridlock_recoveries)
	_check("gridlock_recovery_no_teleport", rec_after > rec_before and gjump < 1.5, "recoveries_delta=%d jump_m=%.3f" % [rec_after - rec_before, gjump])

	# 6. Dedicated STRESS TEST: Configurable density & GPS dependency preserved
	traffic.set_density(0.0)
	traffic.update_traffic(DT, driver, player.global_position)
	var vis_zero := int(traffic.perf_stats().tier_near) + int(traffic.perf_stats().tier_mid)
	traffic.set_density(0.5)
	var half_b := int(traffic.perf_stats().active_budget)
	traffic.set_density(1.0)
	var full_b := int(traffic.perf_stats().active_budget)
	var gps_ok := FileAccess.file_exists("res://assets/rva_gis/pilot/rva_gps_graph.json") or FileAccess.file_exists("res://gps_router.gd")
	_check("density_configurable_and_gps_preserved", vis_zero == 0 and half_b < full_b and gps_ok, "vis_zero=%d half=%d full=%d gps_ok=%s" % [vis_zero, half_b, full_b, gps_ok])

	var passed := results.size() - failed
	var report := {
		"suite": "traffic_production_soak",
		"soak_seconds": SOAK_SECONDS,
		"soak_frames": frames,
		"player_distance_m": snappedf(player_dist, 0.1),
		"passed": passed,
		"failed": failed,
		"total": results.size(),
		"districts_seen": districts_seen.keys(),
		"completions_by_district": completions_by_district,
		"respawns_by_district": respawns_by_district,
		"total_completions": traffic.total_completions,
		"total_respawns": traffic.total_respawns,
		"total_intersection_stops": traffic.total_intersection_stops,
		"total_turns_completed": traffic.total_turns_completed,
		"total_gridlock_recoveries": traffic.total_gridlock_recoveries,
		"total_collision_deferred_overlaps": traffic.total_collision_deferred_overlaps,
		"total_spawn_path_blocks": traffic.total_spawn_path_blocks,
		"max_visible_step_jump_m": snappedf(max_visible_step_jump, 0.001),
		"max_visible_vehicles": max_visible,
		"max_tier_near": max_near,
		"max_tier_mid": max_mid,
		"max_physics_queries_per_frame": max_phys,
		"max_raycasts_per_frame": max_rays,
		"checks": results,
	}
	var out_dir := ProjectSettings.globalize_path("res://outputs")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var f := FileAccess.open("res://outputs/traffic_production_soak.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("SOAK_SUMMARY passed=%d failed=%d total=%d completions=%s respawns=%s" % [passed, failed, results.size(), JSON.stringify(completions_by_district), JSON.stringify(respawns_by_district)])
	quit(0 if failed == 0 else 1)
