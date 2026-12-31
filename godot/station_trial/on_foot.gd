extends CharacterBody3D
## Movement adapted from the Godot 4.7 Kinematic Character demo (MIT).
## See assets/mara/Character Notices.txt for the source and asset license.

const WALK_SPEED := 1.65
const MAX_SPEED := 3.85
const RUN_SPEED := 7.0
const ACCELERATION := 21.0
const RUN_ACCELERATION := 18.0
const JUMP_VELOCITY := 6.4
const ROLL_DURATION := 0.50
const ROLL_SPEED := 8.8
const ROLL_COOLDOWN := 0.25
const CLIMB_STAND_HEIGHT := 2.44 # 8 ft
const CLIMB_JUMP_HEIGHT := 3.05  # 10 ft
const CLIMB_MIN_HEIGHT := 0.32
# GIS sidewalk tops can sit 0.27 m above the adjacent terrain.
const STEP_HEIGHT := 0.29
const PAVEMENT_LAYER := 8
const PEDESTRIAN := preload("res://assets/mara/worker.glb")
signal fell_through(from: Vector3, to: Vector3)
var fall_through_count := 0

var model: PackedScene
var clipboard: Node3D
var capsule := CapsuleShape3D.new()
var last_floor := Vector3.ZERO
var animation: AnimationPlayer
var idle_clip: StringName
var walk_clip: StringName
var parcel: MeshInstance3D
const MOTION := preload("res://wilson_motion.gd")
var rig: MOTION
@onready var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))


func _init(appearance: PackedScene = PEDESTRIAN) -> void:
	model = appearance


func _ready() -> void:
	collision_layer = 0
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(42)
	floor_stop_on_slope = true
	capsule.radius = 0.30
	capsule.height = 1.72
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = capsule.height * 0.5
	add_child(shape)
	var worker := model.instantiate() as Node3D
	if model == PEDESTRIAN:
		worker.scale = Vector3.ONE * 0.95
	else:
		clipboard = worker.find_child("Clipboard", true, false)
	add_child(worker)
	animation = worker.find_children("*", "AnimationPlayer", true, false).front()
	if clipboard:
		rig = MOTION.new(worker)
		animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in animation.get_animation_list():
		if clip.ends_with("Idle") or clip.ends_with("Walk"):
			animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			if clip.ends_with("Idle") and not clip.begins_with("Carry"):
				idle_clip = clip
			elif clip.ends_with("Walk") and not clip.begins_with("Carry"):
				walk_clip = clip
	step_in()


func step_out(at: Vector3, facing: float) -> void:
	global_position = at
	last_floor = at
	velocity = Vector3.ZERO
	is_running = false
	_climbing = false
	_rolling = false
	_roll_t = 0.0
	_roll_cooldown = 0.0
	_reset_roll_visual()
	can_climb = false
	climb_label = ""
	rotation.y = facing
	reset_physics_interpolation()
	animation.play(idle_clip)
	animation.advance(0)
	show()


func step_in() -> void:
	animation.stop()
	velocity = Vector3.ZERO
	is_running = false
	_climbing = false
	_rolling = false
	_roll_t = 0.0
	_roll_cooldown = 0.0
	_reset_roll_visual()
	can_climb = false
	climb_label = ""
	hide()


func _reset_roll_visual() -> void:
	roll_dip = 0.0
	if rig:
		clipboard.visible = not (parcel and parcel.visible)
		rig.reset()


func set_parcel(carrying: bool) -> void:
	if parcel == null:
		parcel = MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.36, 0.22, 0.28)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("aa8b58")
		box.material = material
		parcel.mesh = box
		if clipboard:
			var chest := find_child("Shirt", true, false) as Node3D
			chest.add_child(parcel)
			parcel.position = Vector3(0, 0.06, 0.34)
		else:
			add_child(parcel)
			parcel.position = Vector3(0, 0.98, 0.40)
	parcel.visible = carrying
	if clipboard:
		clipboard.visible = not carrying and not _rolling
		idle_clip = &"CarryIdle" if carrying else &"Idle"
		walk_clip = &"CarryWalk" if carrying else &"Walk"


