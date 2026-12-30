extends "res://tools/verify_franklin_permit.gd"
## Reuse the real curb, truck and walking verification, then tour the new encounters.

const CAMPAIGN := preload("res://pilot_campaign.gd")


func finish() -> void:
	if OS.get_environment("RVA_PERMIT_RELOAD") == "1":
		var state: Dictionary = driver.campaign.data
		if not require(state.month == 1 and state.hearing == "both" and state.point_used
				and state.seen.has("june") and not driver.campaign.waiver_active(),
				"Pilot record did not survive a fresh launch"):
			return
		report.pilot_story = true
		super.finish()
	else:
		extended.call_deferred()


func extended() -> void:
	if not state_checks():
		return
	var campaign: Node = driver.campaign
	var story: Node = driver.story
	var expected := 54 if campaign.data.outcome == "keep" else 52
	if not require(campaign.data.trust["Shockoe Bottom"] == expected, "Bay Trust effect was incorrect"):
		return
	if not require(story.people.size() == 8, "A story encounter is missing"):
		return
	story.office()
	if not require(story.heading.text == "Lanyard endorsement required", "Field office opened without endorsement"):
		return
	story.close()
	var start: Vector3 = permit.desk.global_position - EAST * 0.75 + NORTH * 2.0
	driver.walker.step_out(start, driver.walk_yaw)
	driver.on_foot = true
	for id in ["delivery", "walking", "birdie", "june", "marcus"]:
		var target: Vector3 = story.people[id].global_position - EAST * 0.7
		if not await walk_to(target):
			return
		await key(KEY_Q)
		if not require(story.opened and story.current == id, "Q did not reach encounter " + id):
			return
		await picture("pilot-" + id + "-dialogue")
		await key(KEY_1)
		if not require(campaign.data.seen.has(id), "Encounter failed to save " + id):
			return
		await picture("pilot-" + id)
		await key(KEY_ESCAPE)
	if not await walk_to(permit.desk.global_position - EAST * 0.8):
		return
	await key(KEY_Q)
	await key(KEY_1)
	if not require(story.heading.text.begins_with("Public comment"), "Hearing did not open"):
		return
	await picture("pilot-hearing-choices")
	await key(KEY_3)
	if not require(campaign.data.hearing == "both" and campaign.data.scandal == 15, "Hearing did not record incompatible promises"):
		return
	await picture("pilot-hearing")
	story.close()
	story.office()
	if not require(story.heading.text == "Press response outstanding", "Scandal failed to block the office exception"):
		return
	story.close()
	for id in ["reporter", "dee", "clue"]:
		if not await walk_to(story.people[id].global_position - EAST * 0.7):
			return
		await key(KEY_Q)
		if not require(story.current == id, "Could not reach " + id):
			return
		await key(KEY_1)
		await key(KEY_ESCAPE)
	if not require(campaign.data.scandal == 0 and campaign.data.point, "Staff, press or clue effects failed"):
		return
	if not await walk_to(permit.desk.global_position - EAST * 0.8):
		return
	await key(KEY_Q)
	await key(KEY_2)
	await key(KEY_1)
	if not require(campaign.waiver_active() and campaign.data.waivers == 1 and campaign.data.scandal == 5,
			"Waiver did not apply"):
		return
	await picture("pilot-waiver")
	await key(KEY_ESCAPE)
	await key(KEY_Q)
	await key(KEY_2)
	await key(KEY_2)
	if not require(campaign.data.point_used and not campaign.data.point, "Point of Order was not spent once"):
		return
	await key(KEY_ESCAPE)
	await key(KEY_Q)
	await key(KEY_3)
	await key(KEY_1)
	if not require(campaign.data.month == 1 and not campaign.waiver_active(), "Month did not advance or expire the Waiver"):
		return
	await key(KEY_ESCAPE)
	await key(KEY_J)
	if not require(story.heading.text == "Wilson's program journal", "Journal did not open"):
		return
	await picture("pilot-journal")
	await key(KEY_ESCAPE)
	var before: Dictionary = campaign.data.duplicate(true)
	if not require(not campaign.act("birdie") and not campaign.act("point")
			and campaign.commit_outcome(campaign.data.outcome) and before == campaign.data,
			"Repeat actions changed saved rewards"):
		return
	campaign.reload()
	if not require(campaign.data == before, "Campaign reload changed the record"):
		return
	report.pilot_story = true
	report.trust = campaign.data.trust["Shockoe Bottom"]
	report.calendar_month = campaign.data.month
	report.legacy_migration = true
	report.save_failure_retry = true
	report.waiver_expiry = true
	report.press_access_gate = true
	report.one_time_rewards = true
	super.finish()


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await ticks(3)
	event = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = false
	Input.parse_input_event(event)
	await ticks(3)


