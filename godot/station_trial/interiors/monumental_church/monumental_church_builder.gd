class_name MonumentalChurchBuilder
extends RefCounted
## Parametric architectural builder for Monumental Church
## (1224 East Broad Street, Richmond, VA 23219 — Architect: Robert Mills, 1812-1814).
##
## Grounding:
##   - Measured GIS Footprint: ID 224530979 (vcu_health_campus_buildings.json,
##     area 735.6 m^2, h 14.0 m, y_avg 39.05 m, 21 vertices).
##   - HABS VA-1241 Report (va1448data.pdf, Call No. HABS VA,44-RICH,24-, 1989).
##
## Coordinate Convention (Local Meters, Right-Handed, det=+1):
##   - Origin (0, 0, 0): Midpoint of SW funerary portico front edge at grade.
##   - -Z: Outward SW toward East Broad Street.
##   - +Z: Inward NE through funerary portico -> rotunda -> apse / sacristy tower.
##   - +X: NW (toward NW entrance block).
##   - -X: SE (toward SE entrance block).
##   - +Y: Up (grade = 0.0, main floor = 0.45 m, gallery = 4.65 m, eave = 11.00 m).
##
## Reuses Wickham House's SurfaceTool -> ArrayMesh batching pattern (grouped by
## material + shadow_casting flag) for GL Compatibility / Intel Arc 140V.

# --- GIS Anchor (ID 224530979) ---
const GIS_ID := 224530979
const GIS_ORIGIN_WORLD := Vector3(-728.475, 39.05, -824.360)  # Midpoint of edge 9->10
const GIS_EDGE_UX := -0.7693  # Local +X points NW (-edge 9->10) for right-handed basis
const GIS_EDGE_UZ := -0.6389
const GIS_IN_X := 0.6389      # Local +Z points NE (inward toward apse)
const GIS_IN_Z := -0.7693

# --- Measured / Reconciled Primary Dimensions ---
const GRADE_Y := 0.0
const FLOOR_Y := 0.45
const WAINSCOT_TOP_Y := 1.75
const STRING_1F_Y := 5.25
const GAL_Y := 4.65
const GAL_SOFFIT_Y := 4.35
const EAVE_Y := 11.00

# Octagonal Rotunda (GIS flat-to-flat ~21.34m = 70'-0"; HABS text notes ~35' radius/side ambiguity)
const ROT_C := Vector3(0.0, 0.0, 21.30)
const ROT_APOTHEM := 10.67     # Outer flat-to-flat / 2 (21.34m total)
const WALL_T := 0.61           # 2'-0" load-bearing brick foundation/walls (HABS VA-1241)
const ROT_IN_APOTHEM := ROT_APOTHEM - WALL_T  # 10.06 m
const ROT_R_OUT := 11.549      # ROT_APOTHEM / cos(PI/8)
const ROT_R_IN := 10.889       # ROT_IN_APOTHEM / cos(PI/8)
const SIDE_OUT := 8.839        # 2 * ROT_APOTHEM * tan(PI/8)
const SIDE_IN := 8.334         # 2 * ROT_IN_APOTHEM * tan(PI/8)

# SW Funerary Portico (Aquia Creek sandstone, Broad St front)
const PORTICO_HALF_W := 5.45   # 10.90m total (GIS edge 9->10 = 11.74m incl. eaves/steps)
const PORTICO_Z_FRONT := 0.0
const PORTICO_Z_BACK := 10.63
const PORTICO_ENTAB_BOT := 6.65
const PORTICO_ENTAB_TOP := 7.90
const PORTICO_PEAK_Y := 10.35

# NW & SE Entrance Blocks (2-story stuccoed brick + flat-roof paired-Doric porches)
const SIDE_BLK_X_IN := 10.67
const SIDE_BLK_X_OUT := 15.10
const SIDE_BLK_HALF_Z := 4.70  # 9.40m wide along Z
const SIDE_BLK_H := 10.55
const SIDE_PORCH_DEPTH := 2.45

# NE Sacristy Tower (3-story + belfry)
const SAC_HALF_W := 5.45
const SAC_Z_IN := 31.97
const SAC_Z_OUT := 39.77
const SAC_EAVE_Y := 13.80
const SAC_PEAK_Y := 16.40

# Dome & 10-Facet Cupola
const DOME_BASE_Y := 11.00
const DOME_TOP_Y := 15.55
const DOME_OUT_R := 10.55
const DOME_RING_R := 2.45
const CUPOLA_BASE_Y := 15.20
const CUPOLA_TOP_Y := 18.25
const CUPOLA_FINIAL_Y := 20.60
const CUPOLA_R := 2.55
const CUPOLA_SIDES := 10

# Apse / Pulpit
const APSE_HALF_W := 3.65
const APSE_Z_BACK := 35.80
const PULPIT_Y := 1.65

# Gallery
const GAL_DEPTH := 2.55
const GAL_IN_APOTHEM := ROT_IN_APOTHEM - GAL_DEPTH  # 7.51 m
const GAL_IN_R := 8.129  # GAL_IN_APOTHEM / cos(PI/8)

# --- Static Resource Cache (Cold vs Warm Attach) ---
static var _shared_mats: Dictionary = {}
static var _batch_cache: Dictionary = {}  # key -> {batches: Array, colliders: Array, stats: Dictionary}

# --- Batching State ---
var _use_batching := true
var _root: Node3D
var _arch_root: Node3D
var _col_body: StaticBody3D
var _lights_root: Node3D
var _mats: Dictionary = {}
var _batches: Dictionary = {}   # key -> {mat, shadow, st}
var _unbatched_count := 0
var _batched_draw_count := 0
var _tri_count := 0
var _collision_shapes := 0
var _omni_count := 0


static func world_transform() -> Transform3D:
	var bx := Vector3(GIS_EDGE_UX, 0.0, GIS_EDGE_UZ).normalized()
	var by := Vector3.UP
	var bz := Vector3(GIS_IN_X, 0.0, GIS_IN_Z).normalized()
	return Transform3D(Basis(bx, by, bz), GIS_ORIGIN_WORLD)


static func clear_static_cache() -> void:
	_batch_cache.clear()
	_shared_mats.clear()


func build_into(parent: Node3D, include_streetscape: bool = true, use_batching: bool = true) -> Dictionary:
	_use_batching = use_batching
	_root = parent
	_batches.clear()
	_unbatched_count = 0
	_batched_draw_count = 0
	_tri_count = 0
	_collision_shapes = 0
	_omni_count = 0

	var t_mats0 := Time.get_ticks_usec()
	_init_materials()
	var mats_ms := (Time.get_ticks_usec() - t_mats0) / 1000.0

	_arch_root = Node3D.new()
	_arch_root.name = "MonumentalChurchArchitecture"
	parent.add_child(_arch_root)

	_col_body = StaticBody3D.new()
	_col_body.name = "MonumentalChurchCollision"
	_col_body.collision_layer = 1 | 8  # Solid + PAVEMENT_LAYER so Wilson's step_up() climbs steps
	_col_body.collision_mask = 0
	parent.add_child(_col_body)

	_lights_root = Node3D.new()
	_lights_root.name = "MonumentalChurchLights"
	parent.add_child(_lights_root)

	var cache_key := "st_%s" % str(include_streetscape)
	if _use_batching and _batch_cache.has(cache_key):
		var t_warm0 := Time.get_ticks_usec()
		var cached: Dictionary = _batch_cache[cache_key]
		for b_entry: Dictionary in cached["batches"]:
			var mi := MeshInstance3D.new()
			mi.name = String(b_entry["name"])
			mi.mesh = b_entry["mesh"] as Mesh
			mi.material_override = b_entry["mat"] as Material
			mi.cast_shadow = int(b_entry["shadow_mode"]) as GeometryInstance3D.ShadowCastingSetting
			_arch_root.add_child(mi)
		for c_entry: Dictionary in cached["colliders"]:
			var cs := CollisionShape3D.new()
			cs.shape = c_entry["shape"] as Shape3D
			cs.transform = c_entry["transform"] as Transform3D
			_col_body.add_child(cs)
		_build_lights()
		var flush_ms := (Time.get_ticks_usec() - t_warm0) / 1000.0
		var cs_stats: Dictionary = cached["stats"]
		return {
			"gis_id": GIS_ID,
			"batched": true,
			"mesh_cached": true,
			"draw_meshes": int(cs_stats["draw_meshes"]),
			"logical_primitives": int(cs_stats["logical_primitives"]),
			"triangles": int(cs_stats["triangles"]),
			"collision_shapes": int(cs_stats["collision_shapes"]),
			"omni_lights": _omni_count,
			"shadowed_omnis": 0,
			"mats_ms": mats_ms,
			"build_ms": 0.0,
			"flush_ms": flush_ms,
		}

	var t_build0 := Time.get_ticks_usec()
	if include_streetscape:
		_build_streetscape()

	_build_octagonal_rotunda()
	_build_funerary_portico()
	_build_side_entrance_block(1.0, "NW")
	_build_side_entrance_block(-1.0, "SE")
	_build_sacristy_tower_and_apse()
	_build_dome_and_cupola()
	_build_gallery()
	_build_pews_and_floor_grills()
	_build_lights()
	var build_ms := (Time.get_ticks_usec() - t_build0) / 1000.0

	var t_flush0 := Time.get_ticks_usec()
	if _use_batching:
		_flush_batches()
	var flush_ms := (Time.get_ticks_usec() - t_flush0) / 1000.0

	var stats := {
		"gis_id": GIS_ID,
		"batched": _use_batching,
		"mesh_cached": false,
		"draw_meshes": _batched_draw_count if _use_batching else _unbatched_count,
		"logical_primitives": _unbatched_count,
		"triangles": _tri_count,
		"collision_shapes": _collision_shapes,
		"omni_lights": _omni_count,
		"shadowed_omnis": 0,
		"mats_ms": mats_ms,
		"build_ms": build_ms,
		"flush_ms": flush_ms,
	}

	if _use_batching:
		var cached_batches: Array = []
		for ch in _arch_root.get_children():
			if ch is MeshInstance3D:
				var mi := ch as MeshInstance3D
				cached_batches.append({
					"name": mi.name,
					"mesh": mi.mesh,
					"mat": mi.material_override,
					"shadow_mode": int(mi.cast_shadow),
				})
		var cached_colliders: Array = []
		for ch in _col_body.get_children():
			if ch is CollisionShape3D:
				var cs := ch as CollisionShape3D
				cached_colliders.append({
					"shape": cs.shape,
					"transform": cs.transform,
				})
		_batch_cache[cache_key] = {
			"batches": cached_batches,
			"colliders": cached_colliders,
			"stats": stats.duplicate(),
		}

	return stats


