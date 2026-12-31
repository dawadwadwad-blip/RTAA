extends SceneTree
## Independent road raycasts and an input-driven circuit through the real controller.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
var world: Node3D
var driver: Node
var stream: Node
var report := {"scene": SCENE, "offline_local_assets": false, "road_probes": 0}


func _initialize() -> void:
	verify.call_deferred()


func ticks(count: int) -> void:
	for index: int in range(count):
		await physics_frame


func release_controls() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func verify() -> void:
	var scene := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	if scene.is_empty():
		scene = SCENE
	report.scene = scene
	world = (load(scene) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await ticks(10)
	if not driver.initialized or not world.get_meta("offline_only", false):
		fail("The offline Free Drive truck did not initialize.")
		return
	if OS.get_environment("RVA_VERIFY_MODELED_ONLY") == "1":
		if not world.has_meta("modeled_site_targets"):
			fail("The test requires the offline modeled-site scene.")
			return
		if not verify_local_layers():
			return
		driver.set_physics_process(false)
		if await verify_modeled_sites():
			finish_report()
		return
	if stream.get("landmark_load_margin_m") != null and stream.landmark_load_margin_m > 0:
		if not stream.has_node("main_street_station"):
			fail("The starting street did not preload Main Street Station.")
			return
		report.station_preloaded_at_spawn = true
	print("Spawn: ", driver.body.position, " heading=", driver.heading(), " supported=", driver.road_supports(driver.body.position, driver.heading()))
	var start: Vector3 = driver.body.position
	Input.action_press("gas")
	await ticks(180)
	Input.action_release("gas")
	if start.distance_to(driver.body.position) < 12.0:
		fail("The starting lane could not be driven straight ahead: " + driver.boundary_message)
		return
	report.starting_lane_drive = true
	await driver.reset_spawn()
	await ticks(4)
	if not verify_local_layers():
		return
	driver.set_physics_process(false)
	var checked_facades := 0
	var checked_walls := 0
	for entry: Dictionary in stream.cells:
		if entry.kind != "facade":
			continue
		var detail: Node3D = stream.resident_layer(entry.path)
		if detail == null:
			var center: Vector2 = entry.bounds.get_center()
			stream.load_now(Vector3(center.x, 0, center.y))
			await ticks(3)
			detail = stream.resident_layer(entry.path)
		var file_id := str(entry.path).get_file().get_basename().trim_prefix("facade_")
		if detail == null or str(detail.get_meta("osm_id", "")).get_file() != file_id:
			fail("The offline façade layer did not stream: " + file_id)
			return
		for wall: Dictionary in detail.get_meta("wall_probes"):
			var point: Vector3 = wall.point
			var outward: Vector3 = wall.outward
			var query := PhysicsRayQueryParameters3D.create(point + outward * 0.35, point - outward * 0.08, 1)
			var hit := detail.get_world_3d().direct_space_state.intersect_ray(query)
			if hit.is_empty() or point.distance_to(hit.position) > 0.04:
				fail("Photo-reviewed façade is misaligned with its building shell: " + file_id + " at " + str(point))
				return
			checked_walls += 1
		checked_facades += 1
	var facade_checks: Dictionary = world.get_meta("free_drive_checks")
	if checked_facades != int(facade_checks.get("styled_facades", facade_checks.get("photo_reviewed_facades", 0))):
		fail("A photo-reviewed façade is missing from the offline scene.")
		return
	report.street_facades = checked_facades
	report.facade_wall_probes = checked_walls
	if float(world.get_meta("free_drive_checks").get("brick_crossing_m2", 0)) > 0:
		var corners: Array = stream.cells.filter(func(e: Dictionary) -> bool: return e.kind == "corner")
		if corners.size() != 1:
			fail("Expected one photo-reviewed Franklin corner.")
			return
		var center: Vector2 = corners[0].bounds.get_center()
		stream.load_now(Vector3(center.x, 0, center.y))
		await ticks(3)
		var corner := stream.get_node_or_null("FranklinCrossing")
		if corner == null or corner.get_meta("mapillary_images", []).size() != 2:
			fail("Franklin reference layer did not stream.")
			return
		var lamp_count := 0
		for child: Node3D in corner.get_children():
			if not str(child.name).contains("CornerLantern"):
				continue
			var p := child.global_position
			var ground_ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p - Vector3.UP, 1)
			var hit := world.get_world_3d().direct_space_state.intersect_ray(ground_ray)
			if is_finite(driver.road_height(p)) or hit.is_empty() or absf(p.y - hit.position.y - 0.27) > 0.05:
				fail("Franklin lantern is outside its raised sidewalk at " + str(p))
				return
			lamp_count += 1
		if lamp_count != 2:
			fail("Franklin crossing needs both curb lanterns.")
			return
		report.franklin_sidewalk_lanterns = lamp_count
		var trees := corner.find_children("SidewalkMaple*", "Node3D", false, false)
		if trees.size() != 5:
			fail("Expected five shared tree instances along the reviewed 18th Street block.")
			return
		for tree: Node3D in trees:
			if is_finite(driver.road_height(tree.global_position)):
				fail("A street tree was placed in the drivable lane.")
				return
		report.franklin_sidewalk_trees = trees.size()
		var local_materials := ["asphalt", "granite_setts", "red_paving", "warehouse_brick"]
		if int(world.get_meta("free_drive_checks").get("nineteenth_ramp_count", 0)) > 0:
			local_materials.append("sidewalk_concrete")
		for material_name: String in local_materials:
			var surface := load("res://assets/shockoe_materials/" + material_name + ".tres") as StandardMaterial3D
			if surface == null or surface.albedo_texture == null or surface.normal_texture == null or surface.roughness_texture == null:
				fail("Missing packaged material maps for " + material_name)
				return
		report.local_pbr_materials = local_materials.size()
	var probe_focus := Vector3(INF, INF, INF)
	for point: Array in world.get_meta("free_drive_probes"):
		var at := Vector3(point[0], point[1], point[2])
		if probe_focus.distance_to(at) > float(stream.load_radius_m) * 0.65:
			stream.load_now(at)
			probe_focus = at
			await ticks(3)
		var height: float = driver.road_height(at)
		if (not is_finite(height) or absf(height - at.y) > 0.025) and not matches_resurfaced_probe(at,height):
			fail("Missing or mismatched new road collision at " + str(at) + " actual=" + str(height))
			return
		report.road_probes += 1
	print("PASS: ", report.road_probes, " independent road probes match the saved terrain; all city layers are local.")
	if world.has_meta("modeled_site_targets") and not await verify_modeled_sites():
		return
	if world.has_meta("north22_studio") and not await verify_north22_studio():
		return
	if world.has_meta("free_drive_crossing") and not await drive_franklin_crossing():
		return
	if OS.get_environment("RVA_VERIFY_MAIN_JOIN") == "1" and not await verify_main_join():
		return
	if not await verify_interior_turns():
		return
	await driver.reset_spawn()
	driver.set_physics_process(true)
	await ticks(8)
	# An actual swept body must stop at a wall, then reverse away from it.
	var obstacle := StaticBody3D.new()
	obstacle.position = driver.body.position + driver.heading() * 6.0 + Vector3.UP * 1.5
	obstacle.rotation.y = driver.yaw
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12, 3, 0.3)
	collision.shape = box
	obstacle.add_child(collision)
	world.add_child(obstacle)
	await ticks(3)
	var before: Vector3 = driver.body.position
	Input.action_press("gas")
	await ticks(150)
	var stopped_distance: float = before.distance_to(driver.body.position)
	var stopped_position: Vector3 = driver.body.position
	await ticks(30)
	Input.action_release("gas")
	if stopped_distance > 4.5 or stopped_position.distance_to(driver.body.position) > 0.15:
		fail("The free-drive truck passed through the obstacle.")
		return
	Input.action_press("brake")
	await ticks(90)
	Input.action_release("brake")
	if (driver.body.position - stopped_position).dot(driver.heading()) > -1.0:
		fail("The truck could not reverse clear of the obstacle.")
		return
	obstacle.queue_free()
	await ticks(3)
	report.swept_collision_and_reverse = true
	await driver.reset_spawn()
	await ticks(8)
	var initial_layers: Array = stream.loaded_paths()
	var lap := await drive_perimeter()
	if lap.is_empty():
		return
	report.merge(lap)
	# A separate far viewpoint verifies the shared stream can retire starting layers.
	var retired := 0
	stream.load_now(Vector3(-1100, 30, -700))
	await ticks(4)
	for path: String in initial_layers:
		if path not in stream.loaded_paths():
			retired += 1
	if retired == 0:
		fail("The city stream did not retire any starting layers.")
		return
	report.retired_layers = retired
	Input.action_press("quality")
	await ticks(3)
	Input.action_release("quality")
	if driver.sun.shadow_enabled or not is_equal_approx(root.scaling_3d_scale, 0.75):
		fail("Free Drive did not switch to Low graphics.")
		return
	Input.action_press("retry")
	await ticks(9)
	Input.action_release("retry")
	if not driver.initialized or driver.speed != 0 or driver.checkpoint_index != 0:
		fail("Free Drive reset did not return to a loaded starting road.")
		return
	report.quality_and_reset = true
	finish_report()


