extends SceneTree
## Temporary probe: how long after deferred_ready does streaming settle?

var launch_usec := 0

func _init() -> void:
	launch_usec = Time.get_ticks_usec()
	_run.call_deferred()

func _t() -> float:
	return (Time.get_ticks_usec() - launch_usec) / 1000.0

func _run() -> void:
	root.size = Vector2i(1280, 720)
	OS.set_environment("RVA_TRAFFIC_TRIAL", "1")
	OS.set_environment("RVA_TRAFFIC_CONFIG", "res://data/richmond_expanded_traffic.json")
	var scene := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var driver: Node = scene.get_node("FreeDrive")
	var stream: Node = scene.get_node("GISLayers")
	print("PROBE added t=%.0f init=%s deferred=%s" % [_t(), str(driver.initialized), str(driver.deferred_ready)])
	var frames := 0
	while not driver.deferred_ready and frames < 1200:
		await process_frame
		frames += 1
	print("PROBE deferred_ready t=%.0f frames=%d init=%s locked=%s" % [_t(), frames, str(driver.initialized), str(driver.session_locked)])
	var settle_frames := 0
	while stream.is_streaming() and settle_frames < 1800:
		await process_frame
		settle_frames += 1
		if settle_frames % 30 == 0 or not stream.is_streaming():
			var m: Dictionary = stream.metrics()
			print("PROBE stream t=%.0f f=%d streaming=%s pending=%d vjobs=%d failed=%d resident=%d" % [
				_t(), settle_frames, str(stream.is_streaming()), stream.pending_count(),
				stream.pending_visual_jobs(), int(m.failed), stream.loaded_paths().size()])
	print("PROBE settled t=%.0f frames=%d streaming=%s body_floor=%s walker_floor=%s" % [
		_t(), settle_frames, str(stream.is_streaming()), str(driver.body.is_on_floor()), str(driver.walker.is_on_floor())])
	var img := root.get_texture().get_image()
	if img != null:
		var out := OS.get_environment("RVA_PROBE_OUT")
		if not out.is_empty():
			DirAccess.make_dir_recursive_absolute(out)
			img.resize(640, 360, Image.INTERPOLATE_BILINEAR)
			img.save_png(out.path_join("settled.png"))
	quit(0)
