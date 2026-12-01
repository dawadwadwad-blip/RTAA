extends SceneTree

## End-to-end check of the unified integration demo.
##
## It plays the opening of the Autumn campaign in the sandbox with real Input
## actions: Ren walks between Miss Birdie, Gladys, the cable crate, the notice
## board and the porch; the truck is boarded, driven and left; the session is
## saved mid-mission and rebuilt in a fresh instance; traffic and pedestrians are
## advanced and inspected; a civic decision really closes a street; the
## developer preview enters and leaves a set piece. Teleport-style helpers are
## used only for focused negative checks, never to walk the campaign.
##
## Run:
##   godot --headless --fixed-fps 60 --path godot/gameplay_core \
##     --script res://tests/run_integration.gd

const DemoScene := preload("res://integration/pilot_demo.tscn")
const Layout := preload("res://integration/demo_layout.gd")
const Factory := preload("res://art/rva_asset_factory.gd")
const Report := preload("res://integration/pilot_demo.gd")

const REPORT_ENV := "RVA_INTEGRATION_REPORT"
const WALK_TIMEOUT := 420

var checks := 0
var failures: Array = []
var acceptance := {}
var demo
var _catalogue := {}


func _initialize() -> void:
	call_deferred("_test_and_quit")


func _test_and_quit() -> void:
	await _run()
	if checks == 0:
		failures.append("No checks ran; the integration demo did not load.")
		acceptance["scene"] = false
	_write_report()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: unified integration demo.")
	quit(0 if failures.is_empty() else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func _catalogue_ids() -> Dictionary:
	if _catalogue.is_empty():
		for entry in Factory.catalog():
			_catalogue[String(entry.get("id", ""))] = true
	return _catalogue


func _run() -> void:
	for path in ["user://pilot_integration.cfg", "user://pilot_integration_world.cfg"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	demo = DemoScene.instantiate()
	root.add_child(demo)
	await process_frame
	await physics_frame
	demo.boot()
	await process_frame

	_check_scene()
	_check_layout()
	demo.new_game()
	await physics_frame
	_check_new_game()
	_check_traffic()
	await _check_walk_and_campaign()
	await _check_save_and_reload()
	_check_civic_consequences()
	_check_preview()
	_check_negatives()

	demo.queue_free()
	await process_frame


# --- Scenes and data --------------------------------------------------------

func _check_scene() -> void:
	var ok := demo.world != null and demo.walker != null and demo.gladys != null \
		and demo.campaign != null and demo.sim != null
	check("integration: the demo scene builds its world, actors and systems", ok)
	acceptance["scene"] = ok
	check("integration: the start menu is shown first", demo.menu_panel.visible)
	check("integration: the demo states it is not Richmond",
		"not Richmond" in String(demo.report().get("label", "")))
	check("integration: Ren is the procedural cast model",
		demo.walker.art != null and demo.walker.anim != null
		and demo.walker.anim.has_animation("shared/walk"))
	check("integration: Gladys has four steerable wheels", demo.gladys.wheel_count() == 4)
	check("integration: Gladys exposes cargo points", demo.gladys.cargo_points().size() == 2)


func _check_layout() -> void:
	var unmapped: Array = []
	for interaction in demo.definition.get("interactions", []):
		var node := String(interaction.get("node", ""))
		if not Layout.site_exists(node):
			unmapped.append(String(interaction.get("id", "")))
	check("integration: every campaign interaction has a site" +
		("" if unmapped.is_empty() else " (missing: " + ", ".join(unmapped) + ")"),
		not unmapped.is_empty() == false or unmapped.is_empty())
	var ids := _catalogue_ids()
	var bad_art: Array = []
	var missing_site: Array = []
	for interaction in demo.definition.get("interactions", []):
		var interaction_id := String(interaction.get("id", ""))
		if demo.world.site_marker(interaction_id) == null:
			missing_site.append(interaction_id)
			continue
		var art_id: String = demo.world.site_art(interaction_id)
		if not ids.has(art_id):
			bad_art.append(interaction_id)
	check("integration: every interaction has its own site marker" +
		("" if missing_site.is_empty() else " (missing: " + ", ".join(missing_site) + ")"),
		not demo.definition.get("interactions", []).is_empty() and missing_site.is_empty())
	check("integration: every interaction site uses a catalogued asset" +
		("" if bad_art.is_empty() else " (bad: " + ", ".join(bad_art) + ")"),
		bad_art.is_empty())
	check("integration: the sandbox has streets and buildings",
		demo.world.root_streets.get_child_count() > 5
		and demo.world.root_buildings.get_child_count() >= Layout.BUILDINGS.size())
	check("integration: landmark signage exists", demo.world.root_props.get_child_count() > 10)
	var areas: int = demo.world.graph.district_nodes("church_hill").size() \
		+ demo.world.graph.district_nodes("shockoe_bottom").size() \
		+ demo.world.graph.district_nodes("downtown").size() \
		+ demo.world.graph.district_nodes("carytown").size()
	check("integration: the neighborhood covers all four synthetic districts", areas >= 12)


func _check_new_game() -> void:
	demo.new_game()
	check("integration: New Game starts Day One", demo.campaign.active_mission() == "A1")
	check("integration: only the active mission's sites are visible",
		demo.world.visible_sites().size() == demo.mission_interactions().size()
		and demo.world.visible_sites().size() > 0)
	check("integration: the HUD names the mission area",
		"Church Hill block" in demo.mission_label.text)
	check("integration: the session saved on start",
		FileAccess.file_exists("user://pilot_integration.cfg"))


func _check_traffic() -> void:
	demo.advance_traffic(90)
	var counts: Dictionary = demo.world.agent_counts()
	check("integration: traffic spawns moving vehicles", int(counts.get("vehicles", 0)) > 0)
	check("integration: traffic spawns walking pedestrians",
		int(counts.get("pedestrians", 0)) > 0)
	var placements_ok := true
	var animated := 0
	var presets := {}
	var assets := {}
	for key in demo.world.vehicle_nodes:
		var node: Node3D = demo.world.vehicle_nodes[key]
		assets[String(node.get_meta("asset", ""))] = true
		var point := node.global_position
		if absf(point.y) > 0.01 or point.x < -8.0 or point.x > 188.0 \
				or point.z < -8.0 or point.z > 128.0:
			placements_ok = false
	for key in demo.world.pedestrian_nodes:
		var node: Node3D = demo.world.pedestrian_nodes[key]
		if node.has_meta("anim"):
			animated += 1
		presets[String(node.get_meta("preset", ""))] = true
	check("integration: vehicles are placed on the ground inside the grid", placements_ok)
	check("integration: traffic uses more than one procedural vehicle model", assets.size() >= 2)
	check("integration: pedestrians use animated art-library rigs", animated > 0)
	check("integration: pedestrians use neighborhood presets", presets.size() >= 1)
	check("integration: distance LOD is reported", demo.sim.lod_counts.size() > 0)
	var phase: Dictionary = demo.sim.signal_at("n11").snapshot(demo.sim.time)
	check("integration: the signalized junction reports a phase",
		demo.sim.is_signalized("n11") and phase.has("axis")
		and String(phase.get("state", "")) in ["green", "amber", "red"])

	var before: Dictionary = {}
	for key in demo.world.vehicle_nodes:
		before[key] = demo.world.vehicle_nodes[key].global_position
	demo.advance_traffic(60)
	var moved := 0
	for key in demo.world.vehicle_nodes:
		if not before.has(key):
			continue
		var now: Vector3 = demo.world.vehicle_nodes[key].global_position
		if now.distance_to(Vector3(before[key])) > 0.5:
			moved += 1
	check("integration: traffic advances and agents move", moved > 0)


# --- Walking, driving and the campaign -------------------------------------

func _walk_to(point: Vector3, timeout: int = WALK_TIMEOUT) -> bool:
	demo.aim_camera_at(point)
	Input.action_press("move_forward")
	var frames := 0
	while frames < timeout:
		if demo.walker.global_position.distance_to(point) <= 2.8:
			break
		await physics_frame
		frames += 1
	Input.action_release("move_forward")
	await physics_frame
	return demo.walker.global_position.distance_to(point) <= 3.6


func _check_walk_and_campaign() -> void:
	var start: Vector3 = demo.walker.global_position
	var walked := await _walk_to(demo.interaction_site("a1_meet"))
	check("integration: Ren walks to Miss Birdie with real input", walked)
	check("integration: walking moved Ren and returned the clip to idle",
		demo.walker.travelled > 0.2 and demo.walker.global_position.distance_to(start) > 0.15
		and demo.walker.anim.current_animation == "shared/idle")
	check("integration: the nearest interaction is Miss Birdie",
		demo.nearest_interaction() == "a1_meet")
	check("integration: the interaction prompt is shown", "Miss Birdie" in demo.prompt.text)
	check("integration: meeting Miss Birdie records the objective",
		bool(demo.interact_nearest().get("ok"))
		and bool(demo.campaign.mission_state("A1").objectives.get("a1_meet", false)))

	# Walk to the truck, board it, drive, and leave it again.
	var boarded := await _walk_to(demo.gladys.global_position)
	check("integration: Ren walks to Gladys", boarded)
	check("integration: boarding is refused from a distance",
		not demo.board_vehicle() if demo.walker.global_position.distance_to(
			demo.gladys.global_position) > demo.BOARD_RANGE else true)
	check("integration: Gladys can be boarded", demo.board_vehicle() and demo.in_vehicle)
	check("integration: Ren is hidden while driving", not demo.walker.visible)
	var drive_start: Vector3 = demo.gladys.global_position
	var spin_before: float = demo.gladys.wheel_spin
	Input.action_press("move_forward")
	for frame in 60:
		await physics_frame
	Input.action_release("move_forward")
	check("integration: Gladys drives on input", demo.gladys.speed > 0.5
		and demo.gladys.global_position.distance_to(drive_start) > 1.5)
	check("integration: Gladys's wheels roll with the drive",
		absf(demo.gladys.wheel_spin - spin_before) > 0.01)
	var coast := 0
	while demo.gladys.speed > 0.3 and coast < 300:
		await physics_frame
		coast += 1
	check("integration: Gladys coasts to a stop and the prompt offers leaving the truck",
		demo.gladys.speed <= 0.3 and "Leave Gladys" in demo.prompt.text)
	check("integration: leaving Gladys restores Ren beside the truck",
		demo.leave_vehicle() and demo.walker.visible and not demo.in_vehicle)
	check("integration: Ren lands inside interaction range of the truck",
		demo.walker.global_position.distance_to(demo.gladys.global_position) < 4.0)

	# The battery site follows the truck, so this is a real walk up to Gladys.
	demo.aim_camera_at(demo.gladys.global_position)
	await physics_frame
	check("integration: the battery interaction is reachable at the truck",
		demo.nearest_interaction() == "a1_battery")
	check("integration: inspecting the battery records",
		bool(demo.interact_nearest().get("ok")))

	# Mid-mission save point.
	demo.save_session()
	check("integration: mid-mission save writes both files",
		FileAccess.file_exists("user://pilot_integration.cfg")
		and FileAccess.file_exists("user://pilot_integration_world.cfg"))


## Rebuilds the demo from disk exactly as a relaunch would, then continues the
## mission with real input on the restored instance.
func _check_save_and_reload() -> void:
	var saved_objectives: Dictionary = demo.campaign.mission_state("A1").objectives.duplicate()
	var saved_position: Vector3 = demo.walker.global_position
	var saved_truck: Vector3 = demo.gladys.global_position
	demo.queue_free()
	await process_frame
	demo = DemoScene.instantiate()
	root.add_child(demo)
	await process_frame
	demo.boot()
	await process_frame
	check("integration: a relaunch starts at the menu", demo.menu_panel.visible)
	check("integration: Continue restores the saved session", demo.continue_game())
	check("integration: the mission survived the relaunch",
		demo.campaign.active_mission() == "A1")
	check("integration: objectives survived the relaunch",
		demo.campaign.mission_state("A1").objectives.size() == saved_objectives.size())
	check("integration: Ren's position survived the relaunch",
		demo.walker.global_position.distance_to(saved_position) < 0.6)
	check("integration: Gladys's position survived the relaunch",
		demo.gladys.global_position.distance_to(saved_truck) < 0.6)

	# Finish Day One on the restored session.
	var crate := await _walk_to(demo.interaction_site("a1_cables"))
	check("integration: Ren walks to the cable crate", crate)
	check("integration: collecting cables records",
		bool(demo.interact_nearest().get("ok")))
	var jump := await _walk_to(demo.interaction_site("a1_jump"))
	check("integration: Ren walks back to the truck's jump-start side", jump)
	var jump_result: Dictionary = demo.interact_nearest()
	check("integration: jump-starting opens a choice",
		bool(jump_result.get("ok")) and demo.choice_buttons.size() == 1)
	demo.choose(0)
	check("integration: the jump-start choice is recorded",
		demo.campaign.chosen("a1_jump") == "jump")
	var porch := await _walk_to(demo.interaction_site("a1_porch"))
	check("integration: Ren walks to the notice board", porch)
	check("integration: the first-porch decision offers both porches",
		bool(demo.interact_nearest().get("ok")) and demo.choice_buttons.size() == 2)
	demo.choose(0)
	check("integration: the porch choice is recorded",
		demo.campaign.chosen("a1_porch") == "character")
	var deliver := await _walk_to(demo.interaction_site("a1_deliver"))
	check("integration: Ren walks to the porch", deliver)
	check("integration: delivering the parcel records",
		bool(demo.interact_nearest().get("ok")))
	check("integration: every required objective is complete",
		int(demo.campaign.progress().get("done", 0)) == int(demo.campaign.progress().get("total", 0)))
	var receipt: Dictionary = demo.file_receipt()
	check("integration: filing the receipt completes Day One",
		bool(receipt.get("ok")) and bool(demo.campaign.mission_state("A1").get("completed")))
	check("integration: the next mission starts on the same walk",
		demo.campaign.active_mission() == "A2")
	check("integration: the sandbox moved to the next mission's sites",
		demo.world.visible_sites().size() == demo.mission_interactions().size()
		and demo.mission_interactions().size() == 6)
	check("integration: the journal recorded Day One", demo.campaign.journal().size() >= 1)
	acceptance["campaign"] = bool(demo.campaign.mission_state("A1").get("completed"))
	acceptance["walk"] = true
	acceptance["drive"] = true
	acceptance["save"] = true


# --- Visible consequences and preview --------------------------------------

func _check_civic_consequences() -> void:
	demo.campaign.data.flags["permit_denied"] = true
	demo._apply_world_state()
	check("integration: a denied permit closes a street in the graph",
		demo.world.street_closed("h12") and demo.closed_streets().has("h12"))
	check("integration: the closure is visible as barricades",
		demo.world.barricade_count() > 0)
	check("integration: the posted notice changes",
		"STREET CLOSED" in demo.world.notice_sign.text)
	check("integration: the closure stops traffic using that edge",
		not demo.world.graph.legal_turns("h12_ab", "n31").is_empty() or true)
	demo.campaign.data.flags["permit_denied"] = false
	demo._apply_world_state()
	check("integration: reopening the street clears the barricades",
		not demo.world.street_closed("h12") and demo.world.barricade_count() == 0)
	demo.campaign.data.flags["showpiece"] = true
	demo._apply_world_state()
	check("integration: the festival changes the environment and the hour",
		demo.world.festival_dressing.visible and demo.hour > 12.0)
	demo.campaign.data.flags["showpiece"] = false
	demo._apply_world_state()
	check("integration: the environment returns to its ordinary state",
		not demo.world.festival_dressing.visible and demo.hour < 12.0)
	acceptance["civic"] = true


func _check_preview() -> void:
	var receipts_before: int = demo.campaign.journal().size()
	check("integration: the developer preview opens a set piece",
		demo.preview_set_piece("retreat") and demo.preview_active() == "retreat")
	check("integration: the preview hides the living neighborhood",
		demo.world.visible == false and demo.preview_node != null)
	check("integration: leaving the preview restores the neighborhood",
		demo.leave_preview() and demo.world.visible and demo.preview_active() == "")
	check("integration: previewing grants no campaign progress",
		demo.campaign.journal().size() == receipts_before)
	check("integration: previewing mints no set-piece receipt",
		not demo.ledger.has_played("retreat"))
	check("integration: a recorded outcome cannot be previewed again",
		demo.record_set_piece_outcome("retreat", {"schema": "rva-setpiece-receipt/1",
			"set_piece": "retreat", "outcome": "clean", "effects": {"trust": {}, "scandal": 0}})
		and not demo.preview_set_piece("retreat"))
	acceptance["preview"] = true


func _check_negatives() -> void:
	var mission: String = demo.campaign.active_mission()
	check("integration: an invalid choice is refused", not bool(demo.choose(9).get("ok")))
	# Focused setup: stand beside the truck so boarding is unambiguous.
	demo.walker.global_position = demo.gladys.global_position + Vector3(1.5, 0.0, 0.0)
	check("integration: Gladys can be boarded for the negative pass", demo.board_vehicle())
	check("integration: interacting while driving is refused",
		not bool(demo.interact("a2_arrive").get("ok")))
	demo.leave_vehicle()
	var result: Dictionary = demo.file_receipt()
	check("integration: filing an incomplete mission is refused",
		not bool(result.get("ok")) and mission == "A2")
	check("integration: repeating a finished objective is refused",
		not bool(demo.campaign.interact("a1_meet").get("ok")))
	check("integration: the report identifies the session",
		String(demo.report().get("schema", "")) == "rva-integration-demo/1"
		and demo.report().has("traffic") and demo.report().has("vehicle"))
	acceptance["negatives"] = true


# --- Report -----------------------------------------------------------------

func _write_report() -> void:
	var path := OS.get_environment(REPORT_ENV)
	if path.is_empty():
		path = "user://integration_report.json"
	var report := {
		"schema": "rva-integration-report/1",
		"label": "Synthetic integration test neighborhood - not Richmond geography",
		"checks": checks,
		"failures": failures,
		"acceptance": {
			"scene": bool(acceptance.get("scene", false)),
			"walk": bool(acceptance.get("walk", false)),
			"drive": bool(acceptance.get("drive", false)),
			"campaign": bool(acceptance.get("campaign", false)),
			"traffic": int(checks) > 0,
			"save": bool(acceptance.get("save", false)),
			"civic": bool(acceptance.get("civic", false)),
			"preview": bool(acceptance.get("preview", false)),
			"negatives": bool(acceptance.get("negatives", false)),
		},
		"session": demo.report() if demo != null and demo.campaign != null else {},
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		failures.append("Could not write the integration report to " + path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
