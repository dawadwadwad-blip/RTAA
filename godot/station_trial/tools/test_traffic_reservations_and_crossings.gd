extends SceneTree
## Focused regression suite for deterministic intersection reservations,
## active crossing pedestrian yielding (LOD_NEAR and LOD_MID), and the three
## preserved f466830 fixes (on-foot overlap, on-foot spawn path, slot-0 yielding).

const TRAFFIC_SCRIPT := preload("res://ambient_traffic.gd")
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const DT := 1.0 / 30.0

class MockDriver extends Node:
	var body: Node3D
	var walker: Node3D = null
	var on_foot := false
	var ambient: Node = null

	func road_height(_p: Vector3) -> float:
		return 25.5

class MockPedestrians extends Node:
	var crossing: Array[Vector3] = []
	func crossing_positions() -> Array[Vector3]:
		return crossing

var results: Array[Dictionary] = []
var failed := 0

func _check(name: String, ok: bool, detail: String) -> void:
	results.append({"name": name, "passed": ok, "detail": detail})
	if not ok:
		failed += 1
	print("[%s] %s — %s" % ["PASS" if ok else "FAIL", name, detail])

func _place_on_route(traffic: Node, v: Dictionary, travel_m: float, spd: float, lod_tier: int) -> void:
	var n: Node3D = v.node
	n.show()
	v.density_enabled = true
	v.completed = false
	v.travel = travel_m
	v.speed = spd
	v.lod = lod_tier
	v.wait_secs = 0.0
	v.stuck_secs = 0.0
	var pose: Dictionary = traffic._sample_route_pose(v.geom, travel_m)
	var pos: Vector3 = pose.pos
	pos.y = 25.5
	var dir: Vector3 = pose.dir
	var back := -dir
	var side := back.cross(Vector3.UP).normalized()
	n.global_transform = Transform3D(Basis(back, side.cross(back), side), pos)
	v.last_y = 25.5
	var cleared: Array = v.cleared
	for i in range(cleared.size()):
		cleared[i] = (float(v.stops[i].stop_at) < travel_m - 0.5)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var root3d := Node3D.new()
	root.add_child(root3d)

	var driver := MockDriver.new()
	root3d.add_child(driver)
	var car := Node3D.new()
	root3d.add_child(car)
	var walker := Node3D.new()
	root3d.add_child(walker)
	driver.body = car
	driver.walker = walker

	var peds := MockPedestrians.new()
	root3d.add_child(peds)
	driver.ambient = peds

	var traffic := TRAFFIC_SCRIPT.new()
	traffic.config_path = CONFIG_PATH
	traffic.traffic_density = 1.0
	root3d.add_child(traffic)
	await process_frame

	# Keep player car far from test intersections unless a specific check moves it
	car.global_position = Vector3(500.0, 26.4, 500.0)

	# --- 1. High-density cross-route reservation exclusivity ---
	var inter_id := ""
	var va: Dictionary = {}
	var vb: Dictionary = {}
	var stop_a: Dictionary = {}
	var stop_b: Dictionary = {}
	for i in range(traffic.vehicles.size()):
		var v1: Dictionary = traffic.vehicles[i]
		for s1: Dictionary in v1.stops:
			var id1 := String(s1.get("id", ""))
			if id1.is_empty():
				continue
			for j in range(i + 1, traffic.vehicles.size()):
				var v2: Dictionary = traffic.vehicles[j]
				if String(v2.route_id) == String(v1.route_id):
					continue
				for s2: Dictionary in v2.stops:
					if String(s2.get("id", "")) == id1:
						inter_id = id1
						va = v1
						vb = v2
						stop_a = s1
						stop_b = s2
						break
				if not inter_id.is_empty():
					break
			if not inter_id.is_empty():
				break
		if not inter_id.is_empty():
			break

	_check("shared_cross_route_intersection_found", not inter_id.is_empty(), "inter_id=%s route_a=%s route_b=%s" % [inter_id, String(va.get("route_id", "")), String(vb.get("route_id", ""))])
	if not inter_id.is_empty():
		var stop_at_a := float(stop_a.stop_at)
		var stop_at_b := float(stop_b.stop_at)
		var center: Vector3 = stop_a.center
		var clear_r := float(stop_a.clearance_radius)
		# Place A holding the reservation inside the box and B waiting at stop line
		traffic._reserve_intersection(inter_id, int(va.slot), center, clear_r, stop_at_a)
		_place_on_route(traffic, va, stop_at_a + 1.5, 4.0, traffic.LOD_NEAR)
		_place_on_route(traffic, vb, stop_at_b, 0.0, traffic.LOD_NEAR)
		vb.wait_secs = float(stop_b.stop_seconds) + 0.5
		var waits_before := int(traffic.total_reservation_waits)
		traffic._step_vehicle(vb, DT, driver, traffic.LOD_NEAR, null)
		var b_blocked_by_res := (float(vb.speed) == 0.0 and int(traffic.total_reservation_waits) > waits_before)
		_check("reservation_blocks_conflicting_cross_route", b_blocked_by_res, "b_speed=%.2f waits_delta=%d" % [float(vb.speed), int(traffic.total_reservation_waits) - waits_before])

		# Even past gridlock timeout, B must NOT steal an actively reserved box
		vb.wait_secs = float(traffic.gridlock_timeout_s) + 1.0
		var rec_before := int(traffic.total_gridlock_recoveries)
		traffic._step_vehicle(vb, DT, driver, traffic.LOD_NEAR, null)
		_check("gridlock_does_not_steal_active_reservation", float(vb.speed) == 0.0 and int(traffic.total_gridlock_recoveries) == rec_before, "b_speed=%.2f rec_delta=%d" % [float(vb.speed), int(traffic.total_gridlock_recoveries) - rec_before])

		# Resetting A immediately releases the reservation so B can proceed
		traffic._reset_vehicle(va, 1.0)
		var res_after_reset := bool(traffic._is_reserved_by_other(inter_id, int(vb.slot)))
		_check("reset_releases_reservation_immediately", not res_after_reset, "reserved_after_reset=%s" % str(res_after_reset))

		# TTL expiry releases stale reservation without deadlock
		traffic._reserve_intersection(inter_id, int(va.slot), center, clear_r, stop_at_a)
		traffic._sim_time += maxf(traffic.gridlock_timeout_s, 6.0) + 0.5
		var res_after_ttl := bool(traffic._is_reserved_by_other(inter_id, int(vb.slot)))
		_check("reservation_ttl_expires_cleanly", not res_after_ttl, "reserved_after_ttl=%s" % str(res_after_ttl))

		# Exiting past clearance distance releases reservation during _prune_reservations
		traffic._reserve_intersection(inter_id, int(va.slot), center, clear_r, stop_at_a)
		_place_on_route(traffic, va, minf(float(va.length) - 0.5, stop_at_a + clear_r + 12.0), 5.0, traffic.LOD_NEAR)
		traffic._prune_reservations()
		var res_after_exit := bool(traffic._is_reserved_by_other(inter_id, int(vb.slot)))
		_check("exit_releases_reservation", not res_after_exit, "reserved_after_exit=%s" % str(res_after_exit))

	# --- 2. Active crossing pedestrian yield (LOD_NEAR and LOD_MID) ---
	for lod_label in ["LOD_NEAR", "LOD_MID"]:
		var lod_val: int = int(traffic.LOD_NEAR) if lod_label == "LOD_NEAR" else int(traffic.LOD_MID)
		var pv: Dictionary = traffic.vehicles[0]
		traffic._reset_vehicle(pv, 0.0)
		var travel_p := minf(25.0, float(pv.length) * 0.25)
		_place_on_route(traffic, pv, travel_p, 6.0, lod_val)
		var ppose: Dictionary = traffic._sample_route_pose(pv.geom, travel_p)
		var ppos: Vector3 = ppose.pos
		ppos.y = 25.5
		var pdir: Vector3 = ppose.dir
		# Place actively crossing pedestrian 5.0m directly ahead in vehicle corridor
		peds.crossing = [ppos + pdir * 5.0]
		var yields_before := int(traffic.total_active_crossing_yields)
		for _step in range(40):
			traffic._step_vehicle(pv, DT, driver, lod_val, null)
		var dist_to_ped := Vector2((pv.node as Node3D).global_position.x - peds.crossing[0].x, (pv.node as Node3D).global_position.z - peds.crossing[0].z).length()
		var yielded := (int(traffic.total_active_crossing_yields) > yields_before and dist_to_ped >= 3.2 and float(pv.speed) < 0.5)
		_check("active_crossing_yield_%s" % lod_label.to_lower(), yielded, "yields_delta=%d dist_m=%.2f speed=%.2f" % [int(traffic.total_active_crossing_yields) - yields_before, dist_to_ped, float(pv.speed)])
		# Clear pedestrian -> vehicle must resume moving
		peds.crossing = []
		var speed_before := float(pv.speed)
		for _step in range(10):
			traffic._step_vehicle(pv, DT, driver, lod_val, null)
		_check("active_crossing_resume_%s" % lod_label.to_lower(), float(pv.speed) > speed_before, "speed_before=%.2f speed_after=%.2f" % [speed_before, float(pv.speed)])

	# --- 3. Preserved f466830 regression checks ---
	var test_pos := Vector3(-140.33, 25.5, -181.37)
	driver.on_foot = true
	car.global_position = test_pos + Vector3(45.0, 0.9, 0.0)
	walker.global_position = test_pos + Vector3(0.0, 0.05, 0.0)
	_check("on_foot_overlap_checks_walker_not_parked_car", bool(traffic._overlaps_player_body(driver, test_pos, Vector3.RIGHT)), "preserved from f466830")
	_check("on_foot_spawn_path_checks_walker_not_parked_car", bool(traffic._is_in_player_immediate_path(driver, test_pos + Vector3(5.0, 0.0, 0.0))), "preserved from f466830")
	driver.on_foot = false

	var v0: Dictionary = traffic.vehicles[0]
	var v1: Dictionary = traffic.vehicles[1]
	var box_c := Vector3(-140.0, 25.5, -181.0)
	(v1.node as Node3D).visible = true
	(v1.node as Node3D).global_position = box_c
	v1.speed = 5.0
	car.global_position = box_c + Vector3(80.0, 0.9, 0.0)
	_check("slot0_yields_to_moving_higher_slot_in_box", bool(traffic._intersection_occupied(driver, box_c, 12.0, int(v0.slot))), "preserved from f466830")

	# --- 4. Same-tick per-tick cache reservation exclusivity ---
	if not inter_id.is_empty():
		traffic._box_reservations.clear()
		var stop_at_a2 := float(stop_a.stop_at)
		var stop_at_b2 := float(stop_b.stop_at)
		_place_on_route(traffic, va, stop_at_a2, 0.0, traffic.LOD_NEAR)
		_place_on_route(traffic, vb, stop_at_b2, 0.0, traffic.LOD_NEAR)
		# Disable all other vehicles so only va and vb contest inter_id inside update_traffic()
		var saved_enabled: Array[bool] = []
		for vv: Dictionary in traffic.vehicles:
			saved_enabled.append(bool(vv.density_enabled))
			vv.density_enabled = (int(vv.slot) == int(va.slot) or int(vv.slot) == int(vb.slot))
		# Make both ready to enter immediately on this exact tick
		va.wait_secs = float(stop_a.stop_seconds) + 0.5
		vb.wait_secs = float(stop_b.stop_seconds) + 0.5
		# Keep player far enough that neither is despawned/recycled, but inside near radius
		var box_mid: Vector3 = stop_a.center
		car.global_position = box_mid + Vector3(40.0, 0.9, 40.0)
		var waits_before_tick := int(traffic.total_reservation_waits)
		var stops_before_tick := int(traffic.total_intersection_stops)
		# Execute ONE real update_traffic() tick (activates _tick_cache_valid = true)
		traffic.update_traffic(DT, driver, car.global_position)
		var owner_slot := int((traffic._box_reservations.get(inter_id, {}) as Dictionary).get("slot", -1))
		var first_entered := (int(traffic.total_intersection_stops) == stops_before_tick + 1)
		var second_blocked := (int(traffic.total_reservation_waits) >= waits_before_tick + 1 and owner_slot == int(va.slot))
		var b_still_stopped := (float(vb.speed) == 0.0)
		# Restore density flags
		for idx in range(traffic.vehicles.size()):
			traffic.vehicles[idx].density_enabled = saved_enabled[idx]
		_check(
			"same_tick_cache_blocks_second_vehicle",
			first_entered and second_blocked and b_still_stopped,
			"stops_delta=%d waits_delta=%d owner=%d va=%d vb=%d vb_speed=%.2f" % [
				int(traffic.total_intersection_stops) - stops_before_tick,
				int(traffic.total_reservation_waits) - waits_before_tick,
				owner_slot, int(va.slot), int(vb.slot), float(vb.speed)
			]
		)

	var passed := results.size() - failed
	print("RESERVATION_CROSSING_SUMMARY passed=%d failed=%d total=%d" % [passed, failed, results.size()])
	quit(0 if failed == 0 else 1)
