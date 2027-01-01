extends RefCounted
## Reconstructed exterior for VCU Health Adult Outpatient Pavilion
## 1001 E Leigh St (N 10th & E Leigh), Richmond, VA — GIS survey_id 783435525.
##
## Grounding:
##   - Footprint: GIS polygon 783435525 (74.59 m x 92.37 m, ~37.6 deg CW from N)
##   - Ground elevations: raycasted live scene (44.92 m E Leigh/11th to 48.83 m Clay)
##   - Height: 278 ft (85.0 m) above avg grade (47.6 m -> 132.6 m world Y penthouse top)
##   - Facade: Ventana clear curtain wall, Cascade Architectural Fabricoil Satin Gold
##     coiled wire mesh parking screen, dark charcoal mechanical bands, stepped tower massing.
##   - Strictly exterior only; no invented interior layouts.

const Finish = preload("res://tools/downtown_materials.gd")

const TARGET_CENTER := Vector3(-729.81, 0.0, -1240.86)
const U_EAST := Vector3(0.7923, 0.0, 0.6100)
const V_SOUTH := Vector3(-0.6100, 0.0, 0.7923)

const HALF_W := 37.30
const HALF_D := 46.19

const Y_SKIRT := 41.0      # Foundation skirt below lowest Leigh/11th edge (44.92 m)
const Y_PLAZA := 45.75     # Main E Leigh St entrance grade (raycasted 45.72 m)
const Y_AVG := 47.60       # GIS average ground elevation

# Absolute world elevations matching verified 278 ft (85.0 m) height above avg grade
const Y_PODIUM_TOP := 75.20      # Garage & lower clinical podium (~27.6 m above avg)
const Y_MECH_BAND_TOP := 79.40   # Dark charcoal transition/mechanical band at NW corner
const Y_TOWER_EAST_TOP := 123.60 # Recessed east tower wing (~76.0 m above avg)
const Y_TOWER_WEST_TOP := 128.10 # Primary west tower wing (~80.5 m above avg)
const Y_PARAPET_TOP := 128.90    # Parapet lip on primary west wing
const Y_PENTHOUSE_TOP := 132.60  # Rooftop mechanical penthouse (~85.0 m / 278 ft above avg)

const LOD0_END := 360.0
const LOD1_END := 2600.0