var jump_held := false
var is_running := false
var _climbing := false
var _climb_start := Vector3.ZERO
var _climb_apex := Vector3.ZERO
var _climb_end := Vector3.ZERO
var _climb_t := 0.0
var _climb_duration := 0.28
var _climb_yaw := 0.0
var _rolling := false
var _roll_t := 0.0
var _roll_dir := Vector3.FORWARD
var _roll_cooldown := 0.0
var roll_held := false
var roll_dip := 0.0
var can_climb := false
var climb_label := ""


func walk(delta: float, ahead: Vector3) -> void:
	_roll_cooldown = maxf(0.0, _roll_cooldown - delta)
	if _climbing:
		is_running = false
		can_climb = false
		climb_label = ""
		_step_climb(delta)
		return
	if _rolling:
		is_running = false
		can_climb = false
		climb_label = ""
		_step_roll(delta)
		return
	var input := Input.get_vector(&"left", &"right", &"brake", &"gas")
	var direction := ahead.cross(Vector3.UP) * input.x + ahead * input.y
	var sprinting := Input.is_physical_key_pressed(KEY_SHIFT) and input.length_squared() > 0.01
	var target_speed := RUN_SPEED if sprinting else MAX_SPEED
	if rig and not sprinting and Input.is_physical_key_pressed(KEY_CTRL):
		target_speed = WALK_SPEED
	var c_now := Input.is_physical_key_pressed(KEY_C)
	var want_roll := c_now and not roll_held
	roll_held = c_now
	if want_roll and is_on_floor() and _roll_cooldown <= 0.0:
		var rdir := Vector3(direction.x, 0.0, direction.z)
		if rdir.length_squared() < 0.04:
			rdir = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
		_roll_dir = rdir.normalized()
		rotation.y = atan2(_roll_dir.x, _roll_dir.z)
		_roll_t = 0.0
		_rolling = true
		can_climb = false
		climb_label = ""
		return
	var space_now := Input.is_physical_key_pressed(KEY_SPACE)
	var want_jump := space_now and not jump_held
	jump_held = space_now
	if want_jump and is_on_floor():
		if _try_start_climb(direction, false):
			can_climb = false
			climb_label = ""
			return
		velocity.y = JUMP_VELOCITY
	elif not is_on_floor() and direction.length_squared() > 0.04:
		if _try_start_climb(direction, true):
			can_climb = false
			climb_label = ""
			return
	walk_direction(delta, direction, target_speed)
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	is_running = sprinting and flat_speed > MAX_SPEED + 0.35
	_update_climb_hint(direction if direction.length_squared() > 0.04 else Vector3(sin(rotation.y), 0.0, cos(rotation.y)))


func _step_roll(delta: float) -> void:
	if rig and _roll_t == 0.0:
		rig.begin_roll()
	_roll_t = minf(_roll_t + delta / ROLL_DURATION, 1.0)
	var u := _roll_t
	roll_dip = sin(u * PI)
	var ease_speed := lerpf(ROLL_SPEED, MAX_SPEED * 0.9, u * u)
	velocity.x = _roll_dir.x * ease_speed
	velocity.z = _roll_dir.z * ease_speed
	if is_on_floor() and velocity.y <= 0.0:
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	if rig:
		if animation.current_animation != idle_clip:
			animation.play(idle_clip, 0.08)
		animation.advance(delta)
		clipboard.visible = false
		rig.roll(u, parcel != null and parcel.visible)
	if is_on_floor():
		last_floor = global_position
	if _roll_t >= 1.0:
		_rolling = false
		_roll_cooldown = ROLL_COOLDOWN
		_reset_roll_visual()
		if rig:
			animation.advance(0)


func _update_climb_hint(dir: Vector3) -> void:
	if not is_on_floor() or _climbing:
		can_climb = false
		climb_label = ""
		return
	var stand_target := _find_climb_target(dir, false)
	if not stand_target.is_empty():
		can_climb = true
		climb_label = "Space  Vault" if bool(stand_target.is_vault) else "Space  Climb"
		return
	var jump_target := _find_climb_target(dir, true)
	if not jump_target.is_empty():
		can_climb = true
		climb_label = "Space  Jump to climb"
		return
	can_climb = false
	climb_label = ""


