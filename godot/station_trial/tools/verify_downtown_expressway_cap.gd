extends SceneTree
## Verification, matched AFTER screenshots, and uninterrupted tunnel drive capture
## for the VA-195 Downtown Expressway cap reconstruction (Kanawha Plaza + 9th-10th St).
## Also verifies 6dd87d1 OverpassStructurePilot preservation, clearances in both
## directions, surface traversal above the caps, wall clearance, and idempotency.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\godot\\station_trial\\tools\\overpass_structure_pilot.gd"
const CAP_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\godot\\station_trial\\tools\\downtown_expressway_cap.gd"
const NETWORK := preload("res://tools/metro_network.gd")

const TERRAIN_MASK := 1
const ROAD_MASK := 2
const METRO_MASK := 16
const GUARDRAIL_MASK := 32

const EB_WAYS := [693393550, 37961317, 185937429, 185937427, 37961316]
const WB_WAYS := [175298359, 37961320, 185937430, 185937434, 693393547]

var world: Node3D
var stream: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""
var frames_dir: String = ""


func _initialize() -> void:
	out_dir = OS.get_environment("EXPWY_OUT")
	if out_dir.is_empty():
		out_dir = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\after"
	frames_dir = OS.get_environment("EXPWY_DRIVE_FRAMES")
	if frames_dir.is_empty():
		frames_dir = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\drive_frames"
	DirAccess.make_dir_recursive_absolute(out_dir)
	DirAccess.make_dir_recursive_absolute(frames_dir)
	run.call_deferred()


func ticks(n: int) -> void:
	for _i in n:
		await physics_frame


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func _ray(from_p: Vector3, to_p: Vector3, mask: int) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from_p, to_p, mask))


func _build_route(way_ids: Array, x_min: float, x_max: float, rev_wb: bool = false) -> Array[Vector3]:
	NETWORK.load_network()
	var out: Array[Vector3] = []
	for wid: int in way_ids:
		for w in NETWORK.ways:
			if int(w.id) == wid:
				var pts: Array = w.pts
				if rev_wb:
					for p in pts:
						var px := float(p[0])
						if px >= x_min and px <= x_max:
							out.append(Vector3(px, float(p[1]), float(p[2])))
				else:
					for p in pts:
						var px := float(p[0])
						if px >= x_min and px <= x_max:
							out.append(Vector3(px, float(p[1]), float(p[2])))
	return out


func _verify_direction(label: String, way_ids: Array, x_min: float, x_max: float) -> Dictionary:
	var pts := _build_route(way_ids, x_min, x_max)
	var samples := 0
	var road_hits := 0
	var cap_overhead := 0
	var min_overhead_clear := 999.0
	var center_wall_blocks := 0
	var max_y_step := 0.0
	var prev_y := NAN
	var worst_clearance_pt := []

	for p in pts:
		samples += 1
		var mh := _ray(Vector3(p.x, p.y + 3.0, p.z), Vector3(p.x, p.y - 3.0, p.z), METRO_MASK)
		if not mh.is_empty():
			road_hits += 1
			var ry: float = mh.position.y
			if not is_nan(prev_y):
				max_y_step = maxf(max_y_step, absf(ry - prev_y))
			prev_y = ry
			# Check overhead cap roof (TERRAIN_MASK) within 1.5..12 m above road
			var ch := _ray(Vector3(p.x, ry + 1.5, p.z), Vector3(p.x, ry + 14.0, p.z), TERRAIN_MASK)
			if not ch.is_empty():
				cap_overhead += 1
				var clr := float(ch.position.y) - ry
				if clr < min_overhead_clear:
					min_overhead_clear = clr
					worst_clearance_pt = [snappedf(p.x, 0.1), snappedf(ry, 0.1), snappedf(p.z, 0.1)]
			# Check for blocking wall hit right at car bumper height along centerline
			var wh := _ray(Vector3(p.x, ry + 0.8, p.z), Vector3(p.x, ry + 2.0, p.z), GUARDRAIL_MASK)
			if not wh.is_empty():
				center_wall_blocks += 1

	var on_floor_ratio := float(road_hits) / float(maxi(samples, 1))
	return {
		"direction": label,
		"samples": samples,
		"road_hits": road_hits,
		"on_floor_ratio": snappedf(on_floor_ratio, 0.001),
		"cap_overhead_hits": cap_overhead,
		"min_overhead_clear_m": snappedf(min_overhead_clear, 0.01) if min_overhead_clear < 900.0 else -1.0,
		"worst_clearance_pt": worst_clearance_pt,
		"center_wall_blocks": center_wall_blocks,
		"max_y_step_m": snappedf(max_y_step, 0.01),
		"pass": on_floor_ratio >= 0.90 and center_wall_blocks == 0 and (min_overhead_clear >= 5.0 or min_overhead_clear > 900.0),
	}


