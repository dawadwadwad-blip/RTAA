extends RefCounted
## Modular Church Hill architectural component library (20 reusable low-poly components).
## Pure Godot 4.7.2 procedural geometry using shared materials (reuses existing CC0 textures).
## Supports LOD0 (full detail), LOD1 (mid-distance), and LOD2 (far silhouette).

const COMPONENT_CATALOG := [
	"win_sash_6over6",
	"win_sash_2over2",
	"win_arched_top",
	"win_storefront_bay",
	"door_panel_transom",
	"door_double_victorian",
	"lintel_flat_stone",
	"lintel_arched_brick",
	"sill_cast_stone",
	"cornice_bracketed_italianate",
	"cornice_simple_molded",
	"porch_full_covered",
	"porch_hipped_hood",
	"porch_spindle_screen",
	"stair_stoop_front",
	"railing_wrought_iron",
	"bay_canted_2story",
	"wall_brick_bond",
	"wall_clapboard_siding",
	"roof_standing_seam_chimney",
]

static func create_shared_materials() -> Dictionary:
	var mats := {}

	var brick := StandardMaterial3D.new()
	brick.vertex_color_use_as_albedo = true
	brick.albedo_color = Color.WHITE
	brick.roughness = 0.88
	var br_tex_path := "res://assets/shockoe_materials/Bricks097_Color.jpg"
	var br_nrm_path := "res://assets/shockoe_materials/Bricks097_NormalGL.jpg"
	if ResourceLoader.exists(br_tex_path):
		brick.albedo_texture = load(br_tex_path)
		brick.uv1_scale = Vector3(0.45, 0.45, 0.45)
	if ResourceLoader.exists(br_nrm_path):
		brick.normal_enabled = true
		brick.normal_texture = load(br_nrm_path)
		brick.normal_scale = 0.65
	mats["brick"] = brick

	var clapboard := StandardMaterial3D.new()
	clapboard.vertex_color_use_as_albedo = true
	clapboard.albedo_color = Color.WHITE
	clapboard.roughness = 0.72
	mats["clapboard"] = clapboard

	var trim := StandardMaterial3D.new()
	trim.vertex_color_use_as_albedo = true
	trim.albedo_color = Color.WHITE
	trim.roughness = 0.68
	mats["trim"] = trim

	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.14, 0.15, 0.16)
	iron.metallic = 0.65
	iron.roughness = 0.42
	mats["iron"] = iron

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.14, 0.22, 0.28)
	glass.metallic = 0.55
	glass.roughness = 0.14
	mats["glass"] = glass

	var door := StandardMaterial3D.new()
	door.vertex_color_use_as_albedo = true
	door.albedo_color = Color.WHITE
	door.roughness = 0.48
	mats["door"] = door

	var roof := StandardMaterial3D.new()
	roof.vertex_color_use_as_albedo = true
	roof.albedo_color = Color.WHITE
	roof.roughness = 0.78
	roof.metallic = 0.18
	var cc_tex_path := "res://assets/shockoe_materials/Concrete025_Color.jpg"
	if ResourceLoader.exists(cc_tex_path):
		roof.albedo_texture = load(cc_tex_path)
		roof.uv1_scale = Vector3(0.35, 0.35, 0.35)
	mats["roof"] = roof

	var deck := StandardMaterial3D.new()
	deck.albedo_color = Color(0.46, 0.38, 0.30)
	deck.roughness = 0.86
	mats["deck"] = deck

	return mats

static func estimate_texture_memory_bytes() -> int:
	# Reuses 3 existing CC0 textures (Bricks097 color+normal, Concrete025 color)
	# Approximate uncompressed GPU footprint for 1K RGB/BC7-equivalent textures in GL Compatibility
	var total := 0
	for p in [
		"res://assets/shockoe_materials/Bricks097_Color.jpg",
		"res://assets/shockoe_materials/Bricks097_NormalGL.jpg",
		"res://assets/shockoe_materials/Concrete025_Color.jpg",
	]:
		if FileAccess.file_exists(p):
			total += 1024 * 1024 * 4
	return total

