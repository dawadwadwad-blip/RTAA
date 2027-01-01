extends RefCounted

## Procedural builder for the reusable, temporary "First in Dright" launch
## publicity-event set for The Pilot.
##
## Style: screen-printed flat unshaded StandardMaterial3D palette matching the
## existing procedural art library and art/dright for the GL Compatibility
## renderer. No external textures, fonts, or scripts on the saved scenes.
##
## Branding status: OFFICIAL Earl's Mustard brand kit (art/earls-mustard-brand-kit
## commit 07b75be). Palette, copy, and SVG decals match the published artwork
## copied into brand/ (medieval royal Gothic identity).
##
## Coordinate convention:
##   units = metres, +Y up, +Z forward (toward spectators), +X right.
##   Every modular prop and the assembled set rest on y = 0.

const ASSET_ID := "dright_launch_event_set"
const BRANDING_STATUS := "official_earls_mustard_brand_kit"
const BRAND_KIT_COMMIT := "07b75be"
const BRAND_DIR := "res://art/dright_launch_event/brand/"
const MISSION_ID := "the_pilot_launch_event"
const LOD_SWITCH_DISTANCE := 40.0

## Shared flat-color palette aligned to official Earl's Mustard brand kit SVGs:
##   Mustard Gold #D4A017 | Seed Brown #8B6914 | Cream #F5F1E6 | Ink Black #1A1A1A | Burgundy #800020
const PALETTE := {
	"earl_mustard": Color(0.831, 0.627, 0.090),
	"mustard_bright": Color(0.902, 0.725, 0.220),
	"mustard_dark": Color(0.545, 0.412, 0.078),
	"chrome_white": Color(0.961, 0.945, 0.902),
	"chrome_silver": Color(0.76, 0.80, 0.85),
	"polish_gold": Color(0.94, 0.80, 0.34),
	"polish_highlight": Color(1.00, 0.99, 0.93),
	"civic_slate": Color(0.24, 0.29, 0.35),
	"civic_navy": Color(0.102, 0.102, 0.102),
	"burgundy": Color(0.502, 0.0, 0.125),
	"wood_walnut": Color(0.42, 0.28, 0.16),
	"wood_trim": Color(0.56, 0.39, 0.22),
	"ink": Color(0.102, 0.102, 0.102),
	"steel_mid": Color(0.48, 0.52, 0.56),
	"steel_dark": Color(0.26, 0.29, 0.33),
	"solar_blue": Color(0.10, 0.22, 0.46),
	"solar_grid": Color(0.42, 0.58, 0.82),
	"tally_red": Color(0.90, 0.16, 0.16),
	"status_green": Color(0.20, 0.78, 0.36),
	"ribbon_crimson": Color(0.78, 0.13, 0.18),
	"stage_cream": Color(0.88, 0.86, 0.81),
}

const PALETTE_ORDER := [
	"earl_mustard", "mustard_bright", "mustard_dark",
	"chrome_white", "chrome_silver", "polish_gold", "polish_highlight",
	"civic_slate", "civic_navy", "wood_walnut", "wood_trim",
	"ink", "steel_mid", "steel_dark", "solar_blue", "solar_grid",
	"tally_red", "status_green", "ribbon_crimson", "stage_cream",
]


