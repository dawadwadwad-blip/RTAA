extends Node
## Normal game entry owns profile selection and the lifetime of one playable world.

const PROFILES := preload("res://pilot_profiles.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const WORLD := preload("res://assets/rva_gis/pilot/richmond_free_drive.tscn")
const HUD_STYLE := preload("res://hud_style.gd")
const STARTUP_SCREEN := preload("res://startup_screen.gd")
const PAUSE_CONTROLLER := preload("res://pause_controller.gd")
const INPUT_SETTINGS := preload("res://input_settings.gd")
const INPUT_MENU := preload("res://input_settings_menu.gd")
const GFX_SETTINGS := preload("res://graphics_settings.gd")
const GFX_MENU := preload("res://graphics_settings_menu.gd")
const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const AUDIO_MENU := preload("res://audio_settings_menu.gd")
const STAGE_LABELS := {"unstarted": "Opening available", "meet": "Meet Wilma",
	"battery": "Inspect the battery", "inspected": "Collect jumper cables",
	"cables": "Jump-start SUAV", "started": "Choose the first porch",
	"chosen": "Collect the parcel", "loaded": "Deliver the parcel", "delivered": "First delivery complete"}
var profiles := PROFILES.new()
var world: Node3D
var canvas: CanvasLayer
var panel: PanelContainer
var heading: Label
var description: Label
var choices: VBoxContainer
var help: Label
var buttons: Array[Button] = []
var loading := false
var page := 0
var mode := "main"
var active_path := ""
var focus_assigned := false
var resume_driver: Node
var resume_frame := 0
var pause_controller: PAUSE_CONTROLLER
var graphics_settings: GFX_SETTINGS
var graphics_menu: GFX_MENU
var input_settings: RefCounted
var input_menu: INPUT_MENU
var audio_settings: AUDIO_SETTINGS
var audio_menu: CanvasLayer
var startup_screen
var resume_fade_layer: CanvasLayer
var resume_fade_rect: ColorRect
var _resume_fade_tween: Tween


func _ready() -> void:
	if OS.get_environment("RVA_UA3_TEST") in ["cold", "warm"] and OS.get_user_data_dir().replace("\\", "/").contains("/profiles/acceptance/"):
		add_child(load("res://tools/ua3_launch_check.gd").new())
	DisplayServer.window_set_title("RVA | The Pilot - Integration UA3")
	get_tree().auto_accept_quit = false
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var is_laptop := OS.get_cmdline_user_args().has("--laptop")
	graphics_settings = GFX_SETTINGS.new()
	graphics_settings.load_from_disk(is_laptop)
	graphics_menu = GFX_MENU.new()
	graphics_menu.name = "GraphicsSettingsMenu"
	add_child(graphics_menu)
	graphics_menu.setup(graphics_settings, null, is_laptop)
	pause_controller = PAUSE_CONTROLLER.new()
	pause_controller.name = "PauseController"
	add_child(pause_controller)
	pause_controller.register_pause_hook(_release_gameplay_inputs)
	pause_controller.register_resume_hook(_release_gameplay_inputs)
	input_settings = INPUT_SETTINGS.get_instance()
	input_menu = INPUT_MENU.new()
	input_menu.name = "InputSettingsMenu"
	add_child(input_menu)
	input_menu.setup(input_settings, null)
	audio_settings = AUDIO_SETTINGS.new()
	audio_settings.load_from_disk()
	audio_menu = AUDIO_MENU.new()
	audio_menu.name = "AudioSettingsMenu"
	add_child(audio_menu)
	audio_menu.setup(audio_settings)
	build_menu()
	_build_startup_layers()
	main_menu()


func _build_startup_layers() -> void:
	startup_screen = STARTUP_SCREEN.new()
	startup_screen.name = "StartupScreen"
	add_child(startup_screen)
	startup_screen.hide_immediately()
	resume_fade_layer = CanvasLayer.new()
	resume_fade_layer.name = "ResumeFade"
	resume_fade_layer.layer = 35
	add_child(resume_fade_layer)
	resume_fade_rect = ColorRect.new()
	resume_fade_rect.name = "Fade"
	resume_fade_rect.color = Color("102126")
	resume_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resume_fade_layer.add_child(resume_fade_rect)
	resume_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resume_fade_layer.visible = false


func _show_loading_screen(title: String, body: String) -> void:
	if is_instance_valid(world):
		world.process_mode = Node.PROCESS_MODE_DISABLED
	canvas.hide()
	for button in buttons:
		button.queue_free()
	buttons.clear()
	focus_assigned = false
	_clear_resume_fade()
	startup_screen.show_screen(title, body, 0.12,
		{"streets": "active", "position": "pending", "support": "pending", "nearby": "pending"})


func _hide_startup_screen() -> void:
	if startup_screen != null:
		startup_screen.hide_immediately()


func _on_startup_progress(heading: String, detail: String, progress: float,
		steps: Dictionary) -> void:
	if startup_screen != null:
		startup_screen.set_state(heading, detail, progress, steps)


func _clear_resume_fade() -> void:
	if _resume_fade_tween != null and _resume_fade_tween.is_valid():
		_resume_fade_tween.kill()
	_resume_fade_tween = null
	if resume_fade_layer != null:
		resume_fade_layer.visible = false


func _play_resume_fade() -> void:
	if resume_fade_layer == null or resume_fade_rect == null:
		return
	_clear_resume_fade()
	resume_fade_rect.modulate.a = 1.0
	resume_fade_layer.visible = true
	resume_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resume_fade_tween = create_tween()
	_resume_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_resume_fade_tween.tween_property(resume_fade_rect, "modulate:a", 0.0, 0.22) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_resume_fade_tween.tween_callback(_finish_resume_fade)


func _finish_resume_fade() -> void:
	_resume_fade_tween = null
	if resume_fade_layer != null:
		resume_fade_layer.visible = false


func build_menu() -> void:
	canvas = CanvasLayer.new()
	canvas.layer = 20
	add_child(canvas)
	var screen := Control.new()
	canvas.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color("102126")
	screen.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	screen.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -410
	panel.offset_right = 410
	panel.offset_top = -284
	panel.offset_bottom = 284
	panel.add_theme_stylebox_override("panel",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL_SOLID, HUD_STYLE.AMBER, 0, 0, 4, 0, 28, 28, 24, 24))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	panel.add_child(rows)
	heading = HUD_STYLE.label("", HUD_STYLE.display(), 32, HUD_STYLE.CREAM)
	rows.add_child(heading)
	rows.add_child(HUD_STYLE.rule())
	description = HUD_STYLE.label("", HUD_STYLE.body(), 18, HUD_STYLE.CREAM_SOFT)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(description)
	choices = VBoxContainer.new()
	choices.add_theme_constant_override("separation", 8)
	rows.add_child(choices)
	help = HUD_STYLE.label("1–7  Choose    ↑ / ↓  Focus    Enter  Select    Esc  Back", HUD_STYLE.sign(), 14, HUD_STYLE.CREAM_MUTED)
	rows.add_child(help)


