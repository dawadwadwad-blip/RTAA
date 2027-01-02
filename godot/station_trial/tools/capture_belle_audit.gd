extends SceneTree
## Matched before/after screenshot capture + uninterrupted production-controller
## Belle Isle walkthrough in GL Compatibility.
## Screenshots: --out=<dir>
## Walkthrough: --walk (with optional --clip=<frame dir> and --clip-stride=N)
## Headless route check: --check (no screenshots or frames)

const Profile = preload("res://belle_profile.gd")
const DRY = preload("res://dry_rocks.gd")

var out_dir := ""
var clip_dir := ""
var clip_stride := 1
var do_walk := false
var do_check := false
var world: Node
var d: Node
var r: Node
var rec: Node
var zones := {}
var zone_stats := {}
var zone_overlaps := {}
var fall_start := 0
var global_stats := {}
var last_cam_pos := Vector3.ZERO
var last_cam_dist := 0.0
var last_walker_y := 0.0
var last_sample_ok := false
var failed := false
var failure_label := ""

class Recorder extends Node:
	var target: Viewport
	var dir := ""
	var index := 0
	var active := false
	var stride := 1
	var counter := 0
	func _process(_delta: float) -> void:
		if not active or target == null:
			return
		counter += 1
		if stride > 1 and counter % stride != 0:
			return
		var img := target.get_texture().get_image()
		if img != null and not img.is_empty():
			img.save_jpg("%s/frame_%05d.jpg" % [dir, index], 0.84)
			index += 1

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.substr(6)
		elif arg.begins_with("--clip="):
			clip_dir = arg.substr(7)
		elif arg.begins_with("--clip-stride="):
			clip_stride = maxi(1, int(arg.substr(14)))
		elif arg == "--walk":
			do_walk = true
		elif arg == "--check":
			do_check = true
	if out_dir.is_empty():
		out_dir = "res://../../outputs/belle-audit"
	if not do_check:
		DirAccess.make_dir_recursive_absolute(out_dir)
	if not clip_dir.is_empty():
		if not clip_dir.ends_with("/"):
			clip_dir += "/"
		DirAccess.make_dir_recursive_absolute(clip_dir)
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

	if not do_check:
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
		cam.queue_free()
		await process_frame
		d.camera.current = true

	if do_walk or do_check:
		await run_walkthrough(bi)

	if do_walk or do_check:
		print("=== WALKTHROUGH ", "FAIL" if failed else "PASS", " ===")
	quit(1 if failed else 0)

func init_stats() -> void:
	global_stats = {
		"frames": 0, "game_frames": 0, "falls": 0, "min_floor_y": 999.0,
		"max_y_step": 0.0, "max_air_run": 0, "min_cam_dist": 999.0,
		"cam_snag_events": [], "overlap_hits": 0, "route_m": 0.0,
	}
	last_cam_pos = d.camera.global_position if d.camera != null else Vector3.ZERO
	last_walker_y = d.walker.global_position.y
	last_sample_ok = false
	failed = false
	failure_label = ""

func register_zone(name: String, center: Vector3, radius: float) -> void:
	zones[name] = {"center": center, "radius": radius}
	zone_stats[name] = {
		"frames": 0, "falls": 0, "min_floor_y": 999.0, "max_y_step": 0.0,
		"max_air_run": 0, "air_run": 0, "min_cam_dist": 999.0, "cam_snags": 0,
	}
	zone_overlaps[name] = 0

