extends Node3D
## Final-game-detail Jefferson Park stairs & bluff overlook slice built directly from
## cooked GIS centerlines and 3DEP elevations (data/jefferson_park_stairs_route.json).
## Matched to the 408 Cedar St base reference photo (3646.jpg) and handoff spec:
##   - Procedural FastNoiseLite/course PBR textures (weathered concrete, split-face
##     segmental blocks, running-bond Richmond brick, wood bench grain)
##   - 408 Cedar St base: wide concrete sidewalk apron, concrete stairs with nosings,
##     5-tier stepped buff block walls with caps & base greenery tufts, spear-top black
##     wrought-iron picket fence, slim pipe handrails + lower center divider rail,
##     and left-curb sign post assembly
##   - All 4 stair flights with uniform lift, tread nosings, side curbs, and smooth
##     collision ramps + sloped landing approach wedges
##   - Middle landing: running-bond curved brick wall with end piers, limestone coping,
##     park bench with armrests, and classic fluted green lamp post with acorn globe
##   - Upper overlook plaza: twin benches with armrests, paired lamps, park bin, marker
##     plaque, planting bed, and spear-top bluff guardrail
##   - Multi-lobe organic hillside tree canopies and shrub clusters flanking the climb.
## Does not rebuild map tiles or modify existing local edits.

const ROUTE_JSON_PATH := "res://../../data/jefferson_park_stairs_route.json"
const WALK_LAYER := 1
const SIDEWALK_LAYER := 8

const PATH_WIDTH := 2.4
const STAIR_WIDTH := 2.5
const MAX_RISER_M := 0.175
const SURFACE_OFFSET_M := 0.16
const STAIR_LIFT_M := 0.62
const HANDRAIL_HEIGHT_M := 0.92

var _mat_concrete_a: StandardMaterial3D
var _mat_concrete_b: StandardMaterial3D
var _mat_nosing: StandardMaterial3D
var _mat_sidewalk: StandardMaterial3D
var _mat_block_wall: StandardMaterial3D
var _mat_block_cap: StandardMaterial3D
var _mat_iron_black: StandardMaterial3D
var _mat_brick_wall: StandardMaterial3D
var _mat_coping: StandardMaterial3D
var _mat_lamp_post: StandardMaterial3D
var _mat_globe_warm: StandardMaterial3D
var _mat_wood_slat: StandardMaterial3D
var _mat_trunk: StandardMaterial3D
var _mat_foliage_dark: StandardMaterial3D
var _mat_foliage_mid: StandardMaterial3D
var _mat_foliage_bright: StandardMaterial3D
var _mat_mulch: StandardMaterial3D
var _mat_sign_face: StandardMaterial3D
var _mat_no_parking_face: StandardMaterial3D
var _mat_plaque: StandardMaterial3D


func _ready() -> void:
	_init_materials()
	var data := _load_route_data()
	if data.is_empty():
		push_warning("JeffersonParkStairs: could not load route data from " + ROUTE_JSON_PATH)
		return
	_build_slice(data)


func _make_noise_texture(seed_val: int, freq: float, base_col: Color, var_col: Color, w: int = 128, h: int = 128) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.frequency = freq
	n.fractal_octaves = 3
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var t := clampf(n.get_noise_2d(float(x), float(y)) * 0.5 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, base_col.lerp(var_col, t))
	return ImageTexture.create_from_image(img)


func _make_course_texture(seed_val: int, base_col: Color, alt_col: Color, mortar_col: Color, rows: int, cols: int, stagger: bool) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.frequency = 0.09
	var w := 128
	var h := 128
	var row_h := float(h) / float(rows)
	var col_w := float(w) / float(cols)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var r := int(floor(float(y) / row_h))
		var ry := fmod(float(y), row_h)
		var x_off := (col_w * 0.5) if (stagger and (r % 2 == 1)) else 0.0
		for x in range(w):
			var fx := float(x) + x_off
			var rx := fmod(fx, col_w)
			if ry < 2.0 or rx < 2.0:
				img.set_pixel(x, y, mortar_col)
			else:
				var cell_hash := fmod(sin(float(r) * 12.9898 + floor(fx / col_w) * 78.233) * 43758.5453, 1.0)
				cell_hash = absf(cell_hash)
				var noise_t := clampf(n.get_noise_2d(float(x), float(y)) * 0.35 + 0.5, 0.0, 1.0)
				var c := base_col.lerp(alt_col, cell_hash * 0.65 + noise_t * 0.35)
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _make_wood_texture() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = 41
	n.frequency = 0.06
	var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	var c0 := Color(0.35, 0.22, 0.13)
	var c1 := Color(0.46, 0.30, 0.18)
	for y in range(64):
		for x in range(128):
			var streak := sin(float(y) * 0.55 + n.get_noise_2d(float(x), float(y)) * 3.0) * 0.5 + 0.5
			img.set_pixel(x, y, c0.lerp(c1, streak))
	return ImageTexture.create_from_image(img)


func _make_speed_limit_texture() -> ImageTexture:
	var img := Image.create(64, 80, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.92, 0.92, 0.90))
	for i in range(64):
		for b in range(3):
			img.set_pixel(i, b, Color(0.10, 0.10, 0.11))
			img.set_pixel(i, 79 - b, Color(0.10, 0.10, 0.11))
	for j in range(80):
		for b in range(3):
			img.set_pixel(b, j, Color(0.10, 0.10, 0.11))
			img.set_pixel(63 - b, j, Color(0.10, 0.10, 0.11))
	# Simple dark header/numeral bars so the 408 Cedar St sign reads cleanly at distance
	for y in range(14, 24):
		for x in range(14, 50):
			if (x / 4) % 2 == 0 or y < 17:
				img.set_pixel(x, y, Color(0.12, 0.12, 0.13))
	for y in range(36, 66):
		for x in range(15, 29):
			if y < 41 or (y > 49 and y < 54) or y > 61 or (y <= 51 and x > 24) or (y >= 51 and x < 19):
				img.set_pixel(x, y, Color(0.10, 0.10, 0.11))
		for x in range(35, 49):
			if y < 41 or (y > 49 and y < 54) or y > 61 or (y <= 51 and x < 39) or (y >= 51 and x > 44):
				img.set_pixel(x, y, Color(0.10, 0.10, 0.11))
	return ImageTexture.create_from_image(img)


