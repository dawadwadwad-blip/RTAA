extends SceneTree
## Records a short continuous gameplay clip (day drive, day walk, night drive,
## night walk) through the pilot corridor using production physics and the
## real driver camera. Saves 30 fps frames to RVA_CLIP_FRAMES_DIR; ffmpeg
## encodes the final MP4. No wall-clock dependence: one frame = two physics ticks.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const FRAMES_DEFAULT := "user://signage_clip_frames"
const MANIFEST_DEFAULT := "res://../../reports/signage_pilot/clip_manifest.json"
const DRIVE_ROUTE := [
	[-540.4, -169.9], [-485.6, -125.9], [-466.4, -110.7], [-461.5, -106.8],
	[-447.3, -95.3], [-421.2, -74.3], [-382.6, -43.3], [-310.0, 14.9],
	[-303.3, 20.3], [-297.2, 25.2], [-243.6, 67.5], [-230.9, 77.8],
	[-224.1, 83.3], [-218.5, 87.8], [-192.3, 109.0], [-161.7, 133.9],
	[-146.5, 146.1], [-71.5, 206.3], [-67.1, 209.8], [-61.1, 214.6],
	[1.2, 264.6], [5.8, 268.3], [6.9, 269.1], [12.1, 273.1],
	[17.5, 277.7], [19.4, 279.2], [21.5, 280.9], [46.7, 301.9],
	[90.1, 337.5],
]
const WALK_ROUTE := [
	[-151.23, -6.05], [-146.03, -1.90], [-72.64, 57.09], [-66.85, 61.78],
]
const DRIVE_SEGMENT_SECONDS := 8.0
const WALK_SEGMENT_SECONDS := 5.0
const FRAME_TICKS := 2

var world: Node
var driver: Node
var stream: Node
var signage: Node
var day_night: Node
var frames_dir := ""
var frame_index := 0
var manifest := {}


func _initialize() -> void:
	_run.call_deferred()


func _release_all() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _set_steer(steer: float) -> void:
	if steer > 0.02:
		Input.action_press("right", clampf(steer, 0.0, 1.0))
		Input.action_release("left")
	elif steer < -0.02:
		Input.action_press("left", clampf(-steer, 0.0, 1.0))
		Input.action_release("right")
	else:
		Input.action_release("left")
		Input.action_release("right")


func _road_curve() -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for xz: Array in DRIVE_ROUTE:
		curve.add_point(Vector3(float(xz[0]), 0.0, float(xz[1])))
	return curve


func _save_frame() -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png(frames_dir.path_join("frame_%04d.png" % frame_index))
	frame_index += 1


func _vision_yaw(curve: Curve3D, length: float, offset: float) -> float:
	var at: Vector3 = driver.body.position
	var speed := absf(float(driver.speed))
	var lookahead := clampf(5.0 + speed * 0.5, 5.0, 15.0)
	var target := curve.sample_baked(fposmod(offset + lookahead, length))
	var d := target - at
	return atan2(d.x, d.z)


func _drive_tick_clip(curve: Curve3D, length: float, offset: float) -> void:
	var at: Vector3 = driver.body.position
	var speed := absf(float(driver.speed))
	var lookahead := clampf(5.0 + speed * 0.5, 5.0, 15.0)
	var target := curve.sample_baked(fposmod(offset + lookahead, length))
	var delta := target - at
	var desired := atan2(delta.x, delta.z)
	var error := wrapf(desired - float(driver.yaw), -PI, PI)
	var flat := maxf(2.0, Vector2(delta.x, delta.z).length())
	var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / maxf(5.5, flat))
	_set_steer(clampf(-wheel / 0.46, -1.0, 1.0))
	var goal := 13.0
	if speed < goal - 0.4:
		Input.action_press("gas", 1.0)
		Input.action_release("brake")
	elif speed > goal + 0.5:
		Input.action_press("brake", 1.0)
		Input.action_release("gas")
	else:
		Input.action_release("gas")
		Input.action_release("brake")


