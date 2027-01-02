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


func expected_match(collider: Node, layer: int, expected: Dictionary) -> bool:
	if collider == null:
		return false
	if expected.has("layer") and (layer & int(expected["layer"])) == 0:
		return false
	if expected.has("name") and str(collider.name) != str(expected["name"]):
		return false
	if expected.has("name_contains") and not str(collider.name).contains(str(expected["name_contains"])):
		return false
	if expected.has("group") and not collider.is_in_group(StringName(str(expected["group"]))):
		return false
	return true


func wall_clear(wall_d: float, mid: Vector2, out: Vector2, pos: Vector3) -> float:
	return wall_d - (Vector2(pos.x, pos.z) - mid).dot(out)


func reset_guardrails_near(at: Vector3, radius: float) -> void:
	for node: Node in world.get_tree().get_nodes_in_group(&"breakable_guardrail"):
		if node is Node3D and (node as Node3D).global_position.distance_to(at) <= radius:
			node.set_meta(&"hits_left", 3)
			node.set_meta(&"last_hit_ms", 0)
			node.set_meta(&"broken", false)
			if node is CollisionObject3D:
				(node as CollisionObject3D).collision_layer = 32
			for child: Node in node.get_children():
				if child is CollisionShape3D:
					(child as CollisionShape3D).disabled = false
			var vis := node.get_node_or_null("Visual") as Node3D
			if vis != null:
				vis.visible = true


