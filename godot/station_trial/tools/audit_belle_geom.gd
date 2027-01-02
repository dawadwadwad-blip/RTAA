extends SceneTree
## Fast geometric audit of Belle Isle heights, boardwalk, bridges, and OSM trail graph.
## Runs in <1s without booting the full cooked city.

const Profile = preload("res://belle_profile.gd")
const Walk = preload("res://quarry_walk.gd")
const WIDTH = 377
const DEPTH = 233
const HEIGHTS = [15.02,17.86,18.19,20.17,20.75,20.84,20.76,20.46,20.12,19.44,19.13,19.11,19.36,17.87,16.19,15.77,12.93]
const SOUTH_START = Vector3(-2786, 14.29, 334)
const SOUTH_END = Vector3(-2856, 17.43, 511)
const DRY_WALK = [Vector2(-2856,370),Vector2(-2856,382),Vector2(-2861,393),Vector2(-2865,405),Vector2(-2851,417),Vector2(-2839,428)]

var heights: PackedFloat32Array

func ground(x: float, z: float) -> float:
	var u := clampf((x + 3250.0) / 5.0, 0.0, WIDTH - 1.001)
	var v := clampf((z + 610.0) / 5.0, 0.0, DEPTH - 1.001)
	var k := int(v) * WIDTH + int(u)
	return lerpf(lerpf(heights[k], heights[k + 1], u - int(u)), lerpf(heights[k + WIDTH], heights[k + WIDTH + 1], u - int(u)), v - int(v))

func level(x: float) -> float:
	var s := maxf(0.0, (-1450.0 - x) / 50.0)
	var i := mini(int(s), Profile.LEVEL.size() - 2)
	return lerpf(Profile.LEVEL[i], Profile.LEVEL[i + 1], s - i)

