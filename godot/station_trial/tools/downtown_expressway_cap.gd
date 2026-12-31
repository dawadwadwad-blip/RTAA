extends Node3D
## Reconstructs the twin cut-and-cover tunnel caps of the Downtown Expressway (VA-195)
## in downtown Richmond (distinct from I-195 Beltline Expressway and I-95):
##   1. Kanawha Plaza Cap (west lid, S. 7th St to S. 9th St): EB 37961317 / WB 185937434
##   2. 9th-to-10th Street Cap (east lid, S. 9th St to S. 10th St): EB 185937427 / WB 37961320
##
## Leaves the short S. 9th St open slot (EB 185937429 / WB 185937430) and the trench
## east of S. 10th St open so verified overpass repairs from 6dd87d1 (OverpassStructurePilot)
## remain intact and unaltered.
##
## Wired into assemble_free_drive.gd with an idempotency guard. Preserves all road
## grades, terrain heights, and the GL Compatibility performance target (shadowless
## budgeted OmniLight3D + emissive ceiling strips).
##
## Provisional structural details (where public references do not establish exact
## as-built dimensions) are documented in docs/downtown_expressway_cap_report.md.

const NETWORK := preload("res://tools/metro_network.gd")

const NODE_NAME := "DowntownExpresswayCap"
const TERRAIN_MASK := 1
const GUARDRAIL_MASK := 32

# Verified VA-195 carriageway deck width in i95_shockoe_viaduct.gd (hw=motorway, ln=2 -> 8.6 m)
const ROAD_HALF_W := 4.30
const WALL_CLEAR_OFFSET := 5.65     # 1.35 m outside asphalt edge for barrier/shoulder clearance
const WALL_THICKNESS := 0.85
const MEDIAN_HALF_W := 0.85         # 1.70 m thick center dividing wall between twin bores
const SLAB_THICKNESS := 0.72
const MIN_HEADROOM := 5.15          # Minimum vertical clearance above roadway surface
const WALL_FOOT_DEPTH := 1.80       # Extends below roadway to prevent floating wall edges
const PARAPET_HEIGHT := 1.05
const PARAPET_THICKNESS := 0.42
const RIB_SPACING := 10.0
const RIB_DEPTH := 0.34
const RIB_WIDTH := 0.55
const LIGHT_SPACING := 12.0
const THRESHOLD_LIGHT_SPACING := 6.0
const THRESHOLD_ZONE_M := 18.0
const OMNI_SPACING := 26.0
const WINGWALL_LEN := 14.0

# Exact VA-195 cut-and-cover tunnel way pairs from res://data/metro_drive.json.
# EB runs west -> east (increasing X). WB runs east -> west; we reverse WB internally
# so both arrays march west -> east for clean paired lateral framing.
const CAPS := [
	{
		"name": "KanawhaPlazaCap",
		"label": "Kanawha Plaza Cut-and-Cover Tunnel (S. 7th St to S. 9th St)",
		"eb_id": 37961317,
		"wb_id": 185937434,
		"is_kanawha_plaza": true,
		"sign_west": "VA-195 EAST  KANAWHA PLAZA",
		"sign_east": "VA-195 WEST  KANAWHA PLAZA",
	},
	{
		"name": "NinthToTenthCap",
		"label": "9th-to-10th Street Cut-and-Cover Tunnel",
		"eb_id": 185937427,
		"wb_id": 37961320,
		"is_kanawha_plaza": false,
		"sign_west": "VA-195 EAST  9TH-10TH ST",
		"sign_east": "VA-195 WEST  9TH-10TH ST",
	},
]

var _mat_concrete_wall: StandardMaterial3D
var _mat_concrete_dark: StandardMaterial3D
var _mat_concrete_trim: StandardMaterial3D
var _mat_portal_liner: StandardMaterial3D
var _mat_plaza_pave: StandardMaterial3D
var _mat_lawn: StandardMaterial3D
var _mat_water: StandardMaterial3D
var _mat_sign_green: StandardMaterial3D
var _mat_sign_band: StandardMaterial3D
var _mat_light_strip: StandardMaterial3D
var _mat_light_thresh: StandardMaterial3D
var _mat_trunk: StandardMaterial3D
var _mat_foliage_a: StandardMaterial3D
var _mat_foliage_b: StandardMaterial3D
var _mat_metal_rail: StandardMaterial3D

var _auto_built := false
var auto_build_on_ready := true
var stats := {}


func _ready() -> void:
	if auto_build_on_ready and not _auto_built:
		_auto_built = true
		build_all()


