extends SceneTree
var failures := 0
class Host extends Node3D:
	var walker=Node3D.new()
func _initialize():
	run.call_deferred()
func check(ok: bool, label: String) -> bool:
	if ok:
		print("  ok ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return ok
func run():
	var host=Host.new()
	root.add_child(host)
	host.add_child(host.walker)
	var r=preload("res://james_open_world.gd").new()
	host.add_child(r)
	r.launch()
	r.boat.position=Vector3(-1000,.85,18)
	r.yaw=0.
	var dt=1./30.
	for goal in [Vector2(-1012,21),Vector2(-1082,18),Vector2(-1098,-23),Vector2(-1165,-74),Vector2(-1410,-128),Vector2(-1810,-148),Vector2(-2280,-162),Vector2(-2549,-164),Vector2(-2550,-94)]:
		var best=INF
		var stale=0
		for j in 9500:
			var p=Vector2(r.boat.position.x,r.boat.position.z)
			var diff=goal-p
			if diff.length()<3.8:break
			var heading=diff.normalized()*4.8-r.river_flow(p.x,p.y)
			var error=wrapf(atan2(heading.x,heading.y)-r.yaw,-PI,PI)
			r.advance(dt,1. if abs(error)<1. else .25,clampf(error*2.35,-1.,1.))
			if diff.length()<best-.1:
				best=diff.length()
				stale=0
			stale+=1
			if stale>190 or j==9499:
				print("Blocked ",p," toward ",goal)
				for obs in r.obstacles:
					if p.distance_to(Vector2(obs.x,obs.y))<14:print(obs)
				quit(1)
				return
		print("Paddle ",r.boat.position)
	if not r.near_any_shore(r.boat.position):
		print("Outside landing range")
		quit(1)
		return
	# Natural island beach landing checks with collision probes.
	await physics_frame
	var shore: Dictionary = r.landing_assessment(r, r.boat.position)
	if check(bool(shore.get("possible", false)), "island natural beach landing detected"):
		check(float(shore.land_height) >= 0.20, "island landing is dry above water")
		check(float(shore.normal_y) >= 0.74, "island landing slope is walkable")
		check(float(shore.distance) <= 16.0, "island landing is within reach")
		var water: float = r.level(float(shore.land_pos.x))
		check(float(shore.land_pos.y) >= water + 0.20, "island landing stays above water level")
	for spot in [Vector2(-2560,-94),Vector2(-2540,-94),Vector2(-2500,-70),Vector2(-2575,-90),Vector2(-2475,-88)]:
		r.boat.position=Vector3(spot.x,r.level(spot.x),spot.y)
		await physics_frame
		var near_shore: Dictionary = r.landing_assessment(r, r.boat.position)
		check(bool(near_shore.get("possible", false)), "island shoreline %s is landable" % str(spot))
	# No streamed city terrain in this standalone host: the old channel guard stays.
	r.approach_cache.clear()
	var guard_far: Dictionary = r.shore_limits_at(-1000.0)
	check(is_nan(float(guard_far.north)) and is_nan(float(guard_far.south)), "absent terrain keeps the approach guard west of the city")
	r.approach_cache.clear()
	var guard_isle: Dictionary = r.shore_limits_at(-2550.0)
	check(is_nan(float(guard_isle.north)) and is_nan(float(guard_isle.south)), "island reach without streamed collision keeps the approach guard")
	# Rocky shoreline with a runtime rock or pier footprint.
	r.boat.position=Vector3(-2550,r.level(-2550),-94)
	await physics_frame
	var clear: Dictionary = r.landing_assessment(r, r.boat.position)
	if bool(clear.get("possible", false)):
		var lp: Vector3 = clear.land_pos
		r.obstacles.append(Vector3(lp.x, lp.z, 14.0))
		var rocked: Dictionary = r.landing_assessment(r, r.boat.position)
		check(not bool(rocked.get("possible", false)), "rock or pier blocks island landing")
		check(str(rocked.get("reason", "")).contains("Rocks or pier"), "rock or pier reason is reported")
		r.obstacles.pop_back()
	# Inaccessible bank / no dry ground checks.
	for blocked in [Vector2(-2600,-120), Vector2(-2580,-100)]:
		r.boat.position=Vector3(blocked.x,r.level(blocked.x),blocked.y)
		await physics_frame
		var res: Dictionary = r.landing_assessment(r, r.boat.position)
		check(not bool(res.get("possible", false)), "blocked island shore %s is rejected" % str(blocked))
		check(not str(res.get("reason", "")).is_empty(), "blocked island shore gives a reason")
	# Repeated embark/disembark assessment and shoreline transition.
	r.boat.position=Vector3(-2550,r.level(-2550),-94)
	for i in 5:
		await physics_frame
		var cycle: Dictionary = r.landing_assessment(r, r.boat.position)
		check(bool(cycle.get("possible", false)), "island landing cycle %d" % (i + 1))
		r.boat.position=Vector3(-2500,r.level(-2500),-70)
		await physics_frame
		var away: Dictionary = r.landing_assessment(r, r.boat.position)
		check(bool(away.get("possible", false)), "island shoreline transition %d" % (i + 1))
		r.boat.position=Vector3(-2550,r.level(-2550),-94)
	r.boat.position=Vector3(-1000,.85,18)
	await physics_frame
	var unloaded: Dictionary = r.landing_assessment(r, r.boat.position)
	check(not bool(unloaded.get("possible", false)), "absent terrain is not landable")
	r.boat.position=Vector3(-2550,r.level(-2550),-94)
	await physics_frame
	var loaded: Dictionary = r.landing_assessment(r, r.boat.position)
	check(bool(loaded.get("possible", false)), "terrain availability restores landing")
	if failures > 0:
		print("BELLE PADDLE FAIL ", failures)
		quit(1)
		return
	print("BELLE PADDLE PASS")
	quit()
