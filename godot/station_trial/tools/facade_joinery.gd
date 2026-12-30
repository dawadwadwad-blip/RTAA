extends RefCounted
## Photo-specific joinery. The facade skin stops at the aperture, leaving a
## reveal in front of the recessed sash and the retained collision shell.

static func build(bake: RefCounted, length: float, bottom: float, top: float,
		finish: String, trim: String, openings: Array, profile: Dictionary) -> void:
	var apertures: Array[Dictionary] = []
	var cuts := PackedFloat32Array([bottom, top])
	for entry: Dictionary in openings:
		var bounds: Dictionary = entry.bounds_fraction
		var width := length * float(bounds.width)
		var left := length * (float(bounds.left) - 0.5)
		var sill := lerpf(bottom, top, float(bounds.bottom))
		var head := sill + (top - bottom) * float(bounds.height)
		var arch := width * float(entry.get("arch_rise_fraction", 0.0))
		if width <= 0.1 or head + arch >= top or sill < bottom:
			continue
		var aperture := {"x": left + width * 0.5, "w": width, "sill": sill, "head": head, "arch": arch}
		apertures.append(aperture)
		cuts.append(sill)
		cuts.append(head)
		if arch > 0:
			for step in range(1, 10):
				cuts.append(head + arch * step / 9.0)
		make_opening(bake, aperture, entry, finish, trim, profile)
	apertures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.x < b.x)
	var lap := float(profile.get("siding_pitch_m", 0.0))
	if lap > 0.0:
		for course in range(1, ceili((top - bottom) / lap)):
			cuts.append(bottom + course * lap)
	cuts.sort()
	for j in range(cuts.size() - 1):
		var low := cuts[j]
		var high := cuts[j + 1]
		if high - low < 0.0001:
			continue
		var left_low := -length * 0.5
		var left_high := left_low
		var low_depth := .052
		var high_depth := .052
		if lap > 0.0:
			var course_base := bottom + floorf(((low + high) * .5 - bottom) / lap) * lap
			low_depth = lerpf(.073, .044, (low - course_base) / lap)
			high_depth = lerpf(.073, .044, (high - course_base) / lap)
		var depths := Vector2(low_depth, high_depth)
		for a: Dictionary in apertures:
			var middle := (low + high) * 0.5
			if middle < float(a.sill) or middle > float(a.head) + float(a.arch):
				continue
			var low_edge := half_at(a, low)
			var high_edge := half_at(a, high)
			skin_quad(bake, left_low, float(a.x) - low_edge, left_high, float(a.x) - high_edge, low, high, finish, depths)
			left_low = float(a.x) + low_edge
			left_high = float(a.x) + high_edge
		skin_quad(bake, left_low, length * 0.5, left_high, length * 0.5, low, high, finish, depths)


static func half_at(a: Dictionary, y: float) -> float:
	var fraction := clampf((y - float(a.head)) / maxf(0.0001, float(a.arch)), 0.0, 1.0)
	return float(a.w) * 0.5 * sqrt(1.0 - fraction * fraction)


static func skin_quad(bake: RefCounted, a: float, b: float, c: float, d: float,
		low: float, high: float, finish: String, depths: Vector2) -> void:
	if b >= a and d >= c:
		if not is_equal_approx(depths.x, depths.y):
			bake.quad(Vector3(a, low, .033), Vector3(b, low, .033),
				Vector3(c, high, .033), Vector3(d, high, .033), finish)
		bake.quad(Vector3(a, low, depths.x), Vector3(b, low, depths.x),
			Vector3(c, high, depths.y), Vector3(d, high, depths.y), finish)


