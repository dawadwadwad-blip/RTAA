extends SceneTree
## Focused verification of I-195 beneath South Sheppard Street:
##   1. Maps exact METRO_MASK (16) and ROAD_MASK (2) heights + sources in the crossing box.
##   2. Pinpoints the exact (x, z) of the previously reported 1.013 m separation.
##   3. Drives the production FreeDrive vehicle (Gladys) beneath South Sheppard in BOTH directions
##      along the I-195 carriageway, checking collision contacts, on-floor ratio, speed, and overhead clearance.
##   4. Captures sequential gameplay frames for a short underpass traversal clip.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "res://tools/overpass_structure_pilot.gd"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else SCENE

const ROAD_MASK := 2
const METRO_MASK := 16
const TERRAIN_MASK := 1
const GUARDRAIL_MASK := 32
const ALL_OVERHEAD_MASK := 1 | 2 | 4 | 8 | 32

var world: Node3D
var stream: Node
var driver: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""


func _initialize() -> void:
	out_dir = OS.get_environment("SHEPPARD_OUT")
	if out_dir.is_empty():
		out_dir = "res://outputs/sheppard_i195"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func frames(count: int) -> void:
	for _i in count:
		await process_frame


func _node_short(node: Object) -> String:
	var n := node as Node
	if n == null:
		return ""
	var parts := []
	for _i in 4:
		if n == null:
			break
		parts.append(str(n.name))
		n = n.get_parent()
	parts.reverse()
	return "/".join(parts)


func _ray_hit(from_p: Vector3, to_p: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from_p, to_p, mask)
	return space.intersect_ray(q)


func _find_i195_axis() -> Dictionary:
	# Sample METRO_MASK points around (-5126.5, -2175.0) to determine exact carriageway direction & elevation.
	var pts: Array[Vector3] = []
	var min_sep := INF
	var min_sep_info := {}
	var x := -5160.0
	while x <= -5090.0:
		var z := -2200.0
		while z <= -2140.0:
			var mh := _ray_hit(Vector3(x, 100.0, z), Vector3(x, 20.0, z), METRO_MASK)
			if not mh.is_empty():
				var my: float = mh.position.y
				pts.append(Vector3(x, my, z))
				var rh := _ray_hit(Vector3(x, 100.0, z), Vector3(x, my + 0.3, z), ROAD_MASK)
				if not rh.is_empty():
					var ry: float = rh.position.y
					var sep := ry - my
					if sep > 0.2 and sep < min_sep:
						min_sep = sep
						min_sep_info = {
							"xz": [x, z],
							"metro_y": snappedf(my, 0.001),
							"road_y": snappedf(ry, 0.001),
							"sep_m": snappedf(sep, 0.001),
							"metro_src": _node_short(mh.collider),
							"road_src": _node_short(rh.collider),
						}
			z += 2.0
		x += 2.0

	# Fit principal axis via covariance of (x, z)
	var cx := 0.0
	var cz := 0.0
	for p: Vector3 in pts:
		cx += p.x
		cz += p.z
	if not pts.is_empty():
		cx /= float(pts.size())
		cz /= float(pts.size())
	var sxx := 0.0
	var szz := 0.0
	var sxz := 0.0
	for p: Vector3 in pts:
		var dx := p.x - cx
		var dz := p.z - cz
		sxx += dx * dx
		szz += dz * dz
		sxz += dx * dz
	var angle := 0.5 * atan2(2.0 * sxz, sxx - szz)
	var dir := Vector2(cos(angle), sin(angle)).normalized()
	return {
		"count": pts.size(),
		"center": [snappedf(cx, 0.01), snappedf(cz, 0.01)],
		"dir": [snappedf(dir.x, 0.001), snappedf(dir.y, 0.001)],
		"min_sep": min_sep_info,
	}


