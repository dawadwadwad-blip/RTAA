extends RefCounted

## Procedural builder for the Dright Solar Car: a fictional solar-powered
## flying compact hybrid car for "First in Dright".
##
## No Blender, no downloaded meshes and no textures: every part is an
## ArrayMesh from simple polygons with flat unshaded StandardMaterial3D
## surfaces, which suits The Pilot's Godot GL Compatibility renderer.
##
## The generated scene (dright_solar_car.tscn) is a standalone data-only
## scene. This script only regenerates it:
##   godot --headless --path godot/gameplay_core --script res://art/dright/tool_build_dright_solar_car.gd
##
## Coordinates: metres, +Z forward, +Y up, +X right, origin at ground centre.

const LICENSE := "project-procedural (no third-party meshes, textures or fonts)"
const ASSET_ID := "dright_solar_car"
const REGENERATE := "godot --headless --path godot/gameplay_core --script res://art/dright/tool_build_dright_solar_car.gd"
const LOD_SWITCH_DISTANCE := 36.0
const DECLARED_DIMENSIONS := Vector3(5.98, 1.98, 4.37)

## Flat colour palette. Earl's Mustard is the accent colour of the car.
const PALETTE := {
	"body_white": Color(0.93, 0.92, 0.87),
	"body_shade": Color(0.78, 0.78, 0.74),
	"earl_mustard": Color(0.86, 0.62, 0.12),
	"mustard_dark": Color(0.63, 0.44, 0.08),
	"ink": Color(0.11, 0.12, 0.15),
	"glass": Color(0.20, 0.34, 0.45),
	"solar": Color(0.07, 0.14, 0.34),
	"solar_line": Color(0.32, 0.46, 0.72),
	"rubber": Color(0.08, 0.08, 0.09),
	"rim": Color(0.74, 0.75, 0.77),
	"metal": Color(0.55, 0.57, 0.60),
	"light_white": Color(0.99, 0.96, 0.82),
	"light_red": Color(0.78, 0.13, 0.11),
	"prop_blade": Color(0.17, 0.18, 0.21),
}
const PALETTE_ORDER := ["body_white", "body_shade", "earl_mustard", "mustard_dark",
	"ink", "glass", "solar", "solar_line", "rubber", "rim", "metal",
	"light_white", "light_red", "prop_blade"]

## Sports-utility wedge body stations, rear to front:
## [z, y_bottom, y_belt, y_roof, w_bottom, w_belt, w_roof]
const BODY_STATIONS := [
	[-2.02, 0.40, 0.84, 0.88, 0.70, 0.78, 0.66],  # S0 tail
	[-1.62, 0.28, 0.90, 0.96, 0.74, 0.85, 0.74],  # S1 hatch base
	[-0.92, 0.26, 0.93, 1.45, 0.74, 0.86, 0.64],  # S2 roof rear
	[0.22, 0.26, 0.92, 1.45, 0.74, 0.86, 0.64],   # S3 roof front
	[0.86, 0.27, 0.90, 0.95, 0.74, 0.86, 0.78],   # S4 cowl
	[1.48, 0.32, 0.76, 0.81, 0.72, 0.83, 0.74],   # S5 hood mid
	[2.04, 0.40, 0.62, 0.67, 0.66, 0.75, 0.62],   # S6 nose
]

## Wing planform stations in wing-local metres: [x_outboard, z_leading, z_trailing, thickness, y_rise]
const WING_STATIONS := [
	[0.0, 0.47, -0.47, 0.075, 0.0],
	[1.20, 0.32, -0.42, 0.060, 0.060],
	[2.35, 0.04, -0.40, 0.035, 0.120],
]
const WING_HINGE_L := Vector3(-0.64, 1.50, -0.15)
const WING_HINGE_R := Vector3(0.64, 1.50, -0.15)
const WHEEL_RADIUS := 0.30

static var _materials: Dictionary = {}