func _find_climb_target(direction: Vector3, allow_jump_height: bool) -> Dictionary:
	if direction.length_squared() < 0.04:
		return {}
	var fwd := Vector3(direction.x, 0.0, direction.z).normalized()
	var space := get_world_3d().direct_space_state
	var mask := collision_mask
	var wall_hit := {}
	for probe_y: float in [0.50, 1.15, 1.75]:
		var origin := global_position + Vector3.UP * probe_y
		var reach := origin + fwd * (capsule.radius + 0.48)
		var q := PhysicsRayQueryParameters3D.create(origin, reach, mask, [get_rid()])
		var h := space.intersect_ray(q)
		if not h.is_empty() and h.normal.y < cos(floor_max_angle):
			wall_hit = h
			break
	if wall_hit.is_empty():
		return {}
	var max_height := CLIMB_JUMP_HEIGHT if allow_jump_height else CLIMB_STAND_HEIGHT
	var base_y := last_floor.y if allow_jump_height else global_position.y
	var min_y := global_position.y + CLIMB_MIN_HEIGHT
	var hit_xy := Vector3(wall_hit.position.x, 0.0, wall_hit.position.z)
	var top_hit := {}
	for inset: float in [0.28, 0.08, 0.48]:
		var probe_xy := hit_xy + fwd * inset
		var top_from := Vector3(probe_xy.x, base_y + max_height + 0.18, probe_xy.z)
		var top_to := Vector3(probe_xy.x, min_y, probe_xy.z)
		var tq := PhysicsRayQueryParameters3D.create(top_from, top_to, mask, [get_rid()])
		var th := space.intersect_ray(tq)
		if not th.is_empty() and th.normal.y >= 0.55 and th.position.y <= base_y + max_height and th.position.y >= min_y:
			top_hit = th
			break
	if top_hit.is_empty():
		return {}
	var top_y := float(top_hit.position.y)
	# Ensure headroom above the obstacle top.
	var head_from := Vector3(top_hit.position.x, top_y + 0.08, top_hit.position.z)
	var head_to := head_from + Vector3.UP * (capsule.height * 0.85)
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(head_from, head_to, mask, [get_rid()])).is_empty():
		return {}
	# Vault completely over thin railings/walls when there is a landing surface behind them.
	var landing := Vector3(top_hit.position.x, top_y + 0.02, top_hit.position.z) + fwd * 0.22
	var is_vault := false
	var far_xy := hit_xy + fwd * (capsule.radius + 0.58)
	var far_from := Vector3(far_xy.x, top_y + 0.65, far_xy.z)
	var far_to := Vector3(far_xy.x, base_y - 1.5, far_xy.z)
	var far_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(far_from, far_to, mask, [get_rid()]))
	if not far_hit.is_empty() and far_hit.normal.y >= 0.6 and far_hit.position.y < top_y - 0.18 and far_hit.position.y >= base_y - 1.2:
		var far_clear_from := Vector3(far_hit.position.x, far_hit.position.y + 0.12, far_hit.position.z)
		var far_clear_to := far_clear_from + Vector3.UP * (capsule.height * 0.9)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(far_clear_from, far_clear_to, mask, [get_rid()])).is_empty():
			landing = far_hit.position + Vector3.UP * 0.02
			is_vault = true
	return {"landing": landing, "top_y": top_y, "fwd": fwd, "is_vault": is_vault}


func _try_start_climb(direction: Vector3, allow_jump_height: bool) -> bool:
	var target := _find_climb_target(direction, allow_jump_height)
	if target.is_empty():
		return false
	var fwd: Vector3 = target.fwd
	var top_y: float = float(target.top_y)
	var landing: Vector3 = target.landing
	var height_diff := maxf(0.0, top_y - global_position.y)
	var clearance := lerpf(0.22, 0.30, clampf(height_diff / CLIMB_JUMP_HEIGHT, 0.0, 1.0))
	_climb_start = global_position
	_climb_end = landing
	_climb_apex = Vector3((_climb_start.x + _climb_end.x) * 0.5, maxf(_climb_start.y, top_y) + clearance, (_climb_start.z + _climb_end.z) * 0.5)
	_climb_duration = clampf(0.20 + height_diff * 0.10, 0.20, 0.50)
	_climb_t = 0.0
	_climb_yaw = atan2(fwd.x, fwd.z)
	_climbing = true
	velocity = Vector3.ZERO
	return true


