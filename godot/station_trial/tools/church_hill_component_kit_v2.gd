extends RefCounted
## Phase 2 Upgraded Church Hill Modular Architectural Component Kit (v2).
## Improvements over v1 (same 8 shared materials & 12.00 MB CC0 texture budget):
##   - Recessed window and door reveals (shadow pockets behind trim surrounds)
##   - True-scale Richmond brickwork UV tiling (0.65 vs 0.45)
##   - Deeper multi-step Italianate/Greek Revival cornice silhouettes with frieze band
##   - Deeper covered porches (2.35m) with plinth bases and stoop cheek walls
##   - Raised masonry foundation/water-table band seating buildings cleanly onto sloped sidewalks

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
	brick.roughness = 0.89
	var br_tex_path := "res://assets/shockoe_materials/Bricks097_Color.jpg"
	var br_nrm_path := "res://assets/shockoe_materials/Bricks097_NormalGL.jpg"
	if ResourceLoader.exists(br_tex_path):
		brick.albedo_texture = load(br_tex_path)
		brick.uv1_scale = Vector3(0.65, 0.65, 0.65)
	if ResourceLoader.exists(br_nrm_path):
		brick.normal_enabled = true
		brick.normal_texture = load(br_nrm_path)
		brick.normal_scale = 0.80
	mats["brick"] = brick

	var clapboard := StandardMaterial3D.new()
	clapboard.vertex_color_use_as_albedo = true
	clapboard.albedo_color = Color.WHITE
	clapboard.roughness = 0.72
	mats["clapboard"] = clapboard

	var trim := StandardMaterial3D.new()
	trim.vertex_color_use_as_albedo = true
	trim.albedo_color = Color.WHITE
	trim.roughness = 0.64
	mats["trim"] = trim

	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.11, 0.12, 0.13)
	iron.metallic = 0.70
	iron.roughness = 0.38
	mats["iron"] = iron

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.09, 0.15, 0.21)
	glass.metallic = 0.62
	glass.roughness = 0.12
	mats["glass"] = glass

	var door := StandardMaterial3D.new()
	door.vertex_color_use_as_albedo = true
	door.albedo_color = Color.WHITE
	door.roughness = 0.44
	mats["door"] = door

	var roof := StandardMaterial3D.new()
	roof.vertex_color_use_as_albedo = true
	roof.albedo_color = Color.WHITE
	roof.roughness = 0.76
	roof.metallic = 0.22
	var cc_tex_path := "res://assets/shockoe_materials/Concrete025_Color.jpg"
	if ResourceLoader.exists(cc_tex_path):
		roof.albedo_texture = load(cc_tex_path)
		roof.uv1_scale = Vector3(0.45, 0.45, 0.45)
	mats["roof"] = roof

	var deck := StandardMaterial3D.new()
	deck.albedo_color = Color(0.44, 0.37, 0.30)
	deck.roughness = 0.88
	mats["deck"] = deck

	return mats

static func estimate_texture_memory_bytes() -> int:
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
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(0, 0)); st.add_vertex(wa)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(w, 0)); st.add_vertex(wb)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(w, h)); st.add_vertex(wc)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(0, 0)); st.add_vertex(wa)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(w, h)); st.add_vertex(wc)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(0, h)); st.add_vertex(wd)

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

