extends RefCounted
## Reconstructed exterior for the Children's Hospital of Richmond at VCU city block:
##   - Children's Tower (GIS survey_id 224510149, north / E Marshall St side)
##   - Children's Pavilion (GIS survey_id 224510150, south / E Broad St side)
##
## Grounding:
##   - Combined GIS footprint: 71.0 m (E-W) x 85.2 m (N-S), ~37.6 deg CW from N
##   - Seam origin: (-901.60, 0.0, -1030.49); +X = east (11th), +Z = south (Broad)
##   - Children's Tower height: verified ~260 ft (79.25 m) above avg grade
##     (49.95 m -> 129.20 m world Y penthouse top), 16 stories
##   - Children's Pavilion height: ~49.5 m above avg grade (49.95 m -> 99.5 m roof parapet)
##   - Strictly exterior only; no invented interior layouts.
##   - Follows AOP (0974610) modular SurfaceTool batching, MultiMesh streetscape & LOD0/LOD1.

const Finish = preload("res://tools/downtown_materials.gd")

const ORIGIN := Vector3(-901.60, 0.0, -1030.49)
const U_EAST := Vector3(0.7926, 0.0, 0.6097)
const V_SOUTH := Vector3(-0.6097, 0.0, 0.7926)

const HALF_W := 35.50        # 71.0 m E-W along E Broad & E Marshall
const Z_NORTH := -25.40      # Children's Tower north face (E Marshall St)
const Z_SEAM := 0.0          # Shared seam between Tower (north) and Pavilion (south)
const Z_SOUTH := 59.80       # Children's Pavilion south face (E Broad St)

const Y_SKIRT := 44.5        # Foundation skirt below min grade (49.12 m)
const Y_GROUND := 49.95      # Average block grade
const Y_COLONNADE_TOP := 55.30
const Y_FASCIA_TOP := 56.40
const Y_PODIUM_TOP := 70.20  # Shared bronze louvered parking podium roof / green terrace

# Children's Pavilion (south / Broad St)
const Y_PAV_TOP := 99.50
const Y_PAV_MECH := 102.20

# Children's Tower (north / Marshall St — verified ~260 ft / 79.25 m above avg grade)
const Y_TWR_EAST_TOP := 110.50
const Y_TWR_MECH_BAND_0 := 97.20
const Y_TWR_MECH_BAND_1 := 104.20
const Y_TWR_WEST_TOP := 124.20
const Y_TWR_PENTHOUSE_TOP := 129.20 # 79.25 m (260 ft) above 49.95 m avg grade

const LOD0_END := 360.0
const LOD1_END := 2600.0

func build() -> Node3D:
	var root := Node3D.new()
	root.name = "VCUChildrensCampus"
	root.transform = Transform3D(Basis(U_EAST, Vector3.UP, V_SOUTH), ORIGIN)

	var mats := _create_materials()
	var sts0 := _make_sts(mats.keys())
	var sts1 := _make_sts(mats.keys())

	# ------------------------------------------------------------------
	# LOD0: Detailed modular exterior (batched per material)
	# ------------------------------------------------------------------
	_build_shared_podium(sts0)
	_build_childrens_pavilion(sts0)
	_build_childrens_tower(sts0)
	_build_plaza_and_planters(sts0)

	var lod0 := Node3D.new()
	lod0.name = "LOD0"
	root.add_child(lod0)
	_commit_sts(lod0, sts0, mats, 0.0, LOD0_END, true)

	# Repeated streetscape & terrace props via MultiMeshInstance3D
	_add_streetscape_multimeshes(lod0, mats)

	# Exterior signage (Label3D, visible only on LOD0)
	_add_signage(lod0)

	# ------------------------------------------------------------------
	# LOD1: Simplified distant massing hull (exact block silhouette)
	# ------------------------------------------------------------------
	_build_lod1_hull(sts1)
	var lod1 := Node3D.new()
	lod1.name = "LOD1"
	root.add_child(lod1)
	_commit_sts(lod1, sts1, mats, LOD0_END, LOD1_END, false)

	# ------------------------------------------------------------------
	# Simple solid box collision matching block podium massing only
	# ------------------------------------------------------------------
	_add_collision(root)

	return root

