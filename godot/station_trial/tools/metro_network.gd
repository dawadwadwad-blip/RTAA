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

# Broad / I-95. Keep the split on the parent deck until the lanes separate.
# Heights follow the sampled junctions in metro_drive, shared by mesh and physics.
const BROAD_GRADES := {
	45087735: [26.0,26.05,26.11,26.16,26.21,26.26,26.29],
	253279192: [26.29,26.19,26.10,25.55,25.02,24.59,24.347],
	572934557: [26.6,26.37,25.55,25.20,24.81,24.44,24.0],
	# Remove the short reverse grade at the west end of the bridge.
	120374942: [26.4,27.63],
	102209662: [27.63,28.50],
	102209704: [28.50,28.84,29.93],
	572934555: [29.93,30.14],
	120374943: [30.14,30.59],
	653848524: [30.59,30.94],
}

static func load_network() -> void:
	if not ways.is_empty():
		return
	var path := ProjectSettings.globalize_path("res://../../data/metro_drive.json").simplify_path()
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has("ways"):
		push_error("Missing metro drive cook: " + path)
		return
	ways = data.ways
	for way in ways:
		var id := int(way.id)
		var grade: Array = BROAD_GRADES.get(id, [])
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
