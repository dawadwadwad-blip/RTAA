extends SceneTree
class Host extends Node3D:
	var walker=Node3D.new()
func _initialize():
	run.call_deferred()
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
	print("BELLE PADDLE PASS")
	quit()