static func make_surfaces() -> Dictionary:
	var out := {}
	for k in ["brick", "clapboard", "trim", "iron", "glass", "door", "roof", "deck"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		out[k] = st
	return out

static func add_quad_xf(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3, col: Color, uv_scale: float = 1.0) -> void:
	var wa := xf * a
	var wb := xf * b
	var wc := xf * c
	var wd := xf * d
	var wn := (xf.basis * nrm).normalized()
	var w := a.distance_to(b) * uv_scale
	var h := a.distance_to(d) * uv_scale
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(0, 0))
	st.add_vertex(wa)
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(w, 0))
	st.add_vertex(wb)
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(w, h))
	st.add_vertex(wc)
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(0, 0))
	st.add_vertex(wa)
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(w, h))
	st.add_vertex(wc)
	st.set_color(col)
	st.set_normal(wn)
	st.set_uv(Vector2(0, h))
	st.add_vertex(wd)

static func add_box_xf(st: SurfaceTool, xf: Transform3D, center: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p100 := center + Vector3(h.x, -h.y, -h.z)
	var p101 := center + Vector3(h.x, -h.y, h.z)
	var p001 := center + Vector3(-h.x, -h.y, h.z)
	var p010 := center + Vector3(-h.x, h.y, -h.z)
	var p110 := center + Vector3(h.x, h.y, -h.z)
	var p111 := center + Vector3(h.x, h.y, h.z)
	var p011 := center + Vector3(-h.x, h.y, h.z)
	add_quad_xf(st, xf, p001, p101, p111, p011, Vector3.BACK, col)
	add_quad_xf(st, xf, p100, p000, p010, p110, Vector3.FORWARD, col)
	add_quad_xf(st, xf, p101, p100, p110, p111, Vector3.RIGHT, col)
	add_quad_xf(st, xf, p000, p001, p011, p010, Vector3.LEFT, col)
	add_quad_xf(st, xf, p010, p110, p111, p011, Vector3.UP, col)
	add_quad_xf(st, xf, p001, p000, p100, p101, Vector3.DOWN, col)

# 1-4: Windows (with 7-9: lintel & sill)
static func add_window(sts: Dictionary, xf: Transform3D, pos: Vector3, width: float, height: float, style: String, trim_col: Color, wall_col: Color, lod: int) -> void:
	if lod >= 2:
		# Flat glass silhouette quad only at LOD2
		var hw := width * 0.5
		var hh := height * 0.5
		add_quad_xf(sts["glass"], xf, pos + Vector3(-hw, -hh, 0.06), pos + Vector3(hw, -hh, 0.06), pos + Vector3(hw, hh, 0.06), pos + Vector3(-hw, hh, 0.06), Vector3.BACK, Color.WHITE)
		return

	# Glass pane
	var gw := width - 0.14
	var gh := height - 0.14
	add_quad_xf(sts["glass"], xf, pos + Vector3(-gw * 0.5, -gh * 0.5, 0.04), pos + Vector3(gw * 0.5, -gh * 0.5, 0.04), pos + Vector3(gw * 0.5, gh * 0.5, 0.04), pos + Vector3(-gw * 0.5, gh * 0.5, 0.04), Vector3.BACK, Color.WHITE)

	# 9: sill_cast_stone
	add_box_xf(sts["trim"], xf, pos + Vector3(0, -height * 0.5 - 0.05, 0.10), Vector3(width + 0.16, 0.11, 0.22), trim_col)

	# 7 / 8: lintel_flat_stone or lintel_arched_brick
	if style == "arched":
		add_box_xf(sts["brick"], xf, pos + Vector3(0, height * 0.5 + 0.09, 0.08), Vector3(width + 0.22, 0.18, 0.16), wall_col.darkened(0.18))
		add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.5 + 0.18, 0.10), Vector3(0.22, 0.22, 0.19), trim_col)
	else:
		add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.5 + 0.08, 0.10), Vector3(width + 0.20, 0.16, 0.20), trim_col)

	if lod == 1:
		return

	# LOD0: side casings + meeting rail + muntins
	for sx in [-1.0, 1.0]:
		add_box_xf(sts["trim"], xf, pos + Vector3(sx * (width * 0.5 - 0.03), 0, 0.07), Vector3(0.08, height, 0.10), trim_col)
	add_box_xf(sts["trim"], xf, pos + Vector3(0, 0.02, 0.08), Vector3(width - 0.06, 0.06, 0.08), trim_col)
	if style == "6over6":
		add_box_xf(sts["trim"], xf, pos + Vector3(-width * 0.16, 0, 0.07), Vector3(0.03, height - 0.10, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(width * 0.16, 0, 0.07), Vector3(0.03, height - 0.10, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.25, 0.07), Vector3(width - 0.10, 0.03, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(0, -height * 0.25, 0.07), Vector3(width - 0.10, 0.03, 0.05), trim_col)
	elif style == "storefront":
		add_box_xf(sts["iron"], xf, pos + Vector3(-width * 0.22, 0, 0.08), Vector3(0.06, height, 0.08), Color.WHITE)
		add_box_xf(sts["iron"], xf, pos + Vector3(width * 0.22, 0, 0.08), Vector3(0.06, height, 0.08), Color.WHITE)

# 5-6: Doors
static func add_door(sts: Dictionary, xf: Transform3D, pos: Vector3, width: float, height: float, double_leaf: bool, door_col: Color, trim_col: Color, lod: int) -> void:
	add_box_xf(sts["door"], xf, pos + Vector3(0, 0, 0.06), Vector3(width, height, 0.10), door_col)
	if lod >= 2:
		return
	# Transom glass above door
	add_quad_xf(sts["glass"], xf, pos + Vector3(-width * 0.45, height * 0.5 + 0.05, 0.07), pos + Vector3(width * 0.45, height * 0.5 + 0.05, 0.07), pos + Vector3(width * 0.45, height * 0.5 + 0.36, 0.07), pos + Vector3(-width * 0.45, height * 0.5 + 0.36, 0.07), Vector3.BACK, Color.WHITE)
	add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.5 + 0.42, 0.11), Vector3(width + 0.24, 0.14, 0.22), trim_col)
	if lod == 0:
		for sx in [-1.0, 1.0]:
			add_box_xf(sts["trim"], xf, pos + Vector3(sx * (width * 0.5 + 0.05), 0.16, 0.09), Vector3(0.11, height + 0.42, 0.14), trim_col)
		if double_leaf:
			add_box_xf(sts["trim"], xf, pos + Vector3(0, 0, 0.11), Vector3(0.06, height, 0.06), door_col.darkened(0.25))

