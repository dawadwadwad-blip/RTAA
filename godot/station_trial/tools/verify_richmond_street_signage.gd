extends SceneTree
## Standalone verification & capture script for art/richmond-street-signage.
## Builds a lightweight corridor review scene from verified pilot_source_extract.json,
## measures incremental rendering cost (baseline vs. signage kit visible), and
## captures daylight & night gameplay views for Wilson's walking camera (1.62m eye)
## and the SUAV's driving camera (2.35m height).

const EXTRACT_PATH := "res://assets/richmond_street_signage/pilot_source_extract.json"
const KIT_SCRIPT := "res://assets/richmond_street_signage/richmond_street_signage_kit.gd"
const PLACEMENTS_PATH := "res://assets/richmond_street_signage/pilot_placements.json"
const CAPTURE_DIR := "res://../docs/richmond_street_signage/captures/"
const METRICS_PATH := "res://../docs/richmond_street_signage/metrics.json"

var root_node: Node3D
var sun: DirectionalLight3D
var env: Environment
var world_env: WorldEnvironment
var cam: Camera3D
var signage_kit: Node3D
var headlight: SpotLight3D


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURE_DIR))

	root_node = Node3D.new()
	root_node.name = "RichmondSignageReview"
	root.add_child(root_node)

	_setup_environment()
	_build_ground_and_roads()
	_setup_camera()

	var kit_res: GDScript = load(KIT_SCRIPT)
	if kit_res == null:
		push_error("Failed to load signage kit script: " + KIT_SCRIPT)
		quit(1)
		return
	signage_kit = kit_res.new()
	signage_kit.name = "RichmondStreetSignageKit"
	root_node.add_child(signage_kit)
	var kit_stats: Dictionary = signage_kit.build_from_json(PLACEMENTS_PATH)
	print("KIT_STATS=" + JSON.stringify(kit_stats))

	# Frame a representative intersection view for perf measurement
	_apply_day_lighting()
	_set_camera(Vector3(-55.5, 1.62, 66.5), Vector3(-63.98, 2.75, 58.76), 60.0)

	# Measure baseline (signage hidden)
	signage_kit.visible = false
	var baseline := await _measure_render_stats(8)

	# Measure with signage visible
	signage_kit.visible = true
	var with_signage := await _measure_render_stats(8)

	var delta := {
		"draw_calls": int(with_signage.draw_calls) - int(baseline.draw_calls),
		"objects_in_frame": int(with_signage.objects_in_frame) - int(baseline.objects_in_frame),
		"primitives_in_frame": int(with_signage.primitives_in_frame) - int(baseline.primitives_in_frame),
		"avg_frame_ms": snappedf(float(with_signage.avg_frame_ms) - float(baseline.avg_frame_ms), 0.01),
	}

	# Capture representative views
	var captures := []

	# 1. Wilson walking camera — Church Hill intersection (E Franklin St & N 23rd St)
	_apply_day_lighting()
	_set_camera(Vector3(-55.8, 1.62, 66.2), Vector3(-63.98, 2.82, 58.76), 60.0)
	captures.append(await _capture("wilson_intersection_day.png", "wilson_walking", "day"))

	_apply_night_lighting()
	_set_camera(Vector3(-55.8, 1.62, 66.2), Vector3(-63.98, 2.82, 58.76), 60.0)
	captures.append(await _capture("wilson_intersection_night.png", "wilson_walking", "night"))

	# 2. SUAV driving camera — Shockoe Bottom ONE WAY (East Cary Street)
	_apply_day_lighting()
	_set_camera(Vector3(-585.5, 2.35, -31.5), Vector3(-573.95, 2.25, -40.54), 68.0)
	captures.append(await _capture("suav_oneway_day.png", "suav_driving", "day"))

	_apply_night_lighting()
	_set_camera(Vector3(-585.5, 2.35, -31.5), Vector3(-573.95, 2.25, -40.54), 68.0)
	captures.append(await _capture("suav_oneway_night.png", "suav_driving", "night"))

	# 3. Wilson walking camera — Church Hill historic wayfinding totem
	_apply_day_lighting()
	_set_camera(Vector3(-135.8, 1.62, -13.6), Vector3(-140.31, 1.48, -17.76), 60.0)
	captures.append(await _capture("wilson_historic_wayfinding_day.png", "wilson_walking", "day"))

	# 4. SUAV driving camera — I-95 Exit 74C Broad St overhead directional gantry
	_apply_day_lighting()
	_set_camera(Vector3(-654.0, 2.35, 11.5), Vector3(-654.0, 6.8, -14.0), 68.0)
	captures.append(await _capture("suav_freeway_directional_day.png", "suav_driving", "day"))

	_apply_night_lighting()
	_set_camera(Vector3(-654.0, 2.35, 11.5), Vector3(-654.0, 6.8, -14.0), 68.0)
	captures.append(await _capture("suav_freeway_directional_night.png", "suav_driving", "night"))

	# 5. Elevated corridor overview
	_apply_day_lighting()
	_set_camera(Vector3(-280.0, 240.0, 310.0), Vector3(-280.0, 0.0, -20.0), 55.0)
	captures.append(await _capture("pilot_overview_day.png", "overview", "day"))

	var metrics := {
		"schema": "rva-street-signage-metrics/1",
		"renderer": RenderingServer.get_video_adapter_name(),
		"kit_stats": kit_stats,
		"render_baseline": baseline,
		"render_with_signage": with_signage,
		"render_delta": delta,
		"captures": captures,
	}

	var mf := FileAccess.open(METRICS_PATH, FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(metrics, "\t"))
		mf.close()

	print("VERIFY_OK")
	print("RENDER_DELTA=" + JSON.stringify(delta))
	quit(0)


