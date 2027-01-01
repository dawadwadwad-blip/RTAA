extends Node3D
class_name EarlsMustardCampus

# Earl's Mustard Innovation Campus — modular architectural reimagining of Mayo Island.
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
const RUNWAY_LEN := 55.0
const RUNWAY_W := 8.5
const COLLISION_LAYER := 8

const LOD_DETAIL_END := 120.0
const LOD_PROXY_BEGIN := 112.0

# Verbatim Earl's Mustard branding copy from First-in-Dright/data/pr_assets.json
const SLOGANS := [
	"Earl's Mustard: The safe, tested condiment for the modern urban landscape.",
	"Earl's Mustard: Approved for public consumption where regulations permit.",
	"Earl's Mustard: Meeting specification since 1923.",
	"Earl's Mustard: Consistency you can file away.",
	"Earl's Mustard: In every tube, a sealed promise.",
]

# Shared material palette (low draw calls, GL Compatibility safe)
var _mats := {}
var _meshes := {}
var _colliders: Array[StaticBody3D] = []
var _multimesh_count := 0
var _multimesh_instances := 0
var _lod_detail_nodes := 0
var _lod_proxy_nodes := 0
var _tri_estimate := 0
var _plaque_positions: Array[Vector3] = []

func build(host_world: Node = null) -> void:
	name = "EarlsMustardCampus"
	_init_palette()
	_init_meshes()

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

	# If mounted inside james_open_world.gd, also preserve the two paved approach beams
	# when mayo_play_park.gd delegates to us.
	if host_world != null and host_world.get("crossing") != null:
		var b = host_world.crossing
		b.beam(Vector3(-1003, 8.29, 203), Vector3(-1012, 8.93, 203), 6.0, 0.18, "c8ae7c", true)
		b.beam(Vector3(-999, 8.43, 167), Vector3(-1001, 8.55, 203), 4.7, 0.12, "c9b490", true)

func get_plaque_positions() -> Array[Vector3]:
	return _plaque_positions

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
		"collider_bodies": _colliders.size(),
		"lod_detail_nodes": _lod_detail_nodes,
		"lod_proxy_nodes": _lod_proxy_nodes,
		"estimated_triangles": _tri_estimate,
		"footprint_min": [FOOTPRINT_MIN.x, FOOTPRINT_MIN.y],
		"footprint_max": [FOOTPRINT_MAX.x, FOOTPRINT_MAX.y],
		"runway_center": [CENTER.x, RUNWAY_Y, RUNWAY_Z],
		"runway_size": [RUNWAY_LEN, RUNWAY_W],
	}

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
	_mat("plaza", "d6d2c7", 0.84)
	_mat("plaza_slate", "3c434a", 0.68)
	_mat("curb", "b8b2a6", 0.80)
	_mat("runway_yellow", "dca30e", 0.54)
	_mat("runway_shoulder", "2b3138", 0.84)
	_mat("runway_stripe", "f7f5eb", 0.50)
	_mat("mustard_gold", "d49c0c", 0.34, 0.25)
	_mat("mustard_bright", "ebb412", 0.28, 0.18)
	_mat("mustard_deep", "b57f08", 0.36, 0.30)
	_mat("solar_yellow", "dca310", 0.24, 0.38)
	_mat("solar_cell", "263547", 0.18, 0.55)
	_mat("steel_dark", "2b3238", 0.42, 0.65)
	_mat("steel_brushed", "a8b0b8", 0.30, 0.78)
	_mat("brass", "c99c38", 0.26, 0.82)
	_mat("glass_curtain", "6ea8bc", 0.08, 0.18, 0.56)
	_mat("glass_pavilion", "8bc0cc", 0.07, 0.14, 0.44)
	_mat("glass_skylight", "9bcad6", 0.10, 0.12, 0.52)
	_mat("interior_core", "ede0ba", 0.78, 0.0, 1.0, "f5d273", 0.42)
	_mat("interior_slab", "d8d0bc", 0.82)
	_mat("soffit", "f0ece2", 0.76)
	_mat("timber", "9e6d3e", 0.70)
	_mat("timber_dark", "6d4928", 0.78)
	_mat("pool_water", "2a87a0", 0.06, 0.10, 0.86)
	_mat("foliage_a", "4a7c38", 0.88)
	_mat("foliage_b", "629440", 0.86)
	_mat("pollinator_gold", "f4cb3c", 0.74)
	_mat("trunk", "5d4531", 0.90)
	_mat("lamp_glow", "ffe999", 0.25, 0.0, 1.0, "ffdf6b", 1.8)
	_mat("runway_light_amber", "ffc838", 0.20, 0.0, 1.0, "ffbe24", 2.2)
	_mat("runway_light_green", "4cd97a", 0.20, 0.0, 1.0, "34d96a", 2.0)
	_mat("sign_bg", "22282d", 0.50, 0.20)
	_mat("plaque_brass", "cfa43a", 0.30, 0.75)

