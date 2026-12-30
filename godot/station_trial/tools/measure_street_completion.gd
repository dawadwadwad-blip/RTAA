extends SceneTree
## Performance measurement of the repaired Free Drive scene with the real truck.
##
## Runs windowed (not headless) so rendering is included. Drives the truck at
## full throttle along the Shockoe Bottom route with the normal streaming
## radius and records frame times, streaming attach times and memory use.
##
## Inputs: RVA_COMPLETION_INPUTS (validation-inputs.json)
## Report: RVA_PERF_REPORT (JSON output path)
## Optional: RVA_PERF_SECONDS (simulation seconds to measure, default 40)

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

var world: Node3D
var driver: Node
var stream: Node
var inputs: Dictionary = {}
var attach_us: Array = []
var attach_terrain_us: Array = []
var frame_ms: Array = []


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func release_controls() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _on_attached(_path: String, kind: String, elapsed_us: int) -> void:
	attach_us.append(elapsed_us)
	if kind == "terrain":
		attach_terrain_us.append(elapsed_us)


func stats(values: Array) -> Dictionary:
	if values.is_empty():
		return {"count": 0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for value: float in sorted:
		total += value
	var p95_index: int = clampi(int(ceil(sorted.size() * 0.95)) - 1, 0, sorted.size() - 1)
	return {"count": sorted.size(), "avg": snappedf(total / sorted.size(), 0.001),
		"p95": snappedf(float(sorted[p95_index]), 0.001), "max": snappedf(float(sorted[sorted.size() - 1]), 0.001),
		"min": snappedf(float(sorted[0]), 0.001)}


func run() -> void:
	var inputs_path := OS.get_environment("RVA_COMPLETION_INPUTS")
	inputs = JSON.parse_string(FileAccess.get_file_as_string(inputs_path))
	var seconds := float(OS.get_environment("RVA_PERF_SECONDS")) if not OS.get_environment("RVA_PERF_SECONDS").is_empty() else 40.0
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await ticks(12)
	if not driver.initialized:
		printerr("Free Drive did not initialize.")
		quit(1)
		return
	stream.cell_attached.connect(_on_attached)
	var raw: Array = inputs.routes.shockoe_bottom.out
	var waypoints := []
	for point: Array in raw:
		waypoints.append(Vector2(point[0], point[1]))
	var heading: Vector2 = (waypoints[1] - waypoints[0]).normalized()
	driver.set_physics_process(false)
	driver.seat_driver()
	stream.load_now(Vector3(waypoints[0].x, 0.0, waypoints[0].y))
	await ticks(4)
	var ground: float = driver.road_height(Vector3(waypoints[0].x, 0.0, waypoints[0].y))
	driver.body.position = Vector3(waypoints[0].x, ground + 0.04, waypoints[0].y)
	driver.yaw = atan2(heading.x, heading.y)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.set_physics_process(true)
	await ticks(10)
	var start_distance: float = driver.distance_driven
	var started_attached: int = attach_us.size()
	var max_ticks: int = int(seconds * 60.0)
	var index := 1
	var elapsed := 0
	var max_speed := 0.0
	var falls := 0
	var last_frame := Time.get_ticks_usec()
	release_controls()
	Input.action_press("gas")
	while elapsed < max_ticks:
		var pos: Vector3 = driver.body.position
		var flat := Vector2(pos.x, pos.z)
		while index < waypoints.size() - 1 and flat.distance_to(waypoints[index]) < 9.0:
			index += 1
		var to_target: Vector2 = waypoints[index] - flat
		var desired := atan2(to_target.x, to_target.y)
		var error: float = wrapf(desired - float(driver.yaw), -PI, PI)
		var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / 5.5)
		var steer := clampf(-wheel / 0.46, -1.0, 1.0)
		Input.action_release("left")
		Input.action_release("right")
		if absf(steer) > 0.02:
			Input.action_press("right" if steer > 0.0 else "left", absf(steer))
		Input.action_press("gas")
		await process_frame
		var now_us := Time.get_ticks_usec()
		if elapsed > 30:
			frame_ms.append(float(now_us - last_frame) / 1000.0)
		last_frame = now_us
		elapsed += 1
		max_speed = maxf(max_speed, absf(float(driver.speed)))
		if not driver.body.position.is_finite() or driver.body.position.y < -20.0:
			falls += 1
			break
		if flat.distance_to(waypoints[waypoints.size() - 1]) < 5.0:
			break
	release_controls()
	var report := {
		"schema": "rva-street-completion-performance/1",
		"adapter": RenderingServer.get_video_adapter_name(),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"window": str(DisplayServer.window_get_size()),
		"route": "shockoe_bottom out, full throttle",
		"sim_seconds": snappedf(elapsed / 60.0, 0.1),
		"distance_m": snappedf(float(driver.distance_driven) - start_distance, 0.1),
		"max_speed_mps": snappedf(max_speed, 0.01),
		"falls": falls,
		"average_fps": snappedf(1000.0 / maxf(0.001, float(stats(frame_ms).get("avg", 1.0))), 0.1),
		"engine_fps": snappedf(Engine.get_frames_per_second(), 0.1),
		"frame_ms": stats(frame_ms),
		"cells_attached": attach_us.size() - started_attached,
		"attach_us_all": stats(attach_us.slice(started_attached)),
		"attach_us_terrain": stats(attach_terrain_us),
		"memory_static_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0, 0.1),
		"memory_static_max_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC_MAX)) / 1048576.0, 0.1),
		"render_draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"render_primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"node_count": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	}
	var path := OS.get_environment("RVA_PERF_REPORT")
	if path.is_empty():
		path = "user://street_completion_performance.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("PERF: ", JSON.stringify(report))
	quit(0)