func build(_building: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "VCUAdultOutpatientPavilion"
	root.transform = Transform3D(Basis(U_EAST, Vector3.UP, V_SOUTH), TARGET_CENTER)

	var mats := _create_materials()
	var sts0 := _make_sts(mats.keys())
	var sts1 := _make_sts(mats.keys())

	# ------------------------------------------------------------------
	# LOD0: Detailed modular exterior (batched per material)
	# ------------------------------------------------------------------
	_build_podium_and_garage(sts0)
	_build_main_entrance(sts0)
	_build_nw_corner_lobby(sts0)
	_build_upper_tower(sts0)
	_build_rooftop_penthouse(sts0)
	_build_plaza_and_planters(sts0)

	var lod0 := Node3D.new()
	lod0.name = "LOD0"
	root.add_child(lod0)
	_commit_sts(lod0, sts0, mats, 0.0, LOD0_END, true)

	# Repeated streetscape props via MultiMeshInstance3D (minimal draw calls)
	_add_streetscape_multimeshes(lod0, mats)

	# Signage (Label3D, visible only on LOD0)
	_add_signage(lod0)

	# ------------------------------------------------------------------
	# LOD1: Simplified distant massing hull (matches exact stepped silhouette)
	# ------------------------------------------------------------------
	_build_lod1_hull(sts1)
	var lod1 := Node3D.new()
	lod1.name = "LOD1"
	root.add_child(lod1)
	_commit_sts(lod1, sts1, mats, LOD0_END, LOD1_END, false)

	# ------------------------------------------------------------------
	# Simple solid box collision matching building massing only
	# (Zero road/terrain/adjacent-building collision modifications)
	# ------------------------------------------------------------------
	_add_collision(root)

	return root

func _create_materials() -> Dictionary:
	var mats := {}
	mats["curtain_glass"] = Finish.glass("6a8796", 0.52, true)
	mats["lobby_glass"] = Finish.glass("2b404e", 0.58, true)
	mats["charcoal_metal"] = Finish.stone("2e3338", Vector2(2.2, 1.1), 0.012, 0.06, 0.35, false, true)
	mats["granite_plinth"] = Finish.stone("484c52", Vector2(1.4, 0.7), 0.008, 0.07, 0.45, true, false)
	mats["plaza_paver"] = Finish.stone("b6b0a6", Vector2(0.85, 0.85), 0.012, 0.06, 0.48, true, false)
	mats["penthouse_louver"] = Finish.stone("393f46", Vector2(1.8, 0.45), 0.020, 0.05, 0.40, false, true)

	var silver := StandardMaterial3D.new()
	silver.albedo_color = Color(0.79, 0.81, 0.84)
	silver.metallic = 0.65
	silver.roughness = 0.32
	mats["silver_fin"] = silver

	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.77, 0.64, 0.37)
	gold.metallic = 0.74
	gold.roughness = 0.34
	gold.albedo_texture = _make_fabricoil_texture()
	gold.uv1_scale = Vector3(1.0, 1.0, 1.0)
	mats["gold_mesh"] = gold

	var garage_dark := StandardMaterial3D.new()
	garage_dark.albedo_color = Color(0.11, 0.13, 0.15)
	garage_dark.roughness = 0.88
	garage_dark.metallic = 0.15
	mats["garage_dark"] = garage_dark

	var canopy_soffit := StandardMaterial3D.new()
	canopy_soffit.albedo_color = Color(0.68, 0.70, 0.73)
	canopy_soffit.metallic = 0.55
	canopy_soffit.roughness = 0.38
	mats["canopy_soffit"] = canopy_soffit

	var foliage := StandardMaterial3D.new()
	foliage.albedo_color = Color(0.24, 0.38, 0.21)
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

func _make_fabricoil_texture() -> ImageTexture:
	# Subtle woven stainless wire mesh texture for Cascade Architectural Fabricoil Satin Gold
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var wave := sin(float(x) * 0.785398 + float(y % 8) * 0.4) * 0.5 + 0.5
			var band := 0.88 if (y % 8) < 2 else 1.0
			var v := lerpf(0.68, 1.04, wave) * band
			img.set_pixel(x, y, Color(clampf(0.82 * v, 0.0, 1.0), clampf(0.68 * v, 0.0, 1.0), clampf(0.39 * v, 0.0, 1.0), 1.0))
	return ImageTexture.create_from_image(img)