func sample_frame(label: String) -> void:
	if failed or not d.on_foot or r.afloat or r.inflation > 0.0:
		last_sample_ok = false
		return
	var wp: Vector3 = d.walker.global_position
	var cam_dist: float = d.camera.global_position.distance_to(wp + Vector3.UP * 1.40)
	global_stats.frames += 1
	global_stats.game_frames = Engine.get_physics_frames()
	if wp.y < 9.5:
		global_stats.falls += 1
	if wp.y < global_stats.min_floor_y:
		global_stats.min_floor_y = wp.y
	var dy: float = absf(wp.y - last_walker_y) if last_sample_ok else 0.0
	if dy > global_stats.max_y_step:
		global_stats.max_y_step = dy
		if dy > 0.35:
			print("STEP_JUMP frame=", Engine.get_physics_frames(), " dy=", snapped(dy, 0.001), " at ", wp, " label=", label)
	var on_floor: bool = d.walker.is_on_floor()
	if not on_floor:
		global_stats.max_air_run = maxi(global_stats.max_air_run, int(global_stats.get("air_run", 0)) + 1)
		global_stats["air_run"] = int(global_stats.get("air_run", 0)) + 1
	else:
		global_stats["air_run"] = 0
	if cam_dist < global_stats.min_cam_dist:
		global_stats.min_cam_dist = cam_dist
	var pulled_in: bool = cam_dist < 3.0 or (last_sample_ok and cam_dist < last_cam_dist - 0.6)
	if pulled_in:
		var arr: Array = global_stats.cam_snag_events
		if arr.size() < 20:
			arr.append({"frame": Engine.get_physics_frames(), "dist": snapped(cam_dist, 0.01), "prev": snapped(last_cam_dist, 0.01), "at": wp, "label": label})
	if cam_dist < 1.25:
		global_stats["cam_close"] = int(global_stats.get("cam_close", 0)) + 1
	# Apron / join overlap probe against boardwalk and pavement solids (layer 8).
	var zone_name := ""
	for name in zones:
		var z: Dictionary = zones[name]
		if Vector2(wp.x - z.center.x, wp.z - z.center.z).length() <= float(z.radius) and absf(wp.y - z.center.y) < 3.0:
			zone_name = name
			break
	if not zone_name.is_empty():
		var zs: Dictionary = zone_stats[zone_name]
		zs.frames += 1
		if wp.y < 9.5:
			zs.falls += 1
		if wp.y < zs.min_floor_y:
			zs.min_floor_y = wp.y
		if dy > zs.max_y_step:
			zs.max_y_step = dy
		if not on_floor:
			zs.air_run += 1
			zs.max_air_run = maxi(zs.max_air_run, zs.air_run)
		else:
			zs.air_run = 0
		if cam_dist < zs.min_cam_dist:
			zs.min_cam_dist = cam_dist
		if pulled_in:
			zs.cam_snags += 1
		if Engine.get_physics_frames() % 2 == 0:
			var shape := CapsuleShape3D.new()
			shape.radius = 0.21
			shape.height = 1.45
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = shape
			q.collision_mask = 8
			q.transform = Transform3D(Basis.IDENTITY, wp + Vector3.UP * 1.0)
			var hits: Array = d.get_world_3d().direct_space_state.intersect_shape(q, 4)
			if not hits.is_empty():
				zone_overlaps[zone_name] += 1
				global_stats.overlap_hits = int(global_stats.get("overlap_hits", 0)) + 1
	last_cam_pos = d.camera.global_position
	last_cam_dist = cam_dist
	last_walker_y = wp.y
	last_sample_ok = true

func fail(msg: String) -> void:
	failed = true
	failure_label = msg
	print("WALK_FAIL ", msg)

func press_kayak(sample_label := "") -> void:
	Input.action_press("kayak")
	await physics_frame
	if not sample_label.is_empty():
		sample_frame(sample_label)
	Input.action_release("kayak")
	await physics_frame
	if not sample_label.is_empty():
		sample_frame(sample_label)

func wait_physics(n: int, label: String) -> void:
	for i in n:
		await physics_frame
		sample_frame(label)

