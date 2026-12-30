extends SceneTree
## Captures a short gameplay clip demonstrating the GPS map picker, minimal HUD,
## driving along a route, and live closed-street rerouting.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const FRAMES_DIR := "res://../../reports/gps_clip_frames"


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var driver := world.get_node("FreeDrive")
	for _i: int in range(15):
		await physics_frame

	# 1. Select GPS destination & show PilotMap GPS tab (~1.3s at 30fps = 40 frames)
	driver.gps.set_destination_by_id("church_hill_wilma")
	for _i: int in range(10):
		await process_frame
	if driver.tour != null and driver.tour.map != null:
		driver.tour.map.open()
		driver.tour.map.select("GPS")
	for _i: int in range(40):
		await process_frame

	# 2. Close map and drive SUAV with GPS minimap & turn HUD (~2.0s = 60 frames)
	if driver.tour != null and driver.tour.map != null:
		driver.tour.map.close()
	Input.action_press("gas")
	for i: int in range(60):
		if i == 30:
			# 3. Road closure rerouting mid-drive
			var closed: String = str(driver.gps.close_street_ahead())
			if not closed.is_empty():
				driver.show_save_message("Closed ahead: " + closed + " · Rerouting")
		await physics_frame
	Input.action_release("gas")

	# 4. Arrival at destination (~1.5s = 45 frames)
	var dest_xz: Array = driver.gps.active_destination.get("xz", [-198.0, -206.0])
	driver.body.global_position = Vector3(float(dest_xz[0]), driver.body.global_position.y, float(dest_xz[1]))
	for _i: int in range(45):
		await physics_frame

	print("GPS_CLIP_DONE")
	world.queue_free()
	quit(0)