func _init_materials() -> void:
	if not _shared_mats.is_empty():
		_mats = _shared_mats
		return
	_mats["stucco_ext"] = _make_mat("stucco_ext", Color("d8ceb9"), 0.86)
	_mats["stucco_trim"] = _make_mat("stucco_trim", Color("e4ddd0"), 0.80)
	_mats["aquia_stone"] = _make_mat("aquia_stone", Color("9c9385"), 0.84)
	_mats["stone_dark"] = _make_mat("stone_dark", Color("736d64"), 0.88)
	_mats["brick_base"] = _make_mat("brick_base", Color("7a4c3e"), 0.90)
	_mats["copper_roof"] = _make_mat("copper_roof", Color("5c7a6b"), 0.56, 0.32)
	_mats["copper_dark"] = _make_mat("copper_dark", Color("465c51"), 0.62, 0.35)
	_mats["gold_finial"] = _make_mat("gold_finial", Color("c9a452"), 0.34, 0.72)
	_mats["plaster_int"] = _make_mat("plaster_int", Color("eee9dd"), 0.85)
	_mats["plaster_dome"] = _make_mat("plaster_dome", Color("e7e1d3"), 0.88)
	_mats["wainscot"] = _make_mat("wainscot", Color("e2dcd0"), 0.68)
	_mats["wood_floor"] = _make_mat("wood_floor", Color("7a5838"), 0.72)
	_mats["mahogany"] = _make_mat("mahogany", Color("522d1f"), 0.42)
	_mats["door_wood"] = _make_mat("door_wood", Color("3f2e24"), 0.56)
	_mats["green_marble"] = _make_mat("green_marble", Color("2d5a47"), 0.28, 0.08)
	_mats["velvet_red"] = _make_mat("velvet_red", Color("7c2426"), 0.88)
	_mats["marble_white"] = _make_mat("marble_white", Color("e6e2da"), 0.32)
	_mats["iron_black"] = _make_mat("iron_black", Color("222427"), 0.45, 0.65)
	_mats["window_clear"] = _make_glass_mat("window_clear", Color(0.76, 0.84, 0.90, 0.42))
	_mats["window_stained"] = _make_glass_mat("window_stained", Color(0.72, 0.64, 0.48, 0.52))
	_mats["window_cupola"] = _make_emissive_mat("window_cupola", Color("e8edf2"), Color("d8e3ec"), 0.35)
	_mats["louver_dark"] = _make_mat("louver_dark", Color("3a3936"), 0.82)
	_mats["lawn"] = _make_mat("lawn", Color("5b7347"), 0.95)
	_mats["sidewalk"] = _make_mat("sidewalk", Color("b2aea4"), 0.90)
	_mats["asphalt"] = _make_mat("asphalt", Color("3b3d40"), 0.92)
	_shared_mats = _mats