class Kit:
	var mats: Dictionary
	var surfaces: Dictionary = {}
	var mirror_x := false
	var triangles := 0

	func _init(p_mats: Dictionary, p_mirror := false) -> void:
		mats = p_mats
		mirror_x = p_mirror

	func _st(mat: String) -> SurfaceTool:
		if not surfaces.has(mat):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces[mat] = st
		return surfaces[mat]

	## a, b, c are given counter-clockwise as seen from the front side.
	## Godot uses clockwise front faces, so the emitted order is reversed.
	func tri(a: Vector3, b: Vector3, c: Vector3, mat: String) -> void:
		var st := _st(mat)
		if mirror_x:
			st.add_vertex(Vector3(-a.x, a.y, a.z))
			st.add_vertex(Vector3(-b.x, b.y, b.z))
			st.add_vertex(Vector3(-c.x, c.y, c.z))
		else:
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)
		triangles += 1

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, mat: String) -> void:
		tri(a, b, c, mat)
		tri(a, c, d, mat)

	func box(mn: Vector3, mx: Vector3, mat: String, top_mat := "",
			side_mat := "", front_mat := "", rear_mat := "") -> void:
		var x0 := minf(mn.x, mx.x)
		var x1 := maxf(mn.x, mx.x)
		var y0 := minf(mn.y, mx.y)
		var y1 := maxf(mn.y, mx.y)
		var z0 := minf(mn.z, mx.z)
		var z1 := maxf(mn.z, mx.z)
		var tm := mat if top_mat == "" else top_mat
		var sm := mat if side_mat == "" else side_mat
		var fm := mat if front_mat == "" else front_mat
		var rm := mat if rear_mat == "" else rear_mat
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), fm)
		quad(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), rm)
		quad(Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), sm)
		quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), sm)
		quad(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), tm)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), mat)

	func cbox(center: Vector3, size: Vector3, mat: String, top_mat := "",
			side_mat := "", front_mat := "", rear_mat := "") -> void:
		box(center - size * 0.5, center + size * 0.5, mat, top_mat, side_mat, front_mat, rear_mat)

	## Box in a right-handed local frame (u, v, w) placed at origin.
	func oriented_box(origin: Vector3, u: Vector3, v: Vector3, w: Vector3,
			mn: Vector3, mx: Vector3, mat: String, top_mat := "") -> void:
		var x0 := minf(mn.x, mx.x)
		var x1 := maxf(mn.x, mx.x)
		var y0 := minf(mn.y, mx.y)
		var y1 := maxf(mn.y, mx.y)
		var z0 := minf(mn.z, mx.z)
		var z1 := maxf(mn.z, mx.z)
		var tm := mat if top_mat == "" else top_mat
		var p := func(x: float, y: float, z: float) -> Vector3:
			return origin + u * x + v * y + w * z
		quad(p.call(x0, y0, z1), p.call(x1, y0, z1), p.call(x1, y1, z1), p.call(x0, y1, z1), mat)
		quad(p.call(x1, y0, z0), p.call(x0, y0, z0), p.call(x0, y1, z0), p.call(x1, y1, z0), mat)
		quad(p.call(x1, y0, z1), p.call(x1, y0, z0), p.call(x1, y1, z0), p.call(x1, y1, z1), mat)
		quad(p.call(x0, y0, z0), p.call(x0, y0, z1), p.call(x0, y1, z1), p.call(x0, y1, z0), mat)
		quad(p.call(x0, y1, z1), p.call(x1, y1, z1), p.call(x1, y1, z0), p.call(x0, y1, z0), tm)
		quad(p.call(x0, y0, z0), p.call(x1, y0, z0), p.call(x1, y0, z1), p.call(x0, y0, z1), mat)

	func build() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for key in PALETTE_ORDER:
			if not surfaces.has(key):
				continue
			var st: SurfaceTool = surfaces[key]
			st.generate_normals()
			st.set_material(mats[key])
			st.commit(mesh)
		return mesh


static func _make_materials() -> Dictionary:
	var mats := {}
	for key in PALETTE_ORDER:
		var mat := StandardMaterial3D.new()
		mat.resource_name = "dright_" + key
		mat.albedo_color = PALETTE[key]
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.roughness = 1.0
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mats[key] = mat
	return mats


static func _mesh_instance(node_name: String, mesh: ArrayMesh, lod0: bool) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if lod0:
		instance.visibility_range_end = LOD_SWITCH_DISTANCE
		instance.visibility_range_end_margin = 0.0
	else:
		instance.visibility_range_begin = LOD_SWITCH_DISTANCE
		instance.visibility_range_begin_margin = 0.0
	return instance