func _build_podium_and_garage(sts: Dictionary) -> void:
	# Solid foundation skirt & base podium covering full GIS footprint
	_add_box(sts["granite_plinth"], Vector3(0.0, (Y_SKIRT + 51.6) * 0.5, 0.0), Vector3(HALF_W * 2.0, 51.6 - Y_SKIRT, HALF_D * 2.0))

	# East/11th St parking garage podium core (dark ventilated recess behind gold mesh)
	# Occupies east side (x: +2.0 to +36.8, z: -45.5 to +45.6)
	var gar_y0 := 51.6
	var gar_y1 := Y_PODIUM_TOP
	_add_box(sts["garage_dark"], Vector3(19.4, (gar_y0 + gar_y1) * 0.5, 0.05), Vector3(34.8, gar_y1 - gar_y0, 91.1))

	# Satin Gold Fabricoil coiled wire mesh panels on N (E Leigh), E (N 11th) and S (E Clay) faces
	var mesh_thick := 0.35
	# North (E Leigh front) face: x +2.5 to +36.9, slightly recessed from main entrance bay
	_add_box(sts["gold_mesh"], Vector3(19.7, (gar_y0 + gar_y1 - 0.6) * 0.5, -45.75), Vector3(34.4, gar_y1 - gar_y0 - 0.6, mesh_thick))
	# East (N 11th St) face
	_add_box(sts["gold_mesh"], Vector3(37.0, (gar_y0 + gar_y1 - 0.6) * 0.5, 0.05), Vector3(mesh_thick, gar_y1 - gar_y0 - 0.6, 91.4))
	# South (E Clay) face (east portion)
	_add_box(sts["gold_mesh"], Vector3(19.7, (gar_y0 + gar_y1 - 0.6) * 0.5, 45.85), Vector3(34.4, gar_y1 - gar_y0 - 0.6, mesh_thick))

	# Modular horizontal aluminum deck bands & parapet cap across the satin-gold garage screen
	var band_y := gar_y0 + 3.4
	while band_y < gar_y1 - 1.2:
		_add_box(sts["silver_fin"], Vector3(19.7, band_y, -45.98), Vector3(34.7, 0.34, 0.32))
		_add_box(sts["silver_fin"], Vector3(37.22, band_y, 0.05), Vector3(0.32, 0.34, 91.7))
		_add_box(sts["silver_fin"], Vector3(19.7, band_y, 46.08), Vector3(34.7, 0.34, 0.32))
		band_y += 3.6
	# Vertical seam fins across north & east gold mesh bays
	for lx in [2.6, 11.1, 19.6, 28.2, 36.8]:
		_add_box(sts["silver_fin"], Vector3(lx, (gar_y0 + gar_y1) * 0.5, -45.95), Vector3(0.28, gar_y1 - gar_y0, 0.36))
	for lz in [-45.5, -27.3, -9.1, 9.1, 27.3, 45.5]:
		_add_box(sts["silver_fin"], Vector3(37.20, (gar_y0 + gar_y1) * 0.5, lz), Vector3(0.36, gar_y1 - gar_y0, 0.28))

	# Top cap on garage podium
	_add_box(sts["charcoal_metal"], Vector3(19.5, gar_y1 + 0.45, 0.05), Vector3(35.6, 0.9, 92.2))

	# West/South clinical podium wing (behind NW lobby along N 10th & E Clay)
	_add_box(sts["curtain_glass"], Vector3(-16.5, (51.6 + Y_PODIUM_TOP) * 0.5, 10.0), Vector3(41.2, Y_PODIUM_TOP - 51.6, 71.2))
	_add_box(sts["charcoal_metal"], Vector3(-16.5, Y_PODIUM_TOP + 0.45, 10.0), Vector3(41.6, 0.9, 71.6))

	# Ground-floor dark-framed storefront glazing bays along E Leigh & N 10th
	_add_box(sts["lobby_glass"], Vector3(-17.0, 48.6, -45.85), Vector3(39.0, 5.8, 0.45))
	_add_box(sts["lobby_glass"], Vector3(-37.05, 48.6, -12.0), Vector3(0.45, 5.8, 66.0))
	# Ground-floor structural piers
	for px in [-36.6, -26.5, -16.5, -6.5, 2.6, 12.0, 24.0, 36.6]:
		_add_box(sts["granite_plinth"], Vector3(px, 48.6, -46.02), Vector3(1.15, 6.2, 0.72))

func _build_main_entrance(sts: Dictionary) -> void:
	# Cantilevered main entry canopy facing E Leigh St (centered around x = +3.5)
	_add_box(sts["charcoal_metal"], Vector3(3.5, 52.35, -49.2), Vector3(18.5, 0.85, 7.6))
	_add_box(sts["canopy_soffit"], Vector3(3.5, 51.85, -49.1), Vector3(17.9, 0.22, 7.2))
	# Glass vestibule transom & revolving entry bay beneath canopy
	_add_box(sts["lobby_glass"], Vector3(3.5, 48.8, -46.15), Vector3(14.0, 6.0, 0.9))
	_add_box(sts["silver_fin"], Vector3(3.5, 51.9, -53.05), Vector3(18.7, 0.35, 0.24))
	# Dark granite signature pier on east side of canopy (carries "VCU Health" sign)
	_add_box(sts["charcoal_metal"], Vector3(11.4, 49.0, -47.6), Vector3(2.8, 6.8, 2.2))
	# Two slender steel canopy columns flanking the drop-off apron
	_add_box(sts["charcoal_metal"], Vector3(-4.6, 48.8, -51.6), Vector3(0.42, 6.2, 0.42))
	_add_box(sts["charcoal_metal"], Vector3(11.6, 48.8, -51.6), Vector3(0.42, 6.2, 0.42))
	# Monument sign near sidewalk edge (black/dark base + gold accent strip)
	_add_box(sts["charcoal_metal"], Vector3(-11.0, 46.85, -51.8), Vector3(3.2, 2.1, 0.55))
	_add_box(sts["gold_mesh"], Vector3(-11.0, 47.65, -52.10), Vector3(2.8, 0.16, 0.08))