func _make_no_parking_texture() -> ImageTexture:
	var img := Image.create(48, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.93, 0.93, 0.91))
	var border := Color(0.72, 0.12, 0.12)
	for x in range(48):
		for b in range(2):
			img.set_pixel(x, b, border)
			img.set_pixel(x, 63 - b, border)
	for y in range(64):
		for b in range(2):
			img.set_pixel(b, y, border)
			img.set_pixel(47 - b, y, border)
	var cx := 24.0
	var cy := 22.0
	for y in range(6, 38):
		for x in range(8, 40):
			var dx := float(x) - cx
			var dy := float(y) - cy
			var d := sqrt(dx * dx + dy * dy)
			if (d >= 10.5 and d <= 13.5) or (d < 12.0 and absf(dx - dy) < 2.1):
				img.set_pixel(x, y, border)
	for y in range(46, 51):
		for x in range(12, 36):
			img.set_pixel(x, y, border)
	return ImageTexture.create_from_image(img)


func _init_materials() -> void:
	var conc_tex := _make_noise_texture(11, 0.14, Color(0.60, 0.58, 0.53), Color(0.73, 0.70, 0.65))
	var conc_dark_tex := _make_noise_texture(17, 0.16, Color(0.54, 0.52, 0.48), Color(0.66, 0.63, 0.58))
	var block_tex := _make_course_texture(23, Color(0.63, 0.56, 0.45), Color(0.71, 0.64, 0.53), Color(0.36, 0.32, 0.27), 8, 4, true)
	var brick_tex := _make_course_texture(31, Color(0.52, 0.26, 0.20), Color(0.62, 0.33, 0.25), Color(0.74, 0.70, 0.63), 10, 4, true)
	var wood_tex := _make_wood_texture()
	var sign_tex := _make_speed_limit_texture()
	var no_park_tex := _make_no_parking_texture()

	_mat_concrete_a = StandardMaterial3D.new()
	_mat_concrete_a.albedo_texture = conc_tex
	_mat_concrete_a.uv1_scale = Vector3(1.4, 0.6, 1.0)
	_mat_concrete_a.roughness = 0.92

	_mat_concrete_b = StandardMaterial3D.new()
	_mat_concrete_b.albedo_texture = conc_dark_tex
	_mat_concrete_b.uv1_scale = Vector3(1.4, 0.6, 1.0)
	_mat_concrete_b.roughness = 0.94

	_mat_nosing = StandardMaterial3D.new()
	_mat_nosing.albedo_color = Color(0.76, 0.73, 0.67)
	_mat_nosing.roughness = 0.86

	_mat_sidewalk = StandardMaterial3D.new()
	_mat_sidewalk.albedo_texture = conc_tex
	_mat_sidewalk.uv1_scale = Vector3(2.0, 2.0, 2.0)
	_mat_sidewalk.roughness = 0.90

	_mat_block_wall = StandardMaterial3D.new()
	_mat_block_wall.albedo_texture = block_tex
	_mat_block_wall.uv1_scale = Vector3(1.2, 1.0, 1.0)
	_mat_block_wall.roughness = 0.93

	_mat_block_cap = StandardMaterial3D.new()
	_mat_block_cap.albedo_color = Color(0.73, 0.67, 0.56)
	_mat_block_cap.roughness = 0.88

	_mat_iron_black = StandardMaterial3D.new()
	_mat_iron_black.albedo_color = Color(0.08, 0.09, 0.10)
	_mat_iron_black.metallic = 0.74
	_mat_iron_black.roughness = 0.36

	_mat_brick_wall = StandardMaterial3D.new()
	_mat_brick_wall.albedo_texture = brick_tex
	_mat_brick_wall.uv1_scale = Vector3(1.2, 0.9, 1.0)
	_mat_brick_wall.roughness = 0.90

	_mat_coping = StandardMaterial3D.new()
	_mat_coping.albedo_color = Color(0.80, 0.77, 0.71)
	_mat_coping.roughness = 0.84

	_mat_lamp_post = StandardMaterial3D.new()
	_mat_lamp_post.albedo_color = Color(0.07, 0.24, 0.16)
	_mat_lamp_post.metallic = 0.60
	_mat_lamp_post.roughness = 0.34

	_mat_globe_warm = StandardMaterial3D.new()
	_mat_globe_warm.albedo_color = Color(1.0, 0.94, 0.76)
	_mat_globe_warm.emission_enabled = true
	_mat_globe_warm.emission = Color(1.0, 0.84, 0.50)
	_mat_globe_warm.emission_energy_multiplier = 2.4
	_mat_globe_warm.roughness = 0.15

	_mat_wood_slat = StandardMaterial3D.new()
	_mat_wood_slat.albedo_texture = wood_tex
	_mat_wood_slat.roughness = 0.80

	_mat_trunk = StandardMaterial3D.new()
	_mat_trunk.albedo_color = Color(0.29, 0.21, 0.15)
	_mat_trunk.roughness = 0.95

	_mat_foliage_dark = StandardMaterial3D.new()
	_mat_foliage_dark.albedo_color = Color(0.14, 0.29, 0.12)
	_mat_foliage_dark.roughness = 0.90

	_mat_foliage_mid = StandardMaterial3D.new()
	_mat_foliage_mid.albedo_color = Color(0.20, 0.38, 0.16)
	_mat_foliage_mid.roughness = 0.88

	_mat_foliage_bright = StandardMaterial3D.new()
	_mat_foliage_bright.albedo_color = Color(0.27, 0.46, 0.19)
	_mat_foliage_bright.roughness = 0.86

	_mat_mulch = StandardMaterial3D.new()
	_mat_mulch.albedo_color = Color(0.24, 0.18, 0.13)
	_mat_mulch.roughness = 0.97

	_mat_sign_face = StandardMaterial3D.new()
	_mat_sign_face.albedo_texture = sign_tex
	_mat_sign_face.roughness = 0.45

	_mat_no_parking_face = StandardMaterial3D.new()
	_mat_no_parking_face.albedo_texture = no_park_tex
	_mat_no_parking_face.roughness = 0.45

	_mat_plaque = StandardMaterial3D.new()
	_mat_plaque.albedo_color = Color(0.32, 0.25, 0.15)
	_mat_plaque.metallic = 0.62
	_mat_plaque.roughness = 0.40