# 10-11: Cornices
static func add_cornice(sts: Dictionary, xf: Transform3D, width: float, top_y: float, style: String, trim_col: Color, lod: int) -> void:
	var proj := 0.55 if style == "bracketed" else 0.32
	var ch := 0.46 if style == "bracketed" else 0.28
	add_box_xf(sts["trim"], xf, Vector3(0, top_y - ch * 0.4, proj * 0.5), Vector3(width + 0.24, ch, proj), trim_col)
	if lod == 0 and style == "bracketed":
		var n_br := maxi(3, int(width / 1.15))
		for i in range(n_br + 1):
			var bx := -width * 0.48 + (width * 0.96) * float(i) / float(n_br)
			add_box_xf(sts["trim"], xf, Vector3(bx, top_y - ch - 0.14, proj * 0.42), Vector3(0.13, 0.32, proj * 0.72), trim_col.darkened(0.08))

# 12-16: Porches, hoods, stairs, wrought-iron railings
static func add_porch(sts: Dictionary, xf: Transform3D, width: float, floor_y: float, porch_type: String, trim_col: Color, lod: int) -> void:
	if porch_type == "none":
		return
	var pw := width * 0.92 if porch_type in ["full_covered", "spindle_screen"] else 2.2
	var depth := 2.05 if porch_type in ["full_covered", "spindle_screen"] else 1.45
	var deck_h := 0.78

	# 15: stair_stoop_front
	if lod <= 1:
		add_box_xf(sts["deck"], xf, Vector3(0, deck_h * 0.5, depth * 0.5), Vector3(pw, deck_h, depth), Color.WHITE)
		var steps := 4 if lod == 0 else 2
		for s in range(steps):
			var sy := deck_h * (float(steps - s) / float(steps)) - (deck_h / float(steps)) * 0.5
			var sz := depth + 0.28 * float(s + 1)
			add_box_xf(sts["roof"], xf, Vector3(0, sy, sz), Vector3(1.55, deck_h / float(steps), 0.30), Color(0.68, 0.66, 0.62))

	# Porch roof / hipped hood
	var roof_y := floor_y + 3.15
	add_box_xf(sts["roof"], xf, Vector3(0, roof_y, depth * 0.52), Vector3(pw + 0.20, 0.22, depth + 0.24), Color(0.32, 0.34, 0.36))
	add_box_xf(sts["trim"], xf, Vector3(0, roof_y - 0.16, depth * 0.52), Vector3(pw + 0.14, 0.14, depth + 0.14), trim_col)

	if lod >= 2:
		return

	# Columns / posts
	var col_xs := [-pw * 0.45, pw * 0.45]
	if pw >= 4.5:
		col_xs = [-pw * 0.46, -pw * 0.16, pw * 0.16, pw * 0.46]
	for cx in col_xs:
		add_box_xf(sts["trim"], xf, Vector3(cx, (deck_h + roof_y) * 0.5, depth - 0.12), Vector3(0.16, roof_y - deck_h, 0.16), trim_col)

	# 14: porch_spindle_screen frieze
	if lod == 0 and porch_type == "spindle_screen":
		add_box_xf(sts["trim"], xf, Vector3(0, roof_y - 0.42, depth - 0.12), Vector3(pw, 0.08, 0.08), trim_col)
		var sp_n := maxi(4, int(pw / 0.35))
		for i in range(sp_n + 1):
			var sx := -pw * 0.46 + (pw * 0.92) * float(i) / float(sp_n)
			add_box_xf(sts["trim"], xf, Vector3(sx, roof_y - 0.30, depth - 0.12), Vector3(0.04, 0.28, 0.04), trim_col)

	# 16: railing_wrought_iron
	if lod == 0:
		add_box_xf(sts["iron"], xf, Vector3(0, deck_h + 0.88, depth - 0.12), Vector3(pw, 0.06, 0.06), Color.WHITE)
		var bal_n := maxi(4, int(pw / 0.45))
		for i in range(bal_n + 1):
			var bx := -pw * 0.46 + (pw * 0.92) * float(i) / float(bal_n)
			if absf(bx) < 0.72:
				continue
			add_box_xf(sts["iron"], xf, Vector3(bx, deck_h + 0.44, depth - 0.12), Vector3(0.04, 0.86, 0.04), Color.WHITE)

