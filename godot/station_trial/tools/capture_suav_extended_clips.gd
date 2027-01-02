extends SceneTree
## Captures representative real-render gameplay clips for the extended SUAV
## curb/barrier acceptance suite. Run with a windowed renderer:
##   RVA_SUAV_CLIP_OUT=<existing dir> Godot --path godot/station_trial \
##     --fixed-fps 60 --resolution 1280x720 \
##     --script res://tools/capture_suav_extended_clips.gd
## Each case writes <out>/<name>/frame_%04d.png and clip_telemetry.json.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const SUPPORT_MASK := 1 | 2 | 8 | 16

var world: Node3D
var driver: Node
var stream: Node


func _initialize() -> void:
	run.call_deferred()


func site_edge(edge_id: String, sgn: float) -> Dictionary:
	var nodes := {}
	for node: Dictionary in driver.network.nodes:
		nodes[str(node.id)] = Vector2(float(node.xz[0]), float(node.xz[1]))
	for edge: Dictionary in driver.network.edges:
		if edge.id == edge_id:
			var a: Vector2 = nodes[str(edge.a)]
			var b: Vector2 = nodes[str(edge.b)]
			var mid := (a + b) * 0.5
			var dir := (b - a).normalized()
			return {"mid": mid, "along": dir, "out": Vector2(-dir.y, dir.x) * sgn}
	return {}


