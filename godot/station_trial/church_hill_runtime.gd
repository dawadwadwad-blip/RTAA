extends Node
## The normal game and comparison launcher share a single reconstruction layer.
const HitchProbe := preload("res://tools/hitch_probe.gd")
const OUT := "res://assets/ch_photo/"
var manifest := {}
var pending := {}
var active := {}
var timings := []
var stream
var driver
var frames := 0

func install(owner_driver: Node) -> void:
	driver = owner_driver
	stream = driver.survey_stream
	if not FileAccess.file_exists(OUT+"manifest.json"):
		push_warning("Church Hill bake missing. Run Bake-Church-Hill-Photo.cmd.")
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(OUT+"manifest.json"))
	if not data is Dictionary or not data.has("cells"):
		push_warning("Unreadable Church Hill manifest.")
		return
	manifest = data
	# The independent road stays available even when a source building changes.
	if ResourceLoader.exists(OUT+"street26_surface.scn"):
		add_child(load(OUT+"street26_surface.scn").instantiate())
	else:
		push_warning("Missing 26th Street road surface.")
	var extra := Node3D.new()
	extra.name = "North26Buildings"
	add_child(extra)
	for path in manifest.get("extension", []):
		if ResourceLoader.exists(path):
			extra.add_child(load(path).instantiate())
		else:
			push_warning("Missing extension chunk "+path)
	if extra.get_child_count():
		active["26th"] = extra
	for path in manifest.cells.keys():
		var resolved = manifest.cells[path].resolved
		for src in [path,resolved]:
			if manifest.sources.has(src) and FileAccess.get_md5(src)!=manifest.sources[src]:
				push_warning("Changed building cell. Retaining original "+path)
				manifest.cells.erase(path)
				break
	# Begin asynchronous building swaps after vehicle, river and mission setup.
	driver.session_ready.connect(start_cells, CONNECT_ONE_SHOT)

func start_cells() -> void:
	stream.cell_ready.connect(request)
	for path in stream.loaded_paths():
		request(path,stream.resident_layer(path))
	print("CHURCH_HILL_RUNTIME road=",has_node("North26Surface")," extension=",get_node("North26Buildings").get_child_count()," cells=",manifest.cells.size())

func _process(_delta: float) -> void:
	update()

func _exit_tree() -> void:
	for queue in pending.values():
		if queue.has("group"):queue.group.free()
	pending.clear()

func request(path:String,_layer:Node):
	if not manifest.cells.has(path) or pending.has(path):return
	var record:Dictionary=manifest.cells[path]
	if stream._source(path)!=record.resolved:
		push_warning("GIS cache changed. Retaining original buildings. Rebuild "+path);return
	var sources:Array=[record.cut]+record.chunks
	# The headless renderer cannot create mesh RIDs safely on worker threads.
	if DisplayServer.get_name()=="headless":
		var pack:=[]
		for src in sources:pack.append(load(src))
		if pack.has(null):
			push_error("Missing photo cell "+path)
			return
		var group:=Node3D.new()
		group.name="PhotoReconstruction"
		var now:=Time.get_ticks_usec()
		pending[path]={"sources":sources,"start":now,"loaded":now,"stages":[],"pack":pack,"group":group}
		return
	for src in sources:
		if ResourceLoader.load_threaded_request(src,"PackedScene")!=OK:
			push_error("Keeping original cell. Failed to queue "+src);return
	pending[path]={"sources":sources,"start":Time.get_ticks_usec(),"stages":[]}

