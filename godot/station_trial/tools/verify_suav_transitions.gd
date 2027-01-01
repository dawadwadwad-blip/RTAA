extends SceneTree
## Regression harness for SUAV curb and off-road transitions on the cooked city.
## Drives the production free_drive.gd controller across real curb sites:
##   road -> sidewalk -> grass at several angles and speeds,
##   grass -> sidewalk -> road from rest and slow throttle,
##   sidewalk -> grass and sidewalk -> road.
## Records collision contacts, wheel/body support, vertical steps and speed.
## Writes a JSON report when RVA_SUAV_TRANSITIONS_REPORT is set.
## Exit code 0 when every required run passes.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const SUPPORT_MASK := 1 | 2 | 8 | 16
const WALKABLE_NAMES := ["EastMainRoad", "PedestrianPavement", "TerrainCollision"]
const MAX_STUCK_TICKS := 45
const MAX_OFF_FLOOR_TICKS := 20
const MAX_UNSUPPORTED_TICKS := 30
const MAX_WHEEL_SPAN := 0.45

const SITES := [
	{"name": "grace_e1", "edge": "osm/way/47969573/1", "sgn": -1.0, "full": true},
	{"name": "franklin_e6", "edge": "osm/way/207703618/6", "sgn": -1.0, "full": false},
	{"name": "n20_e1", "edge": "osm/way/6040766/1", "sgn": 1.0, "full": false},
	{"name": "n22_e1_neg", "edge": "osm/way/6033089/1", "sgn": -1.0, "full": false},
	{"name": "n22_e6_neg", "edge": "osm/way/6033095/6", "sgn": -1.0, "full": true},
]

var world: Node3D
var driver: Node
var stream: Node
var results: Array = []
var failures: Array = []


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for i: int in range(count):
		await physics_frame


func release() -> void:
	for action: String in ["gas", "brake", "left", "right"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func hit(space: PhysicsDirectSpaceState3D, at: Vector3, mask: int) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(at.x, 200.0, at.z), Vector3(at.x, -100.0, at.z), mask))


func place(start: Vector3, heading: Vector3, speed: float) -> void:
	release()
	driver.on_foot = false
	driver.walker.step_in()
	driver.seat_driver()
	stream.load_now(start)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for i: int in range(120):
		await physics_frame
		var probe := hit(space, start, SUPPORT_MASK)
		if not probe.is_empty() and int((probe.collider as CollisionObject3D).collision_layer) != 0:
			break
	var ground: float = driver.road_height(start)
	if not is_finite(ground):
		var h := hit(space, start, SUPPORT_MASK)
		ground = h.position.y if not h.is_empty() else start.y
	driver.body.position = Vector3(start.x, ground + 0.04, start.z)
	driver.yaw = atan2(heading.x, heading.z)
	driver.body.rotation.y = driver.yaw
	driver.body.velocity = Vector3.ZERO
	driver.speed = speed
	driver.bounce_velocity = Vector3.ZERO
	await ticks(6)


func support_below(space: PhysicsDirectSpaceState3D, at: Vector3, base_y: float) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(at.x, base_y + 0.8, at.z), Vector3(at.x, base_y - 2.0, at.z), SUPPORT_MASK))


func wheel_heights(space: PhysicsDirectSpaceState3D, pos: Vector3, heading: Vector3) -> Array:
	var right := Vector3(-heading.z, 0, heading.x)
	var heights: Array = []
	for along: float in [-1.35, 1.35]:
		for side: float in [-0.72, 0.72]:
			var p := pos + heading * along + right * side
			var h := support_below(space, p, pos.y)
			heights.append(snappedf(h.position.y, 0.001) if not h.is_empty() else NAN)
	return heights


