extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var probe = "--terrain" in OS.get_cmdline_user_args()
	if probe:
		world.get_node("JeffersonParkStairs").free()
	root.add_child(world)
	var d = world.get_node("FreeDrive")
	await d.session_ready
	var play = "--play" in OS.get_cmdline_user_args()
	d.set_physics_process(false)
	d.set_process(false)
	d.on_foot = true
	if not play:
		for layer in world.find_children("*","CanvasLayer",true,false):
			layer.hide()
	var route = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../data/jefferson_park_stairs_route.json")))
	var pts = []
	for p in route.ways[7].points_xyz.slice(0,9):
		pts.append(Vector3(p[0],p[1],p[2]))
	pts[4] = Vector3(-85.55,41.99,-498.2)
	pts.insert(5,Vector3(-84.6,41.71,-492.5))
	pts.insert(4,Vector3(-82,42.59,-504))
	for i in range(6,0,-1):
		var w = route.ways[i].points_xyz
		for j in range(w.size()-2,-1,-1):
			pts.append(Vector3(w[j][0],w[j][1],w[j][2]))
	pts.append(Vector3(-149.4,20.94,-484.2))
	world.get_node("GISLayers").load_now(pts[13])
	if d.facades:
		d.facades.set_focus(pts[13])
	await physics_frame
	await physics_frame
	var space = world.get_world_3d().direct_space_state
	for i in range(pts.size()):
		var a = pts[maxi(0,i-1)]
		var b = pts[i]
		var n = maxi(1,ceili(a.distance_to(b)*4))
		for j in range(1,n+1):
			var p = a.lerp(b,float(j)/n)
			var h = space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*6,p-Vector3.UP*6,1 if probe else 11))
			if h.is_empty():
				print("MISS ",p)
				quit(2)
				return
			if j == n:
				print(i," ",h.position," ",h.collider.name)
	if probe:
		print("Terrain continuous")
		quit()
		return
	if not world.has_node("JeffersonParkStairs/Stairs_365615590/StepsEven"):
		quit(4)
		return
	var body = d.walker
	var movie = "--clip" in OS.get_cmdline_user_args()
	if movie:
		if OS.get_environment("JP_OUT").is_empty():
			quit(6)
			return
		DirAccess.make_dir_recursive_absolute(OS.get_environment("JP_OUT")+"/frames")
	body.step_out(pts[0]+Vector3.UP*0.3,-0.78)
	d.walk_yaw = -0.78
	d.update_walk_camera()
	if play:
		d.set_physics_process(true)
		d.set_process(true)
		return
	d.camera.current = true
	for k in 26:
		await physics_frame
		body.walk_direction(1.0/60,Vector3.ZERO,0)
	var frame = 0
	for leg in 2:
		var min_arm = 10.0
		var max_jump = 0.0
		var air = 0
		var last = body.global_position
		var prev = d.camera.global_position
		for i in range(1,pts.size()):
			var count = 0
			while true:
				var v = pts[i]-body.global_position
				v.y = 0
				if v.length() < 0.32:
					break
				await physics_frame
				body.walk_direction(1.0/60,v.normalized(),3.5)
				var look = v.normalized()
				if i+1 < pts.size():
					var next = (pts[i+1]-pts[i]).slide(Vector3.UP).normalized()
					look = look.lerp(next,0.55*clampf(1.0-v.length()/3.0,0,1))
				var yaw = atan2(look.x,look.z)
				d.walk_yaw = yaw if count == 0 and i == 1 else lerp_angle(d.walk_yaw,yaw,0.05)
				d.update_walk_camera()
				var cam = d.camera.global_position
				min_arm = minf(min_arm,cam.distance_to(body.global_position+Vector3.UP*1.4))
				if count or i>1:
					max_jump = maxf(max_jump,prev.distance_to(cam))
				prev = cam
				if not body.is_on_floor():
					air += 1
					if air%15 == 1:
						print("air ",body.global_position)
				count += 1
				frame += 1
				if count%60 == 0:
					if last.distance_to(body.global_position)<0.3 or count>600:
						print("STALL ",i," ",body.global_position)
						quit(3)
						return
					last = body.global_position
				if movie and frame%2==0:
					await RenderingServer.frame_post_draw
					var err = root.get_texture().get_image().save_jpg(OS.get_environment("JP_OUT")+"/frames/%04d.jpg"%(frame/2),0.93)
					if err != OK:
						quit(7)
						return
		print("leg ",leg," ticks ",frame," min arm ",min_arm," max camera delta ",max_jump," airborne ",air," end ",body.global_position)
		if min_arm < 3.40 or air > 0 or max_jump > 0.30:
			quit(5)
			return
		if movie:
			break
		pts.reverse()
	quit()