func _load_route_data() -> Dictionary:
	var candidates := [
		ProjectSettings.globalize_path(ROUTE_JSON_PATH),
		"C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/data/jefferson_park_stairs_route.json",
	]
	for p in candidates:
		if FileAccess.file_exists(p):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
			if typeof(parsed) == TYPE_DICTIONARY:
				return parsed
	return {}


func _vec3(arr: Array) -> Vector3:
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


func _slice_north_branch(pts: Array) -> Array:
	var out: Array = []
	var junc := Vector2(-82.71, -471.764)
	for p_var in pts:
		var p := _vec3(p_var)
		out.append(p)
		if Vector2(p.x, p.z).distance_to(junc) < 0.75:
			break
	if out.size() < 2:
		return [_vec3(pts[0]), Vector3(-82.71, 40.209, -471.764)]
	return out


func _build_slice(data: Dictionary) -> void:
	var ways: Array = data.get("ways", [])
	for w_var in ways:
		var w: Dictionary = w_var
		var wid := int(w.get("osm_id", 0))
		var hw := str(w.get("highway", "footway"))
		var raw_pts: Array = w.get("points_xyz", [])
		if raw_pts.size() < 2:
			continue
		var pts: Array = []
		if wid == 365615594:
			pts = _slice_north_branch(raw_pts)
		else:
			for p_var in raw_pts:
				pts.append(_vec3(p_var))

		if hw == "steps":
			_build_stair_flight(wid, pts, STAIR_LIFT_M)
		else:
			_build_footway(wid, pts)

	var mid_pos := _vec3(data.get("middle_landing_xyz", [-110.043, 31.091, -466.628]))
	var bot_sw := _vec3(data.get("bottom_sidewalk_xyz", [-149.40, 20.94, -484.20]))
	var upper_pos := _vec3(data.get("upper_overlook_xyz", [-66.986, 44.644, -524.004]))

	_build_sidewalk_apron(bot_sw, Vector3(-155.001, 20.536 + SURFACE_OFFSET_M, -483.367))
	# Smooth connector ramps bridging footways seamlessly to stair flights and landing pads
	_build_connector_ramp(Vector3(-139.20, 21.57 + SURFACE_OFFSET_M, -484.18), Vector3(-137.133, 21.701 + STAIR_LIFT_M, -484.283), STAIR_WIDTH)
	_build_connector_ramp(Vector3(-128.583, 25.048 + STAIR_LIFT_M, -483.218), Vector3(-126.90, 25.49 + SURFACE_OFFSET_M, -481.45), STAIR_WIDTH)
	_build_connector_ramp(Vector3(-117.90, 27.95 + SURFACE_OFFSET_M, -471.90), Vector3(-116.239, 28.394 + STAIR_LIFT_M, -470.152), STAIR_WIDTH)
	_build_connector_ramp(Vector3(-116.239, 28.394 + STAIR_LIFT_M, -470.152), Vector3(-112.30, 31.091 + STAIR_LIFT_M, -467.91), STAIR_WIDTH)
	_build_connector_ramp(Vector3(-88.301, 40.131 + STAIR_LIFT_M, -471.353), Vector3(-84.50, 40.19 + SURFACE_OFFSET_M, -471.63), STAIR_WIDTH)
	_build_connector_ramp(Vector3(-71.648, 43.979 + SURFACE_OFFSET_M, -520.138), Vector3(-69.30, 44.644 + SURFACE_OFFSET_M, -522.58), PATH_WIDTH)

	_build_middle_landing_wall_and_lamp(mid_pos)
	_build_overlook_pad(Vector3(-82.71, 40.209, -471.764), 2.3, SURFACE_OFFSET_M)
	_build_upper_overlook(upper_pos)

	var bluff_grp := Node3D.new()
	bluff_grp.name = "BluffCanopy"
	add_child(bluff_grp)
	_add_hillside_tree(bluff_grp, Vector3(-74.5, 42.8, -514.0), 6.2, 0)
	_add_hillside_tree(bluff_grp, Vector3(-62.0, 45.1, -518.5), 6.8, 1)
	_add_hillside_tree(bluff_grp, Vector3(-78.0, 41.2, -486.0), 6.5, 0)
	_add_hillside_tree(bluff_grp, Vector3(-89.5, 39.2, -478.0), 6.0, 1)
	_add_hillside_tree(bluff_grp, Vector3(-96.0, 35.4, -464.5), 5.6, 0)
	_add_hillside_tree(bluff_grp, Vector3(-104.5, 33.1, -460.0), 6.0, 1)
	_add_hillside_tree(bluff_grp, Vector3(-121.0, 27.6, -462.5), 5.5, 0)
	_add_hillside_tree(bluff_grp, Vector3(-131.5, 24.4, -474.0), 5.8, 1)


func _add_box_with_collision(parent: Node3D, node_name: String, size: Vector3, xform: Transform3D, mat: Material, layer: int) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = xform
	parent.add_child(mi)

	var sb := StaticBody3D.new()
	sb.name = node_name + "_Col"
	sb.collision_layer = layer
	sb.collision_mask = 0
	sb.transform = xform
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	parent.add_child(sb)


func _basis_along(a: Vector3, b: Vector3) -> Basis:
	var fwd := (b - a).normalized()
	if absf(fwd.dot(Vector3.UP)) > 0.99:
		return Basis.IDENTITY
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	return Basis(right, up, -fwd)


