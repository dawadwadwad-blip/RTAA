extends Node3D

## The Pilot — unified integration demo.
##
## One playable sandbox that puts the already-verified systems together:
##   * the Autumn campaign (`autumn/rva_autumn_campaign.gd`) with its 35 authored
##     interactions, prerequisites, choices, hearing and receipts,
##   * the synthetic traffic graph and simulation with art-library cars and
##     animated pedestrians,
##   * the procedural art library for Ren, Gladys, props and street furniture,
##   * the signature set pieces behind a clearly labelled developer preview.
##
## It is a **synthetic integration test neighborhood**, not Richmond. It never
## loads the production scene, never writes the Pilot's version-4 profile and
## keeps its own save file. Where a system's production interface already
## exists, the demo calls it rather than reimplementing it.
##
## Controls: WASD move/drive · E board/leave Gladys · Q interact · 1-4 respond
## F file receipt · N next mission · J journal · M compromise map · C calendar
## F5 save · R recover Gladys · Esc pause · F10 menu · Shift sprint.

const Campaign := preload("res://autumn/rva_autumn_campaign.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")
const PublicComment := preload("res://autumn/public_comment.gd")
const ScreenPrint := preload("res://autumn/presentation.gd")
const Factory := preload("res://art/rva_asset_factory.gd")
const Layout := preload("res://integration/demo_layout.gd")
const World := preload("res://integration/demo_world.gd")
const Walker := preload("res://integration/demo_walker.gd")
const Vehicle := preload("res://integration/demo_vehicle.gd")
const Simulation := preload("res://traffic/rva_traffic_sim.gd")
const Ledger := preload("res://setpieces/rva_setpiece_ledger.gd")

const DEFINITION := "res://autumn/autumn_campaign.json"
const SAVE_PATH := "user://pilot_integration.cfg"
const WORLD_SAVE := "user://pilot_integration_world.cfg"
const REPORT_ENV := "RVA_INTEGRATION_REPORT"

const WALK_RANGE := 3.6
const BOARD_RANGE := 4.0
const FIXED_DT := 1.0 / 30.0
const MAX_SUBSTEPS := 4

const SET_PIECES := {
	"retreat": "res://setpieces/retreat/retreat.tscn",
	"birdie": "res://setpieces/birdie/birdie.tscn",
	"craving": "res://setpieces/craving/craving.tscn",
}
const SET_PIECE_LABELS := {"retreat": "The Donor Retreat", "birdie": "Miss Birdie's House",
	"craving": "The Craving"}
const HEARING_CHALLENGES := {"a4_hearing_1": "pc_ordinance", "a4_hearing_2": "pc_curfew",
	"a4_hearing_3": "pc_record"}

var definition: Dictionary = {}
var campaign
var world
var walker
var gladys
var sim
var ledger
var camera: Camera3D

var started := false
var paused := false
var in_vehicle := false
var hour := 9.0
var seed_value := 11
var camera_yaw := 0.0
var traffic_accum := 0.0
var last_interaction := ""
var active_interaction := ""
var preview_id := ""
var preview_node: Node = null

var ui_root: Control
var mission_label: Label
var objectives_label: Label
var status: Label
var prompt: Label
var toast: Label
var dialogue: PanelContainer
var speaker_label: Label
var lines_label: Label
var choice_box: VBoxContainer
var choice_buttons: Array = []
var info_panel: PanelContainer
var info_text: Label
var menu_panel: PanelContainer
var preview_panel: PanelContainer
var pause_panel: PanelContainer
var hearing_panel: PanelContainer
var hearing_speaker: Label
var hearing_lines: Label
var hearing_box: VBoxContainer
var hearing
var hearing_interaction := ""
var preview_root: Node3D

var _built := false
var _camera_captured := false


func _ready() -> void:
	call_deferred("_boot")


func boot() -> void:
	_boot()


func _boot() -> void:
	if _built:
		return
	_built = true
	_ensure_actions()
	definition = Catalog.load_json(DEFINITION)
	campaign = Campaign.new(definition)
	ledger = Ledger.new()
	_build_simulation()
	_build_world()
	_build_actors()
	_build_ui()
	_show_menu()


func _ensure_actions() -> void:
	var keys := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A,
		"move_right": KEY_D, "interact": KEY_Q, "board": KEY_E, "journal": KEY_J,
		"map": KEY_M, "calendar": KEY_C, "save": KEY_F5, "file_receipt": KEY_F,
		"next_mission": KEY_N, "recover": KEY_R, "menu": KEY_F10, "sprint": KEY_SHIFT,
		"camera_left": KEY_LEFT, "camera_right": KEY_RIGHT}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = keys[action]
		InputMap.action_add_event(action, event)


# --- Construction -----------------------------------------------------------

func _build_simulation() -> void:
	sim = Simulation.new()
	var graph = Layout.load_graph()
	if graph == null:
		push_error("Integration demo: the synthetic city graph did not load.")
		return
	var options := {"max_vehicles": 26, "max_pedestrians": 36,
		"detail_radius": 90.0, "far_radius": 170.0, "cull_radius": 240.0}
	if not sim.configure(graph, options):
		push_error("Integration demo: " + sim.error)
		return
	sim.reset(seed_value)
	sim.populate(hour)


