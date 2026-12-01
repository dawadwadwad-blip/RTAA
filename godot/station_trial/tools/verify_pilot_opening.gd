extends "res://tools/verify_free_drive.gd"
## Drive the sourced hill legs, then use real on-foot input at every opening fixture.

const TOUR_RULES := preload("res://pilot_tour_rules.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const OPENING := preload("res://pilot_opening.gd")
var evidence := {}
var opening: Node
var story: Node
var campaign: Node


func verify() -> void:
	var start_frame := Engine.get_physics_frames()
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await ticks(14)
	opening = driver.opening
	story = driver.story
	campaign = driver.campaign
	if not require(opening != null and not opening.spec.is_empty(), "Missing cooked Church Hill opening"):
		return
	var first := OS.get_environment("RVA_OPENING_PORCH")
	if first.is_empty():
		first = "character"
	var expected := 54 if first == "character" else 56
	if OS.get_environment("RVA_OPENING_RELOAD") == "1":
		if not require(campaign.data.opening.stage == "delivered" and campaign.data.opening.first == first
				and campaign.data.trust["Church Hill"] == expected and opening.receipt.text.begins_with("DELIVERED")
				and campaign.data.day_one_pledge and not campaign.data.tour.pledge,
				"A new session failed to restore the opening or Day One Pledge"):
			return
		evidence.restored_on_launch = true
		finish()
		return
	if not require(campaign.data.opening.stage == "unstarted" and state_checks(), "Opening state checks failed"):
		return
	# All source hill samples are checked against independent collision, before driving.
	driver.set_physics_process(false)
	for point: Array in opening.spec.hill_probes:
		var at := Vector3(point[0], point[1], point[2])
		stream.load_now(at)
		await ticks(3)
		var y: float = driver.road_height(at)
		if not require(is_finite(y) and absf(y - at.y) < 0.025, "Hill collision differs from terrain"):
			return
	evidence.hill_probes = opening.spec.hill_probes.size()
	var route_nodes: Array = opening.spec.route_nodes
	var route_xz: Array = opening.spec.route_xz
	var streets := ["North 21st Street", "East Broad Street", "North 23rd Street", "East Grace Street"]
	var route_fixture := OS.get_environment("RVA_OPENING_ROUTE_FIXTURE")
	if not route_fixture.is_empty():
		var custom = JSON.parse_string(FileAccess.get_file_as_string(route_fixture))
		if not require(custom is Dictionary and custom.get("node_route", []).size() >= 2
				and custom["node_route"].size() == custom.get("centerline_xz", []).size(),
				"Invalid Church Hill route fixture"):
			return
		route_nodes = custom["node_route"]
		route_xz = custom["centerline_xz"]
		streets.assign(custom["street_order"])
	var work_choice := OS.get_environment("RVA_OPENING_CONTINUOUS_WORK")
	var outbound := points(route_xz)
	for index in range(1, route_nodes.size()):
		if not require(permitted_leg(route_nodes[index-1], route_nodes[index]), "Opening route uses a prohibited road"):
			return
	var join_curb := not work_choice.is_empty() and not route_fixture.is_empty()
	if join_curb:
		# The legacy approach fixture doubles back across Grace to stage a separate curb run.
		var junction_index := outbound.find(outbound[-1])
		outbound.resize(junction_index + 1)
		outbound.append(opening.parking())
	var drive := await drive_interior_route({"name": "Church Hill ascent and approach",
		"streets": streets}, rounded_route(outbound))
	if drive.is_empty():
		return
	evidence.approach = drive
	if not require(campaign.act("opening_begin"), "Could not begin the opening"):
		return
	# Approach the parking position from 22nd/Grace through the actual controller.
	var park_route := PackedVector3Array([outbound[-1], opening.parking()])
	if not join_curb and (await drive_interior_route({"name": "Birdie's curb approach", "streets": ["East Grace Street"]},
			rounded_route(park_route))).is_empty():
		return
	driver.set_physics_process(true)
	Input.action_press("brake")
	for tick in range(120):
		if driver.speed <= 0.15:
			break
		await ticks(1)
	Input.action_release("brake")
	await ticks(10)
	if not require(opening.engine_near_site(), "Truck did not park near Birdie's approach"):
		return
	await tap(&"vehicle_interact")
	if not require(driver.on_foot, "Could not step out at the Church Hill curb"):
		return
	var clearance: Vector3 = driver.walker.global_position + driver.heading() * 3.6
	evidence.park_xyz = Array([driver.body.position.x, driver.body.position.y, driver.body.position.z])
	evidence.exit_xyz = Array([driver.walker.position.x, driver.walker.position.y, driver.walker.position.z])
	if not await walk_to(clearance):
		return
	if not await approach("porch"):
		return
	await key(KEY_1)
	if not require(campaign.data.opening.stage == "battery" and opening.engine_blocked(), "Birdie did not start the stalled-truck sequence"):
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
	if not work_choice.is_empty():
		evidence.first_porch = first
		evidence.opening_complete = true
		evidence.continuous_curb_approach = join_curb
		if await continuous_work(work_choice):
			evidence.simulated_seconds = snappedf((Engine.get_physics_frames() - start_frame) / float(Engine.physics_ticks_per_second), 0.01)
			finish()
		return
	var before: Dictionary = campaign.data.duplicate(true)
	if not require(not campaign.act("deliver_" + first) and before == campaign.data, "Delivery reward repeated"):
		return
	if not await porch_pledge_retry(first):
		return
	var snapshot: Dictionary = campaign.data.duplicate(true)
	driver.set_physics_process(false)
	var feet: Vector3 = driver.walker.global_position
	stream.load_now(feet + Vector3(1900, 0, 0))
	await ticks(4)
	stream.load_now(feet)
	await ticks(4)
	var ray := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.6, feet - Vector3.UP * 0.6, 8)
	var floor_hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	if not require(not floor_hit.is_empty() and absf(floor_hit.position.y - feet.y) < 0.065
			and opening.receipt.text.begins_with("DELIVERED"), "Porch support or receipt failed after cell reload"):
		return
	driver.set_physics_process(true)
	await driver.reset_spawn()
	await ticks(8)
	campaign.reload()
	if not require(campaign.data == snapshot and not opening.engine_blocked(), "Reset/reload lost progress or stranded the player"):
		return
	# Verify the mapped return, including the downhill approach to the old boundary.
	var returned := await drive_interior_route({"name": "Church Hill return and descent",
		"streets": ["North 22nd Street", "East Broad Street", "North 21st Street"]},
		rounded_route(points(opening.spec.return_xz)))
	if returned.is_empty():
		return
	evidence.return_drive = returned
	evidence.first_porch = first
	evidence.trust = expected
	evidence.schema_migration = true
	evidence.day_one_pledge = campaign.data.day_one_pledge
	evidence.day_one_pledge_distinct = not campaign.data.tour.pledge
	evidence.save_failure_retry = true
	evidence.opening_complete = true
	evidence.survived_cell_reload = true
	finish()


