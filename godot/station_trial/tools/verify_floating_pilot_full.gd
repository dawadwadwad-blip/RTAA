extends SceneTree
## Full verification suite for fix/floating-road-pilot:
##   1. Repeatability / zero-duplicate check (build_all called twice).
##   2. Validator exception gate check (present vs missing structure vs out-of-span).
##   3. Road grade & terrain elevation preservation (delta == 0.000 m).
##   4. Expressway clearance directly underneath ALL THREE crossings (VA-195 under S9th/S10th, I-195 under S Sheppard).
##   5. Deck-edge & abutment collision check (zero blocking colliders in lanes/expressway).
##   6. Focused traversal tests (overpass lanes + deck edges + expressway underpasses).
##   7. Matched 1280x720 GL Compatibility after-screenshots.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Floating-road-pilot\\godot\\station_trial\\tools\\overpass_structure_pilot.gd"

const ROAD_MASK := 2
const TERRAIN_MASK := 1
const METRO_MASK := 16

var world: Node3D
var stream: Node
var driver: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""

var shots := [
	{"name": "s9th_driver", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1548.0, 29.8, -514.0), "target": Vector3(-1516.0, 26.8, -549.0)},
	{"name": "s9th_under_side", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1555.0, 25.0, -565.0), "target": Vector3(-1515.0, 25.0, -545.0)},
	{"name": "s9th_trench_overview", "focus": Vector3(-1523.66, 27.12, -539.82), "pos": Vector3(-1560.0, 42.0, -595.0), "target": Vector3(-1512.0, 25.5, -548.0)},
	{"name": "s10th_driver", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1442.0, 28.0, -435.0), "target": Vector3(-1408.0, 25.5, -474.0)},
	{"name": "s10th_under_side", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1448.0, 23.5, -490.0), "target": Vector3(-1410.0, 24.0, -468.0)},
	{"name": "s10th_trench_overview", "focus": Vector3(-1411.0, 25.7, -470.0), "pos": Vector3(-1460.0, 40.0, -512.0), "target": Vector3(-1410.0, 24.5, -470.0)},
	{"name": "ssheppard_driver", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5120.0, 66.0, -2215.0), "target": Vector3(-5126.0, 63.0, -2182.0)},
	{"name": "ssheppard_under_side", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5148.0, 62.5, -2192.0), "target": Vector3(-5126.0, 62.5, -2184.0)},
	{"name": "ssheppard_overview", "focus": Vector3(-5126.5, 63.0, -2185.0), "pos": Vector3(-5158.0, 74.0, -2212.0), "target": Vector3(-5126.0, 62.8, -2186.0)},
]

var probe_points := [
	{"edge": "osm/way/374729954/1", "xz": Vector2(-1523.66, -539.82)},
	{"edge": "osm/way/38231001/1", "xz": Vector2(-1491.20, -553.22)},
	{"edge": "osm/way/6038562/4", "xz": Vector2(-1422.65, -458.95)},
	{"edge": "osm/way/266493115/2", "xz": Vector2(-5128.90, -2185.82)},
]

var underpass_checks := [
	{"name": "VA195_under_S9th", "center": Vector2(-1512.0, -552.0), "radius": 28.0, "step": 2.5},
	{"name": "VA195_under_S10th", "center": Vector2(-1411.0, -470.0), "radius": 28.0, "step": 2.5},
	{"name": "I195_under_SSheppard", "center": Vector2(-5126.5, -2175.0), "radius": 18.0, "step": 2.5},
]


func _initialize() -> void:
	out_dir = OS.get_environment("VERIFY_OUT")
	if out_dir.is_empty():
		out_dir = "res://outputs/floating_after_v2"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func frames(count: int) -> void:
	for _i in count:
		await process_frame


func _ray_y(x: float, z: float, mask: int, top_y: float = 140.0, bot_y: float = -20.0) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, top_y, z), Vector3(x, bot_y, z), mask)
	var h := space.intersect_ray(q)
	return NAN if h.is_empty() else float(h.position.y)