func _build_nw_corner_lobby(sts: Dictionary) -> void:
	# Multi-story clear glazed corner lobby on the N 10th & E Leigh (NW / right) side
	var y0 := 51.6
	var y1 := Y_PODIUM_TOP
	_add_box(sts["lobby_glass"], Vector3(-17.8, (y0 + y1) * 0.5, -31.8), Vector3(38.8, y1 - y0, 28.4))

	# Horizontal spandrel mullions on the corner lobby
	var ly := y0 + 4.4
	while ly < y1 - 1.0:
		_add_box(sts["silver_fin"], Vector3(-17.8, ly, -46.12), Vector3(39.1, 0.30, 0.28))
		_add_box(sts["silver_fin"], Vector3(-37.32, ly, -31.8), Vector3(0.28, 0.30, 28.7))
		ly += 4.4

	# Prominent dark charcoal upper podium mechanical band wrapping the NW corner (carries "VCU" emblem)
	_add_box(sts["charcoal_metal"], Vector3(-17.6, (y1 + Y_MECH_BAND_TOP) * 0.5, -31.6), Vector3(39.6, Y_MECH_BAND_TOP - y1, 29.2))
	# Crisp silver trim lip above and below the charcoal band
	_add_box(sts["silver_fin"], Vector3(-17.6, y1 + 0.15, -31.6), Vector3(39.9, 0.28, 29.5))
	_add_box(sts["silver_fin"], Vector3(-17.6, Y_MECH_BAND_TOP - 0.15, -31.6), Vector3(39.9, 0.28, 29.5))

