extends RefCounted
## Shared junction elevations for the target roads and both detailed corridors.
static var ways: Array = []
static var by_id := {}
static var terrain := {}
static var degree := {}
static var directions := {}

static func extension(at: Vector3) -> float:
	var key := Vector2(at.x,at.z)
	# A long overlap on a sloping through road creates a vertical lip.
	var pair: Array = directions.get(key, [])
	if degree.get(key,0) == 2 and pair.size() == 2 and pair[0].dot(pair[1]) < -0.92:
		return 0.1
	return 1.8

# Project both carriageways onto the same axis from the Shockoe end
# to the westbound I-95 exit junction. Heights are metro_drive anchors.
const BROAD_START := Vector2(-569.5857, -663.6744)
const BROAD_RUN := Vector2(-693.9232, -769.9694) - BROAD_START
const BROAD_SPANS := [
	44703328, 307770892, 253279191, 120374942, 102209662, 102209704,
	572934555, 120374943, 653848524, 253279194, 693428838, 253279195,
	572934556, 371244306, 572933866, 371244307
]

static func broad_height(at: Vector2) -> float:
	return lerpf(26.0, 33.512, (at - BROAD_START).dot(BROAD_RUN) / BROAD_RUN.length_squared())

static func _grade_broad(id: int, pts: Array) -> void:
	if id in BROAD_SPANS:
		for p in pts:
			var at := Vector2(p[0], p[2])
			if id != 371244307 or (at - BROAD_START).dot(BROAD_RUN) <= BROAD_RUN.length_squared() + 12.0 * BROAD_RUN.length():
				p[1] = broad_height(at)
	elif id == 601103321:
		# Bring the exit up to Broad before their pavement overlaps.
		for p in pts:
			var at := Vector2(p[0], p[2])
			var distance := at.distance_to(BROAD_START + BROAD_RUN)
			if distance < 60.0:
				p[1] = lerpf(broad_height(at), p[1], smoothstep(24.0, 60.0, distance))
	elif id == 44703334:
		# Even out the climb from the low point to the deck.
		var low: Array = pts[-4]
		var run := Vector2(low[0], low[2]).distance_to(BROAD_START)
		for i in [-3, -2]:
			var p: Array = pts[i]
			var t := Vector2(p[0], p[2]).distance_to(BROAD_START) / run
			p[1] = lerpf(26.0, low[1], t)
	elif id in [45087735, 253279192, 572934557]:
		# The slip lane shares pavement with Broad until it peels away.
		var end := 0 if id == 45087735 else (7 if id == 253279192 else 11)
		for i in pts.size():
			var p: Array = pts[i]
			var y := broad_height(Vector2(p[0], p[2]))
			if end > 0:
				if i >= end:
					break
				var target: Array = pts[end]
				var from_pt: Array = pts[0]
				var distance := Vector2(p[0], p[2]).distance_to(Vector2(from_pt[0], from_pt[2]))
				var length := Vector2(target[0], target[2]).distance_to(Vector2(from_pt[0], from_pt[2]))
				y = lerpf(broad_height(Vector2(from_pt[0], from_pt[2])), target[1], distance / length)
			p[1] = y

