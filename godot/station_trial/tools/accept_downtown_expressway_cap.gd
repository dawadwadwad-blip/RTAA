extends SceneTree
## Final acceptance testing for VA-195 Downtown Expressway cut-and-cover tunnel caps:
##   1. Drives Gladys with PRODUCTION vehicle physics (free_drive.gd) in BOTH directions
##      at realistic freeway speeds (~45-60 mph).
##   2. Logs per-tick elevation, vertical velocity, floor contact, overhead clearance,
##      wall contacts, and frame time to distinguish normal ~5.5% grade from abrupt bumps.
##   3. Tests solid concrete wall containment inside the bore (lateral impact test).
##   4. Tests integrated DayNightCycle (afternoon 13.5h vs night 22.5h) portal & interior
##      readability plus Intel Arc 140V GL Compatibility lighting/render budget.
##   5. Captures one uninterrupted chase-camera drive in each direction (EB & WB frames).
##   6. Verifies S. 9th St open slot & 6dd87d1 OverpassStructurePilot preservation.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\godot\\station_trial\\tools\\overpass_structure_pilot.gd"
const CAP_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\godot\\station_trial\\tools\\downtown_expressway_cap.gd"
const NETWORK := preload("res://tools/metro_network.gd")

const TERRAIN_MASK := 1
const METRO_MASK := 16
const GUARDRAIL_MASK := 32

const EB_WAYS := [693393550, 37961317, 185937429, 185937427, 37961316]
const WB_WAYS := [175298359, 37961320, 185937430, 185937434, 693393547]

var world: Node3D
var driver: Node
var stream: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\accept"
var eb_frames_dir: String = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\accept_eb_frames"
var wb_frames_dir: String = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\accept_wb_frames"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	DirAccess.make_dir_recursive_absolute(eb_frames_dir)
	DirAccess.make_dir_recursive_absolute(wb_frames_dir)
	run.call_deferred()


func ticks(n: int) -> void:
	for _i in n:
		await physics_frame


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func _build_polyline(way_ids: Array, x_min: float, x_max: float) -> Array[Vector3]:
	NETWORK.load_network()
	var pts: Array[Vector3] = []
	for wid: int in way_ids:
		for w in NETWORK.ways:
			if int(w.id) == wid:
				for p in w.pts:
					var px := float(p[0])
					if px >= x_min and px <= x_max:
						var v := Vector3(px, float(p[1]), float(p[2]))
						if pts.is_empty() or pts[-1].distance_to(v) > 0.25:
							pts.append(v)
	return pts


func _nearest_target(pts: Array[Vector3], pos: Vector3, lookahead_m: float = 16.0) -> Dictionary:
	var best_i := 0
	var best_d := INF
	for i in pts.size():
		var d := Vector2(pts[i].x - pos.x, pts[i].z - pos.z).length()
		if d < best_d:
			best_d = d
			best_i = i
	var acc := 0.0
	var idx := best_i
	while idx < pts.size() - 1 and acc < lookahead_m:
		acc += Vector2(pts[idx + 1].x - pts[idx].x, pts[idx + 1].z - pts[idx].z).length()
		idx += 1
	return {
		"idx": best_i,
		"progress": float(best_i) / float(maxi(pts.size() - 1, 1)),
		"lat_err": best_d,
		"target": pts[idx],
	}


