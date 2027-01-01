extends Node3D
class_name EarlsMustardCampus

# Earl's Mustard Innovation Campus — modular architectural reimagining of Mayo Island.
# Branding status: APPLIED — Revised medieval royal Gothic brand kit
#   art/earls-mustard-brand-kit @ 07b75be9efeddd5fe8170f4d7451322911921a45
#   art/earls-mustard-signage-prefabs @ 027061e7430ab6ac86d7a131c515f1333911e780
#   (Superseded 87d0987 is explicitly NOT used.)
#
# Fits strictly within the existing Mayo Island terrace footprint:
#   Center: (-1040, 8.52, 223), Size: (58, 0.99, 56) -> X: [-1069, -1011], Z: [195, 251], Top Y: 9.015
# Preserves takeout ramp (-1003,8.29,203)->(-1012,8.93,203), warehouse approach
# (-999,8.43,167)->(-1001,8.55,203), kayak docks (-1000,0.85,128), riverbanks, and bridges.

const CENTER := Vector3(-1040.0, 9.02, 223.0)
const FOOTPRINT_MIN := Vector2(-1069.0, 195.0)
const FOOTPRINT_MAX := Vector2(-1011.0, 251.0)
const GROUND_Y := 9.015
const RUNWAY_Z := 205.5
const RUNWAY_Y := 9.045
const RUNWAY_X_MIN := -1067.5
const RUNWAY_X_MID1 := -1011.0
const RUNWAY_X_MID2 := -920.0
const RUNWAY_X_MAX := -880.0
const RUNWAY_Y_MID2 := 8.10
const RUNWAY_Y_EAST := 4.40
const RUNWAY_LEN := 187.5
const RUNWAY_W := 8.5
const RAIL_A := Vector3(-879.0, 13.8, -86.0)
const RAIL_B := Vector3(-895.0, 13.8, 412.0)
const RAIL_GIRDER_BOTTOM_Y := 11.765
const COLLISION_LAYER := 8

const LOD_DETAIL_END := 120.0
const LOD_PROXY_BEGIN := 112.0

const BRAND_KIT_SHA := "07b75be9efeddd5fe8170f4d7451322911921a45"
const SIGNAGE_PREFABS_SHA := "027061e7430ab6ac86d7a131c515f1333911e780"
const GOTHIC_ASSET_DIR := "res://assets/earls_mustard_gothic"
const ROLE_TO_SVG := {
	"campus_primary_sign": "innovation-campus-sign.svg",
	"event_banner": "event-banner.svg",
	"sponsor_crest_decal": "sponsor-decal.svg",
	"royal_seal_logo": "logo.svg",
	"promotional_poster": "promotional-poster.svg",
}

# Campus accent palette (modern glass + royal mustard gold)
const PROV_GOLD := "dca30e"
const PROV_CREAM := "f2eee4"
const PROV_INK := "23282e"
const PROV_DEEP := "b57f08"

# Verbatim event copy from First-in-Dright/data/pr_assets.json
const SLOGANS := [
	"Earl's Mustard: The safe, tested condiment for the modern urban landscape.",
	"Earl's Mustard: Approved for public consumption where regulations permit.",
	"Earl's Mustard: Meeting specification since 1923.",
	"Earl's Mustard: Consistency you can file away.",
	"Earl's Mustard: In every tube, a sealed promise.",
]

var _mats := {}
var _gothic_mats := {}
var _meshes := {}
var _colliders: Array[StaticBody3D] = []
var _signage_root: Node3D
var _signage_mounts: Array[Dictionary] = []
var _multimesh_count := 0
var _multimesh_instances := 0
var _lod_detail_nodes := 0
var _lod_proxy_nodes := 0
var _accent_lights := 0
var _tri_estimate := 0
var _batched_sources_collapsed := 0
var _batched_groups_created := 0
var _gothic_mounts_applied := 0
var _plaque_positions: Array[Vector3] = []

func build(host_world: Node = null) -> void:
	name = "EarlsMustardCampus"
	_signage_root = Node3D.new()
	_signage_root.name = "SignageMounts"
	add_child(_signage_root)

	_init_palette()
	_init_meshes()
	_load_gothic_brand_materials()

	_build_ground_and_plazas()
	_build_yellow_runway()
	_build_research_building_a()
	_build_research_building_b()
	_build_control_pavilion()
	_build_solar_canopies()
	_build_tasting_pavilion()
	_build_courtyard_water_and_planters()
	_build_public_art()
	_build_signage()
	_build_street_furniture_and_lights()
	_build_campus_trees()
	_build_flush_runway_plaques()

	_apply_gothic_brand_kit()
	_batch_static_mesh_parts()

	# If mounted inside james_open_world.gd, preserve the two paved approach beams
	if host_world != null and host_world.get("crossing") != null:
		var b = host_world.crossing
		b.beam(Vector3(-1003, 8.29, 203), Vector3(-1012, 8.93, 203), 6.0, 0.18, "c8ae7c", true)
		b.beam(Vector3(-999, 8.43, 167), Vector3(-1001, 8.55, 203), 4.7, 0.12, "c9b490", true)

func get_plaque_positions() -> Array[Vector3]:
	return _plaque_positions

## Metadata registry of replaceable signage quad surfaces prepared for the upcoming
## medieval royal Gothic brand kit. Apply textures directly to `SignageMounts/<slot_id>`.
func get_signage_mounts() -> Array[Dictionary]:
	return _signage_mounts

## Apply a future brand texture cleanly to a named replaceable signage mount slot.
func apply_signage_texture(slot_id: String, tex: Texture2D, emission_energy := 0.34, alpha_scissor := false) -> bool:
	var node := _signage_root.get_node_or_null(slot_id) as MeshInstance3D
	if node == null or tex == null:
		return false
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.52
	mat.metallic = 0.06
	mat.emission_enabled = true
	mat.emission_texture = tex
	mat.emission_energy_multiplier = emission_energy
	if alpha_scissor:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.25
	node.material_override = mat
	return true

func _runway_y_at(x: float) -> float:
	if x <= RUNWAY_X_MID1:
		return RUNWAY_Y
	if x <= RUNWAY_X_MID2:
		var t := (x - RUNWAY_X_MID1) / (RUNWAY_X_MID2 - RUNWAY_X_MID1)
		return lerpf(RUNWAY_Y, RUNWAY_Y_MID2, t)
	var t2 := clampf((x - RUNWAY_X_MID2) / (RUNWAY_X_MAX - RUNWAY_X_MID2), 0.0, 1.0)
	return lerpf(RUNWAY_Y_MID2, RUNWAY_Y_EAST, t2)

func _rail_center_at_runway() -> Vector3:
	var t := (RUNWAY_Z - RAIL_A.z) / (RAIL_B.z - RAIL_A.z)
	return RAIL_A.lerp(RAIL_B, t)

## Exact game-space runway bounds for the First in Dright mission team.
func get_runway_bounds() -> Dictionary:
	var rail_c := _rail_center_at_runway()
	var under_y := _runway_y_at(rail_c.x) + 0.03
	var clr_m := snappedf(RAIL_GIRDER_BOTTOM_Y - under_y, 0.01)
	return {
		"name": "EarlsMustard_FirstInDright_Runway_09_27",
		"surface_y": RUNWAY_Y + 0.03,
		"surface_y_east": RUNWAY_Y_EAST + 0.03,
		"ground_collider_y": GROUND_Y,
		"center": [(RUNWAY_X_MIN + RUNWAY_X_MAX) * 0.5, RUNWAY_Y + 0.03, RUNWAY_Z],
		"length_m": RUNWAY_LEN,
		"width_m": RUNWAY_W,
		"heading_deg_rwy09": 90.0,
		"heading_deg_rwy27": 270.0,
		"x_min": RUNWAY_X_MIN,
		"x_max": RUNWAY_X_MAX,
		"z_min": RUNWAY_Z - RUNWAY_W * 0.5,
		"z_max": RUNWAY_Z + RUNWAY_W * 0.5,
		"threshold_09_west": [RUNWAY_X_MIN + 1.3, _runway_y_at(RUNWAY_X_MIN + 1.3) + 0.03, RUNWAY_Z],
		"threshold_27_east": [RUNWAY_X_MAX - 1.3, _runway_y_at(RUNWAY_X_MAX - 1.3) + 0.03, RUNWAY_Z],
		"profile_segments": [
			{"name": "campus_west_flat", "x0": RUNWAY_X_MIN, "x1": RUNWAY_X_MID1, "y0": RUNWAY_Y + 0.03, "y1": RUNWAY_Y + 0.03},
			{"name": "island_east_grade", "x0": RUNWAY_X_MID1, "x1": RUNWAY_X_MID2, "y0": RUNWAY_Y + 0.03, "y1": RUNWAY_Y_MID2 + 0.03},
			{"name": "train_bridge_underpass", "x0": RUNWAY_X_MID2, "x1": RUNWAY_X_MAX, "y0": RUNWAY_Y_MID2 + 0.03, "y1": RUNWAY_Y_EAST + 0.03},
		],
		"safety_shoulder_width_m": 0.96,
		"clear_corridor_z_min": 200.3,
		"clear_corridor_z_max": 211.5,
		"hazards": [
			{
				"id": "east_train_bridge",
				"type": "overhead_rail_bridge",
				"x_center": snappedf(rail_c.x, 0.01),
				"z_center": RUNWAY_Z,
				"girder_bottom_y": RAIL_GIRDER_BOTTOM_Y,
				"runway_surface_y": snappedf(under_y, 0.01),
				"vertical_clearance_m": clr_m,
				"vertical_clearance_ft": snappedf(clr_m * 3.28084, 0.1),
				"clear_span_z_min": 195.48,
				"clear_span_z_max": 217.13,
			}
		],
		"notes": "Extends full length of Mayo Island east away from 14th St / Mayo Bridge, passing under the active rail bridge at x=-888.37 (pier clear span z in [195.48, 217.13], 6.56m / 21ft 6in clearance). Dright Control sits north at z=198.3."
	}

