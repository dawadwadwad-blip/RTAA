extends Node3D
## Standalone playable Monumental Church (1224 East Broad Street, Richmond, VA).
## Wilson White spawns on the East Broad Street sidewalk facing the SW Aquia
## Creek sandstone funerary portico and can walk up the steps past the memorial
## urn into the octagonal sanctuary, apse/pulpit, NW/SE entrance foyers, and
## up the double staircases onto the 7-sided gallery.

const BUILDER := preload("res://interiors/monumental_church/monumental_church_builder.gd")
const ART_STYLE := preload("res://art_style/art_style.gd")

const SPAWN_POS := Vector3(0.0, 0.05, -3.35)  # East Broad St sidewalk facing SW portico
const SPAWN_YAW := 0.0                        # Facing +Z (into portico & sanctuary)

const INPUT_ACTIONS := {
	&"left": KEY_A,
	&"right": KEY_D,
	&"gas": KEY_W,
	&"brake": KEY_S,
}

# Exact Wilson White physics parameters matching on_foot.gd
const MAX_SPEED := 3.5
const RUN_SPEED := 7.0
const JUMP_VELOCITY := 6.4
const CAPSULE_RADIUS := 0.30
const CAPSULE_HEIGHT := 1.72

const CAM_DIST_DEFAULT := 3.25
const CAM_DIST_MIN := 0.90
const CAM_HEIGHT := 1.65
const CAM_PITCH_DEFAULT := -0.16
const CAM_FOV := 67.0

@export var standalone_mode := true
@export var include_streetscape := true
@export var spawn_player := true

var walker: CharacterBody3D
var _uses_on_foot := false
var camera: Camera3D
var sun: DirectionalLight3D
var art_style: Node
var info_label: Label
var build_stats: Dictionary = {}

var cam_yaw := PI
var cam_pitch := CAM_PITCH_DEFAULT
var cam_dist := CAM_DIST_DEFAULT
var _mouse_dragging := false
var _style_idx := 0
var _style_order := ["A", "B", "C"]
var _free_cam_active := false
var _gravity: float = 9.8


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	if standalone_mode:
		_ensure_input_actions()
		_setup_environment()
	var builder := BUILDER.new()
	build_stats = builder.build_into(self, include_streetscape, true)
	if spawn_player:
		_spawn_wilson()
	if standalone_mode:
		_setup_camera()
		_setup_art_style()
		_build_hud()


func _ensure_input_actions() -> void:
	for action: StringName in INPUT_ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var ev := InputEventKey.new()
			ev.physical_keycode = INPUT_ACTIONS[action]
			InputMap.action_add_event(action, ev)


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("5a7fa8")
	sm.sky_horizon_color = Color("d8d5cc")
	sm.ground_bottom_color = Color("6b675f")
	sm.ground_horizon_color = Color("c5bfb5")
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.88
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dbd7ce")
	env.ambient_light_energy = 0.64
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	we.environment = env
	add_child(we)

	# Single orthogonal-shadow directional sun (Intel Arc 140V GL Compatibility)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-44.0, 28.0, 0.0)
	sun.light_color = Color("fff6e8")
	sun.light_energy = 1.18
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 72.0
	add_child(sun)


func _spawn_wilson() -> void:
	if ResourceLoader.exists("res://assets/ren/ren.glb") and ResourceLoader.exists("res://on_foot.gd"):
		var on_foot_script: Script = load("res://on_foot.gd") as Script
		var ren_scene: PackedScene = load("res://assets/ren/ren.glb") as PackedScene
		if on_foot_script != null and ren_scene != null:
			walker = on_foot_script.new(ren_scene) as CharacterBody3D
			walker.name = "Wilson"
			add_child(walker)
			walker.call("step_out", SPAWN_POS, SPAWN_YAW)
			_uses_on_foot = true
			return

	walker = CharacterBody3D.new()
	walker.name = "Wilson"
	walker.collision_layer = 0
	walker.floor_snap_length = 0.35
	walker.floor_max_angle = deg_to_rad(42.0)
	walker.floor_stop_on_slope = true
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = CAPSULE_RADIUS
	cap.height = CAPSULE_HEIGHT
	cs.shape = cap
	cs.position.y = CAPSULE_HEIGHT * 0.5
	walker.add_child(cs)
	_build_wilson_visual(walker)
	add_child(walker)
	place_wilson(SPAWN_POS, SPAWN_YAW)