func _build_world() -> void:
	world = World.new()
	world.name = "IntegrationWorld"
	add_child(world)
	if not world.build(sim):
		push_error("Integration demo: the neighborhood did not build.")
	world.add_sites(definition.get("interactions", []))
	world.set_visible_sites([])
	world.sync_traffic()


func _build_actors() -> void:
	walker = Walker.new()
	walker.name = "Ren"
	add_child(walker)
	walker.build()
	walker.global_position = Layout.START
	camera_yaw = Layout.START_HEADING

	gladys = Vehicle.new()
	add_child(gladys)
	gladys.heading = Layout.GLADYS_HEADING
	gladys.build()
	gladys.global_position = Layout.GLADYS_START
	gladys.rotation.y = gladys.heading

	camera = Camera3D.new()
	camera.name = "DemoCamera"
	camera.fov = 62.0
	camera.far = 600.0
	add_child(camera)
	camera.current = true
	_update_camera(0.0)

	preview_root = Node3D.new()
	preview_root.name = "SetPiecePreview"
	preview_root.visible = false
	add_child(preview_root)


# --- Camera -----------------------------------------------------------------

func _update_camera(delta: float) -> void:
	if not started or paused or preview_id != "":
		return
	var target: Vector3 = gladys.global_position + Vector3(0.0, 2.0, 0.0) if in_vehicle \
		else walker.global_position + Vector3(0.0, 1.4, 0.0)
	var distance: float = 11.0 if in_vehicle else 8.0
	var height: float = 5.6 if in_vehicle else 4.4
	var back := Vector3(sin(camera_yaw), 0.0, cos(camera_yaw))
	var eye := target + back * distance + Vector3(0.0, height, 0.0)
	camera.global_position = eye
	camera.look_at(target, Vector3.UP)


## Points the follow camera at a world position; used by dialogue-free travel
## and by the integration suite before pressing real movement actions.
func aim_camera_at(point: Vector3) -> void:
	var source: Vector3 = gladys.global_position if in_vehicle else walker.global_position
	var direction: Vector3 = point - source
	if direction.length_squared() < 0.0001:
		return
	camera_yaw = atan2(-direction.x, -direction.z)
	if not in_vehicle:
		walker.camera_yaw = camera_yaw


# --- Session ----------------------------------------------------------------

func _show_menu() -> void:
	menu_panel.show()
	pause_panel.hide()
	started = false
	_set_mouse_captured(false)


func new_game() -> void:
	campaign = Campaign.new(definition)
	started = true
	paused = false
	in_vehicle = false
	_clear_session_files()
	sim.reset(seed_value)
	hour = 9.0
	sim.populate(hour)
	walker.restore({"position": [Layout.START.x, Layout.START.z]})
	walker.travelled = 0.0
	walker.set_active(true)
	camera_yaw = Layout.START_HEADING
	walker.camera_yaw = camera_yaw
	gladys.leave()
	gladys.restore({"position": [Layout.GLADYS_START.x, Layout.GLADYS_START.z],
		"heading": Layout.GLADYS_HEADING})
	release_all_edges()
	menu_panel.hide()
	pause_panel.hide()
	campaign.start("A1")
	_apply_world_state()
	_refresh()
	save_session()
	_set_mouse_captured(true)


func continue_game() -> bool:
	if not bool(campaign.load_file(SAVE_PATH)):
		toast.text = campaign.error if campaign.error != "" else "No saved session."
		return false
	started = true
	paused = false
	menu_panel.hide()
	pause_panel.hide()
	_load_world_state()
	if campaign.active_mission().is_empty() and not campaign.available().is_empty():
		campaign.start(campaign.available()[0])
	_apply_world_state()
	_refresh()
	_set_mouse_captured(true)
	return true


func pause_game() -> void:
	if not started:
		return
	paused = true
	pause_panel.show()
	_set_mouse_captured(false)


func resume_game() -> void:
	paused = false
	pause_panel.hide()
	menu_panel.hide()
	_set_mouse_captured(true)


func _set_mouse_captured(value: bool) -> void:
	# Headless suites never capture; a real run does so mouse-look works.
	if DisplayServer.get_name() == "headless":
		return
	_camera_captured = value
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if value else Input.MOUSE_MODE_VISIBLE)


func _clear_session_files() -> void:
	for path in [SAVE_PATH, WORLD_SAVE]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- Tick -------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not started or paused or preview_id != "":
		return
	if in_vehicle:
		var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		var steer := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
		gladys.drive(throttle, steer, delta)
		_keep_vehicle_out_of_traffic()
		_track_gladys_site()
		if Input.is_action_just_pressed("recover"):
			recover_vehicle()
	else:
		walker.camera_yaw = camera_yaw
		walker.physics_tick(delta)
		_keep_walker_clear_of_traffic()
	_camera_yaw_input(delta)
	_update_camera(delta)
	traffic_tick(delta)


func _camera_yaw_input(delta: float) -> void:
	var turn := Input.get_action_strength("camera_right") - Input.get_action_strength("camera_left")
	if absf(turn) > 0.01:
		camera_yaw += turn * 1.8 * delta


