extends SceneTree
func _initialize():
	run.call_deferred()

func key(code):
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run():
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d = world.get_node("FreeDrive")
	d.campaign_path = "user://dev_teleport_test.json"
	root.add_child(world)
	await d.session_ready
	var menu = d.get_node("DevTeleport")
	key(KEY_F3)
	var ok = paused and menu.visible
	key(KEY_ESCAPE)
	ok = ok and not paused and not menu.visible
	print("JUMP controls ",ok)
	key(KEY_F3)
	key(KEY_ENTER)
	while menu.busy:
		await physics_frame
	print("JUMP enter ", not menu.visible and menu.previous.has("pose"))
	ok = ok and not menu.visible and menu.previous.has("pose")
	if menu.visible: menu.close()
	for title in menu.places:
		var pose = menu.places[title]
		var moved = await menu.jump(pose)
		for tick in 12:
			await physics_frame
		var at = d.walker.position if d.on_foot else d.body.position
		print("JUMP ",title," ", moved," ",at," ",d.last_road)
		ok = ok and moved and d.on_foot == pose[2] and (pose[0].y == 0 or abs(at.y-pose[0].y)<5.0) and Vector2(at.x,at.z).distance_to(Vector2(pose[0].x,pose[0].z))<14
	var start = d.walker.position
	var failed = await menu.jump([Vector3(9000,100,9000),0.0,false])
	ok = ok and not failed and d.walker.position.distance_to(start)<0.5
	print("JUMP cancelled ",not failed," drift ",d.walker.position.distance_to(start))
	if menu.previous:
		var returned = await menu.jump(menu.previous.pose)
		print("JUMP return ",returned)
		ok = ok and returned
	print("PASSED" if ok else "FAILED")
	quit(0 if ok else 1)

