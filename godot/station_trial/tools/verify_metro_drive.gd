extends SceneTree

const NETWORK := preload("res://tools/metro_network.gd")

func _initialize() -> void:
	run.call_deferred()

func point(p: Array) -> Vector3:
	return Vector3(p[0],p[1],p[2])

func run() -> void:
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	var stream = world.get_node("GISLayers")
	for i in 10:
		await physics_frame
	driver.set_physics_process(false)
	# Check the original survey heights in one pass, without reloading all scenery.
	var streets := Node3D.new()
	world.add_child(streets)
	for entry in stream.cells:
		if entry.kind == "street" and not stream.resident_layer(entry.path):
			streets.add_child(load(entry.path).instantiate())
	await physics_frame
	await physics_frame
	var mismatches := 0
	for row in world.get_meta("free_drive_probes"):
		var at := point(row)
		var y: float = driver.road_height(at)
		if not is_finite(y) or absf(y-at.y) > .025:
			mismatches += 1
			if mismatches < 4:
				print("Base mismatch ",at," height=",y)
	print("Base probes=",world.get_meta("free_drive_probes").size()," mismatches=",mismatches)
	streets.queue_free()
	await physics_frame
	await physics_frame
	var count := 0
	var failures := []
	var seen := {}
	var samples := {}
	for w in NETWORK.ways:
		seen[int(w.id)] = true
		for i in range(1,w.pts.size()):
			var a := point(w.pts[i-1])
			var b := point(w.pts[i])
			var dir := Vector3(b.x-a.x,0,b.z-a.z).normalized()
			var steps := ceili(a.distance_to(b)/3.0)
			if int(w.id) == 601107595 and i == 2:
				samples["Richmond-Petersburg Turnpike"] = [a,dir]
			if steps > 20 and w.name in ["West Broad Street","Mayo Bridge","Manchester Bridge","East Main Street","West Cary Street","Richmond-Petersburg Turnpike","Robert E. Lee Memorial Bridge","East Broad Street"]:
				samples[w.name] = [a,dir]
			for j in range(steps+1):
				var at := a.lerp(b,float(j)/steps)
				driver.body.position = at
				count += 1
				if not driver.road_supports(at,dir):
					failures.append([w.id,w.name,str(at)])
	var original = JSON.parse_string(FileAccess.get_file_as_string("res://../../data/target_area_roads.json"))
	for w in original.ways:
		if not seen.has(int(w.id)):
			failures.append([w.id,"missing"])
	print("METRO probes=",count," failures=",failures.size()," examples=",failures.slice(0,5))
	FileAccess.open("res://../../outputs/metro_misses.json",FileAccess.WRITE).store_string(JSON.stringify(failures))
	var failed := failures.size() + mismatches
	for street in samples:
		var start: Vector3 = samples[street][0]
		var dir: Vector3 = samples[street][1]
		stream.load_now(start)
		driver.body.position = start + Vector3.UP*.06
		driver.body.velocity = Vector3.ZERO
		driver.yaw = atan2(dir.x,dir.z)
		driver.speed = 0
		driver.set_physics_process(true)
		Input.action_press("gas")
		for i in 300:
			await physics_frame
		Input.action_release("gas")
		driver.set_physics_process(false)
		var distance: float = (driver.body.position-start).dot(dir)
		print(street, " start=",start," meters=",distance," ",driver.boundary_message)
		if distance < 25 or not driver.body.is_on_floor():
			failed += 1
	quit(1 if failed else 0)