func _make_mat(mat_name: String, col: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _make_glass_mat(mat_name: String, col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = col
	m.roughness = 0.14
	m.metallic = 0.08
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_emissive_mat(mat_name: String, col: Color, emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = col
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# --- Geometry Submission Helpers ---

func _get_st(mat_key: String, cast_shadow: bool) -> SurfaceTool:
	var key := "%s|%d" % [mat_key, 1 if cast_shadow else 0]
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {"mat": _mats[mat_key], "shadow": cast_shadow, "st": st, "name": key}
	return _batches[key]["st"] as SurfaceTool


func _submit_mesh(mesh: Mesh, xf: Transform3D, mat_key: String, cast_shadow: bool = true) -> void:
	_unbatched_count += 1
	var faces := mesh.get_faces()
	_tri_count += faces.size() / 3
	if not _use_batching:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _mats[mat_key]
		mi.transform = xf
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arch_root.add_child(mi)
		return
	var st := _get_st(mat_key, cast_shadow)
	var mdt := MeshDataTool.new()
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
	if mdt.create_from_surface(arr_mesh, 0) == OK:
		var normal_basis := xf.basis.inverse().transposed()
		for i in mdt.get_face_count():
			for k in 3:
				var vi := mdt.get_face_vertex(i, k)
				var v := xf * mdt.get_vertex(vi)
				var n := (normal_basis * mdt.get_vertex_normal(vi)).normalized()
				st.set_normal(n)
				st.add_vertex(v)


func _flush_batches() -> void:
	for key: String in _batches:
		var entry: Dictionary = _batches[key]
		var st := entry["st"] as SurfaceTool
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_%s" % key.replace("|", "_sh")
		mi.mesh = mesh
		mi.material_override = entry["mat"] as Material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(entry["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arch_root.add_child(mi)
		_batched_draw_count += 1


func _box(sz: Vector3, pos: Vector3, mat_key: String, rot_y: float = 0.0, cast_shadow: bool = true, collide: bool = false) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, rot_y, 0.0)), pos)
	_submit_mesh(bm, xf, mat_key, cast_shadow)
	if collide:
		_col_box(sz, pos, rot_y)


func _box_xf(sz: Vector3, xf: Transform3D, mat_key: String, cast_shadow: bool = true, collide: bool = false) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	_submit_mesh(bm, xf, mat_key, cast_shadow)
	if collide:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = sz
		cs.shape = shape
		cs.transform = xf
		_col_body.add_child(cs)
		_collision_shapes += 1


func _cyl(rt: float, rb: float, h: float, pos: Vector3, mat_key: String, segs: int = 12, cast_shadow: bool = true, collide: bool = false, rot_euler: Vector3 = Vector3.ZERO) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var xf := Transform3D(Basis.from_euler(rot_euler), pos)
	_submit_mesh(cm, xf, mat_key, cast_shadow)
	if collide:
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = maxf(rt, rb)
		shape.height = h
		cs.shape = shape
		cs.transform = xf
		_col_body.add_child(cs)
		_collision_shapes += 1


func _col_box(sz: Vector3, pos: Vector3, rot_y: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = sz
	cs.shape = shape
	cs.transform = Transform3D(Basis.from_euler(Vector3(0.0, rot_y, 0.0)), pos)
	_col_body.add_child(cs)
	_collision_shapes += 1


func _add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, mat_key: String, cast_shadow: bool = true) -> void:
	var n := (b - a).cross(c - a).normalized()
	_add_tri(a, b, c, n, mat_key, cast_shadow)
	_add_tri(a, c, d, n, mat_key, cast_shadow)


func _add_tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, mat_key: String, cast_shadow: bool = true) -> void:
	_tri_count += 1
	_unbatched_count += 1
	if _use_batching:
		var st := _get_st(mat_key, cast_shadow)
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(b)
		st.set_normal(n)
		st.add_vertex(c)
	else:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(b)
		st.set_normal(n)
		st.add_vertex(c)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = _mats[mat_key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arch_root.add_child(mi)


func _col_ramp(p_low: Vector3, p_high: Vector3, width: float, thickness: float = 0.25) -> void:
	var diff := p_high - p_low
	var length := diff.length()
	var mid := (p_low + p_high) * 0.5
	var dir := diff.normalized()
	var right := dir.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	var up := right.cross(dir).normalized()
	var xf := Transform3D(Basis(right, up, -dir), mid - up * (thickness * 0.5))
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, thickness, length)
	cs.shape = shape
	cs.transform = xf
	_col_body.add_child(cs)
	_collision_shapes += 1


# --- Streetscape (standalone context only; stripped when mounted in city) ---

func _build_streetscape() -> void:
	# Lawn plot matching historic 94'-1" x 135'-2" lot with margin
	_box(Vector3(64.0, 0.2, 68.0), Vector3(0.0, -0.10, 20.0), "lawn", 0.0, false, true)
	# East Broad Street sidewalk & roadway in front of SW portico (-Z)
	_box(Vector3(64.0, 0.06, 4.2), Vector3(0.0, 0.01, -2.5), "sidewalk", 0.0, false, false)
	_box(Vector3(64.0, 0.04, 12.0), Vector3(0.0, -0.02, -10.6), "asphalt", 0.0, false, false)
	# Stone walkways to NW & SE entrance porches
	_box(Vector3(7.0, 0.05, 3.2), Vector3(19.5, 0.01, 21.3), "sidewalk", 0.0, false, false)
	_box(Vector3(7.0, 0.05, 3.2), Vector3(-19.5, 0.01, 21.3), "sidewalk", 0.0, false, false)


# --- Octagonal Rotunda ---

func _build_octagonal_rotunda() -> void:
	# Octagon floor slab (wood interior + stone foundation apron)
	_cyl(ROT_R_OUT + 0.12, ROT_R_OUT + 0.18, FLOOR_Y, ROT_C + Vector3(0.0, FLOOR_Y * 0.5, 0.0), "stone_dark", 8, true, true, Vector3(0.0, PI / 8.0, 0.0))
	_cyl(ROT_R_IN + 0.3, ROT_R_IN + 0.3, 0.04, ROT_C + Vector3(0.0, FLOOR_Y + 0.005, 0.0), "wood_floor", 8, false, false, Vector3(0.0, PI / 8.0, 0.0))

	# 8 faces: i=0 (+Z apse), 1 (NW-NE), 2 (+X NW block), 3 (NW-SW), 4 (-Z SW portico), 5 (SE-SW), 6 (-X SE block), 7 (SE-NE)
	for i in 8:
		var ang := i * PI * 0.25
		var n := Vector3(sin(ang), 0.0, cos(ang))
		var t := Vector3(cos(ang), 0.0, -sin(ang))
		var face_mid := ROT_C + n * (ROT_APOTHEM - WALL_T * 0.5)
		var rot_y := ang

		# Exterior watertable, stringcourses & entablature cornice
		_box(Vector3(SIDE_OUT + 0.32, 0.90, 0.14), ROT_C + n * (ROT_APOTHEM + 0.04) + Vector3(0.0, 0.45, 0.0), "aquia_stone", rot_y, true, false)
		_box(Vector3(SIDE_OUT + 0.36, 0.24, 0.18), ROT_C + n * (ROT_APOTHEM + 0.05) + Vector3(0.0, STRING_1F_Y, 0.0), "stucco_trim", rot_y, true, false)
		_box(Vector3(SIDE_OUT + 0.50, 0.55, 0.30), ROT_C + n * (ROT_APOTHEM + 0.10) + Vector3(0.0, EAVE_Y - 0.25, 0.0), "stucco_trim", rot_y, true, false)

		if i == 0:
			# NE face: wide open chancel/apse arch screened by green Ionic columns
			_build_face_with_opening(face_mid, rot_y, APSE_HALF_W * 2.0, 8.65, FLOOR_Y, false, "plaster_int", "stucco_ext")
		elif i == 4:
			# SW face: funerary portico main doorway (2.30m x 3.55m, clear headroom) + upper window
			_build_face_with_opening(face_mid, rot_y, 2.30, 3.55, FLOOR_Y, true, "plaster_int", "stucco_ext")
			# Upper balcony window behind portico roof
			_box(Vector3(2.8, 2.1, 0.12), ROT_C + n * (ROT_IN_APOTHEM + 0.12) + Vector3(0.0, 7.35, 0.0), "window_stained", rot_y, false, false)
		elif i == 2 or i == 6:
			# NW / SE entrance block connection: wide foyer doorway (2.40m x 3.40m)
			_build_face_with_opening(face_mid, rot_y, 2.40, 3.40, FLOOR_Y, false, "plaster_int", "stucco_ext")
			# Gallery-level stair entry doorway (2.00m x 2.75m) so Wilson enters gallery from curved stairs
			_build_upper_opening_panel(face_mid, rot_y, 2.00, 2.75, GAL_Y)
		else:
			# Diagonal window faces (1, 3, 5, 7) with tripartite sash windows on 1F & 2F
			var stained := (i != 1)
			_build_diagonal_window_face(face_mid, n, t, rot_y, stained)

		# Corner vertical pilaster-strip seam on exterior
		var corner_ang := ang + PI * 0.125
		var corner_pos := ROT_C + Vector3(sin(corner_ang), 0.0, cos(corner_ang)) * (ROT_R_OUT + 0.02)
		_box(Vector3(0.32, EAVE_Y, 0.32), corner_pos + Vector3(0.0, EAVE_Y * 0.5, 0.0), "stucco_trim", corner_ang, true, false)

	# Flat-seam copper roof deck around base of saucer dome
	_cyl(ROT_R_OUT + 0.35, ROT_R_OUT + 0.45, 0.28, ROT_C + Vector3(0.0, EAVE_Y + 0.14, 0.0), "copper_dark", 8, true, false, Vector3(0.0, PI / 8.0, 0.0))


func _build_face_with_opening(face_mid: Vector3, rot_y: float, open_w: float, open_h: float, base_y: float, has_double_doors: bool, int_mat: String, ext_mat: String) -> void:
	var n := Vector3(sin(rot_y), 0.0, cos(rot_y))
	var t := Vector3(cos(rot_y), 0.0, -sin(rot_y))
	var side_w := (SIDE_OUT - open_w) * 0.5
	var top_y := base_y + open_h
	var header_h := EAVE_Y - top_y

	# Left & Right full-height piers
	for s: float in [-1.0, 1.0]:
		var px := t * s * (open_w * 0.5 + side_w * 0.5)
		_box(Vector3(side_w + 0.16, EAVE_Y - FLOOR_Y, WALL_T), face_mid + px + Vector3(0.0, (EAVE_Y + FLOOR_Y) * 0.5, 0.0), ext_mat, rot_y, true, true)
		# Interior wainscoting panel
		_box(Vector3(side_w - 0.10, WAINSCOT_TOP_Y - FLOOR_Y, 0.06), face_mid + px - n * (WALL_T * 0.5 + 0.02) + Vector3(0.0, (WAINSCOT_TOP_Y + FLOOR_Y) * 0.5, 0.0), "wainscot", rot_y, false, false)

	# Header wall above opening
	if header_h > 0.05:
		_box(Vector3(open_w + 0.20, header_h, WALL_T), face_mid + Vector3(0.0, top_y + header_h * 0.5, 0.0), int_mat, rot_y, true, true)

	# Door frame trim & propped-open double wood doors
	if has_double_doors:
		for s: float in [-1.0, 1.0]:
			_box(Vector3(0.16, open_h, 0.14), face_mid + t * s * (open_w * 0.5 + 0.06) + Vector3(0.0, base_y + open_h * 0.5, 0.0), "stucco_trim", rot_y, true, false)
			# Door leaf swung inward 82 deg so player walks right through
			var hinge := face_mid + t * s * (open_w * 0.48) - n * (WALL_T * 0.35) + Vector3(0.0, base_y + 1.32, 0.0)
			var leaf_w := open_w * 0.47
			var leaf_rot := rot_y + s * deg_to_rad(82.0)
			var leaf_pos := hinge - n * (leaf_w * 0.48) + t * (-s * 0.06)
			_box(Vector3(leaf_w, 2.64, 0.07), leaf_pos, "door_wood", leaf_rot, true, false)
		# 4-panel transom above door
		_box(Vector3(open_w, 0.72, 0.08), face_mid + Vector3(0.0, base_y + 3.05, 0.0), "window_clear", rot_y, false, false)
		_box(Vector3(open_w + 0.28, 0.14, 0.18), face_mid + Vector3(0.0, base_y + 2.68, 0.0), "stucco_trim", rot_y, true, false)


func _build_upper_opening_panel(face_mid: Vector3, rot_y: float, open_w: float, open_h: float, base_y: float) -> void:
	# Replaces the solid header above NW/SE 1F foyer door conceptually by adding crisp jamb trim at gallery level
	var n := Vector3(sin(rot_y), 0.0, cos(rot_y))
	var t := Vector3(cos(rot_y), 0.0, -sin(rot_y))
	for s: float in [-1.0, 1.0]:
		_box(Vector3(0.14, open_h, WALL_T + 0.06), face_mid + t * s * (open_w * 0.5 + 0.07) + Vector3(0.0, base_y + open_h * 0.5, 0.0), "wainscot", rot_y, false, false)
	_box(Vector3(open_w + 0.28, 0.16, WALL_T + 0.08), face_mid + Vector3(0.0, base_y + open_h + 0.08, 0.0), "wainscot", rot_y, false, false)
	_box(Vector3(open_w, open_h, 0.06), face_mid - n * (WALL_T * 0.42) + Vector3(0.0, base_y + open_h * 0.5, 0.0), "door_wood", rot_y, false, false)


func _build_diagonal_window_face(face_mid: Vector3, n: Vector3, t: Vector3, rot_y: float, stained: bool) -> void:
	var glass_mat := "window_stained" if stained else "window_clear"
	# Solid masonry wall + interior plaster finish
	_box(Vector3(SIDE_OUT + 0.22, EAVE_Y - FLOOR_Y, WALL_T), face_mid + Vector3(0.0, (EAVE_Y + FLOOR_Y) * 0.5, 0.0), "stucco_ext", rot_y, true, true)
	_box(Vector3(SIDE_IN + 0.04, EAVE_Y - WAINSCOT_TOP_Y, 0.05), face_mid - n * (WALL_T * 0.5 + 0.02) + Vector3(0.0, (EAVE_Y + WAINSCOT_TOP_Y) * 0.5, 0.0), "plaster_int", rot_y, false, false)
	_box(Vector3(SIDE_IN + 0.04, WAINSCOT_TOP_Y - FLOOR_Y, 0.06), face_mid - n * (WALL_T * 0.5 + 0.02) + Vector3(0.0, (WAINSCOT_TOP_Y + FLOOR_Y) * 0.5, 0.0), "wainscot", rot_y, false, false)

	# 1F Tripartite Window (central 20/20 flanked by 8/8) + pedimental stone lintel
	var w1_y := 2.95
	var w1_h := 3.10
	for s: float in [-1.0, 1.0]:
		var sx := t * s * 1.48
		# Exterior & interior sidelight glass
		_box(Vector3(0.76, w1_h - 0.12, WALL_T + 0.05), face_mid + sx + Vector3(0.0, w1_y, 0.0), glass_mat, rot_y, false, false)
		# Mullion between center & sidelight
		_box(Vector3(0.14, w1_h, WALL_T + 0.12), face_mid + t * s * 1.02 + Vector3(0.0, w1_y, 0.0), "stucco_trim", rot_y, true, false)
	_box(Vector3(1.88, w1_h, WALL_T + 0.05), face_mid + Vector3(0.0, w1_y, 0.0), glass_mat, rot_y, false, false)
	# Meeting rail & muntin hint
	_box(Vector3(3.78, 0.09, WALL_T + 0.11), face_mid + Vector3(0.0, w1_y, 0.0), "stucco_trim", rot_y, false, false)
	# Simplified pedimental lintel with acroteria (exterior)
	_box(Vector3(4.18, 0.24, 0.24), face_mid + n * (WALL_T * 0.5 + 0.08) + Vector3(0.0, w1_y + w1_h * 0.5 + 0.14, 0.0), "aquia_stone", rot_y, true, false)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(0.26, 0.34, 0.24), face_mid + n * (WALL_T * 0.5 + 0.08) + t * s * 1.96 + Vector3(0.0, w1_y + w1_h * 0.5 + 0.32, 0.0), "aquia_stone", rot_y, true, false)
	# Interior wood window seat
	_box(Vector3(3.85, 0.10, 0.52), face_mid - n * (WALL_T * 0.5 + 0.26) + Vector3(0.0, FLOOR_Y + 0.52, 0.0), "mahogany", rot_y, false, false)

	# 2F Balcony Tripartite Window (central 10/10 flanked by 4/4)
	var w2_y := 7.60
	var w2_h := 2.25
	_box(Vector3(1.82, w2_h, WALL_T + 0.05), face_mid + Vector3(0.0, w2_y, 0.0), glass_mat, rot_y, false, false)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(0.74, w2_h - 0.10, WALL_T + 0.05), face_mid + t * s * 1.44 + Vector3(0.0, w2_y, 0.0), glass_mat, rot_y, false, false)
		_box(Vector3(0.14, w2_h, WALL_T + 0.12), face_mid + t * s * 0.99 + Vector3(0.0, w2_y, 0.0), "stucco_trim", rot_y, true, false)
	_box(Vector3(4.06, 0.22, 0.22), face_mid + n * (WALL_T * 0.5 + 0.08) + Vector3(0.0, w2_y + w2_h * 0.5 + 0.12, 0.0), "aquia_stone", rot_y, true, false)


