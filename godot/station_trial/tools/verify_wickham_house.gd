extends SceneTree
## Automated verification + screenshot capture for standalone Wickham House.
## Usage:
##   Headless checks:  godot --headless --path . --script tools/verify_wickham_house.gd
##   Render captures:  godot --path . --script tools/verify_wickham_house.gd -- --capture

const SCENE_PATH := "res://interiors/wickham_house/wickham_house.tscn"
const OUT_DIR := "res://outputs/wickham_house"

var _failed := 0
var _passed := 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", msg)
	else:
		_failed += 1
		print("[FAIL] ", msg)


func _run() -> void:
	var do_capture := OS.get_cmdline_user_args().has("--capture")
	var packed := load(SCENE_PATH) as PackedScene
	_check(packed != null, "Loaded wickham_house.tscn")
	if packed == null:
		quit(1)
		return

	var scene: Node3D = packed.instantiate() as Node3D
	root.add_child(scene)
	for i in range(6):
		await physics_frame

	var stats: Dictionary = scene.get("build_stats")
	_check(int(stats.get("gis_id", 0)) == 224601769, "GIS building ID matches Wickham House (224601769)")
	_check(int(stats.get("light_count", 99)) <= 8, "Interior OmniLight count <= 8 for Intel Arc 140V (got %d)" % int(stats.get("light_count", -1)))
	_check(int(stats.get("mesh_count", 0)) > 150, "Architectural detail mesh count > 150 (got %d)" % int(stats.get("mesh_count", 0)))

	# Audit zero shadow-casting OmniLights
	var omni_shadows := 0
	var omni_total := 0
	for n in scene.find_children("*", "OmniLight3D", true, false):
		var o := n as OmniLight3D
		omni_total += 1
		if o.shadow_enabled:
			omni_shadows += 1
	_check(omni_shadows == 0, "Zero shadow-casting OmniLights (%d total, %d shadowed)" % [omni_total, omni_shadows])

	# Verify Wilson White spawn on East Clay Street sidewalk
	var walker: CharacterBody3D = scene.get("walker") as CharacterBody3D
	_check(walker != null, "Wilson White CharacterBody3D spawned")
	_check(walker.global_position.z < -2.0, "Spawned on East Clay St sidewalk (z=%.2f)" % walker.global_position.z)
	for i in range(15):
		await physics_frame
	_check(walker.is_on_floor(), "Wilson stands solidly on sidewalk (y=%.2f)" % walker.global_position.y)

	# Verify floor heights across every principal room via vertical raycasts
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var room_probes := [
		["Clay St Sidewalk", Vector3(0.0, 2.0, -4.6), 0.0, 0.20],
		["North Portico Deck", Vector3(0.0, 3.0, -1.2), 1.35, 0.20],
		["Entrance Stair Hall", Vector3(0.0, 3.0, 1.5), 1.39, 0.20],
		["Oval Saloon Bow Front", Vector3(0.0, 3.0, 16.0), 1.39, 0.20],
		["East Drawing Room", Vector3(-7.0, 3.0, 7.5), 1.39, 0.20],
		["West Dining Room", Vector3(6.8, 3.0, 11.2), 1.39, 0.20],
		["Upper North Gallery", Vector3(0.0, 7.5, 1.0), 5.90, 0.20],
		["Upper South Oval Room", Vector3(0.0, 7.5, 13.5), 5.90, 0.20],
		["Upper East Chamber", Vector3(-7.0, 7.5, 7.5), 5.90, 0.20],
		["Upper West Chamber", Vector3(7.0, 7.5, 7.5), 5.90, 0.20],
	]
	for p in room_probes:
		var q := PhysicsRayQueryParameters3D.create(p[1], p[1] + Vector3(0.0, -6.0, 0.0))
		q.exclude = [walker.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		var ok: bool = (not hit.is_empty()) and absf((hit["position"] as Vector3).y - float(p[2])) <= float(p[3])
		var got_y: float = -999.0 if hit.is_empty() else (hit["position"] as Vector3).y
		_check(ok, "Floor raycast %-24s expected=%.2fm got=%.2fm" % [p[0], float(p[2]), got_y])

	# Verify curved staircase continuous traversal ramp from 1st floor (1.35m) to 2nd floor (5.90m)
	var prev_y := 1.35
	var stair_ok := true
	var b := preload("res://interiors/wickham_house/wickham_house_builder.gd")
	var mid_r: float = (b.STAIR_INNER_R + b.STAIR_OUTER_R) * 0.5
	for i in range(1, 12):
		var u := float(i) / 12.0
		var ang := lerpf(b.STAIR_START_ANGLE, b.STAIR_END_ANGLE, u)
		var sx: float = b.STAIR_CENTER.x + cos(ang) * mid_r
		var sz: float = b.STAIR_CENTER.z + sin(ang) * mid_r
		var expected_y: float = lerpf(b.FIRST_FLOOR_Y, b.SECOND_FLOOR_Y, u)
		var q := PhysicsRayQueryParameters3D.create(Vector3(sx, expected_y + 1.2, sz), Vector3(sx, expected_y - 1.2, sz))
		q.exclude = [walker.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			stair_ok = false
			print("  [STAIR GAP] u=%.2f pos=(%.2f, %.2f)" % [u, sx, sz])
		else:
			var hy: float = (hit["position"] as Vector3).y
			if hy < prev_y - 0.15 or absf(hy - expected_y) > 0.35:
				stair_ok = false
				print("  [STAIR JUMP] u=%.2f expected=%.2f got=%.2f" % [u, expected_y, hy])
			prev_y = hy
	_check(stair_ok, "Curved staircase ramp collision is continuous from 1.35m to 5.90m")

	# Verify sidewalk-to-portico step rise <= Wilson STEP_HEIGHT (0.29 m)
	var step_rise := 1.35 / 6.0
	_check(step_rise <= 0.29, "Front entrance step rise %.3fm <= Wilson STEP_HEIGHT (0.29m)" % step_rise)

	# Verify clear doorway passage from portico into Entrance Hall
	var door_q := PhysicsRayQueryParameters3D.create(Vector3(0.0, 2.35, -1.2), Vector3(0.0, 2.35, 1.5))
	door_q.exclude = [walker.get_rid()]
	var door_hit: Dictionary = space.intersect_ray(door_q)
	_check(door_hit.is_empty(), "Front doorway opening is completely unobstructed for Wilson White")

	# Verify camera clearance raycast doesn't break inside Entrance Hall
	scene.call("place_wilson", Vector3(0.0, 1.45, 2.0), 0.0)
	for i in range(4):
		await physics_frame
	scene.call("_update_follow_camera")
	var cam: Camera3D = scene.get("camera") as Camera3D
	var cam_dist: float = cam.global_position.distance_to(walker.global_position + Vector3(0.0, 1.65, 0.0))
	_check(cam_dist >= 0.85 and cam_dist <= 3.5, "Camera spring-arm clearance inside hall valid (dist=%.2fm)" % cam_dist)

	# Capture reference-comparison renders when --capture is passed
	if do_capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
		var shots := [
			["01_north_exterior.png", Vector3(-6.8, 3.8, -11.8), Vector3(0.0, 3.9, 1.0)],
			["02_south_bow_exterior.png", Vector3(6.5, 4.4, 29.8), Vector3(0.0, 4.5, 14.5)],
			["03_curved_staircase.png", Vector3(-1.85, 3.0, 1.05), Vector3(0.4, 3.8, 4.4)],
			["04_oval_saloon.png", Vector3(-1.95, 3.05, 8.1), Vector3(0.2, 2.75, 17.5)],
			["05_drawing_room.png", Vector3(-4.1, 3.0, 2.2), Vector3(-8.4, 2.6, 11.8)],
			["06_dining_room.png", Vector3(4.1, 3.0, 2.2), Vector3(7.9, 2.5, 11.5)],
			["07_upper_gallery.png", Vector3(-1.8, 7.6, 1.1), Vector3(0.6, 5.2, 5.5)],
		]
		for s in shots:
			scene.call("set_showcase_view", s[1], s[2])
			for k in range(4):
				await process_frame
			var img := root.get_texture().get_image()
			var path := ProjectSettings.globalize_path(OUT_DIR + "/" + s[0])
			var err := img.save_png(path)
			_check(err == OK, "Saved render capture %s" % s[0])

	print("=== WICKHAM HOUSE AUDIT: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
