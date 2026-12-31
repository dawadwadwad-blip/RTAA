extends SceneTree
## Automated verification & screenshot capture for Monumental Church.
## Usage:
##   Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial -s res://tools/verify_monumental_church.gd -- --capture

const SCENE_PATH := "res://interiors/monumental_church/monumental_church.tscn"
const STREAMER_SCRIPT := preload("res://interiors/monumental_church/monumental_church_streamer.gd")
const BUILDER_SCRIPT := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const OUT_DIR := "res://outputs/monumental_church/renders"

var _capture := false
var _pass_count := 0
var _fail_count := 0
var _root_node: Node3D
var _space: PhysicsDirectSpaceState3D


func _init() -> void:
	_capture = OS.get_cmdline_user_args().has("--capture")
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass_count += 1
		print("[PASS] %s %s" % [label, detail])
	else:
		_fail_count += 1
		print("[FAIL] %s %s" % [label, detail])


func _ray_down(x: float, z: float, y_from: float = 12.0, y_to: float = -2.0) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, y_from, z), Vector3(x, y_to, z))
	return _space.intersect_ray(q)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	return _space.intersect_ray(q)


func _wait_frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var packed := load(SCENE_PATH) as PackedScene
	_check("load_scene", packed != null, SCENE_PATH)
	if packed == null:
		quit(1)
		return

	_root_node = packed.instantiate() as Node3D
	root.add_child(_root_node)
	await physics_frame
	await physics_frame
	await _wait_frames(4)

	_space = _root_node.get_world_3d().direct_space_state
	var stats: Dictionary = _root_node.get("build_stats")
	print("BUILD_STATS: ", JSON.stringify(stats))
	_check("batched_build_active", bool(stats.get("batched", false)), "draw_meshes=%s logical=%s tris=%s" % [stats.get("draw_meshes"), stats.get("logical_primitives"), stats.get("triangles")])

	# 1. Player check
	var walker: CharacterBody3D = _root_node.get("walker") as CharacterBody3D
	_check("wilson_spawned", walker != null, "uses_on_foot=%s pos=%s" % [_root_node.get("_uses_on_foot"), str(walker.global_position if walker else Vector3.ZERO)])

	# 2. Collision raycasts (floor, steps, gallery, pulpit)
	var h_sw := _ray_down(0.0, -3.0, 4.0)
	_check("floor_sw_sidewalk", not h_sw.is_empty() and absf(h_sw["position"].y - 0.0) < 0.08, "y=%.3f" % (h_sw["position"].y if not h_sw.is_empty() else -99.0))

	var h_step1 := _ray_down(0.0, -0.90, 4.0)
	_check("portico_step_1_rise_ok", not h_step1.is_empty() and h_step1["position"].y <= 0.29 and h_step1["position"].y > 0.05, "y=%.3f" % (h_step1["position"].y if not h_step1.is_empty() else -99.0))

	var h_portico := _ray_down(0.0, 2.2, 4.0)
	_check("floor_portico_podium", not h_portico.is_empty() and absf(h_portico["position"].y - 0.45) < 0.08, "y=%.3f" % (h_portico["position"].y if not h_portico.is_empty() else -99.0))

	var h_sanc := _ray_down(0.0, 21.3, 4.0)
	_check("floor_sanctuary_center", not h_sanc.is_empty() and absf(h_sanc["position"].y - 0.45) < 0.08, "y=%.3f" % (h_sanc["position"].y if not h_sanc.is_empty() else -99.0))

	var h_gal := _ray_down(0.0, 12.6, 8.0)
	_check("floor_gallery_sw", not h_gal.is_empty() and absf(h_gal["position"].y - 4.65) < 0.12, "y=%.3f" % (h_gal["position"].y if not h_gal.is_empty() else -99.0))

	var h_pup := _ray_down(0.0, 33.45, 5.0)
	_check("floor_pulpit_platform", not h_pup.is_empty() and absf(h_pup["position"].y - 1.65) < 0.12, "y=%.3f" % (h_pup["position"].y if not h_pup.is_empty() else -99.0))

	var h_nw := _ray_down(12.8, 21.3, 4.0)
	_check("floor_nw_foyer", not h_nw.is_empty() and absf(h_nw["position"].y - 0.45) < 0.08, "y=%.3f" % (h_nw["position"].y if not h_nw.is_empty() else -99.0))

	var h_se := _ray_down(-12.8, 21.3, 4.0)
	_check("floor_se_foyer", not h_se.is_empty() and absf(h_se["position"].y - 0.45) < 0.08, "y=%.3f" % (h_se["position"].y if not h_se.is_empty() else -99.0))

	# 3. Doorway & Camera clearance raycasts
	var door_sw := _ray(Vector3(0.0, 1.5, 8.5), Vector3(0.0, 1.5, 13.0))
	_check("door_sw_portico_to_sanctuary_clear", door_sw.is_empty(), "hit=%s" % (str(door_sw.get("position")) if not door_sw.is_empty() else "none"))

	var door_nw := _ray(Vector3(16.8, 1.5, 21.3), Vector3(8.5, 1.5, 21.3))
	_check("door_nw_porch_to_sanctuary_clear", door_nw.is_empty(), "hit=%s" % (str(door_nw.get("position")) if not door_nw.is_empty() else "none"))

	var door_se := _ray(Vector3(-16.8, 1.5, 21.3), Vector3(-8.5, 1.5, 21.3))
	_check("door_se_porch_to_sanctuary_clear", door_se.is_empty(), "hit=%s" % (str(door_se.get("position")) if not door_se.is_empty() else "none"))

	var cam_head_sanc := _ray(Vector3(0.0, 2.1, 21.3), Vector3(0.0, 5.2, 21.3))
	_check("camera_headroom_sanctuary", cam_head_sanc.is_empty(), "clear_to_5.2m")

	var urn_block := _ray(Vector3(0.0, 1.4, 2.0), Vector3(0.0, 1.4, 8.0))
	_check("portico_monument_collision_solid", not urn_block.is_empty(), "hit=%s" % str(urn_block.get("position")))

	var portico_bypass := _ray(Vector3(2.8, 1.5, 1.0), Vector3(2.8, 1.5, 9.5))
	_check("portico_walkway_around_monument_clear", portico_bypass.is_empty(), "clear_side_aisle")

	# 4. Lighting audit (0 shadowed OmniLight3Ds, 1 orthogonal sun)
	var omnis := _root_node.find_children("*", "OmniLight3D", true, false)
	var shadowed_omnis := 0
	for n in omnis:
		if (n as OmniLight3D).shadow_enabled:
			shadowed_omnis += 1
	var suns := _root_node.find_children("*", "DirectionalLight3D", true, false)
	var ortho_ok := (suns.size() == 1 and (suns[0] as DirectionalLight3D).directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL)
	_check("zero_shadowed_omnis", shadowed_omnis == 0, "omnis=%d shadowed=%d" % [omnis.size(), shadowed_omnis])
	_check("single_orthogonal_sun", ortho_ok, "suns=%d" % suns.size())

	# 5. GIS Transform sanity (right-handed det = +1)
	var wtf := BUILDER_SCRIPT.world_transform()
	var det := wtf.basis.determinant()
	_check("gis_transform_right_handed", absf(det - 1.0) < 0.01, "det=%.4f origin=%s" % [det, str(wtf.origin)])

	# 6. Streamer hysteresis & occupancy lock test
	var streamer := STREAMER_SCRIPT.new() as Node3D
	streamer.set("auto_stream", false)
	root.add_child(streamer)
	await _wait_frames(2)

	var far_pos := wtf * Vector3(0.0, 1.0, -120.0)
	streamer.call("evaluate_streaming", far_pos)
	_check("streamer_unloaded_at_120m", not bool(streamer.call("is_loaded")))

	var load_pos := wtf * Vector3(0.0, 1.0, -55.0)
	streamer.call("evaluate_streaming", load_pos)
	await _wait_frames(2)
	_check("streamer_loaded_at_55m", bool(streamer.call("is_loaded")))
	_check("streamer_collision_ready", bool(streamer.call("is_interior_ready")))

	var hyst_pos := wtf * Vector3(0.0, 1.0, -78.0)
	streamer.call("evaluate_streaming", hyst_pos)
	_check("streamer_hysteresis_holds_at_78m", bool(streamer.call("is_loaded")))

	# Occupancy lock test (inside sanctuary)
	var occ_pos := wtf * Vector3(0.0, 1.5, 21.3)
	streamer.call("evaluate_streaming", occ_pos)
	_check("streamer_occupied_stays_loaded", bool(streamer.call("is_loaded")))

	# Unload beyond 90m
	streamer.call("evaluate_streaming", far_pos)
	await _wait_frames(2)
	_check("streamer_unloads_beyond_90m", not bool(streamer.call("is_loaded")))
	streamer.queue_free()

	# 7. Optional screenshot capture
	if _capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
		var shots := [
			{"name": "01_exterior_sw_hero.png", "pos": Vector3(-18.5, 9.2, -16.5), "look": Vector3(0.0, 6.2, 16.0)},
			{"name": "02_portico_monument_urn.png", "pos": Vector3(-3.8, 3.0, -1.8), "look": Vector3(0.0, 3.2, 5.4)},
			{"name": "03_sanctuary_apse_pulpit.png", "pos": Vector3(0.0, 2.5, 12.6), "look": Vector3(0.0, 4.6, 33.0)},
			{"name": "04_dome_and_cupola_interior.png", "pos": Vector3(0.0, 2.6, 20.5), "look": Vector3(0.0, 14.5, 21.3)},
			{"name": "05_gallery_balcony_overlook.png", "pos": Vector3(0.0, 6.4, 13.8), "look": Vector3(0.0, 3.8, 32.5)},
			{"name": "06_nw_entrance_block.png", "pos": Vector3(24.5, 6.8, 22.0), "look": Vector3(11.0, 4.2, 21.3)},
			{"name": "07_ne_sacristy_tower.png", "pos": Vector3(14.5, 10.5, 50.5), "look": Vector3(0.0, 7.5, 32.0)},
		]
		# Hide HUD temporarily for clean architectural comparisons
		var hud := _root_node.get_node_or_null("HUD") as CanvasLayer
		if hud != null:
			hud.visible = false
		for s: Dictionary in shots:
			_root_node.call("set_showcase_view", s["pos"], s["look"])
			await _wait_frames(5)
			var img := root.get_viewport().get_texture().get_image()
			var path := OUT_DIR.path_join(str(s["name"]))
			var err := img.save_png(ProjectSettings.globalize_path(path))
			_check("capture_%s" % str(s["name"]), err == OK, path)
		if hud != null:
			hud.visible = true

	print("\nVERIFY SUMMARY: pass=%d fail=%d" % [_pass_count, _fail_count])
	quit(0 if _fail_count == 0 else 1)
