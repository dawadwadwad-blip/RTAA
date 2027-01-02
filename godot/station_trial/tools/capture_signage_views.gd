extends SceneTree
## Rendered matched day/night screenshot capture for the validated signage
## pilot and expansion assemblies at normal gameplay distances.
## Run with the rendered engine (not --headless). Writes PNGs to
## RVA_SIGNAGE_CAPTURE_DIR (default reports/signage_pilot/captures) and a
## manifest with camera/distance/readability geometry.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const KIT_DIR := "res://assets/richmond_street_signage/"
const PILOT_PATH := KIT_DIR + "pilot_placements_corrected.json"

var world: Node
var driver: Node
var stream: Node
var space: PhysicsDirectSpaceState3D
var out_dir := ""
var manifest := {}


func _initialize() -> void:
	_run.call_deferred()


func _ground_y(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 300.0, z), Vector3(x, -100.0, z), 0xFFFFFFFF)
	q.hit_back_faces = true
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	return float(hit.position.y)


func _find_sign(file: String, group: String, key: String) -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KIT_DIR + file))
	for item: Dictionary in data.get(group, []):
		var k := str(item.get("id", item.get("edge_id", item.get("junction_id", ""))))
		if k == key:
			return item
	return {}


func _settle_view(focus: Vector3) -> void:
	# Keep the player vehicle far above the viewpoint so it never blocks the camera;
	# runtime signage streaming only uses the focus XZ.
	driver.body.global_position = Vector3(focus.x, 300.0, focus.z)
	stream.set_focus(focus)
	stream.load_now(focus)
	for _i in range(240):
		await RenderingServer.frame_post_draw
		if i_done(stream):
			break
	# Let runtime chunks and textures settle.
	for _j in range(24):
		await RenderingServer.frame_post_draw


func i_done(s: Node) -> bool:
	return s.pending_count() == 0 and not (s.has_method("is_streaming") and s.is_streaming())


