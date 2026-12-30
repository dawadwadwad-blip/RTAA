extends SceneTree
## Captures one uninterrupted 1280x720 production gameplay recording traversing
## Church Hill -> Shockoe Bottom -> Downtown on the assembled Richmond Free Drive map.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const WARMUP_FRAMES := 60
const CLIP_FRAMES := 240

func _init() -> void:
	call_deferred("_run")


func _load_route_waypoints() -> Array[Vector2]:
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
	if pts.size() < 2:
		pts = [Vector2(-240.0, -56.0), Vector2(-72.0, -267.0)]
	return pts


func _sample_polyline(pts: Array[Vector2], t: float) -> Dictionary:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var target := clampf(t, 0.0, 1.0) * total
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


func _run() -> void:
	var out_dir := "res://outputs/traffic_prod_clip"
	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)
	var da := DirAccess.open(abs_out)
	if da != null:
		da.list_dir_begin()
		var fn := da.get_next()
		while not fn.is_empty():
			if fn.ends_with(".png"):
				da.remove(fn)
			fn = da.get_next()
		da.list_dir_end()

	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))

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
	if driver != null and driver.has_signal("session_ready"):
		var wait_s := 0
		while bool(driver.get("session_locked")) and wait_s < 600:
			await process_frame
			wait_s += 1

	var route_pts := _load_route_waypoints()
	var start_pose := _sample_polyline(route_pts, 0.0)
	var start_p: Vector2 = start_pose.pos
	var start_d: Vector2 = start_pose.dir
	var start_yaw := atan2(-start_d.x, -start_d.y)
	var last_y := 25.0
	if driver != null:
		var ry: float = driver.road_height(Vector3(start_p.x, 25.0, start_p.y))
		if is_finite(ry):
			last_y = ry

	for _i in range(WARMUP_FRAMES):
		if driver != null and driver.get("body") != null:
			var b := driver.body as Node3D
			b.global_position = Vector3(start_p.x, last_y + 0.9, start_p.y)
			b.rotation = Vector3(0.0, start_yaw, 0.0)
			if driver.get("survey_stream") != null:
				driver.survey_stream.set_focus(Vector3(start_p.x, last_y, start_p.y))
		await process_frame

	var cam := Camera3D.new()
	cam.fov = 68.0
	cam.far = 2200.0
	root.add_child(cam)
	cam.current = true

	var saved := 0
	var smooth_fwd := Vector3(start_d.x, 0.0, start_d.y)
	for i in range(CLIP_FRAMES):
		var t := float(i) / float(CLIP_FRAMES - 1)
		var pose := _sample_polyline(route_pts, t)
		var p: Vector2 = pose.pos
		var d: Vector2 = pose.dir
		var fwd_3d := Vector3(d.x, 0.0, d.y)
		smooth_fwd = smooth_fwd.lerp(fwd_3d, 0.14).normalized()
		var yaw := atan2(-smooth_fwd.x, -smooth_fwd.z)

		if driver != null:
			var ry: float = driver.road_height(Vector3(p.x, last_y, p.y))
			if is_finite(ry):
				last_y = lerpf(last_y, ry, 0.35)
			if driver.get("body") != null:
				var b := driver.body as Node3D
				b.global_position = Vector3(p.x, last_y + 0.9, p.y)
				b.rotation = Vector3(0.0, yaw, 0.0)
			if driver.get("survey_stream") != null:
				driver.survey_stream.set_focus(Vector3(p.x, last_y, p.y))

		var eye := Vector3(p.x, last_y + 4.8, p.y) - smooth_fwd * 10.5 + Vector3(-smooth_fwd.z, 0.0, smooth_fwd.x) * 1.4
		var aim := Vector3(p.x, last_y + 1.5, p.y) + smooth_fwd * 18.0
		cam.look_at_from_position(eye, aim)

		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null:
			if img.get_width() != 1280 or img.get_height() != 720:
				img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
			img.save_png("%s/frame_%04d.png" % [abs_out, saved])
			saved += 1

	var traffic_summary := {}
	if driver != null and driver.get("traffic") != null:
		traffic_summary = driver.traffic.route_status()
	print("PROD_CLIP_CAPTURED frames=%d dir=%s visible=%d stops=%d completions=%d respawns=%d deferred=%d path_blocks=%d" % [
		saved, abs_out,
		int(traffic_summary.get("visible_vehicles", 0)),
		int(traffic_summary.get("total_intersection_stops", 0)),
		int(traffic_summary.get("total_completions", 0)),
		int(traffic_summary.get("total_respawns", 0)),
		int(traffic_summary.get("total_collision_deferred_overlaps", 0)),
		int(traffic_summary.get("total_spawn_path_blocks", 0)),
	])
	quit(0)
