extends SceneTree
const NETWORK := preload("res://tools/metro_network.gd")
var driver: Node
var stream: Node
var folder := OS.get_environment("DRIVE_DIR")
var tracks := {}
var times := []
var last_frame := 0
var active := ""
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_usec()
	if last_frame and active:
		times.append((now-last_frame)*0.001)
	last_frame = now
	return false

func run() -> void:
	var world := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await driver.session_ready
	for i in 10:
		await physics_frame
	for way in NETWORK.ways:
		tracks[int(way.id)] = way.pts
	stream.cell_attached.connect(func(path, kind, us):
		if active: print("ATTACH ",active," ",kind," ",us," ",path))
	for arg in OS.get_cmdline_user_args():
		var path := []
		for part in arg.split(","):
			var fields := part.split(":")
			var seq: Array = tracks[int(fields[0])]
			var begin := int(fields[1]) if fields.size()>1 and fields[1] else 0
			var end := int(fields[2]) if fields.size()>2 and fields[2] else seq.size()
			var sub := seq.slice(begin,end)
			if fields.size()>3: sub.reverse()
			if path and path[-1] == sub[0]: sub.pop_front()
			path.append_array(sub)
		await drive(arg,path)
	print("FAILURES ",failures)
	quit(1 if failures else 0)

func drive(label: String, path: Array) -> void:
	var curve := Curve3D.new()
	for p in path:
		curve.add_point(Vector3(p[0],0,p[2]))
	var length := curve.get_baked_length()
	var body: CharacterBody3D = driver.body
	driver.set_physics_process(false)
	var start := Vector3(path[0][0],path[0][1],path[0][2])
	stream.load_now(start)
	var axis := curve.sample_baked(4)-curve.sample_baked(0)
	driver.yaw = atan2(axis.x,axis.z)
	body.position = start+Vector3.UP*0.06
	body.rotation.y = driver.yaw
	body.velocity = Vector3.ZERO
	driver.speed = 0
	driver.bounce_velocity = Vector3.ZERO
	driver.boundary_message = ""
	body.reset_physics_interpolation()
	driver.update_drive_camera(1.0)
	driver.set_physics_process(true)
	for i in 30:
		await physics_frame
	var previous := body.position
	var peak := 0.0
	var gap := 0.0
	var air := 0
	var walls := 0
	var progress := 0.0
	var last := 0.0
	var name := label.md5_text().left(6)
	print("START ",name," ",label," ",body.position," length=",length)
	active = name
	times.clear()
	for frame in range(int(length*13)+360):
		var at := body.position
		peak = maxf(peak,absf(at.y-previous.y))
		if not body.is_on_floor():
			if air<12: print("AIR ",body.position," speed=",driver.speed)
			air += 1
		for j in body.get_slide_collision_count():
			var hit := body.get_slide_collision(j)
			if absf(hit.get_normal().y)<0.45:
				if walls < 2: print("CONTACT ",hit.get_collider().name," ",hit.get_position())
				walls += 1
		if absf(at.y-previous.y)>0.12: print("STEP ",at," from ",previous)
		previous = at
		at.y = 0
		progress = curve.get_closest_offset(at)
		gap = maxf(gap,curve.sample_baked(progress).distance_to(at))
		if progress >= length-2: break
		if frame%120==119:
			print("PROGRESS ",progress," ",body.position," ",driver.speed)
			if progress-last < 1:
				for index in body.get_slide_collision_count():
					var h := body.get_slide_collision(index)
					print("HELD ",h.get_collider().name," ",h.get_position()," ",h.get_normal())
				break
			last = progress
		if gap>8 or not driver.boundary_message.is_empty(): break
		var ahead := clampf(driver.speed*0.55,3.5,10)
		var vector := curve.sample_baked(progress+ahead)-at
		var error := wrapf(atan2(vector.x,vector.z)-driver.yaw,-PI,PI)
		var steer := clampf(-atan(2.0*driver.WHEELBASE*sin(error)/maxf(vector.length(),0.2))/.46,-1,1)
		for action in ["gas","brake","left","right"]: Input.action_release(action)
		Input.action_press("right" if steer>0 else "left",absf(steer))
		var limit := 22.0
		for distance in range(0,44,4):
			var near := curve.sample_baked(progress+distance)
			var mid := curve.sample_baked(progress+distance+5)
			var far := curve.sample_baked(progress+distance+10)
			if (mid-near).angle_to(far-mid) > .16:
				limit = minf(limit,sqrt(25.0+11.0*distance))
		if driver.speed < limit: Input.action_press("gas")
		elif driver.speed > limit+0.5: Input.action_press("brake",0.7)
		if folder and frame%4==0:
			root.get_texture().get_image().save_jpg(folder+"/%s_%05d.jpg"%[name,frame/4],0.93)
		await physics_frame
	active = ""
	for action in ["gas","brake","left","right"]: Input.action_release(action)
	times.sort()
	print("END ",name," ",progress,"/",length," peak=",peak," air=",air," walls=",walls," deviation=",gap," at ",body.position," reason=",driver.boundary_message," frames=",times.size()," p50=",times[int(times.size()*.5)] if times else 0," p95=",times[int(times.size()*.95)] if times else 0," max=",times[-1] if times else 0)
	if progress<length-2 or walls or peak>.12 or air or gap>4: failures+=1
