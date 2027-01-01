extends RefCounted
## Reconstructed publicly visible exterior cluster for VCU Health's core hospital block:
##   - Main Hospital:          GIS survey_id 224601746 (1250 E Marshall St)
##   - Gateway Building:       GIS survey_id 224601747 (1200 E Marshall St)
##   - Critical Care Hospital: GIS survey_id 224510152 (1213 E Clay St)
##
## Grounding:
##   - Shared orthogonal campus basis anchored to (-700, 0, -1000)
##       +X (U_EAST)  = (0.7926, 0.0,  0.6097)  -> toward N 13th St / I-95
##       +Z (V_SOUTH) = (-0.6097, 0.0, 0.7926)  -> toward E Marshall St / E Broad St
##   - Gateway Building: raycasted E Marshall grade 45.46..47.13 m; roof parapet 94.48 m.
##   - Main Hospital: GIS h=59.1 m above avg grade 42.86 m -> roof 101.96 m, helipad 102.35 m.
##   - Critical Care Hospital: 15 levels above East Clay St grade (47.18 m), fixing the
##     GIS baseline bug where y_avg=35.22 m (pulled down by I-95 slope) produced 84.22 m.
##     Crown parapet = 107.80 m world Y, rooftop mechanical penthouse = 114.60 m,
##     foundation skirt extends down to 22.0 m on the steep I-95 eastern hillside.
##   - Strictly exterior only; no invented interior layouts.
##   - Follows AOP (0974610) & Children's (f4e7297) SurfaceTool batching, MultiMesh props,
##     and LOD0 (0-360 m) / LOD1 (360-2600 m) pattern.

const Finish = preload("res://tools/downtown_materials.gd")

const ORIGIN := Vector3(-700.0, 0.0, -1000.0)
const U_EAST := Vector3(0.7926, 0.0, 0.6097)
const V_SOUTH := Vector3(-0.6097, 0.0, 0.7926)

const LOD0_END := 360.0
const LOD1_END := 2600.0

# Shared world Y datums (matching live collision_layer 17 raycasts)
const Y_GW_SKIRT := 41.5
const Y_GW_GRADE := 46.70
const Y_GW_ROOF := 94.48
const Y_GW_PENT := 98.40

const Y_MH_SKIRT := 29.0
const Y_MH_GRADE := 42.86
const Y_MH_PODIUM := 52.80
const Y_MH_ROOF := 101.96
const Y_MH_PARAPET := 103.16
const Y_MH_HELIPAD := 102.45

const Y_CC_SKIRT := 22.0
const Y_CC_GRADE := 47.18      # East Clay St upper street grade
const Y_CC_BASE_TOP := 53.60   # Lobby / Emergency base top
const Y_CC_PODIUM_TOP := 64.60 # Red-brown brick podium (levels 4-6) top
const Y_CC_SHAFT_TOP := 96.80  # Buff/amber brick tower shaft (levels 7-12) top
const Y_CC_CROWN_TOP := 107.80 # 3-story blue-teal glass crown (levels 13-15) top
const Y_CC_PARAPET := 108.75
const Y_CC_PENT_TOP := 114.60

func build() -> Node3D:
	var root := Node3D.new()
	root.name = "VCUMainHospitalCampus"
	root.transform = Transform3D(Basis(U_EAST, Vector3.UP, V_SOUTH), ORIGIN)

	var mats := _create_materials()
	var sts0 := _make_sts(mats.keys())
	var sts1 := _make_sts(mats.keys())

	# ------------------------------------------------------------------
	# LOD0: Detailed modular exterior batched per material
	# ------------------------------------------------------------------
	_build_gateway(sts0)
	_build_main_hospital(sts0)
	_build_critical_care(sts0)
	_build_connectors(sts0)

	var lod0 := Node3D.new()
	lod0.name = "LOD0"
	root.add_child(lod0)
	_commit_sts(lod0, sts0, mats, 0.0, LOD0_END, true)

	_add_multimesh_props(lod0, mats)
	_add_signage(lod0)

	# ------------------------------------------------------------------
	# LOD1: Simplified distant massing hull (exact cluster silhouette)
	# ------------------------------------------------------------------
	_build_lod1_hull(sts1)
	var lod1 := Node3D.new()
	lod1.name = "LOD1"
	root.add_child(lod1)
	_commit_sts(lod1, sts1, mats, LOD0_END, LOD1_END, false)

	# ------------------------------------------------------------------
	# Simple solid box collision matching the 3 building podiums only
	# (Leaves roads, sidewalks, terrain, HospitalForecourts & neighbors intact)
	# ------------------------------------------------------------------
	_add_collision(root)
	return root