# --- SW Funerary Portico (Aquia Creek Sandstone) ---

func _build_funerary_portico() -> void:
	var pc_z := (PORTICO_Z_FRONT + PORTICO_Z_BACK) * 0.5
	# Raised sandstone podium
	_box(Vector3(PORTICO_HALF_W * 2.0, FLOOR_Y, PORTICO_Z_BACK - PORTICO_Z_FRONT), Vector3(0.0, FLOOR_Y * 0.5, pc_z), "aquia_stone", 0.0, true, true)
	# 3-step Broad St entrance (0.15m risers <= Wilson STEP_HEIGHT 0.29m)
	# Plus 2 grounded threshold apron steps (y=0.00, -0.15) bridging the cooked
	# East Broad St sidewalk (local y=-0.268m, final rise 0.118m <= 0.29m).
	for i in 3:
		var top_y := (i + 1) * 0.15
		var bot_y := -0.45
		var z := -1.08 + i * 0.36 + 0.18
		_box(Vector3(5.60, top_y - bot_y, 0.38), Vector3(0.0, (top_y + bot_y) * 0.5, z), "stone_dark", 0.0, true, true)
	for j in 2:
		var top_y := -0.15 * float(j)
		var bot_y := -0.45
		var z := -1.08 - (j + 1) * 0.36 + 0.18
		_box(Vector3(5.60, top_y - bot_y, 0.38), Vector3(0.0, (top_y + bot_y) * 0.5, z), "stone_dark", 0.0, true, true)
	# Side access steps on NW/SE flanks of portico
	for sx: float in [-1.0, 1.0]:
		for i in 3:
			var h := (i + 1) * 0.15
			var x := sx * (PORTICO_HALF_W + 1.08 - i * 0.36 - 0.18)
			_box(Vector3(0.38, 0.15, 3.60), Vector3(x, h - 0.075, pc_z), "stone_dark", 0.0, true, true)

	# 4 corner sandstone piers
	var col_h := PORTICO_ENTAB_BOT - FLOOR_Y
	for sx: float in [-1.0, 1.0]:
		for sz: float in [PORTICO_Z_FRONT + 0.62, PORTICO_Z_BACK - 0.62]:
			_box(Vector3(1.18, col_h, 1.18), Vector3(sx * (PORTICO_HALF_W - 0.62), FLOOR_Y + col_h * 0.5, sz), "aquia_stone", 0.0, true, true)
			_box(Vector3(1.34, 0.28, 1.34), Vector3(sx * (PORTICO_HALF_W - 0.62), FLOOR_Y + 0.14, sz), "stone_dark", 0.0, true, false)
			_box(Vector3(1.38, 0.24, 1.38), Vector3(sx * (PORTICO_HALF_W - 0.62), PORTICO_ENTAB_BOT - 0.12, sz), "aquia_stone", 0.0, true, false)

	# Doric columns in antis on 3 sides (2 SW front + 2 NW flank + 2 SE flank)
	for x: float in [-1.85, 1.85]:
		_build_doric_column(Vector3(x, FLOOR_Y, PORTICO_Z_FRONT + 0.62), col_h, 0.36, "aquia_stone", true)
	for sx: float in [-1.0, 1.0]:
		for z: float in [3.45, 7.15]:
			_build_doric_column(Vector3(sx * (PORTICO_HALF_W - 0.62), FLOOR_Y, z), col_h, 0.36, "aquia_stone", true)

	# Entablature & Lachrymatory (tear-phial) frieze
	_box(Vector3(PORTICO_HALF_W * 2.0 + 0.36, 0.36, PORTICO_Z_BACK + 0.28), Vector3(0.0, PORTICO_ENTAB_BOT + 0.18, pc_z), "aquia_stone", 0.0, true, false)
	_box(Vector3(PORTICO_HALF_W * 2.0 + 0.22, 0.62, PORTICO_Z_BACK + 0.14), Vector3(0.0, PORTICO_ENTAB_BOT + 0.67, pc_z), "aquia_stone", 0.0, true, false)
	_box(Vector3(PORTICO_HALF_W * 2.0 + 0.68, 0.28, PORTICO_Z_BACK + 0.56), Vector3(0.0, PORTICO_ENTAB_TOP - 0.14, pc_z), "stucco_trim", 0.0, true, false)
	# Relief plaques (lachrymatory motifs) along SW front frieze
	for rx: float in [-4.2, -2.5, -0.85, 0.85, 2.5, 4.2]:
		_box(Vector3(0.28, 0.44, 0.12), Vector3(rx, PORTICO_ENTAB_BOT + 0.68, PORTICO_Z_FRONT - 0.08), "stone_dark", 0.0, false, false)

	# SW Gable Pediment + 3 acroteria
	var p_bl := Vector3(-PORTICO_HALF_W - 0.25, PORTICO_ENTAB_TOP, PORTICO_Z_FRONT - 0.10)
	var p_br := Vector3(PORTICO_HALF_W + 0.25, PORTICO_ENTAB_TOP, PORTICO_Z_FRONT - 0.10)
	var p_top := Vector3(0.0, PORTICO_PEAK_Y, PORTICO_Z_FRONT - 0.10)
	_add_tri(p_bl, p_top, p_br, Vector3(0.0, 0.0, -1.0), "aquia_stone", true)
	# Acroteria (apex + 2 corner ears)
	_box(Vector3(0.58, 0.62, 0.42), Vector3(0.0, PORTICO_PEAK_Y + 0.26, PORTICO_Z_FRONT - 0.12), "aquia_stone", 0.0, true, false)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.46, 0.48, 0.36), Vector3(sx * (PORTICO_HALF_W + 0.05), PORTICO_ENTAB_TOP + 0.24, PORTICO_Z_FRONT - 0.12), "aquia_stone", 0.0, true, false)

	# Standing-seam copper gable roof over portico
	var r_l0 := Vector3(-PORTICO_HALF_W - 0.38, PORTICO_ENTAB_TOP - 0.02, PORTICO_Z_FRONT - 0.34)
	var r_l1 := Vector3(-PORTICO_HALF_W - 0.38, PORTICO_ENTAB_TOP - 0.02, PORTICO_Z_BACK + 0.35)
	var r_r0 := Vector3(PORTICO_HALF_W + 0.38, PORTICO_ENTAB_TOP - 0.02, PORTICO_Z_FRONT - 0.34)
	var r_r1 := Vector3(PORTICO_HALF_W + 0.38, PORTICO_ENTAB_TOP - 0.02, PORTICO_Z_BACK + 0.35)
	var r_t0 := Vector3(0.0, PORTICO_PEAK_Y + 0.12, PORTICO_Z_FRONT - 0.34)
	var r_t1 := Vector3(0.0, PORTICO_PEAK_Y + 0.12, PORTICO_Z_BACK + 0.35)
	_add_quad(r_l0, r_l1, r_t1, r_t0, "copper_roof", true)
	_add_quad(r_t0, r_t1, r_r1, r_r0, "copper_roof", true)
	# Flat ceiling soffit + Adamesque medallion
	_box(Vector3(PORTICO_HALF_W * 2.0 - 0.6, 0.18, PORTICO_Z_BACK - 0.6), Vector3(0.0, PORTICO_ENTAB_BOT - 0.04, pc_z), "plaster_int", 0.0, false, false)
	_cyl(1.15, 1.25, 0.08, Vector3(0.0, PORTICO_ENTAB_BOT - 0.15, pc_z), "stucco_trim", 16, false, false)

	# Central Carved Marble Monument, Symbolic Cinerary Urn & Iron Memorial Fence
	var mc := Vector3(0.0, FLOOR_Y, pc_z)
	_box(Vector3(2.15, 0.32, 2.15), mc + Vector3(0.0, 0.16, 0.0), "marble_white", 0.0, true, true)
	_box(Vector3(1.52, 1.48, 1.52), mc + Vector3(0.0, 1.06, 0.0), "marble_white", 0.0, true, true)
	_box(Vector3(1.74, 0.18, 1.74), mc + Vector3(0.0, 1.88, 0.0), "marble_white", 0.0, true, false)
	# Urn silhouette (foot, bowl, neck, lid)
	_cyl(0.32, 0.44, 0.28, mc + Vector3(0.0, 2.11, 0.0), "marble_white", 12, true, false)
	_cyl(0.56, 0.28, 0.62, mc + Vector3(0.0, 2.56, 0.0), "marble_white", 12, true, false)
	_cyl(0.24, 0.56, 0.34, mc + Vector3(0.0, 3.04, 0.0), "marble_white", 12, true, false)
	_cyl(0.08, 0.22, 0.26, mc + Vector3(0.0, 3.34, 0.0), "marble_white", 10, true, false)

	# Wrought-iron memorial fence (2.8m square around monument, leaving generous 1.4m walkways on all sides)
	var fhw := 1.42
	for s: float in [-1.0, 1.0]:
		_box(Vector3(fhw * 2.0, 0.04, 0.04), mc + Vector3(0.0, 0.92, s * fhw), "iron_black", 0.0, false, false)
		_box(Vector3(fhw * 2.0, 0.04, 0.04), mc + Vector3(0.0, 0.20, s * fhw), "iron_black", 0.0, false, false)
		_box(Vector3(0.04, 0.04, fhw * 2.0), mc + Vector3(s * fhw, 0.92, 0.0), "iron_black", 0.0, false, false)
		_box(Vector3(0.04, 0.04, fhw * 2.0), mc + Vector3(s * fhw, 0.20, 0.0), "iron_black", 0.0, false, false)
	for px: float in [-fhw, fhw]:
		for pz: float in [-fhw, fhw]:
			_box(Vector3(0.08, 1.12, 0.08), mc + Vector3(px, 0.56, pz), "iron_black", 0.0, false, false)
	for k: int in range(-3, 4):
		var off := k * 0.38
		for s: float in [-1.0, 1.0]:
			_cyl(0.018, 0.018, 1.02, mc + Vector3(off, 0.51, s * fhw), "iron_black", 6, false, false)
			_cyl(0.018, 0.018, 1.02, mc + Vector3(s * fhw, 0.51, off), "iron_black", 6, false, false)


