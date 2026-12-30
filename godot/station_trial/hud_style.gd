extends RefCounted
## Shared in-game HUD visual language: municipal wayfinding, transit signage and
## quiet open-world HUDs. Flat charcoal plates, condensed cream type and one
## signal colour at a time (muted amber for mission/selection, muted teal for
## location/secondary). No gradients, blur, rounded cards or ornamental borders.

const FONT_DIR := "res://fonts/"

const INK := Color("171c1b")
const INK_DEEP := Color("0f1413")
const PANEL := Color(0.075, 0.094, 0.090, 0.94)
const PANEL_SOLID := Color("141a19")
const RAISED := Color("1f2a27")
const CREAM := Color("f2e8d2")
const CREAM_SOFT := Color("d5cdb9")
const CREAM_MUTED := Color("9ea79d")
const TEAL := Color("2e625d")
const TEAL_LIGHT := Color("8fbdb3")
const AMBER := Color("d7a249")
const AMBER_LIGHT := Color("eac172")
const RULE := Color(0.95, 0.91, 0.82, 0.17)
const OUTLINE := Color("101615")

static var _fonts := {}


static func _font(file_name: String) -> FontFile:
	if _fonts.has(file_name):
		return _fonts[file_name]
	var font := FontFile.new()
	var err := font.load_dynamic_font(ProjectSettings.globalize_path(FONT_DIR + file_name))
	if err != OK:
		push_warning("HUD typeface unavailable: " + file_name)
	_fonts[file_name] = font
	return font


## Condensed signage face for locations, speed and headings.
static func display() -> FontFile:
	return _font("BarlowCondensed-SemiBold.ttf")

## Condensed medium for keys, short labels and secondary readouts.
static func sign() -> FontFile:
	return _font("BarlowCondensed-Medium.ttf")

## Semi-condensed body face for dialogue, objectives and credits.
static func body() -> FontFile:
	return _font("BarlowSemiCondensed-Regular.ttf")

## Semi-condensed bold for objectives, buttons and compact hints.
static func body_bold() -> FontFile:
	return _font("BarlowSemiCondensed-SemiBold.ttf")


static func label(value: String, font: FontFile, size: int, tint: Color) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_font_override("font", font)
	item.add_theme_font_size_override("font_size", size)
	item.add_theme_color_override("font_color", tint)
	return item


static func outlined(item: Label, width: int = 4, tint: Color = OUTLINE) -> void:
	item.add_theme_color_override("font_outline_color", tint)
	item.add_theme_constant_override("outline_size", width)


## Flat rectangular plate with optional content padding.
static func box(bg: Color, left: float = 0.0, right: float = 0.0, top: float = 0.0, bottom: float = 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.content_margin_left = left
	style.content_margin_right = right
	style.content_margin_top = top
	style.content_margin_bottom = bottom
	return style


## Flat plate with a single signal-colour edge on the side(s) requested.
static func accent_box(bg: Color, accent: Color, left_edge: int = 0, right_edge: int = 0,
		top_edge: int = 0, bottom_edge: int = 0,
		pad_left: float = 0.0, pad_right: float = 0.0, pad_top: float = 0.0, pad_bottom: float = 0.0) -> StyleBoxFlat:
	var style := box(bg, pad_left, pad_right, pad_top, pad_bottom)
	style.border_color = accent
	style.border_width_left = left_edge
	style.border_width_right = right_edge
	style.border_width_top = top_edge
	style.border_width_bottom = bottom_edge
	return style


## Thin flat rule for separating groups of information.
static func rule(tint: Color = RULE, height: float = 1.0) -> ColorRect:
	var line := ColorRect.new()
	line.color = tint
	line.custom_minimum_size = Vector2(0.0, height)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


## Action button: quiet charcoal plate at rest, amber sign plate when hovered,
## teal when pressed, with a thin amber keyboard-focus edge.
static func style_button(button: Button, font_size: int = 18) -> void:
	button.add_theme_font_override("font", body_bold())
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", CREAM)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", CREAM)
	button.add_theme_color_override("font_focus_color", CREAM)
	button.add_theme_color_override("font_hover_pressed_color", CREAM)
	button.add_theme_color_override("font_disabled_color", Color(CREAM_MUTED, 0.55))
	button.add_theme_stylebox_override("normal", box(RAISED, 14, 14, 8, 8))
	button.add_theme_stylebox_override("hover", box(AMBER, 14, 14, 8, 8))
	button.add_theme_stylebox_override("pressed", box(TEAL, 14, 14, 8, 8))
	button.add_theme_stylebox_override("disabled", box(Color("161e1c"), 14, 14, 8, 8))
	var focus := box(Color(0, 0, 0, 0))
	focus.border_color = AMBER
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)


# Fade into the scene without drawing a hard panel edge behind the text.
static func shade(parent: Control, corner: Control.LayoutPreset, extent: Vector2) -> TextureRect:
	var texture := GradientTexture2D.new()
	texture.width = 256
	texture.height = 128
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(1 if corner == Control.PRESET_TOP_RIGHT else 0,
			1 if corner == Control.PRESET_BOTTOM_LEFT else 0)
	texture.fill_to = Vector2.ONE - texture.fill_from
	texture.gradient = Gradient.new()
	texture.gradient.offsets = PackedFloat32Array([0.0, 0.36, 0.71])
	texture.gradient.colors = PackedColorArray([Color(INK_DEEP, 0.86), Color(INK_DEEP, 0.58), Color(INK_DEEP, 0.0)])
	var wash := TextureRect.new()
	wash.texture = texture
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(wash)
	wash.size = extent
	wash.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_KEEP_SIZE)
	return wash


static func floating(item: Label) -> void:
	item.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	item.add_theme_constant_override("shadow_offset_x", 0)
	item.add_theme_constant_override("shadow_offset_y", 1)
	item.add_theme_constant_override("shadow_outline_size", 3)
