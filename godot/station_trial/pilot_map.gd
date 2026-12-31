extends Node
var legend:Label
var help: Label
const INPUT_SETTINGS := preload("res://input_settings.gd")
## Offline map drawn from the same cooked nodes and edges used by the truck.

const RULES := preload("res://pilot_tour_rules.gd")
const HUD_STYLE := preload("res://hud_style.gd")

class Streets extends Control:
	const ATLAS=preload("res://river_atlas.gd")
	var river
	var relief:Texture2D
	var show_river=false
	var show_gps=false
	var gps: Node
	var network: Dictionary
	var sites := {}
	var player := Vector2.ZERO
	var selected := "Church Hill"
	var bounds := Rect2()
	var core_bounds := Rect2()
	var gps_bounds := Rect2()
	var indexed := {}
	var labels := {}

	func active_bounds() -> Rect2:
		return gps_bounds if (show_gps and gps_bounds.has_area()) else core_bounds

	func point(at: Vector2) -> Vector2:
		var b := active_bounds()
		var scale := minf((size.x - 36) / b.size.x, (size.y - 36) / b.size.y)
		return (at - b.get_center()) * scale + size * 0.5

	func unproject(local_pt: Vector2) -> Vector2:
		var b := active_bounds()
		var scale := minf((size.x - 36) / b.size.x, (size.y - 36) / b.size.y)
		return (local_pt - size * 0.5) / scale + b.get_center()

	func _gui_input(event: InputEvent) -> void:
		if show_river or gps == null:
			return
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var world_xz := unproject(event.position)
			gps.set_custom_destination(world_xz, "Pinned destination")
			queue_redraw()
			accept_event()

	func _draw() -> void:
		if show_river:
			if relief==null:relief=ATLAS.terrain(river.crossing.heights)
			ATLAS.draw(self,river,player,relief,HUD_STYLE.sign())
			return
		if indexed.is_empty():
			return
		var style = preload("res://hud_style.gd")
		if show_gps and gps != null and gps.router != null and gps.router.loaded:
			var r = gps.router
			for e_idx: int in range(r.edge_count):
				var u: int = r._edges_u[e_idx]
				var v: int = r._edges_v[e_idx]
				var p1 := point(Vector2(r._nodes_x[u], r._nodes_z[u]))
				var p2 := point(Vector2(r._nodes_x[v], r._nodes_z[v]))
				var col := Color("c45b4d") if r.is_edge_closed(e_idx) else Color("3c4f4d")
				draw_line(p1, p2, col, 1.5 if r.is_edge_closed(e_idx) else 1.0, true)
		for edge: Dictionary in network.edges:
			draw_line(point(indexed[edge.a]), point(indexed[edge.b]), Color("4f6462"), 2, true)
		if gps != null and bool(gps.active_route.get("ok", false)):
			var pts: PackedVector2Array = gps.active_route.get("points", PackedVector2Array())
			if pts.size() >= 2:
				var mapped := PackedVector2Array()
				for p: Vector2 in pts:
					mapped.append(point(p))
				draw_polyline(mapped, style.AMBER, 3.2, true)
		if gps != null and not gps.active_destination.is_empty():
			var xz: Array = gps.active_destination.get("xz", [0.0, 0.0])
			var d_pt := point(Vector2(float(xz[0]), float(xz[1])))
			draw_circle(d_pt, 6.5, style.AMBER_LIGHT)
			draw_string(style.sign(), d_pt + Vector2(10, -8), str(gps.active_destination.get("name", "")),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, style.AMBER_LIGHT)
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
	for name: String in ["Church Hill", "Shockoe Bottom", "Local covenant", "James River", "GPS"]:
		var button := Button.new()
		button.text = "%d  %s" % [tabs.get_child_count() + 1, name]
		button.custom_minimum_size = Vector2(236, 42)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(select.bind(name))
		tabs.add_child(button)
		tab_buttons[name] = button
	drawing = Streets.new()
	drawing.river=tour.driver.river
	drawing.gps=tour.driver.gps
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
	drawing.core_bounds = drawing.bounds
	if drawing.gps != null:
		for d: Dictionary in drawing.gps.get_destinations():
			if str(d.get("id", "")) == "belle_isle_quarry":
				continue
			var xz: Array = d.get("xz", [0.0, 0.0])
			var pt := Vector2(float(xz[0]), float(xz[1]))
			drawing.gps_bounds = Rect2(pt, Vector2.ZERO) if not drawing.gps_bounds.has_area() else drawing.gps_bounds.expand(pt)
		if drawing.gps_bounds.has_area():
			drawing.gps_bounds = drawing.gps_bounds.grow(260)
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
	legend = HUD_STYLE.label("Prepared streets · Amber selected site · Teal Wilson", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_MUTED)
	legend.position = Vector2(34, 616)
	screen.add_child(legend)
	var attribution := HUD_STYLE.label("Map data © OpenStreetMap contributors · ODbL 1.0", HUD_STYLE.body(), 13, HUD_STYLE.CREAM_MUTED)
	attribution.position = Vector2(34, 640)
	screen.add_child(attribution)
	help = HUD_STYLE.label("", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_SOFT)
	help.position = Vector2(34, 674)
	screen.add_child(help)
	canvas.hide()