func _build_doric_column(base_pos: Vector3, height: float, radius: float, mat_key: String, collide: bool = false) -> void:
	# Plinth + slight entasis shaft + echinus + abacus
	_box(Vector3(radius * 2.6, 0.22, radius * 2.6), base_pos + Vector3(0.0, 0.11, 0.0), mat_key, 0.0, true, false)
	var shaft_h := height - 0.52
	_cyl(radius * 0.86, radius, shaft_h, base_pos + Vector3(0.0, 0.22 + shaft_h * 0.5, 0.0), mat_key, 12, true, collide)
	_cyl(radius * 1.18, radius * 0.86, 0.14, base_pos + Vector3(0.0, height - 0.23, 0.0), mat_key, 12, true, false)
	_box(Vector3(radius * 2.5, 0.16, radius * 2.5), base_pos + Vector3(0.0, height - 0.08, 0.0), mat_key, 0.0, true, false)


# --- NW & SE Entrance Blocks + Flat-Roof Paired-Doric Porches + Curved/Dogleg Gallery Stairs ---

func _build_side_entrance_block(side_x: float, tag: String) -> void:
	# side_x = +1.0 for NW, -1.0 for SE
	var blk_d := SIDE_BLK_X_OUT - SIDE_BLK_X_IN
	var cx := side_x * (SIDE_BLK_X_IN + blk_d * 0.5)
	var cz := ROT_C.z
	var blk_w := SIDE_BLK_HALF_Z * 2.0

	# Floor slab (foyer)
	_box(Vector3(blk_d + 0.6, FLOOR_Y, blk_w + 0.2), Vector3(cx, FLOOR_Y * 0.5, cz), "stone_dark", 0.0, true, true)
	_box(Vector3(blk_d + 0.4, 0.04, blk_w - 0.4), Vector3(cx, FLOOR_Y + 0.005, cz), "wood_floor", 0.0, false, false)

	# Side walls (north/south ends of entrance block)
	for sz: float in [-1.0, 1.0]:
		_box(Vector3(blk_d, SIDE_BLK_H - FLOOR_Y, 0.45), Vector3(cx, (SIDE_BLK_H + FLOOR_Y) * 0.5, cz + sz * (SIDE_BLK_HALF_Z - 0.22)), "stucco_ext", 0.0, true, true)
		_box(Vector3(blk_d - 0.1, SIDE_BLK_H - FLOOR_Y, 0.06), Vector3(cx, (SIDE_BLK_H + FLOOR_Y) * 0.5, cz + sz * (SIDE_BLK_HALF_Z - 0.48)), "plaster_int", 0.0, false, false)

	# Outer wall facing away from rotunda with 2.2m wide doorway + upper lunette window
	var out_x := side_x * SIDE_BLK_X_OUT
	var door_hw := 1.12
	var side_seg := (blk_w - door_hw * 2.0) * 0.5
	for sz: float in [-1.0, 1.0]:
		_box(Vector3(0.48, SIDE_BLK_H - FLOOR_Y, side_seg), Vector3(out_x - side_x * 0.24, (SIDE_BLK_H + FLOOR_Y) * 0.5, cz + sz * (door_hw + side_seg * 0.5)), "stucco_ext", 0.0, true, true)
	_box(Vector3(0.48, SIDE_BLK_H - (FLOOR_Y + 3.45), door_hw * 2.0 + 0.1), Vector3(out_x - side_x * 0.24, (SIDE_BLK_H + FLOOR_Y + 3.45) * 0.5, cz), "stucco_ext", 0.0, true, true)
	# Large lunette window above porch
	_cyl(1.65, 1.65, 0.18, Vector3(out_x + side_x * 0.02, 7.25, cz), "window_clear", 14, false, false, Vector3(0.0, 0.0, PI * 0.5))
	# Copper roof + cornice
	_box(Vector3(blk_d + 0.55, 0.42, blk_w + 0.55), Vector3(cx, SIDE_BLK_H + 0.06, cz), "stucco_trim", 0.0, true, false)
	_box(Vector3(blk_d + 0.65, 0.35, blk_w + 0.65), Vector3(cx, SIDE_BLK_H + 0.42, cz), "copper_roof", 0.0, true, false)

	# Flat-roof paired-Doric porch on outer face
	var px_c := out_x + side_x * (SIDE_PORCH_DEPTH * 0.5)
	_box(Vector3(SIDE_PORCH_DEPTH, FLOOR_Y, 4.60), Vector3(px_c, FLOOR_Y * 0.5, cz), "aquia_stone", 0.0, true, true)
	# 2 stone steps (0.15m risers)
	for i in 2:
		var h := (i + 1) * 0.15
		var sx := out_x + side_x * (SIDE_PORCH_DEPTH + 0.72 - i * 0.36 - 0.18)
		_box(Vector3(0.38, 0.15, 3.80), Vector3(sx, h - 0.075, cz), "stone_dark", 0.0, true, true)
	for sz: float in [-1.45, 1.45]:
		_build_doric_column(Vector3(out_x + side_x * (SIDE_PORCH_DEPTH - 0.35), FLOOR_Y, cz + sz), 4.65, 0.28, "stucco_trim", true)
	# Porch plain architrave & flat copper cap
	_box(Vector3(SIDE_PORCH_DEPTH + 0.35, 0.52, 4.85), Vector3(px_c, 5.36, cz), "stucco_trim", 0.0, true, false)
	_box(Vector3(SIDE_PORCH_DEPTH + 0.42, 0.14, 4.95), Vector3(px_c, 5.68, cz), "copper_dark", 0.0, true, false)

	# Interior double staircase (cantilevered feel) rising smoothly from foyer Y=0.45 to gallery Y=4.65
	# Visual treads + smooth continuous ramp collider for effortless walking
	var stair_w := 1.45
	var stair_x := side_x * (SIDE_BLK_X_IN + 2.25)
	for sz: float in [-1.0, 1.0]:
		var z_bot := cz + sz * 1.45
		var z_top := cz + sz * 4.05
		var mid_y := (FLOOR_Y + GAL_Y) * 0.5
		# Smooth sloped stair landing collider (from z_bot to landing at mid_y, then return to rotunda gallery)
		var land_z := cz + sz * 3.85
		var p0 := Vector3(stair_x, FLOOR_Y, z_bot)
		var p1 := Vector3(stair_x, 2.55, land_z)
		_col_ramp(p0, p1, stair_w, 0.22)
		# Visual treads flight 1
		var steps := 10
		for st_i in steps:
			var f := (float(st_i) + 0.5) / float(steps)
			var tp := p0.lerp(p1, f)
			_box(Vector3(stair_w, 0.10, 0.28), tp - Vector3(0.0, 0.05, 0.0), "wood_floor", 0.0, false, false)
		# Landing
		_box(Vector3(3.10, 0.18, 1.35), Vector3(side_x * (SIDE_BLK_X_IN + 1.55), 2.46, land_z), "wood_floor", 0.0, false, true)
		# Flight 2 returning inward into rotunda gallery level
		var p2 := Vector3(side_x * (SIDE_BLK_X_IN + 2.25), 2.55, cz + sz * 3.25)
		var p3 := Vector3(side_x * (SIDE_BLK_X_IN - 0.10), GAL_Y, cz + sz * 2.55)
		_col_ramp(p2, p3, stair_w, 0.22)
		for st_i in steps:
			var f := (float(st_i) + 0.5) / float(steps)
			var tp := p2.lerp(p3, f)
			_box(Vector3(stair_w, 0.10, 0.28), tp - Vector3(0.0, 0.05, 0.0), "wood_floor", 0.0, false, false)
		# Mahogany handrail accent
		_box(Vector3(0.06, 0.06, 2.6), Vector3(stair_x - side_x * 0.68, 1.85, (z_bot + land_z) * 0.5), "mahogany", 0.0, false, false)
		if tag == "NW":
			pass


