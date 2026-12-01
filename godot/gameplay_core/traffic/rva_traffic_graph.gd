class_name RVATrafficGraph
extends RefCounted

## Portable road and intersection graph for ambient traffic.
##
## Two-dimensional, meter-scale, right-hand traffic. An undirected edge becomes
## one or two directed arcs ("ab", "ba"); an arc owns its lane count, speed and
## geometry. Nodes carry junction control (signal or stop-all) and district tags.
##
## The schema is engine-independent so a synthetic fixture, a future Richmond
## export or a hand-authored block can all feed the same agent code. Nothing here
## loads GIS data, imagery or generated scenes.
##
## Example:
##   {"schema": "rva-traffic-graph/1",
##    "nodes": [{"id": "n0", "x": 0, "z": 0, "signal": "sg0", "stop": "all",
##               "district": "church_hill"}],
##    "edges": [{"id": "e0", "a": "n0", "b": "n1", "lanes": 2, "speed": 11.0,
##               "oneway": "both", "sidewalk": true, "district": "church_hill"}],
##    "signals": [{"id": "sg0", "green": 8.0, "amber": 2.5, "all_red": 1.5,
##                 "offset": 0.0}],
##    "blocked_turns": [{"via": "n1", "from": "e0", "to": "e1"}]}

const SCHEMA := "rva-traffic-graph/1"
const LANE_WIDTH := 3.4
const SIDEWALK_OFFSET := 1.6
const DEFAULT_SPEED := 11.0
const ONEWAYS := ["both", "ab", "ba"]
const CONTROLS := ["none", "all"]

var error := ""
var name := ""
var lane_width := LANE_WIDTH

var nodes := {}
var edges := {}
var arcs := {}
var outgoing := {}
var blocked_turns := {}
var signals := {}
var closed_edges := {}


func load_file(path: String) -> bool:
	error = ""
	if not FileAccess.file_exists(path):
		error = "No traffic graph at " + path
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		error = "Traffic graph is not a JSON object: " + path
		return false
	return load_dict(parsed)


