extends SceneTree
## Deterministic HUD review stills: driving, walking, active mission, dialogue, journal.
## Env: RVA_HUD_PREFIX (before|after), RVA_HUD_SIZE (1280x720|1920x1080),
##      RVA_HUD_ONLY (optional comma list: driving,walking,mission,mission_dialogue,journal,expanded,save)

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
var driver: Node
var world: Node3D
var out_dir := ""
var prefix := "before"
var env_defaults := {}
var sun_defaults := {}
var dark := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	prefix = OS.get_environment("RVA_HUD_PREFIX")
	if prefix.is_empty():
		prefix = "before"
	var only := OS.get_environment("RVA_HUD_ONLY")
	var only_set := {}
	for item in only.split(",", false):
		only_set[item.strip_edges()] = true
	out_dir = ProjectSettings.globalize_path("res://outputs/hud/%s" % prefix)
	DirAccess.make_dir_recursive_absolute(out_dir)
	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")

	var campaign_path := "user://hud_review_%s.cfg" % prefix
	var campaign_abs := ProjectSettings.globalize_path(campaign_path)
	if FileAccess.file_exists(campaign_abs):
		DirAccess.remove_absolute(campaign_abs)

	world = (load(SCENE) as PackedScene).instantiate() as Node3D
	driver = world.get_node("FreeDrive")
	driver.campaign_path = campaign_path
	root.add_child(world)
	await driver.session_ready
	driver.set_physics_process(false)
	driver.speed = 0.0
	env_defaults = {
		"bg": driver.daylight.background_energy_multiplier,
		"ambient_energy": driver.daylight.ambient_light_energy,
		"ambient_color": driver.daylight.ambient_light_color,
		"exposure": driver.daylight.tonemap_exposure,
		"fog_density": driver.daylight.fog_density,
		"fog_light": driver.daylight.fog_light_color,
		"sun_energy": driver.sun.light_energy,
		"sun_color": driver.sun.light_color,
	}
	print("HUD_CAPTURE window=", root.size, " prefix=", prefix, " out=", out_dir)

	if not only_set.is_empty() and not only_set.has("driving"):
		pass
	elif only_set.is_empty() or only_set.has("driving"):
		_setup_driving()
		await _snap_bright_only("driving")
		for i in 24:
			await process_frame
		var times := []
		for i in 60:
			var start := Time.get_ticks_usec()
			await process_frame
			times.append((Time.get_ticks_usec()-start)/1000.0)
		times.sort()
		print("STATIC_VIEW_MS median=",times[30]," p95=",times[56]," max=",times[59])
	if only_set.is_empty() or only_set.has("walking"):
		_setup_walking()
		await _snap_pair("walking")
	if only_set.is_empty() or only_set.has("mission"):
		_setup_mission()
		await _snap_pair("mission")
	if only_set.is_empty() or only_set.has("mission_dialogue"):
		if not only_set.has("mission"):
			_setup_mission()
		driver.opening.talk("porch")
		await _snap_bright_only("mission_dialogue")
		driver.story.close()
	if only_set.is_empty() or only_set.has("journal"):
		driver.story.show_journal()
		await _snap_bright_only("journal")
		driver.story.close()
	if (only_set.is_empty() or only_set.has("expanded")) and driver.has_method("set_details_visible"):
		_setup_mission()
		driver.set_details_visible(true)
		await _snap_bright_only("expanded")
		driver.set_details_visible(false)
	if only_set.is_empty() or only_set.has("save"):
		_setup_driving()
		driver.show_save_message("Progress saved")
		for i in range(28):
			await process_frame
		await _snap_bright_only("save")

	print("HUD_CAPTURE_DONE")
	world.queue_free()
	await process_frame
	quit(0)

func _fresh_state() -> void:
	if driver.story != null and driver.story.opened:
		driver.story.close()
	if driver.tour != null and driver.tour.map != null and driver.tour.map.is_open:
		driver.tour.map.close()
	driver.campaign.data = driver.campaign.fresh()
	driver.campaign.error = ""
	driver.save_notice_until = 0
	driver.save_notice.visible = false
	driver.save_notice_alpha = 0.0
	if driver.get("save_plate") != null:
		driver.save_plate.visible = false
		driver.save_plate.modulate.a = 0.0
	driver.interaction_time = 0.0
	driver.interaction_message = ""
	driver.boundary_message = ""
	driver.boundary_message_timer = 0.0
	driver.checkpoint_index = 0
	driver.completed_laps = 0
	if driver.has_method("set_details_visible"):
		driver.set_details_visible(false)
	_set_dark(false)

