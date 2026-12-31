# Opt-in diagnostic mode for the freeway verifier.
# Extends verify_freeways.gd. Enable with RVA_FREEWAY_DIAGNOSTICS=1.
# Writes a machine-readable JSON report to RVA_FREEWAY_DIAGNOSTICS_REPORT.
extends "res://tools/verify_freeways.gd"

const DIAGNOSTICS_ENV := "RVA_FREEWAY_DIAGNOSTICS"
const DIAGNOSTICS_REPORT_ENV := "RVA_FREEWAY_DIAGNOSTICS_REPORT"

var _diag_enabled := false
var _diag_report_path := ""
var _diag_captures: Array = []

func _initialize() -> void:
	_diag_enabled = OS.get_environment(DIAGNOSTICS_ENV) == "1"
	_diag_report_path = OS.get_environment(DIAGNOSTICS_REPORT_ENV)
	run.call_deferred()

func _classify_stop(driver) -> String:
	if not driver.boundary_message.is_empty():
		return "boundary_message"
	if driver.speed < 0.4:
		return "stall"
	if not driver.body.is_on_floor():
		return "support_failure"
	return "completed"

func _capture(driver, world, route, progress, length) -> Dictionary:
	var pos: Vector3 = driver.body.position
	var space = world.get_world_3d().direct_space_state
	var road_y := pos.y
	var terrain_y := pos.y
	var rq := PhysicsRayQueryParameters3D.create(Vector3(pos.x, pos.y + 4.0, pos.z), Vector3(pos.x, pos.y - 4.0, pos.z), 2)
	var road_hit := space.intersect_ray(rq)
	if not road_hit.is_empty():
		road_y = road_hit.position.y
	var tq := PhysicsRayQueryParameters3D.create(Vector3(pos.x, pos.y + 80.0, pos.z), Vector3(pos.x, pos.y - 80.0, pos.z), 1)
	var terrain_hit := space.intersect_ray(tq)
	if not terrain_hit.is_empty():
		terrain_y = terrain_hit.position.y
	var contacts := []
	for n in driver.body.get_slide_collision_count():
		var c = driver.body.get_slide_collision(n)
		contacts.append({"collider_path": str(c.get_collider().get_path()) if c.get_collider() != null else "",
			"normal": [c.get_normal().x, c.get_normal().y, c.get_normal().z],
			"position": [c.get_position().x, c.get_position().y, c.get_position().z]})
	var supported := false
	var sr_collider := ""
	var sr_normal := Vector3(0, 1, 0)
	var sr_pos := Vector3.ZERO
	var sr_dist := 0.0
	var sq := PhysicsRayQueryParameters3D.create(Vector3(pos.x, pos.y + 4.0, pos.z), Vector3(pos.x, pos.y - 4.0, pos.z), 2 | 16 | 8 | 1)
	var sr_hit := space.intersect_ray(sq)
	if not sr_hit.is_empty():
		supported = true
		sr_collider = str(sr_hit.collider.get_path()) if sr_hit.collider != null else ""
		sr_normal = sr_hit.normal
		sr_pos = sr_hit.position
		sr_dist = pos.y - sr_hit.position.y
	var cells := []
	var stream = world.get_node("GISLayers")
	for pth in stream.loaded_paths():
		cells.append(str(pth))
	return {
		"stop_reason": _classify_stop(driver),
		"progress_m": progress,
		"route_length_m": length,
		"progress_ratio": (progress / length) if length > 0.0 else 0.0,
		"route_segment": {"way_id": (route[0] if not route.is_empty() else 0), "route_index": 0, "segment_index": 0, "progress_m": progress},
		"road_elevation_m": road_y,
		"terrain_elevation_m": terrain_y,
		"elevation_gap_m": road_y - terrain_y,
		"vehicle_state": {"position": [pos.x, pos.y, pos.z], "yaw": driver.yaw, "speed_mps": driver.speed,
			"velocity": [driver.body.velocity.x, driver.body.velocity.y, driver.body.velocity.z],
			"on_floor": driver.body.is_on_floor(), "boundary_message": driver.boundary_message, "elapsed_ticks": 0},
		"collision_contacts": contacts,
		"support_raycast": {"supported": supported, "hit_collider": sr_collider,
			"hit_normal": [sr_normal.x, sr_normal.y, sr_normal.z],
			"hit_position": [sr_pos.x, sr_pos.y, sr_pos.z], "hit_distance": sr_dist},
		"nearby_loaded_cells": cells,
		"raw": {"route": route},
	}