func traffic_tick(delta: float) -> void:
	if sim == null:
		return
	traffic_accum += minf(delta, 0.2)
	var steps := 0
	while traffic_accum >= FIXED_DT and steps < MAX_SUBSTEPS:
		traffic_accum -= FIXED_DT
		steps += 1
		var focus: Vector3 = gladys.global_position if in_vehicle else walker.global_position
		sim.step(FIXED_DT, Vector2(focus.x, focus.z), hour)
		world.sync_traffic()
	if steps == MAX_SUBSTEPS:
		traffic_accum = 0.0


## Advances exactly `count` deterministic traffic ticks (tests and stability runs).
func advance_traffic(count: int) -> void:
	for index in count:
		var focus: Vector3 = gladys.global_position if in_vehicle else walker.global_position
		sim.step(FIXED_DT, Vector2(focus.x, focus.z), hour)
	world.sync_traffic()


## Cheap player-versus-traffic avoidance: cars are presentation-only agents, so
## the player is nudged out of an overlapping car instead of a rigid-body solve.
func _keep_walker_clear_of_traffic() -> void:
	if sim == null or world == null:
		return
	for vehicle in sim.vehicles:
		var point: Vector2 = vehicle.position(world.graph)
		var car := Vector3(point.x, 0.0, point.y)
		var offset: Vector3 = walker.global_position - car
		offset.y = 0.0
		if offset.length() > 2.2 or offset.length_squared() < 0.0001:
			continue
		walker.global_position = car + offset.normalized() * 2.2
		return


func _keep_vehicle_out_of_traffic() -> void:
	if sim == null or world == null:
		return
	for vehicle in sim.vehicles:
		var point: Vector2 = vehicle.position(world.graph)
		var car := Vector3(point.x, 0.0, point.y)
		var offset: Vector3 = gladys.global_position - car
		offset.y = 0.0
		if offset.length() > 3.2 or offset.length_squared() < 0.0001:
			continue
		gladys.global_position = car + offset.normalized() * 3.2
		gladys.speed *= 0.35
		return


# --- Vehicles and walking ---------------------------------------------------

## The truck's own interaction site follows it, so the battery check happens at
## the truck wherever the player parked it.
func _track_gladys_site() -> void:
	if world == null:
		return
	world.track_gladys(gladys.global_position)


func near_gladys() -> bool:
	return walker.global_position.distance_to(gladys.global_position) <= BOARD_RANGE


## Boards Gladys. Returns false (with a toast) when Ren is not near the truck.
func board_vehicle() -> bool:
	if in_vehicle:
		return true
	if not near_gladys():
		toast.text = "Gladys is not within reach."
		return false
	in_vehicle = true
	gladys.board()
	walker.set_active(false)
	toast.text = "Gladys started. E to step out."
	return true


func leave_vehicle() -> bool:
	if not in_vehicle:
		return false
	in_vehicle = false
	gladys.leave()
	# Step out on the truck's left side, clear of its collider.
	var side := Vector3(cos(gladys.heading), 0.0, -sin(gladys.heading))
	walker.global_position = gladys.global_position + side * 2.0
	walker.snap_to_ground()
	walker.set_active(true)
	toast.text = "Out of Gladys."
	return true


func toggle_vehicle() -> bool:
	return leave_vehicle() if in_vehicle else board_vehicle()


## Recovery puts Gladys back on the nearest road arc, stopped and pointing along
## that road. Cheap and predictable; no tow-truck simulation is claimed.
func recover_vehicle() -> bool:
	if world == null or world.graph == null:
		return false
	var best_node := ""
	var best_distance := INF
	for node_id in world.graph.node_ids():
		var point: Vector2 = world.graph.nodes[node_id].position
		var distance := Vector2(gladys.global_position.x, gladys.global_position.z).distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best_node = node_id
	var arcs: Array = world.graph.district_arcs("church_hill")
	var heading: float = gladys.heading
	if not arcs.is_empty():
		heading = float(world.graph.arc(String(arcs[0])).get("heading", heading))
	var point: Vector2 = world.graph.nodes[best_node].position
	gladys.recover_to(Vector3(point.x, 0.0, point.y), heading)
	toast.text = "Gladys recovered to " + best_node + "."
	return true


# --- Campaign interactions --------------------------------------------------

## Interaction ids for the active mission. Sites are per interaction, so two
## interactions at the same node (battery and jump-start) stay distinct.
func mission_interactions() -> Array:
	var mission_id: String = campaign.active_mission()
	if mission_id.is_empty():
		return []
	var ids: Array = []
	for interaction in definition.get("interactions", []):
		if String(interaction.get("mission", "")) == mission_id:
			ids.append(String(interaction.get("id", "")))
	return ids


## Interactions still worth walking to: recorded ones drop their marker, so a
## finished battery check cannot sit in front of the jump-start prompt.
func pending_interactions() -> Array:
	var mission_id: String = campaign.active_mission()
	if mission_id.is_empty():
		return []
	var pending: Array = []
	var state: Dictionary = campaign.mission_state(mission_id)
	for objective in campaign.mission_definition(mission_id).get("objectives", []):
		var interaction_id := String(objective.get("interaction", ""))
		if interaction_id.is_empty():
			continue
		if state.objectives.has(String(objective.get("id", ""))):
			continue
		pending.append(interaction_id)
	return pending