func _build_connector_ramp(a: Vector3, b: Vector3, width: float) -> void:
	var seg_len := (b - a).length()
	if seg_len < 0.1:
		return
	var basis := _basis_along(a, b)
	var thick := 0.48
	var mid := (a + b) * 0.5 - basis.y * (thick * 0.5)
	_add_box_with_collision(
		self,
		"ConnectorRamp",
		Vector3(width + 0.10, thick, seg_len + 0.45),
		Transform3D(basis, mid),
		_mat_sidewalk,
		WALK_LAYER
	)


func _build_footway(wid: int, pts: Array) -> void:
	var grp := Node3D.new()
	grp.name = "Footway_" + str(wid)
	add_child(grp)
	var thickness := 0.64
	var width := 3.2 if wid == 365615587 else PATH_WIDTH
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i] + Vector3(0.0, SURFACE_OFFSET_M, 0.0)
		var b: Vector3 = pts[i + 1] + Vector3(0.0, SURFACE_OFFSET_M, 0.0)
		var seg := b - a
		var seg_len := seg.length()
		if seg_len < 0.05:
			continue
		var basis := _basis_along(a, b)
		var mid := (a + b) * 0.5 - basis.y * (thickness * 0.5)
		_add_box_with_collision(
			grp,
			"Slab_" + str(i),
			Vector3(width, thickness, seg_len + 0.34),
			Transform3D(basis, mid),
			_mat_sidewalk,
			WALK_LAYER
		)


func _build_sidewalk_apron(sw_pos: Vector3, path_start: Vector3) -> void:
	var grp := Node3D.new()
	grp.name = "SidewalkApron_EMarshallCedar"
	add_child(grp)
	var a := sw_pos
	var b := path_start
	var basis := _basis_along(a, b)
	var seg_len := (b - a).length()
	var mid := (a + b) * 0.5 - basis.y * 0.25
	_add_box_with_collision(
		grp,
		"Apron",
		Vector3(4.0, 0.50, seg_len + 1.8),
		Transform3D(basis, mid),
		_mat_sidewalk,
		SIDEWALK_LAYER | WALK_LAYER
	)
	# Subtle granite curb lip along the outer Cedar St edge (matches 3646.jpg)
	var curb := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.20, 0.16, seg_len + 1.8)
	curb.mesh = cbm
	curb.material_override = _mat_concrete_b
	curb.transform = Transform3D(basis, (a + b) * 0.5 - basis.x * 2.02 - basis.y * 0.06)
	grp.add_child(curb)


func _add_speed_limit_sign(parent: Node3D, base_pos: Vector3, basis: Basis) -> void:
	var sign_root := Node3D.new()
	sign_root.name = "SpeedLimit25Sign"
	sign_root.transform = Transform3D(basis, base_pos)
	parent.add_child(sign_root)

	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.024
	pm.bottom_radius = 0.026
	pm.height = 2.65
	post.mesh = pm
	post.material_override = _mat_iron_black
	post.position = Vector3(0.0, 1.325, 0.0)
	sign_root.add_child(post)

	var plate := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.56, 0.72, 0.025)
	plate.mesh = bm
	plate.material_override = _mat_sign_face
	plate.position = Vector3(0.0, 2.22, 0.02)
	sign_root.add_child(plate)

	var np_plate := MeshInstance3D.new()
	var nbm := BoxMesh.new()
	nbm.size = Vector3(0.36, 0.48, 0.024)
	np_plate.mesh = nbm
	np_plate.material_override = _mat_no_parking_face
	np_plate.position = Vector3(0.0, 1.56, 0.02)
	sign_root.add_child(np_plate)


func _add_fence_segment(parent: Node3D, base_pos: Vector3, basis: Basis, length_m: float, height_m: float) -> void:
	for ry in [0.10, height_m - 0.06]:
		var rail := MeshInstance3D.new()
		var rbm := BoxMesh.new()
		rbm.size = Vector3(length_m, 0.032, 0.032)
		rail.mesh = rbm
		rail.material_override = _mat_iron_black
		rail.transform = Transform3D(basis, base_pos + Vector3(0.0, ry, 0.0))
		parent.add_child(rail)

	var count := maxi(2, int(round(length_m / 0.18)))
	var total := count + 1
	var p_mesh := BoxMesh.new()
	p_mesh.size = Vector3(0.022, height_m, 0.022)
	var spear_mesh := CylinderMesh.new()
	spear_mesh.top_radius = 0.002
	spear_mesh.bottom_radius = 0.020
	spear_mesh.height = 0.075

	var p_mm := MultiMesh.new()
	p_mm.transform_format = MultiMesh.TRANSFORM_3D
	p_mm.mesh = p_mesh
	p_mm.instance_count = total

	var s_mm := MultiMesh.new()
	s_mm.transform_format = MultiMesh.TRANSFORM_3D
	s_mm.mesh = spear_mesh
	s_mm.instance_count = total

	for i in range(total):
		var u := (float(i) / float(count) - 0.5) * length_m
		p_mm.set_instance_transform(i, Transform3D(basis, base_pos + basis.x * u + Vector3(0.0, height_m * 0.5, 0.0)))
		s_mm.set_instance_transform(i, Transform3D(basis, base_pos + basis.x * u + Vector3(0.0, height_m + 0.035, 0.0)))

	var p_mmi := MultiMeshInstance3D.new()
	p_mmi.multimesh = p_mm
	p_mmi.material_override = _mat_iron_black
	parent.add_child(p_mmi)

	var s_mmi := MultiMeshInstance3D.new()
	s_mmi.multimesh = s_mm
	s_mmi.material_override = _mat_iron_black
	parent.add_child(s_mmi)


