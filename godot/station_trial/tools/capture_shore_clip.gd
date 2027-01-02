extends SceneTree
## Records uninterrupted kayak -> walk -> reboard clips on the cooked city.
## Usage: Godot --path godot/station_trial --resolution 960x540 --fixed-fps 30 \
##   --script res://tools/capture_shore_clip.gd -- <out_dir>

class Recorder extends Node:
	var target: Viewport
	var dir := ""
	var index := 0
	var active := false
	func _process(_delta: float) -> void:
		if not active or target == null:
			return
		var img := target.get_texture().get_image()
		if img != null:
			img.save_jpg("%s/frame_%04d.jpg" % [dir, index], 0.86)
			index += 1

var out_dir := ""

func _initialize() -> void:
	run.call_deferred()

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func press_kayak() -> void:
	Input.action_press("kayak")
	await physics_frame
	Input.action_release("kayak")
	await physics_frame

func place_boat(d, r, x: float, north: bool, start_dist: float) -> Vector3:
	var bz: float = r.bank(r.NORTH if north else r.SOUTH, x)
	var side := 1.0 if north else -1.0
	var p := Vector3(x, r.level(x), bz + side * start_dist)
	d.survey_stream.load_now(Vector3(x, 8.0, bz))
	await physics_frame
	await physics_frame
	d.on_foot = true
	d.walker.step_out(p + Vector3.UP * 0.3, 0.0)
	r.stop = 0 if north else 1
	r.launch()
	r.afloat = true
	r.inflation = 0
	r.beached = false
	r.boat_vel = Vector2.ZERO
	r.yaw = PI if north else 0.0
	r.boat.scale = Vector3.ONE
	r.boat.position = p
	r.boat.rotation = Vector3(0, r.yaw, 0)
	r.ren.show()
	r.boat.show()
	d.walker.animation.get_parent().hide()
	await physics_frame
	await physics_frame
	return p

func record_location(d, r, rec: Recorder, name: String, x: float, north: bool, landable: bool) -> void:
	rec.dir = out_dir + name + "/"
	DirAccess.make_dir_recursive_absolute(rec.dir)
	rec.index = 0
	rec.active = true
	await place_boat(d, r, x, north, 24.0)
	Input.action_press("gas")
	for i in 200:
		await physics_frame
		if landable and d.status.text.contains("Land on shore"):
			break
		if not landable and d.status.text.contains("No landing"):
			break
	await frames(14)
	Input.action_release("gas")
	await frames(8)
	if landable:
		await press_kayak()
		await frames(28)
		Input.action_press("gas")
		await frames(44)
		Input.action_release("gas")
		await frames(6)
		var to: Vector3 = r.beach_land_pos - d.walker.position
		d.walk_yaw = atan2(to.x, to.z)
		Input.action_press("gas")
		for i in 180:
			await physics_frame
			if Vector2(d.walker.position.x - r.beach_land_pos.x, d.walker.position.z - r.beach_land_pos.z).length() < 1.4:
				break
		Input.action_release("gas")
		await frames(14)
		await press_kayak()
		await frames(12)
		r.yaw = wrapf(r.yaw + PI, -PI, PI)
		r.boat.rotation.y = r.yaw
		Input.action_press("gas")
		await frames(60)
		Input.action_release("gas")
		await frames(10)
	else:
		await press_kayak()
		await frames(50)
	rec.active = false
	print("CLIP %s frames=%d afloat=%s beached=%s status=%s" % [name, rec.index, str(r.afloat), str(r.beached), d.status.text])

func run() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else "outputs/kayak-shore/"
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var w: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d: Node = w.get_node("FreeDrive")
	d.campaign_path = "user://kayak_shore_capture.json"
	root.add_child(w)
	await d.session_ready
	var r = d.river
	var rec := Recorder.new()
	rec.target = root
	root.add_child(rec)
	await record_location(d, r, rec, "beach_north_2300", -2300.0, true, true)
	await record_location(d, r, rec, "beach_south_1850", -1850.0, false, true)
	await record_location(d, r, rec, "rocky_bank_south_1300", -1300.0, false, true)
	await record_location(d, r, rec, "blocked_steep_1100", -1100.0, false, false)
	quit()
