extends RefCounted
## Local +Z is forward. The GLB consists of rigid meshes parented at each joint.
## Sample the authored clips first, then solve the limbs once per physics tick.

var pelvis: Node3D
var chest: Node3D
var head: Node3D
var thighs: Array[Node3D] = []
var knees: Array[Node3D] = []
var feet: Array[Node3D] = []
var arms: Array[Node3D] = []
var elbows: Array[Node3D] = []
var parts: Array[Node]
var neutral: Array[Transform3D] = []
var entry_pose: Array[Transform3D] = []
var entry_height := 0.0
var rest: Vector3
# World positions of each shoe's flat ankle reference, independent of hip sway.
var planted := [false, false]
var residual := [Vector3.ZERO, Vector3.ZERO]
var anchors := [Vector3.ZERO, Vector3.ZERO]
var headings := [Basis.IDENTITY, Basis.IDENTITY]
var phase := 0.0
var pose_speed := 0.0
var first_step := false
var launch_distance := -1.0
var footfall := false
var heel_pending := false
var motion := 0.0
var run := 0.0
var flight := 0.0
var landing := 0.0
var lead := 0
var falling_speed := 0.0


func _init(model: Node3D) -> void:
	pelvis = model.find_child("Pelvis", true, false)
	rest = pelvis.position
	chest = pelvis.get_node("Shirt")
	head = chest.get_node("Head")
	for side in ["R", "L"]:
		thighs.append(pelvis.get_node("Thigh" + side))
		knees.append(thighs.back().get_node("Shin" + side))
		feet.append(knees.back().get_node("Shoe" + side))
		arms.append(chest.get_node("Sleeve" + side))
		elbows.append(arms.back().get_node("Forearm" + side))
	parts = pelvis.find_children("*", "MeshInstance3D", true, false)
	for part in parts:
		neutral.append(part.transform)


func reset() -> void:
	planted.fill(false)
	residual.fill(Vector3.ZERO)
	entry_pose.clear()
	first_step = false
	for i in parts.size():
		parts[i].transform = neutral[i]
	phase = 0.0
	pose_speed = 0.0
	launch_distance = -1.0
	footfall = false
	heel_pending = false
	motion = 0.0
	run = 0.0
	flight = 0.0
	landing = 0.0
	falling_speed = 0.0
	pelvis.position = rest
	pelvis.rotation = Vector3.ZERO


