extends CanvasLayer
## Independent developer time-of-day control (F8) for rapid visual review.
## Does not affect missions, story progression, or campaign saves.

const STYLE := preload("res://hud_style.gd")
const CYCLE := preload("res://day_night_cycle.gd")

signal requested

var driver: Node
var cycle: Node
var toggle_btn: Button
var play_btn: Button
var slider: HSlider
var readout: Label
var speed_label: Label
var _syncing := false


func _ready() -> void:
	name = "DevTimeControl"
	driver = get_parent()
	if driver != null and "day_night" in driver:
		cycle = driver.day_night
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 91
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.05, 0.58)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", STYLE.accent_box(STYLE.RAISED, STYLE.TEAL_LIGHT, 0, 3, 0, 0, 24, 24, 20, 20))
	panel.custom_minimum_size = Vector2(470, 0)
	center.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	panel.add_child(stack)
	stack.add_child(STYLE.label("DEVELOPER   /   LIGHTING", STYLE.sign(), 14, STYLE.TEAL_LIGHT))
	stack.add_child(STYLE.label("Time of Day", STYLE.display(), 30, STYLE.CREAM))
	readout = STYLE.label("", STYLE.body_bold(), 16, STYLE.AMBER)
	stack.add_child(readout)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	stack.add_child(top_row)
	toggle_btn = Button.new()
	toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle_btn.pressed.connect(_on_toggle_enabled)
	top_row.add_child(toggle_btn)
	play_btn = Button.new()
	play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_btn.pressed.connect(_on_toggle_paused)
	top_row.add_child(play_btn)
	slider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 23.98
	slider.step = 0.05
	slider.value_changed.connect(_on_slider_changed)
	stack.add_child(slider)
	var presets := GridContainer.new()
	presets.columns = 3
	presets.add_theme_constant_override("h_separation", 8)
	presets.add_theme_constant_override("v_separation", 8)
	stack.add_child(presets)
	for entry in [
		["Baseline Day", "baseline"],
		["Morning  07:30", "morning"],
		["Afternoon  13:30", "afternoon"],
		["Sunset  18:45", "sunset"],
		["Night  22:30", "night"],
		["+1 Hour", "+1"],
	]:
		var btn := Button.new()
		btn.text = entry[0]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = entry[1]
		btn.pressed.connect(func(): _apply_preset(key))
		presets.add_child(btn)
	speed_label = STYLE.label("Speed: 1x (10m day)", STYLE.body(), 14, STYLE.CREAM_SOFT)
	stack.add_child(speed_label)
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 6)
	stack.add_child(speed_row)
	for mult in [1.0, 6.0, 30.0, 120.0]:
		var sbtn := Button.new()
		sbtn.text = "%dx" % int(mult)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m: float = float(mult)
		sbtn.pressed.connect(func(): _set_speed(m))
		speed_row.add_child(sbtn)
	var io_row := HBoxContainer.new()
	io_row.add_theme_constant_override("separation", 8)
	stack.add_child(io_row)
	var save_btn := Button.new()
	save_btn.text = "Save Settings"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.pressed.connect(_on_save)
	io_row.add_child(save_btn)
	var load_btn := Button.new()
	load_btn.text = "Load Settings"
	load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_btn.pressed.connect(_on_load)
	io_row.add_child(load_btn)
	var close_btn := Button.new()
	close_btn.text = "Close  (F8 / Esc)"
	close_btn.pressed.connect(close)
	stack.add_child(close_btn)
	stack.add_child(STYLE.label("Independent of missions and campaign saves.", STYLE.body(), 13, STYLE.CREAM_SOFT))
	_refresh()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if visible:
		if event.keycode in [KEY_ESCAPE, KEY_F8]:
			get_viewport().set_input_as_handled()
			close()
	elif event.keycode == KEY_F8 and driver != null and driver.can_process() and driver.initialized and not driver.session_locked:
		if (driver.story and driver.story.opened) or (driver.tour and driver.tour.map and driver.tour.map.is_open):
			return
		get_viewport().set_input_as_handled()
		if driver.session_mode:
			requested.emit()
		else:
			open()


func open() -> void:
	_refresh()
	show()
	toggle_btn.grab_focus()


func close() -> void:
	hide()


func _refresh() -> void:
	if cycle == null:
		return
	_syncing = true
	var mode_txt := "ON" if cycle.enabled else "BASELINE (OFF)"
	readout.text = "%s  —  %s  |  Cycle: %s" % [CYCLE.format_clock(cycle.time_of_day), CYCLE.phase_name(cycle.time_of_day).capitalize(), mode_txt]
	toggle_btn.text = "Disable (Baseline)" if cycle.enabled else "Enable Cycle"
	play_btn.text = "Resume Auto-Cycle" if cycle.paused else "Pause Auto-Cycle"
	slider.value = clampf(cycle.time_of_day, slider.min_value, slider.max_value)
	var day_min := int(round((cycle.day_length_seconds / maxf(0.1, cycle.speed_multiplier)) / 60.0))
	speed_label.text = "Speed: %dx (%dm full day)" % [int(cycle.speed_multiplier), maxi(1, day_min)]
	_syncing = false


func _on_toggle_enabled() -> void:
	if cycle == null:
		return
	cycle.set_enabled(not cycle.enabled)
	_refresh()


func _on_toggle_paused() -> void:
	if cycle == null:
		return
	if not cycle.enabled:
		cycle.set_enabled(true)
	cycle.paused = not cycle.paused
	_refresh()


func _on_slider_changed(value: float) -> void:
	if _syncing or cycle == null:
		return
	cycle.set_time(value, true)
	_refresh()


func _apply_preset(key: String) -> void:
	if cycle == null:
		return
	if key == "+1":
		cycle.set_time(cycle.time_of_day + 1.0, true)
	else:
		cycle.set_preset(key)
	_refresh()


func _set_speed(mult: float) -> void:
	if cycle == null:
		return
	cycle.speed_multiplier = mult
	cycle.paused = false
	if not cycle.enabled:
		cycle.set_enabled(true)
	_refresh()


func _on_save() -> void:
	if cycle != null:
		cycle.save_settings()
		if driver != null and driver.has_method("show_interaction"):
			driver.show_interaction("Time-of-day settings saved")


func _on_load() -> void:
	if cycle != null:
		cycle.load_settings()
		_refresh()