func load_dict(data: Dictionary) -> bool:
	error = ""
	if String(data.get("schema", "")) != SCHEMA:
		return _fail("Unsupported traffic graph schema.")
	name = String(data.get("name", "traffic-graph"))
	lane_width = float(data.get("lane_width", LANE_WIDTH))
	if lane_width <= 0.0:
		return _fail("Lane width must be positive.")

	var built_nodes := {}
	for entry in data.get("nodes", []):
		if not entry is Dictionary:
			return _fail("A traffic node is not an object.")
		var node_id := String(entry.get("id", ""))
		if node_id.is_empty() or built_nodes.has(node_id):
			return _fail("Traffic node ids must be non-empty and unique.")
		built_nodes[node_id] = {
			"id": node_id,
			"position": Vector2(float(entry.get("x", 0.0)), float(entry.get("z", 0.0))),
			"signal": String(entry.get("signal", "")),
			"stop": String(entry.get("stop", "none")),
			"district": String(entry.get("district", "none")),
		}
	if built_nodes.is_empty():
		return _fail("A traffic graph needs nodes.")

	var built_signals := {}
	for entry in data.get("signals", []):
		if not entry is Dictionary:
			return _fail("A traffic signal is not an object.")
		var signal_id := String(entry.get("id", ""))
		if signal_id.is_empty() or built_signals.has(signal_id):
			return _fail("Traffic signal ids must be non-empty and unique.")
		var green := float(entry.get("green", 0.0))
		var amber := float(entry.get("amber", 0.0))
		var all_red := float(entry.get("all_red", 0.0))
		if green <= 0.0 or amber < 0.0 or all_red < 0.0:
			return _fail("Signal %s has an invalid phase length." % signal_id)
		built_signals[signal_id] = {"id": signal_id, "green": green, "amber": amber,
			"all_red": all_red, "offset": float(entry.get("offset", 0.0))}

	for node_id in built_nodes:
		var node: Dictionary = built_nodes[node_id]
		if not String(node.signal).is_empty() and not built_signals.has(String(node.signal)):
			return _fail("Node %s references an unknown signal." % node_id)
		if not CONTROLS.has(String(node.stop)):
			return _fail("Node %s has an unknown stop control." % node_id)

	var built_edges := {}
	for entry in data.get("edges", []):
		if not entry is Dictionary:
			return _fail("A traffic edge is not an object.")
		var edge_id := String(entry.get("id", ""))
		var a := String(entry.get("a", ""))
		var b := String(entry.get("b", ""))
		if edge_id.is_empty() or built_edges.has(edge_id):
			return _fail("Traffic edge ids must be non-empty and unique.")
		if not built_nodes.has(a) or not built_nodes.has(b) or a == b:
			return _fail("Edge %s needs two known, distinct nodes." % edge_id)
		var lanes := int(entry.get("lanes", 1))
		if lanes < 1:
			return _fail("Edge %s needs at least one lane." % edge_id)
		var speed := float(entry.get("speed", DEFAULT_SPEED))
		if speed <= 0.0:
			return _fail("Edge %s needs a positive speed." % edge_id)
		var oneway := String(entry.get("oneway", "both"))
		if not ONEWAYS.has(oneway):
			return _fail("Edge %s has an unknown one-way value." % edge_id)
		var start: Vector2 = built_nodes[a].position
		var finish: Vector2 = built_nodes[b].position
		var length := start.distance_to(finish)
		if length < 1.0:
			return _fail("Edge %s is too short to drive." % edge_id)
		var district := String(entry.get("district", built_nodes[a].district))
		built_edges[edge_id] = {"id": edge_id, "a": a, "b": b, "lanes": lanes,
			"speed": speed, "oneway": oneway, "sidewalk": bool(entry.get("sidewalk", true)),
			"district": district, "length": length}
	if built_edges.is_empty():
		return _fail("A traffic graph needs edges.")

	var built_blocked := {}
	for entry in data.get("blocked_turns", []):
		if not entry is Dictionary:
			return _fail("A blocked turn is not an object.")
		var via := String(entry.get("via", ""))
		var from_edge := String(entry.get("from", ""))
		var to_edge := String(entry.get("to", ""))
		if not built_nodes.has(via) or not built_edges.has(from_edge) or not built_edges.has(to_edge):
			return _fail("Blocked turn references unknown node or edge.")
		if not _touches(built_edges[from_edge], via) or not _touches(built_edges[to_edge], via):
			return _fail("Blocked turn edges must both meet its via node.")
		built_blocked[_turn_key(from_edge, via, to_edge)] = true

	nodes = built_nodes
	edges = built_edges
	signals = built_signals
	blocked_turns = built_blocked
	closed_edges = {}
	_rebuild_arcs()
	return true


func _touches(edge: Dictionary, node_id: String) -> bool:
	return String(edge.a) == node_id or String(edge.b) == node_id


func _turn_key(from_edge: String, via: String, to_edge: String) -> String:
	return "%s|%s|%s" % [from_edge, via, to_edge]


func _fail(message: String) -> bool:
	error = message
	return false


func _rebuild_arcs() -> void:
	arcs = {}
	outgoing = {}
	for edge_id in edges:
		var edge: Dictionary = edges[edge_id]
		if String(edge.oneway) != "ba":
			_add_arc(edge, 1)
		if String(edge.oneway) != "ab":
			_add_arc(edge, -1)
	for node_id in outgoing:
		var list: Array = outgoing[node_id]
		list.sort()
		outgoing[node_id] = list


func _add_arc(edge: Dictionary, direction: int) -> void:
	var from_node := String(edge.a) if direction > 0 else String(edge.b)
	var to_node := String(edge.b) if direction > 0 else String(edge.a)
	var start: Vector2 = nodes[from_node].position
	var finish: Vector2 = nodes[to_node].position
	var vector := finish - start
	var arc_id := "%s/%s" % [String(edge.id), "ab" if direction > 0 else "ba"]
	arcs[arc_id] = {"id": arc_id, "edge": String(edge.id), "from": from_node,
		"to": to_node, "direction": direction, "lanes": int(edge.lanes),
		"length": float(edge.length), "speed": float(edge.speed),
		"heading": vector.angle(), "start": start, "end": finish,
		"district": String(edge.district), "sidewalk": bool(edge.sidewalk),
		"start_signal": String(nodes[from_node].signal),
		"end_signal": String(nodes[to_node].signal),
		"end_stop": String(nodes[to_node].stop)}
	if not outgoing.has(from_node):
		outgoing[from_node] = []
	outgoing[from_node].append(arc_id)