func update(dt: float, speed: float, grounded: bool, vertical: float, carrying: bool) -> void:
	# Keep phase continuous through walk/run transitions and freeze it in flight.
	footfall = false
	var impact := 0.0
	if grounded:
		impact = clampf(falling_speed / 6.0, 0.0, 1.0)
		falling_speed = 0.0
	else:
		launch_distance = -1.0
		if flight == 0.0:
			lead = 0 if cos(TAU * phase) >= 0 else 1
		falling_speed = maxf(falling_speed, -vertical)
	flight = move_toward(flight, 0.0 if grounded else 1.0, dt * 9.0)
	landing = 0.24 * impact if impact > 0.0 else maxf(0.0, landing - dt)
	var absorb := sin(PI * landing / 0.24)
	if grounded:
		speed = minf(speed, 7.0)
		# Retain the stride shape through braking while advancing by actual travel.
		pose_speed = maxf(speed, pose_speed - 10.0 * dt) if motion > 0.0 else speed
		if motion == 0.0 and speed > 0.18 and flight == 0.0:
			# Start with both feet under the hips, one bearing weight.
			first_step = true
			heel_pending = false
			launch_distance = 0.0
			phase = stance_fraction(speed) * 0.5
		motion = move_toward(motion, smoothstep(0.18, 0.85, speed), dt * 8.0)
		run = move_toward(run, smoothstep(3.85, 5.8, pose_speed), dt * 6.0)
		if speed <= 0.18:
			launch_distance = -1.0
		else:
			var previous := phase
			if launch_distance >= 0.0:
				# Keep the support foot fixed as stride length grows during acceleration.
				launch_distance += dt * speed
				phase = stance_fraction(speed) * 0.5 + launch_distance / stride(speed)
				if phase >= stance_fraction(speed):
					launch_distance = -1.0
			else:
				phase = fposmod(phase + dt * speed / stride(pose_speed), 1.0)
			# Trigger sound on the heel, before the shoe settles flat.
			var flat := (previous < 0.5) != (phase < 0.5)
			var heel_zone := fposmod(phase, 0.5) >= 0.5 - 0.055 / stride(pose_speed)
			footfall = (heel_zone or flat) and not heel_pending
			heel_pending = heel_zone
			if flat:
				first_step = false
	if motion == 0 and flight == 0 and absorb == 0:
		planted.fill(false)
		residual.fill(Vector3.ZERO)
		pelvis.rotation = Vector3.ZERO
		pelvis.position = rest
		for i in 2:
			thighs[i].rotation = Vector3.ZERO
			knees[i].rotation = Vector3.ZERO
			feet[i].rotation = Vector3.ZERO
			if not carrying:
				arms[i].rotation = Vector3.ZERO
				elbows[i].rotation_degrees = Vector3(-4, 0, 0)
		return

	speed = pose_speed
	var walk := 1.0 - smoothstep(1.75, 3.55, speed)
	var cycle := TAU * phase
	var contact := stance_fraction(speed)
	var travel := 1.0 if launch_distance >= 0.0 else motion
	var span := stride(speed) * contact * 0.5 * travel
	var wave := cos(cycle + lerpf(0.08, 0.34, walk))
	var sway := cos(cycle - PI * contact) * motion * (1.0 - flight)
	pelvis.position = rest
	pelvis.position.x -= lerpf(0.009, 0.022, walk) * sway
	var twist := deg_to_rad(5.0 * wave * motion * (1.0 - flight))
	pelvis.rotation = Vector3(0, twist, 0)
	# One smooth rise per step. A walker stands tallest over the planted
	# ankle, while a runner extends during flight. Allow for leg reach.
	var support := fposmod(phase, 0.5)
	var reach := span * (1.0 - 2.0 * support / contact)
	var midstance := 0.5 + 0.5 * cos(2.0 * TAU * (support - contact * 0.5))
	var drop := lerpf(0.041 - 0.025 * pow(midstance, 4), 0.011 + 0.031 * midstance, run)
	drop = lerpf(drop, 0.043 - 0.025 * midstance, walk)
	if support <= contact:
		drop = maxf(drop, 0.716 - sqrt(maxf(0, 0.712 * 0.712 - reach * reach)))
	pelvis.position.y -= drop * motion * (1.0 - flight) + 0.105 * absorb
	var lean := (5.0 - 3.5 * walk + 5.0 * run) * motion + 13.0 * absorb
	chest.rotation_degrees = Vector3(lerpf(lean, 10.0, flight), -rad_to_deg(twist) - cos(cycle - 0.14) * motion * 4.0, -1.2 * sway)
	head.rotation_degrees = -(chest.rotation_degrees + pelvis.rotation_degrees) * 0.8

	var rise := smoothstep(-5.0, 4.0, vertical)
	for i in 2:
		var t := fposmod(phase + i * 0.5, 1.0)
		var side := 1.0 if i == 0 else -1.0
		var front := i == lead
		var z := span * (1.0 - 2.0 * t / contact)
		var height := 0.0
		var pitch := 0.0
		# Roll on the shoe ends. The ankle moves even while the toe is fixed.
		if t > contact:
			var path := _rollover(t, contact, stride(speed), run)
			z = path.x * travel
			height = path.y * motion
			pitch = path.z * motion
			if first_step and i == 1:
				# From parallel feet, skip the backswing of a full stride.
				var u := clampf((phase - contact * 0.5) / (0.5 - contact * 0.5), 0.0, 1.0)
				var blend := smoothstep(0.0, 0.84, u)
				z = lerpf(0.25 * sin(PI * u), z, blend)
				height = lerpf(0.038 * sin(PI * u), height, blend)
				pitch = lerpf(0.0, pitch, blend)
			var clearance := pelvis.position.y + thighs[i].position.y - 0.109
			height = maxf(height, clearance - sqrt(maxf(0.0, 0.711 * 0.711 - z * z)))
		# Reach down before touchdown. Leave the trailing heel high on ascent.
		z = lerpf(z, (0.12 + 0.17 * rise) if front else -0.24 * rise, flight)
		height = lerpf(height, (0.06 + 0.26 * rise) if front else 0.25 * rise, flight)
		pitch = lerpf(pitch, 8.0 if front else 48.0 * rise, flight)
		var length := stride(speed)
		var distance := t * length
		var toe_end := 0.42 + _toe_distance(length, run)
		var on_sole := distance <= toe_end or length - distance <= 0.055
		if first_step and i == 1 and t < 0.9:
			on_sole = false
		var lock := grounded and on_sole and flight == 0.0 and speed > 0.18 and motion > 0.0
		_place_leg(i, side, z, height, pitch, lock, dt)
		if not carrying:
			var pump := cos(cycle - 0.09) * side * motion
			var shoulder := pump * lerpf(24.0 - 8.0 * walk, 43.0, run) + 9.0 * run
			shoulder = lerpf(shoulder, (48.0 if front else -56.0) * rise, flight)
			var spread := 5.0 + flight * (30.0 - 20.0 * rise)
			arms[i].rotation_degrees = Vector3(shoulder - lean * 0.45, 0, -side * spread)
			elbows[i].rotation_degrees = Vector3(-5 - motion * (30 - 24 * walk) - run * 38 + cos(cycle - 0.48) * side * motion * 7 - flight * (1 - run) * 35, 0, 0)


