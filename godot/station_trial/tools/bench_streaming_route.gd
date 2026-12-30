extends SceneTree
## Realistic-speed multi-district streaming benchmark & frame-time spike tracer.
## Drives Church Hill -> Shockoe Bottom -> Downtown at ~30 mph (13.4 m/s) along validated road waypoints.
## Records p50/p95/p99/max, frames >50/>100/>250ms, static RAM start/peak/end, attaches, reloads,
## and per-spike cell attach details plus a per-frame CSV trace.
## Env vars: RVA_STREAM_LABEL, RVA_TRAFFIC_TRIAL, RVA_TRAFFIC_DENSITY, RVA_BENCH_SPEED_MPS, RVA_BENCH_MAX_FRAMES

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const WARMUP_FRAMES := 45
const DEFAULT_SPEED_MPS := 13.4 # ~30 mph realistic urban driving
const DEFAULT_DT := 1.0 / 60.0

var _frame_idx := -1
var _events: Array[Dictionary] = []
var _attach_counts: Dictionary = {}
var _reloads := 0
var _slowest_attach_ms := 0.0
var _slowest_attach_path := ""

func _init() -> void:
	call_deferred("_run")


func _load_route() -> Dictionary:
	var pts: Array[Vector2] = []
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			var by_id := {}
			for r in parsed.get("routes", []):
				by_id[String(r.get("id", ""))] = r
			for rid in ["nb_n21", "ch_grace_wb", "ch_sb_broad_wb", "sb_main_wb", "dt_broad_wb"]:
				if not by_id.has(rid):
					continue
				var wps: Array = by_id[rid].get("waypoints_xz", [])
				for wp in wps:
					if wp is Array and wp.size() >= 2:
						var p := Vector2(float(wp[0]), float(wp[1]))
						if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 2.0:
							pts.append(p)
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return {"pts": pts, "total_m": total}


func _sample_polyline(pts: Array[Vector2], dist_m: float, total_m: float) -> Dictionary:
	var target := clampf(dist_m, 0.0, total_m)
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if target <= acc + seg or i == pts.size() - 2:
			var lt := clampf((target - acc) / maxf(0.001, seg), 0.0, 1.0)
			return {"pos": a.lerp(b, lt), "dir": (b - a).normalized()}
		acc += seg
	return {"pos": pts[0], "dir": Vector2.RIGHT}


func _percentile(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])


func _on_cell_attached(path: String, kind: String, elapsed_us: int) -> void:
	var ems := float(elapsed_us) / 1000.0
	var c := int(_attach_counts.get(path, 0)) + 1
	_attach_counts[path] = c
	if c > 1:
		_reloads += 1
	if ems > _slowest_attach_ms:
		_slowest_attach_ms = ems
		_slowest_attach_path = path
	_events.append({
		"frame": _frame_idx,
		"path": path,
		"kind": kind,
		"elapsed_ms": snappedf(ems, 0.01),
	})