func _sample_sheppard_overpass_strip() -> Array:
	# Walk directly along I-195 direction through x = -5126.5, checking every 2 m for road above metro.
	var rows := []
	# Determine carriageway centerline at x = -5126.5 using METRO_MASK
	for z_off in range(-40, 42, 2):
		var x := -5126.5 + float(z_off) * 0.0
		var z := -2175.0 + float(z_off)
		var mh := _ray_hit(Vector3(x, 100.0, z), Vector3(x, 20.0, z), METRO_MASK)
		if mh.is_empty():
			continue
		var my: float = mh.position.y
		var rh := _ray_hit(Vector3(x, 100.0, z), Vector3(x, my + 0.25, z), ROAD_MASK)
		var up_any := _ray_hit(Vector3(x, my + 0.35, z), Vector3(x, my + 20.0, z), ROAD_MASK)
		var th := _ray_hit(Vector3(x, 100.0, z), Vector3(x, 20.0, z), TERRAIN_MASK)
		rows.append({
			"x": snappedf(x, 0.01),
			"z": snappedf(z, 0.01),
			"metro_y": snappedf(my, 0.001),
			"road_y": snappedf(float(rh.position.y), 0.001) if not rh.is_empty() else -1.0,
			"terrain_y": snappedf(float(th.position.y), 0.001) if not th.is_empty() else -1.0,
			"clear_up_m": snappedf(float(up_any.position.y) - my, 0.001) if not up_any.is_empty() else -1.0,
			"metro_src": _node_short(mh.collider),
			"road_src": _node_short(rh.collider) if not rh.is_empty() else "",
		})
	return rows


func _trace_carriageway(start_xz: Vector2, dir_xz: Vector2, max_len: float) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var d := 0.0
	while d <= max_len:
		var p := start_xz + dir_xz * d
		var mh := _ray_hit(Vector3(p.x, 100.0, p.y), Vector3(p.x, 20.0, p.y), METRO_MASK)
		if not mh.is_empty():
			pts.append(Vector3(p.x, float(mh.position.y), p.y))
		d += 2.0
	return pts


func _drive_underpass(label: String, pts: Array[Vector3], capture_frames: bool, cam: Camera3D) -> Dictionary:
	if pts.size() < 4:
		return {"name": label, "ok": false, "reason": "insufficient_metro_points", "pts": pts.size()}
	var start := pts[0]
	var end := pts[pts.size() - 1]
	var dir := Vector2(end.x - start.x, end.z - start.z).normalized()
	stream.load_now(start)
	await ticks(6)

	var body: CharacterBody3D = driver.body
	body.position = start + Vector3.UP * 0.08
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
	var min_clear_up := INF
	var min_clear_xz := []
	var blocking_hits := []
	var frame_idx := 0
	var dt := 1.0 / 60.0
	var speed := 11.0
	var idx := 1

	for step in 520:
		var p2 := Vector2(body.position.x, body.position.z)
		var target := pts[idx]
		var t2 := Vector2(target.x, target.z)
		while idx < pts.size() - 1 and p2.distance_to(t2) < 3.0:
			idx += 1
			target = pts[idx]
			t2 = Vector2(target.x, target.z)
		if idx == pts.size() - 1 and p2.distance_to(t2) < 2.5:
			break
		var h := (t2 - p2).normalized()
		driver.yaw = atan2(h.x, h.y)
		driver.speed = speed
		body.velocity = Vector3(h.x * speed, body.velocity.y - 18.0 * dt, h.y * speed)
		body.move_and_slide()
		await physics_frame
		total += 1
		if body.is_on_floor():
			on_floor += 1
		max_dy = maxf(max_dy, absf(body.position.y - prev_y))
		prev_y = body.position.y

		# Check overhead clearance directly above the vehicle
		var up := _ray_hit(body.position + Vector3.UP * 0.35, body.position + Vector3.UP * 25.0, ALL_OVERHEAD_MASK)
		if not up.is_empty():
			var c_h: float = float(up.position.y) - body.position.y
			if c_h < min_clear_up:
				min_clear_up = c_h
				min_clear_xz = [snappedf(body.position.x, 0.01), snappedf(body.position.z, 0.01), _node_short(up.collider)]

		# Record non-floor lateral/head-on contacts
		for n in body.get_slide_collision_count():
			var c := body.get_slide_collision(n)
			if c.get_normal().y < 0.55 and blocking_hits.size() < 10:
				blocking_hits.append({
					"xz": [snappedf(body.position.x, 0.01), snappedf(body.position.z, 0.01)],
					"normal": [snappedf(c.get_normal().x, 0.01), snappedf(c.get_normal().y, 0.01), snappedf(c.get_normal().z, 0.01)],
					"collider": _node_short(c.get_collider()),
				})

		if capture_frames and cam != null and step % 4 == 0:
			var cam_pos := body.position - Vector3(h.x, 0.0, h.y) * 9.5 + Vector3.UP * 3.4
			var look_at_p := body.position + Vector3(h.x, 0.0, h.y) * 8.0 + Vector3.UP * 1.4
			cam.look_at_from_position(cam_pos, look_at_p, Vector3.UP)
			await frames(1)
			var img := root.get_viewport().get_texture().get_image()
			img.save_jpg(out_dir.path_join("clip_%03d.jpg" % frame_idx), 0.82)
			frame_idx += 1

	var rem := Vector2(body.position.x, body.position.z).distance_to(Vector2(end.x, end.z))
	var ratio := float(on_floor) / float(maxi(1, total))
	var res := {
		"name": label,
		"start_xz": [snappedf(start.x, 0.01), snappedf(start.z, 0.01)],
		"end_xz": [snappedf(end.x, 0.01), snappedf(end.z, 0.01)],
		"rem_m": snappedf(rem, 0.01),
		"on_floor_ratio": snappedf(ratio, 0.001),
		"max_y_step_m": snappedf(max_dy, 0.001),
		"min_overhead_clearance_m": snappedf(min_clear_up, 0.001) if not is_inf(min_clear_up) else -1.0,
		"min_overhead_at": min_clear_xz,
		"blocking_hits": blocking_hits,
		"frames_captured": frame_idx,
		"ticks": total,
		"ok": rem < 3.5 and ratio > 0.85 and blocking_hits.is_empty(),
	}
	print("UNDERPASS_DRIVE ", res)
	return res