# --- NE Sacristy Tower & Interior Apse / Pulpit ---

func _build_sacristy_tower_and_apse() -> void:
	var sd := SAC_Z_OUT - SAC_Z_IN
	var sc_z := (SAC_Z_IN + SAC_Z_OUT) * 0.5
	var sw := SAC_HALF_W * 2.0

	# Floor slab
	_box(Vector3(sw, FLOOR_Y, sd), Vector3(0.0, FLOOR_Y * 0.5, sc_z), "stone_dark", 0.0, true, true)
	_box(Vector3(sw - 0.8, 0.04, sd - 0.8), Vector3(0.0, FLOOR_Y + 0.005, sc_z), "wood_floor", 0.0, false, false)

	# Side & rear exterior walls
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(WALL_T, SAC_EAVE_Y - FLOOR_Y, sd), Vector3(sx * (SAC_HALF_W - WALL_T * 0.5), (SAC_EAVE_Y + FLOOR_Y) * 0.5, sc_z), "stucco_ext", 0.0, true, true)
	_box(Vector3(sw, SAC_EAVE_Y - FLOOR_Y, WALL_T), Vector3(0.0, (SAC_EAVE_Y + FLOOR_Y) * 0.5, SAC_Z_OUT - WALL_T * 0.5), "stucco_ext", 0.0, true, true)
	# Interior apse rear curved-feel plaster wall
	_box(Vector3(APSE_HALF_W * 2.0 + 0.4, 9.2, 0.25), Vector3(0.0, 5.05, APSE_Z_BACK), "plaster_int", 0.0, false, true)

	# Stringcourses & cornice
	_box(Vector3(sw + 0.36, 0.24, sd + 0.36), Vector3(0.0, STRING_1F_Y, sc_z), "stucco_trim", 0.0, true, false)
	_box(Vector3(sw + 0.36, 0.24, sd + 0.36), Vector3(0.0, 9.65, sc_z), "stucco_trim", 0.0, true, false)
	_box(Vector3(sw + 0.55, 0.44, sd + 0.55), Vector3(0.0, SAC_EAVE_Y, sc_z), "stucco_trim", 0.0, true, false)

	# Gabled standing-seam copper roof
	var tl := Vector3(-SAC_HALF_W - 0.35, SAC_EAVE_Y + 0.16, SAC_Z_IN - 0.25)
	var tr := Vector3(SAC_HALF_W + 0.35, SAC_EAVE_Y + 0.16, SAC_Z_IN - 0.25)
	var bl := Vector3(-SAC_HALF_W - 0.35, SAC_EAVE_Y + 0.16, SAC_Z_OUT + 0.35)
	var br := Vector3(SAC_HALF_W + 0.35, SAC_EAVE_Y + 0.16, SAC_Z_OUT + 0.35)
	var pk_f := Vector3(0.0, SAC_PEAK_Y, SAC_Z_IN - 0.25)
	var pk_b := Vector3(0.0, SAC_PEAK_Y, SAC_Z_OUT + 0.35)
	_add_quad(tl, bl, pk_b, pk_f, "copper_roof", true)
	_add_quad(pk_f, pk_b, br, tr, "copper_roof", true)
	_add_tri(bl, br, pk_b, Vector3(0.0, 0.0, 1.0), "stucco_ext", true)

	# NE Exterior: 7 symmetrically disposed sash windows + louvered belfry + fan lunette
	for wx: float in [-2.6, 0.0, 2.6]:
		_box(Vector3(1.15, 2.15, 0.12), Vector3(wx, 3.05, SAC_Z_OUT + 0.02), "window_clear", 0.0, false, false)
		_box(Vector3(1.15, 2.05, 0.12), Vector3(wx, 7.35, SAC_Z_OUT + 0.02), "window_clear", 0.0, false, false)
	# 7th window / 4th-level louvered belfry
	_box(Vector3(1.25, 1.65, 0.14), Vector3(0.0, 11.75, SAC_Z_OUT + 0.02), "louver_dark", 0.0, false, false)
	for sx: float in [-2.6, 2.6]:
		_cyl(0.65, 0.65, 0.14, Vector3(sx, 11.75, SAC_Z_OUT + 0.02), "louver_dark", 12, false, false, Vector3(PI * 0.5, 0.0, 0.0))
	# Decorative radiating fan-like lunette in gable
	_cyl(1.65, 1.65, 0.14, Vector3(0.0, 14.55, SAC_Z_OUT + 0.04), "stucco_trim", 14, false, false, Vector3(PI * 0.5, 0.0, 0.0))

	# Broad apse skylight lunette illuminating chancel interior
	_cyl(2.25, 2.25, 0.14, Vector3(0.0, 7.35, APSE_Z_BACK - 0.16), "window_cupola", 14, false, false, Vector3(PI * 0.5, 0.0, 0.0))

	# --- Monumental Green Trompe-l'oeil Marbleized Ionic Columns & Architrave ---
	var col_z := ROT_C.z + ROT_IN_APOTHEM - 0.12
	var col_h := 8.10
	for sx: float in [-1.0, 1.0]:
		_build_ionic_column(Vector3(sx * 2.15, FLOOR_Y, col_z), col_h, 0.36, "green_marble", true)
		# Engaged pilasters flanking apse opening
		_box(Vector3(0.58, col_h, 0.42), Vector3(sx * APSE_HALF_W, FLOOR_Y + col_h * 0.5, col_z), "green_marble", 0.0, true, false)
	# Classical wooden architrave & cornice over chancel screen
	_box(Vector3(APSE_HALF_W * 2.0 + 0.8, 0.72, 0.65), Vector3(0.0, FLOOR_Y + col_h + 0.36, col_z), "plaster_int", 0.0, true, false)
	_box(Vector3(APSE_HALF_W * 2.0 + 1.0, 0.24, 0.82), Vector3(0.0, FLOOR_Y + col_h + 0.82, col_z), "stucco_trim", 0.0, true, false)

	# --- Elevated Wooden Pulpit-Platform & Twin Curving/Angled Stairs (Restored 1976) ---
	var pup_z := 33.45
	_box(Vector3(3.40, PULPIT_Y - FLOOR_Y, 2.65), Vector3(0.0, (PULPIT_Y + FLOOR_Y) * 0.5, pup_z), "mahogany", 0.0, true, true)
	# Reading desk & velvet frontal
	_box(Vector3(1.65, 1.05, 0.68), Vector3(0.0, PULPIT_Y + 0.525, pup_z - 0.85), "mahogany", 0.0, true, true)
	_box(Vector3(1.25, 0.82, 0.06), Vector3(0.0, PULPIT_Y + 0.54, pup_z - 1.20), "velvet_red", 0.0, false, false)
	# Twin flanking stairs (FLOOR_Y -> PULPIT_Y) with smooth ramps
	for sx: float in [-1.0, 1.0]:
		var s0 := Vector3(sx * 2.85, FLOOR_Y, pup_z - 1.15)
		var s1 := Vector3(sx * 1.70, PULPIT_Y, pup_z - 0.25)
		_col_ramp(s0, s1, 0.95, 0.20)
		for st_i in 6:
			var f := (float(st_i) + 0.5) / 6.0
			_box(Vector3(0.95, 0.16, 0.28), s0.lerp(s1, f) - Vector3(0.0, 0.08, 0.0), "mahogany", 0.0, false, false)