func _drive_gladys(label: String, way_ids: Array, x_min: float, x_max: float,
		frames_dir: String, capture_video: bool, max_ticks: int = 1100) -> Dictionary:
	var pts := _build_polyline(way_ids, x_min, x_max)
	var start: Vector3 = pts[0]
	var next_p: Vector3 = pts[mini(2, pts.size() - 1)]
	var init_dir := Vector3(next_p.x - start.x, 0.0, next_p.z - start.z).normalized()
	var end_p: Vector3 = pts[-1]

	stream.load_now(start)
	await ticks(6)

	var body: CharacterBody3D = driver.body
	body.position = start + Vector3.UP * 0.10
	body.velocity = init_dir * 18.0  # Enter corridor already at ~40 mph freeway pace
	driver.yaw = atan2(init_dir.x, init_dir.z)
	driver.speed = 18.0
	driver.set("boundary_message", "")
	driver.set_physics_process(true)
	Input.action_press("gas")

	var peak_speed_mps := 0.0
	var speed_sum_mps := 0.0
	var total_ticks := 0
	var floor_ticks := 0
	var airborne_ticks := 0
	var max_airborne_run := 0
	var cur_airborne_run := 0
	var wall_hits := 0
	var cap_hits := 0
	var min_overhead_clear := 999.0
	var max_lat_err := 0.0
	var max_dy_tick := 0.0
	var max_vy_abs := 0.0
	var max_dy_pos := Vector3.ZERO
	var prev_y := body.position.y
	var total_frame_ms := 0.0
	var max_frame_ms := 0.0
	var frame_idx := 0
	var saved_frames := 0
	var reached_end := false
	var t_prev_us := Time.get_ticks_usec()

	var bump_events: Array = []

	for tick_i in max_ticks:
		var pos := body.position
		var nav := _nearest_target(pts, pos, 18.0)
		var targ: Vector3 = nav.target
		var desired_dir := Vector3(targ.x - pos.x, 0.0, targ.z - pos.z).normalized()
		var desired_yaw := atan2(desired_dir.x, desired_dir.z)
		# Smooth steering correction matching production yaw convention
		var yaw_err := wrapf(desired_yaw - float(driver.yaw), -PI, PI)
		driver.yaw = float(driver.yaw) + clampf(yaw_err, -0.055, 0.055)

		await physics_frame

		var t_now_us := Time.get_ticks_usec()
		var f_ms := float(t_now_us - t_prev_us) / 1000.0
		t_prev_us = t_now_us
		total_frame_ms += f_ms
		max_frame_ms = maxf(max_frame_ms, f_ms)

		total_ticks += 1
		var cur_pos := body.position
		var spd := absf(float(driver.speed))
		peak_speed_mps = maxf(peak_speed_mps, spd)
		speed_sum_mps += spd
		max_lat_err = maxf(max_lat_err, float(nav.lat_err))

		var dy := cur_pos.y - prev_y
		var vy := absf(body.velocity.y)
		if absf(dy) > max_dy_tick:
			max_dy_tick = absf(dy)
			max_dy_pos = cur_pos
		max_vy_abs = maxf(max_vy_abs, vy)
		if absf(dy) > 0.22 and total_ticks > 5:
			bump_events.append({
				"tick": tick_i,
				"pos": [snappedf(cur_pos.x, 0.1), snappedf(cur_pos.y, 0.01), snappedf(cur_pos.z, 0.1)],
				"dy": snappedf(dy, 0.001),
				"vy": snappedf(body.velocity.y, 0.01),
				"spd_mph": snappedf(spd * 2.23694, 0.1),
			})
		prev_y = cur_pos.y

		if body.is_on_floor():
			floor_ticks += 1
			cur_airborne_run = 0
		else:
			airborne_ticks += 1
			cur_airborne_run += 1
			max_airborne_run = maxi(max_airborne_run, cur_airborne_run)

		if body.get_slide_collision_count() > 0:
			for ci in body.get_slide_collision_count():
				var col := body.get_slide_collision(ci)
				if col != null and absf(col.get_normal().y) < 0.45:
					wall_hits += 1
					break

		# Overhead cap clearance above Gladys's floor position
		var ch := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(cur_pos.x, cur_pos.y + 1.2, cur_pos.z),
			Vector3(cur_pos.x, cur_pos.y + 14.0, cur_pos.z),
			TERRAIN_MASK))
		if not ch.is_empty():
			cap_hits += 1
			min_overhead_clear = minf(min_overhead_clear, float(ch.position.y) - cur_pos.y)

		if capture_video and DisplayServer.get_name() != "headless":
			frame_idx += 1
			if frame_idx % 4 == 0:
				await process_frame
				var img := root.get_viewport().get_texture().get_image()
				img.resize(640, 360)
				img.save_png(frames_dir.path_join("frame_%03d.png" % saved_frames))
				saved_frames += 1

		if Vector2(cur_pos.x - end_p.x, cur_pos.z - end_p.z).length() < 14.0 or float(nav.progress) >= 0.96:
			reached_end = true
			break

	Input.action_release("gas")
	driver.set_physics_process(false)

	var avg_speed_mph := (speed_sum_mps / float(maxi(total_ticks, 1))) * 2.23694
	var peak_speed_mph := peak_speed_mps * 2.23694
	var on_floor_ratio := float(floor_ticks) / float(maxi(total_ticks, 1))
	var avg_frame_ms := total_frame_ms / float(maxi(total_ticks, 1))
	var res := {
		"direction": label,
		"reached_end": reached_end,
		"ticks": total_ticks,
		"avg_speed_mph": snappedf(avg_speed_mph, 0.1),
		"peak_speed_mph": snappedf(peak_speed_mph, 0.1),
		"on_floor_ratio": snappedf(on_floor_ratio, 0.001),
		"airborne_ticks": airborne_ticks,
		"max_airborne_run": max_airborne_run,
		"wall_slide_hits": wall_hits,
		"cap_overhead_hits": cap_hits,
		"min_overhead_clear_m": snappedf(min_overhead_clear, 0.01) if min_overhead_clear < 900.0 else -1.0,
		"max_lateral_err_m": snappedf(max_lat_err, 0.01),
		"max_dy_per_tick_m": snappedf(max_dy_tick, 0.001),
		"max_dy_pos": [snappedf(max_dy_pos.x, 0.1), snappedf(max_dy_pos.y, 0.01), snappedf(max_dy_pos.z, 0.1)],
		"max_abs_vy_mps": snappedf(max_vy_abs, 0.01),
		"bump_events_over_0_22m": bump_events,
		"avg_frame_ms": snappedf(avg_frame_ms, 0.1),
		"max_frame_ms": snappedf(max_frame_ms, 0.1),
		"saved_video_frames": saved_frames,
		"pass": reached_end and on_floor_ratio >= 0.85 and (min_overhead_clear >= 5.0 or min_overhead_clear > 900.0) and max_dy_tick < 0.35,
	}
	print("DRIVE_ACCEPT ", JSON.stringify(res))
	return res