func run_motion(label: String, start_xz: Vector2, nose2: Vector2, action: String, power: float,
		speed: float, stop_progress: float, ticks_max: int, required: bool, opts: Dictionary = {}) -> Dictionary:
	var nose3 := Vector3(nose2.x, 0, nose2.y).normalized()
	var travel3 := nose3 if action == "gas" else -nose3
	var travel2 := Vector2(travel3.x, travel3.z)
	var allowed_names: Array = opts.get("allowed_names", WALKABLE_NAMES)
	var slope_mode: bool = bool(opts.get("slope", false))
	var stop_in_place: bool = bool(opts.get("stop_in_place", false))
	var max_wheel_limit: float = float(opts.get("max_wheel_span", MAX_WHEEL_SPAN))
	var max_dy_limit: float = float(opts.get("max_body_dy", 0.30))
	var max_rise_limit: float = float(opts.get("max_rise", 0.35))
	var start := Vector3(start_xz.x, 0, start_xz.y)
	await place(start, nose3, 0.0)
	driver.speed = speed
	driver.bounce_velocity = Vector3.ZERO
	Input.action_press(StringName(action), power)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var start_pos: Vector3 = driver.body.position
	var start_y: float = start_pos.y
	var contacts := {}
	var extra_hits := {}
	var max_body_dy := 0.0
	var max_body_rise := 0.0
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
	for tick: int in range(ticks_max):
		await physics_frame
		tick_count = tick + 1
		var pos: Vector3 = driver.body.position
		var dy: float = pos.y - prev_body.y
		max_body_dy = maxf(max_body_dy, absf(dy))
		max_body_rise = maxf(max_body_rise, pos.y - start_y)
		max_center_step = maxf(max_center_step, absf(pos.y - prev_center))
		prev_center = pos.y
		var progress: float = Vector2(pos.x - start_pos.x, pos.z - start_pos.z).dot(travel2)
		var intended_speed: float = driver.speed if action == "gas" else -driver.speed
		if intended_speed < min_speed:
			min_speed = intended_speed
		if intended_speed < -0.4:
			bounced = true
			reverse_ticks += 1
		max_speed = maxf(max_speed, absf(driver.speed))
		if absf(intended_speed) < 0.2:
			stuck_ticks += 1
			max_stuck = maxi(max_stuck, stuck_ticks)
		else:
			stuck_ticks = 0
		var supported: bool = driver.road_supports(pos, nose3)
		if not supported:
			unsupported_ticks += 1
		if not driver.body.is_on_floor():
			off_floor_ticks += 1
		var wheels := wheel_heights(space, pos, nose3)
		var finite_wheels: Array = []
		for wh: Variant in wheels:
			if is_finite(float(wh)):
				finite_wheels.append(float(wh))
		var wheel_span := 99.0
		if finite_wheels.size() >= 2:
			wheel_span = float(finite_wheels.max()) - float(finite_wheels.min())
		max_wheel_span = maxf(max_wheel_span, wheel_span)
		var contact_names: Array = []
		var contact_info: Array = []
		for ci: int in range(driver.body.get_slide_collision_count()):
			var c: KinematicCollision3D = driver.body.get_slide_collision(ci)
			var collider := c.get_collider() as Node
			var cname := str(collider.name) if collider != null else "none"
			var layer := (collider as CollisionObject3D).collision_layer if collider is CollisionObject3D else 0
			var key := "%s:%d" % [cname, layer]
			contacts[key] = int(contacts.get(key, 0)) + 1
			if not allowed_names.has(cname):
				extra_hits[key] = int(extra_hits.get(key, 0)) + 1
			contact_names.append(cname)
			if c.get_normal().y < 0.7:
				contact_info.append("%s@%.2f n=(%.2f,%.2f,%.2f)" % [cname, c.get_position().y - pos.y,
					c.get_normal().x, c.get_normal().y, c.get_normal().z])
		if (absf(dy) > 0.05 or wheel_span > 0.24 or not supported or intended_speed < -0.4) and events.size() < 30:
			events.append("t%d p=%.2f dy=%+.3f sp=%.2f floor=%s wspan=%.3f sup=%s con=%s %s" % [
				tick, progress, dy, driver.speed, str(driver.body.is_on_floor()), wheel_span,
				str(supported), ",".join(contact_names), ",".join(contact_info)])
		prev_body = pos
		if progress >= stop_progress:
			reached = true
			break
	release()
	await ticks(6)
	if stop_in_place:
		for i: int in range(int(opts.get("stop_ticks", 120))):
			if driver.speed <= 0.15:
				break
			Input.action_press("brake", 1.0)
			await physics_frame
		Input.action_release("brake")
		await ticks(12)
	var final_pos: Vector3 = driver.body.position
	var end_progress: float = Vector2(final_pos.x - start_pos.x, final_pos.z - start_pos.z).dot(travel2)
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
		if max_wheel_span > max_wheel_limit:
			reasons.append("wheel_step")
		if max_body_dy > max_dy_limit:
			reasons.append("body_step")
		if not slope_mode and max_body_rise > max_rise_limit:
			reasons.append("launch")
		if not extra_hits.is_empty():
			reasons.append("non_walkable_contact")
		if stop_in_place:
			if absf(driver.speed) > 0.35:
				reasons.append("not_stopped")
			if end_progress < stop_progress - 1.5:
				reasons.append("rolled_back")
	var result := {
		"label": label, "required": required, "pass": reasons.is_empty(), "reasons": reasons,
		"progress": snappedf(end_progress, 0.01), "reached": reached, "ticks": tick_count,
		"action": action, "speed_set": speed, "power": power, "speed_end": snappedf(driver.speed, 0.01),
		"max_speed": snappedf(max_speed, 0.01), "min_speed": snappedf(min_speed, 0.01),
		"bounced": bounced, "reverse_ticks": reverse_ticks, "stuck_ticks": max_stuck,
		"unsupported_ticks": unsupported_ticks, "off_floor_ticks": off_floor_ticks,
		"max_body_dy": snappedf(max_body_dy, 0.001), "max_body_rise": snappedf(max_body_rise, 0.001),
		"max_wheel_span": snappedf(max_wheel_span, 0.001),
		"max_center_step": snappedf(max_center_step, 0.001), "dy_total": snappedf(final_pos.y - start_y, 0.01),
		"contacts": contacts, "extra_hits": extra_hits, "events": events,
	}
	results.append(result)
	if not reasons.is_empty():
		failures.append("%s: %s" % [label, ",".join(reasons)])
	print("RUN ", JSON.stringify(result))
	return result