func open() -> void:
	help.text = "1-5  Pages    Click map  Pin GPS    %s / Esc  Close    F10  Menu" % INPUT_SETTINGS.label_for(&"map_toggle")
	tour.driver.story.close()
	is_open = true
	canvas.show()
	var at: Vector3 = tour.driver.walker.global_position if tour.driver.on_foot else tour.driver.body.global_position
	drawing.player = Vector2(at.x, at.z)
	var near_island=at.x < -2350 and at.x > -3200 and at.z > -400 and at.z < 425
	select("James River" if near_island or tour.driver.river.afloat else tour.campaign.data.tour.active)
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
	drawing.show_river=name=="James River"
	drawing.show_gps=name=="GPS"
	legend.text=("Gold perimeter trail · Pale ridge paths" if drawing.show_river
		else "Expanded Richmond streets · Amber route · Click map to pin" if drawing.show_gps
		else "Prepared streets · Amber selected site · Teal Wilson")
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
	if drawing.show_gps:
		title.text = "GPS Navigation · Expanded Richmond"
		var gps = tour.driver.gps
		if gps == null:
			text.text = "GPS navigation unavailable."
			return
		var status_lines := PackedStringArray(["Select a neighborhood destination below or click anywhere on the map to pin a route.\n"])
		if not gps.active_destination.is_empty():
			status_lines.append("Destination · " + str(gps.active_destination.get("name", "")))
			if not gps.last_error.is_empty():
				status_lines.append("Status · " + gps.last_error)
			elif bool(gps.active_route.get("ok", false)) and not gps.last_progress.is_empty():
				var rem := float(gps.last_progress.get("remaining_m", 0.0))
				var nt: Dictionary = gps.last_progress.get("next_turn", {})
				status_lines.append("Remaining · %s" % gps.router.format_distance(rem))
				status_lines.append("Next · %s (%s)" % [str(nt.get("instruction", "")), gps.router.format_distance(float(nt.get("distance_m", 0.0)))])
		else:
			status_lines.append("No active destination.")
		status_lines.append("Avoid freeways · " + ("ON" if gps.avoid_freeways else "OFF"))
		if gps.router.has_closures():
			status_lines.append("Street closures active · Rerouting around blocked segments")
		text.text = "\n".join(status_lines)
		for dest: Dictionary in gps.get_destinations():
			button("%s — %s" % [str(dest.get("neighborhood", "")), str(dest.get("name", ""))], func():
				gps.set_destination(dest)
				select("GPS"))
		button("Avoid freeways: " + ("ON" if gps.avoid_freeways else "OFF"), func():
			gps.toggle_avoid_freeways()
			select("GPS"))
		if bool(gps.active_route.get("ok", false)):
			button("Close street ahead (test detour)", func():
				gps.close_street_ahead()
				select("GPS"))
		if gps.router.has_closures():
			button("Reopen closed streets", func():
				gps.reopen_all_streets()
				select("GPS"))
		if not gps.active_destination.is_empty():
			button("Clear GPS route", func():
				gps.clear_route()
				select("GPS"))
		return
	if drawing.show_river:
		title.text="James River and Belle Isle"
		text.text="Mayo Island\nWalk down the ramp east of Mayo Bridge and press K at the orange flag. Paddle across to the island. Follow the path around the warehouse to the numbered stones.\n\nBelle Isle\nPaddle west past Manchester Bridge. Just beyond the Lee Bridge, approach the island bank and press K to land. The suspended footbridge also leads here from the north bank.\n\nQuarry Spring\nFollow the gold path west along the north bank. The narrower paths climb the wooded ridge above the pool."
		button("Show the north launch beacon",guide_to_river)
		return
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
	if tour.driver.gps != null and drawing.sites.has(name):
		button("Route to " + name, func():
			var s_pt: Vector2 = drawing.sites[name]
			tour.driver.gps.set_custom_destination(s_pt, name)
			close())


func guide_to_river() -> void:
	tour.driver.river.guiding=true
	close()

func track(district: String) -> void:
	if tour.campaign.tour_action("track", district):
		close()
	else:
		tour.driver.show_save_message(tour.campaign.error)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.physical_keycode == KEY_F10:
		return
	if event.is_action_pressed(&"map_toggle"):
		if is_open:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif is_open:
		if event.physical_keycode == KEY_ESCAPE:
			close()
		elif event.physical_keycode in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
			select(["Church Hill", "Shockoe Bottom", "Local covenant", "James River", "GPS"][event.physical_keycode - KEY_1])
		get_viewport().set_input_as_handled()