func _build_wilson_visual(parent: Node3D) -> void:
	var vis := Node3D.new()
	vis.name = "WilsonVisual"
	parent.add_child(vis)
	var skin := _mat(Color("dfb596"), 0.72)
	var polo := _mat(Color("7fb1d4"), 0.80)
	var pants := _mat(Color("4a4d52"), 0.85)
	var hair := _mat(Color("3b2c22"), 0.88)
	var lanyard := _mat(Color("c9a452"), 0.50)
	for sx in [-0.11, 0.11]:
		_part_cyl(vis, 0.085, 0.075, 0.78, Vector3(sx, 0.39, 0.0), pants)
	_part_cyl(vis, 0.19, 0.17, 0.56, Vector3(0.0, 1.06, 0.0), polo)
	_part_box(vis, Vector3(0.08, 0.11, 0.02), Vector3(0.0, 1.08, 0.19), lanyard)
	_part_cyl(vis, 0.135, 0.125, 0.28, Vector3(0.0, 1.52, 0.0), skin)
	_part_cyl(vis, 0.145, 0.140, 0.10, Vector3(0.0, 1.63, -0.01), hair)
	for sx in [-0.24, 0.24]:
		_part_cyl(vis, 0.06, 0.05, 0.48, Vector3(sx, 1.06, 0.0), polo)