func run_barrier_site(label: String, mid: Vector2, along: Vector2, out: Vector2,
		start_out: float, wall_d: float, angle_deg: float, speed: float, gas_power: float,
		expected: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var ang := deg_to_rad(angle_deg)
	var sin_ang := maxf(sin(ang), 0.05)
	var heading: Vector2 = (out * sin(ang) + along * cos(ang)).normalized()
	var travel: float = (wall_d - start_out) / sin_ang
	var start_xz: Vector2 = mid + out * start_out - along * (travel * cos(ang))
	var result: Dictionary = await run_barrier(label, start_xz, heading, mid, out, wall_d,
		speed, gas_power, expected, opts)
	result["angle_deg"] = angle_deg
	result["wall_d"] = wall_d
	result["expected_clearance"] = snappedf(wall_d - start_out, 0.001)
	return result


func run_barrier(label: String, start_xz: Vector2, heading2: Vector2, mid: Vector2, out: Vector2,
		wall_d: float, speed: float, gas_power: float, expected: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var heading3 := Vector3(heading2.x, 0, heading2.y).normalized()
	var ticks_max: int = int(opts.get("ticks_max", 300))
	var settle_ticks: int = int(opts.get("settle_ticks", 150))
	var reverse_ticks_limit: int = int(opts.get("reverse_ticks", 60))
	var max_rise_limit: float = float(opts.get("max_rise", 0.30))
	var max_dy_limit: float = float(opts.get("max_body_dy", 0.30))
	var max_wheel_limit: float = float(opts.get("max_wheel_span", MAX_WHEEL_SPAN))
	var min_reverse_clear: float = float(opts.get("min_reverse_clear", 0.6))
	var reverse_check: bool = bool(opts.get("reverse_check", true))
	if (expected.has("group") and str(expected["group"]) == "breakable_guardrail") or bool(opts.get("reset_guardrails", false)):
		reset_guardrails_near(Vector3(mid.x + out.x * wall_d, 0, mid.y + out.y * wall_d), 12.0)
	var start := Vector3(start_xz.x, 0, start_xz.y)
	await place(start, heading3, 0.0)
	driver.speed = speed
	driver.bounce_velocity = Vector3.ZERO
	Input.action_press("gas", gas_power)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var start_pos: Vector3 = driver.body.position
	var start_y: float = start_pos.y
	var contacts := {}
	var other_wall_hits := {}
	var barrier_contacts := {}
	var events: Array = []
	var max_body_dy := 0.0
	var max_body_rise := 0.0
	var max_wheel_span := 0.0
	var unsupported_ticks := 0
	var off_floor_ticks := 0
	var stuck_ticks := 0
	var max_stuck := 0
	var bounce_episodes := 0
	var started_forward := false
	var prev_speed := 0.0
	var max_speed := 0.0
	var barrier_contact_ticks := 0
	var hit_tick := -1
	var settle_left := 0
	var expected_node: Node = null
	var expected_layer := 0
	var hit_expected := false
	var min_clearance: float = wall_clear(wall_d, mid, out, start_pos)
	var prev_body := start_pos
	var tick_count := 0
	for tick: int in range(ticks_max + settle_ticks + 20):
		await physics_frame
		tick_count = tick + 1
		var pos: Vector3 = driver.body.position
		var dy: float = pos.y - prev_body.y
		max_body_dy = maxf(max_body_dy, absf(dy))
		max_body_rise = maxf(max_body_rise, pos.y - start_y)
		max_speed = maxf(max_speed, absf(driver.speed))
		var supported: bool = driver.road_supports(pos, heading3)
		if not supported:
			unsupported_ticks += 1
		if not driver.body.is_on_floor():
			off_floor_ticks += 1
		if hit_tick < 0 and absf(driver.speed) < 0.2:
			stuck_ticks += 1
			max_stuck = maxi(max_stuck, stuck_ticks)
		else:
			stuck_ticks = 0
		var wheels := wheel_heights(space, pos, heading3)
		var finite_wheels: Array = []
		for wh: Variant in wheels:
			if is_finite(float(wh)):
				finite_wheels.append(float(wh))
		var wheel_span := 99.0
		if finite_wheels.size() >= 4:
			wheel_span = float(finite_wheels.max()) - float(finite_wheels.min())
		max_wheel_span = maxf(max_wheel_span, wheel_span)
		var clearance: float = wall_clear(wall_d, mid, out, pos)
		min_clearance = minf(min_clearance, clearance)
		var wall_contact_now := false
		for ci: int in range(driver.body.get_slide_collision_count()):
			var c: KinematicCollision3D = driver.body.get_slide_collision(ci)
			var collider := c.get_collider() as Node
			var cname := str(collider.name) if collider != null else "none"
			var layer := (collider as CollisionObject3D).collision_layer if collider is CollisionObject3D else 0
			var key := "%s:%d" % [cname, layer]
			contacts[key] = int(contacts.get(key, 0)) + 1
			var n: Vector3 = c.get_normal()
			if n.y < 0.7:
				if expected_match(collider, layer, expected):
					wall_contact_now = true
					barrier_contacts[key] = int(barrier_contacts.get(key, 0)) + 1
					if not hit_expected:
						hit_expected = true
						expected_node = collider
						expected_layer = layer
					if events.size() < 30:
						events.append("hit t%d p=%.2f clr=%.3f sp=%.2f %s n=(%.2f,%.2f,%.2f)" % [
							tick, Vector2(pos.x - start_pos.x, pos.z - start_pos.z).dot(heading2),
							clearance, driver.speed, key, n.x, n.y, n.z])
				else:
					other_wall_hits[key] = int(other_wall_hits.get(key, 0)) + 1
		if wall_contact_now:
			barrier_contact_ticks += 1
			if hit_tick < 0:
				hit_tick = tick
				Input.action_release("gas")
				settle_left = settle_ticks
		if driver.speed > 0.5:
			started_forward = true
		if started_forward and driver.speed < -0.5 and prev_speed > -0.5:
			bounce_episodes += 1
		prev_speed = driver.speed
		prev_body = pos
		if hit_tick >= 0:
			settle_left -= 1
			if settle_left <= 0:
				break
		if tick + 1 >= ticks_max:
			break
	release()
	await ticks(10)
	var settle_speed: float = driver.speed
	var settle_pos: Vector3 = driver.body.position
	var clear_before: float = wall_clear(wall_d, mid, out, settle_pos)
	if reverse_check:
		Input.action_press("brake", 1.0)
		for i: int in range(reverse_ticks_limit):
			await physics_frame
		Input.action_release("brake")
		await ticks(8)
	var reverse_pos: Vector3 = driver.body.position
	var clear_after: float = wall_clear(wall_d, mid, out, reverse_pos)
	var reverse_delta: float = clear_after - clear_before
	var reverse_moved: float = (reverse_pos - settle_pos).dot(-heading3)
	var broke_guardrail := false
	if expected_node != null and expected_node.is_in_group(&"breakable_guardrail"):
		if bool(expected_node.get_meta(&"broken", false)):
			broke_guardrail = true
		if expected_node is CollisionObject3D and (expected_node as CollisionObject3D).collision_layer == 0:
			broke_guardrail = true
	var reasons: Array = []
	if required_check(opts):
		if not hit_expected:
			reasons.append("no_barrier_contact")
		if min_clearance < 0.78:
			reasons.append("clipped")
		if max_body_rise > max_rise_limit:
			reasons.append("climbed")
		if max_body_dy > max_dy_limit:
			reasons.append("body_step")
		if off_floor_ticks > MAX_OFF_FLOOR_TICKS:
			reasons.append("off_floor")
		if unsupported_ticks > MAX_UNSUPPORTED_TICKS:
			reasons.append("unsupported")
		if max_wheel_span > max_wheel_limit:
			reasons.append("wheel_step")
		if bounce_episodes > 1:
			reasons.append("sustained_bounce")
		if broke_guardrail:
			reasons.append("guardrail_broken")
		if absf(settle_speed) > 0.4:
			reasons.append("unsettled")
		if reverse_check and (reverse_delta < min_reverse_clear or reverse_moved < 1.0):
			reasons.append("reverse_failed")
		if max_stuck > MAX_STUCK_TICKS and hit_tick < 0:
			reasons.append("stuck")
	var result := {
		"label": label, "required": required_check(opts), "pass": reasons.is_empty(), "reasons": reasons,
		"speed_set": speed, "power": gas_power, "ticks": tick_count,
		"hit": hit_expected, "hit_tick": hit_tick, "barrier_contact_ticks": barrier_contact_ticks,
		"barrier_contacts": barrier_contacts, "expected_layer": expected_layer,
		"min_clearance": snappedf(min_clearance, 0.001), "start_clearance": snappedf(wall_clear(wall_d, mid, out, start_pos), 0.001),
		"max_body_rise": snappedf(max_body_rise, 0.001), "max_body_dy": snappedf(max_body_dy, 0.001),
		"max_wheel_span": snappedf(max_wheel_span, 0.001), "off_floor_ticks": off_floor_ticks,
		"unsupported_ticks": unsupported_ticks, "bounce_episodes": bounce_episodes,
		"settle_speed": snappedf(settle_speed, 0.01), "reverse_delta": snappedf(reverse_delta, 0.01),
		"reverse_moved": snappedf(reverse_moved, 0.01), "broke_guardrail": broke_guardrail,
		"contacts": contacts, "other_wall_hits": other_wall_hits, "events": events,
	}
	results.append(result)
	if not reasons.is_empty():
		failures.append("%s: %s" % [label, ",".join(reasons)])
	print("RUN ", JSON.stringify(result))
	return result


func required_check(opts: Dictionary) -> bool:
	return bool(opts.get("required", true))


func run_extended() -> void:
	var walk_edge := 6.0
	# Low curb: North 20th Street, sidewalk 0.135 m above road, grass 0.308 m below sidewalk.
	var low := site_edge("osm/way/6040766/2", 1.0)
	if low.is_empty():
		failures.append("low_curb: missing edge")
	else:
		var mid: Vector2 = low.mid
		var along: Vector2 = low.along
		var out: Vector2 = low.out
		for angle_deg: float in [90.0, 60.0, 30.0]:
			for speed: float in [0.0, 6.0, 10.0]:
				var ang := deg_to_rad(angle_deg)
				var heading: Vector2 = (out * sin(ang) + along * cos(ang)).normalized()
				var start_out := 1.5
				var end_out := walk_edge + 0.8
				var travel := (end_out - start_out) / sin(ang)
				var start_xz: Vector2 = mid + out * start_out - along * (travel * cos(ang) * 0.5)
				await run_motion("low_curb road->walk->grass %.0fdeg sp%.0f" % [angle_deg, speed],
					start_xz, heading, "gas", 1.0, speed, travel, 240, true,
					{"max_wheel_span": 0.45, "max_body_dy": 0.30, "max_rise": 0.35})
		for extra: float in [2.0, 5.0]:
			var back_start: Vector2 = mid + out * (walk_edge + extra)
			await run_motion("low_curb grass->walk->road d%.1f" % extra,
				back_start, -out, "gas", 1.0, 0.0, walk_edge + extra - 1.0, 280, true,
				{"max_wheel_span": 0.45, "max_body_dy": 0.30, "max_rise": 0.35})
		var slow_start: Vector2 = mid + out * (walk_edge + 5.0)
		await run_motion("low_curb grass->walk slow gas0.3", slow_start, -out, "gas", 0.3, 0.0,
			5.5, 400, true, {"max_wheel_span": 0.45, "max_body_dy": 0.30, "max_rise": 0.35})
		await run_motion("low_curb reverse grass->road 90deg", mid + out * 8.0, out, "brake", 1.0,
			0.0, 6.8, 320, true, {"max_wheel_span": 0.45, "max_body_dy": 0.30, "max_rise": 0.35})
		var walk_start: Vector2 = mid + out * 5.0
		await run_motion("low_curb walk->road sp5", walk_start, -out, "gas", 1.0, 5.0, 4.5, 180, true,
			{"max_wheel_span": 0.45, "max_body_dy": 0.30, "max_rise": 0.35})

	# Tall curb: North 22nd Street, 0.30 m walkable step (original 68-case site).
	# The original matrix already covers road/grass approaches at 90/60/30/20 deg
	# and 0/6/10 m/s; add angled grass return and reversing from grass.
	var tall := site_edge("osm/way/6033095/6", -1.0)
	if tall.is_empty():
		failures.append("tall_curb: missing edge")
	else:
		var mid: Vector2 = tall.mid
		var along: Vector2 = tall.along
		var out: Vector2 = tall.out
		var tall_opts := {"max_wheel_span": 0.45, "max_body_dy": 0.35, "max_rise": 0.48}
		var tall_ang := deg_to_rad(60.0)
		var tall_heading: Vector2 = (out * sin(tall_ang) + along * cos(tall_ang)).normalized()
		var tall_len: float = 7.0 / sin(tall_ang)
		var tall_start: Vector2 = mid + out * 8.0 - along * (tall_len * cos(tall_ang) * 0.5)
		await run_motion("tall_curb grass->road 60deg sp0", tall_start, -tall_heading, "gas", 1.0,
			0.0, tall_len, 360, true, tall_opts)
		await run_motion("tall_curb reverse grass->road 90deg", mid + out * 8.0, out, "brake", 1.0,
			0.0, 6.8, 340, true, tall_opts)
		var tall_rev_ang := deg_to_rad(45.0)
		var tall_rev_heading: Vector2 = (out * sin(tall_rev_ang) + along * cos(tall_rev_ang)).normalized()
		var tall_rev_len: float = 6.8 / sin(tall_rev_ang)
		var tall_rev_start: Vector2 = mid + out * 8.0 - along * (tall_rev_len * cos(tall_rev_ang) * 0.5)
		await run_motion("tall_curb reverse grass->road 45deg", tall_rev_start, -tall_rev_heading, "brake", 1.0,
			0.0, tall_rev_len, 380, true, tall_opts)

	# Closely spaced sidewalk and building boundary: South 17th Street.
	var s17 := site_edge("osm/way/6034896/6", 1.0)
	if s17.is_empty():
		failures.append("building_boundary: missing edge")
	else:
		var mid: Vector2 = s17.mid
		var along: Vector2 = s17.along
		var out: Vector2 = s17.out
		var building := {"name": "StaticBody3D", "layer": 1}
		for cfg: Dictionary in [
			{"angle": 90.0, "speed": 0.0}, {"angle": 90.0, "speed": 6.0},
			{"angle": 90.0, "speed": 10.0}, {"angle": 60.0, "speed": 6.0},
			{"angle": 60.0, "speed": 10.0}, {"angle": 30.0, "speed": 6.0},
		]:
			var angle_deg: float = float(cfg["angle"])
			var speed: float = float(cfg["speed"])
			await run_barrier_site("building_boundary %.0fdeg sp%.0f" % [angle_deg, speed],
				mid, along, out, 2.0, 6.79, angle_deg, speed, 1.0, building,
				{"max_rise": 0.40, "max_body_dy": 0.30, "max_wheel_span": 0.45, "ticks_max": 360})

	# Expressway-cap concrete retaining walls (TunnelWallCollision) behind the
	# breakable I-95 shoulder guardrails. Approach fast enough to break the rail
	# as designed, then verify the concrete wall stops the truck cleanly.
	var cap_mid := Vector2(-1587.0, -600.8)
	var cap_along := Vector2(0.773, 0.634).normalized()
	var cap_base_out := Vector2(-cap_along.y, cap_along.x)
	var retaining := {"name": "TunnelWallCollision", "layer": 32}
	for spec: Dictionary in [{"sgn": -1.0, "wall_d": 5.69}, {"sgn": 1.0, "wall_d": 5.69}]:
		var sgn: float = float(spec["sgn"])
		var wall_d: float = float(spec["wall_d"])
		var out: Vector2 = cap_base_out * sgn
		for speed: float in [16.5, 18.0]:
			await run_barrier_site("retaining_wall sgn%.0f 90deg sp%.1f" % [sgn, speed],
				cap_mid, cap_along, out, 0.0, wall_d, 90.0, speed, 1.0, retaining,
				{"max_rise": 0.30, "max_body_dy": 0.30, "max_wheel_span": 0.45,
				"ticks_max": 360, "settle_ticks": 180, "reset_guardrails": true, "reverse_check": false})

	# I-95 bridge edge guardrails (layer 32, breakable_guardrail).
	var bridge_mid := Vector2(-747.8, -241.7)
	var bridge_along := Vector2(0.074, -0.997).normalized()
	var bridge_out := Vector2(-bridge_along.y, bridge_along.x)
	var guardrail := {"group": "breakable_guardrail", "layer": 32}
	for cfg: Dictionary in [
		{"angle": 90.0, "speed": 6.0, "along_offset": 0.0},
		{"angle": 90.0, "speed": 10.0, "along_offset": 0.0},
		{"angle": 60.0, "speed": 8.0, "along_offset": 12.0},
		{"angle": 30.0, "speed": 8.0, "along_offset": -12.0},
	]:
		var angle_deg: float = float(cfg["angle"])
		var speed: float = float(cfg["speed"])
		var along_offset: float = float(cfg["along_offset"])
		var mid: Vector2 = bridge_mid + bridge_along * along_offset
		await run_barrier_site("bridge_guardrail %.0fdeg sp%.0f" % [angle_deg, speed],
			mid, bridge_along, bridge_out, 0.0, 5.71, angle_deg, speed, 1.0, guardrail,
			{"max_rise": 0.30, "max_body_dy": 0.30, "max_wheel_span": 0.45, "ticks_max": 320})

	# Libby Hill sloped embankment: uphill, downhill, reversing uphill and stopping on slope.
	var slope_opts := {"slope": true, "max_wheel_span": 1.50, "max_body_dy": 0.30}
	await run_motion("slope uphill 90deg sp0", Vector2(264, 427), Vector2(1, 0), "gas", 1.0,
		0.0, 16.0, 360, true, slope_opts)
	await run_motion("slope uphill 90deg sp6", Vector2(264, 427), Vector2(1, 0), "gas", 1.0,
		6.0, 16.0, 300, true, slope_opts)
	await run_motion("slope uphill 90deg sp10", Vector2(264, 427), Vector2(1, 0), "gas", 1.0,
		10.0, 16.0, 260, true, slope_opts)
	await run_motion("slope downhill 90deg sp0", Vector2(280, 427), Vector2(-1, 0), "gas", 1.0,
		0.0, 14.0, 340, true, slope_opts)
	await run_motion("slope downhill 90deg sp6", Vector2(280, 427), Vector2(-1, 0), "gas", 1.0,
		6.0, 14.0, 280, true, slope_opts)
	await run_motion("slope reverse uphill 90deg", Vector2(264, 427), Vector2(-1, 0), "brake", 1.0,
		0.0, 12.0, 380, true, slope_opts)
	var slope_stop_opts := {"slope": true, "max_wheel_span": 1.50, "max_body_dy": 0.30, "stop_in_place": true}
	await run_motion("slope stop on grade sp6", Vector2(268, 427), Vector2(1, 0), "gas", 1.0,
		6.0, 6.0, 240, true, slope_stop_opts)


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
	var original_runs := results.size()
	await run_extended()
	var report_path := OS.get_environment("RVA_SUAV_TRANSITIONS_REPORT")
	var summary := {
		"generated": Time.get_datetime_string_from_system(true),
		"runs": results.size(),
		"original_runs": original_runs,
		"extended_runs": results.size() - original_runs,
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
