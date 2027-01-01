extends Node3D

# Earl's Mustard Innovation Campus wrapper for Mayo Island.
# Preserves MayoPlayPark's public API (build, pads, labels, next, best, tick, name)
# so james_open_world.gd and verify_mayo_park.gd stay compatible without edits.

const CampusScript := preload("res://earls_mustard_campus.gd")

var campus: Node3D
var pads := []
var labels := []
var next := 0
var best := INF
var seconds := 0.0
var sign: Label3D
var driver

func label_at(p: Vector3, message: String, size: float) -> Label3D:
	var l := Label3D.new()
	l.position = p
	l.text = message
	l.font_size = 48
	l.pixel_size = size
	l.outline_size = 10
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.visibility_range_end = 52.0
	add_child(l)
	return l

func build(r) -> void:
	name = "MayoPlayPark"
	driver = r.get_parent()
	campus = CampusScript.new()
	add_child(campus)
	campus.build(r)

	var plaque_pos: Array[Vector3] = campus.get_plaque_positions()
	for j in plaque_pos.size():
		var p := plaque_pos[j]
		pads.append(p)
		labels.append(label_at(p + Vector3.UP * 1.15, str(j + 1), 0.008))
	if not pads.is_empty():
		sign = label_at(pads[0] + Vector3.UP * 2.8, "EARL'S MUSTARD CAMPUS  /  PLAQUE RUN\nTouch 1 through %d in order" % pads.size(), 0.0065)
		labels[0].modulate = Color("ffdf40")

func get_stats() -> Dictionary:
	if campus != null and campus.has_method("get_stats"):
		return campus.get_stats()
	return {}

func tick(pos: Vector3, dt: float) -> void:
	if pads.is_empty():
		return
	if pos.distance_squared_to(pads[0]) > 65.0 * 65.0:
		if next > 0:
			labels[next].modulate = Color.WHITE
			next = 0
			labels[0].modulate = Color("ffdf40")
			sign.text = "PLAQUE RUN  /  Touch 1 through %d in order" % pads.size()
		return
	if next > 0:
		seconds += dt
	if pos.distance_to(pads[next]) > 2.25:
		return
	if next == 0:
		seconds = 0.0
	labels[next].modulate = Color.WHITE
	next += 1
	if next == pads.size():
		best = minf(best, seconds)
		sign.text = "PLAQUE RUN   %.2f s   /   Best %.2f s" % [seconds, best]
		next = 0
	else:
		sign.text = "PLAQUE RUN   /   Next %d of %d" % [next + 1, pads.size()]
	labels[next].modulate = Color("ffdf40")

func _process(delta: float) -> void:
	if driver != null and driver.get("on_foot") == true:
		tick(driver.walker.position, delta)
