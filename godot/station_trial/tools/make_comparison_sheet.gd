extends SceneTree
## Assembles side-by-side PNG visual comparison sheet of R-TR-02 vs ART-04
## using Godot's built-in Image API (no Python/PIL/ffmpeg required).

func _init() -> void:
	var left_path := ProjectSettings.globalize_path("res://outputs/captures/r_tr_02_sheet_shot.png")
	var right_path := ProjectSettings.globalize_path("res://outputs/captures/art_04_sheet_shot.png")
	var out_path := ProjectSettings.globalize_path("res://outputs/captures/r_tr_02_vs_art_04_comparison.png")

	var left := Image.load_from_file(left_path)
	var right := Image.load_from_file(right_path)
	if left == null or left.is_empty():
		printerr("Missing left image: ", left_path)
		quit(1)
		return
	if right == null or right.is_empty():
		printerr("Missing right image: ", right_path)
		quit(1)
		return

	left.convert(Image.FORMAT_RGBA8)
	right.convert(Image.FORMAT_RGBA8)
	var w := left.get_width()
	var h := left.get_height()
	if right.get_width() != w or right.get_height() != h:
		right.resize(w, h, Image.INTERPOLATE_BILINEAR)

	var pad := 16
	var header := 32
	var sheet := Image.create(w * 2 + pad * 3, h + header + pad * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.08, 0.09, 0.11, 1.0))

	# Subtle accent bars across the header distinguishing R-TR-02 (amber) vs ART-04 (teal).
	sheet.fill_rect(Rect2i(pad, 10, w, 14), Color(0.82, 0.56, 0.22, 1.0))
	sheet.fill_rect(Rect2i(pad * 2 + w, 10, w, 14), Color(0.18, 0.62, 0.64, 1.0))

	sheet.blit_rect(left, Rect2i(0, 0, w, h), Vector2i(pad, header + pad))
	sheet.blit_rect(right, Rect2i(0, 0, w, h), Vector2i(pad * 2 + w, header + pad))

	var err := sheet.save_png(out_path)
	if err != OK:
		printerr("Failed to save comparison sheet: ", err)
		quit(1)
		return
	print("SAVED_COMPARISON_SHEET:", out_path, " size=", sheet.get_width(), "x", sheet.get_height())
	quit(0)