func node_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for node_id in nodes:
		ids.append(String(node_id))
	ids.sort()
	return ids


func edge_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for edge_id in edges:
		ids.append(String(edge_id))
	ids.sort()
	return ids


func arc_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for arc_id in arcs:
		ids.append(String(arc_id))
	ids.sort()
	return ids


func arc(arc_id: String) -> Dictionary:
	return arcs.get(arc_id, {})


func edge(edge_id: String) -> Dictionary:
	return edges.get(edge_id, {})


func control(node_id: String) -> String:
	var node = nodes.get(node_id)
	if node == null:
		return ""
	return String(node.signal) if not String(node.signal).is_empty() else String(node.stop)


func district_nodes(district: String) -> Array:
	var result: Array = []
	for node_id in node_ids():
		if String(nodes[node_id].district) == district:
			result.append(String(node_id))
	return result


func district_arcs(district: String) -> Array:
	var result: Array = []
	for arc_id in arc_ids():
		if String(arcs[arc_id].district) == district:
			result.append(String(arc_id))
	return result


## Distance from an arc's centreline to the centre of one lane. Lane 0 is the
## right-hand (curb) lane of travel; the last lane is the left-turn side.
func lane_offset(lane: int) -> float:
	return (float(lane) + 0.5) * lane_width


func _right(arc_data: Dictionary) -> Vector2:
	var heading := float(arc_data.heading)
	return Vector2(sin(heading), -cos(heading)) * -1.0


func lane_center(arc_id: String, lane: int) -> Vector2:
	var arc_data := arc(arc_id)
	if arc_data.is_empty():
		return Vector2.ZERO
	return arc_data.start + _right(arc_data) * lane_offset(lane)


func position_on(arc_id: String, lane: int, distance: float) -> Vector2:
	var arc_data := arc(arc_id)
	if arc_data.is_empty():
		return Vector2.ZERO
	var direction: Vector2 = (arc_data.end - arc_data.start).normalized()
	return arc_data.start + direction * distance + _right(arc_data) * lane_offset(lane)


## Sidewalk centre for one side of an edge, offset outside the roadway.
func sidewalk_position(edge_id: String, direction: int, side: int, along: float) -> Vector2:
	var edge_data := edge(edge_id)
	if edge_data.is_empty():
		return Vector2.ZERO
	var from_node := String(edge_data.a) if direction > 0 else String(edge_data.b)
	var to_node := String(edge_data.b) if direction > 0 else String(edge_data.a)
	var start: Vector2 = nodes[from_node].position
	var finish: Vector2 = nodes[to_node].position
	var vector := finish - start
	var heading := vector.angle()
	var right := Vector2(sin(heading), -cos(heading)) * -1.0
	var half_road := float(edge_data.lanes) * lane_width
	return start + vector.normalized() * clampf(along, 0.0, vector.length()) \
		+ right * float(signi(side)) * (half_road + SIDEWALK_OFFSET)


func set_edge_closed(edge_id: String, is_closed: bool) -> bool:
	if not edges.has(edge_id):
		return false
	if is_closed:
		closed_edges[edge_id] = true
	else:
		closed_edges.erase(edge_id)
	return true


func is_edge_closed(edge_id: String) -> bool:
	return closed_edges.has(edge_id)


## Applies authored road-state closures where edge ids match. Reversed and
## bike-lane states are not interpreted by this graph; see docs/Traffic_Simulation.md.
func apply_road_state(road_state) -> int:
	var applied := 0
	for edge_id in edges:
		if String(road_state.state(edge_id)) == "closed":
			closed_edges[edge_id] = true
			applied += 1
	return applied


## Legal outgoing arcs after arriving on arc_id at node_id. U-turns and authored
## blocked turns are excluded.
func legal_turns(arc_id: String, node_id: String) -> Array:
	var incoming: Dictionary = arc(arc_id)
	if incoming.is_empty():
		return []
	var result: Array = []
	for next_id in outgoing.get(node_id, []):
		var next: Dictionary = arcs[next_id]
		if String(next.edge) == String(incoming.edge):
			continue
		if closed_edges.has(String(next.edge)):
			continue
		# Reversing direction through a junction is a U-turn by another name.
		if turn_kind(arc_id, String(next_id)) == "uturn":
			continue
		if blocked_turns.has(_turn_key(String(incoming.edge), node_id, String(next.edge))):
			continue
		result.append(String(next_id))
	return result


