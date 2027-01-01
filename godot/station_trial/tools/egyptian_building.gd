extends "res://tools/civic_landmarks.gd"
## Virginia DHR 127-0087, 1969 NRHP / 1971 NHL elevations (1223 E Marshall St).
## Local X runs down Broad / long axis (31.1 m). Local Z is short axis (18.96 m).
## Preserves exact GIS footprint, placement, collision bounds, and neighbor clearance.

const OCHRE := "paint:#c7ac8d"
const SAND := "paint:#d9c6ab"
const RECESS := "paint:#8e755c"
const SEAM := "paint:#6b5744"
const VERDIGRIS := "paint:#466c61"
const IRON := "paint:#26292d"
const ROOF_DECK := "paint:#7d7b76"
const BATTER_SIDE := 0.36
const BATTER_END := 0.34
const WALL_BASE_Y := 0.86
const WALL_TOP_Y := 18.42


func build(site: Dictionary) -> Node3D:
	root = Node3D.new()
	root.name = "EgyptianBuilding"
	var a := Vector3(site.pts[0][0], site.y_avg, site.pts[0][1])
	var b := Vector3(site.pts[4][0], site.y_avg, site.pts[4][1])
	var axis := a.direction_to(b)
	var basis := Basis(axis, Vector3.UP, axis.cross(Vector3.UP))
	var base := Transform3D(basis, (a + b) * 0.5 + basis.z * 9.48)
	frame = base

	# Preserved granite ashlar plinth & foundation collider
	_b(ASH, 0, -0.85, 0, 31.25, 3.45, 19.2)
	_b(SAND, 0, 0.90, 0, 31.38, 0.14, 19.34)
	_solid(Vector3(0, -0.85, 0), Vector3(31.25, 3.45, 19.2))

	# Core mass (battered outer walls + preserved solid collision box)
	_batter_box(OCHRE, 0, WALL_BASE_Y, WALL_TOP_Y, 24.0, 18.96, 0.0, BATTER_SIDE)
	_solid(Vector3(0, 8.02, 0), Vector3(24.0, 21.12, 18.96))

	# Upper frieze / architrave band spanning full length under cornice
	_batter_box(OCHRE, 0, 16.92, WALL_TOP_Y, 31.1 - BATTER_END * 1.65, 18.96 - BATTER_SIDE * 1.65, BATTER_END * 0.35, BATTER_SIDE * 0.35)

	# Build 4 elevations
	for side in 4:
		var end := side % 2 == 1
		frame = _wall(base, side, 15.55 if end else 9.48)
		if end:
			_portico()
		else:
			for j in 6:
				_surround((j - 2.5) * 5.1, true)
			# Basement-level diamond-grilled well windows along central 4 bays
			for j in range(1, 5):
				_basement_window((j - 2.5) * 5.1)
		_cove(9.48 if end else 15.55)

	# Documented shallow hipped roof & low skylight housing (aerial photo reference)
	frame = base
	_roof()

	# Historic cast-iron fence with mummy/herm posts & granite obelisk gate piers
	# Positioned tightly inside the east court / north margin without blocking walks.
	_fence_east_court(base)
	_fence_north_margin(base)

	for key: String in boxes:
		bake_boxes(key, boxes[key])
	bake_triangles(triangles, false)
	bake_triangles(flat_triangles, true)

	for child in root.get_children():
		if child is MeshInstance3D:
			child.visibility_range_end = 450.0

	Finish.dress(root, materials, {
		OCHRE: Finish.cut_stone("c2a787"),
		SAND: Finish.cut_stone("d6c1a2"),
		RECESS: Finish.cut_stone("856d55"),
		IVORY: Finish.cut_stone("e2dac9"),
		ASH: Finish.cut_stone("9c968d"),
		ROOF_DECK: Finish.cut_stone("7d7b76"),
		WINDOW: Finish.glass("202b30", 0.19),
	})
	return root