func get_stats() -> Dictionary:
	var mesh_nodes := 0
	var label_nodes := 0
	var total_nodes := 0
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		total_nodes += 1
		if n is MeshInstance3D:
			mesh_nodes += 1
		elif n is Label3D:
			label_nodes += 1
		for c in n.get_children():
			stack.append(c)
	return {
		"total_nodes": total_nodes,
		"mesh_instance_nodes": mesh_nodes,
		"multimesh_groups": _multimesh_count,
		"multimesh_instances": _multimesh_instances,
		"label3d_nodes": label_nodes,
		"replaceable_signage_mounts": _signage_mounts.size(),
		"gothic_mounts_applied": _gothic_mounts_applied,
		"gothic_shared_materials": _gothic_mats.size(),
		"brand_kit_sha": BRAND_KIT_SHA,
		"signage_prefabs_sha": SIGNAGE_PREFABS_SHA,
		"branding_status": "gothic_07b75be_applied",
		"batched_sources_collapsed": _batched_sources_collapsed,
		"batched_groups_created": _batched_groups_created,
		"accent_omni_lights": _accent_lights,
		"collider_bodies": _colliders.size(),
		"lod_detail_nodes": _lod_detail_nodes,
		"lod_proxy_nodes": _lod_proxy_nodes,
		"estimated_triangles": _tri_estimate,
		"footprint_min": [FOOTPRINT_MIN.x, FOOTPRINT_MIN.y],
		"footprint_max": [FOOTPRINT_MAX.x, FOOTPRINT_MAX.y],
		"runway_center": [CENTER.x, RUNWAY_Y, RUNWAY_Z],
		"runway_size": [RUNWAY_LEN, RUNWAY_W],
	}

# ── Gothic Brand Kit (07b75be / 027061e) & Static Mesh Batching ─────────────

func _load_gothic_brand_materials() -> void:
	for role in ROLE_TO_SVG.keys():
		var fname: String = ROLE_TO_SVG[role]
		var path := "%s/%s" % [GOTHIC_ASSET_DIR, fname]
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():
			push_warning("Missing Gothic brand SVG: %s" % path)
			continue
		var img := Image.new()
		var err := img.load_svg_from_buffer(bytes, 1.5)
		if err != OK:
			push_warning("Failed to load Gothic SVG %s (err=%d)" % [path, err])
			continue
		var tex := ImageTexture.create_from_image(img)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.roughness = 0.48
		mat.metallic = 0.08
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.emission_enabled = true
		mat.emission_texture = tex
		mat.emission_energy_multiplier = 0.30
		_gothic_mats[role] = mat

func _apply_gothic_brand_kit() -> void:
	_gothic_mounts_applied = 0
	for m in _signage_mounts:
		var slot_id: String = m["slot_id"]
		var role: String = m["role"]
		if not _gothic_mats.has(role):
			continue
		# Some mounts live on rotated sub-pivots (e.g. hero bottle wrap)
		var node := _signage_root.get_node_or_null(slot_id) as MeshInstance3D
		if node == null:
			node = find_child(slot_id, true, false) as MeshInstance3D
		if node != null:
			node.material_override = _gothic_mats[role]
			node.set_meta("status", "gothic_07b75be_applied")
			node.set_meta("brand_kit_sha", BRAND_KIT_SHA)
			_gothic_mounts_applied += 1