func _place_truck(curve: Curve3D, offset: float) -> void:
	var p := curve.sample_baked(offset)
	var ahead := curve.sample_baked(offset + 4.0)
	var dir := (ahead - p).normalized()
	var gy: float = float(driver.road_height(Vector3(p.x, 0.0, p.z)))
	driver.on_foot = false
	driver.walker.step_in()
	driver.speed = 0.0
	driver.yaw = atan2(dir.x, dir.z)
	driver.body.global_position = Vector3(p.x, gy + 0.08, p.z)
	driver.body.rotation.y = float(driver.yaw)
	driver.body.velocity = Vector3.ZERO
	Input.action_release("gas")
	Input.action_release("brake")
	Input.action_release("left")
	Input.action_release("right")
	for _i in range(120):
		await physics_frame
		if bool(driver.body.is_on_floor()):
			break


func _settle_at(pos: Vector3) -> void:
	stream.set_focus(pos)
	stream.load_now_critical(pos)
	for _i in range(60):
		await physics_frame
		if stream.pending_count() == 0:
			break
	for _i in range(8):
		await physics_frame


func _capture_drive(label: String, hour: float, start_offset: float) -> Dictionary:
	day_night.set_time(hour, true)
	_release_all()
	var curve := _road_curve()
	var length := curve.get_baked_length()
	await _place_truck(curve, start_offset)
	await _settle_at(driver.body.global_position)
	var begin: Vector3 = driver.body.position
	var tick_count := int(round(DRIVE_SEGMENT_SECONDS * 60.0))
	var frames_start := frame_index
	Input.action_press("gas", 1.0)
	var tick := 0
	while tick < tick_count:
		var at: Vector3 = driver.body.position
		var offset: float = curve.get_closest_offset(Vector3(at.x, 0.0, at.z))
		_drive_tick_clip(curve, length, offset)
		await physics_frame
		tick += 1
		if tick % FRAME_TICKS == 0:
			await _save_frame()
	_release_all()
	var end: Vector3 = driver.body.position
	var st: Dictionary = signage.debug_state()
	print("CLIP_DRIVE ", label, " frames=", frame_index - frames_start, " dist=", snappedf(begin.distance_to(end), 1.0),
		" night=", st.night_factor, " chunks=", st.loaded_chunks)
	return {"label": label, "mode": "drive", "hour": hour, "frames": frame_index - frames_start,
		"start_xz": [snappedf(begin.x, 1), snappedf(begin.z, 1)],
		"end_xz": [snappedf(end.x, 1), snappedf(end.z, 1)],
		"distance_m": snappedf(Vector2(begin.x - end.x, begin.z - end.z).length(), 1),
		"night_factor": st.night_factor, "chunks": st.loaded_chunks, "start_offset_m": snappedf(start_offset, 1)}