func _step_climb(delta: float) -> void:
	_climb_t = minf(_climb_t + delta / _climb_duration, 1.0)
	var u := _climb_t * _climb_t * (3.0 - 2.0 * _climb_t)
	var p0 := _climb_start.lerp(_climb_apex, u)
	var p1 := _climb_apex.lerp(_climb_end, u)
	global_position = p0.lerp(p1, u)
	rotation.y = lerp_angle(rotation.y, _climb_yaw, 1.0 - exp(-18.0 * delta))
	if rig:
		animation.advance(delta)
		rig.update(delta, 0, false, 5.0 - 10.0 * u, not clipboard.visible)
	elif animation != null and walk_clip != &"":
		if animation.current_animation != walk_clip:
			animation.play(walk_clip, 0.08)
		animation.speed_scale = 1.85
	if _climb_t >= 1.0:
		_climbing = false
		last_floor = global_position
		velocity = Vector3.ZERO
		reset_physics_interpolation()
		apply_floor_snap()


func walk_direction(delta: float, direction: Vector3, speed: float) -> void:
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var accel := RUN_ACCELERATION if speed > MAX_SPEED else ACCELERATION
	if is_on_floor() and horizontal.dot(direction) <= 0.0:
		accel = 24.0
	horizontal = horizontal.move_toward(direction * speed, accel * delta)
	var before := global_position
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor() and velocity.y <= 0.0:
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta
	if velocity.y > 0.0 or not step_up(horizontal * delta):
		move_and_slide()
	var movement := global_position - before
	if direction.length_squared() > 0.01:
		# Follow actual travel while braking into a reversal.
		var facing := Vector3(movement.x, 0, movement.z)
		if facing.length_squared() < 0.000001:
			facing = direction
		rotation.y = rotate_toward(rotation.y, atan2(facing.x, facing.z), delta * 15.0)
	var ground_speed := Vector2(movement.x, movement.z).length() / delta
	var moving := is_on_floor() and ground_speed > 0.18
	var clip := walk_clip if moving else idle_clip
	if animation.current_animation != clip:
		animation.play(clip, 0.12)
	animation.speed_scale = clampf(ground_speed / 2.5, 0.5, 2.4) if moving else 1.0
	if rig:
		animation.advance(delta)
		rig.update(delta, ground_speed, is_on_floor(), velocity.y, not clipboard.visible)
	if is_on_floor():
		last_floor = global_position
	elif global_position.y < last_floor.y - 2.5:
		# Keep the local safeguard; Free Drive listens and performs a
		# validated recovery while logging the location as a geometry defect.
		var fell_from := global_position
		fall_through_count += 1
		fell_through.emit(fell_from, last_floor)
		global_position = last_floor
		velocity = Vector3.ZERO
		reset_physics_interpolation()


func step_up(motion: Vector3) -> bool:
	if not is_on_floor() or motion.length_squared() < 0.00001:
		return false
	var obstruction := KinematicCollision3D.new()
	if not test_move(global_transform, motion, obstruction) or obstruction.get_normal().y >= cos(floor_max_angle):
		return false
	var rise := Vector3.UP * STEP_HEIGHT
	# A capsule first touches the beveled edge at a steeper angle than the top.
	# Verify the top just beyond the step before accepting that edge contact.
	var ahead := global_position + motion + motion.normalized() * (capsule.radius + 0.08)
	var ray := PhysicsRayQueryParameters3D.create(ahead + rise, ahead + Vector3.UP * 0.02, PAVEMENT_LAYER)
	var top := get_world_3d().direct_space_state.intersect_ray(ray)
	if top.is_empty() or top.normal.y < cos(floor_max_angle):
		return false
	# The wall can zero horizontal speed. Advance far enough for the capsule
	# to clear the edge while checking that entire motion above the curb.
	var stride := motion.normalized() * maxf(motion.length(), 0.065)
	var raised := global_transform.translated(rise)
	if test_move(global_transform, rise) or test_move(raised, stride):
		return false
	var landing := KinematicCollision3D.new()
	if not test_move(raised.translated(stride), -rise, landing) or landing.get_normal().y <= 0.0:
		return false
	if STEP_HEIGHT + landing.get_travel().y < 0.02:
		return false
	global_position += rise + stride + landing.get_travel()
	velocity.y = 0.0
	apply_floor_snap()
	return true
