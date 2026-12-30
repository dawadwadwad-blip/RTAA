extends SceneTree
## Capture gameplay screenshots and an uninterrupted driving video of the
## repaired neighbourhood streets with the real Free Drive truck.
##
## Usage (windowed, not headless):
##   Godot --path godot/station_trial --script res://tools/capture_street_completion.gd -- --shots
##   Godot --path godot/station_trial --fixed-fps 30 --write-movie <abs path>/out.avi \
##         --script res://tools/capture_street_completion.gd -- --video [--route a|b]
## Environment:
##   RVA_CAPTURE_INPUTS  validation-inputs.json (routes + on-foot data)
##   RVA_CAPTURE_DIR     output directory for PNG screenshots / a log

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
var world: Node3D
var driver: Node
var stream: Node
var inputs: Dictionary = {}
var out_dir := ""
var log_lines: Array = []


func _initialize() -> void:
	run.call_deferred()


func note(text: String) -> void:
	print(text)
	log_lines.append(text)


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func release_controls() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func save_log() -> void:
	if out_dir.is_empty():
		return
	var file := FileAccess.open(out_dir.path_join("capture.log"), FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(log_lines) + "\n")
		file.close()


func route_points(route_name: String, key: String) -> Array:
	var out := []
	for point: Array in inputs.routes[route_name][key]:
		out.append(Vector2(point[0], point[1]))
	return out


func nearest_waypoint(route_name: String, key: String, target: Vector2) -> Vector2:
	var best := Vector2.INF
	var best_distance := INF
	for point: Vector2 in route_points(route_name, key):
		var distance := point.distance_to(target)
		if distance < best_distance:
			best_distance = distance
			best = point
	return best


func place_truck(xz: Vector2, yaw: float) -> bool:
	release_controls()
	driver.set_physics_process(false)
	driver.seat_driver()
	stream.load_now(Vector3(xz.x, 0.0, xz.y))
	await ticks(4)
	var ground: float = driver.road_height(Vector3(xz.x, 0.0, xz.y))
	if not is_finite(ground):
		note("No road collision at " + str(xz))
		driver.set_physics_process(true)
		return false
	driver.on_foot = false
	driver.body.position = Vector3(xz.x, ground + 0.04, xz.y)
	driver.yaw = yaw
	driver.body.rotation.y = yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.bounce_velocity = Vector3.ZERO
	driver.recovery_remaining = 0.0
	driver.set_physics_process(true)
	await ticks(6)
	return true


func wait_for_stream(max_frames := 900) -> int:
	var waited := 0
	var quiet := 0
	while waited < max_frames and quiet < 25:
		await process_frame
		waited += 1
		if stream.pending_count() == 0:
			quiet += 1
		else:
			quiet = 0
	return waited


func capture(name: String) -> void:
	await process_frame
	await process_frame
	var image := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	var err := image.save_png(path)
	note("Shot " + name + ": " + ("saved" if err == OK else "FAILED " + str(err)) + " at " + str(driver.body.position)
		+ " road=" + str(driver.last_road))


func shot_spots() -> Array:
	var spots := []
	var broad31 := nearest_waypoint("broad_east", "out", Vector2(700.0, 366.0))
	spots.append({"name": "01_east_broad_n31st_church_hill", "at": nearest_waypoint("broad_east", "out", Vector2(640.0, 320.0)),
		"toward": broad31})
	spots.append({"name": "02_east_broad_new_area_seam", "at": nearest_waypoint("broad_east", "out", Vector2(690.0, 360.0)),
		"toward": broad31})
	spots.append({"name": "03_church_hill_north_n30th", "at": nearest_waypoint("church_hill_north", "out", Vector2(1000.0, -150.0)),
		"toward": Vector2(1016.5, -172.5)})
	spots.append({"name": "04_church_hill_north_m_street", "at": nearest_waypoint("church_hill_north", "out", Vector2(779.0, -39.0)),
		"toward": Vector2(760.0, -20.0)})
	spots.append({"name": "05_shockoe_williamsburg_ave", "at": nearest_waypoint("shockoe_bottom", "out", Vector2(790.0, 1150.0)),
		"toward": Vector2(850.0, 1300.0)})
	spots.append({"name": "06_shockoe_deep_south", "at": nearest_waypoint("shockoe_bottom", "out", Vector2(899.0, 1570.0)),
		"toward": Vector2(890.0, 1596.0)})
	return spots


func env_spots() -> Array:
	var path := OS.get_environment("RVA_CAPTURE_SPOTS")
	if path.is_empty() or not FileAccess.file_exists(path):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	var out := []
	if data is Array:
		for item in data:
			if item is Dictionary and item.has("at") and item.has("toward"):
				out.append({"name": str(item.get("name", "shot")),
					"at": Vector2(float(item.at[0]), float(item.at[1])),
					"toward": Vector2(float(item.toward[0]), float(item.toward[1]))})
	return out