func run() -> void:
	# Base verifier logic with diagnostic capture on stop.
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	for i in 10:
		await physics_frame
	var ways := {}
	for way in preload("res://tools/metro_network.gd").ways:
		ways[int(way.id)] = way.pts
	var failures := 0
	for route in routes():
		var curve := Curve3D.new()
		var start := Vector3.ZERO
		for id in route:
			var pts: Array = ways[absi(id)].duplicate()
			if id < 0:
				pts.reverse()
			for p in pts:
				var v := Vector3(p[0], 0, p[2])
				if curve.point_count == 0:
					start = v + Vector3.UP * p[1]
				elif v.distance_to(curve.get_point_position(curve.point_count - 1)) < .01:
					continue
				elif p == pts[0]:
					push_error("Disconnected way: " + str(id))
					quit(1)
					return
				curve.add_point(v)
		world.get_node("GISLayers").load_now(start)
		driver.body.position = start + Vector3.UP * .04
		driver.body.velocity = Vector3.ZERO
		driver.speed = 0
		var axis := curve.sample_baked(5) - curve.sample_baked(0)
		driver.yaw = atan2(axis.x, axis.z)
		var progress := 0.0
		var length := curve.get_baked_length()
		var last := 0.0
		var previous_y: float = driver.body.position.y
		var peak_step := 0.0
		var stopped := false
		for frame in range(ceili(length * 8.0) + 600):
			var at: Vector3 = driver.body.position
			peak_step = maxf(peak_step, absf(at.y - previous_y))
			previous_y = at.y
			if frame > 0 and not driver.boundary_message.is_empty():
				if not stopped:
					for n in driver.body.get_slide_collision_count():
						var collision = driver.body.get_slide_collision(n)
						print(collision.get_collider().get_path(), " normal=", collision.get_normal())
					print(driver.boundary_message, " at ", driver.body.position, " frame=", frame)
					if _diag_enabled:
						_diag_captures.append(_capture(driver, world, route, progress, length))
				stopped = true
			at.y = 0
			progress = curve.get_closest_offset(at)
			if progress >= length - 3:
				break
			if frame % 180 == 179:
				if progress - last < 2:
					for index in driver.body.get_slide_collision_count():
						var hit = driver.body.get_slide_collision(index)
						print(hit.get_collider().get_path(), " normal=", hit.get_normal(), " point=", hit.get_position(), " speed=", driver.speed)
					if _diag_enabled:
						_diag_captures.append(_capture(driver, world, route, progress, length))
					break
				last = progress
			var delta := curve.sample_baked(progress + 7) - at
			var error := wrapf(atan2(delta.x, delta.z) - driver.yaw, -PI, PI)
			var steer := clampf(-atan(5.3 * sin(error) / 7) / .46, -1, 1)
			Input.action_release("left")
			Input.action_release("right")
			Input.action_press("right" if steer > 0 else "left", absf(steer))
			Input.action_press("gas")
			await physics_frame
		for action in ["gas", "left", "right"]:
			Input.action_release(action)
		print("Crossing ", route, " vertical step=", peak_step, " stopped=", stopped, " progress=", progress, " of ", length, " at ", driver.body.position, " ", driver.boundary_message)
		if stopped or peak_step > 0.20 or progress < length - 3 or not driver.body.is_on_floor():
			failures += 1
			if _diag_enabled:
				_diag_captures.append(_capture(driver, world, route, progress, length))
	# Write diagnostics report if enabled
	if _diag_enabled and not _diag_report_path.is_empty():
		var file := FileAccess.open(_diag_report_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"schema": "rva-freeway-crossing-diagnostics/1", "captures": _diag_captures}, "  ") + "\n")
			file.close()
			print("DIAGNOSTICS REPORT:", _diag_report_path)
	quit(1 if failures else 0)