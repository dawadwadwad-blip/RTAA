extends Node3D
## Small authored encounters on the supported Franklin pavement.

const MODEL := preload("res://assets/mara/worker.glb")
const HUD_STYLE := preload("res://hud_style.gd")
const CAST := {
	"delivery": ["Inez · Delivery coordinator", 3.0],
	"walking": ["Owen · Neighbor", 6.5],
	"birdie": ["Wilma's Church Hill note", 10.0],
	"june": ["June · Intern", 13.5],
	"marcus": ["Marcus · Engineer", 17.0],
	"dee": ["Dee · Press aide", 20.5],
	"clue": ["Standing Committee notice", 24.0],
	"reporter": ["Local reporter", 27.5],
}
var driver: Node
var campaign: Node
var people := {}
var opened := false
var current := ""
var panel: PanelContainer
var heading: Label
var text: Label
var choices: VBoxContainer
var hint: Label
var buttons: Array[Button] = []
var dialogue_help: Label


func place() -> void:
	build_panel()
	for id: String in CAST:
		var at: Vector3 = driver.permit.desk.global_position + driver.permit.NORTH * float(CAST[id][1])
		at.y = 0
		at = driver.permit.surface_at(at, 8)
		if not at.is_finite():
			push_error("Pilot encounter has no supported pavement: " + id)
			continue
		people[id] = create_contact(self, CAST[id][0], at,
			atan2(-driver.permit.EAST.x, -driver.permit.EAST.z), id in ["clue", "birdie"])


func create_contact(parent: Node3D, title: String, at: Vector3, facing: float, notice := false) -> Node3D:
	var actor := Node3D.new()
	actor.name = title.validate_node_name()
	parent.add_child(actor)
	actor.global_position = at
	actor.rotation.y = facing
	if not notice:
		var model := MODEL.instantiate() as Node3D
		model.scale = Vector3.ONE * 0.95
		actor.add_child(model)
		var body := StaticBody3D.new()
		body.collision_layer = 8
		body.collision_mask = 0
		actor.add_child(body)
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.27
		capsule.height = 1.65
		shape.shape = capsule
		shape.position.y = 0.825
		body.add_child(shape)
		var players := model.find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty():
			var animation := players[0] as AnimationPlayer
			for clip in animation.get_animation_list():
				if clip.ends_with("Idle"):
					animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
					animation.play(clip)
					break
	else:
		driver.permit.fixture_box(actor, Vector3(0, 0.7, 0), Vector3(0.45, 1.4, 0.08), Color("635744"))
	var label: Label3D = driver.permit.add_sign(actor, title, Vector3(0, 2.05, 0), Color("fff4d9"), 0.0018)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.visibility_range_end = 28
	return actor


func nearest() -> String:
	if not driver.on_foot:
		return ""
	var at: Vector3 = driver.walker.global_position
	for id: String in people:
		if id == "reporter" and campaign.data.scandal < 10:
			continue
		if driver.permit.reachable(people[id], at, driver.STREET_MASK | driver.TRUCK_LAYER):
			return id
	if driver.permit.reachable(driver.permit.desk, at, driver.STREET_MASK | driver.TRUCK_LAYER):
		return "desk"
	return ""


func _process(_delta: float) -> void:
	if hint == null:
		return
	var target := nearest()
	hint.text = "J  Journal"
	if not target.is_empty():
		hint.text = "Q  " + ("Hearing / field office" if target == "desk" else str(CAST[target][0])) + "    J  Journal"
	if driver.opening != null:
		var opening_target: String = driver.opening.nearest()
		if not opening_target.is_empty():
			hint.text = "Q  " + str(driver.opening.TITLES[opening_target]) + "    J  Journal"
	var tour: Node = driver.tour
	if tour != null and tour.available and not opened and not tour.map.is_open:
		var tour_target: String = tour.nearest()
		if not tour_target.is_empty():
			hint.text = "Q  " + tour.TITLES[tour_target] + "    M  Compromise Map"
	people_visibility()


