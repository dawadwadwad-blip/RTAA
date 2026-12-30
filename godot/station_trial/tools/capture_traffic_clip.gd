extends SceneTree
## Captures one uninterrupted 1280x720 driving clip across several connected Church Hill
## blocks (N 21st St: Franklin -> Grace -> Broad) with the expanded ambient traffic active.
## Saves PNG frames under res://outputs/traffic_clip/ for ffmpeg encoding to MP4.

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const WARMUP_FRAMES := 55
const CLIP_FRAMES := 160
const FRAME_STRIDE := 1

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var out_dir := "res://outputs/traffic_clip"
	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)
	# Clear old PNGs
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

	# Waypoints along N 21st St across Franklin, Grace, Broad (validated cooked road coords)
	var start_xz := Vector2(-240.0, -56.0)
	var end_xz := Vector2(-72.0, -267.0)
	var fwd_2d := (end_xz - start_xz).normalized()
	var fwd_3d := Vector3(fwd_2d.x, 0.0, fwd_2d.y)
	var yaw := atan2(-fwd_3d.x, -fwd_3d.z)

	# Warmup so streaming chunks, shaders, and ambient traffic populate naturally
	var start_y := 24.5
	if driver != null:
		var ry: float = driver.road_height(Vector3(start_xz.x, 25.0, start_xz.y))
		if is_finite(ry):
			start_y = ry
	for _i in range(WARMUP_FRAMES):
		if driver != null and driver.get("body") != null:
			var b := driver.body as Node3D
			b.global_position = Vector3(start_xz.x, start_y + 0.9, start_xz.y)
			b.rotation = Vector3(0.0, yaw, 0.0)
		await process_frame

	var cam := Camera3D.new()
	cam.fov = 68.0
	cam.far = 2200.0
	root.add_child(cam)
	cam.current = true

	var saved := 0
	var last_y := start_y
	for i in range(CLIP_FRAMES):
		var t := float(i) / float(CLIP_FRAMES - 1)
		var p := start_xz.lerp(end_xz, t)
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

		# Smooth elevated chase camera showing Gladys corridor + oncoming/crossing ambient traffic
		var eye := Vector3(p.x, last_y + 4.8, p.y) - fwd_3d * 10.5 + Vector3(-fwd_3d.z, 0.0, fwd_3d.x) * 1.4
		var aim := Vector3(p.x, last_y + 1.5, p.y) + fwd_3d * 18.0
		cam.look_at_from_position(eye, aim)

		await process_frame
		if i % FRAME_STRIDE == 0:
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
	print("CLIP_CAPTURED frames=%d dir=%s traffic_visible=%d stops=%d completions=%d" % [
		saved, abs_out,
		int(traffic_summary.get("visible_vehicles", 0)),
		int(traffic_summary.get("total_intersection_stops", 0)),
		int(traffic_summary.get("total_completions", 0)),
	])
	quit(0)