func _add_park_bench(parent: Node3D, node_name: String, pos: Vector3, yaw_rad: float) -> void:
	var bench := Node3D.new()
	bench.name = node_name
	bench.position = pos
	bench.rotation.y = yaw_rad
	parent.add_child(bench)

	var seat := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(1.68, 0.06, 0.48)
	seat.mesh = sbm
	seat.material_override = _mat_wood_slat
	seat.position = Vector3(0.0, 0.45, 0.0)
	bench.add_child(seat)

	var back := MeshInstance3D.new()
	var bbm := BoxMesh.new()
	bbm.size = Vector3(1.68, 0.44, 0.06)
	back.mesh = bbm
	back.material_override = _mat_wood_slat
	back.position = Vector3(0.0, 0.72, -0.22)
	back.rotation.x = -0.18
	bench.add_child(back)

	for sx in [-0.70, 0.70]:
		var leg := MeshInstance3D.new()
		var lbm := BoxMesh.new()
		lbm.size = Vector3(0.06, 0.45, 0.44)
		leg.mesh = lbm
		leg.material_override = _mat_iron_black
		leg.position = Vector3(sx, 0.225, 0.0)
		bench.add_child(leg)

		var arm := MeshInstance3D.new()
		var abm := BoxMesh.new()
		abm.size = Vector3(0.055, 0.045, 0.42)
		arm.mesh = abm
		arm.material_override = _mat_iron_black
		arm.position = Vector3(sx, 0.64, -0.02)
		bench.add_child(arm)


func _add_park_bin(parent: Node3D, pos: Vector3) -> void:
	var bin := Node3D.new()
	bin.name = "ParkBin"
	bin.position = pos
	parent.add_child(bin)

	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.22
	cm.bottom_radius = 0.20
	cm.height = 0.76
	body.mesh = cm
	body.material_override = _mat_lamp_post
	body.position = Vector3(0.0, 0.38, 0.0)
	bin.add_child(body)

	var rim := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.24
	rm.bottom_radius = 0.24
	rm.height = 0.05
	rim.mesh = rm
	rim.material_override = _mat_iron_black
	rim.position = Vector3(0.0, 0.77, 0.0)
	bin.add_child(rim)


func _add_marker_plaque(parent: Node3D, pos: Vector3, yaw_rad: float) -> void:
	var mk := Node3D.new()
	mk.name = "ParkMarkerPlaque"
	mk.position = pos
	mk.rotation.y = yaw_rad
	parent.add_child(mk)

	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.032
	pm.bottom_radius = 0.038
	pm.height = 1.15
	post.mesh = pm
	post.material_override = _mat_lamp_post
	post.position = Vector3(0.0, 0.575, 0.0)
	mk.add_child(post)

	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.66, 0.42, 0.04)
	board.mesh = bm
	board.material_override = _mat_plaque
	board.position = Vector3(0.0, 1.18, 0.0)
	board.rotation.x = -0.62
	mk.add_child(board)


func _add_shrub_cluster(parent: Node3D, pos: Vector3, scale_f: float, variant: int) -> void:
	var mat := _mat_foliage_mid if (variant % 3 == 0) else (_mat_foliage_dark if (variant % 3 == 1) else _mat_foliage_bright)
	for lobe in range(2):
		var shrub := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = (0.78 if lobe == 0 else 0.56) * scale_f
		sm.height = (1.22 if lobe == 0 else 0.92) * scale_f
		sm.radial_segments = 10
		sm.rings = 6
		shrub.mesh = sm
		shrub.material_override = mat if lobe == 0 else _mat_foliage_bright
		var off := Vector3(0.0, 0.40 * scale_f, 0.0) if lobe == 0 else Vector3(0.45 * scale_f, 0.30 * scale_f, 0.25 * scale_f)
		shrub.position = pos + off
		parent.add_child(shrub)


func _add_hillside_tree(parent: Node3D, pos: Vector3, height_f: float, variant: int) -> void:
	var tree := Node3D.new()
	tree.position = pos
	parent.add_child(tree)

	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.13
	tm.bottom_radius = 0.22
	tm.height = height_f * 0.50
	trunk.mesh = tm
	trunk.material_override = _mat_trunk
	trunk.position = Vector3(0.0, height_f * 0.25, 0.0)
	tree.add_child(trunk)

	var mats := [_mat_foliage_dark, _mat_foliage_mid, _mat_foliage_bright]
	var offsets := [
		Vector3(0.0, height_f * 0.64, 0.0),
		Vector3(height_f * 0.16, height_f * 0.58, height_f * 0.10),
		Vector3(-height_f * 0.14, height_f * 0.60, -height_f * 0.12),
	]
	var radii := [0.30, 0.22, 0.24]
	for i in range(3):
		var crown := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = height_f * radii[i]
		cm.height = height_f * radii[i] * 1.65
		cm.radial_segments = 11
		cm.rings = 6
		crown.mesh = cm
		crown.material_override = mats[(i + variant) % 3]
		crown.position = offsets[i]
		tree.add_child(crown)


func _build_stepped_block_retaining_walls(parent: Node3D, base_center: Vector3, fwd_h: Vector3, right: Vector3, h_basis: Basis) -> void:
	var tier_heights := [1.65, 1.38, 1.12, 0.85, 0.58]
	var seg_w := 1.15
	var wall_t := 0.44
	for side in [-1.0, 1.0]:
		var sx := float(side)
		for t_idx in range(tier_heights.size()):
			var wh: float = tier_heights[t_idx]
			var out_dist := STAIR_WIDTH * 0.5 + 0.18 + seg_w * (float(t_idx) + 0.5)
			var back_shift := -0.05 + 0.04 * float(t_idx)
			var center_p: Vector3 = base_center + fwd_h * back_shift + right * (sx * out_dist) + Vector3(0.0, wh * 0.5 - 0.25, 0.0)
			_add_box_with_collision(
				parent,
				"BlockWall_" + str(int(sx)) + "_" + str(t_idx),
				Vector3(seg_w + 0.04, wh + 0.50, wall_t),
				Transform3D(h_basis, center_p),
				_mat_block_wall,
				WALK_LAYER
			)
			var cap := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(seg_w + 0.06, 0.08, wall_t + 0.05)
			cap.mesh = cbm
			cap.material_override = _mat_block_cap
			cap.transform = Transform3D(h_basis, center_p + Vector3(0.0, wh * 0.5 + 0.21, 0.0))
			parent.add_child(cap)
			if t_idx >= 1:
				var f_base := center_p + Vector3(0.0, wh * 0.5 + 0.25, 0.0)
				_add_fence_segment(parent, f_base, h_basis, seg_w, 0.88)
			# Small greenery tufts along the base of the retaining wall (matches 3646.jpg)
			if t_idx % 2 == 0:
				_add_shrub_cluster(parent, center_p - fwd_h * 0.34 - Vector3(0.0, wh * 0.5, 0.0), 0.28, t_idx + int(sx > 0))