## Direction of a turn: left, right or straight. With x east and z south, a
## positive heading change rotates toward +z (a right turn); a negative change
## is a left turn.
func turn_kind(arc_id: String, next_arc_id: String) -> String:
	var incoming := arc(arc_id)
	var next := arc(next_arc_id)
	if incoming.is_empty() or next.is_empty():
		return "straight"
	var delta := wrapf(float(next.heading) - float(incoming.heading), -PI, PI)
	if absf(delta) < PI / 4.0:
		return "straight"
	if absf(delta) > 3.0 * PI / 4.0:
		return "uturn"
	return "right" if delta > 0.0 else "left"


func turn_penalty(arc_id: String, next_arc_id: String) -> float:
	match turn_kind(arc_id, next_arc_id):
		"left":
			return 2.5
		"right":
			return 0.6
		"uturn":
			return 60.0
	return 0.0


## Lane for the next leg: rightmost for right turns and straight, leftmost for
## left turns. This is deliberately simple GTA-III-era lane discipline.
func lane_for(arc_id: String, next_arc_id: String) -> int:
	var arc_data := arc(arc_id)
	if arc_data.is_empty():
		return 0
	if next_arc_id.is_empty():
		return 0
	return int(arc_data.lanes) - 1 if turn_kind(arc_id, next_arc_id) == "left" else 0


func arc_time(arc_id: String) -> float:
	var arc_data := arc(arc_id)
	if arc_data.is_empty():
		return INF
	return float(arc_data.length) / float(arc_data.speed)


## Lane-aware shortest path. The result is {"ok", "arcs", "lanes", "cost"}.
## Equal-cost paths resolve by arc id, so repeated runs choose the same route.
func route(start_node: String, goal_node: String) -> Dictionary:
	if not nodes.has(start_node) or not nodes.has(goal_node):
		return {"ok": false, "arcs": [], "lanes": [], "cost": 0.0,
			"message": "Unknown route endpoint."}
	if start_node == goal_node:
		return {"ok": true, "arcs": [], "lanes": [], "cost": 0.0}
	var costs := {}
	var previous := {}
	var open: Array = []
	for arc_id in outgoing.get(start_node, []):
		if closed_edges.has(String(arcs[arc_id].edge)):
			continue
		costs[arc_id] = arc_time(String(arc_id))
		previous[arc_id] = ""
		open.append(String(arc_id))
	while not open.is_empty():
		open.sort_custom(func(a, b):
			var ca := float(costs[a])
			var cb := float(costs[b])
			return ca < cb - 0.000001 or (absf(ca - cb) <= 0.000001 and a < b))
		var current := String(open.pop_front())
		if String(arcs[current].to) == goal_node:
			return _build_route(current, previous, float(costs[current]))
		for next_id in legal_turns(current, String(arcs[current].to)):
			var next_cost := float(costs[current]) + arc_time(String(next_id)) \
				+ turn_penalty(current, String(next_id))
			if costs.has(next_id) and next_cost >= float(costs[next_id]) - 0.000001:
				continue
			costs[next_id] = next_cost
			previous[next_id] = current
			if not open.has(next_id):
				open.append(next_id)
	return {"ok": false, "arcs": [], "lanes": [], "cost": 0.0,
		"message": "No route from %s to %s." % [start_node, goal_node]}


func _build_route(last_arc: String, previous: Dictionary, cost: float) -> Dictionary:
	var reversed: Array = []
	var cursor := last_arc
	while not cursor.is_empty():
		reversed.append(cursor)
		cursor = String(previous.get(cursor, ""))
	reversed.reverse()
	var lanes: Array = []
	for index in reversed.size():
		var next_id := String(reversed[index + 1]) if index + 1 < reversed.size() else ""
		lanes.append(lane_for(String(reversed[index]), next_id))
	return {"ok": true, "arcs": reversed, "lanes": lanes, "cost": cost}