func run() -> void:
	var scene_path := _scene_path()
	world = load(scene_path).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
		if driver is Node3D:
			(driver as Node3D).visible = true
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 180.0
		stream.unload_margin_m = 30.0

	stream.load_now(Vector3(-5126.5, 62.0, -2175.0))
	await ticks(6)

	var pilot_res := load(PILOT_SCRIPT)
	var pilot: Node3D = pilot_res.new()
	pilot.name = "OverpassStructurePilot"
	pilot.auto_build_on_ready = false
	world.add_child(pilot)
	var pilot_stats: Dictionary = pilot.build_all(world, stream)

	stream.load_now(Vector3(-5126.5, 62.0, -2175.0))
	await ticks(6)

	var axis := _find_i195_axis()
	print("I195_AXIS ", axis)
	var strip := _sample_sheppard_overpass_strip()
	print("STRIP_COUNT ", strip.size())
	for row: Dictionary in strip:
		if row.road_y > 0.0:
			print("STRIP_ROW ", row)

	# Build carriageway centerline passing near (-5126.5, -2175.0)
	var d := Vector2(float(axis.dir[0]), float(axis.dir[1])).normalized()
	if d.length() < 0.1:
		d = Vector2(1.0, 0.0)
	var fwd_pts := _trace_carriageway(Vector2(-5126.5, -2175.0) - d * 36.0, d, 72.0)
	var rev_pts: Array[Vector3] = fwd_pts.duplicate()
	rev_pts.reverse()

	var cam: Camera3D = null
	if DisplayServer.get_name() != "headless":
		cam = Camera3D.new()
		cam.fov = 62.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true

	var d_fwd := await _drive_underpass("I195_under_SSheppard_fwd", fwd_pts, cam != null, cam)
	var d_rev := await _drive_underpass("I195_under_SSheppard_rev", rev_pts, false, null)

	var report := {
		"scene_path": scene_path,
		"scene_sha256": FileAccess.get_sha256(scene_path),
		"generation": str(world.get_meta("free_drive_generation", "")),
		"pilot_stats": pilot_stats,
		"i195_axis": axis,
		"strip": strip,
		"drive_fwd": d_fwd,
		"drive_rev": d_rev,
	}
	var f := FileAccess.open(out_dir.path_join("sheppard_i195_report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("SHEPPARD_I195_DONE fwd_ok=", d_fwd.ok, " rev_ok=", d_rev.ok)
	quit(0 if (d_fwd.ok and d_rev.ok) else 1)
