extends "res://station_trial.gd"
## Free steering and swept body collision. Only prebuilt local scenes are loaded.
## Reuses the trial lighting and label/material helpers.

@export var network: Dictionary = {}
signal session_ready
signal deferred_ready_changed(ready: bool)
signal startup_progress(heading: String, detail: String, progress: float, steps: Dictionary)

var laptop_mode := false
var cinematic := OS.get_cmdline_user_args().has("--cinematic")

const TOP_SPEED := 60.0 / 2.23694 # ~26.82 m/s (60 mph)
## Longitudinal acceleration (m/s^2) on the normal road; unchanged baseline.
const ACCELERATION := 6.2
## Extra acceleration (m/s^2) for a short window after stepping back into SUAV
## (or after re-entry) so drive controls recover promptly (driven_m >= 3.0 within
## 55 physics ticks, verify_church_hill_mobility.gd). Does NOT change braking,
## steering, TOP_SPEED, road support, or scripted parking from rest.
const RECOVERY_ACCELERATION := 8.0
const RECOVERY_SECONDS := 1.0
const WHEELBASE := 2.65
const BASE_ROAD := 2
const METRO_ROAD := 16
const ROAD_MASK := BASE_ROAD | METRO_ROAD
const STREET_MASK := 1 | ROAD_MASK
const SIDEWALK_LAYER := 8
const WALK_MASK := STREET_MASK | SIDEWALK_LAYER
const GUARDRAIL_LAYER := 32
const SUPPORT_MASK := WALK_MASK
const TRUCK_MASK := SUPPORT_MASK | GUARDRAIL_LAYER
const GUARDRAIL_BREAK_SPEED := 15.6 # ~35 mph breaks through immediately
const GUARDRAIL_HITS := 3
const GUARDRAIL_HIT_COOLDOWN_MS := 350
const WALL_STEP_HEIGHT := 0.30
# Sidewalk collision tops sit about 0.27 m over terrain, and the rounded hull can
# report the curb edge at 0.30-0.33 m. Give walkable steps a small margin so a
# return from grass does not read as a wall; buildings and other props keep 0.30.
const WALKABLE_STEP_HEIGHT := 0.36
const TRUCK_LAYER := 4
const DOOR_FORWARD := 0.65
const EXIT_DISTANCE := 1.58
const ENTRY_DISTANCE := 1.05
const MAX_EXIT_STEP := 0.65
const WALKER := preload("res://on_foot.gd")
const PERMIT := preload("res://franklin_permit.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const STORY := preload("res://pilot_story.gd")
const OPENING := preload("res://pilot_opening.gd")
const CHECKPOINTS := preload("res://pilot_checkpoints.gd")
const RECOVERY := preload("res://pilot_recovery.gd")
const TOUR := preload("res://pilot_tour.gd")
const RECOVERY_POLL_SECONDS := 0.15
## Ambient traffic collider footprint is 1.75 x 4.1 m. Recovery adds a 0.35 m
## margin and ignores traffic outside a 2.6 m vertical band so bridge traffic
## or an adjacent lane does not block a legitimately clear pose.
const TRAFFIC_HALF_LENGTH := 2.10
const TRAFFIC_HALF_WIDTH := 0.95
const TRAFFIC_RECOVERY_MARGIN := 0.35
const TRAFFIC_HEIGHT_BAND := 2.6
const TRAFFIC := preload("res://ambient_traffic.gd")
const AMBIENT := preload("res://ambient_pedestrians.gd")
const FACADES := preload("res://facade_runtime.gd")
const DAY_NIGHT := preload("res://day_night_cycle.gd")
const HILL_ARCHITECTURE := {
	"buildings_rva_church_hill_ep000_nm001": preload("res://assets/church_hill_architecture/rva_church_hill_ep000_nm001.tscn"),
	"buildings_rva_church_hill_ep000_np000": preload("res://assets/church_hill_architecture/rva_church_hill_ep000_np000.tscn"),
}
const HitchProbe := preload("res://tools/hitch_probe.gd")
const SCHOOL_LAWN := preload("res://church_hill_lawn.gdshader")
const FRANKLIN_BANK := preload("res://art_style/franklin_bank.gdshader")
const SCHOOL_LAWN_BOUNDS := Rect2(-11, -44, 45, 70)
const ROAD_SEAM_PROBES := [Vector3(0.004, 0, 0), Vector3(-0.004, 0, 0),
	Vector3(0, 0, 0.004), Vector3(0, 0, -0.004)]

var gladys := preload("res://gladys.gd").new()
var body: CharacterBody3D
var walker: WALKER
var permit: PERMIT
var permit_objective: Label
var campaign: Node
var story: Node
var program_status: Label
var opening: Node
var opening_status: Label
var location_label: Label
var campaign_path: String = CAMPAIGN.SAVE_PATH
var session_mode := false
var session_locked := false
var deferred_ready := false
var startup_screen
var startup_revealed := false
var startup_settling := false
var startup_error := ""
var startup_ground_y := 0.0
var _startup_stream_closed_at := Vector2.INF
var _startup_infrastructure_ready := false
var _last_startup_signature := ""
var _last_startup_steps := {}
var movement_audio := preload("res://movement_audio.gd").new()
var environmental_ambience := preload("res://environmental_ambience.gd").new()
const AUDIO_SETTINGS := preload("res://audio_settings.gd")
var audio_settings: AUDIO_SETTINGS
var save_notice: Label
var save_notice_until := 0
var tour: Node
var church_hill: Node
var facades: Node
var franklin_bank: Dictionary
var ambient: AMBIENT
var traffic: TRAFFIC
var tour_status: Label
var input_resume_frame := 0
var on_foot := false
var river := preload("res://james_open_world.gd").new()
var world_interactions: Node
var daylight: Environment
var day_night: Node
var walk_yaw := 0.0
var interaction_message := ""
var interaction_time := 0.0
var boundary_message := ""
var distance_driven := 0.0
var last_road := "East Main Street"
var checkpoint_index := 0
var completed_laps := 0
var road_poll := 0.0
var hud_poll := 0.0
var recovery_remaining := 0.0
var recovery_system: RECOVERY
var recovery_busy := false
var recovery_poll := 0.0
var bounce_velocity := Vector3.ZERO
var bounce_cooldown := 0.0
var boundary_message_timer := 0.0
var camera_yaw := 0.0
var orbit_angle := 0.0
var orbit_pitch := 0.0
var orbit_hold := 0.0
var orbit_zoom := 8.0
var orbit_distance := 8.0
var camera_shake := 0.0
var _shake_time := 0.0
var _debris: Array[Dictionary] = []
var _puffs: Array[Dictionary] = []
var _puff_mesh: SphereMesh
var _puff_timer := 0.0
var interaction_hint: Label
var interaction_alpha := 0.0
var save_notice_alpha := 0.0
var permit_alpha := 0.0
var _last_permit_text := ""
const COMMAND_WHEEL := preload("res://command_wheel.gd")
const GPS_NAV := preload("res://gps_navigator.gd")
const HUD_STYLE := preload("res://hud_style.gd")
const STARTUP_SCREEN := preload("res://startup_screen.gd")
const WORLD_INTERACTION := preload("res://world_interaction/pilot_world_adapter.gd")
const GFX_SETTINGS := preload("res://graphics_settings.gd")
const GFX_MENU := preload("res://graphics_settings_menu.gd")
const HUD_MARGIN := 26.0
const HUD_TOP := 21.0
const HUD_DETAILS_WIDTH := 344.0
const HUD_OBJECTIVE_WIDTH := 332.0
var graphics_settings: GFX_SETTINGS
var graphics_menu: GFX_MENU
var command_wheel: Control
var gps: Node
var hud_layer: CanvasLayer
var hud_canvas: Control
var hud_top: PanelContainer
var speed_shade: Control
var objective_gap: Control
var interaction_wrap: CenterContainer
var interaction_plate: PanelContainer
var save_wrap: CenterContainer
var save_plate: PanelContainer
var credit: Label
var credit_short: Label
var details_panel: PanelContainer
var details_hint: Label
var details_open := false
var telemetry_label: Label
var hud_alpha := 1.0
const Games := preload("res://suav_games.gd")
var games: Games


var _vcu_campus_queued := false

func _mount_vcu_health_campus() -> void:
	var host := get_parent()
	if host == null or _vcu_campus_queued:
		return
	if host.get_node_or_null("VCUHealthCampus") != null:
		_vcu_campus_queued = true
		return
	_vcu_campus_queued = true
	var campus := preload("res://tools/vcu_health_campus.gd").new()
	campus.name = "VCUHealthCampus"
	host.add_child.call_deferred(campus)

func _ready() -> void:
	var _probe_t := Time.get_ticks_usec()
	HitchProbe.milestone("ready.begin")
	session_locked = true
	deferred_ready = false
	startup_revealed = false
	startup_settling = false
	startup_error = ""
	_startup_stream_closed_at = Vector2.INF
	_startup_infrastructure_ready = false
	_last_startup_signature = ""
	_last_startup_steps = {}
	if not session_mode:
		startup_screen = STARTUP_SCREEN.new()
		startup_screen.name = "StartupScreen"
		add_child(startup_screen)
	_report_startup("Loading local streets",
		"Reading the city and preparing your starting position.", 0.12,
		{"streets": "active", "position": "pending", "support": "pending", "nearby": "pending"})
	if audio_settings == null:
		audio_settings = preload("res://audio_settings.gd").new()
		audio_settings.load_from_disk()
	else:
		audio_settings.apply_to_buses()
	add_child(movement_audio)
	movement_audio.bind_settings(audio_settings)
	add_child(environmental_ambience)
	environmental_ambience.bind_settings(audio_settings)
	environmental_ambience.bind_driver(self)
	HitchProbe.mark("startup.audio", _probe_t)
	_probe_t = Time.get_ticks_usec()
	DisplayServer.window_set_title("RVA | The Pilot")
	survey_stream = get_parent().get_node("GISLayers")
	preload("res://tools/freeway_clearance.gd").install(survey_stream)
	franklin_bank = get_parent().get_meta("east_franklin_bank", {})
	if cinematic:
		survey_stream.cell_ready.connect(preload("res://art_style/cinematic.gd").dress_street)
	survey_stream.cell_ready.connect(dress_ground)
	survey_stream.cell_ready.connect(attach_hill_architecture)
	for path: String in survey_stream.loaded_paths():
		if cinematic:
			preload("res://art_style/cinematic.gd").dress_street(path, survey_stream.resident_layer(path))
		dress_ground(path, survey_stream.resident_layer(path))
		attach_hill_architecture(path, survey_stream.resident_layer(path))
	preload("res://tools/station_finish.gd").install(survey_stream)
	preload("res://tools/station_hill.gd").install(survey_stream)
	preload("res://tools/libby_hill.gd").install(survey_stream)
	preload("res://tools/jefferson_crest.gd").install(survey_stream)
	preload("res://tools/jefferson_avenue.gd").attach(survey_stream)
	preload("res://tools/broad_terrace.gd").install(survey_stream)
	HitchProbe.mark("startup.hooks_and_initial_callbacks", _probe_t)
	if not has_meta("base_map_only"):
		_probe_t = Time.get_ticks_usec()
		add_child(preload("res://assets/east_scenery.scn").instantiate())
		HitchProbe.mark("startup.east_scenery", _probe_t)
		_probe_t = Time.get_ticks_usec()
		preload("res://tools/monroe_tower.gd").install(survey_stream)
		preload("res://tools/bank_street_fronts.gd").install(survey_stream)
		HitchProbe.mark("startup.landmark_install_hooks", _probe_t)
		_probe_t = Time.get_ticks_usec()
		add_child(preload("res://tools/bank_street_fronts.gd").new().assemble())
		HitchProbe.mark("startup.bank_street_fronts_assemble", _probe_t)
		_probe_t = Time.get_ticks_usec()
		add_child(preload("res://tools/monroe_tower.gd").new().assemble())
		HitchProbe.mark("startup.monroe_tower_assemble", _probe_t)
		_probe_t = Time.get_ticks_usec()
		preload("res://tools/franklin_roof.gd").install(survey_stream)
		add_child(preload("res://tools/franklin_station_fronts.gd").new().assemble())
		HitchProbe.mark("startup.franklin_station_fronts_assemble", _probe_t)
		_probe_t = Time.get_ticks_usec()
		church_hill = preload("res://church_hill_runtime.gd").new()
		church_hill.name = "ChurchHill"
		add_child(church_hill)
		church_hill.install(self)
		_mount_vcu_health_campus()
		HitchProbe.mark("startup.church_hill_install", _probe_t)
		_probe_t = Time.get_ticks_usec()
		INPUT_SETTINGS.apply_defaults()
	var interactions := {&"kayak": KEY_K, &"recover": KEY_T}
	for action: StringName in interactions:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = interactions[action]
		InputMap.action_add_event(action, key)
	body = CharacterBody3D.new()
	body.name = "Truck"
	body.collision_layer = TRUCK_LAYER
	body.collision_mask = TRUCK_MASK
	body.floor_snap_length = 0.8
	body.floor_max_angle = deg_to_rad(42)
	body.safe_margin = 0.015
	truck = body
	add_child(body)
	# Rounded axle volumes sweep over terrain triangle joins without a flat box
	# catching its leading lower edge on small changes in uphill grade.
	for axle: float in [-0.95, 0.95]:
		var shape := CollisionShape3D.new()
		var hull := CapsuleShape3D.new()
		hull.radius = 0.86
		hull.height = 1.9
		shape.shape = hull
		shape.position = Vector3(0, 0.95, axle)
		body.add_child(shape)
	gladys.name = "SUAV"
	body.add_child(gladys)
	walker = WALKER.new(preload("res://assets/ren/ren.glb"))
	walker.name = "Wilson"
	walker.visibility_changed.connect(_sync_driver)
	walker.collision_mask = WALK_MASK | TRUCK_LAYER | GUARDRAIL_LAYER
	walker.fell_through.connect(_on_walker_fell_through)
	add_child(walker)
	recovery_system = RECOVERY.new()
	recovery_system.configure({
		"support_mask": SUPPORT_MASK,
		"obstacle_mask": 1 | GUARDRAIL_LAYER,
		"void_y": -25.0,
		"traffic_query": Callable(self, "_recovery_traffic_blocks"),
	})
	campaign = CAMPAIGN.new(campaign_path)
	add_child(campaign)
	permit = PERMIT.new()
	permit.campaign = campaign
	permit.name = "FranklinPermit"
	add_child(permit)
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 67.0
	camera.far = 1100.0
	add_child(camera)
	sun = DirectionalLight3D.new()
	daylight = add_lighting().environment
	laptop_mode = OS.get_cmdline_user_args().has("--laptop")
	graphics_settings = GFX_SETTINGS.new()
	graphics_settings.load_from_disk(laptop_mode)
	get_window().size_changed.connect(_update_render_scale)
	graphics_settings.apply_to_scene(self, get_viewport(), get_window(), true)
	graphics_menu = GFX_MENU.new()
	graphics_menu.name = "GraphicsSettingsMenu"
	add_child(graphics_menu)
	graphics_menu.setup(graphics_settings, self, laptop_mode)
	var panorama := ShaderMaterial.new()
	panorama.shader = preload("res://art_style/richmond_day.gdshader")
	panorama.set_shader_parameter("clouds", preload("res://assets/shockoe_materials/kloofendal_48d_partly_cloudy_puresky_1k.hdr"))
	daylight.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	daylight.sky.sky_material = panorama
	daylight.tonemap_mode = Environment.TONE_MAPPER_ACES
	daylight.tonemap_exposure = 0.78
	daylight.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	daylight.ambient_light_color = Color("d3dae3")
	daylight.ambient_light_sky_contribution = 0.18
	daylight.ambient_light_energy = 0.80
	daylight.background_energy_multiplier = 0.85
	sun.light_color = Color("faf5ef")
	if cinematic:
		preload("res://art_style/cinematic.gd").apply(daylight, sun, get_viewport())
	HitchProbe.mark("startup.body_walker_camera_lighting_hud", _probe_t)
	_probe_t = Time.get_ticks_usec()
	build_hud(network.attribution)
	gps = GPS_NAV.new()
	gps.name = "GPSNavigator"
	add_child(gps)
	gps.setup(self, hud_canvas)
	HitchProbe.mark("startup.hud_gps", _probe_t)
	_probe_t = Time.get_ticks_usec()
	add_child(river)
	HitchProbe.mark("startup.river_add", _probe_t)
	_probe_t = Time.get_ticks_usec()
	world_interactions = WORLD_INTERACTION.new()
	world_interactions.name = "WorldInteractions"
	add_child(world_interactions)
	world_interactions.install(self)
	campaign.saved.connect(show_save_message.bind("Progress saved"))
	campaign.save_failed.connect(show_save_message)
	await reset_spawn()
	HitchProbe.mark("startup.reset_spawn", _probe_t)
	_probe_t = Time.get_ticks_usec()
	if initialized:
		_report_startup("Checking ground support",
			"Local streets are attached. Confirming the starting position.", 0.32,
			{"streets": "done", "position": "active", "support": "pending", "nearby": "pending"})
		permit.place()
	if permit.available:
		story = STORY.new()
		story.driver = self
		story.campaign = campaign
		add_child(story)
		story.place()
		opening = OPENING.new()
		opening.driver = self
		opening.campaign = campaign
		opening.story = story
		add_child(opening)
		opening.place()
		tour = TOUR.new()
		tour.driver = self
		tour.campaign = campaign
		tour.story = story
		add_child(tour)
		tour.place()
		facades = FACADES.new()
		facades.driver = self
		add_child(facades)
		ambient = AMBIENT.new()
		add_child(ambient)
		if OS.get_environment("RVA_TRAFFIC_TRIAL") != "0":
			traffic = TRAFFIC.new()
			add_child(traffic)
			ambient.traffic_ref = traffic
			if graphics_settings != null:
				var env_density := OS.get_environment("RVA_TRAFFIC_DENSITY")
				if env_density.is_empty() or not env_density.is_valid_float():
					traffic.set_density(graphics_settings.traffic_density)
		sync_cargo()
		if session_mode:
			await restore_pedestrian()
	if initialized:
		_report_startup("Preparing the city view",
			"Starting position placed. Warming shared street materials.", 0.48,
			{"streets": "done", "position": "done", "support": "pending", "nearby": "active"})
	if not campaign.error.is_empty():
		show_save_message(campaign.error)
	HitchProbe.mark("startup.story_facade_ambient_traffic", _probe_t)
	_probe_t = Time.get_ticks_usec()
	await prewarm_compatibility_shaders()
	HitchProbe.mark("startup.prewarm_shaders", _probe_t)
	_probe_t = Time.get_ticks_usec()
	day_night = DAY_NIGHT.new()
	add_child(day_night)
	day_night.setup(self, daylight, sun, survey_stream, gladys)
	HitchProbe.mark("startup.day_night_setup", _probe_t)
	_probe_t = Time.get_ticks_usec()
	var startup_ok := false
	if initialized:
		startup_ok = await _await_startup_readiness()
	elif startup_error.is_empty():
		_fail_startup("Starting street unavailable",
			boundary_message if not boundary_message.is_empty() else "Road support could not be confirmed at the starting position.")
	if startup_ok:
		_report_startup("Ready", "Starting position supported. Entering Richmond.", 1.0,
			{"streets": "done", "position": "done", "support": "done", "nearby": "done"})
		session_locked = false
		startup_revealed = true
		deferred_ready = true
		deferred_ready_changed.emit(true)
		if startup_screen != null:
			startup_screen.fade_out(0.32)
	else:
		startup_revealed = false
	if OS.is_debug_build():
		add_child(preload("res://dev_teleport.gd").new())
	add_child(preload("res://dev_time_control.gd").new())
	HitchProbe.mark("startup.await_readiness", _probe_t)
	HitchProbe.milestone("ready.session_ready")
	session_ready.emit()


func _report_startup(heading: String, detail: String, progress: float, steps: Dictionary) -> void:
	var signature := "%s|%s|%.2f|%s" % [heading, detail, progress, str(steps)]
	if signature == _last_startup_signature:
		return
	_last_startup_signature = signature
	_last_startup_steps = steps.duplicate(true)
	if startup_screen != null and is_instance_valid(startup_screen):
		startup_screen.set_state(heading, detail, progress, steps)
	startup_progress.emit(heading, detail, progress, steps)


func _fail_startup(heading: String, detail: String) -> void:
	startup_error = detail
	startup_revealed = false
	var steps := {}
	for key: String in ["streets", "position", "support", "nearby"]:
		var state := str(_last_startup_steps.get(key, "pending"))
		if state == "done":
			steps[key] = "done"
		elif state == "active":
			steps[key] = "error"
		else:
			steps[key] = "pending"
	if not steps.values().has("error"):
		steps["support"] = "error"
	_report_startup(heading, detail, 0.0, steps)


## Keep the curtain up until the first playable frame is genuinely ready:
## the active pose is supported, the camera is above the ground, and the
## streamer has finished nearby collision and visual work.
func _await_startup_readiness() -> bool:
	startup_settling = true
	startup_error = ""
	var started_msec := Time.get_ticks_msec()
	while true:
		if Time.get_ticks_msec() - started_msec > 180000:
			startup_settling = false
			_fail_startup("Starting area incomplete",
				"Nearby streets did not finish loading. Your starting position was not revealed.")
			return false
		var pose_error := _startup_pose_failure()
		if not pose_error.is_empty():
			startup_settling = false
			_fail_startup("Starting position unavailable", pose_error)
			return false
		var focus := _startup_stream_focus()
		survey_stream.set_focus(focus)
		var support_ok := _startup_pose_settled()
		if support_ok:
			_close_startup_stream(focus)
		var infrastructure_ok := _startup_infrastructure_done()
		var streets_ok: bool = infrastructure_ok and not bool(survey_stream.is_streaming())
		if streets_ok and support_ok:
			var camera_error := _startup_camera_failure()
			if not camera_error.is_empty():
				startup_settling = false
				_fail_startup("Starting view unavailable", camera_error)
				return false
			startup_settling = false
			return true
		var steps := {
			"streets": "done" if streets_ok else "active",
			"position": "done",
			"support": "done" if support_ok else "active",
			"nearby": "done" if streets_ok else "active",
		}
		if not support_ok:
			_report_startup("Checking ground support",
				"Waiting for the starting vehicle or walker to settle onto the street.",
				0.58, steps)
		elif not infrastructure_ok:
			_report_startup("Finishing nearby blocks",
				"Waiting for overpass structures to finish building.",
				0.82, steps)
		else:
			_report_startup("Finishing nearby blocks",
				"Waiting for nearby collision and street detail to finish loading.",
				0.82, steps)
		if support_ok:
			await get_tree().process_frame
		else:
			await get_tree().physics_frame
	return false


## The deferred overpass builder probes remote crossings through the same
## streamer. Keep the curtain up until it has built and restored the live
## focus, so it cannot restart streaming during the reveal fade.
func _startup_infrastructure_done() -> bool:
	if _startup_infrastructure_ready:
		return true
	var overpass := get_parent().get_node_or_null("OverpassStructurePilot")
	if overpass == null or not overpass.has_method("is_build_complete"):
		_startup_infrastructure_ready = true
		return true
	if not bool(overpass.is_build_complete()):
		return false
	_startup_infrastructure_ready = true
	_startup_stream_closed_at = Vector2.INF
	return true


func _startup_stream_focus() -> Vector3:
	if on_foot:
		return walker.global_position
	return body.global_position + heading() * minf(absf(speed) * 3.5, 95.0)


## Re-run the existing collision-first synchronous pass until the focus
## dependency closure stops growing. This makes the normal streamer's next
## spatial scan a no-op, so unlocking gameplay cannot immediately restart
## streaming over the reveal fade.
func _close_startup_stream(focus: Vector3) -> void:
	var xz := Vector2(focus.x, focus.z)
	if _startup_stream_closed_at.distance_squared_to(xz) < 0.0004:
		return
	_startup_stream_closed_at = xz
	var probe_started := Time.get_ticks_usec()
	var previous_resident := -1
	for _pass: int in range(12):
		survey_stream.set_focus(focus)
		survey_stream.load_now(focus)
		var resident := int(survey_stream.metrics().get("resident", 0))
		if resident == previous_resident:
			break
		previous_resident = resident
	HitchProbe.mark("startup.close_stream", probe_started)


func _step_startup_settle(_delta: float) -> void:
	if not initialized or deferred_ready:
		return
	if on_foot:
		if walker == null or not walker.is_inside_tree() or walker.is_on_floor():
			return
		if not _startup_pose_failure().is_empty():
			return
		walker.velocity = Vector3(0.0, -4.0, 0.0)
		walker.move_and_slide()
		walker.velocity = Vector3.ZERO
		walker.reset_physics_interpolation()
		update_walk_camera()
		return
	if body == null or not body.is_inside_tree() or body.is_on_floor():
		return
	if not _startup_pose_failure().is_empty():
		return
	body.velocity = Vector3(0.0, -4.0, 0.0)
	body.move_and_slide()
	body.velocity = Vector3.ZERO
	body.rotation = Vector3(0.0, yaw, 0.0)
	body.reset_physics_interpolation()
	update_drive_camera(1.0)


func _startup_pose_settled() -> bool:
	if on_foot:
		return walker != null and walker.visible and walker.is_on_floor()
	return body != null and body.is_on_floor()


func _startup_pose_failure() -> String:
	if on_foot:
		if walker == null or not walker.visible:
			return "Wilson is not visible at the restored walkway."
		var feet := walker.global_position
		if not feet.is_finite():
			return "Wilson's starting position is invalid."
		var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.4,
			feet - Vector3.UP * 1.5, WALK_MASK, [walker.get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.normal.y < cos(walker.floor_max_angle):
			return "Walkway support is missing at Wilson's starting position."
		if absf(float(hit.position.y) - feet.y) > 0.65:
			return "Wilson is not standing on the starting walkway."
		return ""
	if body == null:
		return "SUAV has not been placed."
	var at := body.global_position
	if not at.is_finite():
		return "SUAV's starting position is invalid."
	if absf(at.y - (startup_ground_y + 0.04)) > 0.75:
		return "SUAV left the supported starting street."
	var forward := heading()
	if not road_supports(at, forward):
		return "Wheel support is missing at the starting position."
	var center := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.1,
		at - Vector3.UP * 2.2, SUPPORT_MASK, [body.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(center)
	if hit.is_empty() or hit.normal.y < cos(body.floor_max_angle):
		return "Ground support is missing under SUAV."
	return ""


func _startup_camera_failure() -> String:
	if camera == null or not camera.current:
		return "The starting camera is not active."
	var at := camera.global_position
	if not at.is_finite():
		return "The starting camera position is invalid."
	if on_foot:
		var feet := walker.global_position
		if at.y < feet.y + 0.6:
			return "The starting camera is below the walkway."
		if at.distance_to(feet) > 14.0 or at.distance_to(feet) < 1.0:
			return "The starting camera is not aligned with Wilson."
		return ""
	var truck := body.global_position
	if at.y < truck.y + 0.8 or at.y < startup_ground_y + 0.5:
		return "The starting camera is below the road."
	if at.distance_to(truck) > 22.0 or at.distance_to(truck) < 2.0:
		return "The starting camera is not aligned with SUAV."
	return ""


# Only scale the 3D buffer. The dashboard and map stay at window resolution.
func _update_render_scale() -> void:
	if graphics_settings != null and sun != null:
		get_viewport().scaling_3d_scale = graphics_settings.effective_render_scale(get_window().size, sun.shadow_enabled)
		return
	var scale_factor := 1.0 if sun.shadow_enabled else 0.75
	if laptop_mode:
		var pixels := maxi(1, get_window().size.x * get_window().size.y)
		var budget := 1600.0 * 900.0 if sun.shadow_enabled else 1280.0 * 720.0
		scale_factor = minf(scale_factor, sqrt(budget / pixels))
	get_viewport().scaling_3d_scale = maxf(0.25, scale_factor)


func _toggle_quick_quality() -> void:
	var enable_shadows := not sun.shadow_enabled
	if graphics_settings != null:
		if enable_shadows:
			graphics_settings.set_shadows(GFX_SETTINGS.SHADOW_NEAR if laptop_mode else GFX_SETTINGS.SHADOW_FULL)
			graphics_settings.set_render_scale(1.0)
		else:
			graphics_settings.set_shadows(GFX_SETTINGS.SHADOW_OFF)
			graphics_settings.set_render_scale(0.75)
		graphics_settings.apply_to_scene(self, get_viewport(), get_window(), true)
	else:
		sun.shadow_enabled = enable_shadows
		_update_render_scale()


func open_graphics_menu() -> void:
	if graphics_menu == null:
		return
	if graphics_menu.is_open():
		graphics_menu.close(false)
	else:
		graphics_menu.open()


func _unhandled_key_input(event: InputEvent) -> void:
	if not startup_revealed:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F7:
		open_graphics_menu()
		get_viewport().set_input_as_handled()


# Keep large buildings and the skyline. Individual street maples have
# tens of thousands of triangles, even when barely visible down a block.
func _limit_distant_detail() -> void:
	for branch in get_parent().get_children():
		if branch == survey_stream:
			survey_stream.cell_ready.connect(_limit_cell_detail)
		_limit_cell_detail("", branch)


func _limit_cell_detail(_path: String, branch: Node) -> void:
	var probe_started := Time.get_ticks_usec()
	for part in branch.find_children("StreetMaple*", "MeshInstance3D", true, false):
		if part.visibility_range_end == 0 or part.visibility_range_end > 160:
			part.visibility_range_end = 160.0
			part.visibility_range_end_margin = 12.0
	HitchProbe.mark("cb.limit_cell_detail", probe_started)


func prewarm_compatibility_shaders() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return
	if camera == null or not is_inside_tree():
		return
	var holder := Node3D.new()
	holder.name = "ShaderPrewarm"
	holder.position = Vector3(0.0, 0.0, -1.6)
	camera.add_child(holder)
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 1.0, 1.0))
	var dummy_tex := ImageTexture.create_from_image(image)
	var tri := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.01, -0.01, 0), Vector3(0.01, -0.01, 0), Vector3(0.0, 0.01, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.UP])
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, -1, 1, 0, 0, -1, 1, 0, 0, -1])
	tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var variants := [
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.5, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, true, true, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, true, true, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.3, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, true, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, true, true, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, true, false, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.1, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.CULL_DISABLED, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_UNSHADED],
	]
	var materials_to_warm: Array[Material] = []
	for spec: Array in variants:
		var mat := StandardMaterial3D.new()
		mat.transparency = spec[0]
		mat.cull_mode = spec[1]
		mat.normal_enabled = spec[2]
		if spec[2]:
			mat.normal_texture = dummy_tex
		if spec[3]:
			mat.roughness_texture = dummy_tex
		if spec[4]:
			mat.albedo_texture = dummy_tex
		mat.metallic = spec[5]
		mat.shading_mode = spec[6]
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		materials_to_warm.append(mat)
	var lawn := ShaderMaterial.new()
	lawn.shader = SCHOOL_LAWN
	lawn.set_shader_parameter("aerial", dummy_tex)
	lawn.set_shader_parameter("lawn_xz", Vector4.ZERO)
	materials_to_warm.append(lawn)
	# Compile the same shared terrain shaders that streamed blocks use.
	# Only the tiny warmup triangle is submitted, never a full terrain tile.
	for shader in [FRANKLIN_BANK, preload("res://tools/capitol_lawn.gdshader"),
			preload("res://art_style/upper_walk.gdshader"),
			preload("res://art_style/jefferson_yards.gdshader"),
			preload("res://art_style/clear_line_fill.gdshader"),
			preload("res://art_style/street_foliage.gdshader"),
			preload("res://tools/station_masonry.gdshader"),
			preload("res://tools/station_apron.gdshader")]:
		var terrain := ShaderMaterial.new()
		terrain.shader = shader
		for param in shader.get_shader_uniform_list():
			if param.name in ["aerial", "paths", "grain"] or "Texture2D" in String(param.hint_string):
				terrain.set_shader_parameter(param.name, dummy_tex)
		materials_to_warm.append(terrain)
	materials_to_warm.append(preload("res://assets/shockoe_materials/display_glass.tres"))
	for mat: Material in materials_to_warm:
		var mi := MeshInstance3D.new()
		mi.mesh = tri
		mi.material_override = mat
		holder.add_child(mi)
	var lbl := Label3D.new()
	lbl.text = "."
	lbl.pixel_size = 0.0005
	holder.add_child(lbl)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	holder.queue_free()


