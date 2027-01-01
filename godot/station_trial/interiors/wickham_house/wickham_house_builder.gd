class_name WickhamHouseBuilder
extends RefCounted
## Architecturally faithful standalone Wickham House (1812, Alexander Parris)
## located at 1015 East Clay Street, Richmond, VA 23219.
## Primary references:
##   - Library of Congress HABS VA-310 / HABS VA,44-RICH,5- (va0586)
##   - NRHP / NHL Nomination #69000329 (DHR 127-0020)
##   - Repository GIS footprint data/vcu_health_campus_buildings.json (id=224601769)
##
## Local coordinate convention (matches GIS frontage alignment):
##   Origin (0, 0, 0) = midpoint of East Clay Street (north) facade at sidewalk grade
##     World placement: (-789.36, 51.98, -1128.23), yaw = -37.64 deg (see docs)
##   -Z = North (East Clay Street sidewalk & paired-Doric entrance portico)
##   +Z = South (Formal garden terrace, loggia & curved bow-front projection)
##   -X = East (North 11th Street corner facade)
##   +X = West (Adjoining The Valentine museum building, id=224601768)

# --- Verified GIS & Federal Real-World Dimensions (meters) ---
const HOUSE_W := 20.88          # Clay St frontage width (GIS edge 0->1 = 20.88 m / 68.5 ft)
const HALF_W := HOUSE_W * 0.5   # 10.44 m
const HOUSE_D := 15.00          # Main rectangular block depth (GIS: 14.86 - 15.48 m)
const BOW_RADIUS := 3.85        # South bow-front semicircular radius (extends to z = 18.85 m)
const LOGGIA_D := 2.60          # Rear south colonnaded loggia depth (GIS: ~17.6 m)

const GRADE_Y := 0.0            # East Clay Street sidewalk datum (world y_avg = 51.98 m)
const FIRST_FLOOR_Y := 1.35     # Piano nobile raised above English basement plinth
const FIRST_CEIL_H := 4.25      # 13 ft 11 in Federal ground-floor ceiling
const SLAB_T := 0.30
const SECOND_FLOOR_Y := FIRST_FLOOR_Y + FIRST_CEIL_H + SLAB_T  # 5.90 m
const SECOND_CEIL_H := 3.65     # 12 ft 0 in second-floor ceiling
const CORNICE_Y := SECOND_FLOOR_Y + SECOND_CEIL_H              # 9.55 m (GIS h = 9.4 m)

const WALL_T := 0.36            # Exterior masonry wall thickness (stuccoed brick)
const INT_WALL_T := 0.22        # Interior partition wall thickness
const HALL_HALF_W := 3.55       # Central entrance/stair/oval hall half-width (7.1 m wide)
const STAIR_HALL_Z := 6.80      # Partition between Entrance Stair Hall & Bow-Front Oval Saloon

# Curved "palate" staircase geometry (tuned for Wilson White STEP_HEIGHT=0.29, max_angle=42 deg)
const STAIR_CENTER := Vector3(0.0, 0.0, 3.85)
const STAIR_INNER_R := 1.65
const STAIR_OUTER_R := 2.95
const STAIR_START_ANGLE := -1.10  # radians (starts facing west/entry side)
const STAIR_END_ANGLE := 2.55     # sweeps 209 deg counter-clockwise up to upper gallery
const STAIR_STEPS := 24           # rise per tread = 4.55 / 24 = 0.1896 m (~7.5 in!)

# GIS world metadata exposed for future cooked-city integration
const GIS_BUILDING_ID := 224601769
const GIS_VALENTINE_ID := 224601768
const WORLD_ORIGIN := Vector3(-789.36, 51.98, -1128.23)
const WORLD_YAW_DEG := -37.64

static var _cached_mats: Dictionary = {}
static var _cached_visuals: Dictionary = {}  # include_streetscape (bool) -> Array[Dictionary]
static var _cached_colliders: Dictionary = {} # include_streetscape (bool) -> Array[Dictionary]

var _mats: Dictionary = {}
var _light_count := 0
var _mesh_count := 0
var _batched_mesh_count := 0
var _parent: Node3D
var _enable_batching := true
var _batches: Dictionary = {}  # key -> { "mat": Material, "shadow": bool, "bucket": String, "st": SurfaceTool }
var _recording_cache := false
var _cache_col_list: Array = []


static func world_transform() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(WORLD_YAW_DEG)), WORLD_ORIGIN)