# Ankle forward displacement, elevation, and shoe pitch in degrees.
# Shoe geometry relative to its joint is 184 mm to toe and 73 mm to heel.
func _pivot(distance: float, angle: float, tip: float) -> Vector3:
	var a := deg_to_rad(angle)
	return Vector3(distance + tip * (1.0 - cos(a)) + 0.108 * sin(a),
		tip * sin(a) + 0.108 * (cos(a) - 1.0), angle)


func _toe_distance(length: float, sprint: float) -> float:
	return lerpf(0.215, 0.128, smoothstep(1.36, 2.4, length)) + 0.08 * sprint


func _rollover(t: float, contact: float, length: float, sprint: float) -> Vector3:
	var jog := smoothstep(1.36, 2.4, length)
	var toe := _toe_distance(length, sprint)
	var heel := 0.055
	var angle := lerpf(43.0, 21.0, jog) + 20.0 * sprint
	var d := (t - contact) * length
	var remaining := (1.0 - t) * length
	if d < toe:
		return _pivot(-0.21 - d, angle * pow(d / toe, 1.35), 0.184)
	if remaining < heel:
		return _pivot(0.21 + remaining, -10.0 * remaining / heel, -0.073)
	var start := _pivot(-0.21 - toe, angle, 0.184)
	var finish := _pivot(0.21 + heel, -10.0, -0.073)
	var u := (d - toe) / (length - 0.42 - toe - heel)
	var arc := sin(PI * u)
	# Let the trailing leg extend before bringing the knee through.
	var recovery := smoothstep(0.16 * jog, 1.0, u)
	var pose := start.lerp(finish, recovery)
	pose.x -= 0.055 * jog * sin(PI * minf(1.0, u / 0.72))
	pose.x -= arc * (0.045 + sprint * 0.095) * (1.0 - u)
	pose.x += 0.055 * sin(PI * pow(u, 4))
	pose.y = lerpf(start.y, finish.y, smoothstep(0.08, 0.72, u))
	pose.y += arc * (0.016 + sprint * 0.131) + lerpf(0.024, 0.007, jog) * sin(PI * pow(u, 3))
	pose.z = lerpf(angle, -10.0, smoothstep(0.05, 0.79, u)) + sprint * 19.0 * arc
	return pose


func stride(speed: float) -> float:
	# Distance per two steps. Keep cadence increasing through the gait change.
	var jog := lerpf(1.1 + speed * 0.34, 1.35 + speed * 0.38, run)
	return lerpf(0.76 + speed * 0.34, jog, smoothstep(1.75, 3.55, speed))


func stance_fraction(speed: float) -> float:
	# Limit planted travel to leg reach while lengthening the recovery arc.
	return minf(0.5, 0.42 / stride(speed))


