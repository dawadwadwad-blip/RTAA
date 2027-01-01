extends SceneTree
## Focused micro-profiler for ambient_traffic.gd hot paths on High density (1.00).
## Benchmarks any given traffic script path (default: res://ambient_traffic.gd)
## so we can run matched alternating A/B/A/B comparisons on the same seed.

const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const DT := 1.0 / 30.0
const SEED := 68092
const WARMUP_TICKS := 150
const BENCH_TICKS := 3000 # 100 s simulated @ 30 Hz

class MockDriver extends Node:
	var body: Node3D
	var walker: Node3D = null
	var on_foot := false
	var ambient: Node = null

	func road_height(p: Vector3) -> float:
		if p.x > -240.0:
			return 26.0
		if p.x > -900.0:
			return lerpf(26.0, 7.0, clampf((-240.0 - p.x) / 660.0, 0.0, 1.0))
		return lerpf(7.0, 21.0, clampf((-900.0 - p.x) / 700.0, 0.0, 1.0))

class CountingPedestrians extends Node:
	var crossing: Array[Vector3] = []
	var call_count := 0
	func crossing_positions() -> Array[Vector3]:
		call_count += 1
		return crossing

func _percentile(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(round((p / 100.0) * float(sorted.size() - 1))), 0, sorted.size() - 1)]

func _build_tour(cfg: Dictionary) -> Array[Vector2]:
	var order := ["nb_n21", "ch_grace_wb", "ch_sb_broad_wb", "sb_main_wb", "dt_broad_wb", "dt_broad_eb", "sb_main_eb", "ch_sb_broad_eb", "sb_n21"]
	var by_id := {}
	for r in cfg.get("routes", []):
		by_id[String(r.get("id", ""))] = r
	var pts: Array[Vector2] = []
	for rid in order:
		if not by_id.has(rid):
			continue
		for wp in by_id[rid].get("waypoints_xz", []):
			if wp is Array and wp.size() >= 2:
				var p := Vector2(float(wp[0]), float(wp[1]))
				if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 2.0:
					pts.append(p)
	return pts

