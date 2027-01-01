extends Node3D

# Isolated playable preview & verification harness for Earl's Mustard Innovation Campus.
# Mounts the campus with Mayo Island's exact James River, bank, bridge, dock, and
# approach coordinates from james_open_world.gd — requires ZERO gitignored GIS assets.
#
# Usage:
#   Godot --path godot/station_trial --scene res://tools/preview_mustard_campus.tscn -- --play
#   Godot --path godot/station_trial --scene res://tools/preview_mustard_campus.tscn -- --verify
#   Godot --path godot/station_trial --scene res://tools/preview_mustard_campus.tscn -- --capture

const CampusScript := preload("res://earls_mustard_campus.gd")

const CAMERA_PRESETS := [
	{"name": "aerial_overview", "pos": Vector3(-996.0, 44.0, 180.0), "target": Vector3(-1040.0, 10.5, 222.0), "fov": 50.0},
	{"name": "runway_approach", "pos": Vector3(-988.0, 19.5, 205.5), "target": Vector3(-1046.0, 9.8, 205.5), "fov": 46.0},
	{"name": "street_courtyard", "pos": Vector3(-1015.5, 11.4, 214.0), "target": Vector3(-1044.0, 12.2, 223.5), "fov": 62.0},
	{"name": "tasting_pavilion", "pos": Vector3(-1024.0, 11.2, 211.0), "target": Vector3(-1034.0, 11.5, 218.0), "fov": 56.0},
	{"name": "public_art_hero", "pos": Vector3(-1036.5, 11.2, 211.0), "target": Vector3(-1045.0, 14.0, 218.5), "fov": 54.0},
	{"name": "distant_lod", "pos": Vector3(-1008.0, 26.0, 108.0), "target": Vector3(-1040.0, 11.0, 220.0), "fov": 40.0},
]

var campus: Node3D
var cam: Camera3D
var hud_label: Label
var _yaw := -2.35
var _pitch := -0.45
var _fly_mode := true
var _mouse_look := false
var _capture_dir := ""
var _verify_only := false
var _capture_only := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_verify_only = "--verify" in args
	_capture_only = "--capture" in args
	_capture_dir = ProjectSettings.globalize_path("res://../../docs/reviews/mustard-island")

	_setup_environment()
	_build_mayo_context()

	campus = CampusScript.new()
	add_child(campus)
	campus.build(null)

	_setup_camera()
	_setup_hud()

	if _verify_only:
		_run_checks_and_quit.call_deferred()
	elif _capture_only:
		_run_capture_and_quit.call_deferred()

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("3c78b4")
	sky_mat.sky_horizon_color = Color("c9dce8")
	sky_mat.ground_horizon_color = Color("8ca39c")
	sky_mat.ground_bottom_color = Color("3f5348")
	sky_mat.sun_angle_max = 22.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.36
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.86
	env.fog_enabled = true
	env.fog_light_color = Color("b6ccd9")
	env.fog_density = 0.00028
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_color = Color("fff2d0")
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 190.0
	add_child(sun)

func _ctx_box(pos: Vector3, scale_v: Vector3, hex_col: String, rot := Vector3.ZERO, add_collision := false, label := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex_col)
	mat.roughness = 0.85
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	mi.rotation = rot
	add_child(mi)
	if add_collision:
		var body := StaticBody3D.new()
		body.name = label if label != "" else "ContextSolid"
		body.collision_layer = 8
		body.collision_mask = 0
		body.position = pos
		body.rotation = rot
		var shape := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = scale_v
		shape.shape = b
		body.add_child(shape)
		add_child(body)
	return mi

func _ctx_beam(a: Vector3, b: Vector3, width: float, height: float, hex_col: String, add_collision := false, label := "") -> void:
	var mid := (a + b) * 0.5
	var diff := b - a
	var length := diff.length()
	var mi := _ctx_box(mid, Vector3(width, height, length), hex_col, Vector3.ZERO, add_collision, label)
	mi.look_at(b, Vector3.UP)
	mi.scale = Vector3(width, height, length)
	if add_collision:
		var body: StaticBody3D = get_node(label) if label != "" and has_node(label) else null
		if body != null:
			body.basis = mi.basis.orthonormalized()