func _build_ionic_column(base_pos: Vector3, height: float, radius: float, mat_key: String, collide: bool = false) -> void:
	_box(Vector3(radius * 2.8, 0.36, radius * 2.8), base_pos + Vector3(0.0, 0.18, 0.0), "marble_white", 0.0, true, false)
	var shaft_h := height - 0.86
	_cyl(radius * 0.88, radius, shaft_h, base_pos + Vector3(0.0, 0.36 + shaft_h * 0.5, 0.0), mat_key, 14, true, collide)
	# Ionic volute capital proxy
	_box(Vector3(radius * 2.6, 0.34, radius * 1.85), base_pos + Vector3(0.0, height - 0.33, 0.0), "marble_white", 0.0, true, false)
	for sx: float in [-1.0, 1.0]:
		_cyl(0.18, 0.18, radius * 1.9, base_pos + Vector3(sx * radius * 1.18, height - 0.33, 0.0), "marble_white", 10, false, false, Vector3(PI * 0.5, 0.0, 0.0))
	_box(Vector3(radius * 2.75, 0.16, radius * 2.3), base_pos + Vector3(0.0, height - 0.08, 0.0), "marble_white", 0.0, true, false)


# --- De l'Orme Saucer Dome & 10-Facet Fenestrated Cupola ---

func _build_dome_and_cupola() -> void:
	var rings := 7
	var segs := 24
	# Shallow dome profile from DOME_OUT_R at DOME_BASE_Y up to DOME_RING_R at DOME_TOP_Y
	for r in rings:
		var t0 := float(r) / float(rings)
		var t1 := float(r + 1) / float(rings)
		var rad0 := lerpf(DOME_OUT_R, DOME_RING_R, t0)
		var rad1 := lerpf(DOME_OUT_R, DOME_RING_R, t1)
		var y0 := DOME_BASE_Y + sin(t0 * PI * 0.5) * (DOME_TOP_Y - DOME_BASE_Y)
		var y1 := DOME_BASE_Y + sin(t1 * PI * 0.5) * (DOME_TOP_Y - DOME_BASE_Y)
		for s in segs:
			var a0 := float(s) / float(segs) * TAU
			var a1 := float(s + 1) / float(segs) * TAU
			var e00 := ROT_C + Vector3(sin(a0) * rad0, y0 + 0.24, cos(a0) * rad0)
			var e10 := ROT_C + Vector3(sin(a1) * rad0, y0 + 0.24, cos(a1) * rad0)
			var e11 := ROT_C + Vector3(sin(a1) * rad1, y1 + 0.24, cos(a1) * rad1)
			var e01 := ROT_C + Vector3(sin(a0) * rad1, y1 + 0.24, cos(a0) * rad1)
			_add_quad(e00, e10, e11, e01, "copper_roof", true)
			# Interior plastered shell (facing downward)
			var i00 := ROT_C + Vector3(sin(a0) * (rad0 - 0.12), y0, cos(a0) * (rad0 - 0.12))
			var i10 := ROT_C + Vector3(sin(a1) * (rad0 - 0.12), y0, cos(a1) * (rad0 - 0.12))
			var i11 := ROT_C + Vector3(sin(a1) * (rad1 - 0.12), y1, cos(a1) * (rad1 - 0.12))
			var i01 := ROT_C + Vector3(sin(a0) * (rad1 - 0.12), y1, cos(a0) * (rad1 - 0.12))
			_add_quad(i00, i01, i11, i10, "plaster_dome", false)

	# Thin octagonal-to-circular interior cornice molding
	_cyl(ROT_IN_APOTHEM + 0.08, ROT_IN_APOTHEM + 0.16, 0.28, ROT_C + Vector3(0.0, DOME_BASE_Y - 0.10, 0.0), "stucco_trim", 24, false, false)

	# 10-Facet Cupola with engaged Doric columns, 10 windows & conical copper roof
	var c_h := CUPOLA_TOP_Y - CUPOLA_BASE_Y
	for k in CUPOLA_SIDES:
		var a := float(k) / float(CUPOLA_SIDES) * TAU
		var an := float(k + 1) / float(CUPOLA_SIDES) * TAU
		var amid := (a + an) * 0.5
		var pos_col := ROT_C + Vector3(sin(a) * CUPOLA_R, CUPOLA_BASE_Y, cos(a) * CUPOLA_R)
		_cyl(0.14, 0.16, c_h, pos_col + Vector3(0.0, c_h * 0.5, 0.0), "stucco_trim", 8, true, false)
		var pos_win := ROT_C + Vector3(sin(amid) * (CUPOLA_R - 0.06), CUPOLA_BASE_Y + c_h * 0.5, cos(amid) * (CUPOLA_R - 0.06))
		_box(Vector3(1.18, c_h - 0.65, 0.10), pos_win, "window_cupola", amid, false, false)
	# Cupola cornice & conical standing-seam copper roof + gilded finial
	_cyl(CUPOLA_R + 0.34, CUPOLA_R + 0.28, 0.28, ROT_C + Vector3(0.0, CUPOLA_TOP_Y + 0.08, 0.0), "stucco_trim", CUPOLA_SIDES, true, false)
	_cyl(0.08, CUPOLA_R + 0.42, CUPOLA_FINIAL_Y - CUPOLA_TOP_Y - 0.65, ROT_C + Vector3(0.0, (CUPOLA_TOP_Y + CUPOLA_FINIAL_Y - 0.65) * 0.5 + 0.22, 0.0), "copper_roof", CUPOLA_SIDES, true, false)
	_cyl(0.04, 0.10, 0.72, ROT_C + Vector3(0.0, CUPOLA_FINIAL_Y - 0.16, 0.0), "gold_finial", 8, true, false)