func _build_upper_tower(sts: Dictionary) -> void:
	# Two offset/stepped vertical glass planes along E Leigh St (matches aerial & elevation photos)
	# Primary taller WEST wing (10th St side)
	var w_cx := -14.8
	var w_cz := -16.2
	var w_sx := 34.4
	var w_sz := 44.0
	var w_y0 := Y_MECH_BAND_TOP
	var w_y1 := Y_TOWER_WEST_TOP
	_add_box(sts["curtain_glass"], Vector3(w_cx, (w_y0 + w_y1) * 0.5, w_cz), Vector3(w_sx, w_y1 - w_y0, w_sz))
	# West wing parapet cap & upper branding frieze
	_add_box(sts["charcoal_metal"], Vector3(w_cx, w_y1 + 0.4, w_cz), Vector3(w_sx + 0.5, 0.8, w_sz + 0.5))
	_add_box(sts["silver_fin"], Vector3(w_cx, Y_PARAPET_TOP, w_cz), Vector3(w_sx + 0.7, 0.25, w_sz + 0.7))

	# Recessed slightly lower EAST tower wing (steps back from E Leigh St by ~4.5 m)
	var e_cx := 8.8
	var e_cz := -10.4
	var e_sx := 24.8
	var e_sz := 42.0
	var e_y0 := Y_PODIUM_TOP + 0.9
	var e_y1 := Y_TOWER_EAST_TOP
	_add_box(sts["curtain_glass"], Vector3(e_cx, (e_y0 + e_y1) * 0.5, e_cz), Vector3(e_sx, e_y1 - e_y0, e_sz))
	_add_box(sts["charcoal_metal"], Vector3(e_cx, e_y1 + 0.4, e_cz), Vector3(e_sx + 0.5, 0.8, e_sz + 0.5))

	# Stepped horizontal silver slab/sunshade bands across BOTH tower wings (batched)
	var fy := w_y0 + 3.9
	while fy < w_y1 - 1.5:
		_add_box(sts["silver_fin"], Vector3(w_cx, fy, w_cz), Vector3(w_sx + 0.48, 0.24, w_sz + 0.48))
		fy += 3.9
	var efy := e_y0 + 3.9
	while efy < e_y1 - 1.5:
		_add_box(sts["silver_fin"], Vector3(e_cx, efy, e_cz), Vector3(e_sx + 0.46, 0.24, e_sz + 0.46))
		efy += 3.9

	# Vertical mullion accent ribs on primary north (E Leigh) and west (N 10th) faces
	for mx in [-29.0, -22.0, -14.8, -7.6, -0.6]:
		_add_box(sts["silver_fin"], Vector3(mx, (w_y0 + w_y1) * 0.5, w_cz - w_sz * 0.5 - 0.16), Vector3(0.22, w_y1 - w_y0, 0.30))
	for mz in [-34.0, -25.0, -16.2, -7.4, 1.6]:
		_add_box(sts["silver_fin"], Vector3(w_cx - w_sx * 0.5 - 0.16, (w_y0 + w_y1) * 0.5, mz), Vector3(0.30, w_y1 - w_y0, 0.22))
	for emx in [0.0, 6.2, 12.4, 18.6]:
		_add_box(sts["silver_fin"], Vector3(emx, (e_y0 + e_y1) * 0.5, e_cz - e_sz * 0.5 - 0.15), Vector3(0.22, e_y1 - e_y0, 0.28))

	# South stepped clinical core transition (connects smoothly to Clay St podium)
	_add_box(sts["curtain_glass"], Vector3(-6.0, (Y_PODIUM_TOP + 98.0) * 0.5, 19.0), Vector3(38.0, 98.0 - Y_PODIUM_TOP, 24.0))
	_add_box(sts["charcoal_metal"], Vector3(-6.0, 98.4, 19.0), Vector3(38.4, 0.8, 24.4))

func _build_rooftop_penthouse(sts: Dictionary) -> void:
	# Dark louvered mechanical penthouse screen reaching 132.6 m world Y (~85.0 m / 278 ft above avg grade)
	var py0 := Y_TOWER_WEST_TOP + 0.8
	var py1 := Y_PENTHOUSE_TOP
	_add_box(sts["penthouse_louver"], Vector3(-12.5, (py0 + py1) * 0.5, -14.0), Vector3(24.0, py1 - py0, 26.0))
	_add_box(sts["silver_fin"], Vector3(-12.5, py1 + 0.12, -14.0), Vector3(24.4, 0.24, 26.4))

	# FAA red aviation obstruction beacons at penthouse corners
	for bx in [-24.2, -0.8]:
		for bz in [-26.7, -1.3]:
			_add_box(sts["beacon_red"], Vector3(bx, py1 + 0.55, bz), Vector3(0.45, 0.45, 0.45))

func _build_plaza_and_planters(sts: Dictionary) -> void:
	# Non-blocking E Leigh St entrance plaza apron within building setback
	_add_box(sts["plaza_paver"], Vector3(-4.0, Y_PLAZA - 0.15, -49.8), Vector3(68.0, 0.30, 8.2))
	# Low granite planters flanking the main entrance canopy
	for px in [-20.5, -13.0, 17.5, 27.5]:
		_add_box(sts["granite_plinth"], Vector3(px, Y_PLAZA + 0.38, -50.8), Vector3(4.6, 0.76, 1.8))
		_add_box(sts["foliage"], Vector3(px, Y_PLAZA + 0.90, -50.8), Vector3(4.2, 0.42, 1.4))