func reset_spawn() -> void:
	if games != null:
		games.cancel()
	initialized = false
	_startup_stream_closed_at = Vector2.INF
	recovery_poll = 0.0
	if recovery_system != null:
		recovery_system.clear_history()
	seat_driver()
	var pose: Dictionary = CHECKPOINTS.vehicle(network, campaign.data.session.checkpoint) if session_mode else {
		"xz": network.spawn_xz, "direction": network.spawn_direction_xz}
	var spawn: Array = pose.xz
	var at := Vector3(spawn[0], 0, spawn[1])
	survey_stream.load_now(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ground := road_height(at)
	if not is_finite(ground) and session_mode:
		spawn = network.spawn_xz
		at = Vector3(spawn[0], 0, spawn[1])
		pose.direction = network.spawn_direction_xz
		survey_stream.load_now(at)
		await get_tree().physics_frame
		await get_tree().physics_frame
		ground = road_height(at)
		show_save_message("Checkpoint surface unavailable. Recovered at East Main.")
	if not is_finite(ground):
		boundary_message = "Starting street failed to load. Press R to retry."
		push_error("Free Drive requires prebuilt road collision at spawn.")
		update_hud()
		return
	var direction: Array = pose.direction
	yaw = atan2(float(direction[0]), float(direction[1]))
	startup_ground_y = ground
	body.position = Vector3(at.x, ground + 0.04, at.z)
	body.rotation = Vector3(0.0, yaw, 0.0)
	body.velocity = Vector3.ZERO
	speed = 0
	bounce_velocity = Vector3.ZERO
	bounce_cooldown = 0.0
	boundary_message_timer = 0.0
	gladys.update_motion(0, 0, false, false)
	boundary_message = ""
	checkpoint_index = 0
	update_drive_camera(1.0)
	if session_mode and opening != null:
		await restore_pedestrian()
	initialized = true
	recovery_poll = 0.0
	_record_current_pose()
	update_hud()


func update_daylight(at: Vector3) -> void:
	# Both landings and the boat share the same adaptation at water level.
	var nearest := Geometry3D.get_closest_point_to_segment(at, river.DOCKS[0], river.DOCKS[1])
	var city := 0.0 if river.afloat else smoothstep(100.0, 260.0, at.distance_to(nearest))
	var exposure := lerpf(0.50, 0.73 if cinematic else 0.78, city)
	if daylight.tonemap_exposure != exposure:
		daylight.tonemap_exposure = exposure
		daylight.ambient_light_energy = lerpf(0.48, 0.68 if cinematic else 0.80, city)
		daylight.fog_density = lerpf(0.00135, 0.0021 if cinematic else 0.0017, city)


func _interaction_claimed(action: StringName) -> bool:
	if world_interactions == null:
		return false
	return world_interactions.was_consumed(action) or world_interactions.owns_input(action)


func _is_walkable_step_collider(col: KinematicCollision3D) -> bool:
	var collider := col.get_collider() as CollisionObject3D
	if collider == null:
		return false
	if collider.collision_layer & (BASE_ROAD | SIDEWALK_LAYER | METRO_ROAD):
		return true
	return collider.name == &"TerrainCollision"


func _physics_process(delta: float) -> void:
	var _probe_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
	if world_interactions != null:
		world_interactions.step(delta)
	_probe_t = HitchProbe.mark("phys.world_interactions", _probe_t)
	if startup_settling:
		_step_startup_settle(delta)
	if not initialized or session_locked or Engine.get_physics_frames() < input_resume_frame:
		return
	if tour != null and tour.map != null and tour.map.is_open:
		update_hud()
		return
	if story != null and story.opened:
		update_hud()
		return
	if command_wheel != null and command_wheel.is_open:
		update_hud()
		return
	if recovery_busy or (graphics_menu != null and graphics_menu.is_open()):
		update_hud()
		return
	# A fixed time preset applies once. Do not overwrite it on the next physics tick.
	_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
	if day_night == null or not day_night.enabled:
		update_daylight(walker.position if on_foot else body.position)
	_probe_t = HitchProbe.mark("phys.daylight", _probe_t)
	if not on_foot:
		_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
		var near_river := river.shore_info(body.position)
		if near_river.get("valid", false):
			river.marker_want = true
			river.marker.position = (near_river.launch_pos as Vector3) + Vector3.UP * 2.6
			river.marker.pixel_size = 0.01
			river.marker.text = "◆  JAMES RIVER  (E to exit · K to kayak)"
		elif river.guiding:
			river.guide_marker(body.position)
		else:
			river.marker_want = false
		_probe_t = HitchProbe.mark("phys.shore_info", _probe_t)
	if on_foot and river.travel(self,delta):
		HitchProbe.mark("phys.river_travel", _probe_t)
		return
	_probe_t = HitchProbe.mark("phys.river_travel", _probe_t)
	if Input.is_action_just_pressed("retry"):
		reset_spawn()
		return
	if Input.is_action_just_pressed("recover"):
		if river != null and river.afloat:
			show_interaction("Recovery is unavailable on the river. Press R to return to the launch.")
		else:
			recover_to_safe(RECOVERY.REASON_MANUAL)
		update_hud()
		return
	if Input.is_action_just_pressed("quality"):
		_toggle_quick_quality()
	if ambient != null:
		_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
		var focus := walker.global_position if on_foot else body.global_position
		ambient.update_population(delta, focus)
		if traffic != null:
			traffic.update_traffic(delta, self, focus)
		_probe_t = HitchProbe.mark("phys.population", _probe_t)
	interaction_time = maxf(0.0, interaction_time - delta)
	if world_interactions != null and world_interactions.was_consumed(&"vehicle_interact"):
		if world_interactions.action_succeeded(&"vehicle_interact"):
			update_hud()
			return
	if Input.is_action_just_pressed(&"vehicle_interact") and not _interaction_claimed(&"vehicle_interact"):
		if on_foot and permit.accepts_at(walker.global_position, STREET_MASK | TRUCK_LAYER):
			permit.phase = PERMIT.Phase.ISSUED
			show_interaction("Keep deliveries here, or close the bay for walking space.")
		elif interact_with_truck():
			update_hud()
			return
	if on_foot:
		_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
		var keep := Input.is_action_just_pressed(&"permit_keep") and not _interaction_claimed(&"permit_keep")
		var close := Input.is_action_just_pressed(&"permit_close") and not _interaction_claimed(&"permit_close")
		if (keep or close) and permit.choose_at(walker.global_position, STREET_MASK | TRUCK_LAYER):
			if not permit.complete(PERMIT.Phase.KEEP if keep else PERMIT.Phase.CLOSE):
				show_interaction("Could not save the pilot decision. Try again.")
		_probe_t = HitchProbe.mark("phys.permit", _probe_t)
		var ahead := Vector3(sin(walk_yaw), 0, cos(walk_yaw))
		var previous_feet := walker.position
		walker.walk(delta, ahead)
		_probe_t = HitchProbe.mark("phys.walker_walk", _probe_t)
		var displacement := walker.position - previous_feet
		movement_audio.walk(Vector2(displacement.x, displacement.z).length(), delta,
			walker.is_on_floor() and not walker._rolling and not walker._climbing)
		_probe_t = HitchProbe.mark("phys.walk_audio", _probe_t)
		_puff_timer = maxf(0.0, _puff_timer - delta)
		if walker.roll_dip > 0.15 and _puff_timer <= 0.0:
			_puff_timer = 0.08
			var r_vel := Vector3(randf_range(-0.6, 0.6), randf_range(0.5, 1.1), randf_range(-0.6, 0.6))
			_spawn_puff(walker.global_position + Vector3(randf_range(-0.2, 0.2), 0.15, randf_range(-0.2, 0.2)), r_vel, Color(0.84, 0.79, 0.70, 0.45), 0.48, 0.42)
		var passage := get_node_or_null("../VCUHealthCampus/CapitolPassage")
		if passage: passage.cross_sill(walker)
		_probe_t = HitchProbe.mark("phys.walk_fx", _probe_t)
		_observe_recovery(delta)
		_probe_t = HitchProbe.mark("phys.observe_recovery", _probe_t)
		survey_stream.set_focus(walker.global_position)
		_probe_t = HitchProbe.mark("phys.survey_focus", _probe_t)
		road_poll -= delta
		if road_poll <= 0:
			road_poll = 0.2
			var _street_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
			update_street(walker.global_position)
			HitchProbe.mark("phys.street_poll", _street_t)
		_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
		update_walk_camera()
		_probe_t = HitchProbe.mark("phys.walk_camera", _probe_t)
		hud_poll -= delta
		if hud_poll <= 0.0:
			hud_poll = 0.1
			var _hud_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
			update_hud()
			HitchProbe.mark("phys.walk_hud", _hud_t)
		return
	if opening != null and opening.engine_blocked():
		speed = 0
		body.velocity = Vector3.ZERO
		gladys.update_motion(0,0,false,false)
		boundary_message = "SUAV needs a jump-start · %s to step out" % INPUT_SETTINGS.label_for(&"vehicle_interact")
		update_hud()
		return
	var gas := Input.get_action_strength("gas")
	var brake := Input.get_action_strength("brake")
	var rolling := games.mode == Games.Mode.ROLL
	var coasting := rolling and games.launched
	if coasting:
		gas = 0.0
	var accel := RECOVERY_ACCELERATION if recovery_remaining > 0.0 else ACCELERATION
	recovery_remaining = maxf(0.0, recovery_remaining - delta)
	bounce_cooldown = maxf(0.0, bounce_cooldown - delta)
	if boundary_message_timer > 0.0:
		boundary_message_timer = maxf(0.0, boundary_message_timer - delta)
		if boundary_message_timer <= 0.0:
			boundary_message = ""
	var handbrake := Input.is_physical_key_pressed(KEY_SPACE) and absf(speed) > 1.5
	if handbrake:
		speed = move_toward(speed, 0.0, 5.5 * delta)
	elif brake > 0:
		speed = move_toward(speed, 0.0 if speed > 0.15 else -5.0, 10.0 * brake * delta)
	elif coasting:
		var normal := body.get_floor_normal() if body.is_on_floor() else Vector3.UP
		speed = games.coast_speed(speed, normal, heading(), delta)
	elif gas > 0:
		speed = move_toward(speed, TOP_SPEED, accel * gas * delta)
		if rolling:
			speed = minf(speed, Games.LAUNCH)
	else:
		speed = move_toward(speed, 0, 3.0 * delta)
	var steering := Input.get_axis("left", "right")
	var steer_mult := 1.65 if handbrake else 1.0
	yaw -= steering * steer_mult * speed / WHEELBASE * tan(0.46) * delta
	body.rotation.y = yaw
	var forward := heading()
	bounce_velocity = bounce_velocity.move_toward(Vector3.ZERO, 14.0 * delta)
	var move_vel := forward * speed + bounce_velocity
	var destination := body.position + move_vel * delta
	body.velocity.x = move_vel.x
	body.velocity.z = move_vel.z
	if body.is_on_floor():
		body.velocity.y = -1.0
	else:
		body.velocity.y -= 20.0 * delta
	var before := body.position
	body.move_and_slide()
	var travelled := Vector2(body.position.x - before.x, body.position.z - before.z).length()
	_puff_timer = maxf(0.0, _puff_timer - delta)
	if body.is_on_floor() and _puff_timer <= 0.0:
		var do_drift := handbrake and absf(speed) > 4.0
		var do_offroad := false
		if not do_drift and absf(speed) > 6.5:
			var rq := PhysicsRayQueryParameters3D.create(body.position + Vector3.UP * 0.8, body.position - Vector3.UP * 1.2, BASE_ROAD | METRO_ROAD)
			do_offroad = get_world_3d().direct_space_state.intersect_ray(rq).is_empty()
		if do_drift or do_offroad:
			_puff_timer = 0.055 if do_drift else 0.09
			var right_dir := Vector3(-forward.z, 0.0, forward.x)
			var p_color := Color(0.84, 0.82, 0.78, 0.42) if do_drift else Color(0.72, 0.62, 0.48, 0.46)
			for side: float in [-0.72, 0.72]:
				var w_pos := body.position - forward * 1.35 + right_dir * side + Vector3.UP * 0.22
				var w_vel := -forward * 1.6 + right_dir * side * randf_range(0.2, 0.7) + Vector3.UP * randf_range(0.45, 0.95)
				_spawn_puff(w_pos, w_vel, p_color, 0.62 if do_drift else 0.56, 0.48)

	var hit_wall := false
	var broke_guardrail := false
	var best_normal := Vector3.ZERO
	var best_impact := 0.0
	var now_ms := Time.get_ticks_msec()
	for index: int in range(body.get_slide_collision_count()):
		var col := body.get_slide_collision(index)
		var n := col.get_normal()
		if n.y >= 0.7:
			continue
		# Skip low street curbs so the truck rolls smoothly onto sidewalks.
		var step_limit := WALKABLE_STEP_HEIGHT if _is_walkable_step_collider(col) else WALL_STEP_HEIGHT
		if col.get_position().y - body.position.y <= step_limit:
			continue
		var collider := col.get_collider() as Node
		var wall_n := Vector3(n.x, 0.0, n.z)
		if wall_n.length_squared() < 0.0001:
			continue
		wall_n = wall_n.normalized()
		var vel_xz := Vector3(move_vel.x, 0.0, move_vel.z)
		var impact := absf(vel_xz.dot(wall_n))
		if collider != null and collider.is_in_group(&"breakable_guardrail"):
			if bool(collider.get_meta(&"broken", false)):
				continue
			var hits_left := int(collider.get_meta(&"hits_left", GUARDRAIL_HITS))
			var last_hit_ms := int(collider.get_meta(&"last_hit_ms", 0))
			var should_break := impact >= GUARDRAIL_BREAK_SPEED
			if not should_break and now_ms - last_hit_ms >= GUARDRAIL_HIT_COOLDOWN_MS:
				hits_left -= 1
				collider.set_meta(&"hits_left", hits_left)
				collider.set_meta(&"last_hit_ms", now_ms)
				should_break = hits_left <= 0
			if should_break:
				movement_audio.impact(impact)
				collider.set_meta(&"broken", true)
				if collider is CollisionObject3D:
					(collider as CollisionObject3D).collision_layer = 0
				for child: Node in collider.get_children():
					if child is CollisionShape3D:
						(child as CollisionShape3D).disabled = true
				var vis := collider.get_node_or_null("Visual") as Node3D
				if vis != null:
					vis.visible = false
				_spawn_guardrail_debris(collider as Node3D, forward * maxf(absf(speed), 10.0) + Vector3.UP * 4.2)
				add_camera_shake(0.62)
				speed *= 0.82
				broke_guardrail = true
				boundary_message = "Guardrail breached!"
				boundary_message_timer = 1.6
				continue
			else:
				boundary_message = "Guardrail cracked (%d left)" % hits_left
				boundary_message_timer = 1.2
		hit_wall = true
		if impact > best_impact:
			best_impact = impact
			best_normal = wall_n
	# A pair of almost coplanar decks can exhaust every slide on floor normals.
	# Retry only the remaining sweep, keeping wall and ceiling collisions active.
	if not hit_wall and not broke_guardrail and body.is_on_floor() and travelled < absf(speed) * delta * 0.3:
		var lift := Vector3.UP * 0.08
		var remaining := destination - body.position
		remaining.y = 0
		if not body.test_move(body.global_transform, lift):
			body.move_and_collide(lift)
			body.move_and_collide(remaining)
			body.move_and_collide(-lift * 2.0)
			travelled = Vector2(body.position.x - before.x, body.position.z - before.z).length()
	_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
	var speed_ratio := clampf(absf(speed) / TOP_SPEED, 0.0, 1.0)
	var target_roll := -steering * speed_ratio * (0.095 if handbrake else 0.055)
	var target_pitch := -0.025 * gas if (gas > 0 and brake <= 0 and not handbrake) else (0.04 if (brake > 0 and speed > 1.0) else 0.0)
	gladys.rotation.z = lerpf(gladys.rotation.z, target_roll, 1.0 - exp(-9.0 * delta))
	gladys.rotation.x = lerpf(gladys.rotation.x, target_pitch, 1.0 - exp(-8.0 * delta))
	gladys.update_motion(travelled * signf(speed), steering, (brake > 0 or handbrake) and speed >= 0, speed < 0)
	_step_debris(delta)
	distance_driven += travelled
	games.tick(delta, body.position, speed, steering, brake > 0, handbrake, hit_wall or broke_guardrail)
	movement_audio.drive(speed, gas, handbrake, body.is_on_floor())
	if hit_wall and not broke_guardrail and bounce_cooldown <= 0.0 and best_normal != Vector3.ZERO:
		var vel_xz := Vector3(move_vel.x, 0.0, move_vel.z)
		var vn := vel_xz.dot(best_normal)
		if vn < -0.5:
			movement_audio.impact(-vn)
			# Reflect velocity off the building, wall, or side rail with damping.
			# Decompose the reflected velocity once into along-heading speed and the
			# residual bounce impulse so oblique hits do not re-add energy every frame.
			var restitution := 0.48
			var reflected := vel_xz - (1.0 + restitution) * vn * best_normal
			speed = clampf(reflected.dot(forward), -8.0, TOP_SPEED)
			bounce_velocity = reflected - forward * speed
			add_camera_shake(clampf(absf(vn) / 18.0, 0.14, 0.55))
			bounce_cooldown = 0.08
		elif travelled < absf(speed) * delta * 0.3:
			speed *= -0.35
			add_camera_shake(0.18)
			bounce_cooldown = 0.08
	if not body.position.is_finite() or body.position.y < RECOVERY.VOID_Y:
		_auto_recover(RECOVERY.REASON_FELL_THROUGH)
		return
	if body.global_transform.basis.y.dot(Vector3.UP) < RECOVERY.OVERTURNED_UP_DOT:
		_auto_recover(RECOVERY.REASON_OVERTURNED)
		return
	_probe_t = HitchProbe.mark("phys.drive_move", _probe_t)
	_observe_recovery(delta)
	_probe_t = HitchProbe.mark("phys.observe_recovery", _probe_t)
	survey_stream.set_focus(body.global_position + forward * minf(absf(speed) * 3.5, 95.0))
	_probe_t = HitchProbe.mark("phys.survey_focus", _probe_t)
	road_poll -= delta
	if road_poll <= 0:
		road_poll = 0.35
		var _street_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
		update_street(body.global_position)
		update_checkpoints()
		HitchProbe.mark("phys.street_poll", _street_t)
	_probe_t = Time.get_ticks_usec() if HitchProbe.enabled else 0
	_orbit_tick(delta)
	update_drive_camera(1.0 - exp(-14.0 * delta))
	_probe_t = HitchProbe.mark("phys.drive_camera", _probe_t)
	hud_poll -= delta
	if hud_poll <= 0.0:
		hud_poll = 0.1
		var _hud_t := Time.get_ticks_usec() if HitchProbe.enabled else 0
		update_hud()
		HitchProbe.mark("phys.drive_hud", _hud_t)


func restore_pedestrian() -> void:
	var at := CHECKPOINTS.pedestrian(self)
	if not at.is_finite():
		return
	survey_stream.load_now(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3, at - Vector3.UP * 3, WALK_MASK)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < cos(walker.floor_max_angle):
		show_save_message("Walkway unavailable. Recovered in SUAV.")
		return
	at = hit.position + Vector3.UP * 0.025
	var standing := PhysicsShapeQueryParameters3D.new()
	standing.shape = walker.capsule
	standing.collision_mask = WALK_MASK | TRUCK_LAYER
	standing.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * walker.capsule.height * 0.5)
	if not space.intersect_shape(standing, 1).is_empty():
		show_save_message("Walkway blocked. Recovered in SUAV. Use a clear truck door.")
		return
	on_foot = true
	walk_yaw = yaw
	var facing: Vector3 = opening.target_position() - at
	facing.y = 0
	if facing.length_squared() > 0.01:
		walk_yaw = atan2(facing.x, facing.z)
	walker.step_out(at, walk_yaw)
	sync_cargo()
	update_walk_camera()
	recovery_poll = 0.0
	_record_player_immediately()