func _batch_static_mesh_parts() -> void:
	# Collapse repeated static MeshInstance3D nodes and duplicate MultiMeshInstance3D
	# groups sharing the exact same (mesh, material, shadow, visibility_range) tuple
	# into batched MultiMeshInstance3D nodes. Preserves colliders, SignageMounts,
	# Label3D nodes, LOD cutoffs, and shadow casting verbatim.
	var buckets := {}
	var to_remove: Array[Node] = []

	for child in get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh == null or mi.material_override == null:
				continue
			var key := "%d|%d|%d|%.1f|%.1f" % [
				mi.mesh.get_instance_id(),
				mi.material_override.get_instance_id(),
				int(mi.cast_shadow),
				mi.visibility_range_begin,
				mi.visibility_range_end,
			]
			if not buckets.has(key):
				buckets[key] = {
					"mesh": mi.mesh,
					"mat": mi.material_override,
					"shadow": mi.cast_shadow,
					"vb": mi.visibility_range_begin,
					"vbm": mi.visibility_range_begin_margin,
					"ve": mi.visibility_range_end,
					"vem": mi.visibility_range_end_margin,
					"transforms": [] as Array[Transform3D],
					"sources": [] as Array[Node],
				}
			buckets[key]["transforms"].append(mi.transform)
			buckets[key]["sources"].append(mi)
		elif child is MultiMeshInstance3D:
			var mmi := child as MultiMeshInstance3D
			if mmi.multimesh == null or mmi.multimesh.mesh == null or mmi.material_override == null:
				continue
			var key := "%d|%d|%d|%.1f|%.1f" % [
				mmi.multimesh.mesh.get_instance_id(),
				mmi.material_override.get_instance_id(),
				int(mmi.cast_shadow),
				mmi.visibility_range_begin,
				mmi.visibility_range_end,
			]
			if not buckets.has(key):
				buckets[key] = {
					"mesh": mmi.multimesh.mesh,
					"mat": mmi.material_override,
					"shadow": mmi.cast_shadow,
					"vb": mmi.visibility_range_begin,
					"vbm": mmi.visibility_range_begin_margin,
					"ve": mmi.visibility_range_end,
					"vem": mmi.visibility_range_end_margin,
					"transforms": [] as Array[Transform3D],
					"sources": [] as Array[Node],
				}
			var mm := mmi.multimesh
			for i in mm.instance_count:
				buckets[key]["transforms"].append(mmi.transform * mm.get_instance_transform(i))
			buckets[key]["sources"].append(mmi)

	_batched_sources_collapsed = 0
	_batched_groups_created = 0
	for k in buckets.keys():
		var b: Dictionary = buckets[k]
		var srcs: Array[Node] = b["sources"]
		if srcs.size() < 2:
			continue
		var xfs: Array[Transform3D] = b["transforms"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = b["mesh"]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var batch := MultiMeshInstance3D.new()
		batch.name = "StaticBatch_%d" % _batched_groups_created
		batch.multimesh = mm
		batch.material_override = b["mat"]
		batch.cast_shadow = b["shadow"]
		batch.visibility_range_begin = b["vb"]
		batch.visibility_range_begin_margin = b["vbm"]
		batch.visibility_range_end = b["ve"]
		batch.visibility_range_end_margin = b["vem"]
		add_child(batch)
		_batched_groups_created += 1
		_batched_sources_collapsed += srcs.size()
		for s in srcs:
			to_remove.append(s)

	for r in to_remove:
		remove_child(r)
		r.queue_free()

# ── Materials & Shared Modular Meshes ────────────────────────────────────────

func _mat(key: String, color_hex: String, rough := 0.72, metal := 0.0, alpha := 1.0, emission_hex := "", emission_energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var col := Color(color_hex)
	col.a = alpha
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if alpha < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_BACK
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	if emission_hex != "":
		m.emission_enabled = true
		m.emission = Color(emission_hex)
		m.emission_energy_multiplier = emission_energy
	_mats[key] = m
	return m

func _init_palette() -> void:
	_mat("turf", "5a8a43", 0.92)
	_mat("turf_dark", "457234", 0.94)
	_mat("plaza", PROV_CREAM, 0.86)
	_mat("plaza_slate", "363b40", 0.70)
	_mat("curb", "d4cec0", 0.82)
	# Iconic bold yellow First in Dright runway preserved
	_mat("runway_yellow", PROV_GOLD, 0.54)
	_mat("runway_shoulder", "282e34", 0.84)
	_mat("runway_stripe", "f7f4eb", 0.50)
	# Ultra-modern campus accents (provisional palette awaiting Gothic kit)
	_mat("mustard_gold", "d49c0c", 0.34, 0.24)
	_mat("mustard_bright", "ebb412", 0.28, 0.18)
	_mat("mustard_deep", PROV_DEEP, 0.38, 0.28)
	_mat("brand_cream", PROV_CREAM, 0.74)
	_mat("solar_yellow", "dca310", 0.24, 0.38)
	_mat("solar_cell", "263547", 0.18, 0.55)
	_mat("steel_dark", PROV_INK, 0.42, 0.65)
	_mat("steel_brushed", "a8b0b8", 0.30, 0.78)
	_mat("brass", "c99c38", 0.26, 0.82)
	_mat("glass_curtain", "6ea8bc", 0.08, 0.18, 0.56)
	_mat("glass_pavilion", "8bc0cc", 0.07, 0.14, 0.44)
	_mat("glass_skylight", "9bcad6", 0.10, 0.12, 0.52)
	_mat("interior_core", "ede0ba", 0.78, 0.0, 1.0, "f5d273", 0.60)
	_mat("interior_slab", "dcd5c4", 0.82)
	_mat("soffit", "f0ece2", 0.76)
	_mat("timber", "9e6d3e", 0.70)
	_mat("timber_dark", "6d4928", 0.78)
	_mat("pool_water", "2a87a0", 0.06, 0.10, 0.86)
	_mat("foliage_a", "4a7c38", 0.88)
	_mat("foliage_b", "629440", 0.86)
	_mat("pollinator_gold", "e9b92c", 0.74)
	_mat("trunk", "5d4531", 0.90)
	_mat("lamp_glow", "fff0b8", 0.22, 0.0, 1.0, "ffdf6b", 2.6)
	_mat("fascia_glow", "ffe89e", 0.25, 0.0, 1.0, "f0c13a", 1.55)
	_mat("runway_light_amber", "ffc838", 0.20, 0.0, 1.0, "ffbe24", 2.8)
	_mat("runway_light_green", "4cd97a", 0.20, 0.0, 1.0, "34d96a", 2.5)
	_mat("hazard_beacon_red", "ff3b28", 0.20, 0.0, 1.0, "ff3824", 3.1)
	_mat("hazard_black", "1c1f22", 0.68, 0.18)
	_mat("hazard_yellow", "f5c418", 0.42, 0.10, 1.0, "e5b010", 0.35)
	_mat("stop_red", "cc1e1a", 0.38, 0.08, 1.0, "a61512", 0.38)
	_mat("embankment_concrete", "7c7870", 0.88)
	_mat("sign_bg", "22272d", 0.52, 0.20)
	_mat("sign_mount_surface", "2b3036", 0.58, 0.12, 1.0, "3b3526", 0.22)
	_mat("plaque_brass", "cfa43a", 0.30, 0.75)

func _init_meshes() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_meshes["box"] = box

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_meshes["quad"] = quad

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 10
	_meshes["cyl"] = cyl

	var cyl8 := CylinderMesh.new()
	cyl8.top_radius = 0.5
	cyl8.bottom_radius = 0.5
	cyl8.height = 1.0
	cyl8.radial_segments = 8
	_meshes["cyl8"] = cyl8

	var cyl12 := CylinderMesh.new()
	cyl12.top_radius = 0.5
	cyl12.bottom_radius = 0.5
	cyl12.height = 1.0
	cyl12.radial_segments = 12
	_meshes["cyl12"] = cyl12

	var cone := CylinderMesh.new()
	cone.top_radius = 0.14
	cone.bottom_radius = 0.5
	cone.height = 1.0
	cone.radial_segments = 12
	_meshes["nozzle"] = cone

	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 10
	sphere.rings = 6
	_meshes["sphere"] = sphere

	var sphere_lo := SphereMesh.new()
	sphere_lo.radius = 0.5
	sphere_lo.height = 1.0
	sphere_lo.radial_segments = 7
	sphere_lo.rings = 4
	_meshes["sphere_lo"] = sphere_lo

func _mesh_tris(mesh_key: String) -> int:
	match mesh_key:
		"box": return 12
		"quad": return 2
		"cyl": return 40
		"cyl8": return 32
		"cyl12": return 48
		"nozzle": return 48
		"sphere": return 120
		"sphere_lo": return 56
		_: return 12

# ── Node Helpers ─────────────────────────────────────────────────────────────

func _add_part(mesh_key: String, pos: Vector3, scale_v: Vector3, mat_key: String, rot := Vector3.ZERO, shadows := true, is_detail := false, is_proxy := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[mesh_key]
	mi.material_override = _mats[mat_key]
	mi.position = pos
	mi.scale = scale_v
	mi.rotation = rot
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_detail:
		mi.visibility_range_end = LOD_DETAIL_END
		mi.visibility_range_end_margin = 5.0
		_lod_detail_nodes += 1
	elif is_proxy:
		mi.visibility_range_begin = LOD_PROXY_BEGIN
		mi.visibility_range_begin_margin = 5.0
		_lod_proxy_nodes += 1
	add_child(mi)
	_tri_estimate += _mesh_tris(mesh_key)
	return mi

## Creates a clean UV-mapped replaceable signage quad prepared for the upcoming Gothic brand kit.
func _add_signage_mount(slot_id: String, role: String, pos: Vector3, size_xy: Vector2, rot := Vector3.ZERO, max_dist := LOD_DETAIL_END, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = slot_id
	mi.mesh = _meshes["quad"]
	mi.material_override = _mats["sign_mount_surface"]
	mi.position = pos
	mi.scale = Vector3(size_xy.x, size_xy.y, 1.0)
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = max_dist
	mi.visibility_range_end_margin = 5.0
	var aspect := snappedf(size_xy.x / maxf(size_xy.y, 0.001), 0.01)
	mi.set_meta("signage_role", role)
	mi.set_meta("aspect_ratio", aspect)
	mi.set_meta("status", "provisional_awaiting_gothic_kit")
	if parent != null:
		parent.add_child(mi)
	else:
		_signage_root.add_child(mi)
	_signage_mounts.append({
		"slot_id": slot_id,
		"role": role,
		"size_m": [size_xy.x, size_xy.y],
		"aspect_ratio": aspect,
		"position": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)],
	})
	_lod_detail_nodes += 1
	_tri_estimate += 2
	return mi

func _add_solid_box(center: Vector3, size: Vector3, label: String, rot_y := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = label
	body.collision_layer = COLLISION_LAYER
	body.collision_mask = 0
	body.position = center
	body.rotation.y = rot_y
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	_colliders.append(body)
	return body

func _add_multimesh(mesh_key: String, mat_key: String, transforms: Array[Transform3D], shadows := false, is_detail := true) -> MultiMeshInstance3D:
	if transforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _meshes[mesh_key]
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mats[mat_key]
	if not shadows:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_detail:
		mmi.visibility_range_end = LOD_DETAIL_END
		mmi.visibility_range_end_margin = 5.0
		_lod_detail_nodes += 1
	add_child(mmi)
	_multimesh_count += 1
	_multimesh_instances += transforms.size()
	_tri_estimate += _mesh_tris(mesh_key) * transforms.size()
	return mmi

func _add_label(pos: Vector3, text: String, pixel_size: float, color := Color.WHITE, rot := Vector3.ZERO, billboard := false, max_dist := 95.0, font_size := 48) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.rotation = rot
	l.text = text
	l.font_size = font_size
	l.pixel_size = pixel_size
	l.modulate = color
	l.outline_size = 8
	l.outline_modulate = Color("181d22")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED if billboard else BaseMaterial3D.BILLBOARD_DISABLED
	l.visibility_range_end = max_dist
	l.visibility_range_end_margin = 4.0
	add_child(l)
	return l

func _add_night_accent_light(pos: Vector3, energy := 1.9, range_m := 22.0, col := "ffe49b") -> void:
	var omni := OmniLight3D.new()
	omni.position = pos
	omni.light_color = Color(col)
	omni.light_energy = energy
	omni.omni_range = range_m
	omni.omni_attenuation = 1.2
	omni.shadow_enabled = false
	add_child(omni)
	_accent_lights += 1

# ── 1. Ground Terrace & Architectural Plazas ─────────────────────────────────

func _build_ground_and_plazas() -> void:
	_add_part("box", Vector3(-1040.0, 8.52, 223.0), Vector3(58.0, 0.99, 56.0), "turf", Vector3.ZERO, false)
	_add_solid_box(Vector3(-1040.0, 8.52, 223.0), Vector3(58.0, 0.99, 56.0), "CampusGround")

	_add_part("box", Vector3(-1040.0, GROUND_Y + 0.02, 250.7), Vector3(58.0, 0.08, 0.6), "curb", Vector3.ZERO, false)
	_add_part("box", Vector3(-1040.0, GROUND_Y + 0.02, 195.3), Vector3(58.0, 0.08, 0.6), "curb", Vector3.ZERO, false)
	_add_part("box", Vector3(-1068.7, GROUND_Y + 0.02, 223.0), Vector3(0.6, 0.08, 56.0), "curb", Vector3.ZERO, false)
	# East trim leaves generous gap at z=200..208 for the takeout arrival ramp
	_add_part("box", Vector3(-1011.3, GROUND_Y + 0.02, 229.5), Vector3(0.6, 0.08, 43.0), "curb", Vector3.ZERO, false)

	_add_part("box", Vector3(-1038.0, GROUND_Y + 0.015, 221.5), Vector3(44.0, 0.03, 21.0), "plaza", Vector3.ZERO, false)
	_add_part("box", Vector3(-1016.5, GROUND_Y + 0.016, 208.5), Vector3(11.0, 0.032, 14.0), "plaza", Vector3.ZERO, false)

	_add_part("box", Vector3(-1034.0, GROUND_Y + 0.024, 217.5), Vector3(36.0, 0.02, 1.3), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1024.0, GROUND_Y + 0.024, 222.5), Vector3(1.4, 0.02, 22.0), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1053.0, GROUND_Y + 0.024, 222.5), Vector3(1.4, 0.02, 22.0), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1034.0, GROUND_Y + 0.024, 211.6), Vector3(1.6, 0.02, 4.0), "plaza_slate", Vector3.ZERO, false)

# ── 2. Yellow Runway for First in Dright ─────────────────────────────────────

func _add_runway_segment(x0: float, x1: float, y0: float, y1: float, seg_name: String, add_collider: bool, add_embankment: bool) -> void:
	var dx := x1 - x0
	var dy := y1 - y0
	var seg_len := Vector2(dx, dy).length()
	var rot_z := atan2(dy, dx)
	var mid_x := (x0 + x1) * 0.5
	var mid_y := (y0 + y1) * 0.5
	var rot := Vector3(0.0, 0.0, rot_z)

	_add_part("box", Vector3(mid_x, mid_y, RUNWAY_Z), Vector3(seg_len, 0.06, RUNWAY_W), "runway_yellow", rot, false)
	if add_embankment:
		# Clean concrete foundation skirt so east extension sits solidly on the sloping riverbank.
		_add_part("box", Vector3(mid_x, mid_y - 1.35, RUNWAY_Z), Vector3(seg_len + 0.4, 2.66, RUNWAY_W + 2.1), "embankment_concrete", rot, false)

	for s: float in [-1.0, 1.0]:
		_add_part("box", Vector3(mid_x, mid_y - 0.004, RUNWAY_Z + s * (RUNWAY_W * 0.5 + 0.48)), Vector3(seg_len + 0.2, 0.052, 0.96), "runway_shoulder", rot, false)
		_add_part("box", Vector3(mid_x, mid_y + 0.034, RUNWAY_Z + s * (RUNWAY_W * 0.5 - 0.28)), Vector3(seg_len, 0.008, 0.16), "runway_stripe", rot, false)

	if add_collider:
		var body := StaticBody3D.new()
		body.name = seg_name
		body.collision_layer = COLLISION_LAYER
		body.collision_mask = 0
		body.position = Vector3(mid_x, mid_y - 0.12, RUNWAY_Z)
		body.rotation = rot
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(seg_len + 0.3, 0.30, RUNWAY_W + 1.92)
		shape.shape = box
		body.add_child(shape)
		add_child(body)
		_colliders.append(body)

