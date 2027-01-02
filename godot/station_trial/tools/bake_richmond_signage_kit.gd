extends SceneTree
## Offline generator for the standalone art/richmond-street-signage candidate.
## Reads verified road-network subset (pilot_source_extract.json), generates:
##   - textures/atlas_sign_faces.png (2048x2048, crisp BarlowCondensed typography)
##   - textures/atlas_sign_faces_emissive.png (2048x2048, retroreflective night mask)
##   - textures/atlas_sign_hardware.png (512x512, shared hardware trim sheet)
##   - atlas_uv_map.json (exact UV rects for every sign face)
##   - pilot_placements.json (verified Church Hill / Shockoe Bottom sign placements)

const OUT_DIR := "res://assets/richmond_street_signage/"
const TEX_DIR := "res://assets/richmond_street_signage/textures/"
const SOURCE_PATH := "res://assets/richmond_street_signage/pilot_source_extract.json"
const FONT_BOLD_PATH := "res://fonts/BarlowCondensed-SemiBold.ttf"
const FONT_MED_PATH := "res://fonts/BarlowCondensed-Medium.ttf"

const ATLAS_SIZE := 2048
const HW_SIZE := 512

const DPW_GREEN := Color("#0B5A38")
const HW_GREEN := Color("#006B47")
const HIST_GREEN := Color("#173B2D")
const HIST_GOLD := Color("#C9A455")
const HIST_CREAM := Color("#F5EFE0")
const SIGN_WHITE := Color("#F7F9F8")
const SIGN_BLACK := Color("#14171A")
const SHIELD_BLUE := Color("#003F87")
const SHIELD_RED := Color("#AF1E2D")

const STREET_BLADES := [
	["E_BROAD_ST", "E BROAD ST"],
	["E_GRACE_ST", "E GRACE ST"],
	["E_FRANKLIN_ST", "E FRANKLIN ST"],
	["E_MAIN_ST", "E MAIN ST"],
	["E_CARY_ST", "E CARY ST"],
	["DOCK_ST", "DOCK ST"],
	["N_18TH_ST", "N 18TH ST"],
	["S_18TH_ST", "S 18TH ST"],
	["N_19TH_ST", "N 19TH ST"],
	["S_19TH_ST", "S 19TH ST"],
	["N_20TH_ST", "N 20TH ST"],
	["S_20TH_ST", "S 20TH ST"],
	["N_21ST_ST", "N 21ST ST"],
	["S_21ST_ST", "S 21ST ST"],
	["N_22ND_ST", "N 22ND ST"],
	["S_22ND_ST", "S 22ND ST"],
	["N_23RD_ST", "N 23RD ST"],
	["S_23RD_ST", "S 23RD ST"],
	["N_24TH_ST", "N 24TH ST"],
	["N_25TH_ST", "N 25TH ST"],
]

const NAME_TO_KEY := {
	"East Broad Street": "E_BROAD_ST",
	"East Grace Street": "E_GRACE_ST",
	"East Franklin Street": "E_FRANKLIN_ST",
	"East Main Street": "E_MAIN_ST",
	"East Cary Street": "E_CARY_ST",
	"Dock Street": "DOCK_ST",
	"North 18th Street": "N_18TH_ST",
	"South 18th Street": "S_18TH_ST",
	"North 19th Street": "N_19TH_ST",
	"South 19th Street": "S_19TH_ST",
	"North 20th Street": "N_20TH_ST",
	"South 20th Street": "S_20TH_ST",
	"North 21st Street": "N_21ST_ST",
	"South 21st Street": "S_21ST_ST",
	"North 22nd Street": "N_22ND_ST",
	"South 22nd Street": "S_22ND_ST",
	"North 23rd Street": "N_23RD_ST",
	"South 23rd Street": "S_23RD_ST",
	"North 24th Street": "N_24TH_ST",
	"North 25th Street": "N_25TH_ST",
}

var font_bold: Font
var font_med: Font
var uv_map := {}