func _place_leg(i: int, side: float, z: float, height: float, pitch: float,
		lock: bool, dt: float) -> void:
	var frame := pelvis.get_parent_node_3d().global_transform
	var heading := Basis(Vector3.UP, -side * 0.045 * motion)
	var target := Vector3(-side * (0.132 - 0.035 * motion), 0.109 + height, z)
	if lock:
		# Roll about the ground contact, keeping its direction through a turn.
		var tip := 0.184 if pitch > 0.0 else -0.073
		var pivot := Vector3(0, -0.108, tip)
		var offset := pivot - Basis(Vector3.RIGHT, deg_to_rad(pitch)) * pivot
		var flat := target - heading * offset
		if not planted[i]:
			anchors[i] = frame * flat
			headings[i] = frame.basis * heading
		var fixed: Vector3 = frame.affine_inverse() * anchors[i]
		var correction := Vector2(fixed.x - flat.x, fixed.z - flat.z)
		# Release rather than dragging the leg across the body on a sharp pivot.
		if correction.length() < 0.115 and frame.basis.z.dot(headings[i].z) > 0.84:
			heading = frame.basis.inverse() * headings[i]
			var pinned := Vector3(fixed.x, flat.y, fixed.z) + heading * offset
			residual[i] = pinned - target
			target = pinned
		else:
			lock = false
	if not lock:
		residual[i] = residual[i].move_toward(Vector3.ZERO, 0.85 * dt)
		target += residual[i]
	planted[i] = lock
	# Resolve lateral placement separately so the knee still bends forward.
	var delta := target - pelvis.position - pelvis.basis * thighs[i].position
	var lateral := knees[i].position.x + feet[i].position.x
	var down := sqrt(maxf(0.0001, delta.x * delta.x + delta.y * delta.y - lateral * lateral))
	var roll_angle := atan2(delta.x, -delta.y) - atan2(lateral, down)
	var upper := Vector2(knees[i].position.y, knees[i].position.z)
	var lower := Vector2(feet[i].position.y, feet[i].position.z)
	var a := upper.length()
	var b := lower.length()
	var radius := clampf(Vector2(down, delta.z).length(), 0.001, a + b)
	var flex := acos(clampf((radius * radius - a * a - b * b) / (2 * a * b), -1.0, 1.0))
	var hip := -atan2(delta.z, down) - atan2(b * sin(flex), a + b * cos(flex))
	var upper_rest := atan2(-upper.y, -upper.x)
	var lower_rest := atan2(-lower.y, -lower.x)
	thighs[i].basis = pelvis.basis.inverse() * Basis(Vector3.BACK, roll_angle) * Basis(Vector3.RIGHT, hip - upper_rest)
	knees[i].rotation = Vector3(flex + upper_rest - lower_rest, 0, 0)
	feet[i].basis = knees[i].global_basis.inverse() * frame.basis * heading * Basis(Vector3.RIGHT, deg_to_rad(pitch))


func begin_roll() -> void:
	entry_height = pelvis.position.y
	entry_pose.clear()
	for part in parts:
		entry_pose.append(part.transform)


func roll(u: float, carrying: bool) -> void:
	var tuck := smoothstep(0, 0.24, u) * (1.0 - smoothstep(0.72, 1.0, u))
	var angle := TAU * smoothstep(0.10, 0.91, u)
	pelvis.position = rest
	pelvis.rotation = Vector3(angle, 0, 0)
	chest.rotation_degrees = Vector3(68, 0, 13) * tuck
	head.rotation_degrees = Vector3(41, 0, 0) * tuck
	for i in 2:
		var side := 1 if i == 0 else -1
		thighs[i].rotation_degrees = Vector3(-116 + side * 7, 0, -side * 12) * tuck
		knees[i].rotation_degrees = Vector3(143, 0, 0) * tuck
		feet[i].rotation_degrees = Vector3(12, 0, 0) * tuck
		if not carrying:
			arms[i].rotation_degrees = Vector3(-58, 0, -side * 15) * tuck
			elbows[i].rotation_degrees = Vector3(-88, 0, 0) * tuck
	var blend := smoothstep(0, 0.16, u)
	if blend < 1.0 and not entry_pose.is_empty():
		for i in parts.size():
			parts[i].transform = entry_pose[i].interpolate_with(parts[i].transform, blend)
	# Support the curled figure on its changing silhouette, not a fixed pivot.
	var bottom := INF
	var local := pelvis.get_parent_node_3d().global_transform.affine_inverse()
	for part: MeshInstance3D in parts:
		if part.visible:
			var bounds: AABB = (local * part.global_transform) * part.get_aabb()
			bottom = minf(bottom, bounds.position.y)
	pelvis.position.y = lerpf(entry_height, rest.y - bottom, blend)