## Trapezoidal battered solid with explicit quads for authentic Egyptian wall slope.
func _batter_box(key: String, cx: float, y0: float, y1: float, w0: float, d0: float, bw: float, bd: float, cz: float = 0.0) -> void:
	var hx0 := w0 * 0.5
	var hz0 := d0 * 0.5
	var hx1 := maxf(0.05, hx0 - bw)
	var hz1 := maxf(0.05, hz0 - bd)
	var p00 := Vector3(cx - hx0, y0, cz + hz0)
	var p10 := Vector3(cx + hx0, y0, cz + hz0)
	var p11 := Vector3(cx + hx0, y0, cz - hz0)
	var p01 := Vector3(cx - hx0, y0, cz - hz0)
	var q00 := Vector3(cx - hx1, y1, cz + hz1)
	var q10 := Vector3(cx + hx1, y1, cz + hz1)
	var q11 := Vector3(cx + hx1, y1, cz - hz1)
	var q01 := Vector3(cx - hx1, y1, cz - hz1)
	quad(p00, p10, q00, q10, key) # +Z
	quad(p11, p01, q11, q01, key) # -Z
	quad(p10, p11, q10, q11, key) # +X
	quad(p01, p00, q01, q00, key) # -X
	quad(q00, q10, q01, q11, key) # Top cap


func _roof() -> void:
	var hw := 15.55 + 0.35
	var hd := 9.48 + 0.35
	var y_eave := 20.16
	var y_ridge := 21.05
	var rx := 6.8
	# Shallow hipped roof planes
	var fl := Vector3(-hw, y_eave, hd)
	var fr := Vector3(hw, y_eave, hd)
	var br := Vector3(hw, y_eave, -hd)
	var bl := Vector3(-hw, y_eave, -hd)
	var rl := Vector3(-rx, y_ridge, 0.0)
	var rr := Vector3(rx, y_ridge, 0.0)
	quad(fl, fr, rl, rr, ROOF_DECK)
	quad(br, bl, rr, rl, ROOF_DECK)
	face([fr, br, rr], ROOF_DECK)
	face([bl, fl, rl], ROOF_DECK)
	# Subtle standing seam ridge cap & low central skylight monitor
	_b(SEAM, 0, y_ridge + 0.05, 0, rx * 2.0, 0.12, 0.24)
	_b(ROOF_DECK, 0, y_ridge + 0.22, 0, 5.2, 0.34, 3.6)
	_b(WINDOW, 0, y_ridge + 0.41, 0, 4.7, 0.08, 3.1)
	_b(VERDIGRIS, 0, y_ridge + 0.46, 0, 5.4, 0.08, 3.8)
	# Subtle perimeter flashing edge
	for s: float in [-1, 1]:
		_b(VERDIGRIS, 0, 20.32, s * (hd + 0.18), hw * 2.0 + 0.6, 0.09, 0.26)
		_b(VERDIGRIS, s * (hw + 0.18), 20.32, 0, 0.26, 0.09, hd * 2.0 + 0.6)


func _cove(half: float) -> void:
	var z_off := -BATTER_SIDE if half > 10.0 else -BATTER_END
	var span := half * 2.0
	# Continuous horizontal torus roll molding beneath cavetto
	_b(SAND, 0, 18.42, z_off + 0.10, span + 0.44, 0.24, 0.46)
	_b(SEAM, 0, 18.28, z_off + 0.06, span + 0.38, 0.07, 0.38)
	# Smooth concave cavetto cornice (10 segments)
	var segs := 10
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var z0 := z_off + 0.14 + 0.96 * t0 * t0 * t0
		var z1 := z_off + 0.14 + 0.96 * t1 * t1 * t1
		var p := Vector3(half + 0.22 + (z0 - z_off), 18.52 + t0 * 1.72, z0)
		var q := Vector3(half + 0.22 + (z1 - z_off), 18.52 + t1 * 1.72, z1)
		quad(Vector3(-p.x, p.y, p.z), p, Vector3(-q.x, q.y, q.z), q, OCHRE)
	# Flat coping cap + subtle verdigris drip edge
	_b(SEAM, 0, 20.31, z_off + 0.56, span + 2.4, 0.16, 1.18)
	_b(VERDIGRIS, 0, 20.39, z_off + 1.06, span + 2.46, 0.06, 0.18)
	_b(SAND, 0, 20.16, z_off - 1.1, span + 0.2, 0.18, 2.5)


