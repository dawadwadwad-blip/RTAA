extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	var body: CharacterBody3D = driver.body
	for t in 180:
		if driver.initialized:
			break
		await physics_frame
	if not driver.initialized:
		quit(2)
		return
	driver.set_physics_process(false)
	var center := Vector3(873.82,46.36,530.9)
	world.get_node("GISLayers").set_focus(center)
	world.get_node("GISLayers").load_now(center)
	for t in 30:
		await physics_frame
	driver.set_physics_process(true)
	body.position = center+Vector3.UP*0.06
	driver.speed = 0
	for t in 90:
		await physics_frame
	driver.set_physics_process(false)
	var space := body.get_world_3d().direct_space_state
	for i in range(-20,21):
		var p := center + Vector3.RIGHT*i*0.5
		var hits := []
		for mask in [1,2,8,16]:
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*5,p-Vector3.UP*10,mask))
			if h:
				hits.append([mask,h.position.y,h.collider.name])
		print("SAMPLE ",i*0.5," ",hits)
	var output := OS.get_environment("DRIVE_DIR")
	var capture := not output.is_empty()
	var failed := false
	for side in [-1.0,1.0]:
		for goal in [2.0,8.0]:
			for sign_x: float in [side,-side]:
				var start := center if sign_x == side else center+Vector3.RIGHT*9.0*float(side)
				var support := space.intersect_ray(PhysicsRayQueryParameters3D.create(start+Vector3.UP*4,start-Vector3.UP*8,27))
				if support.is_empty():
					print("MISSING ",start)
					failed = true
					continue
				body.position = support.position+Vector3.UP*0.05
				body.velocity = Vector3.ZERO
				driver.yaw = sign_x*PI/2
				body.rotation.y = driver.yaw
				driver.bounce_velocity = Vector3.ZERO
				driver.speed = 0
				driver.set_physics_process(true)
				for t in 20:
					await physics_frame
				driver.update_drive_camera(1.0)
				if sign_x == side and goal == 8.0:
					driver.speed = 8.0
				var label := "%d_%d_%d" % [side,goal,sign_x]
				var previous := body.position
				var peak := 0.0
				var air := 0
				var elapsed := []
				var distance := 0.0
				var time := Time.get_ticks_usec()
				for t in 420:
					Input.action_release("gas")
					if driver.speed < goal:
						Input.action_press("gas")
					await physics_frame
					var now := Time.get_ticks_usec()
					elapsed.append((now-time)/1000.0)
					time = now
					var pos := body.position
					peak = maxf(peak,absf(pos.y-previous.y))
					if not body.is_on_floor():
						air += 1
					if t%6 == 0:
						print("TRACE ",label," ",t," ",pos," ",driver.speed," ",body.is_on_floor())
					if capture and t%3 == 0:
						root.get_texture().get_image().save_jpg(output+"/%s_%03d.jpg" % [label,t/3],0.9)
					previous = pos
					distance = (pos.x-start.x)*sign_x
					if distance >= 9 or absf(pos.y-center.y)>3:
						break
				Input.action_release("gas")
				driver.set_physics_process(false)
				elapsed.sort()
				print("RESULT ",label," distance=",distance," max_dy=",peak," air=",air," p95=",elapsed[int(elapsed.size()*0.95)]," max=",elapsed[-1])
				failed = failed or distance < 9 or peak > 0.12 or air > 0
	quit(1 if failed else 0)

