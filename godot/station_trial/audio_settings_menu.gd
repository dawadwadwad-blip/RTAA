extends CanvasLayer
## Compact audio settings submenu styled with the existing HUD_STYLE tokens.
## Compatible with pilot_session.gd's pause/main menu architecture.

signal closed

const AUDIO_SETTINGS := preload("res://audio_settings.gd")
const HUD_STYLE := preload("res://hud_style.gd")

const CHANNEL_ROWS := [
	{"key": "master", "label": "Master"},
	{"key": "vehicle", "label": "Vehicle"},
	{"key": "ambience", "label": "Ambience"},
	{"key": "sfx", "label": "Sound effects"},
	{"key": "dialogue", "label": "Dialogue"},
]

var settings: AUDIO_SETTINGS
var panel: PanelContainer
var mute_button: Button
var reset_button: Button
var back_button: Button
var sliders: Dictionary = {}
var value_labels: Dictionary = {}
var _syncing := false
var _built := false


func _ready() -> void:
	layer = 25
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	if settings != null:
		refresh()


func setup(target_settings: AUDIO_SETTINGS) -> void:
	if settings != null and settings.changed.is_connected(_on_settings_changed):
		settings.changed.disconnect(_on_settings_changed)
	settings = target_settings
	if settings != null and not settings.changed.is_connected(_on_settings_changed):
		settings.changed.connect(_on_settings_changed)
	if _built:
		refresh()


func is_open() -> bool:
	return visible


func open() -> void:
	if not _built:
		_build_ui()
	refresh()
	visible = true
	var master_slider: HSlider = sliders.get("master")
	if master_slider != null:
		master_slider.call_deferred("grab_focus")


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _build_ui() -> void:
	if _built:
		return
	_built = true
	var screen := Control.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.06, 0.13, 0.15, 0.82)
	screen.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	panel = PanelContainer.new()
	screen.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -360
	panel.offset_right = 360
	panel.offset_top = -230
	panel.offset_bottom = 230
	panel.add_theme_stylebox_override("panel",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL_SOLID, HUD_STYLE.AMBER, 0, 0, 4, 0, 28, 28, 22, 22))

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)

	rows.add_child(HUD_STYLE.label("Audio Settings", HUD_STYLE.display(), 30, HUD_STYLE.CREAM))
	rows.add_child(HUD_STYLE.rule())

	var note := HUD_STYLE.label("Ambience and Dialogue buses are ready for future street and voice audio.", HUD_STYLE.body(), 14, HUD_STYLE.CREAM_MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(note)

	for row: Dictionary in CHANNEL_ROWS:
		var key: String = row["key"]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 14)
		rows.add_child(line)

		var name_label := HUD_STYLE.label(row["label"], HUD_STYLE.body_bold(), 17, HUD_STYLE.CREAM_SOFT)
		name_label.custom_minimum_size = Vector2(148, 0)
		line.add_child(name_label)

		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 5.0
		slider.value = 100.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size = Vector2(220, 24)
		_style_slider(slider)
		slider.value_changed.connect(_on_slider_changed.bind(key))
		line.add_child(slider)
		sliders[key] = slider

		var pct := HUD_STYLE.label("100%", HUD_STYLE.sign(), 16, HUD_STYLE.CREAM)
		pct.custom_minimum_size = Vector2(56, 0)
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(pct)
		value_labels[key] = pct

	rows.add_child(HUD_STYLE.rule())

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	rows.add_child(actions)

	mute_button = Button.new()
	mute_button.text = "Mute: Off"
	mute_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD_STYLE.style_button(mute_button, 16)
	mute_button.pressed.connect(_on_mute_pressed)
	actions.add_child(mute_button)

	reset_button = Button.new()
	reset_button.text = "Reset defaults"
	reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD_STYLE.style_button(reset_button, 16)
	reset_button.pressed.connect(_on_reset_pressed)
	actions.add_child(reset_button)

	back_button = Button.new()
	back_button.text = "Back"
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD_STYLE.style_button(back_button, 16)
	back_button.pressed.connect(close)
	actions.add_child(back_button)

	var help := HUD_STYLE.label("↑ / ↓  Focus    ← / →  Adjust    M  Mute    R  Reset    Esc  Back", HUD_STYLE.sign(), 13, HUD_STYLE.CREAM_MUTED)
	rows.add_child(help)


func _style_slider(slider: HSlider) -> void:
	var track := HUD_STYLE.box(HUD_STYLE.RAISED, 0, 0, 3, 3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := HUD_STYLE.box(HUD_STYLE.AMBER, 0, 0, 3, 3)
	var fill_hl := HUD_STYLE.box(HUD_STYLE.AMBER_LIGHT, 0, 0, 3, 3)
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_hl)


func refresh() -> void:
	if settings == null or not _built:
		return
	_syncing = true
	for row: Dictionary in CHANNEL_ROWS:
		var key: String = row["key"]
		var pct := roundi(settings.get_channel_volume(key) * 100.0)
		var slider: HSlider = sliders.get(key)
		var label: Label = value_labels.get(key)
		if slider != null:
			slider.value = float(pct)
		if label != null:
			label.text = "MUTED" if (key == "master" and settings.muted) else "%d%%" % pct
	if mute_button != null:
		mute_button.text = "Mute: On" if settings.muted else "Mute: Off"
	_syncing = false


func _on_slider_changed(raw_value: float, channel: String) -> void:
	if _syncing or settings == null:
		return
	settings.set_channel_volume(channel, raw_value / 100.0, true)
	refresh()


func _on_mute_pressed() -> void:
	if settings == null:
		return
	settings.toggle_mute(true)
	refresh()


func _on_reset_pressed() -> void:
	if settings == null:
		return
	settings.reset_defaults(true)
	refresh()


func _on_settings_changed() -> void:
	if visible:
		refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_M:
		_on_mute_pressed()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_R:
		_on_reset_pressed()
		get_viewport().set_input_as_handled()
