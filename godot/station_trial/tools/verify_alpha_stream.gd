extends SceneTree
## Rendered, scripted cell transitions at cooked traffic waypoints. No driving simulation.
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var scene_path := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	if scene_path.is_empty():
		scene_path = "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
	var scene := (load(scene_path) as PackedScene).instantiate()
	root.add_child(scene)
	var driver := scene.find_child("Driver", true, false)
	if driver == null:
		driver = scene.get_node("FreeDrive")
	for frame in 1200:
		if driver.deferred_ready:
			break
		await process_frame
	if not driver.deferred_ready or DisplayServer.get_name() == "headless":
		quit(1)
		return
	driver.set_physics_process(false)
	var stream: Node = driver.survey_stream
	var peak := 0
	var valid := true
	var church := Vector3(-150.34, 25.5, -168.75)
	for at: Vector3 in [church, Vector3(-616.98, 10, -229.2), Vector3(-1062.46, 48, -1065.07), church]:
		driver.body.global_position = at
		stream.set_focus(at)
		stream.load_now_critical(at)
		await physics_frame
		await physics_frame
		var y: float = driver.road_height(at)
		if is_finite(y):
			driver.body.global_position.y = y + 0.9
		var settled := 0
		for frame in 1800:
			await process_frame
			peak = maxi(peak, stream.pending_visual_jobs())
			settled = 0 if stream.is_streaming() else settled + 1
			if settled >= 8:
				break
		var stats: Dictionary = stream.metrics()
		var final_y: float = driver.road_height(at)
		print("CELL ", at, " road=", y, " settled_road=", final_y, " stable_frames=", settled, " failed=", stats.failed, " resident=", stats.resident_by_kind, " peak_jobs=", peak)
		valid = valid and is_finite(y) and is_finite(final_y) and settled >= 8 and stats.failed == 0
	print("STREAM_RESULT ", valid, " peak_jobs=", peak)
	quit(0 if valid else 1)