# ======================================================================
# 1. GATEWAY BUILDING (survey_id 224601747 — 1200 E Marshall St)
# ======================================================================
func _build_gateway(sts: Dictionary) -> void:
	# Main massing on exact GIS footprint (-82.0..-19.7, 1.4..47.6)
	_box(sts["precast_cream"], -50.85, (Y_GW_SKIRT + Y_GW_ROOF) * 0.5, 24.5, 62.3, Y_GW_ROOF - Y_GW_SKIRT, 46.2)
	# Slight SW corner setback along E Marshall (-82.0..-72.1, 43.0..47.6 recessed in base)
	_box(sts["precast_cream"], -77.1, (Y_GW_SKIRT + Y_GW_ROOF - 2.0) * 0.5, 22.0, 9.8, Y_GW_ROOF - 2.0 - Y_GW_SKIRT, 42.0)
	# Roof deck & parapet coping
	_box(sts["roof_dark"], -50.85, Y_GW_ROOF + 0.12, 24.5, 61.5, 0.24, 45.4)
	_parapet_rect(sts["white_trim"], -50.85, 24.5, 62.5, 46.4, Y_GW_ROOF, 1.15, 0.45)
	# Rooftop mechanical screen penthouse
	_box(sts["penthouse_light"], -56.0, (Y_GW_ROOF + Y_GW_PENT) * 0.5, 19.0, 26.0, Y_GW_PENT - Y_GW_ROOF, 18.0)
	_box(sts["charcoal_core"], -56.0, Y_GW_PENT - 0.8, 19.0, 26.2, 0.7, 18.2)
	_box(sts["aluminum"], -56.0, Y_GW_PENT + 0.15, 19.0, 26.5, 0.3, 18.5)

	# Horizontal precast panel reveals around all exposed faces
	var y_rev := Y_GW_GRADE + 3.2
	while y_rev < Y_GW_ROOF - 0.8:
		_box(sts["white_trim"], -50.85, y_rev, 47.62, 62.4, 0.14, 0.10)
		_box(sts["white_trim"], -50.85, y_rev, 1.38, 62.4, 0.14, 0.10)
		_box(sts["white_trim"], -82.02, y_rev, 24.5, 0.10, 0.14, 46.3)
		y_rev += 4.25

	# E Marshall St front elevation (+Z = 47.6) — seafoam/teal curtain wall bays
	_curtain_wall_z(sts, -69.5, -65.2, 47.64, Y_GW_GRADE, Y_GW_ROOF - 1.2, 3, 11, true)
	_curtain_wall_z(sts, -61.8, -57.5, 47.64, Y_GW_GRADE, Y_GW_ROOF - 1.2, 3, 11, true)
	_curtain_wall_z(sts, -34.2, -29.8, 47.64, Y_GW_GRADE, Y_GW_ROOF - 1.2, 3, 11, true)
	_curtain_wall_z(sts, -26.8, -22.5, 47.64, Y_GW_GRADE, Y_GW_ROOF - 1.2, 3, 11, true)

	# Central double-height glazed lobby & upper curtain wall tower bay
	_curtain_wall_z(sts, -56.6, -35.6, 47.72, Y_GW_GRADE, Y_GW_GRADE + 18.0, 12, 4, true)
	_curtain_wall_z(sts, -61.0, -31.2, 48.18, Y_GW_GRADE + 18.4, Y_GW_ROOF - 5.2, 16, 7, true)
	_curtain_wall_z(sts, -61.0, -31.2, 47.75, Y_GW_ROOF - 4.8, Y_GW_ROOF - 0.8, 16, 1, true)
	# Vertical precast fins framing central tower bay
	for fx in [-61.2, -53.2, -39.0, -31.0]:
		_box(sts["precast_cream"], fx, (Y_GW_GRADE + 18.4 + Y_GW_ROOF - 1.0) * 0.5, 48.05, 0.55, (Y_GW_ROOF - 1.0) - (Y_GW_GRADE + 18.4), 0.95)
	# Horizontal aluminum bullnose cornices
	for cy in [Y_GW_GRADE + 18.2, Y_GW_ROOF - 5.0, Y_GW_ROOF - 0.5]:
		_box(sts["aluminum"], -46.1, cy, 48.20, 31.4, 0.42, 1.30)

	# Projecting glass lift bay beside east pier
	_curtain_wall_z(sts, -31.0, -26.6, 48.45, Y_GW_GRADE + 12.0, Y_GW_ROOF - 7.5, 3, 7, true)
	_box(sts["gateway_glass"], -31.05, (Y_GW_GRADE + 12.0 + Y_GW_ROOF - 7.5) * 0.5, 48.02, 0.14, 28.0, 0.95)
	_box(sts["gateway_glass"], -26.55, (Y_GW_GRADE + 12.0 + Y_GW_ROOF - 7.5) * 0.5, 48.02, 0.14, 28.0, 0.95)
	_box(sts["aluminum"], -28.8, Y_GW_GRADE + 11.9, 48.08, 4.75, 0.34, 1.15)

	# Main entrance fascia band & twin sliding door banks
	_box(sts["precast_cream"], -46.1, Y_GW_GRADE + 6.7, 47.90, 22.8, 1.25, 0.72)
	for dx in [-50.8, -41.4]:
		_box(sts["charcoal_core"], float(dx), Y_GW_GRADE + 1.65, 47.90, 4.8, 3.3, 0.30)
		for i in 4:
			var gx: float = float(dx) + (i - 1.5) * 1.12
			_box(sts["window_dark"], gx, Y_GW_GRADE + 1.58, 48.08, 1.02, 2.96, 0.08)
			_box(sts["aluminum"], gx, Y_GW_GRADE + 1.20, 48.14, 1.08, 0.09, 0.06)

	# Signature cantilevered green-tinted glass entrance canopy on angled steel tension rods
	var can_y := Y_GW_GRADE + 5.65
	_box(sts["gateway_glass_pale"], -46.1, can_y, 50.85, 29.6, 0.16, 5.8)
	_box(sts["gateway_teal_band"], -46.1, can_y - 0.32, 53.72, 29.8, 0.52, 0.18)
	_box(sts["white_trim"], -46.1, can_y + 0.08, 53.72, 29.8, 0.24, 0.22)
	for j in 13:
		var rx := -60.5 + j * 2.40
		_box(sts["aluminum"], rx, can_y - 0.08, 50.85, 0.16, 0.24, 5.95)
		if j % 2 == 0:
			_rod(sts["aluminum"], Vector3(rx, can_y + 2.1, 47.82), Vector3(rx, can_y + 0.05, 53.55), 0.075)

	# Entry stone piers/planter flanks
	for px in [-66.5, -25.7]:
		_box(sts["limestone_trim"], px, Y_GW_GRADE + 0.55, 48.9, 5.4, 1.5, 2.1)
		_box(sts["white_trim"], px, Y_GW_GRADE + 1.38, 48.9, 5.6, 0.20, 2.3)

	# Gateway west elevation (-X = -82.0) facing Nelson Clinic / Sanger Hall
	for j in 3:
		var wz0 := 6.0 + j * 13.0
		_curtain_wall_x(sts, wz0, wz0 + 8.6, -82.05, Y_GW_GRADE + 3.5, Y_GW_ROOF - 2.0, 5, 10, false)
	# Gateway north elevation (-Z = 1.4) ribbon windows
	var wy := Y_GW_GRADE + 4.5
	while wy < Y_GW_ROOF - 2.5:
		_box(sts["gateway_glass"], -51.0, wy, 1.34, 52.0, 2.05, 0.12)
		_box(sts["aluminum"], -51.0, wy + 1.05, 1.30, 52.2, 0.12, 0.16)
		wy += 4.25

	# Black & green freestanding monument sign along E Marshall plaza
	_box(sts["charcoal_core"], -63.0, Y_GW_GRADE + 1.15, 54.6, 2.6, 2.3, 0.36)
	_box(sts["gateway_teal_band"], -63.0, Y_GW_GRADE + 1.72, 54.80, 2.48, 0.44, 0.06)
	_box(sts["white_trim"], -63.0, Y_GW_GRADE + 0.12, 54.6, 2.9, 0.28, 0.56)