func display(title: String, body: String) -> void:
	if is_instance_valid(world):
		world.process_mode = Node.PROCESS_MODE_DISABLED
	canvas.show()
	heading.text = title
	help.text = "1–%d  Choose    ↑ / ↓  Focus    Enter  Select    Esc  Back" % (8 if mode == "pause" else 7)
	description.text = body
	for button in buttons:
		button.queue_free()
	buttons.clear()
	focus_assigned = false


func option(title: String, callback: Callable, enabled := true) -> void:
	var button := Button.new()
	button.text = "%d  %s" % [buttons.size() + 1, title]
	button.tooltip_text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	HUD_STYLE.style_button(button, 18)
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.disabled = not enabled
	button.pressed.connect(callback)
	choices.add_child(button)
	buttons.append(button)
	if enabled and not focus_assigned:
		focus_assigned = true
		button.call_deferred("grab_focus")


func main_menu() -> void:
	mode = "main"
	var latest: String = profiles.latest()
	display("The Pilot", "Bichmond · Utopia Pilot Program\nWilson White · One year, one dollar and a secondhand kei truck.\nSUAV · Sport Utility Administrative Vehicle")
	option("Continue", load_profile.bind(latest), not latest.is_empty())
	option("New Game", new_game)
	option("Saved games", browse.bind(0))
	option("Graphics", open_graphics)
	option("Controls", open_input)
	option("Audio", open_audio)
	option("Quit", save_and_quit)


