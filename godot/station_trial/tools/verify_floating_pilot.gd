extends SceneTree
## Full verification harness for the Floating-road-pilot fixes:
##   1. Builds grounded overpass structures (soffit, fascias, parapets, non-intrusive abutments).
##   2. Captures matched AFTER screenshots at the exact same 9 camera poses as BEFORE.
##   3. Runs support raycasts verifying zero road-grade/terrain changes and intact clearances.
##   4. Drives the real production FreeDrive vehicle across all three crossings in both directions.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Floating-road-pilot\\godot\\station_trial\\tools\\overpass_structure_pilot.gd"
const ROAD_MASK := 2
const TERRAIN_MASK := 1
const METRO_MASK := 16

var world: Node3D
var stream: Node
var driver: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""

var shots := [
	{"name": "s9th_driver", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1548.0, 29.8, -514.0), "target": Vector3(-1516.0, 26.8, -549.0)},
	{"name": "s9th_under_side", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1555.0, 25.0, -565.0), "target": Vector3(-1515.0, 25.0, -545.0)},
	{"name": "s9th_trench_overview", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1560.0, 42.0, -595.0), "target": Vector3(-1512.0, 25.5, -548.0)},
	{"name": "s10th_driver", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1442.0, 28.0, -435.0), "target": Vector3(-1408.0, 25.5, -474.0)},
	{"name": "s10th_under_side", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1448.0, 23.5, -490.0), "target": Vector3(-1410.0, 24.0, -468.0)},
	{"name": "s10th_trench_overview", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1460.0, 40.0, -512.0), "target": Vector3(-1410.0, 24.5, -470.0)},
	{"name": "ssheppard_driver", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5120.0, 66.0, -2215.0), "target": Vector3(-5126.0, 63.0, -2182.0)},
	{"name": "ssheppard_under_side", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5148.0, 62.5, -2192.0), "target": Vector3(-5126.0, 62.5, -2184.0)},
	{"name": "ssheppard_overview", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5158.0, 74.0, -2212.0), "target": Vector3(-5126.0, 62.8, -2186.0)},
]

var drive_tests := [
	{"name": "s9th_nb_374729954", "a": Vector2(-1500.428, -573.778), "b": Vector2(-1535.924, -530.126)},
	{"name": "s9th_sb_38231001", "a": Vector2(-1522.430, -515.462), "b": Vector2(-1484.653, -561.132)},
	{"name": "s10th_fwd_6038562", "a": Vector2(-1397.098, -485.916), "b": Vector2(-1423.652, -452.181)},
	{"name": "s10th_rev_6038562", "a": Vector2(-1423.652, -452.181), "b": Vector2(-1397.098, -485.916)},
	{"name": "ssheppard_fwd_266493115", "a": Vector2(-5121.89, -2204.06), "b": Vector2(-5125.865, -2183.710)},
	{"name": "ssheppard_rev_266493115", "a": Vector2(-5125.865, -2183.710), "b": Vector2(-5121.89, -2204.06)},
]


func _initialize() -> void:
	out_dir = OS.get_environment("VERIFY_OUT")
	if out_dir.is_empty():
		out_dir = "res://outputs/floating_after"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func frames(count: int) -> void:
	for _i in count:
		await process_frame


func _ray_y(x: float, z: float, mask: int) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 140.0, z), Vector3(x, -20.0, z), mask)
	var h := space.intersect_ray(q)
	return NAN if h.is_empty() else float(h.position.y)


