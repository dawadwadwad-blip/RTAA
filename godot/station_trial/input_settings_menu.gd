extends CanvasLayer
## Rebind UI for RVA: The Pilot input settings.

const INPUT_SETTINGS := preload("res://input_settings.gd")

var settings: RefCounted
var driver: Node
var _is_open := false
var _panel: PanelContainer
var _list: VBoxContainer
var _status: Label
var _deadzone_label: Label
var _sensitivity_label: Label
var _rebinding_action: StringName = &""
var _rebinding_slot := -1

signal closed(saved: bool)

func _ready() -> void:
	layer = 31
	process_mode = Node.PROCESS_MODE_ALWAYS
	if settings == null:
		settings = INPUT_SETTINGS.get_instance()
	_build_ui()
	hide()

func setup(input_settings: RefCounted, target_driver: Node = null) -> void:
	settings = input_settings
	driver = target_driver
	if _panel != null:
		refresh()

func is_open() -> bool:
	return _is_open

func open() -> void:
	_is_open = true
	_rebinding_action = &""
	refresh()
	show()

func close(saved: bool = false) -> void:
	if not _is_open:
		return
	if _rebinding_action != &"":
		settings.cancel_rebind()
		_rebinding_action = &""
	_is_open = false
	hide()
	closed.emit(saved)

func _build_ui() -> void:
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(screen)
	var dimmer := ColorRect.new()
	dimmer.color = Color(0.06, 0.09, 0.09, 0.72)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dimmer)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -420
	_panel.offset_right = 420
	_panel.offset_top = -290
	_panel.offset_bottom = 290
	screen.add_child(_panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	_panel.add_child(root)
	var title := Label.new()
	title.text = "INPUT SETTINGS"
	title.add_theme_font_size_override("font_size", 24)
	root.add_child(title)
	_status = Label.new()
	_status.text = ""
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 320)
	root.add_child(scroll)
	_list = VBoxContainer.new()
	scroll.add_child(_list)
	# Deadzone
	var dz_row := HBoxContainer.new()
	root.add_child(dz_row)
	var dz_name := Label.new()
	dz_name.text = "Controller deadzone"
	dz_row.add_child(dz_name)
	var dz_slider := HSlider.new()
	dz_slider.min_value = INPUT_SETTINGS.CONTROLLER_DEADZONE_MIN
	dz_slider.max_value = INPUT_SETTINGS.CONTROLLER_DEADZONE_MAX
	dz_slider.step = 0.05
	dz_slider.value = settings.controller_deadzone
	dz_slider.value_changed.connect(func(v: float) -> void:
		settings.set_controller_deadzone(v)
		_deadzone_label.text = "%.2f" % settings.controller_deadzone
	)
	dz_row.add_child(dz_slider)
	_deadzone_label = Label.new()
	_deadzone_label.text = "%.2f" % settings.controller_deadzone
	dz_row.add_child(_deadzone_label)
	# Sensitivity
	var sens_row := HBoxContainer.new()
	root.add_child(sens_row)
	var sens_name := Label.new()
	sens_name.text = "Controller sensitivity"
	sens_row.add_child(sens_name)
	var sens_slider := HSlider.new()
	sens_slider.min_value = INPUT_SETTINGS.CONTROLLER_SENSITIVITY_MIN
	sens_slider.max_value = INPUT_SETTINGS.CONTROLLER_SENSITIVITY_MAX
	sens_slider.step = 0.05
	sens_slider.value = settings.controller_sensitivity
	sens_slider.value_changed.connect(func(v: float) -> void:
		settings.set_controller_sensitivity(v)
		_sensitivity_label.text = "%.2f" % settings.controller_sensitivity
	)
	sens_row.add_child(sens_slider)
	_sensitivity_label = Label.new()
	_sensitivity_label.text = "%.2f" % settings.controller_sensitivity
	sens_row.add_child(_sensitivity_label)
	# Buttons
	var btn_row := HBoxContainer.new()
	root.add_child(btn_row)
	var reset_btn := Button.new()
	reset_btn.text = "Reset to defaults"
	reset_btn.pressed.connect(func() -> void:
		settings.reset_to_defaults(true)
		refresh()
		_status.text = "Reset to defaults"
	)
	btn_row.add_child(reset_btn)
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func() -> void:
		settings.save_to_disk()
		_status.text = "Saved"
	)
	btn_row.add_child(save_btn)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func() -> void: close(true))
	btn_row.add_child(close_btn)
	refresh()

func refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
	for action: StringName in settings.get_actions():
		var row := HBoxContainer.new()
		_list.add_child(row)
		var name_lbl := Label.new()
		name_lbl.text = settings.get_action_label(action)
		name_lbl.custom_minimum_size.x = 220
		row.add_child(name_lbl)
		var binding_lbl := Label.new()
		binding_lbl.text = _binding_text(action)
		binding_lbl.custom_minimum_size.x = 260
		row.add_child(binding_lbl)
		var rebind_btn := Button.new()
		rebind_btn.text = "Rebind"
		rebind_btn.pressed.connect(func() -> void:
			_start_rebind(action, binding_lbl, rebind_btn)
		)
		row.add_child(rebind_btn)

func _binding_text(action: StringName) -> String:
	var evs: Array = settings.get_events(action)
	var parts := []
	for ev: Dictionary in evs:
		parts.append(settings.event_display_text(ev))
	if parts.is_empty():
		return "(none)"
	return ", ".join(parts)

func _start_rebind(action: StringName, binding_lbl: Label, btn: Button) -> void:
	settings.begin_rebind(action, 0)
	_rebinding_action = action
	_status.text = "Press a key or button for %s (Esc to cancel)" % settings.get_action_label(action)
	btn.text = "Listening..."
	binding_lbl.text = "..."

func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if _rebinding_action == &"":
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			close(false)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		settings.cancel_rebind()
		_rebinding_action = &""
		_status.text = "Canceled"
		refresh()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed) and not (event is InputEventJoypadButton and event.pressed) and not (event is InputEventJoypadMotion):
		return
	settings.record_input_event(event)
	var ev_dict: Dictionary
	if event is InputEventKey:
		ev_dict = INPUT_SETTINGS._ev_key(event.physical_keycode if event.physical_keycode != 0 else event.keycode, INPUT_SETTINGS.DEVICE_KEYBOARD)
	elif event is InputEventJoypadButton:
		ev_dict = INPUT_SETTINGS._ev_joy_button(event.button_index, INPUT_SETTINGS.DEVICE_CONTROLLER)
	else:
		var jm := event as InputEventJoypadMotion
		if absf(jm.axis_value) < 0.5:
			return
		ev_dict = INPUT_SETTINGS._ev_joy_motion(jm.axis, jm.axis_value, INPUT_SETTINGS.DEVICE_CONTROLLER)
	var conflict: StringName = settings.find_conflict(ev_dict, _rebinding_action)
	if conflict != &"":
		_status.text = "Conflict: already used by %s" % settings.get_action_label(conflict)
		settings.pending_conflict = conflict
		# cancel to restore
		settings.cancel_rebind()
		_rebinding_action = &""
		refresh()
		get_viewport().set_input_as_handled()
		return
	var ok: bool = settings.commit_rebind(ev_dict)
	if ok:
		_status.text = "Bound"
	else:
		_status.text = "Bind failed"
	_rebinding_action = &""
	refresh()
	get_viewport().set_input_as_handled()