func verify_local_layers() -> bool:
	if not world.find_children("*", "HTTPRequest", true, false).is_empty():
		fail("The offline scene unexpectedly contains an HTTP client.")
		return false
	for entry: Dictionary in stream.cells:
		if not str(entry.path).begins_with("res://") or not FileAccess.file_exists(entry.path):
			fail("The offline scene references an absent or external world layer.")
			return false
	report.offline_local_assets = true
	return true


func finish_report() -> void:
	report.passed = true
	var report_path := OS.get_environment("RVA_FREE_DRIVE_REPORT")
	if report_path.is_empty():
		report_path = ProjectSettings.globalize_path("res://../../outputs/richmond_free_drive/verification.json")
	var output := FileAccess.open(report_path, FileAccess.WRITE)
	if output != null:
		output.store_string(JSON.stringify(report, "  ") + "\n")
	print("PASS: ", JSON.stringify(report))
	quit()


func verify_north22_studio() -> bool:
	var manifest: Dictionary = world.get_meta("north22_studio")
	var entry: Dictionary = stream.cells.filter(func(row: Dictionary) -> bool: return row.path == manifest.layer_path)[0]
	var center: Vector2 = entry.bounds.get_center()
	stream.load_now(Vector3(center.x, 0, center.y))
	await ticks(3)
	var site: Node3D = stream.resident_layer(manifest.layer_path)
	if site == null or site.get_meta("street_address", "") != "200 North 22nd Street, Richmond, VA":
		fail("The offline North 22nd studio and tower did not stream.")
		return false
	var heights := {}
	for piece: MeshInstance3D in site.find_children("*", "MeshInstance3D", true, false):
		if piece.name in ["Child", "Savers"]:
			fail("The North 22nd studio still contains logo lettering.")
			return false
		var top := (piece.global_transform * piece.get_aabb()).end.y
		if str(piece.name).begins_with("ChildSavers studio"):
			heights.studio = top
		elif str(piece.name).begins_with("WRVA tower shell"):
			heights.tower = top
		if piece.name == &"200":
			heights.street_number = true
	if absf(heights.get("studio", 0) - 50.152) > 0.03 or absf(heights.get("tower", 0) - 68.626) > 0.03:
		fail("The installed studio or tower is at the wrong surveyed elevation: " + str(heights))
		return false
	report.north22_landmark = heights
	report.north22_landmark.logo_lettering = false
	return true


