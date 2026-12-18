extends Node3D

## Shared presentation layer for the three signature set pieces.
##
## The scene owns no rules. It builds cheap unshaded primitives, reads the
## keyboard, advances the mission at a fixed 1/30 step and prints state into a
## label. That keeps the headless playtester authoritative: the scene and the
## suite call the same mission methods.
##
## Controls: A/D or arrows steer, W thrust, S brake, E interact, 1-5 select
## evidence, C/F/M choose condemn/refuse/move, P procedure, Space pause,
## R restart, Esc quit.

const FIXED_DT := 1.0 / 30.0
const PALETTE := {
	"paper": Color(0.93, 0.90, 0.82),
	"ink": Color(0.09, 0.09, 0.12),
	"river": Color(0.16, 0.34, 0.42),
	"foam": Color(0.80, 0.88, 0.85),
	"wave": Color(0.10, 0.22, 0.30),
	"brick": Color(0.55, 0.26, 0.20),
	"stamp": Color(0.72, 0.16, 0.14),
	"legal": Color(0.86, 0.79, 0.55),
	"aroma": Color(0.85, 0.55, 0.35),
	"mint": Color(0.30, 0.55, 0.44),
	"road": Color(0.24, 0.23, 0.25),
	"gold": Color(0.78, 0.62, 0.20),
}

var hud: Label
var camera: Camera3D
var paused := false
var accumulator := 0.0
var status_line := ""

var _materials := {}


func _ready() -> void:
	_build_camera()
	_build_hud()
	_build_world()
	_sync()


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 55.0
	add_child(camera)
	camera.current = true
	camera.position = camera_position()
	camera.basis = Basis.looking_at(camera_target() - camera_position(), Vector3.UP)


func camera_position() -> Vector3:
	return Vector3(0.0, 42.0, 30.0)


func camera_target() -> Vector3:
	return Vector3(0.0, 0.0, 6.0)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(18.0, 14.0)
	hud.add_theme_font_size_override("font_size", 15)
	hud.add_theme_color_override("font_color", PALETTE["paper"])
	hud.add_theme_color_override("font_shadow_color", PALETTE["ink"])
	hud.add_theme_constant_override("shadow_offset_x", 1)
	hud.add_theme_constant_override("shadow_offset_y", 1)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(PALETTE["ink"], 0.86)
	panel.set_corner_radius_all(4)
	panel.content_margin_left = 12
	panel.content_margin_right = 12
	panel.content_margin_top = 9
	panel.content_margin_bottom = 9
	hud.add_theme_stylebox_override("normal", panel)
	layer.add_child(hud)


func _process(delta: float) -> void:
	if paused:
		hud.text = _hud() + "\n\nPAUSED — Space resumes"
		return
	accumulator += delta
	var steps := 0
	while accumulator >= FIXED_DT and steps < 8:
		_advance(FIXED_DT)
		accumulator -= FIXED_DT
		steps += 1
	_sync()
	hud.text = _hud() + ("\n" + status_line if not status_line.is_empty() else "")


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_SPACE:
		paused = not paused
	elif key == KEY_R:
		_restart()
		status_line = "restarted"
	elif key == KEY_ESCAPE:
		get_tree().quit()
	else:
		_handle_key(key)


func _input_axes() -> Vector2:
	var steer := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		steer -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		steer += 1.0
	var thrust := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		thrust = 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		thrust = -1.0
	return Vector2(steer, thrust)


func material(tint: String) -> StandardMaterial3D:
	if _materials.has(tint):
		return _materials[tint]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = PALETTE.get(tint, Color.WHITE)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[tint] = mat
	return mat


func box(size: Vector3, position: Vector3, tint: String, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material(tint)
	(parent if parent != null else self).add_child(instance)
	return instance


func flat(size: Vector2, position: Vector3, tint: String, rotation_y: float = 0.0) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position
	instance.rotation.y = rotation_y
	instance.material_override = material(tint)
	add_child(instance)
	return instance


func _advance(_dt: float) -> void:
	pass


func _build_world() -> void:
	pass


func _sync() -> void:
	pass


func _hud() -> String:
	return ""


func _handle_key(_key: int) -> void:
	pass


func _restart() -> void:
	pass