func _init_meshes() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_meshes["box"] = box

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

# ── 1. Ground Terrace & Architectural Plazas ─────────────────────────────────

func _build_ground_and_plazas() -> void:
	# Exact Mayo Island turf base matching original mayo_play_park.gd
	_add_part("box", Vector3(-1040.0, 8.52, 223.0), Vector3(58.0, 0.99, 56.0), "turf", Vector3.ZERO, false)
	_add_solid_box(Vector3(-1040.0, 8.52, 223.0), Vector3(58.0, 0.99, 56.0), "CampusGround")

	# Perimeter architectural low trim lip (strictly flush with island edge)
	_add_part("box", Vector3(-1040.0, GROUND_Y + 0.02, 250.7), Vector3(58.0, 0.08, 0.6), "curb", Vector3.ZERO, false)
	_add_part("box", Vector3(-1040.0, GROUND_Y + 0.02, 195.3), Vector3(58.0, 0.08, 0.6), "curb", Vector3.ZERO, false)
	_add_part("box", Vector3(-1068.7, GROUND_Y + 0.02, 223.0), Vector3(0.6, 0.08, 56.0), "curb", Vector3.ZERO, false)
	# East trim leaves generous gap at z=200..208 for the takeout arrival ramp!
	_add_part("box", Vector3(-1011.3, GROUND_Y + 0.02, 229.5), Vector3(0.6, 0.08, 43.0), "curb", Vector3.ZERO, false)

	# Central limestone courtyard plaza spanning from arrival apron to Lab 01 & Tasting Pavilion
	_add_part("box", Vector3(-1038.0, GROUND_Y + 0.015, 221.5), Vector3(44.0, 0.03, 21.0), "plaza", Vector3.ZERO, false)
	# Arrival promenade apron directly connecting to the takeout ramp at (-1012, 9.02, 203)
	_add_part("box", Vector3(-1016.5, GROUND_Y + 0.016, 208.5), Vector3(11.0, 0.032, 14.0), "plaza", Vector3.ZERO, false)

	# Dark slate architectural runner inlays guiding foot traffic
	_add_part("box", Vector3(-1034.0, GROUND_Y + 0.024, 217.5), Vector3(36.0, 0.02, 1.3), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1024.0, GROUND_Y + 0.024, 222.5), Vector3(1.4, 0.02, 22.0), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1053.0, GROUND_Y + 0.024, 222.5), Vector3(1.4, 0.02, 22.0), "plaza_slate", Vector3.ZERO, false)
	_add_part("box", Vector3(-1034.0, GROUND_Y + 0.024, 211.6), Vector3(1.6, 0.02, 4.0), "plaza_slate", Vector3.ZERO, false)

# ── 2. Yellow Runway for First in Dright ─────────────────────────────────────