static func _pivot(node_name: String, position: Vector3, role: String, axis: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = position
	pivot.set_meta("part_role", role)
	pivot.set_meta("pivot_axis", axis)
	return pivot


static func _label(parent: Node, node_name: String, text: String, position: Vector3,
		rotation_degrees: Vector3, font_size: int, pixel_size: float, color: Color) -> Label3D:
	var label := Label3D.new()
	label.name = node_name
	label.text = text
	label.position = position
	label.rotation_degrees = rotation_degrees
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.modulate = color
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	label.visibility_range_end = LOD_SWITCH_DISTANCE
	label.visibility_range_end_margin = 0.0
	parent.add_child(label)
	return label


# ---------------------------------------------------------------- body shell

static func _station(row: Array) -> Array:
	var z := float(row[0])
	var wb := float(row[4])
	var wes := float(row[5])
	var wr := float(row[6])
	return [
		Vector3(-wb, float(row[1]), z), Vector3(wb, float(row[1]), z),
		Vector3(wes, float(row[2]), z), Vector3(wr, float(row[3]), z),
		Vector3(-wr, float(row[3]), z), Vector3(-wes, float(row[2]), z),
	]


static func _roof_y(z: float) -> float:
	for i in range(BODY_STATIONS.size() - 1):
		var a: Array = BODY_STATIONS[i]
		var b: Array = BODY_STATIONS[i + 1]
		if z >= float(a[0]) and z <= float(b[0]):
			var t := (z - float(a[0])) / (float(b[0]) - float(a[0]))
			return lerpf(float(a[3]), float(b[3]), t)
	return float(BODY_STATIONS[BODY_STATIONS.size() - 1][3])


static func _loft(kit: Kit, rows: Array, roof_mats: Array, upper_mats: Array,
		lower_mats: Array, bottom_mat: String, front_mat: String, rear_mat: String) -> void:
	for i in range(rows.size() - 1):
		var a := _station(rows[i])
		var b := _station(rows[i + 1])
		kit.quad(a[4], b[4], b[3], a[3], String(roof_mats[i]))
		kit.quad(a[2], a[3], b[3], b[2], String(upper_mats[i]))
		kit.quad(a[5], b[5], b[4], a[4], String(upper_mats[i]))
		kit.quad(a[1], a[2], b[2], b[1], String(lower_mats[i]))
		kit.quad(a[0], b[0], b[5], a[5], String(lower_mats[i]))
		kit.quad(a[0], a[1], b[1], b[0], bottom_mat)
	var front := _station(rows[rows.size() - 1])
	kit.tri(front[0], front[1], front[2], front_mat)
	kit.tri(front[0], front[2], front[3], front_mat)
	kit.tri(front[0], front[3], front[4], front_mat)
	kit.tri(front[0], front[4], front[5], front_mat)
	var rear := _station(rows[0])
	kit.tri(rear[1], rear[0], rear[5], rear_mat)
	kit.tri(rear[1], rear[5], rear[4], rear_mat)
	kit.tri(rear[1], rear[4], rear[3], rear_mat)
	kit.tri(rear[1], rear[3], rear[2], rear_mat)


## Tube along Z (propeller pods, spinner hubs) with flat caps.
static func _add_tube_z(kit: Kit, cx: float, cy: float, z0: float, z1: float,
		radius: float, segments: int, mat: String, cap_mat := "") -> void:
	var cm := mat if cap_mat == "" else cap_mat
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var x0 := cx + radius * cos(a0)
		var y0 := cy + radius * sin(a0)
		var x1 := cx + radius * cos(a1)
		var y1 := cy + radius * sin(a1)
		kit.quad(Vector3(x0, y0, z0), Vector3(x1, y1, z0),
			Vector3(x1, y1, z1), Vector3(x0, y0, z1), mat)
		kit.tri(Vector3(cx, cy, z1), Vector3(x0, y0, z1), Vector3(x1, y1, z1), cm)
		kit.tri(Vector3(cx, cy, z0), Vector3(x1, y1, z0), Vector3(x0, y0, z0), cm)


static func _build_body_mesh(lod: int, mats: Dictionary) -> ArrayMesh:
	var kit := Kit.new(mats)
	if lod == 1:
		var rows := [BODY_STATIONS[0], BODY_STATIONS[2], BODY_STATIONS[3], BODY_STATIONS[4], BODY_STATIONS[6]]
		_loft(kit, rows,
			["glass", "body_white", "glass", "body_white"],
			["glass", "glass", "glass", "body_white"],
			["body_white", "body_white", "body_white", "body_white"],
			"ink", "body_shade", "body_shade")
		# Coarse tail, rear pusher pods and solar slab for distance.
		kit.box(Vector3(-0.04, 0.90, -1.86), Vector3(0.04, 1.98, -1.52), "body_white")
		for side in [-1.0, 1.0]:
			kit.box(Vector3(side * 0.05, 1.835, -1.80), Vector3(side * 0.95, 1.875, -1.44), "body_white")
			_add_tube_z(kit, side * 0.56, 1.06, -2.12, -1.70, 0.075, 6, "body_shade", "earl_mustard")
		kit.box(Vector3(-0.60, 1.44, -0.86), Vector3(0.60, 1.48, 0.16), "solar", "solar", "ink")
		return kit.build()

	_loft(kit, BODY_STATIONS,
		["body_white", "glass", "body_white", "glass", "body_white", "body_white"],
		["body_white", "glass", "glass", "glass", "body_white", "body_white"],
		["body_white", "body_white", "body_white", "body_white", "body_white", "body_white"],
		"ink", "body_shade", "body_shade")

	# Solar-panel roof with cell lines and an Earl's Mustard frame.
	kit.box(Vector3(-0.56, 1.45, -0.84), Vector3(0.56, 1.475, 0.14), "solar", "solar", "ink")
	for z in [-0.68, -0.51, -0.35, -0.19, -0.02]:
		kit.box(Vector3(-0.545, 1.475, z - 0.008), Vector3(0.545, 1.481, z + 0.008), "solar_line")
	for x in [-0.19, 0.19]:
		kit.box(Vector3(x - 0.008, 1.475, -0.83), Vector3(x + 0.008, 1.481, 0.13), "solar_line")
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * 0.56, 1.438, -0.86), Vector3(side * 0.60, 1.482, 0.16), "earl_mustard")
	kit.box(Vector3(-0.60, 1.438, 0.12), Vector3(0.60, 1.482, 0.16), "earl_mustard")

	# Twin mustard hood stripes that follow the wedge hood.
	for x0 in [-0.36, 0.24]:
		var zs := [2.02, 1.48, 0.90]
		for i in range(zs.size() - 1):
			var zf := float(zs[i])
			var zr := float(zs[i + 1])
			var yf := _roof_y(zf) + 0.012
			var yr := _roof_y(zr) + 0.012
			kit.quad(Vector3(x0, yf, zf), Vector3(x0 + 0.12, yf, zf),
				Vector3(x0 + 0.12, yr, zr), Vector3(x0, yr, zr), "earl_mustard")

	# Nose: bumper, splitter lip, charge-port plate, badge and headlights.
	kit.box(Vector3(-0.72, 0.34, 1.98), Vector3(0.72, 0.50, 2.09), "ink", "body_shade")
	kit.box(Vector3(-0.76, 0.29, 2.00), Vector3(0.76, 0.35, 2.12), "earl_mustard")
	kit.box(Vector3(-0.24, 0.50, 2.030), Vector3(0.24, 0.60, 2.062), "ink")
	kit.box(Vector3(-0.08, 0.545, 2.062), Vector3(0.08, 0.575, 2.074), "earl_mustard")
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * 0.38, 0.53, 2.02), Vector3(side * 0.62, 0.61, 2.068), "light_white", "light_white", "ink")
		kit.box(Vector3(side * 0.62, 0.50, 2.03), Vector3(side * 0.68, 0.60, 2.062), "earl_mustard")

	# Tail: bumper, light bars and side reflectors.
	kit.box(Vector3(-0.70, 0.34, -2.12), Vector3(0.70, 0.50, -2.0), "ink", "body_shade")
	kit.box(Vector3(-0.72, 0.29, -2.14), Vector3(0.72, 0.35, -2.02), "earl_mustard")
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * 0.575, 0.62, -2.062), Vector3(side * 0.72, 0.80, -2.015), "light_red", "light_red", "ink")
		kit.box(Vector3(side * 0.50, 0.52, -2.06), Vector3(side * 0.56, 0.56, -2.02), "light_white")

	# Side accents: mustard belt stripe, rocker cladding, mirrors and door handles.
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * 0.80, 0.63, -1.55), Vector3(side * 0.842, 0.72, 1.55), "earl_mustard")
		kit.box(Vector3(side * 0.72, 0.225, -1.45), Vector3(side * 0.795, 0.33, 1.45), "ink")
		kit.box(Vector3(side * 0.84, 0.93, 0.60), Vector3(side * 0.99, 1.01, 0.72), "earl_mustard", "earl_mustard", "ink")
		kit.box(Vector3(side * 0.845, 0.855, -0.30), Vector3(side * 0.87, 0.885, -0.14), "ink")
		# Rear wheel-arch shadow panels.
		kit.box(Vector3(side * 0.80, 0.24, -1.56), Vector3(side * 0.842, 0.34, -0.96), "body_shade")

	# Tail fin and fixed stabiliser roots (T-tail). Elevators and rudder are separate nodes.
	kit.box(Vector3(-0.04, 0.90, -1.86), Vector3(0.04, 1.98, -1.52), "body_white", "body_white", "body_white")
	kit.box(Vector3(-0.05, 0.90, -1.60), Vector3(0.05, 1.02, -1.50), "earl_mustard")
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * 0.05, 1.835, -1.80), Vector3(side * 0.95, 1.875, -1.44), "body_white", "body_white", "body_shade")
		kit.box(Vector3(side * 0.88, 1.83, -1.80), Vector3(side * 0.95, 1.88, -1.44), "earl_mustard")
		# Rear pusher pods.
		_add_tube_z(kit, side * 0.56, 1.06, -2.12, -1.86, 0.075, 8, "body_shade", "ink")
		_add_tube_z(kit, side * 0.56, 1.06, -1.86, -1.70, 0.070, 8, "body_shade", "ink")
		kit.box(Vector3(side * 0.52, 0.88, -1.80), Vector3(side * 0.60, 1.00, -1.72), "body_shade")
		_add_tube_z(kit, side * 0.56, 1.06, -2.135, -2.12, 0.085, 8, "earl_mustard", "earl_mustard")
	return kit.build()