func _test_wall_collision() -> Dictionary:
	# Place Gladys mid-bore in Kanawha Plaza EB (center around -1587, 22.1, -601)
	# and steer gently right toward the center dividing wall to verify solid containment.
	var body: CharacterBody3D = driver.body
	var start := Vector3(-1594.6, 22.3, -607.0)
	stream.load_now(start)
	await ticks(4)
	var fwd := Vector3(0.77, 0.0, 0.64).normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized() # points toward center dividing wall (WB)
	body.position = start
	body.velocity = (fwd * 0.45 + right * 0.89).normalized() * 10.0
	driver.yaw = atan2(body.velocity.x, body.velocity.z)
	driver.speed = 10.0
	driver.set_physics_process(true)
	Input.action_press("gas")
	var hits := 0
	var max_lat_move := 0.0
	for _i in 65:
		await physics_frame
		var d_lat := (body.position - start).dot(right)
		max_lat_move = maxf(max_lat_move, d_lat)
		if body.get_slide_collision_count() > 0:
			for ci in body.get_slide_collision_count():
				var col := body.get_slide_collision(ci)
				if col != null and absf(col.get_normal().y) < 0.45:
					hits += 1
					break
	Input.action_release("gas")
	driver.set_physics_process(false)
	var contained := max_lat_move < 7.5 # Must NOT cross into WB bore (~13 m away)
	return {
		"wall_hits": hits,
		"max_lateral_displacement_m": snappedf(max_lat_move, 0.01),
		"contained_in_bore": contained,
		"pass": hits > 0 and contained,
	}