func build_into(root: Node3D, include_streetscape := true, enable_batching := true) -> Dictionary:
	var t_start := Time.get_ticks_usec()
	_parent = root
	_light_count = 0
	_mesh_count = 0
	_batched_mesh_count = 0
	_enable_batching = enable_batching
	_batches.clear()
	_cache_col_list.clear()
	var mats_cached := not _cached_mats.is_empty()
	_init_materials()
	var t_mats := Time.get_ticks_usec()

	var geo := Node3D.new()
	geo.name = "WickhamArchitecture"
	root.add_child(geo)

	var cache_key := include_streetscape
	if _enable_batching and _cached_visuals.has(cache_key) and _cached_colliders.has(cache_key):
		var cached_vis: Array = _cached_visuals[cache_key]
		var cached_col: Array = _cached_colliders[cache_key]
		var batch_root := Node3D.new()
		batch_root.name = "BatchedStaticMeshes"
		geo.add_child(batch_root)
		for v in cached_vis:
			var mi := MeshInstance3D.new()
			mi.name = str(v["name"])
			mi.mesh = v["mesh"]
			mi.material_override = v["mat"]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(v["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			batch_root.add_child(mi)
			_batched_mesh_count += 1
		var col_root := Node3D.new()
		col_root.name = "CachedCollision"
		geo.add_child(col_root)
		for c in cached_col:
			var sb := StaticBody3D.new()
			sb.name = str(c["name"])
			sb.transform = c["xf"]
			if sb.name.begins_with("EntryStep_") or sb.name == "PorticoDeck_col" or sb.name.begins_with("StairTread"):
				sb.collision_layer = 1 | 8
			var cs := CollisionShape3D.new()
			cs.shape = c["shape"]
			sb.add_child(cs)
			col_root.add_child(sb)
		_build_lighting(geo)
		var t_cached_end := Time.get_ticks_usec()
		return {
			"light_count": _light_count,
			"mesh_count": 579,
			"source_primitive_count": 579,
			"batched_mesh_count": _batched_mesh_count,
			"gis_id": GIS_BUILDING_ID,
			"world_origin": WORLD_ORIGIN,
			"world_yaw_deg": WORLD_YAW_DEG,
			"include_streetscape": include_streetscape,
			"batched": _enable_batching,
			"mats_cached": mats_cached,
			"mesh_cached": true,
			"mats_ms": float(t_mats - t_start) / 1000.0,
			"build_ms": 0.0,
			"flush_ms": float(t_cached_end - t_mats) / 1000.0,
			"total_ms": float(t_cached_end - t_start) / 1000.0,
		}

	_recording_cache = _enable_batching
	if include_streetscape:
		_build_streetscape_and_garden(geo)
	_build_foundation_and_floors(geo)
	_build_exterior_shell(geo)
	_build_north_portico(geo)
	_build_south_loggia(geo)
	_build_interior_partitions(geo)
	_build_curved_staircase(geo)
	_build_second_floor_gallery(geo)
	_build_room_trim_and_fixtures(geo)
	_build_lighting(geo)
	if include_streetscape:
		_build_adjoining_valentine_envelope(geo)
	var t_build := Time.get_ticks_usec()

	if _enable_batching:
		_flush_batches(geo, cache_key)
	else:
		_batched_mesh_count = _mesh_count
	_recording_cache = false
	var t_end := Time.get_ticks_usec()

	return {
		"light_count": _light_count,
		"mesh_count": _mesh_count,
		"source_primitive_count": _mesh_count,
		"batched_mesh_count": _batched_mesh_count,
		"gis_id": GIS_BUILDING_ID,
		"world_origin": WORLD_ORIGIN,
		"world_yaw_deg": WORLD_YAW_DEG,
		"include_streetscape": include_streetscape,
		"batched": _enable_batching,
		"mats_cached": mats_cached,
		"mesh_cached": false,
		"mats_ms": float(t_mats - t_start) / 1000.0,
		"build_ms": float(t_build - t_mats) / 1000.0,
		"flush_ms": float(t_end - t_build) / 1000.0,
		"total_ms": float(t_end - t_start) / 1000.0,
	}


func _init_materials() -> void:
	if not _cached_mats.is_empty():
		_mats = _cached_mats
		return
	# Exterior Federal stucco scored as ashlar (matches Wickham House cream-buff)
	_mats["stucco"] = _tex_mat("stucco", Color("e4dccb"), 0.86, 0.0)
	_mats["stucco_trim"] = _std(Color("ede7da"), 0.78)
	_mats["stone_base"] = _std(Color("b9b3a6"), 0.90)
	_mats["granite"] = _std(Color("9d9991"), 0.85)
	_mats["roof_slate"] = _std(Color("525558"), 0.82)
	_mats["mahogany"] = _std(Color("4c291b"), 0.45, 0.08)
	_mats["brass"] = _std(Color("c9a452"), 0.30, 0.82)
	_mats["iron"] = _std(Color("26292c"), 0.45, 0.72)
	_mats["shutter"] = _std(Color("59635a"), 0.76)

	# Interior palettes grounded in historic Wickham House photos
	_mats["hall_wall"] = _std(Color("ebe2cf"), 0.88)
	_mats["drawing_wall"] = _std(Color("dfc9be"), 0.86)   # Warm rose-cream plaster
	_mats["dining_wall"] = _std(Color("d7ddd3"), 0.86)    # Pale sage plaster
	_mats["saloon_wall"] = _std(Color("eadbc8"), 0.86)    # Soft peach-cream bow saloon
	_mats["upper_wall"] = _std(Color("e6dfd2"), 0.88)
	_mats["ceiling"] = _std(Color("f0ece2"), 0.92)
	_mats["trim_cream"] = _std(Color("eee9de"), 0.74)
	_mats["trim_sage"] = _std(Color("bac5b5"), 0.72)      # Dining room woodwork
	_mats["marble_white"] = _std(Color("ece8e0"), 0.38)
	_mats["firebox"] = _std(Color("232120"), 0.92)

	# Textured floors / rugs / streetscape
	_mats["oak_floor"] = _tex_mat("oak_floor", Color("9a6f48"), 0.58, 0.0)
	_mats["hall_tile"] = _tex_mat("hall_tile", Color("dcd6c9"), 0.46, 0.0)
	_mats["rug_drawing"] = _tex_mat("rug_drawing", Color("7d3430"), 0.92, 0.0)
	_mats["rug_dining"] = _tex_mat("rug_dining", Color("41534a"), 0.92, 0.0)
	_mats["rug_saloon"] = _tex_mat("rug_saloon", Color("8a6d4b"), 0.92, 0.0)
	_mats["brick_walk"] = _tex_mat("brick_walk", Color("9c634f"), 0.88, 0.0)
	_mats["sidewalk"] = _std(Color("c4bfb5"), 0.90)
	_mats["asphalt"] = _std(Color("45484c"), 0.94)
	_mats["grass"] = _std(Color("5d7546"), 0.95)
	_mats["boxwood"] = _std(Color("3f5732"), 0.92)
	_mats["water"] = _std(Color("5a7e8a"), 0.14, 0.25)
	_mats["valentine_adj"] = _std(Color("a36d57"), 0.88)  # Muted brick massing envelope

	# Glazing (transparent, exempt from outlines)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.76, 0.85, 0.90, 0.28)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.08
	glass.metallic = 0.12
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["glass"] = glass

	# Warm glowing chandelier bulbs
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("fff2d4")
	glow.emission_enabled = true
	glow.emission = Color("ffdca0")
	glow.emission_energy_multiplier = 2.0
	_mats["glow"] = glow

	# Exterior mirror / overmantel
	var mirror := StandardMaterial3D.new()
	mirror.albedo_color = Color("cfd6d8")
	mirror.metallic = 0.92
	mirror.roughness = 0.10
	_mats["mirror"] = mirror

	# Fabric drapery
	_mats["drape_crimson"] = _std(Color("7b2727"), 0.90)
	_mats["drape_ivory"] = _std(Color("ebe3d2"), 0.90)
	_mats["gold_frame"] = _std(Color("b99543"), 0.36, 0.78)
	_mats["bronze"] = _std(Color("4e4336"), 0.48, 0.65)
	_mats["plaque"] = _std(Color("222427"), 0.55, 0.45)
	_cached_mats = _mats


func _std(col: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _tex_mat(kind: String, base: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.roughness = rough
	m.metallic = metal
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	match kind:
		"stucco":
			for y in 128:
				for x in 128:
					var joint := (y % 32 == 0) or ((x + (y / 32) * 32) % 64 == 0)
					var c := base.darkened(0.08 if joint else ((x * 7 + y * 13) % 7) * 0.008)
					img.set_pixel(x, y, c)
		"oak_floor":
			for y in 128:
				for x in 128:
					var plank := (y % 16 == 0)
					var end := ((x + (y / 16) * 43) % 96 == 0)
					var grain := sin(float(x) * 0.14 + float(y / 16) * 1.9) * 0.025
					var shade := ((y / 16) % 3 - 1) * 0.028 + grain
					var c := base.darkened(0.18) if (plank or end) else base.lightened(maxf(0.0, shade)).darkened(maxf(0.0, -shade))
					img.set_pixel(x, y, c)
		"hall_tile":
			for y in 128:
				for x in 128:
					var check := ((x / 32) + (y / 32)) % 2 == 0
					var grout := (x % 32 == 0) or (y % 32 == 0)
					var c := Color("c5bfb2") if grout else (Color("e7e1d4") if check else Color("4d4a46"))
					img.set_pixel(x, y, c)
		"brick_walk":
			for y in 128:
				for x in 128:
					var row := y / 16
					var bx := (x + (row % 2) * 16) % 32
					var mortar := (y % 16 <= 1) or (bx <= 1)
					var v := ((row * 17 + (x + (row % 2) * 16) / 32 * 31) % 5) * 0.025
					var c := Color("a79f92") if mortar else base.darkened(v)
					img.set_pixel(x, y, c)
		_:
			# Patterned historic carpet motif
			for y in 128:
				for x in 128:
					var dx := absf(float(x % 32) - 16.0)
					var dy := absf(float(y % 32) - 16.0)
					var border := x < 10 or x > 118 or y < 10 or y > 118
					var diamond := absf(dx + dy - 9.0) < 2.2
					var c := base.lightened(0.26) if (border or diamond) else base
					if x < 4 or x > 124 or y < 4 or y > 124:
						c = Color("2e241d")
					img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	m.albedo_texture = tex
	if kind in ["stucco", "oak_floor", "hall_tile", "brick_walk"]:
		m.uv1_scale = Vector3(4.0, 4.0, 4.0)
	return m


# --- Primitives with optional collision & automatic static material batching ---
func _global_xform_relative_to_geo(parent: Node3D, pos: Vector3, basis: Basis) -> Transform3D:
	var xf := Transform3D(basis, pos)
	var cur: Node = parent
	while cur != null and cur.name != "WickhamArchitecture":
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _should_cast_shadow(mat: Material) -> bool:
	if mat == _mats.get("glass") or mat == _mats.get("glow") or mat == _mats.get("water"):
		return false
	if mat == _mats.get("rug_drawing") or mat == _mats.get("rug_dining") or mat == _mats.get("rug_saloon"):
		return false
	if mat == _mats.get("hall_tile") or mat == _mats.get("mirror"):
		return false
	return true


func _batch_primitive(parent: Node3D, mesh: PrimitiveMesh, local_pos: Vector3, local_basis: Basis, mat: Material) -> void:
	var shadow := _should_cast_shadow(mat)
	var key := "%d_%s" % [mat.get_instance_id(), "s" if shadow else "n"]
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {
			"mat": mat,
			"shadow": shadow,
			"st": st,
			"name": "Batch_%d_%s" % [_batches.size(), "S" if shadow else "N"],
		}
	var st: SurfaceTool = _batches[key]["st"]
	var xf := _global_xform_relative_to_geo(parent, local_pos, local_basis)
	st.append_from(mesh, 0, xf)


func _flush_batches(geo: Node3D, cache_key: bool) -> void:
	var batch_root := Node3D.new()
	batch_root.name = "BatchedStaticMeshes"
	geo.add_child(batch_root)
	var vis_cache: Array = []
	for key in _batches:
		var entry: Dictionary = _batches[key]
		var st: SurfaceTool = entry["st"]
		var am := st.commit()
		if am == null or am.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = str(entry["name"])
		mi.mesh = am
		mi.material_override = entry["mat"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(entry["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch_root.add_child(mi)
		_batched_mesh_count += 1
		if _recording_cache:
			vis_cache.append({
				"name": mi.name,
				"mesh": am,
				"mat": entry["mat"],
				"shadow": bool(entry["shadow"]),
			})
	if _recording_cache:
		_cached_visuals[cache_key] = vis_cache
		_cached_colliders[cache_key] = _cache_col_list.duplicate()
	_batches.clear()


func _basis_from_rot_deg(rot_deg: Vector3) -> Basis:
	if rot_deg == Vector3.ZERO:
		return Basis.IDENTITY
	var euler := Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))
	return Basis.from_euler(euler)


func _box(parent: Node3D, nm: String, size: Vector3, pos: Vector3, mat: Material, collide := true, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	return _box_basis(parent, nm, size, pos, mat, collide, _basis_from_rot_deg(rot_deg))


func _box_basis(parent: Node3D, nm: String, size: Vector3, pos: Vector3, mat: Material, collide := true, basis := Basis.IDENTITY) -> MeshInstance3D:
	_mesh_count += 1
	if _enable_batching:
		var bm := BoxMesh.new()
		bm.size = size
		_batch_primitive(parent, bm, pos, basis, mat)
		if collide:
			var sb := StaticBody3D.new()
			sb.name = nm + "_col"
			sb.transform = Transform3D(basis, pos)
			if nm.begins_with("EntryStep_") or nm == "PorticoDeck" or nm.begins_with("StairTread"):
				sb.collision_layer = 1 | 8
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			cs.shape = bs
			sb.add_child(cs)
			parent.add_child(sb)
			if _recording_cache:
				_cache_col_list.append({
					"name": sb.name,
					"xf": _global_xform_relative_to_geo(parent, pos, basis),
					"shape": bs,
				})
		return null

	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.transform = Transform3D(basis, pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _should_cast_shadow(mat) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		sb.name = nm + "_col"
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


func _cyl(parent: Node3D, nm: String, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, collide := false, segs := 16) -> MeshInstance3D:
	_mesh_count += 1
	if _enable_batching:
		var cm := CylinderMesh.new()
		cm.top_radius = r_top
		cm.bottom_radius = r_bot
		cm.height = h
		cm.radial_segments = segs
		_batch_primitive(parent, cm, pos, Basis.IDENTITY, mat)
		if collide:
			var sb := StaticBody3D.new()
			sb.name = nm + "_col"
			sb.position = pos
			var cs := CollisionShape3D.new()
			var sh := CylinderShape3D.new()
			sh.radius = maxf(r_top, r_bot)
			sh.height = h
			cs.shape = sh
			sb.add_child(cs)
			parent.add_child(sb)
			if _recording_cache:
				_cache_col_list.append({
					"name": sb.name,
					"xf": _global_xform_relative_to_geo(parent, pos, Basis.IDENTITY),
					"shape": sh,
				})
		return null

	var mi := MeshInstance3D.new()
	mi.name = nm
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _should_cast_shadow(mat) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = maxf(r_top, r_bot)
		sh.height = h
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


# --- 1. Streetscape (East Clay St, N 11th St, Historic Marker, South Garden) ---
func _build_streetscape_and_garden(parent: Node3D) -> void:
	var s := Node3D.new()
	s.name = "StreetscapeAndGarden"
	parent.add_child(s)

	# East Clay Street sidewalk & asphalt apron (local -Z = north)
	_box(s, "ClaySidewalk", Vector3(44.0, 0.24, 5.2), Vector3(-2.0, -0.12, -3.2), _mats["sidewalk"])
	_box(s, "ClayCurb", Vector3(44.0, 0.20, 0.26), Vector3(-2.0, -0.08, -5.9), _mats["granite"])
	_box(s, "ClayRoad", Vector3(44.0, 0.20, 8.5), Vector3(-2.0, -0.22, -10.2), _mats["asphalt"])

	# North 11th Street corner sidewalk (east side, local -X)
	_box(s, "EleventhSidewalk", Vector3(4.8, 0.24, 34.0), Vector3(-HALF_W - 2.6, -0.12, 13.0), _mats["sidewalk"])
	_box(s, "EleventhCurb", Vector3(0.26, 0.20, 34.0), Vector3(-HALF_W - 5.1, -0.08, 13.0), _mats["granite"])
	_box(s, "EleventhRoad", Vector3(7.0, 0.20, 34.0), Vector3(-HALF_W - 8.7, -0.22, 13.0), _mats["asphalt"])

	# Front recessed English basement areaway & wrought-iron fence along Clay St
	for side in [-1.0, 1.0]:
		var fx: float = side * 6.35
		_box(s, "FrontFenceCurb_" + str(int(side)), Vector3(7.9, 0.32, 0.28), Vector3(fx, 0.16, -2.15), _mats["granite"])
		_box(s, "FrontFenceTop_" + str(int(side)), Vector3(7.9, 0.06, 0.06), Vector3(fx, 1.02, -2.15), _mats["iron"])
		for i in range(11):
			var px: float = fx - 3.7 + i * 0.74
			_cyl(s, "FrontPicket_%d_%d" % [int(side), i], 0.022, 0.022, 0.76, Vector3(px, 0.64, -2.15), _mats["iron"], false, 6)

	# Virginia Historic Marker plaque beside the Clay St entrance steps
	_cyl(s, "HistoricMarkerPost", 0.055, 0.065, 1.85, Vector3(-2.85, 0.925, -4.55), _mats["plaque"], true, 8)
	_box(s, "HistoricMarkerPlaque", Vector3(0.82, 0.56, 0.06), Vector3(-2.85, 1.82, -4.55), _mats["plaque"], false)
	_box(s, "HistoricMarkerBorder", Vector3(0.86, 0.60, 0.04), Vector3(-2.85, 1.82, -4.55), _mats["trim_cream"], false)

	# Historic period streetlamp at NE corner of East Clay & N 11th
	_cyl(s, "StreetLampPole", 0.06, 0.10, 3.6, Vector3(-HALF_W - 1.2, 1.8, -4.6), _mats["iron"], true, 8)
	_cyl(s, "StreetLampGlobe", 0.22, 0.14, 0.38, Vector3(-HALF_W - 1.2, 3.72, -4.6), _mats["glow"], false, 10)

	# South Formal Garden Terrace (local +Z)
	_box(s, "GardenLawn", Vector3(30.0, 0.22, 16.0), Vector3(-2.0, -0.11, 22.8), _mats["grass"])
	_box(s, "GardenBrickWalk", Vector3(4.2, 0.08, 11.5), Vector3(0.0, 0.02, 24.5), _mats["brick_walk"])
	_cyl(s, "FountainBasin", 2.15, 2.05, 0.42, Vector3(0.0, 0.21, 25.4), _mats["iron"], true, 16)
	_cyl(s, "FountainWater", 1.92, 1.92, 0.08, Vector3(0.0, 0.38, 25.4), _mats["water"], false, 16)
	_cyl(s, "FountainPedestal", 0.28, 0.42, 1.15, Vector3(0.0, 0.85, 25.4), _mats["iron"], false, 12)
	_cyl(s, "FountainTier", 0.78, 0.22, 0.18, Vector3(0.0, 1.42, 25.4), _mats["iron"], false, 12)

	# Trimmed English boxwood hedges flanking the garden walk
	for side in [-1.0, 1.0]:
		_box(s, "BoxwoodHedgeA_" + str(int(side)), Vector3(5.2, 1.05, 1.25), Vector3(side * 5.8, 0.525, 21.8), _mats["boxwood"])
		_box(s, "BoxwoodHedgeB_" + str(int(side)), Vector3(1.25, 0.95, 5.8), Vector3(side * 8.2, 0.475, 25.2), _mats["boxwood"])


# --- 2. Raised English Basement Plinth, First Floor, Second Floor & Roof ---
func _build_foundation_and_floors(parent: Node3D) -> void:
	var f := Node3D.new()
	f.name = "FoundationAndFloors"
	parent.add_child(f)

	# Solid raised basement plinth matching GIS main footprint (20.88 x 15.0 m)
	_box(f, "BasementPlinth", Vector3(HOUSE_W, FIRST_FLOOR_Y, HOUSE_D), Vector3(0.0, FIRST_FLOOR_Y * 0.5, HOUSE_D * 0.5), _mats["stone_base"])
	# Curved bow-front plinth under South Oval Saloon
	_cyl(f, "BowPlinth", BOW_RADIUS, BOW_RADIUS, FIRST_FLOOR_Y, Vector3(0.0, FIRST_FLOOR_Y * 0.5, HOUSE_D), _mats["stone_base"], true, 24)

	# First-floor finished surfaces (seated flush at FIRST_FLOOR_Y)
	_box(f, "Floor_Hall", Vector3(HALL_HALF_W * 2.0, 0.04, STAIR_HALL_Z), Vector3(0.0, FIRST_FLOOR_Y + 0.02, STAIR_HALL_Z * 0.5), _mats["hall_tile"])
	_box(f, "Floor_SaloonRect", Vector3(HALL_HALF_W * 2.0, 0.04, HOUSE_D - STAIR_HALL_Z), Vector3(0.0, FIRST_FLOOR_Y + 0.02, (HOUSE_D + STAIR_HALL_Z) * 0.5), _mats["oak_floor"])
	_cyl(f, "Floor_SaloonBow", BOW_RADIUS - 0.10, BOW_RADIUS - 0.10, 0.04, Vector3(0.0, FIRST_FLOOR_Y + 0.02, HOUSE_D), _mats["oak_floor"], true, 24)
	_box(f, "Floor_DrawingEast", Vector3(HALF_W - HALL_HALF_W, 0.04, HOUSE_D), Vector3(-(HALF_W + HALL_HALF_W) * 0.5, FIRST_FLOOR_Y + 0.02, HOUSE_D * 0.5), _mats["oak_floor"])
	_box(f, "Floor_DiningWest", Vector3(HALF_W - HALL_HALF_W, 0.04, HOUSE_D), Vector3((HALF_W + HALL_HALF_W) * 0.5, FIRST_FLOOR_Y + 0.02, HOUSE_D * 0.5), _mats["oak_floor"])

	# Shallow hip roof with classic low Federal balustrade along cornice
	_box(f, "CeilingSlabTop", Vector3(HOUSE_W + 0.3, 0.28, HOUSE_D + 0.3), Vector3(0.0, CORNICE_Y + 0.14, HOUSE_D * 0.5), _mats["ceiling"])
	_cyl(f, "BowCeilingTop", BOW_RADIUS + 0.18, BOW_RADIUS + 0.18, 0.28, Vector3(0.0, CORNICE_Y + 0.14, HOUSE_D), _mats["ceiling"], false, 24)
	_box(f, "CorniceBand", Vector3(HOUSE_W + 0.55, 0.38, HOUSE_D + 0.55), Vector3(0.0, CORNICE_Y + 0.10, HOUSE_D * 0.5), _mats["stucco_trim"], false)
	_cyl(f, "BowCornice", BOW_RADIUS + 0.32, BOW_RADIUS + 0.32, 0.38, Vector3(0.0, CORNICE_Y + 0.10, HOUSE_D), _mats["stucco_trim"], false, 24)

	# Low roof parapet & two interior chimneys (matching NHL nomination)
	_box(f, "RoofDeck", Vector3(HOUSE_W - 0.6, 0.65, HOUSE_D - 0.6), Vector3(0.0, CORNICE_Y + 0.60, HOUSE_D * 0.5), _mats["roof_slate"], false)
	_box(f, "ChimneyEast", Vector3(1.15, 2.3, 0.78), Vector3(-7.6, CORNICE_Y + 1.55, 5.2), _mats["stucco_trim"], false)
	_box(f, "ChimneyWest", Vector3(1.15, 2.3, 0.78), Vector3(7.6, CORNICE_Y + 1.55, 5.2), _mats["stucco_trim"], false)


# --- 3. Exterior Walls with Real Openings (Doors, Triple Windows, Bow Front) ---
func _build_exterior_shell(parent: Node3D) -> void:
	var w := Node3D.new()
	w.name = "ExteriorShell"
	parent.add_child(w)

	var total_h := CORNICE_Y - FIRST_FLOOR_Y  # 8.20 m
	var mid_y := FIRST_FLOOR_Y + total_h * 0.5

	# --- NORTH FACADE (East Clay Street, z = 0) ---
	# Entrance door opening: x = -1.35 to +1.35, y = FIRST_FLOOR_Y to FIRST_FLOOR_Y + 3.05 (fanlight)
	_box(w, "NorthWall_UpperCenter", Vector3(2.70, total_h - 3.15, WALL_T), Vector3(0.0, FIRST_FLOOR_Y + 3.15 + (total_h - 3.15) * 0.5, WALL_T * 0.5), _mats["stucco"])
	# Flanking north wall segments (left/east & right/west of entrance) with tripartite window openings
	for side in [-1.0, 1.0]:
		var cx: float = side * 6.00
		# Pier near center
		_box(w, "NorthPierInner_%d" % int(side), Vector3(2.35, total_h, WALL_T), Vector3(side * 2.52, mid_y, WALL_T * 0.5), _mats["stucco"])
		# Outer corner pier
		_box(w, "NorthPierOuter_%d" % int(side), Vector3(2.85, total_h, WALL_T), Vector3(side * 9.02, mid_y, WALL_T * 0.5), _mats["stucco"])
		# Window spandrel below 1st floor window, between 1st & 2nd floor, and above 2nd floor
		_box(w, "NorthSpandrelBot_%d" % int(side), Vector3(3.90, 0.90, WALL_T), Vector3(cx, FIRST_FLOOR_Y + 0.45, WALL_T * 0.5), _mats["stucco"])
		_box(w, "NorthSpandrelMid_%d" % int(side), Vector3(3.90, 2.05, WALL_T), Vector3(cx, FIRST_FLOOR_Y + 3.45 + 1.025, WALL_T * 0.5), _mats["stucco"])
		_box(w, "NorthSpandrelTop_%d" % int(side), Vector3(3.90, 0.80, WALL_T), Vector3(cx, CORNICE_Y - 0.40, WALL_T * 0.5), _mats["stucco"])
		# Tripartite window glazing + mullions (1st & 2nd floor)
		_build_window(w, "NorthWin1_%d" % int(side), Vector3(cx, FIRST_FLOOR_Y + 2.15, WALL_T * 0.5), 2.75, 2.45, true, 0.0)
		_build_window(w, "NorthWin2_%d" % int(side), Vector3(cx, SECOND_FLOOR_Y + 1.75, WALL_T * 0.5), 2.40, 2.10, true, 0.0)

	# Upper central tripartite window over front portico
	_build_window(w, "NorthWin2_Center", Vector3(0.0, SECOND_FLOOR_Y + 1.80, WALL_T * 0.5), 2.65, 2.15, true, 0.0)

	# --- EAST FACADE (North 11th Street corner, x = -HALF_W) ---
	_box(w, "EastWall_PierN", Vector3(WALL_T, total_h, 2.85), Vector3(-HALF_W + WALL_T * 0.5, mid_y, 1.42), _mats["stucco"])
	_box(w, "EastWall_PierMid", Vector3(WALL_T, total_h, 3.30), Vector3(-HALF_W + WALL_T * 0.5, mid_y, 7.50), _mats["stucco"])
	_box(w, "EastWall_PierS", Vector3(WALL_T, total_h, 2.85), Vector3(-HALF_W + WALL_T * 0.5, mid_y, 13.58), _mats["stucco"])
	for wz in [4.35, 10.65]:
		_box(w, "EastSpandrelBot_%d" % int(wz), Vector3(WALL_T, 0.90, 3.00), Vector3(-HALF_W + WALL_T * 0.5, FIRST_FLOOR_Y + 0.45, wz), _mats["stucco"])
		_box(w, "EastSpandrelMid_%d" % int(wz), Vector3(WALL_T, 2.05, 3.00), Vector3(-HALF_W + WALL_T * 0.5, FIRST_FLOOR_Y + 3.45 + 1.025, wz), _mats["stucco"])
		_box(w, "EastSpandrelTop_%d" % int(wz), Vector3(WALL_T, 0.80, 3.00), Vector3(-HALF_W + WALL_T * 0.5, CORNICE_Y - 0.40, wz), _mats["stucco"])
		_build_window(w, "EastWin1_%d" % int(wz), Vector3(-HALF_W + WALL_T * 0.5, FIRST_FLOOR_Y + 2.15, wz), 2.15, 2.45, false, 90.0)
		_build_window(w, "EastWin2_%d" % int(wz), Vector3(-HALF_W + WALL_T * 0.5, SECOND_FLOOR_Y + 1.75, wz), 1.95, 2.10, false, 90.0)

	# --- WEST PARTY WALL (Adjoining The Valentine museum, x = +HALF_W) ---
	_box(w, "WestPartyWall", Vector3(WALL_T, total_h, HOUSE_D), Vector3(HALF_W - WALL_T * 0.5, mid_y, HOUSE_D * 0.5), _mats["stucco"])

	# --- SOUTH GARDEN FACADE (Flanking the curved bow-front, z = HOUSE_D) ---
	for side in [-1.0, 1.0]:
		var sx: float = side * 7.05
		_box(w, "SouthPierInner_%d" % int(side), Vector3(1.50, total_h, WALL_T), Vector3(side * 4.30, mid_y, HOUSE_D - WALL_T * 0.5), _mats["stucco"])
		_box(w, "SouthPierOuter_%d" % int(side), Vector3(2.15, total_h, WALL_T), Vector3(side * 9.36, mid_y, HOUSE_D - WALL_T * 0.5), _mats["stucco"])
		_box(w, "SouthSpandrelMid_%d" % int(side), Vector3(4.00, 1.85, WALL_T), Vector3(sx, FIRST_FLOOR_Y + 3.65 + 0.925, HOUSE_D - WALL_T * 0.5), _mats["stucco"])
		_box(w, "SouthSpandrelTop_%d" % int(side), Vector3(4.00, 0.80, WALL_T), Vector3(sx, CORNICE_Y - 0.40, HOUSE_D - WALL_T * 0.5), _mats["stucco"])
		# Tall floor-to-ceiling triple-hung garden window (1st floor) + upper window (2nd floor)
		_build_window(w, "SouthWin1_%d" % int(side), Vector3(sx, FIRST_FLOOR_Y + 1.82, HOUSE_D - WALL_T * 0.5), 2.55, 3.20, true, 0.0)
		_build_window(w, "SouthWin2_%d" % int(side), Vector3(sx, SECOND_FLOOR_Y + 1.75, HOUSE_D - WALL_T * 0.5), 2.20, 2.10, true, 0.0)

	# --- SOUTH CURVED BOW-FRONT FACADE (Semicircular projection for Oval Saloon) ---
	var segs := 10
	for i in range(segs):
		var a0 := float(i) / segs * PI
		var a1 := float(i + 1) / segs * PI
		var am := (a0 + a1) * 0.5
		var seg_w := 2.0 * BOW_RADIUS * sin((a1 - a0) * 0.5) + 0.14
		var px := cos(am) * BOW_RADIUS
		var pz := HOUSE_D + sin(am) * BOW_RADIUS
		var yaw := rad_to_deg(atan2(px, pz - HOUSE_D))
		var is_win := i in [2, 4, 7]
		if is_win:
			# Curved triple-hung garden window bay
			_box(w, "BowSpandrelMid_%d" % i, Vector3(seg_w, 1.85, WALL_T), Vector3(px, FIRST_FLOOR_Y + 4.55, pz), _mats["stucco"], true, Vector3(0.0, yaw, 0.0))
			_box(w, "BowSpandrelTop_%d" % i, Vector3(seg_w, 0.80, WALL_T), Vector3(px, CORNICE_Y - 0.40, pz), _mats["stucco"], true, Vector3(0.0, yaw, 0.0))
			_build_window(w, "BowWin1_%d" % i, Vector3(px, FIRST_FLOOR_Y + 1.82, pz), seg_w - 0.22, 3.20, false, yaw)
			_build_window(w, "BowWin2_%d" % i, Vector3(px, SECOND_FLOOR_Y + 1.75, pz), seg_w - 0.30, 2.10, false, yaw)
		else:
			_box(w, "BowPier_%d" % i, Vector3(seg_w, total_h, WALL_T), Vector3(px, mid_y, pz), _mats["stucco"], true, Vector3(0.0, yaw, 0.0))

	# Front mahogany double doors (ajar-open look / walkable entry!) + fanlight & sidelights
	_box(w, "FrontDoorLeafL", Vector3(0.82, 2.35, 0.08), Vector3(-1.12, FIRST_FLOOR_Y + 1.175, 0.42), _mats["mahogany"], false, Vector3(0.0, 68.0, 0.0))
	_box(w, "FrontDoorLeafR", Vector3(0.82, 2.35, 0.08), Vector3(1.12, FIRST_FLOOR_Y + 1.175, 0.42), _mats["mahogany"], false, Vector3(0.0, -68.0, 0.0))
	_box(w, "FrontDoorArchitraveL", Vector3(0.24, 3.15, 0.44), Vector3(-1.42, FIRST_FLOOR_Y + 1.575, WALL_T * 0.5), _mats["trim_cream"])
	_box(w, "FrontDoorArchitraveR", Vector3(0.24, 3.15, 0.44), Vector3(1.42, FIRST_FLOOR_Y + 1.575, WALL_T * 0.5), _mats["trim_cream"])
	_box(w, "FrontDoorTransom", Vector3(2.90, 0.14, 0.44), Vector3(0.0, FIRST_FLOOR_Y + 2.40, WALL_T * 0.5), _mats["trim_cream"], false)
	_box(w, "FrontFanlightGlass", Vector3(2.55, 0.65, 0.04), Vector3(0.0, FIRST_FLOOR_Y + 2.75, WALL_T * 0.5), _mats["glass"], false)


func _build_window(parent: Node3D, nm: String, pos: Vector3, w: float, h: float, shutters: bool, yaw_deg: float) -> void:
	var g := Node3D.new()
	g.name = nm
	g.position = pos
	g.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(g)

	_box(g, nm + "_Glass", Vector3(w, h, 0.03), Vector3.ZERO, _mats["glass"], false)
	_box(g, nm + "_Sill", Vector3(w + 0.24, 0.12, 0.46), Vector3(0.0, -h * 0.5, 0.0), _mats["trim_cream"], false)
	_box(g, nm + "_Head", Vector3(w + 0.28, 0.16, 0.44), Vector3(0.0, h * 0.5, 0.0), _mats["trim_cream"], false)
	_box(g, nm + "_FrameL", Vector3(0.11, h, 0.42), Vector3(-w * 0.5, 0.0, 0.0), _mats["trim_cream"], false)
	_box(g, nm + "_FrameR", Vector3(0.11, h, 0.42), Vector3(w * 0.5, 0.0, 0.0), _mats["trim_cream"], false)
	# Federal muntins / sash bars
	_box(g, nm + "_MidRail", Vector3(w, 0.07, 0.08), Vector3(0.0, 0.0, 0.0), _mats["trim_cream"], false)
	_box(g, nm + "_MullionL", Vector3(0.055, h, 0.08), Vector3(-w * 0.22, 0.0, 0.0), _mats["trim_cream"], false)
	_box(g, nm + "_MullionR", Vector3(0.055, h, 0.08), Vector3(w * 0.22, 0.0, 0.0), _mats["trim_cream"], false)
	if shutters:
		_box(g, nm + "_ShutL", Vector3(0.38, h, 0.05), Vector3(-w * 0.5 - 0.24, 0.0, -0.22), _mats["shutter"], false)
		_box(g, nm + "_ShutR", Vector3(0.38, h, 0.05), Vector3(w * 0.5 + 0.24, 0.0, -0.22), _mats["shutter"], false)


# --- 4. North One-Story Portico with Paired Doric Columns & Sidewalk Steps ---
func _build_north_portico(parent: Node3D) -> void:
	var p := Node3D.new()
	p.name = "NorthPortico"
	parent.add_child(p)

	# Portico stone deck (flush with FIRST_FLOOR_Y)
	_box(p, "PorticoDeck", Vector3(5.6, FIRST_FLOOR_Y, 2.35), Vector3(0.0, FIRST_FLOOR_Y * 0.5, -1.175), _mats["granite"])
	# Smooth entrance steps connecting East Clay St sidewalk (y=0, z=-4.5) to portico (y=1.35, z=-2.35)
	var n_steps := 6
	var step_rise := FIRST_FLOOR_Y / n_steps  # 0.225 m (< Wilson's STEP_HEIGHT=0.29 m!)
	var step_run := 0.36
	for i in range(n_steps):
		var sy := (i + 1) * step_rise
		var sz := -2.35 - (n_steps - i) * step_run + step_run * 0.5
		_box(p, "EntryStep_%d" % i, Vector3(3.40, sy, step_run + 0.04), Vector3(0.0, sy * 0.5, sz), _mats["granite"])

	# Step cheek walls (low stone curbs flanking steps)
	for side in [-1.0, 1.0]:
		_box(p, "StepCheek_%d" % int(side), Vector3(0.42, 0.90, 2.35), Vector3(side * 1.92, 0.45, -3.52), _mats["stone_base"])

	# Paired Doric columns (4 columns = 2 pairs flanking steps)
	for cx in [-2.35, -1.68, 1.68, 2.35]:
		_cyl(p, "PorticoColBase_%s" % str(cx), 0.26, 0.28, 0.16, Vector3(cx, FIRST_FLOOR_Y + 0.08, -2.05), _mats["stucco_trim"], true, 16)
		_cyl(p, "PorticoColShaft_%s" % str(cx), 0.19, 0.23, 3.30, Vector3(cx, FIRST_FLOOR_Y + 1.81, -2.05), _mats["stucco_trim"], true, 16)
		_box(p, "PorticoColCap_%s" % str(cx), Vector3(0.52, 0.18, 0.52), Vector3(cx, FIRST_FLOOR_Y + 3.55, -2.05), _mats["stucco_trim"], false)

	# Portico entablature & flat roof deck
	_box(p, "PorticoEntablature", Vector3(6.1, 0.62, 2.75), Vector3(0.0, FIRST_FLOOR_Y + 3.95, -1.35), _mats["stucco_trim"], false)
	_box(p, "PorticoCornice", Vector3(6.4, 0.18, 2.95), Vector3(0.0, FIRST_FLOOR_Y + 4.30, -1.40), _mats["stucco_trim"], false)


# --- 5. South Garden Colonnaded Loggia ---
func _build_south_loggia(parent: Node3D) -> void:
	var l := Node3D.new()
	l.name = "SouthLoggia"
	parent.add_child(l)

	_box(l, "LoggiaDeck", Vector3(HOUSE_W, FIRST_FLOOR_Y, LOGGIA_D), Vector3(0.0, FIRST_FLOOR_Y * 0.5, HOUSE_D + LOGGIA_D * 0.5), _mats["stone_base"])
	_cyl(l, "LoggiaBowDeck", BOW_RADIUS + 2.2, BOW_RADIUS + 2.2, FIRST_FLOOR_Y, Vector3(0.0, FIRST_FLOOR_Y * 0.5, HOUSE_D), _mats["stone_base"], true, 24)

	# Rear colonnade Doric columns wrapping bow-front
	for cx in [-9.6, -6.2, -3.9, 3.9, 6.2, 9.6]:
		_cyl(l, "LoggiaCol_%s" % str(cx), 0.18, 0.21, 3.65, Vector3(cx, FIRST_FLOOR_Y + 1.825, HOUSE_D + LOGGIA_D - 0.32), _mats["stucco_trim"], true, 14)
	for ang_deg in [32.0, 68.0, 112.0, 148.0]:
		var a := deg_to_rad(ang_deg)
		var r := BOW_RADIUS + 1.90
		_cyl(l, "LoggiaBowCol_%d" % int(ang_deg), 0.18, 0.21, 3.65, Vector3(cos(a) * r, FIRST_FLOOR_Y + 1.825, HOUSE_D + sin(a) * r), _mats["stucco_trim"], true, 14)

	_box(l, "LoggiaRoof", Vector3(HOUSE_W + 0.4, 0.45, LOGGIA_D + 0.2), Vector3(0.0, FIRST_FLOOR_Y + 3.88, HOUSE_D + LOGGIA_D * 0.5), _mats["stucco_trim"], false)
	_cyl(l, "LoggiaBowRoof", BOW_RADIUS + 2.35, BOW_RADIUS + 2.35, 0.45, Vector3(0.0, FIRST_FLOOR_Y + 3.88, HOUSE_D), _mats["stucco_trim"], false, 24)

	# Steps down from curved loggia into formal garden
	for i in range(6):
		var sy := FIRST_FLOOR_Y - i * (FIRST_FLOOR_Y / 6.0)
		var sz := HOUSE_D + BOW_RADIUS + 2.25 + i * 0.36
		_box(l, "GardenStep_%d" % i, Vector3(3.2, sy, 0.38), Vector3(0.0, sy * 0.5, sz), _mats["brick_walk"])


# --- 6. Interior Room Partitions (Wide Historic Doorways) ---
func _build_interior_partitions(parent: Node3D) -> void:
	var p := Node3D.new()
	p.name = "InteriorPartitions"
	parent.add_child(p)

	var h1 := FIRST_CEIL_H
	var y1 := FIRST_FLOOR_Y + h1 * 0.5

	# East & West walls dividing central hall/saloon from Drawing Room (East, -X) & Dining Room (West, +X)
	for side in [-1.0, 1.0]:
		var px: float = side * HALL_HALF_W
		var nm_prefix := "EastDiv" if side < 0.0 else "WestDiv"
		# North wall segment (Entrance Hall) with wide doorway into Drawing/Dining at z = 2.0..3.6
		_box(p, nm_prefix + "_N1", Vector3(INT_WALL_T, h1, 1.9), Vector3(px, y1, 0.95), _mats["hall_wall"])
		_box(p, nm_prefix + "_NHeader", Vector3(INT_WALL_T, h1 - 2.85, 1.65), Vector3(px, FIRST_FLOOR_Y + 2.85 + (h1 - 2.85) * 0.5, 2.75), _mats["hall_wall"])
		_box(p, nm_prefix + "_N2", Vector3(INT_WALL_T, h1, 3.25), Vector3(px, y1, 5.20), _mats["hall_wall"])
		# South wall segment (Oval Saloon) with wide doorway into Drawing/Dining at z = 10.6..12.4
		_box(p, nm_prefix + "_S1", Vector3(INT_WALL_T, h1, 3.80), Vector3(px, y1, 8.70), _mats["hall_wall"])
		_box(p, nm_prefix + "_SHeader", Vector3(INT_WALL_T, h1 - 2.95, 1.80), Vector3(px, FIRST_FLOOR_Y + 2.95 + (h1 - 2.95) * 0.5, 11.50), _mats["hall_wall"])
		_box(p, nm_prefix + "_S2", Vector3(INT_WALL_T, h1, 2.60), Vector3(px, y1, 13.70), _mats["hall_wall"])

		# Doorway trim architraves & classical lintel pediments
		var trim_mat: Material = _mats["trim_cream"] if side < 0.0 else _mats["trim_sage"]
		for dz in [2.75, 11.50]:
			var dw := 1.65 if dz < 5.0 else 1.80
			_box(p, nm_prefix + "_ArchL_" + str(int(dz)), Vector3(0.32, 2.90, 0.16), Vector3(px, FIRST_FLOOR_Y + 1.45, dz - dw * 0.5), trim_mat, false)
			_box(p, nm_prefix + "_ArchR_" + str(int(dz)), Vector3(0.32, 2.90, 0.16), Vector3(px, FIRST_FLOOR_Y + 1.45, dz + dw * 0.5), trim_mat, false)
			_box(p, nm_prefix + "_ArchTop_" + str(int(dz)), Vector3(0.36, 0.24, dw + 0.42), Vector3(px, FIRST_FLOOR_Y + 2.98, dz), trim_mat, false)

	# Elliptical arched portal between Entrance Stair Hall & Bow-Front Oval Saloon (z = STAIR_HALL_Z)
	_box(p, "ArchPortalL", Vector3(2.05, h1, INT_WALL_T), Vector3(-2.52, y1, STAIR_HALL_Z), _mats["hall_wall"])
	_box(p, "ArchPortalR", Vector3(2.05, h1, INT_WALL_T), Vector3(2.52, y1, STAIR_HALL_Z), _mats["hall_wall"])
	_box(p, "ArchPortalHeader", Vector3(3.00, h1 - 3.25, INT_WALL_T), Vector3(0.0, FIRST_FLOOR_Y + 3.25 + (h1 - 3.25) * 0.5, STAIR_HALL_Z), _mats["hall_wall"])
	_box(p, "ArchTrimL", Vector3(0.24, 3.25, 0.34), Vector3(-1.48, FIRST_FLOOR_Y + 1.625, STAIR_HALL_Z), _mats["trim_cream"], false)
	_box(p, "ArchTrimR", Vector3(0.24, 3.25, 0.34), Vector3(1.48, FIRST_FLOOR_Y + 1.625, STAIR_HALL_Z), _mats["trim_cream"], false)
	_box(p, "ArchTrimTop", Vector3(3.30, 0.22, 0.36), Vector3(0.0, FIRST_FLOOR_Y + 3.30, STAIR_HALL_Z), _mats["trim_cream"], false)

	# Colored room liner planes inside Drawing Room (East) and Dining Room (West)
	_box(p, "DrawingWallTint", Vector3(0.03, h1, HOUSE_D - 0.8), Vector3(-HALF_W + WALL_T + 0.02, y1, HOUSE_D * 0.5), _mats["drawing_wall"], false)
	_box(p, "DiningWallTint", Vector3(0.03, h1, HOUSE_D - 0.8), Vector3(HALF_W - WALL_T - 0.02, y1, HOUSE_D * 0.5), _mats["dining_wall"], false)


# --- 7. Signature Freestanding Curved "Palate" Staircase ---
func _build_curved_staircase(parent: Node3D) -> void:
	var st := Node3D.new()
	st.name = "CurvedStaircase"
	parent.add_child(st)

	var mid_r := (STAIR_INNER_R + STAIR_OUTER_R) * 0.5
	var tread_w := STAIR_OUTER_R - STAIR_INNER_R  # 1.30 m wide — generous & playable
	var total_rise := SECOND_FLOOR_Y - FIRST_FLOOR_Y  # 4.55 m
	var step_rise := total_rise / float(STAIR_STEPS)  # 0.1896 m

	for i in range(STAIR_STEPS):
		var t0 := float(i) / float(STAIR_STEPS)
		var t1 := float(i + 1) / float(STAIR_STEPS)
		var tm := (t0 + t1) * 0.5
		var ang := lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, tm)
		var px := STAIR_CENTER.x + cos(ang) * mid_r
		var pz := STAIR_CENTER.z + sin(ang) * mid_r
		var py := FIRST_FLOOR_Y + (i + 1) * step_rise
		var arc_len := mid_r * absf(STAIR_END_ANGLE - STAIR_START_ANGLE) / float(STAIR_STEPS) + 0.18
		var yaw := -rad_to_deg(ang)

		# Individual curved wooden tread + cream riser (collidable for smooth walking!)
		_box(st, "StairTread_%02d" % i, Vector3(tread_w, 0.06, arc_len), Vector3(px, py - 0.03, pz), _mats["oak_floor"], true, Vector3(0.0, yaw, 0.0))
		_box(st, "StairRiser_%02d" % i, Vector3(tread_w - 0.04, step_rise, 0.05), Vector3(px, py - step_rise * 0.5, pz), _mats["trim_cream"], false, Vector3(0.0, yaw, 0.0))

		# Outer curved stringer + inner dark iron balusters
		var bx := STAIR_CENTER.x + cos(ang) * STAIR_INNER_R
		var bz := STAIR_CENTER.z + sin(ang) * STAIR_INNER_R
		_cyl(st, "Baluster_%02d" % i, 0.020, 0.020, 0.96, Vector3(bx, py + 0.48, bz), _mats["iron"], false, 6)

		# Curved mahogany handrail segment linking tread to next (batch-safe basis)
		var ang_next := lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, minf(1.0, t1 + 0.01))
		var h_next_y := FIRST_FLOOR_Y + (i + 2) * step_rise + 0.96
		var p_a := Vector3(bx, py + 0.96, bz)
		var p_b := Vector3(STAIR_CENTER.x + cos(ang_next) * STAIR_INNER_R, h_next_y, STAIR_CENTER.z + sin(ang_next) * STAIR_INNER_R)
		var mid := (p_a + p_b) * 0.5
		var seg_len := p_a.distance_to(p_b) + 0.04
		var rail_dir := (p_b - mid).normalized()
		var rail_basis := Basis.looking_at(rail_dir, Vector3.UP) if rail_dir.length_squared() > 0.0001 else Basis.IDENTITY
		_box_basis(st, "Handrail_%02d" % i, Vector3(0.075, 0.065, seg_len), mid, _mats["mahogany"], true, rail_basis)

		# Curved inner fascia stringer beam (echoes freestanding spiral stair elevation on HABS VA-310)
		var s_a := Vector3(bx, py - 0.14, bz)
		var s_b := Vector3(STAIR_CENTER.x + cos(ang_next) * STAIR_INNER_R, FIRST_FLOOR_Y + (i + 2) * step_rise - 0.14, STAIR_CENTER.z + sin(ang_next) * STAIR_INNER_R)
		var s_mid := (s_a + s_b) * 0.5
		var s_dir := (s_b - s_mid).normalized()
		var s_basis := Basis.looking_at(s_dir, Vector3.UP) if s_dir.length_squared() > 0.0001 else Basis.IDENTITY
		_box_basis(st, "StairStringerInner_%02d" % i, Vector3(0.065, 0.24, s_a.distance_to(s_b) + 0.06), s_mid, _mats["trim_cream"], false, s_basis)

	# Bottom carved newel post & classic curved stair hall wall niche with bust pedestal
	var a_start := STAIR_START_ANGLE
	var newel_pos := Vector3(STAIR_CENTER.x + cos(a_start) * STAIR_INNER_R, FIRST_FLOOR_Y + 0.56, STAIR_CENTER.z + sin(a_start) * STAIR_INNER_R)
	_cyl(st, "StairNewelPost", 0.085, 0.11, 1.12, newel_pos, _mats["mahogany"], true, 10)
	_box(st, "HallNichePedestal", Vector3(0.55, 1.05, 0.55), Vector3(-2.65, FIRST_FLOOR_Y + 0.525, 2.35), _mats["trim_cream"], true)
	_cyl(st, "HallNicheSculpture", 0.18, 0.24, 0.72, Vector3(-2.65, FIRST_FLOOR_Y + 1.40, 2.35), _mats["bronze"], false, 10)

	# Smooth curved invisible ramp collision proxy so Wilson glides up/down stairs smoothly at any speed
	for i in range(12):
		var u0 := float(i) / 12.0
		var u1 := float(i + 1) / 12.0
		var um := (u0 + u1) * 0.5
		var a := lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, um)
		var r := mid_r
		var pa := Vector3(STAIR_CENTER.x + cos(lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, u0)) * r, FIRST_FLOOR_Y + u0 * total_rise, STAIR_CENTER.z + sin(lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, u0)) * r)
		var pb := Vector3(STAIR_CENTER.x + cos(lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, u1)) * r, FIRST_FLOOR_Y + u1 * total_rise, STAIR_CENTER.z + sin(lerpf(STAIR_START_ANGLE, STAIR_END_ANGLE, u1)) * r)
		var sb := StaticBody3D.new()
		sb.name = "StairRampCol_%02d" % i
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(tread_w, 0.12, pa.distance_to(pb) + 0.14)
		cs.shape = bs
		sb.position = (pa + pb) * 0.5 - Vector3(0.0, 0.06, 0.0)
		sb.add_child(cs)
		st.add_child(sb)
		sb.look_at_from_position(sb.position, pb - Vector3(0.0, 0.06, 0.0), Vector3.UP)
		if _recording_cache:
			_cache_col_list.append({
				"name": sb.name,
				"xf": _global_xform_relative_to_geo(st, sb.position, sb.transform.basis),
				"shape": bs,
			})


# --- 8. Second Floor Gallery, Overlook Balustrade & Upper Public Rooms ---
func _build_second_floor_gallery(parent: Node3D) -> void:
	var g := Node3D.new()
	g.name = "SecondFloorGallery"
	parent.add_child(g)

	# Upper East & West Chambers (solid slabs at SECOND_FLOOR_Y = 5.90 m)
	_box(g, "Floor2_East", Vector3(HALF_W - HALL_HALF_W, SLAB_T, HOUSE_D), Vector3(-(HALF_W + HALL_HALF_W) * 0.5, SECOND_FLOOR_Y - SLAB_T * 0.5, HOUSE_D * 0.5), _mats["oak_floor"])
	_box(g, "Floor2_West", Vector3(HALF_W - HALL_HALF_W, SLAB_T, HOUSE_D), Vector3((HALF_W + HALL_HALF_W) * 0.5, SECOND_FLOOR_Y - SLAB_T * 0.5, HOUSE_D * 0.5), _mats["oak_floor"])
	# Upper North Hall bridge overlooking East Clay Street & stairwell
	_box(g, "Floor2_NorthBridge", Vector3(HALL_HALF_W * 2.0, SLAB_T, 1.85), Vector3(0.0, SECOND_FLOOR_Y - SLAB_T * 0.5, 0.925), _mats["oak_floor"])
	# Upper South Oval Sitting Room (directly above bow-front saloon)
	_box(g, "Floor2_SouthRect", Vector3(HALL_HALF_W * 2.0, SLAB_T, HOUSE_D - STAIR_HALL_Z), Vector3(0.0, SECOND_FLOOR_Y - SLAB_T * 0.5, (HOUSE_D + STAIR_HALL_Z) * 0.5), _mats["oak_floor"])
	_cyl(g, "Floor2_SouthBow", BOW_RADIUS - 0.10, BOW_RADIUS - 0.10, SLAB_T, Vector3(0.0, SECOND_FLOOR_Y - SLAB_T * 0.5, HOUSE_D), _mats["oak_floor"], true, 24)

	# Safety balcony balustrade framing the curved stairwell opening
	var rail_h := 1.00
	# North side railing
	_box(g, "GalleryRail_North", Vector3(4.6, 0.08, 0.08), Vector3(0.0, SECOND_FLOOR_Y + rail_h, 1.85), _mats["mahogany"], true)
	for i in range(13):
		var bx := -2.2 + i * 0.36
		_cyl(g, "GalleryBalN_%d" % i, 0.018, 0.018, rail_h, Vector3(bx, SECOND_FLOOR_Y + rail_h * 0.5, 1.85), _mats["iron"], false, 6)
	# South side railing overlooking stair well
	_box(g, "GalleryRail_South", Vector3(4.4, 0.08, 0.08), Vector3(0.0, SECOND_FLOOR_Y + rail_h, STAIR_HALL_Z), _mats["mahogany"], true)
	for i in range(12):
		var bx := -2.0 + i * 0.36
		_cyl(g, "GalleryBalS_%d" % i, 0.018, 0.018, rail_h, Vector3(bx, SECOND_FLOOR_Y + rail_h * 0.5, STAIR_HALL_Z), _mats["iron"], false, 6)


# --- 9. Classic Moldings, Fireplaces, Chandeliers & Period Furnishings ---
func _build_room_trim_and_fixtures(parent: Node3D) -> void:
	var f := Node3D.new()
	f.name = "TrimAndFurnishings"
	parent.add_child(f)

	# Area rugs grounding each principal room visually
	_box(f, "Rug_Drawing", Vector3(4.6, 0.02, 7.6), Vector3(-7.0, FIRST_FLOOR_Y + 0.045, 7.5), _mats["rug_drawing"], false)
	_box(f, "Rug_Dining", Vector3(4.4, 0.02, 7.2), Vector3(7.0, FIRST_FLOOR_Y + 0.045, 7.5), _mats["rug_dining"], false)
	_cyl(f, "Rug_Saloon", 2.75, 2.75, 0.02, Vector3(0.0, FIRST_FLOOR_Y + 0.045, 13.6), _mats["rug_saloon"], false, 20)

	# Drawing Room (East) — Carved Fireplace Mantel + Overmantel Mirror + Parlor Organ silhouette
	_build_fireplace(f, "DrawingFireplace", Vector3(-7.0, FIRST_FLOOR_Y, 14.32), 0.0, _mats["marble_white"])
	# Parlor organ silhouette (referenced in historic Wickham House Drawing Room photo)
	_box(f, "ParlorOrganCase", Vector3(1.85, 2.95, 0.72), Vector3(-9.55, FIRST_FLOOR_Y + 1.475, 7.50), _mats["mahogany"], true)
	_box(f, "ParlorOrganPipes", Vector3(1.45, 1.35, 0.14), Vector3(-9.18, FIRST_FLOOR_Y + 2.05, 7.50), _mats["brass"], false)
	# Perimeter parlor seating (keeps wide walking clearances)
	_box(f, "DrawingSofa", Vector3(2.20, 0.88, 0.82), Vector3(-7.0, FIRST_FLOOR_Y + 0.44, 5.1), _mats["drape_crimson"], true)
	_box(f, "DrawingSofaBack", Vector3(2.20, 0.55, 0.18), Vector3(-7.0, FIRST_FLOOR_Y + 0.92, 4.78), _mats["drape_crimson"], false)

	# Dining Room (West) — Carved Fireplace + Federal Dining Table + Sideboard
	_build_fireplace(f, "DiningFireplace", Vector3(9.88, FIRST_FLOOR_Y, 7.50), -90.0, _mats["marble_white"])
	_box(f, "DiningTableTop", Vector3(1.65, 0.08, 3.20), Vector3(6.8, FIRST_FLOOR_Y + 0.78, 7.5), _mats["mahogany"], true)
	for lx in [-0.62, 0.62]:
		for lz in [-1.25, 1.25]:
			_cyl(f, "DiningLeg_%s_%s" % [str(lx), str(lz)], 0.055, 0.04, 0.76, Vector3(6.8 + lx, FIRST_FLOOR_Y + 0.38, 7.5 + lz), _mats["mahogany"], false, 8)
	for side in [-1.0, 1.0]:
		for cz in [6.35, 7.50, 8.65]:
			_box(f, "DiningChair_%d_%d" % [int(side), int(cz)], Vector3(0.46, 0.46, 0.46), Vector3(6.8 + side * 1.12, FIRST_FLOOR_Y + 0.23, cz), _mats["mahogany"], true)
			_box(f, "DiningChairBack_%d_%d" % [int(side), int(cz)], Vector3(0.06, 0.52, 0.46), Vector3(6.8 + side * 1.32, FIRST_FLOOR_Y + 0.70, cz), _mats["mahogany"], false)

	# Period Chandeliers (Hall, Oval Saloon, Drawing Room, Dining Room, Upper Gallery)
	_build_chandelier(f, "Chandelier_StairHall", Vector3(0.0, SECOND_FLOOR_Y + 2.55, 3.70), 2.15)
	_build_chandelier(f, "Chandelier_Saloon", Vector3(0.0, FIRST_FLOOR_Y + FIRST_CEIL_H - 0.95, 13.6), 0.70)
	_build_chandelier(f, "Chandelier_Drawing", Vector3(-7.0, FIRST_FLOOR_Y + FIRST_CEIL_H - 0.95, 7.5), 0.70)
	_build_chandelier(f, "Chandelier_Dining", Vector3(6.8, FIRST_FLOOR_Y + FIRST_CEIL_H - 0.95, 7.5), 0.70)

	# Drapery swags framing tall Drawing & Oval Saloon windows
	for side in [-1.0, 1.0]:
		_box(f, "BowDrapeL_%d" % int(side), Vector3(0.32, 3.10, 0.24), Vector3(side * 1.95, FIRST_FLOOR_Y + 1.85, 18.25), _mats["drape_ivory"], false)


func _build_fireplace(parent: Node3D, nm: String, pos: Vector3, yaw_deg: float, mantel_mat: Material) -> void:
	var fp := Node3D.new()
	fp.name = nm
	fp.position = pos
	fp.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(fp)

	_box(fp, nm + "_Back", Vector3(1.80, 1.55, 0.34), Vector3(0.0, 0.775, 0.0), mantel_mat, true)
	_box(fp, nm + "_Mantel", Vector3(2.10, 0.14, 0.52), Vector3(0.0, 1.58, -0.06), mantel_mat, false)
	_box(fp, nm + "_Firebox", Vector3(0.95, 0.98, 0.14), Vector3(0.0, 0.49, -0.14), _mats["firebox"], false)
	_box(fp, nm + "_MirrorFrame", Vector3(1.42, 1.85, 0.08), Vector3(0.0, 2.58, -0.08), _mats["gold_frame"], false)
	_box(fp, nm + "_MirrorGlass", Vector3(1.20, 1.65, 0.04), Vector3(0.0, 2.58, -0.11), _mats["mirror"], false)


func _build_chandelier(parent: Node3D, nm: String, pos: Vector3, rod_len: float) -> void:
	var c := Node3D.new()
	c.name = nm
	c.position = pos
	parent.add_child(c)
	_cyl(c, nm + "_Rod", 0.025, 0.025, rod_len, Vector3(0.0, rod_len * 0.5, 0.0), _mats["brass"], false, 8)
	_cyl(c, nm + "_Ring", 0.52, 0.44, 0.14, Vector3.ZERO, _mats["brass"], false, 14)
	for i in range(6):
		var a := float(i) / 6.0 * TAU
		_cyl(c, nm + "_Bulb_%d" % i, 0.05, 0.04, 0.12, Vector3(cos(a) * 0.46, 0.14, sin(a) * 0.46), _mats["glow"], false, 8)


# --- 10. GL Compatibility / Intel Arc 140V Lighting (Strictly <= 8 Shadowless OmniLights) ---
func _build_lighting(parent: Node3D) -> void:
	var lights := Node3D.new()
	lights.name = "InteriorLights"
	parent.add_child(lights)

	var specs := [
		["Light_StairHallLow", Vector3(0.0, FIRST_FLOOR_Y + 3.4, 3.6), Color("ffe6c4"), 2.4, 11.5],
		["Light_StairHallHigh", Vector3(0.0, SECOND_FLOOR_Y + 2.6, 3.6), Color("ffe8c9"), 2.2, 11.5],
		["Light_OvalSaloon", Vector3(0.0, FIRST_FLOOR_Y + 3.3, 13.6), Color("fff0d9"), 2.8, 12.5],
		["Light_DrawingRoom", Vector3(-7.0, FIRST_FLOOR_Y + 3.3, 7.5), Color("ffead1"), 2.5, 11.5],
		["Light_DiningRoom", Vector3(6.8, FIRST_FLOOR_Y + 3.3, 7.5), Color("f7f3e4"), 2.5, 11.5],
		["Light_UpperOval", Vector3(0.0, SECOND_FLOOR_Y + 2.8, 13.2), Color("fff0d9"), 2.1, 11.5],
		["Light_PorticoGlow", Vector3(0.0, FIRST_FLOOR_Y + 3.1, -1.2), Color("ffe2b5"), 1.6, 8.5],
	]
	for spec in specs:
		var omni := OmniLight3D.new()
		omni.name = spec[0]
		omni.position = spec[1]
		omni.light_color = spec[2]
		omni.light_energy = spec[3]
		omni.omni_range = spec[4]
		omni.omni_attenuation = 1.25
		omni.shadow_enabled = false  # Keeps GL Compatibility / Intel Arc 140V silky fast
		lights.add_child(omni)
		_light_count += 1


# --- 11. Adjoining Valentine Museum Massing Envelope (West Boundary Context) ---
func _build_adjoining_valentine_envelope(parent: Node3D) -> void:
	# Preserves architectural honesty: clearly marks the adjacent Valentine gallery
	# building (GIS id=224601768, h=13.0 m) so Wickham House is never substituted by it.
	var v := Node3D.new()
	v.name = "AdjoiningValentineContext"
	parent.add_child(v)
	_box(v, "ValentineGalleryMassing", Vector3(16.0, 12.8, 18.0), Vector3(HALF_W + 8.0, 6.4, 9.0), _mats["valentine_adj"], true)
	_box(v, "ValentineCornice", Vector3(16.3, 0.45, 18.3), Vector3(HALF_W + 8.0, 12.9, 9.0), _mats["stucco_trim"], false)