func update():
	var _probe_t:=Time.get_ticks_usec() if HitchProbe.enabled else 0
	frames+=1
	for path in pending.keys():
		var queue:Dictionary=pending[path]
		if not queue.has("pack"):
			var waiting:=false
			for src in queue.sources:
				if ResourceLoader.load_threaded_get_status(src)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:waiting=true
			if waiting:continue
			var pack:=[]
			for src in queue.sources:pack.append(ResourceLoader.load_threaded_get(src))
			if pack.has(null):
				pending.erase(path);continue
			queue.pack=pack
			queue.loaded=Time.get_ticks_usec()
			queue.group=Node3D.new()
			queue.group.name="PhotoReconstruction"
		var layer=stream.resident_layer(path)
		var group:Node3D=queue.group
		if not layer:
			group.free();pending.erase(path);continue
		# Instantiate one chunk per frame off tree. Keep original visuals and
		# collision intact until the entire cell can switch atomically.
		var begin:=Time.get_ticks_usec()
		var index:=group.get_child_count()+1
		if index<queue.pack.size():
			group.add_child(queue.pack[index].instantiate())
			queue.stages.append((Time.get_ticks_usec()-begin)*0.001)
			if HitchProbe.enabled:
				HitchProbe.note("photo.chunk_instantiate",Time.get_ticks_usec()-begin)
			break
		pending.erase(path)
		var swap_begin:=Time.get_ticks_usec()
		var cut:Node3D=queue.pack[0].instantiate()
		if HitchProbe.enabled:
			HitchProbe.note("photo.cut_instantiate",Time.get_ticks_usec()-swap_begin)
		var carrier:=cut.get_node("Cut")
		var node=layer.get_node_or_null(carrier.get_meta("target"))
		var collider=layer.get_node_or_null(carrier.get_meta("collider"))
		if not node or not collider or not node.mesh or node.mesh.surface_get_array_len(0)!=carrier.get_meta("source_vertices"):
			push_error("Source mismatch. Keeping original "+path);cut.free();group.free();continue
		node.mesh=carrier.mesh
		collider.shape=carrier.get_meta("shape")
		if carrier.has_meta("signs"):
			var signs=layer.get_node_or_null(carrier.get_meta("signs"))
			if signs:signs.mesh=carrier.get_meta("sign_mesh")
		for detail in carrier.get_children():
			var target=layer.get_node_or_null(detail.get_meta("target"))
			if target:target.multimesh=detail.multimesh
		cut.free()
		group.transform=layer.global_transform.affine_inverse()
		layer.add_child(group)
		# Suppress legacy street overlays only while their replacements are live.
		for id in ["CH-751156322","CH-1506312151"]:
			if manifest.sites.get(id,{}).get("path","")!=path:continue
			var legacy=stream.get_node_or_null("2600 East Grace Street" if id=="CH-751156322" else "2518 East Grace Street")
			if legacy and legacy.visible:
				legacy.hide()
				group.tree_exiting.connect(func():
					if is_instance_valid(legacy):legacy.show()
				,CONNECT_ONE_SHOT)
		active[path]=group
		timings.append({"path":path,"chunks":group.get_child_count(),"async_wait_ms":(queue.loaded-queue.start)*0.001,"prepare_frames_ms":queue.stages,"attach_ms":(Time.get_ticks_usec()-begin)*0.001,"total_ms":(Time.get_ticks_usec()-queue.start)*0.001})
		if HitchProbe.enabled:
			HitchProbe.note("photo.swap_attach",Time.get_ticks_usec()-swap_begin)
			HitchProbe.event("photo_active",{"path":path,"chunks":group.get_child_count(),"swap_ms":snappedf((Time.get_ticks_usec()-swap_begin)*0.001,0.01)})
		print("CH_PHOTO_ACTIVE ",path," ",group.get_child_count()," chunks")
		break
	if not is_instance_valid(driver):
		if HitchProbe.enabled:
			HitchProbe.note("photo.update",Time.get_ticks_usec()-_probe_t)
		return
	var camera:=get_viewport().get_camera_3d()
	if not camera:
		if HitchProbe.enabled:
			HitchProbe.note("photo.update",Time.get_ticks_usec()-_probe_t)
		return
	for path in active.keys():
		var group=active[path]
		if not is_instance_valid(group) or not group.is_inside_tree():
			active.erase(path);continue
		for chunk in group.get_children():
			var dist:=camera.global_position.distance_to(chunk.global_position)
			var old:int=chunk.get_meta("lod",-1)
			var lod:=0 if dist<(98.0 if old==0 else 90.0) else 1 if dist<(210.0 if old==1 else 200.0) else 2
			chunk.visible=dist<430.
			if old==lod:continue
			for i in 3:chunk.get_node("LOD%d"%i).visible=i==lod
			chunk.set_meta("lod",lod)
	if HitchProbe.enabled:
		HitchProbe.note("photo.update",Time.get_ticks_usec()-_probe_t)