func _build_mayo_context() -> void:
	# Unified James River water plane (preserves river level 0.85 around Mayo Island)
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(560.0, 320.0)
	water.mesh = plane
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color("246b7d")
	wmat.roughness = 0.14
	wmat.metallic = 0.12
	water.material_override = wmat
	water.position = Vector3(-1040.0, 0.85, 65.0)
	add_child(water)

	# North & south riverbanks framing Mayo Island (exact coordinates from james_open_world.gd)
	_ctx_box(Vector3(-1040.0, 4.5, -108.0), Vector3(440.0, 9.0, 175.0), "4f6e42")
	_ctx_box(Vector3(-1040.0, 4.5, 295.0), Vector3(460.0, 9.0, 295.0), "4d6941")
	# Mayo Island lower earth/riprap skirt beneath campus terrace
	_ctx_box(Vector3(-1040.0, 4.4, 212.0), Vector3(84.0, 7.6, 108.0), "6c6358")

	# Preserved takeout ramp & warehouse paved approach from james_open_world.gd
	_ctx_beam(Vector3(-1003.0, 8.29, 203.0), Vector3(-1012.0, 8.93, 203.0), 6.0, 0.18, "c8ae7c", true, "TakeoutRamp")
	_ctx_beam(Vector3(-999.0, 8.43, 167.0), Vector3(-1001.0, 8.55, 203.0), 4.7, 0.12, "c9b490", true, "WarehouseApproach")

	# Preserved kayak dock at south bank DOCKS[1] = (-1000, 0.85, 128)
	_ctx_box(Vector3(-1000.0, 1.05, 128.0), Vector3(4.2, 0.4, 6.4), "8a6a43", Vector3.ZERO, true, "KayakDockSouth")
	_ctx_beam(Vector3(-1000.0, 1.15, 130.0), Vector3(-1000.0, 8.45, 152.0), 3.6, 0.25, "9d8461", true, "KayakRampSouth")

	# Preserved North & South Mayo Bridge spans (exact coordinates from james_open_world.gd)
	_ctx_beam(Vector3(-1038.0, 9.0, -35.0), Vector3(-1092.0, 9.0, 137.0), 16.0, 1.6, "a99c8c")
	_ctx_beam(Vector3(-1120.0, 9.0, 225.0), Vector3(-1196.0, 10.0, 466.0), 16.0, 1.6, "a99c8c")
	# Bridge stone piers in the river
	for i in range(1, 7):
		var p := Vector3(-1038.0, 9.0, -35.0).lerp(Vector3(-1092.0, 9.0, 137.0), float(i) / 7.0)
		_ctx_box(Vector3(p.x, 4.2, p.z), Vector3(14.5, 8.4, 2.2), "8b7f70")

	# Existing island warehouse context east of campus (clear of campus footprint)
	_ctx_box(Vector3(-991.0, 12.2, 184.0), Vector3(14.0, 7.6, 28.0), "7b6e60")

func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.near = 0.2
	cam.far = 900.0
	add_child(cam)
	_apply_preset(0)

func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_label = Label.new()
	hud_label.position = Vector2(18, 14)
	hud_label.add_theme_font_size_override("font_size", 15)
	hud_label.add_theme_color_override("font_color", Color("fff6cf"))
	hud_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_label.add_theme_constant_override("shadow_offset_x", 1)
	hud_label.add_theme_constant_override("shadow_offset_y", 1)
	hud_label.text = "EARL'S MUSTARD INNOVATION CAMPUS — Isolated Preview\n1-6 Camera Presets | WASD Move | Right-Drag Look | Tab Fly/Walk"
	if _capture_only or _verify_only:
		hud_label.visible = false
	layer.add_child(hud_label)

func _apply_preset(idx: int) -> void:
	var p: Dictionary = CAMERA_PRESETS[clampi(idx, 0, CAMERA_PRESETS.size() - 1)]
	cam.position = p["pos"]
	cam.fov = p["fov"]
	cam.look_at(p["target"], Vector3.UP)
	_yaw = cam.rotation.y
	_pitch = cam.rotation.x

func _unhandled_input(event: InputEvent) -> void:
	if _capture_only or _verify_only:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_mouse_look = event.pressed
	elif event is InputEventMouseMotion and _mouse_look:
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -1.45, 1.35)
		cam.rotation = Vector3(_pitch, _yaw, 0.0)
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_1: _apply_preset(0)
			KEY_2: _apply_preset(1)
			KEY_3: _apply_preset(2)
			KEY_4: _apply_preset(3)
			KEY_5: _apply_preset(4)
			KEY_6: _apply_preset(5)
			KEY_TAB:
				_fly_mode = not _fly_mode
				if not _fly_mode:
					cam.position.y = 10.72
			KEY_R: _apply_preset(0)