func _build_train_bridge_hazard_sign() -> void:
	var rail_c := _rail_center_at_runway()
	var rail_axis := (RAIL_B - RAIL_A).normalized()
	var rail_side := Vector3.UP.cross(rail_axis).normalized() # Points east (+X)
	var rail_yaw := atan2(rail_axis.x, rail_axis.z)
	var sign_y := 12.72
	var under_y := _runway_y_at(rail_c.x) + 0.03
	var clr_m := RAIL_GIRDER_BOTTOM_Y - under_y
	var clr_ft_total := clr_m * 3.28084
	var clr_ft := int(floor(clr_ft_total))
	var clr_in := int(round((clr_ft_total - float(clr_ft)) * 12.0))
	if clr_in >= 12:
		clr_ft += 1
		clr_in = 0
	var clr_str := "%d' %d\" (%.2f m)" % [clr_ft, clr_in, clr_m]

	# High-visibility black/yellow hazard stripe bumper along bottom edge of bridge girders over the runway
	var stripe_count := 10
	var stripe_w := 1.05
	for s_side: float in [-1.0, 1.0]:
		var face_c := Vector3(rail_c.x, RAIL_GIRDER_BOTTOM_Y + 0.14, RUNWAY_Z) + rail_side * (s_side * 1.90)
		for i in stripe_count:
			var z_off := -((stripe_count - 1) * 0.5) * stripe_w + float(i) * stripe_w
			var mk := "hazard_yellow" if (i % 2 == 0) else "hazard_black"
			_add_part("box", face_c + rail_axis * z_off, Vector3(0.08, 0.28, stripe_w - 0.02), mk, Vector3(0.0, rail_yaw, 0.0), false, false)

	# Satirical low-clearance signs on BOTH faces of the rail bridge girder crossing the runway
	var faces := [
		[-1.0, -PI * 0.5, "LOW CLEARANCE  %s\nACTIVE TRAIN BRIDGE — DUCK" % clr_str],
		[1.0, PI * 0.5, "LOW CLEARANCE  %s\nHOLD SHORT FOR FREIGHT" % clr_str],
	]
	for fd in faces:
		var s_dir: float = fd[0]
		var rot_y: float = fd[1] + rail_yaw
		var msg: String = fd[2]
		var board_pos := Vector3(rail_c.x, sign_y, RUNWAY_Z) + rail_side * (s_dir * 1.92)
		_add_part("box", board_pos, Vector3(0.14, 1.52, 7.6), "hazard_yellow", Vector3(0.0, rail_yaw, 0.0), false, false)
		_add_part("box", board_pos + rail_side * (s_dir * 0.02), Vector3(0.13, 1.30, 7.36), "hazard_black", Vector3(0.0, rail_yaw, 0.0), false, false)
		_add_label(board_pos + rail_side * (s_dir * 0.11), msg, 0.011, Color("f5c418"), Vector3(0.0, rot_y, 0.0), false, 180.0, 46)

		# Twin warning beacons flanking the sign right above the runway shoulders
		for bz: float in [-4.55, 4.55]:
			var bp := Vector3(rail_c.x, RAIL_GIRDER_BOTTOM_Y + 0.08, RUNWAY_Z) + rail_side * (s_dir * 2.04) + rail_axis * bz
			_add_part("box", bp, Vector3(0.24, 0.24, 0.24), "hazard_black", Vector3(0.0, rail_yaw, 0.0), false, false)
			_add_part("sphere_lo", bp + Vector3(0.0, -0.18, 0.0), Vector3(0.32, 0.24, 0.32), "hazard_beacon_red", Vector3.ZERO, false, false)

	# Painted yellow/black hazard bars & pavement warning stencil approaching the bridge
	var haz_xf: Array[Transform3D] = []
	for bx: float in [-902.0, -898.0, -894.0]:
		var by := _runway_y_at(bx) + 0.036
		var rz := atan2(RUNWAY_Y_EAST - RUNWAY_Y_MID2, RUNWAY_X_MAX - RUNWAY_X_MID2)
		var b_rot := Basis.from_euler(Vector3(0.0, 0.0, rz)).scaled(Vector3(1.15, 0.009, RUNWAY_W - 0.8))
		haz_xf.append(Transform3D(b_rot, Vector3(bx, by, RUNWAY_Z)))
	_add_multimesh("box", "hazard_black", haz_xf, false, false)
	var wy := _runway_y_at(-912.0) + 0.056
	var rz_s := atan2(RUNWAY_Y_EAST - RUNWAY_Y_MID2, RUNWAY_X_MAX - RUNWAY_X_MID2)
	_add_label(Vector3(-912.0, wy, RUNWAY_Z), "CAUTION: TRAIN BRIDGE", 0.024, Color("1c1f22"), Vector3(-PI * 0.5, 0.0, rz_s), false, 200.0, 52)

func _build_yellow_runway() -> void:
	_add_runway_segment(RUNWAY_X_MIN, RUNWAY_X_MID1, RUNWAY_Y, RUNWAY_Y, "RunwayWestFlat", false, false)
	_add_runway_segment(RUNWAY_X_MID1, RUNWAY_X_MID2, RUNWAY_Y, RUNWAY_Y_MID2, "RunwayEastGrade", true, false)
	_add_runway_segment(RUNWAY_X_MID2, RUNWAY_X_MAX, RUNWAY_Y_MID2, RUNWAY_Y_EAST, "RunwayBridgeUnderpass", true, true)

	var stripe_xf: Array[Transform3D] = []
	var x := RUNWAY_X_MIN + 5.0
	while x < RUNWAY_X_MAX - 5.0:
		var y := _runway_y_at(x) + 0.035
		var slope := atan2(_runway_y_at(x + 1.0) - _runway_y_at(x - 1.0), 2.0)
		stripe_xf.append(Transform3D(Basis.from_euler(Vector3(0.0, 0.0, slope)).scaled(Vector3(2.8, 0.008, 0.22)), Vector3(x, y, RUNWAY_Z)))
		x += 5.4

	for end_x: float in [RUNWAY_X_MIN + 1.3, RUNWAY_X_MAX - 1.3]:
		var ey := _runway_y_at(end_x) + 0.035
		var es := atan2(_runway_y_at(end_x + 0.5) - _runway_y_at(end_x - 0.5), 1.0)
		var eb := Basis.from_euler(Vector3(0.0, 0.0, es))
		for k in 6:
			var z_off := -3.1 + k * 1.24
			stripe_xf.append(Transform3D(eb.scaled(Vector3(2.1, 0.009, 0.52)), Vector3(end_x, ey, RUNWAY_Z + z_off)))

	for ax: float in [RUNWAY_X_MIN + 9.0, RUNWAY_X_MAX - 9.0]:
		var ay := _runway_y_at(ax) + 0.035
		var as_ := atan2(_runway_y_at(ax + 0.5) - _runway_y_at(ax - 0.5), 1.0)
		var ab := Basis.from_euler(Vector3(0.0, 0.0, as_))
		for s: float in [-1.0, 1.0]:
			stripe_xf.append(Transform3D(ab.scaled(Vector3(3.2, 0.009, 0.75)), Vector3(ax, ay, RUNWAY_Z + s * 2.1)))
	_add_multimesh("box", "runway_stripe", stripe_xf, false, false)

	_add_label(Vector3(RUNWAY_X_MIN + 4.7, _runway_y_at(RUNWAY_X_MIN + 4.7) + 0.055, RUNWAY_Z), "09", 0.038, Color(PROV_CREAM), Vector3(-PI * 0.5, PI * 0.5, 0.0), false, 280.0, 64)
	var e_lbl_x := RUNWAY_X_MAX - 4.7
	var e_slope := atan2(RUNWAY_Y_EAST - RUNWAY_Y_MID2, RUNWAY_X_MAX - RUNWAY_X_MID2)
	_add_label(Vector3(e_lbl_x, _runway_y_at(e_lbl_x) + 0.055, RUNWAY_Z), "27", 0.038, Color(PROV_CREAM), Vector3(-PI * 0.5, -PI * 0.5, e_slope), false, 280.0, 64)
	_add_label(Vector3(-1040.0, RUNWAY_Y + 0.055, RUNWAY_Z), "FIRST IN DRIGHT", 0.032, Color(PROV_INK), Vector3(-PI * 0.5, 0.0, 0.0), false, 280.0, 56)
	_add_label(Vector3(-973.0, _runway_y_at(-973.0) + 0.055, RUNWAY_Z), "EARL'S MUSTARD INTL", 0.028, Color(PROV_INK), Vector3(-PI * 0.5, 0.0, 0.0), false, 260.0, 52)

	var amber_xf: Array[Transform3D] = []
	var housing_xf: Array[Transform3D] = []
	var green_xf: Array[Transform3D] = []
	var lx := RUNWAY_X_MIN + 1.0
	while lx <= RUNWAY_X_MAX - 0.5:
		var ly := _runway_y_at(lx)
		for s: float in [-1.0, 1.0]:
			var lz: float = RUNWAY_Z + s * (RUNWAY_W * 0.5 + 0.48)
			housing_xf.append(Transform3D(Basis.from_scale(Vector3(0.28, 0.16, 0.28)), Vector3(lx, ly + 0.08, lz)))
			amber_xf.append(Transform3D(Basis.from_scale(Vector3(0.20, 0.12, 0.20)), Vector3(lx, ly + 0.20, lz)))
		lx += 7.5
	for end_x: float in [RUNWAY_X_MIN - 0.1, RUNWAY_X_MAX + 0.1]:
		var ey2 := _runway_y_at(end_x)
		for k in 5:
			var lz: float = RUNWAY_Z - 3.2 + k * 1.6
			housing_xf.append(Transform3D(Basis.from_scale(Vector3(0.26, 0.16, 0.26)), Vector3(end_x, ey2 + 0.08, lz)))
			green_xf.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.12, 0.22)), Vector3(end_x, ey2 + 0.20, lz)))
	_add_multimesh("box", "steel_dark", housing_xf, false, true)
	_add_multimesh("sphere_lo", "runway_light_amber", amber_xf, false, false)
	_add_multimesh("sphere_lo", "runway_light_green", green_xf, false, false)

	_build_train_bridge_hazard_sign()
	_build_west_end_street_warning_signs()