func place_vehicle(start_xz: Vector2, heading2: Vector2, speed: float) -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)
	driver.on_foot = false
	driver.walker.step_in()
	driver.seat_driver()
	stream.load_now(Vector3(start_xz.x, 0, start_xz.y))
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for i: int in range(160):
		await physics_frame
		var probe := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(start_xz.x, 200, start_xz.y), Vector3(start_xz.x, -100, start_xz.y), SUPPORT_MASK))
		if not probe.is_empty() and int((probe.collider as CollisionObject3D).collision_layer) != 0:
			break
	var ground: float = driver.road_height(Vector3(start_xz.x, 0, start_xz.y))
	if not is_finite(ground):
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(start_xz.x, 200, start_xz.y), Vector3(start_xz.x, -100, start_xz.y), SUPPORT_MASK))
		ground = h.position.y if not h.is_empty() else 0.0
	var heading3 := Vector3(heading2.x, 0, heading2.y).normalized()
	driver.body.position = Vector3(start_xz.x, ground + 0.04, start_xz.y)
	driver.yaw = atan2(heading3.x, heading3.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.bounce_velocity = Vector3.ZERO
	for i: int in range(20):
		await physics_frame
	driver.speed = speed
	driver.bounce_velocity = Vector3.ZERO
	if driver.camera != null:
		(driver.camera as Camera3D).current = true


func wall_clear(wall_d: float, mid: Vector2, out: Vector2, pos: Vector3) -> float:
	return wall_d - (Vector2(pos.x, pos.z) - mid).dot(out)


func capture_case(cfg: Dictionary, out_dir: String) -> void:
	var case_name: String = str(cfg["name"])
	var dir := out_dir + "/" + case_name
	DirAccess.make_dir_recursive_absolute(dir)
	var start_xz: Vector2 = cfg["start"]
	var heading2: Vector2 = cfg["heading"]
	var speed: float = float(cfg.get("speed", 0.0))
	await place_vehicle(start_xz, heading2, speed)
	var heading3 := Vector3(heading2.x, 0, heading2.y).normalized()
	var mode: String = str(cfg.get("mode", "gas"))
	var frames: int = int(cfg.get("frames", 200))
	var wall_d: float = float(cfg.get("wall_d", 0.0))
	var mid: Vector2 = cfg.get("mid", start_xz)
	var out: Vector2 = cfg.get("out", heading2)
	var hit := false
	var settle_left := 0
	var braking := false
	var reverse_left := 0
	Input.action_press("gas", 1.0)
	var rows: Array = []
	for frame: int in range(frames):
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null:
			if img.get_width() != 1280 or img.get_height() != 720:
				img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
			img.save_png("%s/frame_%04d.png" % [dir, frame])
		var pos: Vector3 = driver.body.position
		var row := {
			"frame": frame,
			"progress": snappedf(Vector2(pos.x - start_xz.x, pos.z - start_xz.y).dot(heading2), 0.01),
			"y": snappedf(pos.y, 0.001),
			"speed": snappedf(float(driver.speed), 0.01),
			"on_floor": driver.body.is_on_floor(),
		}
		if mode == "barrier":
			var clearance := wall_clear(wall_d, mid, out, pos)
			row["clearance"] = snappedf(clearance, 0.01)
			if not hit and clearance <= 1.95:
				hit = true
				Input.action_release("gas")
				settle_left = 65
			elif hit and not braking:
				settle_left -= 1
				if settle_left <= 0:
					Input.action_press("brake", 1.0)
					braking = true
					reverse_left = 60
			elif braking:
				reverse_left -= 1
				if reverse_left <= 0:
					Input.action_release("brake")
		elif mode == "slope_stop":
			if frame == 140:
				Input.action_release("gas")
			if frame >= 140 and not braking and driver.speed <= 0.15:
				braking = true
			if frame >= 140 and not braking:
				Input.action_press("brake", 1.0)
			if braking:
				Input.action_release("brake")
		elif frame == int(cfg.get("release_frame", 9999)):
			Input.action_release("gas")
		rows.append(row)
	for action: String in ["gas", "brake"]:
		if InputMap.has_action(action):
			Input.action_release(action)
	var file := FileAccess.open(dir + "/clip_telemetry.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"name": case_name, "frames": rows}, "  "))
		file.close()
	print("CLIP_DONE ", case_name, " frames=", frames)


func run() -> void:
	var out_dir := OS.get_environment("RVA_SUAV_CLIP_OUT")
	if out_dir.is_empty():
		push_error("Set RVA_SUAV_CLIP_OUT to an existing directory.")
		quit(1)
		return
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	Engine.max_fps = 60
	world = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await driver.session_ready
	if driver.ambient != null:
		driver.ambient.queue_free()
		driver.ambient = null
	for i: int in range(8):
		await physics_frame
	var cases: Array = []
	var low := site_edge("osm/way/6040766/2", 1.0)
	if not low.is_empty():
		var mid: Vector2 = low.mid
		var along: Vector2 = low.along
		var out: Vector2 = low.out
		cases.append({"name": "low_curb_n20", "start": mid + out * 1.5,
			"heading": out, "speed": 6.0, "mode": "gas", "frames": 130, "release_frame": 115})
	var tall := site_edge("osm/way/6033095/6", -1.0)
	if not tall.is_empty():
		var mid: Vector2 = tall.mid
		var out: Vector2 = tall.out
		cases.append({"name": "tall_curb_n22", "start": mid + out * 8.0,
			"heading": -out, "speed": 0.0, "mode": "gas", "frames": 190})
	var s17 := site_edge("osm/way/6034896/6", 1.0)
	if not s17.is_empty():
		var mid: Vector2 = s17.mid
		var out: Vector2 = s17.out
		cases.append({"name": "building_boundary_s17", "start": mid + out * 2.0,
			"heading": out, "speed": 6.0, "mode": "barrier", "frames": 220,
			"mid": mid, "out": out, "wall_d": 6.79})
	var cap_mid := Vector2(-1587.0, -600.8)
	var cap_along := Vector2(0.773, 0.634).normalized()
	var cap_base_out := Vector2(-cap_along.y, cap_along.x)
	var cap_out: Vector2 = cap_base_out * -1.0
	cases.append({"name": "retaining_wall_expwy_cap", "start": cap_mid,
		"heading": cap_out, "speed": 16.5, "mode": "barrier", "frames": 220,
		"mid": cap_mid, "out": cap_out, "wall_d": 5.69})
	var bridge_mid := Vector2(-747.8, -241.7)
	var bridge_along := Vector2(0.074, -0.997).normalized()
	var bridge_out := Vector2(-bridge_along.y, bridge_along.x)
	cases.append({"name": "bridge_guardrail_i95", "start": bridge_mid,
		"heading": bridge_out, "speed": 8.0, "mode": "barrier", "frames": 220,
		"mid": bridge_mid, "out": bridge_out, "wall_d": 5.71})
	cases.append({"name": "slope_libby_uphill_stop", "start": Vector2(264.0, 427.0),
		"heading": Vector2(1.0, 0.0), "speed": 0.0, "mode": "slope_stop", "frames": 230})
	var only := OS.get_environment("RVA_SUAV_CLIP_ONLY")
	for cfg: Dictionary in cases:
		if not only.is_empty() and not str(cfg["name"]).contains(only):
			continue
		await capture_case(cfg, out_dir)
	quit(0)