func people_visibility() -> void:
	if people.has("reporter"):
		people.reporter.visible = campaign.data.scandal >= 10
	if driver.permit.bay_sign != null:
		var state := "OPEN" if driver.permit.phase == driver.permit.Phase.KEEP else "CLOSED"
		if driver.permit.phase in [driver.permit.Phase.KEEP, driver.permit.Phase.CLOSE]:
			var notice := "LOADING BAY"
			if campaign.waiver_active():
				notice += "\nDELIVERY WINDOW WAIVER"
			if not campaign.data.hearing.is_empty():
				notice += "\nPUBLIC COMMENT FILED"
			driver.permit.bay_sign.text = notice + "\n" + state


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if driver.tour != null and driver.tour.map != null and driver.tour.map.is_open:
		return
	if event.physical_keycode == KEY_F10:
		return
	if event.physical_keycode == KEY_J:
		if opened:
			close()
		else:
			show_journal()
		get_viewport().set_input_as_handled()
	elif opened:
		if event.physical_keycode in [KEY_ESCAPE, KEY_Q]:
			close()
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_3:
			var index: int = event.physical_keycode - KEY_1
			if index < buttons.size():
				buttons[index].pressed.emit()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_Q:
		var tour: Node = driver.tour
		if tour != null:
			var tour_target: String = tour.nearest()
			if not tour_target.is_empty():
				tour.talk(tour_target)
				get_viewport().set_input_as_handled()
				return
		if driver.opening != null:
			var opening_target: String = driver.opening.nearest()
			if not opening_target.is_empty():
				driver.opening.talk(opening_target)
				get_viewport().set_input_as_handled()
				return
		var target := nearest()
		if not target.is_empty():
			talk(target)
			get_viewport().set_input_as_handled()


