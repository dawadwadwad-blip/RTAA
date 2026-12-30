extends CanvasLayer
## Reusable, story-independent Graphics Settings panel styled with The Pilot's
## municipal signage UI language (HUD_STYLE). Changes preview live with no city rebake.

const HUD_STYLE := preload("res://hud_style.gd")
const GFX := preload("res://graphics_settings.gd")

signal closed(saved: bool)

var settings: GFX
var driver: Node
var laptop_mode: bool = false
var _panel: PanelContainer
var _subtitle: Label
var _preset_buttons: Dictionary = {}
var _scale_buttons: Dictionary = {}
var _shadow_buttons: Dictionary = {}
var _detail_buttons: Dictionary = {}
var _foliage_buttons: Dictionary = {}
var _traffic_buttons: Dictionary = {}
var _status_label: Label
var _scale_hint: Label
var _is_open: bool = false


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	if settings == null:
		settings = GFX.new()
	_build_ui()
	hide()


func setup(gfx_settings: GFX, target_driver: Node, is_laptop: bool = false) -> void:
	settings = gfx_settings
	driver = target_driver
	laptop_mode = is_laptop
	if _panel != null:
		refresh()


func is_open() -> bool:
	return _is_open


func open() -> void:
	_is_open = true
	if _status_label != null:
		_status_label.text = ""
	refresh()
	show()
	var active_btn: Button = _preset_buttons.get(settings.preset, _preset_buttons.get(GFX.PRESET_BALANCED, null))
	if active_btn != null:
		active_btn.call_deferred("grab_focus")


