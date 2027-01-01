extends SceneTree
## Measures GL Compatibility frame times on Intel Arc 140V and saves matched
## camera screenshots for before/after visual comparison.
##
## Usage:
##   godot --path godot/station_trial --rendering-method gl_compatibility \
##     -s res://first_in_dright/capture/bench_and_shot.gd -- --tag=before --out=res://first_in_dright/capture/compare

const MISSION_SCENE := "res://first_in_dright/first_in_dright.tscn"
const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")

var tag := "before"
var out_dir := "res://first_in_dright/capture/compare"
var mission: Node
var finished := false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--out="):
			out_dir = arg.trim_prefix("--out=")
	run.call_deferred()


func _save_shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var abs_dir := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path := abs_dir.path_join("%s_%s.png" % [tag, name])
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])


func _step_frames(count: int) -> void:
	for i in range(count):
		await physics_frame
		await process_frame


func run() -> void:
	root.size = Vector2i(1280, 720)
	mission = load(MISSION_SCENE).instantiate()
	root.add_child(mission)
	await _step_frames(8)

	# 1. Briefing hero view (start pad + arch + Sunchaser)
	await _save_shot("01_briefing")

	# 2. Vehicle close-up (front 3/4) while parked
	var orig_cam_pos: Vector3 = mission.camera.position
	var orig_cam_rot: Vector3 = mission.camera.rotation
	mission.set_physics_process(false)
	mission.camera.position = Vector3(3.8, 2.3, 4.6)
	mission.camera.look_at(Vector3(0.0, 1.0, 0.2), Vector3.UP)
	await _step_frames(3)
	await _save_shot("02_sunchaser_front34")

	# 3. Vehicle rear 3/4 with wings deployed
	mission.rules.wing_deploy = 1.0
	mission._apply_animation()
	mission.camera.position = Vector3(-4.2, 2.4, -4.4)
	mission.camera.look_at(Vector3(0.0, 1.1, 0.0), Vector3.UP)
	await _step_frames(3)
	await _save_shot("03_sunchaser_rear34_wings")
	mission.rules.wing_deploy = 0.0
	mission._apply_animation()
	mission.camera.position = orig_cam_pos
	mission.camera.rotation = orig_cam_rot
	mission.set_physics_process(true)

	# 4. Countdown digit 2
	mission.begin_mission()
	mission.rules.countdown = 1.65
	mission._sync_visuals()
	await _step_frames(3)
	await _save_shot("04_countdown")

	# 5. Mid-flight chase view + frame-time benchmark (180 frames)
	mission.rules.state = RULES.STATE_FLIGHT
	mission.rules.position = Vector3(0.0, 10.5, 92.0)
	mission.rules.pitch = -0.04
	mission.rules.yaw = 0.0
	mission.rules.speed = 24.0
	mission.rules.grounded = false
	mission.rules.wing_deploy = 1.0
	mission.rules.prop_spin = 0.9
	mission.camera_snap_requested = true
	mission._sync_visuals()
	mission._update_camera(0.0)
	await _step_frames(5)
	await _save_shot("05_flight_approach")

	# Benchmark flight frame times (disable physics auto-end by keeping gentle level flight)
	mission.set_physics_process(false)
	var samples_ms: Array[float] = []
	var draw_calls := 0
	var primitives := 0
	var prev_us := Time.get_ticks_usec()
	for i in range(180):
		mission.rules.position.z = 70.0 + float(i) * 0.65
		mission.rules.position.y = 10.0 + sin(float(i) * 0.05) * 0.8
		mission.rules.prop_angle = fposmod(mission.rules.prop_angle + 0.55, TAU)
		mission._sync_visuals()
		mission._update_camera(1.0 / 60.0)
		await process_frame
		var now_us := Time.get_ticks_usec()
		if i >= 20:
			samples_ms.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
		if i == 90:
			draw_calls = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			primitives = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

	samples_ms.sort()
	var total := 0.0
	for s in samples_ms:
		total += s
	var avg_ms := total / maxf(float(samples_ms.size()), 1.0)
	var p50_ms := samples_ms[samples_ms.size() / 2]
	var p95_ms := samples_ms[int(float(samples_ms.size()) * 0.95)]
	print("BENCH tag=%s samples=%d avg_ms=%.3f p50_ms=%.3f p95_ms=%.3f est_fps=%.1f draw_calls=%d primitives=%d" % [
		tag, samples_ms.size(), avg_ms, p50_ms, p95_ms, 1000.0 / maxf(avg_ms, 0.001), draw_calls, primitives])

	# 6. Success PR screen
	mission.rules.state = RULES.STATE_LANDED
	mission.rules.position = Vector3(0.4, 0.0, 195.0)
	mission.rules.pitch = 0.0
	mission.rules.yaw = 0.01
	mission.rules.speed = 18.0
	mission.rules.grounded = true
	mission.rules.wing_deploy = 0.0
	mission.rules.prop_spin = 0.0
	mission.rules.landing_report = {
		"landed": true, "on_runway": true, "grade": "BUTTER",
		"descent_rate": 1.3, "speed": 18.0, "runway_offset": 0.4, "reasons": [],
	}
	mission._sync_visuals()
	mission._update_camera(0.0)
	await _step_frames(4)
	await _save_shot("06_pr_success")

	# 7. Failure PR screen (bad PR)
	mission.rules.state = RULES.STATE_BAD_PR
	mission.rules.failure_reason = "collision:press_stand"
	mission.rules.position = Vector3(28.0, 2.0, 98.0)
	mission.rules.landing_report = {}
	mission._sync_visuals()
	mission._update_camera(0.0)
	await _step_frames(4)
	await _save_shot("07_pr_failure")

	finished = true
	quit(0)