func drive_franklin_crossing() -> bool:
	var crossing: Dictionary = world.get_meta("free_drive_crossing")
	var center := Vector3(crossing.center_xz[0], 0, crossing.center_xz[1])
	var along := Vector3(crossing.forward_xz[0], 0, crossing.forward_xz[1]).normalized()
	var passes := 0
	var support_checks := 0
	for direction: float in [-1.0, 1.0]:
		var heading := along * direction
		var right := Vector3(-heading.z, 0, heading.x)
		var start := center - 11.0 * heading + 1.35 * right
		stream.load_now(start)
		await ticks(3)
		var height: float = driver.road_height(start)
		if not is_finite(height):
			fail("Missing starting lane for Franklin crossing.")
			return false
		driver.body.position = Vector3(start.x, height + 0.04, start.z)
		driver.yaw = atan2(heading.x, heading.z)
		driver.body.rotation.y = driver.yaw
		driver.body.velocity = Vector3.ZERO
		driver.speed = 0.0
		driver.set_physics_process(true)
		var progress := -11.0
		for tick in range(600):
			release_controls()
			if driver.speed < 4.0:
				Input.action_press("gas", 0.55)
			await ticks(1)
			var at: Vector3 = driver.body.position
			progress = (at - center).dot(heading)
			if not driver.road_supports(at, heading) or not driver.boundary_message.is_empty():
				fail("Lost wheel support on the Franklin crossing at " + str(at))
				return false
			support_checks += 1
			if progress >= 11.0:
				break
		release_controls()
		driver.set_physics_process(false)
		if progress < 11.0:
			fail("The Franklin crossing drive could not reach the other side.")
			return false
		passes += 1
	report.franklin_crossing_passes = passes
	report.franklin_crossing_four_wheel_checks = support_checks
	report.franklin_marking_setback_m = crossing.setback_m
	print("PASS: Franklin crossing driven both ways with ", support_checks, " four-wheel support checks.")
	var sedan := stream.find_child("ParkedSedan", true, false) as StaticBody3D
	if sedan != null:
		return await drive_past_sedan(sedan)
	return true