static func add_window(sts: Dictionary, xf: Transform3D, pos: Vector3, width: float, height: float, style: String, trim_col: Color, wall_col: Color, lod: int) -> void:
	if lod >= 2:
		var hw := width * 0.5
		var hh := height * 0.5
		add_quad_xf(sts["glass"], xf, pos + Vector3(-hw, -hh, 0.05), pos + Vector3(hw, -hh, 0.05), pos + Vector3(hw, hh, 0.05), pos + Vector3(-hw, hh, 0.05), Vector3.BACK, Color.WHITE)
		return

	# Recessed shadow-box effect: dark inner reveal sits proud of wall plane, framing deep-set glass
	var hw := width * 0.5
	var hh := height * 0.5
	var reveal_col := trim_col.darkened(0.45)

	# Glass pane set deeper inside the surround frame
	add_quad_xf(sts["glass"], xf, pos + Vector3(-hw + 0.09, -hh + 0.09, 0.025), pos + Vector3(hw - 0.09, -hh + 0.09, 0.025), pos + Vector3(hw - 0.09, hh - 0.09, 0.025), pos + Vector3(-hw + 0.09, hh - 0.09, 0.025), Vector3.BACK, Color.WHITE)

	# Projecting cast-stone sill with drip edge
	add_box_xf(sts["trim"], xf, pos + Vector3(0, -hh - 0.05, 0.13), Vector3(width + 0.20, 0.12, 0.26), trim_col.darkened(0.05))

	# Lintel / arched hood
	if style == "arched":
		add_box_xf(sts["brick"], xf, pos + Vector3(0, hh + 0.10, 0.11), Vector3(width + 0.24, 0.20, 0.22), wall_col.darkened(0.22))
		add_box_xf(sts["trim"], xf, pos + Vector3(0, hh + 0.20, 0.13), Vector3(0.24, 0.24, 0.24), trim_col)
	else:
		add_box_xf(sts["trim"], xf, pos + Vector3(0, hh + 0.09, 0.13), Vector3(width + 0.22, 0.18, 0.24), trim_col.darkened(0.04))

	if lod == 1:
		# Mid-LOD side jambs for crisp shadow reading
		for sx in [-1.0, 1.0]:
			add_box_xf(sts["trim"], xf, pos + Vector3(sx * (hw - 0.02), 0, 0.09), Vector3(0.08, height, 0.18), reveal_col)
		return

	# LOD0: projecting jambs + dark inner reveal shadow + meeting rail + muntins
	for sx in [-1.0, 1.0]:
		add_box_xf(sts["trim"], xf, pos + Vector3(sx * (hw - 0.01), 0, 0.10), Vector3(0.10, height, 0.20), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(sx * (hw - 0.08), 0, 0.05), Vector3(0.04, height - 0.10, 0.10), reveal_col)
	add_box_xf(sts["trim"], xf, pos + Vector3(0, hh - 0.06, 0.06), Vector3(width - 0.12, 0.06, 0.12), reveal_col)
	add_box_xf(sts["trim"], xf, pos + Vector3(0, 0.02, 0.07), Vector3(width - 0.10, 0.06, 0.09), trim_col)
	if style == "6over6":
		add_box_xf(sts["trim"], xf, pos + Vector3(-width * 0.16, 0, 0.055), Vector3(0.035, height - 0.14, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(width * 0.16, 0, 0.055), Vector3(0.035, height - 0.14, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.25, 0.055), Vector3(width - 0.14, 0.035, 0.05), trim_col)
		add_box_xf(sts["trim"], xf, pos + Vector3(0, -height * 0.25, 0.055), Vector3(width - 0.14, 0.035, 0.05), trim_col)
	elif style == "storefront":
		add_box_xf(sts["iron"], xf, pos + Vector3(-width * 0.24, 0, 0.08), Vector3(0.07, height, 0.10), Color.WHITE)
		add_box_xf(sts["iron"], xf, pos + Vector3(width * 0.24, 0, 0.08), Vector3(0.07, height, 0.10), Color.WHITE)
		add_box_xf(sts["iron"], xf, pos + Vector3(0, height * 0.30, 0.08), Vector3(width, 0.07, 0.10), Color.WHITE)

static func add_door(sts: Dictionary, xf: Transform3D, pos: Vector3, width: float, height: float, double_leaf: bool, door_col: Color, trim_col: Color, lod: int) -> void:
	# Recessed door leaf
	add_box_xf(sts["door"], xf, pos + Vector3(0, 0, 0.03), Vector3(width, height, 0.06), door_col)
	if lod >= 2:
		return
	var reveal_col := trim_col.darkened(0.42)
	# Transom glass above recessed door
	add_quad_xf(sts["glass"], xf, pos + Vector3(-width * 0.45, height * 0.5 + 0.04, 0.035), pos + Vector3(width * 0.45, height * 0.5 + 0.04, 0.035), pos + Vector3(width * 0.45, height * 0.5 + 0.38, 0.035), pos + Vector3(-width * 0.45, height * 0.5 + 0.38, 0.035), Vector3.BACK, Color.WHITE)
	# Deep projecting door entablature / lintel
	add_box_xf(sts["trim"], xf, pos + Vector3(0, height * 0.5 + 0.45, 0.14), Vector3(width + 0.30, 0.18, 0.28), trim_col)
	if lod == 0:
		for sx in [-1.0, 1.0]:
			add_box_xf(sts["trim"], xf, pos + Vector3(sx * (width * 0.5 + 0.07), 0.18, 0.12), Vector3(0.14, height + 0.46, 0.24), trim_col)
			add_box_xf(sts["trim"], xf, pos + Vector3(sx * (width * 0.5 - 0.01), 0.18, 0.06), Vector3(0.04, height + 0.38, 0.12), reveal_col)
		if double_leaf:
			add_box_xf(sts["trim"], xf, pos + Vector3(0, 0, 0.08), Vector3(0.06, height, 0.06), door_col.darkened(0.28))

static func add_cornice(sts: Dictionary, xf: Transform3D, width: float, top_y: float, style: String, trim_col: Color, lod: int) -> void:
	var proj := 0.68 if style == "bracketed" else 0.40
	var ch := 0.52 if style == "bracketed" else 0.32
	# Frieze band below cornice
	add_box_xf(sts["trim"], xf, Vector3(0, top_y - ch - 0.12, 0.10), Vector3(width + 0.16, 0.28, 0.20), trim_col.darkened(0.10))
	# Projecting mid-bed mold
	add_box_xf(sts["trim"], xf, Vector3(0, top_y - ch * 0.45, proj * 0.42), Vector3(width + 0.26, ch * 0.55, proj * 0.84), trim_col)
	# Upper crown cap with strong shadow overhang
	add_box_xf(sts["trim"], xf, Vector3(0, top_y - 0.06, proj * 0.56), Vector3(width + 0.36, 0.18, proj * 1.12), trim_col.lightened(0.06))
	if lod == 0 and style == "bracketed":
		var n_br := maxi(3, int(width / 1.05))
		for i in range(n_br + 1):
			var bx := -width * 0.48 + (width * 0.96) * float(i) / float(n_br)
			add_box_xf(sts["trim"], xf, Vector3(bx, top_y - ch - 0.16, proj * 0.46), Vector3(0.14, 0.38, proj * 0.78), trim_col.darkened(0.14))

static func add_porch(sts: Dictionary, xf: Transform3D, width: float, floor_y: float, porch_type: String, trim_col: Color, lod: int) -> void:
	if porch_type == "none":
		return
	var pw := width * 0.92 if porch_type in ["full_covered", "spindle_screen"] else 2.45
	var depth := 2.35 if porch_type in ["full_covered", "spindle_screen"] else 1.65
	var deck_h := maxf(0.82, floor_y)

	# 15: stair_stoop_front + masonry cheek walls
	if lod <= 1:
		add_box_xf(sts["deck"], xf, Vector3(0, deck_h * 0.5, depth * 0.5), Vector3(pw, deck_h, depth), Color.WHITE)
		# Water-table trim lip around porch deck edge
		add_box_xf(sts["trim"], xf, Vector3(0, deck_h - 0.05, depth * 0.51), Vector3(pw + 0.10, 0.10, depth + 0.10), trim_col.darkened(0.08))
		var steps := 4 if lod == 0 else 2
		for s in range(steps):
			var sy := deck_h * (float(steps - s) / float(steps)) - (deck_h / float(steps)) * 0.5
			var sz := depth + 0.28 * float(s + 1)
			add_box_xf(sts["roof"], xf, Vector3(0, sy, sz), Vector3(1.62, deck_h / float(steps), 0.30), Color(0.68, 0.66, 0.62))
		if lod == 0:
			for sx in [-1.0, 1.0]:
				add_box_xf(sts["roof"], xf, Vector3(sx * 0.88, deck_h * 0.42, depth + 0.58), Vector3(0.16, deck_h * 0.84, 1.25), Color(0.62, 0.60, 0.56))

	if porch_type == "open_stoop":
		return
	# Deeper porch roof / hipped hood
	var roof_y := deck_h + 3.20
	add_box_xf(sts["roof"], xf, Vector3(0, roof_y, depth * 0.52), Vector3(pw + 0.28, 0.24, depth + 0.30), Color(0.28, 0.31, 0.34))
	add_box_xf(sts["trim"], xf, Vector3(0, roof_y - 0.18, depth * 0.52), Vector3(pw + 0.18, 0.16, depth + 0.18), trim_col)

	if lod >= 2:
		return

	# Columns / posts with base plinths
	var col_xs := [-pw * 0.45, pw * 0.45]
	if pw >= 4.5:
		col_xs = [-pw * 0.46, -pw * 0.16, pw * 0.16, pw * 0.46]
	for cx in col_xs:
		add_box_xf(sts["trim"], xf, Vector3(cx, (deck_h + roof_y) * 0.5, depth - 0.12), Vector3(0.18, roof_y - deck_h, 0.18), trim_col)
		if lod == 0:
			add_box_xf(sts["trim"], xf, Vector3(cx, deck_h + 0.22, depth - 0.12), Vector3(0.26, 0.44, 0.26), trim_col.darkened(0.06))

	if lod == 0 and porch_type == "spindle_screen":
		add_box_xf(sts["trim"], xf, Vector3(0, roof_y - 0.44, depth - 0.12), Vector3(pw, 0.08, 0.08), trim_col)
		var sp_n := maxi(4, int(pw / 0.34))
		for i in range(sp_n + 1):
			var sx := -pw * 0.46 + (pw * 0.92) * float(i) / float(sp_n)
			add_box_xf(sts["trim"], xf, Vector3(sx, roof_y - 0.31, depth - 0.12), Vector3(0.04, 0.28, 0.04), trim_col)

	if lod == 0:
		add_box_xf(sts["iron"], xf, Vector3(0, deck_h + 0.88, depth - 0.12), Vector3(pw, 0.06, 0.06), Color.WHITE)
		var bal_n := maxi(4, int(pw / 0.44))
		for i in range(bal_n + 1):
			var bx := -pw * 0.46 + (pw * 0.92) * float(i) / float(bal_n)
			if absf(bx) < 0.78:
				continue
			add_box_xf(sts["iron"], xf, Vector3(bx, deck_h + 0.44, depth - 0.12), Vector3(0.04, 0.86, 0.04), Color.WHITE)

static func add_canted_bay(sts: Dictionary, xf: Transform3D, x_offset: float, bottom_y: float, height: float, wall_mat: String, wall_col: Color, trim_col: Color, lod: int) -> void:
	if lod >= 2:
		return
	var bw := 2.38
	var bd := 0.95
	var cy := bottom_y + height * 0.5
	add_box_xf(sts[wall_mat], xf, Vector3(x_offset, cy, bd * 0.5), Vector3(bw, height, bd), wall_col)
	add_box_xf(sts["trim"], xf, Vector3(x_offset, bottom_y + height + 0.10, bd * 0.55), Vector3(bw + 0.22, 0.22, bd + 0.18), trim_col)
	if lod == 0:
		add_window(sts, xf, Vector3(x_offset, bottom_y + height * 0.30, bd), 0.92, 1.48, "2over2", trim_col, wall_col, 0)
		add_window(sts, xf, Vector3(x_offset, bottom_y + height * 0.72, bd), 0.92, 1.48, "2over2", trim_col, wall_col, 0)

static func add_chimney(sts: Dictionary, pos: Vector3, height: float, wall_col: Color, trim_col: Color, lod: int) -> void:
	if lod >= 2:
		return
	add_box_xf(sts["brick"], Transform3D.IDENTITY, pos + Vector3(0, height * 0.5, 0), Vector3(0.88, height, 0.68), wall_col.darkened(0.08))
	add_box_xf(sts["trim"], Transform3D.IDENTITY, pos + Vector3(0, height + 0.08, 0), Vector3(1.06, 0.18, 0.86), trim_col)