func _add_streetscape_multimeshes(parent: Node3D, mats: Dictionary) -> void:
	# 12 protective bollards flanking the main entrance drop-off
	var bollard_mesh := CylinderMesh.new()
	bollard_mesh.top_radius = 0.10
	bollard_mesh.bottom_radius = 0.10
	bollard_mesh.height = 0.92
	bollard_mesh.radial_segments = 8
	bollard_mesh.material = mats["charcoal_metal"]

	var bollard_xforms: Array[Transform3D] = []
	for i in 12:
		var lx := -16.0 + float(i) * 3.5
		if absf(lx - 3.5) < 4.5:
			continue # keep canopy walk clear
		bollard_xforms.append(Transform3D(Basis(), Vector3(lx, Y_PLAZA + 0.46, -52.8)))
	_make_multimesh(parent, "EntranceBollards", bollard_mesh, bollard_xforms)

	# 7 black pedestrian streetlamps along E Leigh St setback
	var lamp_mesh := CylinderMesh.new()
	lamp_mesh.top_radius = 0.06
	lamp_mesh.bottom_radius = 0.09
	lamp_mesh.height = 4.6
	lamp_mesh.radial_segments = 8
	lamp_mesh.material = mats["charcoal_metal"]
	var lamp_xforms: Array[Transform3D] = []
	for lx in [-34.0, -23.0, -10.0, 15.0, 26.0, 35.0]:
		lamp_xforms.append(Transform3D(Basis(), Vector3(lx, Y_PLAZA + 2.3, -53.3)))
	_make_multimesh(parent, "StreetLamps", lamp_mesh, lamp_xforms)

	# 5 compact plaza street trees outside roadway (trunks + low-poly crowns)
	var tree_xs := [-31.0, -22.5, 19.5, 29.0, 35.5]
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.14
	trunk_mesh.bottom_radius = 0.22
	trunk_mesh.height = 3.2
	trunk_mesh.radial_segments = 7
	trunk_mesh.material = mats["bark"]
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 2.0
	crown_mesh.height = 3.6
	crown_mesh.radial_segments = 8
	crown_mesh.rings = 5
	crown_mesh.material = mats["foliage"]

	var trunk_xf: Array[Transform3D] = []
	var crown_xf: Array[Transform3D] = []
	for tx in tree_xs:
		trunk_xf.append(Transform3D(Basis(), Vector3(tx, Y_PLAZA + 1.6, -51.4)))
		crown_xf.append(Transform3D(Basis(), Vector3(tx, Y_PLAZA + 4.4, -51.4)))
	_make_multimesh(parent, "PlazaTreeTrunks", trunk_mesh, trunk_xf)
	_make_multimesh(parent, "PlazaTreeCrowns", crown_mesh, crown_xf)

func _add_signage(parent: Node3D) -> void:
	# Primary tower parapet "VCU Health" sign facing E Leigh St (north)
	_add_label(parent, "VCU Health", Vector3(-14.8, Y_TOWER_WEST_TOP - 3.0, -38.45), 180.0, 1.0, Color(0.96, 0.96, 0.98), 420)
	# Secondary west facade "VCU Health" sign facing N 10th St
	_add_label(parent, "VCU Health", Vector3(-32.25, Y_TOWER_WEST_TOP - 3.0, -16.2), 90.0, 0.9, Color(0.96, 0.96, 0.98), 380)
	# NW corner mechanical band "VCU" gold emblem facing E Leigh St
	_add_label(parent, "VCU", Vector3(-28.0, Y_PODIUM_TOP + 2.1, -46.35), 180.0, 0.85, Color(0.93, 0.78, 0.34), 320)
	# Canopy fascia address "1001 E. Leigh St."
	_add_label(parent, "1001 E. Leigh St.", Vector3(3.5, 52.38, -53.08), 180.0, 0.42, Color(0.96, 0.96, 0.98), 140)
	# Dark pier emblem "VCU Health"
	_add_label(parent, "VCU Health", Vector3(11.4, 50.2, -48.75), 180.0, 0.30, Color(0.95, 0.95, 0.97), 110)

