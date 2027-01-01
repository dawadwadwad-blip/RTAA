extends SceneTree
## Free Drive review entry. The campaign and packaged builds retain their own startup.
const Network := preload("res://tools/metro_network.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var base := ProjectSettings.globalize_path("res://../../").simplify_path()
	var stamp = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("data/riverside_manifest.json")))
	if not stamp is Dictionary:
		push_error("Missing Riverside road manifest.")
		quit(2)
		return
	for file in stamp.files_lf_sha256:
		var bytes := FileAccess.get_file_as_string(base.path_join(file)).replace("\r\n","\n")
		if bytes.sha256_text() != stamp.files_lf_sha256[file]:
			push_error("Road build mismatch in "+str(file))
			quit(2)
			return
	var world := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var d: Node = world.get_node("FreeDrive")
	await d.session_ready
	var args := OS.get_cmdline_user_args()
	if not d.gps.generation_verified or d.gps.router.generation_hash != stamp.generation_hash:
		push_error("Riverside needs the matching UA2 ring GPS overlay.")
		quit(2)
		return
	if "--city" in args:
		return
	var key := -64024
	var index := 9
	if "--east" in args:
		key = -64062
		index = 13
	if "--local" in args:
		key = 294874987
		index = 12
	if "--west" in args:
		key = -64077
		index = 33
		if "--grove" in args:
			key = 502782285
			index = 1
		elif "--northbound" in args:
			key = -64033
			index = 28
		elif "--downtown" in args:
			key = 123061030
			index = 25
	var points: Array = []
	for way in Network.ways:
		if int(way.id) == key:
			points = way.pts
			break
	var p: Array = points[index]
	var q: Array = points[index+1]
	var start := Vector3(p[0],p[1],p[2])
	d.set_physics_process(false)
	d.survey_stream.load_now(start)
	for i in 3:
		await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(start+Vector3.UP, start-Vector3.UP, d.ROAD_MASK)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		push_error("Riverside spawn has no road support.")
		quit(3)
		return
	d.body.position = hit.position + Vector3.UP * .05
	d.body.velocity = Vector3.ZERO
	d.speed = 0
	d.yaw = atan2(q[0]-p[0],q[2]-p[2])
	d.body.rotation.y = d.yaw
	d.body.reset_physics_interpolation()
	d.update_drive_camera(1.0)
	d.update_street(start)
	d.update_hud()
	d.set_physics_process(true)
	for i in 12:
		await physics_frame
	print("RIVERSIDE_READY ", d.body.position, " grounded=",d.body.is_on_floor()," gps=",d.gps.router.generation_hash)
	if "--smoke" in args:
		await camera_test(d)


func camera_test(d: Node) -> void:
	var initial: float = d.yaw
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(268,65)
	Input.parse_input_event(drag)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	Input.parse_input_event(wheel)
	for i in 35:
		await physics_frame
	print("ORBIT ",d.orbit_angle," pitch=",d.orbit_pitch," radius=",d.orbit_distance)
	var ok: bool = absf(d.orbit_angle)>1.4 and d.orbit_pitch>0.2 and d.orbit_distance<7.3 and d.yaw==initial
	var review := "west" if "--west" in OS.get_cmdline_user_args() else "roads"
	root.get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://../../reports/"+review+"/Orbit.jpg").simplify_path(),.93)
	d.set_details_visible(true)
	var angle: float = d.orbit_angle
	Input.parse_input_event(drag)
	await physics_frame
	await physics_frame
	ok = ok and d.orbit_angle==angle
	d.set_details_visible(false)
	Input.action_press("station_view")
	await physics_frame
	await physics_frame
	Input.action_release("station_view")
	ok = ok and d.orbit_angle==0 and d.orbit_pitch==0 and d.orbit_zoom==8
	Input.parse_input_event(drag)
	for i in 6:
		await physics_frame
	ok = ok and absf(d.orbit_angle)>1
	Input.action_press("gas")
	for i in 190:
		await physics_frame
	Input.action_release("gas")
	print("RECENTER ",d.orbit_angle," pitch=",d.orbit_pitch," speed=",d.speed," yaw_delta=",d.yaw-initial)
	ok = ok and d.orbit_angle==0 and d.orbit_pitch==0 and d.body.is_on_floor() and d.speed>5 and d.yaw==initial
	print("CAMERA_TEST ",ok)
	quit(0 if ok else 1)
