extends Control
## Pop-up 4-way directional command interface replacing the permanent HUD text strip.
## Flat wayfinding plates: charcoal sign, cream condensed type, one amber signal.

signal action_triggered(action_id: StringName)

const HUD_STYLE := preload("res://hud_style.gd")
const DIR_UP := Vector2(0, -1)
const DIR_RIGHT := Vector2(1, 0)
const DIR_DOWN := Vector2(0, 1)
const DIR_LEFT := Vector2(-1, 0)

const BG_DARK := Color(0.075, 0.094, 0.090, 0.94)
const BG_ACTIVE := Color("22302c")
const BORDER_IDLE := Color("2e625d")
const BORDER_ACTIVE := Color("d7a249")
const TEXT_MAIN := Color("f2e8d2")
const TEXT_MUTED := Color("9ea79d")
const TEXT_GOLD := Color("eac172")

var is_open := false
var open_alpha := 0.0
var selected := &"none"
var mode_label := "DRIVING"
var slots := {
	&"up": {"label": "Exit Truck", "key": "E", "action": &"interact", "enabled": true},
	&"right": {"label": "Kayak Beacon", "key": "K", "action": &"kayak", "enabled": true},
	&"down": {"label": "Reset", "key": "R", "action": &"reset", "enabled": true},
	&"left": {"label": "Graphics", "key": "F2", "action": &"quality", "enabled": true},
}

var _backdrop: ColorRect
var _hub: Control
var _center_label: Label
var _sub_label: Label
var _cards := {}
var _card_styles := {}
var _card_titles := {}
var _card_keys := {}
var _chip: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.03, 0.04, 0.04, 0.5)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	_backdrop.modulate.a = 0.0
	_backdrop.visible = false
	add_child(_backdrop)

	_hub = Control.new()
	_hub.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hub.pivot_offset = Vector2.ZERO
	_hub.modulate.a = 0.0
	_hub.visible = false
	add_child(_hub)

	# Center plate: mode name plus the one key that closes the wheel.
	var center_panel := PanelContainer.new()
	center_panel.add_theme_stylebox_override("panel",
		HUD_STYLE.accent_box(Color(0.055, 0.07, 0.066, 0.97), BORDER_ACTIVE, 0, 0, 3, 0, 16, 16, 11, 11))
	center_panel.position = Vector2(-84, -40)
	center_panel.size = Vector2(168, 80)
	center_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hub.add_child(center_panel)

	var cbox := VBoxContainer.new()
	cbox.alignment = BoxContainer.ALIGNMENT_CENTER
	cbox.add_theme_constant_override("separation", 0)
	center_panel.add_child(cbox)
	_center_label = HUD_STYLE.label(mode_label, HUD_STYLE.display(), 20, TEXT_GOLD)
	_center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cbox.add_child(_center_label)
	_sub_label = HUD_STYLE.label("Esc  Close", HUD_STYLE.sign(), 13, TEXT_MUTED)
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cbox.add_child(_sub_label)

	_make_card(&"up", Vector2(-104, -156), "▲")
	_make_card(&"right", Vector2(104, -38), "▶")
	_make_card(&"down", Vector2(-104, 80), "▼")
	_make_card(&"left", Vector2(-304, -38), "◀")

	# Quiet persistent chip, parked beside the Details control at bottom right.
	_chip = HUD_STYLE.label("TAB  COMMANDS", HUD_STYLE.sign(), 15, HUD_STYLE.CREAM_SOFT)
	_chip.name = "CommandsChip"
	_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	HUD_STYLE.outlined(_chip, 4)
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chip)
	_chip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_chip.offset_left = -222.0
	_chip.offset_right = -108.0
	_chip.offset_top = -44.0
	_chip.offset_bottom = -14.0


func _make_card(slot: StringName, pos: Vector2, arrow: String) -> void:
	var panel := PanelContainer.new()
	var style := HUD_STYLE.accent_box(BG_DARK, BORDER_IDLE, 3, 0, 0, 0, 14, 14, 9, 10)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = pos
	panel.size = Vector2(200, 76)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_entered.connect(_on_card_hover.bind(slot))
	panel.gui_input.connect(_on_card_input.bind(slot))
	_hub.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 0)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	var title := HUD_STYLE.label("%s  %s" % [arrow, slots[slot].label], HUD_STYLE.display(), 20, TEXT_MAIN)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title)

	var key_lbl := HUD_STYLE.label(str(slots[slot].key), HUD_STYLE.sign(), 14, TEXT_MUTED)
	key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(key_lbl)

	_cards[slot] = panel
	_card_styles[slot] = style
	_card_titles[slot] = title
	_card_keys[slot] = key_lbl