# ======================================================================
# 2. MAIN HOSPITAL (survey_id 224601746 — 1250 E Marshall St)
# ======================================================================
func _build_main_hospital(sts: Dictionary) -> void:
	# Primary central clinical mass
	_box(sts["main_brick"], 11.75, (Y_MH_SKIRT + Y_MH_ROOF) * 0.5, 11.65, 66.5, Y_MH_ROOF - Y_MH_SKIRT, 74.3)
	# North stair/core projection (-3.6..21.0, -29.0..-25.0)
	_box(sts["charcoal_core"], 8.7, (Y_MH_SKIRT + Y_MH_ROOF + 2.4) * 0.5, -26.8, 24.6, Y_MH_ROOF + 2.4 - Y_MH_SKIRT, 4.4)
	# East stepped clinical wing descending toward I-95 (44.8..77.0, -6.2..52.4)
	_box(sts["main_brick"], 60.9, (Y_MH_SKIRT + Y_MH_ROOF - 2.6) * 0.5, 23.1, 32.2, Y_MH_ROOF - 2.6 - Y_MH_SKIRT, 58.6)
	# Dark brown/charcoal ground podium base skirting down the I-95 hill
	_box(sts["podium_brick"], 11.75, (Y_MH_SKIRT + Y_MH_PODIUM) * 0.5, 11.65, 66.8, Y_MH_PODIUM - Y_MH_SKIRT, 74.6)
	_box(sts["podium_brick"], 60.9, (Y_MH_SKIRT + Y_MH_PODIUM) * 0.5, 23.1, 32.5, Y_MH_PODIUM - Y_MH_SKIRT, 58.9)

	# Articulated E Marshall St projecting bay pilasters (matching exact GIS polygon teeth)
	var bays := [
		[-16.4, -6.7, 50.4], [-1.8, 6.9, 50.6], [11.4, 20.5, 50.9],
		[24.5, 34.8, 52.0], [37.8, 49.0, 52.7], [50.3, 76.5, 52.4],
	]
	for bay in bays:
		var bx0: float = bay[0]
		var bx1: float = bay[1]
		var bz: float = bay[2]
		var bcx := (bx0 + bx1) * 0.5
		var bw := bx1 - bx0
		var bd := bz - 48.0
		var bh := Y_MH_ROOF - (2.6 if bx0 > 45.0 else 0.0)
		_box(sts["main_brick"], bcx, (Y_MH_SKIRT + bh) * 0.5, 48.0 + bd * 0.5, bw, bh - Y_MH_SKIRT, bd)
		_box(sts["limestone_trim"], bcx, bh + 0.5, 48.0 + bd * 0.5, bw + 0.25, 1.0, bd + 0.25)

	# Roof slabs & parapets
	_box(sts["roof_dark"], 11.75, Y_MH_ROOF + 0.14, 11.65, 65.8, 0.28, 73.6)
	_parapet_rect(sts["limestone_trim"], 11.75, 11.65, 66.8, 74.6, Y_MH_ROOF, 1.2, 0.55)
	_box(sts["roof_dark"], 60.9, Y_MH_ROOF - 2.46, 23.1, 31.6, 0.28, 58.0)
	_parapet_rect(sts["limestone_trim"], 60.9, 23.1, 32.4, 58.8, Y_MH_ROOF - 2.6, 1.15, 0.50)

	# Continuous horizontal tinted window ribbons + limestone spandrel bands (12 upper floors)
	var ry := Y_MH_PODIUM + 1.8
	while ry < Y_MH_ROOF - 3.6:
		# E Marshall St (+Z) ribbons
		_box(sts["window_dark"], 11.75, ry, 48.92, 65.0, 1.45, 0.14)
		_box(sts["limestone_trim"], 11.75, ry - 0.85, 48.96, 65.2, 0.24, 0.22)
		# East I-95 (+X) ribbons
		_box(sts["window_dark"], 77.08, ry, 23.1, 0.14, 1.45, 56.8)
		_box(sts["limestone_trim"], 77.12, ry - 0.85, 23.1, 0.22, 0.24, 57.0)
		# North (-Z) ribbons flanking dark core
		_box(sts["window_dark"], 33.0, ry, -25.55, 22.0, 1.45, 0.14)
		_box(sts["window_dark"], -12.5, ry, -25.55, 16.0, 1.45, 0.14)
		# Projecting bay south ribbons
		for bay in bays:
			var bx0: float = bay[0]
			var bx1: float = bay[1]
			var bz: float = bay[2]
			if ry + 1.6 < Y_MH_ROOF - (2.8 if bx0 > 45.0 else 0.6):
				_box(sts["window_dark"], (bx0 + bx1) * 0.5, ry, bz + 0.08, (bx1 - bx0) - 0.9, 1.45, 0.14)
				_box(sts["limestone_trim"], (bx0 + bx1) * 0.5, ry - 0.85, bz + 0.11, (bx1 - bx0) - 0.6, 0.22, 0.20)
		ry += 3.95

	# Upper recessed dark charcoal mechanical band near roofline
	_box(sts["charcoal_core"], 11.75, Y_MH_ROOF - 1.3, 11.65, 66.7, 1.8, 74.5)
	# Subtle east wing vertical brick pilasters
	for pz in [2.0, 12.0, 22.0, 32.0, 42.0]:
		_box(sts["main_brick"], 77.08, (Y_MH_PODIUM + Y_MH_ROOF - 2.6) * 0.5, pz, 0.55, (Y_MH_ROOF - 2.6) - Y_MH_PODIUM, 1.15)

	# Rooftop mechanical penthouses matching aerial silhouette
	_box(sts["penthouse_light"], 27.0, Y_MH_ROOF + 3.2, 24.0, 22.0, 6.4, 18.0)
	_box(sts["charcoal_core"], 27.0, Y_MH_ROOF + 5.8, 24.0, 22.2, 1.0, 18.2)
	_box(sts["penthouse_light"], 60.5, Y_MH_ROOF + 0.6, 20.0, 16.0, 6.2, 22.0)
	_box(sts["penthouse_light"], 10.0, Y_MH_ROOF + 2.4, -14.0, 19.0, 4.8, 12.0)

	# Iconic square rooftop helipad deck on NW/west quadrant of Main Hospital
	var hpx := -2.0
	var hpz := 12.0
	_box(sts["charcoal_core"], hpx, Y_MH_HELIPAD - 0.35, hpz, 19.2, 0.7, 19.2)
	_box(sts["helipad_deck"], hpx, Y_MH_HELIPAD + 0.08, hpz, 18.2, 0.16, 18.2)
	# Yellow outer safety ring + white inner cross & H markings
	_ring_flat(sts["helipad_yellow"], Vector3(hpx, Y_MH_HELIPAD + 0.19, hpz), 6.2, 7.1, 24)
	_ring_flat(sts["white_trim"], Vector3(hpx, Y_MH_HELIPAD + 0.20, hpz), 4.6, 5.1, 24)
	# Crisp "H"
	_box(sts["white_trim"], hpx - 1.9, Y_MH_HELIPAD + 0.22, hpz, 0.9, 0.06, 5.2)
	_box(sts["white_trim"], hpx + 1.9, Y_MH_HELIPAD + 0.22, hpz, 0.9, 0.06, 5.2)
	_box(sts["white_trim"], hpx, Y_MH_HELIPAD + 0.22, hpz, 4.2, 0.06, 0.95)
	# Helipad perimeter safety net apron
	for s in [-1.0, 1.0]:
		_box(sts["aluminum"], hpx + s * 9.8, Y_MH_HELIPAD + 0.05, hpz, 1.3, 0.10, 20.6)
		_box(sts["aluminum"], hpx, Y_MH_HELIPAD + 0.05, hpz + s * 9.8, 20.6, 0.10, 1.3)

