class_name RVADemoWalker
extends CharacterBody3D

## Ren on foot in the integration demo. Reuses the procedural cast model and the
## shared animation rig. Movement is camera-relative: the demo scene owns the
## camera yaw and writes it here, so walking and driving share one input scheme.

const Factory := preload("res://art/rva_asset_factory.gd")
const Animations := preload("res://art/rva_animation_library.gd")

const WALK_SPEED := 3.6
const SPRINT_SPEED := 5.6
const TURN_RATE := 9.0

var art: Node3D
var anim: AnimationPlayer
var camera_yaw := 0.0
var active := true
var travelled := 0.0

var _shape: CollisionShape3D


func _ready() -> void:
	if art == null:
		build()


func build() -> void:
	# _ready and the demo both ask for the visual; build exactly once so there is
	# never a second capsule or a second copy of the cast model.
	if art != null:
		return
	name = "Ren"
	var capsule := CollisionShape3D.new()
	capsule.name = "RenShape"
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.35
	capsule_shape.height = 1.7
	capsule.shape = capsule_shape
	capsule.position.y = 0.85
	add_child(capsule)
	_shape = capsule

	art = Factory.build("ren_marlowe")
	# The cast model ships a static body for its own fixture; Ren's capsule is
	# authoritative here, so the model must never collide with its own parent.
	var embedded := art.get_node_or_null("Collision")
	if embedded != null:
		art.remove_child(embedded)
		embedded.free()
	add_child(art)
	anim = Animations.attach_player(art)
	anim.play("shared/idle")


## Camera-relative direction from the real move actions.
func input_direction() -> Vector3:
	var raw := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if raw.length_squared() < 0.0001:
		return Vector3.ZERO
	var cos_yaw := cos(camera_yaw)
	var sin_yaw := sin(camera_yaw)
	return Vector3(raw.x * cos_yaw + raw.y * sin_yaw, 0.0,
		-raw.x * sin_yaw + raw.y * cos_yaw).normalized()


func physics_tick(delta: float) -> void:
	if not active:
		return
	var direction := input_direction()
	var sprinting := Input.is_action_pressed("sprint")
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	velocity = direction * speed
	var before := global_position
	move_and_slide()
	travelled += before.distance_to(global_position)
	if direction.length_squared() > 0.01:
		var target := atan2(direction.x, direction.z)
		art.rotation.y = lerp_angle(art.rotation.y, target, minf(1.0, TURN_RATE * delta))
	_play("shared/walk" if direction.length_squared() > 0.01 else "shared/idle")


func _play(clip: String) -> void:
	if anim == null or anim.current_animation == clip:
		return
	anim.play(clip)


func set_active(value: bool) -> void:
	active = value
	visible = value
	velocity = Vector3.ZERO
	if _shape == null:
		return
	# Deferred: collision changes must not happen inside a physics query.
	_shape.set_deferred("disabled", not value)


## This walker only cares about the vertical; the world is flat and the demo
## keeps its own ground collider, so gravity is intentionally absent.
func snap_to_ground() -> void:
	global_position.y = 0.0


func state() -> Dictionary:
	return {"position": [global_position.x, global_position.z], "yaw": camera_yaw,
		"travelled": travelled}


func restore(state_data: Dictionary) -> void:
	var position_data: Array = state_data.get("position", [])
	if position_data.size() == 2:
		global_position = Vector3(float(position_data[0]), 0.0, float(position_data[1]))
	camera_yaw = float(state_data.get("yaw", camera_yaw))
	travelled = float(state_data.get("travelled", 0.0))