func _build_west_end_street_warning_signs() -> void:
	# Comically excessive cluster of road & airfield termination signs at the west end
	# of the runway facing east toward pilots rolling off toward 14th Street / Mayo Bridge.
	var y0 := RUNWAY_Y
	var post_rot := Vector3.ZERO

	# 1) Twin tall flanking red STOP signs (east-facing toward runway traffic)
	for s_side: float in [-1.0, 1.0]:
		var sx := -1068.0
		var sz := RUNWAY_Z + s_side * 4.85
		_add_part("cyl8", Vector3(sx, y0 + 1.45, sz), Vector3(0.11, 2.9, 0.11), "steel_brushed", post_rot, false, true)
		_add_part("cyl8", Vector3(sx, y0 + 2.75, sz), Vector3(1.18, 0.09, 1.18), "runway_stripe", Vector3(0.0, 0.0, PI * 0.5), false, false)
		_add_part("cyl8", Vector3(sx + 0.02, y0 + 2.75, sz), Vector3(1.06, 0.09, 1.06), "stop_red", Vector3(0.0, 0.0, PI * 0.5), false, false)
		_add_label(Vector3(sx + 0.09, y0 + 2.75, sz), "STOP", 0.0095, Color.WHITE, Vector3(0.0, PI * 0.5, 0.0), false, 160.0, 62)
		_add_part("sphere_lo", Vector3(sx, y0 + 3.45, sz), Vector3(0.28, 0.22, 0.28), "hazard_beacon_red", Vector3.ZERO, false, false)

	# 2) South shoulder: yellow/black "END OF RUNWAY" board
	var eor_pos := Vector3(-1066.2, y0 + 2.55, RUNWAY_Z - 5.15)
	_add_part("cyl8", Vector3(eor_pos.x, y0 + 1.25, eor_pos.z), Vector3(0.10, 2.5, 0.10), "steel_brushed", post_rot, false, true)
	_add_part("box", eor_pos, Vector3(0.12, 1.15, 2.35), "hazard_yellow", Vector3.ZERO, false, false)
	_add_part("box", eor_pos + Vector3(0.02, 0.0, 0.0), Vector3(0.11, 0.98, 2.18), "hazard_black", Vector3.ZERO, false, false)
	_add_label(eor_pos + Vector3(0.09, 0.0, 0.0), "END OF\nRUNWAY", 0.0082, Color("f5c418"), Vector3(0.0, PI * 0.5, 0.0), false, 160.0, 52)

	# 3) North shoulder: amber "ENTERING VEHICULAR TRAFFIC" board
	var evt_pos := Vector3(-1066.2, y0 + 2.55, RUNWAY_Z + 5.15)
	_add_part("cyl8", Vector3(evt_pos.x, y0 + 1.25, evt_pos.z), Vector3(0.10, 2.5, 0.10), "steel_brushed", post_rot, false, true)
	_add_part("box", evt_pos, Vector3(0.12, 1.18, 2.65), "hazard_yellow", Vector3.ZERO, false, false)
	_add_part("box", evt_pos + Vector3(0.02, 0.0, 0.0), Vector3(0.11, 1.00, 2.48), "hazard_black", Vector3.ZERO, false, false)
	_add_label(evt_pos + Vector3(0.09, 0.0, 0.0), "ENTERING\nVEHICULAR\nTRAFFIC", 0.0066, Color("f5c418"), Vector3(0.0, PI * 0.5, 0.0), false, 160.0, 48)

	# 4) Stacked goofy sub-signs flanking the west threshold edge
	var stacks := [
		[Vector3(-1068.55, y0, RUNWAY_Z - 3.35), "stop_red", "runway_stripe", Color.WHITE, "YIELD TO\n14TH STREET"],
		[Vector3(-1068.55, y0, RUNWAY_Z + 3.35), "hazard_black", "hazard_yellow", Color("f5c418"), "CARS DO NOT\nYIELD TO\nPLANES"],
	]
	for st in stacks:
		var base: Vector3 = st[0]
		_add_part("cyl8", base + Vector3(0.0, 0.85, 0.0), Vector3(0.09, 1.7, 0.09), "steel_brushed", post_rot, false, true)
		_add_part("box", base + Vector3(0.0, 1.65, 0.0), Vector3(0.10, 0.92, 1.85), st[2], Vector3.ZERO, false, false)
		_add_part("box", base + Vector3(0.02, 1.65, 0.0), Vector3(0.09, 0.78, 1.71), st[1], Vector3.ZERO, false, false)
		_add_label(base + Vector3(0.08, 1.65, 0.0), st[4], 0.0058, st[3], Vector3(0.0, PI * 0.5, 0.0), false, 150.0, 44)

	# 5) Additional mid-edge signs slightly back from the street
	var extra_signs := [
		[Vector3(-1064.1, y0, RUNWAY_Z - 5.15), "hazard_yellow", "hazard_black", Color("f5c418"), "STOP AHEAD\n20 FT"],
		[Vector3(-1064.1, y0, RUNWAY_Z + 5.15), "runway_stripe", "stop_red", Color.WHITE, "DO NOT\nTAKE OFF\nONTO BRIDGE"],
	]
	for es in extra_signs:
		var eb: Vector3 = es[0]
		_add_part("cyl8", eb + Vector3(0.0, 0.95, 0.0), Vector3(0.09, 1.9, 0.09), "steel_brushed", post_rot, false, true)
		_add_part("box", eb + Vector3(0.0, 1.85, 0.0), Vector3(0.10, 0.96, 1.95), es[1], Vector3.ZERO, false, false)
		_add_part("box", eb + Vector3(0.02, 1.85, 0.0), Vector3(0.09, 0.82, 1.81), es[2], Vector3.ZERO, false, false)
		_add_label(eb + Vector3(0.08, 1.85, 0.0), es[4], 0.0058, es[3], Vector3(0.0, PI * 0.5, 0.0), false, 150.0, 44)

	# 6) Low striped end-of-runway curb bumper bar along the west lip
	var curb_segs := 11
	var seg_w := 0.72
	for i in curb_segs:
		var cz := RUNWAY_Z - ((curb_segs - 1) * 0.5) * seg_w + float(i) * seg_w
		var mk := "hazard_yellow" if (i % 2 == 0) else "stop_red"
		_add_part("box", Vector3(-1068.6, y0 + 0.24, cz), Vector3(0.22, 0.42, seg_w - 0.02), mk, Vector3.ZERO, false, false)

	# 7) Painted red/black pavement warning bars and stencil text well clear of "09" label
	_add_part("box", Vector3(-1059.0, y0 + 0.036, RUNWAY_Z), Vector3(0.95, 0.009, RUNWAY_W - 0.8), "stop_red", Vector3.ZERO, false, false)
	_add_part("box", Vector3(-1056.2, y0 + 0.036, RUNWAY_Z), Vector3(0.45, 0.009, RUNWAY_W - 0.8), "hazard_black", Vector3.ZERO, false, false)
	_add_label(Vector3(-1057.4, y0 + 0.056, RUNWAY_Z), "STOP - 14TH ST", 0.022, Color.WHITE, Vector3(-PI * 0.5, PI * 0.5, 0.0), false, 200.0, 52)

# ── 3. Contemporary Glass Research Buildings ─────────────────────────────────

func _build_glass_building(pos: Vector3, size: Vector3, floors: int, overhang: float, bname: String, rot_y := 0.0) -> void:
	var h := size.y
	var cx := pos.x
	var cz := pos.z
	var y0 := GROUND_Y

	_add_solid_box(Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x, h, size.z), bname, rot_y)

	_add_part("box", Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x * 0.99, h * 0.98, size.z * 0.99), "glass_curtain", Vector3(0.0, rot_y, 0.0), false, false, true)
	_add_part("box", Vector3(cx, y0 + h + 0.25, cz), Vector3(size.x + overhang * 2.0, 0.55, size.z + overhang * 2.0), "mustard_gold", Vector3(0.0, rot_y, 0.0), false, false, true)

	_add_part("box", Vector3(cx, y0 + 0.35, cz), Vector3(size.x + 0.3, 0.7, size.z + 0.3), "steel_dark")
	_add_part("box", Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x - 2.6, h - 1.1, size.z - 2.6), "interior_core", Vector3.ZERO, false, true)

	for f in range(1, floors):
		var fy := y0 + h * (float(f) / float(floors))
		_add_part("box", Vector3(cx, fy, cz), Vector3(size.x - 0.15, 0.28, size.z - 0.15), "interior_slab", Vector3.ZERO, false, true)

	_add_part("box", Vector3(cx, y0 + 0.7 + (h - 0.7) * 0.5, cz), Vector3(size.x, h - 0.7, size.z), "glass_curtain", Vector3.ZERO, true)

	var mul_xf: Array[Transform3D] = []
	var step_x := 2.4
	var nx := maxi(2, int(size.x / step_x))
	for i in nx + 1:
		var mx := cx - size.x * 0.5 + i * (size.x / float(nx))
		for s: float in [-1.0, 1.0]:
			var mz: float = cz + s * (size.z * 0.5 + 0.06)
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(0.14, h - 0.6, 0.20)), Vector3(mx, y0 + 0.35 + (h - 0.6) * 0.5, mz)))
	var step_z := 2.4
	var nz := maxi(2, int(size.z / step_z))
	for j in nz + 1:
		var mz := cz - size.z * 0.5 + j * (size.z / float(nz))
		for s: float in [-1.0, 1.0]:
			var mx: float = cx + s * (size.x * 0.5 + 0.06)
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(0.20, h - 0.6, 0.14)), Vector3(mx, y0 + 0.35 + (h - 0.6) * 0.5, mz)))
	for f in range(1, floors):
		var fy := y0 + h * (float(f) / float(floors))
		for s: float in [-1.0, 1.0]:
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(size.x + 0.22, 0.22, 0.18)), Vector3(cx, fy, cz + s * (size.z * 0.5 + 0.08))))
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(0.18, 0.22, size.z + 0.22)), Vector3(cx + s * (size.x * 0.5 + 0.08), fy, cz)))
	_add_multimesh("box", "steel_dark", mul_xf, false, true)

	_add_part("box", Vector3(cx, y0 + h + 0.04, cz), Vector3(size.x + overhang * 2.0, 0.14, size.z + overhang * 2.0), "soffit")
	_add_part("box", Vector3(cx, y0 + h + 0.36, cz), Vector3(size.x + overhang * 2.0 + 0.12, 0.56, size.z + overhang * 2.0 + 0.12), "mustard_gold")
	_add_part("box", Vector3(cx, y0 + h + 0.08, cz - size.z * 0.5 - overhang + 0.08), Vector3(size.x + overhang * 1.8, 0.08, 0.12), "fascia_glow", Vector3.ZERO, false, true)

	_add_part("box", Vector3(cx, y0 + h + 1.05, cz), Vector3(size.x * 0.52, 0.85, size.z * 0.44), "glass_skylight", Vector3.ZERO, false, true)
	_add_part("box", Vector3(cx, y0 + h + 1.50, cz), Vector3(size.x * 0.56, 0.16, size.z * 0.48), "steel_dark", Vector3.ZERO, false, true)