class MeshKit:
	var surfaces: Dictionary = {}
	var materials: Dictionary = {}

	func _init(shared_materials: Dictionary) -> void:
		materials = shared_materials

	func _surface(mat_name: String) -> Dictionary:
		if not surfaces.has(mat_name):
			surfaces[mat_name] = {
				"verts": PackedVector3Array(),
				"normals": PackedVector3Array(),
				"indices": PackedInt32Array(),
			}
		return surfaces[mat_name]

	func tri(a: Vector3, b: Vector3, c: Vector3, mat_name: String) -> void:
		var s := _surface(mat_name)
		var v: PackedVector3Array = s["verts"]
		var n: PackedVector3Array = s["normals"]
		var idx: PackedInt32Array = s["indices"]
		var nrm := (c - a).cross(b - a)
		if nrm.length_squared() < 1e-12:
			return
		nrm = nrm.normalized()
		var base := v.size()
		v.append(a)
		v.append(b)
		v.append(c)
		n.append(nrm)
		n.append(nrm)
		n.append(nrm)
		idx.append(base)
		idx.append(base + 1)
		idx.append(base + 2)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, mat_name: String) -> void:
		tri(a, b, c, mat_name)
		tri(a, c, d, mat_name)

	func box(p0: Vector3, p1: Vector3, mat_name: String, top_mat: String = "", side_mat: String = "") -> void:
		var mn := Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z))
		var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
		var tm := mat_name if top_mat.is_empty() else top_mat
		var sm := mat_name if side_mat.is_empty() else side_mat
		var v000 := Vector3(mn.x, mn.y, mn.z)
		var v100 := Vector3(mx.x, mn.y, mn.z)
		var v110 := Vector3(mx.x, mx.y, mn.z)
		var v010 := Vector3(mn.x, mx.y, mn.z)
		var v001 := Vector3(mn.x, mn.y, mx.z)
		var v101 := Vector3(mx.x, mn.y, mx.z)
		var v111 := Vector3(mx.x, mx.y, mx.z)
		var v011 := Vector3(mn.x, mx.y, mx.z)
		# +Z front, -Z back
		quad(v001, v101, v111, v011, mat_name)
		quad(v100, v000, v010, v110, mat_name)
		# +X right, -X left
		quad(v101, v100, v110, v111, sm)
		quad(v000, v001, v011, v010, sm)
		# +Y top, -Y bottom
		quad(v011, v111, v110, v010, tm)
		quad(v000, v100, v101, v001, sm)

	func cylinder_y(center: Vector3, r_bot: float, r_top: float, height: float, segs: int, mat_name: String, cap_mat: String = "") -> void:
		var cm := mat_name if cap_mat.is_empty() else cap_mat
		var y0 := center.y
		var y1 := center.y + height
		var ring0: Array[Vector3] = []
		var ring1: Array[Vector3] = []
		for i in segs:
			var a := TAU * float(i) / float(segs)
			var ca := cos(a)
			var sa := sin(a)
			ring0.append(Vector3(center.x + ca * r_bot, y0, center.z + sa * r_bot))
			ring1.append(Vector3(center.x + ca * r_top, y1, center.z + sa * r_top))
		var c0 := Vector3(center.x, y0, center.z)
		var c1 := Vector3(center.x, y1, center.z)
		for i in segs:
			var j := (i + 1) % segs
			quad(ring0[j], ring0[i], ring1[i], ring1[j], mat_name)
			if r_top > 0.0005:
				tri(c1, ring1[j], ring1[i], cm)
			if r_bot > 0.0005:
				tri(c0, ring0[i], ring0[j], cm)

	func cylinder_z(center: Vector3, r_bot: float, r_top: float, length: float, segs: int, mat_name: String, cap_mat: String = "") -> void:
		var cm := mat_name if cap_mat.is_empty() else cap_mat
		var z0 := center.z - length * 0.5
		var z1 := center.z + length * 0.5
		var ring0: Array[Vector3] = []
		var ring1: Array[Vector3] = []
		for i in segs:
			var a := TAU * float(i) / float(segs)
			var ca := cos(a)
			var sa := sin(a)
			ring0.append(Vector3(center.x + ca * r_bot, center.y + sa * r_bot, z0))
			ring1.append(Vector3(center.x + ca * r_top, center.y + sa * r_top, z1))
		var c0 := Vector3(center.x, center.y, z0)
		var c1 := Vector3(center.x, center.y, z1)
		for i in segs:
			var j := (i + 1) % segs
			quad(ring0[i], ring0[j], ring1[j], ring1[i], mat_name)
			if r_top > 0.0005:
				tri(c1, ring1[i], ring1[j], cm)
			if r_bot > 0.0005:
				tri(c0, ring0[j], ring0[i], cm)

	func strut(a: Vector3, b: Vector3, half_w: float, mat_name: String) -> void:
		var dir := b - a
		if dir.length_squared() < 1e-8:
			return
		var up := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
		var u := dir.cross(up).normalized() * half_w
		var v := dir.normalized().cross(u).normalized() * half_w
		var a0 := a - u - v
		var a1 := a + u - v
		var a2 := a + u + v
		var a3 := a - u + v
		var b0 := b - u - v
		var b1 := b + u - v
		var b2 := b + u + v
		var b3 := b - u + v
		quad(a0, a1, b1, b0, mat_name)
		quad(a1, a2, b2, b1, mat_name)
		quad(a2, a3, b3, b2, mat_name)
		quad(a3, a0, b0, b3, mat_name)
		quad(b0, b1, b2, b3, mat_name)
		quad(a3, a2, a1, a0, mat_name)

	func lathe_y(profile: Array, segs: int, center: Vector3 = Vector3.ZERO) -> void:
		# profile items: [y, radius, mat_name]
		var rings: Array = []
		for p in profile:
			var y: float = float(p[0]) + center.y
			var r: float = float(p[1])
			var ring: Array[Vector3] = []
			for i in segs:
				var a := TAU * float(i) / float(segs)
				ring.append(Vector3(center.x + cos(a) * r, y, center.z + sin(a) * r))
			rings.append(ring)
		for k in profile.size() - 1:
			var mat_name: String = String(profile[k][2])
			var r0: Array[Vector3] = rings[k]
			var r1: Array[Vector3] = rings[k + 1]
			for i in segs:
				var j := (i + 1) % segs
				quad(r0[j], r0[i], r1[i], r1[j], mat_name)
		# Bottom & top caps
		var bot_r := float(profile[0][1])
		if bot_r > 0.001:
			var c_bot := Vector3(center.x, float(profile[0][0]) + center.y, center.z)
			var rb: Array[Vector3] = rings[0]
			var mb: String = String(profile[0][2])
			for i in segs:
				var j := (i + 1) % segs
				tri(c_bot, rb[i], rb[j], mb)
		var last := profile.size() - 1
		var top_r := float(profile[last][1])
		if top_r > 0.001:
			var c_top := Vector3(center.x, float(profile[last][0]) + center.y, center.z)
			var rt: Array[Vector3] = rings[last]
			var mt: String = String(profile[last][2])
			for i in segs:
				var j := (i + 1) % segs
				tri(c_top, rt[j], rt[i], mt)

	func build_array_mesh(mesh_name: String) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		mesh.resource_name = mesh_name
		var surface_idx := 0
		for mat_name in PALETTE_ORDER:
			if not surfaces.has(mat_name):
				continue
			var s: Dictionary = surfaces[mat_name]
			var verts: PackedVector3Array = s["verts"]
			if verts.is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = s["normals"]
			arrays[Mesh.ARRAY_INDEX] = s["indices"]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(surface_idx, materials[mat_name])
			mesh.surface_set_name(surface_idx, mat_name)
			surface_idx += 1
		return mesh


static func create_shared_materials() -> Dictionary:
	var mats: Dictionary = {}
	for mat_name in PALETTE_ORDER:
		var mat := StandardMaterial3D.new()
		mat.resource_name = mat_name
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = PALETTE[mat_name]
		mat.roughness = 1.0
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mats[mat_name] = mat
	return mats


