extends Node
## Normal game entry owns profile selection and the lifetime of one playable world.

const PROFILES := preload("res://pilot_profiles.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const WORLD := preload("res://assets/rva_gis/pilot/richmond_free_drive.tscn")
const HUD_STYLE := preload("res://hud_style.gd")
const GFX_SETTINGS := preload("res://graphics_settings.gd")
const GFX_MENU := preload("res://graphics_settings_menu.gd")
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
var graphics_settings: GFX_SETTINGS
var graphics_menu: GFX_MENU


func _ready() -> void:
	DisplayServer.window_set_title("RVA | The Pilot")
	get_tree().auto_accept_quit = false
	var is_laptop := OS.get_cmdline_user_args().has("--laptop")
	graphics_settings = GFX_SETTINGS.new()
	graphics_settings.load_from_disk(is_laptop)
	graphics_menu = GFX_MENU.new()
	graphics_menu.name = "GraphicsSettingsMenu"
	add_child(graphics_menu)
	graphics_menu.setup(graphics_settings, null, is_laptop)
	build_menu()
	main_menu()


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
	panel.offset_top = -215
	panel.offset_bottom = 215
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
	help = HUD_STYLE.label("1–5  Choose    ↑ / ↓  Focus    Enter  Select    Esc  Back", HUD_STYLE.sign(), 14, HUD_STYLE.CREAM_MUTED)
	rows.add_child(help)


func display(title: String, body: String) -> void:
	if is_instance_valid(world):
		world.process_mode = Node.PROCESS_MODE_DISABLED
	canvas.show()
	heading.text = title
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
	option("Quit", save_and_quit)


func pause_menu() -> void:
	if world == null or loading:
		return
	world.process_mode = Node.PROCESS_MODE_DISABLED
	mode = "pause"
	var driver: Node = world.get_node("FreeDrive")
	var campaign: Node = driver.campaign
	var district := "Church Hill" if driver.opening != null and driver.opening.in_district() else "Shockoe Bottom"
	display("The Pilot · Paused", campaign.data.session.label + "\n" + campaign.summary(district))
	option("Resume", resume)
	option("Saved games", browse.bind(0))
	option("New Game", new_game)
	option("Graphics", open_graphics)
	option("Save and quit", save_and_quit)


func open_graphics() -> void:
	var target_driver: Node = world.get_node("FreeDrive") if is_instance_valid(world) else null
	var active_gfx: GFX_SETTINGS = target_driver.graphics_settings if (target_driver != null and target_driver.get("graphics_settings") != null) else graphics_settings
	graphics_menu.setup(active_gfx, target_driver, OS.get_cmdline_user_args().has("--laptop"))
	graphics_menu.open()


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
	display("Loading local streets", "Restoring the saved mission checkpoint…")
	if world != null:
		var previous: Node = world.get_node("FreeDrive").campaign
		if not previous.persist(previous.data.duplicate(true)):
			loading = false
			show_error(previous.error, load_profile.bind(path))
			return false
		world.queue_free()
		await get_tree().process_frame
	world = WORLD.instantiate()
	var driver: Node = world.get_node("FreeDrive")
	driver.campaign_path = path
	driver.session_mode = true
	driver.session_locked = true
	add_child(world)
	await driver.session_ready
	loading = false
	if not driver.initialized:
		world.process_mode = Node.PROCESS_MODE_DISABLED
		show_error("The checkpoint could not load. Your local record is retained.", load_profile.bind(path))
		return false
	active_path = path
	if not driver.campaign.persist(driver.campaign.data.duplicate(true)):
		world.process_mode = Node.PROCESS_MODE_DISABLED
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
	for action in ["gas", "brake", "left", "right", "permit_keep", "permit_close", "retry", "recover"]:
		if InputMap.has_action(action):
			Input.action_release(action)
	world.process_mode = Node.PROCESS_MODE_INHERIT
	get_viewport().gui_release_focus()
	canvas.hide()
	mode = "playing"


func _physics_process(_delta: float) -> void:
	# Menu keys must age out before gameplay polls their just-pressed state.
	if mode == "playing" and is_instance_valid(resume_driver) and Engine.get_physics_frames() >= resume_frame:
		resume_driver.session_locked = false
		resume_driver = null


func back() -> void:
	if is_instance_valid(world) and world.get_node("FreeDrive").initialized:
		resume()
	else:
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


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or loading:
		return
	if graphics_menu != null and graphics_menu.is_open():
		return
	if event.physical_keycode == KEY_F10 or (event.physical_keycode == KEY_ESCAPE and not canvas.visible):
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
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_5:
			var index: int = event.physical_keycode - KEY_1
			if index < buttons.size() and not buttons[index].disabled:
				buttons[index].pressed.emit()
		get_viewport().set_input_as_handled()