func drive_past_sedan(sedan: StaticBody3D) -> bool:
	var heading := -sedan.global_basis.x
	heading.y = 0
	heading = heading.normalized()
	var start := sedan.to_global(Vector3(11, 0, 2.57))
	var height: float = driver.road_height(start)
	if not is_finite(height):
		fail("Missing pavement alongside the parked sedan.")
		return false
	driver.body.position = Vector3(start.x, height + 0.04, start.z)
	driver.yaw = atan2(heading.x, heading.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.set_physics_process(true)
	Input.action_press("gas", 0.37)
	var clearance := INF
	for tick in range(400):
		await ticks(1)
		var at: Vector3 = driver.body.position
		var relative := sedan.to_local(at)
		if not driver.road_supports(at, heading) or not driver.boundary_message.is_empty():
			fail("Could not pass the Franklin sedan at " + str(at) + " " + driver.boundary_message)
			return false
		if absf(relative.x) <= 3.5:
			clearance = minf(clearance, absf(relative.z) - 0.905 - 0.86)
		if relative.x < -5.0:
			break
	release_controls()
	driver.set_physics_process(false)
	if sedan.to_local(driver.body.position).x >= -5.0 or not is_finite(clearance) or clearance < 0.25:
		fail("Parked sedan clearance was " + str(clearance) + " m.")
		return false
	report.parked_sedan_passing_clearance_m = snappedf(clearance, 0.01)
	report.parked_sedan_curb_gap_m = sedan.get_meta("curb_gap_m")
	print("PASS: Passed the parked sedan with ", report.parked_sedan_passing_clearance_m, " m clearance.")
	return true


func verify_main_join() -> bool:
	# These three positions cross the old-mesh join at the south end of 20th.
	var probes := [Vector3(-368.710293, 14.05, -59.089882),
		Vector3(-369.275880, 14.05, -59.535024), Vector3(-369.841341, 14.05, -59.980321)]
	stream.load_now(probes[1])
	await ticks(3)
	var exact_misses := 0
	for at: Vector3 in probes:
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3, at - Vector3.UP * 3, 2)
		if world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			exact_misses += 1
		var height: float = driver.road_height(at)
		if not is_finite(height) or absf(height - at.y) > 0.2:
			fail("Missing road support at the 20th/Main mesh join " + str(at))
			return false
	report.main_join_probes = probes.size()
	report.main_join_exact_ray_misses = exact_misses
	print("PASS: road support across the 20th/Main join, including ", exact_misses, " exact-ray misses.")
	return true