func _portico() -> void:
	# Recessed portico shadow wall
	_b(RECESS, 0, 8.78, -3.47, 9.3, 16.2, 0.18)

	# Monumental central doorway with molded stone surround
	_b(SAND, 0, 2.66, -3.30, 3.04, 3.92, 0.30)
	_b(RECESS, 0, 2.52, -3.25, 2.46, 3.60, 0.22)
	_b(BRONZE, 0, 2.42, -3.22, 2.26, 3.40, 0.16)
	# Double door meeting stile & ornamental ironwork lattice grilles
	_b(IRON, 0, 2.42, -3.11, 0.09, 3.38, 0.06)
	for s: float in [-1, 1]:
		var dx := s * 0.56
		_b(IRON, dx, 2.42, -3.11, 0.86, 2.56, 0.04)
		for row in range(-2, 3):
			detail_rod(Vector3(dx - 0.38, 2.42 + row * 0.44, -3.08), Vector3(dx + 0.38, 2.42 + (row + 1) * 0.44, -3.08), IVORY, 0.022)
			detail_rod(Vector3(dx + 0.38, 2.42 + row * 0.44, -3.08), Vector3(dx - 0.38, 2.42 + (row + 1) * 0.44, -3.08), IVORY, 0.022)
	# Door transom grille & lintel cornice
	_b(SAND, 0, 4.24, -3.18, 3.16, 0.26, 0.42)
	_b(IRON, 0, 3.84, -3.12, 2.22, 0.44, 0.06)
	for j in range(-3, 4):
		_b(IVORY, j * 0.32, 3.84, -3.08, 0.032, 0.40, 0.04)
	_b(OCHRE, 0, 4.54, -3.16, 3.28, 0.38, 0.46)
	_b(VERDIGRIS, 0, 4.76, -3.08, 3.42, 0.09, 0.58)

	# Two flanking side doorways inside the portico (verified entrance closeup)
	for s: float in [-1, 1]:
		var sx := s * 3.18
		_b(SAND, sx, 2.32, -3.32, 1.56, 3.26, 0.22)
		_b(BRONZE, sx, 2.22, -3.26, 1.18, 2.94, 0.16)
		_b(IRON, sx, 2.75, -3.16, 0.92, 0.06, 0.05)
		_b(VERDIGRIS, sx, 3.98, -3.22, 1.72, 0.08, 0.34)

	# Two stacked diamond-paned windows above the main doorway
	_b(BRONZE, 0, 9.85, -3.28, 2.66, 8.6, 0.16)
	for wy: float in [7.25, 11.45]:
		_lattice(0, wy, -3.12)
	_b(RECESS, 0, 9.35, -3.18, 2.02, 1.12, 0.12)
	_b(OCHRE, 0, 9.35, -3.10, 1.76, 0.88, 0.08)

	# Hanging black iron lantern on vertical rod from portico soffit
	detail_rod(Vector3(0, 16.55, -1.78), Vector3(0, 5.85, -1.78), IRON, 0.036)
	_b(IRON, 0, 5.65, -1.78, 0.56, 0.14, 0.56)
	_b(WINDOW, 0, 5.25, -1.78, 0.44, 0.66, 0.44)
	_b(IRON, 0, 4.88, -1.78, 0.52, 0.12, 0.52)

	# Granite threshold slab & 5 preserved entrance steps with solid colliders
	_b(ASH, 0, 0.88, -1.80, 9.0, 0.16, 3.30)
	for j in 5:
		var step := Vector3(0, 0.78 - j * 0.164, 0.18 + j * 0.34)
		_b(ASH, 0, step.y, step.z, 8.64, 0.18, 0.38)
		_solid(step, Vector3(8.64, 0.18, 0.38))

	# Battered corner pylons, vertical torus corner rolls, end surrounds & palm columns
	for s: float in [-1, 1]:
		var px := 6.94 * s
		_batter_box(OCHRE, px, WALL_BASE_Y, 17.05, 5.08, 3.55, 0.36, 0.32, -1.775)
		_solid(Vector3(px, 8.83, -1.775), Vector3(5.08, 16.22, 3.55))
		# Vertical torus roll moldings framing pylon corners
		var roll_z := -0.02
		var outer_x := px + s * 2.50
		var inner_x := px - s * 2.50
		detail_rod(Vector3(outer_x, WALL_BASE_Y, roll_z), Vector3(outer_x - s * 0.18, WALL_TOP_Y - 0.12, roll_z - 0.16), SAND, 0.16)
		detail_rod(Vector3(inner_x, WALL_BASE_Y, roll_z), Vector3(inner_x + s * 0.18, WALL_TOP_Y - 0.12, roll_z - 0.16), SAND, 0.14)
		_surround(s * 6.94, false)
		_palm(1.65 * s)

	# Upgraded central winged sun disk on the portico architrave lintel
	_sun(0, 17.64, -0.04, 1.05)