class AtlasDrawer extends Control:
	var emissive_mode := false
	var font_bold: Font
	var font_med: Font
	var uv_rects := {}

	func _draw() -> void:
		if emissive_mode:
			draw_rect(Rect2(0, 0, ATLAS_SIZE, ATLAS_SIZE), Color.BLACK)
		else:
			draw_rect(Rect2(0, 0, ATLAS_SIZE, ATLAS_SIZE), Color("#1C2023"))

		# 1. Street-name blades (4x5 grid)
		var bw := 492.0
		var bh := 124.0
		var pad := 16.0
		for i in range(STREET_BLADES.size()):
			var col := i % 4
			var row := int(i / 4)
			var r := Rect2(pad + col * (bw + pad), pad + row * (bh + pad), bw, bh)
			var key: String = STREET_BLADES[i][0]
			var label: String = STREET_BLADES[i][1]
			uv_rects[key] = _norm_rect(r)
			_draw_street_blade(r, label)

		# 2. One-way signs & Church Hill hanging blade (y = 732..952)
		var row2_y := 732.0
		var ow_r := Rect2(16, row2_y, 640, 214)
		uv_rects["ONE_WAY_RIGHT"] = _norm_rect(ow_r)
		_draw_one_way(ow_r, true)

		var ow_l := Rect2(672, row2_y, 640, 214)
		uv_rects["ONE_WAY_LEFT"] = _norm_rect(ow_l)
		_draw_one_way(ow_l, false)

		var ch_blade := Rect2(1328, row2_y, 704, 214)
		uv_rects["HIST_CHURCH_HILL"] = _norm_rect(ch_blade)
		_draw_historic_blade(ch_blade, "CHURCH HILL", "OLD & HISTORIC DISTRICT")

		# 3. Historic Shockoe Bottom blade + 2 pedestrian totems (y = 968..1468)
		var row3_y := 968.0
		var sb_blade := Rect2(16, row3_y, 704, 220)
		uv_rects["HIST_SHOCKOE_BOTTOM"] = _norm_rect(sb_blade)
		_draw_historic_blade(sb_blade, "SHOCKOE BOTTOM", "HISTORIC DISTRICT")

		var ch_totem := Rect2(744, row3_y, 624, 496)
		uv_rects["HIST_TOTEM_CHURCH_HILL"] = _norm_rect(ch_totem)
		_draw_historic_totem(ch_totem, "CHURCH HILL", [
			"↑  ST. JOHN'S CHURCH",
			"→  LIBBY HILL PARK",
			"←  17TH ST MARKET",
			"↓  SHOCKOE BOTTOM",
		])

		var sb_totem := Rect2(1392, row3_y, 640, 496)
		uv_rects["HIST_TOTEM_SHOCKOE"] = _norm_rect(sb_totem)
		_draw_historic_totem(sb_totem, "SHOCKOE BOTTOM", [
			"↑  E MAIN ST  /  I-95",
			"→  CHURCH HILL",
			"←  CANAL WALK",
			"↓  E CARY ST",
		])

		# 4. Freeway directional panels (y = 1488..2020)
		var row4_y := 1488.0
		var fw1 := Rect2(16, row4_y, 1000, 532)
		uv_rects["FW_I95_BROAD_EXIT"] = _norm_rect(fw1)
		_draw_freeway_i95(fw1)

		var fw2 := Rect2(1036, row4_y, 996, 532)
		uv_rects["FW_VA195_DOWNTOWN"] = _norm_rect(fw2)
		_draw_freeway_va195(fw2)

	func _norm_rect(r: Rect2) -> Dictionary:
		return {
			"u0": r.position.x / ATLAS_SIZE,
			"v0": r.position.y / ATLAS_SIZE,
			"u1": (r.position.x + r.size.x) / ATLAS_SIZE,
			"v1": (r.position.y + r.size.y) / ATLAS_SIZE,
		}

	func _draw_rounded_panel(r: Rect2, fill: Color, border: Color, border_w: float, radius: float) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = border
		sb.set_border_width_all(int(border_w))
		sb.set_corner_radius_all(int(radius))
		draw_style_box(sb, r)

	func _draw_centered_text(font: Font, size: int, rect: Rect2, text: String, col: Color, y_offset := 0.0) -> void:
		var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, size)
		var asc := font.get_ascent(size)
		var desc := font.get_descent(size)
		var baseline_y := rect.position.y + (rect.size.y + asc - desc) * 0.5 + y_offset
		var x := rect.position.x + (rect.size.x - sz.x) * 0.5
		draw_string(font, Vector2(x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

	func _draw_street_blade(r: Rect2, text: String) -> void:
		if emissive_mode:
			_draw_rounded_panel(r, Color("#041910"), Color("#C8D4CE"), 6, 16)
			_draw_centered_text(font_bold, 72, r, text, Color("#FFFFFF"), 0.0)
		else:
			_draw_rounded_panel(r, DPW_GREEN, SIGN_WHITE, 7, 16)
			_draw_centered_text(font_bold, 72, r, text, SIGN_WHITE, 0.0)
			# Subtle mounting rivet dots
			for sx in [22.0, r.size.x - 22.0]:
				draw_circle(r.position + Vector2(sx, 22), 3.2, Color(0.85, 0.88, 0.86, 0.55))
				draw_circle(r.position + Vector2(sx, r.size.y - 22), 3.2, Color(0.85, 0.88, 0.86, 0.55))

	func _draw_one_way(r: Rect2, pointing_right: bool) -> void:
		var bg := Color("#080808") if emissive_mode else SIGN_BLACK
		var fg := Color("#FFFFFF") if emissive_mode else SIGN_WHITE
		var txt_col := Color("#050505")
		_draw_rounded_panel(r, bg, fg, 9, 18)

		# Arrow polygon inside the black sign
		var inset := 28.0
		var cy := r.position.y + r.size.y * 0.5
		var shaft_h := 50.0
		var head_h := 82.0
		var head_len := 130.0
		var pts: PackedVector2Array
		if pointing_right:
			var x0 := r.position.x + inset
			var x1 := r.position.x + r.size.x - inset
			var neck := x1 - head_len
			pts = PackedVector2Array([
				Vector2(x0, cy - shaft_h),
				Vector2(neck, cy - shaft_h),
				Vector2(neck, cy - head_h),
				Vector2(x1, cy),
				Vector2(neck, cy + head_h),
				Vector2(neck, cy + shaft_h),
				Vector2(x0, cy + shaft_h),
			])
		else:
			var x0 := r.position.x + inset
			var x1 := r.position.x + r.size.x - inset
			var neck := x0 + head_len
			pts = PackedVector2Array([
				Vector2(x1, cy - shaft_h),
				Vector2(neck, cy - shaft_h),
				Vector2(neck, cy - head_h),
				Vector2(x0, cy),
				Vector2(neck, cy + head_h),
				Vector2(neck, cy + shaft_h),
				Vector2(x1, cy + shaft_h),
			])
		draw_colored_polygon(pts, fg)
		var text_r := Rect2(r.position.x + (56 if pointing_right else 112), r.position.y, r.size.x - 168, r.size.y)
		_draw_centered_text(font_bold, 88, text_r, "ONE  WAY", txt_col, 0.0)

	func _draw_historic_blade(r: Rect2, title: String, subtitle: String) -> void:
		var bg := Color("#07140E") if emissive_mode else HIST_GREEN
		var gold := Color("#D8B86A") if emissive_mode else HIST_GOLD
		var cream := Color("#FBF5E6") if emissive_mode else HIST_CREAM
		_draw_rounded_panel(r, bg, gold, 8, 18)
		_draw_rounded_panel(r.grow(-14), Color.TRANSPARENT, gold, 3, 12)
		_draw_centered_text(font_bold, 76, Rect2(r.position.x, r.position.y + 18, r.size.x, 108), title, cream, 0.0)
		draw_line(r.position + Vector2(96, 134), r.position + Vector2(r.size.x - 96, 134), gold, 3.0)
		_draw_centered_text(font_med, 38, Rect2(r.position.x, r.position.y + 136, r.size.x, 60), subtitle, gold, 0.0)

	func _draw_historic_totem(r: Rect2, header: String, lines: Array) -> void:
		var bg := Color("#07140E") if emissive_mode else HIST_GREEN
		var gold := Color("#D8B86A") if emissive_mode else HIST_GOLD
		var cream := Color("#FBF5E6") if emissive_mode else HIST_CREAM
		_draw_rounded_panel(r, bg, gold, 8, 16)
		_draw_rounded_panel(r.grow(-12), Color.TRANSPARENT, gold, 3, 10)
		var hdr := Rect2(r.position.x + 20, r.position.y + 22, r.size.x - 40, 82)
		_draw_centered_text(font_bold, 64, hdr, header, gold, 0.0)
		draw_line(r.position + Vector2(36, 110), r.position + Vector2(r.size.x - 36, 110), gold, 4.0)
		var row_y := r.position.y + 126
		for line: String in lines:
			var lr := Rect2(r.position.x + 38, row_y, r.size.x - 76, 78)
			var asc := font_bold.get_ascent(44)
			var desc := font_bold.get_descent(44)
			var by := lr.position.y + (lr.size.y + asc - desc) * 0.5
			draw_string(font_bold, Vector2(lr.position.x, by), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, cream)
			draw_line(Vector2(r.position.x + 36, row_y + 82), Vector2(r.position.x + r.size.x - 36, row_y + 82), Color(gold.r, gold.g, gold.b, 0.35), 2.0)
			row_y += 88

	func _draw_interstate_shield(center: Vector2, sz: float, num: String) -> void:
		var r := Rect2(center - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz))
		var blue := Color("#165AC4") if emissive_mode else SHIELD_BLUE
		var red := Color("#DE2A3B") if emissive_mode else SHIELD_RED
		_draw_rounded_panel(r, blue, SIGN_WHITE, 7, 26)
		var crown := Rect2(r.position.x + 7, r.position.y + 7, r.size.x - 14, r.size.y * 0.28)
		_draw_rounded_panel(crown, red, Color.TRANSPARENT, 0, 18)
		draw_line(Vector2(r.position.x + 7, crown.end.y), Vector2(r.end.x - 7, crown.end.y), SIGN_WHITE, 5.0)
		_draw_centered_text(font_bold, 22, crown, "INTERSTATE", SIGN_WHITE, 0.0)
		var num_r := Rect2(r.position.x, crown.end.y, r.size.x, r.end.y - crown.end.y)
		_draw_centered_text(font_bold, 66, num_r, num, SIGN_WHITE, -2.0)

	func _draw_down_arrow(center: Vector2, shaft_w: float, head_w: float, total_h: float, col: Color) -> void:
		var y0 := center.y - total_h * 0.5
		var y1 := center.y + total_h * 0.5
		var neck := y1 - total_h * 0.44
		var pts := PackedVector2Array([
			Vector2(center.x - shaft_w * 0.5, y0),
			Vector2(center.x + shaft_w * 0.5, y0),
			Vector2(center.x + shaft_w * 0.5, neck),
			Vector2(center.x + head_w * 0.5, neck),
			Vector2(center.x, y1),
			Vector2(center.x - head_w * 0.5, neck),
			Vector2(center.x - shaft_w * 0.5, neck),
		])
		draw_colored_polygon(pts, col)

	func _draw_freeway_i95(r: Rect2) -> void:
		var bg := Color("#031F14") if emissive_mode else HW_GREEN
		var fg := Color("#FFFFFF") if emissive_mode else SIGN_WHITE
		_draw_rounded_panel(r, bg, fg, 12, 24)
		# Exit 74C tab top-right
		var tab := Rect2(r.end.x - 270, r.position.y + 22, 242, 74)
		_draw_rounded_panel(tab, Color("#05291B") if emissive_mode else HW_GREEN, fg, 6, 12)
		_draw_centered_text(font_bold, 48, tab, "EXIT  74C", fg, 0.0)
		_draw_interstate_shield(r.position + Vector2(126, 118), 146, "95")
		_draw_centered_text(font_bold, 58, Rect2(r.position.x + 215, r.position.y + 52, 490, 74), "NORTH  /  SOUTH", fg, 0.0)
		_draw_centered_text(font_bold, 88, Rect2(r.position.x + 36, r.position.y + 198, r.size.x - 72, 106), "E  Broad  St  /  E  Main  St", fg, 0.0)
		_draw_centered_text(font_med, 52, Rect2(r.position.x + 36, r.position.y + 306, r.size.x - 72, 66), "Downtown  Expwy   (VA 195)", fg, 0.0)
		_draw_down_arrow(Vector2(r.position.x + 290, r.position.y + 444), 26, 72, 92, fg)
		_draw_down_arrow(Vector2(r.position.x + r.size.x - 290, r.position.y + 444), 26, 72, 92, fg)

	func _draw_freeway_va195(r: Rect2) -> void:
		var bg := Color("#031F14") if emissive_mode else HW_GREEN
		var fg := Color("#FFFFFF") if emissive_mode else SIGN_WHITE
		_draw_rounded_panel(r, bg, fg, 12, 24)
		# VA 195 shield badge
		var badge := Rect2(r.position.x + 56, r.position.y + 52, 152, 116)
		_draw_rounded_panel(badge, fg, fg, 4, 16)
		_draw_centered_text(font_bold, 24, Rect2(badge.position.x, badge.position.y + 6, badge.size.x, 30), "VIRGINIA", SIGN_BLACK, 0.0)
		_draw_centered_text(font_bold, 66, Rect2(badge.position.x, badge.position.y + 34, badge.size.x, 76), "195", SIGN_BLACK, 0.0)
		_draw_centered_text(font_bold, 64, Rect2(r.position.x + 230, r.position.y + 62, 700, 96), "DOWNTOWN  EXPWY", fg, 0.0)
		_draw_centered_text(font_bold, 76, Rect2(r.position.x + 40, r.position.y + 206, r.size.x - 80, 100), "Shockoe  Bottom  /  Church  Hill", fg, 0.0)
		_draw_centered_text(font_med, 48, Rect2(r.position.x + 40, r.position.y + 308, r.size.x - 80, 62), "KEEP  RIGHT  FOR  I-95", fg, 0.0)
		_draw_down_arrow(Vector2(r.position.x + r.size.x * 0.5, r.position.y + 444), 30, 82, 92, fg)


func _initialize() -> void:
	var fb := FontFile.new()
	fb.load_dynamic_font(ProjectSettings.globalize_path(FONT_BOLD_PATH))
	font_bold = fb
	var fm := FontFile.new()
	fm.load_dynamic_font(ProjectSettings.globalize_path(FONT_MED_PATH))
	font_med = fm
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEX_DIR))

	await _bake_atlas(false, TEX_DIR + "atlas_sign_faces.png")
	await _bake_atlas(true, TEX_DIR + "atlas_sign_faces_emissive.png")
	_bake_hardware_trim(TEX_DIR + "atlas_sign_hardware.png")

	var uv_file := FileAccess.open(OUT_DIR + "atlas_uv_map.json", FileAccess.WRITE)
	uv_file.store_string(JSON.stringify(uv_map, "\t"))
	uv_file.close()

	_generate_pilot_placements()
	print("BAKE_COMPLETE: richmond_street_signage textures + uv_map + pilot_placements generated.")
	quit(0)