static func load_network() -> void:
	if not ways.is_empty():
		return
	var path := "res://data/metro_drive.json"
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has("ways"):
		push_error("Missing metro drive cook: " + path)
		return
	ways = data.ways
	var ring_path := ProjectSettings.globalize_path("res://../../data/southern_ring.json").simplify_path()
	ways.append_array(JSON.parse_string(FileAccess.get_file_as_string(ring_path)))
	var streets := ring_path.get_base_dir().path_join("ring_streets.json")
	ways.append_array(JSON.parse_string(FileAccess.get_file_as_string(streets)))
	for way in ways:
		var id := int(way.id)
		# The bare-earth raster dips down to river level. Preserve the
		# approach junctions and clear the suspended Belle Isle walkway.
		if id in [38176282,38176283,76179957,200859071,693428905,693428906]:
			for point in way.pts:
				var z := float(point[2])
				if z > -455. and z < 426.:
					point[1] = maxf(float(point[1]),32.-maxf(0.,z-80.)*.032)
		# Raise both VA 195 carriageways together to the western ring.
		if id in [90276740,90276702,600023669,123061030,253547090,123061026]:
			for p in way.pts:
				p[1] = lerpf(p[1],79.0,clampf((-p[0]-5020.)/525.,0.,1.))
		# Keep the eastbound merge below the sloping sidewalk at Arthur Ashe.
		if id in [253547090,123061026,38335244,38335240]:
			for p in way.pts:
				var radius := Vector2(p[0]+4933,p[2]+2050).length()
				p[1] -= 3.6*(1.-smoothstep(18.,152.,radius))
		# The westbound truck roof clipped the sloping sidewalk just before
		# the Powhite split. Carry the cut through both branches of the fork.
		if id in [1042229492,1494289339]:
			for p in way.pts:
				var distance := Vector2(p[0]+4690.6,p[2]+1973.6).length()
				p[1] -= 1.4*(1.0-smoothstep(9.0,86.0,distance))
		# Keep both old Ancarrow's slip roads above the new Powhite ramps.
		# A common profile also keeps the joints across the I-95 median level.
		if id in [38232563,38232568]:
			for p in way.pts:
				p[1] = 20.8
		elif id in [38232562,38232564,38232566,38232567]:
			# Measure along the slip road. The far end of the loop comes
			# back underneath the bridge and must retain its original level.
			var approach: Array = way.pts.duplicate()
			if id in [38232562,38232566]:
				approach.reverse()
			var station := 0.0
			var last := Vector2(approach[0][0],approach[0][2])
			for p in approach:
				var at := Vector2(p[0],p[2])
				station += last.distance_to(at)
				p[1] = maxf(p[1],20.8 - .074 * station)
				last = at
		_grade_broad(id, way.pts)
		var grade: Array = []
		var first := 0
		if id == 253279190:
			# Match the I-95 deck through the final merge.
			grade = [18.03,18.12,18.26,18.44,18.74,18.84,18.8]
			first = way.pts.size() - grade.size()
		for j in grade.size():
			way.pts[first+j][1] = grade[j]
		for i in way.pts.size():
			var key := Vector2(way.pts[i][0],way.pts[i][2])
			if i == 0 or i == way.pts.size()-1:
				var other: Array = way.pts[1 if i == 0 else -2]
				if not directions.has(key):
					directions[key] = []
				directions[key].append((Vector2(other[0],other[2])-key).normalized())
			degree[key] = degree.get(key,0) + (1 if i == 0 or i == way.pts.size()-1 else 2)
		if way.has("ground"):
			by_id[int(way.id)] = way.pts
			var points := []
			for i in way.pts.size():
				points.append([way.pts[i][0],way.ground[i],way.pts[i][2]])
			terrain[int(way.id)] = points

	# Use the final runtime VA-195 height at the exact shared vertex.
	by_id[-64129][0][1] = by_id[123061030][44][1]
	by_id[-64134][-1][1] = by_id[253547090][39][1]

static func elevation(id: int, p: Vector3, fallback: float) -> float:
	load_network()
	var pts: Array = by_id.get(id, [])
	var best := 4.0
	var height := fallback
	var at := Vector2(p.x,p.z)
	for i in range(1,pts.size()):
		var a := Vector2(pts[i-1][0],pts[i-1][2])
		var b := Vector2(pts[i][0],pts[i][2])
		var near := Geometry2D.get_closest_point_to_segment(at,a,b)
		var d := near.distance_squared_to(at)
		if d < best:
			best = d
			height = lerpf(pts[i-1][1],pts[i][1],a.distance_to(near)/a.distance_to(b))
	return height


# Adjacent deck strips share a single cross section on the outside of curves.
static func offset(samples: Array, i: int, radius: float) -> Vector3:
	var p: Vector3 = samples[i].pos
	var prev: Vector3 = samples[maxi(i-1,0)].pos
	var next: Vector3 = samples[mini(i+1,samples.size()-1)].pos
	var incoming := Vector3(prev.z-p.z,0,p.x-prev.x).normalized()
	var outgoing := Vector3(p.z-next.z,0,next.x-p.x).normalized()
	var normal := (incoming+outgoing).normalized()
	return normal * radius / maxf(0.55,maxf(normal.dot(incoming),normal.dot(outgoing)))