func _recovery_space() -> PhysicsDirectSpaceState3D:
	if not is_inside_tree():
		return null
	var world := get_world_3d()
	return world.direct_space_state if world != null else null


func _recovery_traffic_blocks(at: Vector3, yaw: float, mode: String) -> bool:
	if traffic == null or not is_instance_valid(traffic):
		return false
	var vehicles_value: Variant = traffic.get("vehicles")
	if not vehicles_value is Array:
		# Older traffic nodes expose only the XZ circle query.
		if traffic.has_method("is_crossing_clear"):
			var legacy_radius: float = RECOVERY.PLAYER_TRAFFIC_RADIUS if mode == "player" else RECOVERY.VEHICLE_TRAFFIC_RADIUS
			return not bool(traffic.call("is_crossing_clear", at, legacy_radius))
		return false
	var traffic_vehicles: Array = vehicles_value
	var truck_fwd := Vector2(sin(yaw), cos(yaw))
	var truck_right := Vector2(-truck_fwd.y, truck_fwd.x)
	var player_radius: float = RECOVERY.PLAYER_RADIUS + TRAFFIC_RECOVERY_MARGIN
	var traffic_half_length := TRAFFIC_HALF_LENGTH + TRAFFIC_RECOVERY_MARGIN
	var traffic_half_width := TRAFFIC_HALF_WIDTH + TRAFFIC_RECOVERY_MARGIN
	var truck_half_length: float = RECOVERY.VEHICLE_LENGTH * 0.5
	var truck_half_width: float = RECOVERY.VEHICLE_WIDTH * 0.5
	for entry: Variant in traffic_vehicles:
		if not entry is Dictionary:
			continue
		var node := (entry as Dictionary).get("node") as Node3D
		if node == null or not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var pos := node.global_position
		if not pos.is_finite() or absf(pos.y - at.y) > TRAFFIC_HEIGHT_BAND:
			continue
		var offset := Vector2(at.x - pos.x, at.z - pos.z)
		if offset.length_squared() > 81.0:
			continue
		var basis := node.global_transform.basis
		var along := Vector2(basis.x.x, basis.x.z)
		if along.length_squared() < 0.0001:
			along = Vector2(basis.z.x, basis.z.z)
		if along.length_squared() < 0.0001:
			if offset.length() < traffic_half_length + truck_half_length:
				return true
			continue
		along = along.normalized()
		var across := Vector2(-along.y, along.x)
		var local_along := offset.dot(along)
		var local_across := offset.dot(across)
		if mode == "player":
			var closest_along := clampf(local_along, -traffic_half_length, traffic_half_length)
			var closest_across := clampf(local_across, -traffic_half_width, traffic_half_width)
			var d_along := local_along - closest_along
			var d_across := local_across - closest_across
			if d_along * d_along + d_across * d_across < player_radius * player_radius:
				return true
			continue
		# Separating-axis test between the target truck box and this traffic box.
		var along_projection := truck_half_length * absf(truck_fwd.dot(along)) \
			+ truck_half_width * absf(truck_right.dot(along))
		if absf(local_along) > traffic_half_length + along_projection:
			continue
		var across_projection := truck_half_length * absf(truck_fwd.dot(across)) \
			+ truck_half_width * absf(truck_right.dot(across))
		if absf(local_across) > traffic_half_width + across_projection:
			continue
		if absf(offset.dot(truck_fwd)) > truck_half_length \
				+ traffic_half_length * absf(along.dot(truck_fwd)) \
				+ traffic_half_width * absf(across.dot(truck_fwd)):
			continue
		if absf(offset.dot(truck_right)) > truck_half_width \
				+ traffic_half_length * absf(along.dot(truck_right)) \
				+ traffic_half_width * absf(across.dot(truck_right)):
			continue
		return true
	return false


