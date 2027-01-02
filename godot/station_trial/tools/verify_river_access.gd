extends SceneTree
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String) -> bool:
	if ok:
		print("  ok ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return ok

func press_kayak() -> void:
	Input.action_press("kayak")
	await physics_frame
	Input.action_release("kayak")
	await physics_frame

func place_boat(d, r, x: float, north: bool, load_collision := true) -> Vector3:
	var bz: float = r.bank(r.NORTH if north else r.SOUTH, x)
	var p := Vector3(x, r.level(x), bz + (10.0 if north else -10.0))
	if load_collision:
		d.survey_stream.load_now(p)
		# Keep the active boat on this reach while the city stream settles.
		r.afloat = true
		r.beached = false
		r.boat.position = p
		await physics_frame
		await physics_frame
		r.approach_cache.clear()
		var lim: Dictionary = r.shore_limits_at(x)
		var lz: float = float(lim.north) if north else float(lim.south)
		if not is_nan(lz):
			p.z = lz + (0.05 if north else -0.05)
	d.on_foot = true
	d.walker.step_out(p + Vector3.UP * 0.3, 0.0)
	r.stop = 0 if north else 1
	r.launch()
	r.afloat = true
	r.inflation = 0
	r.beached = false
	r.boat_vel = Vector2.ZERO
	r.yaw = 0.0
	r.boat.scale = Vector3.ONE
	r.boat.position = p
	r.boat.rotation = Vector3.ZERO
	r.ren.show()
	r.boat.show()
	d.walker.animation.get_parent().hide()
	await physics_frame
	await physics_frame
	return p

func shore_round_trip(d, r, x: float, north: bool, label: String, explore := true) -> void:
	print("shore ", label, " x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	if not check(bool(a.get("possible", false)), label + " landing detectable"):
		print("    reason=", a.get("reason", "?"))
		return
	var water: float = r.level(x)
	var lp: Vector3 = a.land_pos
	check(lp.y >= water + 0.20, label + " landing is dry above water")
	check(float(a.normal_y) >= 0.74, label + " landing slope is walkable")
	check(float(a.distance) <= 16.0, label + " landing is within reach")
	await physics_frame
	await physics_frame
	check(d.status.text.contains("Land on shore"), label + " shows subtle landing prompt")
	var floors_before: int = d.walker.fall_through_count
	await press_kayak()
	for j in 20:
		await physics_frame
	check(not r.afloat and r.beached, label + " disembarks and leaves kayak beached")
	check(r.boat.visible, label + " kayak stays visible at landing location")
	check(d.walker.is_on_floor(), label + " Wilson stands on terrain")
	check(d.walker.fall_through_count == floors_before, label + " Wilson does not fall through terrain")
	check(d.walker.position.y >= water + 0.20, label + " Wilson does not wade underwater")
	check(d.walker.position.distance_to(r.beach_land_pos) < 0.6, label + " Wilson lands at the probed position")
	var standing: Vector3 = d.walker.position
	if explore:
		Input.action_press("gas")
		for j in 60:
			await physics_frame
		Input.action_release("gas")
		check(d.walker.position.distance_to(standing) > 0.6, label + " Wilson can explore on foot")
		check(d.walker.position.y >= water + 0.20 and d.walker.fall_through_count == floors_before, label + " foot exploration stays dry and stable")
	else:
		check(d.walker.is_on_floor() and d.walker.position.distance_to(standing) < 0.01, label + " narrow shelf keeps Wilson standing")
		check(d.walker.position.y >= water + 0.20, label + " narrow shelf stays dry")
	d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
	for j in 20:
		await physics_frame
	check(d.interaction_message.contains("Reboard"), label + " shows reboard hint")
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, label + " reboards beached kayak")
	check(r.ren.visible, label + " Wilson returns to paddling pose")
	var before: Vector3 = r.boat.position
	var stroke := "gas" if north else "brake"
	Input.action_press(stroke)
	for j in 40:
		await physics_frame
	Input.action_release(stroke)
	check(r.afloat and r.boat.position.distance_to(before) > 0.5, label + " resumes paddling")

func blocked_shore_check(d, r, x: float, north: bool, expected: String, label: String) -> void:
	print("blocked ", label, " x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	check(not bool(a.get("possible", false)), label + " rejects landing")
	if expected == "*":
		check(not str(a.get("reason", "")).is_empty(), label + " reports specific reason")
	elif not expected.is_empty():
		check(str(a.get("reason", "")).contains(expected), label + " reports specific reason")
	await physics_frame
	await physics_frame
	check(d.status.text.contains("No landing"), label + " shows blocked status")
	for attempt in 3:
		await press_kayak()
		await physics_frame
		check(r.afloat and not r.beached, label + " stays afloat after blocked landing" if attempt == 0 else label + " stays afloat on blocked retry %d" % (attempt + 1))
		check(d.interaction_message.contains("Cannot land here"), label + " gives clear feedback" if attempt == 0 else label + " repeats clear feedback %d" % (attempt + 1))

func obstacle_shore_check(d, r, x: float, north: bool) -> void:
	print("obstacle shore x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	if not check(bool(a.get("possible", false)), "clear shore before obstruction"):
		return
	var lp: Vector3 = a.land_pos
	r.obstacles.append(Vector3(lp.x, lp.z, 24.0))
	var blocked: Dictionary = r.landing_assessment(d, p)
	check(not bool(blocked.get("possible", false)), "runtime rock or pier blocks landing")
	check(str(blocked.get("reason", "")).contains("Rocks or pier"), "obstruction reports rocks or pier")
	await physics_frame
	await physics_frame
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, "obstructed landing stays afloat")
	check(d.interaction_message.contains("Cannot land here"), "obstruction gives clear feedback")
	r.obstacles.pop_back()

func repeated_cycle_check(d, r, x: float, north: bool, count: int) -> void:
	print("repeated embark/disembark x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	for i in count:
		var a: Dictionary = r.landing_assessment(d, r.boat.position)
		if not check(bool(a.get("possible", false)), "cycle %d detects shore" % (i + 1)):
			return
		await physics_frame
		await press_kayak()
		for j in 12:
			await physics_frame
		check(not r.afloat and r.beached, "cycle %d lands" % (i + 1))
		check(d.walker.position.y >= r.level(d.walker.position.x) + 0.20, "cycle %d stands dry" % (i + 1))
		d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
		for j in 12:
			await physics_frame
		await press_kayak()
		await physics_frame
		check(r.afloat and not r.beached, "cycle %d reboards" % (i + 1))
		check(r.boat.visible and r.boat.position.x > -3030.0, "cycle %d boat stays valid" % (i + 1))

func streaming_transition_check(d, r, x: float, north: bool) -> void:
	print("streaming transition x=", x)
	d.survey_stream.load_now(Vector3(0.0, 8.0, 0.0))
	await physics_frame
	await physics_frame
	var bz: float = r.bank(r.NORTH if north else r.SOUTH, x)
	var p := Vector3(x, r.level(x), bz + (10.0 if north else -10.0))
	var before: Dictionary = r.landing_assessment(d, p)
	check(not bool(before.get("possible", false)), "unloaded stream rejects shore")
	check(str(before.get("reason", "")).contains("No walkable ground"), "unloaded stream reason is clear")
	await place_boat(d, r, x, north)
	var after: Dictionary = r.landing_assessment(d, r.boat.position)
	if not check(bool(after.get("possible", false)), "streamed shore becomes landable"):
		print("    reason=", after.get("reason", "?"), " pos=", r.boat.position)
		return
	await physics_frame
	await physics_frame
	var floors_before: int = d.walker.fall_through_count
	await press_kayak()
	for j in 16:
		await physics_frame
	check(not r.afloat and r.beached, "lands across streaming transition")
	check(d.walker.is_on_floor() and d.walker.fall_through_count == floors_before, "streamed landing floor is stable")
	var beached_at: Vector3 = r.boat.position
	d.survey_stream.load_now(Vector3(0.0, 8.0, 0.0))
	await physics_frame
	await physics_frame
	r.approach_cache.clear()
	check(r.beached and r.boat.visible and r.boat.position.distance_to(beached_at) < 0.05, "beached kayak survives stream unload")
	check(r.beached and not r.afloat and d.walker.fall_through_count == floors_before, "beached state survives stream unload")
	d.survey_stream.load_now(beached_at)
	await physics_frame
	await physics_frame
	r.approach_cache.clear()
	check(r.beached and r.boat.visible and r.boat.position.distance_to(beached_at) < 0.05, "beached kayak stays after stream reload")
	check(d.walker.is_on_floor() and d.walker.fall_through_count == floors_before, "walker floor returns after stream reload")
	check(bool(r.landing_assessment(d, beached_at).get("possible", false)) or r.beached, "streamed shore reload keeps the kayak recoverable")
	d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
	for j in 12:
		await physics_frame
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, "reboards after streaming transition")

func approach_limit_check(d, r, x: float, north: bool, label: String) -> void:
	print("approach ", label, " x=", x)
	await place_boat(d, r, x, north)
	r.approach_cache.clear()
	var a: Dictionary = r.landing_assessment(d, r.boat.position)
	if not check(bool(a.get("possible", false)), label + " is landable at the hull limit"):
		print("    reason=", a.get("reason", "?"))
		return
	var lim: Dictionary = r.shore_limits_at(x)
	var lz: float = float(lim.north) if north else float(lim.south)
	check(not is_nan(lz), label + " follows loaded shore collision")
	var bz: float = r.bank(r.NORTH if north else r.SOUTH, x)
	var old_z: float = bz + (10.0 if north else -10.0)
	var closer: bool = (lz < old_z - 0.25) if north else (lz > old_z + 0.25)
	check(closer, label + " allows a closer approach than the old 10 m guard")
	var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
	var wy: float = r.level(x)
	check(not r._terrain_blocked(space, x, lz, wy), label + " hull limit is not inside terrain")
	var inland: float = -1.0 if north else 1.0
	check(r._terrain_blocked(space, x, lz + inland * 0.8, wy) or r._hull_blocked(space, x, lz + inland * 0.8, wy), label + " stops at the shoreline collision")

func paddle_to_shore_check(d, r, x: float, north: bool, label: String) -> void:
	print("paddle ", label, " x=", x)
	var bz: float = r.bank(r.NORTH if north else r.SOUTH, x)
	var start_z: float = bz + (40.0 if north else -40.0)
	var p := Vector3(x, r.level(x), start_z)
	d.survey_stream.load_now(p)
	await physics_frame
	await physics_frame
	r.approach_cache.clear()
	r.afloat = true
	r.beached = false
	r.boat_vel = Vector2.ZERO
	r.speed = 0.0
	r.yaw = PI if north else 0.0
	r.boat.position = p
	r.boat.rotation = Vector3(0, r.yaw, 0)
	for i in 700:
		r.advance(1.0 / 60.0, 1.0, 0.0)
	var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
	var wy: float = r.level(r.boat.position.x)
	check(not r._terrain_blocked(space, r.boat.position.x, r.boat.position.z, wy), label + " hull does not penetrate terrain")
	check(not r._hull_blocked(space, r.boat.position.x, r.boat.position.z, wy), label + " hull shape stays clear of solid geometry")
	var moved_toward: bool = (r.boat.position.z < start_z - 2.0) if north else (r.boat.position.z > start_z + 2.0)
	check(moved_toward, label + " paddles toward the bank")
	var a: Dictionary = r.landing_assessment(d, r.boat.position)
	if x == -1100.0 and not north:
		check(not bool(a.get("possible", false)), label + " still rejects the steep bank")
		check(not str(a.get("reason", "")).is_empty(), label + " reports why the steep bank is blocked")
	else:
		check(bool(a.get("possible", false)), label + " can land where the hull stops")

func solid_approach_check(d, r, x: float, north: bool) -> void:
	print("solid approach x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	r.approach_cache.clear()
	var before: float = float(r.shore_limits_at(x).north) if north else float(r.shore_limits_at(x).south)
	if not check(not is_nan(before), "solid approach starts with a clear hull limit"):
		return
	var inland: float = -1.0 if north else 1.0
	var wy: float = r.level(x)
	var body := StaticBody3D.new()
	body.collision_layer = 8
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.0, 2.0, 3.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(x, wy + 0.5, before - inland * 1.8)
	d.add_child(body)
	await physics_frame
	await physics_frame
	r.approach_cache.clear()
	var after: float = float(r.shore_limits_at(x).north) if north else float(r.shore_limits_at(x).south)
	var pushed_out: bool = (after > before + 1.0) if north else (after < before - 1.0)
	check(not is_nan(after) and pushed_out, "solid geometry keeps the hull farther from shore")
	var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
	check(not r._hull_blocked(space, x, after, wy), "hull limit is clear of the solid obstacle")
	check(r._hull_blocked(space, x, before, wy), "old hull limit is now blocked by the solid")
	body.queue_free()
	await physics_frame
	await physics_frame
	r.approach_cache.clear()
	var restored: float = float(r.shore_limits_at(x).north) if north else float(r.shore_limits_at(x).south)
	check(absf(restored - before) < 0.6, "hull limit returns after the solid is removed")

func beached_recovery_check(d, r, x: float, north: bool) -> void:
	print("beached recovery x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	if not check(bool(a.get("possible", false)), "recovery shore is landable"):
		return
	await physics_frame
	await press_kayak()
	for j in 18:
		await physics_frame
	check(not r.afloat and r.beached, "recovery landing is beached")
	var beach: Vector3 = r.beach_pos
	d.walk_yaw = r.beach_land_yaw
	Input.action_press("gas")
	for j in 100:
		await physics_frame
	Input.action_release("gas")
	check(Vector2(d.walker.position.x - r.beach_land_pos.x, d.walker.position.z - r.beach_land_pos.z).length() > 3.2, "Wilson walks well away from the kayak")
	await physics_frame
	check(r.boat.visible and r.boat.position.distance_to(beach) < 0.05, "kayak stays visible at the beach while Wilson is away")
	check(d.river.marker.text.contains("KAYAK BEACHED"), "distant kayak remains marked and recoverable")
	await press_kayak()
	await physics_frame
	check(not r.afloat and r.beached, "K away from the kayak does not launch a new kayak")
	check(r.boat.position.distance_to(beach) < 0.05, "beached kayak stays in place")
	d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
	for j in 16:
		await physics_frame
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, "Wilson returns and reboards the same kayak")

func run():
	var w = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(w)
	var d = w.get_node("FreeDrive")
	await d.session_ready
	d.survey_stream.load_now(Vector3(-1000,0,20))
	await physics_frame
	await physics_frame
	d.on_foot = true
	d.walk_yaw = 0
	d.walker.step_out(Vector3(-1000,9,-35),0)
	if "--play" in OS.get_cmdline_user_args():
		d.update_walk_camera()
		return
	Input.action_press("gas")
	for j in 850:
		await physics_frame
		if j%100==0: print("walking ",d.walker.position)
		if d.walker.position.z>13: break
	Input.action_release("gas")
	print("tip ",d.walker.position)
	Input.action_press("kayak")
	await physics_frame
	Input.action_release("kayak")
	for j in 105: await physics_frame
	print("launch ",d.river.afloat," ",d.river.boat.position)
	if not d.river.afloat: quit(1); return
	for i in [1,0]:
		Input.action_press("gas")
		for j in 1600:
			var diff: Vector3 = d.river.DOCKS[i]-d.river.boat.position
			if diff.length()<4.0: break
			var turn := wrapf(atan2(diff.x,diff.z)-d.river.yaw,-PI,PI)
			Input.action_release("left")
			Input.action_release("right")
			Input.action_press("left" if turn>0 else "right",minf(absf(turn)*5,1))
			await physics_frame
		Input.action_release("gas")
		Input.action_release("left")
		Input.action_release("right")
		print("target ",i," ",d.river.boat.position)
		if d.river.nearby()!=i: quit(1); return
		Input.action_press("kayak")
		await physics_frame
		Input.action_release("kayak")
		await physics_frame
		print("land ", d.river.afloat,d.walker.position)
		if d.river.afloat: quit(1); return
		Input.action_press("gas")
		for j in 760: await physics_frame
		Input.action_release("gas")
		print("bank ",d.walker.position)
		if d.walker.position.y<8 or (i==0 and d.walker.position.z>-24) or (i==1 and d.walker.position.z<165): quit(1); return
		if i==1:
			Input.action_press("brake")
			for j in 810:
				await physics_frame
				if d.walker.position.z<130: break
			Input.action_release("brake")
			Input.action_press("kayak")
			await physics_frame
			Input.action_release("kayak")
			for j in 105: await physics_frame
			if not d.river.afloat: quit(1); return
	# Free-shore landing regression checks in the cooked city.
	await shore_round_trip(d, d.river, -2300.0, true, "natural beach north")
	await shore_round_trip(d, d.river, -1800.0, false, "natural beach south")
	await shore_round_trip(d, d.river, -1300.0, false, "rocky bank south")
	await shore_round_trip(d, d.river, -800.0, true, "rocky bank north")
	await blocked_shore_check(d, d.river, -1100.0, false, "*", "steep bank")
	await blocked_shore_check(d, d.river, -1400.0, true, "", "cliff bank")
	await obstacle_shore_check(d, d.river, -2300.0, true)
	await repeated_cycle_check(d, d.river, -1850.0, true, 3)
	await streaming_transition_check(d, d.river, -1300.0, false)
	# New free-shore regressions: collision-led approach, previously reported
	# shoreline gaps, Mayo and Belle transitions, obstacles, and recovery.
	await approach_limit_check(d, d.river, -1300.0, true, "approach north")
	await approach_limit_check(d, d.river, -1300.0, false, "approach south")
	await paddle_to_shore_check(d, d.river, -1200.0, true, "paddle to gap shore north")
	await paddle_to_shore_check(d, d.river, -700.0, false, "paddle to gap shore south")
	await paddle_to_shore_check(d, d.river, -1100.0, false, "paddle to steep bank")
	await solid_approach_check(d, d.river, -1300.0, true)
	await shore_round_trip(d, d.river, -1200.0, true, "gap bank north", false)
	await shore_round_trip(d, d.river, -1200.0, false, "gap bank south")
	await shore_round_trip(d, d.river, -700.0, false, "gap bank south east")
	await shore_round_trip(d, d.river, -2500.0, true, "Belle Isle bank north")
	await shore_round_trip(d, d.river, -2500.0, false, "Belle Isle bank south")
	await shore_round_trip(d, d.river, -1500.0, false, "Mayo bank south")
	await beached_recovery_check(d, d.river, -2300.0, true)
	if failures > 0:
		print("RIVER ACCESS FAIL ", failures)
		quit(1)
		return
	print("RIVER ACCESS PASS")
	quit()