func _capture_walk(label: String, hour: float) -> Dictionary:
	day_night.set_time(hour, true)
	_release_all()
	var route: Array[Vector2] = []
	for xz: Array in WALK_ROUTE:
		route.append(Vector2(float(xz[0]), float(xz[1])))
	var start := route[0]
	var probe := Vector3(start.x, 30.0, start.y)
	stream.set_focus(probe)
	stream.load_now_critical(probe)
	for _i in range(45):
		await physics_frame
	var space: PhysicsDirectSpaceState3D = driver.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(start.x, 300.0, start.y), Vector3(start.x, -100.0, start.y), 0xFFFFFFFF)
	q.hit_back_faces = true
	var hit := space.intersect_ray(q)
	var gy := float(hit.position.y) if not hit.is_empty() else 30.0
	var heading := route[1] - route[0]
	driver.on_foot = true
	driver.walker.step_out(Vector3(start.x, gy + 0.05, start.y), atan2(heading.x, heading.y))
	driver.walk_yaw = atan2(heading.x, heading.y)
	for _i in range(20):
		await physics_frame
	var begin: Vector3 = driver.walker.global_position
	var frames_start := frame_index
	var waypoint := 1
	var tick_count := int(round(WALK_SEGMENT_SECONDS * 60.0))
	Input.action_press("gas", 1.0)
	var tick := 0
	while tick < tick_count:
		var pos: Vector3 = driver.walker.global_position
		while waypoint < route.size() - 1 and Vector2(pos.x, pos.z).distance_to(route[waypoint]) < 0.75:
			waypoint += 1
		var target := route[waypoint]
		var d := Vector3(target.x - pos.x, 0.0, target.y - pos.z)
		driver.walk_yaw = atan2(d.x, d.z)
		stream.set_focus(Vector3(pos.x, pos.y + 1.0, pos.z))
		await physics_frame
		tick += 1
		if tick % FRAME_TICKS == 0:
			await _save_frame()
	Input.action_release("gas")
	var end: Vector3 = driver.walker.global_position
	var st: Dictionary = signage.debug_state()
	print("CLIP_WALK ", label, " frames=", frame_index - frames_start, " dist=",
		snappedf(Vector2(begin.x - end.x, begin.z - end.z).length(), 1), " night=", st.night_factor,
		" chunks=", st.loaded_chunks)
	return {"label": label, "mode": "walk", "hour": hour, "frames": frame_index - frames_start,
		"start_xz": [snappedf(begin.x, 1), snappedf(begin.z, 1)],
		"end_xz": [snappedf(end.x, 1), snappedf(end.z, 1)],
		"distance_m": snappedf(Vector2(begin.x - end.x, begin.z - end.z).length(), 1),
		"night_factor": st.night_factor, "chunks": st.loaded_chunks}


func _run() -> void:
	frames_dir = OS.get_environment("RVA_CLIP_FRAMES_DIR")
	if frames_dir.is_empty():
		frames_dir = ProjectSettings.globalize_path(FRAMES_DEFAULT)
	DirAccess.make_dir_recursive_absolute(frames_dir)
	for old in DirAccess.get_files_at(frames_dir):
		if old.begins_with("frame_") and old.ends_with(".png"):
			DirAccess.remove_absolute(frames_dir.path_join(old))
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	for _w in range(1200):
		await process_frame
		if driver.day_night != null and driver.get("signage_runtime") != null and not bool(driver.get("session_locked")):
			break
	day_night = driver.day_night
	signage = driver.signage_runtime
	if day_night == null or signage == null:
		push_error("FreeDrive or signage runtime did not initialize")
		quit(2)
		return
	# Hide startup curtain if still present; keep the normal gameplay HUD.
	for layer in root.find_children("*", "CanvasLayer", true, false):
		for child in layer.get_children():
			if child is CanvasLayer or str(child.name).contains("Startup"):
				child.visible = false
	# Warm shaders / streaming at drive start.
	var curve := _road_curve()
	var start_offset := 72.0
	await _place_truck(curve, start_offset)
	await _settle_at(driver.body.global_position)
	var segments: Array = []
	for spec: Array in [["drive_day", "drive", 13.5], ["walk_day", "walk", 13.5],
			["drive_night", "drive", 22.5], ["walk_night", "walk", 22.5]]:
		if spec[1] == "drive":
			segments.append(await _capture_drive(spec[0], float(spec[2]), start_offset))
		else:
			segments.append(await _capture_walk(spec[0], float(spec[2])))
	manifest = {
		"schema": "rva-signage-clip-manifest/1",
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"resolution": [root.size.x, root.size.y],
		"fps": 30, "frame_ticks": FRAME_TICKS, "total_frames": frame_index,
		"frames_dir": frames_dir, "segments": segments,
	}
	var out_path := OS.get_environment("RVA_CLIP_MANIFEST")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path(MANIFEST_DEFAULT)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(manifest, "\t"))
	f.close()
	print("CLIP_DONE frames=", frame_index, " dir=", frames_dir)
	quit(0)