# --- 7-Sided Gallery on 8 Doric Colonnettes with Greek Revival Balustrade ---

func _build_gallery() -> void:
	# Gallery spans faces 1..7 (all walls except i=0 NE apse/pulpit)
	for i in range(1, 8):
		var ang := i * PI * 0.25
		var n := Vector3(sin(ang), 0.0, cos(ang))
		var t := Vector3(cos(ang), 0.0, -sin(ang))
		var mid_ap := (ROT_IN_APOTHEM + GAL_IN_APOTHEM) * 0.5
		var seg_w := 2.0 * mid_ap * tan(PI / 8.0) + 0.55
		# Deck & soffit
		_box(Vector3(seg_w, GAL_Y - GAL_SOFFIT_Y, GAL_DEPTH), ROT_C + n * mid_ap + Vector3(0.0, (GAL_Y + GAL_SOFFIT_Y) * 0.5, 0.0), "wood_floor", ang, true, true)
		_box(Vector3(seg_w, 0.06, GAL_DEPTH), ROT_C + n * mid_ap + Vector3(0.0, GAL_SOFFIT_Y - 0.02, 0.0), "plaster_int", ang, false, false)

		# Severe Greek Revival balustrade along inner rim
		var rail_len := 2.0 * GAL_IN_APOTHEM * tan(PI / 8.0) + 0.12
		var rim_pos := ROT_C + n * GAL_IN_APOTHEM
		_box(Vector3(rail_len, 1.04, 0.18), rim_pos + Vector3(0.0, GAL_Y + 0.52, 0.0), "wainscot", ang, true, true)
		_box(Vector3(rail_len + 0.10, 0.12, 0.26), rim_pos + Vector3(0.0, GAL_Y + 1.06, 0.0), "stucco_trim", ang, false, false)
		# Incised circles / short triglyph accents on balustrade front
		for k: int in [-2, -1, 0, 1, 2]:
			_box(Vector3(0.18, 0.42, 0.05), rim_pos - n * 0.11 + t * (k * 1.08) + Vector3(0.0, GAL_Y + 0.52, 0.0), "stucco_trim", ang, false, false)

		# 4 stepped tiers of gallery pews (except directly at NW/SE stair entry)
		if i != 2 and i != 6:
			for tier in 4:
				var tr_d := GAL_IN_APOTHEM + 0.48 + tier * 0.54
				var tr_y := GAL_Y + 0.12 + tier * 0.16
				_box(Vector3(rail_len - 1.15, 0.44, 0.34), ROT_C + n * tr_d + Vector3(0.0, tr_y + 0.22, 0.0), "wainscot", ang, false, false)
				_box(Vector3(rail_len - 1.15, 0.06, 0.36), ROT_C + n * tr_d + Vector3(0.0, tr_y + 0.46, 0.0), "mahogany", ang, false, false)

	# 8 Doric colonnettes supporting gallery inner corners
	for i in 8:
		var ang := i * PI * 0.25 + PI * 0.125
		var pos := ROT_C + Vector3(sin(ang), 0.0, cos(ang)) * GAL_IN_R
		_build_doric_column(Vector3(pos.x, FLOOR_Y, pos.z), GAL_SOFFIT_Y - FLOOR_Y, 0.22, "wainscot", true)


# --- 8 Historic Box Pew Groups & 5 Ornamental Iron Floor Grills ---

func _build_pews_and_floor_grills() -> void:
	# 8 separate box-pew groups arranged in a regular grid facing NE pulpit (+Z)
	# (2 front rectangular groups, 2 mid flanking, 2 mid center, 2 rear truncated)
	var groups := [
		{"pos": Vector3(-2.15, FLOOR_Y, 26.8), "rows": 4, "w": 2.65},
		{"pos": Vector3(2.15, FLOOR_Y, 26.8), "rows": 4, "w": 2.65},
		{"pos": Vector3(-2.15, FLOOR_Y, 22.0), "rows": 4, "w": 2.65},
		{"pos": Vector3(2.15, FLOOR_Y, 22.0), "rows": 4, "w": 2.65},
		{"pos": Vector3(-5.95, FLOOR_Y, 23.0), "rows": 5, "w": 2.35},
		{"pos": Vector3(5.95, FLOOR_Y, 23.0), "rows": 5, "w": 2.35},
		{"pos": Vector3(-2.15, FLOOR_Y, 17.2), "rows": 3, "w": 2.40},
		{"pos": Vector3(2.15, FLOOR_Y, 17.2), "rows": 3, "w": 2.40},
	]
	for g: Dictionary in groups:
		var base: Vector3 = g["pos"]
		var rows: int = int(g["rows"])
		var pw: float = float(g["w"])
		for r in rows:
			var pz := base.z + (r - rows * 0.5) * 0.92
			# Pew back + seat + mahogany cap rail + side box ends
			_box(Vector3(pw, 0.92, 0.08), Vector3(base.x, FLOOR_Y + 0.46, pz - 0.18), "wainscot", 0.0, false, true)
			_box(Vector3(pw + 0.06, 0.07, 0.12), Vector3(base.x, FLOOR_Y + 0.94, pz - 0.18), "mahogany", 0.0, false, false)
			_box(Vector3(pw - 0.06, 0.06, 0.42), Vector3(base.x, FLOOR_Y + 0.46, pz + 0.06), "mahogany", 0.0, false, false)
		for sx: float in [-1.0, 1.0]:
			_box(Vector3(0.08, 0.94, rows * 0.92), Vector3(base.x + sx * pw * 0.5, FLOOR_Y + 0.47, base.z - 0.12), "wainscot", 0.0, false, false)

	# 5 Ornamental Iron Floor Grills (central aisle + flanking cross-aisles)
	var grills := [
		Vector3(0.0, FLOOR_Y + 0.015, 29.2),
		Vector3(0.0, FLOOR_Y + 0.015, 21.3),
		Vector3(0.0, FLOOR_Y + 0.015, 13.8),
		Vector3(-4.2, FLOOR_Y + 0.015, 21.3),
		Vector3(4.2, FLOOR_Y + 0.015, 21.3),
	]
	for gp: Vector3 in grills:
		_box(Vector3(0.95, 0.02, 0.95), gp, "iron_black", 0.0, false, false)


# --- Zero-Shadow Interior & Portico OmniLight3Ds (GL Compatibility / Arc 140V) ---

func _build_lights() -> void:
	_omni("DomeCupolaBounce", ROT_C + Vector3(0.0, 13.8, 0.0), Color("f0e8d6"), 1.35, 24.0)
	_omni("SanctuaryCenterFill", ROT_C + Vector3(0.0, 4.2, 0.0), Color("f2ead9"), 0.85, 18.0)
	_omni("ApseChancelFill", Vector3(0.0, 4.8, 32.8), Color("f6eedc"), 0.95, 14.0)
	_omni("PorticoLantern", Vector3(0.0, 5.4, 5.2), Color("f5e5c2"), 0.85, 13.5)
	_omni("NWFoyerLight", Vector3(12.8, 3.6, ROT_C.z), Color("f2e6cf"), 0.72, 10.5)
	_omni("SEFoyerLight", Vector3(-12.8, 3.6, ROT_C.z), Color("f2e6cf"), 0.72, 10.5)


func _omni(light_name: String, pos: Vector3, col: Color, energy: float, rng: float) -> void:
	var l := OmniLight3D.new()
	l.name = light_name
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.35
	l.shadow_enabled = false  # Strict Arc 140V / GL Compatibility budget
	_lights_root.add_child(l)
	_omni_count += 1