# ======================================================================
# 3. CRITICAL CARE HOSPITAL (survey_id 224510152 — 1213 E Clay St)
#    Verified 15 stories above East Clay St grade (47.18 m)
# ======================================================================
func _build_critical_care(sts: Dictionary) -> void:
	var cx := 41.45
	var cz := -40.10
	var tw := 33.6
	var td := 67.6

	# Deep dark-brown/charcoal brick base descending steep I-95 slope down to y=22.0
	_box(sts["cc_base_brick"], cx, (Y_CC_SKIRT + Y_CC_BASE_TOP) * 0.5, cz, tw, Y_CC_BASE_TOP - Y_CC_SKIRT, td)
	# North stair/service wing (31.7..45.6, -87.4..-73.7)
	_box(sts["cc_base_brick"], 38.65, (Y_CC_SKIRT + Y_CC_PODIUM_TOP) * 0.5, -80.55, 13.8, Y_CC_PODIUM_TOP - Y_CC_SKIRT, 13.7)
	_box(sts["cc_buff_brick"], 38.65, (Y_CC_PODIUM_TOP + Y_CC_SHAFT_TOP) * 0.5, -80.55, 13.6, Y_CC_SHAFT_TOP - Y_CC_PODIUM_TOP, 13.5)
	_box(sts["white_trim"], 38.65, Y_CC_SHAFT_TOP + 0.35, -80.55, 14.2, 0.7, 14.1)

	# Warm red-brown brick podium (levels 4-6: 53.6..64.6)
	_box(sts["cc_red_brick"], cx, (Y_CC_BASE_TOP + Y_CC_PODIUM_TOP) * 0.5, cz, tw, Y_CC_PODIUM_TOP - Y_CC_BASE_TOP, td)
	_box(sts["white_trim"], cx, Y_CC_PODIUM_TOP + 0.35, cz, tw + 1.1, 0.75, td + 1.1)

	# Warm buff/amber brick patient tower shaft (levels 7-12: 64.6..96.8)
	_box(sts["cc_buff_brick"], cx, (Y_CC_PODIUM_TOP + Y_CC_SHAFT_TOP) * 0.5, cz, tw - 0.3, Y_CC_SHAFT_TOP - Y_CC_PODIUM_TOP, td - 0.3)
	_box(sts["white_trim"], cx, Y_CC_SHAFT_TOP + 0.25, cz, tw + 0.8, 0.55, td + 0.8)

	# Signature 3-story blue-teal reflective glass crown (levels 13-15: 96.8..107.8)
	_box(sts["cc_crown_glass"], cx, (Y_CC_SHAFT_TOP + Y_CC_CROWN_TOP) * 0.5, cz, tw, Y_CC_CROWN_TOP - Y_CC_SHAFT_TOP, td)
	# Crisp overhanging white parapet coping around crown
	_box(sts["white_trim"], cx, Y_CC_CROWN_TOP + 0.45, cz, tw + 1.3, 0.95, td + 1.3)
	_box(sts["roof_dark"], cx, Y_CC_CROWN_TOP + 0.94, cz, tw - 0.8, 0.16, td - 0.8)

	# Prominent white rectangular rooftop mechanical penthouse (NW/west corner matching photo)
	_box(sts["penthouse_light"], 34.5, (Y_CC_CROWN_TOP + Y_CC_PENT_TOP) * 0.5, -56.0, 17.5, Y_CC_PENT_TOP - Y_CC_CROWN_TOP, 28.0)
	_box(sts["charcoal_core"], 34.5, Y_CC_PENT_TOP - 1.1, -56.0, 17.7, 0.9, 28.2)
	_box(sts["white_trim"], 34.5, Y_CC_PENT_TOP + 0.18, -56.0, 18.0, 0.36, 28.5)
	# Secondary lower east screen penthouse
	_box(sts["penthouse_light"], 48.0, Y_CC_CROWN_TOP + 2.4, -22.0, 11.0, 4.8, 16.0)

	# Vertical slot windows on red-brown podium (East Clay -X & I-95 +X)
	for i in 12:
		var wz := -69.5 + i * 5.3
		for wy in [56.2, 60.6]:
			_box(sts["window_dark"], 24.58, wy, wz, 0.16, 2.25, 1.75)
			_box(sts["white_trim"], 24.55, wy - 1.22, wz, 0.22, 0.20, 2.0)
			_box(sts["window_dark"], 58.32, wy, wz, 0.16, 2.25, 1.75)

	# 6 continuous blue-gray horizontal ribbon window bands + white stringcourses on buff shaft
	for fl in 6:
		var by := Y_CC_PODIUM_TOP + 2.8 + fl * 5.15
		_box(sts["cc_ribbon_glass"], 24.72, by, cz, 0.16, 2.05, td - 2.4)
		_box(sts["cc_ribbon_glass"], 58.18, by, cz, 0.16, 2.05, td - 2.4)
		_box(sts["cc_ribbon_glass"], cx, by, -73.98, tw - 2.4, 2.05, 0.16)
		_box(sts["cc_ribbon_glass"], cx, by, -6.22, tw - 2.4, 2.05, 0.16)
		_box(sts["white_trim"], cx, by - 1.15, cz, tw + 0.16, 0.26, td + 0.16)

	# Vertical & horizontal aluminum mullion ribs on the 3-story blue-teal crown
	for mz in range(0, 17):
		var zpos := -73.5 + mz * 4.18
		_box(sts["aluminum"], 24.58, (Y_CC_SHAFT_TOP + Y_CC_CROWN_TOP) * 0.5, zpos, 0.16, Y_CC_CROWN_TOP - Y_CC_SHAFT_TOP, 0.14)
		_box(sts["aluminum"], 58.32, (Y_CC_SHAFT_TOP + Y_CC_CROWN_TOP) * 0.5, zpos, 0.16, Y_CC_CROWN_TOP - Y_CC_SHAFT_TOP, 0.14)
	for my in [Y_CC_SHAFT_TOP + 3.6, Y_CC_SHAFT_TOP + 7.2]:
		_box(sts["aluminum"], cx, my, cz, tw + 0.24, 0.20, td + 0.24)

	# East Clay St lobby curtain wall & signature red EMERGENCY canopy (-X face at x=24.65)
	_curtain_wall_x(sts, -53.5, -39.5, 24.52, Y_CC_GRADE, Y_CC_BASE_TOP, 6, 2, false)
	# Twin brick entry piers framing lobby
	for pz in [-54.8, -38.2]:
		_box(sts["cc_red_brick"], 23.95, Y_CC_GRADE + 8.6, pz, 1.9, 17.2, 1.7)
		_box(sts["limestone_trim"], 23.95, Y_CC_GRADE + 0.85, pz, 2.1, 1.7, 1.9)
	# Panel fascia above canopy for "VCU Health MCV Medical Center" sign
	_box(sts["precast_cream"], 23.6, Y_CC_GRADE + 12.6, -46.5, 0.45, 1.9, 14.4)
	# Red EMERGENCY canopy projecting over East Clay St drop-off
	_box(sts["roof_dark"], 21.6, Y_CC_GRADE + 5.75, -46.5, 5.9, 0.26, 13.6)
	_box(sts["emergency_red"], 18.68, Y_CC_GRADE + 5.45, -46.5, 0.22, 0.68, 13.8)
	_box(sts["white_trim"], 18.68, Y_CC_GRADE + 5.86, -46.5, 0.24, 0.14, 13.8)