# -------------------------------------------------------------------- wheels

static func _add_disc_x(kit: Kit, x: float, radius: float, positive_face: bool,
		segments: int, mat: String) -> void:
	var center := Vector3(x, 0.0, 0.0)
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var p0 := Vector3(x, radius * sin(a0), radius * cos(a0))
		var p1 := Vector3(x, radius * sin(a1), radius * cos(a1))
		if positive_face:
			kit.tri(center, p1, p0, mat)
		else:
			kit.tri(center, p0, p1, mat)


static func _build_wheel_mesh(lod: int, mats: Dictionary) -> ArrayMesh:
	var kit := Kit.new(mats)
	var segments := 12 if lod == 0 else 6
	var half_width := 0.10
	var r := WHEEL_RADIUS
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var y0 := r * sin(a0)
		var z0 := r * cos(a0)
		var y1 := r * sin(a1)
		var z1 := r * cos(a1)
		kit.quad(Vector3(-half_width, y0, z0), Vector3(-half_width, y1, z1),
			Vector3(half_width, y1, z1), Vector3(half_width, y0, z0), "rubber")
	_add_disc_x(kit, half_width, r, true, segments, "rubber")
	_add_disc_x(kit, -half_width, r, false, segments, "rubber")
	if lod == 0:
		for side in [-1.0, 1.0]:
			_add_disc_x(kit, side * (half_width + 0.004), 0.165, side > 0.0, segments, "rim")
			_add_disc_x(kit, side * (half_width + 0.010), 0.060, side > 0.0, 6, "earl_mustard")
	return kit.build()


