extends SceneTree
## Isolated selection: open the original cooked scene with additional streamed
## replacement scenes. Old shell remains intact until every resource is ready.
const OUT:="res://assets/ch_photo/"
const WORLD:="res://assets/rva_gis/pilot/richmond_free_drive.tscn"
var manifest:={}
var pending:={}
var active:={}
var elapsed:=[]
var timings:=[]
var stream
var driver
var args:=OS.get_cmdline_user_args()
var baseline:=args.has("--baseline")
var started:=Time.get_ticks_msec()
var frames:=0
var output:=ProjectSettings.globalize_path("res://").path_join("../../outputs/ch-photo-live").simplify_path()

func _initialize():
	start.call_deferred()

func start():
	if not baseline:
		manifest=JSON.parse_string(FileAccess.get_file_as_string(OUT+"manifest.json"))
		if manifest.is_empty() or manifest.cells.is_empty():
			push_error("Bake photographic chunks first.");quit(1);return
		for src in manifest.sources:
			if FileAccess.get_md5(src)!=manifest.sources[src]:
				push_error("GIS source changed. Run Bake-Church-Hill-Photo.cmd. "+src);quit(1);return
	var world=load(WORLD).instantiate()
	driver=world.get_node("FreeDrive")
	stream=world.get_node("GISLayers")
	# Approach the source panorama along the same surveyed road, tested via reset_spawn.
	driver.network.spawn_xz=[42.62,143.74]
	driver.network.spawn_direction_xz=[0.78,0.63]
	if args.has("--franklin02"):
		driver.network.spawn_xz=[117.40,204.01]
		driver.network.spawn_direction_xz=[0.78,0.63]
	if args.has("--franklin05"):
		driver.network.spawn_xz=[179.9,254.4]
		driver.network.spawn_direction_xz=[0.78,0.63]
	if args.has("--north2504"):
		driver.network.spawn_xz=[126.61,131.4]
		driver.network.spawn_direction_xz=[-0.63,0.78]
	if args.has("--franklin03"):
		driver.network.spawn_xz=[143.1,224.1]
		driver.network.spawn_direction_xz=[-0.78,-0.63]
	var corridor=args.has("--street26") or args.has("--north26") or args.has("--south26")
	if corridor:
		var spawn=[823.993,-576.794] if args.has("--street26") else ([1180.741,-1021.323] if args.has("--north26") else [504.302,-179.453])
		driver.network.spawn_xz=spawn
		driver.network.spawn_direction_xz=[.626,-.78]
	if args.has("--measure"):driver.campaign_path="user://ch_bake_unused.json"
	OS.set_environment("RVA_FACADE_MODE","procedural")
	if baseline:driver.set_meta("base_map_only",true)
	root.add_child(world)
	current_scene=world
	await driver.session_ready
	if not driver.initialized:
		push_error("Spawn failed.");quit(1);return
	if not baseline:
		if driver.facades:
			driver.facades.set_process_unhandled_key_input(false)
			if driver.facades.label:driver.facades.label.hide()
		active=driver.church_hill.active
		pending=driver.church_hill.pending
		timings=driver.church_hill.timings
	if not args.has("--measure"):return
	DirAccess.make_dir_recursive_absolute(output)
	var variant:="baseline" if baseline else "revised"
	if corridor:variant+="_"+("street26" if args.has("--street26") else ("north26" if args.has("--north26") else "south26"))
	if args.has("--franklin03"):variant+="_franklin03"
	if args.has("--north2504"):variant+="_north2504"
	if args.has("--franklin05"):variant+="_franklin05"
	if args.has("--franklin02"):variant+="_franklin02"
	while not pending.is_empty() and frames<600:
		frames+=1
		await process_frame
	if not baseline and (not active.size() or not pending.is_empty() or (corridor and not active.has("26th"))):
		push_error("No active revised scene");quit(1);return
	var ready_ms:=Time.get_ticks_msec()-started
	for i in 90:await process_frame
	var before:=Time.get_ticks_usec()
	for i in 180:
		await process_frame
		var now:=Time.get_ticks_usec()
		elapsed.append((now-before)*0.001)
		before=now
	elapsed.sort()
	var report:={"run":variant,"camera":"26th Street" if corridor else "Franklin batch 5" if args.has("--franklin05") else "North 25th batch 4" if args.has("--north2504") else "Franklin batch 3" if args.has("--franklin03") else "Franklin batch 2" if args.has("--franklin02") else "Factory street spawn","display":DisplayServer.get_name(),"size":str(root.size),"gpu":RenderingServer.get_video_adapter_name(),"session_ready_including_load_ms":ready_ms,"nearby_cells":active.size(),"frame_ms_median":elapsed[90],"frame_ms_p95":elapsed[170],"frames":elapsed,"chunk_loading":timings,"static_memory_bytes":OS.get_static_memory_usage(),"video_memory_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"position":str(driver.body.global_position)}
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join(variant+".png"))
	else:variant+="_headless"
	var failures:=[]
	if not baseline:
		# Check each convex piece within the actual physics space from above.
		# A hit on the original shell above our replacement is a failed swap.
		await physics_frame
		var space:=root.world_3d.direct_space_state
		var physical_tests:=0
		var chunks:=0
		var lod_counts:=[0,0,0]
		var paths=manifest.cells.keys()
		if active.has("26th"):paths.append("26th")
		for path in paths:
			if not active.has(path):
				if stream.resident_layer(path):failures.append("No replacement in resident "+path)
				continue
			for chunk in active[path].get_children():
				chunks+=1
				var visible_count:=0
				for i in 3:
					if chunk.get_node("LOD%d"%i).visible:
						lod_counts[i]+=1
						visible_count+=1
				if visible_count!=1:failures.append("LOD count incorrect "+str(chunk.name))
				var body=chunk.get_node("Footprints")
				for shape in body.get_children():
					var center:=Vector3.ZERO
					# Bake writes bottom/top vertex pairs. The height at a triangle's
					# centroid is the mean of the three roof heights, not the ridge.
					var points:PackedVector3Array=shape.shape.points
					var valid:=points.size()>=6 and points.size()%2==0
					if valid:
						for j in range(0,points.size(),2):
							var low:=points[j]
							var high:=points[j+1]
							if low.x!=high.x or low.z!=high.z or low.y>=high.y:
								valid=false
								break
							center+=shape.global_transform*high
					if not valid:
						failures.append("Malformed roof prism "+str(chunk.name))
						continue
					center/=float(points.size()/2)
					var top:=center.y
					var ray:=PhysicsRayQueryParameters3D.create(center+Vector3.UP*25,center-Vector3.UP)
					var hit:=space.intersect_ray(ray)
					physical_tests+=1
					if hit.is_empty() or hit.collider!=body or absf(hit.position.y-top)>0.05:
						failures.append("Unexpected roof collision "+str(chunk.name)+" "+str(center)+" found "+str(hit.get("position")))
		if corridor:
			var track=JSON.parse_string(FileAccess.get_file_as_string(output.path_join("../../data/ch_26_track.json").simplify_path()))
			var missing=[]
			for i in range(242,track.size()-1):
				var v=track[i][6]
				var road=driver.road_height(Vector3(v[0],0,v[2]))
				if not is_finite(road) or absf(road-v[1])>.65:missing.append(i)
			report["road_gaps"]=missing
			if missing.size():failures.append("Missing 26th road support")
		report["validation"]={"chunks":chunks,"visible_lods":lod_counts,"roof_rays":physical_tests,"failures":failures}
	var f:=FileAccess.open(output.path_join(variant+".json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  "));f.close()
	report.erase("frames")
	print("CH_PHOTO_TEST ",report)
	world.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