func _build_stair_flight(wid: int, pts: Array, lift_m: float) -> void:
	var grp := Node3D.new()
	grp.name = "Stairs_" + str(wid)
	add_child(grp)
	var a: Vector3 = pts[0] + Vector3(0.0, lift_m, 0.0)
	var b: Vector3 = pts[pts.size() - 1] + Vector3(0.0, lift_m, 0.0)
	if a.y > b.y:
		var tmp := a
		a = b
		b = tmp

	var horiz := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var run_len := horiz.length()
	var rise := b.y - a.y
	if run_len < 0.2 or rise < 0.1:
		_build_footway(wid, pts)
		return

	var fwd_h := horiz.normalized()
	var right := fwd_h.cross(Vector3.UP).normalized()
	var h_basis := Basis(right, Vector3.UP, -fwd_h)

	var step_count := maxi(2, int(ceil(rise / MAX_RISER_M)))
	var riser := rise / float(step_count)
	var tread := run_len / float(step_count)

	var tread_mm := BoxMesh.new()
	tread_mm.size = Vector3(STAIR_WIDTH, riser + 0.52, tread + 0.06)
	var nose_mm := BoxMesh.new()
	nose_mm.size = Vector3(STAIR_WIDTH + 0.02, 0.032, 0.055)
	var even_count := (step_count + 1) / 2
	var odd_count := step_count / 2
	var even_mm := MultiMesh.new()
	even_mm.transform_format = MultiMesh.TRANSFORM_3D
	even_mm.mesh = tread_mm
	even_mm.instance_count = even_count
	var odd_mm := MultiMesh.new()
	odd_mm.transform_format = MultiMesh.TRANSFORM_3D
	odd_mm.mesh = tread_mm
	odd_mm.instance_count = odd_count
	var nose_mm_inst := MultiMesh.new()
	nose_mm_inst.transform_format = MultiMesh.TRANSFORM_3D
	nose_mm_inst.mesh = nose_mm
	nose_mm_inst.instance_count = step_count

	var e_idx := 0
	var o_idx := 0
	for i in range(step_count):
		var top_y := a.y + riser * float(i + 1)
		var center_xz := Vector3(a.x, 0.0, a.z) + fwd_h * (tread * (float(i) + 0.5))
		var pos := Vector3(center_xz.x, top_y - tread_mm.size.y * 0.5, center_xz.z)
		if i % 2 == 0:
			even_mm.set_instance_transform(e_idx, Transform3D(h_basis, pos))
			e_idx += 1
		else:
			odd_mm.set_instance_transform(o_idx, Transform3D(h_basis, pos))
			o_idx += 1
		nose_mm_inst.set_instance_transform(i, Transform3D(h_basis, Vector3(center_xz.x, top_y - 0.016, center_xz.z) - fwd_h * (tread * 0.5 - 0.01)))

	var even_mmi := MultiMeshInstance3D.new()
	even_mmi.name = "StepsEven"
	even_mmi.multimesh = even_mm
	even_mmi.material_override = _mat_concrete_a
	grp.add_child(even_mmi)

	if odd_count > 0:
		var odd_mmi := MultiMeshInstance3D.new()
		odd_mmi.name = "StepsOdd"
		odd_mmi.multimesh = odd_mm
		odd_mmi.material_override = _mat_concrete_b
		grp.add_child(odd_mmi)

	var nose_mmi := MultiMeshInstance3D.new()
	nose_mmi.name = "StepNosings"
	nose_mmi.multimesh = nose_mm_inst
	nose_mmi.material_override = _mat_nosing
	grp.add_child(nose_mmi)

	var slope_len := (b - a).length()
	var s_basis := _basis_along(a, b)
	for side in [-1.0, 1.0]:
		var curb := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(0.16, 0.62, slope_len + 0.34)
		curb.mesh = cbm
		curb.material_override = _mat_concrete_b
		var c_mid: Vector3 = (a + b) * 0.5 + right * (float(side) * (STAIR_WIDTH * 0.5 + 0.08)) - Vector3(0.0, 0.20, 0.0)
		curb.transform = Transform3D(s_basis, c_mid)
		grp.add_child(curb)

	var ramp_thick := 0.64
	var ramp_mid := (a + b) * 0.5 - s_basis.y * (ramp_thick * 0.5)
	var sb := StaticBody3D.new()
	sb.name = "Ramp_Col"
	sb.collision_layer = WALK_LAYER
	sb.collision_mask = 0
	sb.transform = Transform3D(s_basis, ramp_mid)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(STAIR_WIDTH + 0.16, ramp_thick, slope_len + 0.95)
	cs.shape = sh
	sb.add_child(cs)
	grp.add_child(sb)

	var post_count := maxi(2, int(ceil(run_len / 2.2)) + 1)
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.025
	post_mesh.bottom_radius = 0.028
	post_mesh.height = HANDRAIL_HEIGHT_M + 0.12
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.046, 0.046, slope_len + 0.24)

	var total_posts := post_count * 2
	var post_mm := MultiMesh.new()
	post_mm.transform_format = MultiMesh.TRANSFORM_3D
	post_mm.mesh = post_mesh
	post_mm.instance_count = total_posts

	var collar_mesh := CylinderMesh.new()
	collar_mesh.top_radius = 0.052
	collar_mesh.bottom_radius = 0.062
	collar_mesh.height = 0.045
	var collar_mm := MultiMesh.new()
	collar_mm.transform_format = MultiMesh.TRANSFORM_3D
	collar_mm.mesh = collar_mesh
	collar_mm.instance_count = total_posts

	var p_cursor := 0
	for side in [-1.0, 1.0]:
		var rail_offset: Vector3 = right * (float(side) * (STAIR_WIDTH * 0.5 + 0.04))
		for p_idx in range(post_count):
			var t := float(p_idx) / float(post_count - 1)
			var base: Vector3 = a.lerp(b, t) + rail_offset
			post_mm.set_instance_transform(p_cursor, Transform3D(Basis.IDENTITY, base + Vector3(0.0, (HANDRAIL_HEIGHT_M - 0.12) * 0.5, 0.0)))
			collar_mm.set_instance_transform(p_cursor, Transform3D(Basis.IDENTITY, base + Vector3(0.0, 0.022, 0.0)))
			p_cursor += 1

		var top_rail := MeshInstance3D.new()
		top_rail.mesh = rail_mesh
		top_rail.material_override = _mat_iron_black
		top_rail.transform = Transform3D(s_basis, (a + b) * 0.5 + rail_offset + Vector3(0.0, HANDRAIL_HEIGHT_M, 0.0))
		grp.add_child(top_rail)

	var post_mmi := MultiMeshInstance3D.new()
	post_mmi.multimesh = post_mm
	post_mmi.material_override = _mat_iron_black
	grp.add_child(post_mmi)

	var collar_mmi := MultiMeshInstance3D.new()
	collar_mmi.multimesh = collar_mm
	collar_mmi.material_override = _mat_iron_black
	grp.add_child(collar_mmi)

	if wid == 365615588:
		_build_stepped_block_retaining_walls(grp, a, fwd_h, right, h_basis)
		_add_speed_limit_sign(grp, a - fwd_h * 2.1 - right * 2.6, h_basis)
		var low_a := a - right * 0.48
		var low_b := a.lerp(b, 0.45) - right * 0.48
		var low_basis := _basis_along(low_a, low_b)
		var low_len := (low_b - low_a).length()
		for t in [0.0, 0.5, 1.0]:
			var lp := MeshInstance3D.new()
			lp.mesh = post_mesh
			lp.material_override = _mat_iron_black
			lp.position = low_a.lerp(low_b, t) + Vector3(0.0, (HANDRAIL_HEIGHT_M - 0.12) * 0.5, 0.0)
			grp.add_child(lp)
		var lr := MeshInstance3D.new()
		var lrm := BoxMesh.new()
		lrm.size = Vector3(0.042, 0.042, low_len + 0.14)
		lr.mesh = lrm
		lr.material_override = _mat_iron_black
		lr.transform = Transform3D(low_basis, (low_a + low_b) * 0.5 + Vector3(0.0, HANDRAIL_HEIGHT_M, 0.0))
		grp.add_child(lr)

		for s_idx in range(4):
			var st := 0.18 + float(s_idx) * 0.24
			var p_mid := a.lerp(b, st)
			_add_shrub_cluster(grp, p_mid - right * (STAIR_WIDTH * 0.5 + 1.8 + float(s_idx % 2) * 0.6), 1.15 + float(s_idx % 2) * 0.35, s_idx)
			_add_shrub_cluster(grp, p_mid + right * (STAIR_WIDTH * 0.5 + 1.9 + float((s_idx + 1) % 2) * 0.7), 1.20 + float((s_idx + 1) % 2) * 0.30, s_idx + 1)
		_add_hillside_tree(grp, a.lerp(b, 0.45) - right * 4.8, 6.4, 0)
		_add_hillside_tree(grp, a.lerp(b, 0.75) + right * 4.5, 5.8, 1)
		_add_hillside_tree(grp, a.lerp(b, 0.90) - right * 5.2, 7.0, 1)
	elif wid == 365615590 or wid == 365615591:
		for s_idx in range(3):
			var p_mid := a.lerp(b, 0.25 + float(s_idx) * 0.30)
			_add_shrub_cluster(grp, p_mid - right * 3.1, 1.10, s_idx + wid)
			_add_shrub_cluster(grp, p_mid + right * 3.2, 1.15, s_idx + wid + 1)