func _build_yellow_runway() -> void:
	# Primary runway deck (unobstructed East-West corridor, z in [201.25, 209.75])
	_add_part("box", Vector3(CENTER.x, RUNWAY_Y, RUNWAY_Z), Vector3(RUNWAY_LEN, 0.06, RUNWAY_W), "runway_yellow", Vector3.ZERO, false)

	# Dark slate safety shoulders along north and south edges
	for s in [-1.0, 1.0]:
		_add_part("box", Vector3(CENTER.x, RUNWAY_Y - 0.004, RUNWAY_Z + s * (RUNWAY_W * 0.5 + 0.48)), Vector3(RUNWAY_LEN + 0.8, 0.052, 0.96), "runway_shoulder", Vector3.ZERO, false)
		# Solid crisp white runway edge lines
		_add_part("box", Vector3(CENTER.x, RUNWAY_Y + 0.034, RUNWAY_Z + s * (RUNWAY_W * 0.5 - 0.28)), Vector3(RUNWAY_LEN - 0.6, 0.008, 0.16), "runway_stripe", Vector3.ZERO, false)

	# Centerline dashes + threshold piano keys batched into MultiMesh
	var stripe_xf: Array[Transform3D] = []
	# Dashed centerline
	for i in 11:
		var x := -1061.5 + i * 4.3
		stripe_xf.append(Transform3D(Basis.from_scale(Vector3(2.4, 0.008, 0.22)), Vector3(x, RUNWAY_Y + 0.035, RUNWAY_Z)))
	# Threshold piano keys at both ends
	for end_x in [-1066.2, -1013.8]:
		for k in 6:
			var z_off := -3.1 + k * 1.24
			stripe_xf.append(Transform3D(Basis.from_scale(Vector3(2.1, 0.009, 0.52)), Vector3(end_x, RUNWAY_Y + 0.035, RUNWAY_Z + z_off)))
	# Aiming point bars (two pairs)
	for ax in [-1058.5, -1021.5]:
		for s in [-1.0, 1.0]:
			stripe_xf.append(Transform3D(Basis.from_scale(Vector3(3.2, 0.009, 0.75)), Vector3(ax, RUNWAY_Y + 0.035, RUNWAY_Z + s * 2.1)))
	_add_multimesh("box", "runway_stripe", stripe_xf, false, false)

	# Painted flat runway stencil labels (clearly readable from aerial approaches)
	_add_label(Vector3(-1062.8, RUNWAY_Y + 0.055, RUNWAY_Z), "09", 0.038, Color("f7f5eb"), Vector3(-PI * 0.5, PI * 0.5, 0.0), false, 240.0, 64)
	_add_label(Vector3(-1017.2, RUNWAY_Y + 0.055, RUNWAY_Z), "27", 0.038, Color("f7f5eb"), Vector3(-PI * 0.5, -PI * 0.5, 0.0), false, 240.0, 64)
	_add_label(Vector3(-1040.0, RUNWAY_Y + 0.055, RUNWAY_Z), "FIRST IN DRIGHT", 0.032, Color("22282d"), Vector3(-PI * 0.5, 0.0, 0.0), false, 260.0, 56)

	# Low-profile runway edge lights & threshold markers (MultiMesh)
	var amber_xf: Array[Transform3D] = []
	var housing_xf: Array[Transform3D] = []
	var green_xf: Array[Transform3D] = []
	for i in 12:
		var x := -1066.5 + i * 4.82
		for s: float in [-1.0, 1.0]:
			var lz: float = RUNWAY_Z + s * (RUNWAY_W * 0.5 + 0.48)
			housing_xf.append(Transform3D(Basis.from_scale(Vector3(0.28, 0.16, 0.28)), Vector3(x, RUNWAY_Y + 0.08, lz)))
			amber_xf.append(Transform3D(Basis.from_scale(Vector3(0.20, 0.12, 0.20)), Vector3(x, RUNWAY_Y + 0.20, lz)))
	# Green threshold light bars at west/east ends
	for end_x in [-1067.6, -1012.4]:
		for k in 5:
			var lz := RUNWAY_Z - 3.2 + k * 1.6
			housing_xf.append(Transform3D(Basis.from_scale(Vector3(0.26, 0.16, 0.26)), Vector3(end_x, RUNWAY_Y + 0.08, lz)))
			green_xf.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.12, 0.22)), Vector3(end_x, RUNWAY_Y + 0.20, lz)))
	_add_multimesh("box", "steel_dark", housing_xf, false, true)
	_add_multimesh("sphere_lo", "runway_light_amber", amber_xf, false, false)
	_add_multimesh("sphere_lo", "runway_light_green", green_xf, false, false)

# ── 3. Contemporary Glass Research Buildings ─────────────────────────────────