func _refresh_sites() -> void:
	if world == null:
		return
	world.set_visible_sites(pending_interactions())


func nearest_interaction() -> String:
	if in_vehicle or world == null:
		return ""
	# Nearest alone is ambiguous where two objectives share a courtyard (the porch
	# sits beside the truck), so the earliest pending objective in range wins. The
	# campaign's own requirement chain still refuses anything out of order.
	var best := ""
	for interaction_id in pending_interactions():
		var marker: Node3D = world.site_marker(String(interaction_id))
		if marker == null or not marker.visible:
			continue
		var distance: float = walker.global_position.distance_to(marker.global_position)
		if distance > WALK_RANGE:
			continue
		if best.is_empty():
			best = String(interaction_id)
	return best


func interaction_site(interaction_id: String) -> Vector3:
	var interaction: Dictionary = campaign.interaction_definition(interaction_id)
	if interaction.is_empty():
		return Vector3.ZERO
	var marker: Node3D = world.site_marker(interaction_id) if world != null else null
	if marker != null:
		return marker.global_position
	return Layout.site(String(interaction.get("node", "")))


func interact_nearest() -> Dictionary:
	var nearest := nearest_interaction()
	if nearest.is_empty():
		return {"ok": false, "message": "Nothing within reach."}
	return interact(nearest)


func interact(interaction_id: String) -> Dictionary:
	if in_vehicle:
		return {"ok": false, "message": "Step out of Gladys first."}
	if campaign.active_mission() == "A4" and HEARING_CHALLENGES.has(interaction_id):
		return open_hearing(interaction_id)
	var result: Dictionary = campaign.interact(interaction_id)
	last_interaction = interaction_id
	if not bool(result.get("ok")):
		toast.text = String(result.get("message", ""))
		_apply_world_state()
		_refresh()
		return result
	var choices: Array = result.get("choices", [])
	if not choices.is_empty():
		_open_dialogue(result)
	else:
		toast.text = String(result.get("message", ""))
		active_interaction = ""
		dialogue.hide()
		save_session()
	_apply_world_state()
	_refresh()
	return result


func _open_dialogue(result: Dictionary) -> void:
	active_interaction = last_interaction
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


func choose(index: int) -> Dictionary:
	if active_interaction.is_empty() or index < 0 or index >= choice_buttons.size():
		return {"ok": false, "message": "No response selected."}
	var button: Button = choice_buttons[index]
	if button.disabled:
		return {"ok": false, "message": button.tooltip_text}
	var result: Dictionary = campaign.interact(active_interaction,
		String(button.get_meta("choice_id", "")))
	toast.text = String(result.get("message", ""))
	dialogue.hide()
	active_interaction = ""
	if bool(result.get("ok")):
		save_session()
	_apply_world_state()
	_refresh()
	return result


func file_receipt() -> Dictionary:
	var mission_id: String = campaign.active_mission()
	if mission_id.is_empty():
		return {"ok": false, "message": "No active mission."}
	var result: Dictionary = campaign.finish(mission_id)
	toast.text = String(result.get("message", ""))
	if bool(result.get("ok")):
		save_session()
		_refresh()
		if not campaign.available().is_empty():
			start_next()
	_apply_world_state()
	return result


func start_next() -> Dictionary:
	var next: Array = campaign.available()
	if next.is_empty():
		return {"ok": false, "message": "No mission is available."}
	var result: Dictionary = campaign.start(String(next[0]))
	toast.text = String(result.get("message", ""))
	_apply_world_state()
	_refresh()
	save_session()
	return result


# --- Public comment hearing -------------------------------------------------

func open_hearing(interaction_id: String) -> Dictionary:
	var gate: Dictionary = campaign.interact(interaction_id)
	if not bool(gate.get("ok")):
		toast.text = String(gate.get("message", ""))
		return {"ok": false, "message": toast.text}
	if not String(campaign.chosen(interaction_id)).is_empty():
		toast.text = "The record already holds that response."
		return {"ok": false, "message": toast.text}
	hearing_interaction = interaction_id
	hearing = PublicComment.new(definition.get("public_comment", {}))
	var seed_value_round := int(campaign.data.month) * 97 + int(campaign.data.journal.size())
	var point: bool = campaign.data.flags.get("point_available", false) == true
	if not bool(hearing.start_round(HEARING_CHALLENGES[interaction_id], seed_value_round, point)):
		toast.text = hearing.error
		return {"ok": false, "message": hearing.error}
	_render_hearing()
	hearing_panel.show()
	return {"ok": true, "message": "Public comment opened."}