func _run() -> void:
	out_dir = OS.get_environment("RVA_SIGNAGE_CAPTURE_DIR")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://../../reports/signage_pilot/captures")
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	if not bool(driver.get("initialized")):
		push_error("FreeDrive did not initialize")
		quit(1)
		return
	for _w in range(1200):
		await process_frame
		if driver.day_night != null and driver.get("signage_runtime") != null and not bool(driver.get("session_locked")):
			break
	if driver.day_night == null or driver.get("signage_runtime") == null:
		push_error("DayNightCycle or signage runtime missing")
		quit(2)
		return
	driver.set_physics_process(false)
	driver.set_process(false)
	space = driver.get_world_3d().direct_space_state
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	var cam := Camera3D.new()
	cam.fov = 67.0
	cam.far = driver.camera.far
	world.add_child(cam)
	cam.make_current()

	var day_night: Node = driver.day_night
	var views: Array = []

	# 1. E Main & N 20th street assembly.
	var s_main := _find_sign("pilot_placements_corrected.json", "street_assemblies", "49615890")
	var j_main := Vector3(float(s_main.junction_xz[0]), 0.0, float(s_main.junction_xz[1]))
	var p_main := Vector3(float(s_main.pos_xz[0]), float(s_main.ground_y), float(s_main.pos_xz[1]))
	var dir_main := Vector3(j_main.x - p_main.x, 0.0, j_main.z - p_main.z).normalized()
	views.append({"id": "pilot_main_n20", "kind": "street", "sign": p_main, "cam_xz": Vector2(p_main.x + dir_main.x * 6.5, p_main.z + dir_main.z * 6.5),
		"aim": Vector3(p_main.x, float(s_main.ground_y) + 2.35, p_main.z), "subject_size_m": 0.23, "subject": "E Main St / N 20th St"})

	# 2. Church Hill historic totem + blade at E Franklin & N 22nd.
	var h_ch := _find_sign("pilot_placements_corrected.json", "historic_signs", "totem_church_hill_franklin_22")
	var p_ch := Vector3(float(h_ch.pos_xz[0]), float(h_ch.ground_y), float(h_ch.pos_xz[1]))
	var h_yaw := deg_to_rad(float(h_ch.yaw_deg))
	var h_norm := Vector3(sin(h_yaw), 0.0, cos(h_yaw))
	views.append({"id": "pilot_church_hill_totem", "kind": "historic", "sign": p_ch,
		"cam_xz": Vector2(p_ch.x - h_norm.x * 5.5, p_ch.z - h_norm.z * 5.5),
		"aim": Vector3(p_ch.x, float(h_ch.ground_y) + 1.5, p_ch.z), "subject_size_m": 0.62, "subject": "Historic Church Hill totem"})

	# 3. One-way sign on E Cary St.
	var ow := _find_sign("pilot_placements_corrected.json", "one_way_signs", "osm/way/6032666/15")
	var p_ow := Vector3(float(ow.pos_xz[0]), float(ow.ground_y), float(ow.pos_xz[1]))
	var td := Vector2(float(ow.traffic_dir_xz[0]), float(ow.traffic_dir_xz[1])).normalized()
	var ow_norm := Vector2(-td.y, td.x)
	views.append({"id": "pilot_oneway_cary", "kind": "one_way", "sign": p_ow,
		"cam_xz": Vector2(p_ow.x + ow_norm.x * 5.0, p_ow.z + ow_norm.y * 5.0),
		"aim": Vector3(p_ow.x, float(ow.ground_y) + 2.28, p_ow.z), "subject_size_m": 0.32, "subject": "ONE WAY (E Cary St)"})

	# 4. Shockoe historic hanging blade at E Main & N 19th.
	var h_sh := _find_sign("pilot_placements_corrected.json", "historic_signs", "blade_shockoe_main_19")
	var p_sh := Vector3(float(h_sh.pos_xz[0]), float(h_sh.ground_y), float(h_sh.pos_xz[1]))
	var sh_yaw := deg_to_rad(float(h_sh.yaw_deg))
	var sh_norm := Vector3(sin(sh_yaw), 0.0, cos(sh_yaw))
	views.append({"id": "pilot_shockoe_blade", "kind": "historic", "sign": p_sh,
		"cam_xz": Vector2(p_sh.x + sh_norm.x * 5.5, p_sh.z + sh_norm.z * 5.5),
		"aim": Vector3(p_sh.x, float(h_sh.ground_y) + 2.66, p_sh.z), "subject_size_m": 0.34, "subject": "Historic Shockoe Bottom blade"})

	# 5. Expansion street assembly (E Grace & N 18th, chunk_3_2).
	var exp_item := {}
	for f in ["chunk_3_2.json", "chunk_4_2.json"]:
		var d := _find_sign("expansion/" + f, "street_assemblies", "49624343")
		if not d.is_empty():
			exp_item = d
			break
	if not exp_item.is_empty():
		var p_ex := Vector3(float(exp_item.pos_xz[0]), float(exp_item.ground_y), float(exp_item.pos_xz[1]))
		var j_ex := Vector3(float(exp_item.junction_xz[0]), 0.0, float(exp_item.junction_xz[1]))
		var dir_ex := Vector3(j_ex.x - p_ex.x, 0.0, j_ex.z - p_ex.z).normalized()
		views.append({"id": "expansion_grace_n18", "kind": "street", "sign": p_ex,
			"cam_xz": Vector2(p_ex.x + dir_ex.x * 6.5, p_ex.z + dir_ex.z * 6.5),
			"aim": Vector3(p_ex.x, float(exp_item.ground_y) + 2.35, p_ex.z), "subject_size_m": 0.23, "subject": "Expansion: E Grace St / N 18th St"})

	# 6/7. Freeway deck-mounted gantries (approach views from the deck).
	for fid: String in ["fw_i95_broad_exit_74c", "fw_va195_shockoe_approach"]:
		var fw := _find_sign("pilot_placements_corrected.json", "freeway_signs", fid)
		var p_fw := Vector3(float(fw.pos_xz[0]), float(fw.ground_y), float(fw.pos_xz[1]))
		var heading := Vector2(float(fw.verified_heading_xz[0]), float(fw.verified_heading_xz[1])).normalized()
		var dist := 22.0 if fid.begins_with("fw_i95") else 18.0
		var cam_xz := Vector2(p_fw.x - heading.x * dist, p_fw.z - heading.y * dist)
		views.append({"id": fid.replace("fw_", "pilot_"), "kind": "freeway", "sign": p_fw,
			"cam_xz": cam_xz, "aim": Vector3(p_fw.x, float(fw.ground_y) + 5.8 + 1.1, p_fw.z),
			"subject_size_m": 2.88, "subject": fw.ref + " / " + fw.name})

	var report_views: Array = []
	for v: Dictionary in views:
		var cam_x := float(v.cam_xz.x)
		var cam_z := float(v.cam_xz.y)
		# Stream the city first so the ground ray hits the loaded road/sidewalk/deck.
		await _settle_view(Vector3(cam_x, 30.0, cam_z))
		var cam_ground := _ground_y(cam_x, cam_z)
		var cam_pos := Vector3(cam_x, cam_ground + 1.65, cam_z)
		if v.kind == "freeway":
			cam_pos.y = cam_ground + 1.9
		cam.global_position = cam_pos
		cam.look_at(v.aim as Vector3, Vector3.UP)
		var dist_to_sign: float = cam_pos.distance_to(v.sign as Vector3)
		var vrec := {
			"id": v.id, "kind": v.kind, "subject": v.subject,
			"camera": [snappedf(cam_pos.x, 0.01), snappedf(cam_pos.y, 0.01), snappedf(cam_pos.z, 0.01)],
			"aim": [v.aim.x, v.aim.y, v.aim.z],
			"distance_m": snappedf(dist_to_sign, 0.01),
			"subject_height_m": v.subject_size_m,
			"subject_px_at_720p": snappedf(float(v.subject_size_m) / maxf(dist_to_sign, 0.1) / (2.0 * tan(deg_to_rad(67.0) * 0.5)) * 720.0, 1),
			"shots": {},
		}
		for phase: Array in [["day", 13.5], ["night", 22.5]]:
			var label: String = phase[0]
			day_night.set_time(float(phase[1]), true)
			for _f in range(8):
				await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var png := out_dir.path_join(str(v.id) + "_" + label + ".png")
			var err := img.save_png(png)
			var st: Dictionary = driver.signage_runtime.debug_state()
			vrec.shots[label] = {
				"hour": phase[1], "night_factor": st.night_factor,
				"loaded_chunks": st.loaded_chunks,
				"screenshot": png, "save_err": err,
				"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			}
			print("SHOT ", v.id, " ", label, " dist=", vrec.distance_m, " px=", vrec.subject_px_at_720p, " night=", st.night_factor, " save=", err)
		report_views.append(vrec)
	manifest = {
		"schema": "rva-signage-captures/1",
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"resolution": [root.size.x, root.size.y],
		"views": report_views,
	}
	var f := FileAccess.open(out_dir.path_join("captures_manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(manifest, "\t"))
	f.close()
	print("CAPTURE_VIEWS_DONE views=", report_views.size())
	quit(0)
