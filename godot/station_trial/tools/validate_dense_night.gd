extends SceneTree
## Validates nighttime lighting in dense, genuinely lit areas of The Pilot:
## 1. Broad Street (MM_lamp_globe corridor)
## 2. Pulse Station (MM_pulse_pylon_top + nearby Broad St lamps)
## 3. I-95 Shockoe Viaduct (MM_light_head cobra-head corridor)
## Captures matched daytime/nighttime PNGs, benchmarks p50/p95/p99 frame times,
## and records a continuous nighttime drive with live smooth hysteresis & fades.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const DEFAULT_OUT := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Day-night-cycle/reports/dense_night_review"

var world: Node3D
var driver: Node
var day_night: Node


func _init() -> void:
	call_deferred("_run")


func _ticks(n: int) -> void:
	for _i in range(n):
		await physics_frame


func _frames(n: int) -> void:
	for _i in range(n):
		await RenderingServer.frame_post_draw


func _percentile(sorted_vals: Array[float], p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := clampi(int(round((sorted_vals.size() - 1) * p)), 0, sorted_vals.size() - 1)
	return sorted_vals[idx]


func _collect_lamp_points(cell_substr: String, filter_kind: String) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for key in day_night._cell_lamps.keys():
		if not str(key).to_lower().contains(cell_substr.to_lower()):
			continue
		for rec: Dictionary in day_night._cell_lamps[key]:
			var n: Variant = rec.get("node")
			var nm := str(n.name).to_lower() if (n != null and is_instance_valid(n)) else ""
			if not filter_kind.is_empty() and not nm.contains(filter_kind.to_lower()):
				continue
			pts.append(rec.pos as Vector3)
	return pts


func _pick_densest_point(pts: Array[Vector3], radius: float) -> Dictionary:
	var best_idx := 0
	var best_count := -1
	var rsq := radius * radius
	# Sample up to 60 evenly spaced candidates for speed.
	var step := maxi(1, int(pts.size() / 60))
	for i in range(0, pts.size(), step):
		var p := pts[i]
		var cnt := 0
		for q in pts:
			if p.distance_squared_to(q) <= rsq:
				cnt += 1
		if cnt > best_count:
			best_count = cnt
			best_idx = i
	var anchor := pts[best_idx]
	# Compute corridor tangent from nearest neighbor > 12 m away.
	var best_dir := Vector3(0.0, 0.0, -1.0)
	var best_d := INF
	for q in pts:
		var d := anchor.distance_to(q)
		if d > 12.0 and d < best_d:
			best_d = d
			best_dir = Vector3(q.x - anchor.x, 0.0, q.z - anchor.z).normalized()
	return {"pos": anchor, "dir": best_dir, "nearby_count": best_count}


func _benchmark_view(frames_count: int) -> Dictionary:
	var samples: Array[float] = []
	var draw_sum := 0.0
	var prim_sum := 0.0
	var active_min := 999
	var active_max := 0
	await _frames(4)
	var prev_us := Time.get_ticks_usec()
	for _i in range(frames_count):
		await RenderingServer.frame_post_draw
		var now_us := Time.get_ticks_usec()
		samples.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
		draw_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prim_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var act: int = day_night.active_pool_light_count()
		active_min = mini(active_min, act)
		active_max = maxi(active_max, act)
	samples.sort()
	return {
		"frames": frames_count,
		"p50_ms": snappedf(_percentile(samples, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(samples, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(samples, 0.99), 0.01),
		"draw_calls_avg": int(round(draw_sum / float(frames_count))),
		"primitives_avg": int(round(prim_sum / float(frames_count))),
		"active_pool_min": active_min if active_min < 999 else 0,
		"active_pool_max": active_max,
	}


func _place_view(cam: Camera3D, anchor: Vector3, fwd: Vector3, lamp_height: float) -> void:
	# Place Gladys slightly ahead of the camera along the road surface under the lamp corridor.
	var road_y := anchor.y - lamp_height
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var car_pos := Vector3(anchor.x, road_y + 0.35, anchor.z) + fwd * 8.0 + right * 2.2
	driver.body.global_position = car_pos
	driver.body.global_basis = Basis.looking_at(-fwd, Vector3.UP)
	cam.global_position = Vector3(anchor.x, road_y + 4.4, anchor.z) - fwd * 12.0 + right * 1.4
	cam.look_at(Vector3(anchor.x, road_y + 2.6, anchor.z) + fwd * 42.0, Vector3.UP)


func _run() -> void:
	var out_dir := OS.get_environment("RVA_DN_OUT_DIR")
	if out_dir.is_empty():
		out_dir = DEFAULT_OUT
	DirAccess.make_dir_recursive_absolute(out_dir)
	var drive_dir := out_dir.path_join("drive_frames")
	DirAccess.make_dir_recursive_absolute(drive_dir)

	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	await _ticks(12)
	for _w in range(180):
		if driver.initialized and driver.day_night != null:
			break
		await RenderingServer.frame_post_draw
	if not driver.initialized or driver.day_night == null:
		push_error("Failed to initialize FreeDrive or DayNightCycle")
		quit(1)
		return
	day_night = driver.day_night

	driver.set_physics_process(false)
	driver.set_process(false)
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.hide()

	var broad_lamps := _collect_lamp_points("BroadStUS250Bridge", "lamp_globe")
	var pulse_lamps := _collect_lamp_points("BroadStUS250Bridge", "pulse_pylon")
	var i95_lamps := _collect_lamp_points("I95ShockoeViaduct", "light_head")
	print("LAMP_GROUPS broad=%d pulse=%d i95=%d" % [broad_lamps.size(), pulse_lamps.size(), i95_lamps.size()])

	var broad_pick := _pick_densest_point(broad_lamps, 140.0)
	var pulse_pick := _pick_densest_point(pulse_lamps, 140.0)
	var i95_pick := _pick_densest_point(i95_lamps, 140.0)
	# Use Broad St corridor tangent near Pulse station for clean road framing.
	var pulse_anchor: Vector3 = pulse_pick.pos
	var pulse_fwd: Vector3 = broad_pick.dir

	var views := [
		{"id": "broad_street", "label": "Broad St", "pos": broad_pick.pos, "dir": broad_pick.dir, "height": 5.6, "nearby": broad_pick.nearby_count},
		{"id": "pulse_station", "label": "Pulse Station", "pos": pulse_anchor, "dir": pulse_fwd, "height": 1.32, "nearby": pulse_pick.nearby_count},
		{"id": "i95_viaduct", "label": "I-95 Viaduct", "pos": i95_pick.pos, "dir": i95_pick.dir, "height": 9.6, "nearby": i95_pick.nearby_count},
	]

	var cam := driver.camera as Camera3D
	var report := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"max_pool_budget": day_night.MAX_ACTIVE_LAMP_LIGHTS,
		"pool_radius_m": day_night.LAMP_POOL_RADIUS_M,
		"hysteresis_m": day_night.LAMP_HYSTERESIS_M,
		"fade_sec": day_night.LAMP_FADE_SEC,
		"tracked_lamps_total": day_night.tracked_lamp_count(),
		"locations": {},
	}

	# 1. Capture matched Daytime Baseline vs Nighttime views + benchmark each location.
	for v: Dictionary in views:
		var id: String = v.id
		_place_view(cam, v.pos, v.dir, v.height)

		# Daytime baseline (exact default).
		day_night.reset_to_baseline()
		await _frames(3)
		var day_bench := await _benchmark_view(30)
		var day_path := out_dir.path_join(id + "_day.png")
		root.get_texture().get_image().save_png(day_path)

		# Nighttime (22:30, full pool snap for steady-state max-load benchmark).
		day_night.set_preset("night")
		day_night._update_lamp_pool(true, true)
		await _frames(3)
		var night_bench := await _benchmark_view(30)
		var night_path := out_dir.path_join(id + "_night.png")
		root.get_texture().get_image().save_png(night_path)

		report.locations[id] = {
			"label": v.label,
			"nearby_same_kind": v.nearby,
			"day_benchmark": day_bench,
			"night_benchmark": night_bench,
			"day_png": day_path,
			"night_png": night_path,
		}
		print("VIEW %-14s nearby=%3d | DAY p50=%.2f p95=%.2f p99=%.2f draws=%d | NIGHT p50=%.2f p95=%.2f p99=%.2f draws=%d active=%d-%d" % [
			id, v.nearby,
			day_bench.p50_ms, day_bench.p95_ms, day_bench.p99_ms, day_bench.draw_calls_avg,
			night_bench.p50_ms, night_bench.p95_ms, night_bench.p99_ms, night_bench.draw_calls_avg,
			night_bench.active_pool_min, night_bench.active_pool_max,
		])

	# 2. Record continuous nighttime drive (144 frames = 6.0 s @ 24 fps) across all 3 corridors
	#    using LIVE hysteresis + smooth fades (no instant snapping after frame 0).
	day_night.set_preset("night")
	var total_drive_frames := 144
	var seg_frames := 48 # 48 frames per corridor (2.0 s each)
	var active_samples: Array[int] = []
	for f in range(total_drive_frames):
		var seg := mini(2, int(f / seg_frames))
		var u := float(f % seg_frames) / float(maxi(1, seg_frames - 1))
		var v: Dictionary = views[seg]
		var travel_m := lerpf(-42.0, 96.0, u)
		var pos_now: Vector3 = (v.pos as Vector3) + (v.dir as Vector3) * travel_m
		_place_view(cam, pos_now, v.dir, v.height)
		if f % seg_frames == 0:
			day_night._update_lamp_pool(true, true)
		else:
			day_night._update_lamp_pool(false, false)
			day_night._tick_lamp_fades(1.0 / 24.0)
		await _frames(2)
		active_samples.append(day_night.active_pool_light_count())
		var img := root.get_texture().get_image()
		img.save_png(drive_dir.path_join("frame_%03d.png" % f))

	var active_min := 999
	var active_max := 0
	var active_sum := 0.0
	for a in active_samples:
		active_min = mini(active_min, a)
		active_max = maxi(active_max, a)
		active_sum += float(a)
	report["drive_recording"] = {
		"frames": total_drive_frames,
		"fps": 24,
		"active_pool_min": active_min if active_min < 999 else 0,
		"active_pool_max": active_max,
		"active_pool_avg": snappedf(active_sum / float(active_samples.size()), 0.1),
		"frames_dir": drive_dir,
	}

	# Restore baseline before saving report and quitting.
	day_night.reset_to_baseline()
	var rf := FileAccess.open(out_dir.path_join("dense_benchmark_report.json"), FileAccess.WRITE)
	if rf != null:
		rf.store_string(JSON.stringify(report, "\t"))
		rf.close()

	print("DENSE_VALIDATION_DONE out_dir=%s drive_active=%d..%d avg=%.1f" % [
		out_dir, report.drive_recording.active_pool_min, report.drive_recording.active_pool_max, report.drive_recording.active_pool_avg
	])
	quit(0)