func build_walkthrough_route(bi) -> Array:
	var pts: Array = []
	var walk = bi.get_node("QuarrySpring/QuarryWalk")
	var rocks = bi.dry_rocks
	# A. Lee Bridge pedestrian connection, north bank to island ramp.
	for p in bi.trail:
		pts.append(p)
	# B. Island north loop trail to quarry west entry (LOOP[30]).
	for i in range(1, 31):
		var pt = Profile.LOOP[i]
		pts.append(Vector3(pt[0], pt[1], pt[2]))
	# C. Quarry boardwalk west entry -> overlook -> east entry, including both aprons.
	for local in walk.ROUTE:
		pts.append(walk.to_global(local))
	# D. Back along island loop from east entry to LOOP[3] (-2625, 32).
	for i in range(28, 2, -1):
		var pt = Profile.LOOP[i]
		pts.append(Vector3(pt[0], pt[1], pt[2]))
	# E. South trails: way 294875025 reversed, then way 76227377 reversed, to south bridge north end.
	var w294: Array = Profile.TRACKS[294875025].duplicate()
	w294.reverse()
	for pt in w294:
		pts.append(Vector3(pt[0], bi.ground(pt[0], pt[1]) + 0.05, pt[1]))
	var w762: Array = Profile.TRACKS[76227377].duplicate()
	w762.reverse()
	for pt in w762:
		pts.append(Vector3(pt[0], bi.ground(pt[0], pt[1]) + 0.05, pt[1]))
	# F. South truss bridge, island end to south bank end.
	for i in 9:
		pts.append(rocks.START.lerp(rocks.END, i / 8.0))
	# G. Return across the south truss bridge.
	for i in range(1, 9):
		pts.append(rocks.END.lerp(rocks.START, i / 8.0))
	# H. Back along south trails to LOOP[3].
	for pt in Profile.TRACKS[76227377]:
		pts.append(Vector3(pt[0], bi.ground(pt[0], pt[1]) + 0.05, pt[1]))
	for pt in Profile.TRACKS[294875025]:
		pts.append(Vector3(pt[0], bi.ground(pt[0], pt[1]) + 0.05, pt[1]))
	# I. Island loop from LOOP[3] back to bridge join LOOP[0].
	for i in range(2, -1, -1):
		var pt = Profile.LOOP[i]
		pts.append(Vector3(pt[0], pt[1], pt[2]))
	# J. North shore kayak landing on Belle Isle.
	pts.append(Vector3(-2550.0, 10.40, -90.25))
	return pts

func filter_route(pts: Array, min_step := 0.55) -> Array:
	var out: Array = []
	for p in pts:
		if out.is_empty():
			out.append(p)
			continue
		var prev: Vector3 = out[-1]
		if Vector2(p.x - prev.x, p.z - prev.z).length() >= min_step:
			out.append(p)
	# Keep exact final landing point.
	var final_pt: Vector3 = pts[-1]
	if out[-1].distance_to(final_pt) > 0.01:
		out.append(final_pt)
	return out

func follow_route(pts: Array, label: String, radius := 0.62, max_frames := 2200) -> bool:
	var total := pts.size()
	for idx in range(pts.size()):
		if failed:
			return false
		var target: Vector3 = pts[idx]
		var diff: Vector3 = target - d.walker.global_position
		if Vector2(diff.x, diff.z).length() < radius:
			continue
		Input.action_press("gas")
		var arrived := false
		for j in max_frames:
			diff = target - d.walker.global_position
			if Vector2(diff.x, diff.z).length() < radius:
				arrived = true
				break
			var want_yaw := atan2(diff.x, diff.z)
			d.walk_yaw = rotate_toward(d.walk_yaw, want_yaw, 0.18)
			await physics_frame
			sample_frame(label)
			if d.walker.position.y < 9.5 or d.walker.fall_through_count > fall_start:
				fail("%s fell at %s heading to waypoint %d/%d %s" % [label, str(d.walker.global_position), idx, total, str(target)])
				break
		Input.action_release("gas")
		if not arrived:
			fail("%s blocked at %s heading to waypoint %d/%d %s" % [label, str(d.walker.global_position), idx, total, str(target)])
			return false
		if idx % 8 == 0 or idx == total - 1:
			print("WALK_OK ", label, " ", idx, "/", total, " ", d.walker.global_position)
	return true

func walk_to_point(target: Vector3, label: String, radius := 0.62, max_frames := 2400) -> bool:
	return await follow_route([target], label, radius, max_frames)

