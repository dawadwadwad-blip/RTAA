extends Node3D

## Portable Autumn campaign trial. Simple synthetic geometry only: a plaza, one
## pedestal per authored interaction, a walkable Ren and the campaign UI. It is a
## gameplay fixture, not a Richmond neighborhood, and it never loads the
## production scene or touches the Pilot's version-4 profile.

const Campaign := preload("res://autumn/rva_autumn_campaign.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")
const PublicComment := preload("res://autumn/public_comment.gd")
const ScreenPrint := preload("res://autumn/presentation.gd")

const DEFINITION := "res://autumn/autumn_campaign.json"
const SAVE_PATH := "user://autumn_trial.cfg"
const RANGE := 2.6
const SPEED := 5.5
const RING := 7.0

var campaign
var definition: Dictionary
var walker: CharacterBody3D
var camera: Camera3D
var status: Label
var prompt: Label
var mission_label: Label
var objectives_label: Label
var dialogue: PanelContainer
var speaker_label: Label
var lines_label: Label
var choice_box: VBoxContainer
var journal_panel: PanelContainer
var journal_text: Label
var menu_panel: PanelContainer
var toast: Label
var ui_root: Control
var hearing_panel: PanelContainer
var hearing_speaker: Label
var hearing_lines: Label
var hearing_box: VBoxContainer
var hearing
var hearing_interaction := ""
var hearing_buttons: Array = []
var point_button: Button

var pedestals := {}
var interactables: Array = []
var active_interaction := ""
var choice_buttons: Array = []
var started := false
var _built := false


func _ready() -> void:
	# Headless --script trees may defer _ready; an explicit call must be safe.
	if _built:
		return
	_built = true
	_ensure_actions()
	definition = Catalog.load_json(DEFINITION)
	campaign = Campaign.new(definition)
	_build_environment()
	_build_ui()
	_show_menu()


func _ensure_actions() -> void:
	var keys := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A,
		"move_right": KEY_D, "interact": KEY_Q, "journal": KEY_J, "calendar": KEY_C,
		"save": KEY_F5, "file_receipt": KEY_F, "next_mission": KEY_N}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = keys[action]
		InputMap.action_add_event(action, event)


func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	add_child(light)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(46, 46)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("d8d2c2")
	ground.material_override = material
	add_child(ground)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(46, 0.2, 46)
	shape.shape = box
	shape.position.y = -0.1
	body.add_child(shape)
	add_child(body)

	walker = CharacterBody3D.new()
	walker.name = "Ren"
	walker.position = Vector3(0, 0.9, 0)
	var capsule := CollisionShape3D.new()
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.35
	capsule_shape.height = 1.7
	capsule.shape = capsule_shape
	walker.add_child(capsule)
	var avatar := MeshInstance3D.new()
	var avatar_mesh := CapsuleMesh.new()
	avatar_mesh.radius = 0.35
	avatar_mesh.height = 1.7
	avatar.mesh = avatar_mesh
	var avatar_material := StandardMaterial3D.new()
	avatar_material.albedo_color = Color("2f6f6a")
	avatar.material_override = avatar_material
	walker.add_child(avatar)
	add_child(walker)

	camera = Camera3D.new()
	camera.position = Vector3(0, 14, 12)
	add_child(camera)
	camera.look_at_from_position(Vector3(0, 14, 12), Vector3(0, 0, 0))
	camera.current = true
	_build_pedestals()


func _build_pedestals() -> void:
	for node in pedestals.values():
		node.queue_free()
	pedestals.clear()
	interactables.clear()
	var interactions: Array = definition.get("interactions", [])
	var columns := 6
	for index in interactions.size():
		var interaction: Dictionary = interactions[index]
		# Grid spacing is wider than the interaction range so the nearest
		# pedestal is always unambiguous.
		var at := Vector3((index % columns - (columns - 1) / 2.0) * 3.4,
			0, (index / columns - 2) * 3.4)
		var pedestal := StaticBody3D.new()
		pedestal.name = String(interaction.get("id", ""))
		pedestal.position = at
		var mesh := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = Vector3(0.9, 1.5, 0.9)
		mesh.mesh = cube
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("8c5a3c")
		mesh.material_override = material
		mesh.position.y = 0.75
		pedestal.add_child(mesh)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.9, 1.5, 0.9)
		shape.shape = box
		shape.position.y = 0.75
		pedestal.add_child(shape)
		var sign := Label3D.new()
		sign.text = String(interaction.get("node", ""))
		sign.font_size = 64
		sign.pixel_size = 0.006
		sign.position.y = 1.9
		sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		pedestal.add_child(sign)
		add_child(pedestal)
		pedestals[String(interaction.get("id", ""))] = pedestal
		interactables.append({"id": String(interaction.get("id", "")), "node": pedestal,
			"mission": String(interaction.get("mission", ""))})