# --------------------------------------------------------------------- wings

static func _wing_section(x: float) -> Array:
	# Returns [z_leading, z_trailing, thickness, y_rise] interpolated at x.
	for i in range(WING_STATIONS.size() - 1):
		var a: Array = WING_STATIONS[i]
		var b: Array = WING_STATIONS[i + 1]
		if x >= float(a[0]) and x <= float(b[0]):
			var t := (x - float(a[0])) / (float(b[0]) - float(a[0]))
			return [lerpf(float(a[1]), float(b[1]), t), lerpf(float(a[2]), float(b[2]), t),
				lerpf(float(a[3]), float(b[3]), t), lerpf(float(a[4]), float(b[4]), t)]
	return [0.0, 0.0, 0.0, 0.0]


static func _wing_top_y(x: float) -> float:
	var s := _wing_section(x)
	return float(s[3]) + float(s[2]) * 0.5


static func _build_wing_mesh(lod: int, mats: Dictionary, mirror: bool) -> ArrayMesh:
	var kit := Kit.new(mats, mirror)
	var rows: Array = WING_STATIONS if lod == 0 else [WING_STATIONS[0], WING_STATIONS[2]]
	for i in range(rows.size() - 1):
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		var a_tf := Vector3(float(a[0]), float(a[4]) + float(a[3]) * 0.5, float(a[1]))
		var a_tr := Vector3(float(a[0]), float(a[4]) + float(a[3]) * 0.5, float(a[2]))
		var a_br := Vector3(float(a[0]), float(a[4]) - float(a[3]) * 0.5, float(a[2]))
		var a_bf := Vector3(float(a[0]), float(a[4]) - float(a[3]) * 0.5, float(a[1]))
		var b_tf := Vector3(float(b[0]), float(b[4]) + float(b[3]) * 0.5, float(b[1]))
		var b_tr := Vector3(float(b[0]), float(b[4]) + float(b[3]) * 0.5, float(b[2]))
		var b_br := Vector3(float(b[0]), float(b[4]) - float(b[3]) * 0.5, float(b[2]))
		var b_bf := Vector3(float(b[0]), float(b[4]) - float(b[3]) * 0.5, float(b[1]))
		kit.quad(a_tf, a_tr, b_tr, b_tf, "body_white")
		kit.quad(a_tf, b_tf, b_tr, a_tr, "body_shade")
		kit.quad(a_bf, b_bf, b_tf, a_tf, "earl_mustard")
		kit.quad(b_br, a_br, a_tr, b_tr, "body_shade")
		if i == 0:
			kit.quad(a_br, a_bf, a_tf, a_tr, "body_shade")
		if i == rows.size() - 2:
			kit.quad(b_bf, b_br, b_tr, b_tf, "earl_mustard")
	if lod == 0:
		# Mustard wing band across the top surface.
		var x0 := 1.08
		var x1 := 1.42
		var s0 := _wing_section(x0)
		var s1 := _wing_section(x1)
		var y0 := _wing_top_y(x0) + 0.004
		var y1 := _wing_top_y(x1) + 0.004
		kit.quad(Vector3(x0, y0, float(s0[0])), Vector3(x0, y0, float(s0[1])),
			Vector3(x1, y1, float(s1[1])), Vector3(x1, y1, float(s1[0])), "earl_mustard")
		# Motor pod, nose ring and pylon.
		_add_tube_z(kit, 1.01, -0.053, 0.08, 0.66, 0.085, 8, "body_shade", "ink")
		_add_tube_z(kit, 1.01, -0.053, 0.66, 0.76, 0.092, 8, "earl_mustard", "earl_mustard")
		kit.box(Vector3(0.95, -0.062, 0.16), Vector3(1.07, 0.030, 0.44), "body_shade")
		# Hinge collar at the roof edge.
		kit.box(Vector3(-0.035, -0.055, -0.30), Vector3(0.035, 0.055, 0.20), "ink")
	else:
		kit.box(Vector3(0.94, -0.115, 0.10), Vector3(1.08, 0.030, 0.72), "body_shade")
	return kit.build()


