extends SceneTree
## godot --headless --fixed-fps 60 -s tools/verify_wilson_motion.gd

const PLAYER := preload("res://on_foot.gd")
const DT := 1.0 / 60.0
var failures := 0


func _initialize() -> void:
	check_motion.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func check_motion() -> void:
	for action in ["gas", "brake", "left", "right"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	root.add_child(ground)
	var player := PLAYER.new(preload("res://assets/ren/ren.glb"))
	root.add_child(player)
	var rig := player.rig
	for carrying in [false, true]:
		player.set_parcel(carrying)
		player.step_out(Vector3.ZERO, 0)
		for speed: float in [PLAYER.WALK_SPEED, PLAYER.MAX_SPEED, PLAYER.RUN_SPEED]:
			var walking := speed == PLAYER.WALK_SPEED
			var gap := 0.0
			var anchor := [Vector3.ZERO, Vector3.ZERO]
			var engaged := [false, false]
			var drift := 0.0
			var toe_drift := 0.0
			var toe_origin := [Vector3.ZERO, Vector3.ZERO]
			var toe_down := [false, false]
			var double_support := 0
			var contacts := 0
			var drop_sum := 0.0
			var knee_sum := 0.0
			var low := INF
			var high := -INF
			var cycles := 0.0
			var steps := 0
			var previous := 0.0
			var worst_error := 0.0
			var last_contact := false
			var foot_z := 0.0
			var origin := player.position.z
			var slip := 0.0
			var peak := 0.0
			for frame in 200:
				await physics_frame
				player.walk_direction(DT, Vector3.BACK, speed)
				if frame < 7:
					slip = maxf(slip, absf(rig.feet[0].global_position.z - origin))
					check(rig.feet[1].global_position.z >= player.position.z - 0.002, "First step moved backwards")
				if frame == 6:
					check(rig.feet[1].global_position.z > player.position.z + 0.055, "Slow first step")
				for shoe in rig.feet:
					peak = maxf(peak, shoe.global_position.y - 0.109)
				if frame >= 40:
					drop_sum += rig.rest.y - rig.pelvis.position.y
					low = minf(low, rig.pelvis.position.y)
					high = maxf(high, rig.pelvis.position.y)
					steps += int(rig.footfall)
					cycles += fposmod(rig.phase - previous, 1.0)
				previous = rig.phase
				if frame < 40:
					continue
				for i in 2:
					var t := fposmod(rig.phase + 0.5 * i, 1.0)
					var distance := t * rig.stride(speed)
					var planted := distance <= 0.42 or rig.stride(speed) - distance < 0.055
					var heel := rig.feet[i].to_global(Vector3(0, -0.108, -0.073))
					if planted and engaged[i]:
						drift = maxf(drift, Vector2(heel.x - anchor[i].x, heel.z - anchor[i].z).length())
					else:
						anchor[i] = heel
					engaged[i] = planted
					var rolling := distance > 0.42 and distance < 0.42 + rig._toe_distance(rig.stride(speed), rig.run)
					var tip := rig.feet[i].to_global(Vector3(0, -0.108, 0.184))
					if rolling and toe_down[i]:
						toe_drift = maxf(toe_drift, tip.distance_to(toe_origin[i]))
					else:
						toe_origin[i] = tip
					toe_down[i] = rolling
				if walking:
					var soles := 0
					var lowest := INF
					for shoe in rig.feet:
						var toe := shoe.to_global(Vector3(0,-0.108,0.184)).y
						var heel := shoe.to_global(Vector3(0,-0.108,-0.073)).y
						lowest = minf(lowest, minf(toe, heel))
						if minf(toe, heel) <= 0.01:
							soles += 1
					gap = maxf(gap, absf(lowest))
					if soles == 2:
						double_support += 1
				var contact := rig.phase < rig.stance_fraction(speed)
				var foot := rig.feet[0].global_position
				if contact:
					contacts += 1
					knee_sum += rig.knees[0].rotation_degrees.x
					worst_error = maxf(worst_error, absf(foot.y - 0.109))
					if last_contact:
						worst_error = maxf(worst_error, absf(foot.z - foot_z))
				foot_z = foot.z
				last_contact = contact
			var cadence := cycles * 2.0 / (160 * DT)
			print("heel drift=", drift, " toe drift=", toe_drift)
			check(toe_drift < 0.008, "Toe skating during push-off")
			check(drift < 0.001, "Heel slid across pavement")
			print("first step slip=", slip, " peak ankle lift=", peak)
			check(slip < 0.01, "First step slides")
			check(peak < (0.075 if speed == PLAYER.MAX_SPEED else 0.24), "High stepping")
			print("mean hip drop=", drop_sum / 160, " planted knee degrees=", knee_sum / maxi(contacts, 1))
			print("steps/s=", cadence, " hip travel=", high - low)
			print("speed=", speed, " samples=", contacts, " max contact error=", worst_error)
			check(absf(steps - cycles * 2.0) < 1.0, "Footfall timing")
			check(drop_sum / 160 < 0.036 and rig.rest.y - low < 0.05, "Crouched moving posture")
			check(knee_sum / maxi(contacts, 1) < (24.0 if speed == PLAYER.MAX_SPEED else 35.0), "Bent support knee")
			check(high - low < 0.055, "Excessive bounce")
			if walking:
				print("sole gap=", gap, " shared support frames=", double_support)
				check(gap < 0.012 and double_support >= 5, "Walk lost floor support")
				check(cadence > 2.1 and cadence < 2.6, "Walking cadence")
			else:
				check(cadence > 2.9 and cadence < (3.4 if speed == PLAYER.MAX_SPEED else 3.7), "Step cadence")
			check(contacts >= 10 and worst_error < 0.015, "Foot contact drift")
			check(is_equal_approx(rig.run, 1.0 if speed > 4 else 0.0), "Gait blend")
			var start := player.position.z
			for frame in 20:
				await physics_frame
				player.walk_direction(DT, Vector3.ZERO, PLAYER.MAX_SPEED)
			print("Stopping distance=", player.position.z - start)
			check(is_zero_approx(player.velocity.z) and player.position.z - start < (0.32 if speed == PLAYER.MAX_SPEED else 1.05), "Stop response")
		# Exercise planted feet on a bend and through a direction reversal.
		var error := 0.0
		var samples := 0
		var prior := [Vector3.ZERO, Vector3.ZERO]
		var was_flat := [false, false]
		for tick in 190:
			await physics_frame
			var direction := Vector3.BACK.rotated(Vector3.UP, tick * 0.012)
			if tick >= 150:
				direction = -direction
			player.walk_direction(DT, direction, PLAYER.WALK_SPEED)
			for i in 2:
				var shoe := rig.feet[i]
				check(shoe.global_transform.is_finite(), "Invalid pivot pose")
				var flat := fposmod(rig.phase + 0.5 * i, 1.0) < rig.stance_fraction(PLAYER.WALK_SPEED)
				if tick > 25 and tick < 150 and flat and was_flat[i]:
					error = maxf(error, shoe.global_position.distance_to(prior[i]))
					samples += 1
				prior[i] = shoe.global_position
				was_flat[i] = flat
		print("curve samples=", samples, " peak drift per frame=", error)
		check(samples > 40 and error < 0.008, "Curved walk contact")
		check(player.basis.z.dot(player.velocity.normalized()) > 0.95, "Reversal facing")
		player.velocity.y = PLAYER.JUMP_VELOCITY
		var apex := 0.0
		var absorbed := false
		for frame in 110:
			await physics_frame
			player.walk_direction(DT, Vector3.ZERO, PLAYER.MAX_SPEED)
			apex = maxf(apex, player.position.y)
			if frame == 10:
				check(rig.flight > 0.95 and rig.thighs[rig.lead].rotation.x < -0.7, "Jump knee")
			absorbed = absorbed or rig.landing > 0.1
		check(apex > 1.0 and absorbed and player.is_on_floor() and rig.flight == 0, "Jump recovery")
		player._rolling = true
		player._roll_dir = Vector3.BACK
		for frame in 35:
			await physics_frame
			player.walk(DT, Vector3.BACK)
			if frame == 14:
				check(rig.pelvis.basis.y.y < -0.9 and rig.knees[0].rotation.x > 2, "Roll tuck")
				check(not player.clipboard.visible and player.parcel.visible == carrying, "Cargo in roll")
		check(not player._rolling and rig.pelvis.basis.y.y > 0.99, "Upright after roll")
		check(player.clipboard.visible != carrying, "Clipboard restored")
		player.step_in()
		check(rig.motion == 0 and rig.flight == 0 and rig.pelvis.position == rig.rest, "Vehicle reset")
	print("Wilson movement failures=", failures)
	quit(1 if failures else 0)