func _render_hearing() -> void:
	var round: Dictionary = hearing.current()
	hearing_speaker.text = "PUBLIC COMMENT · %d of %d" % [int(round.get("index", 0)) + 1,
		int(hearing.summary().rounds)]
	hearing_lines.text = "%s\n\nEVIDENCE · %s\nTESTIMONY · %s" % [round.get("prompt", ""),
		round.get("evidence", ""), round.get("testimony", "")]
	for child in hearing_box.get_children():
		child.queue_free()
	for response in round.get("responses", []):
		var button := Button.new()
		button.text = String(response.get("label", ""))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(answer_hearing.bind(String(response.get("id", "")),
			String(response.get("campaign_choice", ""))))
		hearing_box.add_child(button)
	if bool(round.get("can_point", false)) and hearing_interaction == "a4_hearing_3":
		var point := Button.new()
		point.text = String(round.get("point_of_order", {}).get("label", "Point of Order"))
		point.add_theme_color_override("font_color", ScreenPrint.ORANGE)
		point.pressed.connect(point_of_order)
		hearing_box.add_child(point)


func answer_hearing(response_id: String, campaign_choice: String) -> Dictionary:
	var result: Dictionary = hearing.respond(response_id)
	if not bool(result.get("ok")):
		toast.text = String(result.get("error", ""))
		return result
	var applied: Dictionary = campaign.interact(hearing_interaction, campaign_choice)
	hearing_panel.hide()
	toast.text = String(applied.get("message", ""))
	if bool(applied.get("ok")):
		save_session()
	_apply_world_state()
	_refresh()
	return applied


func point_of_order() -> Dictionary:
	if not bool(hearing.point_of_order().get("ok")):
		toast.text = "No Point of Order is available."
		return {"ok": false}
	var applied: Dictionary = campaign.interact(hearing_interaction, "point")
	hearing_panel.hide()
	toast.text = String(applied.get("message", ""))
	if bool(applied.get("ok")):
		save_session()
	_apply_world_state()
	_refresh()
	return applied


# --- Visible civic consequences --------------------------------------------

## Everything the city visibly does is derived from campaign state here. No
## consequence lives only in dialogue.
func _apply_world_state() -> void:
	if world == null:
		return
	var flags: Dictionary = campaign.data.flags
	var denied: bool = bool(flags.get("permit_denied", false))
	_set_closed_edge("h12", denied)
	var mission_id: String = campaign.active_mission()
	var festival: bool = mission_id == "A5" or bool(flags.get("autumn_complete", false)) \
		or bool(flags.get("showpiece", false))
	world.set_festival_active(festival)
	var supplies: bool = campaign.mission_state("A5").objectives.has("a5_supplies")
	world.set_vending_available(bool(supplies) or bool(flags.get("autumn_complete", false)))
	hour = 17.5 if festival else 9.0
	world.set_notices(_notice_text(denied, mission_id, bool(flags.get("tate_funding", false))))
	_track_gladys_site()
	_refresh_sites()


func _notice_text(denied: bool, mission_id: String, funded: bool) -> String:
	if denied:
		return "CARYTOWN · PERMIT DENIED · STREET CLOSED"
	if mission_id == "A4":
		return "CARYTOWN · BLOCK PARTY UNDER REVIEW"
	if mission_id == "A5":
		return "FESTIVAL GROUNDS · PERMIT GRANTED"
	if funded:
		return "CITY NOTICE · ARTS FUNDING SECURED"
	return "CITY NOTICE · SEPTEMBER"


func _set_closed_edge(edge_id: String, closed: bool) -> void:
	if world.street_closed(edge_id) == closed:
		return
	if world.set_street_closed(edge_id, closed):
		toast.text = ("Street closed at Carytown." if closed else "Carytown street reopened.")


func release_all_edges() -> void:
	if world == null:
		return
	for edge_id in world.graph.edge_ids():
		if world.graph.is_edge_closed(edge_id):
			world.set_street_closed(edge_id, false)


func closed_streets() -> Array:
	var closed: Array = []
	if world == null:
		return closed
	for edge_id in world.graph.edge_ids():
		if world.graph.is_edge_closed(edge_id):
			closed.append(edge_id)
	return closed


# --- Set-piece developer preview -------------------------------------------

## Clearly labelled preview entry point. It does not grant campaign progress:
## receipts stay in the campaign, and a set piece that already has a ledger entry
## is refused so a preview can never duplicate an outcome.
func preview_set_piece(set_piece_id: String) -> bool:
	if not SET_PIECES.has(set_piece_id):
		toast.text = "Unknown set piece."
		return false
	if ledger.has_played(set_piece_id):
		toast.text = "That set piece already has a recorded outcome."
		return false
	var packed := load(String(SET_PIECES[set_piece_id])) as PackedScene
	if packed == null:
		toast.text = "Set piece scene is missing."
		return false
	preview_node = packed.instantiate()
	preview_root.add_child(preview_node)
	preview_root.visible = true
	preview_id = set_piece_id
	world.visible = false
	walker.visible = false
	gladys.visible = false
	camera.current = false
	ui_root.visible = false
	preview_panel.hide()
	_set_mouse_captured(false)
	return true


func leave_preview() -> bool:
	if preview_id == "":
		return false
	if preview_node != null:
		preview_node.queue_free()
		preview_node = null
	preview_root.visible = false
	preview_id = ""
	world.visible = true
	walker.visible = not in_vehicle
	gladys.visible = true
	camera.current = true
	ui_root.visible = true
	_set_mouse_captured(true)
	return true


func preview_active() -> String:
	return preview_id