func kayak_landing_sequence(bi, landing_pt: Vector3) -> bool:
	var rocks = bi.dry_rocks
	print("KAYAK_SEQ start at ", d.walker.global_position, " status=", d.status.text, " interaction=", d.interaction_message)
	if not await walk_to_point(landing_pt, "to_landing", 0.7):
		return false
	await wait_physics(4, "at_landing")
	print("KAYAK_SEQ shore status=", d.status.text, " interaction=", d.interaction_message, " shore=", r.shore_info(d.walker.global_position))
	# Unpack kayak from the island shore through the production K interaction.
	await press_kayak("unpack")
	var afloat := false
	for j in 180:
		await physics_frame
		sample_frame("inflate")
		if r.afloat:
			afloat = true
			break
	if not afloat:
		fail("kayak failed to launch from island shore: status=%s interaction=%s" % [d.status.text, d.interaction_message])
		return false
	print("KAYAK_SEQ afloat at ", r.boat.position, " status=", d.status.text)
	# Paddle out away from the island, then turn the stroke back toward shore.
	Input.action_press("brake")
	await wait_physics(48, "paddle_out")
	Input.action_release("brake")
	var out_pos: Vector3 = r.boat.position
	print("KAYAK_SEQ paddled out to ", out_pos, " status=", d.status.text)
	Input.action_press("gas")
	var landable := false
	for j in 420:
		await physics_frame
		sample_frame("paddle_in")
		if d.status.text.contains("Land on shore"):
			landable = true
			break
		if Input.get_action_strength("gas") <= 0.0:
			break
	Input.action_release("gas")
	if not landable and not d.status.text.contains("Land on shore"):
		fail("kayak could not reach a landable shore: status=%s pos=%s" % [d.status.text, str(r.boat.position)])
		return false
	await wait_physics(3, "paddle_in")
	var before_land: Vector3 = r.boat.position
	await press_kayak("land")
	await wait_physics(20, "land_settle")
	if r.afloat or not r.beached:
		fail("kayak landing did not beach: afloat=%s beached=%s status=%s" % [str(r.afloat), str(r.beached), d.status.text])
		return false
	if not d.walker.is_on_floor() or d.walker.fall_through_count > fall_start:
		fail("Wilson did not stand after kayak landing at %s" % str(d.walker.global_position))
		return false
	print("KAYAK_SEQ landed from ", before_land, " walker=", d.walker.global_position, " boat=", r.boat.position, " beach_land=", r.beach_land_pos)
	# Walk away from the beached kayak and confirm the distant marker.
	var away_target: Vector3 = r.beach_land_pos + Vector3(0.0, 0.0, 16.0)
	if not await walk_to_point(away_target, "walk_away", 1.0, 1200):
		return false
	await wait_physics(20, "walk_away")
	var away_dist: float = Vector2(d.walker.global_position.x - r.beach_land_pos.x, d.walker.global_position.z - r.beach_land_pos.z).length()
	if away_dist <= 3.2 or not d.river.marker.text.contains("KAYAK BEACHED"):
		fail("beached kayak marker/walk-away failed: dist=%.2f marker=%s" % [away_dist, d.river.marker.text])
		return false
	print("KAYAK_SEQ walked away dist=%.2f marker=%s" % [away_dist, d.river.marker.text])
	# K away from the kayak must not spawn or move a second kayak.
	var beached_pos: Vector3 = r.boat.position
	await press_kayak("kayak_away")
	if r.afloat or not r.beached or r.boat.position.distance_to(beached_pos) > 0.05:
		fail("K away from kayak changed the beached kayak")
		return false
	# Return to the same kayak and reboard with K.
	if not await walk_to_point(r.beach_land_pos, "return_to_kayak", 1.2, 1400):
		return false
	await wait_physics(8, "at_kayak")
	print("KAYAK_SEQ returned dist=%.2f interaction=%s" % [Vector2(d.walker.global_position.x - r.beach_land_pos.x, d.walker.global_position.z - r.beach_land_pos.z).length(), d.interaction_message])
	await press_kayak("reboard")
	await wait_physics(8, "reboard_settle")
	if not r.afloat or r.beached:
		fail("Wilson did not reboard the beached kayak: afloat=%s beached=%s" % [str(r.afloat), str(r.beached)])
		return false
	print("KAYAK_SEQ reboarded at ", r.boat.position)
	# Paddle away from the island shore.
	Input.action_press("brake")
	await wait_physics(70, "reboard_paddle_away")
	Input.action_release("brake")
	var moved: float = r.boat.position.distance_to(beached_pos)
	if moved < 0.8:
		fail("kayak did not move after reboarding: moved=%.2f" % moved)
		return false
	print("KAYAK_SEQ paddled away moved=%.2f pos=%s" % [moved, str(r.boat.position)])
	return true