# ======================================================================
# 4. CONNECTED SKYBRIDGES & ATRIUM SEAMS
# ======================================================================
func _build_connectors(sts: Dictionary) -> void:
	# Gateway <-> Main Hospital glass atrium seam connector
	_box(sts["gateway_glass"], -21.0, (Y_GW_GRADE + Y_GW_ROOF - 2.0) * 0.5, 29.0, 5.2, Y_GW_ROOF - 2.0 - Y_GW_GRADE, 28.0)
	_box(sts["aluminum"], -21.0, Y_GW_ROOF - 1.8, 29.0, 5.6, 0.5, 28.4)
	# Main Hospital <-> Critical Care elevated enclosed glass skybridge
	_box(sts["cc_crown_glass"], 51.0, 68.2, -6.2, 8.8, 4.2, 11.2)
	_box(sts["charcoal_core"], 51.0, 66.0, -6.2, 9.1, 0.42, 11.5)
	_box(sts["charcoal_core"], 51.0, 70.4, -6.2, 9.1, 0.42, 11.5)
	# Lower podium bridge connecting Main & Critical Care
	_box(sts["podium_brick"], 51.0, 52.8, -6.2, 12.2, 11.6, 8.2)

# ======================================================================
# 5. MULTIMESH STREETSCAPE PROPS & FAA BEACONS
# ======================================================================
func _add_multimesh_props(parent: Node3D, mats: Dictionary) -> void:
	# Cream cylindrical bollards along Gateway E Marshall entrance
	var bollards: Array[Vector3] = []
	for i in 12:
		bollards.append(Vector3(-61.0 + i * 2.75, Y_GW_GRADE + 0.48, 52.8))
	_make_cyl_multimesh(parent, "GatewayBollards", bollards, 0.14, 0.96, mats["white_trim"])

	# Emergency drop-off bollards on East Clay St
	var cc_bollards: Array[Vector3] = []
	for j in 6:
		cc_bollards.append(Vector3(19.6, Y_CC_GRADE + 0.48, -52.5 + j * 2.4))
	_make_cyl_multimesh(parent, "CriticalCareBollards", cc_bollards, 0.14, 0.96, mats["charcoal_core"])

	# Red FAA rooftop aviation beacons (Main helipad corners, Critical Care penthouse, Gateway)
	var beacons: Array[Vector3] = [
		Vector3(-11.0, Y_MH_HELIPAD + 0.9, 3.0),
		Vector3(7.0, Y_MH_HELIPAD + 0.9, 3.0),
		Vector3(-11.0, Y_MH_HELIPAD + 0.9, 21.0),
		Vector3(7.0, Y_MH_HELIPAD + 0.9, 21.0),
		Vector3(27.0, Y_MH_ROOF + 7.2, 24.0),
		Vector3(26.5, Y_CC_PENT_TOP + 0.8, -69.5),
		Vector3(42.5, Y_CC_PENT_TOP + 0.8, -42.5),
		Vector3(57.8, Y_CC_PARAPET + 0.8, -72.8),
		Vector3(-56.0, Y_GW_PENT + 0.7, 19.0),
	]
	var sph := SphereMesh.new()
	sph.radius = 0.42
	sph.height = 0.84
	sph.radial_segments = 8
	sph.rings = 4
	_make_generic_multimesh(parent, "CampusBeacons", sph, beacons, mats["beacon_red"], false)