func continuous_work(choice: String) -> bool:
	var choices: Dictionary = TOUR_RULES.DISTRICTS["Church Hill"].choices
	if not require(choices.has(choice), "Unknown Church Hill work choice"):
		return false
	var tour: Node = driver.tour
	var world_id: int = world.get_instance_id()
	if not await approach("porch"):
		return false
	await key(KEY_1)
	story.close()
	if not require(campaign.data.seen.has("opening_debrief"), "Day One debrief did not unlock local work"):
		return false
	await key(KEY_M)
	if not await press_button(tour.map.actions.get_children(), choices[choice].title):
		return false
	var proposal: Dictionary = choices[choice]
	if not require(story.heading.text == proposal.title and story.text.text.contains(proposal.benefit)
			and story.text.text.contains(proposal.cost), "The work offer did not show its benefit and cost"):
		return false
	await picture("03b-work-offer")
	if not await press_button(story.buttons, "Record this promise"):
		return false
	story.close()
	await key(KEY_M)
	if not check_church_map_site(tour, opening.contacts.crate.global_position, "kit"):
		return false
	await key(KEY_3)
	if not await press_button(tour.map.actions.get_children(), "Read / publish protections"):
		return false
	if not await press_button(story.buttons, "Publish these protections"):
		return false
	story.close()
	if not await approach("crate") or not await press_button(story.buttons, "Collect the Church Hill work kit"):
		return false
	if not require(driver.walker.parcel.visible, "Work kit was not collected"):
		return false
	story.close()
	var work_site: Vector3 = tour.fixtures.church_work.global_position
	await key(KEY_M)
	if not check_church_map_site(tour, work_site, "work"):
		return false
	await key(KEY_M)
	var work: Vector3 = work_site + tour.outward("Church Hill") * 0.8
	var crate_site: Vector3 = opening.contacts.crate.global_position
	var overlap := work_site.lerp(crate_site, 0.5) + Vector3(tour.outward("Church Hill")) * 0.2
	if not await walk_to(overlap):
		return false
	if not require(opening.nearest() == "crate" and tour.nearest() == "church_work",
			"Could not reach both work and crate prompts at the overlap"):
		return false
	if not require(story.hint.text.contains("Church Hill work point"), "Work prompt did not match the Q action"):
		return false
	await key(KEY_Q)
	if not require(story.current == "tour_church_work", "Q opened the wrong fixture: " + story.current):
		return false
	await tap(&"vehicle_interact")
	if not require(driver.on_foot and story.current == "tour_church_work", "Entering Gladys interrupted work dialogue"):
		return false
	evidence.work_prompt_matches_q = true
	evidence.nearby_opening_target_at_work = opening.nearest()
	evidence.vehicle_key_preserves_work_dialogue = true
	if not await press_button(story.buttons, "Complete the local work"):
		return false
	story.close()
	if not await approach("character"):
		return false
	story.close()
	if not await walk_to(work):
		return false
	await key(KEY_Q)
	if not require(story.current == "tour_church_work" and world.get_instance_id() == world_id
			and tour.church_outcome_cues[choice].visible, "Work notice missing on same-world return"):
		return false
	evidence.continuous_work_choice = choice
	evidence.continuous_work_return = true
	story.close()
	await picture("04-work-notice-on-return")
	var front: Vector3 = opening.bonnet() + driver.heading() * 0.9
	var door: Vector3 = Vector3(evidence.exit_xyz[0], evidence.exit_xyz[1], evidence.exit_xyz[2])
	var beside_front: Vector3 = door + driver.heading() * (front - door).dot(driver.heading())
	if not await walk_to(front) or not await walk_to(beside_front) or not await walk_to(door):
		return false
	await tap(&"vehicle_interact")
	if not require(not driver.on_foot, "Could not re-enter the parked truck"):
		return false
	evidence.reentered_parked_truck = true
	var return_points := forward_return_points()
	if return_points.is_empty():
		return false
	var descent := await drive_live_descent(rounded_route(return_points))
	if descent.is_empty():
		return false
	evidence.continuous_descent = descent
	await picture("05-downhill-endpoint")
	return true