func _build_glass_building(pos: Vector3, size: Vector3, floors: int, overhang: float, bname: String, rot_y := 0.0) -> void:
	var h := size.y
	var cx := pos.x
	var cz := pos.z
	var y0 := GROUND_Y

	# Collision matches main building footprint (solid)
	_add_solid_box(Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x, h, size.z), bname, rot_y)

	# Distant opaque LOD massing shell (ultra-cheap from across the river)
	_add_part("box", Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x * 0.99, h * 0.98, size.z * 0.99), "glass_curtain", Vector3(0.0, rot_y, 0.0), false, false, true)
	_add_part("box", Vector3(cx, y0 + h + 0.25, cz), Vector3(size.x + overhang * 2.0, 0.55, size.z + overhang * 2.0), "mustard_gold", Vector3(0.0, rot_y, 0.0), false, false, true)

	# Dark steel base plinth
	_add_part("box", Vector3(cx, y0 + 0.35, cz), Vector3(size.x + 0.3, 0.7, size.z + 0.3), "steel_dark")

	# Warm glowing recessed interior core
	_add_part("box", Vector3(cx, y0 + h * 0.5, cz), Vector3(size.x - 2.6, h - 1.1, size.z - 2.6), "interior_core", Vector3.ZERO, false, true)

	# Intermediate concrete floor slabs visible through curtain wall
	for f in range(1, floors):
		var fy := y0 + h * (float(f) / float(floors))
		_add_part("box", Vector3(cx, fy, cz), Vector3(size.x - 0.15, 0.28, size.z - 0.15), "interior_slab", Vector3.ZERO, false, true)

	# Translucent glass curtain wall shell
	_add_part("box", Vector3(cx, y0 + 0.7 + (h - 0.7) * 0.5, cz), Vector3(size.x, h - 0.7, size.z), "glass_curtain", Vector3.ZERO, true)

	# Modular vertical anodized steel mullions + horizontal transoms (MultiMesh!)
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
	# Horizontal floor-line spandrel mullions
	for f in range(1, floors):
		var fy := y0 + h * (float(f) / float(floors))
		for s in [-1.0, 1.0]:
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(size.x + 0.22, 0.22, 0.18)), Vector3(cx, fy, cz + s * (size.z * 0.5 + 0.08))))
			mul_xf.append(Transform3D(Basis.from_scale(Vector3(0.18, 0.22, size.z + 0.22)), Vector3(cx + s * (size.x * 0.5 + 0.08), fy, cz)))
	_add_multimesh("box", "steel_dark", mul_xf, false, true)

	# Cantilevered mustard-gold architectural roof overhang + bright soffit underside
	_add_part("box", Vector3(cx, y0 + h + 0.04, cz), Vector3(size.x + overhang * 2.0, 0.14, size.z + overhang * 2.0), "soffit")
	_add_part("box", Vector3(cx, y0 + h + 0.36, cz), Vector3(size.x + overhang * 2.0 + 0.12, 0.56, size.z + overhang * 2.0 + 0.12), "mustard_gold")

	# Rooftop skylight atrium monitor
	_add_part("box", Vector3(cx, y0 + h + 1.05, cz), Vector3(size.x * 0.52, 0.85, size.z * 0.44), "glass_skylight", Vector3.ZERO, false, true)
	_add_part("box", Vector3(cx, y0 + h + 1.50, cz), Vector3(size.x * 0.56, 0.16, size.z * 0.48), "steel_dark", Vector3.ZERO, false, true)

func _build_research_building_a() -> void:
	# Earl's Lab 01: Rheology & Emulsion (South-West Wing)
	_build_glass_building(Vector3(-1055.0, GROUND_Y, 238.5), Vector3(19.0, 9.6, 12.0), 2, 1.8, "Lab01_Rheology")
	# Vertical mustard-gold architectural sun-fin accents along north facade
	var fins: Array[Transform3D] = []
	for i in 6:
		var fx := -1062.0 + i * 2.8
		fins.append(Transform3D(Basis.from_scale(Vector3(0.24, 8.2, 0.95)), Vector3(fx, GROUND_Y + 4.9, 232.1)))
	_add_multimesh("box", "mustard_bright", fins, false, true)
	# Facade signage
	_add_label(Vector3(-1055.0, GROUND_Y + 10.0, 230.6), "LAB 01  /  RHEOLOGY & EMULSION", 0.015, Color("1a1f24"), Vector3(0.0, PI, 0.0), false, 110.0, 48)

