extends Node
## Offline map drawn from the same cooked nodes and edges used by the truck.

const RULES := preload("res://pilot_tour_rules.gd")
const HUD_STYLE := preload("res://hud_style.gd")

class Streets extends Control:
	var network: Dictionary
	var sites := {}
	var player := Vector2.ZERO
	var selected := "Church Hill"
	var bounds := Rect2()
	var indexed := {}
	var labels := {}

	func point(at: Vector2) -> Vector2:
		var scale := minf((size.x - 36) / bounds.size.x, (size.y - 36) / bounds.size.y)
		return (at - bounds.get_center()) * scale + size * 0.5

	func _draw() -> void:
		if indexed.is_empty():
			return
		var style = preload("res://hud_style.gd")
		for edge: Dictionary in network.edges:
			draw_line(point(indexed[edge.a]), point(indexed[edge.b]), Color("4f6462"), 2, true)
		for name: String in labels:
			var at := point(labels[name].sum / labels[name].count)
			at.x = clampf(at.x, 10, size.x - 110)
			if name == "North 23rd Street":
				at += Vector2(-12, 24)
			draw_string(style.sign(), at, name.trim_prefix("East ").trim_prefix("North "),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8a978f"))
		for name: String in sites:
			var at := point(sites[name])
			var color: Color = style.AMBER if name == selected else style.CREAM
			draw_circle(at, 7, color)
			draw_string(style.display(), at + Vector2(12, -10), name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19, color)
		draw_circle(point(player), 5, style.TEAL_LIGHT)
		draw_string(style.sign(), Vector2(14, 28), "N  ↑",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, style.CREAM_SOFT)


var tour: Node
var is_open := false
var canvas: CanvasLayer
var drawing: Streets
var title: Label
var text: Label
var actions: VBoxContainer
var page := "Church Hill"
var detail_scroll: ScrollContainer
var tab_buttons := {}


func _ready() -> void:
	canvas = CanvasLayer.new()
	canvas.layer = 19
	add_child(canvas)
	var screen := Control.new()
	canvas.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color("101514")
	screen.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var kicker := HUD_STYLE.label("BICHMOND  /  FIELD MAP", HUD_STYLE.sign(), 14, HUD_STYLE.TEAL_LIGHT)
	kicker.position = Vector2(34, 14)
	screen.add_child(kicker)
	title = HUD_STYLE.label("", HUD_STYLE.display(), 32, HUD_STYLE.CREAM)
	title.position = Vector2(32, 30)
	screen.add_child(title)
	var tabs := HBoxContainer.new()
	tabs.position = Vector2(32, 82)
	tabs.add_theme_constant_override("separation", 6)
	screen.add_child(tabs)
	for name: String in ["Church Hill", "Shockoe Bottom", "Local covenant"]:
		var button := Button.new()
		button.text = "%d  %s" % [tabs.get_child_count() + 1, name]
		button.custom_minimum_size = Vector2(400, 42)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(select.bind(name))
		tabs.add_child(button)
		tab_buttons[name] = button
	drawing = Streets.new()
	drawing.position = Vector2(32, 142)
	drawing.size = Vector2(520, 462)
	drawing.clip_contents = true
	screen.add_child(drawing)
	drawing.network = tour.driver.network
	for node: Dictionary in drawing.network.nodes:
		var at := Vector2(node.xz[0], node.xz[1])
		drawing.indexed[node.id] = at
		drawing.bounds = Rect2(at, Vector2.ZERO) if drawing.indexed.size() == 1 else drawing.bounds.expand(at)
	drawing.bounds = drawing.bounds.grow(20)
	for edge: Dictionary in drawing.network.edges:
		if edge.name not in ["East Main Street", "East Franklin Street", "East Grace Street",
				"East Broad Street", "North 21st Street", "North 22nd Street", "North 23rd Street"]:
			continue
		if not drawing.labels.has(edge.name):
			drawing.labels[edge.name] = {"sum": Vector2.ZERO, "count": 0}
		drawing.labels[edge.name].sum += (drawing.indexed[edge.a] + drawing.indexed[edge.b]) * 0.5
		drawing.labels[edge.name].count += 1
	detail_scroll = ScrollContainer.new()
	detail_scroll.position = Vector2(580, 142)
	detail_scroll.size = Vector2(650, 350)
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	screen.add_child(detail_scroll)
	text = HUD_STYLE.label("", HUD_STYLE.body(), 18, HUD_STYLE.CREAM_SOFT)
	text.custom_minimum_size = Vector2(620, 0)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_scroll.add_child(text)
	actions = VBoxContainer.new()
	actions.position = Vector2(580, 512)
	actions.size = Vector2(650, 150)
	actions.add_theme_constant_override("separation", 6)
	screen.add_child(actions)
	var legend := HUD_STYLE.label("Prepared streets · Amber selected site · Teal Ren", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_MUTED)
	legend.position = Vector2(34, 616)
	screen.add_child(legend)
	var attribution := HUD_STYLE.label("Map data © OpenStreetMap contributors · ODbL 1.0", HUD_STYLE.body(), 13, HUD_STYLE.CREAM_MUTED)
	attribution.position = Vector2(34, 640)
	screen.add_child(attribution)
	var help := HUD_STYLE.label("1–3  Pages    Tab / Enter  Choose    M / Esc  Close    F10  Menu", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_SOFT)
	help.position = Vector2(34, 674)
	screen.add_child(help)
	canvas.hide()


func open() -> void:
	tour.driver.story.close()
	is_open = true
	canvas.show()
	select(tour.campaign.data.tour.active)
	var at: Vector3 = tour.driver.walker.global_position if tour.driver.on_foot else tour.driver.body.global_position
	drawing.player = Vector2(at.x, at.z)
	drawing.queue_redraw()


func close() -> void:
	is_open = false
	canvas.hide()
	get_viewport().gui_release_focus()
	tour.driver.input_resume_frame = Engine.get_physics_frames() + 2


func button(label: String, callback: Callable) -> void:
	var item := Button.new()
	item.text = label
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	HUD_STYLE.style_button(item, 17)
	item.pressed.connect(callback)
	actions.add_child(item)


func select(name: String) -> void:
	page = name
	for tab_name: String in tab_buttons:
		var tab: Button = tab_buttons[tab_name]
		HUD_STYLE.style_button(tab, 18)
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if tab_name == name:
			tab.add_theme_stylebox_override("normal",
				HUD_STYLE.accent_box(HUD_STYLE.RAISED, HUD_STYLE.AMBER, 0, 0, 3, 0, 14, 14, 8, 8))
	detail_scroll.scroll_vertical = 0
	for child in actions.get_children():
		child.queue_free()
	for district: String in RULES.DISTRICTS:
		var at: Vector3 = tour.next_fixture(district).global_position
		drawing.sites[district] = Vector2(at.x, at.z)
	drawing.queue_redraw()
	var data: Dictionary = tour.campaign.data
	title.text = "Compromise Map · %d / 2 local signatures" % RULES.signatures(data)
	if name == "Local covenant":
		text.text = "Protections\nKeep shared access clear. Displace no household through these local promises.\n\n" + (
			"Protections published." if data.tour.pledge else "Publish the protections before requesting signatures.")
		text.text += "\n\nCovenant · " + ("recorded" if data.tour.ratified else "awaiting the neighborhood register")
		text.text += "\n\n" + ("The two-neighborhood chapter is recorded. These protections and work receipts remain in the local ledger."
			if data.tour.ratified else "Bring both eligible signatures to the Franklin register to ratify this local chapter.")
		button("Read / publish protections", tour.pledge_dialog)
		button("Read the local ledger", tour.show_ledger)
		return
	var definition: Dictionary = RULES.DISTRICTS[name]
	var row: Dictionary = data.tour.districts[name]
	drawing.selected = name
	text.text = name + "\n\nWish · " + definition.wish + "\nFear · " + definition.fear
	text.text += "\n\nTrust · %d / 60 required\nWork · %s\nReviews · %d / 2" % [data.trust[name], row.stage, row.reviews.size()]
	if not row.promise.is_empty():
		text.text += "\nPromise · " + definition.choices[row.promise].title
	text.text += "\n\n" + ("Signature recorded." if row.signed else "Signature awaiting an in-person request.")
	var reasons := RULES.signature_reasons(data, name)
	text.text += "\n" + ("Eligible for a local signature." if reasons.is_empty() else "\n".join(reasons))
	if row.stage == "none":
		for id: String in definition.choices:
			button(definition.choices[id].title, tour.offer_dialog.bind(name, id))
	button("Track " + name, track.bind(name))


func track(district: String) -> void:
	if tour.campaign.tour_action("track", district):
		close()
	else:
		tour.driver.show_save_message(tour.campaign.error)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.physical_keycode == KEY_F10:
		return
	if event.physical_keycode == KEY_M:
		if is_open:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif is_open:
		if event.physical_keycode == KEY_ESCAPE:
			close()
		elif event.physical_keycode in [KEY_1, KEY_2, KEY_3]:
			select(["Church Hill", "Shockoe Bottom", "Local covenant"][event.physical_keycode - KEY_1])
		get_viewport().set_input_as_handled()