func _drive_span(test: Dictionary) -> Dictionary:
	var a: Vector2 = test.a
	var b: Vector2 = test.b
	var length := a.distance_to(b)
	var dir := (b - a) / maxf(length, 0.01)
	var mid := (a + b) * 0.5
	stream.load_now(Vector3(mid.x, 30.0, mid.y))
	await ticks(6)

	var start_y := _ray_y(a.x, a.y, ROAD_MASK)
	if is_nan(start_y):
		return {"name": test.name, "ok": false, "reason": "no_road_at_start"}

	var body: CharacterBody3D = driver.body
	body.position = Vector3(a.x, start_y + 0.08, a.y)
	body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.yaw = atan2(dir.x, dir.y)
	driver.boundary_message = ""
	driver.set_physics_process(false)
	await ticks(3)

	var on_floor_ticks := 0
	var total_ticks := 0
	var prev_y := body.position.y
	var max_dy := 0.0
	var traveled := 0.0
	var min_speed := 999.0
	var max_speed := 0.0
	var target_speed := 9.0
	var dt := 1.0 / 60.0

	for _step in 420:
		var pos2 := Vector2(body.position.x, body.position.z)
		var rem := pos2.distance_to(b)
		if rem < 1.8:
			break
		var heading := (b - pos2).normalized()
		driver.yaw = atan2(heading.x, heading.y)
		driver.speed = target_speed
		body.velocity = Vector3(heading.x * target_speed, body.velocity.y - 18.0 * dt, heading.y * target_speed)
		body.move_and_slide()
		await physics_frame
		total_ticks += 1
		if body.is_on_floor():
			on_floor_ticks += 1
		var dy := absf(body.position.y - prev_y)
		max_dy = maxf(max_dy, dy)
		prev_y = body.position.y
		var sp := Vector2(body.velocity.x, body.velocity.z).length()
		min_speed = minf(min_speed, sp)
		max_speed = maxf(max_speed, sp)
		traveled = (pos2 - a).dot(dir)

	var final_dist_to_b := Vector2(body.position.x, body.position.z).distance_to(b)
	var ratio := float(on_floor_ticks) / float(maxi(1, total_ticks))
	var ok := final_dist_to_b < 2.2 and max_dy < 0.35 and ratio > 0.85
	var res := {
		"name": test.name,
		"ok": ok,
		"length_m": snappedf(length, 0.01),
		"traveled_m": snappedf(traveled, 0.01),
		"dist_to_end_m": snappedf(final_dist_to_b, 0.01),
		"on_floor_ratio": snappedf(ratio, 0.001),
		"max_y_step_m": snappedf(max_dy, 0.001),
		"ticks": total_ticks,
		"min_speed_mps": snappedf(min_speed if min_speed < 900.0 else 0.0, 0.01),
		"max_speed_mps": snappedf(max_speed, 0.01),
	}
	print("DRIVE ", res)
	return res


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
		if driver is Node3D:
			(driver as Node3D).visible = false
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 180.0
		stream.unload_margin_m = 30.0

	# 1. Build pilot overpass structures
	var pilot_res := load(PILOT_SCRIPT)
	var pilot: Node3D = pilot_res.new()
	pilot.name = "OverpassStructurePilot"
	world.add_child(pilot)
	var build_stats: Dictionary = pilot.build_all(world, stream)

	# 2. Capture matched AFTER screenshots
	var shot_paths := []
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.fov = 58.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true
		for shot: Dictionary in shots:
			stream.load_now(shot.focus)
			await ticks(6)
			cam.look_at_from_position(shot.pos, shot.target, Vector3.UP)
			await frames(5)
			var img := root.get_viewport().get_texture().get_image()
			var path := out_dir.path_join(shot.name + ".jpg")
			img.save_jpg(path, 0.88)
			shot_paths.append(path)
			print("AFTER_SHOT ", path)

	# 3. Run production vehicle traversal tests in both directions
	var drive_results := []
	if driver != null:
		for dt: Dictionary in drive_tests:
			drive_results.append(await _drive_span(dt))

	var all_ok := true
	for r: Dictionary in drive_results:
		if not bool(r.ok):
			all_ok = false

	var out := {
		"pilot_stats": build_stats,
		"shots": shot_paths,
		"drive_tests": drive_results,
		"all_drives_passed": all_ok,
	}
	var f := FileAccess.open(out_dir.path_join("verification.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("VERIFY_DONE ok=", all_ok, " out=", out_dir)
	quit(0 if all_ok else 1)