func _build_research_building_a() -> void:
	_build_glass_building(Vector3(-1055.0, GROUND_Y, 238.5), Vector3(19.0, 9.6, 12.0), 2, 1.8, "Lab01_Rheology")
	var fins: Array[Transform3D] = []
	for i in 6:
		var fx := -1062.0 + i * 2.8
		fins.append(Transform3D(Basis.from_scale(Vector3(0.24, 8.2, 0.95)), Vector3(fx, GROUND_Y + 4.9, 232.1)))
	_add_multimesh("box", "mustard_bright", fins, false, true)
	# Replaceable main facade crest / Gothic banner mount on Lab 01 north roof fascia
	_add_part("box", Vector3(-1055.0, GROUND_Y + 10.65, 231.0), Vector3(8.6, 2.25, 0.24), "sign_bg", Vector3.ZERO, false, true)
	_add_signage_mount("lab01_roof_crest", "campus_primary_sign", Vector3(-1055.0, GROUND_Y + 10.65, 230.86), Vector2(8.3, 2.08), Vector3(0.0, PI, 0.0), 160.0)
	_add_label(Vector3(-1055.0, GROUND_Y + 10.65, 230.80), "EARL'S MUSTARD INNOVATION CAMPUS\n[PROVISIONAL — GOTHIC KIT PENDING]", 0.0082, Color(PROV_CREAM), Vector3(0.0, PI, 0.0), false, 140.0, 44)
	_add_label(Vector3(-1055.0, GROUND_Y + 9.18, 230.6), "LAB 01  /  RHEOLOGY & EMULSION", 0.011, Color(PROV_INK), Vector3(0.0, PI, 0.0), false, 100.0, 44)

func _build_research_building_b() -> void:
	_build_glass_building(Vector3(-1024.0, GROUND_Y, 239.0), Vector3(16.0, 7.6, 10.5), 2, 1.5, "Lab02_ViscosityFoundry")
	for i in 3:
		var tx := -1028.5 + i * 2.6
		_add_part("cyl12", Vector3(tx, GROUND_Y + 9.25, 242.0), Vector3(1.6, 2.2, 1.6), "steel_brushed", Vector3.ZERO, false, true)
		_add_part("cyl12", Vector3(tx, GROUND_Y + 10.42, 242.0), Vector3(1.75, 0.22, 1.75), "mustard_deep", Vector3.ZERO, false, true)
	# Replaceable coat-of-arms / sponsor decal mount above Lab 02 north entry
	_add_signage_mount("lab02_entry_decal", "sponsor_crest_decal", Vector3(-1024.0, GROUND_Y + 7.98, 232.15), Vector2(4.2, 2.1), Vector3(0.0, PI, 0.0), 130.0)
	_add_label(Vector3(-1024.0, GROUND_Y + 7.98, 232.08), "VISCOSITY FOUNDRY", 0.012, Color(PROV_CREAM), Vector3(0.0, PI, 0.0), false, 100.0, 44)

func _build_control_pavilion() -> void:
	_build_glass_building(Vector3(-1062.0, GROUND_Y, 198.3), Vector3(7.4, 4.4, 3.8), 1, 0.9, "DrightControl")
	_add_part("cyl8", Vector3(-1064.5, GROUND_Y + 6.3, 198.3), Vector3(0.14, 3.2, 0.14), "steel_brushed", Vector3.ZERO, false, true)
	_add_part("sphere_lo", Vector3(-1064.5, GROUND_Y + 8.0, 198.3), Vector3(0.32, 0.32, 0.32), "runway_light_amber", Vector3.ZERO, false, true)
	# Replaceable royal seal medallion mount beside Dright Control header
	_add_signage_mount("control_seal_medallion", "royal_seal_logo", Vector3(-1059.0, GROUND_Y + 4.78, 201.18), Vector2(1.25, 1.25), Vector3.ZERO, 120.0)
	_add_label(Vector3(-1062.6, GROUND_Y + 4.78, 201.18), "DRIGHT CONTROL", 0.0095, Color(PROV_INK), Vector3.ZERO, false, 80.0, 42)

# ── 4. Yellow Solar Canopies ─────────────────────────────────────────────────

func _add_solar_canopy_row(start_pos: Vector3, count: int, spacing: Vector3, wing_size: Vector3, tilt_rad: float) -> void:
	var post_xf: Array[Transform3D] = []
	var frame_xf: Array[Transform3D] = []
	var cell_xf: Array[Transform3D] = []
	var wing_basis := Basis.from_euler(Vector3(tilt_rad, 0.0, 0.0))

	for i in count:
		var p := start_pos + spacing * float(i)
		for side: float in [-1.0, 1.0]:
			var b := Basis.from_euler(Vector3(0.0, 0.0, side * 0.14)).scaled(Vector3(0.22, 3.7, 0.22))
			post_xf.append(Transform3D(b, Vector3(p.x + side * 0.25, GROUND_Y + 1.82, p.z)))
		var top_p := Vector3(p.x, GROUND_Y + 3.85, p.z)
		frame_xf.append(Transform3D(wing_basis.scaled(wing_size), top_p))
		for r in 3:
			var local_z := -wing_size.z * 0.28 + r * (wing_size.z * 0.28)
			var cell_pos := top_p + wing_basis * Vector3(0.0, wing_size.y * 0.55, local_z)
			cell_xf.append(Transform3D(wing_basis.scaled(Vector3(wing_size.x - 0.35, 0.04, wing_size.z * 0.21)), cell_pos))

	_add_multimesh("box", "steel_dark", post_xf, true, false)
	_add_multimesh("box", "solar_yellow", frame_xf, true, false)
	_add_multimesh("box", "solar_cell", cell_xf, false, true)

func _build_solar_canopies() -> void:
	_add_solar_canopy_row(Vector3(-1019.0, GROUND_Y, 214.5), 3, Vector3(0.0, 0.0, 4.6), Vector3(5.6, 0.20, 3.4), -0.16)
	_add_solar_canopy_row(Vector3(-1059.5, GROUND_Y, 216.0), 3, Vector3(0.0, 0.0, 4.8), Vector3(6.2, 0.20, 3.6), -0.18)
	_add_solar_canopy_row(Vector3(-1044.5, GROUND_Y, 229.0), 2, Vector3(11.0, 0.0, 0.0), Vector3(5.2, 0.18, 3.2), -0.15)
	# Replaceable suspended event-banner mounts overlooking the yellow runway
	_add_part("box", Vector3(-1019.0, GROUND_Y + 3.15, 212.75), Vector3(5.0, 1.32, 0.10), "sign_bg", Vector3.ZERO, false, true)
	_add_signage_mount("canopy_banner_north", "event_banner", Vector3(-1019.0, GROUND_Y + 3.15, 212.69), Vector2(4.8, 1.2), Vector3(0.0, PI, 0.0), 140.0)
	_add_signage_mount("canopy_banner_south", "event_banner", Vector3(-1019.0, GROUND_Y + 3.15, 212.81), Vector2(4.8, 1.2), Vector3.ZERO, 120.0)
	_add_label(Vector3(-1019.0, GROUND_Y + 3.15, 212.63), "FIRST IN DRIGHT  ·  EARL'S MUSTARD", 0.008, Color("f2c629"), Vector3(0.0, PI, 0.0), false, 110.0, 44)

# ── 5. Tasting Pavilion (Octagonal Glass, Timber & Brass Rotunda) ────────────

