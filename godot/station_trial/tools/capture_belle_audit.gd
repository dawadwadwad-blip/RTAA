extends SceneTree
## Matched before/after screenshot capture + live production-controller walkthrough audit
## for Belle Isle. Saves PNGs to --out=<dir>.

const WIDTH := 377
const DEPTH := 233

var out_dir := ""
var do_walk := false
var world: Node
var d: Node
var r: Node

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.substr(6)
		elif arg == "--walk":
			do_walk = true
	if out_dir.is_empty():
		out_dir = "res://../../outputs/belle-audit"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()

func wait_frames(n: int) -> void:
	for i in n:
		await process_frame

func snap(cam: Camera3D, pos: Vector3, look: Vector3, filename: String, fov: float = 60.0) -> void:
	cam.fov = fov
	cam.global_position = pos
	cam.look_at(look, Vector3.UP)
	cam.current = true
	await wait_frames(4)
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		var path := out_dir.path_join(filename)
		var err := img.save_png(path)
		print("SAVED ", path, " err=", err, " size=", img.get_size())
	else:
		print("FAILED ", filename)

func run() -> void:
	world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	d = world.get_node("FreeDrive")
	d.campaign_path = "user://belle_audit_only.json"
	root.add_child(world)
	await d.session_ready
	r = d.river
	var bi = r.crossing
	d.survey_stream.load_now(Vector3(-2780, 14, 150))
	for k in 10:
		await physics_frame

	var cam := Camera3D.new()
	cam.far = 2500.0
	cam.near = 0.2
	root.add_child(cam)

	# 1. Aerial overview (North is -Z, East is +X)
	await snap(cam, Vector3(-2800, 560, 160), Vector3(-2800, 12, 130), "01_aerial_overview.png", 62.0)

	# 2. Pedestrian bridge beneath Lee Bridge looking south
	await snap(cam, Vector3(-2448, 22.4, -340), Vector3(-2500, 19.6, -135), "02_lee_bridge_deck.png", 64.0)

	# 3. South ramp of pedestrian bridge joining island trail (-2543, 13.12, -58)
	await snap(cam, Vector3(-2528, 15.6, -50), Vector3(-2552, 13.0, -61), "03_bridge_island_join.png", 62.0)

	# 4. Quarry boardwalk west entry (checking deck/terrain seam & railings)
	d.survey_stream.load_now(Vector3(-3110, 17, 255))
	await wait_frames(4)
	await snap(cam, Vector3(-3122.0, 19.3, 250.5), Vector3(-3111.0, 17.4, 260.0), "04_quarry_boardwalk_west.png", 60.0)

	# 5. Quarry boardwalk overlook facing pond cliff wall
	await snap(cam, Vector3(-3103.5, 19.2, 260.5), Vector3(-3075.0, 17.5, 290.0), "05_quarry_overlook.png", 64.0)

	# 6. South truss bridge + Dry Rocks + south bank ruins zone
	d.survey_stream.load_now(Vector3(-2810, 15, 390))
	await wait_frames(4)
	await snap(cam, Vector3(-2822.0, 20.5, 368.0), Vector3(-2786.0, 14.5, 338.0), "06_south_bridge_dry_rocks.png", 62.0)

	# 7. East quarry boardwalk entry (checking +0.20m lip & missing pilings)
	await snap(cam, Vector3(-3086.0, 19.1, 223.5), Vector3(-3076.0, 17.2, 236.0), "07_quarry_boardwalk_east.png", 60.0)

	if do_walk:
		await run_uninterrupted_walk(bi)

	cam.queue_free()
	quit()

func walk_to(target: Vector3, label: String, max_frames: int = 2400) -> bool:
	Input.action_press("gas")
	var arrived := false
	for j in max_frames:
		var diff: Vector3 = target - d.walker.position
		if Vector2(diff.x, diff.z).length() < 0.85:
			arrived = true
			break
		d.walk_yaw = atan2(diff.x, diff.z)
		await physics_frame
		if d.walker.position.y < 9.5:
			Input.action_release("gas")
			print("WALK_FAIL ", label, " fell_into_water at ", d.walker.position)
			return false
	Input.action_release("gas")
	if not arrived:
		print("WALK_FAIL ", label, " timeout at ", d.walker.position, " -> target ", target)
		return false
	print("WALK_OK ", label, " at ", d.walker.position)
	return true

func run_uninterrupted_walk(bi) -> void:
	print("=== UNINTERRUPTED WALKTHROUGH START ===")
	var start_pt: Vector3 = bi.trail[0]
	d.survey_stream.load_now(start_pt)
	for k in 5:
		await physics_frame
	d.on_foot = true
	d.walker.step_out(start_pt + Vector3.UP * 0.13, PI * 0.5)
	d.update_walk_camera()
	var ok := true
	# Leg A: Pedestrian bridge north -> south ramp
	for i in range(1, bi.trail.size()):
		if not await walk_to(bi.trail[i], "bridge_%d" % i):
			ok = false
			break
	# Leg B: Island north loop trail -> Quarry west entry
	if ok:
		for i in range(1, bi.Profile.LOOP.size()):
			var pt = bi.Profile.LOOP[i]
			if not await walk_to(Vector3(pt[0], pt[1], pt[2]), "loop_%d" % i):
				ok = false
				break
	# Leg C: Approach and cross Quarry Boardwalk west -> overlook -> east
	if ok:
		var qwalk = bi.get_node("QuarrySpring/QuarryWalk")
		var qpts := [
			Vector3(0, 0, 0),
			Vector3(0, 0, 15),
			Vector3(22, 0, 15),
			Vector3(22, 0, 19),
			Vector3(22, 0, 15),
			Vector3(44, 0, 15),
			Vector3(44, 0, 0),
		]
		for qi in qpts.size():
			var wp: Vector3 = qwalk.to_global(qpts[qi])
			if not await walk_to(wp, "quarry_%d" % qi):
				ok = false
				break
	# Leg D: Legal in-game kayak landing on Belle Isle north shore (~x=-2550, z=-79)
	if ok:
		var land_target := Vector3(-2550.0, bi.ground(-2550.0, -79.0), -79.0)
		# Walk back via east loop waypoints to the north shore landing
		var back_pts := [
			Vector3(-3034.28, bi.ground(-3034.28, 192.19), 192.19),
			Vector3(-2905.30, bi.ground(-2905.30, 107.48), 107.48),
			Vector3(-2719.49, bi.ground(-2719.49, 33.32), 33.32),
			Vector3(-2625.03, bi.ground(-2625.03, 32.49), 32.49),
			Vector3(-2573.0, bi.ground(-2573.0, -39.0), -39.0),
			Vector3(-2543.05, bi.ground(-2543.05, -58.09), -58.09),
			land_target,
		]
		for bi_i in back_pts.size():
			if not await walk_to(back_pts[bi_i], "to_kayak_%d" % bi_i):
				ok = false
				break
	print("=== UNINTERRUPTED WALKTHROUGH ", "PASS" if ok else "FAIL", " ===")