func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color("5a84b8")
	mat.sky_horizon_color = Color("cdd8d8")
	mat.ground_horizon_color = Color("b6bcc2")
	sky.sky_material = mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_density = 0.0014

	world_env = WorldEnvironment.new()
	world_env.environment = env
	root_node.add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	root_node.add_child(sun)


func _apply_day_lighting() -> void:
	# Matches RTAA day_night_cycle.gd afternoon baseline
	sun.rotation_degrees = Vector3(-44.0, 24.0, 0.0)
	sun.light_color = Color("faf5ef")
	sun.light_energy = 0.87
	env.ambient_light_color = Color("d3dae3")
	env.ambient_light_sky_contribution = 0.18
	env.ambient_light_energy = 0.80
	env.background_energy_multiplier = 0.85
	env.fog_light_color = Color("cdd8d8")
	env.fog_density = 0.0017
	env.tonemap_exposure = 1.0
	if signage_kit != null:
		signage_kit.set_night_factor(0.0)
	if headlight != null:
		headlight.visible = false


func _apply_night_lighting() -> void:
	# Matches RTAA day_night_cycle.gd night keyframe (0.0h)
	sun.rotation_degrees = Vector3(-36.0, -140.0, 0.0)
	sun.light_color = Color("8aa8dc")
	sun.light_energy = 0.58
	env.ambient_light_color = Color("58709e")
	env.ambient_light_sky_contribution = 0.08
	env.ambient_light_energy = 0.72
	env.background_energy_multiplier = 0.25
	env.fog_light_color = Color("1f2838")
	env.fog_density = 0.0020
	env.tonemap_exposure = 0.98
	if signage_kit != null:
		signage_kit.set_night_factor(1.0)
	if headlight != null:
		headlight.visible = true


func _build_ground_and_roads() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1800.0, 1200.0)
	ground.mesh = plane
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color("7a8072")
	gmat.roughness = 0.96
	ground.material_override = gmat
	ground.position = Vector3(-280.0, -0.08, 0.0)
	root_node.add_child(ground)

	var ef := FileAccess.open(EXTRACT_PATH, FileAccess.READ)
	if ef == null:
		push_error("Missing source extract: " + EXTRACT_PATH)
		return
	var data: Dictionary = JSON.parse_string(ef.get_as_text())
	ef.close()

	var road_st := SurfaceTool.new()
	var walk_st := SurfaceTool.new()
	road_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	walk_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var edges: Array = data.get("edges", [])
	for e: Dictionary in edges:
		var a := Vector3(float(e.a[0]), 0.0, float(e.a[1]))
		var b := Vector3(float(e.b[0]), 0.0, float(e.b[1]))
		var d := b - a
		if d.length_squared() < 0.01:
			continue
		var fwd := d.normalized()
		var right := Vector3(-fwd.z, 0.0, fwd.x)
		var w := clampf(float(e.get("width_m", 7.0)), 4.0, 18.0)
		_add_ribbon(road_st, a + Vector3(0, 0.02, 0), b + Vector3(0, 0.02, 0), right, w * 0.5)
		_add_ribbon(walk_st, a + Vector3(0, 0.005, 0), b + Vector3(0, 0.005, 0), right, w * 0.5 + 2.2)

	road_st.generate_normals()
	walk_st.generate_normals()

	var r_mesh := MeshInstance3D.new()
	r_mesh.name = "PilotRoadRibbons"
	r_mesh.mesh = road_st.commit()
	var r_mat := StandardMaterial3D.new()
	r_mat.albedo_color = Color("34383d")
	r_mat.roughness = 0.88
	r_mesh.material_override = r_mat
	root_node.add_child(r_mesh)

	var w_mesh := MeshInstance3D.new()
	w_mesh.name = "PilotSidewalkRibbons"
	w_mesh.mesh = walk_st.commit()
	var w_mat := StandardMaterial3D.new()
	w_mat.albedo_color = Color("9a9790")
	w_mat.roughness = 0.94
	w_mesh.material_override = w_mat
	root_node.add_child(w_mesh)


func _add_ribbon(st: SurfaceTool, a: Vector3, b: Vector3, right: Vector3, half_w: float) -> void:
	var p0 := a - right * half_w
	var p1 := a + right * half_w
	var p2 := b + right * half_w
	var p3 := b - right * half_w
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 1800.0
	root_node.add_child(cam)

	headlight = SpotLight3D.new()
	headlight.light_color = Color("fff2d6")
	headlight.light_energy = 2.6
	headlight.spot_range = 42.0
	headlight.spot_angle = 40.0
	headlight.visible = false
	cam.add_child(headlight)


func _set_camera(pos: Vector3, target: Vector3, fov_deg: float) -> void:
	cam.position = pos
	cam.fov = fov_deg
	cam.look_at(target, Vector3.UP)


func _measure_render_stats(frames: int) -> Dictionary:
	# Warm up
	for i in range(4):
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in range(frames):
		await process_frame
	var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	return {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"primitives_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"avg_frame_ms": snappedf(elapsed_ms / maxf(1.0, float(frames)), 0.01),
	}


func _capture(filename: String, camera_rig: String, time_of_day: String) -> Dictionary:
	for i in range(4):
		await process_frame
	var img := root.get_texture().get_image()
	var full_path := ProjectSettings.globalize_path(CAPTURE_DIR + filename)
	var err := img.save_png(full_path)
	return {
		"file": filename,
		"camera_rig": camera_rig,
		"time_of_day": time_of_day,
		"width": img.get_width(),
		"height": img.get_height(),
		"ok": err == OK,
	}