static func _build_aileron_mesh(lod: int, mats: Dictionary, mirror: bool) -> ArrayMesh:
	var kit := Kit.new(mats, mirror)
	if lod == 0:
		kit.box(Vector3(-0.55, -0.015, -0.12), Vector3(0.40, 0.015, 0.0), "body_white", "body_white", "body_shade", "body_shade", "earl_mustard")
		kit.box(Vector3(0.40, -0.017, -0.12), Vector3(0.55, 0.017, 0.0), "earl_mustard", "earl_mustard", "earl_mustard", "earl_mustard", "earl_mustard")
	else:
		kit.box(Vector3(-0.55, -0.015, -0.12), Vector3(0.55, 0.015, 0.0), "body_shade")
	return kit.build()


# -------------------------------------------------------- propellers and tail

static func _build_prop_mesh(lod: int, mats: Dictionary) -> ArrayMesh:
	var kit := Kit.new(mats)
	_add_tube_z(kit, 0.0, 0.0, -0.05, 0.06, 0.055, 8 if lod == 0 else 4, "metal", "earl_mustard")
	_add_tube_z(kit, 0.0, 0.0, 0.06, 0.13, 0.030, 6 if lod == 0 else 4, "earl_mustard", "earl_mustard")
	var blade_count := 3 if lod == 0 else 2
	var w := Vector3(0.0, 0.0, 1.0)
	for k in range(blade_count):
		var angle := TAU * float(k) / float(blade_count)
		var u := Vector3(cos(angle), sin(angle), 0.0)
		var v := Vector3(-sin(angle), cos(angle), 0.0)
		kit.oriented_box(Vector3.ZERO, u, v, w,
			Vector3(0.030, -0.045, -0.009), Vector3(0.200, 0.045, 0.009), "prop_blade")
		kit.oriented_box(Vector3.ZERO, u, v, w,
			Vector3(0.200, -0.047, -0.010), Vector3(0.235, 0.047, 0.010), "earl_mustard", "earl_mustard")
	return kit.build()


static func _build_elevator_mesh(lod: int, mats: Dictionary, mirror: bool) -> ArrayMesh:
	var kit := Kit.new(mats, mirror)
	# Pivot at the hinge line. Local x runs outboard, z runs aft.
	if lod != 0:
		kit.box(Vector3(0.0, -0.018, -0.14), Vector3(0.88, 0.018, 0.0), "body_shade")
		return kit.build()
	kit.box(Vector3(0.0, -0.018, -0.14), Vector3(0.75, 0.018, 0.0), "body_white", "body_white", "body_shade", "earl_mustard", "body_shade")
	kit.box(Vector3(0.75, -0.020, -0.14), Vector3(0.88, 0.020, 0.0), "earl_mustard")
	return kit.build()