## Records an outcome only when a set piece actually reports completion. The
## preview itself never calls this, so previewing cannot mint a receipt.
func record_set_piece_outcome(set_piece_id: String, receipt: Dictionary) -> bool:
	if not SET_PIECES.has(set_piece_id):
		return false
	return ledger.record(receipt)


# --- Save adapter -----------------------------------------------------------

## Campaign state goes through the campaign's own versioned save. Demo-only
## state (player, truck, closure, hour) goes to a separate file, so the
## production pilot save and the Autumn trial save are untouched.
func save_session() -> bool:
	var ok: bool = campaign.save(SAVE_PATH)
	var config := ConfigFile.new()
	config.set_value("world", "player", walker.state())
	config.set_value("world", "vehicle", gladys.state())
	config.set_value("world", "aboard", in_vehicle)
	config.set_value("world", "hour", hour)
	config.set_value("world", "seed", seed_value)
	config.set_value("world", "closed_edges", closed_streets())
	config.set_value("world", "started", started)
	var world_ok: bool = config.save(WORLD_SAVE) == OK
	if not ok:
		toast.text = campaign.error
	return ok and world_ok


func _load_world_state() -> void:
	var config := ConfigFile.new()
	if config.load(WORLD_SAVE) != OK:
		return
	var player_state: Dictionary = config.get_value("world", "player", {})
	if not player_state.is_empty():
		walker.restore(player_state)
		_restore_camera(player_state)
	var vehicle_state: Dictionary = config.get_value("world", "vehicle", {})
	if not vehicle_state.is_empty():
		gladys.restore(vehicle_state)
	in_vehicle = bool(config.get_value("world", "aboard", false))
	hour = float(config.get_value("world", "hour", 9.0))
	seed_value = int(config.get_value("world", "seed", 11))
	for edge_id in config.get_value("world", "closed_edges", []):
		world.set_street_closed(String(edge_id), true)
	walker.set_active(not in_vehicle)


## Small helper so the player's saved camera yaw survives a relaunch.
func _restore_camera(player_state: Dictionary) -> void:
	camera_yaw = float(player_state.get("yaw", camera_yaw))
	walker.camera_yaw = camera_yaw


func session_state() -> Dictionary:
	return {"mission": campaign.active_mission(), "objectives": campaign.progress(),
		"player": walker.state(), "vehicle": gladys.state(), "aboard": in_vehicle,
		"closed": closed_streets(), "trust": campaign.trust("Church Hill"),
		"scandal": int(campaign.data.scandal), "hour": hour}


