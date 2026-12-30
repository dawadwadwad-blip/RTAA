extends Node
## Lightweight GPS navigation controller and minimal corner minimap HUD.
## Reuses the compact indexed road graph and matches HUD_STYLE wayfinding plates.

const GPS_ROUTER := preload("res://gps_router.gd")
const HUD_STYLE := preload("res://hud_style.gd")

const REROUTE_COOLDOWN_S := 1.0
const PROGRESS_INTERVAL_S := 0.15
const MINIMAP_RADIUS_M := 220.0
const NAV_DISABLED_MESSAGE := "Navigation unavailable: road graph does not match this map."


class GpsMinimap extends Control:
	var nav: Node
	var player_xz := Vector2.ZERO
	var heading_xz := Vector2(0, -1)

	func _draw() -> void:
		if nav == null or nav.router == null or not nav.router.loaded:
			return
		var center := size * 0.5
		var scale := minf(size.x, size.y) / (MINIMAP_RADIUS_M * 2.0)
		var r2 := (MINIMAP_RADIUS_M * 1.35) * (MINIMAP_RADIUS_M * 1.35)
		var router = nav.router

		# Draw nearby roads from the compact indexed graph using spatial grid
		var near_edges: PackedInt32Array = router.nearby_edges(player_xz, MINIMAP_RADIUS_M * 1.35)
		for e_idx: int in near_edges:
			var u: int = router._edges_u[e_idx]
			var v: int = router._edges_v[e_idx]
			var ax: float = router._nodes_x[u]
			var az: float = router._nodes_z[u]
			var dx := ax - player_xz.x
			var dz := az - player_xz.y
			if dx * dx + dz * dz > r2:
				continue
			var bx: float = router._nodes_x[v]
			var bz: float = router._nodes_z[v]
			var p1 := (Vector2(ax, az) - player_xz) * scale + center
			var p2 := (Vector2(bx, bz) - player_xz) * scale + center
			var closed: bool = router.is_edge_closed(e_idx)
			var is_fw: bool = (router._edges_flags[e_idx] & GPS_ROUTER.FLAG_FREEWAY) != 0
			var col := Color("c45b4d") if closed else (Color("5a6e6b") if is_fw else Color("435553"))
			draw_line(p1, p2, col, 2.2 if closed else 1.5, true)

		# Draw active route polyline
		var route: Dictionary = nav.active_route
		if bool(route.get("ok", false)):
			var pts: PackedVector2Array = route.get("points", PackedVector2Array())
			var cursor := clampi(int(route.get("cursor", 0)), 0, maxi(0, pts.size() - 2))
			if pts.size() >= 2:
				var mapped := PackedVector2Array()
				for i: int in range(cursor, pts.size()):
					mapped.append((pts[i] - player_xz) * scale + center)
				if mapped.size() >= 2:
					draw_polyline(mapped, HUD_STYLE.INK_DEEP, 5.0, true)
					draw_polyline(mapped, HUD_STYLE.AMBER, 2.6, true)

			var dest_xz: Vector2 = route.get("destination_xz", Vector2.ZERO)
			var dest_pt := (dest_xz - player_xz) * scale + center
			if Rect2(Vector2.ZERO, size).has_point(dest_pt):
				draw_circle(dest_pt, 4.5, HUD_STYLE.AMBER_LIGHT)
			else:
				var clamped := center + (dest_pt - center).normalized() * (minf(size.x, size.y) * 0.45)
				draw_circle(clamped, 3.5, HUD_STYLE.AMBER)

		# Player directional arrow (North-up)
		var fwd := heading_xz.normalized() if heading_xz.length_squared() > 0.001 else Vector2(0, -1)
		var right := Vector2(-fwd.y, fwd.x)
		var tip := center + fwd * 7.0
		var left_pt := center - fwd * 5.0 - right * 4.5
		var right_pt := center - fwd * 5.0 + right * 4.5
		draw_colored_polygon(PackedVector2Array([tip, right_pt, left_pt]), HUD_STYLE.TEAL_LIGHT)
		draw_string(HUD_STYLE.sign(), Vector2(6, 14), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, HUD_STYLE.CREAM_MUTED)


var driver: Node
var router := GPS_ROUTER.new()
var active_destination: Dictionary = {}
var active_route: Dictionary = {}
var last_progress: Dictionary = {}
var last_error := ""
var avoid_freeways := false
var minimap_visible := true
var reroute_count := 0
var generation_verified := false
# True only while the compact graph is verified for the current scene generation.
var fallback_active := false
# True when a verified compact graph is loaded or a validated scene road network is in use.
var navigation_available := false

var _pending_req_id := -1
var _progress_timer := 0.0
var _reroute_cooldown := 0.0
var _last_mode := "car"
var _last_player_xz := Vector2.ZERO

var hud_plate: PanelContainer
var turn_label: Label
var distance_label: Label
var status_label: Label
var minimap: GpsMinimap