func _observe_recovery(delta: float) -> void:
	recovery_poll -= delta
	if recovery_poll > 0.0:
		return
	recovery_poll = RECOVERY_POLL_SECONDS
	_record_safe_position()


func _record_safe_position() -> bool:
	if not initialized or recovery_busy or recovery_system == null or walker == null or body == null:
		return false
	if on_foot:
		if river != null and river.afloat:
			return false
		if not walker.is_on_floor() or walker._climbing or walker._rolling:
			return false
		return _record_player_immediately()
	if not body.position.is_finite():
		return false
	var space := _recovery_space()
	if space == null:
		return false
	var exclude: Array = [walker.get_rid(), body.get_rid()]
	return recovery_system.record_vehicle(space, body.position, yaw, exclude)


## Records a validated on-foot pose right after step_out, before the walker
## reports is_on_floor(). This seeds recovery at session start and on exit.
func _record_player_immediately() -> bool:
	if not on_foot or recovery_busy or recovery_system == null or walker == null:
		return false
	if river != null and river.afloat:
		return false
	var space := _recovery_space()
	if space == null:
		return false
	var exclude: Array = [walker.get_rid(), body.get_rid()]
	var recorded: bool = recovery_system.record_player(space, walker.global_position, walk_yaw, exclude)
	if recorded:
		recovery_poll = 0.0
	return recorded


