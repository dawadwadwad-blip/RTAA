class_name RVAScreenPrint
extends RefCounted

## Lightweight, configurable screen-print palette for the portable Autumn
## fixtures. It is presentation only: no production facade or rendering pipeline
## is touched, and the values are prototype tokens, not approved art direction.

const INK := Color("1c2a33")
const PAPER := Color("f1e4c6")
const ORANGE := Color("dd5c34")
const TEAL := Color("2c6b6b")
const MUTED := Color("6b6252")


static func paper_style(border: Color = INK, width := 3) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PAPER
	style.border_color = border
	style.set_border_width_all(width)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	return style


static func stamp_style(color: Color = ORANGE) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, 0.14)
	style.border_color = color
	style.set_border_width_all(2)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


static func ink(label: Label, size := 16) -> Label:
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", size)
	return label
