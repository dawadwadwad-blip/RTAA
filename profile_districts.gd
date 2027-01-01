extends SceneTree
# Controlled rendered sweeps, not vehicle-physics tests.
var rows:Array=[]
var attaches:Array=[]
var active:=""
func _initialize()->void:
	run.call_deferred()
func attached(path:String,kind:String,us:int)->void:
	attaches.append([active,rows.size(),path,kind,us])
func run()->void:
	var city:Node=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(city)
	var d:Node=city.get_node("FreeDrive")
	while not d.deferred_ready:await process_frame
	d.set_physics_process(false)
	var stream:Node=d.survey_stream
	if stream.has_signal("cell_attached"):stream.cell_attached.connect(attached)
	var paths:Dictionary={}
	var config:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/richmond_expanded_traffic.json"))
	for r in config.routes:paths[r.id]=r.waypoints_xz
	paths["James"]=[[-1000,18],[-1082,18],[-1098,-23],[-1165,-74]]
	paths["Belle"]=[[-2280,-162],[-2549,-164],[-2550,-94]]
	var cam:=Camera3D.new()
	city.add_child(cam)
	cam.current=true
	cam.far=2500
	for label in ["ch_sb_broad_wb","sb_main_wb","dt_broad_wb","James","Belle"]:
		var water:bool=label in ["James","Belle"]
		var curve:=Curve2D.new()
		for p in paths[label]:curve.add_point(Vector2(p[0],p[1]))
		var length:=curve.get_baked_length()
		var first:=curve.sample_baked(0)
		active=label+" preload"
		var start:=Vector3(first.x,25,first.y)
		var load_start:=Time.get_ticks_usec()
		stream.load_now(start)
		print("LOAD ",label," ",(Time.get_ticks_usec()-load_start)/1000.0)
		var y:=1.0 if water else 25.0
		var misses:=0
		var dist:=0.0
		var prev:=Time.get_ticks_usec()
		for i in range(-15,10000):
			if i==0: active=label
			var p:=curve.sample_baked(dist)
			var dir:Vector2=(curve.sample_baked(minf(length,dist+2))-p).normalized()
			if not water:
				var h:float=d.road_height(Vector3(p.x,y,p.y))
				if is_finite(h):y=h
				else:misses+=1
			var at:=Vector3(p.x,y+0.85,p.y)
			var forward:=Vector3(dir.x,0,dir.y)
			d.body.global_position=at
			d.body.rotation.y=atan2(dir.x,dir.y)
			stream.set_focus(at)
			cam.look_at_from_position(at-forward*7+Vector3.UP*4,at+forward*10,Vector3.UP)
			var tick:=Time.get_ticks_usec()
			if not water and d.traffic!=null:d.traffic.update_traffic(1.0/60,d,at)
			var traffic_us:=Time.get_ticks_usec()-tick
			await process_frame
			var now:=Time.get_ticks_usec()
			var ms:=(now-prev)/1000.0
			prev=now
			if i<0:continue
			rows.append([ms,label,OS.get_static_memory_usage(),Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),traffic_us,dist,stream.pending_visual_jobs()])
			dist+=0.4
			if dist>=length:break
		print("SWEEP ",label," ",root.size," m=",dist," misses=",misses," failed=",stream.metrics().failed)
		for item in [["sweeps",rows],["attaches",attaches]]:
			var f:=FileAccess.open(OS.get_environment("APPDATA").path_join(item[0]+".json"),FileAccess.WRITE)
			f.store_string(JSON.stringify(item[1]))
			f.close()
	quit()
