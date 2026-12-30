extends "res://tools/verify_pilot_session.gd"
## Earlier chapters are prepared fixtures. All new local work uses real UI and walking input.

const RULES := preload("res://pilot_tour_rules.gd")
var local_tour: Node


func verify() -> void:
	session = (load("res://pilot_start.tscn") as PackedScene).instantiate()
	root.add_child(session)
	await ticks(4)
	var guidance_case := OS.get_environment("RVA_TOUR_GUIDANCE")
	if guidance_case in ["relaunch_before", "relaunch_after"]:
		await key(KEY_1)
		if not await playing():
			return
		bind_current()
		local_tour = driver.tour
		if await check_relaunch_guidance(guidance_case == "relaunch_after"):
			finish()
		return
	if OS.get_environment("RVA_TOUR_RELOAD") == "1":
		await key(KEY_1)
		if not await playing():
			return
		bind_current()
		local_tour = driver.tour
		if not require(campaign.data.tour.ratified and RULES.signatures(campaign.data) == 2
				and local_tour.notice.text.contains("RECORDED"), "Fresh Continue lost the local covenant"):
			return
		if not check_church_cue(campaign.data.tour.districts["Church Hill"].promise):
			return
		evidence.restored_on_launch = true
		finish()
		return
	if not rule_cases():
		return
	var combo := OS.get_environment("RVA_TOUR_CHOICE").to_int()
	var continuous_church := OS.get_environment("RVA_TOUR_CONTINUOUS_CHURCH") == "1"
	var church: String = ["porch_care", "clear_forecourt"][combo % 2]
	var shockoe: String = ["delivery_plan", "walking_access"][int(combo / 2) % 2]
	var path: String = session.profiles.create()
	var record := CAMPAIGN.new(path)
	if not prepare_story(record, combo % 2 == 0):
		record.free()
		return
	record.free()
	if not await visit(path, "church_hill"):
		return
	if not require(local_tour.available and local_tour.fixtures.size() == 3, "Cooked local work fixtures are missing"):
		return
	await key(KEY_M)
	var position: Vector3 = driver.walker.global_position
	Input.action_press("gas")
	await ticks(8)
	Input.action_release("gas")
	if not require(local_tour.map.is_open and position.distance_to(driver.walker.global_position) < 0.001, "Map allowed movement"):
		return
	await key(KEY_F10)
	if not require(session.mode == "pause" and local_tour.map.is_open, "F10 did not pause from the map"):
		return
	await key(KEY_F10)
	if not require(session.mode == "playing" and local_tour.map.is_open, "Resume lost the open map"):
		return
	if guidance_case == "save_before":
		evidence.saved_guidance_stage = "none"
		finish()
		return
	await capture("01-map-overview")
	if not await map_button(RULES.DISTRICTS["Church Hill"].choices[church].title):
		return
	await story_button("Record this promise")
	if not require(campaign.data.tour.districts["Church Hill"].stage == "offered", "Map failed to record the promise"):
		return
	story.close()
	if guidance_case == "save_after":
		evidence.saved_guidance_stage = "offered"
		finish()
		return
	await key(KEY_M)
	await key(KEY_3)
	if not await map_button("Read / publish protections"):
		return
	await story_button("Publish these protections")
	story.close()
	if not await approach("crate"):
		return
	await story_button("Collect the Church Hill work kit")
	if not require(campaign.data.tour.cargo == "Church Hill" and driver.walker.parcel.visible, "Church Hill kit was not collected"):
		return
	story.close()
	# The default verifies Continue. The continuous case keeps the original world alive.
	var church_world_id: int = world.get_instance_id()
	if not continuous_church and not await visit(path, "church_hill"):
		return
	if not require(driver.on_foot and driver.walker.parcel.visible, "Continue lost the carried work kit"):
		return
	if not await tour_fixture("church_work"):
		return
	if not check_church_cue(""):
		return
	await capture("02a-church-before")
	await story_button("Complete the local work")
	await capture("02-church-work")
	story.close()
	if not check_church_cue(church):
		return
	await capture("02b-church-world")
	await capture_church_notice()
	if continuous_church:
		if not await approach("character"):
			return
		story.close()
		if not await tour_fixture("church_work"):
			return
		if not require(world.get_instance_id() == church_world_id, "Church Hill return replaced the world"):
			return
		if not check_church_cue(church):
			return
		story.close()
		evidence.continuous_church_work_and_return = true
	if OS.get_environment("RVA_TOUR_REVISITS") == "1":
		for visit_index in range(2):
			var previous_fixture: int = local_tour.fixtures.church_work.get_instance_id()
			if not await visit(path, "franklin") or not await visit(path, "church_hill"):
				return
			if not require(local_tour.fixtures.church_work.get_instance_id() != previous_fixture
					and local_tour.church_outcome_cues.size() == 2, "Work notice was duplicated or its fixture was retained"):
				return
			if not check_church_cue(church):
				return
		evidence.church_site_reloads = 2
	for id in ["character", "affordable"]:
		if not await approach(id):
			return
		await story_button("Review the completed local promise")
		story.close()
	if not await approach("porch"):
		return
	await story_button("Review the Church Hill signature")
	await story_button("Request the local signature")
	await capture("03-church-signature")
	story.close()
	if not require(campaign.data.tour.districts["Church Hill"].signed, "Church Hill signature was not saved"):
		return
	print("PASS: Church Hill local work, reviews and signature.")
	await key(KEY_M)
	await key(KEY_2)
	if not await map_button(RULES.DISTRICTS["Shockoe Bottom"].choices[shockoe].title):
		return
	await story_button("Record this promise")
	story.close()
	# Between-site travel is staged at a safe saved checkpoint. P2 verifies the driving legs.
	if not await visit(path, "franklin"):
		return
	if not await tour_fixture("register"):
		return
	await story_button("Collect the Shockoe work kit")
	story.close()
	if not await visit(path, "franklin"):
		return
	if not require(driver.walker.parcel.visible and campaign.data.tour.cargo == "Shockoe Bottom", "Shockoe kit did not resume"):
		return
	if not await tour_fixture("shockoe_work"):
		return
	await story_button("Complete the local work")
	await capture("04-shockoe-work")
	story.close()
	await capture("04b-shockoe-world")
	for id in ["delivery", "walking"]:
		if not await franklin_contact(story.people[id], "story_" + id):
			return
		await story_button("Review the completed local promise")
		story.close()
	if not await tour_fixture("register"):
		return
	await story_button("Review the Shockoe signature")
	await story_button("Request the local signature")
	story.close()
	if not await tour_fixture("register"):
		return
	await story_button("Ratify the local covenant")
	await story_button("Ratify the two-neighborhood covenant")
	if not require(campaign.data.tour.ratified and RULES.signatures(campaign.data) == 2
			and campaign.data.tour.ledger.size() == 14 and not driver.walker.parcel.visible,
			"Local covenant or ledger is incomplete"):
		return
	await capture("05-covenant")
	story.close()
	await key(KEY_M)
	await key(KEY_3)
	await capture("06-signed-map")
	if not await map_button("Read the local ledger"):
		return
	await capture("07-ledger")
	if not require(story.text.get_global_rect().end.y < 680, "Local ledger extends below the screen"):
		return
	story.close()
	var snapshot: Dictionary = campaign.data.duplicate(true)
	if not require(not campaign.tour_action("ratify") and snapshot == campaign.data, "Ratification repeated"):
		return
	await tap(&"retry")
	await ticks(8)
	if not require(snapshot == campaign.data and driver.on_foot, "Tour checkpoint reset lost progress"):
		return
	evidence.promise_variants = [church, shockoe]
	evidence.local_covenant = true
	evidence.signatures = 2
	evidence.ledger_entries = 14
	evidence.work_kit_resume = true
	evidence.travel_setup = "staged checkpoints; local walking and actions use input"
	finish()