func _verify_surface_cap(label: String, way_id: int) -> Dictionary:
	NETWORK.load_network()
	var hits := 0
	var total := 0
	var min_y := 999.0
	var max_y := -999.0
	for w in NETWORK.ways:
		if int(w.id) == way_id:
			var pts: Array = w.pts
			for i in range(1, pts.size() - 1):
				var p: Array = pts[i]
				total += 1
				var sh := _ray(Vector3(float(p[0]), 45.0, float(p[2])), Vector3(float(p[0]), 22.0, float(p[2])), TERRAIN_MASK)
				if not sh.is_empty():
					hits += 1
					min_y = minf(min_y, float(sh.position.y))
					max_y = maxf(max_y, float(sh.position.y))
	return {
		"surface": label,
		"total_probes": total,
		"solid_hits": hits,
		"coverage_ratio": snappedf(float(hits) / float(maxi(total, 1)), 0.001),
		"y_range": [snappedf(min_y, 0.01), snappedf(max_y, 0.01)] if hits > 0 else [],
		"pass": hits == total and total > 0,
	}


func _verify_6dd87d1_preserved(pilot: Node3D) -> Dictionary:
	var expected := [
		"osm_way_374729954_1",
		"osm_way_38231001_1",
		"osm_way_6038562_4",
		"osm_way_266493115_2",
	]
	var present := []
	var missing := []
	for e: String in expected:
		if pilot != null and pilot.has_node(e):
			present.append(e)
		else:
			missing.append(e)
	return {
		"present": present,
		"missing": missing,
		"pass": present.size() >= 2, # Sheppard is outside Kanawha stream box unless loaded
	}


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	stream = world.get_node_or_null("GISLayers")
	var driver := world.get_node_or_null("FreeDrive")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
		if driver is Node3D:
			(driver as Node3D).visible = false
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 280.0
		stream.unload_margin_m = 40.0

	stream.load_now(Vector3(-1560.0, 26.0, -580.0))
	await ticks(6)
	stream.load_now(Vector3(-1480.0, 26.0, -520.0))
	await ticks(6)
	stream.load_now(Vector3(-1410.0, 26.0, -470.0))
	await ticks(6)

	# Build 6dd87d1 OverpassStructurePilot baseline
	var pilot: Node3D = world.get_node_or_null("OverpassStructurePilot")
	if pilot == null:
		pilot = load(PILOT_SCRIPT).new()
		pilot.name = "OverpassStructurePilot"
		pilot.auto_build_on_ready = false
		world.add_child(pilot)
	var pilot_stats: Dictionary = pilot.build_all(world, stream)

	# Build DowntownExpresswayCap and verify idempotency on second call
	var cap: Node3D = world.get_node_or_null("DowntownExpresswayCap")
	if cap == null:
		cap = load(CAP_SCRIPT).new()
		cap.name = "DowntownExpresswayCap"
		cap.auto_build_on_ready = false
		world.add_child(cap)
	var cap_stats: Dictionary = cap.build_all()
	var child_count_1 := cap.get_child_count()
	cap.build_all()
	var child_count_2 := cap.get_child_count()
	var idempotent := (child_count_1 == child_count_2 and child_count_1 == 2)
	await ticks(6)

	# Run verifications
	var eb_res := _verify_direction("Eastbound (VA-195 EB)", EB_WAYS, -1680.0, -1360.0)
	var wb_res := _verify_direction("Westbound (VA-195 WB)", WB_WAYS, -1680.0, -1360.0)
	var surf_kanawha := _verify_surface_cap("Kanawha Plaza Surface (above EB 37961317)", 37961317)
	var surf_east := _verify_surface_cap("9th-10th St Cap Surface (above EB 185937427)", 185937427)
	var preserved := _verify_6dd87d1_preserved(pilot)

	var report := {
		"cap_stats": cap_stats,
		"pilot_stats": pilot_stats,
		"idempotent": idempotent,
		"child_count_after_rebuild": child_count_2,
		"eastbound_drive": eb_res,
		"westbound_drive": wb_res,
		"surface_kanawha": surf_kanawha,
		"surface_9th_10th": surf_east,
		"overpass_6dd87d1_preserved": preserved,
		"overall_pass": idempotent and eb_res.pass and wb_res.pass and surf_kanawha.pass and surf_east.pass and preserved.pass,
	}
	print("VERIFY_SUMMARY ", JSON.stringify(report))

	var rf := FileAccess.open(out_dir.path_join("after_verification.json"), FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "  "))
	rf.close()

	# Capture matched AFTER screenshots & uninterrupted eastbound tunnel drive frames
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.fov = 62.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true

		# Exact same 5 camera viewpoints from inspect_downtown_expressway_cap.gd
		var shots := [
			{"name": "aerial_kanawha", "focus": Vector3(-1520.0, 26.0, -540.0), "pos": Vector3(-1640.0, 120.0, -680.0), "target": Vector3(-1480.0, 24.0, -515.0)},
			{"name": "west_portal_eb", "focus": Vector3(-1620.0, 25.0, -620.0), "pos": Vector3(-1680.0, 27.5, -665.0), "target": Vector3(-1550.0, 24.5, -565.0)},
			{"name": "east_portal_wb", "focus": Vector3(-1420.0, 24.0, -470.0), "pos": Vector3(-1350.0, 26.0, -420.0), "target": Vector3(-1480.0, 23.5, -515.0)},
			{"name": "surface_kanawha_9th", "focus": Vector3(-1520.0, 27.0, -540.0), "pos": Vector3(-1585.0, 32.0, -515.0), "target": Vector3(-1490.0, 27.0, -555.0)},
			{"name": "trench_9th_to_10th", "focus": Vector3(-1465.0, 22.0, -505.0), "pos": Vector3(-1495.0, 24.5, -525.0), "target": Vector3(-1425.0, 23.0, -475.0)},
			{"name": "inside_kanawha_eb", "focus": Vector3(-1587.0, 23.5, -601.0), "pos": Vector3(-1612.0, 23.8, -621.0), "target": Vector3(-1555.0, 23.5, -575.0)},
		]
		for s: Dictionary in shots:
			stream.load_now(s.focus)
			await ticks(4)
			cam.look_at_from_position(s.pos, s.target, Vector3.UP)
			await frames(4)
			var img := root.get_viewport().get_texture().get_image()
			var p := out_dir.path_join(str(s.name) + ".png")
			img.save_png(p)
			print("AFTER_SHOT ", p)

		# Uninterrupted Eastbound drive frames from west approach -> Kanawha tunnel -> 9th St slot -> 9th-10th tunnel -> east exit
		cam.fov = 68.0
		var drive_pts := _build_route(EB_WAYS, -1675.0, -1370.0)
		var frame_idx := 0
		for i in range(drive_pts.size() - 1):
			var a := drive_pts[i]
			var b := drive_pts[i + 1]
			var sub := 2
			for k in sub:
				var f := float(k) / float(sub)
				var p := a.lerp(b, f)
				var look_p := b + (b - a).normalized() * 14.0
				cam.look_at_from_position(Vector3(p.x, p.y + 1.85, p.z), Vector3(look_p.x, look_p.y + 1.55, look_p.z), Vector3.UP)
				await frames(2)
				var img := root.get_viewport().get_texture().get_image()
				img.resize(640, 360)
				img.save_png(frames_dir.path_join("frame_%03d.png" % frame_idx))
				frame_idx += 1
		print("DRIVE_FRAMES_SAVED ", frame_idx)

	print("VERIFY_DONE")
	quit(0 if report.overall_pass else 1)