func _build_research_building_b() -> void:
	# Viscosity Foundry & Test Kitchen (South-East Wing)
	_build_glass_building(Vector3(-1024.0, GROUND_Y, 239.0), Vector3(16.0, 7.6, 10.5), 2, 1.5, "Lab02_ViscosityFoundry")
	# Rooftop stainless mustard-clarification tanks (satirical Silicon Valley touch)
	for i in 3:
		var tx := -1028.5 + i * 2.6
		_add_part("cyl12", Vector3(tx, GROUND_Y + 9.25, 242.0), Vector3(1.6, 2.2, 1.6), "steel_brushed", Vector3.ZERO, false, true)
		_add_part("cyl12", Vector3(tx, GROUND_Y + 10.42, 242.0), Vector3(1.75, 0.22, 1.75), "brass", Vector3.ZERO, false, true)
	_add_label(Vector3(-1024.0, GROUND_Y + 8.0, 232.1), "VISCOSITY FOUNDRY", 0.016, Color("1a1f24"), Vector3(0.0, PI, 0.0), false, 110.0, 48)

func _build_control_pavilion() -> void:
	# Miniature glass telemetry / Dright Control office north of the runway
	_build_glass_building(Vector3(-1062.0, GROUND_Y, 198.3), Vector3(7.4, 4.4, 3.8), 1, 0.9, "DrightControl")
	# Rooftop minimalist antenna mast
	_add_part("cyl8", Vector3(-1064.5, GROUND_Y + 6.3, 198.3), Vector3(0.14, 3.2, 0.14), "steel_brushed", Vector3.ZERO, false, true)
	_add_part("sphere_lo", Vector3(-1064.5, GROUND_Y + 8.0, 198.3), Vector3(0.32, 0.32, 0.32), "runway_light_amber", Vector3.ZERO, false, true)
	_add_label(Vector3(-1062.0, GROUND_Y + 4.78, 201.18), "DRIGHT CONTROL", 0.010, Color("1a1f24"), Vector3.ZERO, false, 80.0, 42)

# ── 4. Yellow Solar Canopies ─────────────────────────────────────────────────

func _add_solar_canopy_row(start_pos: Vector3, count: int, spacing: Vector3, wing_size: Vector3, tilt_rad: float) -> void:
	var post_xf: Array[Transform3D] = []
	var frame_xf: Array[Transform3D] = []
	var cell_xf: Array[Transform3D] = []
	var wing_basis := Basis.from_euler(Vector3(tilt_rad, 0.0, 0.0))

	for i in count:
		var p := start_pos + spacing * float(i)
		# Two slim V-angled charcoal steel columns
		for side in [-1.0, 1.0]:
			var b := Basis.from_euler(Vector3(0.0, 0.0, side * 0.14)).scaled(Vector3(0.22, 3.7, 0.22))
			post_xf.append(Transform3D(b, Vector3(p.x + side * 0.25, GROUND_Y + 1.82, p.z)))
		# Yellow photovoltaic outer frame wing
		var top_p := Vector3(p.x, GROUND_Y + 3.85, p.z)
		frame_xf.append(Transform3D(wing_basis.scaled(wing_size), top_p))
		# Recessed dark solar cell strips across the top surface
		for r in 3:
			var local_z := -wing_size.z * 0.28 + r * (wing_size.z * 0.28)
			var cell_pos := top_p + wing_basis * Vector3(0.0, wing_size.y * 0.55, local_z)
			cell_xf.append(Transform3D(wing_basis.scaled(Vector3(wing_size.x - 0.35, 0.04, wing_size.z * 0.21)), cell_pos))

	_add_multimesh("box", "steel_dark", post_xf, true, false)
	_add_multimesh("box", "solar_yellow", frame_xf, true, false)
	_add_multimesh("box", "solar_cell", cell_xf, false, true)

func _build_solar_canopies() -> void:
	# Arrival Promenade canopy (east side, south of runway)
	_add_solar_canopy_row(Vector3(-1019.0, GROUND_Y, 214.5), 3, Vector3(0.0, 0.0, 4.6), Vector3(5.6, 0.20, 3.4), -0.16)
	# West Innovation Solar Arcade (between Lab 01 and runway, south of z=211.5)
	_add_solar_canopy_row(Vector3(-1059.5, GROUND_Y, 216.0), 3, Vector3(0.0, 0.0, 4.8), Vector3(6.2, 0.20, 3.6), -0.18)
	# Twin courtyard canopy wings flanking the reflecting pool south side
	_add_solar_canopy_row(Vector3(-1044.5, GROUND_Y, 229.0), 2, Vector3(11.0, 0.0, 0.0), Vector3(5.2, 0.18, 3.2), -0.15)