func check_relaunch_guidance(after_offer: bool) -> bool:
	var row: Dictionary = campaign.data.tour.districts["Church Hill"]
	var expected := "offered" if after_offer else "none"
	var guidance: String = driver.tour_status.text
	var text := "Birdie's crate" if after_offer else "Choose a local promise"
	if not require(row.stage == expected and guidance.contains(text), "Continue restored the wrong local guidance"):
		return false
	await key(KEY_M)
	var fixture: Node3D = driver.opening.contacts.crate if after_offer else driver.opening.contacts.porch
	var at := fixture.global_position
	var pin: Vector2 = local_tour.map.drawing.sites["Church Hill"]
	var error := pin.distance_to(Vector2(at.x, at.z))
	if not require(local_tour.map.is_open and error < .01, "Continue restored the wrong local map pin"):
		return false
	evidence.restored_guidance = guidance
	evidence.restored_stage = row.stage
	evidence.marker_error_m = error
	return true


func visit(path: String, checkpoint: String) -> bool:
	var owned: bool = session.world != null and session.active_path == path
	var record: Node = session.world.get_node("FreeDrive").campaign if owned else CAMPAIGN.new(path)
	var next: Dictionary = record.data.duplicate(true)
	next.session.checkpoint = checkpoint
	var stored: bool = record.persist(next)
	if not owned:
		record.free()
	if not require(stored and await session.load_profile(path), "Could not load a local work checkpoint"):
		return false
	bind_current()
	local_tour = driver.tour
	await ticks(8)
	return true