# ======================================================================
# 6. EXTERIOR SIGNAGE (Label3D, LOD0 only)
# ======================================================================
func _add_signage(parent: Node3D) -> void:
	# Gateway E Marshall St signs
	_label(parent, "VCU Health   |   Gateway Building", Vector3(-46.1, Y_GW_GRADE + 6.72, 48.32), 0.0, 0.013, Color("1a3039"))
	_label(parent, "MAIN ENTRANCE", Vector3(-46.1, Y_GW_GRADE + 5.33, 53.86), 0.0, 0.0072, Color.WHITE)
	_label(parent, "1200", Vector3(-66.5, Y_GW_GRADE + 2.8, 47.95), 0.0, 0.010, Color("203038"))
	_label(parent, "VCU Health\nVCU Medical Center\nGateway Building", Vector3(-63.0, Y_GW_GRADE + 1.18, 54.86), 0.0, 0.0046, Color.WHITE)

	# Main Hospital upper parapet signage (facing E Marshall & east I-95)
	_label(parent, "VCU Health", Vector3(28.0, Y_MH_ROOF + 0.25, 52.85), 0.0, 0.032, Color("f0c659"))
	_label(parent, "VCU Health", Vector3(77.32, Y_MH_ROOF - 2.2, 23.0), PI * 0.5, 0.032, Color("f0c659"))

	# Critical Care Hospital East Clay St signs
	_label(parent, "VCU Health   MCV Medical Center", Vector3(23.32, Y_CC_GRADE + 12.6, -46.5), -PI * 0.5, 0.010, Color("20282e"))
	_label(parent, "EMERGENCY", Vector3(18.50, Y_CC_GRADE + 5.45, -46.5), -PI * 0.5, 0.0075, Color.WHITE)
	_label(parent, "CRITICAL CARE HOSPITAL", Vector3(24.30, Y_CC_GRADE + 7.2, -46.5), -PI * 0.5, 0.009, Color("fff5d7"))

# ======================================================================
# 7. LOD1 SIMPLIFIED SILHOUETTE HULL (360-2600 m)
# ======================================================================
func _build_lod1_hull(sts: Dictionary) -> void:
	# Gateway
	_box(sts["precast_cream"], -50.85, (Y_GW_SKIRT + Y_GW_ROOF) * 0.5, 24.5, 62.3, Y_GW_ROOF - Y_GW_SKIRT, 46.2)
	_box(sts["gateway_glass"], -46.1, (Y_GW_GRADE + 18.0 + Y_GW_ROOF) * 0.5, 48.0, 30.0, Y_GW_ROOF - (Y_GW_GRADE + 18.0), 1.2)
	_box(sts["penthouse_light"], -56.0, (Y_GW_ROOF + Y_GW_PENT) * 0.5, 19.0, 26.0, Y_GW_PENT - Y_GW_ROOF, 18.0)

	# Main Hospital + Helipad + East Wing
	_box(sts["main_brick"], 11.75, (Y_MH_SKIRT + Y_MH_ROOF) * 0.5, 11.65, 66.5, Y_MH_ROOF - Y_MH_SKIRT, 74.3)
	_box(sts["main_brick"], 60.9, (Y_MH_SKIRT + Y_MH_ROOF - 2.6) * 0.5, 23.1, 32.2, Y_MH_ROOF - 2.6 - Y_MH_SKIRT, 58.6)
	_box(sts["penthouse_light"], 27.0, Y_MH_ROOF + 3.2, 24.0, 22.0, 6.4, 18.0)
	_box(sts["helipad_deck"], -2.0, Y_MH_HELIPAD + 0.1, 12.0, 18.2, 0.3, 18.2)

	# Critical Care Hospital (15 stories + blue-teal crown + penthouse)
	_box(sts["cc_red_brick"], 41.45, (Y_CC_SKIRT + Y_CC_PODIUM_TOP) * 0.5, -40.10, 33.6, Y_CC_PODIUM_TOP - Y_CC_SKIRT, 67.6)
	_box(sts["cc_buff_brick"], 41.45, (Y_CC_PODIUM_TOP + Y_CC_SHAFT_TOP) * 0.5, -40.10, 33.3, Y_CC_SHAFT_TOP - Y_CC_PODIUM_TOP, 67.3)
	_box(sts["cc_crown_glass"], 41.45, (Y_CC_SHAFT_TOP + Y_CC_CROWN_TOP) * 0.5, -40.10, 33.6, Y_CC_CROWN_TOP - Y_CC_SHAFT_TOP, 67.6)
	_box(sts["penthouse_light"], 34.5, (Y_CC_CROWN_TOP + Y_CC_PENT_TOP) * 0.5, -56.0, 17.5, Y_CC_PENT_TOP - Y_CC_CROWN_TOP, 28.0)