func _build_overlook_pad(pos: Vector3, radius: float, y_offset: float) -> void:
	var pad := MeshInstance3D.new()
	pad.name = "LandingPad_" + str(int(round(pos.x))) + "_" + str(int(round(pos.z)))
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius + 0.14
	cyl.height = 0.52
	cyl.radial_segments = 24
	pad.mesh = cyl
	pad.material_override = _mat_sidewalk
	pad.position = Vector3(pos.x, pos.y + y_offset - 0.26, pos.z)
	add_child(pad)

	var sb := StaticBody3D.new()
	sb.collision_layer = WALK_LAYER
	sb.collision_mask = 0
	sb.position = pad.position
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = 0.52
	cs.shape = sh
	sb.add_child(cs)
	add_child(sb)


func _build_upper_overlook(pos: Vector3) -> void:
	var grp := Node3D.new()
	grp.name = "UpperOverlook_Details"
	add_child(grp)
	_build_overlook_pad(pos, 3.8, SURFACE_OFFSET_M)
	_add_park_bench(grp, "OverlookBench_W", pos + Vector3(-1.75, SURFACE_OFFSET_M, -1.05), deg_to_rad(32.0))
	_add_park_bench(grp, "OverlookBench_E", pos + Vector3(1.55, SURFACE_OFFSET_M, -1.25), deg_to_rad(-28.0))
	_add_park_bin(grp, pos + Vector3(2.65, SURFACE_OFFSET_M, -0.55))
	_add_marker_plaque(grp, pos + Vector3(-2.55, SURFACE_OFFSET_M, -0.35), deg_to_rad(45.0))
	_add_park_lamp(grp, "OverlookLamp_W", pos + Vector3(-2.85, SURFACE_OFFSET_M, -1.85))
	_add_park_lamp(grp, "OverlookLamp_E", pos + Vector3(2.65, SURFACE_OFFSET_M, -2.05))
	# Low mulch planting bed behind benches
	var bed := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(4.2, 0.14, 1.1)
	bed.mesh = bm
	bed.material_override = _mat_mulch
	bed.position = pos + Vector3(0.0, SURFACE_OFFSET_M + 0.02, -2.55)
	grp.add_child(bed)
	_add_shrub_cluster(grp, pos + Vector3(-1.2, SURFACE_OFFSET_M, -2.55), 0.58, 0)
	_add_shrub_cluster(grp, pos + Vector3(1.1, SURFACE_OFFSET_M, -2.55), 0.54, 2)

	var rim_r := 3.65
	for i in range(5):
		var a0 := deg_to_rad(200.0 + float(i) * 28.0)
		var a1 := deg_to_rad(200.0 + float(i + 1) * 28.0)
		var p0 := Vector3(pos.x + cos(a0) * rim_r, pos.y + SURFACE_OFFSET_M, pos.z + sin(a0) * rim_r)
		var p1 := Vector3(pos.x + cos(a1) * rim_r, pos.y + SURFACE_OFFSET_M, pos.z + sin(a1) * rim_r)
		_add_fence_segment(grp, (p0 + p1) * 0.5, _basis_along(p0, p1).rotated(Vector3.UP, PI * 0.5), p0.distance_to(p1), 0.96)