func map_button(label: String) -> bool:
	for button: Button in local_tour.map.actions.get_children():
		if button.text == label:
			button.grab_focus()
			await key(KEY_ENTER)
			return true
	return require(false, "Map action unavailable: " + label)


func story_button(label: String) -> bool:
	for button: Button in story.buttons:
		if button.text.contains(label):
			button.grab_focus()
			await key(KEY_ENTER)
			return true
	return require(false, "Conversation action unavailable: " + label + " in " + story.heading.text)


func tour_fixture(id: String) -> bool:
	if id in ["register", "shockoe_work"]:
		return await franklin_contact(local_tour.fixtures[id], "tour_" + id)
	var at: Vector3 = local_tour.fixtures[id].global_position + local_tour.outward("Church Hill") * 0.8
	if not await walk_to(at):
		return false
	await key(KEY_Q)
	return require(story.current == "tour_" + id, "Work point did not open")


func franklin_contact(fixture: Node3D, expected: String) -> bool:
	var north: Vector3 = driver.permit.NORTH
	var east: Vector3 = driver.permit.EAST
	var origin: Vector3 = driver.permit.CORNER
	var at: Vector3 = driver.walker.global_position
	var side := origin + north * north.dot(at - origin) + east * 5.03
	var target := origin + north * north.dot(fixture.global_position - origin) + east * 5.03
	for point in [side, target, fixture.global_position - east * 0.8]:
		if not await walk_to(point):
			return false
	await key(KEY_Q)
	var id := expected.trim_prefix("story_") if expected.begins_with("story_") else expected
	return require(story.current == id, "Franklin interaction opened " + story.current + " instead of " + id)


func prepare_story(record: Node, keep: bool) -> bool:
	var actions := ["opening_begin", "opening_meet", "opening_inspect", "opening_cables",
		"opening_start", "porch_character", "opening_load", "deliver_character"]
	for action in actions:
		if action == "opening_begin" and record.data.opening.stage == "meet":
			continue
		if not require(record.act(action), "Earlier chapter fixture failed " + action):
			return false
	for note in ["church_character", "church_affordable", "delivery", "walking"]:
		record.listen(note)
	return require(record.act("opening_debrief") and record.commit_outcome("keep" if keep else "close")
		and record.act("hearing_deliveries") and record.act("june"), "Earlier milestone fixture failed")