func _record_current_pose() -> void:
	if on_foot:
		_record_player_immediately()
	else:
		_record_safe_position()


func _auto_recover(reason: String) -> void:
	var restored: bool = await recover_to_safe(reason)
	if not restored:
		# The vehicle must never remain below the world or on its side. The
		# existing checkpoint reset preserves campaign state as a last resort.
		reset_spawn()


func _on_walker_fell_through(from: Vector3, _to: Vector3) -> void:
	if not initialized or recovery_busy or session_locked:
		return
	recover_to_safe(RECOVERY.REASON_FELL_THROUGH, from)


func _recovery_message(reason: String) -> String:
	match reason:
		RECOVERY.REASON_OVERTURNED:
			return "SUAV recovered to the last safe position."
		RECOVERY.REASON_FELL_THROUGH:
			return "Recovered from a fall to the last safe position."
		RECOVERY.REASON_INACCESSIBLE:
			return "Recovered from an inaccessible spot to the last safe position."
		RECOVERY.REASON_STUCK:
			return "Recovered from a blocked spot to the last safe position."
	return "Recovered to the last safe position."


## Restores the newest genuinely safe pose for the current mode. Movement,
## camera and UI only: campaign, inventory and mission state are untouched.
func recover_to_safe(reason: String, from_override := Vector3.INF) -> bool:
	if recovery_system == null or not initialized or session_locked or recovery_busy:
		return false
	if walker == null or body == null:
		return false
	if river != null and river.afloat:
		show_interaction("Recovery is unavailable on the river. Press R to return to the launch.")
		return false
	recovery_busy = true
	var mode := "player" if on_foot else "vehicle"
	var origin: Vector3 = from_override if from_override.is_finite() else (walker.global_position if on_foot else body.position)
	var origin_yaw := walk_yaw if on_foot else yaw
	var exclude: Array = [walker.get_rid(), body.get_rid()]
	var result: Dictionary = await recovery_system.restore(get_tree(), Callable(self, "_recovery_space"),
		survey_stream, mode, reason, origin, origin_yaw, exclude)
	if not bool(result.get("ok", false)):
		show_interaction("Recovery failed - no clear safe position.")
		update_hud()
		recovery_busy = false
		return false
	var target: Vector3 = result.position
	var target_yaw := float(result.get("yaw", origin_yaw))
	if mode == "player":
		walk_yaw = target_yaw
		walker.step_out(target, walk_yaw)
		sync_cargo()
		if survey_stream != null and survey_stream.has_method("set_focus"):
			survey_stream.set_focus(target)
		update_street(target)
		update_walk_camera()
	else:
		if games != null:
			games.cancel()
		speed = 0.0
		bounce_velocity = Vector3.ZERO
		bounce_cooldown = 0.0
		recovery_remaining = 0.0
		body.velocity = Vector3.ZERO
		yaw = target_yaw
		body.position = target
		body.rotation = Vector3(0.0, yaw, 0.0)
		body.reset_physics_interpolation()
		gladys.rotation.x = 0.0
		gladys.rotation.z = 0.0
		gladys.update_motion(0, 0, false, false)
		if survey_stream != null and survey_stream.has_method("set_focus"):
			survey_stream.set_focus(target)
		update_drive_camera(1.0)
		update_street(target)
	recovery_poll = 0.0
	show_interaction(_recovery_message(reason))
	update_hud()
	recovery_busy = false
	return true


func show_save_message(message: String) -> void:
	if save_notice != null:
		save_notice.text = message
		save_notice_until = Time.get_ticks_msec() + 5000


func sync_cargo() -> void:
	walker.set_parcel(campaign.data.opening.parcel or not campaign.data.tour.cargo.is_empty())


func _process(delta: float) -> void:
	_step_puffs(delta)
	if command_wheel != null:
		command_wheel.step(delta)
	if gps != null:
		gps.step(delta)
	if river != null:
		river.step_marker_fade(delta)
	if hud_canvas != null:
		# Reading a dialogue or the map takes over the screen; the play HUD steps
		# aside so overlapping boards never compete with the text.
		var overlay: bool = (story != null and story.opened) or (tour != null and tour.map != null and tour.map.is_open)
		hud_alpha = lerpf(hud_alpha, 0.0 if overlay else 1.0, 1.0 - exp(-16.0 * delta))
		if overlay and hud_alpha <= 0.01:
			hud_alpha = 0.0
		hud_canvas.modulate.a = hud_alpha
		if story != null and story.hint != null:
			story.hint.modulate.a = hud_alpha
		details_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE if overlay else Control.MOUSE_FILTER_STOP
	if details_open and details_panel != null:
		_fit_details_panel()
	if save_plate != null:
		var want_save := Time.get_ticks_msec() < save_notice_until
		var save_rate := 9.0 if want_save else 4.5
		save_notice_alpha = lerpf(save_notice_alpha, 1.0 if want_save else 0.0, 1.0 - exp(-save_rate * delta))
		if save_notice_alpha <= 0.008 and not want_save:
			save_notice_alpha = 0.0
			save_plate.visible = false
			save_notice.visible = false
		else:
			save_plate.visible = true
			save_plate.modulate.a = save_notice_alpha
			save_notice.visible = true
	if interaction_hint != null:
		var climb_hint := on_foot and (river == null or not river.afloat) and walker.can_climb
		var timed_hint := interaction_time > 0.0 and not interaction_message.is_empty()
		var world_prompt := str(world_interactions.prompt()) if world_interactions != null else ""
		var want_hint := timed_hint or climb_hint or not world_prompt.is_empty()
		if timed_hint:
			interaction_hint.text = interaction_message
		elif climb_hint:
			interaction_hint.text = walker.climb_label
		elif not world_prompt.is_empty():
			interaction_hint.text = world_prompt
		var hint_rate := 10.0 if want_hint else 5.5
		interaction_alpha = lerpf(interaction_alpha, 1.0 if want_hint else 0.0, 1.0 - exp(-hint_rate * delta))
		var hint_plate: Control = interaction_plate if interaction_plate != null else interaction_hint
		if interaction_alpha <= 0.008 and not want_hint:
			interaction_alpha = 0.0
			hint_plate.visible = false
			interaction_hint.visible = false
		else:
			hint_plate.visible = true
			hint_plate.modulate.a = interaction_alpha
			interaction_hint.visible = true
	if permit_objective != null:
		var want_permit := not _last_permit_text.is_empty() and not _permit_in_details()
		var permit_rate := 8.5 if want_permit else 5.0
		permit_alpha = lerpf(permit_alpha, 1.0 if want_permit else 0.0, 1.0 - exp(-permit_rate * delta))
		if permit_alpha <= 0.008 and not want_permit:
			permit_alpha = 0.0
			permit_objective.visible = false
		else:
			permit_objective.visible = true
			permit_objective.modulate.a = permit_alpha
		_refresh_objective_visibility()