func _add_label(parent: Node3D, text: String, pos: Vector3, yaw_deg: float, pixel_size_scale: float, col: Color, font_size: int) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.position = pos
	lbl.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	lbl.font_size = font_size
	lbl.pixel_size = 0.012 * pixel_size_scale
	lbl.modulate = col
	lbl.outline_size = 6
	lbl.outline_modulate = Color(0.08, 0.09, 0.11, 0.85)
	lbl.shaded = false
	lbl.visibility_range_end = LOD0_END
	parent.add_child(lbl)

func _build_lod1_hull(sts: Dictionary) -> void:
	# Clean low-poly stepped massing preserving exact silhouette at 360–2600 m
	_add_box(sts["granite_plinth"], Vector3(0.0, (Y_SKIRT + 51.6) * 0.5, 0.0), Vector3(HALF_W * 2.0, 51.6 - Y_SKIRT, HALF_D * 2.0))
	_add_box(sts["gold_mesh"], Vector3(19.5, (51.6 + Y_PODIUM_TOP) * 0.5, 0.05), Vector3(35.0, Y_PODIUM_TOP - 51.6, 91.6))
	_add_box(sts["lobby_glass"], Vector3(-17.8, (51.6 + Y_PODIUM_TOP) * 0.5, -31.8), Vector3(38.8, Y_PODIUM_TOP - 51.6, 28.4))
	_add_box(sts["charcoal_metal"], Vector3(-17.6, (Y_PODIUM_TOP + Y_MECH_BAND_TOP) * 0.5, -31.6), Vector3(39.6, Y_MECH_BAND_TOP - Y_PODIUM_TOP, 29.2))
	_add_box(sts["curtain_glass"], Vector3(-14.8, (Y_MECH_BAND_TOP + Y_TOWER_WEST_TOP) * 0.5, -16.2), Vector3(34.4, Y_TOWER_WEST_TOP - Y_MECH_BAND_TOP, 44.0))
	_add_box(sts["curtain_glass"], Vector3(8.8, (Y_PODIUM_TOP + 0.9 + Y_TOWER_EAST_TOP) * 0.5, -10.4), Vector3(24.8, Y_TOWER_EAST_TOP - (Y_PODIUM_TOP + 0.9), 42.0))
	_add_box(sts["curtain_glass"], Vector3(-6.0, (Y_PODIUM_TOP + 98.0) * 0.5, 19.0), Vector3(38.0, 98.0 - Y_PODIUM_TOP, 24.0))
	_add_box(sts["penthouse_louver"], Vector3(-12.5, (Y_TOWER_WEST_TOP + 0.8 + Y_PENTHOUSE_TOP) * 0.5, -14.0), Vector3(24.0, Y_PENTHOUSE_TOP - (Y_TOWER_WEST_TOP + 0.8), 26.0))

func _add_collision(root: Node3D) -> void:
	# Simple solid box collider matching only the podium massing (no interior, no road overlap)
	var body := StaticBody3D.new()
	body.name = "AOPCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(HALF_W * 2.0 - 0.8, 30.0, HALF_D * 2.0 - 0.8)
	shape.shape = box
	shape.position = Vector3(0.0, Y_AVG + 12.0, 0.0)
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

	# Outward CCW faces
	_add_quad(st, p001, p101, p111, p011, Vector3(0, 0, 1))   # +Z (south / Clay)
	_add_quad(st, p100, p000, p010, p110, Vector3(0, 0, -1))  # -Z (north / Leigh)
	_add_quad(st, p101, p100, p110, p111, Vector3(1, 0, 0))   # +X (east / 11th)
	_add_quad(st, p000, p001, p011, p010, Vector3(-1, 0, 0))  # -X (west / 10th)
	_add_quad(st, p011, p111, p110, p010, Vector3(0, 1, 0))   # +Y (top)
	_add_quad(st, p000, p100, p101, p001, Vector3(0, -1, 0))  # -Y (bottom)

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