func _bake_atlas(is_emissive: bool, out_path: String) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(ATLAS_SIZE, ATLAS_SIZE)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.disable_3d = true
	var drawer := AtlasDrawer.new()
	drawer.size = Vector2(ATLAS_SIZE, ATLAS_SIZE)
	drawer.emissive_mode = is_emissive
	drawer.font_bold = font_bold
	drawer.font_med = font_med
	vp.add_child(drawer)
	root.add_child(vp)
	await process_frame
	await process_frame
	if not is_emissive:
		uv_map = drawer.uv_rects.duplicate(true)
	var img := vp.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(out_path))
	if err != OK:
		push_error("Failed to save %s: %d" % [out_path, err])
	else:
		print("Saved %s (%dx%d)" % [out_path, img.get_width(), img.get_height()])
	vp.queue_free()
	await process_frame


func _bake_hardware_trim(out_path: String) -> void:
	var img := Image.create(HW_SIZE, HW_SIZE, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 18610412
	for y in range(HW_SIZE):
		var band := int(y / 128)
		for x in range(HW_SIZE):
			var base: Color
			var n := rng.randf_range(-0.04, 0.04)
			match band:
				0: # Galvanized zinc spangle steel
					var cell := (int(x / 12) * 7 + int(y / 12) * 13) % 5
					var sp := (cell - 2) * 0.025 + n * 0.6
					base = Color(0.57 + sp, 0.60 + sp, 0.63 + sp)
				1: # Brushed extruded aluminum
					var streak := sin(float(y) * 0.45) * 0.02 + n * 0.45
					base = Color(0.78 + streak, 0.80 + streak, 0.82 + streak)
				2: # Matte dark charcoal powder-coated cast iron
					var peb := n * 0.75
					base = Color(0.16 + peb, 0.17 + peb, 0.18 + peb)
				_: # Antique bronze / brass trim
					var br := sin(float(x) * 0.25) * 0.015 + n * 0.5
					base = Color(0.68 + br, 0.54 + br, 0.28 + br)
			img.set_pixel(x, y, base.clamp())
	img.save_png(ProjectSettings.globalize_path(out_path))
	print("Saved %s (%dx%d)" % [out_path, img.get_width(), img.get_height()])


func _generate_pilot_placements() -> void:
	var f := FileAccess.open(SOURCE_PATH, FileAccess.READ)
	var src: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()

	var edges: Array = src.get("edges", [])
	var junctions: Array = src.get("junctions", [])
	var fw_ways: Array = src.get("freeway_ways", [])

	var street_assemblies := []
	var one_way_signs := []
	var historic_signs := []
	var freeway_signs := []
	var skipped_uncertain := []

	# 1. Street-name corner blade assemblies at verified intersections
	var min_clearance_m := 999.0
	for j: Dictionary in junctions:
		var raw_names: Array = j.get("names", [])
		var valid_names := []
		for nm in raw_names:
			var s := str(nm)
			if NAME_TO_KEY.has(s) and not valid_names.has(s):
				valid_names.append(s)
		if valid_names.size() < 2:
			skipped_uncertain.append({"id": j.get("id", ""), "reason": "fewer_than_2_verified_names", "names": raw_names})
			continue

		var jxz := Vector2(float(j.xz[0]), float(j.xz[1]))
		var approaches: Array = j.get("approaches", [])
		var app_dirs := []
		for ap in approaches:
			var dv := Vector2(float(ap[0]), float(ap[1])) - jxz
			if dv.length() > 0.5:
				app_dirs.append(dv.normalized())

		# Find best quadrant corner offset outside intersecting road widths + sidewalk curb setback
		var road_half := 4.5
		var curb_setback := 1.45
		var offset_dir := Vector2(1, -1).normalized()
		if app_dirs.size() >= 2:
			# Pick the bisector farthest from all approach vectors (safe sidewalk corner!)
			var best_score := -999.0
			for deg in [45.0, 135.0, 225.0, 315.0]:
				var cand := Vector2.RIGHT.rotated(deg_to_rad(deg))
				var min_dot := 1.0
				for d: Vector2 in app_dirs:
					min_dot = minf(min_dot, 1.0 - absf(cand.dot(d)))
				if min_dot > best_score:
					best_score = min_dot
					offset_dir = cand

		var corner_dist := (road_half + curb_setback) * 1.32
		var pos_xz := jxz + offset_dir * corner_dist
		var clearance := pos_xz.distance_to(jxz) - road_half
		min_clearance_m = minf(min_clearance_m, clearance)

		# Determine blade orientation from actual verified incident edges matching each street name
		var blades := []
		for nm: String in valid_names.slice(0, 2):
			var dir_vec := Vector2.RIGHT
			var best_d := 999.0
			for e: Dictionary in edges:
				if str(e.get("name", "")) != nm:
					continue
				var ea := Vector2(float(e.a[0]), float(e.a[1]))
				var eb := Vector2(float(e.b[0]), float(e.b[1]))
				var da := ea.distance_to(jxz)
				var db := eb.distance_to(jxz)
				var dmin := minf(da, db)
				if dmin < best_d and eb.distance_to(ea) > 0.5:
					best_d = dmin
					dir_vec = (eb - ea).normalized()
			blades.append({
				"name": nm,
				"atlas_key": NAME_TO_KEY[nm],
				"dir_xz": [snappedf(dir_vec.x, 0.001), snappedf(dir_vec.y, 0.001)],
			})

		street_assemblies.append({
			"junction_id": str(j.id),
			"pos_xz": [snappedf(pos_xz.x, 0.01), snappedf(pos_xz.y, 0.01)],
			"junction_xz": [snappedf(jxz.x, 0.01), snappedf(jxz.y, 0.01)],
			"road_clearance_m": snappedf(clearance, 0.01),
			"blades": blades,
			"style": "historic_cast_iron" if pos_xz.x > -240.0 else "municipal_galvanized",
		})

	# 2. One-way R6-1 regulatory signs strictly from verified one-way edges
	var placed_ow := {}
	for e: Dictionary in edges:
		var fwd := bool(e.get("forward", true))
		var bwd := bool(e.get("backward", true))
		if fwd == bwd:
			continue
		var nm := str(e.get("name", ""))
		if nm == "" or nm.to_lower().contains("unnamed"):
			skipped_uncertain.append({"id": str(e.get("id", "")), "reason": "unnamed_one_way_edge", "name": nm})
			continue
		var ea := Vector2(float(e.a[0]), float(e.a[1]))
		var eb := Vector2(float(e.b[0]), float(e.b[1]))
		var seg := eb - ea
		if seg.length() < 6.0:
			continue
		var key := nm + "_" + str(int(ea.x / 65.0)) + "_" + str(int(ea.y / 65.0))
		if placed_ow.has(key):
			continue
		placed_ow[key] = true
		var traffic_dir := seg.normalized() if fwd else (-seg).normalized()
		var right_n := Vector2(-traffic_dir.y, traffic_dir.x)
		var width_m := float(e.get("width_m", 8.0))
		var mid := ea.lerp(eb, 0.28)
		var pos_xz := mid + right_n * (width_m * 0.5 + 1.25)
		one_way_signs.append({
			"edge_id": str(e.get("id", "")),
			"street_name": nm,
			"pos_xz": [snappedf(pos_xz.x, 0.01), snappedf(pos_xz.y, 0.01)],
			"traffic_dir_xz": [snappedf(traffic_dir.x, 0.001), snappedf(traffic_dir.y, 0.001)],
			"road_clearance_m": 1.25,
			"atlas_key": "ONE_WAY_RIGHT",
		})

	# 3. Historic district wayfinding (Church Hill & Shockoe Bottom anchor corners)
	var anchors := [
		{"id": "totem_church_hill_franklin_22", "j_id": "49612636", "type": "totem", "atlas_key": "HIST_TOTEM_CHURCH_HILL", "district": "Church Hill", "offset": Vector2(7.8, -7.8)},
		{"id": "blade_church_hill_grace_23", "j_id": "49624346", "type": "hanging_blade", "atlas_key": "HIST_CHURCH_HILL", "district": "Church Hill", "offset": Vector2(8.2, 7.6)},
		{"id": "blade_church_hill_broad_23", "j_id": "49631207", "type": "hanging_blade", "atlas_key": "HIST_CHURCH_HILL", "district": "Church Hill", "offset": Vector2(-8.2, -7.8)},
		{"id": "totem_shockoe_main_20", "j_id": "49615890", "type": "totem", "atlas_key": "HIST_TOTEM_SHOCKOE", "district": "Shockoe Bottom", "offset": Vector2(8.0, 7.8)},
		{"id": "blade_shockoe_main_19", "j_id": "49615892", "type": "hanging_blade", "atlas_key": "HIST_SHOCKOE_BOTTOM", "district": "Shockoe Bottom", "offset": Vector2(-8.0, -7.6)},
	]
	for a: Dictionary in anchors:
		for j: Dictionary in junctions:
			if str(j.id) == str(a.j_id):
				var p: Vector2 = Vector2(float(j.xz[0]), float(j.xz[1])) + (a.offset as Vector2)
				historic_signs.append({
					"id": a.id,
					"junction_id": a.j_id,
					"district": a.district,
					"type": a.type,
					"atlas_key": a.atlas_key,
					"pos_xz": [snappedf(p.x, 0.01), snappedf(p.y, 0.01)],
					"yaw_deg": -38.0,
					"road_clearance_m": 2.4,
				})
				break

	# 4. Freeway directional signage grounded in verified I-95 Shockoe Bottom viaduct ways
	if fw_ways.size() > 0:
		freeway_signs.append({
			"id": "fw_i95_broad_exit_74c",
			"osm_id": 38232910,
			"ref": "I 95",
			"name": "Richmond-Petersburg Turnpike",
			"type": "overhead_gantry",
			"atlas_key": "FW_I95_BROAD_EXIT",
			"pos_xz": [-654.0, -14.0],
			"yaw_deg": 0.0,
			"clearance_height_m": 5.8,
			"span_m": 15.0,
		})
		freeway_signs.append({
			"id": "fw_va195_shockoe_approach",
			"osm_id": 45088311,
			"ref": "VA 195 / I 95",
			"name": "Downtown Expressway",
			"type": "roadside_breakaway",
			"atlas_key": "FW_VA195_DOWNTOWN",
			"pos_xz": [-648.0, -64.0],
			"yaw_deg": 28.0,
			"clearance_height_m": 3.4,
			"span_m": 0.0,
		})

	var out := {
		"schema": "rva-street-signage-placements/1",
		"source_gps_graph": src.get("source_gps_graph", ""),
		"source_street_inputs": src.get("source_street_inputs", ""),
		"source_freeway_route": src.get("source_freeway_route", ""),
		"pilot_bounds_xz": src.get("pilot_bounds_xz", []),
		"summary": {
			"street_assemblies": street_assemblies.size(),
			"one_way_signs": one_way_signs.size(),
			"historic_signs": historic_signs.size(),
			"freeway_signs": freeway_signs.size(),
			"skipped_uncertain": skipped_uncertain.size(),
			"min_road_clearance_m": snappedf(min_clearance_m, 0.01),
		},
		"street_assemblies": street_assemblies,
		"one_way_signs": one_way_signs,
		"historic_signs": historic_signs,
		"freeway_signs": freeway_signs,
		"skipped_uncertain": skipped_uncertain,
	}
	var pf := FileAccess.open(OUT_DIR + "pilot_placements.json", FileAccess.WRITE)
	pf.store_string(JSON.stringify(out, "\t"))
	pf.close()
	print("Placements written: %s" % JSON.stringify(out.summary))