func walk_to(at: Vector3) -> bool:
	var start: Vector3 = driver.walker.global_position
	var sections := maxi(1, ceili(start.distance_to(at) / 8.0))
	for index in range(1, sections + 1):
		if not await super.walk_to(start.lerp(at, float(index) / sections)):
			return false
	return true


func state_checks() -> bool:
	for outcome in ["keep", "close"]:
		var path: String = "user://migration_" + outcome + ".cfg"
		var legacy := ConfigFile.new()
		legacy.set_value("franklin_loading_bay", "outcome", outcome)
		legacy.set_value("custom", "sentinel", "retained")
		if not require(legacy.save(path) == OK, "Could not create isolated legacy fixture"):
			return false
		var state := CAMPAIGN.new(path)
		var expected := 54 if outcome == "keep" else 52
		if not require(state.data.trust["Shockoe Bottom"] == expected and state.listen("delivery"),
				"Legacy save did not migrate"):
			state.free()
			return false
		state.reload()
		legacy.load(path)
		if not require(state.data.trust["Shockoe Bottom"] == expected and legacy.get_value("custom", "sentinel") == "retained",
				"Migration duplicated Trust or lost unrelated save data"):
			state.free()
			return false
		var before: Dictionary = state.data.duplicate(true)
		state.save_path = "user://missing-directory/failure.cfg"
		if not require(not state.act("june") and state.data == before, "Save failure changed live progress"):
			state.free()
			return false
		state.save_path = path
		if not require(state.act("june"), "Save retry did not succeed"):
			state.free()
			return false
		if not require(not state.act("hearing_both") and not state.act("waiver"), "Unmet hearing or Waiver gate was bypassed"):
			state.free()
			return false
		state.listen("walking")
		state.act("hearing_walking")
		state.act("birdie")
		state.act("waiver")
		state.act("waiver")
		if not require(state.data.waivers == 0 and not state.act("waiver"), "Seasonal Waiver limit failed"):
			state.free()
			return false
		for month in range(1, 12):
			if not require(state.act("month") and state.data.month == month and not state.waiver_active(),
					"Calendar transition failed"):
				state.free()
				return false
			if month % 3 == 0 and not require(state.data.waivers == 2, "Seasonal tokens did not replenish"):
				state.free()
				return false
		if not require(not state.act("month"), "Calendar advanced past the charter"):
			state.free()
			return false
		var clamped: Dictionary = state.data.duplicate(true)
		clamped.trust["Shockoe Bottom"] = 99
		clamped.scandal = 0
		state.persist(clamped)
		if not require(state.act("waiver") and state.data.trust["Shockoe Bottom"] == 100, "Trust was not clamped"):
			state.free()
			return false
		state.free()
	var future := ConfigFile.new()
	future.set_value("pilot", "state", {"version": 999})
	future.save("user://future.cfg")
	var protected := CAMPAIGN.new("user://future.cfg")
	var retained := FileAccess.get_file_as_bytes("user://future.cfg")
	var safe := not protected.listen("delivery") and retained == FileAccess.get_file_as_bytes("user://future.cfg")
	protected.free()
	return require(safe, "Unsupported save was overwritten")
