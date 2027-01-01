extends SceneTree
## Captures a short real-render gameplay clip of SUAV returning from grass to road
## across the North 22nd Street curb (osm/way/6033095/6, mid 952.201,-1381.009).
## Run with a windowed renderer, e.g.:
##   RVA_SUAV_CLIP_OUT=<existing dir> Godot --path godot/station_trial --fixed-fps 60 \
##     --resolution 1280x720 --script res://tools/capture_suav_transition_clip.gd
## Writes frame_%04d.png and clip_telemetry.json into RVA_SUAV_CLIP_OUT.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const SUPPORT_MASK := 1 | 2 | 8 | 16
const EDGE_ID := "osm/way/6033095/6"
const EDGE_SGN := -1.0
const WALK_EDGE := 6.0
const GRASS_EXTRA := 2.0
const CLIP_FRAMES := 200

var world: Node3D
var driver: Node
var stream: Node


func _initialize() -> void:
	run.call_deferred()


func site_edge() -> Dictionary:
	var nodes := {}
	for node: Dictionary in driver.network.nodes:
		nodes[str(node.id)] = Vector2(float(node.xz[0]), float(node.xz[1]))
	for edge: Dictionary in driver.network.edges:
		if edge.id == EDGE_ID:
			var a: Vector2 = nodes[str(edge.a)]
			var b: Vector2 = nodes[str(edge.b)]
			var mid := (a + b) * 0.5
			var dir := (b - a).normalized()
			return {"mid": mid, "out": Vector2(-dir.y, dir.x) * EDGE_SGN}
	return {}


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
	var s := site_edge()
	if s.is_empty():
		push_error("Missing edge " + EDGE_ID)
		quit(1)
		return
	var mid: Vector2 = s.mid
	var out: Vector2 = s.out
	var heading2 := -out
	var start_xz: Vector2 = mid + out * (WALK_EDGE + GRASS_EXTRA)
	var heading := Vector3(heading2.x, 0, heading2.y).normalized()
	driver.on_foot = false
	driver.walker.step_in()
	driver.seat_driver()
	stream.load_now(Vector3(start_xz.x, 0, start_xz.y))
	for i: int in range(120):
		await physics_frame
		var probe := world.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(start_xz.x, 200, start_xz.y),
				Vector3(start_xz.x, -100, start_xz.y), SUPPORT_MASK))
		if not probe.is_empty():
			break
	var ground: float = driver.road_height(Vector3(start_xz.x, 0, start_xz.y))
	if not is_finite(ground):
		var h := world.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(start_xz.x, 200, start_xz.y),
				Vector3(start_xz.x, -100, start_xz.y), SUPPORT_MASK))
		ground = h.position.y if not h.is_empty() else 0.0
	driver.body.position = Vector3(start_xz.x, ground + 0.04, start_xz.y)
	driver.yaw = atan2(heading.x, heading.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.bounce_velocity = Vector3.ZERO
	for i: int in range(20):
		await physics_frame
	var cam: Camera3D = driver.camera
	if cam != null:
		cam.current = true
	Input.action_press("gas", 1.0)
	var rows: Array = []
	for frame: int in range(CLIP_FRAMES):
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null:
			if img.get_width() != 1280 or img.get_height() != 720:
				img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
			img.save_png("%s/frame_%04d.png" % [out_dir, frame])
		var pos: Vector3 = driver.body.position
		rows.append({
			"frame": frame,
			"progress": snappedf(Vector2(pos.x - start_xz.x, pos.z - start_xz.y).dot(heading2), 0.01),
			"y": snappedf(pos.y, 0.001),
			"speed": snappedf(float(driver.speed), 0.01),
		})
		if frame == 140:
			Input.action_release("gas")
	Input.action_release("gas")
	var file := FileAccess.open(out_dir + "/clip_telemetry.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"edge": EDGE_ID, "frames": rows}, "  "))
		file.close()
	print("CLIP_DONE frames=%d dir=%s" % [CLIP_FRAMES, out_dir])
	quit(0)