func setup(parent_driver: Node, hud_canvas: Control, graph_path: String = "") -> void:
	driver = parent_driver
	var expected_sha := ""
	var expected_generation := ""
	if driver != null and driver.get_parent() != null:
		expected_sha = str(driver.get_parent().get_meta("source_manifest_sha256", ""))
		expected_generation = str(driver.get_parent().get_meta("free_drive_generation", ""))
	var compact_loaded := router.load_from_file(graph_path) if not graph_path.is_empty() else router.load_default_graph()
	# The base GIS manifest alone does not identify an expanded map cook, so the scene's
	# free_drive_generation must be present and must match the generation stored in the graph.
	generation_verified = compact_loaded and not expected_generation.is_empty() and router.verify_generation(expected_sha, expected_generation)
	fallback_active = false
	if compact_loaded and not generation_verified:
		# A stale or unverifiable graph may route over roads that are no longer cooked.
		# Reject it and try the road network stored inside the current scene instead.
		push_warning("GPS graph is stale or unverifiable for the current scene; rejecting it and trying the scene road network.")
		router = GPS_ROUTER.new()
		compact_loaded = false
	if not compact_loaded:
		var scene_network: Variant = driver.get("network") if driver != null else null
		if scene_network is Dictionary and not (scene_network as Dictionary).is_empty():
			if router.load_from_dictionary(scene_network):
				fallback_active = true
	navigation_available = router.loaded
	if not navigation_available:
		# No verified graph and no safe scene fallback: refuse to route at all.
		push_warning("GPS navigation disabled: no verified road graph and no valid scene road network.")
	if hud_canvas != null:
		_build_hud(hud_canvas)


func _build_hud(hud_canvas: Control) -> void:
	hud_plate = PanelContainer.new()
	hud_plate.name = "GpsHudPlate"
	hud_plate.add_theme_stylebox_override("panel",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL, HUD_STYLE.TEAL_LIGHT, 3, 0, 0, 0, 10, 10, 8, 8))
	hud_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(hud_plate)
	hud_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hud_plate.offset_left = 26.0
	hud_plate.offset_right = 232.0
	hud_plate.offset_top = -238.0
	hud_plate.offset_bottom = -56.0
	hud_plate.visible = false

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_plate.add_child(stack)

	turn_label = HUD_STYLE.label("GPS  Ready", HUD_STYLE.display(), 17, HUD_STYLE.CREAM)
	turn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	turn_label.custom_minimum_size.x = 186.0
	stack.add_child(turn_label)

	distance_label = HUD_STYLE.label("", HUD_STYLE.body_bold(), 13, HUD_STYLE.AMBER_LIGHT)
	stack.add_child(distance_label)

	status_label = HUD_STYLE.label("", HUD_STYLE.body(), 12, HUD_STYLE.CREAM_MUTED)
	status_label.visible = false
	stack.add_child(status_label)

	minimap = GpsMinimap.new()
	minimap.nav = self
	minimap.custom_minimum_size = Vector2(186.0, 108.0)
	minimap.clip_contents = true
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(minimap)


func get_destinations() -> Array[Dictionary]:
	return router.get_destinations()


func set_destination(dest: Dictionary) -> void:
	if not navigation_available:
		# Navigation is disabled without a verified graph or a validated scene road network.
		active_destination.clear()
		active_route.clear()
		last_progress.clear()
		last_error = NAV_DISABLED_MESSAGE
		_refresh_hud()
		return
	active_destination = dest.duplicate(true)
	last_error = ""
	reroute_count = 0
	_request_current_route(false)
	_refresh_hud()


func set_destination_by_id(dest_id: String) -> bool:
	for d: Dictionary in router.get_destinations():
		if str(d.get("id", "")) == dest_id:
			set_destination(d)
			return true
	return false


func set_custom_destination(xz: Vector2, label: String = "Pinned point") -> void:
	set_destination({
		"id": "custom",
		"name": label,
		"neighborhood": "Richmond",
		"xz": [xz.x, xz.y],
	})


func clear_route() -> void:
	active_destination.clear()
	active_route.clear()
	last_progress.clear()
	last_error = ""
	_pending_req_id = -1
	_refresh_hud()


func toggle_minimap() -> void:
	minimap_visible = not minimap_visible
	_refresh_hud()


func toggle_avoid_freeways() -> void:
	avoid_freeways = not avoid_freeways
	if not active_destination.is_empty():
		_request_current_route(true)


func close_street_ahead() -> String:
	if not bool(active_route.get("ok", false)):
		return ""
	var edges: PackedInt32Array = active_route.get("edges", PackedInt32Array())
	var cursor := clampi(int(active_route.get("cursor", 0)), 0, maxi(0, edges.size() - 1))
	if edges.is_empty():
		return ""
	var target_idx := mini(cursor + 1, edges.size() - 1)
	var edge_idx := edges[target_idx]
	var street_name := router.get_street_name(edge_idx)
	router.close_edge(edge_idx)
	_request_current_route(true)
	return street_name