func check_church_map_site(tour: Node, at: Vector3, stage: String) -> bool:
	var pin: Vector2 = tour.map.drawing.sites["Church Hill"]
	var error := pin.distance_to(Vector2(at.x, at.z))
	var porch: Vector3 = opening.contacts.porch.global_position
	evidence["church_map_" + stage] = {"marker_error_m": error,
		"prior_porch_offset_m": pin.distance_to(Vector2(porch.x, porch.z))}
	var landmark := "Birdie's crate" if stage == "kit" else "East Grace work point"
	var hud: Label = driver.tour_status
	if not require(hud.text.contains(landmark) and driver.opening_status.text == "Day One complete · Franklin field office available",
			"Church Hill HUD did not prioritize the tracked work location"):
		return false
	evidence["church_map_" + stage]["guidance"] = hud.text
	return require(tour.map.is_open and error < 0.01, "Church Hill marker missed the " + stage + " fixture")


func drive_live_descent(curve: Curve3D) -> Dictionary:
	var streets := ["East Grace Street", "North 23rd Street", "East Broad Street", "North 21st Street"]
	var street_index := 0
	var length := curve.get_baked_length()
	for tick in range(9000):
		var at: Vector3 = driver.body.position
		var flat := Vector3(at.x, 0, at.z)
		var offset := curve.get_closest_offset(flat)
		if street_index < streets.size() and driver.last_road == streets[street_index]:
			street_index += 1
		if not require(driver.road_supports(at, driver.heading()) and driver.boundary_message.is_empty(),
				"Lost wheel support on the continuous descent at " + str(at)):
			release_controls()
			return {}
		if flat.distance_to(curve.sample_baked(length)) < 3.0 and street_index == streets.size():
			release_controls()
			return {"distance_m": snappedf(offset, 0.01), "wheel_checks": tick + 1, "streets": streets}
		var lookahead := 2.8 if offset < 15.0 else 5.5
		drive_toward(curve.sample_baked(minf(offset + lookahead, length)), flat)
		await ticks(1)
	release_controls()
	require(false, "Continuous descent missed its destination: " + str(driver.body.position))
	return {}