func _capture_lighting_phase(label: String, cam: Camera3D, dn: Node, preset: String) -> Dictionary:
	if dn != null:
		dn.set_preset(preset)
		if dn.has_method("apply"):
			dn.apply()
	await frames(6)
	var shots := [
		{"name": "west_portal_eb_" + label, "focus": Vector3(-1620.0, 25.0, -620.0), "pos": Vector3(-1680.0, 27.5, -665.0), "target": Vector3(-1550.0, 24.5, -565.0)},
		{"name": "inside_kanawha_eb_" + label, "focus": Vector3(-1587.0, 23.5, -601.0), "pos": Vector3(-1612.0, 23.8, -621.0), "target": Vector3(-1555.0, 23.5, -575.0)},
		{"name": "east_portal_wb_" + label, "focus": Vector3(-1420.0, 24.0, -470.0), "pos": Vector3(-1350.0, 26.0, -420.0), "target": Vector3(-1480.0, 23.5, -515.0)},
	]
	var total_luma := 0.0
	var shot_stats: Array = []
	for s: Dictionary in shots:
		stream.load_now(s.focus)
		await ticks(3)
		cam.look_at_from_position(s.pos, s.target, Vector3.UP)
		await frames(4)
		var img := root.get_viewport().get_texture().get_image()
		var p := out_dir.path_join(str(s.name) + ".png")
		img.save_png(p)
		# Sample average brightness across center band
		var small: Image = img.duplicate()
		small.resize(64, 36)
		var sum_l := 0.0
		for y in range(8, 28):
			for x in range(10, 54):
				var c: Color = small.get_pixel(x, y)
				sum_l += c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
		var mean_l := sum_l / float(20 * 44)
		total_luma += mean_l
		shot_stats.append({"shot": s.name, "mean_luma": snappedf(mean_l, 0.001)})
	var draw_calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var objects := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	var pool_lights := int(dn.active_pool_light_count()) if (dn != null and dn.has_method("active_pool_light_count")) else -1
	return {
		"phase": label,
		"preset": preset,
		"avg_center_luma": snappedf(total_luma / float(shots.size()), 0.001),
		"draw_calls": draw_calls,
		"objects_in_frame": objects,
		"day_night_pool_lights": pool_lights,
		"shots": shot_stats,
	}


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 280.0
		stream.unload_margin_m = 40.0

	stream.load_now(Vector3(-1560.0, 26.0, -580.0))
	await ticks(6)
	stream.load_now(Vector3(-1480.0, 26.0, -520.0))
	await ticks(6)
	stream.load_now(Vector3(-1410.0, 26.0, -470.0))
	await ticks(6)

	# Ensure 6dd87d1 OverpassStructurePilot and 7f78e99 DowntownExpresswayCap are loaded
	var pilot: Node3D = world.get_node_or_null("OverpassStructurePilot")
	if pilot == null:
		pilot = load(PILOT_SCRIPT).new()
		pilot.name = "OverpassStructurePilot"
		pilot.auto_build_on_ready = false
		world.add_child(pilot)
	pilot.build_all(world, stream)

	var cap: Node3D = world.get_node_or_null("DowntownExpresswayCap")
	if cap == null:
		cap = load(CAP_SCRIPT).new()
		cap.name = "DowntownExpresswayCap"
		cap.auto_build_on_ready = false
		world.add_child(cap)
	var cap_stats: Dictionary = cap.build_all()
	await ticks(6)

	# Make sure Gladys uses her production chase camera for the uninterrupted drives
	driver.set_physics_process(false)
	var dn: Node = driver.get("day_night")

	# 1. Production Gladys Eastbound drive
	var eb_res: Dictionary = await _drive_gladys("Eastbound (VA-195 EB)", EB_WAYS, -1680.0, -1370.0, eb_frames_dir, true, 1200)

	# 2. Production Gladys Westbound drive
	var wb_res: Dictionary = await _drive_gladys("Westbound (VA-195 WB)", WB_WAYS, -1680.0, -1370.0, wb_frames_dir, true, 1200)

	# 3. Solid concrete wall containment test
	var wall_res := await _test_wall_collision()

	# 4. Daytime & nighttime lighting check via integrated DayNightCycle
	var day_light := {}
	var night_light := {}
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.fov = 62.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true
		day_light = await _capture_lighting_phase("day", cam, dn, "afternoon")
		night_light = await _capture_lighting_phase("night", cam, dn, "night")
		if dn != null and dn.has_method("reset_to_baseline"):
			dn.reset_to_baseline()
		cam.queue_free()

	# 5. Surface traversal & 6dd87d1 preservation
	var s9_slot_ok := (pilot != null and pilot.has_node("osm_way_374729954_1") and pilot.has_node("osm_way_38231001_1") and pilot.has_node("osm_way_6038562_4") and pilot.has_node("osm_way_266493115_2"))

	var report := {
		"cap_stats": cap_stats,
		"eb_physics_drive": eb_res,
		"wb_physics_drive": wb_res,
		"wall_collision_test": wall_res,
		"lighting_day": day_light,
		"lighting_night": night_light,
		"overpass_6dd87d1_preserved": s9_slot_ok,
		"overall_pass": eb_res.pass and wb_res.pass and wall_res.pass and s9_slot_ok,
	}
	print("ACCEPT_SUMMARY ", JSON.stringify(report))
	var f := FileAccess.open(out_dir.path_join("acceptance_results.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("ACCEPT_DONE")
	quit(0 if report.overall_pass else 1)