func run_drive(label: String, start_xz: Vector2, heading: Vector2, speed: float,
		gas_power: float, stop_progress: float, ticks_max: int, required: bool) -> Dictionary:
	var heading3 := Vector3(heading.x, 0, heading.y).normalized()
	var start := Vector3(start_xz.x, 0, start_xz.y)
	await place(start, heading3, speed)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var start_pos: Vector3 = driver.body.position
	var start_y: float = start_pos.y
	var contacts := {}
	var extra_hits := {}
	var max_body_dy := 0.0
	var max_wheel_span := 0.0
	var max_center_step := 0.0
	var unsupported_ticks := 0
	var off_floor_ticks := 0
	var stuck_ticks := 0
	var max_stuck := 0
	var bounced := false
	var reverse_ticks := 0
	var max_speed := 0.0
	var min_speed := 0.0
	var prev_body := start_pos
	var prev_center: float = start_y
	var events: Array = []
	var tick_count := 0
	var reached := false
	Input.action_press("gas", gas_power)
	for tick: int in range(ticks_max):
		await physics_frame
		tick_count = tick
		var pos: Vector3 = driver.body.position
		var dy: float = pos.y - prev_body.y
		max_body_dy = maxf(max_body_dy, absf(dy))
		var center_hit := support_below(space, pos, pos.y)
		if not center_hit.is_empty():
			max_center_step = maxf(max_center_step, absf(center_hit.position.y - prev_center))
			prev_center = center_hit.position.y
		var hs := wheel_heights(space, pos, heading3)
		var hs_sorted := hs.duplicate()
		hs_sorted.sort()
		var wheel_span := 0.0
		if hs_sorted.size() == 4 and is_finite(hs_sorted[0]) and is_finite(hs_sorted[3]):
			wheel_span = float(hs_sorted[3]) - float(hs_sorted[0])
			max_wheel_span = maxf(max_wheel_span, wheel_span)
		var supported: bool = driver.road_supports(pos, heading3)
		if not supported:
			unsupported_ticks += 1
		if not driver.body.is_on_floor():
			off_floor_ticks += 1
		var moved := Vector2(pos.x - prev_body.x, pos.z - prev_body.z).length()
		if tick > 8 and moved < 0.004:
			stuck_ticks += 1
			max_stuck = maxi(max_stuck, stuck_ticks)
		else:
			stuck_ticks = 0
		if driver.speed < min_speed:
			min_speed = driver.speed
		if driver.speed < -0.5:
			bounced = true
			reverse_ticks += 1
		max_speed = maxf(max_speed, absf(driver.speed))
		var progress := Vector2(pos.x - start_pos.x, pos.z - start_pos.z).dot(heading)
		var contact_names: Array = []
		var contact_info: Array = []
		for ci: int in range(driver.body.get_slide_collision_count()):
			var c: KinematicCollision3D = driver.body.get_slide_collision(ci)
			var collider := c.get_collider() as Node
			var cname := str(collider.name) if collider != null else "none"
			var layer := (collider as CollisionObject3D).collision_layer if collider is CollisionObject3D else 0
			var key := "%s:%d" % [cname, layer]
			contacts[key] = int(contacts.get(key, 0)) + 1
			if not cname in WALKABLE_NAMES:
				extra_hits[key] = int(extra_hits.get(key, 0)) + 1
			contact_names.append(cname)
			if c.get_normal().y < 0.7:
				contact_info.append("%s@%.2f n=(%.2f,%.2f,%.2f)" % [cname, c.get_position().y - pos.y,
					c.get_normal().x, c.get_normal().y, c.get_normal().z])
		if (absf(dy) > 0.05 or wheel_span > 0.24 or not supported or driver.speed < -0.4) and events.size() < 30:
			events.append("t%d p=%.2f dy=%+.3f sp=%.2f floor=%s wspan=%.3f sup=%s con=%s %s" % [
				tick, progress, dy, driver.speed, str(driver.body.is_on_floor()), wheel_span,
				str(supported), ",".join(contact_names), ",".join(contact_info)])
		prev_body = pos
		if progress >= stop_progress:
			reached = true
			break
	release()
	await ticks(6)
	var final_pos: Vector3 = driver.body.position
	var end_progress: float = Vector2(final_pos.x - start_pos.x, final_pos.z - start_pos.z).dot(heading)
	var reasons: Array = []
	if required:
		if not reached:
			reasons.append("not_reached")
		if bounced:
			reasons.append("bounced")
		if max_stuck > MAX_STUCK_TICKS:
			reasons.append("stuck")
		if unsupported_ticks > MAX_UNSUPPORTED_TICKS:
			reasons.append("unsupported")
		if off_floor_ticks > MAX_OFF_FLOOR_TICKS:
			reasons.append("off_floor")
		if max_wheel_span > MAX_WHEEL_SPAN:
			reasons.append("wheel_step")
		if not extra_hits.is_empty():
			reasons.append("non_walkable_contact")
	var result := {
		"label": label, "required": required, "pass": reasons.is_empty(), "reasons": reasons,
		"progress": snappedf(end_progress, 0.01), "reached": reached, "ticks": tick_count,
		"speed_set": speed, "gas": gas_power, "speed_end": snappedf(driver.speed, 0.01),
		"max_speed": snappedf(max_speed, 0.01), "min_speed": snappedf(min_speed, 0.01),
		"bounced": bounced, "reverse_ticks": reverse_ticks, "stuck_ticks": max_stuck,
		"unsupported_ticks": unsupported_ticks, "off_floor_ticks": off_floor_ticks,
		"max_body_dy": snappedf(max_body_dy, 0.001), "max_wheel_span": snappedf(max_wheel_span, 0.001),
		"max_center_step": snappedf(max_center_step, 0.001), "dy_total": snappedf(final_pos.y - start_y, 0.01),
		"contacts": contacts, "extra_hits": extra_hits, "events": events,
	}
	results.append(result)
	if not reasons.is_empty():
		failures.append("%s: %s" % [label, ",".join(reasons)])
	print("RUN ", JSON.stringify(result))
	return result