func forward_return_points() -> PackedVector3Array:
	# Continue east on Grace and go around the block via 23rd and Broad.
	var start := "9855932445"
	var end: Vector3 = points(opening.spec.return_xz)[-1]
	var finish_node := ""
	var by_id := {}
	for node: Dictionary in driver.network.nodes:
		var at := Vector3(node.xz[0], 0, node.xz[1])
		by_id[node.id] = at
		if at.is_equal_approx(end):
			finish_node = node.id
	var streets := ["North 23rd Street", "East Broad Street", "North 21st Street"]
	var allowed := {"9855932445": ["49624346"]}
	for edge: Dictionary in driver.network.edges:
		if edge.name not in streets:
			continue
		if edge.forward:
			allowed.get_or_add(edge.a, []).append(edge.b)
		if edge.backward:
			allowed.get_or_add(edge.b, []).append(edge.a)
	var parents := {start: ""}
	var pending: Array[String] = [start]
	while not pending.is_empty() and not parents.has(finish_node):
		var current: String = pending.pop_front()
		for next: String in allowed.get(current, []):
			if not parents.has(next):
				parents[next] = current
				pending.append(next)
	if not require(parents.has(finish_node) and permitted_leg(start, "49624346"),
			"Forward return is missing directed road links"):
		return PackedVector3Array()
	var route := PackedVector3Array()
	while not finish_node.is_empty():
		route.insert(0, by_id[finish_node])
		finish_node = parents[finish_node]
	var parked: Vector3 = driver.body.position
	route.insert(0, Vector3(parked.x, 0, parked.z))
	return route


func porch_pledge_retry(first: String) -> bool:
	# Reproduce a delivered save written before the Pledge existed, then use the
	# same porch buttons a player would press. No model call stands in for the UI.
	var saved: Dictionary = campaign.data.duplicate(true)
	saved.erase("day_one_pledge")
	var file := ConfigFile.new()
	file.set_value("pilot", "state", saved)
	if not require(file.save(campaign.save_path) == OK, "Could not prepare a pre-Pledge delivered save"):
		return false
	campaign.reload()
	if not require(campaign.data.opening.stage == "delivered" and campaign.data.opening.first == first
			and not campaign.data.day_one_pledge, "A pre-Pledge delivered save did not restore"):
		return false
	if not await approach("porch"):
		return false
	var retry := "Make the Day One Pledge on camera"
	if not require(story.buttons.size() > 0
			and story.buttons[0].text.contains("Debrief the first listening visit"),
			"The pre-Pledge porch did not keep the debrief first"):
		return false
	if not require(find_button(story.buttons, retry) != null, "The pre-Pledge porch did not offer the Day One Pledge"):
		return false
	if not await press_button(story.buttons, retry):
		return false
	if not require(story.heading.text == "Day One · The Pledge"
			and story.text.text.contains(OPENING.DAY_ONE_PLEDGE),
			"The porch retry did not show the Day One Pledge on camera"):
		return false
	await picture("06-porch-pledge-retry")
	story.show_journal()
	if not require(story.text.text.contains("Day One Pledge · made on camera"),
			"The porch retry was not written to the journal"):
		return false
	story.close()
	if not await approach("porch"):
		return false
	if not require(find_button(story.buttons, retry) == null,
			"The Day One Pledge retry remained available after it was recorded"):
		return false
	story.close()
	evidence.porch_retry_ui = true
	return true