func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	ui_root = root

	mission_label = Label.new()
	mission_label.position = Vector2(24, 20)
	mission_label.add_theme_font_size_override("font_size", 24)
	root.add_child(mission_label)
	objectives_label = Label.new()
	objectives_label.position = Vector2(24, 56)
	objectives_label.add_theme_font_size_override("font_size", 16)
	root.add_child(objectives_label)
	status = Label.new()
	status.position = Vector2(24, 610)
	status.add_theme_font_size_override("font_size", 16)
	root.add_child(status)
	prompt = Label.new()
	prompt.position = Vector2(24, 580)
	prompt.add_theme_font_size_override("font_size", 18)
	root.add_child(prompt)
	toast = Label.new()
	toast.position = Vector2(24, 640)
	toast.add_theme_font_size_override("font_size", 15)
	root.add_child(toast)

	dialogue = _panel(Vector2(220, 150), Vector2(840, 420))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	dialogue.add_child(rows)
	speaker_label = Label.new()
	speaker_label.add_theme_font_size_override("font_size", 22)
	rows.add_child(speaker_label)
	lines_label = Label.new()
	lines_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines_label.custom_minimum_size = Vector2(780, 120)
	lines_label.add_theme_font_size_override("font_size", 17)
	rows.add_child(lines_label)
	choice_box = VBoxContainer.new()
	choice_box.add_theme_constant_override("separation", 6)
	rows.add_child(choice_box)
	dialogue.hide()

	hearing_panel = PanelContainer.new()
	hearing_panel.position = Vector2(220, 140)
	hearing_panel.size = Vector2(840, 440)
	hearing_panel.add_theme_stylebox_override("panel", ScreenPrint.paper_style())
	var hearing_rows := VBoxContainer.new()
	hearing_rows.add_theme_constant_override("separation", 8)
	hearing_panel.add_child(hearing_rows)
	var stamp := Label.new()
	stamp.text = "CARYTOWN · PUBLIC COMMENT · PROVISIONAL"
	stamp.add_theme_color_override("font_color", ScreenPrint.ORANGE)
	stamp.add_theme_font_size_override("font_size", 14)
	hearing_rows.add_child(stamp)
	hearing_speaker = ScreenPrint.ink(Label.new(), 20)
	hearing_rows.add_child(hearing_speaker)
	hearing_lines = ScreenPrint.ink(Label.new(), 15)
	hearing_lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hearing_lines.custom_minimum_size = Vector2(780, 190)
	hearing_rows.add_child(hearing_lines)
	hearing_box = VBoxContainer.new()
	hearing_box.add_theme_constant_override("separation", 4)
	hearing_rows.add_child(hearing_box)
	hearing_panel.hide()
	ui_root.add_child(hearing_panel)

	journal_panel = _panel(Vector2(260, 90), Vector2(760, 540))
	journal_text = Label.new()
	journal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	journal_text.custom_minimum_size = Vector2(700, 480)
	journal_text.add_theme_font_size_override("font_size", 16)
	journal_panel.add_child(journal_text)
	journal_panel.hide()

	menu_panel = _panel(Vector2(310, 170), Vector2(660, 380))
	var menu_rows := VBoxContainer.new()
	menu_rows.add_theme_constant_override("separation", 12)
	menu_panel.add_child(menu_rows)
	var title := Label.new()
	title.text = "The Pilot · Autumn fixture"
	title.add_theme_font_size_override("font_size", 26)
	menu_rows.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Portable campaign trial. Synthetic geometry only."
	subtitle.add_theme_font_size_override("font_size", 15)
	menu_rows.add_child(subtitle)
	var continue_button := Button.new()
	continue_button.text = "1  Continue"
	continue_button.pressed.connect(continue_game)
	menu_rows.add_child(continue_button)
	var new_button := Button.new()
	new_button.text = "2  New Game"
	new_button.pressed.connect(new_game)
	menu_rows.add_child(new_button)
	var help := Label.new()
	help.text = "WASD move · Q interact · 1-4 choose · F receipt · N next\nJ journal · C calendar · F5 save · F10 menu"
	help.add_theme_font_size_override("font_size", 14)
	menu_rows.add_child(help)