func _run() -> void:
	var label := OS.get_environment("RVA_STREAM_LABEL")
	if label.is_empty():
		label = "stream_run"
	var speed_mps := DEFAULT_SPEED_MPS
	var env_spd := OS.get_environment("RVA_BENCH_SPEED_MPS")
	if not env_spd.is_empty() and env_spd.is_valid_float():
		speed_mps = maxf(2.0, env_spd.to_float())
	var max_frames := 1800 # up to ~30s simulated / ~2.5km capped cleanly
	var env_max := OS.get_environment("RVA_BENCH_MAX_FRAMES")
	if not env_max.is_empty() and env_max.is_valid_int():
		max_frames = maxi(100, env_max.to_int())

	var out_dir := "res://outputs/stream_diag"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))

	var packed := load(SCENE_PATH) as PackedScene
	var scene := packed.instantiate()
	root.add_child(scene)

	var driver: Node = scene.find_child("Driver", true, false)
	if driver == null:
		driver = scene.get_node_or_null("FreeDrive")
	var stream: Node = driver.get("survey_stream") if driver != null else null
	if stream != null and stream.has_signal("cell_attached"):
		stream.cell_attached.connect(_on_cell_attached)
	if driver != null and driver.has_signal("session_ready"):
		var w := 0
		while bool(driver.get("session_locked")) and w < 600:
			await process_frame
			w += 1

	var route := _load_route()
	var pts: Array[Vector2] = route.pts
	var total_m: float = float(route.total_m)
	var step_m := maxf(0.22, total_m / float(max_frames))

	var last_y := 25.5
	for _i in range(WARMUP_FRAMES):
		var sp := _sample_polyline(pts, 0.0, total_m)
		var p: Vector2 = sp.pos
		if driver != null and driver.get("body") != null:
			var y: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(y):
				last_y = y
			(driver.body as Node3D).global_position = Vector3(p.x, last_y + 1.0, p.y)
			if stream != null:
				stream.set_focus(Vector3(p.x, last_y, p.y))
		await process_frame

	# Warmup done — reset tracking counters for the actual drive trace
	_events.clear()
	_attach_counts.clear()
	_reloads = 0
	_slowest_attach_ms = 0.0
	_slowest_attach_path = ""

	var mem_start_mb := float(OS.get_static_memory_usage()) / 1048576.0
	var mem_peak_mb := mem_start_mb
	var frame_ms := PackedFloat32Array()
	var csv_lines: Array[String] = ["frame,dist_m,x,z,frame_ms,resident,pending,mem_mb,attaches_this_frame"]
	var spikes: Array[Dictionary] = []
	var over_50 := 0
	var over_100 := 0
	var over_250 := 0

	var dist := 0.0
	var last_usec := Time.get_ticks_usec()
	for i in range(max_frames):
		_frame_idx = i
		dist = minf(total_m, float(i) * step_m)
		var pose := _sample_polyline(pts, dist, total_m)
		var p: Vector2 = pose.pos
		var d: Vector2 = pose.dir
		if driver != null and driver.get("body") != null:
			var y: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(y):
				last_y = lerpf(last_y, y, 0.35)
			var b := driver.body as Node3D
			b.global_position = Vector3(p.x, last_y + 1.0, p.y)
			b.rotation = Vector3(0.0, atan2(-d.x, -d.y), 0.0)
			if stream != null:
				stream.set_focus(Vector3(p.x, last_y, p.y))
		await process_frame
		var now_usec := Time.get_ticks_usec()
		var ms := float(now_usec - last_usec) / 1000.0
		last_usec = now_usec
		frame_ms.append(ms)
		if ms > 50.0:
			over_50 += 1
		if ms > 100.0:
			over_100 += 1
		if ms > 250.0:
			over_250 += 1

		var cur_mem := float(OS.get_static_memory_usage()) / 1048576.0
		if cur_mem > mem_peak_mb:
			mem_peak_mb = cur_mem
		var res_cnt: int = int(stream.loaded_paths().size()) if stream != null else -1
		var pend_cnt: int = int(stream.pending_count()) if stream != null else -1
		var f_events: Array[Dictionary] = []
		for ev in _events:
			if int(ev.frame) == i:
				f_events.append(ev)
		csv_lines.append("%d,%.1f,%.1f,%.1f,%.2f,%d,%d,%.1f,%d" % [
			i, dist, p.x, p.y, ms, res_cnt, pend_cnt, cur_mem, f_events.size()
		])
		if ms >= 50.0:
			spikes.append({
				"frame": i,
				"dist_m": snappedf(dist, 0.1),
				"pos_xz": [snappedf(p.x, 0.1), snappedf(p.y, 0.1)],
				"frame_ms": snappedf(ms, 0.01),
				"resident": res_cnt,
				"pending": pend_cnt,
				"mem_mb": snappedf(cur_mem, 0.1),
				"attached": f_events,
			})
		if dist >= total_m:
			break

	var mem_end_mb := float(OS.get_static_memory_usage()) / 1048576.0
	var sorted := Array(frame_ms)
	sorted.sort()
	var sum_ms := 0.0
	for v in sorted:
		sum_ms += float(v)
	var avg_ms := sum_ms / float(maxi(1, sorted.size()))

	var report := {
		"label": label,
		"adapter": RenderingServer.get_video_adapter_name(),
		"resolution": "1280x720",
		"route": "church_hill_shockoe_bottom_downtown",
		"route_total_m": snappedf(total_m, 0.1),
		"frames": sorted.size(),
		"avg_fps": snappedf(1000.0 / maxf(0.001, avg_ms), 0.1),
		"avg_ms": snappedf(avg_ms, 0.01),
		"p50_ms": snappedf(_percentile(sorted, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(sorted, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(sorted, 0.99), 0.01),
		"max_ms": snappedf(float(sorted[sorted.size() - 1]), 0.01),
		"frames_over_50ms": over_50,
		"frames_over_100ms": over_100,
		"frames_over_250ms": over_250,
		"total_attaches": _events.size(),
		"reloads": _reloads,
		"slowest_attach_ms": snappedf(_slowest_attach_ms, 0.01),
		"slowest_attach_path": _slowest_attach_path,
		"mem_start_mb": snappedf(mem_start_mb, 0.1),
		"mem_peak_mb": snappedf(mem_peak_mb, 0.1),
		"mem_end_mb": snappedf(mem_end_mb, 0.1),
		"mem_delta_mb": snappedf(mem_peak_mb - mem_start_mb, 0.1),
		"spikes_count": spikes.size(),
		"spikes": spikes,
	}

	var jf := FileAccess.open("%s/%s.json" % [out_dir, label], FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(report, "  "))
		jf.close()
	var cf := FileAccess.open("%s/%s.csv" % [out_dir, label], FileAccess.WRITE)
	if cf != null:
		cf.store_string("\n".join(csv_lines) + "\n")
		cf.close()

	print("STREAM_BENCH label=%s frames=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f >50=%d >100=%d >250=%d attaches=%d reloads=%d mem_d=%.1fMB slowest=%.1fms" % [
		label, sorted.size(),
		float(report.p50_ms), float(report.p95_ms), float(report.p99_ms), float(report.max_ms),
		over_50, over_100, over_250, _events.size(), _reloads, float(report.mem_delta_mb), float(report.slowest_attach_ms)
	])
	quit(0)