func _build_tasting_pavilion() -> void:
	var c := Vector3(-1033.5, GROUND_Y, 217.5)
	var r := 4.15
	var h := 3.85

	_add_part("cyl12", c + Vector3(0.0, 0.12, 0.0), Vector3(r * 2.25, 0.24, r * 2.25), "plaza_slate")
	_add_part("cyl12", c + Vector3(0.0, 0.26, 0.0), Vector3(r * 2.08, 0.12, r * 2.08), "curb")

	var col_xf: Array[Transform3D] = []
	for i in 8:
		var a := i * TAU / 8.0 + PI / 8.0
		var cp := c + Vector3(cos(a) * (r - 0.28), h * 0.5 + 0.28, sin(a) * (r - 0.28))
		col_xf.append(Transform3D(Basis.from_scale(Vector3(0.22, h, 0.22)), cp))
	_add_multimesh("cyl8", "brass", col_xf, true, false)

	for i: int in [2, 3, 4, 5]:
		var a: float = i * TAU / 8.0
		var gp := c + Vector3(cos(a) * (r - 0.28), 1.55, sin(a) * (r - 0.28))
		_add_part("box", gp, Vector3(2.65, 2.35, 0.10), "glass_pavilion", Vector3(0.0, -a + PI * 0.5, 0.0), false, true)

	_add_part("cyl12", c + Vector3(0.0, 0.80, 0.0), Vector3(3.15, 1.02, 3.15), "timber")
	_add_part("cyl12", c + Vector3(0.0, 1.35, 0.0), Vector3(3.45, 0.12, 3.45), "soffit")
	_add_solid_box(c + Vector3(0.0, 0.85, 0.0), Vector3(3.0, 1.15, 3.0), "TastingBarCounter")

	# Replaceable emblem & decal mounts on tasting counter
	_add_signage_mount("pavilion_bar_seal", "royal_seal_logo", c + Vector3(0.0, 0.84, -1.60), Vector2(0.82, 0.82), Vector3(0.0, PI, 0.0), 80.0)
	_add_signage_mount("pavilion_bar_decal", "sponsor_crest_decal", c + Vector3(0.0, 0.84, 1.60), Vector2(1.24, 0.62), Vector3.ZERO, 80.0)

	for k in 3:
		var a := k * TAU / 3.0
		var tp := c + Vector3(cos(a) * 0.72, 1.72, sin(a) * 0.72)
		_add_part("cyl8", tp, Vector3(0.20, 0.68, 0.20), "brass", Vector3.ZERO, false, true)
		_add_part("sphere_lo", tp + Vector3(0.0, 0.40, 0.0), Vector3(0.32, 0.32, 0.32), "mustard_bright", Vector3.ZERO, false, true)

	var stool_post: Array[Transform3D] = []
	var stool_top: Array[Transform3D] = []
	for i in 6:
		var a := i * TAU / 6.0
		var sp := c + Vector3(cos(a) * 2.25, 0.32, sin(a) * 2.25)
		stool_post.append(Transform3D(Basis.from_scale(Vector3(0.14, 0.62, 0.14)), sp + Vector3(0.0, 0.31, 0.0)))
		stool_top.append(Transform3D(Basis.from_scale(Vector3(0.50, 0.10, 0.50)), sp + Vector3(0.0, 0.66, 0.0)))
	_add_multimesh("cyl8", "steel_dark", stool_post, false, true)
	_add_multimesh("cyl8", "timber_dark", stool_top, false, true)

	_add_part("cyl12", c + Vector3(0.0, h + 0.18, 0.0), Vector3(r * 2.48, 0.16, r * 2.48), "soffit")
	_add_part("cyl12", c + Vector3(0.0, h + 0.48, 0.0), Vector3(r * 2.55, 0.46, r * 2.55), "mustard_gold")
	_add_part("cyl12", c + Vector3(0.0, h + 0.80, 0.0), Vector3(2.8, 0.24, 2.8), "glass_skylight", Vector3.ZERO, false, true)

	# Replaceable fascia banner mount overlooking the yellow runway
	_add_part("box", c + Vector3(0.0, h + 0.54, -r * 1.32), Vector3(4.2, 1.12, 0.12), "sign_bg", Vector3.ZERO, false, true)
	_add_signage_mount("pavilion_fascia_banner", "event_banner", c + Vector3(0.0, h + 0.54, -r * 1.32 - 0.07), Vector2(4.0, 1.0), Vector3(0.0, PI, 0.0), 140.0)
	_add_label(c + Vector3(0.0, h + 0.54, -r * 1.32 - 0.12), "EARL'S TASTING PAVILION", 0.009, Color("f2c629"), Vector3(0.0, PI, 0.0), false, 110.0, 44)
	_add_label(c + Vector3(0.0, h + 0.52, r * 1.29), SLOGANS[2], 0.008, Color(PROV_INK), Vector3.ZERO, false, 70.0, 40)

	_add_night_accent_light(c + Vector3(0.0, h - 0.4, 0.0), 2.1, 20.0, "ffe6a0")

# ── 6. Landscaped Courtyard: Reflecting Pool & Planters ──────────────────────

func _build_courtyard_water_and_planters() -> void:
	var pool_c := Vector3(-1039.0, GROUND_Y, 226.0)
	_add_part("box", pool_c + Vector3(0.0, 0.16, 0.0), Vector3(7.4, 0.32, 4.4), "curb")
	_add_part("box", pool_c + Vector3(0.0, 0.27, 0.0), Vector3(6.6, 0.14, 3.6), "pool_water", Vector3.ZERO, false)
	_add_part("cyl8", pool_c + Vector3(0.0, 0.65, 0.0), Vector3(0.32, 0.72, 0.32), "brass", Vector3.ZERO, false, true)
	_add_part("sphere_lo", pool_c + Vector3(0.0, 1.15, 0.0), Vector3(0.55, 0.68, 0.55), "glass_skylight", Vector3.ZERO, false, true)
	_add_solid_box(pool_c + Vector3(0.0, 0.22, 0.0), Vector3(7.4, 0.44, 4.4), "ReflectingPoolCurb")

	var bed_centers := [
		Vector3(-1051.5, GROUND_Y, 226.0),
		Vector3(-1026.5, GROUND_Y, 226.0),
		Vector3(-1040.0, GROUND_Y, 244.5),
		Vector3(-1065.5, GROUND_Y, 224.0),
		Vector3(-1014.5, GROUND_Y, 224.0),
	]
	var shrub_xf: Array[Transform3D] = []
	var flower_xf: Array[Transform3D] = []
	for bc in bed_centers:
		_add_part("box", bc + Vector3(0.0, 0.14, 0.0), Vector3(3.4, 0.28, 3.4), "curb", Vector3.ZERO, false)
		_add_part("box", bc + Vector3(0.0, 0.26, 0.0), Vector3(3.0, 0.08, 3.0), "turf_dark", Vector3.ZERO, false)
		for k in 5:
			var a := k * TAU / 5.0
			var off := Vector3(cos(a) * 0.85, 0.62, sin(a) * 0.85)
			shrub_xf.append(Transform3D(Basis.from_scale(Vector3(1.15, 0.82, 1.15)), bc + off))
			flower_xf.append(Transform3D(Basis.from_scale(Vector3(0.52, 0.36, 0.52)), bc + off + Vector3(0.28, 0.38, -0.20)))
	_add_multimesh("sphere_lo", "foliage_b", shrub_xf, false, true)
	_add_multimesh("sphere_lo", "pollinator_gold", flower_xf, false, true)

# ── 7. Mustard-Themed Public Art ─────────────────────────────────────────────

func _build_public_art() -> void:
	var art_c := Vector3(-1044.5, GROUND_Y, 217.5)
	_add_part("box", art_c + Vector3(0.0, 0.28, 0.0), Vector3(3.6, 0.56, 3.6), "curb")
	_add_part("box", art_c + Vector3(0.0, 0.78, 0.0), Vector3(2.6, 0.46, 2.6), "plaza_slate")
	_add_solid_box(art_c + Vector3(0.0, 0.60, 0.0), Vector3(3.6, 1.2, 3.6), "HeroSculpturePlinth")

	# Replaceable crest medallion mounts on plinth
	_add_signage_mount("hero_plinth_seal_north", "royal_seal_logo", art_c + Vector3(0.0, 0.78, -1.32), Vector2(0.86, 0.86), Vector3(0.0, PI, 0.0), 90.0)
	_add_signage_mount("hero_plinth_seal_south", "royal_seal_logo", art_c + Vector3(0.0, 0.78, 1.32), Vector2(0.86, 0.86), Vector3.ZERO, 90.0)

	var bottle_pivot := Node3D.new()
	bottle_pivot.position = art_c + Vector3(0.0, 1.05, 0.0)
	bottle_pivot.rotation = Vector3(-0.22, 0.42, 0.14)
	add_child(bottle_pivot)

	var body := MeshInstance3D.new()
	body.mesh = _meshes["cyl12"]
	body.material_override = _mats["mustard_bright"]
	body.position = Vector3(0.0, 2.25, 0.0)
	body.scale = Vector3(1.85, 4.1, 1.18)
	bottle_pivot.add_child(body)
	_tri_estimate += _mesh_tris("cyl12")

	var shoulder := MeshInstance3D.new()
	shoulder.mesh = _meshes["nozzle"]
	shoulder.material_override = _mats["mustard_gold"]
	shoulder.position = Vector3(0.0, 4.80, 0.0)
	shoulder.scale = Vector3(1.82, 1.15, 1.18)
	bottle_pivot.add_child(shoulder)
	_tri_estimate += _mesh_tris("nozzle")

	var tip := MeshInstance3D.new()
	tip.mesh = _meshes["nozzle"]
	tip.material_override = _mats["mustard_deep"]
	tip.position = Vector3(0.0, 5.75, 0.0)
	tip.scale = Vector3(0.54, 0.90, 0.54)
	bottle_pivot.add_child(tip)
	_tri_estimate += _mesh_tris("nozzle")

	var band := MeshInstance3D.new()
	band.mesh = _meshes["cyl12"]
	band.material_override = _mats["sign_bg"]
	band.position = Vector3(0.0, 2.20, 0.0)
	band.scale = Vector3(1.91, 1.45, 1.24)
	bottle_pivot.add_child(band)
	_tri_estimate += _mesh_tris("cyl12")

	# Replaceable wrap-band label mounts for the Gothic crest decal
	_add_signage_mount("hero_bottle_label_front", "sponsor_crest_decal", Vector3(0.0, 2.20, -0.66), Vector2(1.42, 0.72), Vector3(0.0, PI, 0.0), 120.0, bottle_pivot)
	_add_signage_mount("hero_bottle_label_back", "sponsor_crest_decal", Vector3(0.0, 2.20, 0.66), Vector2(1.42, 0.72), Vector3.ZERO, 120.0, bottle_pivot)

	var drip_xf: Array[Transform3D] = []
	for i in 7:
		var t := float(i) / 6.0
		var dp := art_c + Vector3(0.35 + t * 2.1, 7.2 + sin(t * PI) * 1.45, -0.55 - t * 1.3)
		var ds := lerpf(0.34, 0.68, t)
		drip_xf.append(Transform3D(Basis.from_scale(Vector3(ds, ds * 1.15, ds)), dp))
	_add_multimesh("sphere", "mustard_bright", drip_xf, true, false)

	_add_label(art_c + Vector3(0.0, 0.36, -1.85), "THE GOLDEN SQUEEZE  ·  EST. 1923", 0.006, Color(PROV_CREAM), Vector3(0.0, PI, 0.0), false, 60.0, 40)
	_add_night_accent_light(art_c + Vector3(0.8, 3.8, -1.6), 2.0, 22.0, "ffe292")

	var hx_c := Vector3(-1031.0, GROUND_Y, 226.0)
	_add_part("cyl12", hx_c + Vector3(0.0, 0.22, 0.0), Vector3(2.2, 0.44, 2.2), "plaza_slate")
	_add_solid_box(hx_c + Vector3(0.0, 0.30, 0.0), Vector3(2.0, 0.60, 2.0), "SeedHelixPlinth")
	_add_part("cyl8", hx_c + Vector3(0.0, 2.55, 0.0), Vector3(0.14, 4.4, 0.14), "steel_brushed", Vector3.ZERO, false, true)
	var helix_gold: Array[Transform3D] = []
	var helix_steel: Array[Transform3D] = []
	for i in 12:
		var t := float(i) / 11.0
		var a := t * TAU * 1.65
		var y := 0.85 + t * 3.7
		helix_gold.append(Transform3D(Basis.from_scale(Vector3.ONE * 0.42), hx_c + Vector3(cos(a) * 0.72, y, sin(a) * 0.72)))
		helix_steel.append(Transform3D(Basis.from_scale(Vector3.ONE * 0.34), hx_c + Vector3(cos(a + PI) * 0.72, y, sin(a + PI) * 0.72)))
	_add_multimesh("sphere_lo", "mustard_bright", helix_gold, true, true)
	_add_multimesh("sphere_lo", "steel_brushed", helix_steel, false, true)