func _palm(x: float) -> void:
	var p := Vector3(x, 0, -1.49)
	# Preserved cylinder collider
	var body := StaticBody3D.new()
	body.transform = frame.translated_local(p + Vector3.UP * 8.85)
	var collider := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 1.03
	cylinder.height = 16.0
	collider.shape = cylinder
	body.add_child(collider)
	root.add_child(body)

	# Plinth drum with incised chevron / lotus petal band
	_shaft(p + Vector3.UP * 1.33, 1.02, 0.96, 1.06, IVORY)
	for j in 16:
		var a0 := j * TAU / 16.0
		var a1 := (j + 0.5) * TAU / 16.0
		var a2 := (j + 1.0) * TAU / 16.0
		var v0 := Vector3(sin(a0), 0, cos(a0)) * 1.05
		var v1 := Vector3(sin(a1), 0, cos(a1)) * 1.08
		var v2 := Vector3(sin(a2), 0, cos(a2)) * 1.05
		detail_rod(p + v0 + Vector3.UP * 1.05, p + v1 + Vector3.UP * 2.15, RECESS, 0.042)
		detail_rod(p + v2 + Vector3.UP * 1.05, p + v1 + Vector3.UP * 2.15, IVORY, 0.036)

	# Core shaft tapered like bundled palm/papyrus reeds
	_shaft(p + Vector3.UP * 7.95, 12.3, 1.04, 0.84, OCHRE)

	# 3 lower + 3 upper astragal / torus binding rings
	for y: float in [3.05, 3.29, 3.53, 13.35, 13.59, 13.83]:
		var r := 1.13 if y < 4.0 else 0.955
		_shaft(p + Vector3.UP * y, 0.21, r, r, SAND)
		_shaft(p + Vector3.UP * (y - 0.105), 0.05, r * 0.96, r * 0.96, RECESS)

	# 16 tapered reed flutes + flared palm-frond capital ribs (ivory vs shadowed recess)
	for j in 16:
		var v := Vector3(sin(j * TAU / 16.0), 0, cos(j * TAU / 16.0))
		detail_rod(p + v * 1.046 + Vector3.UP * 3.63, p + v * 0.882 + Vector3.UP * 13.23, OCHRE, 0.090)
		for s: float in [-1, 1]:
			var prev := p + v * 0.87 + Vector3.UP * 13.95
			for k in range(1, 6):
				var t := float(k) / 5.0
				var q := p + v.rotated(Vector3.UP, s * t * 0.16) * (0.87 + 0.58 * t * t) + Vector3.UP * (13.95 + 2.33 * t)
				detail_rod(prev, q, IVORY if s > 0 else SAND, 0.068)
				prev = q

	# Bell drum behind fronds
	for j in 8:
		var t := float(j) / 8.0
		_shaft(p + Vector3.UP * (14.09 + 2.32 * t), 0.30, 0.85 + 0.55 * t * t, 0.85 + 0.55 * pow(t + 0.125, 2), RECESS)

	# Stepped abacus ring + patinated verdigris copper conical cap
	_shaft(p + Vector3.UP * 16.31, 0.14, 1.48, 1.48, SAND)
	_shaft(p + Vector3.UP * 16.64, 0.57, 1.41, 0.80, VERDIGRIS)