# ── 5. Tasting Pavilion (Octagonal Glass, Timber & Brass Rotunda) ────────────

func _build_tasting_pavilion() -> void:
	var c := Vector3(-1033.5, GROUND_Y, 217.5)
	var r := 4.15
	var h := 3.85

	# Stepped circular stone plinth (walkable top)
	_add_part("cyl12", c + Vector3(0.0, 0.12, 0.0), Vector3(r * 2.25, 0.24, r * 2.25), "plaza_slate")
	_add_part("cyl12", c + Vector3(0.0, 0.26, 0.0), Vector3(r * 2.08, 0.12, r * 2.08), "curb")

	# 8 slender brushed-brass perimeter columns
	var col_xf: Array[Transform3D] = []
	for i in 8:
		var a := i * TAU / 8.0 + PI / 8.0
		var cp := c + Vector3(cos(a) * (r - 0.28), h * 0.5 + 0.28, sin(a) * (r - 0.28))
		col_xf.append(Transform3D(Basis.from_scale(Vector3(0.22, h, 0.22)), cp))
	_add_multimesh("cyl8", "brass", col_xf, true, false)

	# Curved open-air glass windbreak panels around south/west quadrant
	for i: int in [2, 3, 4, 5]:
		var a: float = i * TAU / 8.0
		var gp := c + Vector3(cos(a) * (r - 0.28), 1.55, sin(a) * (r - 0.28))
		_add_part("box", gp, Vector3(2.65, 2.35, 0.10), "glass_pavilion", Vector3(0.0, -a + PI * 0.5, 0.0), false, true)

	# Warm timber tasting counter (central island ring proxy + solid)
	_add_part("cyl12", c + Vector3(0.0, 0.80, 0.0), Vector3(3.15, 1.02, 3.15), "timber")
	_add_part("cyl12", c + Vector3(0.0, 1.35, 0.0), Vector3(3.45, 0.12, 3.45), "soffit")
	_add_solid_box(c + Vector3(0.0, 0.85, 0.0), Vector3(3.0, 1.15, 3.0), "TastingBarCounter")

	# Brass triple-tap mustard dispenser silhouettes on counter
	for k in 3:
		var a := k * TAU / 3.0
		var tp := c + Vector3(cos(a) * 0.72, 1.72, sin(a) * 0.72)
		_add_part("cyl8", tp, Vector3(0.20, 0.68, 0.20), "brass", Vector3.ZERO, false, true)
		_add_part("sphere_lo", tp + Vector3(0.0, 0.40, 0.0), Vector3(0.32, 0.32, 0.32), "mustard_bright", Vector3.ZERO, false, true)

	# 6 minimalist bar stools around tasting counter (MultiMesh)
	var stool_post: Array[Transform3D] = []
	var stool_top: Array[Transform3D] = []
	for i in 6:
		var a := i * TAU / 6.0
		var sp := c + Vector3(cos(a) * 2.25, 0.32, sin(a) * 2.25)
		stool_post.append(Transform3D(Basis.from_scale(Vector3(0.14, 0.62, 0.14)), sp + Vector3(0.0, 0.31, 0.0)))
		stool_top.append(Transform3D(Basis.from_scale(Vector3(0.50, 0.10, 0.50)), sp + Vector3(0.0, 0.66, 0.0)))
	_add_multimesh("cyl8", "steel_dark", stool_post, false, true)
	_add_multimesh("cyl8", "timber_dark", stool_top, false, true)

	# Cantilevered mustard-gold circular roof + warm soffit + glass oculus skylight
	_add_part("cyl12", c + Vector3(0.0, h + 0.18, 0.0), Vector3(r * 2.48, 0.16, r * 2.48), "soffit")
	_add_part("cyl12", c + Vector3(0.0, h + 0.48, 0.0), Vector3(r * 2.55, 0.46, r * 2.55), "mustard_gold")
	_add_part("cyl12", c + Vector3(0.0, h + 0.80, 0.0), Vector3(2.8, 0.24, 2.8), "glass_skylight", Vector3.ZERO, false, true)

	# Crisp fascia title overlooking the runway
	_add_label(c + Vector3(0.0, h + 0.52, -r * 1.29), "EARL'S TASTING PAVILION", 0.011, Color("1a1f24"), Vector3(0.0, PI, 0.0), false, 85.0, 44)
	_add_label(c + Vector3(0.0, h + 0.52, r * 1.29), SLOGANS[2], 0.008, Color("1a1f24"), Vector3.ZERO, false, 70.0, 40)