func _init_materials() -> void:
	_mat_concrete_wall = _make_mat("cap_concrete_wall", Color(0.56, 0.55, 0.52), 0.90)
	_mat_concrete_wall.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_concrete_dark = _make_mat("cap_concrete_soffit", Color(0.32, 0.32, 0.31), 0.94)
	_mat_concrete_dark.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_concrete_trim = _make_mat("cap_concrete_trim", Color(0.68, 0.66, 0.62), 0.86)
	_mat_concrete_trim.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_portal_liner = _make_mat("cap_portal_liner", Color(0.20, 0.21, 0.22), 0.95)
	_mat_portal_liner.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_plaza_pave = _make_mat("cap_plaza_pave", Color(0.69, 0.67, 0.63), 0.88)
	_mat_lawn = _make_mat("cap_plaza_lawn", Color(0.29, 0.42, 0.23), 0.96)
	_mat_water = _make_mat("cap_fountain_water", Color(0.14, 0.34, 0.38), 0.14)
	_mat_water.metallic = 0.08
	_mat_water.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX

	_mat_sign_green = _make_mat("cap_highway_sign_green", Color(0.08, 0.36, 0.21), 0.55)
	_mat_sign_band = _make_mat("cap_clearance_stripe", Color(0.92, 0.74, 0.18), 0.60)

	_mat_light_strip = _make_mat("cap_tunnel_light_strip", Color(1.0, 0.92, 0.74), 0.25)
	_mat_light_strip.emission_enabled = true
	_mat_light_strip.emission = Color(1.0, 0.90, 0.68)
	_mat_light_strip.emission_energy_multiplier = 2.6

	_mat_light_thresh = _make_mat("cap_tunnel_light_thresh", Color(0.96, 0.97, 1.0), 0.20)
	_mat_light_thresh.emission_enabled = true
	_mat_light_thresh.emission = Color(0.95, 0.96, 1.0)
	_mat_light_thresh.emission_energy_multiplier = 3.4

	_mat_trunk = _make_mat("cap_tree_trunk", Color(0.28, 0.21, 0.15), 0.95)
	_mat_foliage_a = _make_mat("cap_tree_foliage_a", Color(0.23, 0.38, 0.18), 0.92)
	_mat_foliage_b = _make_mat("cap_tree_foliage_b", Color(0.34, 0.44, 0.20), 0.92)
	_mat_metal_rail = _make_mat("cap_metal_rail", Color(0.24, 0.26, 0.28), 0.48)
	_mat_metal_rail.metallic = 0.72


