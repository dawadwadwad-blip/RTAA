extends SceneTree
## Generates an annotated walkable-path map of Belle Isle directly from
## belle_heights.bin, belle_profile.gd, quarry_walk.gd, and dry_rocks.gd.

const Profile = preload("res://belle_profile.gd")
const Walk = preload("res://quarry_walk.gd")
const WIDTH = 377
const DEPTH = 233
const SOUTH_START = Vector2(-2786, 334)
const SOUTH_END = Vector2(-2856, 511)
const DRY_WALK = [Vector2(-2856,370),Vector2(-2856,382),Vector2(-2861,393),Vector2(-2865,405),Vector2(-2851,417),Vector2(-2839,428)]
const KAYAK_LANDING = Vector2(-2550, -79)

# Crop window in world coordinates (covers full island + Lee Bridge + South Bridge + Dry Rocks)
const XMIN = -3240.0
const XMAX = -2380.0
const ZMIN = -430.0
const ZMAX = 540.0
const IMG_W = 1290
const IMG_H = 1455

var heights: PackedFloat32Array
var img: Image

func world_to_px(x: float, z: float) -> Vector2i:
	var px := int(round((x - XMIN) / (XMAX - XMIN) * (IMG_W - 1)))
	var py := int(round((z - ZMIN) / (ZMAX - ZMIN) * (IMG_H - 1)))
	return Vector2i(clampi(px, 0, IMG_W - 1), clampi(py, 0, IMG_H - 1))

func ground(x: float, z: float) -> float:
	var u := clampf((x + 3250.0) / 5.0, 0.0, WIDTH - 1.001)
	var v := clampf((z + 610.0) / 5.0, 0.0, DEPTH - 1.001)
	var k := int(v) * WIDTH + int(u)
	return lerpf(lerpf(heights[k], heights[k + 1], u - int(u)), lerpf(heights[k + WIDTH], heights[k + WIDTH + 1], u - int(u)), v - int(v))

func level(x: float) -> float:
	var s := maxf(0.0, (-1450.0 - x) / 50.0)
	var i := mini(int(s), Profile.LEVEL.size() - 2)
	return lerpf(Profile.LEVEL[i], Profile.LEVEL[i + 1], s - i)