# ── 6. Landscaped Courtyard: Reflecting Pool & Planters ──────────────────────

func _build_courtyard_water_and_planters() -> void:
	var pool_c := Vector3(-1039.0, GROUND_Y, 226.0)
	# Stone coping border
	_add_part("box", pool_c + Vector3(0.0, 0.16, 0.0), Vector3(7.4, 0.32, 4.4), "curb")
	# Reflective teal-blue water sheet
	_add_part("box", pool_c + Vector3(0.0, 0.27, 0.0), Vector3(6.6, 0.14, 3.6), "pool_water", Vector3.ZERO, false)
	# Minimal brass fountain jet centerpiece
	_add_part("cyl8", pool_c + Vector3(0.0, 0.65, 0.0), Vector3(0.32, 0.72, 0.32), "brass", Vector3.ZERO, false, true)
	_add_part("sphere_lo", pool_c + Vector3(0.0, 1.15, 0.0), Vector3(0.55, 0.68, 0.55), "glass_skylight", Vector3.ZERO, false, true)
	_add_solid_box(pool_c + Vector3(0.0, 0.22, 0.0), Vector3(7.4, 0.44, 4.4), "ReflectingPoolCurb")

	# Terraced planter beds with rounded shrubs & mustard-gold pollinator tufts (MultiMesh)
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
	# Hero Sculpture: "THE GOLDEN SQUEEZE" — monumental tilted golden squeeze bottle
	var art_c := Vector3(-1044.5, GROUND_Y, 217.5)
	_add_part("box", art_c + Vector3(0.0, 0.28, 0.0), Vector3(3.6, 0.56, 3.6), "curb")
	_add_part("box", art_c + Vector3(0.0, 0.78, 0.0), Vector3(2.6, 0.46, 2.6), "plaza_slate")
	_add_solid_box(art_c + Vector3(0.0, 0.60, 0.0), Vector3(3.6, 1.2, 3.6), "HeroSculpturePlinth")

	# Tilted bottle pivot (dramatic upward dynamic pose)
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

	# Label band wrapping the hero squeeze bottle
	var band := MeshInstance3D.new()
	band.mesh = _meshes["cyl12"]
	band.material_override = _mats["sign_bg"]
	band.position = Vector3(0.0, 2.20, 0.0)
	band.scale = Vector3(1.91, 1.45, 1.24)
	bottle_pivot.add_child(band)
	_tri_estimate += _mesh_tris("cyl12")

	# Dynamic floating mustard-drip arc rising out of the nozzle
	var drip_xf: Array[Transform3D] = []
	for i in 7:
		var t := float(i) / 6.0
		var dp := art_c + Vector3(0.35 + t * 2.1, 7.2 + sin(t * PI) * 1.45, -0.55 - t * 1.3)
		var ds := lerpf(0.34, 0.68, t)
		drip_xf.append(Transform3D(Basis.from_scale(Vector3(ds, ds * 1.15, ds)), dp))
	_add_multimesh("sphere", "mustard_bright", drip_xf, true, false)

	_add_label(art_c + Vector3(0.0, 1.02, -1.35), "THE GOLDEN SQUEEZE\nEST. 1923", 0.008, Color("f2c629"), Vector3(0.0, PI, 0.0), false, 60.0, 40)

	# Secondary Public Art: "SEED HELIX" kinetic sculpture east of reflecting pool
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

# ── 8. Campus Monument & Slogan Signage ──────────────────────────────────────