func _create_materials() -> Dictionary:
	var mats := {}
	mats["curtain_glass"] = Finish.glass("6b95ae", 0.56, true)
	mats["lobby_glass"] = Finish.glass("2b4354", 0.56, true)
	mats["concrete_white"] = Finish.stone("cfd2d5", Vector2(2.0, 1.0), 0.010, 0.05, 0.36, false, false)
	mats["charcoal_mech"] = Finish.stone("393f46", Vector2(2.0, 0.48), 0.020, 0.05, 0.40, false, true)
	mats["plaza_paver"] = Finish.stone("b8b2a8", Vector2(0.85, 0.85), 0.012, 0.06, 0.48, true, false)

	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = Color(0.86, 0.72, 0.56)
	bronze.albedo_texture = _make_bronze_slat_texture()
	bronze.roughness = 0.52
	bronze.metallic = 0.38
	bronze.uv1_scale = Vector3(1.0, 1.0, 1.0)
	mats["bronze_slats"] = bronze

	var garage_dark := StandardMaterial3D.new()
	garage_dark.albedo_color = Color(0.11, 0.12, 0.14)
	garage_dark.roughness = 0.88
	garage_dark.metallic = 0.15
	mats["garage_dark"] = garage_dark

	var silver := StandardMaterial3D.new()
	silver.albedo_color = Color(0.80, 0.82, 0.85)
	silver.metallic = 0.64
	silver.roughness = 0.32
	mats["silver_fin"] = silver

	mats["accent_yellow"] = _make_accent(Color(0.94, 0.75, 0.13))
	mats["accent_lime"] = _make_accent(Color(0.54, 0.77, 0.23))
	mats["accent_cyan"] = _make_accent(Color(0.13, 0.64, 0.84))
	mats["accent_red"] = _make_accent(Color(0.85, 0.27, 0.27))
	mats["accent_orange"] = _make_accent(Color(0.92, 0.52, 0.16))

	var foliage := StandardMaterial3D.new()
	foliage.albedo_color = Color(0.24, 0.41, 0.20)
	foliage.roughness = 0.86
	mats["foliage"] = foliage

	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.29, 0.23, 0.18)
	bark.roughness = 0.92
	mats["bark"] = bark

	var beacon := StandardMaterial3D.new()
	beacon.albedo_color = Color(0.96, 0.16, 0.12)
	beacon.emission_enabled = true
	beacon.emission = Color(0.96, 0.14, 0.10)
	beacon.emission_energy_multiplier = 3.0
	mats["beacon_red"] = beacon

	return mats

