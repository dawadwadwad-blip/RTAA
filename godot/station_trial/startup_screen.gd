extends CanvasLayer
## Branded readiness screen shared by direct world launch and the normal
## session entry. It covers the 3D viewport from the first rendered frame and
## only fades away when the world reports that it is actually playable.

const HUD_STYLE := preload("res://hud_style.gd")
const STEP_ORDER := ["streets", "position", "support", "nearby"]
const STEP_LABELS := {
	"streets": "LOCAL STREETS",
	"position": "START POSITION",
	"support": "GROUND SUPPORT",
	"nearby": "NEARBY BLOCKS",
}
const STEP_COLORS := {
	"pending": Color(0.62, 0.655, 0.616, 0.55),
	"active": HUD_STYLE.AMBER_LIGHT,
	"done": HUD_STYLE.TEAL_LIGHT,
	"error": HUD_STYLE.AMBER,
}
const BACKDROP := Color("102126")

var root: Control
var stage_label: Label
var detail_label: Label
var progress_bar: ProgressBar
var step_labels: Dictionary = {}
var _fade_tween: Tween
var _fading := false


func _init() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_build()


func _build() -> void:
	if root != null:
		return
	root = Control.new()
	root.name = "ReadinessScreen"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 72)
	margin.add_theme_constant_override("margin_right", 72)
	margin.add_theme_constant_override("margin_top", 46)
	margin.add_theme_constant_override("margin_bottom", 40)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(header)
	var city := HUD_STYLE.label("RICHMOND, VIRGINIA", HUD_STYLE.sign(), 16, HUD_STYLE.TEAL_LIGHT)
	header.add_child(city)
	var header_gap := Control.new()
	header_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_gap)
	header.add_child(HUD_STYLE.label("UTOPIA PILOT PROGRAM", HUD_STYLE.sign(), 16, HUD_STYLE.CREAM_MUTED))
	column.add_child(_spacer(14))
	column.add_child(HUD_STYLE.rule())

	var expand := Control.new()
	expand.size_flags_vertical = Control.SIZE_EXPAND_FILL
	expand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(expand)

	var brand := HUD_STYLE.label("THE PILOT", HUD_STYLE.display(), 92, HUD_STYLE.CREAM)
	brand.name = "Brand"
	column.add_child(brand)
	column.add_child(HUD_STYLE.label(
		"Wilson White - One year, one dollar and a secondhand kei truck.",
		HUD_STYLE.body(), 21, HUD_STYLE.CREAM_SOFT))
	column.add_child(_spacer(26))
	column.add_child(HUD_STYLE.rule())
	column.add_child(_spacer(18))

	stage_label = HUD_STYLE.label("Loading local streets", HUD_STYLE.display(), 36, HUD_STYLE.CREAM)
	stage_label.name = "Stage"
	stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(stage_label)
	column.add_child(_spacer(4))
	detail_label = HUD_STYLE.label(
		"Reading the city and checking your starting position.",
		HUD_STYLE.body(), 19, HUD_STYLE.CREAM_SOFT)
	detail_label.name = "Detail"
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail_label)
	column.add_child(_spacer(18))
	progress_bar = ProgressBar.new()
	progress_bar.name = "Readiness"
	progress_bar.min_value = 0.0
	progress_bar.max_value = 1.0
	progress_bar.step = 0.001
	progress_bar.value = 0.12
	progress_bar.show_percentage = false
	progress_bar.custom_minimum_size = Vector2(0.0, 5.0)
	progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_bar.add_theme_stylebox_override("background", HUD_STYLE.box(HUD_STYLE.RAISED))
	progress_bar.add_theme_stylebox_override("fill", HUD_STYLE.box(HUD_STYLE.AMBER))
	column.add_child(progress_bar)
	column.add_child(_spacer(12))
	var steps := HBoxContainer.new()
	steps.name = "Steps"
	steps.add_theme_constant_override("separation", 28)
	steps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(steps)
	for key: String in STEP_ORDER:
		var item := HUD_STYLE.label(STEP_LABELS[key], HUD_STYLE.body_bold(), 13,
			STEP_COLORS["pending"])
		item.name = "Step_" + key
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		steps.add_child(item)
		step_labels[key] = item
	column.add_child(_spacer(22))
	column.add_child(HUD_STYLE.label(
		"Map data OpenStreetMap contributors - USGS 3DEP - USDA NAIP",
		HUD_STYLE.body(), 12, HUD_STYLE.CREAM_MUTED))


func _spacer(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


func show_screen(heading: String = "", detail: String = "", progress: float = -1.0,
		steps: Dictionary = {}) -> void:
	_build()
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fading = false
	root.modulate.a = 1.0
	visible = true
	if not heading.is_empty() or not detail.is_empty():
		set_state(heading, detail, progress, steps)


func set_state(heading: String, detail: String, progress: float, steps: Dictionary = {}) -> void:
	_build()
	if not heading.is_empty():
		stage_label.text = heading
	if not detail.is_empty():
		detail_label.text = detail
	if progress >= 0.0:
		progress_bar.value = clampf(progress, 0.0, 1.0)
	var failed := false
	for key: String in STEP_ORDER:
		if not steps.has(key):
			continue
		var state := str(steps[key])
		if not STEP_COLORS.has(state):
			state = "pending"
		if state == "error":
			failed = true
		var item: Label = step_labels[key]
		var color: Color = STEP_COLORS[state]
		item.add_theme_color_override("font_color", color)
	stage_label.add_theme_color_override("font_color",
		HUD_STYLE.AMBER_LIGHT if failed else HUD_STYLE.CREAM)


func fade_out(duration := 0.30, callback: Callable = Callable()) -> void:
	_build()
	if _fading or not visible:
		if callback.is_valid():
			callback.call()
		return
	_fading = true
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(root, "modulate:a", 0.0, maxf(0.01, duration)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fade_tween.tween_callback(_on_fade_finished.bind(callback))


func _on_fade_finished(callback: Callable) -> void:
	_fading = false
	visible = false
	root.modulate.a = 1.0
	if callback.is_valid():
		callback.call()


func hide_immediately() -> void:
	_build()
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fading = false
	root.modulate.a = 1.0
	visible = false


func is_covering() -> bool:
	return visible and root.modulate.a > 0.001