static func _make_mesh_instance(node_name: String, mesh: ArrayMesh, is_lod1: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_lod1:
		mi.visibility_range_begin = LOD_SWITCH_DISTANCE
	else:
		mi.visibility_range_end = LOD_SWITCH_DISTANCE
	return mi


static func _add_label(parent: Node, node_name: String, text: String, pos: Vector3, rot_deg: Vector3, font_size: int, pixel_size: float, color: Color) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = node_name
	lbl.text = text
	lbl.position = pos
	lbl.rotation_degrees = rot_deg
	lbl.font_size = font_size
	lbl.pixel_size = pixel_size
	lbl.modulate = color
	lbl.shaded = false
	lbl.double_sided = false
	lbl.no_depth_test = false
	lbl.outline_size = 0
	lbl.visibility_range_end = LOD_SWITCH_DISTANCE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(lbl)
	return lbl


static func _add_brand_art(parent: Node, node_name: String, svg_file: String, pos: Vector3, rot_deg: Vector3, size_m: Vector2) -> Sprite3D:
	var spr := Sprite3D.new()
	spr.name = node_name
	var tex := load(BRAND_DIR + svg_file) as Texture2D
	if tex != null:
		spr.texture = tex
		var ts := tex.get_size()
		if ts.x > 0.0 and ts.y > 0.0:
			spr.pixel_size = minf(size_m.x / ts.x, size_m.y / ts.y)
	spr.position = pos
	spr.rotation_degrees = rot_deg
	spr.shaded = false
	spr.double_sided = false
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spr.visibility_range_end = LOD_SWITCH_DISTANCE
	parent.add_child(spr)
	return spr


static func _stamp_prop_meta(root: Node3D, prop_id: String, title: String, dims: Vector3, category: String) -> void:
	root.set_meta("asset_id", prop_id)
	root.set_meta("title", title)
	root.set_meta("category", category)
	root.set_meta("branding_status", BRANDING_STATUS)
	root.set_meta("brand_kit_commit", BRAND_KIT_COMMIT)
	root.set_meta("units", "meters")
	root.set_meta("origin", "ground_center")
	root.set_meta("forward_axis", "+Z")
	root.set_meta("lod_switch_distance", LOD_SWITCH_DISTANCE)
	root.set_meta("declared_dimensions", dims)
	root.set_meta("temporary_event_prop", true)


# ---------------------------------------------------------------------------
# 1. Municipal Press Podium
# ---------------------------------------------------------------------------
static func _build_podium_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	# Stepped plinth base
	k.box(Vector3(-0.46, 0.0, -0.34), Vector3(0.46, 0.08, 0.34), "civic_navy", "civic_slate", "civic_navy")
	# Main cabinet body
	k.box(Vector3(-0.34, 0.08, -0.24), Vector3(0.34, 1.06, 0.24), "wood_walnut", "wood_trim", "wood_walnut")
	# Front recessed civic panel & gold/mustard emblem band
	k.box(Vector3(-0.27, 0.24, 0.238), Vector3(0.27, 0.90, 0.262), "civic_navy")
	k.box(Vector3(-0.29, 0.90, 0.240), Vector3(0.29, 0.95, 0.270), "earl_mustard")
	k.box(Vector3(-0.29, 0.19, 0.240), Vector3(0.29, 0.24, 0.270), "earl_mustard")
	# Reading desk overhang (sloped toward speaker at -Z)
	k.box(Vector3(-0.42, 1.06, -0.32), Vector3(0.42, 1.15, 0.30), "wood_trim", "wood_walnut", "wood_trim")
	k.box(Vector3(-0.43, 1.15, 0.25), Vector3(0.43, 1.20, 0.31), "earl_mustard")
	if lod == 0:
		# Municipal seal disc on front panel
		k.cylinder_z(Vector3(0.0, 0.62, 0.268), 0.12, 0.12, 0.02, 12, "polish_gold", "polish_gold")
		k.cylinder_z(Vector3(0.0, 0.62, 0.280), 0.085, 0.085, 0.015, 10, "earl_mustard", "earl_mustard")
		# Twin gooseneck microphones
		for side in [-1.0, 1.0]:
			var bx: float = side * 0.16
			k.cylinder_y(Vector3(bx, 1.15, 0.12), 0.032, 0.028, 0.02, 6, "ink", "steel_dark")
			k.strut(Vector3(bx, 1.16, 0.12), Vector3(bx * 0.85, 1.32, 0.06), 0.009, "steel_dark")
			k.strut(Vector3(bx * 0.85, 1.32, 0.06), Vector3(bx * 0.72, 1.37, -0.02), 0.009, "steel_dark")
			k.cylinder_z(Vector3(bx * 0.72, 1.37, -0.03), 0.018, 0.016, 0.045, 6, "ink", "ink")
		# Water bottle & press cue cards on shelf
		k.box(Vector3(-0.24, 1.152, -0.18), Vector3(-0.04, 1.162, -0.02), "chrome_white")
	return k.build_array_mesh("PressPodium_LOD%d" % lod)


static func build_press_podium(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "PressPodium"
	_stamp_prop_meta(root, "press_podium", "Municipal Press Podium", Vector3(0.92, 1.40, 0.68), "hero")
	root.add_child(_make_mesh_instance("LOD0", _build_podium_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_podium_mesh(mats, 1), true))
	_add_brand_art(root, "BrandArt_SponsorDecal", "sponsor-decal.svg", Vector3(0.0, 0.62, 0.292), Vector3.ZERO, Vector2(0.42, 0.21))
	_add_label(root, "Label_Front", "EARL'S MUSTARD\nOFFICIAL SPONSOR", Vector3(0.0, 0.39, 0.280), Vector3.ZERO, 20, 0.0022, PALETTE["chrome_white"])
	_add_label(root, "Label_Sub", "FIRST IN DRIGHT", Vector3(0.0, 0.29, 0.280), Vector3.ZERO, 14, 0.0018, PALETTE["mustard_bright"])
	return root


# ---------------------------------------------------------------------------
# 2. Absurdly Polished Launch Ceremony Arch
# ---------------------------------------------------------------------------
static func _build_arch_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	var span_half := 3.65
	var pillar_top := 3.20
	var arch_rx := 3.65
	var arch_ry := 1.65
	var segs := 14 if lod == 0 else 6

	# Oversized stepped ceremonial pedestals (left & right)
	for side in [-1.0, 1.0]:
		var px: float = side * span_half
		k.box(Vector3(px - 0.62, 0.0, -0.62), Vector3(px + 0.62, 0.26, 0.62), "civic_navy", "polish_gold", "civic_navy")
		k.box(Vector3(px - 0.50, 0.26, -0.50), Vector3(px + 0.50, 0.44, 0.50), "polish_gold", "polish_highlight", "polish_gold")
		# Main gleaming pillar column
		k.box(Vector3(px - 0.34, 0.44, -0.34), Vector3(px + 0.34, pillar_top, 0.34), "chrome_white", "polish_gold", "chrome_silver")
		# Fluted absurdly shiny vertical highlight strips
		if lod == 0:
			for sx in [-0.24, 0.0, 0.24]:
				k.box(Vector3(px + sx - 0.04, 0.50, 0.335), Vector3(px + sx + 0.04, pillar_top - 0.08, 0.365), "polish_highlight")
				k.box(Vector3(px + sx - 0.04, 0.50, -0.365), Vector3(px + sx + 0.04, pillar_top - 0.08, -0.335), "polish_highlight")
			# Collar rings
			for ry in [1.10, 1.95, 2.85]:
				k.box(Vector3(px - 0.40, ry, -0.40), Vector3(px + 0.40, ry + 0.12, 0.40), "polish_gold", "polish_highlight", "earl_mustard")
		# Pillar capital
		k.box(Vector3(px - 0.48, pillar_top, -0.48), Vector3(px + 0.48, pillar_top + 0.24, 0.48), "polish_gold", "polish_highlight", "earl_mustard")

	# Sweeping polished ceremony arch curve
	var prev_x := -arch_rx
	var prev_y := pillar_top + 0.20
	for i in range(1, segs + 1):
		var t := PI * float(i) / float(segs)
		var cx := -cos(t) * arch_rx
		var cy := pillar_top + 0.20 + sin(t) * arch_ry
		var a := Vector3(prev_x, prev_y, 0.0)
		var b := Vector3(cx, cy, 0.0)
		k.strut(a, b, 0.30, "chrome_white")
		k.strut(a + Vector3(0.0, 0.24, 0.0), b + Vector3(0.0, 0.24, 0.0), 0.10, "polish_gold")
		if lod == 0:
			# Mirror sheen strip along front and back of the arch
			k.strut(a + Vector3(0.0, 0.0, 0.31), b + Vector3(0.0, 0.0, 0.31), 0.06, "polish_highlight")
			k.strut(a + Vector3(0.0, 0.0, -0.31), b + Vector3(0.0, 0.0, -0.31), 0.06, "polish_highlight")
			# Inner soffit Earl's Mustard trim
			k.strut(a + Vector3(0.0, -0.24, 0.0), b + Vector3(0.0, -0.24, 0.0), 0.08, "earl_mustard")
		prev_x = cx
		prev_y = cy

	# Top marquee header crest plaque
	var crest_y := pillar_top + arch_ry + 0.18
	k.box(Vector3(-2.35, crest_y - 0.38, -0.18), Vector3(2.35, crest_y + 0.42, 0.22), "civic_navy", "polish_gold", "earl_mustard")
	k.box(Vector3(-2.45, crest_y + 0.42, -0.22), Vector3(2.45, crest_y + 0.54, 0.26), "polish_gold", "polish_highlight", "earl_mustard")
	k.box(Vector3(-2.45, crest_y - 0.48, -0.22), Vector3(2.45, crest_y - 0.38, 0.26), "polish_gold", "polish_highlight", "earl_mustard")

	# Ceremonial crimson ribbon stretched across the arch opening at waist height
	if lod == 0:
		k.box(Vector3(-3.32, 0.96, -0.02), Vector3(3.32, 1.10, 0.02), "ribbon_crimson")
		# Big ceremonial bow in center
		k.box(Vector3(-0.22, 0.88, -0.05), Vector3(0.22, 1.18, 0.05), "ribbon_crimson")
		k.box(Vector3(-0.08, 0.92, -0.07), Vector3(0.08, 1.14, 0.07), "polish_gold")
		# Pennant flags hanging beneath the arch curve
		var pennants := 7
		for i in pennants:
			var ft := 0.20 + 0.60 * float(i) / float(pennants - 1)
			var ang := PI * ft
			var fx := -cos(ang) * (arch_rx - 0.15)
			var fy := pillar_top + 0.20 + sin(ang) * (arch_ry - 0.15) - 0.28
			var pmat := "earl_mustard" if i % 2 == 0 else "mustard_bright"
			k.tri(Vector3(fx - 0.20, fy, 0.02), Vector3(fx + 0.20, fy, 0.02), Vector3(fx, fy - 0.42, 0.02), pmat)
			k.tri(Vector3(fx + 0.20, fy, -0.02), Vector3(fx - 0.20, fy, -0.02), Vector3(fx, fy - 0.42, -0.02), pmat)

	return k.build_array_mesh("CeremonyArch_LOD%d" % lod)


static func build_ceremony_arch(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "CeremonyArch"
	_stamp_prop_meta(root, "ceremony_arch", "Absurdly Polished Launch Ceremony Arch", Vector3(8.54, 5.57, 1.24), "hero")
	root.add_child(_make_mesh_instance("LOD0", _build_arch_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_arch_mesh(mats, 1), true))
	var crest_y := 5.05
	_add_brand_art(root, "BrandArt_ArchBanner_Front", "event-banner.svg", Vector3(0.0, crest_y + 0.02, 0.228), Vector3.ZERO, Vector2(4.60, 0.78))
	_add_brand_art(root, "BrandArt_ArchBanner_Back", "event-banner.svg", Vector3(0.0, crest_y + 0.02, -0.188), Vector3(0, 180, 0), Vector2(4.60, 0.78))
	_add_brand_art(root, "BrandArt_PillarLogo_L", "logo.svg", Vector3(-3.65, 1.52, 0.372), Vector3.ZERO, Vector2(0.56, 0.56))
	_add_brand_art(root, "BrandArt_PillarLogo_R", "logo.svg", Vector3(3.65, 1.52, 0.372), Vector3.ZERO, Vector2(0.56, 0.56))
	_add_label(root, "Label_Crest_Front", "EARL'S MUSTARD", Vector3(0.0, crest_y + 0.10, 0.242), Vector3.ZERO, 40, 0.0052, PALETTE["ink"])
	_add_label(root, "Label_Crest_Front_Sub", "OFFICIAL SPONSOR — FIRST IN DRIGHT • CONDIMENTS OF RECORD", Vector3(0.0, crest_y - 0.16, 0.242), Vector3.ZERO, 18, 0.0028, PALETTE["ink"])
	_add_label(root, "Label_Crest_Back", "EARL'S MUSTARD", Vector3(0.0, crest_y + 0.10, -0.202), Vector3(0, 180, 0), 40, 0.0052, PALETTE["ink"])
	return root


# ---------------------------------------------------------------------------
# 3. Portable Press Camera on Tripod
# ---------------------------------------------------------------------------
static func _build_camera_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	var head := Vector3(0.0, 1.38, 0.0)
	# Three tripod legs resting on y = 0
	for i in 3:
		var a := TAU * float(i) / 3.0 + 0.35
		var foot := Vector3(cos(a) * 0.44, 0.0, sin(a) * 0.44)
		k.strut(foot, head + Vector3(0.0, -0.06, 0.0), 0.018 if lod == 0 else 0.022, "steel_dark")
		if lod == 0:
			# Rubber foot pad
			k.cylinder_y(foot, 0.032, 0.026, 0.03, 6, "ink", "ink")
	# Center spreader & leveling head
	k.cylinder_y(Vector3(0.0, 1.30, 0.0), 0.06, 0.055, 0.09, 8 if lod == 0 else 5, "steel_mid", "ink")
	# Broadcast camera body (+Z lens forward)
	k.box(Vector3(-0.11, 1.40, -0.24), Vector3(0.11, 1.62, 0.18), "ink", "civic_slate", "ink")
	# Rear battery pack
	k.box(Vector3(-0.085, 1.41, -0.31), Vector3(0.085, 1.59, -0.24), "steel_dark")
	# Lens barrel & matte box
	k.cylinder_z(Vector3(0.0, 1.50, 0.25), 0.062, 0.072, 0.16, 8 if lod == 0 else 5, "steel_dark", "ink")
	k.box(Vector3(-0.105, 1.43, 0.32), Vector3(0.105, 1.58, 0.39), "ink")
	if lod == 0:
		# Top carry handle
		k.strut(Vector3(0.0, 1.63, -0.14), Vector3(0.0, 1.70, -0.14), 0.015, "steel_mid")
		k.strut(Vector3(0.0, 1.70, -0.14), Vector3(0.0, 1.70, 0.11), 0.015, "steel_mid")
		k.strut(Vector3(0.0, 1.70, 0.11), Vector3(0.0, 1.63, 0.11), 0.015, "steel_mid")
		# Side viewfinder & tally light
		k.box(Vector3(-0.17, 1.51, -0.18), Vector3(-0.11, 1.59, -0.06), "steel_dark")
		k.box(Vector3(-0.03, 1.62, 0.12), Vector3(0.03, 1.66, 0.17), "tally_red")
		# Tiny provisional Earl's Mustard press sticker on side
		k.box(Vector3(0.11, 1.46, -0.14), Vector3(0.118, 1.55, 0.04), "earl_mustard")
	return k.build_array_mesh("PortableCamera_LOD%d" % lod)


static func build_portable_camera(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "PortableCamera"
	_stamp_prop_meta(root, "portable_camera", "Portable Press Camera", Vector3(0.88, 1.72, 0.80), "batched")
	root.add_child(_make_mesh_instance("LOD0", _build_camera_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_camera_mesh(mats, 1), true))
	return root


# ---------------------------------------------------------------------------
# 4. Sponsor Banner (Provisional Earl's Mustard)
# ---------------------------------------------------------------------------
static func _build_banner_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	# Weighted aluminum base cartridge + stabilizer feet
	k.box(Vector3(-0.56, 0.0, -0.10), Vector3(0.56, 0.09, 0.10), "steel_mid", "chrome_silver", "steel_dark")
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.36 - 0.04, 0.0, -0.26), Vector3(side * 0.36 + 0.04, 0.03, 0.26), "steel_dark")
	# Vertical frame poles
	if lod == 0:
		for side in [-1.0, 1.0]:
			k.strut(Vector3(side * 0.50, 0.09, -0.04), Vector3(side * 0.50, 2.28, -0.04), 0.016, "steel_mid")
		k.strut(Vector3(-0.52, 2.28, -0.04), Vector3(0.52, 2.28, -0.04), 0.022, "steel_dark")
	# Main vinyl banner canvas
	k.box(Vector3(-0.48, 0.12, -0.02), Vector3(0.48, 2.25, 0.02), "earl_mustard", "mustard_bright", "mustard_dark")
	# Top & bottom dark ink accent stripes
	k.box(Vector3(-0.482, 1.88, -0.024), Vector3(0.482, 2.25, 0.024), "civic_navy")
	k.box(Vector3(-0.482, 0.12, -0.024), Vector3(0.482, 0.42, 0.024), "ink")
	if lod == 0:
		# Bright mustard seal emblem inside center panel
		k.cylinder_z(Vector3(0.0, 1.28, 0.024), 0.28, 0.28, 0.012, 12, "mustard_bright", "mustard_bright")
		k.cylinder_z(Vector3(0.0, 1.28, 0.032), 0.22, 0.22, 0.010, 12, "civic_navy", "civic_navy")
	return k.build_array_mesh("SponsorBanner_LOD%d" % lod)


static func build_sponsor_banner(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "SponsorBanner"
	_stamp_prop_meta(root, "sponsor_banner", "Earl's Mustard Sponsor Banner", Vector3(1.12, 2.30, 0.52), "batched")
	root.add_child(_make_mesh_instance("LOD0", _build_banner_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_banner_mesh(mats, 1), true))
	_add_brand_art(root, "BrandArt_Poster", "promotional-poster.svg", Vector3(0.0, 1.19, 0.028), Vector3.ZERO, Vector2(0.92, 1.38))
	_add_label(root, "Label_Top", "FIRST IN\nDRIGHT", Vector3(0.0, 2.06, 0.034), Vector3.ZERO, 22, 0.0030, PALETTE["mustard_bright"])
	_add_label(root, "Label_Brand", "EARL'S\nMUSTARD", Vector3(0.0, 1.22, 0.044), Vector3.ZERO, 24, 0.0030, PALETTE["ink"])
	_add_label(root, "Label_Bottom", "MISSION APPROVED", Vector3(0.0, 0.27, 0.034), Vector3.ZERO, 16, 0.0024, PALETTE["chrome_white"])
	return root


# ---------------------------------------------------------------------------
# 5. Folding Chair (Modular, Batched)
# ---------------------------------------------------------------------------
static func _build_chair_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	# Seat pan at y = 0.45
	k.box(Vector3(-0.22, 0.43, -0.20), Vector3(0.22, 0.465, 0.21), "civic_slate", "earl_mustard", "civic_navy")
	# Backrest (slight tilt backward toward -Z)
	k.box(Vector3(-0.22, 0.62, -0.22), Vector3(0.22, 0.84, -0.18), "civic_slate", "civic_navy", "earl_mustard")
	# Crossed tubular legs
	for side in [-1.0, 1.0]:
		var lx: float = side * 0.21
		k.strut(Vector3(lx, 0.0, 0.20), Vector3(lx, 0.84, -0.20), 0.014 if lod == 0 else 0.018, "steel_mid")
		k.strut(Vector3(lx, 0.0, -0.22), Vector3(lx, 0.45, 0.16), 0.014 if lod == 0 else 0.018, "steel_mid")
	if lod == 0:
		k.strut(Vector3(-0.21, 0.16, 0.14), Vector3(0.21, 0.16, 0.14), 0.010, "steel_dark")
		k.strut(Vector3(-0.21, 0.16, -0.15), Vector3(0.21, 0.16, -0.15), 0.010, "steel_dark")
	return k.build_array_mesh("FoldingChair_LOD%d" % lod)


static func build_folding_chair(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "FoldingChair"
	_stamp_prop_meta(root, "folding_chair", "Municipal Folding Chair", Vector3(0.46, 0.86, 0.48), "batched")
	root.add_child(_make_mesh_instance("LOD0", _build_chair_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_chair_mesh(mats, 1), true))
	return root


# ---------------------------------------------------------------------------
# 6. Temporary Spectator Barrier (Modular 2.2 m Crowd-Control Rail)
# ---------------------------------------------------------------------------
static func _build_barrier_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	var half_w := 1.08
	# Stabilizer feet
	for side in [-1.0, 1.0]:
		var fx: float = side * (half_w - 0.12)
		k.box(Vector3(fx - 0.04, 0.0, -0.34), Vector3(fx + 0.04, 0.04, 0.34), "steel_dark")
		k.strut(Vector3(fx, 0.04, -0.16), Vector3(fx, 0.18, 0.0), 0.018, "steel_mid")
		k.strut(Vector3(fx, 0.04, 0.16), Vector3(fx, 0.18, 0.0), 0.018, "steel_mid")
	# Outer frame rails
	k.strut(Vector3(-half_w, 0.18, 0.0), Vector3(half_w, 0.18, 0.0), 0.024, "steel_mid")
	k.strut(Vector3(-half_w, 1.06, 0.0), Vector3(half_w, 1.06, 0.0), 0.026, "chrome_silver")
	k.strut(Vector3(-half_w, 0.18, 0.0), Vector3(-half_w, 1.06, 0.0), 0.024, "steel_mid")
	k.strut(Vector3(half_w, 0.18, 0.0), Vector3(half_w, 1.06, 0.0), 0.024, "steel_mid")
	# Center placard (provisional Earl's Mustard)
	k.box(Vector3(-0.62, 0.56, -0.022), Vector3(0.62, 0.90, 0.022), "earl_mustard", "mustard_bright", "mustard_dark")
	k.box(Vector3(-0.64, 0.87, -0.026), Vector3(0.64, 0.92, 0.026), "civic_navy")
	if lod == 0:
		# Vertical crowd-control pickets
		for i in range(-4, 5):
			var px := float(i) * 0.22
			if absf(px) > 0.64:
				k.strut(Vector3(px, 0.18, 0.0), Vector3(px, 1.06, 0.0), 0.012, "steel_mid")
			else:
				k.strut(Vector3(px, 0.18, 0.0), Vector3(px, 0.56, 0.0), 0.012, "steel_mid")
				k.strut(Vector3(px, 0.92, 0.0), Vector3(px, 1.06, 0.0), 0.012, "steel_mid")
		# Interlock side hooks
		k.box(Vector3(half_w, 0.84, -0.015), Vector3(half_w + 0.07, 0.89, 0.015), "earl_mustard")
		k.box(Vector3(half_w, 0.34, -0.015), Vector3(half_w + 0.07, 0.39, 0.015), "earl_mustard")
	return k.build_array_mesh("SpectatorBarrier_LOD%d" % lod)


static func build_spectator_barrier(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "SpectatorBarrier"
	_stamp_prop_meta(root, "spectator_barrier", "Temporary Spectator Barrier", Vector3(2.23, 1.09, 0.68), "batched")
	root.add_child(_make_mesh_instance("LOD0", _build_barrier_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_barrier_mesh(mats, 1), true))
	return root


# ---------------------------------------------------------------------------
# 7. Solar Technology Demonstration Prop
# ---------------------------------------------------------------------------
static func _build_solar_demo_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	# Heavy rolling demo pedestal base
	k.box(Vector3(-0.62, 0.0, -0.42), Vector3(0.62, 0.12, 0.42), "civic_navy", "steel_mid", "civic_navy")
	# Rear upright frame posts
	for side in [-1.0, 1.0]:
		var px: float = side * 0.48
		k.strut(Vector3(px, 0.12, -0.22), Vector3(px, 1.48, -0.10), 0.032, "steel_dark")
		k.strut(Vector3(px, 0.12, 0.24), Vector3(px, 0.88, 0.08), 0.024, "steel_mid")
	# Tilted solar array panel (facing +Z toward viewers)
	var b0 := Vector3(-0.68, 0.82, 0.16)
	var b1 := Vector3(0.68, 0.82, 0.16)
	var t1 := Vector3(0.68, 1.72, -0.24)
	var t0 := Vector3(-0.68, 1.72, -0.24)
	# Backing frame
	k.quad(b0, b1, t1, t0, "solar_blue")
	k.quad(t0 + Vector3(0, 0, -0.04), t1 + Vector3(0, 0, -0.04), b1 + Vector3(0, 0, -0.04), b0 + Vector3(0, 0, -0.04), "steel_dark")
	# Earl's Mustard perimeter bezel
	k.strut(b0, b1, 0.035, "earl_mustard")
	k.strut(t0, t1, 0.035, "earl_mustard")
	k.strut(b0, t0, 0.035, "earl_mustard")
	k.strut(b1, t1, 0.035, "earl_mustard")
	if lod == 0:
		# 3x5 solar cell grid lines
		for ix in range(1, 5):
			var u := float(ix) / 5.0
			k.strut(b0.lerp(b1, u) + Vector3(0, 0, 0.008), t0.lerp(t1, u) + Vector3(0, 0, 0.008), 0.008, "solar_grid")
		for iy in range(1, 3):
			var v := float(iy) / 3.0
			k.strut(b0.lerp(t0, v) + Vector3(0, 0, 0.008), b1.lerp(t1, v) + Vector3(0, 0, 0.008), 0.008, "solar_grid")
		# Telemetry / inverter demo box mounted below panel
		k.box(Vector3(-0.34, 0.24, 0.02), Vector3(0.34, 0.68, 0.28), "chrome_white", "chrome_silver", "civic_slate")
		k.box(Vector3(-0.26, 0.42, 0.278), Vector3(0.26, 0.60, 0.295), "ink")
		# Status bar & green "OPTIMAL" LED
		k.box(Vector3(-0.22, 0.46, 0.294), Vector3(0.10, 0.56, 0.305), "mustard_bright")
		k.box(Vector3(0.14, 0.47, 0.294), Vector3(0.22, 0.55, 0.305), "status_green")
	return k.build_array_mesh("SolarDemoStand_LOD%d" % lod)


static func build_solar_demo_stand(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "SolarDemoStand"
	_stamp_prop_meta(root, "solar_demo_stand", "Solar Technology Demonstration Stand", Vector3(1.42, 1.76, 0.84), "batched")
	root.add_child(_make_mesh_instance("LOD0", _build_solar_demo_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_solar_demo_mesh(mats, 1), true))
	_add_brand_art(root, "BrandArt_CampusSign", "innovation-campus-sign.svg", Vector3(0.0, 0.33, 0.285), Vector3.ZERO, Vector2(0.64, 0.16))
	_add_label(root, "Label_Spec", "EARL'S MUSTARD\nRESULTS PENDING", Vector3(0.0, 0.33, 0.296), Vector3.ZERO, 16, 0.0022, PALETTE["ink"])
	return root


# ---------------------------------------------------------------------------
# 8. Oversized Ceremonial Mustard Bottle (Hero Prop, ~3.45 m tall)
# ---------------------------------------------------------------------------
static func _build_mustard_bottle_mesh(mats: Dictionary, lod: int) -> ArrayMesh:
	var k := MeshKit.new(mats)
	var segs := 16 if lod == 0 else 8
	# Stepped ceremonial plinth
	k.cylinder_y(Vector3(0.0, 0.0, 0.0), 1.05, 1.00, 0.18, segs, "civic_navy", "polish_gold")
	k.cylinder_y(Vector3(0.0, 0.18, 0.0), 0.90, 0.86, 0.14, segs, "polish_gold", "polish_highlight")
	# Oversized squeeze bottle silhouette via lathe profile [y, r, mat]
	var profile := [
		[0.32, 0.56, "mustard_dark"],
		[0.44, 0.68, "earl_mustard"],
		[1.92, 0.68, "earl_mustard"],
		[2.18, 0.60, "mustard_bright"],
		[2.38, 0.38, "mustard_bright"],
		[2.54, 0.26, "mustard_dark"],
		[2.68, 0.30, "civic_navy"],
		[2.82, 0.30, "civic_navy"],
		[2.86, 0.20, "earl_mustard"],
		[3.16, 0.12, "earl_mustard"],
		[3.38, 0.055, "mustard_bright"],
		[3.44, 0.030, "ink"],
	]
	k.lathe_y(profile, segs, Vector3.ZERO)
	if lod == 0:
		# Glossy cartoon highlight stripe down the front-left flank
		k.box(Vector3(-0.34, 0.62, 0.55), Vector3(-0.22, 1.88, 0.62), "polish_highlight")
		# Ribbed cap band
		k.cylinder_y(Vector3(0.0, 2.71, 0.0), 0.32, 0.32, 0.08, segs, "polish_gold", "polish_gold")
		# Curved front label plate backing
		k.box(Vector3(-0.46, 0.82, 0.62), Vector3(0.46, 1.72, 0.705), "chrome_white", "mustard_bright", "civic_navy")
		k.box(Vector3(-0.48, 1.66, 0.625), Vector3(0.48, 1.76, 0.718), "civic_navy")
		k.box(Vector3(-0.48, 0.78, 0.625), Vector3(0.48, 0.88, 0.718), "civic_navy")
	return k.build_array_mesh("CeremonialMustardBottle_LOD%d" % lod)


static func build_ceremonial_mustard_bottle(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "CeremonialMustardBottle"
	_stamp_prop_meta(root, "ceremonial_mustard_bottle", "Oversized Ceremonial Mustard Bottle", Vector3(2.10, 3.44, 2.10), "hero")
	root.add_child(_make_mesh_instance("LOD0", _build_mustard_bottle_mesh(mats, 0), false))
	root.add_child(_make_mesh_instance("LOD1", _build_mustard_bottle_mesh(mats, 1), true))
	_add_brand_art(root, "BrandArt_Logo", "logo.svg", Vector3(0.0, 1.26, 0.712), Vector3.ZERO, Vector2(0.76, 0.76))
	_add_label(root, "Label_Bottle_Title", "EARL'S MUSTARD", Vector3(0.0, 1.56, 0.726), Vector3.ZERO, 26, 0.0032, PALETTE["ink"])
	_add_label(root, "Label_Bottle_Sub", "CONDIMENTS OF RECORD", Vector3(0.0, 0.96, 0.726), Vector3.ZERO, 18, 0.0023, PALETTE["mustard_dark"])
	_add_label(root, "Label_Bottle_Tag", "MISSION APPROVED", Vector3(0.0, 0.83, 0.728), Vector3.ZERO, 16, 0.0022, PALETTE["mustard_bright"])
	return root


# ---------------------------------------------------------------------------
# MultiMesh Batching Helper (efficiently batches repeated props)
# ---------------------------------------------------------------------------
static func _add_multimesh_batch(parent: Node3D, batch_name: String, mesh: ArrayMesh, transforms: Array[Transform3D], is_lod1: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_lod1:
		mmi.visibility_range_begin = LOD_SWITCH_DISTANCE
	else:
		mmi.visibility_range_end = LOD_SWITCH_DISTANCE
	parent.add_child(mmi)
	return mmi


static func _tf(pos: Vector3, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)


# ---------------------------------------------------------------------------
# Assembled Launch Event Set (Single Removable Root)
# ---------------------------------------------------------------------------
static func build_event_set() -> Node3D:
	var mats := create_shared_materials()
	var root := Node3D.new()
	root.name = "DrightLaunchEventSet"
	root.set_meta("asset_id", ASSET_ID)
	root.set_meta("title", "First in Dright Launch Event Set")
	root.set_meta("game", "RVA: The Pilot")
	root.set_meta("mission_id", MISSION_ID)
	root.set_meta("branding_status", BRANDING_STATUS)
	root.set_meta("temporary_event", true)
	root.set_meta("removable_after_mission", true)
	root.set_meta("units", "meters")
	root.set_meta("forward_axis", "+Z")
	root.set_meta("origin", "ground_center")
	root.set_meta("lod_switch_distance", LOD_SWITCH_DISTANCE)

	# 1. Hero Props group (unique, single-instance focal pieces)
	var heroes := Node3D.new()
	heroes.name = "HeroProps"
	root.add_child(heroes)

	var arch := build_ceremony_arch(mats)
	arch.position = Vector3(0.0, 0.0, -3.2)
	heroes.add_child(arch)

	var podium := build_press_podium(mats)
	podium.position = Vector3(0.0, 0.0, -1.0)
	heroes.add_child(podium)

	var bottle := build_ceremonial_mustard_bottle(mats)
	bottle.position = Vector3(2.85, 0.0, -2.05)
	bottle.rotation_degrees.y = -22.0
	heroes.add_child(bottle)

	# 2. Batched Repeated Props group (MultiMeshInstance3D per prop/LOD)
	var batches := Node3D.new()
	batches.name = "BatchedProps"
	root.add_child(batches)

	# 2a. Folding chairs (18 chairs in 2 spectator blocks × 3 rows × 3 chairs)
	var chair_tfs: Array[Transform3D] = []
	for block_side in [-1.0, 1.0]:
		for row in 3:
			for col in 3:
				var cx: float = block_side * (1.75 + float(col) * 0.72)
				var cz: float = 3.20 + float(row) * 1.15
				chair_tfs.append(_tf(Vector3(cx, 0.0, cz), 180.0))
	_add_multimesh_batch(batches, "FoldingChairs_LOD0", _build_chair_mesh(mats, 0), chair_tfs, false)
	_add_multimesh_batch(batches, "FoldingChairs_LOD1", _build_chair_mesh(mats, 1), chair_tfs, true)

	# 2b. Temporary spectator barriers (12 barriers framing sides + front apron)
	var barrier_tfs: Array[Transform3D] = [
		# Front spectator apron flanking center aisle
		_tf(Vector3(-2.65, 0.0, 1.65), 0.0),
		_tf(Vector3(-4.90, 0.0, 1.65), 0.0),
		_tf(Vector3(2.65, 0.0, 1.65), 0.0),
		_tf(Vector3(4.90, 0.0, 1.65), 0.0),
		# Left perimeter
		_tf(Vector3(-6.10, 0.0, 0.25), 90.0),
		_tf(Vector3(-6.10, 0.0, -2.00), 90.0),
		_tf(Vector3(-6.10, 0.0, 3.10), 90.0),
		_tf(Vector3(-6.10, 0.0, 5.35), 90.0),
		# Right perimeter
		_tf(Vector3(6.10, 0.0, 0.25), -90.0),
		_tf(Vector3(6.10, 0.0, -2.00), -90.0),
		_tf(Vector3(6.10, 0.0, 3.10), -90.0),
		_tf(Vector3(6.10, 0.0, 5.35), -90.0),
	]
	_add_multimesh_batch(batches, "SpectatorBarriers_LOD0", _build_barrier_mesh(mats, 0), barrier_tfs, false)
	_add_multimesh_batch(batches, "SpectatorBarriers_LOD1", _build_barrier_mesh(mats, 1), barrier_tfs, true)

	# 2c. Portable press cameras (4 tripods aiming at the podium & arch)
	var cam_tfs: Array[Transform3D] = [
		_tf(Vector3(-1.15, 0.0, 2.35), 156.0),
		_tf(Vector3(-0.38, 0.0, 2.75), 172.0),
		_tf(Vector3(0.42, 0.0, 2.75), -171.0),
		_tf(Vector3(1.20, 0.0, 2.30), -155.0),
	]
	_add_multimesh_batch(batches, "PortableCameras_LOD0", _build_camera_mesh(mats, 0), cam_tfs, false)
	_add_multimesh_batch(batches, "PortableCameras_LOD1", _build_camera_mesh(mats, 1), cam_tfs, true)

	# 2d. Sponsor banners (6 Earl's Mustard banners)
	var banner_tfs: Array[Transform3D] = [
		_tf(Vector3(-4.95, 0.0, -3.55), 18.0),
		_tf(Vector3(-2.35, 0.0, -4.45), 6.0),
		_tf(Vector3(2.35, 0.0, -4.45), -6.0),
		_tf(Vector3(4.95, 0.0, -3.55), -18.0),
		_tf(Vector3(-5.25, 0.0, 0.70), 42.0),
		_tf(Vector3(5.25, 0.0, 0.70), -42.0),
	]
	_add_multimesh_batch(batches, "SponsorBanners_LOD0", _build_banner_mesh(mats, 0), banner_tfs, false)
	_add_multimesh_batch(batches, "SponsorBanners_LOD1", _build_banner_mesh(mats, 1), banner_tfs, true)

	# 2e. Solar technology demonstration stands (2 flanking props)
	var solar_tfs: Array[Transform3D] = [
		_tf(Vector3(-2.75, 0.0, -1.75), 24.0),
		_tf(Vector3(-4.35, 0.0, -0.75), 36.0),
	]
	_add_multimesh_batch(batches, "SolarDemoStands_LOD0", _build_solar_demo_mesh(mats, 0), solar_tfs, false)
	_add_multimesh_batch(batches, "SolarDemoStands_LOD1", _build_solar_demo_mesh(mats, 1), solar_tfs, true)

	# 3. Lightweight provisional branding labels for batched banners & solar props
	var labels := Node3D.new()
	labels.name = "EventLabels"
	root.add_child(labels)
	for i in banner_tfs.size():
		var holder := Node3D.new()
		holder.name = "BannerLabel_%02d" % i
		holder.transform = banner_tfs[i]
		labels.add_child(holder)
		_add_brand_art(holder, "BrandArt_Poster", "promotional-poster.svg", Vector3(0.0, 1.19, 0.028), Vector3.ZERO, Vector2(0.92, 1.38))
		_add_label(holder, "Brand", "EARL'S\nMUSTARD", Vector3(0.0, 1.22, 0.044), Vector3.ZERO, 22, 0.0028, PALETTE["ink"])
		_add_label(holder, "Tag", "MISSION APPROVED", Vector3(0.0, 0.27, 0.034), Vector3.ZERO, 14, 0.0022, PALETTE["chrome_white"])
	for i in solar_tfs.size():
		var holder := Node3D.new()
		holder.name = "SolarLabel_%02d" % i
		holder.transform = solar_tfs[i]
		labels.add_child(holder)
		_add_brand_art(holder, "BrandArt_CampusSign", "innovation-campus-sign.svg", Vector3(0.0, 0.33, 0.285), Vector3.ZERO, Vector2(0.64, 0.16))
		_add_label(holder, "Spec", "EARL'S MUSTARD\nRESULTS PENDING", Vector3(0.0, 0.33, 0.296), Vector3.ZERO, 16, 0.0022, PALETTE["ink"])

	# Record batch metadata for audits & teardown inspection
	root.set_meta("batched_counts", {
		"folding_chairs": chair_tfs.size(),
		"spectator_barriers": barrier_tfs.size(),
		"portable_cameras": cam_tfs.size(),
		"sponsor_banners": banner_tfs.size(),
		"solar_demo_stands": solar_tfs.size(),
	})
	root.set_meta("hero_count", 3)
	root.set_meta("brand_kit_commit", BRAND_KIT_COMMIT)
	return root


static func build_preview_scene() -> Node3D:
	var preview := Node3D.new()
	preview.name = "DrightLaunchEventPreview"

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.76, 0.84, 0.91)
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	preview.add_child(world_env)

	var ground := MeshInstance3D.new()
	ground.name = "PreviewPlazaGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	ground.mesh = plane
	var gmat := StandardMaterial3D.new()
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.albedo_color = Color(0.68, 0.70, 0.71)
	ground.material_override = gmat
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview.add_child(ground)

	# Subtle temporary carpet strip running under the arch to the press apron
	var carpet := MeshInstance3D.new()
	carpet.name = "PreviewCeremonyCarpet"
	var cplane := BoxMesh.new()
	cplane.size = Vector3(2.8, 0.02, 7.6)
	carpet.mesh = cplane
	carpet.position = Vector3(0.0, 0.006, -1.6)
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(0.56, 0.14, 0.16)
	carpet.material_override = cmat
	carpet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview.add_child(carpet)

	var event_set := build_event_set()
	preview.add_child(event_set)

	var cam := Camera3D.new()
	cam.name = "PreviewCamera"
	cam.fov = 44.0
	cam.position = Vector3(8.5, 4.6, 10.6)
	cam.look_at_from_position(cam.position, Vector3(-0.2, 1.8, -1.4), Vector3.UP)
	cam.current = true
	preview.add_child(cam)

	return preview


## Cleanly detaches and frees the entire temporary event set after the mission.
static func remove_event_set(event_root: Node) -> void:
	if event_root == null:
		return
	var parent := event_root.get_parent()
	if parent != null:
		parent.remove_child(event_root)
	event_root.free()