static func _build_rudder_mesh(lod: int, mats: Dictionary) -> ArrayMesh:
	var kit := Kit.new(mats)
	if lod != 0:
		kit.box(Vector3(-0.018, 0.0, -0.12), Vector3(0.018, 0.88, 0.0), "body_shade")
		return kit.build()
	kit.box(Vector3(-0.018, 0.0, -0.12), Vector3(0.018, 0.80, 0.0), "body_white", "body_white", "body_white", "body_shade", "earl_mustard")
	kit.box(Vector3(-0.020, 0.80, -0.12), Vector3(0.020, 0.88, 0.0), "earl_mustard")
	return kit.build()


# ------------------------------------------------------------------ assembly

static func build() -> Node3D:
	_materials = {}
	var mats := _make_materials()
	var root := Node3D.new()
	root.name = "DrightSolarCar"
	root.set_meta("asset_id", ASSET_ID)
	root.set_meta("title", "Dright Solar Car (fictional)")
	root.set_meta("game", "First in Dright")
	root.set_meta("license", LICENSE)
	root.set_meta("units", "meters")
	root.set_meta("forward_axis", "+Z")
	root.set_meta("origin", "ground centre")
	root.set_meta("lod_switch_distance", LOD_SWITCH_DISTANCE)
	root.set_meta("declared_dimensions", DECLARED_DIMENSIONS)
	root.set_meta("regenerate", REGENERATE)

	# Static body, solar roof, livery and static tail parts.
	var body := Node3D.new()
	body.name = "Body"
	body.set_meta("part_role", "static_body")
	root.add_child(body)
	body.add_child(_mesh_instance("LOD0", _build_body_mesh(0, mats), true))
	body.add_child(_mesh_instance("LOD1", _build_body_mesh(1, mats), false))
	var ink: Color = PALETTE["ink"]
	var mustard_dark: Color = PALETTE["mustard_dark"]
	_label(body, "Brand_Side_L", "DRIGHT SUNCHASER", Vector3(-0.868, 0.82, -0.10), Vector3(0, -90, 0), 56, 0.0034, ink)
	_label(body, "Brand_Side_R", "DRIGHT SUNCHASER", Vector3(0.868, 0.82, -0.10), Vector3(0, 90, 0), 56, 0.0034, ink)
	_label(body, "Brand_Side_L_Sub", "PROTOTYPE 001  •  100% SOLAR*", Vector3(-0.848, 0.675, -0.10), Vector3(0, -90, 0), 26, 0.0028, ink)
	_label(body, "Brand_Side_R_Sub", "PROTOTYPE 001  •  100% SOLAR*", Vector3(0.848, 0.675, -0.10), Vector3(0, 90, 0), 26, 0.0028, ink)
	_label(body, "Brand_Rear", "OVERCONFIDENT", Vector3(0.0, 0.725, -2.036), Vector3(0, 180, 0), 34, 0.0030, ink)
	_label(body, "Brand_Rear_Sub", "PROTOTYPE 001", Vector3(0.0, 0.635, -2.036), Vector3(0, 180, 0), 24, 0.0028, mustard_dark)

	# Wheels: pivots at axle centres, spin around local X.
	var wheels := Node3D.new()
	wheels.name = "Wheels"
	root.add_child(wheels)
	var wheel_specs := [
		["Wheel_FL", Vector3(-0.80, WHEEL_RADIUS, 1.28)],
		["Wheel_FR", Vector3(0.80, WHEEL_RADIUS, 1.28)],
		["Wheel_RL", Vector3(-0.80, WHEEL_RADIUS, -1.26)],
		["Wheel_RR", Vector3(0.80, WHEEL_RADIUS, -1.26)],
	]
	for spec in wheel_specs:
		var pivot := _pivot(String(spec[0]), spec[1], "wheel", Vector3(1, 0, 0))
		pivot.set_meta("spin_axis", Vector3(1, 0, 0))
		pivot.add_child(_mesh_instance("LOD0", _build_wheel_mesh(0, mats), true))
		pivot.add_child(_mesh_instance("LOD1", _build_wheel_mesh(1, mats), false))
		wheels.add_child(pivot)

	# Fold-out wings: child pivots at the roof-edge hinge, fold around local Z.
	var wings := Node3D.new()
	wings.name = "Wings"
	root.add_child(wings)
	for side in [-1.0, 1.0]:
		var is_left: bool = float(side) < 0.0
		var wing_name := "Wing_L" if is_left else "Wing_R"
		var hinge := WING_HINGE_L if is_left else WING_HINGE_R
		var wing := _pivot(wing_name, hinge, "wing", Vector3(0, 0, 1))
		wing.set_meta("fold_axis", Vector3(0, 0, 1))
		wing.set_meta("fold_angle_deg", -80.0 if is_left else 80.0)
		wing.set_meta("neutral_state", "deployed")
		wing.add_child(_mesh_instance("LOD0", _build_wing_mesh(0, mats, is_left), true))
		wing.add_child(_mesh_instance("LOD1", _build_wing_mesh(1, mats, is_left), false))
		_label(wing, "Brand_Wing", "FIRST IN DRIGHT", Vector3(side * 1.40, _wing_top_y(1.40) + 0.024, -0.11),
			Vector3(-90, 0, side * rad_to_deg(atan2(0.12, 2.35))), 26, 0.0028, ink)
		var aileron := _pivot("Aileron_" + ("L" if is_left else "R"),
			Vector3(side * 1.60, 0.082, -0.40), "aileron", Vector3(1, 0, 0))
		aileron.set_meta("hinge_axis", Vector3(1, 0, 0))
		aileron.add_child(_mesh_instance("LOD0", _build_aileron_mesh(0, mats, is_left), true))
		aileron.add_child(_mesh_instance("LOD1", _build_aileron_mesh(1, mats, is_left), false))
		wing.add_child(aileron)
		var wing_prop := _pivot("Prop_Wing_" + ("L" if is_left else "R"),
			Vector3(side * 1.01, -0.053, 0.80), "propeller", Vector3(0, 0, 1))
		wing_prop.set_meta("spin_axis", Vector3(0, 0, 1))
		wing_prop.add_child(_mesh_instance("LOD0", _build_prop_mesh(0, mats), true))
		wing_prop.add_child(_mesh_instance("LOD1", _build_prop_mesh(1, mats), false))
		wing.add_child(wing_prop)
		wings.add_child(wing)

	# Electric propellers: pivots at spinner centres, spin around local Z.
	# Wing propellers are children of their wing pivot so they fold with it;
	# the two rear pusher propellers sit under the Propellers group.
	var propellers := Node3D.new()
	propellers.name = "Propellers"
	propellers.set_meta("part_role", "propeller_group")
	root.add_child(propellers)
	var rear_prop_specs := [
		["Prop_Rear_L", Vector3(-0.56, 1.06, -2.20)],
		["Prop_Rear_R", Vector3(0.56, 1.06, -2.20)],
	]
	for spec in rear_prop_specs:
		var pivot := _pivot(String(spec[0]), spec[1], "propeller", Vector3(0, 0, 1))
		pivot.set_meta("spin_axis", Vector3(0, 0, 1))
		pivot.add_child(_mesh_instance("LOD0", _build_prop_mesh(0, mats), true))
		pivot.add_child(_mesh_instance("LOD1", _build_prop_mesh(1, mats), false))
		propellers.add_child(pivot)

	# Elevators and rudder: separate control surfaces at the tail.
	var tail := Node3D.new()
	tail.name = "TailControls"
	tail.set_meta("part_role", "control_surface_group")
	root.add_child(tail)
	for side in [-1.0, 1.0]:
		var is_left: bool = float(side) < 0.0
		var elevator := _pivot("Elevator_" + ("L" if is_left else "R"),
			Vector3(side * 0.05, 1.855, -1.80), "elevator", Vector3(1, 0, 0))
		elevator.set_meta("hinge_axis", Vector3(1, 0, 0))
		elevator.add_child(_mesh_instance("LOD0", _build_elevator_mesh(0, mats, is_left), true))
		elevator.add_child(_mesh_instance("LOD1", _build_elevator_mesh(1, mats, is_left), false))
		tail.add_child(elevator)
	var rudder := _pivot("Rudder", Vector3(0.0, 1.02, -1.86), "rudder", Vector3(0, 1, 0))
	rudder.set_meta("hinge_axis", Vector3(0, 1, 0))
	rudder.add_child(_mesh_instance("LOD0", _build_rudder_mesh(0, mats), true))
	rudder.add_child(_mesh_instance("LOD1", _build_rudder_mesh(1, mats), false))
	tail.add_child(rudder)
	return root