func verify_modeled_sites() -> bool:
	var targets: Array = world.get_meta("modeled_site_targets")
	var intersection_approach := Vector3(526,0,-382)
	stream.load_now(intersection_approach)
	await ticks(3)
	var models: Node = stream.get_node_or_null("North25thAndJeffersonModels")
	if models == null or models.get_child_count() != 6:
		fail("The six North 25th and Jefferson models did not stream beside the road.")
		return false
	var model_count := models.get_child_count()
	for model: Node in models.get_children():
		if model.find_children("*", "StaticBody3D", true, false).is_empty():
			fail("Missing building collision at " + str(model.get_meta("osm_id")))
			return false
	var focus := intersection_approach
	for target: Dictionary in targets:
		var at := Vector3(target.xz[0],0,target.xz[1])
		if focus.distance_to(at) > float(stream.load_radius_m)*.65:
			stream.load_now(at)
			focus = at
			await ticks(3)
		if not is_finite(driver.road_height(at)):
			fail("No road collision beside modeled site " + str(target.name))
			return false
	var route := {"name": "Jefferson Avenue from North 24th to the roundabout",
		"streets": ["Jefferson Avenue"],
		"nodes": ["49613067","13325152588","10301927479","13458924053",
			"8437473393","5863408041","3696237603","5515362668"]}
	var nodes := {}
	for node: Dictionary in driver.network.nodes:
		nodes[node.id] = Vector3(node.xz[0],0,node.xz[1])
	var points := PackedVector3Array()
	for index in route.nodes.size():
		var id: String = route.nodes[index]
		if not nodes.has(id) or (index > 0 and not permitted_leg(route.nodes[index-1], id)):
			fail("A permitted Jefferson Avenue approach leg is missing at " + id)
			return false
		points.append(nodes[id])
	var driven := await drive_interior_route(route, rounded_route(points))
	if driven.is_empty():
		return false
	report.modeled_site_access = {"road_targets": targets.size(), "intersection_models": model_count,
		"approach": driven}
	return true


func verify_interior_turns() -> bool:
	var maneuvers := [
		{"name": "Franklin to northbound 19th and Grace",
			"nodes": ["13809690644", "14363684008", "49616199", "14363684007", "8451483116",
				"7068945759", "49616201", "7681771411"],
			"streets": ["East Franklin Street", "North 19th Street", "East Grace Street"]},
		{"name": "Grace to southbound 20th and Main",
			"nodes": ["7681771411", "11650719655", "49624344", "11650719648", "14363684030",
				"49619592", "11650897711", "3304709789", "3696205888", "11650897703", "49615890",
				"13327228131"],
			"streets": ["East Grace Street", "North 20th Street", "East Main Street"]},
	]
	var coverage: Dictionary = world.get_meta("neighborhood_coverage", {})
	if int(coverage.get("added_edges", 0)) > 0:
		maneuvers.append_array([
			{"name": "Church Hill: 22nd and Grace via 24th to Broad",
				"nodes": ["49612660", "7301945747", "9855932445", "49624346", "11644512101",
					"11585351318", "49613059", "11585351319", "3304709787", "11436135930",
					"9785880011", "11436135929", "7248985270", "11507892302", "49631207"],
				"streets": ["East Grace Street", "North 24th Street", "East Broad Street"]},
			{"name": "Shockoe Bottom: Cary to Main via 23rd",
				"nodes": ["49611313", "12045106788", "7691184482", "12070974430", "49611315",
					"12070974429", "9789050208", "12070974414", "49611317", "12070974417",
					"12070974462", "12070974454", "12070974452", "49611318", "12070974451",
					"2724407657", "7681771341", "12042926213", "49615888"],
				"streets": ["East Cary Street", "South 23rd Street"]},
		])
	report.interior_drives = []
	var nodes := {}
	for node: Dictionary in driver.network.nodes:
		nodes[node.id] = Vector3(node.xz[0], 0, node.xz[1])
	for route: Dictionary in maneuvers:
		var points := PackedVector3Array()
		for i in range(route.nodes.size()):
			var id: String = route.nodes[i]
			if not nodes.has(id) or (i > 0 and not permitted_leg(route.nodes[i - 1], id)):
				fail("Unmapped or prohibited link on " + route.name + " at " + id)
				return false
			points.append(nodes[id])
		var drive := await drive_interior_route(route, rounded_route(points))
		if drive.is_empty():
			return false
		report.interior_drives.append(drive)
	return true


