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

func try_land(d, r) -> bool:
	for i in 14:
		await press_kayak()
		await frames(4)
		if not r.afloat and r.beached:
			return true
		await frames(4)
	return false

func try_reboard(d, r) -> bool:
	for i in 6:
		var to: Vector3 = r.beach_land_pos - d.walker.position
		d.walk_yaw = atan2(to.x, to.z)
		await frames(2)
		if Vector2(d.walker.position.x - r.beach_land_pos.x, d.walker.position.z - r.beach_land_pos.z).length() < 2.6:
			await press_kayak()
			await frames(4)
			if r.afloat and not r.beached:
				return true
			continue
		Input.action_press("gas")
		await frames(4)
		Input.action_release("gas")
		await frames(2)
	return false

func record_location(d, r, rec: Recorder, name: String, x: float, north: bool, landable: bool, start_dist := 30.0) -> void:
	rec.dir = out_dir + name + "/"
	DirAccess.make_dir_recursive_absolute(rec.dir)
	await place_boat(d, r, x, north, start_dist)
	d.show_interaction("")
	d.interaction_time = 0.0
	await frames(2)
	rec.index = 0
	rec.active = true
	var landed := false
	var reboarded := false
	Input.action_press("gas")
	for i in 300:
		await physics_frame
		if landable and d.status.text.contains("Land on shore"):
			break
		if not landable and d.status.text.contains("No landing"):
			break
	if landable:
		# Keep paddling against the shore limit while pressing K so the current
		# does not sweep the kayak out of landing reach.
		landed = await try_land(d, r)
		Input.action_release("gas")
		await frames(30)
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
		reboarded = await try_reboard(d, r)
		await frames(12)
		r.yaw = wrapf(r.yaw + PI, -PI, PI)
		r.boat.rotation.y = r.yaw
		Input.action_press("gas")
		await frames(60)
		Input.action_release("gas")
		await frames(10)
	else:
		Input.action_release("gas")
		await press_kayak()
		await frames(50)
	rec.active = false
	print("CLIP %s frames=%d landed=%s reboarded=%s afloat=%s beached=%s status=%s" % [name, rec.index, str(landed), str(reboarded), str(r.afloat), str(r.beached), d.status.text])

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
	await record_location(d, r, rec, "beach_south_1800", -1800.0, false, true)
	# The rapids current at -1300 south stalls a straight paddle from 30 m out,
	# so this approach starts 12 m off the bank.
	await record_location(d, r, rec, "rocky_bank_south_1300", -1300.0, false, true, 18.0)
	await record_location(d, r, rec, "belle_island_north_2500", -2500.0, true, true)
	await record_location(d, r, rec, "mayo_bank_south_1500", -1500.0, false, true)
	await record_location(d, r, rec, "blocked_steep_1100", -1100.0, false, false)
	quit()