# ── 8. Provisional Monument, Poster Kiosk Mounts & Slogan Plaques ────────────

func _build_signage() -> void:
	var m_pos := Vector3(-1013.8, GROUND_Y, 198.2)
	_add_part("box", m_pos + Vector3(0.0, 1.15, 0.0), Vector3(0.48, 2.3, 4.8), "sign_bg")
	_add_part("box", m_pos + Vector3(0.0, 2.38, 0.0), Vector3(0.56, 0.24, 5.0), "mustard_gold")
	_add_solid_box(m_pos + Vector3(0.0, 1.15, 0.0), Vector3(0.6, 2.3, 4.9), "EntranceMonument")
	_add_signage_mount("monument_east_main", "campus_primary_sign", m_pos + Vector3(0.26, 1.25, 0.0), Vector2(4.4, 1.12), Vector3(0.0, PI * 0.5, 0.0), 120.0)
	_add_signage_mount("monument_west_banner", "event_banner", m_pos + Vector3(-0.26, 1.25, 0.0), Vector2(4.4, 1.12), Vector3(0.0, -PI * 0.5, 0.0), 120.0)

	# Double-sided replaceable poster kiosk frames (2:3 vertical aspect ratio)
	var kiosk_spots := [
		[Vector3(-1017.2, GROUND_Y, 211.5), 0.0, "kiosk_arrival"],
		[Vector3(-1028.4, GROUND_Y, 219.5), PI * 0.5, "kiosk_courtyard"],
	]
	for ks in kiosk_spots:
		var kp: Vector3 = ks[0]
		var ky: float = ks[1]
		var kid: String = ks[2]
		var basis_r := Basis.from_euler(Vector3(0.0, ky, 0.0))
		_add_part("box", kp + Vector3(0.0, 1.25, 0.0), Vector3(1.18, 1.72, 0.16), "sign_bg", Vector3(0.0, ky, 0.0), false, true)
		_add_part("box", kp + Vector3(0.0, 0.22, 0.0), Vector3(0.20, 0.48, 0.20), "steel_dark", Vector3.ZERO, false, true)
		_add_part("box", kp + Vector3(0.0, 2.15, 0.0), Vector3(1.26, 0.10, 0.22), "mustard_gold", Vector3(0.0, ky, 0.0), false, true)
		_add_signage_mount(kid + "_front", "promotional_poster", kp + basis_r * Vector3(0.0, 1.25, 0.09), Vector2(1.06, 1.58), Vector3(0.0, ky, 0.0), 75.0)
		_add_signage_mount(kid + "_back", "promotional_poster", kp + basis_r * Vector3(0.0, 1.25, -0.09), Vector2(1.06, 1.58), Vector3(0.0, ky + PI, 0.0), 75.0)

	var plaque_defs := [
		[Vector3(-1021.0, GROUND_Y, 211.9), SLOGANS[0], 0.0],
		[Vector3(-1049.5, GROUND_Y, 211.9), SLOGANS[1], 0.0],
		[Vector3(-1039.0, GROUND_Y, 230.8), SLOGANS[3], PI],
	]
	for pd in plaque_defs:
		var pp: Vector3 = pd[0]
		_add_part("box", pp + Vector3(0.0, 0.78, 0.0), Vector3(2.8, 1.1, 0.16), "sign_bg", Vector3(0.0, pd[2], 0.0), false, true)
		_add_part("box", pp + Vector3(0.0, 1.36, 0.0), Vector3(2.86, 0.08, 0.20), "mustard_gold", Vector3(0.0, pd[2], 0.0), false, true)
		_add_part("box", pp + Vector3(0.0, 0.22, 0.0), Vector3(0.22, 0.48, 0.22), "steel_dark", Vector3.ZERO, false, true)
		var facing := Vector3(0.0, pd[2], 0.0)
		var z_off := 0.10 if pd[2] == 0.0 else -0.10
		_add_label(pp + Vector3(0.0, 0.80, z_off), pd[1], 0.0046, Color(PROV_CREAM), facing, false, 48.0, 40)

# ── 9. Benches & Bollard Pathway Lights ──────────────────────────────────────

func _build_street_furniture_and_lights() -> void:
	var bench_top: Array[Transform3D] = []
	var bench_leg: Array[Transform3D] = []
	var bench_spots := [
		[Vector3(-1026.0, GROUND_Y, 214.0), 0.0],
		[Vector3(-1052.0, GROUND_Y, 214.0), 0.0],
		[Vector3(-1039.0, GROUND_Y, 222.5), 0.0],
		[Vector3(-1046.5, GROUND_Y, 226.0), PI * 0.5],
		[Vector3(-1031.5, GROUND_Y, 222.0), PI * 0.5],
	]
	for bs in bench_spots:
		var p: Vector3 = bs[0]
		var rot := Basis.from_euler(Vector3(0.0, bs[1], 0.0))
		bench_top.append(Transform3D(rot.scaled(Vector3(2.1, 0.10, 0.56)), p + Vector3(0.0, 0.48, 0.0)))
		for s: float in [-0.78, 0.78]:
			bench_leg.append(Transform3D(rot.scaled(Vector3(0.14, 0.46, 0.46)), p + rot * Vector3(s, 0.23, 0.0)))
	_add_multimesh("box", "timber", bench_top, false, true)
	_add_multimesh("box", "steel_dark", bench_leg, false, true)

	var bol_post: Array[Transform3D] = []
	var bol_cap: Array[Transform3D] = []
	for x: float in [-1051.5, -1042.5, -1034.5, -1025.5, -1017.5]:
		for z: float in [211.8, 229.8]:
			bol_post.append(Transform3D(Basis.from_scale(Vector3(0.16, 0.85, 0.16)), Vector3(x, GROUND_Y + 0.425, z)))
			bol_cap.append(Transform3D(Basis.from_scale(Vector3(0.19, 0.16, 0.19)), Vector3(x, GROUND_Y + 0.90, z)))
	_add_multimesh("cyl8", "steel_dark", bol_post, false, true)
	_add_multimesh("cyl8", "lamp_glow", bol_cap, false, false)

# ── 10. Modular Low-Poly Perimeter Trees ─────────────────────────────────────

func _build_campus_trees() -> void:
	var spots := [
		Vector3(-1066.0, GROUND_Y, 246.5),
		Vector3(-1066.0, GROUND_Y, 232.0),
		Vector3(-1066.0, GROUND_Y, 214.0),
		Vector3(-1014.0, GROUND_Y, 246.5),
		Vector3(-1014.0, GROUND_Y, 232.0),
		Vector3(-1039.5, GROUND_Y, 247.5),
		Vector3(-1054.0, GROUND_Y, 197.2),
		Vector3(-1044.0, GROUND_Y, 197.2),
		Vector3(-1032.0, GROUND_Y, 197.2),
		Vector3(-1022.5, GROUND_Y, 197.2),
	]
	var trunks: Array[Transform3D] = []
	var crowns_a: Array[Transform3D] = []
	var crowns_b: Array[Transform3D] = []
	for i in spots.size():
		var p: Vector3 = spots[i]
		var s := 0.88 + (i % 3) * 0.14
		trunks.append(Transform3D(Basis.from_scale(Vector3(0.38 * s, 2.8 * s, 0.38 * s)), p + Vector3(0.0, 1.4 * s, 0.0)))
		crowns_a.append(Transform3D(Basis.from_scale(Vector3(3.1 * s, 2.5 * s, 3.1 * s)), p + Vector3(0.0, 3.8 * s, 0.0)))
		crowns_b.append(Transform3D(Basis.from_scale(Vector3(2.2 * s, 1.9 * s, 2.2 * s)), p + Vector3(0.55 * s, 4.6 * s, -0.35 * s)))
	_add_multimesh("cyl8", "trunk", trunks, true, false)
	_add_multimesh("sphere_lo", "foliage_a", crowns_a, true, false)
	_add_multimesh("sphere_lo", "foliage_b", crowns_b, false, true)

# ── 11. Flush Courtyard Plaques (Legacy Coordinate Compatibility) ────────────

func _build_flush_runway_plaques() -> void:
	_plaque_positions = [
		Vector3(-1016.5, GROUND_Y + 0.04, 205.5),
		Vector3(-1022.0, GROUND_Y + 0.04, 205.5),
		Vector3(-1029.0, GROUND_Y + 0.04, 205.5),
		Vector3(-1036.0, GROUND_Y + 0.04, 205.5),
		Vector3(-1044.0, GROUND_Y + 0.04, 205.5),
		Vector3(-1051.0, GROUND_Y + 0.04, 205.5),
		Vector3(-1054.0, GROUND_Y + 0.04, 211.8),
		Vector3(-1049.0, GROUND_Y + 0.04, 215.0),
		Vector3(-1040.0, GROUND_Y + 0.04, 217.5),
		Vector3(-1033.5, GROUND_Y + 0.04, 222.5),
		Vector3(-1024.0, GROUND_Y + 0.04, 218.5),
		Vector3(-1019.0, GROUND_Y + 0.04, 211.5),
		Vector3(-1016.5, GROUND_Y + 0.04, 208.5),
	]
	var xf: Array[Transform3D] = []
	for p in _plaque_positions:
		xf.append(Transform3D(Basis.from_scale(Vector3(0.95, 0.02, 0.95)), p - Vector3(0.0, 0.012, 0.0)))
	_add_multimesh("cyl8", "plaque_brass", xf, false, true)