func _make_accent(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = 0.28
	m.roughness = 0.38
	return m

func _make_bronze_slat_texture() -> ImageTexture:
	# Signature CHoR vertical louvered bronze/amber/wood-tone rainscreen slats
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	var palette := [
		Color(0.42, 0.30, 0.21),
		Color(0.58, 0.40, 0.25),
		Color(0.71, 0.49, 0.29),
		Color(0.36, 0.28, 0.23),
		Color(0.64, 0.45, 0.28),
		Color(0.48, 0.35, 0.24),
	]
	for x in 64:
		var slot := (x % 4)
		var slat_idx := (x / 4) % palette.size()
		var base_col: Color = palette[slat_idx]
		for y in 32:
			if slot == 3:
				img.set_pixel(x, y, Color(0.14, 0.12, 0.11, 1.0))
			else:
				var shade := 0.88 if slot == 0 else (1.06 if slot == 1 else 0.95)
				img.set_pixel(x, y, Color(clampf(base_col.r * shade, 0.0, 1.0), clampf(base_col.g * shade, 0.0, 1.0), clampf(base_col.b * shade, 0.0, 1.0), 1.0))
	return ImageTexture.create_from_image(img)

func _build_shared_podium(sts: Dictionary) -> void:
	var cz := (Z_NORTH + Z_SOUTH) * 0.5
	var full_d := Z_SOUTH - Z_NORTH

	# Solid foundation skirt up to ground-floor lobby base
	_add_box(sts["concrete_white"], Vector3(0.0, (Y_SKIRT + Y_GROUND) * 0.5, cz), Vector3(HALF_W * 2.0, Y_GROUND - Y_SKIRT, full_d))

	# Recessed ground-floor storefront lobby core (keeps open colonnade along all 4 streets)
	_add_box(sts["lobby_glass"], Vector3(0.0, (Y_GROUND + Y_COLONNADE_TOP) * 0.5, cz), Vector3(HALF_W * 2.0 - 4.4, Y_COLONNADE_TOP - Y_GROUND, full_d - 4.4))

	# Colorful playful ground-floor accent entry portals visible behind the colonnade
	_add_box(sts["accent_red"], Vector3(-24.0, Y_GROUND + 2.4, Z_SOUTH - 2.3), Vector3(6.5, 4.8, 0.6))
	_add_box(sts["accent_lime"], Vector3(14.5, Y_GROUND + 2.4, Z_SOUTH - 2.3), Vector3(6.5, 4.8, 0.6))
	_add_box(sts["accent_yellow"], Vector3(-16.0, Y_GROUND + 2.4, Z_NORTH + 2.3), Vector3(7.0, 4.8, 0.6))
	_add_box(sts["accent_cyan"], Vector3(18.0, Y_GROUND + 2.4, Z_NORTH + 2.3), Vector3(5.5, 4.8, 0.6))

	# Crisp perimeter concrete colonnade columns (round-ish octagonal via simple boxes/slims)
	for lx in [-34.6, -23.1, -11.5, 0.0, 11.5, 23.1, 34.6]:
		_add_box(sts["concrete_white"], Vector3(lx, (Y_GROUND + Y_COLONNADE_TOP) * 0.5, Z_SOUTH - 0.7), Vector3(0.85, Y_COLONNADE_TOP - Y_GROUND, 0.85))
		_add_box(sts["concrete_white"], Vector3(lx, (Y_GROUND + Y_COLONNADE_TOP) * 0.5, Z_NORTH + 0.7), Vector3(0.85, Y_COLONNADE_TOP - Y_GROUND, 0.85))
	for lz in [-14.0, -2.0, 10.0, 22.0, 34.0, 46.0]:
		_add_box(sts["concrete_white"], Vector3(-HALF_W + 0.7, (Y_GROUND + Y_COLONNADE_TOP) * 0.5, lz), Vector3(0.85, Y_COLONNADE_TOP - Y_GROUND, 0.85))
		_add_box(sts["concrete_white"], Vector3(HALF_W - 0.7, (Y_GROUND + Y_COLONNADE_TOP) * 0.5, lz), Vector3(0.85, Y_COLONNADE_TOP - Y_GROUND, 0.85))

	# Crisp white/light-gray podium fascia band above colonnade
	_add_box(sts["concrete_white"], Vector3(0.0, (Y_COLONNADE_TOP + Y_FASCIA_TOP) * 0.5, cz), Vector3(HALF_W * 2.0 + 0.4, Y_FASCIA_TOP - Y_COLONNADE_TOP, full_d + 0.4))

	# Levels 2-5 unified parking garage podium core (dark ventilated recess)
	_add_box(sts["garage_dark"], Vector3(0.0, (Y_FASCIA_TOP + Y_PODIUM_TOP) * 0.5, cz), Vector3(HALF_W * 2.0 - 0.6, Y_PODIUM_TOP - Y_FASCIA_TOP, full_d - 0.6))

	# Signature bronze/amber vertical louvered rainscreen cladding on all 4 podium facades
	var py_mid := (Y_FASCIA_TOP + Y_PODIUM_TOP) * 0.5
	var py_h := Y_PODIUM_TOP - Y_FASCIA_TOP
	_add_box(sts["bronze_slats"], Vector3(0.0, py_mid, Z_SOUTH - 0.15), Vector3(HALF_W * 2.0, py_h, 0.30))
	_add_box(sts["bronze_slats"], Vector3(0.0, py_mid, Z_NORTH + 0.15), Vector3(HALF_W * 2.0, py_h, 0.30))
	_add_box(sts["bronze_slats"], Vector3(-HALF_W + 0.15, py_mid, cz), Vector3(0.30, py_h, full_d))
	_add_box(sts["bronze_slats"], Vector3(HALF_W - 0.15, py_mid, cz), Vector3(0.30, py_h, full_d))

	# Horizontal light-gray concrete slab edges across the unified bronze podium
	for sy in [59.85, 63.30, 66.75, Y_PODIUM_TOP]:
		_add_box(sts["concrete_white"], Vector3(0.0, sy, cz), Vector3(HALF_W * 2.0 + 0.55, 0.36, full_d + 0.55))

	# Planted green roof terrace planter strip along south & west edges of podium roof
	_add_box(sts["foliage"], Vector3(0.0, Y_PODIUM_TOP + 0.45, Z_SOUTH - 1.4), Vector3(HALF_W * 2.0 - 2.0, 0.72, 1.8))
	_add_box(sts["foliage"], Vector3(-HALF_W + 1.4, Y_PODIUM_TOP + 0.45, 29.0), Vector3(1.8, 0.72, 54.0))

func _build_childrens_pavilion(sts: Dictionary) -> void:
	# Occupies south/Broad St half of the block: z = +1.0 to +56.8
	var p_z0 := 1.0
	var p_z1 := 56.8
	var p_cz := (p_z0 + p_z1) * 0.5
	var p_d := p_z1 - p_z0
	var p_y0 := Y_PODIUM_TOP + 0.2
	var p_y1 := Y_PAV_TOP
	var p_ym := (p_y0 + p_y1) * 0.5
	var p_h := p_y1 - p_y0

	# Main blue-silver reflective curtain wall volume
	_add_box(sts["curtain_glass"], Vector3(0.0, p_ym, p_cz), Vector3(HALF_W * 2.0 - 2.4, p_h, p_d))

	# Signature pleated/cantilevered vertical glass bay reliefs along E Broad St facade (+Z)
	for bx in [-26.0, -14.0, 8.0, 20.0, 30.0]:
		_add_box(sts["curtain_glass"], Vector3(bx, p_ym, p_z1 + 0.55), Vector3(6.8, p_h - 0.8, 1.1))

	# Horizontal silver spandrel bands across Pavilion glass tower
	var sy := p_y0 + 4.1
	while sy < p_y1 - 1.2:
		_add_box(sts["silver_fin"], Vector3(0.0, sy, p_cz), Vector3(HALF_W * 2.0 - 1.9, 0.26, p_d + 0.5))
		sy += 4.1

	# Vertical silver mullions on E Broad (+Z) & N 10th (-X) facades
	for mx in [-31.0, -21.0, -11.0, -1.0, 9.0, 19.0, 29.0]:
		_add_box(sts["silver_fin"], Vector3(mx, p_ym, p_z1 + 0.22), Vector3(0.24, p_h, 0.42))
	for mz in [6.0, 18.0, 30.0, 42.0, 52.0]:
		_add_box(sts["silver_fin"], Vector3(-HALF_W + 1.0, p_ym, mz), Vector3(0.42, p_h, 0.24))

	# Signature recessed double-height sky-terrace cutout with BRIGHT LIME-GREEN walls (upper-left Broad St)
	var st_x := -17.5
	var st_y := 89.2
	_add_box(sts["garage_dark"], Vector3(st_x, st_y, p_z1 + 0.35), Vector3(13.2, 8.6, 1.35))
	# Bright lime-green interior side cheeks & sill facing Broad St
	_add_box(sts["accent_lime"], Vector3(st_x + 6.45, st_y, p_z1 + 0.42), Vector3(0.45, 8.6, 1.55))
	_add_box(sts["accent_lime"], Vector3(st_x - 6.45, st_y, p_z1 + 0.42), Vector3(0.45, 8.6, 1.55))
	_add_box(sts["accent_lime"], Vector3(st_x, st_y - 4.15, p_z1 + 0.42), Vector3(13.2, 0.45, 1.55))
	# Single white structural column in the sky terrace
	_add_box(sts["concrete_white"], Vector3(st_x - 1.5, st_y, p_z1 + 0.65), Vector3(0.7, 8.4, 0.7))

	# Crisp Pavilion roof parapet crown & recessed mechanical enclosure
	_add_box(sts["concrete_white"], Vector3(0.0, p_y1 + 0.4, p_cz), Vector3(HALF_W * 2.0 - 1.8, 0.85, p_d + 0.6))
	_add_box(sts["charcoal_mech"], Vector3(0.0, (p_y1 + 0.8 + Y_PAV_MECH) * 0.5, 24.0), Vector3(36.0, Y_PAV_MECH - (p_y1 + 0.8), 22.0))

func _build_childrens_tower(sts: Dictionary) -> void:
	# Occupies north / E Marshall St half of the block: z = -25.0 to +1.0
	# Primary taller WEST wing (rises to 124.2 m parapet + 129.2 m penthouse = 79.25 m / 260 ft above avg grade)
	var w_cx := -10.5
	var w_cz := -11.5
	var w_sx := 49.0
	var w_sz := 26.5

	# Lower glass body (above shared podium to mid mechanical band)
	_add_box(sts["curtain_glass"], Vector3(w_cx, (Y_PODIUM_TOP + Y_TWR_MECH_BAND_0) * 0.5, w_cz), Vector3(w_sx, Y_TWR_MECH_BAND_0 - Y_PODIUM_TOP, w_sz))
	# Distinctive dark charcoal/slate horizontal mechanical band wrapping tower
	_add_box(sts["charcoal_mech"], Vector3(w_cx, (Y_TWR_MECH_BAND_0 + Y_TWR_MECH_BAND_1) * 0.5, w_cz), Vector3(w_sx + 0.7, Y_TWR_MECH_BAND_1 - Y_TWR_MECH_BAND_0, w_sz + 0.7))
	# Upper crown glass volume (above mechanical band to roof parapet)
	_add_box(sts["curtain_glass"], Vector3(w_cx, (Y_TWR_MECH_BAND_1 + Y_TWR_WEST_TOP) * 0.5, w_cz), Vector3(w_sx, Y_TWR_WEST_TOP - Y_TWR_MECH_BAND_1, w_sz))
	# Parapet cap
	_add_box(sts["concrete_white"], Vector3(w_cx, Y_TWR_WEST_TOP + 0.45, w_cz), Vector3(w_sx + 0.6, 0.9, w_sz + 0.6))

	# Stepped slightly lower EAST wing along N 11th St
	var e_cx := 24.5
	var e_cz := -9.5
	var e_sx := 21.0
	var e_sz := 24.0
	_add_box(sts["curtain_glass"], Vector3(e_cx, (Y_PODIUM_TOP + Y_TWR_EAST_TOP) * 0.5, e_cz), Vector3(e_sx, Y_TWR_EAST_TOP - Y_PODIUM_TOP, e_sz))
	_add_box(sts["concrete_white"], Vector3(e_cx, Y_TWR_EAST_TOP + 0.45, e_cz), Vector3(e_sx + 0.5, 0.9, e_sz + 0.5))

	# Dramatic BRIGHT YELLOW cantilevered soffit/frame accents (signature HKS Tower silhouette)
	_add_box(sts["accent_yellow"], Vector3(w_cx - 24.8, (Y_TWR_MECH_BAND_1 + Y_TWR_WEST_TOP) * 0.5, w_cz - 13.0), Vector3(0.85, Y_TWR_WEST_TOP - Y_TWR_MECH_BAND_1, 0.85))
	_add_box(sts["accent_yellow"], Vector3(-34.6, Y_TWR_MECH_BAND_1 + 0.3, w_cz - 13.3), Vector3(16.0, 0.8, 1.3))
	_add_box(sts["accent_yellow"], Vector3(14.2, (Y_PODIUM_TOP + Y_TWR_WEST_TOP) * 0.5, w_cz - 13.3), Vector3(0.85, Y_TWR_WEST_TOP - Y_PODIUM_TOP, 1.1))
	_add_box(sts["accent_yellow"], Vector3(24.5, Y_TWR_EAST_TOP - 0.5, e_cz - 12.2), Vector3(21.4, 0.85, 1.1))

	# Horizontal silver floor bands across Tower
	var ty := Y_PODIUM_TOP + 4.5
	while ty < Y_TWR_WEST_TOP - 1.5:
		if ty < Y_TWR_MECH_BAND_0 - 0.8 or ty > Y_TWR_MECH_BAND_1 + 0.8:
			_add_box(sts["silver_fin"], Vector3(w_cx, ty, w_cz), Vector3(w_sx + 0.45, 0.24, w_sz + 0.45))
		if ty < Y_TWR_EAST_TOP - 1.5:
			_add_box(sts["silver_fin"], Vector3(e_cx, ty, e_cz), Vector3(e_sx + 0.42, 0.24, e_sz + 0.42))
		ty += 4.5

	# Signature scattered colorful vertical fins (batched by color across N Marshall, W 10th & E 11th faces)
	var fin_keys := ["accent_yellow", "accent_lime", "accent_cyan", "accent_red", "accent_orange"]
	var north_fins := [
		[-30.0, 78.0, 12.0, 0], [-23.5, 86.0, 16.0, 2], [-18.0, 75.0, 11.0, 1],
		[-11.5, 108.0, 14.0, 3], [-6.0, 116.0, 12.0, 0], [1.5, 84.0, 18.0, 4],
		[8.0, 112.0, 15.0, 2], [-27.0, 114.0, 13.0, 1], [-14.0, 82.0, 14.0, 4],
		[21.0, 88.0, 15.0, 2], [28.5, 96.0, 14.0, 0], [32.0, 80.0, 11.0, 3],
	]
	for f in north_fins:
		var key: String = fin_keys[int(f[3])]
		var zf := (w_cz - w_sz * 0.5 - 0.35) if float(f[0]) < 14.5 else (e_cz - e_sz * 0.5 - 0.35)
		_add_box(sts[key], Vector3(float(f[0]), float(f[1]), zf), Vector3(0.45, float(f[2]), 0.72))

	var west_fins := [
		[-21.0, 84.0, 14.0, 2], [-14.0, 113.0, 15.0, 0], [-6.0, 80.0, 12.0, 1],
		[-2.0, 115.0, 12.0, 3], [-18.0, 117.0, 11.0, 4],
	]
	for wf in west_fins:
		var wkey: String = fin_keys[int(wf[3])]
		_add_box(sts[wkey], Vector3(w_cx - w_sx * 0.5 - 0.35, float(wf[1]), float(wf[0])), Vector3(0.72, float(wf[2]), 0.45))

	# Colorful corner kite/pinwheel emblem clusters near top of NW/NE corners
	_add_box(sts["accent_yellow"], Vector3(11.0, Y_TWR_WEST_TOP - 3.6, w_cz - w_sz * 0.5 - 0.35), Vector3(2.2, 2.2, 0.3))
	_add_box(sts["accent_cyan"], Vector3(13.0, Y_TWR_WEST_TOP - 3.6, w_cz - w_sz * 0.5 - 0.35), Vector3(2.0, 2.2, 0.3))
	_add_box(sts["accent_lime"], Vector3(11.0, Y_TWR_WEST_TOP - 5.6, w_cz - w_sz * 0.5 - 0.35), Vector3(2.2, 2.0, 0.3))
	_add_box(sts["accent_red"], Vector3(13.0, Y_TWR_WEST_TOP - 5.6, w_cz - w_sz * 0.5 - 0.35), Vector3(2.0, 2.0, 0.3))

	# Rooftop gray louvered mechanical penthouse reaching 129.20 m world Y (~79.25 m / 260 ft above avg grade)
	_add_box(sts["charcoal_mech"], Vector3(-8.5, (Y_TWR_WEST_TOP + 0.9 + Y_TWR_PENTHOUSE_TOP) * 0.5, -11.5), Vector3(23.0, Y_TWR_PENTHOUSE_TOP - (Y_TWR_WEST_TOP + 0.9), 18.0))
	_add_box(sts["silver_fin"], Vector3(-8.5, Y_TWR_PENTHOUSE_TOP + 0.14, -11.5), Vector3(23.4, 0.28, 18.4))

	# Red FAA aviation obstruction beacons at penthouse corners
	for bx in [-19.6, 2.6]:
		for bz in [-20.1, -2.9]:
			_add_box(sts["beacon_red"], Vector3(bx, Y_TWR_PENTHOUSE_TOP + 0.55, bz), Vector3(0.45, 0.45, 0.45))

func _build_plaza_and_planters(sts: Dictionary) -> void:
	# Non-blocking sidewalk setback apron along E Broad (+Z) & E Marshall (-Z)
	_add_box(sts["plaza_paver"], Vector3(0.0, Y_GROUND - 0.15, Z_SOUTH + 2.2), Vector3(HALF_W * 2.0 + 1.0, 0.30, 4.4))
	_add_box(sts["plaza_paver"], Vector3(0.0, Y_GROUND - 0.15, Z_NORTH - 2.0), Vector3(HALF_W * 2.0 + 1.0, 0.30, 4.0))
	# Ground planters outside colonnade on E Broad St
	for px in [-29.0, -17.0, 17.0, 29.0]:
		_add_box(sts["concrete_white"], Vector3(px, Y_GROUND + 0.36, Z_SOUTH + 2.4), Vector3(3.6, 0.72, 1.4))
		_add_box(sts["foliage"], Vector3(px, Y_GROUND + 0.85, Z_SOUTH + 2.4), Vector3(3.2, 0.38, 1.0))

func _add_streetscape_multimeshes(parent: Node3D, mats: Dictionary) -> void:
	# Bollards along E Broad St & E Marshall St setbacks
	var bollard_mesh := CylinderMesh.new()
	bollard_mesh.top_radius = 0.09
	bollard_mesh.bottom_radius = 0.09
	bollard_mesh.height = 0.90
	bollard_mesh.radial_segments = 8
	bollard_mesh.material = mats["charcoal_mech"]
	var bollard_xf: Array[Transform3D] = []
	for lx in [-24.0, -12.0, -6.0, 6.0, 12.0, 24.0]:
		bollard_xf.append(Transform3D(Basis(), Vector3(lx, Y_GROUND + 0.45, Z_SOUTH + 3.6)))
		bollard_xf.append(Transform3D(Basis(), Vector3(lx, Y_GROUND + 0.45, Z_NORTH - 3.3)))
	_make_multimesh(parent, "PlazaBollards", bollard_mesh, bollard_xf)

	# Black pedestrian streetlamps flanking both frontages
	var lamp_mesh := CylinderMesh.new()
	lamp_mesh.top_radius = 0.06
	lamp_mesh.bottom_radius = 0.09
	lamp_mesh.height = 4.6
	lamp_mesh.radial_segments = 8
	lamp_mesh.material = mats["charcoal_mech"]
	var lamp_xf: Array[Transform3D] = []
	for lx in [-31.0, -10.5, 10.5, 31.0]:
		lamp_xf.append(Transform3D(Basis(), Vector3(lx, Y_GROUND + 2.3, Z_SOUTH + 3.8)))
		lamp_xf.append(Transform3D(Basis(), Vector3(lx, Y_GROUND + 2.3, Z_NORTH - 3.5)))
	_make_multimesh(parent, "StreetLamps", lamp_mesh, lamp_xf)

	# Ornamental upright trees on the podium green terrace + compact street trees
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.12
	trunk_mesh.bottom_radius = 0.18
	trunk_mesh.height = 2.6
	trunk_mesh.radial_segments = 7
	trunk_mesh.material = mats["bark"]
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.4
	crown_mesh.height = 3.8
	crown_mesh.radial_segments = 8
	crown_mesh.rings = 5
	crown_mesh.material = mats["foliage"]

	var trunk_xf: Array[Transform3D] = []
	var crown_xf: Array[Transform3D] = []
	for tx in [-28.0, -16.0, -4.0, 8.0, 20.0, 30.0]:
		trunk_xf.append(Transform3D(Basis(), Vector3(tx, Y_PODIUM_TOP + 1.8, Z_SOUTH - 1.4)))
		crown_xf.append(Transform3D(Basis(), Vector3(tx, Y_PODIUM_TOP + 4.4, Z_SOUTH - 1.4)))
	for sx in [-29.0, -17.0, 17.0, 29.0]:
		trunk_xf.append(Transform3D(Basis(), Vector3(sx, Y_GROUND + 2.2, Z_SOUTH + 2.4)))
		crown_xf.append(Transform3D(Basis(), Vector3(sx, Y_GROUND + 4.7, Z_SOUTH + 2.4)))
	_make_multimesh(parent, "BlockTreeTrunks", trunk_mesh, trunk_xf)
	_make_multimesh(parent, "BlockTreeCrowns", crown_mesh, crown_xf)

func _add_signage(parent: Node3D) -> void:
	# Children's Pavilion address on E Broad St fascia
	_add_label(parent, "1000 E. Broad St.", Vector3(-24.0, Y_COLONNADE_TOP + 0.55, Z_SOUTH + 0.35), 0.0, 0.36, Color(0.18, 0.22, 0.26), 120)
	_add_label(parent, "Children's Pavilion", Vector3(2.0, Y_COLONNADE_TOP + 0.55, Z_SOUTH + 0.35), 0.0, 0.42, Color(0.12, 0.46, 0.68), 140)
	# Children's Tower signs facing E Marshall St (north) and N 10th St (west)
	_add_label(parent, "Children's Tower", Vector3(-10.5, Y_TWR_WEST_TOP - 3.6, -24.95), 180.0, 0.92, Color(0.96, 0.97, 0.99), 340)
	_add_label(parent, "Children's Tower", Vector3(-35.2, Y_TWR_WEST_TOP - 3.6, -11.5), -90.0, 0.85, Color(0.96, 0.97, 0.99), 300)

func _add_label(parent: Node3D, text: String, pos: Vector3, yaw_deg: float, pixel_size_scale: float, col: Color, font_size: int) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.position = pos
	lbl.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	lbl.font_size = font_size
	lbl.pixel_size = 0.012 * pixel_size_scale
	lbl.modulate = col
	lbl.outline_size = 5
	lbl.outline_modulate = Color(0.96, 0.97, 0.98, 0.72) if col.get_luminance() < 0.45 else Color(0.10, 0.14, 0.18, 0.85)
	lbl.shaded = false
	lbl.visibility_range_end = LOD0_END
	parent.add_child(lbl)

func _build_lod1_hull(sts: Dictionary) -> void:
	var cz := (Z_NORTH + Z_SOUTH) * 0.5
	var full_d := Z_SOUTH - Z_NORTH
	_add_box(sts["bronze_slats"], Vector3(0.0, (Y_SKIRT + Y_PODIUM_TOP) * 0.5, cz), Vector3(HALF_W * 2.0, Y_PODIUM_TOP - Y_SKIRT, full_d))
	_add_box(sts["curtain_glass"], Vector3(0.0, (Y_PODIUM_TOP + Y_PAV_TOP) * 0.5, 28.9), Vector3(HALF_W * 2.0 - 2.4, Y_PAV_TOP - Y_PODIUM_TOP, 55.8))
	_add_box(sts["curtain_glass"], Vector3(-10.5, (Y_PODIUM_TOP + Y_TWR_WEST_TOP) * 0.5, -11.5), Vector3(49.0, Y_TWR_WEST_TOP - Y_PODIUM_TOP, 26.5))
	_add_box(sts["charcoal_mech"], Vector3(-10.5, (Y_TWR_MECH_BAND_0 + Y_TWR_MECH_BAND_1) * 0.5, -11.5), Vector3(49.6, Y_TWR_MECH_BAND_1 - Y_TWR_MECH_BAND_0, 27.1))
	_add_box(sts["curtain_glass"], Vector3(24.5, (Y_PODIUM_TOP + Y_TWR_EAST_TOP) * 0.5, -9.5), Vector3(21.0, Y_TWR_EAST_TOP - Y_PODIUM_TOP, 24.0))
	_add_box(sts["charcoal_mech"], Vector3(-8.5, (Y_TWR_WEST_TOP + Y_TWR_PENTHOUSE_TOP) * 0.5, -11.5), Vector3(23.0, Y_TWR_PENTHOUSE_TOP - Y_TWR_WEST_TOP, 18.0))

func _add_collision(root: Node3D) -> void:
	# Single solid box collider matching only the block podium massing (no interior, no road overlap)
	var body := StaticBody3D.new()
	body.name = "ChildrensCampusCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(HALF_W * 2.0 - 0.8, 22.0, (Z_SOUTH - Z_NORTH) - 0.8)
	shape.shape = box
	shape.position = Vector3(0.0, Y_GROUND + 10.5, (Z_NORTH + Z_SOUTH) * 0.5)
	body.add_child(shape)
	root.add_child(body)

func _make_sts(keys: Array) -> Dictionary:
	var out := {}
	for k in keys:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		out[k] = st
	return out

func _commit_sts(parent: Node3D, sts: Dictionary, mats: Dictionary, vis_begin: float, vis_end: float, cast_shadows: bool) -> void:
	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		var arr := st.commit_to_arrays()
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null or (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = String(k)
		mi.mesh = mesh
		mi.material_override = mats[k]
		mi.visibility_range_begin = vis_begin
		mi.visibility_range_end = vis_end
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)

func _make_multimesh(parent: Node3D, name: String, mesh: Mesh, xforms: Array[Transform3D]) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.visibility_range_end = LOD0_END
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)

func _add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var p000 := center + Vector3(-hx, -hy, -hz)
	var p100 := center + Vector3(hx, -hy, -hz)
	var p110 := center + Vector3(hx, hy, -hz)
	var p010 := center + Vector3(-hx, hy, -hz)
	var p001 := center + Vector3(-hx, -hy, hz)
	var p101 := center + Vector3(hx, -hy, hz)
	var p111 := center + Vector3(hx, hy, hz)
	var p011 := center + Vector3(-hx, hy, hz)

	_add_quad(st, p001, p101, p111, p011, Vector3(0, 0, 1))
	_add_quad(st, p100, p000, p010, p110, Vector3(0, 0, -1))
	_add_quad(st, p101, p100, p110, p111, Vector3(1, 0, 0))
	_add_quad(st, p000, p001, p011, p010, Vector3(-1, 0, 0))
	_add_quad(st, p011, p111, p110, p010, Vector3(0, 1, 0))
	_add_quad(st, p000, p100, p101, p001, Vector3(0, -1, 0))

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	st.set_normal(n)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(c)

	st.set_normal(n)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(c)
	st.set_normal(n)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(d)