func _can_orbit() -> bool:
	return initialized and not session_locked and not on_foot and not recovery_busy \
		and not get_tree().paused and not details_open and not (story != null and story.opened) \
		and not (tour != null and tour.map != null and tour.map.is_open) \
		and not (command_wheel != null and command_wheel.is_open) \
		and not (graphics_menu != null and graphics_menu.is_open())


func _orbit_by(motion: Vector2) -> void:
	orbit_angle = wrapf(orbit_angle - motion.x, -PI, PI)
	orbit_pitch = clampf(orbit_pitch + motion.y, -0.29, 0.79)
	orbit_hold = 1.35


func _orbit_tick(dt: float) -> void:
	if not _can_orbit():
		return
	if Input.is_action_just_pressed(&"station_view"):
		orbit_angle = 0.0
		orbit_pitch = 0.0
		orbit_zoom = 8.0
		orbit_hold = 0.0
		return
	# Read the stick directly to leave J (journal) and K (kayak) alone.
	for pad in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if stick.length() > 0.18:
			var amount := clampf((stick.length()-0.18)/0.82, 0.0, 1.0)
			_orbit_by(stick.normalized() * Vector2(3.1,1.65) * dt * amount * amount)
			break
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		orbit_hold = 1.35
	orbit_hold = maxf(0.0, orbit_hold-dt)
	if orbit_hold <= 0.0 and absf(speed) > 1.0:
		orbit_angle = move_toward(orbit_angle,0.0,dt*maxf(0.25,absf(orbit_angle)*4.0))
		orbit_pitch = move_toward(orbit_pitch,0.0,dt*maxf(0.15,absf(orbit_pitch)*4.0))


func _unhandled_input(event: InputEvent) -> void:
	if not startup_revealed:
		return
	if event is InputEventMouse and _can_orbit():
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_orbit_by(event.relative * Vector2(0.006,0.004))
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			orbit_zoom = clampf(orbit_zoom + (-0.8 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), 4.0, 13.0)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_G, KEY_B]:
		if not initialized or session_locked or on_foot or details_open or not games.visible:
			return
		if (story != null and story.opened) or (tour != null and tour.map != null and tour.map.is_open) or (command_wheel != null and command_wheel.is_open):
			return
		if opening != null and opening.engine_blocked():
			return
		games.toggle(Games.Mode.ROLL if event.physical_keycode == KEY_G else Games.Mode.COFFEE, speed, body.position)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F4 and not event.alt_pressed:
		movement_audio.toggle()
		show_interaction("Movement sounds off" if movement_audio.muted else "Movement sounds on")
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_N:
		var overlay_open: bool = (story != null and story.opened) or (tour != null and tour.map != null and tour.map.is_open)
		if not overlay_open and gps != null:
			if gps.active_destination.is_empty() and tour != null and tour.map != null:
				tour.map.open()
				tour.map.select("GPS")
			else:
				gps.toggle_minimap()
				show_interaction("GPS minimap on" if gps.minimap_visible else "GPS minimap off")
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_H:
		var overlay_open: bool = (story != null and story.opened) or (tour != null and tour.map != null and tour.map.is_open)
		if not overlay_open:
			set_details_visible(not details_open)
			get_viewport().set_input_as_handled()
			return
	if command_wheel != null and event is InputEventKey and command_wheel.handle_key(event):
		get_viewport().set_input_as_handled()
		return
	if on_foot and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		walk_yaw = wrapf(walk_yaw - event.relative.x * 0.005, -PI, PI)


func interact_with_truck() -> bool:
	if not on_foot and (absf(speed) > 0.1 or not body.is_on_floor()):
		show_interaction("Stop the truck to get out.")
		return false
	for side: float in [1.0, -1.0]:
		var door := door_position(side)
		if not door.is_finite():
			continue
		if on_foot:
			var feet := walker.global_position
			if feet.distance_to(door) > ENTRY_DISTANCE:
				continue
			var clear := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.85,
				door + Vector3.UP * 0.85, STREET_MASK, [walker.get_rid()])
			if not get_world_3d().direct_space_state.intersect_ray(clear).is_empty():
				continue
			seat_driver()
			recovery_remaining = RECOVERY_SECONDS
			recovery_poll = 0.0
			if permit.phase == PERMIT.Phase.ISSUED:
				permit.phase = PERMIT.Phase.READY
			update_drive_camera(1.0)
			return true
		speed = 0.0
		body.velocity = Vector3.ZERO
		on_foot = true
		games.cancel()
		interaction_time = 0.0
		walk_yaw = yaw
		walker.step_out(door, yaw)
		recovery_poll = 0.0
		update_walk_camera()
		_record_player_immediately()
		return true
	show_interaction("Move beside a clear truck door." if on_foot else "Both truck exits are blocked.")
	return false


func door_position(side: float) -> Vector3:
	var door := body.to_global(Vector3(side * EXIT_DISTANCE, 0, DOOR_FORWARD))
	var space := get_world_3d().direct_space_state
	var floor_ray := PhysicsRayQueryParameters3D.create(door + Vector3.UP * MAX_EXIT_STEP,
		door - Vector3.UP * MAX_EXIT_STEP, WALK_MASK)
	var hit := space.intersect_ray(floor_ray)
	if hit.is_empty() or hit.normal.y < cos(walker.floor_max_angle):
		return Vector3.INF
	door.y = hit.position.y + 0.025
	# Check the standing capsule and the short sweep out from the cab. The truck
	# body is outside this mask. The destination is also clear of the mirrors.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = walker.capsule
	query.collision_mask = WALK_MASK
	query.transform.origin = door + Vector3.UP * (walker.capsule.height * 0.5 + 0.04)
	if not space.intersect_shape(query, 1).is_empty():
		return Vector3.INF
	var toward_cab := body.global_basis.x * side * -0.45
	query.transform.origin += toward_cab + Vector3.UP * maxf(0.0, body.global_position.y - door.y)
	query.motion = -toward_cab
	if not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 1.0:
		return Vector3.INF
	return door


func attach_hill_architecture(path: String, layer: Node) -> void:
	var probe_started := Time.get_ticks_usec()
	var scene := HILL_ARCHITECTURE.get(path.get_file().get_basename()) as PackedScene
	if scene != null and not layer.has_node("ChurchHillArchitecture"):
		var detail := scene.instantiate() as Node3D
		layer.add_child(detail)
		detail.global_transform = Transform3D.IDENTITY
	HitchProbe.mark("cb.attach_hill_architecture", probe_started)


func dress_ground(_path: String, layer: Node) -> void:
	var probe_started := Time.get_ticks_usec()
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if ground == null or ground.mesh == null or ground.material_override != null:
		return
	var bounds := ground.global_transform * ground.get_aabb()
	var flat := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
	var in_bank: bool = not franklin_bank.is_empty() and franklin_bank.bounds.intersects(flat)
	var in_school := SCHOOL_LAWN_BOUNDS.intersects(flat)
	var original := ground.get_active_material(0) as StandardMaterial3D
	if original == null or original.albedo_texture == null:
		return
	var material := ShaderMaterial.new()
	material.shader = FRANKLIN_BANK if in_bank else SCHOOL_LAWN
	material.set_shader_parameter("aerial", original.albedo_texture)
	if in_bank:
		material.set_shader_parameter("bank_origin", franklin_bank.origin)
		material.set_shader_parameter("bank_along", franklin_bank.along)
		material.set_shader_parameter("bank_bounds", franklin_bank.extent)
	elif in_school:
		material.set_shader_parameter("lawn_xz", Vector4(SCHOOL_LAWN_BOUNDS.position.x, SCHOOL_LAWN_BOUNDS.position.y,
			SCHOOL_LAWN_BOUNDS.end.x, SCHOOL_LAWN_BOUNDS.end.y))
	ground.material_override = material
	HitchProbe.mark("cb.dress_ground", probe_started)


func _sync_driver() -> void:
	gladys.set_occupied(not walker.visible)


func seat_driver() -> void:
	on_foot = false
	interaction_time = 0.0
	walker.step_in()


func show_interaction(message: String) -> void:
	interaction_message = message
	interaction_time = 2.0


func update_walk_camera() -> void:
	var ahead := Vector3(sin(walk_yaw), 0, cos(walk_yaw))
	var dip: float = walker.roll_dip
	var aim := walker.global_position + Vector3.UP * (1.40 - dip * 0.48)
	var desired := aim - ahead * 3.25 + Vector3.UP * (1.15 - dip * 0.30)
	var view := PhysicsRayQueryParameters3D.create(aim, desired, WALK_MASK | TRUCK_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(view)
	if not hit.is_empty():
		desired = hit.position.move_toward(aim, 0.18)
	var flat_speed := Vector2(walker.velocity.x, walker.velocity.z).length()
	var target_fov := (72.5 if flat_speed > walker.MAX_SPEED + 0.5 else 67.0) + dip * 3.5
	camera.fov = lerpf(camera.fov, target_fov, 0.16 if dip > 0.01 else 0.12)
	camera.look_at_from_position(desired, aim)


func road_height(at: Vector3, local_only := false) -> float:
	var from := at + Vector3.UP * 1.2 if local_only else Vector3(at.x, 150, at.z)
	var to := at - Vector3.UP * 1.2 if local_only else Vector3(at.x, -50, at.z)
	# Checkpoints use the original street below elevated interchanges.
	if not local_only:
		var base := road_ray_height(from, to, BASE_ROAD)
		if is_finite(base):
			return base
	return road_ray_height(from, to, ROAD_MASK if local_only else METRO_ROAD)


func road_ray_height(from: Vector3, to: Vector3, mask: int) -> float:
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return float(hit.position.y)
	# The road cook clears 2 mm between legacy and new meshes. A tire's point
	# sample can land inside that gap even on an otherwise continuous road.
	for offset: Vector3 in ROAD_SEAM_PROBES:
		query.from = from + offset
		query.to = to + offset
		hit = space.intersect_ray(query)
		if not hit.is_empty():
			return float(hit.position.y)
	return NAN


func road_supports(at: Vector3, forward: Vector3) -> bool:
	var right := Vector3(-forward.z, 0, forward.x)
	for along: float in [-1.35, 1.35]:
		for side: float in [-0.72, 0.72]:
			var probe := at + forward * along + right * side
			var ground := road_ray_height(probe + Vector3.UP * 1.2, probe - Vector3.UP * 1.2, SUPPORT_MASK)
			if not is_finite(ground) or absf(ground - body.position.y) > 1.2:
				return false
	return true


var _street_buckets: Dictionary = {}
var _street_edges: Array = []
var _street_index_ready := false
const STREET_INDEX_CELL := 64.0


## Index the drive network once so the periodic HUD street lookup does not
## rebuild a node dictionary and scan every edge (about 25-39 ms per poll).
func _ensure_street_index() -> void:
	if _street_index_ready:
		return
	_street_index_ready = true
	_street_buckets.clear()
	_street_edges.clear()
	var positions := {}
	for node: Dictionary in network.get("nodes", []):
		positions[node.id] = Vector2(node.xz[0], node.xz[1])
	for edge: Dictionary in network.get("edges", []):
		var a: Variant = positions.get(edge.a)
		if a == null:
			a = positions.get(str(edge.a))
		var b: Variant = positions.get(edge.b)
		if b == null:
			b = positions.get(str(edge.b))
		if a == null or b == null:
			continue
		var va: Vector2 = a
		var vb: Vector2 = b
		var item: Array = [va, vb, String(edge.name), _street_edges.size()]
		_street_edges.append(item)
		var x0 := floori(minf(va.x, vb.x) / STREET_INDEX_CELL)
		var x1 := floori(maxf(va.x, vb.x) / STREET_INDEX_CELL)
		var z0 := floori(minf(va.y, vb.y) / STREET_INDEX_CELL)
		var z1 := floori(maxf(va.y, vb.y) / STREET_INDEX_CELL)
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				var key := Vector2i(x, z)
				if not _street_buckets.has(key):
					_street_buckets[key] = []
				_street_buckets[key].append(item)


func update_street(location: Vector3) -> void:
	_ensure_street_index()
	var at := Vector2(location.x, location.z)
	var best := INF
	var best_road := last_road
	var best_order := -1
	var cx := floori(at.x / STREET_INDEX_CELL)
	var cz := floori(at.y / STREET_INDEX_CELL)
	# The 3x3 window covers every edge within one 64 m cell. Edges outside it
	# are farther than 64 m, so fall back to the full list only when the window
	# finds nothing that close; equal-distance ties keep network edge order.
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var bucket: Variant = _street_buckets.get(Vector2i(cx + dx, cz + dz))
			if bucket == null:
				continue
			for item: Array in bucket:
				var gap := at.distance_to(Geometry2D.get_closest_point_to_segment(at, item[0], item[1]))
				if gap < best or (gap == best and int(item[3]) < best_order):
					best = gap
					best_road = item[2]
					best_order = int(item[3])
	if best >= STREET_INDEX_CELL:
		for item: Array in _street_edges:
			var gap := at.distance_to(Geometry2D.get_closest_point_to_segment(at, item[0], item[1]))
			if gap < best or (gap == best and int(item[3]) < best_order):
				best = gap
				best_road = item[2]
				best_order = int(item[3])
	if best < INF:
		last_road = best_road
	var metro := get_parent().get_node_or_null("TargetAreaRoads")
	if metro != null:
		last_road = metro.nearest_street(location, best, last_road)


func update_checkpoints() -> void:
	var corners: Array = network.corners_xz
	var next := (checkpoint_index + 1) % corners.size()
	var goal: Array = corners[next]
	if Vector2(body.position.x, body.position.z).distance_to(Vector2(goal[0], goal[1])) < 13.0:
		checkpoint_index = next
		if next == 0:
			completed_laps += 1


func _spawn_guardrail_debris(source: Node3D, base_vel: Vector3) -> void:
	if source == null:
		return
	var color: Color = source.get_meta(&"debris_color", Color("9d9990"))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	for i: int in range(2):
		var chunk := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.45, 0.35, 1.35 if i == 0 else 0.95)
		mesh.material = mat
		chunk.mesh = mesh
		chunk.global_transform = source.global_transform
		chunk.position += Vector3(0.3 * (i - 0.5), 0.35, 0.4 * (i - 0.5))
		add_child(chunk)
		var vel := base_vel + Vector3((i * 2 - 1) * 2.2, 2.5 + i * 1.4, (i - 0.5) * 1.8)
		var spin := Vector3(3.2 * (i * 2 - 1), 4.5, -2.8)
		_debris.append({"node": chunk, "vel": vel, "spin": spin, "life": 1.8})


