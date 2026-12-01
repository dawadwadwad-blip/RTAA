class_name RVARaftRoute
extends RefCounted

## Authored river route for the Donor Retreat.
##
## A polyline of authored points, smoothed once with Chaikin subdivision so the
## raft never has to negotiate a hard corner, then addressed by distance along
## the centreline. Sections carry a current multiplier, a half-width and a
## readable name, which is all the raft and the flood need. No fluid simulation
## and no engine dependency, so the route is identical in a scene and a replay.

var points: Array = []
var _cumulative: Array = []
var _length := 0.0


func configure(authored: Array, subdivisions: int = 2) -> bool:
	points = []
	for entry in authored:
		if entry is Vector2:
			points.append(entry)
		elif entry is Array and entry.size() >= 2:
			points.append(Vector2(float(entry[0]), float(entry[1])))
	if points.size() < 2:
		return false
	var smoothed: Array = points.duplicate()
	for pass_index in maxi(0, subdivisions):
		smoothed = _chaikin(smoothed)
	points = smoothed
	_cumulative = []
	_length = 0.0
	for index in points.size():
		if index > 0:
			_length += points[index - 1].distance_to(points[index])
		_cumulative.append(_length)
	return _length > 1.0


func _chaikin(source: Array) -> Array:
	var result: Array = []
	for index in source.size() - 1:
		var a: Vector2 = source[index]
		var b: Vector2 = source[index + 1]
		result.append(a.lerp(b, 0.25))
		result.append(a.lerp(b, 0.75))
	result.push_front(source[0])
	result.append(source[source.size() - 1])
	return result


func length() -> float:
	return _length


func point_at(distance: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var d := clampf(distance, 0.0, _length)
	for index in range(1, points.size()):
		if float(_cumulative[index]) >= d:
			var span := float(_cumulative[index]) - float(_cumulative[index - 1])
			var t := 0.0 if span <= 0.0 else (d - float(_cumulative[index - 1])) / span
			return (points[index - 1] as Vector2).lerp(points[index] as Vector2, t)
	return points[points.size() - 1]


func tangent_at(distance: float) -> Vector2:
	if points.size() < 2:
		return Vector2.RIGHT
	var d := clampf(distance, 0.0, _length)
	for index in range(1, points.size()):
		if float(_cumulative[index]) >= d:
			var direction: Vector2 = (points[index] as Vector2) - (points[index - 1] as Vector2)
			return direction.normalized() if direction.length() > 0.0001 else Vector2.RIGHT
	return ((points[points.size() - 1] as Vector2) - (points[points.size() - 2] as Vector2)).normalized()


func normal_at(distance: float) -> Vector2:
	var tangent := tangent_at(distance)
	return Vector2(-tangent.y, tangent.x)


func position_at(distance: float, lateral: float = 0.0) -> Vector2:
	return point_at(distance) + normal_at(distance) * lateral


## Section lookup by authored distance. `sections` is a list of
## {"until": metres, "name": string, "current": multiplier, "half_width": metres}.
func section_at(distance: float, sections: Array) -> Dictionary:
	for section in sections:
		if distance <= float(section.get("until", INF)):
			return section
	return sections[sections.size() - 1] if not sections.is_empty() else {}


static func default_sections() -> Array:
	return [
		{"until": 120.0, "name": "flatwater", "current": 0.65, "half_width": 9.0},
		{"until": 260.0, "name": "first_rapids", "current": 1.0, "half_width": 7.0},
		{"until": 380.0, "name": "narrows", "current": 1.15, "half_width": 4.4},
		{"until": 520.0, "name": "ledges", "current": 1.3, "half_width": 6.0},
		{"until": 660.0, "name": "approach", "current": 0.85, "half_width": 8.0},
	]


static func default_points() -> Array:
	return [
		Vector2(0.0, 0.0),
		Vector2(70.0, 6.0),
		Vector2(140.0, -10.0),
		Vector2(210.0, 14.0),
		Vector2(280.0, 2.0),
		Vector2(350.0, -18.0),
		Vector2(420.0, -6.0),
		Vector2(490.0, 12.0),
		Vector2(560.0, 4.0),
		Vector2(640.0, 0.0),
	]