## Adapter for the documented pilot street-graph export.
##
## Tolerant by design: a real export carries one-way ways, absent signal tables,
## mixed lane counts and occasional dangling references. Rather than rejecting
## the whole graph, the adapter
##   - accepts nodes as an array or an id-keyed object, with `x`/`z`, `x`/`y` or
##     a two-entry `position`,
##   - reads car access from `forward`/`backward` mode lists, where a present but
##     empty list means no access and a missing key means unspecified (car is
##     allowed), and falls back to an explicit `oneway` flag,
##   - reads lanes from `lanes`, or the larger of `forward_lanes`/`backward_lanes`,
##     clamping anything invalid to the default,
##   - reads speed from `speed` in metres per second without unit conversion,
##   - passes through a signal table when one exists and drops node signal
##     references that the table does not define, and
##   - drops edges with unknown endpoints or no car access, and blocked turns
##     whose node or edges do not survive, instead of failing the load, and
##     reports both counts as `dropped_edges` and `dropped_blocked_turns`.
##
## Lane widths, turn timings and signal phases are still authored separately.
static func from_pilot_export(data: Dictionary, options: Dictionary = {}) -> Dictionary:
	var lane_default := maxi(1, int(options.get("lanes", 1)))
	var speed_default := float(options.get("speed", DEFAULT_SPEED))
	if speed_default <= 0.0:
		speed_default = DEFAULT_SPEED
	var district_default := String(options.get("district", "pilot"))

	var signals_out: Array = []
	var signal_ids := {}
	for row in _pilot_rows(data.get("signals", [])):
		var signal_id := String(row.get("id", ""))
		if signal_id.is_empty() or signal_ids.has(signal_id):
			continue
		var green := _pilot_number(row, ["green"], 0.0)
		if green <= 0.0:
			continue
		signal_ids[signal_id] = true
		signals_out.append({"id": signal_id, "green": green,
			"amber": maxf(0.0, _pilot_number(row, ["amber"], 0.0)),
			"all_red": maxf(0.0, _pilot_number(row, ["all_red"], 0.0)),
			"offset": _pilot_number(row, ["offset"], 0.0)})

	var nodes_out: Array = []
	var node_ids := {}
	for row in _pilot_rows(data.get("nodes", [])):
		var node_id := String(row.get("id", ""))
		if node_id.is_empty() or node_ids.has(node_id):
			continue
		var position := _pilot_position(row)
		var referenced := String(row.get("signal", ""))
		var stop := "none"
		if String(row.get("stop", "")) == "all" or bool(row.get("stop_all", false)):
			stop = "all"
		node_ids[node_id] = true
		nodes_out.append({"id": node_id, "x": position.x, "z": position.y,
			"signal": referenced if signal_ids.has(referenced) else "",
			"stop": stop,
			"district": String(row.get("district", district_default))})

	var edges_out: Array = []
	var edge_ids := {}
	var generated := 0
	var dropped_edges := 0
	for row in _pilot_rows(data.get("edges", [])):
		var a := String(row.get("a", ""))
		var b := String(row.get("b", ""))
		if not node_ids.has(a) or not node_ids.has(b) or a == b:
			dropped_edges += 1
			continue
		var car_forward := _pilot_allows_car(row, "forward")
		var car_backward := _pilot_allows_car(row, "backward")
		var flag := _pilot_oneway(row)
		if flag == "ab" and not row.has("backward"):
			car_backward = false
		if flag == "ba" and not row.has("forward"):
			car_forward = false
		var oneway := "both"
		if car_forward and not car_backward:
			oneway = "ab"
		elif car_backward and not car_forward:
			oneway = "ba"
		elif not car_forward and not car_backward:
			dropped_edges += 1
			continue
		var edge_id := String(row.get("id", ""))
		if edge_id.is_empty() or edge_ids.has(edge_id):
			var candidate := ""
			while candidate.is_empty() or edge_ids.has(candidate):
				generated += 1
				candidate = "pilot_edge_%d" % generated
			edge_id = candidate
		edge_ids[edge_id] = true
		edges_out.append({"id": edge_id, "a": a, "b": b,
			"lanes": _pilot_lanes(row, lane_default),
			"speed": _pilot_speed(row, speed_default), "oneway": oneway,
			"sidewalk": bool(row.get("sidewalk", false)),
			"district": String(row.get("district", district_default))})

	var blocked: Array = []
	var dropped_turns := 0
	for row in _pilot_rows(data.get("blocked_car_turns", [])):
		var via := String(row.get("via_node", row.get("via", "")))
		var from_edge := String(row.get("from", row.get("from_edge", "")))
		var to_edge := String(row.get("to", row.get("to_edge", "")))
		if not node_ids.has(via) or not edge_ids.has(from_edge) or not edge_ids.has(to_edge):
			dropped_turns += 1
			continue
		blocked.append({"via": via, "from": from_edge, "to": to_edge})

	return {"schema": SCHEMA, "name": String(data.get("name", "piloti-export")),
		"nodes": nodes_out, "edges": edges_out, "signals": signals_out,
		"blocked_turns": blocked, "dropped_edges": dropped_edges,
		"dropped_blocked_turns": dropped_turns}