func close(saved: bool = false) -> void:
	if not _is_open:
		return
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
	_panel.offset_left = -390
	_panel.offset_right = 390
	_panel.offset_top = -275
	_panel.offset_bottom = 275
	_panel.add_theme_stylebox_override(
		"panel",
		HUD_STYLE.accent_box(HUD_STYLE.PANEL_SOLID, HUD_STYLE.AMBER, 0, 0, 4, 0, 26, 26, 20, 20)
	)
	screen.add_child(_panel)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 10)
	_panel.add_child(root_box)

	var title_row := HBoxContainer.new()
	root_box.add_child(title_row)
	var heading := HUD_STYLE.label("GRAPHICS SETTINGS", HUD_STYLE.display(), 28, HUD_STYLE.CREAM)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(heading)
	var renderer_tag := HUD_STYLE.label("GL COMPATIBILITY", HUD_STYLE.sign(), 13, HUD_STYLE.TEAL_LIGHT)
	renderer_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(renderer_tag)

	root_box.add_child(HUD_STYLE.rule())

	_subtitle = HUD_STYLE.label("", HUD_STYLE.body(), 14, HUD_STYLE.CREAM_SOFT)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_box.add_child(_subtitle)

	# Presets row
	var preset_row := _make_row(root_box, "Preset")
	for pid: StringName in GFX.preset_names():
		var btn := _make_chip_button(GFX.preset_label(pid))
		btn.pressed.connect(func() -> void:
			settings.apply_preset(pid)
			_apply_live()
			_set_status("Applied %s preset (unsaved preview)" % GFX.preset_label(pid))
			refresh()
		)
		preset_row.add_child(btn)
		_preset_buttons[pid] = btn

	root_box.add_child(HUD_STYLE.rule(Color(HUD_STYLE.RULE, 0.12)))

	# 3D Render Scale
	var scale_row := _make_row(root_box, "3D Render Scale")
	for s: float in GFX.RENDER_SCALE_OPTIONS:
		var lbl := "%d%%" % roundi(s * 100.0)
		var btn := _make_chip_button(lbl)
		btn.pressed.connect(func() -> void:
			settings.set_render_scale(s)
			_apply_live()
			_set_status("Render scale set to %d%%" % roundi(s * 100.0))
			refresh()
		)
		scale_row.add_child(btn)
		_scale_buttons[roundi(s * 100.0)] = btn
	_scale_hint = HUD_STYLE.label("", HUD_STYLE.sign(), 13, HUD_STYLE.CREAM_MUTED)
	_scale_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root_box.add_child(_scale_hint)

	# Shadows
	var shadow_row := _make_row(root_box, "Sun Shadows")
	for sid: StringName in [GFX.SHADOW_OFF, GFX.SHADOW_NEAR, GFX.SHADOW_FULL]:
		var btn := _make_chip_button(String(GFX.SHADOW_MODES[sid].label))
		btn.pressed.connect(func() -> void:
			settings.set_shadows(sid)
			_apply_live()
			_set_status("Shadows set to %s" % String(GFX.SHADOW_MODES[sid].label))
			refresh()
		)
		shadow_row.add_child(btn)
		_shadow_buttons[sid] = btn

	# Distant decorative detail
	var detail_row := _make_row(root_box, "Distant Detail")
	for did: StringName in [GFX.DETAIL_LOW, GFX.DETAIL_MEDIUM, GFX.DETAIL_HIGH]:
		var btn := _make_chip_button(String(GFX.DETAIL_MODES[did].label))
		btn.pressed.connect(func() -> void:
			settings.set_distant_detail(did)
			_apply_live()
			_set_status("Distant detail set to %s" % String(GFX.DETAIL_MODES[did].label))
			refresh()
		)
		detail_row.add_child(btn)
		_detail_buttons[did] = btn

	# Foliage range
	var foliage_row := _make_row(root_box, "Foliage Range")
	for fid: StringName in [GFX.FOLIAGE_LOW, GFX.FOLIAGE_MEDIUM, GFX.FOLIAGE_HIGH]:
		var btn := _make_chip_button(String(GFX.FOLIAGE_MODES[fid].label))
		btn.pressed.connect(func() -> void:
			settings.set_foliage_density(fid)
			_apply_live()
			_set_status("Foliage range set to %s" % String(GFX.FOLIAGE_MODES[fid].label))
			refresh()
		)
		foliage_row.add_child(btn)
		_foliage_buttons[fid] = btn

	# Traffic density
	var traffic_row := _make_row(root_box, "Traffic Density")
	for td: float in GFX.TRAFFIC_DENSITY_OPTIONS:
		var pct := roundi(td * 100.0)
		var btn := _make_chip_button("%d%%" % pct)
		btn.pressed.connect(func() -> void:
			settings.set_traffic_density(td)
			_apply_live()
			_set_status("Traffic density set to %d%%" % pct)
			refresh()
		)
		traffic_row.add_child(btn)
		_traffic_buttons[pct] = btn

	root_box.add_child(HUD_STYLE.rule())

	_status_label = HUD_STYLE.label("", HUD_STYLE.body(), 14, HUD_STYLE.TEAL_LIGHT)
	_status_label.custom_minimum_size = Vector2(0, 20)
	root_box.add_child(_status_label)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	root_box.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	HUD_STYLE.style_button(reset_btn, 16)
	reset_btn.pressed.connect(_on_reset)
	footer.add_child(reset_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var save_btn := Button.new()
	save_btn.text = "Save & Close"
	HUD_STYLE.style_button(save_btn, 16)
	save_btn.pressed.connect(_on_save_and_close)
	footer.add_child(save_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	HUD_STYLE.style_button(close_btn, 16)
	close_btn.pressed.connect(func() -> void: close(false))
	footer.add_child(close_btn)

	var help := HUD_STYLE.label(
		"Changes apply live without rebuilding the city. Road, terrain & building collision remain active. Esc closes.",
		HUD_STYLE.sign(), 13, HUD_STYLE.CREAM_MUTED
	)
	root_box.add_child(help)


func _make_row(parent: VBoxContainer, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var lbl := HUD_STYLE.label(label_text, HUD_STYLE.body_bold(), 16, HUD_STYLE.CREAM)
	lbl.custom_minimum_size = Vector2(150, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	return row


func _make_chip_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD_STYLE.style_button(btn, 15)
	return btn


func _set_chip_active(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		btn.add_theme_stylebox_override("normal", HUD_STYLE.accent_box(HUD_STYLE.TEAL, HUD_STYLE.AMBER, 0, 0, 0, 2, 10, 10, 6, 6))
		btn.add_theme_color_override("font_color", HUD_STYLE.CREAM)
	else:
		btn.add_theme_stylebox_override("normal", HUD_STYLE.box(HUD_STYLE.RAISED, 10, 10, 6, 6))
		btn.add_theme_color_override("font_color", HUD_STYLE.CREAM_SOFT)


func refresh() -> void:
	if settings == null or _subtitle == null:
		return
	var active_name := GFX.preset_label(settings.preset)
	_subtitle.text = "Active: %s  ·  Balanced preset is recommended for Intel Arc 140V (16 GB RAM)" % active_name
	for pid: StringName in _preset_buttons:
		_set_chip_active(_preset_buttons[pid], settings.preset == pid)
	var rs_pct := roundi(settings.render_scale * 100.0)
	for pct: int in _scale_buttons:
		_set_chip_active(_scale_buttons[pct], rs_pct == pct)
	var win_size := get_window().size if get_window() != null else Vector2i(1280, 720)
	var bw := maxi(1, roundi(float(win_size.x) * settings.render_scale))
	var bh := maxi(1, roundi(float(win_size.y) * settings.render_scale))
	_scale_hint.text = "3D buffer: %d × %d  ·  HUD/UI: %d × %d" % [bw, bh, win_size.x, win_size.y]
	for sid: StringName in _shadow_buttons:
		_set_chip_active(_shadow_buttons[sid], settings.shadows == sid)
	for did: StringName in _detail_buttons:
		_set_chip_active(_detail_buttons[did], settings.distant_detail == did)
	for fid: StringName in _foliage_buttons:
		_set_chip_active(_foliage_buttons[fid], settings.foliage_density == fid)
	var tr_pct := roundi(settings.traffic_density * 100.0)
	for pct: int in _traffic_buttons:
		_set_chip_active(_traffic_buttons[pct], tr_pct == pct)


func _apply_live() -> void:
	if driver != null:
		settings.apply_to_scene(driver, driver.get_viewport(), driver.get_window(), false)
		if driver.has_method("update_hud"):
			driver.update_hud()


func _set_status(msg: String) -> void:
	if _status_label != null:
		_status_label.text = msg


func _on_reset() -> void:
	settings.reset_to_defaults(laptop_mode, true)
	_apply_live()
	_set_status("Restored existing defaults")
	refresh()


func _on_save_and_close() -> void:
	var err := settings.save_to_disk()
	if err == OK:
		_set_status("Saved")
		close(true)
	else:
		_set_status("Could not save graphics settings (code %d)" % err)


func _unhandled_key_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.physical_keycode == KEY_F7:
			close(false)
			get_viewport().set_input_as_handled()