func _sample(pts: Array[Vector2], dist: float) -> Dictionary:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var s := fposmod(dist, maxf(1.0, total))
	var acc := 0.0
	for i in range(pts.size() - 1):
		var seg := pts[i].distance_to(pts[i + 1])
		if s <= acc + seg or i == pts.size() - 2:
			var t := clampf((s - acc) / maxf(0.001, seg), 0.0, 1.0)
			return {"pos": pts[i].lerp(pts[i + 1], t), "dir": (pts[i + 1] - pts[i]).normalized()}
		acc += seg
	return {"pos": pts[0], "dir": Vector2.RIGHT}

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var script_path := OS.get_environment("RVA_PROFILE_SCRIPT")
	if script_path.is_empty():
		script_path = "res://ambient_traffic.gd"
	var label := OS.get_environment("RVA_PROFILE_LABEL")
	if label.is_empty():
		label = script_path.get_file().get_basename()

	seed(SEED)
	var root3d := Node3D.new()
	root.add_child(root3d)
	var driver := MockDriver.new()
	root3d.add_child(driver)
	var car := Node3D.new()
	root3d.add_child(car)
	driver.body = car
	var peds := CountingPedestrians.new()
	root3d.add_child(peds)
	driver.ambient = peds
	var cam := Camera3D.new()
	cam.fov = 68.0
	cam.far = 600.0
	root3d.add_child(cam)
	cam.current = true

	var t_script: Script = load(script_path)
	var traffic: Node = t_script.new()
	traffic.config_path = CONFIG_PATH
	traffic.traffic_density = 1.0
	root3d.add_child(traffic)
	await process_frame

	var tour := _build_tour(traffic.config)
	var dist := 0.0

	# Warmup
	for f in range(WARMUP_TICKS):
		dist += 18.0 * DT
		var pose := _sample(tour, dist)
		var p2: Vector2 = pose.pos
		var d2: Vector2 = pose.dir
		var py := driver.road_height(Vector3(p2.x, 25.0, p2.y))
		car.global_position = Vector3(p2.x, py + 0.9, p2.y)
		var fwd3 := Vector3(d2.x, 0.0, d2.y)
		car.look_at(car.global_position + fwd3, Vector3.UP)
		cam.look_at_from_position(car.global_position - fwd3 * 9.0 + Vector3.UP * 3.8, car.global_position + fwd3 * 22.0 + Vector3.UP * 1.2)
		peds.crossing.clear()
		if (f % 120) < 60:
			peds.crossing.append(Vector3(-140.33, 25.63, -181.37))
		traffic.update_traffic(DT, driver, car.global_position)

	# Reset counters for measurement window
	peds.call_count = 0
	var tick_ms := PackedFloat64Array()
	var prune_us_total := 0
	var active_cross_us_total := 0
	var inter_occ_us_total := 0
	var total_us := 0
	var box_ovl := 0
	var ped_ovl := 0
	var max_vis := 0
	var legit_wait_frames := 0
	var genuine_gridlock_frames := 0
	var stall_timers := {}
	var has_prune: bool = traffic.has_method(&"_prune_reservations")
	var has_cross: bool = traffic.has_method(&"_active_crossing_clearance")

	for f in range(BENCH_TICKS):
		var spd := 2.0 if fposmod(float(f) * DT, 85.0) > 72.0 else 18.0
		dist += spd * DT
		var pose := _sample(tour, dist)
		var p2: Vector2 = pose.pos
		var d2: Vector2 = pose.dir
		var py := driver.road_height(Vector3(p2.x, 25.0, p2.y))
		car.global_position = Vector3(p2.x, py + 0.9, p2.y)
		var fwd3 := Vector3(d2.x, 0.0, d2.y)
		car.look_at(car.global_position + fwd3, Vector3.UP)
		cam.look_at_from_position(car.global_position - fwd3 * 9.0 + Vector3.UP * 3.8, car.global_position + fwd3 * 22.0 + Vector3.UP * 1.2)
		# Alternate active crossing pedestrians on Church Hill crosswalk
		peds.crossing.clear()
		if (f % 150) < 90:
			peds.crossing.append(Vector3(-140.33, 25.63, -181.37))
			peds.crossing.append(Vector3(-166.0, 25.5, -155.0))

		var t0 := Time.get_ticks_usec()
		traffic.update_traffic(DT, driver, car.global_position)
		var dt_us := Time.get_ticks_usec() - t0
		total_us += dt_us
		tick_ms.append(float(dt_us) / 1000.0)

		var st: Dictionary = traffic.perf_stats()
		max_vis = maxi(max_vis, int(st.tier_near) + int(st.tier_mid))

		# Sample invariant checks
		var moving_boxes := []
		for v: Dictionary in traffic.vehicles:
			var n: Node3D = v.node
			var slot: int = int(v.slot)
			if not n.visible:
				stall_timers[slot] = 0.0
				continue
			var vp := n.global_position
			for cp: Vector3 in peds.crossing:
				if absf(vp.y - cp.y) < 2.2 and Vector2(vp.x - cp.x, vp.z - cp.z).length() < 2.6:
					ped_ovl += 1
			if float(v.speed) > 0.5 and int(v.lod) == int(traffic.LOD_NEAR):
				for sd: Dictionary in v.stops:
					var sc: Vector3 = sd.center
					var sr: float = float(sd.clearance_radius)
					if Vector2(vp.x - sc.x, vp.z - sc.z).length() <= sr * 0.72:
						moving_boxes.append({"slot": slot, "route": String(v.route_id), "box": String(sd.id), "pos": vp})
			if float(v.speed) < 0.1 and not bool(v.completed) and float(v.wait_secs) <= 0.01:
				var t_st := float(stall_timers.get(slot, 0.0)) + DT
				stall_timers[slot] = t_st
				if t_st >= 12.0:
					# Distinguish legitimate waiting vs genuine gridlock
					var ped_near := false
					for cp: Vector3 in peds.crossing:
						if Vector2(vp.x - cp.x, vp.z - cp.z).length() < 12.0:
							ped_near = true
					var player_near := Vector2(vp.x - car.global_position.x, vp.z - car.global_position.z).length() < 14.0
					if ped_near or player_near:
						legit_wait_frames += 1
					else:
						genuine_gridlock_frames += 1
					stall_timers[slot] = 0.0
			else:
				stall_timers[slot] = 0.0

		for i in range(moving_boxes.size()):
			for j in range(i + 1, moving_boxes.size()):
				var a: Dictionary = moving_boxes[i]
				var b: Dictionary = moving_boxes[j]
				if a.box == b.box and a.route != b.route:
					if (a.pos as Vector3).distance_to(b.pos as Vector3) < 4.8:
						box_ovl += 1

	# Micro-benchmark isolated hot functions if present (5000 iterations)
	if has_prune:
		var t1 := Time.get_ticks_usec()
		for _i in range(5000):
			traffic._prune_reservations()
		prune_us_total = Time.get_ticks_usec() - t1
	if has_cross:
		peds.crossing.clear()
		peds.crossing.append(Vector3(-140.33, 25.63, -181.37))
		peds.crossing.append(Vector3(-166.0, 25.5, -155.0))
		var t2 := Time.get_ticks_usec()
		for _i in range(5000):
			traffic._active_crossing_clearance(driver, Vector3(-140.0, 25.6, -170.0), Vector3.FORWARD, 8.5)
		active_cross_us_total = Time.get_ticks_usec() - t2
	var t3 := Time.get_ticks_usec()
	for _i in range(5000):
		traffic._intersection_occupied(driver, Vector3(-140.33, 25.63, -181.37), 12.0, 0)
	inter_occ_us_total = Time.get_ticks_usec() - t3

	tick_ms.sort()
	var out := {
		"label": label,
		"ticks": BENCH_TICKS,
		"total_ms": snappedf(float(total_us) / 1000.0, 0.1),
		"p50_ms": snappedf(_percentile(tick_ms, 50.0), 0.001),
		"p95_ms": snappedf(_percentile(tick_ms, 95.0), 0.001),
		"p99_ms": snappedf(_percentile(tick_ms, 99.0), 0.001),
		"max_ms": snappedf(tick_ms[tick_ms.size() - 1], 0.001),
		"crossing_pos_calls": peds.call_count,
		"prune_5k_ms": snappedf(float(prune_us_total) / 1000.0, 0.01),
		"active_cross_5k_ms": snappedf(float(active_cross_us_total) / 1000.0, 0.01),
		"inter_occ_5k_ms": snappedf(float(inter_occ_us_total) / 1000.0, 0.01),
		"max_vis": max_vis,
		"box_ovl": box_ovl,
		"ped_ovl": ped_ovl,
		"legit_wait": legit_wait_frames,
		"genuine_gridlock": genuine_gridlock_frames,
	}
	print("PROFILE_RESULT " + JSON.stringify(out))
	quit(0)