# --- UI ---------------------------------------------------------------------

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "UI"
	add_child(canvas)
	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui_root)

	mission_label = ScreenPrint.ink(Label.new(), 24)
	mission_label.position = Vector2(24.0, 18.0)
	ui_root.add_child(mission_label)
	objectives_label = ScreenPrint.ink(Label.new(), 15)
	objectives_label.position = Vector2(24.0, 54.0)
	ui_root.add_child(objectives_label)
	status = ScreenPrint.ink(Label.new(), 14)
	status.position = Vector2(24.0, 588.0)
	ui_root.add_child(status)
	prompt = ScreenPrint.ink(Label.new(), 18)
	prompt.position = Vector2(24.0, 548.0)
	ui_root.add_child(prompt)
	toast = ScreenPrint.ink(Label.new(), 15)
	toast.position = Vector2(24.0, 620.0)
	toast.add_theme_color_override("font_color", ScreenPrint.ORANGE)
	ui_root.add_child(toast)

	dialogue = _panel(Vector2(220.0, 150.0), Vector2(840.0, 420.0))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	dialogue.add_child(rows)
	speaker_label = ScreenPrint.ink(Label.new(), 22)
	rows.add_child(speaker_label)
	lines_label = ScreenPrint.ink(Label.new(), 17)
	lines_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines_label.custom_minimum_size = Vector2(780.0, 120.0)
	rows.add_child(lines_label)
	choice_box = VBoxContainer.new()
	choice_box.add_theme_constant_override("separation", 6)
	rows.add_child(choice_box)
	dialogue.hide()

	hearing_panel = _panel(Vector2(220.0, 140.0), Vector2(840.0, 440.0))
	var hearing_rows := VBoxContainer.new()
	hearing_rows.add_theme_constant_override("separation", 8)
	hearing_panel.add_child(hearing_rows)
	var stamp := ScreenPrint.ink(Label.new(), 14)
	stamp.text = "CARYTOWN · PUBLIC COMMENT · INTEGRATION DEMO"
	stamp.add_theme_color_override("font_color", ScreenPrint.ORANGE)
	hearing_rows.add_child(stamp)
	hearing_speaker = ScreenPrint.ink(Label.new(), 20)
	hearing_rows.add_child(hearing_speaker)
	hearing_lines = ScreenPrint.ink(Label.new(), 15)
	hearing_lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hearing_lines.custom_minimum_size = Vector2(780.0, 190.0)
	hearing_rows.add_child(hearing_lines)
	hearing_box = VBoxContainer.new()
	hearing_box.add_theme_constant_override("separation", 4)
	hearing_rows.add_child(hearing_box)
	hearing_panel.hide()

	info_panel = _panel(Vector2(260.0, 90.0), Vector2(760.0, 540.0))
	info_text = ScreenPrint.ink(Label.new(), 16)
	info_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_text.custom_minimum_size = Vector2(700.0, 480.0)
	info_panel.add_child(info_text)
	info_panel.hide()

	menu_panel = _panel(Vector2(300.0, 130.0), Vector2(680.0, 460.0))
	var menu_rows := VBoxContainer.new()
	menu_rows.add_theme_constant_override("separation", 10)
	menu_panel.add_child(menu_rows)
	var title := ScreenPrint.ink(Label.new(), 26)
	title.text = "THE PILOT · Integration demo"
	menu_rows.add_child(title)
	var subtitle := ScreenPrint.ink(Label.new(), 14)
	subtitle.text = "Synthetic integration neighborhood. Not Richmond geography."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_rows.add_child(subtitle)
	var new_button := Button.new()
	new_button.text = "New Game · Day One"
	new_button.pressed.connect(new_game)
	menu_rows.add_child(new_button)
	var continue_button := Button.new()
	continue_button.text = "Continue"
	continue_button.pressed.connect(continue_game)
	menu_rows.add_child(continue_button)
	var preview_button := Button.new()
	preview_button.text = "Developer preview: set pieces"
	preview_button.pressed.connect(_show_preview_menu)
	menu_rows.add_child(preview_button)
	var controls := ScreenPrint.ink(Label.new(), 14)
	controls.text = "WASD move/drive · E board/leave · Q interact · 1-4 respond\nF receipt · N next · J journal · M map · C calendar · F5 save\nR recover Gladys · Esc pause · Shift sprint"
	menu_rows.add_child(controls)

	preview_panel = _panel(Vector2(300.0, 170.0), Vector2(680.0, 380.0))
	var preview_rows := VBoxContainer.new()
	preview_rows.add_theme_constant_override("separation", 10)
	preview_panel.add_child(preview_rows)
	var preview_title := ScreenPrint.ink(Label.new(), 22)
	preview_title.text = "DEVELOPER PREVIEW · SET PIECES"
	preview_rows.add_child(preview_title)
	for set_piece_id in SET_PIECES:
		var button := Button.new()
		button.text = String(SET_PIECE_LABELS[set_piece_id])
		button.pressed.connect(preview_set_piece.bind(String(set_piece_id)))
		preview_rows.add_child(button)
	var back := Button.new()
	back.text = "Close"
	back.pressed.connect(func() -> void: preview_panel.hide())
	preview_rows.add_child(back)
	var note := ScreenPrint.ink(Label.new(), 13)
	note.text = "Previews do not grant campaign progress or duplicate a recorded outcome."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_rows.add_child(note)
	preview_panel.hide()

	pause_panel = _panel(Vector2(320.0, 180.0), Vector2(640.0, 340.0))
	var pause_rows := VBoxContainer.new()
	pause_rows.add_theme_constant_override("separation", 10)
	pause_panel.add_child(pause_rows)
	var pause_title := ScreenPrint.ink(Label.new(), 22)
	pause_title.text = "Paused"
	pause_rows.add_child(pause_title)
	for row in [{"text": "Resume", "call": resume_game}, {"text": "Save", "call": save_session},
			{"text": "Developer preview", "call": _show_preview_menu},
			{"text": "Back to menu", "call": _show_menu}]:
		var button := Button.new()
		button.text = String(row["text"])
		button.pressed.connect(row["call"])
		pause_rows.add_child(button)
	pause_panel.hide()


