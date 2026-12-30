extends SceneTree
## Matched-pose screenshots + draw stats at dense viewpoints (rendered).
## Env: RVA_CAPTURE_OUT (existing dir), RVA_CAPTURE_RESOLUTION=1280x720,
## RVA_BATCH=0/1 forwarded to FreeDrive. Poses are fixed coordinates/yaw.
## Run paired: once with RVA_BATCH=0, once with RVA_BATCH=1, then diff PNGs.

const POSES := [
	{"name": "spawn", "xz": null, "yaw": null},
	{"name": "libby", "xz": [280.0, 222.0], "yaw": null},
	{"name": "broad_terrace", "xz": [340.0, 90.0], "yaw": null},
	{"name": "shockoe", "xz": [-615.9, -230.6], "yaw": 0.9},
]

var out_dir := ""
var driver: Node
var stream: Node
var world: Node3D


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for _i: int in range(count):
		await physics_frame


func run() -> void:
	out_dir = OS.get_environment("RVA_CAPTURE_OUT")
	if DisplayServer.get_name() == "headless" or out_dir.is_empty() or not DirAccess.dir_exists_absolute(out_dir):
		push_error("Set RVA_CAPTURE_OUT to an existing directory and use the rendered engine.")
		quit(1)
		return
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	Engine.max_fps = 60
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var scene := load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene
	world = scene.instantiate() as Node3D
	stream = world.get_node("GISLayers")
	driver = world.get_node("FreeDrive")
	var ready := false
	driver.session_ready.connect(func() -> void: ready = true, CONNECT_ONE_SHOT)
	root.add_child(world)
	var frames := 0
	while not ready and frames < 3000:
		await process_frame
		frames += 1
	if not driver.initialized:
		push_error("World did not initialize")
		quit(1)
		return
	var results := {}
	for pose: Dictionary in POSES:
		var pose_name: String = pose.name
		if pose.xz != null:
			var xz: Array = pose.xz
			var target := Vector3(float(xz[0]), 0.0, float(xz[1]))
			stream.load_now(target)
			await ticks(4)
			var spot := _find_road_near(target)
			if spot == Vector3.INF:
				push_error("No road near pose " + pose_name)
				results[pose_name] = {"error": "no road"}
				continue
			var ground: float = spot.y
			var at := Vector3(spot.x, 0.0, spot.z)
			driver.speed = 0.0
			driver.body.velocity = Vector3.ZERO
			driver.body.position = Vector3(at.x, ground + 0.04, at.z)
			if pose.yaw != null:
				driver.yaw = float(pose.yaw)
			else:
				driver.yaw = atan2(target.x - at.x, target.z - at.z)
			driver.body.rotation.y = driver.yaw
			driver.body.reset_physics_interpolation()
			driver.update_drive_camera(1.0)
		await _settle_stream()
		# Church Hill photo groups build async over frames after attach;
		# give them (and the batch poll) time to appear before measuring.
		await ticks(240)
		await RenderingServer.frame_post_draw
		var draws_sum := 0
		var prims_sum := 0
		var gpu_sum := 0.0
		var samples := 8
		for _i: int in range(samples):
			await RenderingServer.frame_post_draw
			draws_sum += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			prims_sum += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		var image := root.get_texture().get_image()
		var file := out_dir.path_join(pose_name + ".png")
		var err := image.save_png(file)
		var batched := 0
		for node: Node in _resident_layers():
			batched += node.find_children("BatchedStatic*", "MeshInstance3D", true, false).size()
		results[pose_name] = {
			"file": file,
			"save_error": err,
			"draws": int(round(float(draws_sum) / samples)),
			"prims": int(round(float(prims_sum) / samples)),
			"vp_gpu_ms": snappedf(gpu_sum / samples, 0.001),
			"resident": stream.loaded_paths().size(),
			"batched_instances": batched,
			"batching_enabled": OS.get_environment("RVA_BATCH") != "0",
		}
		print("POSE ", pose_name, " ", JSON.stringify(results[pose_name]))
	var report := FileAccess.open(out_dir.path_join("capture.json"), FileAccess.WRITE)
	if report != null:
		report.store_string(JSON.stringify(results, "  ", false) + "\n")
		report.close()
	quit(0 if int(results.get("spawn", {}).get("save_error", 1)) == 0 else 1)


## Spiral search for a drivable point near a target (poses aim at blocks,
## which sit beside roads, not on them).
func _find_road_near(target: Vector3) -> Vector3:
	var offsets: Array = [Vector2.ZERO]
	for radius: float in [10.0, 20.0, 35.0, 50.0, 70.0, 100.0]:
		for step: int in range(12):
			var a := TAU * float(step) / 12.0
			offsets.append(Vector2(cos(a), sin(a)) * radius)
	for off: Vector2 in offsets:
		var at := Vector3(target.x + off.x, 0.0, target.z + off.y)
		var ground: float = driver.road_height(at)
		if is_finite(ground):
			return Vector3(at.x, ground, at.z)
	return Vector3.INF


func _resident_layers() -> Array:
	var out: Array = []
	for path: String in stream.loaded_paths():
		out.append(stream.resident_layer(path))
	return out


func _settle_stream() -> void:
	for _i: int in range(600):
		await process_frame
		var busy: bool = stream.pending_count() > 0
		if stream.has_method("is_streaming"):
			busy = busy or bool(stream.is_streaming())
		if not busy:
			return