## Winged solar disk of Horus with paired flanking cobra uraei & tiered feathered wings.
func _sun(x: float, y: float, z: float, k: float) -> void:
	_disc(x, y, z + 0.05, 0.38 * k, SAND)
	_disc(x, y, z + 0.08, 0.25 * k, IVORY)
	for s: float in [-1, 1]:
		# Cobra uraeus flanking solar disk
		var u0 := Vector3(x + s * 0.34 * k, y + 0.02 * k, z + 0.06)
		var u1 := Vector3(x + s * 0.46 * k, y + 0.16 * k, z + 0.07)
		var u2 := Vector3(x + s * 0.42 * k, y + 0.29 * k, z + 0.08)
		detail_rod(u0, u1, RECESS, 0.055 * k)
		detail_rod(u1, u2, SAND, 0.060 * k)
		# Multi-tiered swept feathered wings
		for row in 3:
			var prev := Vector3(x + s * 0.34 * k, y + (row - 1) * 0.14 * k, z + 0.02)
			var wing_col := IVORY if row == 2 else (SAND if row == 1 else RECESS)
			for i in range(1, 9):
				var t := float(i) / 8.0
				var q := Vector3(
					x + s * (0.34 + t * (1.82 - row * 0.24)) * k,
					y + ((row - 1) * 0.14 + 0.62 * t * t - 0.27 * t) * k,
					z + 0.02
				)
				detail_rod(prev, q, wing_col, 0.080 * k)
				prev = q


func _surround(x: float, windows: bool) -> void:
	_b(RECESS, x, 8.6, 0.05, 2.46, 13.7, 0.17)
	_b(OCHRE, x, 8.6, 0.15, 2.24, 13.42, 0.15)
	for s: float in [-1, 1]:
		# Battered pylon jambs framing each window/recess stack
		detail_rod(Vector3(x + s * 1.84, 0.94, 0.28), Vector3(x + s * 1.50, 15.97, 0.12), OCHRE, 0.62)
		_b(SAND, x + s * 1.24, 8.68, 0.25, 0.16, 13.87, 0.36)
	_b(SAND, x, 15.52, 0.20, 2.76, 0.23, 0.46)
	_b(OCHRE, x, 15.93, 0.26, 3.84, 0.62, 0.60)
	_b(SAND, x, 16.29, 0.35, 3.98, 0.16, 0.82)
	_b(OCHRE, x, 16.81, 0.33, 3.94, 0.90, 0.70)
	# Patinated verdigris copper cap atop each mini-cornice
	_b(VERDIGRIS, x, 17.33, 0.52, 4.18, 0.14, 1.06)
	_sun(x, 16.76, 0.72, 0.68)
	if windows:
		for j in 3:
			_lattice(x, 4.26 + 4.65 * j, 0.26)
		for y: float in [6.58, 11.23]:
			_b(RECESS, x, y, 0.22, 1.93, 1.45, 0.15)
			_b(OCHRE, x, y, 0.31, 1.72, 1.23, 0.10)


func _basement_window(x: float) -> void:
	_b(ASH, x, 0.42, 0.08, 1.86, 0.78, 0.18)
	_b(WINDOW, x, 0.42, 0.14, 1.56, 0.56, 0.08)
	for i in range(-2, 3):
		detail_rod(Vector3(x + i * 0.28, 0.18, 0.20), Vector3(x + i * 0.28 + 0.16, 0.66, 0.20), IRON, 0.022)
		detail_rod(Vector3(x + i * 0.28 + 0.16, 0.18, 0.20), Vector3(x + i * 0.28, 0.66, 0.20), IRON, 0.022)


func _lattice(x: float, y: float, z: float) -> void:
	_b(WINDOW, x, y, z, 1.94, 2.77, 0.13)
	for s: float in [-1, 1]:
		_b(IVORY, x + s * 0.99, y, z + 0.09, 0.09, 2.86, 0.17)
		for i in range(-5, 6):
			var dx := i * 0.39
			var lo := maxf(-1.38, (-0.96 - dx) * 2.0)
			var hi := minf(1.38, (0.96 - dx) * 2.0)
			if hi > lo:
				detail_rod(Vector3(x + s * (dx + lo / 2.0), y + lo, z + 0.11), Vector3(x + s * (dx + hi / 2.0), y + hi, z + 0.11), IVORY, 0.032)
	for dy: float in [-1.38, 0.0, 1.38]:
		_b(IVORY, x, y + dy, z + 0.10, 2.05, 0.082, 0.14)