# ======================================================================
# 8. COLLISION (3 simple solid boxes matching building massing only)
# ======================================================================
func _add_collision(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "MainHospitalCampusCollision"
	body.collision_layer = 17
	body.collision_mask = 0
	var boxes := [
		["GatewayCollider", Vector3(-50.85, (Y_GW_SKIRT + Y_GW_ROOF) * 0.5, 24.5), Vector3(62.2, Y_GW_ROOF - Y_GW_SKIRT, 46.0)],
		["MainHospitalCollider", Vector3(11.75, (Y_MH_SKIRT + Y_MH_ROOF) * 0.5, 11.65), Vector3(66.4, Y_MH_ROOF - Y_MH_SKIRT, 74.2)],
		["MainHospitalEastCollider", Vector3(60.9, (Y_MH_SKIRT + Y_MH_ROOF - 2.6) * 0.5, 23.1), Vector3(32.0, Y_MH_ROOF - 2.6 - Y_MH_SKIRT, 58.4)],
		["CriticalCareCollider", Vector3(41.45, (Y_CC_SKIRT + Y_CC_CROWN_TOP) * 0.5, -40.10), Vector3(33.5, Y_CC_CROWN_TOP - Y_CC_SKIRT, 67.5)],
	]
	for b in boxes:
		var cs := CollisionShape3D.new()
		cs.name = b[0]
		var shape := BoxShape3D.new()
		shape.size = b[2]
		cs.shape = shape
		cs.position = b[1]
		body.add_child(cs)
	root.add_child(body)

# ======================================================================
# MATERIALS & GEOMETRY HELPERS
# ======================================================================
func _create_materials() -> Dictionary:
	return {
		"precast_cream": _mat(Color(0.81, 0.79, 0.74), 0.76, 0.04),
		"white_trim": _mat(Color(0.90, 0.89, 0.86), 0.68, 0.05),
		"limestone_trim": _mat(Color(0.84, 0.80, 0.72), 0.76, 0.04),
		"main_brick": _mat(Color(0.67, 0.53, 0.39), 0.82, 0.03),
		"podium_brick": _mat(Color(0.42, 0.34, 0.28), 0.86, 0.03),
		"cc_base_brick": _mat(Color(0.32, 0.25, 0.21), 0.86, 0.03),
		"cc_red_brick": _mat(Color(0.58, 0.34, 0.26), 0.84, 0.02),
		"cc_buff_brick": _mat(Color(0.77, 0.63, 0.46), 0.79, 0.03),
		"charcoal_core": _mat(Color(0.18, 0.20, 0.23), 0.68, 0.22),
		"aluminum": _mat(Color(0.76, 0.78, 0.80), 0.36, 0.68),
		"gateway_glass": _mat(Color(0.28, 0.47, 0.50), 0.16, 0.52),
		"gateway_glass_pale": _mat(Color(0.44, 0.65, 0.66), 0.14, 0.56),
		"gateway_teal_band": _mat(Color(0.13, 0.44, 0.42), 0.42, 0.28),
		"cc_crown_glass": _mat(Color(0.34, 0.56, 0.66), 0.14, 0.62),
		"cc_ribbon_glass": _mat(Color(0.26, 0.39, 0.48), 0.18, 0.55),
		"window_dark": _mat(Color(0.11, 0.16, 0.21), 0.18, 0.58),
		"roof_dark": _mat(Color(0.34, 0.35, 0.37), 0.90, 0.04),
		"penthouse_light": _mat(Color(0.86, 0.85, 0.82), 0.74, 0.08),
		"helipad_deck": _mat(Color(0.24, 0.26, 0.29), 0.88, 0.06),
		"helipad_yellow": _emissive(Color(0.95, 0.80, 0.16), Color(0.75, 0.62, 0.08), 0.55),
		"emergency_red": _mat(Color(0.68, 0.13, 0.14), 0.48, 0.12),
		"beacon_red": _emissive(Color(0.98, 0.16, 0.12), Color(0.98, 0.12, 0.08), 2.4),
	}

func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m

func _emissive(col: Color, em: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(col, 0.45, 0.15)
	m.emission_enabled = true
	m.emission = em
	m.emission_energy_multiplier = energy
	return m

func _make_sts(keys: Array) -> Dictionary:
	var d := {}
	for k in keys:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		d[k] = st
	return d

func _commit_sts(parent: Node3D, sts: Dictionary, mats: Dictionary, r_begin: float, r_end: float, cast_shadow: bool) -> void:
	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		st.generate_normals()
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "MH_" + String(k)
		mi.mesh = mesh
		mi.material_override = mats[k]
		mi.visibility_range_begin = r_begin
		mi.visibility_range_end = r_end
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (cast_shadow and k != "beacon_red") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)

func _curtain_wall_z(sts: Dictionary, x0: float, x1: float, z: float, y0: float, y1: float, cols: int, rows: int, south: bool) -> void:
	var w := x1 - x0
	var h := y1 - y0
	var cx := (x0 + x1) * 0.5
	var cy := (y0 + y1) * 0.5
	var out := 1.0 if south else -1.0
	_box(sts["charcoal_core"], cx, cy, z - out * 0.12, w, h, 0.24)
	var pitch := w / cols
	var dy := h / rows
	for i in cols:
		for j in rows:
			var gx := x0 + (i + 0.5) * pitch
			var gy := y0 + (j + 0.5) * dy
			var key := "gateway_glass_pale" if ((i + 2 * j) % 5 == 1) else "gateway_glass"
			_box(sts[key], gx, gy, z + out * 0.04, pitch - 0.12, dy - 0.12, 0.08)
		_box(sts["aluminum"], x0 + i * pitch, cy, z + out * 0.09, 0.09, h, 0.16)
	for j in rows + 1:
		_box(sts["aluminum"], cx, y0 + j * dy, z + out * 0.09, w, 0.10, 0.16)

func _curtain_wall_x(sts: Dictionary, z0: float, z1: float, x: float, y0: float, y1: float, cols: int, rows: int, east: bool) -> void:
	var d := z1 - z0
	var h := y1 - y0
	var cz := (z0 + z1) * 0.5
	var cy := (y0 + y1) * 0.5
	var out := 1.0 if east else -1.0
	_box(sts["charcoal_core"], x - out * 0.12, cy, cz, 0.24, h, d)
	var pitch := d / cols
	var dy := h / rows
	for i in cols:
		for j in rows:
			var gz := z0 + (i + 0.5) * pitch
			var gy := y0 + (j + 0.5) * dy
			var key := "gateway_glass_pale" if ((i + 2 * j) % 5 == 1) else "gateway_glass"
			_box(sts[key], x + out * 0.04, gy, gz, 0.08, dy - 0.12, pitch - 0.12)
		_box(sts["aluminum"], x + out * 0.09, cy, z0 + i * pitch, 0.16, h, 0.09)
	for j in rows + 1:
		_box(sts["aluminum"], x + out * 0.09, y0 + j * dy, cz, 0.16, 0.10, d)

func _parapet_rect(st: SurfaceTool, cx: float, cz: float, w: float, d: float, y0: float, h: float, t: float) -> void:
	var y := y0 + h * 0.5
	_box(st, cx, y, cz + d * 0.5 - t * 0.5, w, h, t)
	_box(st, cx, y, cz - d * 0.5 + t * 0.5, w, h, t)
	_box(st, cx + w * 0.5 - t * 0.5, y, cz, t, h, d)
	_box(st, cx - w * 0.5 + t * 0.5, y, cz, t, h, d)

func _ring_flat(st: SurfaceTool, center: Vector3, r_in: float, r_out: float, segs: int) -> void:
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := center + Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p1 := center + Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		var p2 := center + Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		var p3 := center + Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		_quad(st, p0, p1, p2, p3, Vector3.UP)

func _rod(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var mid := (a + b) * 0.5
	var dir := b - a
	var length := dir.length()
	if length < 0.05:
		return
	var up := dir / length
	var ref := Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.FORWARD
	var side := up.cross(ref).normalized() * r
	var fwd := up.cross(side).normalized() * r
	var v := [
		mid - dir * 0.5 - side - fwd, mid - dir * 0.5 + side - fwd,
		mid - dir * 0.5 + side + fwd, mid - dir * 0.5 - side + fwd,
		mid + dir * 0.5 - side - fwd, mid + dir * 0.5 + side - fwd,
		mid + dir * 0.5 + side + fwd, mid + dir * 0.5 - side + fwd,
	]
	for q in [[0,1,5,4], [1,2,6,5], [2,3,7,6], [3,0,4,7]]:
		_quad(st, v[q[0]], v[q[1]], v[q[2]], v[q[3]], Vector3.UP)

func _box(st: SurfaceTool, cx: float, cy: float, cz: float, sx: float, sy: float, sz: float) -> void:
	var hx := sx * 0.5
	var hy := sy * 0.5
	var hz := sz * 0.5
	var v000 := Vector3(cx - hx, cy - hy, cz - hz)
	var v100 := Vector3(cx + hx, cy - hy, cz - hz)
	var v110 := Vector3(cx + hx, cy + hy, cz - hz)
	var v010 := Vector3(cx - hx, cy + hy, cz - hz)
	var v001 := Vector3(cx - hx, cy - hy, cz + hz)
	var v101 := Vector3(cx + hx, cy - hy, cz + hz)
	var v111 := Vector3(cx + hx, cy + hy, cz + hz)
	var v011 := Vector3(cx - hx, cy + hy, cz + hz)
	_quad(st, v001, v101, v111, v011, Vector3.BACK)
	_quad(st, v100, v000, v010, v110, Vector3.FORWARD)
	_quad(st, v101, v100, v110, v111, Vector3.RIGHT)
	_quad(st, v000, v001, v011, v010, Vector3.LEFT)
	_quad(st, v011, v111, v110, v010, Vector3.UP)
	_quad(st, v000, v100, v101, v001, Vector3.DOWN)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3) -> void:
	st.set_normal(nrm)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.set_normal(nrm)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)

func _make_cyl_multimesh(parent: Node3D, node_name: String, pts: Array[Vector3], r: float, h: float, mat: Material) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = h
	cyl.radial_segments = 10
	_make_generic_multimesh(parent, node_name, cyl, pts, mat, true)

func _make_generic_multimesh(parent: Node3D, node_name: String, mesh: Mesh, pts: Array[Vector3], mat: Material, shadow: bool) -> void:
	if pts.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = pts.size()
	for i in pts.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, pts[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.visibility_range_end = LOD0_END
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)

func _label(parent: Node3D, txt: String, pos: Vector3, yaw: float, px: float, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = 80
	lbl.pixel_size = px
	lbl.outline_size = 0
	lbl.modulate = col
	lbl.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	lbl.visibility_range_end = 170.0
	parent.add_child(lbl)