func _initialize() -> void:
	heights = FileAccess.get_file_as_bytes("res://data/belle_heights.bin").to_float32_array()
	for j in DEPTH:
		for i in WIDTH:
			var k := j * WIDTH + i
			heights[k] = preload("res://tools/freeway_clearance.gd").terrain_height(-3250.0 + i * 5.0, -610.0 + j * 5.0, heights[k])

	print("=== 1. PEDESTRIAN BRIDGE (UNDER LEE BRIDGE) ENDPOINTS ===")
	for idx in [0, 1, 2, 3, 4, 13, 14, 15, 16]:
		var x: float = Profile.PATH[idx][0]
		var z: float = Profile.PATH[idx][1]
		var g := ground(x, z)
		print("  PATH[%2d] (%.2f, %.2f) deck=%.2f ground=%.2f diff=%+.2fm water=%.2f" % [idx, x, z, HEIGHTS[idx], g, HEIGHTS[idx] - g, level(x)])

	var last_p := Vector3(Profile.PATH[-1][0], HEIGHTS[-1], Profile.PATH[-1][1])
	var first_l := Vector3(Profile.LOOP[0][0], Profile.LOOP[0][1], Profile.LOOP[0][2])
	print("  JOIN PATH[-1] %s vs LOOP[0] %s  dy=%+.2fm dist=%.2fm" % [last_p, first_l, last_p.y - first_l.y, last_p.distance_to(first_l)])

	print("\n=== 2. LOOP vs TERRAIN HEIGHTS ===")
	var max_abs := 0.0
	var max_info := ""
	for i in Profile.LOOP.size():
		var pt = Profile.LOOP[i]
		var g := ground(pt[0], pt[2])
		var d: float = pt[1] - g
		if absf(d) > max_abs:
			max_abs = absf(d)
			max_info = "LOOP[%d] (%.1f, %.1f) loop_y=%.2f ground=%.2f diff=%+.2fm" % [i, pt[0], pt[2], pt[1], g, d]
		if absf(d) > 0.35 or i == 0 or i == Profile.LOOP.size() - 1:
			print("  LOOP[%2d] (%.1f, %.1f) loop_y=%.2f ground=%.2f diff=%+.2fm" % [i, pt[0], pt[2], pt[1], g, d])
	print("  MAX diff: ", max_info)

	print("\n=== 3. QUARRY BOARDWALK (QuarryWalk) ENDPOINTS & SUPPORTS ===")
	var checks := [
		["West entry (0,0,0)", Vector3(0, 0, 0)],
		["West deck start (0,0,2.2)", Vector3(0, 0, 2.2)],
		["West mid (0,0,5.0)", Vector3(0, 0, 5.0)],
		["West piling start (0,0,9.0)", Vector3(0, 0, 9.0)],
		["West corner (0,0,15.0)", Vector3(0, 0, 15.0)],
		["Overlook center (22,0,19.0)", Vector3(22, 0, 19.0)],
		["East corner (44,0,15.0)", Vector3(44, 0, 15.0)],
		["East piling start (44,0,9.0)", Vector3(44, 0, 9.0)],
		["East mid (44,0,5.0)", Vector3(44, 0, 5.0)],
		["East deck start (44,0,2.2)", Vector3(44, 0, 2.2)],
		["East entry (44,0,0)", Vector3(44, 0, 0)],
	]
	for item in checks:
		var wp: Vector3 = Walk.FRAME * item[1]
		var g := ground(wp.x, wp.z)
		print("  %-28s world=(%.2f, %.2f, %.2f) ground=%.2f diff=%+.2fm" % [item[0], wp.x, wp.y, wp.z, g, wp.y - g])

	print("\n=== 4. SOUTH TRUSS BRIDGE & DRY ROCKS SPUR ===")
	for item in [["North end START", SOUTH_START], ["South end END", SOUTH_END]]:
		var p: Vector3 = item[1]
		var g := ground(p.x, p.z)
		print("  %-18s (%.1f, %.2f, %.1f) ground=%.2f diff=%+.2fm water=%.2f" % [item[0], p.x, p.y, p.z, g, p.y - g, level(p.x)])
	for pt in DRY_WALK:
		print("  DRY_WALK (%.1f, %.1f) ground=%.2f water=%.2f" % [pt.x, pt.y, ground(pt.x, pt.y), level(pt.x)])

	print("\n=== 5. DISCONNECTED TRAIL ENDPOINTS (>3.0m from any other track vertex) ===")
	var dead_count := 0
	for tid in Profile.TRACKS:
		var pts: Array = Profile.TRACKS[tid]
		for end_i in [0, pts.size() - 1]:
			var p := Vector2(pts[end_i][0], pts[end_i][1])
			var connected := false
			for tid2 in Profile.TRACKS:
				if tid2 == tid:
					continue
				for q in Profile.TRACKS[tid2]:
					if p.distance_to(Vector2(q[0], q[1])) < 3.0:
						connected = true
						break
				if connected:
					break
			if not connected:
				dead_count += 1
				var end_name := "start" if end_i == 0 else "end"
				var g := ground(p.x, p.y)
				var w := level(p.x)
				var nearest_d := 9999.0
				var nearest_tid := 0
				for tid2 in Profile.TRACKS:
					if tid2 == tid:
						continue
					for q in Profile.TRACKS[tid2]:
						var d := p.distance_to(Vector2(q[0], q[1]))
						if d < nearest_d:
							nearest_d = d
							nearest_tid = tid2
				print("  way %10d %-5s (%.1f, %.1f) g=%.2f dry=%+.2fm nearest_way=%d (%.1fm)" % [tid, end_name, p.x, p.y, g, g - w, nearest_tid, nearest_d])
	print("  TOTAL dead-end tips: ", dead_count)

	print("\n=== 6. STEEP TRAIL SEGMENTS (>25 deg) ===")
	var steep_count := 0
	for tid in Profile.TRACKS:
		var pts: Array = Profile.TRACKS[tid]
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var run := a.distance_to(b)
			if run < 0.2:
				continue
			var ga := ground(a.x, a.y)
			var gb := ground(b.x, b.y)
			var deg := rad_to_deg(atan2(absf(gb - ga), run))
			if deg > 25.0:
				steep_count += 1
				print("  way %10d seg %d->%d (%.1f,%.1f)->(%.1f,%.1f) run=%.1fm dy=%+.2fm slope=%.1f deg" % [tid, i-1, i, a.x, a.y, b.x, b.y, run, gb - ga, deg])
	print("  TOTAL steep segments (>25 deg): ", steep_count)

	print("\n=== 7. CONNECTED COMPONENTS OF TRAIL GRAPH (<3.0m snap) ===")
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
	var visited := {}
	var comp_idx := 0
	for id in ids:
		if visited.has(id): continue
		comp_idx += 1
		var stack := [id]
		var comp := []
		while not stack.is_empty():
			var cur = stack.pop_back()
			if visited.has(cur): continue
			visited[cur] = true
			comp.append(cur)
			for nxt in adj[cur]:
				if not visited.has(nxt): stack.append(nxt)
		print("  Component %d: %d ways -> %s" % [comp_idx, comp.size(), str(comp)])

	quit()
