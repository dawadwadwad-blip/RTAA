extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	for i in 10:
		await physics_frame
	var ways := {}
	for way in preload("res://tools/metro_network.gd").ways:
		ways[int(way.id)] = way.pts
	var failures := 0
	for route in routes():
		var curve := Curve3D.new()
		var start := Vector3.ZERO
		for id in route:
			var pts: Array = ways[absi(id)].duplicate()
			if id < 0:
				pts.reverse()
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
			peak_step = maxf(peak_step, absf(at.y - previous_y))
			previous_y = at.y
			if frame > 0 and not driver.boundary_message.is_empty():
				if not stopped:
					for n in driver.body.get_slide_collision_count():
						var collision = driver.body.get_slide_collision(n)
						var collider = collision.get_collider()
						if collider is Node and is_instance_valid(collider):
							print(collider.get_path(), " normal=", collision.get_normal())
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
						var hit_collider = hit.get_collider()
						if hit_collider is Node and is_instance_valid(hit_collider):
							print(hit_collider.get_path(), " normal=",hit.get_normal()," point=",hit.get_position()," speed=",driver.speed)
					break
				last = progress
			var delta := curve.sample_baked(progress+7)-at
			var error := wrapf(atan2(delta.x,delta.z)-driver.yaw,-PI,PI)
			var steer := clampf(-atan(5.3*sin(error)/7)/.46,-1,1)
			Input.action_release("left")
			Input.action_release("right")
			Input.action_press("right" if steer > 0 else "left",absf(steer))
			Input.action_press("gas")
			await physics_frame
		for action in ["gas","left","right"]:
			Input.action_release(action)
		print("Crossing ",route," vertical step=",peak_step," grounded=",driver.body.is_on_floor()," stopped=",stopped," progress=",progress," of ",length," at ",driver.body.position," ",driver.boundary_message)
		if stopped or peak_step > 0.20 or progress < length-3 or not driver.body.is_on_floor():
			failures += 1
	print("Crossing failures=", failures)
	quit(1 if failures else 0)

func routes() -> Array:
	return [
		# Broad westbound
		[1092586470, 44703334, 44703328, 307770892, 253279191, 120374942, 102209662, 102209704, 572934555, 120374943, 653848524, 1090745157],
		# Broad eastbound
		[371244307, 572933866, 371244306, 572934556, 253279195, 693428838, 253279194, -307770892, -44703328, -44703334],
		# Broad westbound to I-95 south
		[44703334, 44703328, 45087735, 253279192, 601107605, 253279190, 601107601],
		# Broad eastbound loop to I-95 south
		[371244307, 572933866, 371244306, 572934556, 253279195, 572934557, 601107606, 601107605, 253279190, 601107601],
		# Same two entrances, taking the north fork instead
		[44703334, 44703328, 45087735, 253279192, 601107605, 601107604, 601107607],
		[371244307, 572933866, 371244306, 572934556, 253279195, 572934557, 601107606, 601107605, 601107604, 601107607],
		# Exit to Broad westbound
		[601103321, 1090745157],
		# I-95 north under Broad
		[601103323, 38232904],
		# I-95 south under Broad
		[102209643, 601107601, 601107600, 601107603],
		# South 14th Street crossing
		[114143907, -1204470639, -37957186, -37957184, -37957180, -1093787958, -167830268, -167830264],
	]
