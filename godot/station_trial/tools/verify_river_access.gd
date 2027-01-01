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
		await physics_frame
		await physics_frame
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

func shore_round_trip(d, r, x: float, north: bool, label: String) -> void:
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
	Input.action_press("gas")
	for j in 60:
		await physics_frame
	Input.action_release("gas")
	check(d.walker.position.distance_to(standing) > 0.6, label + " Wilson can explore on foot")
	check(d.walker.position.y >= water + 0.20 and d.walker.fall_through_count == floors_before, label + " foot exploration stays dry and stable")
	d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
	for j in 20:
		await physics_frame
	check(d.interaction_message.contains("Reboard"), label + " shows reboard hint")
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, label + " reboards beached kayak")
	check(r.ren.visible, label + " Wilson returns to paddling pose")
	var before: Vector3 = r.boat.position
	Input.action_press("gas")
	for j in 40:
		await physics_frame
	Input.action_release("gas")
	check(r.afloat and r.boat.position.distance_to(before) > 0.5, label + " resumes paddling")

func blocked_shore_check(d, r, x: float, north: bool, expected: String, label: String) -> void:
	print("blocked ", label, " x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	check(not bool(a.get("possible", false)), label + " rejects landing")
	if not expected.is_empty():
		check(str(a.get("reason", "")).contains(expected), label + " reports specific reason")
	await physics_frame
	await physics_frame
	check(d.status.text.contains("No landing"), label + " shows blocked status")
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, label + " stays afloat after blocked landing")
	check(d.interaction_message.contains("Cannot land here"), label + " gives clear feedback")

func obstacle_shore_check(d, r, x: float, north: bool) -> void:
	print("obstacle shore x=", x)
	var p: Vector3 = await place_boat(d, r, x, north)
	var a: Dictionary = r.landing_assessment(d, p)
	if not check(bool(a.get("possible", false)), "clear shore before obstruction"):
		return
	var lp: Vector3 = a.land_pos
	r.obstacles.append(Vector3(lp.x, lp.z, 14.0))
	var blocked: Dictionary = r.landing_assessment(d, p)
	check(not bool(blocked.get("possible", false)), "runtime rock or pier blocks landing")
	check(str(blocked.get("reason", "")).contains("Rocks or pier"), "obstruction reports rocks or pier")
	await physics_frame
	await physics_frame
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, "obstructed landing stays afloat")
	check(d.interaction_message.contains("Rocks or pier"), "obstruction gives clear feedback")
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
		return
	await physics_frame
	await physics_frame
	var floors_before: int = d.walker.fall_through_count
	await press_kayak()
	for j in 16:
		await physics_frame
	check(not r.afloat and r.beached, "lands across streaming transition")
	check(d.walker.is_on_floor() and d.walker.fall_through_count == floors_before, "streamed landing floor is stable")
	d.walker.step_out(r.beach_land_pos, r.beach_land_yaw)
	for j in 12:
		await physics_frame
	await press_kayak()
	await physics_frame
	check(r.afloat and not r.beached, "reboards after streaming transition")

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
	await shore_round_trip(d, d.river, -1850.0, false, "natural beach south")
	await shore_round_trip(d, d.river, -1300.0, false, "rocky bank south")
	await shore_round_trip(d, d.river, -800.0, true, "rocky bank north")
	await blocked_shore_check(d, d.river, -1100.0, false, "steep", "steep bank")
	await blocked_shore_check(d, d.river, -1400.0, true, "", "cliff bank")
	await obstacle_shore_check(d, d.river, -2300.0, true)
	await repeated_cycle_check(d, d.river, -1850.0, true, 3)
	await streaming_transition_check(d, d.river, -1300.0, false)
	if failures > 0:
		print("RIVER ACCESS FAIL ", failures)
		quit(1)
		return
	print("RIVER ACCESS PASS")
	quit()