# 17: bay_canted_2story
static func add_canted_bay(sts: Dictionary, xf: Transform3D, x_offset: float, bottom_y: float, height: float, wall_mat: String, wall_col: Color, trim_col: Color, lod: int) -> void:
	if lod >= 2:
		return
	var bw := 2.35
	var bd := 0.88
	var cy := bottom_y + height * 0.5
	add_box_xf(sts[wall_mat], xf, Vector3(x_offset, cy, bd * 0.5), Vector3(bw, height, bd), wall_col)
	add_box_xf(sts["trim"], xf, Vector3(x_offset, bottom_y + height + 0.10, bd * 0.54), Vector3(bw + 0.18, 0.20, bd + 0.14), trim_col)
	if lod == 0:
		add_window(sts, xf, Vector3(x_offset, bottom_y + height * 0.30, bd), 0.92, 1.45, "2over2", trim_col, wall_col, 0)
		add_window(sts, xf, Vector3(x_offset, bottom_y + height * 0.72, bd), 0.92, 1.45, "2over2", trim_col, wall_col, 0)

# 20: roof_standing_seam_chimney
static func add_chimney(sts: Dictionary, pos: Vector3, height: float, wall_col: Color, trim_col: Color, lod: int) -> void:
	if lod >= 2:
		return
	add_box_xf(sts["brick"], Transform3D.IDENTITY, pos + Vector3(0, height * 0.5, 0), Vector3(0.85, height, 0.65), wall_col.darkened(0.08))
	add_box_xf(sts["trim"], Transform3D.IDENTITY, pos + Vector3(0, height + 0.08, 0), Vector3(1.00, 0.16, 0.80), trim_col)