func _panel(at: Vector2, size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = at
	panel.size = size
	var style := StyleBoxFlat.new()
	style.bg_color = Color("142c31")
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)
	ui_root.add_child(panel)
	return panel


func _show_menu() -> void:
	menu_panel.show()
	started = false


func new_game() -> void:
	campaign = Campaign.new(definition)
	menu_panel.hide()
	started = true
	campaign.start("A1")
	_refresh()
	_save()


func continue_game() -> bool:
	if not bool(campaign.load_file(SAVE_PATH)):
		toast.text = campaign.error
		return false
	menu_panel.hide()
	started = true
	if campaign.active_mission().is_empty() and not campaign.available().is_empty():
		campaign.start(campaign.available()[0])
	_refresh()
	return true


func _physics_process(_delta: float) -> void:
	if walker == null or not started:
		return
	var direction := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	walker.velocity = Vector3(direction.x * SPEED, 0, direction.y * SPEED)
	walker.move_and_slide()
	camera.look_at_from_position(walker.position + Vector3(0, 13, 10), walker.position)


func _process(_delta: float) -> void:
	if not started:
		return
	var nearest := nearest_interaction()
	prompt.text = ""
	if not nearest.is_empty():
		var interaction: Dictionary = campaign.interaction_definition(nearest)
		prompt.text = "Q  " + String(interaction.get("speaker", interaction.get("node", "")))
	if campaign.active_mission().is_empty():
		if not campaign.available().is_empty():
			prompt.text = "N  Start " + String(campaign.mission_definition(campaign.available()[0]).get("title", ""))
	elif campaign.progress().get("done") == campaign.progress().get("total"):
		prompt.text = "F  File the mission receipt"


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if menu_panel.visible:
		if event.physical_keycode == KEY_1:
			continue_game()
		elif event.physical_keycode == KEY_2:
			new_game()
		return
	if event.physical_keycode == KEY_Q:
		interact_nearest()
	elif event.physical_keycode in [KEY_1, KEY_2, KEY_3, KEY_4]:
		choose(event.physical_keycode - KEY_1)
	elif event.physical_keycode == KEY_F:
		file_receipt()
	elif event.physical_keycode == KEY_N:
		start_next()
	elif event.physical_keycode == KEY_J:
		_toggle_journal()
	elif event.physical_keycode == KEY_C:
		_toggle_calendar()
	elif event.physical_keycode == KEY_F5:
		_save()
	elif event.physical_keycode == KEY_F10:
		_show_menu()
	elif event.physical_keycode == KEY_ESCAPE:
		dialogue.hide()
		hearing_panel.hide()
		journal_panel.hide()


func nearest_interaction() -> String:
	var best := ""
	var best_distance := RANGE
	for row in interactables:
		var node: Node3D = row.node
		if not node.visible:
			continue
		var distance := walker.global_position.distance_to(node.global_position)
		if distance <= best_distance:
			best_distance = distance
			best = String(row.id)
	return best


func interaction_position(interaction_id: String) -> Vector3:
	var node: Node3D = pedestals.get(interaction_id)
	return node.global_position if node != null else Vector3.ZERO


func teleport_to(interaction_id: String) -> void:
	var node: Node3D = pedestals.get(interaction_id)
	if node != null:
		walker.global_position = node.global_position + Vector3(0, 0.9, 1.2)


func interact_nearest() -> Dictionary:
	var nearest := nearest_interaction()
	if nearest.is_empty():
		return {"ok": false, "message": "Nothing within reach."}
	return interact(nearest)


func interact(interaction_id: String) -> Dictionary:
	if campaign.active_mission() == "A4" and not _hearing_challenge(interaction_id).is_empty():
		return _open_hearing(interaction_id)
	var result: Dictionary = campaign.interact(interaction_id)
	active_interaction = interaction_id
	if not bool(result.get("ok")):
		toast.text = String(result.get("message", ""))
		return result
	var choices: Array = result.get("choices", [])
	if not choices.is_empty():
		_open_dialogue(result)
	else:
		speaker_label.text = String(result.get("speaker", ""))
		lines_label.text = "\n".join(result.get("lines", []))
		choice_box.hide()
		dialogue.show()
		active_interaction = ""
		_save()
	_refresh()
	return result