func _step_debris(delta: float) -> void:
	for i: int in range(_debris.size() - 1, -1, -1):
		var item: Dictionary = _debris[i]
		var life := float(item["life"]) - delta
		var node := item["node"] as Node3D
		if life <= 0.0 or node == null:
			if node != null:
				node.queue_free()
			_debris.remove_at(i)
			continue
		var vel: Vector3 = item["vel"]
		vel.y -= 18.0 * delta
		node.position += vel * delta
		node.rotation += (item["spin"] as Vector3) * delta
		item["vel"] = vel
		item["life"] = life


func _spawn_puff(at: Vector3, vel: Vector3, color: Color, start_scale: float, life: float) -> void:
	if _puffs.size() >= 28:
		return
	if _puff_mesh == null:
		_puff_mesh = SphereMesh.new()
		_puff_mesh.radius = 0.25
		_puff_mesh.height = 0.50
		_puff_mesh.radial_segments = 6
		_puff_mesh.rings = 4
	var node := MeshInstance3D.new()
	node.mesh = _puff_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	node.material_override = mat
	node.position = at
	node.scale = Vector3.ONE * start_scale
	add_child(node)
	_puffs.append({"node": node, "mat": mat, "vel": vel, "life": life, "max_life": life, "start_scale": start_scale, "base_alpha": color.a})


func _step_puffs(delta: float) -> void:
	for i: int in range(_puffs.size() - 1, -1, -1):
		var p: Dictionary = _puffs[i]
		var life := float(p["life"]) - delta
		var node := p["node"] as MeshInstance3D
		if life <= 0.0 or node == null:
			if node != null:
				node.queue_free()
			_puffs.remove_at(i)
			continue
		var t := 1.0 - life / float(p["max_life"])
		var vel: Vector3 = p["vel"]
		vel = vel.lerp(Vector3(0.0, 0.45, 0.0), 1.0 - exp(-2.8 * delta))
		node.position += vel * delta
		node.scale = Vector3.ONE * lerpf(float(p["start_scale"]), float(p["start_scale"]) * 2.4, t)
		var mat := p["mat"] as StandardMaterial3D
		var c := mat.albedo_color
		c.a = float(p["base_alpha"]) * (1.0 - t)
		mat.albedo_color = c
		p["vel"] = vel
		p["life"] = life


func add_camera_shake(amount: float) -> void:
	camera_shake = maxf(camera_shake, clampf(amount, 0.0, 1.0))


func update_drive_camera(weight: float) -> void:
	if weight >= 1.0:
		orbit_angle = 0.0
		orbit_pitch = 0.0
		orbit_hold = 0.0
		orbit_distance = orbit_zoom
		camera_yaw = yaw
		camera_shake = 0.0
	else:
		camera_yaw = lerp_angle(camera_yaw, yaw + orbit_angle, weight)
		orbit_distance = lerpf(orbit_distance, orbit_zoom, weight)
	var cam_forward := Vector3(sin(camera_yaw), 0.0, cos(camera_yaw))
	var pivot := body.position + Vector3.UP * 1.65
	var elevation := atan2(2.75,8.0) + orbit_pitch
	var radius := orbit_distance * Vector2(1.0,2.75/8.0).length()
	var target := pivot + (Vector3.UP*sin(elevation)-cam_forward*cos(elevation))*radius
	if get_world_3d() != null:
		var cam_ray := PhysicsRayQueryParameters3D.create(pivot, target, SUPPORT_MASK | GUARDRAIL_LAYER, [body.get_rid()])
		cam_ray.hit_back_faces = true
		var hit := get_world_3d().direct_space_state.intersect_ray(cam_ray)
		if not hit.is_empty():
			target = hit.position.move_toward(pivot, 0.35)
	var pos_weight := 1.0 if weight >= 1.0 else minf(weight * 1.4, 1.0)
	camera.position = camera.position.lerp(target, pos_weight)
	# A delayed chase camera can still be across a parapet after a tight turn.
	if get_world_3d() != null:
		var wall_ray := PhysicsRayQueryParameters3D.create(pivot, camera.position, GUARDRAIL_LAYER)
		var wall_hit := get_world_3d().direct_space_state.intersect_ray(wall_ray)
		if not wall_hit.is_empty():
			camera.position = wall_hit.position.move_toward(pivot, 0.45)
	var look_dir := cam_forward.lerp(heading(), 0.35).normalized()
	var manual := smoothstep(0.0,0.65,absf(orbit_angle)+absf(orbit_pitch)*2.0)
	camera.look_at((body.position + look_dir * 9.0 + Vector3.UP * 2.0).lerp(pivot,manual))
	if camera_shake > 0.001 and weight < 1.0:
		_shake_time += 0.016
		var mag := camera_shake * camera_shake * 0.42
		camera.position += Vector3(
			sin(_shake_time * 53.0) * mag,
			cos(_shake_time * 67.0) * mag * 0.75,
			sin(_shake_time * 41.0) * mag * 0.5
		)
		camera_shake = maxf(0.0, camera_shake - 0.055)
	var speed_t := clampf(absf(speed) / TOP_SPEED, 0.0, 1.0)
	var target_fov := lerpf(67.0, 75.0, smoothstep(0.08, 1.0, speed_t))
	camera.fov = target_fov if weight >= 1.0 else lerpf(camera.fov, target_fov, minf(weight * 0.6, 1.0))


func build_hud(attribution: String) -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	hud_canvas = Control.new()
	hud_canvas.name = "HudCanvas"
	hud_layer.add_child(hud_canvas)
	hud_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Top-left wayfinding board: where you are, then only live objectives.
	hud_top = PanelContainer.new()
	hud_top.name = "WayfindingBoard"
	HUD_STYLE.shade(hud_canvas, Control.PRESET_TOP_LEFT, Vector2(540, 198))
	speed_shade = HUD_STYLE.shade(hud_canvas, Control.PRESET_TOP_RIGHT, Vector2(210, 140))
	hud_top.add_theme_stylebox_override("panel", HUD_STYLE.box(Color.TRANSPARENT))
	hud_top.position = Vector2(HUD_MARGIN, HUD_TOP)
	hud_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(hud_top)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 1)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_top.add_child(rows)
	location_label = HUD_STYLE.label("", HUD_STYLE.body_bold(), 13, Color("abe0d5"))
	rows.add_child(location_label)
	status = HUD_STYLE.label("Loading local streets…", HUD_STYLE.display(), 29, Color.WHITE)
	status.custom_minimum_size.x = HUD_OBJECTIVE_WIDTH
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(status)
	objective_gap = Control.new()
	objective_gap.custom_minimum_size.y = 3
	rows.add_child(objective_gap)
	opening_status = HUD_STYLE.label("", HUD_STYLE.body_bold(), 17, Color("ffda88"))
	opening_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	opening_status.custom_minimum_size.x = HUD_OBJECTIVE_WIDTH
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(opening_status)
	tour_status = HUD_STYLE.label("", HUD_STYLE.body_bold(), 17, Color("ffda88"))
	tour_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tour_status.custom_minimum_size.x = HUD_OBJECTIVE_WIDTH
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(tour_status)
	permit_objective = HUD_STYLE.label("", HUD_STYLE.body(), 15, HUD_STYLE.CREAM_SOFT)
	permit_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	permit_objective.custom_minimum_size.x = HUD_OBJECTIVE_WIDTH
	permit_objective.modulate.a = 0.0
	permit_objective.visible = false
	rows.add_child(permit_objective)

	# Top-right speed plate: one compact readout, hides as a single unit.
	for line in [location_label, status, opening_status, tour_status, permit_objective]:
		HUD_STYLE.floating(line)
	speedometer = HUD_STYLE.label("", HUD_STYLE.display(), 36, Color.WHITE)
	HUD_STYLE.floating(speedometer)
	speedometer.name = "SpeedReadout"
	speedometer.add_theme_stylebox_override("normal", HUD_STYLE.box(Color.TRANSPARENT))
	speedometer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speedometer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	speedometer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(speedometer)
	games = Games.new()
	hud_canvas.add_child(games)
	speedometer.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	speedometer.offset_left = -HUD_MARGIN - 160.0
	speedometer.offset_right = -HUD_MARGIN
	speedometer.offset_top = HUD_TOP
	speedometer.offset_bottom = HUD_TOP + 46.0

	# Ephemeral save/error notice: small charcoal ticket at top centre.
	save_wrap = CenterContainer.new()
	save_wrap.name = "SaveWrap"
	save_wrap.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	save_wrap.offset_left = 0
	save_wrap.offset_right = 0
	save_wrap.offset_top = HUD_TOP
	save_wrap.offset_bottom = HUD_TOP + 58.0
	save_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(save_wrap)
	save_plate = PanelContainer.new()
	save_plate.name = "SavePlate"
	save_plate.add_theme_stylebox_override("panel", HUD_STYLE.accent_box(HUD_STYLE.PANEL, HUD_STYLE.TEAL_LIGHT, 3, 0, 0, 0, 13, 14, 6, 7))
	save_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	save_plate.modulate.a = 0.0
	save_plate.visible = false
	save_wrap.add_child(save_plate)
	save_notice = HUD_STYLE.label("", HUD_STYLE.body_bold(), 15, HUD_STYLE.CREAM)
	save_notice.name = "SaveNotice"
	save_notice.visible = false
	save_plate.add_child(save_notice)

	# Contextual interaction prompt: amber wayfinding plate above the bottom rail.
	interaction_wrap = CenterContainer.new()
	interaction_wrap.name = "InteractionWrap"
	interaction_wrap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	interaction_wrap.offset_left = 0
	interaction_wrap.offset_right = 0
	interaction_wrap.offset_top = -108.0
	interaction_wrap.offset_bottom = -70.0
	interaction_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(interaction_wrap)
	interaction_plate = PanelContainer.new()
	interaction_plate.name = "InteractionPlate"
	interaction_plate.add_theme_stylebox_override("panel", HUD_STYLE.box(HUD_STYLE.AMBER, 14, 14, 6, 7))
	interaction_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	interaction_plate.modulate.a = 0.0
	interaction_plate.visible = false
	interaction_wrap.add_child(interaction_plate)
	interaction_hint = HUD_STYLE.label("", HUD_STYLE.display(), 19, HUD_STYLE.INK)
	interaction_hint.name = "InteractionHint"
	interaction_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interaction_hint.visible = false
	interaction_plate.add_child(interaction_hint)

	# Bottom-right disclosure for secondary programme information.
	details_hint = HUD_STYLE.label("H  DETAILS", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_SOFT)
	details_hint.name = "DetailsHint"
	details_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	HUD_STYLE.outlined(details_hint, 4)
	details_hint.mouse_filter = Control.MOUSE_FILTER_STOP
	details_hint.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	details_hint.gui_input.connect(_on_details_hint_input)
	hud_canvas.add_child(details_hint)
	details_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	details_hint.offset_left = -108.0
	details_hint.offset_right = -18.0
	details_hint.offset_top = -44.0
	details_hint.offset_bottom = -14.0

	# Collapsible secondary panel: programme ledger, controls and full credits.
	details_panel = PanelContainer.new()
	details_panel.name = "DetailsPanel"
	details_panel.add_theme_stylebox_override("panel", HUD_STYLE.accent_box(HUD_STYLE.PANEL, HUD_STYLE.AMBER, 0, 0, 3, 0, 14, 14, 11, 12))
	details_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	details_panel.visible = false
	hud_canvas.add_child(details_panel)
	details_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	details_panel.offset_left = -HUD_MARGIN - HUD_DETAILS_WIDTH
	details_panel.offset_right = -HUD_MARGIN
	details_panel.offset_top = 96.0
	details_panel.offset_bottom = 96.0 + 40.0
	var detail_rows := VBoxContainer.new()
	detail_rows.add_theme_constant_override("separation", 5)
	details_panel.add_child(detail_rows)
	detail_rows.add_child(HUD_STYLE.label("The Pilot", HUD_STYLE.display(), 25, HUD_STYLE.CREAM))
	var credit_width := HUD_DETAILS_WIDTH - 28.0
	detail_rows.add_child(HUD_STYLE.label("WILSON WHITE · UTOPIA PILOT PROGRAM", HUD_STYLE.body_bold(), 11, HUD_STYLE.TEAL_LIGHT))
	detail_rows.add_child(HUD_STYLE.rule())
	program_status = HUD_STYLE.label("", HUD_STYLE.body(), 14, HUD_STYLE.CREAM_SOFT)
	program_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	program_status.custom_minimum_size.x = credit_width
	detail_rows.add_child(program_status)
	telemetry_label = HUD_STYLE.label("", HUD_STYLE.sign(), 13, HUD_STYLE.CREAM_MUTED)
	detail_rows.add_child(telemetry_label)
	detail_rows.add_child(HUD_STYLE.rule())
	detail_rows.add_child(HUD_STYLE.label("CONTROLS", HUD_STYLE.body_bold(), 11, HUD_STYLE.CREAM_MUTED))
	controls = HUD_STYLE.label("", HUD_STYLE.body(), 13, HUD_STYLE.CREAM_SOFT)
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.custom_minimum_size.x = credit_width
	controls.visible = false
	detail_rows.add_child(controls)
	detail_rows.add_child(HUD_STYLE.label("CREDITS", HUD_STYLE.body_bold(), 11, HUD_STYLE.CREAM_MUTED))
	var credit_text := attribution.replace("\u00c2\u00a9", "\u00a9").replace("Ac OpenStreetMap", "© OpenStreetMap").replace("c OpenStreetMap", "© OpenStreetMap")
	credit = HUD_STYLE.label(credit_text, HUD_STYLE.body(), 11, HUD_STYLE.CREAM_MUTED)
	credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credit.custom_minimum_size.x = credit_width
	detail_rows.add_child(credit)

	# Always-visible source line kept short; full notice lives in Details.
	credit_short = HUD_STYLE.label("Map data © OpenStreetMap contributors · USGS 3DEP · USDA NAIP", HUD_STYLE.body(), 11, HUD_STYLE.CREAM_SOFT)
	credit_short.name = "CreditShort"
	credit_short.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	credit_short.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	credit_short.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HUD_STYLE.outlined(credit_short, 3, Color(0.04, 0.055, 0.05, 0.82))
	hud_canvas.add_child(credit_short)
	credit_short.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	credit_short.offset_left = 0
	credit_short.offset_right = 0
	credit_short.offset_top = -32.0
	credit_short.offset_bottom = -12.0

	command_wheel = COMMAND_WHEEL.new()
	command_wheel.action_triggered.connect(_on_command_wheel_action)
	hud_canvas.add_child(command_wheel)
	update_hud()