func site_edge(edge_id: String, sgn: float) -> Dictionary:
	var nodes := {}
	for node: Dictionary in driver.network.nodes:
		nodes[str(node.id)] = Vector2(float(node.xz[0]), float(node.xz[1]))
	for edge: Dictionary in driver.network.edges:
		if edge.id == edge_id:
			var a: Vector2 = nodes[str(edge.a)]
			var b: Vector2 = nodes[str(edge.b)]
			var mid := (a + b) * 0.5
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * sgn
			return {"mid": mid, "along": dir, "out": side, "name": edge.name}
	return {}


func cross_section(space: PhysicsDirectSpaceState3D, mid: Vector2, along: Vector2, out: Vector2) -> Array:
	var rows: Array = []
	var prev_y := NAN
	var prev_name := ""
	for i: int in range(0, 25):
		var dist := float(i) * 0.5 + 1.5
		var at := mid + out * dist
		var h := hit(space, Vector3(at.x, 0, at.y), SUPPORT_MASK)
		if h.is_empty():
			continue
		var y: float = snappedf(h.position.y, 0.001)
		var cname := str((h.collider as Node).name)
		var step := 0.0
		if is_finite(prev_y):
			step = snappedf(y - prev_y, 0.001)
		if cname != prev_name or absf(step) > 0.03:
			rows.append({"dist": dist, "layer": cname, "y": y, "step": step,
				"normal_y": snappedf(h.normal.y, 0.01)})
		prev_y = y
		prev_name = cname
	return rows


func run() -> void:
	world = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await driver.session_ready
	if driver.ambient != null:
		driver.ambient.queue_free()
		driver.ambient = null
	await ticks(8)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var walk_edge := 6.0
	for site: Dictionary in SITES:
		var s := site_edge(site.edge, site.sgn)
		if s.is_empty():
			failures.append("%s: missing edge" % site.name)
			continue
		var mid: Vector2 = s.mid
		var along: Vector2 = s.along
		var out: Vector2 = s.out
		var full: bool = site.full
		var angles: Array = [90.0, 60.0, 30.0, 20.0] if full else [90.0, 45.0]
		var speeds: Array = [0.0, 6.0, 10.0] if full else [0.0, 8.0]
		# road -> sidewalk -> grass at several angles and speeds.
		for angle_deg: float in angles:
			for speed: float in speeds:
				var ang := deg_to_rad(angle_deg)
				var heading := (out * sin(ang) + along * cos(ang)).normalized()
				var start_out := 1.5
				var end_out := walk_edge + 0.8
				var travel := (end_out - start_out) / sin(ang)
				var start_xz: Vector2 = mid + out * start_out - along * (travel * cos(ang) * 0.5)
				await run_drive("%s road->walk->grass %.0fdeg sp%.0f" % [site.name, angle_deg, speed],
					start_xz, heading, speed, 1.0, travel, 220, true)
		# grass -> sidewalk -> road from rest at several distances, plus slow throttle.
		var extras: Array = [2.0, 5.0] if full else [2.0]
		for extra: float in extras:
			var back_start: Vector2 = mid + out * (walk_edge + extra)
			await run_drive("%s grass->walk->road d%.1f" % [site.name, extra],
				back_start, -out, 0.0, 1.0, walk_edge + extra - 1.0, 260, true)
		var slow_start: Vector2 = mid + out * (walk_edge + 5.0)
		await run_drive("%s grass->walk slow gas0.3" % site.name, slow_start, -out, 0.0, 0.3,
			5.5, 380, true)
		# sidewalk -> grass and sidewalk -> road, from rest and at speed.
		# 3.5 m from the sidewalk centre puts the body well into grass or road.
		for speed: float in [0.0, 5.0]:
			var walk_start: Vector2 = mid + out * ((4.0 + walk_edge) * 0.5)
			await run_drive("%s walk->grass sp%.0f" % [site.name, speed], walk_start, out, speed, 1.0,
				3.5, 180, true)
			await run_drive("%s walk->road sp%.0f" % [site.name, speed], walk_start, -out, speed, 1.0,
				4.5, 180, true)
	var report_path := OS.get_environment("RVA_SUAV_TRANSITIONS_REPORT")
	var summary := {
		"generated": Time.get_datetime_string_from_system(true),
		"runs": results.size(),
		"passed": results.size() - failures.size(),
		"failures": failures,
	}
	print("SUMMARY ", JSON.stringify(summary))
	if not report_path.is_empty():
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"summary": summary, "results": results}, "  "))
			file.close()
	if failures.is_empty():
		quit(0)
	else:
		quit(1)