func _panel(at: Vector2, size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = at
	panel.size = size
	panel.add_theme_stylebox_override("panel", ScreenPrint.paper_style())
	ui_root.add_child(panel)
	return panel


func _show_preview_menu() -> void:
	preview_panel.show()


func _refresh() -> void:
	if campaign == null:
		return
	_refresh_sites()
	var mission_id: String = campaign.active_mission()
	if mission_id.is_empty():
		mission_label.text = "Autumn closed" if campaign.available().is_empty() else "Between missions"
		objectives_label.text = ""
		status.text = ""
		return
	var mission: Dictionary = campaign.mission_definition(mission_id)
	mission_label.text = "%s · %s" % [String(mission.get("title", mission_id)),
		Layout.area_for_mission(mission_id)]
	var lines: Array = []
	for objective in mission.get("objectives", []):
		if bool(objective.get("optional", false)):
			continue
		var done: bool = campaign.mission_state(mission_id).objectives.has(
			String(objective.get("id", "")))
		lines.append(("[x] " if done else "[ ] ") + String(objective.get("label", "")))
	objectives_label.text = "\n".join(lines)
	var calendar: Dictionary = campaign.calendar()
	status.text = "%s · %s · Trust %d · Scandal %d · %d/%d · %s" % [
		String(calendar.month_name), String(calendar.season),
		campaign.trust(String(mission.get("district", "Church Hill"))),
		int(campaign.data.scandal), int(campaign.progress().get("done", 0)),
		int(campaign.progress().get("total", 0)),
		"driving Gladys" if in_vehicle else "on foot"]


func _process(_delta: float) -> void:
	if not started or paused or preview_id != "":
		return
	prompt.text = ""
	if in_vehicle:
		prompt.text = "E  Leave Gladys · R  recover" if gladys.speed < 0.4 else ""
		return
	var nearest := nearest_interaction()
	if not nearest.is_empty():
		var interaction: Dictionary = campaign.interaction_definition(nearest)
		prompt.text = "Q  " + String(interaction.get("speaker", nearest))
	elif near_gladys():
		prompt.text = "E  Drive Gladys"
	if campaign.active_mission().is_empty():
		if not campaign.available().is_empty():
			prompt.text = "N  Start " + String(campaign.mission_definition(
				campaign.available()[0]).get("title", ""))
	elif campaign.progress().get("done") == campaign.progress().get("total"):
		prompt.text = "F  File the mission receipt"


func _unhandled_input(event: InputEvent) -> void:
	if preview_id != "":
		if event is InputEventKey and event.pressed and not event.echo \
				and event.physical_keycode == KEY_ESCAPE:
			leave_preview()
		return
	if event is InputEventMouseMotion and _camera_captured and started and not paused:
		camera_yaw -= (event as InputEventMouseMotion).relative.x * 0.0035
		if not in_vehicle:
			walker.camera_yaw = camera_yaw
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).physical_keycode
	if pause_panel.visible:
		if key == KEY_ESCAPE:
			resume_game()
		return
	if menu_panel.visible:
		return
	if key == KEY_ESCAPE:
		if dialogue.visible or info_panel.visible or hearing_panel.visible:
			dialogue.hide()
			info_panel.hide()
			hearing_panel.hide()
		else:
			pause_game()
		return
	match key:
		KEY_Q:
			interact_nearest()
		KEY_E:
			toggle_vehicle()
		KEY_1, KEY_2, KEY_3, KEY_4:
			choose(key - KEY_1)
		KEY_F:
			file_receipt()
		KEY_N:
			start_next()
		KEY_J:
			_toggle_journal()
		KEY_M:
			_toggle_map()
		KEY_C:
			_toggle_calendar()
		KEY_F5:
			save_session()
		KEY_F10:
			_show_menu()


func _toggle_journal() -> void:
	info_panel.show()
	dialogue.hide()
	var lines: Array = ["Ren's program journal", ""]
	for entry in campaign.journal():
		lines.append("· " + String(entry.get("text", "")))
	if campaign.journal().is_empty():
		lines.append("Nothing recorded yet.")
	info_text.text = "\n".join(lines)


func _toggle_map() -> void:
	info_panel.show()
	dialogue.hide()
	var lines: Array = ["Compromise Map", ""]
	for district in ["Church Hill", "Shockoe Bottom", "The Fan", "Carytown"]:
		lines.append("%s · Trust %d" % [district, campaign.trust(district)])
	lines.append("")
	lines.append("Scandal %d · Waivers %d · %s" % [int(campaign.data.scandal),
		int(campaign.calendar().waivers), String(campaign.calendar().month_name)])
	lines.append("Permit · " + ("denied, street closed" if bool(campaign.data.flags.get(
		"permit_denied", false)) else "not denied"))
	lines.append("Funding · " + String(campaign.data.flags.get("tate_funding", "undecided")))
	info_text.text = "\n".join(lines)


func _toggle_calendar() -> void:
	info_panel.show()
	dialogue.hide()
	var calendar: Dictionary = campaign.calendar()
	info_text.text = "Civic calendar\n\n%s · %s\nWaivers %d · active until month %d\nLast milestone %s\n\nFolk Festival staged: %s" % [
		String(calendar.month_name), String(calendar.season), int(calendar.waivers),
		int(calendar.waiver_until), String(calendar.milestone),
		"yes" if bool(campaign.data.flags.get("showpiece", false)) else "no"]


# --- Reporting --------------------------------------------------------------

## Compact machine-readable session report for the integration gate.
func report() -> Dictionary:
	return {
		"schema": "rva-integration-demo/1",
		"label": "Synthetic integration test neighborhood - not Richmond geography",
		"mission": campaign.active_mission(),
		"missions_completed": _completed_missions(),
		"player": walker.state(),
		"vehicle": gladys.state(),
		"aboard": in_vehicle,
		"world": {"closed_edges": closed_streets(), "sites": mission_interactions().size(),
			"agents": world.agent_counts() if world != null else {}},
		"traffic": sim.summary() if sim != null else {},
		"trust": {"Church Hill": campaign.trust("Church Hill"),
			"Shockoe Bottom": campaign.trust("Shockoe Bottom"),
			"Carytown": campaign.trust("Carytown")},
		"scandal": int(campaign.data.scandal),
		"calendar": campaign.calendar(),
		"journal": campaign.journal().size(),
		"preview": preview_id,
		"set_pieces": ledger.summary(),
	}


func _completed_missions() -> Array:
	var ids: Array = []
	for mission in definition.get("missions", []):
		var mission_id := String(mission.get("id", ""))
		if bool(campaign.mission_state(mission_id).get("completed", false)):
			ids.append(mission_id)
	return ids


## Test-facing progress helper: writes the compact report where the gate looks.
func write_report(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(report(), "  "))
	file.close()
	return true