func find_button(buttons: Array, label: String) -> Button:
	for button: Button in buttons:
		if button.text.contains(label):
			return button
	return null


func press_button(buttons: Array, label: String) -> bool:
	var button := find_button(buttons, label)
	if button == null:
		return require(false, "Action unavailable: " + label)
	button.grab_focus()
	await key(KEY_ENTER)
	return true



func points(rows: Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for row: Array in rows:
		result.append(Vector3(row[0], 0, row[1]))
	return result


func approach(id: String) -> bool:
	var at: Vector3 = opening.contacts[id].global_position
	var outward := Vector3(opening.spec.outward_xz[0], 0, opening.spec.outward_xz[1])
	if not await walk_to(at + outward * 0.8):
		return false
	await key(KEY_Q)
	return require(story.current == "opening_" + id, "Could not interact with opening fixture " + id + "; opened " + story.current)


func walk_to(at: Vector3) -> bool:
	for tick in range(900):
		var offset: Vector3 = at - driver.walker.global_position
		offset.y = 0
		release_controls()
		if offset.length() < 0.18:
			await ticks(6)
			return true
		var ahead := Vector3(sin(driver.walk_yaw), 0, cos(driver.walk_yaw))
		var right := ahead.cross(Vector3.UP)
		var direction := offset.normalized()
		var forward := direction.dot(ahead)
		var across := direction.dot(right)
		Input.action_press("gas" if forward > 0 else "brake", absf(forward))
		Input.action_press("right" if across > 0 else "left", absf(across))
		await ticks(1)
	release_controls()
	return require(false, "Opening walk could not reach " + str(at) + " from " + str(driver.walker.global_position))


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await ticks(3)
	event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	Input.parse_input_event(event)
	await ticks(3)


func tap(action: StringName) -> void:
	Input.action_press(action)
	await ticks(3)
	Input.action_release(action)
	await ticks(5)


func picture(name: String) -> void:
	var directory := OS.get_environment("RVA_OPENING_CAPTURE")
	if directory.is_empty():
		return
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "Opening capture failed")