func set_mode(new_mode: String, up_cfg: Dictionary, right_cfg: Dictionary, down_cfg: Dictionary, left_cfg: Dictionary) -> void:
	mode_label = new_mode
	slots[&"up"] = up_cfg
	slots[&"right"] = right_cfg
	slots[&"down"] = down_cfg
	slots[&"left"] = left_cfg
	_refresh_visuals()


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	is_open = true
	selected = &"none"
	_refresh_visuals()


func close() -> void:
	is_open = false
	selected = &"none"
	_refresh_visuals()


func _refresh_visuals() -> void:
	if _center_label == null:
		return
	_center_label.text = mode_label
	var arrows := {&"up": "▲", &"right": "▶", &"down": "▼", &"left": "◀"}
	for slot: StringName in [&"up", &"right", &"down", &"left"]:
		var cfg: Dictionary = slots[slot]
		var enabled := bool(cfg.get("enabled", true))
		var active := (selected == slot) and enabled
		var style: StyleBoxFlat = _card_styles[slot]
		style.bg_color = BG_ACTIVE if active else BG_DARK
		style.border_color = BORDER_ACTIVE if active else (BORDER_IDLE if enabled else Color(0.42, 0.46, 0.44, 0.4))
		var title: Label = _card_titles[slot]
		title.text = "%s  %s" % [arrows[slot], str(cfg.get("label", ""))]
		title.add_theme_color_override("font_color", TEXT_GOLD if active else (TEXT_MAIN if enabled else TEXT_MUTED))
		var key_lbl: Label = _card_keys[slot]
		key_lbl.text = str(cfg.get("key", ""))
		key_lbl.add_theme_color_override("font_color", TEXT_GOLD if active else TEXT_MUTED)
		var panel: PanelContainer = _cards[slot]
		panel.modulate.a = 1.0 if enabled else 0.52


func handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	if event.physical_keycode == KEY_TAB:
		toggle()
		return true
	if not is_open:
		return false
	match event.physical_keycode:
		KEY_ESCAPE:
			close()
			return true
		KEY_UP, KEY_W:
			selected = &"up"
			_refresh_visuals()
			return true
		KEY_RIGHT, KEY_D:
			selected = &"right"
			_refresh_visuals()
			return true
		KEY_DOWN, KEY_S:
			selected = &"down"
			_refresh_visuals()
			return true
		KEY_LEFT, KEY_A:
			selected = &"left"
			_refresh_visuals()
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if selected != &"none":
				_trigger_slot(selected)
			return true
	return false


func _on_card_hover(slot: StringName) -> void:
	if not is_open:
		return
	selected = slot
	_refresh_visuals()


func _on_card_input(event: InputEvent, slot: StringName) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_trigger_slot(slot)


func _on_backdrop_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and event.pressed:
		close()


func _trigger_slot(slot: StringName) -> void:
	var cfg: Dictionary = slots.get(slot, {})
	if not bool(cfg.get("enabled", true)):
		return
	var action: StringName = cfg.get("action", &"")
	close()
	if action != &"":
		action_triggered.emit(action)


func step(delta: float) -> void:
	var target := 1.0 if is_open else 0.0
	var rate := 12.0 if is_open else 9.0
	open_alpha = lerpf(open_alpha, target, 1.0 - exp(-rate * delta))
	if open_alpha <= 0.008 and not is_open:
		open_alpha = 0.0
		_backdrop.visible = false
		_hub.visible = false
	else:
		_backdrop.visible = true
		_hub.visible = true
		_backdrop.modulate.a = open_alpha
		_hub.modulate.a = open_alpha
		var s := lerpf(0.94, 1.0, open_alpha)
		_hub.scale = Vector2(s, s)
	_chip.modulate.a = 1.0 - open_alpha
	_chip.visible = open_alpha < 0.96