func pause_menu() -> void:
	if world == null or loading:
		return
	if audio_menu.is_open():
		audio_menu.close()
	if graphics_menu != null and graphics_menu.is_open():
		graphics_menu.close(false)
	if input_menu != null and input_menu.is_open():
		input_menu.close(false)
	if startup_screen != null and startup_screen.visible:
		startup_screen.hide_immediately()
	_release_gameplay_inputs()
	if pause_controller != null:
		pause_controller.pause("menu", "pause")
	var driver: Node = world.get_node("FreeDrive")
	if driver.movement_audio != null:
		driver.movement_audio.pause_audio()
	if driver.get("environmental_ambience") != null:
		driver.environmental_ambience.pause_audio()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	mode = "pause"
	var campaign: Node = driver.campaign
	var district := "Church Hill" if driver.opening != null and driver.opening.in_district() else "Shockoe Bottom"
	display("The Pilot · Paused", campaign.data.session.label + "\n" + campaign.summary(district))
	option("Resume", resume)
	option("Saved games", browse.bind(0))
	option("New Game", new_game)
	option("Graphics", open_graphics)
	option("Controls", open_input)
	option("Audio", open_audio)
	option("Lighting", open_lighting)
	option("Save and quit", save_and_quit)


func open_graphics() -> void:
	var target_driver: Node = world.get_node("FreeDrive") if is_instance_valid(world) else null
	var active_gfx: GFX_SETTINGS = target_driver.graphics_settings if (target_driver != null and target_driver.get("graphics_settings") != null) else graphics_settings
	graphics_menu.setup(active_gfx, target_driver, OS.get_cmdline_user_args().has("--laptop"))
	graphics_menu.open()


func open_input() -> void:
	var target_driver: Node = world.get_node("FreeDrive") if is_instance_valid(world) else null
	input_menu.setup(input_settings, target_driver)
	input_menu.open()


func open_lighting() -> void:
	if mode == "playing":
		pause_menu()
	if mode == "pause":
		world.get_node("FreeDrive/DevTimeControl").open()


func open_audio() -> void:
	var target_settings: AUDIO_SETTINGS = audio_settings
	if is_instance_valid(world):
		var driver: Node = world.get_node("FreeDrive")
		if driver.get("audio_settings") != null:
			target_settings = driver.audio_settings
	audio_menu.setup(target_settings)
	audio_menu.open()


func browse(index: int) -> void:
	mode = "profiles"
	var rows: Array[Dictionary] = profiles.list()
	var pages := maxi(1, ceili(rows.size() / 2.0))
	page = clampi(index, 0, pages - 1)
	display("Saved games · %d / %d" % [page + 1, pages],
		"Choose a saved game." if not rows.is_empty() else "New Game creates your first local profile.")
	for row: Dictionary in rows.slice(page * 2, mini(page * 2 + 2, rows.size())):
		var progress: String = row.tour_status if not row.tour_status.is_empty() else STAGE_LABELS[row.stage]
		var label: String = row.label + " · " + (progress if row.compatible else "Needs a compatible version")
		option(label, load_profile.bind(row.path))
	if page > 0:
		option("Previous page", browse.bind(page - 1))
	if page < pages - 1:
		option("Next page", browse.bind(page + 1))
	if rows.is_empty():
		option("New Game", new_game)


func show_error(message: String, retry: Callable) -> void:
	mode = "error"
	display("Local game record", message)
	option("Try again", retry)
	option("Back", back)


func new_game() -> void:
	if loading:
		return
	var path: String = profiles.create()
	if path.is_empty():
		show_error(profiles.error, new_game)
		return
	await load_profile(path)