func _add_park_lamp(parent: Node3D, node_name: String, base_pos: Vector3) -> void:
	var lamp := Node3D.new()
	lamp.name = node_name
	lamp.position = base_pos
	parent.add_child(lamp)

	var plinth := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.13
	pm.bottom_radius = 0.23
	pm.height = 0.70
	plinth.mesh = pm
	plinth.material_override = _mat_lamp_post
	plinth.position = Vector3(0.0, 0.35, 0.0)
	lamp.add_child(plinth)

	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.16
	rm.bottom_radius = 0.14
	rm.height = 0.08
	ring.mesh = rm
	ring.material_override = _mat_lamp_post
	ring.position = Vector3(0.0, 0.72, 0.0)
	lamp.add_child(ring)

	var pole := MeshInstance3D.new()
	var pbm := CylinderMesh.new()
	pbm.top_radius = 0.055
	pbm.bottom_radius = 0.095
	pbm.height = 3.05
	pole.mesh = pbm
	pole.material_override = _mat_lamp_post
	pole.position = Vector3(0.0, 0.70 + 1.525, 0.0)
	lamp.add_child(pole)

	var globe := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.24
	gm.height = 0.60
	globe.mesh = gm
	globe.material_override = _mat_globe_warm
	globe.position = Vector3(0.0, 4.08, 0.0)
	lamp.add_child(globe)

	var finial := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.015
	fm.bottom_radius = 0.075
	fm.height = 0.12
	finial.mesh = fm
	finial.material_override = _mat_lamp_post
	finial.position = Vector3(0.0, 4.42, 0.0)
	lamp.add_child(finial)

	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.85, 0.55)
	glow.light_energy = 1.5
	glow.omni_range = 10.0
	glow.position = Vector3(0.0, 4.08, 0.0)
	lamp.add_child(glow)


func _build_middle_landing_wall_and_lamp(center: Vector3) -> void:
	var grp := Node3D.new()
	grp.name = "MiddleLanding_WallAndLamp"
	add_child(grp)
	var base_y := center.y + STAIR_LIFT_M

	_build_overlook_pad(center, 2.45, STAIR_LIFT_M)

	var segs := 10
	var radius := 2.95
	var start_deg := 235.0
	var end_deg := 305.0
	var wall_h := 1.02
	var wall_t := 0.40
	for i in range(segs):
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var ang0 := deg_to_rad(lerpf(start_deg, end_deg, t0))
		var ang1 := deg_to_rad(lerpf(start_deg, end_deg, t1))
		var p0 := Vector3(center.x + cos(ang0) * radius, base_y, center.z + sin(ang0) * radius)
		var p1 := Vector3(center.x + cos(ang1) * radius, base_y, center.z + sin(ang1) * radius)
		var seg_len := p0.distance_to(p1)
		var basis := _basis_along(p0, p1)
		var mid := (p0 + p1) * 0.5 + Vector3(0.0, wall_h * 0.5 - 0.14, 0.0)
		_add_box_with_collision(
			grp,
			"CurvedWallSeg_" + str(i),
			Vector3(wall_t, wall_h + 0.28, seg_len + 0.08),
			Transform3D(basis, mid),
			_mat_brick_wall,
			WALK_LAYER
		)
		var cap := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(wall_t + 0.10, 0.10, seg_len + 0.10)
		cap.mesh = cbm
		cap.material_override = _mat_coping
		cap.transform = Transform3D(basis, (p0 + p1) * 0.5 + Vector3(0.0, wall_h - 0.07, 0.0))
		grp.add_child(cap)

	# Brick end piers with limestone caps finishing both ends of the curved wall arc
	for end_deg_v in [start_deg, end_deg]:
		var ea := deg_to_rad(end_deg_v)
		var pier_pos := Vector3(center.x + cos(ea) * radius, base_y + wall_h * 0.5 - 0.10, center.z + sin(ea) * radius)
		_add_box_with_collision(grp, "WallPier_" + str(int(end_deg_v)), Vector3(0.56, wall_h + 0.36, 0.56), Transform3D(Basis.IDENTITY, pier_pos), _mat_brick_wall, WALK_LAYER)
		var pcap := MeshInstance3D.new()
		var pbm := BoxMesh.new()
		pbm.size = Vector3(0.64, 0.11, 0.64)
		pcap.mesh = pbm
		pcap.material_override = _mat_coping
		pcap.position = Vector3(pier_pos.x, base_y + wall_h + 0.08, pier_pos.z)
		grp.add_child(pcap)

	_add_park_bench(grp, "LandingBench", Vector3(center.x, base_y, center.z - 2.05), 0.0)

	var lamp_ang := deg_to_rad(270.0)
	var lamp_base := Vector3(center.x + cos(lamp_ang) * (radius + 0.08), base_y, center.z + sin(lamp_ang) * (radius + 0.08))
	_add_park_lamp(grp, "LandingLamp_270", lamp_base)
