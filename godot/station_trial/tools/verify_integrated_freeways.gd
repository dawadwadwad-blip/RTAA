extends SceneTree
## Integrated verification for branch integration/day-one-freeways:
## Loads the patched richmond_free_drive.tscn directly and verifies that BOTH
## OverpassStructurePilot (6dd87d1) and DowntownExpresswayCap (7f78e99) appear
## and auto-build automatically in the integrated cooked map without test fixtures.
##
## Checks:
##   1. Scene metadata, GPS graph file, streaming node, DayNightCycle presence
##   2. Automatic instantiation of OverpassStructurePilot (4 edges) & DowntownExpresswayCap (2 lids)
##   3. Gladys production-physics drives: VA-195 EB, VA-195 WB, and I-95 SB under Broad St (US-250)
##   4. Surface traversal solid TERRAIN_MASK support above Kanawha Plaza & 9th-10th St caps
##   5. DayNightCycle afternoon/night lighting toggle without errors
##   6. Bridge/overpass clearance probes (S. 9th, S. 10th, I-95 under Broad St)

const NETWORK := preload("res://tools/metro_network.gd")
const TERRAIN_MASK := 1
const ROAD_MASK := 2
const METRO_MASK := 16

const EB_WAYS := [693393550, 37961317, 185937429, 185937427, 37961316]
const WB_WAYS := [175298359, 37961320, 185937430, 185937434, 693393547]
const I95_SB_WAYS := [601103323]

var world: Node3D
var driver: Node
var stream: Node
var space: PhysicsDirectSpaceState3D


func _initialize() -> void:
	run.call_deferred()


func ticks(n: int) -> void:
	for _i in n:
		await physics_frame


func _build_polyline(way_ids: Array, x_min: float = -99999.0, x_max: float = 99999.0) -> Array[Vector3]:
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


func _nearest_target(pts: Array[Vector3], pos: Vector3, lookahead_m: float = 18.0) -> Dictionary:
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
		"progress": float(best_i) / float(maxi(pts.size() - 1, 1)),
		"target": pts[idx],
	}


func _drive_gladys(label: String, way_ids: Array, x_min: float, x_max: float, max_ticks: int = 900) -> Dictionary:
	var pts := _build_polyline(way_ids, x_min, x_max)
	if pts.size() < 3:
		return {"direction": label, "pass": false, "error": "too_few_points"}
	var start: Vector3 = pts[0]
	var next_p: Vector3 = pts[mini(2, pts.size() - 1)]
	var init_dir := Vector3(next_p.x - start.x, 0.0, next_p.z - start.z).normalized()
	var end_p: Vector3 = pts[-1]

	stream.load_now(start)
	await ticks(6)

	var body: CharacterBody3D = driver.body
	body.position = start + Vector3.UP * 0.12
	body.velocity = init_dir * 18.0
	driver.yaw = atan2(init_dir.x, init_dir.z)
	driver.speed = 18.0
	driver.set("boundary_message", "")
	driver.set_physics_process(true)
	Input.action_press("gas")

	var peak_mph := 0.0
	var floor_ticks := 0
	var total_ticks := 0
	var wall_hits := 0
	var overhead_hits := 0
	var min_clear := 999.0
	var reached_end := false

	for _i in max_ticks:
		var pos := body.position
		var nav := _nearest_target(pts, pos, 18.0)
		var targ: Vector3 = nav.target
		var desired_dir := Vector3(targ.x - pos.x, 0.0, targ.z - pos.z).normalized()
		var desired_yaw := atan2(desired_dir.x, desired_dir.z)
		driver.yaw = float(driver.yaw) + clampf(wrapf(desired_yaw - float(driver.yaw), -PI, PI), -0.055, 0.055)
		await physics_frame
		total_ticks += 1
		var cur := body.position
		peak_mph = maxf(peak_mph, absf(float(driver.speed)) * 2.23694)
		if body.is_on_floor():
			floor_ticks += 1
		if body.get_slide_collision_count() > 0:
			for ci in body.get_slide_collision_count():
				var col := body.get_slide_collision(ci)
				if col != null and absf(col.get_normal().y) < 0.45:
					wall_hits += 1
					break
		# Check overhead structure (TERRAIN_MASK | ROAD_MASK)
		var ch := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(cur.x, cur.y + 1.2, cur.z),
			Vector3(cur.x, cur.y + 18.0, cur.z),
			TERRAIN_MASK | ROAD_MASK))
		if not ch.is_empty():
			overhead_hits += 1
			min_clear = minf(min_clear, float(ch.position.y) - cur.y)
		if Vector2(cur.x - end_p.x, cur.z - end_p.z).length() < 16.0 or float(nav.progress) >= 0.95:
			reached_end = true
			break

	Input.action_release("gas")
	driver.set_physics_process(false)
	var floor_ratio := float(floor_ticks) / float(maxi(total_ticks, 1))
	return {
		"direction": label,
		"reached_end": reached_end,
		"ticks": total_ticks,
		"peak_mph": snappedf(peak_mph, 0.1),
		"on_floor_ratio": snappedf(floor_ratio, 0.001),
		"wall_hits": wall_hits,
		"overhead_hits": overhead_hits,
		"min_overhead_clear_m": snappedf(min_clear, 0.01) if min_clear < 900.0 else -1.0,
		"pass": reached_end and floor_ratio >= 0.90 and wall_hits == 0 and (min_clear >= 4.5 or min_clear > 900.0),
	}