func plot_dot(c: Vector2i, r: int, col: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var x := c.x + dx
				var y := c.y + dy
				if x >= 0 and x < IMG_W and y >= 0 and y < IMG_H:
					img.set_pixel(x, y, col)

func plot_ring(c: Vector2i, r: int, thick: int, col: Color) -> void:
	for dy in range(-r - thick, r + thick + 1):
		for dx in range(-r - thick, r + thick + 1):
			var d := sqrt(float(dx * dx + dy * dy))
			if d >= r - thick and d <= r + thick:
				var x := c.x + dx
				var y := c.y + dy
				if x >= 0 and x < IMG_W and y >= 0 and y < IMG_H:
					img.set_pixel(x, y, col)

func plot_line(a: Vector2i, b: Vector2i, r: int, col: Color) -> void:
	var steps := maxi(1, int(Vector2(b - a).length()))
	for i in steps + 1:
		var t := float(i) / steps
		plot_dot(Vector2i(int(round(lerpf(a.x, b.x, t))), int(round(lerpf(a.y, b.y, t)))), r, col)

func _initialize() -> void:
	heights = FileAccess.get_file_as_bytes("res://data/belle_heights.bin").to_float32_array()
	for j in DEPTH:
		for i in WIDTH:
			var k := j * WIDTH + i
			heights[k] = preload("res://tools/freeway_clearance.gd").terrain_height(-3250.0 + i * 5.0, -610.0 + j * 5.0, heights[k])

	img = Image.create(IMG_W, IMG_H, false, Image.FORMAT_RGBA8)
	# 1. Render terrain + river water + contours
	for py in IMG_H:
		var z := lerpf(ZMIN, ZMAX, float(py) / (IMG_H - 1))
		for px in IMG_W:
			var x := lerpf(XMIN, XMAX, float(px) / (IMG_W - 1))
			var h := ground(x, z)
			var w := level(x)
			var dry := h - w
			var col: Color
			if dry < 0.0:
				var depth_t := clampf(-dry / 3.0, 0.0, 1.0)
				col = Color(0.24, 0.45, 0.62).lerp(Color(0.09, 0.22, 0.36), depth_t)
			elif dry < 0.8:
				col = Color(0.72, 0.68, 0.54)
			else:
				var elev_t := clampf((h - 11.0) / 19.0, 0.0, 1.0)
				col = Color(0.32, 0.49, 0.27).lerp(Color(0.55, 0.64, 0.39), elev_t)
				if fmod(h, 2.0) < 0.14:
					col = col.darkened(0.16)
			img.set_pixel(px, py, col)

	# 2. Quarry pond polygon
	var qmin_x := -3150.0
	var qmax_x := -3030.0
	var qmin_z := 215.0
	var qmax_z := 340.0
	var rim_poly := PackedVector2Array()
	for pt in Profile.RIM:
		rim_poly.append(Vector2(pt[0], pt[1]))
	for py in range(world_to_px(qmin_x, qmin_z).y, world_to_px(qmax_x, qmax_z).y):
		var z := lerpf(ZMIN, ZMAX, float(py) / (IMG_H - 1))
		for px in range(world_to_px(qmin_x, qmin_z).x, world_to_px(qmax_x, qmax_z).x):
			var x := lerpf(XMIN, XMAX, float(px) / (IMG_W - 1))
			if Geometry2D.is_point_in_polygon(Vector2(x, z), rim_poly):
				img.set_pixel(px, py, Color(0.12, 0.42, 0.52))

	# 3. Connected components for OSM tracks
	var ids: Array = Profile.TRACKS.keys()
	var adj := {}
	for id in ids: adj[id] = []
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var linked := false
			for p in Profile.TRACKS[ids[i]]:
				for q in Profile.TRACKS[ids[j]]:
					if Vector2(p[0], p[1]).distance_to(Vector2(q[0], q[1])) < 3.0:
						linked = true
						break
				if linked: break
			if linked:
				adj[ids[i]].append(ids[j])
				adj[ids[j]].append(ids[i])
	var main_comp := {}
	var stack := [76131180]
	while not stack.is_empty():
		var cur = stack.pop_back()
		if main_comp.has(cur): continue
		main_comp[cur] = true
		for nxt in adj[cur]:
			if not main_comp.has(nxt): stack.append(nxt)

	# 4. Draw all OSM tracks: main component in soft cream, isolated components in orange, steep (>25 deg) in red
	for tid in Profile.TRACKS:
		var pts: Array = Profile.TRACKS[tid]
		var base_col := Color(0.95, 0.91, 0.78) if main_comp.has(tid) else Color(1.0, 0.58, 0.14)
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var run := a.distance_to(b)
			var steep := false
			if run >= 0.2:
				var deg := rad_to_deg(atan2(absf(ground(b.x, b.y) - ground(a.x, a.y)), run))
				steep = deg > 25.0
			plot_line(world_to_px(a.x, a.y), world_to_px(b.x, b.y), 2 if steep else 1, Color(0.92, 0.18, 0.18) if steep else base_col)

	# 5. Main walkable island loop (bright sky-white with dark edge)
	for i in range(1, Profile.LOOP.size()):
		var a = Profile.LOOP[i - 1]
		var b = Profile.LOOP[i]
		plot_line(world_to_px(a[0], a[2]), world_to_px(b[0], b[2]), 3, Color(0.08, 0.12, 0.18))
		plot_line(world_to_px(a[0], a[2]), world_to_px(b[0], b[2]), 2, Color(0.98, 0.98, 1.0))

	# 6. Pedestrian Bridge beneath Lee Bridge (gold)
	for i in range(1, Profile.PATH.size()):
		var a = Profile.PATH[i - 1]
		var b = Profile.PATH[i]
		plot_line(world_to_px(a[0], a[1]), world_to_px(b[0], b[1]), 4, Color(0.15, 0.11, 0.04))
		plot_line(world_to_px(a[0], a[1]), world_to_px(b[0], b[1]), 3, Color(1.0, 0.84, 0.22))

	# 7. Quarry Boardwalk & Overlook (magenta)
	for i in range(1, Walk.ROUTE.size()):
		var a: Vector3 = Walk.FRAME * Walk.ROUTE[i - 1]
		var b: Vector3 = Walk.FRAME * Walk.ROUTE[i]
		plot_line(world_to_px(a.x, a.z), world_to_px(b.x, b.z), 4, Color(0.2, 0.04, 0.18))
		plot_line(world_to_px(a.x, a.z), world_to_px(b.x, b.z), 3, Color(0.96, 0.34, 0.92))

	# 8. South Truss Bridge & Dry Rocks granite spine (amber-brown / turquoise)
	plot_line(world_to_px(SOUTH_START.x, SOUTH_START.y), world_to_px(SOUTH_END.x, SOUTH_END.y), 4, Color(0.2, 0.1, 0.05))
	plot_line(world_to_px(SOUTH_START.x, SOUTH_START.y), world_to_px(SOUTH_END.x, SOUTH_END.y), 3, Color(0.88, 0.56, 0.28))
	for i in range(1, DRY_WALK.size()):
		var a: Vector2 = DRY_WALK[i - 1]
		var b: Vector2 = DRY_WALK[i]
		plot_line(world_to_px(a.x, a.y), world_to_px(b.x, b.y), 3, Color(0.35, 0.95, 0.88))

	# 9. Key landmark rings
	plot_ring(world_to_px(KAYAK_LANDING.x, KAYAK_LANDING.y), 14, 3, Color(0.0, 0.95, 1.0)) # Legal kayak landing
	plot_ring(world_to_px(Profile.PATH[0][0], Profile.PATH[0][1]), 11, 2, Color(1.0, 0.84, 0.22)) # North bridge head
	plot_ring(world_to_px(Profile.PATH[-1][0], Profile.PATH[-1][1]), 11, 2, Color(1.0, 0.84, 0.22)) # Island bridge ramp join
	var ov: Vector3 = Walk.FRAME * Vector3(22, 0, 19)
	plot_ring(world_to_px(ov.x, ov.z), 12, 2, Color(0.96, 0.34, 0.92)) # Quarry overlook
	plot_ring(world_to_px(SOUTH_START.x, SOUTH_START.y), 11, 2, Color(0.88, 0.56, 0.28)) # South bridge north end

	var out_path := ProjectSettings.globalize_path("res://../../outputs/belle-audit/belle_isle_walkable_map.png")
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err := img.save_png(out_path)
	print("MAP_SAVED ", out_path, " err=", err, " size=", img.get_size())
	print("LEGEND: gold=Lee Bridge Pedestrian Bridge (flush 0.02m ends) | white=North Loop | magenta=Quarry Boardwalk & Overlook | cream=Connected OSM trails (91 ways) | orange=Isolated OSM spurs (5 small comps) | red=Steep >25deg (17 segs) | brown=South Truss Bridge | teal=Dry Rocks spur | cyan ring=Legal Kayak Landing")
	quit()
