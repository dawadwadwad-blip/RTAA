class_name RVADemoVehicle
extends CharacterBody3D

## Gladys in the integration demo: the art catalogue's own kei truck, driven with
## a small arcade model. There is deliberately no rigid-body simulation here and
## no replacement vehicle physics project: steering, wheel spin and cargo points
## are presentation over one speed scalar, and the production driving code is
## untouched.

const Factory := preload("res://art/rva_asset_factory.gd")

const MAX_SPEED := 14.0
const REVERSE_SPEED := 4.5
const ACCEL := 6.5
const BRAKE := 14.0
const ROLL_DRAG := 2.2
const STEER_MAX := 0.62
const STEER_RATE := 2.4
const WHEELBASE := 2.4
const WHEEL_RADIUS := 0.32

var art: Node3D
var driver_aboard := false
var speed := 0.0
var heading := 0.0
var steered := 0.0
var wheel_spin := 0.0
var driven_metres := 0.0
var cargo: Array = []

var _wheel_pivots := {}
var _wheel_meshes := {}


func _ready() -> void:
	if art == null:
		build()


## Builds the truck once. Safe to call headlessly; the art factory strips its own
## static body because the demo owns one kinematic collider.
func build() -> void:
	# Build once: a second pass would add a second collider and a second truck.
	if art != null:
		return
	name = "Gladys"
	var capsule := CollisionShape3D.new()
	capsule.name = "VehicleShape"
	var box := BoxShape3D.new()
	box.size = Vector3(1.5, 1.4, 3.4)
	capsule.shape = box
	capsule.position.y = 0.7
	add_child(capsule)

	art = Factory.build("gladys")
	_strip_collision(art)
	add_child(art)
	_capture_wheels(art)
	position.y = 0.0
	rotation.y = heading


func _strip_collision(asset: Node3D) -> void:
	var collision := asset.get_node_or_null("Collision")
	if collision != null:
		asset.remove_child(collision)
		collision.free()


## Wheels are re-parented onto their own pivots so steering (Y) and rolling (X)
## do not fight the factory's decorative wheel rotation.
func _capture_wheels(root: Node3D) -> void:
	for label in ["FL", "FR", "RL", "RR"]:
		var mesh := root.get_node_or_null("Wheel_" + label)
		if mesh == null or not mesh is MeshInstance3D:
			continue
		var pivot := Node3D.new()
		pivot.name = "Pivot_" + label
		pivot.position = (mesh as MeshInstance3D).position
		root.add_child(pivot)
		root.remove_child(mesh)
		mesh.position = Vector3.ZERO
		pivot.add_child(mesh)
		_wheel_pivots[label] = pivot
		_wheel_meshes[label] = mesh


func wheel_pivots() -> Dictionary:
	return _wheel_pivots.duplicate()


func wheel_count() -> int:
	return _wheel_pivots.size()


func cargo_points() -> Array:
	var points: Array = []
	for point in ["CargoPointA", "CargoPointB"]:
		var node := art.get_node_or_null(point) if art != null else null
		if node != null:
			points.append(point)
	return points


## Attaches a decorative cargo node at the first free bed point.
func attach_cargo(node: Node3D) -> bool:
	if art == null:
		return false
	for point in ["CargoPointA", "CargoPointB"]:
		var marker := art.get_node_or_null(point)
		if marker == null or marker.get_child_count() > 0:
			continue
		var holder := Node3D.new()
		holder.name = "Cargo_" + String(node.name)
		marker.add_child(holder)
		holder.add_child(node)
		node.position = Vector3.ZERO
		cargo.append(node)
		return true
	return false


func board() -> void:
	driver_aboard = true


func leave() -> void:
	driver_aboard = false
	speed = 0.0
	steered = 0.0


## Arcade steering: throttle input plus a yaw rate derived from the wheelbase.
func drive(throttle: float, steer: float, delta: float) -> void:
	steered = move_toward(steered, clampf(steer, -1.0, 1.0) * STEER_MAX,
		STEER_RATE * delta)
	if throttle > 0.01:
		speed = minf(speed + ACCEL * throttle * delta, MAX_SPEED)
	elif throttle < -0.01:
		if speed > 0.2:
			speed = maxf(speed - BRAKE * absf(throttle) * delta, 0.0)
		else:
			speed = maxf(speed + ACCEL * throttle * delta, -REVERSE_SPEED)
	else:
		speed = move_toward(speed, 0.0, ROLL_DRAG * delta)
	var yaw_rate := tan(steered) * speed / WHEELBASE
	heading += yaw_rate * delta
	heading = wrapf(heading, -PI, PI)
	# Art faces +Z at heading 0, which matches the traffic graph's south axis.
	var forward := Vector3(sin(heading), 0.0, cos(heading))
	velocity = forward * speed
	var before := global_position
	move_and_slide()
	driven_metres += before.distance_to(global_position)
	_animate_wheels(delta)


func _animate_wheels(delta: float) -> void:
	wheel_spin = wrapf(wheel_spin - speed * delta / WHEEL_RADIUS, -PI, PI)
	rotation.y = heading
	for label in _wheel_pivots:
		var pivot: Node3D = _wheel_pivots[label]
		var mesh: Node3D = _wheel_meshes[label]
		mesh.rotation.x = wheel_spin
		pivot.rotation.y = steered if label in ["FL", "FR"] else 0.0


func physics_tick(throttle: float, steer: float, delta: float) -> void:
	drive(throttle, steer, delta)


## Recovery: place the truck back on a known safe point, stopped and level.
func recover_to(point: Vector3, new_heading: float = 0.0) -> void:
	speed = 0.0
	steered = 0.0
	velocity = Vector3.ZERO
	heading = new_heading
	global_position = point
	rotation = Vector3(0.0, heading, 0.0)


func near(point: Vector3, radius: float = 3.2) -> bool:
	return global_position.distance_to(point) <= radius


func state() -> Dictionary:
	return {"position": [global_position.x, global_position.z], "heading": heading,
		"speed": speed, "aboard": driver_aboard, "driven_metres": driven_metres,
		"cargo": cargo.size()}


func restore(state_data: Dictionary) -> void:
	var position_data: Array = state_data.get("position", [])
	if position_data.size() == 2:
		global_position = Vector3(float(position_data[0]), 0.0, float(position_data[1]))
	heading = float(state_data.get("heading", heading))
	rotation = Vector3(0.0, heading, 0.0)
	speed = 0.0
	driven_metres = float(state_data.get("driven_metres", 0.0))
	driver_aboard = bool(state_data.get("aboard", false))