func _on_details_hint_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		set_details_visible(not details_open)


func set_details_visible(open: bool) -> void:
	details_open = open
	if games != null:
		games.visible = not open and not on_foot and not (opening != null and opening.engine_blocked())
	if details_panel != null:
		details_panel.visible = open
	if controls != null:
		controls.visible = open
	if details_hint != null:
		details_hint.text = "H  CLOSE" if open else "H  DETAILS"
	if open:
		_fit_details_panel()


func _fit_details_panel() -> void:
	if details_panel == null:
		return
	details_panel.offset_left = -HUD_MARGIN - HUD_DETAILS_WIDTH
	details_panel.offset_right = -HUD_MARGIN
	var needed := maxf(44.0, details_panel.get_combined_minimum_size().y)
	details_panel.offset_bottom = details_panel.offset_top + needed


func _fit_speedometer() -> void:
	if speedometer == null:
		return
	var plate_width := maxf(116.0, speedometer.get_combined_minimum_size().x + 2.0)
	speedometer.offset_left = -HUD_MARGIN - plate_width
	speedometer.offset_right = -HUD_MARGIN


func _permit_in_details() -> bool:
	return permit.phase == PERMIT.Phase.OFFERED and _last_permit_text.begins_with("Permit desk") and (not opening_status.text.is_empty() or not tour_status.text.is_empty())


func _refresh_objective_visibility() -> void:
	if opening_status == null:
		return
	var show_opening := not opening_status.text.is_empty()
	opening_status.visible = show_opening and tour_status.text.is_empty()
	var show_tour := not tour_status.text.is_empty()
	tour_status.visible = show_tour
	var show_permit := permit_objective != null and permit_objective.visible
	if objective_gap != null:
		objective_gap.visible = show_opening or show_tour or show_permit




func _sync_command_wheel() -> void:
	if command_wheel == null:
		return
	var gfx_label := "Shadows: On" if (sun != null and sun.shadow_enabled) else "Shadows: Off"
	if river != null and river.afloat:
		command_wheel.set_mode(
			"KAYAKING",
			{"label": "Land Kayak", "key": "K", "action": &"kayak", "enabled": true},
			{"label": "Return Launch", "key": "R", "action": &"reset", "enabled": true},
			{"label": "Return Launch", "key": "R", "action": &"reset", "enabled": true},
			{"label": gfx_label, "key": "F2", "action": &"quality", "enabled": true}
		)
	elif on_foot:
		var near_shore := river != null and bool(river.shore_info(walker.position).get("valid", false))
		command_wheel.set_mode(
			"ON FOOT",
			{"label": "Enter Truck", "key": "E", "action": &"interact", "enabled": true},
			{"label": "Launch Kayak" if near_shore else "River Beacon", "key": "K", "action": &"kayak", "enabled": true},
			{"label": "Reset Position", "key": "R", "action": &"reset", "enabled": true},
			{"label": gfx_label, "key": "F2", "action": &"quality", "enabled": true}
		)
	else:
		var stopped := absf(speed) <= 0.1 and body.is_on_floor()
		command_wheel.set_mode(
			"DRIVING",
			{"label": "Exit Truck" if stopped else "Stop to Exit", "key": "E", "action": &"interact", "enabled": true},
			{"label": "River Beacon", "key": "K", "action": &"kayak", "enabled": true},
			{"label": "Reset Truck", "key": "R", "action": &"reset", "enabled": true},
			{"label": gfx_label, "key": "F2", "action": &"quality", "enabled": true}
		)


func _on_command_wheel_action(action_id: StringName) -> void:
	match action_id:
		&"interact":
			if on_foot and permit.accepts_at(walker.global_position, STREET_MASK | TRUCK_LAYER):
				permit.phase = PERMIT.Phase.ISSUED
				show_interaction("Keep deliveries here, or close the bay for walking space.")
			else:
				interact_with_truck()
			update_hud()
		&"kayak":
			if on_foot:
				var ev := InputEventAction.new()
				ev.action = &"kayak"
				ev.pressed = true
				Input.parse_input_event(ev)
				var rel := InputEventAction.new()
				rel.action = &"kayak"
				rel.pressed = false
				Input.parse_input_event(rel)
			elif river != null:
				river.guiding = not river.guiding
				show_interaction("River beacon on" if river.guiding else "River beacon off")
			update_hud()
		&"reset":
			if river != null and river.afloat:
				river.leave_water(self, river.stop, river.return_pos, river.return_yaw, river.stop == 0)
			else:
				reset_spawn()
			update_hud()
		&"quality":
			_toggle_quick_quality()
			update_hud()


func update_hud() -> void:
	if status == null:
		return
	var district := "Church Hill" if opening != null and opening.in_district() else "Shockoe Bottom"
	location_label.text = district.to_upper()
	program_status.text = campaign.summary(district)
	opening_status.text = opening.guidance().trim_prefix("J  ").replace("Day One route to Wilma", "Wilma") if opening != null else ""
	tour_status.text = tour.guidance() if tour != null and (campaign.data.seen.has("opening_debrief") or not campaign.data.hearing.is_empty()) else ""
	if campaign.data.seen.has("opening_debrief") and not tour_status.text.is_empty() \
			and campaign.data.tour.districts[campaign.data.tour.active].stage != "none":
		opening_status.text = "Day One complete · Franklin field office available"
	if interaction_time > 0.0 and interaction_hint != null:
		interaction_hint.text = interaction_message
	status.text = boundary_message if not boundary_message.is_empty() else last_road
	var player_at := walker.global_position if on_foot else body.global_position
	_last_permit_text = permit.objective(player_at, on_foot)
	if not _last_permit_text.is_empty():
		permit_objective.text = _last_permit_text
	gladys.set_named(campaign.data.seen.has("birdie"))
	var running := on_foot and walker.is_running
	var pace := ("On foot · Running" if running else "On foot") if on_foot else "%s · %d mph" % ["SUAV" if campaign.data.seen.has("birdie") else "Truck", roundi(absf(speed) * 2.23694)]
	games.visible = not on_foot and not details_open and not (opening != null and opening.engine_blocked())
	speedometer.visible = not on_foot
	speed_shade.visible = not on_foot
	speedometer.text = "%d mph" % roundi(absf(speed) * 2.23694)
	program_status.text += "\n%s   ·   %d / 4 corners   ·   %d loops" % [pace, checkpoint_index, completed_laps]
	if not tour_status.text.is_empty() and not opening_status.text.is_empty():
		program_status.text += "\n" + opening_status.text
	if _permit_in_details():
		program_status.text += "\n" + _last_permit_text
	if telemetry_label != null:
		var gfx_txt := graphics_settings.describe_summary() if graphics_settings != null else ("Shadows %s" % ("on" if sun != null and sun.shadow_enabled else "off"))
		telemetry_label.text = "%d FPS · %s%s" % [Engine.get_frames_per_second(), gfx_txt, " · Laptop mode" if laptop_mode else ""]
	var gas_lbl := INPUT_SETTINGS.label_for(&"gas")
	var left_lbl := INPUT_SETTINGS.label_for(&"left")
	var interact_lbl := INPUT_SETTINGS.label_for(&"vehicle_interact")
	var recover_lbl := INPUT_SETTINGS.label_for(&"recover")
	var reset_lbl := INPUT_SETTINGS.label_for(&"retry")
	var jump_lbl := INPUT_SETTINGS.label_for(&"jump")
	var run_lbl := INPUT_SETTINGS.label_for(&"run")
	controls.text = ("%s/%s  Walk    %s  Run    %s  Jump    Right drag  Look    %s  Enter truck    %s  Reset    %s  Recover    K  Kayak" % [gas_lbl, left_lbl, run_lbl, jump_lbl, interact_lbl, reset_lbl, recover_lbl] if on_foot
		else "%s/%s  Drive    S  Brake / reverse    %s  Exit    %s  Reset    %s  Recover    F2  Shadows    F7  Graphics" % [gas_lbl, left_lbl, interact_lbl, reset_lbl, recover_lbl])
	if not on_foot:
		controls.text += "\nRight drag / right stick  Look    Wheel  Zoom    %s / R3  Recenter" % INPUT_SETTINGS.label_for(&"station_view")
	controls.text += "\n%s  Journal    %s  Map    %s  GPS    F4  Sound    %s  Facades    %s  Menu" % [INPUT_SETTINGS.label_for(&"journal"), INPUT_SETTINGS.label_for(&"map_toggle"), INPUT_SETTINGS.label_for(&"gps_toggle"), INPUT_SETTINGS.label_for(&"facade_toggle"), INPUT_SETTINGS.label_for(&"menu")]

	_fit_speedometer()
	_refresh_objective_visibility()
	_sync_command_wheel()
