extends CharacterBody3D
## Movement adapted from the Godot 4.7 Kinematic Character demo (MIT).
## See assets/mara/Character Notices.txt for the source and asset license.

const MAX_SPEED := 3.5
const ACCELERATION := 12.0
# GIS sidewalk tops can sit 0.27 m above the adjacent terrain.
const STEP_HEIGHT := 0.29
const PAVEMENT_LAYER := 8
const MODEL := preload("res://assets/mara/worker.glb")

var capsule := CapsuleShape3D.new()
var last_floor := Vector3.ZERO
var animation: AnimationPlayer
var idle_clip: StringName
var walk_clip: StringName
var parcel: MeshInstance3D
@onready var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))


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
	var worker := MODEL.instantiate() as Node3D
	worker.scale = Vector3.ONE * 0.95
	add_child(worker)
	animation = worker.find_children("*", "AnimationPlayer", true, false).front()
	for clip in animation.get_animation_list():
		if clip.ends_with("Idle"):
			idle_clip = clip
		elif clip.ends_with("Walk"):
			walk_clip = clip
	for clip in [idle_clip, walk_clip]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	step_in()


func step_out(at: Vector3, facing: float) -> void:
	global_position = at
	last_floor = at
	velocity = Vector3.ZERO
	rotation.y = facing
	reset_physics_interpolation()
	animation.play(idle_clip)
	show()


func step_in() -> void:
	velocity = Vector3.ZERO
	animation.stop()
	hide()


func set_parcel(carrying: bool) -> void:
	if parcel == null:
		parcel = MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.36, 0.22, 0.28)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("aa8b58")
		box.material = material
		parcel.mesh = box
		parcel.position = Vector3(0, 0.98, 0.40)
		add_child(parcel)
	parcel.visible = carrying


func walk(delta: float, ahead: Vector3) -> void:
	var input := Input.get_vector(&"left", &"right", &"brake", &"gas")
	var direction := ahead.cross(Vector3.UP) * input.x + ahead * input.y
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(direction * MAX_SPEED, ACCELERATION * delta)
	var before := global_position
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	velocity.y = minf(velocity.y, 0.0) - gravity * delta
	if not step_up(horizontal * delta):
		move_and_slide()
	if direction.length_squared() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-14.0 * delta))
	var movement := global_position - before
	var ground_speed := Vector2(movement.x, movement.z).length() / delta
	var moving := is_on_floor() and ground_speed > 0.18
	var clip := walk_clip if moving else idle_clip
	if animation.current_animation != clip:
		animation.play(clip, 0.12)
	animation.speed_scale = clampf(ground_speed / 2.5, 0.5, 1.4) if moving else 1.0
	if is_on_floor():
		last_floor = global_position
	elif global_position.y < last_floor.y - 2.5:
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