func permitted_leg(start: String, finish: String) -> bool:
	for edge: Dictionary in driver.network.edges:
		if (edge.a == start and edge.b == finish and edge.forward) or (
			edge.b == start and edge.a == finish and edge.backward):
			return true
	return false


func rounded_route(points: PackedVector3Array) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.45
	curve.add_point(points[0])
	for i in range(1, points.size() - 1):
		var at := points[i]
		var incoming := at - points[i - 1]
		var outgoing := points[i + 1] - at
		if incoming.normalized().dot(outgoing.normalized()) > 0.91:
			curve.add_point(at)
			continue
		var lead := at - incoming.normalized() * minf(5.0, incoming.length() * 0.8)
		var tail := at + outgoing.normalized() * minf(5.0, outgoing.length() * 0.8)
		for step in range(9):
			var t := float(step) / 8.0
			curve.add_point(lead.lerp(at, t).lerp(at.lerp(tail, t), t))
	curve.add_point(points[-1])
	return curve


func drive_interior_route(route: Dictionary, curve: Curve3D) -> Dictionary:
	driver.set_physics_process(false)
	var start := curve.sample_baked(0)
	var heading := (curve.sample_baked(2.0) - start).normalized()
	stream.load_now(start)
	await ticks(3)
	var height: float = driver.road_height(start)
	if not is_finite(height):
		fail("Missing pavement at start of " + route.name)
		return {}
	driver.body.position = Vector3(start.x, height + 0.04, start.z)
	driver.yaw = atan2(heading.x, heading.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.set_physics_process(true)
	var length := curve.get_baked_length()
	var street_index := 0
	var clearance := INF
	var tick_limit := maxi(4800, ceili(length / 2.5 * 60.0) + 600)
	for tick in range(tick_limit):
		var at: Vector3 = driver.body.position
		var offset := curve.get_closest_offset(Vector3(at.x, 0, at.z))
		if street_index < route.streets.size() and driver.last_road == route.streets[street_index]:
			street_index += 1
		if not driver.road_supports(at, driver.heading()) or not driver.boundary_message.is_empty():
			fail("Lost wheel support on " + route.name + " at " + str(at) + " " + driver.boundary_message)
			return {}
		if tick % 15 == 0:
			clearance = minf(clearance, side_clearance(at, driver.heading()))
		if offset >= length - 2.5 and street_index == route.streets.size():
			release_controls()
			driver.set_physics_process(false)
			print("PASS: ", route.name, " drove ", snappedf(offset, 0.01), " m.")
			return {"name": route.name, "distance_m": snappedf(offset, 0.01),
				"sampled_clearance_m": snappedf(clearance, 0.01), "wheel_checks": tick + 1,
				"finished_xz_m": [at.x, at.z]}
		drive_toward(curve.sample_baked(minf(offset + 5.5, length)), Vector3(at.x, 0, at.z))
		await ticks(1)
	fail("The interior route did not reach its destination: " + route.name + " at " + str(driver.body.position))
	return {}


func side_clearance(at: Vector3, heading: Vector3) -> float:
	var right := Vector3(-heading.z, 0, heading.x)
	var clearance := 5.0
	for sign_value: float in [-1.0, 1.0]:
		var side := right * sign_value
		for step in range(4, 21):
			var offset := step * 0.25
			if not is_finite(driver.road_height(at + side * offset)):
				clearance = minf(clearance, offset - 0.25)
				break
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.8,
			at + Vector3.UP * 0.8 + side * 5.0, 1)
		var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			clearance = minf(clearance, at.distance_to(hit.position - Vector3.UP * 0.8))
	return clearance - 0.86


func drive_toward(target: Vector3, at: Vector3) -> void:
	release_controls()
	var delta := target - at
	var desired := atan2(delta.x, delta.z)
	var error := wrapf(desired - float(driver.yaw), -PI, PI)
	var wheel := atan(2.0 * float(driver.WHEELBASE) * sin(error) / 5.5)
	var steer := clampf(-wheel / 0.46, -1, 1)
	Input.action_press("right" if steer > 0 else "left", absf(steer))
	var goal := 3.2 if absf(error) > 0.25 else 5.5
	if driver.speed < goal:
		Input.action_press("gas")
	elif driver.speed > goal + 0.1:
		Input.action_press("brake", 0.3)