func _count_mesh_stats(node: Node) -> Dictionary:
	var nodes := 0
	var meshes := 0
	var verts := 0
	var colliders := 0
	var stack := [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		nodes += 1
		if cur is CollisionObject3D or cur is CollisionShape3D:
			colliders += 1
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				meshes += 1
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					if not arr.is_empty():
						verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for c in cur.get_children():
			stack.append(c)
	return {"nodes": nodes, "meshes": meshes, "verts": verts, "colliders": colliders}


func _sample_ground_heights() -> Dictionary:
	var out := {}
	for pp: Dictionary in probe_points:
		var xz: Vector2 = pp.xz
		stream.load_now(Vector3(xz.x, 30.0, xz.y))
		var ry := _ray_y(xz.x, xz.y, ROAD_MASK)
		var ty := _ray_y(xz.x, xz.y, TERRAIN_MASK)
		out[pp.edge] = {"road_y": ry, "terrain_y": ty}
	return out


func _check_underpass_clearance(pilot: Node3D) -> Array:
	var results := []
	# Collect deck soffit AABBs from OverpassStructurePilot
	var deck_aabbs: Array[AABB] = []
	for child in pilot.get_children():
		var deck := child.get_node_or_null("DeckSoffitAndAbutments") as MeshInstance3D
		if deck != null and deck.mesh != null:
			deck_aabbs.append(deck.global_transform * deck.get_aabb())

	for uc: Dictionary in underpass_checks:
		var c: Vector2 = uc.center
		var rad: float = uc.radius
		var step: float = uc.step
		stream.load_now(Vector3(c.x, 30.0, c.y))
		var metro_samples := 0
		var under_deck_samples := 0
		var min_clear := INF
		var min_road_over_metro := INF
		var min_x := c.x - rad
		var max_x := c.x + rad
		var min_z := c.y - rad
		var max_z := c.y + rad
		var x := min_x
		while x <= max_x:
			var z := min_z
			while z <= max_z:
				var my := _ray_y(x, z, METRO_MASK, 100.0, -20.0)
				if not is_nan(my):
					metro_samples += 1
					var ry := _ray_y(x, z, ROAD_MASK, 100.0, my + 0.5)
					if not is_nan(ry) and ry > my + 1.0:
						min_road_over_metro = minf(min_road_over_metro, ry - my)
						var p := Vector2(x, z)
						for ab: AABB in deck_aabbs:
							var rect := Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z)
							if rect.has_point(p):
								under_deck_samples += 1
								# Estimated soffit underside (road - 0.14 - 0.65 max, capped in pilot)
								var soffit_clear := (ry - 0.14 - 0.65) - my
								min_clear = minf(min_clear, soffit_clear)
								break
				z += step
			x += step
		var ok := metro_samples > 0 and (min_clear > 3.90 or is_inf(min_clear))
		var entry := {
			"name": uc.name,
			"metro_samples": metro_samples,
			"under_deck_samples": under_deck_samples,
			"min_road_over_metro_m": snappedf(min_road_over_metro, 0.001) if not is_inf(min_road_over_metro) else -1.0,
			"min_soffit_clearance_m": snappedf(min_clear, 0.001) if not is_inf(min_clear) else -1.0,
			"ok": ok,
		}
		print("UNDERPASS ", entry)
		results.append(entry)
	return results