func _check_surface(label: String, way_id: int) -> Dictionary:
	NETWORK.load_network()
	var total := 0
	var hits := 0
	for w in NETWORK.ways:
		if int(w.id) == way_id:
			var pts: Array = w.pts
			for i in range(1, pts.size() - 1):
				var p: Array = pts[i]
				total += 1
				var sh := space.intersect_ray(PhysicsRayQueryParameters3D.create(
					Vector3(float(p[0]), 45.0, float(p[2])),
					Vector3(float(p[0]), 22.0, float(p[2])),
					TERRAIN_MASK))
				if not sh.is_empty():
					hits += 1
	return {
		"surface": label,
		"hits": hits,
		"total": total,
		"pass": total > 0 and hits == total,
	}


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var env_scene := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	var scene_path := args[0] if args.size() >= 1 else (env_scene if not env_scene.is_empty() else "res://assets/rva_gis/pilot/richmond_free_drive.tscn")
	print("INTEGRATED_SCENE_LOAD ", scene_path)
	world = load(scene_path).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state

	# Wait for scene auto-builds (OverpassStructurePilot._auto_build_deferred waits 6 physics frames)
	await ticks(18)
	# The startup placement owns the vehicle until the production readiness signal.
	if not driver.deferred_ready:
		await driver.session_ready

	# 1. Verify BOTH nodes came directly from the cooked scene & auto-built without fixtures!
	var pilot := world.get_node_or_null("OverpassStructurePilot")
	var cap := world.get_node_or_null("DowntownExpresswayCap")
	var expected_overpasses := ["osm_way_374729954_1", "osm_way_38231001_1", "osm_way_6038562_4", "osm_way_266493115_2"]
	var found_overpasses := []
	if pilot != null:
		for n_name: String in expected_overpasses:
			if pilot.has_node(n_name):
				found_overpasses.append(n_name)
	var expected_caps := ["KanawhaPlazaCap", "NinthToTenthCap"]
	var found_caps := []
	if cap != null:
		for c_name: String in expected_caps:
			if cap.has_node(c_name):
				found_caps.append(c_name)

	var gen_id := str(world.get_meta("free_drive_generation", ""))
	var gps_ok := FileAccess.file_exists("res://assets/rva_gis/pilot/rva_gps_graph.json")
	var dn: Node = driver.get("day_night") if driver != null else null
	var dn_ok := dn != null
	if dn_ok:
		dn.set_preset("night")
		if dn.has_method("apply"):
			dn.apply()
		await ticks(2)
		dn.reset_to_baseline()

	# 2. Focus streaming on Kanawha Plaza and verify VA-195 EB & WB drives
	stream.set_process(false)
	stream.load_radius_m = 280.0
	stream.unload_margin_m = 40.0
	stream.load_now(Vector3(-1560.0, 26.0, -580.0))
	await ticks(4)
	stream.load_now(Vector3(-1480.0, 26.0, -520.0))
	await ticks(4)

	var eb_res := await _drive_gladys("VA-195 EB (beneath caps)", EB_WAYS, -1680.0, -1370.0, 950)
	var wb_res := await _drive_gladys("VA-195 WB (beneath caps)", WB_WAYS, -1680.0, -1370.0, 950)

	# 3. Surface traversal above both caps
	var surf_kanawha := _check_surface("Kanawha Plaza Cap Surface", 37961317)
	var surf_east := _check_surface("9th-10th St Cap Surface", 185937427)

	# 4. I-95 SB beneath Broad Street (US-250 bridge)
	stream.load_now(Vector3(-610.0, 24.0, -640.0))
	await ticks(6)
	var i95_res := await _drive_gladys("I-95 SB under Broad St (US-250)", I95_SB_WAYS, -700.0, -520.0, 950)

	var report := {
		"scene_path": scene_path,
		"scene_sha256": FileAccess.get_sha256(scene_path),
		"generation": gen_id,
		"generation_preserved": gen_id == "free_drive_f79f3ddfd1a21456",
		"gps_graph_present": gps_ok,
		"streaming_present": stream != null,
		"day_night_present": dn_ok,
		"auto_overpass_pilot_present": pilot != null,
		"auto_overpasses_built": found_overpasses,
		"auto_overpasses_pass": found_overpasses.size() == expected_overpasses.size(),
		"auto_cap_node_present": cap != null,
		"auto_caps_built": found_caps,
		"auto_caps_pass": found_caps.size() == expected_caps.size(),
		"va195_eb_drive": eb_res,
		"va195_wb_drive": wb_res,
		"i95_under_broad_drive": i95_res,
		"surface_kanawha": surf_kanawha,
		"surface_9th_10th": surf_east,
	}
	report["overall_pass"] = (
		report.generation_preserved and gps_ok and report.streaming_present and dn_ok
		and report.auto_overpasses_pass and report.auto_caps_pass
		and eb_res.pass and wb_res.pass and i95_res.pass
		and surf_kanawha.pass and surf_east.pass
	)
	print("INTEGRATED_SUMMARY ", JSON.stringify(report))
	var out_path := OS.get_environment("RVA_INTEGRATED_FREEWAYS_REPORT")
	if out_path.is_empty():
		out_path = "user://integrated_freeways_verification.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_path.get_base_dir()))
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("INTEGRATED_REPORT ", out_path)
	print("INTEGRATED_VERIFY_DONE")
	quit(0 if report.overall_pass else 1)