func reopen_all_streets() -> void:
	router.reopen_all()
	if not active_destination.is_empty():
		_request_current_route(true)


func _current_mode() -> String:
	if driver != null and bool(driver.get("on_foot")):
		return "foot"
	return "car"


func _current_player_xz() -> Vector2:
	if driver == null:
		return _last_player_xz
	var pos: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	return Vector2(pos.x, pos.z)


func _current_heading_xz() -> Vector2:
	if driver == null:
		return Vector2(0, -1)
	var fwd: Vector3 = driver.heading()
	return Vector2(fwd.x, fwd.z)


func _request_current_route(is_reroute: bool) -> void:
	if not navigation_available or active_destination.is_empty() or not router.loaded:
		return
	var xz_arr: Array = active_destination.get("xz", [0.0, 0.0])
	var to_xz := Vector2(float(xz_arr[0]), float(xz_arr[1]))
	var from_xz := _current_player_xz()
	_last_mode = _current_mode()
	if is_reroute:
		reroute_count += 1
		_reroute_cooldown = REROUTE_COOLDOWN_S
	_pending_req_id = router.request_route(from_xz, to_xz, {
		"mode": _last_mode,
		"avoid_freeways": avoid_freeways,
		"destination_name": str(active_destination.get("name", "Destination")),
	})
	if status_label != null and is_reroute:
		status_label.text = "Recalculating route…"
		status_label.visible = true


func step(delta: float) -> void:
	var player_xz := _current_player_xz()
	_last_player_xz = player_xz
	var mode := _current_mode()
	_reroute_cooldown = maxf(0.0, _reroute_cooldown - delta)

	var async_res := router.poll_async_route()
	if not async_res.is_empty() and int(async_res.get("request_id", -1)) == _pending_req_id:
		_pending_req_id = -1
		if bool(async_res.get("ok", false)):
			active_route = async_res
			last_error = ""
			last_progress = router.evaluate_progress(active_route, player_xz)
		else:
			active_route = async_res
			last_error = str(async_res.get("message", "Destination unreachable."))
			last_progress.clear()
		_refresh_hud()

	if not active_destination.is_empty() and mode != _last_mode and _reroute_cooldown <= 0.0:
		_request_current_route(true)

	_progress_timer -= delta
	if _progress_timer <= 0.0:
		_progress_timer = PROGRESS_INTERVAL_S
		if bool(active_route.get("ok", false)):
			last_progress = router.evaluate_progress(active_route, player_xz)
			if bool(last_progress.get("arrived", false)):
				var dest_name := str(active_destination.get("name", "Destination"))
				if driver != null and driver.has_method("show_save_message"):
					driver.show_save_message("Arrived at " + dest_name)
				clear_route()
				return
			elif (bool(last_progress.get("off_route", false)) or bool(last_progress.get("ahead_closed", false))) and _reroute_cooldown <= 0.0:
				_request_current_route(true)
			_refresh_hud()
		elif minimap != null and hud_plate != null and hud_plate.visible:
			minimap.player_xz = player_xz
			minimap.heading_xz = _current_heading_xz()
			minimap.queue_redraw()


func _refresh_hud() -> void:
	if hud_plate == null:
		return
	var has_dest := not active_destination.is_empty()
	hud_plate.visible = minimap_visible and has_dest
	if not hud_plate.visible:
		return
	if not last_error.is_empty():
		hud_plate.add_theme_stylebox_override("panel",
			HUD_STYLE.accent_box(HUD_STYLE.PANEL, HUD_STYLE.AMBER, 3, 0, 0, 0, 10, 10, 8, 8))
		turn_label.text = str(active_destination.get("name", "Destination"))
		distance_label.text = last_error
		status_label.visible = false
	elif bool(active_route.get("ok", false)) and not last_progress.is_empty():
		var nt: Dictionary = last_progress.get("next_turn", {})
		var turn_dist := float(nt.get("distance_m", 0.0))
		var rem_dist := float(last_progress.get("remaining_m", 0.0))
		var accent := HUD_STYLE.AMBER if turn_dist < 60.0 else HUD_STYLE.TEAL_LIGHT
		hud_plate.add_theme_stylebox_override("panel",
			HUD_STYLE.accent_box(HUD_STYLE.PANEL, accent, 3, 0, 0, 0, 10, 10, 8, 8))
		turn_label.text = "%s · %s" % [GPS_ROUTER.format_distance(turn_dist), str(nt.get("instruction", ""))]
		distance_label.text = "%s left · %s" % [GPS_ROUTER.format_distance(rem_dist), str(active_destination.get("name", ""))]
		if _pending_req_id != -1:
			status_label.text = "Recalculating…"
			status_label.visible = true
		else:
			status_label.visible = false
	else:
		turn_label.text = str(active_destination.get("name", "GPS"))
		distance_label.text = "Calculating route…"
		status_label.visible = false

	if minimap != null:
		minimap.player_xz = _current_player_xz()
		minimap.heading_xz = _current_heading_xz()
		minimap.queue_redraw()