func _set_dark(want_dark: bool) -> void:
	dark = want_dark
	if want_dark:
		driver.daylight.background_energy_multiplier = 0.12
		driver.daylight.ambient_light_energy = 0.22
		driver.daylight.ambient_light_color = Color("65738c")
		driver.daylight.tonemap_exposure = 0.60
		driver.daylight.fog_density = 0.0024
		driver.daylight.fog_light_color = Color("10151d")
		driver.sun.light_energy = 0.08
		driver.sun.light_color = Color("9fb2d6")
	else:
		driver.daylight.background_energy_multiplier = env_defaults.bg
		driver.daylight.ambient_light_energy = env_defaults.ambient_energy
		driver.daylight.ambient_light_color = env_defaults.ambient_color
		driver.daylight.tonemap_exposure = env_defaults.exposure
		driver.daylight.fog_density = env_defaults.fog_density
		driver.daylight.fog_light_color = env_defaults.fog_light
		driver.sun.light_energy = env_defaults.sun_energy
		driver.sun.light_color = env_defaults.sun_color

func _setup_driving() -> void:
	_fresh_state()
	await driver.reset_spawn()
	driver.on_foot = false
	driver.walker.step_in()
	driver.speed = 11.2
	driver.camera_yaw = driver.yaw
	driver.update_drive_camera(1.0)
	driver.update_hud()
	await process_frame

func _setup_walking() -> void:
	_fresh_state()
	await driver.reset_spawn()
	var spawn: Vector3 = driver.body.global_position
	var fwd := Vector3(sin(driver.yaw), 0.0, cos(driver.yaw))
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var spot := spawn + right * 6.0 + fwd * 2.0
	var surf: Vector3 = driver.permit.surface_at(spot, driver.WALK_MASK)
	if surf.is_finite():
		spot.y = surf.y + 0.04
	driver.on_foot = true
	driver.walker.step_out(spot, driver.yaw)
	driver.walk_yaw = driver.yaw
	driver.speed = 0.0
	driver.camera_yaw = driver.yaw
	driver.update_walk_camera()
	driver.last_road = "East Main Street"
	driver.update_hud()
	driver.walker.is_running = false
	await process_frame

func _setup_mission() -> void:
	_fresh_state()
	driver.campaign.data.opening.stage = "unstarted"
	var outward := Vector3(driver.opening.spec.outward_xz[0], 0.0, driver.opening.spec.outward_xz[1]).normalized()
	var porch: Vector3 = driver.opening.contacts.porch.global_position
	var spot := porch + outward * 1.55
	var surf: Vector3 = driver.permit.surface_at(spot, driver.WALK_MASK)
	if surf.is_finite():
		spot.y = surf.y + 0.04
	var facing := atan2(-outward.x, -outward.z)
	driver.on_foot = true
	driver.walker.step_out(spot, facing)
	driver.walk_yaw = facing
	driver.speed = 0.0
	driver.camera_yaw = facing
	driver.update_walk_camera()
	driver.update_street(spot)
	driver.update_hud()
	driver.opening._process(0.0)
	driver.story._process(0.0)
	driver.tour._process(0.0)
	driver.update_hud()
	await process_frame

func _snap_pair(base_name: String) -> void:
	await _snap_bright_only(base_name)
	_set_dark(true)
	driver.update_hud()
	await _snap_bright_only(base_name + "_dark")
	_set_dark(false)
	driver.update_hud()

func _snap_bright_only(base_name: String) -> void:
	# Let HUD fades and deferred panel fitting settle before the still.
	for i in range(8):
		await process_frame
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		print("HUD_CAPTURE_EMPTY ", base_name)
		return
	var path := out_dir.path_join(base_name + ".png")
	img.save_png(path)
	print("HUD_CAPTURE_SAVED ", path, " ", img.get_size())
