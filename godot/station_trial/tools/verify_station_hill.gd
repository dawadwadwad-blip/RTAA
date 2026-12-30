extends "res://tools/verify_free_drive.gd"

func verify() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await driver.session_ready
	if not verify_local_layers(): return
	report.erase("road_probes")
	var route := {"name":"Station to Church Hill","streets":["East Main Street","North 21st Street","East Broad Street"]}
	var points := PackedVector3Array([
		Vector3(-746,0,-334.8),Vector3(-698.6,0,-296.8),Vector3(-615.9,0,-230.6),
		Vector3(-540.4,0,-169.9),Vector3(-461.5,0,-106.8),Vector3(-382.6,0,-43.3),
		Vector3(-303.3,0,20.3),Vector3(-232.2,0,-67.6),Vector3(-150.3,0,-168.8),
		Vector3(-75,0,-263.6),Vector3(82.1,0,-136.4)])
	for pass_name in ["first","repeat"]:
		var result := await drive_interior_route(route,rounded_route(points))
		if result.is_empty(): return
		report[pass_name] = result
	finish_report()
