extends SceneTree

class Host extends Node3D:
	var walker=Node3D.new()

var failures=0

func check(ok:bool,label:String):
	if not ok:
		failures+=1
		push_error(label)

func _initialize():
	run.call_deferred()

func check_currents(r):
	var bar=Vector3(0,0,3)
	var axis=Vector2.RIGHT
	var center=axis+r.bar_delta(Vector2(7,0),bar,axis,1.)
	check(center.x<0.,"No return current in sheltered wake")
	var left=r.bar_delta(Vector2(10,-2),bar,axis,1.)
	var right=r.bar_delta(Vector2(10,2),bar,axis,1.)
	check(left.y>0. and right.y<0. and is_equal_approx(left.x,right.x),"Unbalanced eddy pair")
	check(r.bar_delta(Vector2(40,0),bar,axis,1.)==Vector2.ZERO,"Unbounded wake")
	var arrays=r.get_node("JamesSandAndGravel").mesh.surface_get_arrays(0)
	var points=arrays[Mesh.ARRAY_VERTEX]
	var currents=arrays[Mesh.ARRAY_TEX_UV2]
	check(currents!=null and currents.size()==points.size(),"Missing flow field")
	if currents==null:return
	var worst=0.
	for i in range(0,points.size(),83):
		var pos=points[i]
		worst=maxf(worst,currents[i].distance_to(r.river_flow(pos.x,pos.z)))
	print("Max sampled render versus physics current error (m/s) ",worst)
	check(worst<.002,"Surface flow differs from kayak current")

func run():
	var host=Host.new()
	root.add_child(host)
	host.add_child(host.walker)
	var camera=Camera3D.new()
	host.add_child(camera)
	camera.position=Vector3(-995,3,22)
	camera.make_current()
	var last=Vector3.ZERO
	for hz in [30,60,120]:
		var r=preload("res://james_open_world.gd").new()
		host.add_child(r)
		if hz==30:check_currents(r)
		r.render_for_test=true
		r._process(0.)
		var g=r.habitat
		check(g.grass_batches>40 and g.schools.size()==27 and g.swimmers.size()==12 and g.flock.size()==15 and g.pods.size()==7,"Missing habitat")
		r.afloat=true
		r.boat.position=g.swimmers[0][0].position
		g.animate(r,camera.position,0.)
		check(g.swimmers[0][0].position.y<r.level(r.boat.position.x)-.3,"Otter dive")
		r.boat.position=Vector3(-990,.85,55)
		r.yaw=0.
		for i in 4*hz:r.advance(1./hz,0.,0.)
		check(r.boat.position.x>-990 and r.water_mat.get_shader_parameter("boat_speed")<.35,"Current drift")
		var peak=0.
		for i in 4*hz:
			r.advance(1./hz,1.,.28 if i<hz else 0.)
			peak=maxf(peak,absf(r.heave))
		var p=r.boat.position
		print(hz," Hz end ",p," peak heave ",peak)
		check(p.is_finite() and p.z>65 and r.yaw>.1 and peak>.001 and peak<.22,"Paddling and buoyancy")
		check(r.water_mat.get_shader_parameter("boat_speed")>2.8,"Paddle wake")
		if hz>30:check(last.distance_to(p)<.35,"Frame rate divergence")
		last=p
		r.pack.free()
		r.free()
	print("RIVER GARDEN ", "PASS" if failures==0 else "FAIL")
	quit(int(failures>0))
