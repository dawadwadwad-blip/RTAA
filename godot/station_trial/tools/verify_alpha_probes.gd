extends "res://tools/verify_free_drive.gd"
func verify():
	world=load(SCENE).instantiate()
	root.add_child(world)
	driver=world.get_node("FreeDrive")
	stream=world.get_node("GISLayers")
	await ticks(14)
	driver.set_physics_process(false)
	stream.set_process(false)
	var groups={}
	var points=world.get_meta("free_drive_probes")
	for i in points.size():
		var a=points[i]
		var key=Vector2i(floori(a[0]/380.),floori(a[2]/380.))
		if not groups.has(key):groups[key]=[]
		groups[key].append(i)
	var bad=[]
	var done=0
	stream.load_radius_m=300.
	stream.unload_margin_m=25.
	for k in groups:
		stream.load_now(Vector3(k.x*380.+190.,0,k.y*380.+190.))
		await ticks(2)
		for i in groups[k]:
			var p=points[i]
			var at=Vector3(p[0],p[1],p[2])
			var y=driver.road_height(at)
			if (not is_finite(y) or absf(y-at.y)>0.025) and not matches_resurfaced_probe(at,y):bad.append([i,p,y])
		done+=1
		if done%25==0: print("Groups ",done,"/",groups.size()," mismatches ",bad.size())
	var file=FileAccess.open("res://outputs/probes.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(bad))
	file.close()
	print("OVERLAYS ",overlay_probes," PROBES ",points.size()," mismatches ",bad.size())
	quit(int(not bad.is_empty()))