func choose(index: int) -> Dictionary:
	if active_interaction.is_empty() or index < 0 or index >= choice_buttons.size():
		return {"ok": false, "message": "No response selected."}
	var button: Button = choice_buttons[index]
	if button.disabled:
		return {"ok": false, "message": button.tooltip_text}
	var choice_id := String(button.get_meta("choice_id", ""))
	var result: Dictionary = campaign.interact(active_interaction, choice_id)
	if bool(result.get("ok")):
		toast.text = String(result.get("message", ""))
		_save()
	else:
		toast.text = String(result.get("message", ""))
	dialogue.hide()
	active_interaction = ""
	_refresh()
	return result


func _open_dialogue(result: Dictionary) -> void:
	speaker_label.text = String(result.get("speaker", ""))
	lines_label.text = "\n".join(result.get("lines", []))
	for button in choice_buttons:
		button.queue_free()
	choice_buttons.clear()
	for choice in result.get("choices", []):
		var button := Button.new()
		button.text = "%d  %s" % [choice_buttons.size() + 1, String(choice.get("label", ""))]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = not bool(choice.get("available", true))
		button.tooltip_text = String(choice.get("reason", ""))
		button.set_meta("choice_id", String(choice.get("id", "")))
		button.pressed.connect(choose.bind(choice_buttons.size()))
		choice_box.add_child(button)
		choice_buttons.append(button)
	choice_box.show()
	dialogue.show()


func _hearing_challenge(interaction_id: String) -> String:
	return {"a4_hearing_1": "pc_ordinance", "a4_hearing_2": "pc_curfew",
		"a4_hearing_3": "pc_record"}.get(interaction_id, "")


func _open_hearing(interaction_id: String) -> Dictionary:
	# The hearing presents an authored choice; it must not route around that
	# choice's mission state, prerequisites or once-only rule.
	var gate: Dictionary = campaign.interact(interaction_id)
	if not bool(gate.get("ok")):
		toast.text = String(gate.get("message", ""))
		return {"ok": false, "message": toast.text}
	if not String(campaign.chosen(interaction_id)).is_empty():
		toast.text = "The record already holds that response."
		return {"ok": false, "message": toast.text}
	hearing_interaction = interaction_id
	hearing = PublicComment.new(definition.get("public_comment", {}))
	var seed_value := int(campaign.data.month) * 97 + int(campaign.data.journal.size())
	var point: bool = campaign.data.flags.get("point_available", false) == true
	if not bool(hearing.start_round(_hearing_challenge(interaction_id), seed_value, point)):
		toast.text = hearing.error
		return {"ok": false, "message": hearing.error}
	_render_hearing()
	hearing_panel.show()
	return {"ok": true, "message": "Public comment opened."}


func _render_hearing() -> void:
	var round: Dictionary = hearing.current()
	hearing_speaker.text = "PUBLIC COMMENT · %d of %d" % [int(round.get("index", 0)) + 1, int(hearing.summary().rounds)]
	hearing_lines.text = "%s\n\nEVIDENCE · %s\nTESTIMONY · %s" % [round.get("prompt", ""),
		round.get("evidence", ""), round.get("testimony", "")]
	for button in hearing_box.get_children():
		button.queue_free()
	hearing_buttons.clear()
	point_button = null
	for response in round.get("responses", []):
		var button := Button.new()
		button.text = String(response.get("label", ""))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.set_meta("response_id", String(response.get("id", "")))
		button.set_meta("campaign_choice", String(response.get("campaign_choice", "")))
		button.pressed.connect(_answer_hearing.bind(String(response.get("id", "")),
			String(response.get("campaign_choice", ""))))
		hearing_box.add_child(button)
		hearing_buttons.append(button)
	var point: Dictionary = round.get("point_of_order", {})
	if bool(round.get("can_point", false)) and hearing_interaction == "a4_hearing_3":
		point_button = Button.new()
		point_button.text = String(point.get("label", "Point of Order"))
		point_button.add_theme_color_override("font_color", ScreenPrint.ORANGE)
		point_button.pressed.connect(_point_of_order)
		hearing_box.add_child(point_button)