func _mat(c: Color, r: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	return m


func _part_cyl(p: Node3D, rt: float, rb: float, h: float, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = 10
	cm.material = m
	mi.mesh = cm
	mi.position = pos
	p.add_child(mi)


func _part_box(p: Node3D, sz: Vector3, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = m
	mi.mesh = bm
	mi.position = pos
	p.add_child(mi)


func place_wilson(at: Vector3, yaw: float) -> void:
	if _uses_on_foot:
		walker.call("step_out", at, yaw)
	else:
		walker.global_position = at
		walker.velocity = Vector3.ZERO
		walker.rotation.y = yaw


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.current = true
	camera.fov = CAM_FOV
	camera.near = 0.12
	camera.far = 280.0
	add_child(camera)
	_update_follow_camera()


func _setup_art_style() -> void:
	art_style = ART_STYLE.new()
	art_style.name = "ArtStyle"
	add_child(art_style)
	art_style.call("load_profiles")


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "HUD"
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(14.0, 14.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.10, 0.09, 0.74)
	style.border_width_left = 3
	style.border_color = Color("5c7a6b")
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(panel)

	info_label = Label.new()
	info_label.add_theme_color_override("font_color", Color("f2ead9"))
	info_label.add_theme_font_size_override("font_size", 13)
	_refresh_hud()
	panel.add_child(info_label)


func _refresh_hud() -> void:
	if info_label == null or walker == null:
		return
	var room := _current_room_name(walker.global_position)
	var style_name: String = _style_order[_style_idx]
	var model_tag := "Wilson (ren.glb)" if _uses_on_foot else "Wilson (fallback)"
	info_label.text = "Monumental Church · 1224 E Broad St (1814) · %s\n%s  ·  Style %s  |  WASD Walk · Shift Sprint · Q/E or Drag Orbit · R Reset · V Style · 1-7 Views" % [model_tag, room, style_name]


func _current_room_name(p: Vector3) -> String:
	if p.z < 0.0:
		return "East Broad St Sidewalk"
	if p.z < BUILDER.PORTICO_Z_BACK:
		return "SW Funerary Portico (Monument & Urn)"
	if p.z > BUILDER.SAC_Z_IN:
		return "NE Apse & Pulpit-Platform"
	if p.x > BUILDER.SIDE_BLK_X_IN:
		return "NW Entrance Block & Stair Foyer"
	if p.x < -BUILDER.SIDE_BLK_X_IN:
		return "SE Entrance Block & Stair Foyer"
	if p.y >= BUILDER.GAL_Y - 0.6:
		return "Octagonal Sanctuary · Gallery Balcony"
	return "Octagonal Sanctuary · Main Floor"


func _unhandled_input(event: InputEvent) -> void:
	if not standalone_mode:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse_dragging = mb.pressed
	elif event is InputEventMouseMotion and _mouse_dragging:
		var mm := event as InputEventMouseMotion
		_free_cam_active = false
		cam_yaw -= mm.relative.x * 0.006
		cam_pitch = clampf(cam_pitch - mm.relative.y * 0.005, -0.75, 0.55)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_R:
				_free_cam_active = false
				place_wilson(SPAWN_POS, SPAWN_YAW)
				cam_yaw = PI
				cam_pitch = CAM_PITCH_DEFAULT
			KEY_V:
				_style_idx = (_style_idx + 1) % _style_order.size()
				var variant: String = _style_order[_style_idx]
				art_style.call("apply", get_node_or_null("MonumentalChurchArchitecture"), variant, "jackson_ward_sincere")
				_refresh_hud()
			KEY_1:
				set_showcase_view(Vector3(-18.5, 9.2, -16.5), Vector3(0.0, 6.2, 16.0))   # SW Exterior Hero
			KEY_2:
				set_showcase_view(Vector3(-3.8, 3.0, -1.8), Vector3(0.0, 3.2, 5.4))     # Funerary Portico & Urn
			KEY_3:
				set_showcase_view(Vector3(0.0, 2.5, 12.6), Vector3(0.0, 4.6, 33.0))     # Sanctuary -> Apse & Pulpit
			KEY_4:
				set_showcase_view(Vector3(0.0, 2.6, 20.5), Vector3(0.0, 14.5, 21.3))    # Up into Saucer Dome & Cupola
			KEY_5:
				set_showcase_view(Vector3(0.0, 6.4, 13.8), Vector3(0.0, 3.8, 32.5))     # Gallery Balcony Overlook
			KEY_6:
				set_showcase_view(Vector3(24.5, 6.8, 22.0), Vector3(11.0, 4.2, 21.3))   # NW Entrance Block
			KEY_7:
				set_showcase_view(Vector3(14.5, 10.5, 50.5), Vector3(0.0, 7.5, 32.0))   # NE Sacristy Tower & Dome


func set_showcase_view(pos: Vector3, look: Vector3) -> void:
	if camera == null:
		return
	_free_cam_active = true
	camera.look_at_from_position(pos, look, Vector3.UP)


func _physics_process(delta: float) -> void:
	if not standalone_mode or walker == null:
		return
	if Input.is_physical_key_pressed(KEY_Q):
		_free_cam_active = false
		cam_yaw += 1.6 * delta
	if Input.is_physical_key_pressed(KEY_E):
		_free_cam_active = false
		cam_yaw -= 1.6 * delta

	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw)).normalized()
	if _uses_on_foot:
		walker.call("walk", delta, fwd)
	else:
		_step_fallback_walker(delta, fwd)

	if walker.global_position.y < -5.0:
		place_wilson(SPAWN_POS, SPAWN_YAW)

	if not _free_cam_active:
		_update_follow_camera()
	_refresh_hud()


func _step_fallback_walker(delta: float, ahead: Vector3) -> void:
	var inp := Input.get_vector(&"left", &"right", &"brake", &"gas")
	var dir := ahead.cross(Vector3.UP) * inp.x + ahead * inp.y
	if dir.length_squared() > 0.01:
		dir = dir.normalized()
		walker.rotation.y = atan2(dir.x, dir.z)
	var spd := RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else MAX_SPEED
	walker.velocity.x = lerpf(walker.velocity.x, dir.x * spd, minf(1.0, 12.0 * delta))
	walker.velocity.z = lerpf(walker.velocity.z, dir.z * spd, minf(1.0, 12.0 * delta))
	if walker.is_on_floor():
		if Input.is_physical_key_pressed(KEY_SPACE):
			walker.velocity.y = JUMP_VELOCITY
		else:
			walker.velocity.y = -0.1
	else:
		walker.velocity.y -= _gravity * delta
	walker.move_and_slide()


func _update_follow_camera() -> void:
	var target := walker.global_position + Vector3(0.0, CAM_HEIGHT, 0.0)
	var offset := Vector3(
		sin(cam_yaw) * cos(cam_pitch),
		-sin(cam_pitch),
		cos(cam_yaw) * cos(cam_pitch)
	) * cam_dist
	var desired := target + offset

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(target, desired)
	q.exclude = [walker.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		var d := target.distance_to(hp)
		desired = target + offset.normalized() * maxf(CAM_DIST_MIN, d - 0.22)
	camera.look_at_from_position(desired, target + Vector3(0.0, 0.1, 0.0), Vector3.UP)
