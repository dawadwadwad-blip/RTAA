extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	await driver.session_ready
	for i in 10:
		await physics_frame
	var ways := {}
	for way in preload("res://tools/metro_network.gd").ways:
		ways[int(way.id)] = way.pts
	# Avoid repeated street-name lookups during long headless drives.
	driver.road_poll = 100000.0
	var failures := 0
	var checked := 0
	for route in routes():
		if OS.get_cmdline_user_args().size() and not str(route[1]) in OS.get_cmdline_user_args():
			continue
		checked += 1
		var curve := Curve3D.new()
		var start := Vector3.ZERO
		for id in route:
			var pts: Array = ways[id].duplicate()
			# Include real through pavement on each side of the ramp.
			if id == route.front():
				var end := pts.find(ways[route[1]][0])
				assert(end > 0)
				pts = pts.slice(maxi(0,end-12),end+1)
			elif id == route.back():
				var begin := pts.find(ways[route[-2]][-1])
				assert(begin >= 0)
				pts = pts.slice(begin,begin+13)
			for p in pts:
				var v := Vector3(p[0],0,p[2])
				if curve.point_count == 0:
					start = v + Vector3.UP*p[1]
				elif v.distance_to(curve.get_point_position(curve.point_count-1)) < .01:
					continue
				elif p == pts[0]:
					push_error("Disconnected way: "+str(id))
					quit(1)
					return
				curve.add_point(v)
		world.get_node("GISLayers").load_now(start)
		driver.body.position = start + Vector3.UP*.04
		driver.body.velocity = Vector3.ZERO
		driver.speed = 0
		var axis := curve.sample_baked(5)-curve.sample_baked(0)
		driver.yaw = atan2(axis.x,axis.z)
		var progress := 0.0
		var length := curve.get_baked_length()
		var last := 0.0
		var previous_y: float = driver.body.position.y
		var peak_step := 0.0
		var stopped := false
		for frame in range(ceili(length * 8.0) + 600):
			var at: Vector3 = driver.body.position
			if absf(at.y-previous_y)>.14: print("bump ",at)
			peak_step = maxf(peak_step, absf(at.y - previous_y))
			previous_y = at.y
			if frame > 0 and not driver.boundary_message.is_empty():
				if not stopped:
					for n in driver.body.get_slide_collision_count():
						var collision = driver.body.get_slide_collision(n)
						print(collision.get_collider().get_path(), " normal=", collision.get_normal())
					print(driver.boundary_message, " at ", driver.body.position, " frame=", frame)
				stopped = true
			at.y = 0
			progress = curve.get_closest_offset(at)
			if progress >= length-3:
				break
			if frame%180 == 179:
				if progress-last < 2:
					for index in driver.body.get_slide_collision_count():
						var hit = driver.body.get_slide_collision(index)
						print(hit.get_collider().get_path(), " normal=",hit.get_normal()," point=",hit.get_position()," speed=",driver.speed)
					break
				last = progress
			var delta := curve.sample_baked(progress+7)-at
			var error := wrapf(atan2(delta.x,delta.z)-driver.yaw,-PI,PI)
			var steer := clampf(-atan(5.3*sin(error)/7)/.46,-1,1)
			Input.action_release("left")
			Input.action_release("right")
			Input.action_press("right" if steer > 0 else "left",absf(steer))
			if driver.speed < 25: Input.action_press("gas")
			else: Input.action_release("gas")
			await physics_frame
		for action in ["gas","left","right"]:
			Input.action_release(action)
		print("Crossing ",route," vertical step=",peak_step," grounded=",driver.body.is_on_floor()," stopped=",stopped," progress=",progress," of ",length," at ",driver.body.position," ",driver.boundary_message)
		if stopped or peak_step > 0.12 or progress < length-3 or not driver.body.is_on_floor():
			failures += 1
	if checked == 0:
		push_error("No matching ring routes")
		failures += 1
	print("Crossing failures=", failures," checked=",checked)
	quit(1 if failures else 0)

func routes() -> Array:
	return [
		[-64043,-64089,-64090,-64091,-64092,45103253],
		[45103262,-64093,-64094,-64095,-64096,-64073],
		[31839711,-64097,-64098,-64099,-64000],
		[-64053,-64100,-64101,-64102,601102866],
		[45088147,-64103,-64104,-64105,-64106,-64002],
		[-64050,-64107,-64108,-64109,-64110,-64111,-64112,102209673],
		[1539455038,-64113,-64114,-64055],
		[-64014,-64115,-64116,-64117,500733484],
		[601107592,-64118,-64119,-64120,-64018],
		[-64070,-64121,-64122,-64123,-64124,1539455040],
		[600023669,-64125,-64126,-64037],
		[-64034,-64127,-64128,90276740],
		[1042229492,-64129,-64130,-64131,-64132,-64133,-64083],
		[-64078,-64134,-64135,-64136,-64137,-64138,-64139,-64140,38335244]
	]