func _answer_hearing(response_id: String, campaign_choice: String) -> Dictionary:
	var result: Dictionary = hearing.respond(response_id)
	if not bool(result.get("ok")):
		toast.text = String(result.get("error", ""))
		return result
	var applied: Dictionary = campaign.interact(hearing_interaction, campaign_choice)
	hearing_panel.hide()
	toast.text = String(applied.get("message", ""))
	if bool(applied.get("ok")):
		_save()
	_refresh()
	return applied


func _point_of_order() -> Dictionary:
	if not bool(hearing.point_of_order().get("ok")):
		toast.text = "No Point of Order is available."
		return {"ok": false}
	var applied: Dictionary = campaign.interact(hearing_interaction, "point")
	hearing_panel.hide()
	toast.text = String(applied.get("message", ""))
	if bool(applied.get("ok")):
		_save()
		_refresh()
	return applied


func file_receipt() -> Dictionary:
	var mission_id: String = campaign.active_mission()
	if mission_id.is_empty():
		return {"ok": false, "message": "No active mission."}
	var result: Dictionary = campaign.finish(mission_id)
	toast.text = String(result.get("message", ""))
	if bool(result.get("ok")):
		_save()
		_refresh()
		if not campaign.available().is_empty():
			start_next()
	return result


func start_next() -> Dictionary:
	var next: Array = campaign.available()
	if next.is_empty():
		return {"ok": false, "message": "No mission is available."}
	var result: Dictionary = campaign.start(String(next[0]))
	toast.text = String(result.get("message", ""))
	_refresh()
	_save()
	return result


func save() -> bool:
	return _save()


func _save() -> bool:
	var ok: bool = campaign.save(SAVE_PATH)
	if not ok:
		toast.text = campaign.error
	return ok


func _refresh() -> void:
	var mission_id: String = campaign.active_mission()
	for row in interactables:
		var node: Node3D = row.node
		node.visible = String(row.mission) == mission_id
	if mission_id.is_empty():
		mission_label.text = "Autumn closed" if campaign.available().is_empty() else "Between missions"
		objectives_label.text = "%s · %s" % [campaign.calendar().month_name, campaign.calendar().season]
		return
	var mission: Dictionary = campaign.mission_definition(mission_id)
	mission_label.text = String(mission.get("title", mission_id)) + " · " + String(mission.get("district", ""))
	var lines: Array = []
	for objective in mission.get("objectives", []):
		if bool(objective.get("optional", false)):
			continue
		var done: bool = campaign.mission_state(mission_id).objectives.has(String(objective.get("id", "")))
		lines.append(("[x] " if done else "[ ] ") + String(objective.get("label", "")))
	lines.append("")
	lines.append("%s · %s · Trust %d · Scandal %d" % [campaign.calendar().month_name,
		campaign.calendar().season, campaign.trust(String(mission.get("district", "Church Hill"))),
		int(campaign.data.scandal)])
	objectives_label.text = "\n".join(lines)
	status.text = "Mission %s · %d of %d objectives" % [mission_id,
		int(campaign.progress().get("done", 0)), int(campaign.progress().get("total", 0))]


func _toggle_journal() -> void:
	journal_panel.show()
	var lines: Array = ["Ren's program journal", ""]
	for entry in campaign.journal():
		lines.append("· " + String(entry.get("text", "")))
	if campaign.journal().is_empty():
		lines.append("Nothing recorded yet.")
	lines.append("")
	lines.append("Funding · " + String(campaign.data.flags.get("tate_funding", "undecided")))
	lines.append("Point of Order · " + ("available" if campaign.data.flags.get("point_available", false) == true else "none"))
	journal_text.text = "\n".join(lines)


func _toggle_calendar() -> void:
	var calendar: Dictionary = campaign.calendar()
	journal_panel.show()
	journal_text.text = "Civic calendar\n\n%s · %s\nWaivers %d · active until month %d\nLast milestone %s\n\nAutumn: Day One, Skeleton on Hanover, Listening Tour, Block Party, Folk Festival." % [
		String(calendar.month_name), String(calendar.season), int(calendar.waivers),
		int(calendar.waiver_until), String(calendar.milestone)]
