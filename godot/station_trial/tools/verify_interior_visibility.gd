extends SceneTree
## Verification, matched screenshot capture & controlled A/B benchmark for
## InteriorVisibilityController inside full cooked richmond_free_drive.tscn.

const CITY_SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const STREAMER_SCRIPT := preload("res://interiors/wickham_house/wickham_house_streamer.gd")
const OUT_DIR := "res://outputs/interior_visibility"

const WARMUP_FRAMES := 8
const MEASURE_FRAMES := 40

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", msg)
	else:
		_failed += 1
		print("[FAIL] ", msg)

static func _pct(sorted_vals: Array[float], p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	return sorted_vals[clampi(int(ceil(sorted_vals.size() * p)) - 1, 0, sorted_vals.size() - 1)]

static func _stats(vals: Array[float]) -> Dictionary:
	var s := vals.duplicate()
	s.sort()
	var sum := 0.0
	for v in s: sum += v
	return {
		"avg": sum / maxf(1.0, float(s.size())),
		"p50": _pct(s, 0.50),
		"p95": _pct(s, 0.95),
		"p99": _pct(s, 0.99),
		"max": s[s.size() - 1] if not s.is_empty() else 0.0,
	}

func _sample(n: int) -> Dictionary:
	var vp := root.get_viewport_rid()
	for w in range(WARMUP_FRAMES):
		await process_frame
	var fms: Array[float] = []
	var cms: Array[float] = []
	var gms: Array[float] = []
	var dc_sum := 0.0
	var pr_sum := 0.0
	var last := Time.get_ticks_usec()
	for i in range(n):
		await process_frame
		var now := Time.get_ticks_usec()
		fms.append(float(now - last) / 1000.0)
		last = now
		cms.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
		gms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		dc_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		pr_sum += float(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var cnt := maxf(1.0, float(fms.size()))
	return {
		"frame": _stats(fms),
		"cpu": _stats(cms),
		"gpu": _stats(gms),
		"dc": dc_sum / cnt,
		"prims": pr_sum / cnt,
	}

func _shot(fname: String) -> void:
	for i in range(4):
		await process_frame
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + fname))
	_check(err == OK, "Saved matched screenshot %s" % fname)

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	print("RENDER_METHOD=", ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	print("OCCLUSION_CULLING=", ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling"))

	var packed := load(CITY_SCENE) as PackedScene
	_check(packed != null, "Loaded full cooked richmond_free_drive.tscn")
	var city: Node3D = packed.instantiate() as Node3D
	root.add_child(city)
	for i in range(18):
		await process_frame

	var fd: Node = city.get_node_or_null("FreeDrive")
	var host_cam: Camera3D = fd.get("camera") as Camera3D
	var truck: Node3D = fd.get("body") as Node3D
	var gis: Node3D = city.get_node_or_null("GISLayers") as Node3D
	var viaduct: Node3D = city.get_node_or_null("I95ShockoeViaduct") as Node3D

	# Dedicated benchmark camera so FreeDrive._process never snaps camera back to Gladys
	var cam := Camera3D.new()
	cam.name = "VisBenchCam"
	cam.far = host_cam.far if host_cam != null else 4000.0
	cam.fov = host_cam.fov if host_cam != null else 65.0
	city.add_child(cam)
	cam.make_current()

	var streamer: Node3D = STREAMER_SCRIPT.new() as Node3D
	streamer.name = "WickhamHouseStreamer_224601769"
	streamer.set("auto_stream", false)
	city.add_child(streamer)
	streamer.call("load_interior")

	# Park Gladys at 1015 E Clay Street so city chunks stream in around Wickham House
	if truck != null:
		truck.global_position = streamer.to_global(Vector3(0.0, 1.5, -10.0))
		if truck is RigidBody3D:
			(truck as RigidBody3D).linear_velocity = Vector3.ZERO
	for i in range(25):
		await physics_frame

	var mem_start := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	var st_init: Dictionary = streamer.call("get_visibility_stats")
	print("VIS_REGISTRY: far=%d | mid=%d" % [int(st_init.get("registered_far", 0)), int(st_init.get("registered_mid", 0))])
	_check(int(st_init.get("registered_far", 0)) >= 1 and int(st_init.get("registered_mid", 0)) >= 1, "Outdoor visibility groups discovered automatically")

	var poses := {
		"hall": [Vector3(-1.85, 3.0, 1.55), Vector3(0.4, 3.8, 4.8)],           # enclosed, looking inward at staircase
		"oval": [Vector3(-1.95, 3.05, 8.1), Vector3(0.2, 2.75, 13.0)],         # enclosed, looking across saloon
		"door_portal": [Vector3(0.0, 2.6, 3.2), Vector3(0.0, 2.4, -8.0)],      # inside hall looking OUT front door
		"exterior": [Vector3(-8.5, 4.2, -13.5), Vector3(0.0, 3.8, 1.0)],       # outdoor approach
	}

	# --- Functional checks with culling ENABLED ---
	streamer.call("set_visibility_culling_enabled", true)

	# 1. Enclosed hall view -> outdoor culled, physics/process still active!
	cam.look_at_from_position(streamer.to_global(poses["hall"][0]), streamer.to_global(poses["hall"][1]), Vector3.UP)
	for i in range(4): await process_frame
	var st_hall: Dictionary = streamer.call("get_visibility_stats")
	_check(str(st_hall.get("active_zone", "")) == "entry_stair_hall", "Detected entry_stair_hall zone")
	_check(gis != null and not gis.visible, "GISLayers hidden while enclosed inside stair hall")
	_check(viaduct != null and not viaduct.visible, "I95ShockoeViaduct hidden while enclosed inside stair hall")
	_check(gis != null and gis.can_process(), "GISLayers keeps processing/streaming while visually hidden")

	# 2. Portal view looking out north front door -> mid_city MUST stay visible!
	cam.look_at_from_position(streamer.to_global(poses["door_portal"][0]), streamer.to_global(poses["door_portal"][1]), Vector3.UP)
	for i in range(4): await process_frame
	var st_door: Dictionary = streamer.call("get_visibility_stats")
	_check(gis != null and gis.visible, "GISLayers stays VISIBLE when looking out north_front_door portal")
	_check("north_front_door" in st_door.get("visible_portals", []), "north_front_door portal flagged visible")

	# 3. Exterior view -> ALL outdoor groups restored immediately!
	cam.look_at_from_position(streamer.to_global(poses["exterior"][0]), streamer.to_global(poses["exterior"][1]), Vector3.UP)
	for i in range(4): await process_frame
	_check(gis != null and gis.visible and (viaduct == null or viaduct.visible), "All outdoor groups restored immediately on exterior exit")

	# --- Matched screenshots & A/B benchmarks (OFF vs ON) ---
	for pk in ["hall", "oval", "door_portal", "exterior"]:
		var p: Array = poses[pk]
		cam.look_at_from_position(streamer.to_global(p[0]), streamer.to_global(p[1]), Vector3.UP)

		streamer.call("set_visibility_culling_enabled", false)
		await _shot("%s_off.png" % pk)
		var res_off := await _sample(MEASURE_FRAMES)

		streamer.call("set_visibility_culling_enabled", true)
		await _shot("%s_on.png" % pk)
		var res_on := await _sample(MEASURE_FRAMES)

		print("AB_%s | OFF avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f cpu=%.2f gpu=%.2f dc=%.0f prims=%.0f" % [
			pk, res_off["frame"]["avg"], res_off["frame"]["p50"], res_off["frame"]["p95"], res_off["frame"]["p99"], res_off["frame"]["max"],
			res_off["cpu"]["avg"], res_off["gpu"]["avg"], res_off["dc"], res_off["prims"]
		])
		print("AB_%s | ON  avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f cpu=%.2f gpu=%.2f dc=%.0f prims=%.0f" % [
			pk, res_on["frame"]["avg"], res_on["frame"]["p50"], res_on["frame"]["p95"], res_on["frame"]["p99"], res_on["frame"]["max"],
			res_on["cpu"]["avg"], res_on["gpu"]["avg"], res_on["dc"], res_on["prims"]
		])
		print("DELTA_%s | prims=%+.0f (%.1f%%) | dc=%+.0f | avg=%+.2f ms | gpu=%+.2f ms" % [
			pk,
			res_on["prims"] - res_off["prims"],
			(res_on["prims"] - res_off["prims"]) / maxf(1.0, res_off["prims"]) * 100.0,
			res_on["dc"] - res_off["dc"],
			res_on["frame"]["avg"] - res_off["frame"]["avg"],
			res_on["gpu"]["avg"] - res_off["gpu"]["avg"],
		])

	# Verify immediate restore on unload / teleportation
	cam.look_at_from_position(streamer.to_global(poses["hall"][0]), streamer.to_global(poses["hall"][1]), Vector3.UP)
	for i in range(4): await process_frame
	streamer.call("unload_interior")
	_check(gis != null and gis.visible and (viaduct == null or viaduct.visible), "Immediate outdoor visibility restore on unload/teleport")

	var mem_end := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
	print("MEMORY_STATIC: start=%.2f MB | end=%.2f MB | delta=%+.2f MB" % [mem_start, mem_end, mem_end - mem_start])
	print("=== INTERIOR VISIBILITY AUDIT: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