func build_panel() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 5
	add_child(canvas)
	var screen := Control.new()
	canvas.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint = HUD_STYLE.label("", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM)
	HUD_STYLE.outlined(hint, 4)
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 26.0
	hint.offset_right = 330.0
	hint.offset_top = -44.0
	hint.offset_bottom = -14.0
	panel = PanelContainer.new()
	screen.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -430
	panel.offset_right = 430
	panel.offset_top = -270
	panel.offset_bottom = 270
	panel.add_theme_stylebox_override("panel",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL_SOLID, HUD_STYLE.AMBER, 0, 0, 4, 0, 28, 28, 22, 22))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	panel.add_child(rows)
	var kicker := HUD_STYLE.label("BICHMOND  /  FIELD NOTE", HUD_STYLE.sign(), 13, HUD_STYLE.TEAL_LIGHT)
	rows.add_child(kicker)
	heading = HUD_STYLE.label("", HUD_STYLE.display(), 30, HUD_STYLE.CREAM)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(heading)
	rows.add_child(HUD_STYLE.rule())
	text = HUD_STYLE.label("", HUD_STYLE.body(), 18, HUD_STYLE.CREAM_SOFT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(text)
	choices = VBoxContainer.new()
	choices.add_theme_constant_override("separation", 8)
	rows.add_child(choices)
	dialogue_help = HUD_STYLE.label("Q / Esc  Close", HUD_STYLE.sign(), 14, HUD_STYLE.CREAM_MUTED)
	rows.add_child(dialogue_help)
	panel.hide()


func display(title: String, body: String) -> void:
	opened = true
	panel.show()
	heading.text = title
	text.text = body
	text.add_theme_font_size_override("font_size", 18)
	for button in buttons:
		choices.remove_child(button)
		button.queue_free()
	buttons.clear()
	dialogue_help.text = "Q / Esc  Close"
	driver.body.velocity = Vector3.ZERO
	driver.walker.velocity = Vector3.ZERO
	_fit_panel.call_deferred()


func option(label: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = "%d  %s" % [buttons.size() + 1, label]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	HUD_STYLE.style_button(button, 18)
	button.pressed.connect(callback)
	choices.add_child(button)
	buttons.append(button)
	dialogue_help.text = ("1  Choose" if buttons.size() == 1 else "1–%d  Choose" % buttons.size()) + "    Q / Esc  Close"
	_fit_panel.call_deferred()


func _fit_panel() -> void:
	if panel == null or not opened:
		return
	var height := clampf(panel.get_combined_minimum_size().y, 190.0, 540.0)
	panel.offset_top = -roundf(height * 0.5)
	panel.offset_bottom = roundf(height * 0.5)


func close() -> void:
	opened = false
	panel.hide()
	current = ""
	Input.action_release(&"permit_keep")
	Input.action_release(&"permit_close")
	driver.input_resume_frame = Engine.get_physics_frames() + 2


func record(id: String, success: String) -> void:
	if campaign.act(id):
		display("Entered in the program record", success + "\n\n" + campaign.summary())
	else:
		display("Record pending", campaign.error)
		option("Try again", record.bind(id, success))


func talk(id: String) -> void:
	current = id
	match id:
		"delivery":
			display("Inez · Delivery coordinator",
				"These deliveries keep the shops supplied. Keep the bay and we can unload here. Close it and we carry stock from another curb. Please count that work when you count the walking space.")
			option("Record the delivery Wish", hear.bind("delivery"))
		"walking":
			display("Owen · Neighbor",
				"I want room to pass without stepping around unloading stock. Closing the bay gives us space, but somebody still has to deliver to these shops. Keeping it means the walking-space problem waits.")
			option("Record the walking-space Fear", hear.bind("walking"))
		"birdie":
			display("Wilma Hitchens · A note from Church Hill",
				"Wilson, even little Su-Aive can carry a very large promise. Before you promise a utopia, knock on the next porch. Come find me on East Grace between 22nd and 23rd. Your journal has the driving route.")
			option("Thank Wilma and put SUAV on the truck", record.bind("birdie", "Wilma's introduction is recorded. SUAV is ready for the listening tour."))
		"june":
			display("June Castellanos · Intern",
				"I know who gets missed by these meetings. Put both neighbors on the record. I'll endorse your field-office lanyard, then we can discuss a temporary delivery window.")
			option("Accept June's access endorsement", record.bind("june", "June endorsed Wilson's field-office lanyard."))
		"marcus":
			display("Marcus Thibodeaux · Engineer",
				"The curb and the loading space are physical. A promise is lighter until someone has to carry it. Your supplies are in SUAV. Mark one decision, then inspect what it does to the street.")
			option("Record Marcus's inspection advice", record.bind("marcus", "Marcus joined the local program record."))
		"dee":
			display("Dee Fairweather · Press aide",
				"If you promised everyone the same curb, say what you actually chose. I can clarify the record once. After that, answer the reporter yourself.")
			option("Issue one honest clarification · Scandal −5", record.bind("dee", "Dee published the clarification."))
		"clue":
			display("Standing Committee · Notice of continued session",
				"The committee was never adjourned. This marginal note grants one Point of Order against a procedural challenge. A skeleton on Hanover is the next lead.")
			option("Keep the ordinance clue", record.bind("clue", "One Point of Order is available at the field office."))
		"reporter":
			display("Local reporter · Request for comment",
				"You promised more curb than the street contains. Will you put the actual decision and its cost on the record?")
			option("Answer honestly · Scandal −10", record.bind("reporter", "The response is public. The press request is resolved for this month."))
		"desk":
			desk()
	if driver.tour != null:
		driver.tour.append_options(id)


func hear(id: String) -> void:
	if campaign.listen(id):
		display("Listening notes", "Both choices have a cost. Keep the bay for deliveries, or close it for walking space. Use E at the desk to collect supplies, then 1 or 2 at the bay.")
	else:
		display("Listening notes pending", campaign.error)
		option("Try again", hear.bind(id))


func desk() -> void:
	display("Franklin field office", campaign.summary() + "\n\nHear both neighbors and mark the bay. Then file their public comments and an answer.")
	option("Public comment", hearing)
	option("Lanyard access / Waiver", office)
	option("Close the month", month_confirmation)


func hearing() -> void:
	if not campaign.data.hearing.is_empty():
		display("Hearing record", "Recorded response — " + campaign.data.hearing + ". The bay sign carries the public-comment notice.")
		return
	display("Public comment · Two witnesses",
		"Inez asks who will carry deliveries from the next curb. Owen asks who must step around them. Acknowledge a cost, or promise both groups everything.\n\nAn honest response adds 2 Trust. Promising both costs 3 Trust and adds 15 Scandal.")
	option("Acknowledge the delivery cost", record.bind("hearing_deliveries", "Delivery costs are recorded. The visible bay outcome remains the filed decision."))
	option("Acknowledge the walking-space cost", record.bind("hearing_walking", "Walking-space costs are recorded. The visible bay outcome remains the filed decision."))
	option("Promise both groups everything", record.bind("hearing_both", "The incompatible promises are on record. A reporter is waiting along the pavement."))


func office() -> void:
	if not campaign.data.seen.has("june"):
		display("Lanyard endorsement required", "Speak to June on the Franklin pavement to access program exceptions.")
		return
	if campaign.data.scandal >= 10:
		display("Press response outstanding", "Answer the reporter before exercising the field-office exception.")
		return
	display("Lanyard accepted",
		"A delivery-window Waiver lasts until the next month. It adds 3 Trust and 5 Scandal and uses one seasonal Waiver. The bay sign displays the exception.\n\nA Point of Order answers one procedural challenge and lowers Scandal by 5.")
	option("Issue the delivery-window Waiver", record.bind("waiver", "Temporary delivery hours approved until the next month."))
	option("Use one Point of Order", record.bind("point", "The procedural challenge is halted. The Point of Order is spent."))


func month_confirmation() -> void:
	display("Close the month?",
		"Exploration never advances the calendar. Confirming moves to the next month, expires this month's Waiver and replenishes two Waivers at a season boundary. August is the final month of this local program.")
	option("Confirm the next month", record.bind("month", "The next month is open. Review your local promises."))


func show_journal() -> void:
	var next_step := "Return to the desk to review exceptions or close the month."
	if not campaign.data.seen.has("delivery") or not campaign.data.seen.has("walking"):
		next_step = "Hear Inez and Owen on Franklin."
	elif campaign.data.outcome.is_empty():
		next_step = "Collect supplies and mark the Franklin bay."
	elif campaign.data.hearing.is_empty():
		next_step = "Return to the Franklin desk for public comment."
	var notes: Array[String] = [campaign.summary(),
		"Day One Pledge · " + ("made on camera" if campaign.data.day_one_pledge else "pending"),
		"Charter budget · $1",
		"Bay decision · " + (campaign.data.outcome if not campaign.data.outcome.is_empty() else "pending"),
		"Hearing · " + (campaign.data.hearing if not campaign.data.hearing.is_empty() else "pending"),
		"Delivery window · " + ("active until next month" if campaign.waiver_active() else "inactive"),
		"Point of Order · " + ("available" if campaign.data.point else ("spent" if campaign.data.point_used else "find the notice")),
		"Franklin · " + next_step,
		driver.tour.summary() if driver.tour != null else "Compromise Map · Available with local tour data"]
	notes.append("Church Hill notes · Mae %s · Ellis %s" % [
		"heard" if campaign.data.seen.has("church_character") else "pending",
		"heard" if campaign.data.seen.has("church_affordable") else "pending"])
	# P5-01 read-only return-visit status; does not advance the manual calendar.
	var return_milestone: Dictionary = campaign.calendar_milestone()
	notes.append("Post-covenant return · %d / %d sites · %s" % [
		return_milestone.returned.size(), return_milestone.districts_required.size(),
		"milestone ready" if return_milestone.ready else "pending"])
	if driver.opening != null:
		notes.append(driver.opening.objective())
	if not campaign.error.is_empty():
		notes.append(campaign.error)
	display("Wilson's program journal", "\n".join(notes))
	text.add_theme_font_size_override("font_size", 15)
	if driver.opening != null and not driver.opening.spec.is_empty():
		option("Day One / Church Hill route", driver.opening.begin)
	if driver.tour != null and driver.tour.available:
		option("Compromise Map", driver.tour.map.open)