func run_walkthrough(bi) -> void:
	var walk = bi.get_node("QuarrySpring/QuarryWalk")
	var rocks = bi.dry_rocks
	register_zone("bridge_north_head", bi.trail[0], 3.0)
	register_zone("bridge_island_join", bi.trail[-1], 3.0)
	register_zone("quarry_west_apron", walk.to_global(Vector3(0, 0, 1.1)), 2.6)
	register_zone("quarry_east_apron", walk.to_global(Vector3(44, 0, 1.1)), 2.6)
	register_zone("south_bridge_island_apron", rocks.START, 3.0)
	register_zone("south_bridge_bank_apron", rocks.END, 3.0)
	init_stats()

	var route: Array = filter_route(build_walkthrough_route(bi))
	var start_pt: Vector3 = route[0]
	var landing_pt: Vector3 = route[-1]
	var trail_pts: Array = route.slice(0, route.size() - 1)
	print("WALKTHROUGH start=", start_pt, " waypoints=", route.size(), " check=", do_check)
	d.survey_stream.load_now(start_pt)
	for k in 8:
		await physics_frame
	d.on_foot = true
	d.walk_yaw = PI * 0.5
	d.walker.step_out(start_pt + Vector3.UP * 0.13, d.walk_yaw)
	d.update_walk_camera()
	await physics_frame
	fall_start = d.walker.fall_through_count

	if not clip_dir.is_empty():
		rec = Recorder.new()
		rec.target = root
		rec.dir = clip_dir
		rec.stride = clip_stride
		root.add_child(rec)
		rec.index = 0
		rec.active = true
		print("CLIP_RECORD start dir=", clip_dir, " stride=", clip_stride)

	var real_start := Time.get_ticks_msec()
	var game_start := Engine.get_physics_frames()
	# Continuous production-controller walk: bridge -> island trails -> quarry boardwalk
	# -> south truss bridge -> return -> kayak landing/walk away/return/reboard.
	if not await follow_route(trail_pts, "trail"):
		pass
	elif await kayak_landing_sequence(bi, landing_pt):
		pass
	else:
		failed = true
	Input.action_release("gas")
	Input.action_release("brake")
	Input.action_release("kayak")
	if rec != null:
		rec.active = false
		print("CLIP_RECORD frames=", rec.index)

	var real_elapsed := (Time.get_ticks_msec() - real_start) / 1000.0
	var game_elapsed := (Engine.get_physics_frames() - game_start) / 60.0
	if d.walker.fall_through_count > fall_start:
		fail("fall-through recovery events: %d" % (d.walker.fall_through_count - fall_start))
	print("WALKTHROUGH_STATS real_s=%.1f game_s=%.1f samples=%d min_cam=%.2f max_y_step=%.3f max_air=%d cam_close=%d cam_snags=%d overlaps=%d falls=%d" % [
		real_elapsed, game_elapsed, int(global_stats.frames), float(global_stats.min_cam_dist),
		float(global_stats.max_y_step), int(global_stats.max_air_run), int(global_stats.get("cam_close", 0)),
		(global_stats.cam_snag_events as Array).size(), int(global_stats.overlap_hits),
		d.walker.fall_through_count - fall_start,
	])
	for ev in global_stats.cam_snag_events:
		print("CAM_SNAG ", ev)
	for name in zones:
		var zs: Dictionary = zone_stats[name]
		print("ZONE %s frames=%d falls=%d max_y_step=%.3f max_air=%d min_cam=%.2f cam_snags=%d overlaps=%d" % [
			name, int(zs.frames), int(zs.falls), float(zs.max_y_step), int(zs.max_air_run),
			float(zs.min_cam_dist), int(zs.cam_snags), int(zone_overlaps[name]),
		])
	if failed:
		print("WALKTHROUGH_RESULT FAIL ", failure_label)
	else:
		print("WALKTHROUGH_RESULT PASS")