func state_checks() -> bool:
	for stale: String in ["user://p2-v1.cfg", "user://p2-v4-progressed.cfg", "user://p2-retry.cfg",
			"user://p2-state-character.cfg", "user://p2-state-affordable.cfg"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(stale))
	var old := CAMPAIGN.new("user://p2-v1.cfg")
	var legacy: Dictionary = old.data.duplicate(true)
	legacy.erase("opening")
	legacy.version = 1
	legacy.trust["Shockoe Bottom"] = 63
	var file := ConfigFile.new()
	file.set_value("pilot", "state", legacy)
	file.save("user://p2-v1.cfg")
	old.reload()
	var safe: bool = old.data.version == CAMPAIGN.VERSION and old.data.trust["Shockoe Bottom"] == 63 and old.data.opening.stage == "unstarted"
	old.free()
	if not require(safe, "P1 campaign migration changed existing progress"):
		return false
	var progressed := CAMPAIGN.new("user://p2-v4-progressed.cfg")
	for action in ["opening_begin", "opening_meet", "opening_inspect", "opening_cables", "opening_start", "porch_character", "opening_load"]:
		if not require(progressed.act(action), "Could not prepare the progressed v4 save"):
			progressed.free()
			return false
	var saved_v4 := progressed.data.duplicate(true)
	saved_v4.erase("day_one_pledge")
	var expected_v4 := saved_v4.duplicate(true)
	expected_v4["day_one_pledge"] = false
	var file4 := ConfigFile.new()
	file4.set_value("pilot", "state", saved_v4)
	file4.save("user://p2-v4-progressed.cfg")
	progressed.reload()
	var progressed_safe: bool = progressed.writable and progressed.data == expected_v4 and not progressed.data.day_one_pledge
	progressed.free()
	if not require(progressed_safe, "A progressed version 4 save lost fields when the Day One Pledge field was added"):
		return false
	var retry := CAMPAIGN.new("user://p2-retry.cfg")
	for action in ["opening_begin", "opening_meet", "opening_inspect", "opening_cables", "opening_start"]:
		if not require(retry.act(action), "Could not prepare the Day One Pledge retry"):
			retry.free()
			return false
	var retry_data: Dictionary = retry.data.duplicate(true)
	retry_data.day_one_pledge = false
	if not require(retry.persist(retry_data) and not retry.data.day_one_pledge, "Could not prepare a pre-Pledge save"):
		retry.free()
		return false
	if not require(retry.record_day_one_pledge() and retry.data.day_one_pledge
			and not retry.record_day_one_pledge(), "The porch retry did not record the Day One Pledge once"):
		retry.free()
		return false
	retry.free()
	for first in ["character", "affordable"]:
		var state := CAMPAIGN.new("user://p2-state-" + first + ".cfg")
		if not require(not state.data.day_one_pledge and not state.data.tour.pledge, "Day One Pledge or tour protections started set"):
			state.free()
			return false
		if not require(not state.act("opening_start") and not state.act("deliver_" + first), "Opening allowed an out-of-order action"):
			state.free()
			return false
		for action in ["opening_begin", "opening_meet", "opening_inspect", "opening_cables", "opening_start", "porch_" + first, "opening_load"]:
			if not require(state.act(action), "Opening state transition failed " + action):
				state.free()
				return false
			if action == "opening_start" and not require(state.data.day_one_pledge and not state.data.tour.pledge,
					"Day One Pledge was not recorded separately from tour protections"):
				state.free()
				return false
			var checkpoint: Dictionary = state.data.duplicate(true)
			state.reload()
			if not require(checkpoint == state.data, "Opening checkpoint changed after reload"):
				state.free()
				return false
		if not require(not state.act("opening_start") and state.data.day_one_pledge,
				"Day One Pledge repeated or lost"):
			state.free()
			return false
		var path: String = state.save_path
		var before: Dictionary = state.data.duplicate(true)
		state.save_path = "user://absent-p2-directory/failure.cfg"
		if not require(not state.act("deliver_" + first) and state.data == before, "Failed delivery save changed progress"):
			state.free()
			return false
		state.save_path = path
		if not require(state.act("deliver_" + first) and not state.act("deliver_" + first), "Delivery retry or one-time reward failed"):
			state.free()
			return false
		if not require(state.data.day_one_pledge and not state.data.tour.pledge, "Day One Pledge changed after delivery"):
			state.free()
			return false
		state.free()
	for stage in ["started", "chosen", "loaded", "delivered"]:
		if not require(OPENING.retry_available(stage, false) and not OPENING.retry_available(stage, true),
				"Day One Pledge retry predicate is wrong for " + stage):
			return false
	for stage in ["unstarted", "meet", "battery", "inspected", "cables"]:
		if not require(not OPENING.retry_available(stage, false),
				"Day One Pledge retry was offered too early at " + stage):
			return false
	return true


func require(condition: bool, message: String) -> bool:
	if not condition:
		print("FAIL: " + message)
		fail(message)
	return condition


func finish() -> void:
	evidence.passed = true
	var path := OS.get_environment("RVA_OPENING_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(evidence, "  ") + "\n")
	print("PASS: ", JSON.stringify(evidence))
	quit()
