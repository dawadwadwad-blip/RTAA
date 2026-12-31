extends CanvasLayer
## Debug-only Free Drive jumps. All positions are local to the cooked world.
const STYLE := preload("res://hud_style.gd")
var driver
var places := {}
var previous := {}
var back: Button
var busy := false
var first: Button

func _ready() -> void:
	name = "DevTeleport"
	driver = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	hide()
	var spawn: Array = driver.network.spawn_xz
	var facing: Array = driver.network.spawn_direction_xz
	# Poses spread across the expanded whole-circle map. Vehicle poses sit on
	# road centre-lines from data/metro_drive.json and were verified to land on
	# road collision in the expanded build.
	places = {
		"East Main  /  Start": [Vector3(spawn[0],0,spawn[1]), atan2(facing[0],facing[1]), false],
		"Shockoe Bottom": [Vector3(-615.9,0,-230.6), 0.9, false],
		"Downtown  /  Broad": [Vector3(-1054,0,-1058), 0.9, false],
		"VCU  /  West Broad": [Vector3(-2781.47,0,-2429.51), -2.227, false],
		"Museum  /  Monument": [Vector3(-4338.51,0,-3337.69), 0.899, false],
		"Hermitage  /  Northside": [Vector3(-3350.21,0,-3599.86), 0.025, false],
		"West Cary  /  Fan": [Vector3(-2725.86,0,-1515.67), 1.528, false],
		"Forest Hill  /  Semmes": [Vector3(-2589.92,0,796.13), 2.165, false],
		"Maury St  /  Manchester": [Vector3(-1671.87,0,1447.43), 2.182, false],
		"Nine Mile  /  East End": [Vector3(1607.59,0,-1058.97), 1.74, false],
		"Government Rd  /  East End": [Vector3(1226.96,0,788.17), -1.899, false],
		"Libby Hill": [Vector3(294,42,391), 0.0, true]
	}
	var shade := ColorRect.new()
	shade.color = Color(0.02,0.04,0.05,0.72)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", STYLE.accent_box(STYLE.RAISED, STYLE.TEAL_LIGHT,0,3,0,0,24,24,20,20))
	center.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	panel.add_child(stack)
	stack.add_child(STYLE.label("DEVELOPER   /   FREE DRIVE", STYLE.sign(), 14, STYLE.TEAL_LIGHT))
	stack.add_child(STYLE.label("Teleport", STYLE.display(), 32, STYLE.CREAM))
	var grid := GridContainer.new()
	grid.columns = 2
	stack.add_child(grid)
	for title in ["WITH SUAV", "ON FOOT"]:
		grid.add_child(STYLE.label(title, STYLE.sign(), 14, STYLE.AMBER))
	var names := places.keys()
	for row in 6:
		for i in [row, row+6]:
			var button := Button.new()
			button.text = names[i]
			button.custom_minimum_size = Vector2(252,42)
			button.pressed.connect(jump.bind(places[names[i]]))
			grid.add_child(button)
			if i == 0:
				first = button
	back = Button.new()
	back.text = "Return to previous location"
	back.pressed.connect(func(): jump(previous.pose))
	stack.add_child(back)
	stack.add_child(STYLE.label("Arrow keys to select    Enter to jump    Esc or F3 to close", STYLE.body(), 15, STYLE.CREAM_SOFT))

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or busy:
		return
	if visible:
		if event.keycode in [KEY_ESCAPE, KEY_F3]:
			get_viewport().set_input_as_handled()
			close()
	elif event.keycode == KEY_F3 and driver.initialized and not driver.session_locked and not get_tree().paused:
		if (driver.story and driver.story.opened) or (driver.tour and driver.tour.map and driver.tour.map.is_open) or (driver.command_wheel and driver.command_wheel.is_open):
			return
		get_viewport().set_input_as_handled()
		back.disabled = previous.is_empty()
		get_tree().paused = true
		show()
		first.grab_focus()

func close() -> void:
	hide()
	get_tree().paused = false

func landing(pose: Array) -> Vector3:
	var at: Vector3 = pose[0]
	var forward := Vector3(sin(pose[1]),0,cos(pose[1]))
	var side := forward.cross(Vector3.UP)
	var space = driver.body.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.65,1.65,0.65) if pose[2] else Vector3(1.9,1.85,4.1)
	query.shape = box
	query.collision_mask = driver.TRUCK_MASK | driver.TRUCK_LAYER
	query.exclude = [driver.walker.get_rid()] if pose[2] else [driver.walker.get_rid(),driver.body.get_rid()]
	for distance in [0,1,2,4,7,12]:
		for direction in [side,-side,forward,-forward]:
			var p: Vector3 = at + direction * distance
			if pose[2]:
				p.y = driver.road_ray_height(p+Vector3.UP*2,p-Vector3.UP*4,driver.WALK_MASK)
			else:
				p.y = driver.road_height(p)
			if not p.is_finite() or (at.y != 0 and absf(at.y-p.y)>4):
				continue
			query.transform = Transform3D(Basis(Vector3.UP,pose[1]),p+Vector3.UP*(box.size.y/2+0.18))
			if not space.intersect_shape(query,1).is_empty():
				continue
			if not pose[2]:
				var supported := true
				for offset in [-1.35,1.35]:
					for across in [-0.72,0.72]:
						var tire: Vector3 = p + forward*offset + side*across
						var height: float = driver.road_height(tire,true)
						if not is_finite(height) or absf(height-p.y)>0.45:
							supported = false
				if not supported:
					continue
			return p + Vector3.UP*0.08
	return Vector3.INF

func jump(pose: Array) -> bool:
	if busy:
		return false
	busy = true
	var d = driver
	var origin: Vector3 = d.walker.position if d.on_foot else d.body.position
	var old := [origin, d.walk_yaw if d.on_foot else d.yaw, d.on_foot]
	d.initialized = false
	if visible:
		close()
	# Land on collision first: terrain/street/buildings near the pose attach
	# synchronously, decorative cells stream in on worker threads.
	if d.survey_stream.has_method("load_now_critical"):
		d.survey_stream.load_now_critical(pose[0])
	else:
		d.survey_stream.load_now(pose[0])
	await get_tree().physics_frame
	await get_tree().physics_frame
	var at := landing(pose)
	if at.is_finite():
		previous = {} if d.river.afloat or d.river.inflation != 0 else {"pose": old}
		if d.river.afloat or d.river.inflation != 0:
			d.river.leave_water(d,0)
		if "games" in d:
			d.games.cancel()
		d.speed = 0.0
		d.body.velocity = Vector3.ZERO
		d.bounce_velocity = Vector3.ZERO
		d.bounce_cooldown = 0.0
		d.boundary_message = ""
		d.gladys.update_motion(0,0,false,false)
		if pose[2]:
			d.on_foot = true
			d.walk_yaw = pose[1]
			d.walker.step_out(at,d.walk_yaw)
			d.walker.reset_physics_interpolation()
			d.update_walk_camera()
		else:
			d.seat_driver()
			d.yaw = pose[1]
			d.body.position = at
			d.body.rotation.y = d.yaw
			d.body.reset_physics_interpolation()
			d.update_drive_camera(1.0)
		d.survey_stream.set_focus(at)
		d.update_street(at)
	else:
		if d.survey_stream.has_method("load_now_critical"):
			d.survey_stream.load_now_critical(origin)
		else:
			d.survey_stream.load_now(origin)
		await get_tree().physics_frame
		await get_tree().physics_frame
		d.show_interaction("Teleport cancelled - no clear landing")
	d.initialized = true
	d.update_hud()
	busy = false
	return at.is_finite()