func _build_signage() -> void:
	# Monument entrance sign near the east takeout ramp (north of runway entrance, clear of paths)
	var m_pos := Vector3(-1013.8, GROUND_Y, 198.2)
	_add_part("box", m_pos + Vector3(0.0, 1.15, 0.0), Vector3(0.48, 2.3, 4.8), "sign_bg")
	_add_part("box", m_pos + Vector3(0.0, 2.38, 0.0), Vector3(0.56, 0.24, 5.0), "mustard_gold")
	_add_solid_box(m_pos + Vector3(0.0, 1.15, 0.0), Vector3(0.6, 2.3, 4.9), "EntranceMonument")
	_add_label(m_pos + Vector3(0.28, 1.25, 0.0), "EARL'S MUSTARD\nINNOVATION CAMPUS", 0.011, Color("f2c629"), Vector3(0.0, PI * 0.5, 0.0), false, 90.0, 48)
	_add_label(m_pos + Vector3(-0.28, 1.25, 0.0), "WELCOME TO FIRST IN DRIGHT\nEARL'S MUSTARD SPONSORED EVENT", 0.008, Color("f7f5eb"), Vector3(0.0, -PI * 0.5, 0.0), false, 80.0, 42)

	# Courtyard corporate-satire slogan plaques (verbatim from pr_assets.json)
	var plaque_defs := [
		[Vector3(-1021.0, GROUND_Y, 211.9), SLOGANS[0], 0.0],
		[Vector3(-1049.5, GROUND_Y, 211.9), SLOGANS[1], 0.0],
		[Vector3(-1039.0, GROUND_Y, 230.8), SLOGANS[3], PI],
	]
	for pd in plaque_defs:
		var pp: Vector3 = pd[0]
		_add_part("box", pp + Vector3(0.0, 0.78, 0.0), Vector3(2.8, 1.1, 0.16), "sign_bg", Vector3(0.0, pd[2], 0.0), false, true)
		_add_part("box", pp + Vector3(0.0, 0.22, 0.0), Vector3(0.22, 0.48, 0.22), "steel_dark", Vector3.ZERO, false, true)
		var facing := Vector3(0.0, pd[2], 0.0)
		var z_off := 0.10 if pd[2] == 0.0 else -0.10
		_add_label(pp + Vector3(0.0, 0.80, z_off), pd[1], 0.0046, Color("f7f5eb"), facing, false, 48.0, 40)

# ── 9. Benches & Bollard Pathway Lights ──────────────────────────────────────

func _build_street_furniture_and_lights() -> void:
	# Modern timber-and-steel courtyard benches (MultiMesh)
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
		for s in [-0.78, 0.78]:
			bench_leg.append(Transform3D(rot.scaled(Vector3(0.14, 0.46, 0.46)), p + rot * Vector3(s, 0.23, 0.0)))
	_add_multimesh("box", "timber", bench_top, false, true)
	_add_multimesh("box", "steel_dark", bench_leg, false, true)

	# Low architectural bollard lights lining courtyard walkways (MultiMesh)
	var bol_post: Array[Transform3D] = []
	var bol_cap: Array[Transform3D] = []
	for x in [-1051.5, -1042.5, -1034.5, -1025.5, -1017.5]:
		for z in [211.8, 229.8]:
			bol_post.append(Transform3D(Basis.from_scale(Vector3(0.16, 0.85, 0.16)), Vector3(x, GROUND_Y + 0.425, z)))
			bol_cap.append(Transform3D(Basis.from_scale(Vector3(0.19, 0.16, 0.19)), Vector3(x, GROUND_Y + 0.90, z)))
	_add_multimesh("cyl8", "steel_dark", bol_post, false, true)
	_add_multimesh("cyl8", "lamp_glow", bol_cap, false, false)

# ── 10. Modular Low-Poly Perimeter Trees ─────────────────────────────────────

func _build_campus_trees() -> void:
	# Carefully placed strictly on outer campus corners/edges (zero runway/sightline clipping)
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

# ── 11. Flush Courtyard Plaques (Compatible with verify_mayo_park.gd) ────────

func _build_flush_runway_plaques() -> void:
	# Keeps the 13-pad ring API alive as sleek flush architectural brass inlays
	# along the east arrival / tasting courtyard / runway edge loop.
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
		xf.append(Transform3D(Basis.from_scale(Vector3(1.15, 0.025, 1.15)), p - Vector3(0.0, 0.012, 0.0)))
	_add_multimesh("cyl8", "plaque_brass", xf, false, true)