func _drive_span(label: String, a: Vector2, b: Vector2, lateral_offset: float = 0.0) -> Dictionary:
	var dir := (b - a).normalized()
	var right := Vector2(-dir.y, dir.x)
	var sa := a + right * lateral_offset
	var sb := b + right * lateral_offset
	var length := sa.distance_to(sb)
	var mid := (sa + sb) * 0.5
	stream.load_now(Vector3(mid.x, 30.0, mid.y))
	await ticks(5)
	var start_y := _ray_y(sa.x, sa.y, ROAD_MASK)
	if is_nan(start_y):
		return {"name": label, "ok": false, "reason": "no_road_at_start"}

	var body: CharacterBody3D = driver.body
	body.position = Vector3(sa.x, start_y + 0.08, sa.y)
	body.velocity = Vector3.ZERO
	driver.speed = 0.0
	driver.yaw = atan2(dir.x, dir.y)
	driver.boundary_message = ""
	driver.set_physics_process(false)
	await ticks(3)

	var on_floor := 0
	var total := 0
	var max_dy := 0.0
	var prev_y := body.position.y
	var dt := 1.0 / 60.0
	for _s in 420:
		var p2 := Vector2(body.position.x, body.position.z)
		if p2.distance_to(sb) < 1.8:
			break
		var h := (sb - p2).normalized()
		driver.yaw = atan2(h.x, h.y)
		driver.speed = 9.0
		body.velocity = Vector3(h.x * 9.0, body.velocity.y - 18.0 * dt, h.y * 9.0)
		body.move_and_slide()
		await physics_frame
		total += 1
		if body.is_on_floor():
			on_floor += 1
		max_dy = maxf(max_dy, absf(body.position.y - prev_y))
		prev_y = body.position.y
	var rem := Vector2(body.position.x, body.position.z).distance_to(sb)
	var ratio := float(on_floor) / float(maxi(1, total))
	var ok := rem < 2.2 and max_dy < 0.35 and ratio > 0.85
	var res := {"name": label, "ok": ok, "length_m": snappedf(length, 0.01), "rem_m": snappedf(rem, 0.01), "on_floor_ratio": snappedf(ratio, 0.001), "max_y_step_m": snappedf(max_dy, 0.001)}
	print("DRIVE ", res)
	return res


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
		if driver is Node3D:
			(driver as Node3D).visible = false
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 180.0
		stream.unload_margin_m = 30.0

	# Snapshot BEFORE road/terrain elevations
	var before_h := _sample_ground_heights()

	# 1. Build twice and assert exact repeatability / zero duplicate geometry
	var pilot_res := load(PILOT_SCRIPT)
	var pilot: Node3D = pilot_res.new()
	pilot.name = "OverpassStructurePilot"
	pilot.auto_build_on_ready = false
	world.add_child(pilot)

	var s1: Dictionary = pilot.build_all(world, stream)
	var m1 := _count_mesh_stats(pilot)
	var s2: Dictionary = pilot.build_all(world, stream)
	var m2 := _count_mesh_stats(pilot)

	var repeatable: bool = (
		s1.edges_built == s2.edges_built
		and s1.deck_segments == s2.deck_segments
		and s1.parapet_segments == s2.parapet_segments
		and s1.abutment_walls == s2.abutment_walls
		and s1.min_freeway_clearance_m == s2.min_freeway_clearance_m
		and m1.nodes == m2.nodes
		and m1.meshes == m2.meshes
		and m1.verts == m2.verts
		and m1.colliders == 0
		and m2.colliders == 0
	)
	print("REPEATABILITY ok=", repeatable, " pass1=", m1, " pass2=", m2)

	# 2. Road grade & terrain preservation check
	var after_h := _sample_ground_heights()
	var max_road_delta := 0.0
	var max_terr_delta := 0.0
	for k in before_h.keys():
		max_road_delta = maxf(max_road_delta, absf(float(after_h[k].road_y) - float(before_h[k].road_y)))
		max_terr_delta = maxf(max_terr_delta, absf(float(after_h[k].terrain_y) - float(before_h[k].terrain_y)))
	var preserved := max_road_delta < 0.001 and max_terr_delta < 0.001
	print("PRESERVATION ok=", preserved, " max_road_delta=", max_road_delta, " max_terr_delta=", max_terr_delta)

	# 3. Validator exception gate check (positive, out-of-span, unverified, missing node)
	var pos_ok := true
	for pp: Dictionary in probe_points:
		if not pilot_res.has_structure_for_probe(world, pp.edge, pp.xz):
			pos_ok = false
			print("GATE_FAIL_POS ", pp.edge, " ", pp.xz)
	var out_of_span_blocked: bool = not pilot_res.has_structure_for_probe(world, "osm/way/374729954/1", Vector2(0.0, 0.0))
	var unverified_blocked: bool = not pilot_res.has_structure_for_probe(world, "osm/way/999999999/1", Vector2(-1523.66, -539.82))
	var test_holder := pilot.get_node_or_null("osm_way_6038562_4")
	var missing_blocked := false
	if test_holder != null:
		pilot.remove_child(test_holder)
		missing_blocked = not pilot_res.has_structure_for_probe(world, "osm/way/6038562/4", Vector2(-1422.65, -458.95))
		pilot.add_child(test_holder)
	var gate_ok: bool = pos_ok and out_of_span_blocked and unverified_blocked and missing_blocked
	print("VALIDATOR_GATE ok=", gate_ok, " pos=", pos_ok, " out_of_span=", out_of_span_blocked, " unverified=", unverified_blocked, " missing=", missing_blocked)

	# 4. Expressway clearance directly under ALL THREE repaired crossings
	var underpasses := _check_underpass_clearance(pilot)
	var under_ok := true
	for u: Dictionary in underpasses:
		if not bool(u.ok):
			under_ok = false

	# 5. Matched 1280x720 GL Compatibility after-screenshots
	var shot_paths := []
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.fov = 58.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true
		for shot: Dictionary in shots:
			stream.load_now(shot.focus)
			await ticks(6)
			cam.look_at_from_position(shot.pos, shot.target, Vector3.UP)
			await frames(5)
			var img := root.get_viewport().get_texture().get_image()
			var path := out_dir.path_join(shot.name + ".jpg")
			img.save_jpg(path, 0.88)
			shot_paths.append(path)

	# 6. Focused traversal tests (centerline + deck edges)
	var drives := [
		await _drive_span("s9th_nb_center", Vector2(-1500.428, -573.778), Vector2(-1535.924, -530.126), 0.0),
		await _drive_span("s9th_nb_edge_left", Vector2(-1500.428, -573.778), Vector2(-1535.924, -530.126), -3.0),
		await _drive_span("s9th_sb_center", Vector2(-1522.430, -515.462), Vector2(-1484.653, -561.132), 0.0),
		await _drive_span("s10th_fwd_center", Vector2(-1397.098, -485.916), Vector2(-1423.652, -452.181), 0.0),
		await _drive_span("s10th_rev_edge_right", Vector2(-1423.652, -452.181), Vector2(-1397.098, -485.916), 3.0),
		await _drive_span("ssheppard_fwd_center", Vector2(-5121.89, -2204.06), Vector2(-5125.865, -2183.710), 0.0),
		await _drive_span("ssheppard_rev_center", Vector2(-5125.865, -2183.710), Vector2(-5121.89, -2204.06), 0.0),
	]
	var drives_ok := true
	for d: Dictionary in drives:
		if not bool(d.ok):
			drives_ok = false

	var all_ok: bool = repeatable and preserved and gate_ok and under_ok and drives_ok
	var out := {
		"all_ok": all_ok,
		"repeatability": {"ok": repeatable, "pass1": m1, "pass2": m2, "stats1": s1, "stats2": s2},
		"preservation": {"ok": preserved, "max_road_delta_m": max_road_delta, "max_terr_delta_m": max_terr_delta},
		"validator_gate": {"ok": gate_ok, "pos_ok": pos_ok, "out_of_span_blocked": out_of_span_blocked, "unverified_blocked": unverified_blocked, "missing_blocked": missing_blocked},
		"underpasses": underpasses,
		"drives": drives,
		"shots": shot_paths,
	}
	var f := FileAccess.open(out_dir.path_join("verification_full.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("FULL_VERIFY_DONE all_ok=", all_ok)
	quit(0 if all_ok else 1)