func drive_perimeter(stop_after_m := 0.0) -> Dictionary:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for xz: Array in driver.network.circuit_xz:
		curve.add_point(Vector3(xz[0], 0, xz[1]))
	var length := curve.get_baked_length()
	var last_offset := curve.get_closest_offset(Vector3(driver.body.position.x, 0, driver.body.position.z))
	var travel := 0.0
	var elapsed := 0
	var held := 0
	var last_position: Vector3 = driver.body.position
	while elapsed < 30000 and driver.completed_laps == 0:
		var at := Vector3(driver.body.position.x, 0, driver.body.position.z)
		var offset := curve.get_closest_offset(at)
		var change := offset - last_offset
		if change < -length * 0.5:
			change += length
		if change > length * 0.5:
			change -= length
		travel += change
		last_offset = offset
		if stop_after_m > 0.0 and travel >= stop_after_m:
			break
		drive_toward(curve.sample_baked(fmod(offset + 5.5, length)), at)
		await ticks(1)
		elapsed += 1
		if driver.body.position.distance_to(last_position) < 0.001:
			held += 1
		else:
			held = 0
		last_position = driver.body.position
		if held > 240:
			for index: int in range(driver.body.get_slide_collision_count()):
				var hit: KinematicCollision3D = driver.body.get_slide_collision(index)
				print("Blocking collider: ", hit.get_collider().get_path(), " at ", hit.get_position(), " normal ", hit.get_normal())
			fail("The loop drive stopped at " + str(driver.body.position) + " on " + driver.last_road + ": " + driver.boundary_message)
			return {}
		if not driver.body.position.is_finite() or driver.body.position.y < -10:
			fail("The free-drive truck fell through the city.")
			return {}
		if elapsed % 3600 == 0:
			print("Drive progress: ", roundi(travel), " m, ", driver.last_road, ", corner ", driver.checkpoint_index)
	release_controls()
	var reached_target: bool = travel >= stop_after_m if stop_after_m > 0.0 else (
			driver.completed_laps == 1 and travel >= length - 45)
	if not reached_target:
		fail("The input-driven loop was not completed; travelled " + str(travel))
		return {}
	return {"loop_distance_m": snappedf(travel, 0.01),
		"simulated_seconds": snappedf(float(elapsed) / Engine.physics_ticks_per_second, 0.01),
		"completed_laps": driver.completed_laps}


func fail(message: String) -> void:
	release_controls()
	push_error(message)
	quit(1)
# North 26th was resurfaced after the independent drape probes were cooked.
# Require both the saved base and a visible matching road on top of it.
var overlay_probes := 0
var overlay_faces := PackedVector3Array()
func matches_resurfaced_probe(at:Vector3, actual:float) -> bool:
	if not is_finite(actual) or actual <= at.y: return false
	var surface := world.get_node_or_null("FreeDrive/ChurchHill/North26Surface")
	if surface == null:return false
	var ray := PhysicsRayQueryParameters3D.create(Vector3(at.x,150,at.z),Vector3(at.x,-50,at.z),2)
	var space := world.get_world_3d().direct_space_state
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.collider.get_parent()!=surface:return false
	ray.exclude=[hit.rid]
	var base := space.intersect_ray(ray)
	if base.is_empty() or absf(base.position.y-at.y)>0.025:return false
	if overlay_faces.is_empty():
		var road := surface.get_child(0) as MeshInstance3D
		if road==null or not road.is_visible_in_tree():return false
		overlay_faces=road.global_transform * road.mesh.get_faces()
	for i in range(0,overlay_faces.size(),3):
		var v=Geometry3D.segment_intersects_triangle(ray.from,ray.to,overlay_faces[i],overlay_faces[i+1],overlay_faces[i+2])
		if v!=null and absf(v.y-actual)<=0.025:
			overlay_probes+=1
			return true
	return false
