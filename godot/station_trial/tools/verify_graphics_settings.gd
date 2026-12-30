extends SceneTree
## Headless automated verification for graphics_settings.gd and graphics_settings_menu.gd.
## Tests presets, individual controls, persistence, reset, collision safety, and lossless range restoration.

const GFX := preload("res://graphics_settings.gd")
const GFX_MENU := preload("res://graphics_settings_menu.gd")

const TEST_CFG_PATH := "user://test_graphics_settings_verify.cfg"

var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", label)
	else:
		_failed += 1
		push_error("[FAIL] " + label)


func _cleanup_cfg() -> void:
	if FileAccess.file_exists(TEST_CFG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG_PATH))


func _run() -> void:
	_cleanup_cfg()

	# 1. Default retention (normal and laptop modes)
	var gfx := GFX.new()
	gfx.config_path = TEST_CFG_PATH
	gfx.load_from_disk(false)
	_check(not gfx.has_saved_config, "missing config reports has_saved_config=false")
	_check(gfx.preset == GFX.PRESET_HIGH, "default non-laptop preset retains high")
	_check(is_equal_approx(gfx.render_scale, 1.0), "default non-laptop render_scale=1.0")
	_check(gfx.shadows == GFX.SHADOW_FULL, "default non-laptop shadows=full")
	_check(is_equal_approx(gfx.traffic_density, 1.0), "default non-laptop traffic_density=1.0")

	var gfx_lap := GFX.new()
	gfx_lap.config_path = TEST_CFG_PATH
	gfx_lap.load_from_disk(true)
	_check(gfx_lap.shadows == GFX.SHADOW_NEAR, "default laptop shadows=near")
	_check(gfx_lap.distant_detail == GFX.DETAIL_MEDIUM, "default laptop detail=medium")
	_check(gfx_lap.foliage_density == GFX.FOLIAGE_MEDIUM, "default laptop foliage=medium")
	_check(is_equal_approx(gfx_lap.effective_render_scale(Vector2i(2560, 1440), true), sqrt((1600.0 * 900.0) / (2560.0 * 1440.0))),
		"laptop pixel budget cap preserved on high-res window")

	# 2. Recommended Intel Arc 140V preset check
	_check(GFX.intel_arc_140v_preset() == GFX.PRESET_BALANCED, "Intel Arc 140V recommendation is Balanced")

	# 3. Preset application
	_check(gfx.apply_preset(GFX.PRESET_LOW), "apply low preset succeeds")
	_check(is_equal_approx(gfx.render_scale, 0.75) and gfx.shadows == GFX.SHADOW_OFF and gfx.distant_detail == GFX.DETAIL_LOW
		and gfx.foliage_density == GFX.FOLIAGE_LOW and is_equal_approx(gfx.traffic_density, 0.40),
		"low preset values match spec")

	_check(gfx.apply_preset(GFX.PRESET_BALANCED), "apply balanced preset succeeds")
	_check(is_equal_approx(gfx.render_scale, 0.85) and gfx.shadows == GFX.SHADOW_NEAR and gfx.distant_detail == GFX.DETAIL_MEDIUM
		and gfx.foliage_density == GFX.FOLIAGE_MEDIUM and is_equal_approx(gfx.traffic_density, 0.75),
		"balanced preset values match spec")

	# 4. Individual override triggers custom preset detection
	gfx.set_traffic_density(0.60)
	_check(gfx.preset == GFX.PRESET_CUSTOM, "tweaking traffic density flips preset to custom")
	gfx.set_traffic_density(0.75)
	_check(gfx.preset == GFX.PRESET_BALANCED, "restoring traffic density detects balanced again")

	# 5. Persistence across fresh instance
	gfx.set_render_scale(0.60)
	gfx.set_shadows(GFX.SHADOW_OFF)
	gfx.set_distant_detail(GFX.DETAIL_LOW)
	gfx.set_foliage_density(GFX.FOLIAGE_LOW)
	gfx.set_traffic_density(0.25)
	_check(gfx.save_to_disk() == OK, "save_to_disk succeeds")

	var reloaded := GFX.new()
	reloaded.config_path = TEST_CFG_PATH
	reloaded.load_from_disk(false)
	_check(reloaded.has_saved_config, "reloaded instance detects saved config")
	_check(is_equal_approx(reloaded.render_scale, 0.60), "persisted render_scale=0.60")
	_check(reloaded.shadows == GFX.SHADOW_OFF, "persisted shadows=off")
	_check(reloaded.distant_detail == GFX.DETAIL_LOW, "persisted distant_detail=low")
	_check(reloaded.foliage_density == GFX.FOLIAGE_LOW, "persisted foliage_density=low")
	_check(is_equal_approx(reloaded.traffic_density, 0.25), "persisted traffic_density=0.25")
	_check(reloaded.preset == GFX.PRESET_CUSTOM, "persisted preset=custom")

	# 6. Reset to defaults removes override file and restores baseline
	reloaded.reset_to_defaults(false, true)
	_check(not FileAccess.file_exists(TEST_CFG_PATH), "reset removes config file")
	_check(reloaded.preset == GFX.PRESET_HIGH and is_equal_approx(reloaded.render_scale, 1.0),
		"reset restores high baseline")

	# 7. Collision safety and lossless visibility range restoration
	var world := Node3D.new()
	world.name = "MockWorld"
	root.add_child(world)

	var road_body := StaticBody3D.new()
	road_body.name = "RoadBody"
	var road_col := CollisionShape3D.new()
	road_col.name = "RoadCollision"
	road_col.shape = BoxShape3D.new()
	road_body.add_child(road_col)
	var road_mesh := MeshInstance3D.new()
	road_mesh.name = "EastMainRoadMesh"
	road_mesh.visibility_range_end = 0.0
	road_body.add_child(road_mesh)
	world.add_child(road_body)

	var terrain_mesh := MeshInstance3D.new()
	terrain_mesh.name = "ChurchHillTerrain"
	terrain_mesh.visibility_range_end = 0.0
	world.add_child(terrain_mesh)

	var building_mesh := MeshInstance3D.new()
	building_mesh.name = "Facade_2601_Broad"
	building_mesh.visibility_range_end = 220.0
	world.add_child(building_mesh)

	var maple_mesh := MeshInstance3D.new()
	maple_mesh.name = "StreetMaple_01"
	maple_mesh.visibility_range_end = 260.0
	maple_mesh.visibility_range_end_margin = 5.0
	world.add_child(maple_mesh)

	var bench_mesh := MeshInstance3D.new()
	bench_mesh.name = "ParkBench_04"
	bench_mesh.visibility_range_end = 150.0
	bench_mesh.visibility_range_end_margin = 4.0
	world.add_child(bench_mesh)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	world.add_child(sun)

	var driver := MockDriver.new()
	driver.sun = sun
	world.add_child(driver)

	gfx.apply_preset(GFX.PRESET_LOW)
	gfx.apply_to_scene(driver, root, null, false)
	_check(not sun.shadow_enabled, "low preset disables sun shadows")
	_check(is_equal_approx(root.scaling_3d_scale, 0.75), "low preset sets scaling_3d_scale=0.75")
	_check(is_equal_approx(root.mesh_lod_threshold, 3.5), "low preset sets mesh_lod_threshold=3.5")
	_check(is_equal_approx(maple_mesh.visibility_range_end, 95.0), "low preset caps foliage at 95m")
	_check(is_equal_approx(bench_mesh.visibility_range_end, 82.5), "low preset scales decorative prop range")
	_check(road_col.get_parent() == road_body and not road_col.disabled, "road collision untouched")
	_check(is_equal_approx(road_mesh.visibility_range_end, 0.0), "road mesh untouched")
	_check(is_equal_approx(terrain_mesh.visibility_range_end, 0.0), "terrain mesh untouched")
	_check(is_equal_approx(building_mesh.visibility_range_end, 220.0), "building facade mesh untouched")
	_check(is_equal_approx(driver.traffic.last_density, 0.40), "low preset applies traffic_density=0.40")

	gfx.apply_preset(GFX.PRESET_BALANCED)
	gfx.apply_to_scene(driver, root, null, false)
	_check(sun.shadow_enabled and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL
		and is_equal_approx(sun.directional_shadow_max_distance, 52.0), "balanced preset sets orthogonal 52m shadows")
	_check(is_equal_approx(maple_mesh.visibility_range_end, 160.0), "balanced preset sets foliage to 160m")
	_check(is_equal_approx(driver.traffic.last_density, 0.75), "balanced preset applies traffic_density=0.75")

	gfx.apply_preset(GFX.PRESET_HIGH)
	gfx.apply_to_scene(driver, root, null, false)
	_check(sun.shadow_enabled and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		and is_equal_approx(sun.directional_shadow_max_distance, 85.0), "high preset restores 4-split 85m shadows")
	_check(is_equal_approx(maple_mesh.visibility_range_end, 260.0), "high preset losslessly restores foliage range")
	_check(is_equal_approx(maple_mesh.visibility_range_end_margin, 5.0), "high preset losslessly restores foliage margin")
	_check(is_equal_approx(bench_mesh.visibility_range_end, 150.0), "high preset losslessly restores decorative prop range")
	_check(is_equal_approx(driver.traffic.last_density, 1.00), "high preset applies traffic_density=1.00")

	# 8. Menu UI opens, applies live, resets, and closes
	var menu := GFX_MENU.new()
	root.add_child(menu)
	await process_frame
	menu.setup(gfx, driver, false)
	menu.open()
	_check(menu.is_open() and menu.visible, "graphics menu opens")
	menu._preset_buttons[GFX.PRESET_LOW].pressed.emit()
	_check(gfx.preset == GFX.PRESET_LOW and not sun.shadow_enabled, "menu Low button applies live without rebake")
	menu._on_reset()
	_check(gfx.preset == GFX.PRESET_HIGH and sun.shadow_enabled, "menu Reset restores defaults live")
	menu.close(false)
	_check(not menu.is_open() and not menu.visible, "graphics menu closes")

	world.queue_free()
	menu.queue_free()
	_cleanup_cfg()

	print("GRAPHICS_SETTINGS_VERIFY: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


class MockTraffic extends Node:
	var last_density: float = -1.0
	func set_density(v: float) -> void:
		last_density = v


class MockDriver extends Node3D:
	var sun: DirectionalLight3D
	var traffic := MockTraffic.new()
	var survey_stream: Node = null
	func _ready() -> void:
		add_child(traffic)
	func update_hud() -> void:
		pass