func rule_cases() -> bool:
	for combo in range(4):
		var state := CAMPAIGN.new("user://p4_rules_%d.cfg" % combo)
		if not require(not state.tour_action("offer", "Church Hill", "porch_care"), "Promise skipped its milestone"):
			state.free()
			return false
		if not prepare_story(state, combo % 2 == 0):
			state.free()
			return false
		if not require(state.tour_action("pledge"), "Could not record protections"):
			state.free()
			return false
		for district: String in RULES.DISTRICTS:
			var choice: String = (["porch_care", "clear_forecourt"][combo % 2] if district == "Church Hill"
				else ["delivery_plan", "walking_access"][int(combo / 2)])
			if not require(state.tour_action("offer", district, choice) and not state.tour_action("sign", district),
					"Signature skipped completed work"):
				state.free()
				return false
			var snapshot: Dictionary = state.data.duplicate(true)
			var path: String = state.save_path
			state.save_path = "user://absent-p4-directory/failure.cfg"
			if not require(not state.tour_action("collect", district) and state.data == snapshot, "Failed tour save changed progress"):
				state.free()
				return false
			state.save_path = path
			if not require(state.tour_action("collect", district) and state.tour_action("implement", district), "Work transaction failed"):
				state.free()
				return false
			var score: int = state.data.trust[district]
			if not require(not state.tour_action("implement", district) and state.data.trust[district] == score, "Work reward repeated"):
				state.free()
				return false
			for reviewer: String in RULES.DISTRICTS[district].reviewers:
				if not require(state.tour_action("review", district, reviewer), "Resident review failed"):
					state.free()
					return false
			var boundary: Dictionary = state.data.duplicate(true)
			boundary.trust[district] = 59
			if not require(not RULES.signature_reasons(boundary, district).is_empty(), "Signature allowed Trust below 60"):
				state.free()
				return false
			boundary.trust[district] = 60
			boundary.scandal = 10
			if not require(not RULES.signature_reasons(boundary, district).is_empty(), "Signature allowed Scandal 10"):
				state.free()
				return false
			boundary.scandal = 9
			boundary.tour.pledge = false
			if not require(not RULES.signature_reasons(boundary, district).is_empty(), "Signature skipped the protections"):
				state.free()
				return false
			boundary.tour.pledge = true
			if not require(RULES.signature_reasons(boundary, district).is_empty(), "Signature refused eligible boundary values"):
				state.free()
				return false
			if not require(state.tour_action("sign", district) and not state.tour_action("sign", district), "Signature repeated"):
				state.free()
				return false
		if not require(state.tour_action("ratify") and RULES.signatures(state.data) == 2, "Covenant eligibility failed"):
			state.free()
			return false
		var high: Dictionary = state.data.duplicate(true)
		high.scandal = 15
		state.persist(high)
		if not require(RULES.signatures(state.data) == 0 and state.act("reporter") and RULES.signatures(state.data) == 2,
				"Press recovery failed to restore eligible signatures"):
			state.free()
			return false
		state.act("dee")
		state.act("waiver")
		state.act("month")
		if not require(not state.waiver_active() and RULES.signatures(state.data) == 2 and state.data.tour.ledger.size() == 14,
				"Seasonal expiry altered permanent work records"):
			state.free()
			return false
		# P5-01 first post-covenant return visit + calendar milestone (manual month unchanged).
		var milestone: Dictionary = RULES.calendar_milestone(state.data)
		if not require(milestone.id == "post_covenant_return" and not milestone.ready and milestone.remaining.size() == RULES.DISTRICTS.size(),
				"Calendar milestone should start not ready before return visits"):
			state.free()
			return false
		if not require(not state.act("advance_milestone"),
				"Milestone calendar advance allowed before return visits"):
			state.free()
			return false
		for name: String in RULES.DISTRICTS:
			var promise: String = state.data.tour.districts[name].promise
			var cost: String = RULES.remaining_cost(state.data, name)
			var authored: String = String(RULES.DISTRICTS[name].choices[promise].cost)
			if not require(not cost.is_empty() and cost == authored, "Remaining cost not surfaced for " + name):
				state.free()
				return false
			if not require(RULES.return_visit_ready(state.data, name), "Return visit not ready after ratification for " + name):
				state.free()
				return false
			for reviewer: String in RULES.DISTRICTS[name].reviewers:
				var response := RULES.return_response(state.data, name, reviewer)
				if not require(not response.is_empty(), "Missing authored return response for " + name + " " + reviewer):
					state.free()
					return false
			var unratified: Dictionary = state.data.duplicate(true)
			unratified.tour.ratified = false
			if not require(not RULES.return_visit_ready(unratified, name), "Return visit allowed before ratification"):
				state.free()
				return false
			var blocked: Dictionary = unratified.duplicate(true)
			if not require(not RULES.change(blocked, "return_visit", name, "").is_empty(), "Return visit recorded while ineligible"):
				state.free()
				return false
		var returned_count := 0
		for name: String in RULES.DISTRICTS:
			if not require(state.tour_action("return_visit", name), "Return visit failed for " + name):
				state.free()
				return false
			if not require(not state.tour_action("return_visit", name), "Return visit repeated for " + name):
				state.free()
				return false
			returned_count += 1
		milestone = RULES.calendar_milestone(state.data)
		if not require(milestone.ready and milestone.returned.size() == returned_count and milestone.remaining.is_empty(),
				"Calendar milestone not ready after both return visits"):
			state.free()
			return false
		# P5-02: milestone-gated advance fires once after both return visits; manual act("month") preserved.
		var month_before: int = state.data.month
		if not require(state.act("advance_milestone") and state.data.month == month_before + 1,
				"Milestone calendar advance failed when ready"):
			state.free()
			return false
		if not require(not state.act("advance_milestone") and state.data.month == month_before + 1,
				"Milestone calendar advance repeated"):
			state.free()
			return false
		var older: Dictionary = state.data.duplicate(true)
		older.erase("tour")
		older.version = 3
		var config := ConfigFile.new()
		config.set_value("pilot", "state", older)
		config.save("user://p4_legacy_%d.cfg" % combo)
		var migrated := CAMPAIGN.new("user://p4_legacy_%d.cfg" % combo)
		var preserved: bool = migrated.data.version == CAMPAIGN.VERSION and migrated.data.trust == state.data.trust and migrated.data.tour.ledger.is_empty()
		migrated.free()
		state.free()
		if not require(preserved, "Version 3 migration changed older progress"):
			return false
	return true


