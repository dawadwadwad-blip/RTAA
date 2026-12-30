extends "res://tools/verify_free_drive.gd"
## Isolated review process. Coordinates are in the active Free Drive scene.

func probe(p: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 250, p - Vector3.UP * 100, mask)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"y": hit.position.y, "normal_y": hit.normal.y, "node": str(hit.collider.get_path())}


func verify() -> void:
	var folder := OS.get_environment("RVA_REVIEW_DIR")
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + "/request.json"))
	var p := Vector3(job.x, 0, job.z)
	var forward := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(job.heading))
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	await ticks(8)
	if not driver.initialized:
		push_error("Free Drive initialization failed")
		quit(1)
		return
	driver.set_physics_process(false)
	driver.set_process(false)
	driver.body.hide()
	stream.load_now(p)
	await ticks(3)
	report = {"scene_sha256": FileAccess.get_sha256(SCENE), "request": job,
		"loaded_layers": stream.loaded_paths().size(), "samples": []}
	for i in range(-job.radius, job.radius + 1):
		var at := p + forward * i
		report.samples.append({"offset_m": i, "x": at.x, "z": at.z,
			"road": probe(at, driver.ROAD_MASK), "layer_1": probe(at, 1)})
	if job.capture:
		var support := probe(p, driver.WALK_MASK)
		if job.y == null and support.is_empty():
			push_error("No ground at camera. Supply absolute y or choose another position.")
			quit(2)
			return
		for layer in root.find_children("*", "CanvasLayer", true, false):
			layer.hide()
		var cam := Camera3D.new()
		world.add_child(cam)
		p.y = float(job.y) if job.y != null else float(support.y) + job.eye
		cam.global_position = p
		cam.rotation = Vector3(deg_to_rad(job.pitch), -deg_to_rad(job.heading), deg_to_rad(job.get("roll", 0)))
		cam.far = driver.camera.far
		cam.fov = job.fov
		cam.make_current()
		report.camera_y = p.y
		report.gpu = RenderingServer.get_video_adapter_name()
		for i in range(300):
			await RenderingServer.frame_post_draw
			if i >= 20 and stream.pending_count() == 0 and (driver.church_hill == null or driver.church_hill.pending.is_empty()):
				break
		if driver.church_hill != null:
			report.photo_pending = driver.church_hill.pending.size()
			report.visible_photo_chunks = 0
			for group in driver.church_hill.active.values():
				if is_instance_valid(group):
					for chunk in group.get_children():
						if chunk.is_visible_in_tree():
							report.visible_photo_chunks += 1
		var times := []
		var last := Time.get_ticks_usec()
		for i in range(30):
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		times.sort()
		report.frame_ms_median = times[15]
		report.frame_ms_p95 = times[28]
		report.draw_calls = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		report.primitives = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var img := root.get_texture().get_image()
		if root.get_camera_3d() != cam or img.save_png(folder + "/view.png") != OK:
			quit(3)
			return
	report.pending = stream.pending_count()
	var out := FileAccess.open(folder + "/report.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "\t"))
	out.close()
	quit()