func load_profile(path: String) -> bool:
	if loading:
		return false
	if not FileAccess.file_exists(path):
		show_error("The selected save is unavailable.", load_profile.bind(path))
		return false
	var record := CAMPAIGN.new(path)
	if not record.writable:
		show_error(record.error, load_profile.bind(path))
		record.free()
		return false
	record.free()
	loading = true
	mode = "loading"
	_show_loading_screen("Loading local streets",
		"Reading the city and checking your starting position.")
	if world != null:
		var previous: Node = world.get_node("FreeDrive").campaign
		if not previous.persist(previous.data.duplicate(true)):
			loading = false
			_hide_startup_screen()
			show_error(previous.error, load_profile.bind(path))
			return false
		var old_driver: Node = world.get_node("FreeDrive")
		if old_driver.movement_audio != null:
			old_driver.movement_audio.stop_all()
		if old_driver.get("environmental_ambience") != null:
			old_driver.environmental_ambience.stop_all()
		world.queue_free()
		await get_tree().process_frame
	world = WORLD.instantiate()
	var driver: Node = world.get_node("FreeDrive")
	driver.campaign_path = path
	driver.session_mode = true
	driver.session_locked = true
	driver.audio_settings = audio_settings
	if driver.has_signal("startup_progress"):
		driver.startup_progress.connect(_on_startup_progress)
	add_child(world)
	await driver.session_ready
	driver.get_node("DevTimeControl").requested.connect(open_lighting)
	loading = false
	if not driver.initialized or not driver.deferred_ready:
		world.process_mode = Node.PROCESS_MODE_DISABLED
		_hide_startup_screen()
		var failure := "The checkpoint could not load. Your local record is retained."
		if not str(driver.startup_error).is_empty():
			failure += "\n" + str(driver.startup_error)
		show_error(failure, load_profile.bind(path))
		return false
	active_path = path
	if not driver.campaign.persist(driver.campaign.data.duplicate(true)):
		world.process_mode = Node.PROCESS_MODE_DISABLED
		_hide_startup_screen()
		show_error(driver.campaign.error, load_profile.bind(path))
		return false
	resume()
	return true


func resume() -> void:
	if world == null or loading:
		return
	var driver: Node = world.get_node("FreeDrive")
	driver.session_locked = true
	resume_driver = driver
	resume_frame = Engine.get_physics_frames() + 2
	_release_gameplay_inputs()
	if pause_controller != null:
		pause_controller.resume()
	if driver.get("environmental_ambience") != null:
		driver.environmental_ambience.resume_audio()
	world.process_mode = Node.PROCESS_MODE_INHERIT
	get_viewport().gui_release_focus()
	canvas.hide()
	if startup_screen != null and startup_screen.visible:
		startup_screen.fade_out(0.30)
	else:
		_play_resume_fade()
	mode = "playing"


func _physics_process(_delta: float) -> void:
	# Menu keys must age out before gameplay polls their just-pressed state.
	if mode == "playing" and is_instance_valid(resume_driver) and Engine.get_physics_frames() >= resume_frame:
		resume_driver.session_locked = false
		resume_driver = null


func back() -> void:
	if is_instance_valid(world):
		var driver: Node = world.get_node("FreeDrive")
		if driver.initialized and driver.deferred_ready:
			resume()
			return
	main_menu()


func save_and_quit() -> void:
	if loading:
		return
	if world != null:
		var campaign: Node = world.get_node("FreeDrive").campaign
		if not campaign.persist(campaign.data.duplicate(true)):
			show_error(campaign.error, save_and_quit)
			return
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_and_quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if mode == "playing" and is_instance_valid(world):
			pause_menu()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		# Keep the game paused after focus returns; the player resumes explicitly.
		pass


func _release_gameplay_inputs() -> void:
	for action in ["gas", "brake", "left", "right", "jump", "run", "permit_keep", "permit_close", "retry", "recover", "vehicle_interact", "kayak", "journal", "map_toggle", "gps_toggle", "facade_toggle", "menu"]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _on_joy_connection_changed(_device: int, connected: bool) -> void:
	if not connected and mode == "playing" and is_instance_valid(world):
		pause_menu()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or loading:
		return
	if graphics_menu != null and graphics_menu.is_open():
		return
	if input_menu != null and input_menu.is_open():
		return
	if audio_menu != null and audio_menu.is_open():
		return
	if is_instance_valid(world) and world.get_node("FreeDrive/DevTimeControl").visible:
		get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_F8 and mode == "pause":
		open_lighting()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_F10 or (event.physical_keycode == KEY_ESCAPE and not canvas.visible):
		if canvas.visible and world != null:
			resume()
		else:
			pause_menu()
		get_viewport().set_input_as_handled()
	elif canvas.visible:
		if event.physical_keycode == KEY_ESCAPE:
			back()
		elif mode == "profiles" and event.physical_keycode == KEY_LEFT:
			browse(page - 1)
		elif mode == "profiles" and event.physical_keycode == KEY_RIGHT:
			browse(page + 1)
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_8:
			var index: int = event.physical_keycode - KEY_1
			if index < buttons.size() and not buttons[index].disabled:
				buttons[index].pressed.emit()
		get_viewport().set_input_as_handled()