static func make_opening(bake: RefCounted, a: Dictionary, entry: Dictionary,
		wall_finish: String, trim: String, profile: Dictionary) -> void:
	var x: float = a.x
	var width: float = a.w
	var sill: float = a.sill
	var head: float = a.head
	var rise: float = a.arch
	var height := head - sill
	var reveal := -float(profile.get("reveal_m", 0.13))
	var frame_width := 0.047 if width < 0.8 else 0.058
	var left := x - width * 0.5
	var right := x + width * 0.5
	var trim_size := float(profile.get("casing_m", 0.072))
	var side_trim := "paint:" + str(profile.get("casing_shade", "#bcb5a2"))
	var door: bool = entry.kind == "door"
	for side: float in [-1.0, 1.0]:
		var edge := x + side * width * 0.5
		var z_a := 0.052 if side < 0 else reveal
		var z_b := reveal if side < 0 else 0.052
		bake.quad(Vector3(edge, sill, z_a), Vector3(edge, sill, z_b),
			Vector3(edge, head, z_a), Vector3(edge, head, z_b), wall_finish)
		bake.box(side_trim, Vector3(edge + side * trim_size * 0.30, (sill + head) * 0.5, 0.076),
			Vector3(trim_size * 0.82, height + 0.06, 0.062))
		bake.box(trim, Vector3(edge + side * trim_size * 0.53, (sill + head) * 0.5, 0.104),
			Vector3(trim_size * 0.31, height + 0.022, 0.036))
	bake.box(trim, Vector3(x, sill - 0.024, 0.027), Vector3(width + 0.11, 0.061, 0.255))
	bake.box(side_trim, Vector3(x, sill - 0.065, 0.088), Vector3(width + 0.067, 0.040, 0.102))

	if rise <= 0.0:
		bake.box(trim, Vector3(x, head + 0.023, 0.021), Vector3(width + trim_size, 0.074, 0.24))
		if entry.get("hood", false):
			bake.box(side_trim, Vector3(x, head + 0.092, 0.078), Vector3(width + .16, 0.082, 0.155))
			bake.box(trim, Vector3(x, head + 0.136, 0.111), Vector3(width + .23, 0.041, 0.196))
	else:
		arch_head(bake, x, head, width, rise, reveal, trim, wall_finish)

	bake.box(trim, Vector3(x, sill + height * 0.5, reveal - 0.053), Vector3(width, height, 0.047))
	var rail := sill + height * (1.0 - float(entry.get("transom_fraction", 0.30)) if door else 0.51)
	if door:
		var leaf := "paint:" + str(entry.get("leaf", "#675545"))
		bake.box(leaf, Vector3(x, (sill + rail) * 0.5, reveal - 0.018),
			Vector3(width - 0.065, rail - sill, 0.055))
		var leaves := 2 if entry.get("double_leaf", false) else 1
		var leaf_width := (width - 0.10) / leaves
		for n in leaves:
			var leaf_x := left + 0.05 + leaf_width * (n + 0.5)
			var glass_y := lerpf(sill, rail, 0.68)
			bake.box("dark_store_glass", Vector3(leaf_x, glass_y, reveal + 0.018),
				Vector3(leaf_width - 0.095, (rail - sill) * 0.465, 0.023))
			bake.box("paint:#493d35", Vector3(leaf_x, lerpf(sill, rail, 0.22), reveal + 0.016),
				Vector3(leaf_width - 0.095, (rail - sill) * 0.25, 0.018))
		bake.box("sash_glass", Vector3(x, (rail + head) * 0.5, reveal),
			Vector3(width - 2.0 * frame_width, head - rail - 0.068, 0.019))
		bake.box(trim, Vector3(x, rail, reveal + 0.017), Vector3(width, 0.046, 0.055))
		bake.box("industrial_stone", Vector3(right - 0.115, sill + 0.97, reveal + 0.059),
			Vector3(0.024, 0.117, 0.06))
		return

	glaze_row(bake, left, right, sill + .049, rail, reveal, trim, frame_width, int(entry.get("lights", 1)),
		"sash_reflection_low")
	glaze_row(bake, left, right, rail, head - .032, reveal, trim, frame_width, int(entry.get("lights", 1)),
		"sash_reflection_high")
	bake.box(trim, Vector3(x, rail, reveal + 0.023), Vector3(width, 0.048, 0.063))
	if entry.get("crossbars", false):
		for y: float in [(sill + rail) * 0.5, (rail + head) * 0.5]:
			bake.box(trim, Vector3(x, y, reveal + .019), Vector3(width - 2.0 * frame_width, .026, .035))


static func glaze_row(bake: RefCounted, left: float, right: float, low: float, high: float, z: float,
		trim: String, casing: float, lights: int, glass: String) -> void:
	var width := right - left - casing * 2
	var center := (left + right) * 0.5
	var height := high - low
	bake.box(glass, Vector3(center, (low + high) * 0.5, z), Vector3(width, maxf(.025, height - 0.022), 0.024))
	for n in range(1, lights):
		var x := left + casing + width * float(n) / lights
		bake.box(trim, Vector3(x, (low + high) * 0.5, z + .019), Vector3(.027, height, .032))


static func arch_head(bake: RefCounted, x: float, head: float, width: float, rise: float,
		z: float, trim: String, wall: String) -> void:
	var radius := width * 0.5
	var joint := Vector3(x, head, z)
	for n in range(9):
		var theta_a := PI - PI * n / 9.0
		var theta_b := PI - PI * (n + 1) / 9.0
		var a := Vector3(x + cos(theta_a) * radius, head + sin(theta_a) * rise, z)
		var b := Vector3(x + cos(theta_b) * radius, head + sin(theta_b) * rise, z)
		bake.face([joint, a, b], "sash_reflection_high")
		bake.quad(a, b, Vector3(a.x, a.y, 0.052), Vector3(b.x, b.y, 0.052), wall)
		bake.detail_rod(a + Vector3.BACK * (0.091 - z), b + Vector3.BACK * (0.091 - z), trim, .083)
		bake.detail_rod(a + Vector3.BACK * .027, b + Vector3.BACK * .027, trim, .041)
	for phi: float in [PI * 0.29, PI * .5, PI * .71]:
		var end := Vector3(x + cos(phi) * radius, head + sin(phi) * rise, z + .018)
		bake.detail_rod(joint + Vector3.BACK * .019, end, trim, .024)
	bake.box(trim, Vector3(x, head, z + .02), Vector3(width, .045, .051))