func run_shots() -> void:
	note("Capture shots to " + out_dir)
	var extra := env_spots()
	var spots: Array = extra if not extra.is_empty() else shot_spots()
	for index in spots.size():
		var spot: Dictionary = spots[index]
		var at: Vector2 = spot.at
		var toward: Vector2 = spot.toward
		var direction := (toward - at)
		if direction.length() < 1.0:
			direction = Vector2(1, 0)
		direction = direction.normalized()
		if not await place_truck(at, atan2(direction.x, direction.y)):
			continue
		var waited: int = await wait_for_stream()
		note("  stream settled in " + str(waited) + " frames")
		await capture(spot.name)
	# On-foot sidewalk shot at the repaired East Broad Street sidewalk.
	var on_foot: Dictionary = inputs.get("on_foot", {})
	if not extra.is_empty():
		note("Shots complete.")
		return
	if not on_foot.is_empty():
		var start := Vector2(on_foot.start[0], on_foot.start[1])
		if await place_truck(start, float(on_foot.yaw)):
			await wait_for_stream()
			driver.set_physics_process(false)
			await ticks(2)
			if driver.interact_with_truck() and driver.on_foot:
				driver.set_physics_process(true)
				var waypoints: Array = on_foot.waypoints
				var target := Vector2(waypoints[waypoints.size() - 1][0], waypoints[waypoints.size() - 1][1])
				for step in 700:
					var flat := Vector2(driver.walker.global_position.x, driver.walker.global_position.z)
					var delta := target - flat
					if delta.length() < 0.6:
						break
					driver.walk_yaw = atan2(delta.x, delta.y)
					Input.action_press("gas")
					await physics_frame
				Input.action_release("gas")
				await ticks(20)
				await capture("07_east_broad_sidewalk_on_foot")
				driver.set_physics_process(false)
				driver.seat_driver()
	note("Shots complete.")


func append_route(chain: Array, route_name: String, key: String) -> void:
	for point: Vector2 in route_points(route_name, key):
		if chain.size() > 0 and chain[chain.size() - 1].distance_to(point) < 0.5:
			continue
		chain.append(point)


func run_video() -> void:
	var chain := []
	# Two continuous drives (no U-turn between clips):
	#   route a: Church Hill North (North 30th Street) -> North 25th -> east on
	#            East Broad Street into the repaired Church Hill extension.
	#   route b: North 31st & East Broad -> back along East Broad -> North 25th
	#            -> East Main Street / Williamsburg Avenue into deep Shockoe Bottom.
	var route := "a"
	var args := OS.get_cmdline_user_args()
	var route_index := args.find("--route")
	if route_index >= 0 and route_index + 1 < args.size():
		route = args[route_index + 1]
	if route == "b":
		append_route(chain, "broad_east", "back")
		append_route(chain, "shockoe_bottom", "out")
	else:
		append_route(chain, "church_hill_north", "back")
		append_route(chain, "broad_east", "out")
	note("Video route " + route + " waypoints: " + str(chain.size()))
	var heading: Vector2 = (chain[1] - chain[0]).normalized()
	if not await place_truck(chain[0], atan2(heading.x, heading.y)):
		save_log()
		quit(1)
		return
	await wait_for_stream()
	await ticks(30)
	var index := 1
	var elapsed := 0
	var cruise := 18.5
	var stall := 0
	var reached := false
	while elapsed < 40000:
		var pos: Vector3 = driver.body.position
		var flat := Vector2(pos.x, pos.z)
		while index < chain.size() - 1 and flat.distance_to(chain[index]) < 8.0:
			index += 1
		var target: Vector2 = chain[index]
		if flat.distance_to(chain[chain.size() - 1]) < 5.0:
			reached = true
			break
		var to_target := target - flat
		var desired := atan2(to_target.x, to_target.y)
		var error: float = wrapf(desired - float(driver.yaw), -PI, PI)
		var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / 5.5)
		var steer := clampf(-wheel / 0.46, -1.0, 1.0)
		release_controls()
		if absf(steer) > 0.02:
			Input.action_press("right" if steer > 0.0 else "left", absf(steer))
		var speed: float = absf(float(driver.speed))
		var goal: float = cruise
		if absf(error) > 0.30:
			goal = 6.0
		elif absf(error) > 0.12:
			goal = 10.5
		if speed < goal:
			Input.action_press("gas")
		elif speed > goal + 1.5:
			Input.action_press("brake", 0.35)
		await physics_frame
		elapsed += 1
		if not driver.body.position.is_finite() or driver.body.position.y < -20.0:
			note("Fell or reset at tick " + str(elapsed))
			break
		if elapsed % 300 == 0:
			note("t=" + str(snappedf(elapsed / float(Engine.physics_ticks_per_second), 0.1)) + "s pos="
				+ str(driver.body.position.snapped(Vector3(0.1, 0.1, 0.1))) + " road=" + str(driver.last_road)
				+ " waypoint=" + str(index) + "/" + str(chain.size()))
	release_controls()
	note("Video drive finished: route=" + route + " reached=" + str(reached) + " ticks=" + str(elapsed)
		+ " distance_m=" + str(snappedf(driver.distance_driven, 0.1)))
	await ticks(30)
	save_log()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := "shots"
	if args.has("--video"):
		mode = "video"
	var inputs_path := OS.get_environment("RVA_CAPTURE_INPUTS")
	if inputs_path.is_empty():
		inputs_path = ProjectSettings.globalize_path("res://../../outputs/street-completion/after/validation-inputs.json")
	inputs = JSON.parse_string(FileAccess.get_file_as_string(inputs_path))
	out_dir = OS.get_environment("RVA_CAPTURE_DIR")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://../../outputs/street-completion/screenshots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await process_frame
	await process_frame
	if not driver.initialized:
		note("Free Drive did not initialize.")
		save_log()
		quit(1)
		return
	note("Renderer: " + str(RenderingServer.get_video_adapter_name()) + " / " + DisplayServer.get_name())
	if mode == "video":
		await run_video()
	else:
		await run_shots()
	save_log()
	quit(0)