func check_church_cue(expected: String) -> bool:
	var cues: Dictionary = local_tour.church_outcome_cues
	if not require(cues.size() == 2, "Expected both Church Hill notice variants"):
		return false
	for choice: String in cues:
		if not require(cues[choice].visible == (choice == expected),
				"Church Hill notice did not follow the saved work order"):
			return false
	evidence.church_notice = "" if expected.is_empty() else cues[expected].text
	return true


func capture_church_notice() -> void:
	if OS.get_environment("RVA_TOUR_CAPTURE").is_empty():
		return
	var previous := root.get_camera_3d()
	var fixture: Node3D = local_tour.fixtures["church_work"]
	var camera := Camera3D.new()
	fixture.add_child(camera)
	camera.position = Vector3(0, 1.4, 1.95)
	camera.look_at(fixture.to_global(Vector3(0, 1.0, 0.0)))
	camera.fov = 36
	camera.make_current()
	var player_was_visible: bool = driver.walker.visible
	driver.walker.hide()
	var visible_hud: Array[CanvasLayer] = []
	for item: CanvasLayer in root.find_children("*", "CanvasLayer", true, false):
		if item.visible:
			item.hide()
			visible_hud.append(item)
	await capture("02c-church-notice")
	driver.walker.visible = player_was_visible
	for item in visible_hud:
		item.show()
	camera.free()
	if is_instance_valid(previous):
		previous.make_current()


func capture(name: String) -> void:
	var directory := OS.get_environment("RVA_TOUR_CAPTURE")
	if directory.is_empty():
		return
	await ticks(3)
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "Tour capture failed")


func finish() -> void:
	evidence.passed = true
	var path := OS.get_environment("RVA_TOUR_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(evidence, "  ") + "\n")
	print("PASS: ", JSON.stringify(evidence))
	quit()