func _make_mat(mat_name: String, albedo: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = albedo
	m.roughness = rough
	return m


func _clear_children_immediately() -> void:
	for c in get_children():
		remove_child(c)
		c.free()


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


func _add_box(st: SurfaceTool, center: Vector3, axis_x: Vector3, axis_y: Vector3, axis_z: Vector3,
		half_x: float, half_y: float, half_z: float) -> void:
	var dx := axis_x * half_x
	var dy := axis_y * half_y
	var dz := axis_z * half_z
	var p000 := center - dx - dy - dz
	var p100 := center + dx - dy - dz
	var p110 := center + dx + dy - dz
	var p010 := center - dx + dy - dz
	var p001 := center - dx - dy + dz
	var p101 := center + dx - dy + dz
	var p111 := center + dx + dy + dz
	var p011 := center - dx + dy + dz
	_add_quad(st, p010, p110, p111, p011) # +Y
	_add_quad(st, p000, p001, p101, p100) # -Y
	_add_quad(st, p100, p101, p111, p110) # +X
	_add_quad(st, p000, p010, p011, p001) # -X
	_add_quad(st, p001, p011, p111, p101) # +Z
	_add_quad(st, p000, p100, p110, p010) # -Z


func _add_prism_quad(st: SurfaceTool, a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3,
		y0_bot: float, y0_top: float, y1_bot: float, y1_top: float) -> void:
	var t0a := Vector3(a0.x, y0_top, a0.z)
	var t0b := Vector3(b0.x, y0_top, b0.z)
	var t1a := Vector3(a1.x, y1_top, a1.z)
	var t1b := Vector3(b1.x, y1_top, b1.z)
	var f0a := Vector3(a0.x, y0_bot, a0.z)
	var f0b := Vector3(b0.x, y0_bot, b0.z)
	var f1a := Vector3(a1.x, y1_bot, a1.z)
	var f1b := Vector3(b1.x, y1_bot, b1.z)
	_add_quad(st, t0a, t1a, t1b, t0b) # top
	_add_quad(st, f0a, f0b, f1b, f1a) # bottom
	_add_quad(st, t0a, f0a, f1a, t1a) # side a
	_add_quad(st, t0b, t1b, f1b, f0b) # side b
	_add_quad(st, t0a, t0b, f0b, f0a) # end 0
	_add_quad(st, t1a, f1a, f1b, t1b) # end 1


func _add_col_quad(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	faces.append(a)
	faces.append(b)
	faces.append(c)
	faces.append(a)
	faces.append(c)
	faces.append(d)


func _commit_mesh(parent: Node3D, node_name: String, st: SurfaceTool, mat: Material, cast_shadow: bool = true) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_collision_body(parent: Node3D, node_name: String, faces: PackedVector3Array, layer: int) -> void:
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)


func _way_by_id(target_id: int) -> Dictionary:
	for w in NETWORK.ways:
		if int(w.id) == target_id:
			return w
	return {}


func _sample_polyline(pts: Array, grounds: Array, t: float) -> Dictionary:
	var n := pts.size()
	if n == 0:
		return {"pos": Vector3.ZERO, "ground": 27.0}
	if n == 1:
		var p0: Array = pts[0]
		return {"pos": Vector3(float(p0[0]), float(p0[1]), float(p0[2])), "ground": float(grounds[0])}
	var f := clampf(t, 0.0, 1.0) * float(n - 1)
	var i0 := mini(int(floor(f)), n - 2)
	var frac := f - float(i0)
	var a: Array = pts[i0]
	var b: Array = pts[i0 + 1]
	var va := Vector3(float(a[0]), float(a[1]), float(a[2]))
	var vb := Vector3(float(b[0]), float(b[1]), float(b[2]))
	var ga := float(grounds[i0]) if i0 < grounds.size() else va.y + 6.0
	var gb := float(grounds[i0 + 1]) if i0 + 1 < grounds.size() else vb.y + 6.0
	return {"pos": va.lerp(vb, frac), "ground": lerpf(ga, gb, frac)}


func _add_tree(st_trunk: SurfaceTool, st_foliage: SurfaceTool, base_pos: Vector3, scale_f: float, variant: int) -> void:
	var up := Vector3.UP
	var fx := Vector3.RIGHT
	var fz := Vector3.BACK
	var trunk_h := 2.4 * scale_f
	_add_box(st_trunk, base_pos + up * (trunk_h * 0.5), fx, up, fz, 0.22 * scale_f, trunk_h * 0.5, 0.22 * scale_f)
	# Layered low-poly canopy matching RTAA urban style
	var c1 := base_pos + up * (trunk_h + 1.15 * scale_f)
	var w1 := (2.1 if variant == 0 else 1.85) * scale_f
	_add_box(st_foliage, c1, fx, up, fz, w1, 1.05 * scale_f, w1 * 0.92)
	var c2 := base_pos + up * (trunk_h + 2.35 * scale_f)
	_add_box(st_foliage, c2, fx, up, fz, w1 * 0.68, 0.85 * scale_f, w1 * 0.64)


func _build_cap(spec: Dictionary) -> Dictionary:
	var eb_way := _way_by_id(int(spec.eb_id))
	var wb_way := _way_by_id(int(spec.wb_id))
	if eb_way.is_empty() or wb_way.is_empty():
		push_error("DowntownExpresswayCap: missing VA-195 way(s) for " + str(spec.name))
		return {}

	var eb_pts: Array = eb_way.pts.duplicate()
	var eb_g: Array = eb_way.get("ground", []).duplicate()
	var wb_pts: Array = wb_way.pts.duplicate()
	var wb_g: Array = wb_way.get("ground", []).duplicate()
	wb_pts.reverse()
	wb_g.reverse()

	# Core covered stations: skip index 0 and last index where ground drops sharply into portals.
	var station_count := 13 if not bool(spec.is_kanawha_plaza) else 10
	var t_start := 0.06
	var t_end := 0.94

	var stations: Array = []
	var total_len := 0.0
	var min_clearance := 999.0

	for i in station_count:
		var u := float(i) / float(station_count - 1)
		var t := lerpf(t_start, t_end, u)
		var eb := _sample_polyline(eb_pts, eb_g, t)
		var wb := _sample_polyline(wb_pts, wb_g, t)
		var eb_p: Vector3 = eb.pos
		var wb_p: Vector3 = wb.pos
		var mid_p := (eb_p + wb_p) * 0.5
		if i > 0:
			var prev_mid: Vector3 = stations[i - 1].mid
			total_len += Vector2(mid_p.x - prev_mid.x, mid_p.z - prev_mid.z).length()
		var road_max_y := maxf(eb_p.y, wb_p.y)
		var road_min_y := minf(eb_p.y, wb_p.y)
		var raw_g := maxf(float(eb.ground), float(wb.ground))
		# Ensure comfortable real-world tunnel clearance >= MIN_HEADROOM above the highest lane.
		var cap_top_y := maxf(raw_g, road_max_y + MIN_HEADROOM + SLAB_THICKNESS)
		# Keep plaza cap profile smoothly grounded near 27.6-28.4 m (Kanawha) / 26.2-27.8 m (9th-10th)
		var ceiling_y := cap_top_y - SLAB_THICKNESS
		var clear_m := ceiling_y - road_max_y
		min_clearance = minf(min_clearance, clear_m)
		stations.append({
			"s": total_len,
			"eb": eb_p,
			"wb": wb_p,
			"mid": mid_p,
			"road_max_y": road_max_y,
			"road_min_y": road_min_y,
			"ceiling_y": ceiling_y,
			"cap_top_y": cap_top_y,
		})

	# Compute tangent/right vectors (right points from EB -> WB, i.e., southeast across the expressway)
	for i in stations.size():
		var p_prev: Vector3 = stations[maxi(i - 1, 0)].mid
		var p_next: Vector3 = stations[mini(i + 1, stations.size() - 1)].mid
		var fwd := Vector3(p_next.x - p_prev.x, 0.0, p_next.z - p_prev.z).normalized()
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		var eb_p: Vector3 = stations[i].eb
		var wb_p: Vector3 = stations[i].wb
		if right.dot(wb_p - eb_p) < 0.0:
			right = -right
		stations[i]["fwd"] = fwd
		stations[i]["right"] = right
		stations[i]["eb_outer"] = eb_p - right * WALL_CLEAR_OFFSET
		stations[i]["eb_wall_out"] = eb_p - right * (WALL_CLEAR_OFFSET + WALL_THICKNESS)
		stations[i]["wb_outer"] = wb_p + right * WALL_CLEAR_OFFSET
		stations[i]["wb_wall_out"] = wb_p + right * (WALL_CLEAR_OFFSET + WALL_THICKNESS)
		stations[i]["med_eb"] = stations[i].mid - right * MEDIAN_HALF_W
		stations[i]["med_wb"] = stations[i].mid + right * MEDIAN_HALF_W

	var holder := Node3D.new()
	holder.name = str(spec.name)
	add_child(holder)

	var st_walls := SurfaceTool.new(); st_walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_soffit := SurfaceTool.new(); st_soffit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_trim := SurfaceTool.new(); st_trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_liner := SurfaceTool.new(); st_liner.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_pave := SurfaceTool.new(); st_pave.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_lawn := SurfaceTool.new(); st_lawn.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_water := SurfaceTool.new(); st_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_sign_g := SurfaceTool.new(); st_sign_g.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_sign_y := SurfaceTool.new(); st_sign_y.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_lights := SurfaceTool.new(); st_lights.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_thresh := SurfaceTool.new(); st_thresh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_trunk := SurfaceTool.new(); st_trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_fol_a := SurfaceTool.new(); st_fol_a.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_fol_b := SurfaceTool.new(); st_fol_b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_rail := SurfaceTool.new(); st_rail.begin(Mesh.PRIMITIVE_TRIANGLES)

	var col_top_faces := PackedVector3Array()
	var col_wall_faces := PackedVector3Array()

	var rib_count := 0
	var light_strip_count := 0
	var omni_count := 0

	# Build longitudinal tunnel box segments
	for i in stations.size() - 1:
		var s0: Dictionary = stations[i]
		var s1: Dictionary = stations[i + 1]
		var foot0 := float(s0.road_min_y) - WALL_FOOT_DEPTH
		var foot1 := float(s1.road_min_y) - WALL_FOOT_DEPTH
		var ceil0 := float(s0.ceiling_y)
		var ceil1 := float(s1.ceiling_y)
		var top0 := float(s0.cap_top_y)
		var top1 := float(s1.cap_top_y)

		# Outer retaining walls (NW = EB outer, SE = WB outer)
		_add_prism_quad(st_walls, s0.eb_wall_out, s0.eb_outer, s1.eb_wall_out, s1.eb_outer, foot0, top0, foot1, top1)
		_add_prism_quad(st_walls, s0.wb_outer, s0.wb_wall_out, s1.wb_outer, s1.wb_wall_out, foot0, top0, foot1, top1)

		# Center dividing wall between twin bores
		_add_prism_quad(st_walls, s0.med_eb, s0.med_wb, s1.med_eb, s1.med_wb, foot0, ceil0 + 0.04, foot1, ceil1 + 0.04)

		# Tunnel structural roof / soffit slab spanning both bores & median
		_add_prism_quad(st_soffit, s0.eb_wall_out, s0.wb_wall_out, s1.eb_wall_out, s1.wb_wall_out, ceil0, top0, ceil1, top1)

		# Surface paving cap on top (slightly proud of slab to prevent Z-fighting)
		_add_prism_quad(st_pave, s0.eb_wall_out, s0.wb_wall_out, s1.eb_wall_out, s1.wb_wall_out, top0, top0 + 0.08, top1, top1 + 0.08)

		# Top safety parapets along NW (Canal side) and SE (Byrd side) edges of the cap
		var p_in_eb0: Vector3 = s0.eb_wall_out + s0.right * PARAPET_THICKNESS
		var p_in_eb1: Vector3 = s1.eb_wall_out + s1.right * PARAPET_THICKNESS
		var p_in_wb0: Vector3 = s0.wb_wall_out - s0.right * PARAPET_THICKNESS
		var p_in_wb1: Vector3 = s1.wb_wall_out - s1.right * PARAPET_THICKNESS
		_add_prism_quad(st_trim, s0.eb_wall_out, p_in_eb0, s1.eb_wall_out, p_in_eb1, top0 + 0.08, top0 + 0.55, top1 + 0.08, top1 + 0.55)
		_add_prism_quad(st_trim, p_in_wb0, s0.wb_wall_out, p_in_wb1, s1.wb_wall_out, top0 + 0.08, top0 + 0.55, top1 + 0.08, top1 + 0.55)

		# Top surface collision (TERRAIN_MASK = 1) so surface streets/plaza above are solid
		var c0a := Vector3(s0.eb_wall_out.x, top0 + 0.08, s0.eb_wall_out.z)
		var c0b := Vector3(s0.wb_wall_out.x, top0 + 0.08, s0.wb_wall_out.z)
		var c1a := Vector3(s1.eb_wall_out.x, top1 + 0.08, s1.eb_wall_out.z)
		var c1b := Vector3(s1.wb_wall_out.x, top1 + 0.08, s1.wb_wall_out.z)
		_add_col_quad(col_top_faces, c0a, c1a, c1b, c0b)

		# Inner wall collision faces (GUARDRAIL_MASK = 32) strictly outside road asphalt
		var we0 := Vector3(s0.eb_outer.x, foot0, s0.eb_outer.z)
		var we1 := Vector3(s1.eb_outer.x, foot1, s1.eb_outer.z)
		var we0t := Vector3(s0.eb_outer.x, ceil0, s0.eb_outer.z)
		var we1t := Vector3(s1.eb_outer.x, ceil1, s1.eb_outer.z)
		_add_col_quad(col_wall_faces, we0t, we0, we1, we1t)

		var ww0 := Vector3(s0.wb_outer.x, foot0, s0.wb_outer.z)
		var ww1 := Vector3(s1.wb_outer.x, foot1, s1.wb_outer.z)
		var ww0t := Vector3(s0.wb_outer.x, ceil0, s0.wb_outer.z)
		var ww1t := Vector3(s1.wb_outer.x, ceil1, s1.wb_outer.z)
		_add_col_quad(col_wall_faces, ww0t, ww1t, ww1, ww0)

		# Center dividing wall collision
		var wm0e := Vector3(s0.med_eb.x, foot0, s0.med_eb.z)
		var wm1e := Vector3(s1.med_eb.x, foot1, s1.med_eb.z)
		var wm0et := Vector3(s0.med_eb.x, ceil0, s0.med_eb.z)
		var wm1et := Vector3(s1.med_eb.x, ceil1, s1.med_eb.z)
		_add_col_quad(col_wall_faces, wm0et, wm1et, wm1e, wm0e)

		var wm0w := Vector3(s0.med_wb.x, foot0, s0.med_wb.z)
		var wm1w := Vector3(s1.med_wb.x, foot1, s1.med_wb.z)
		var wm0wt := Vector3(s0.med_wb.x, ceil0, s0.med_wb.z)
		var wm1wt := Vector3(s1.med_wb.x, ceil1, s1.med_wb.z)
		_add_col_quad(col_wall_faces, wm0wt, wm0w, wm1w, wm1wt)

	# Transverse concrete ceiling ribs & portal reveal liners
	var next_rib_s := 8.0
	for i in stations.size():
		var st_d: Dictionary = stations[i]
		var s_pos := float(st_d.s)
		var is_portal_end := (i == 0 or i == stations.size() - 1)
		if is_portal_end:
			# Portal headwall collar, clearance stripe, highway sign plate & top parapet
			var dir_out: Vector3 = (-st_d.fwd) if i == 0 else st_d.fwd
			var right_v: Vector3 = st_d.right
			var top_y := float(st_d.cap_top_y) + 0.08
			var ceil_y := float(st_d.ceiling_y)
			var mid_p: Vector3 = st_d.mid
			var half_span := mid_p.distance_to(st_d.wb_wall_out)

			# Drip lintel / brow projecting outward over the portal mouth
			_add_box(st_trim,
				Vector3(mid_p.x, ceil_y + 0.42, mid_p.z) + dir_out * 0.45,
				right_v, Vector3.UP, dir_out,
				half_span + 0.25, 0.56, 0.55)

			# Darkened portal reveal liner just inside mouth for natural light transition
			var liner_c: Vector3 = Vector3(mid_p.x, ceil_y - 0.04, mid_p.z) - dir_out * 3.0
			_add_box(st_liner, liner_c, right_v, Vector3.UP, dir_out, half_span - 0.6, 0.06, 3.0)

			# Yellow clearance warning stripe across lintel brow
			_add_box(st_sign_y,
				Vector3(mid_p.x, ceil_y + 0.05, mid_p.z) + dir_out * 1.03,
				right_v, Vector3.UP, dir_out,
				half_span - 0.8, 0.14, 0.05)

			# Overhead green VA-195 portal header panel above each bore entrance
			var bore_eb_p: Vector3 = st_d.eb
			var bore_wb_p: Vector3 = st_d.wb
			for bore_p: Vector3 in [bore_eb_p, bore_wb_p]:
				_add_box(st_sign_g,
					Vector3(bore_p.x, ceil_y + 1.05, bore_p.z) + dir_out * 1.08,
					right_v, Vector3.UP, dir_out,
					3.4, 0.52, 0.08)

			# End-of-lid safety parapet & top rail overlooking open expressway trench
			_add_box(st_trim,
				Vector3(mid_p.x, top_y + PARAPET_HEIGHT * 0.42, mid_p.z) - dir_out * (PARAPET_THICKNESS * 0.5),
				right_v, Vector3.UP, dir_out,
				half_span, PARAPET_HEIGHT * 0.42, PARAPET_THICKNESS * 0.5)
			_add_box(st_rail,
				Vector3(mid_p.x, top_y + PARAPET_HEIGHT + 0.10, mid_p.z) - dir_out * (PARAPET_THICKNESS * 0.5),
				right_v, Vector3.UP, dir_out,
				half_span, 0.05, 0.06)

			# Tapered open-trench approach wingwalls framing the transition into the portal
			var wing_len := WINGWALL_LEN
			for side_info in [
				{"base": st_d.eb_outer, "out": st_d.eb_wall_out},
				{"base": st_d.wb_outer, "out": st_d.wb_wall_out},
			]:
				var w0_in: Vector3 = side_info.base
				var w0_out: Vector3 = side_info.out
				var w1_in: Vector3 = w0_in + dir_out * wing_len
				var w1_out: Vector3 = w0_out + dir_out * wing_len
				var foot_y := float(st_d.road_min_y) - WALL_FOOT_DEPTH
				var end_top_y := float(st_d.road_max_y) + 1.35
				_add_prism_quad(st_walls, w0_out, w0_in, w1_out, w1_in, foot_y, top_y - 0.1, foot_y, end_top_y)

		elif s_pos >= next_rib_s and s_pos < total_len - 4.0:
			next_rib_s = s_pos + RIB_SPACING
			var ceil_y := float(st_d.ceiling_y)
			for bore_p: Vector3 in [st_d.eb, st_d.wb]:
				var rib_c := Vector3(bore_p.x, ceil_y - RIB_DEPTH * 0.5, bore_p.z)
				_add_box(st_soffit, rib_c, st_d.right, Vector3.UP, st_d.fwd,
					ROAD_HALF_W + 1.25, RIB_DEPTH * 0.5, RIB_WIDTH * 0.5)
				rib_count += 1

	# Interior tunnel lighting: emissive ceiling strips + budgeted shadowless OmniLight3D
	var light_s := 3.0
	var next_omni_s := 8.0
	var light_nodes := Node3D.new()
	light_nodes.name = "TunnelLights"
	holder.add_child(light_nodes)

	while light_s <= total_len - 2.0:
		var in_threshold := (light_s <= THRESHOLD_ZONE_M or light_s >= total_len - THRESHOLD_ZONE_M)
		var sample := _sample_station_by_dist(stations, light_s)
		var ceil_y := float(sample.ceiling_y)
		var fwd: Vector3 = sample.fwd
		var right_v: Vector3 = sample.right
		var target_st := st_thresh if in_threshold else st_lights

		for bore_p: Vector3 in [sample.eb, sample.wb]:
			# Dual fixture bars slightly offset from bore centerline
			for side_s: float in [-2.1, 2.1]:
				var fx_pos := Vector3(bore_p.x, ceil_y - 0.12, bore_p.z) + right_v * side_s
				_add_box(target_st, fx_pos, right_v, Vector3.UP, fwd, 0.22, 0.06, 1.45)
				light_strip_count += 1

		if light_s >= next_omni_s:
			next_omni_s = light_s + OMNI_SPACING
			for bore_p: Vector3 in [sample.eb, sample.wb]:
				var omni := OmniLight3D.new()
				omni.position = Vector3(bore_p.x, ceil_y - 0.65, bore_p.z)
				omni.light_color = Color(0.98, 0.92, 0.78) if in_threshold else Color(1.0, 0.87, 0.66)
				omni.light_energy = 2.4 if in_threshold else 1.85
				omni.omni_range = 24.0
				omni.omni_attenuation = 1.55
				omni.shadow_enabled = false # GL Compatibility performance budget
				light_nodes.add_child(omni)
				omni_count += 1

		light_s += THRESHOLD_LIGHT_SPACING if in_threshold else LIGHT_SPACING

	# Surface landscaping above the cap
	if bool(spec.is_kanawha_plaza):
		_build_kanawha_plaza_surface(stations, st_lawn, st_pave, st_water, st_trim, st_trunk, st_fol_a, st_fol_b)
	else:
		_build_east_cap_surface(stations, st_lawn, st_pave, st_trim, st_trunk, st_fol_a, st_fol_b)

	# Commit meshes
	_commit_mesh(holder, "RetainingAndMedianWalls", st_walls, _mat_concrete_wall)
	_commit_mesh(holder, "CeilingSlabAndRibs", st_soffit, _mat_concrete_dark)
	_commit_mesh(holder, "PortalsAndParapets", st_trim, _mat_concrete_trim)
	_commit_mesh(holder, "PortalLiners", st_liner, _mat_portal_liner, false)
	_commit_mesh(holder, "PlazaPaving", st_pave, _mat_plaza_pave)
	_commit_mesh(holder, "PlazaLawn", st_lawn, _mat_lawn, false)
	if not st_water.commit_to_arrays().is_empty():
		_commit_mesh(holder, "KanawhaPool", st_water, _mat_water, false)
	_commit_mesh(holder, "PortalSignsGreen", st_sign_g, _mat_sign_green, false)
	_commit_mesh(holder, "PortalClearanceStripes", st_sign_y, _mat_sign_band, false)
	_commit_mesh(holder, "TunnelLightFixtures", st_lights, _mat_light_strip, false)
	_commit_mesh(holder, "TunnelThresholdFixtures", st_thresh, _mat_light_thresh, false)
	_commit_mesh(holder, "PlazaTreeTrunks", st_trunk, _mat_trunk)
	_commit_mesh(holder, "PlazaTreeCanopiesA", st_fol_a, _mat_foliage_a)
	_commit_mesh(holder, "PlazaTreeCanopiesB", st_fol_b, _mat_foliage_b)
	_commit_mesh(holder, "PortalTopRails", st_rail, _mat_metal_rail, false)

	_add_collision_body(holder, "CapSurfaceCollision", col_top_faces, TERRAIN_MASK)
	_add_collision_body(holder, "TunnelWallCollision", col_wall_faces, GUARDRAIL_MASK)

	var info := {
		"name": str(spec.name),
		"length_m": snappedf(total_len, 0.1),
		"min_clearance_m": snappedf(min_clearance, 0.01),
		"ribs": rib_count,
		"light_strips": light_strip_count,
		"omni_lights": omni_count,
	}
	print("EXPWY_CAP_BUILT ", info)
	return info


func _sample_station_by_dist(stations: Array, s_target: float) -> Dictionary:
	for i in stations.size() - 1:
		var a: Dictionary = stations[i]
		var b: Dictionary = stations[i + 1]
		if s_target >= float(a.s) and s_target <= float(b.s):
			var span := maxf(float(b.s) - float(a.s), 0.001)
			var f := (s_target - float(a.s)) / span
			return {
				"eb": (a.eb as Vector3).lerp(b.eb as Vector3, f),
				"wb": (a.wb as Vector3).lerp(b.wb as Vector3, f),
				"mid": (a.mid as Vector3).lerp(b.mid as Vector3, f),
				"fwd": (a.fwd as Vector3).lerp(b.fwd as Vector3, f).normalized(),
				"right": (a.right as Vector3).lerp(b.right as Vector3, f).normalized(),
				"ceiling_y": lerpf(float(a.ceiling_y), float(b.ceiling_y), f),
				"cap_top_y": lerpf(float(a.cap_top_y), float(b.cap_top_y), f),
			}
	return stations[-1]


func _build_kanawha_plaza_surface(stations: Array, st_lawn: SurfaceTool, st_pave: SurfaceTool,
		st_water: SurfaceTool, st_trim: SurfaceTool, st_trunk: SurfaceTool,
		st_fol_a: SurfaceTool, st_fol_b: SurfaceTool) -> void:
	# Lawn beds flanking a central concrete plaza promenade + sunken reflecting pool hint
	var mid_idx := stations.size() / 2
	for i in stations.size() - 1:
		var s0: Dictionary = stations[i]
		var s1: Dictionary = stations[i + 1]
		var top0 := float(s0.cap_top_y) + 0.08
		var top1 := float(s1.cap_top_y) + 0.08
		# NW and SE lawn strips
		var nw_a0: Vector3 = s0.eb_wall_out + s0.right * 1.4
		var nw_b0: Vector3 = s0.eb_wall_out + s0.right * 7.8
		var nw_a1: Vector3 = s1.eb_wall_out + s1.right * 1.4
		var nw_b1: Vector3 = s1.eb_wall_out + s1.right * 7.8
		_add_prism_quad(st_lawn, nw_a0, nw_b0, nw_a1, nw_b1, top0, top0 + 0.14, top1, top1 + 0.14)

		var se_a0: Vector3 = s0.wb_wall_out - s0.right * 7.8
		var se_b0: Vector3 = s0.wb_wall_out - s0.right * 1.4
		var se_a1: Vector3 = s1.wb_wall_out - s1.right * 7.8
		var se_b1: Vector3 = s1.wb_wall_out - s1.right * 1.4
		_add_prism_quad(st_lawn, se_a0, se_b0, se_a1, se_b1, top0, top0 + 0.14, top1, top1 + 0.14)

	# Central Kanawha Plaza reflecting pool coping & shallow water sheet (low-poly hint)
	var pool_s: Dictionary = stations[mid_idx]
	var pool_top := float(pool_s.cap_top_y) + 0.08
	var p_mid: Vector3 = pool_s.mid
	var p_fwd: Vector3 = pool_s.fwd
	var p_right: Vector3 = pool_s.right
	_add_box(st_trim, Vector3(p_mid.x, pool_top + 0.22, p_mid.z), p_right, Vector3.UP, p_fwd, 4.6, 0.22, 8.8)
	_add_box(st_water, Vector3(p_mid.x, pool_top + 0.45, p_mid.z), p_right, Vector3.UP, p_fwd, 4.0, 0.04, 8.2)

	# Crosswalk promenade pavers framing the pool
	_add_box(st_pave, Vector3(p_mid.x, pool_top + 0.06, p_mid.z), p_right, Vector3.UP, p_fwd, 11.2, 0.06, 11.4)

	# Bosques of simplified low-poly trees along both lawn edges
	for i in range(1, stations.size() - 1):
		var sd: Dictionary = stations[i]
		var top_y := float(sd.cap_top_y) + 0.22
		if i == mid_idx:
			continue
		var nw_tree: Vector3 = sd.eb_wall_out + sd.right * (3.6 + float(i % 2) * 1.2)
		var se_tree: Vector3 = sd.wb_wall_out - sd.right * (3.6 + float((i + 1) % 2) * 1.2)
		var target_fol := st_fol_a if (i % 2 == 0) else st_fol_b
		_add_tree(st_trunk, target_fol, Vector3(nw_tree.x, top_y, nw_tree.z), 0.92 + 0.08 * float(i % 3), i % 2)
		_add_tree(st_trunk, st_fol_b if (i % 2 == 0) else st_fol_a, Vector3(se_tree.x, top_y, se_tree.z), 0.88 + 0.1 * float((i + 1) % 3), (i + 1) % 2)


func _build_east_cap_surface(stations: Array, st_lawn: SurfaceTool, _st_pave: SurfaceTool,
		st_trim: SurfaceTool, st_trunk: SurfaceTool,
		st_fol_a: SurfaceTool, st_fol_b: SurfaceTool) -> void:
	# Clean paved terrace with landscaped planter strips and low trees between S. 9th and S. 10th St
	for i in stations.size() - 1:
		var s0: Dictionary = stations[i]
		var s1: Dictionary = stations[i + 1]
		var top0 := float(s0.cap_top_y) + 0.08
		var top1 := float(s1.cap_top_y) + 0.08
		var a0: Vector3 = s0.eb_wall_out + s0.right * 1.8
		var b0: Vector3 = s0.eb_wall_out + s0.right * 6.2
		var a1: Vector3 = s1.eb_wall_out + s1.right * 1.8
		var b1: Vector3 = s1.eb_wall_out + s1.right * 6.2
		_add_prism_quad(st_lawn, a0, b0, a1, b1, top0, top0 + 0.16, top1, top1 + 0.16)

		var c0: Vector3 = s0.wb_wall_out - s0.right * 6.2
		var d0: Vector3 = s0.wb_wall_out - s0.right * 1.8
		var c1: Vector3 = s1.wb_wall_out - s1.right * 6.2
		var d1: Vector3 = s1.wb_wall_out - s1.right * 1.8
		_add_prism_quad(st_lawn, c0, d0, c1, d1, top0, top0 + 0.16, top1, top1 + 0.16)

	for i in range(1, stations.size() - 1, 2):
		var sd: Dictionary = stations[i]
		var top_y := float(sd.cap_top_y) + 0.24
		var p_nw: Vector3 = sd.eb_wall_out + sd.right * 4.0
		var p_se: Vector3 = sd.wb_wall_out - sd.right * 4.0
		# Low concrete planter curbs
		_add_box(st_trim, Vector3(p_nw.x, top_y, p_nw.z), sd.right, Vector3.UP, sd.fwd, 1.4, 0.22, 1.4)
		_add_box(st_trim, Vector3(p_se.x, top_y, p_se.z), sd.right, Vector3.UP, sd.fwd, 1.4, 0.22, 1.4)
		_add_tree(st_trunk, st_fol_a if (i % 4 == 1) else st_fol_b, Vector3(p_nw.x, top_y + 0.18, p_nw.z), 0.78, 0)
		_add_tree(st_trunk, st_fol_b if (i % 4 == 1) else st_fol_a, Vector3(p_se.x, top_y + 0.18, p_se.z), 0.82, 1)


func build_all() -> Dictionary:
	NETWORK.load_network()
	_init_materials()
	_clear_children_immediately()
	var built: Array = []
	var total_len := 0.0
	var total_omnis := 0
	var min_clear := 999.0
	for spec: Dictionary in CAPS:
		var info := _build_cap(spec)
		if not info.is_empty():
			built.append(info)
			total_len += float(info.length_m)
			total_omnis += int(info.omni_lights)
			min_clear = minf(min_clear, float(info.min_clearance_m))
	stats = {
		"caps_built": built.size(),
		"total_length_m": snappedf(total_len, 0.1),
		"total_omni_lights": total_omnis,
		"min_clearance_m": snappedf(min_clear, 0.01) if min_clear < 900.0 else -1.0,
		"caps": built,
	}
	print("EXPWY_CAP_STATS ", stats)
	return stats