func _process(delta: float) -> void:
	if _capture_only or _verify_only:
		return
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): dir -= cam.global_basis.z
	if Input.is_key_pressed(KEY_S): dir += cam.global_basis.z
	if Input.is_key_pressed(KEY_A): dir -= cam.global_basis.x
	if Input.is_key_pressed(KEY_D): dir += cam.global_basis.x
	if _fly_mode:
		if Input.is_key_pressed(KEY_E): dir += Vector3.UP
		if Input.is_key_pressed(KEY_Q): dir += Vector3.DOWN
	else:
		dir.y = 0.0
	if dir.length_squared() > 0.001:
		var spd := 22.0 if Input.is_key_pressed(KEY_SHIFT) else 10.5
		cam.position += dir.normalized() * spd * delta
		if not _fly_mode:
			cam.position.y = 10.72

func _run_checks_and_quit() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var stats: Dictionary = campus.get_stats()
	var results := []
	var failed := 0

	# Checkpoints: [name, pos, expect_hit, expected_min_y, expected_max_y]
	var checks := [
		["runway_east_walkable", Vector3(-1016.0, 14.0, 205.5), true, 8.9, 9.2],
		["runway_center_walkable", Vector3(-1040.0, 14.0, 205.5), true, 8.9, 9.2],
		["runway_west_walkable", Vector3(-1062.0, 14.0, 205.5), true, 8.9, 9.2],
		["courtyard_walkable", Vector3(-1033.5, 14.0, 213.0), true, 8.9, 9.2],
		["takeout_ramp_walkable", Vector3(-1007.5, 14.0, 203.0), true, 8.3, 9.1],
		["warehouse_approach_walkable", Vector3(-1000.0, 14.0, 185.0), true, 8.2, 8.9],
		["kayak_dock_clear", Vector3(-1000.0, 10.0, 128.0), true, 0.9, 1.6],
		["lab01_solid_blocks", Vector3(-1055.0, 25.0, 238.5), true, 18.0, 19.2],
		["lab02_solid_blocks", Vector3(-1024.0, 25.0, 239.0), true, 16.0, 17.2],
		["control_pavilion_solid", Vector3(-1062.0, 18.0, 198.3), true, 13.0, 14.0],
		["hero_sculpture_plinth_solid", Vector3(-1044.5, 14.0, 217.5), true, 9.8, 10.5],
		["tasting_bar_solid", Vector3(-1033.5, 14.0, 217.5), true, 10.0, 10.7],
		["runway_overhead_clear", Vector3(-1040.0, 35.0, 205.5), true, 8.9, 9.2],
	]

	for c in checks:
		var q := PhysicsRayQueryParameters3D.create(c[1], c[1] + Vector3.DOWN * 30.0, 8)
		var hit := space.intersect_ray(q)
		var ok := false
		var hit_y := -999.0
		var hit_name := "none"
		if not hit.is_empty():
			hit_y = hit.position.y
			hit_name = hit.collider.name
			ok = c[2] and hit_y >= c[3] and hit_y <= c[4]
		if not ok:
			failed += 1
		results.append({"check": c[0], "pass": ok, "hit_y": snappedf(hit_y, 0.01), "collider": hit_name})

	var report := {
		"status": "PASS" if failed == 0 else "FAIL",
		"failed_checks": failed,
		"total_checks": checks.size(),
		"checks": results,
		"stats": stats,
	}
	print("MUSTARD_CAMPUS_VERIFY=" + JSON.stringify(report))
	get_tree().quit(0 if failed == 0 else 1)

func _run_capture_and_quit() -> void:
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	await get_tree().process_frame
	await get_tree().process_frame
	for i in CAMERA_PRESETS.size():
		var p: Dictionary = CAMERA_PRESETS[i]
		_apply_preset(i)
		# Let renderer settle for several frames
		for f in 5:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var fname := "%02d_%s.png" % [i + 1, p["name"]]
		var full_path := _capture_dir.path_join(fname)
		var err := img.save_png(full_path)
		print("CAPTURED ", fname, " err=", err, " size=", img.get_width(), "x", img.get_height())
	get_tree().quit(0)
