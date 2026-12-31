extends "res://tools/verify_pilot_session.gd"

func verify() -> void:
	session = load("res://pilot_start.tscn").instantiate()
	root.add_child(session)
	await ticks(5)
	var reload := OS.get_environment("RVA_ALPHA_RELOAD") == "1"
	await key(KEY_1 if reload else KEY_ENTER)
	if not await playing(): return
	bind_current()
	print("PROFILE ",session.active_path," ",campaign.data.opening.stage)
	if reload:
		if require(campaign.data.opening.stage == "delivered" and campaign.data.day_one_pledge, "Continue lost objective"):
			finish()
		return
	if not require(driver.on_foot and campaign.data.opening.stage == "meet","Expected new game"):return
	var first := "character"
	var expected := 54
	var start: Vector3 = driver.body.position
	if not await approach("porch"):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "battery" and opening.engine_blocked(), "Wilma did not start the stalled-truck sequence"):
		return
	await picture("01-birdie-porch")
	story.close()
	# Walking via the curb avoids taking a diagonal through the parked cab.
	var front: Vector3 = opening.bonnet() + driver.heading() * 0.9
	if not await walk_to(front):
		return
	await key(KEY_Q)
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "inspected", "Battery inspection failed"):
		return
	story.close()
	if not await approach("crate"):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "cables", "Cable collection failed"):
		return
	story.close()
	if not await walk_to(front):
		return
	await key(KEY_Q)
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "started" and not opening.engine_blocked(), "Jump-start failed to restore driving"):
		return
	if not require(story.heading.text == "Day One · The Pledge"
			and story.text.text.contains(OPENING.DAY_ONE_PLEDGE),
			"The Day One Pledge was not shown on camera"):
		return
	await picture("02-day-one-pledge")
	story.show_journal()
	if not require(story.text.text.contains("Day One Pledge · made on camera"), "Journal did not show the Day One Pledge"):
		return
	story.close()
	await picture("02-gladys-running")
	if not await approach("porch"):
		return
	await key(KEY_1 if first == "character" else KEY_2)
	if not require(campaign.data.opening.first == first, "The first porch choice was lost"):
		return
	story.close()
	if not await approach("crate"):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.parcel and driver.walker.parcel.visible, "Program parcel was not collected"):
		return
	story.close()
	var wrong := "affordable" if first == "character" else "character"
	if not await approach(wrong):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "loaded", "Parcel delivered to the wrong promised porch"):
		return
	story.close()
	if not await approach(first):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "delivered" and not driver.walker.parcel.visible
			and campaign.data.trust["Church Hill"] == expected, "Delivery or Church Hill Trust failed"):
		return
	await picture("03-first-porch-delivery")
	story.close()
	var door: Vector3 = driver.door_position(1.0)
	if not door.is_finite():door = driver.door_position(-1.0)
	if not require(door.is_finite(),"No entry"):return
	if not await walk_to(front) or not await walk_to(door + driver.heading() * (front-door).dot(driver.heading())) or not await walk_to(door):return
	await key(KEY_E)
	if not require(not driver.on_foot,"Entry failed"):return
	Input.action_press("gas")
	await ticks(80)
	print("Drive ",session.mode," on foot ",driver.on_foot," gas ",Input.get_action_strength("gas")," speed ",driver.speed," message ",driver.boundary_message)
	Input.action_release("gas")
	Input.action_press("brake")
	for i in 90:
		if absf(driver.speed)<0.12:break
		await ticks(1)
	Input.action_release("brake")
	await ticks(30)
	evidence.travel_m = start.distance_to(driver.body.position)
	if not require(evidence.travel_m>4 and absf(driver.speed)<0.15,"Parking failed "+str(evidence)):return
	await key(KEY_E)
	if not require(driver.on_foot,"Exit failed"):return
	var exit_at: Vector3 = driver.walker.global_position
	if not await walk_to(exit_at+driver.heading()*1.2) or not await walk_to(exit_at):return
	await key(KEY_E)
	if not require(not driver.on_foot,"Reentry failed"):return
	await key(KEY_F10)
	if not require(session.mode=="pause","Pause failed"):return
	finish()