## Normalises an export collection (array, or id-keyed object) into dictionaries
## carrying an `id`. Rows that are not objects are skipped.
static func _pilot_rows(raw: Variant) -> Array:
	var rows: Array = []
	if raw is Dictionary:
		for key in raw:
			var entry: Variant = raw[key]
			if not entry is Dictionary:
				continue
			var copy: Dictionary = entry.duplicate(true)
			if not copy.has("id"):
				copy["id"] = String(key)
			rows.append(copy)
	elif raw is Array:
		for entry in raw:
			if entry is Dictionary:
				rows.append((entry as Dictionary).duplicate(true))
	return rows


static func _pilot_position(row: Dictionary) -> Vector2:
	var x := 0.0
	var z := 0.0
	var position: Variant = row.get("position", [])
	if position is Array and (position as Array).size() >= 2:
		x = float(position[0])
		z = float(position[1])
	x = float(row.get("x", x))
	z = float(row.get("z", z))
	return Vector2(x, z)


## True when the named mode list grants car access. A missing key is unspecified
## and allows cars; a present but empty list grants nothing.
static func _pilot_allows_car(row: Dictionary, key: String) -> bool:
	if not row.has(key):
		return true
	var modes: Variant = row.get(key, [])
	if modes is String:
		return String(modes).contains("car")
	if modes is Array:
		return (modes as Array).has("car")
	return false


static func _pilot_oneway(row: Dictionary) -> String:
	if not row.has("oneway"):
		return ""
	var raw: Variant = row.get("oneway")
	if raw is bool:
		return "ab" if bool(raw) else ""
	var text := String(raw).to_lower()
	if text in ["yes", "true", "1", "ab", "forward"]:
		return "ab"
	if text in ["reverse", "ba", "backward"]:
		return "ba"
	return ""


static func _pilot_lanes(row: Dictionary, fallback: int) -> int:
	if row.has("lanes"):
		var lanes := _pilot_count(row.get("lanes"), 0)
		if lanes > 0:
			return lanes
	var forward_lanes := _pilot_count(row.get("forward_lanes", 0), 0)
	var backward_lanes := _pilot_count(row.get("backward_lanes", 0), 0)
	var directed := maxi(forward_lanes, backward_lanes)
	return directed if directed > 0 else fallback


static func _pilot_count(value: Variant, fallback: int) -> int:
	var parsed := 0
	if value is int or value is float:
		parsed = int(value)
	elif value is String and String(value).is_valid_int():
		parsed = int(String(value))
	return parsed if parsed > 0 else fallback


static func _pilot_speed(row: Dictionary, fallback: float) -> float:
	var speed := _pilot_number(row, ["speed"], 0.0)
	return speed if speed > 0.0 else fallback


## First positive numeric value among the named keys, accepting numbers or
## numeric strings.
static func _pilot_number(row: Dictionary, keys: Array, fallback: float) -> float:
	for key in keys:
		if not row.has(key):
			continue
		var raw: Variant = row.get(key)
		var parsed := 0.0
		if raw is int or raw is float:
			parsed = float(raw)
		elif raw is String and String(raw).is_valid_float():
			parsed = float(String(raw))
		if parsed != 0.0:
			return parsed
	return fallback