## Stylized cast-iron mummy/herm fence post (R. W. Barnes, Richmond, 1845).
func _herm_post(x: float, z: float) -> void:
	_b(IRON, x, 0.50, z, 0.16, 0.26, 0.16)
	_batter_box(IRON, x, 0.63, 1.62, 0.14, 0.14, 0.025, 0.025, z)
	_b(IRON, x, 1.72, z, 0.22, 0.22, 0.16)
	_shaft(Vector3(x, 1.95, z), 0.22, 0.09, 0.07, IRON)


func _obelisk_pier(x: float, z: float) -> void:
	# Deep granite skirt (-2.4 m) seats pier cleanly onto sloped East court terrain
	_b(ASH, x, -0.84, z, 0.88, 3.12, 0.88)
	_b(SAND, x, 0.76, z, 0.76, 0.10, 0.76)
	_batter_box(ASH, x, 0.81, 2.48, 0.66, 0.66, 0.16, 0.16, z)
	# Pyramidion cap
	var apex := Vector3(x, 2.92, z)
	var r := 0.17
	var c0 := Vector3(x - r, 2.48, z + r)
	var c1 := Vector3(x + r, 2.48, z + r)
	var c2 := Vector3(x + r, 2.48, z - r)
	var c3 := Vector3(x - r, 2.48, z - r)
	face([c0, c1, apex], ASH)
	face([c1, c2, apex], ASH)
	face([c2, c3, apex], ASH)
	face([c3, c0, apex], ASH)


func _fence_panel(x0: float, z0: float, x1: float, z1: float) -> void:
	var p0 := Vector3(x0, 0, z0)
	var p1 := Vector3(x1, 0, z1)
	var length := p0.distance_to(p1)
	var segs := maxi(2, int(round(length / 0.48)))
	# Top & bottom horizontal rails
	detail_rod(p0 + Vector3.UP * 1.54, p1 + Vector3.UP * 1.54, IRON, 0.032)
	detail_rod(p0 + Vector3.UP * 0.56, p1 + Vector3.UP * 0.56, IRON, 0.032)
	# Diamond lattice bars
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var a := p0.lerp(p1, t0)
		var b := p0.lerp(p1, t1)
		detail_rod(a + Vector3.UP * 0.56, b + Vector3.UP * 1.54, IRON, 0.018)
		detail_rod(b + Vector3.UP * 0.56, a + Vector3.UP * 1.54, IRON, 0.018)


## East front court fence segment with central pedestrian opening between granite obelisks.
func _fence_east_court(base: Transform3D) -> void:
	frame = base
	var fx := 18.2
	for s: float in [-1, 1]:
		var z_inner := s * 2.85
		var z_outer := s * 9.40
		# Deep granite curb skirt seats flush into the sloped East court ground (y ~ 36.48 vs 38.55)
		_b(ASH, fx, -0.98, (z_inner + z_outer) * 0.5, 0.36, 2.84, absf(z_outer - z_inner))
		_obelisk_pier(fx, z_inner)
		_fence_panel(fx, z_inner + s * 0.44, fx, z_outer)
		for k in [0.45, 0.72, 1.0]:
			_herm_post(fx, lerpf(z_inner + s * 0.44, z_outer, k))


## North margin fence segment aligning with the Marshall St lawn edge.
func _fence_north_margin(base: Transform3D) -> void:
	frame = base
	var fz := -11.35
	# Extended curb skirt (-0.8 m) seats cleanly into sloped E Marshall St margin (y ~ 38.28 vs 38.55)
	_b(ASH, 0.0, -0.18, fz, 31.2, 1.24, 0.36)
	var posts := 9
	for i in posts:
		var px := lerpf(-15.4, 15.4, float(i) / float(posts - 1))
		_herm_post(px, fz)
		if i < posts - 1:
			var nx := lerpf(-15.4, 15.4, float(i + 1) / float(posts - 1))
			_fence_panel(px, fz, nx, fz)
