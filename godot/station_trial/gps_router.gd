extends RefCounted
## Lightweight GPS router operating on a compact integer-indexed road graph.
## Supports one-way streets, vehicle/foot restrictions, closed streets,
## turn-by-turn guidance, deviation detection, and off-main-thread A* queries.
## Start snapping requires a usable outgoing arc; destination snapping requires
## a usable incoming arc. Per-call closure options are merged with the router's
## persistent closures in both the synchronous and the worker-thread paths.

const GRAPH_PATH := "res://assets/rva_gis/pilot/rva_gps_graph.json"

const FLAG_CAR_FWD := 1
const FLAG_CAR_BWD := 2
const FLAG_FOOT_FWD := 4
const FLAG_FOOT_BWD := 8
const FLAG_FREEWAY := 16

const GRID_CELL_M := 64.0
const DEFAULT_MAX_SNAP_M := 120.0
const DEFAULT_OFF_ROUTE_M := 28.0
const DEFAULT_ARRIVAL_M := 18.0

var loaded := false
var scene_manifest_sha256 := ""
var scene_generation := ""
var generation_hash := ""
var node_count := 0
var edge_count := 0

var _nodes_x := PackedFloat32Array()
var _nodes_z := PackedFloat32Array()
var _edges_u := PackedInt32Array()
var _edges_v := PackedInt32Array()
var _edges_len := PackedFloat32Array()
var _edges_flags := PackedInt32Array()
var _edges_street := PackedInt32Array()
var _edges_way := PackedInt64Array()
var _streets := PackedStringArray()
var _destinations: Array[Dictionary] = []

# _adj[u] entries: [edge_idx, neighbor_idx, is_forward] for arcs leaving u.
# _adj_in[v] entries: same shape for arcs arriving at v (used for destination snapping).
var _adj: Array = []
var _adj_in: Array = []
var _grid: Dictionary = {}
var _edge_grid: Dictionary = {}

# Runtime closures
var _closed_edges: Dictionary = {}
var _closed_ways: Dictionary = {}
var _closed_streets: Dictionary = {}

# Async worker state
var _mutex := Mutex.new()
var _task_id := -1
var _async_done := false
var _async_result: Dictionary = {}
var _async_request_id := 0


func load_default_graph() -> bool:
	return load_from_file(GRAPH_PATH)


func load_from_file(path: String = GRAPH_PATH) -> bool:
	if not FileAccess.file_exists(path):
		push_warning("GPS graph not found: " + path)
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("GPS graph invalid JSON: " + path)
		return false
	return load_from_dictionary(parsed)


func load_from_dictionary(data: Dictionary) -> bool:
	loaded = false
	_nodes_x = PackedFloat32Array()
	_nodes_z = PackedFloat32Array()
	_edges_u = PackedInt32Array()
	_edges_v = PackedInt32Array()
	_edges_len = PackedFloat32Array()
	_edges_flags = PackedInt32Array()
	_edges_street = PackedInt32Array()
	_edges_way = PackedInt64Array()
	_streets = PackedStringArray()
	_destinations.clear()
	_adj.clear()
	_adj_in.clear()
	_grid.clear()
	_edge_grid.clear()
	scene_manifest_sha256 = ""
	scene_generation = ""
	generation_hash = ""
	reopen_all()

	if data.get("schema") == "rva-gps-graph/1":
		_load_compact(data)
	elif data.has("nodes") and data.has("edges"):
		_load_legacy_network(data)
	else:
		return false

	_build_indices()
	loaded = node_count > 0 and edge_count > 0
	return loaded


func _load_compact(data: Dictionary) -> void:
	scene_manifest_sha256 = str(data.get("scene_manifest_sha256", ""))
	scene_generation = str(data.get("scene_generation", ""))
	generation_hash = str(data.get("generation_hash", ""))
	for s in data.get("streets", []):
		_streets.append(str(s))
	var raw_nodes: Array = data.get("nodes", [])
	node_count = raw_nodes.size()
	_nodes_x.resize(node_count)
	_nodes_z.resize(node_count)
	for i: int in range(node_count):
		var pt: Array = raw_nodes[i]
		_nodes_x[i] = float(pt[0])
		_nodes_z[i] = float(pt[1])

	var raw_edges: Array = data.get("edges", [])
	edge_count = raw_edges.size()
	_edges_u.resize(edge_count)
	_edges_v.resize(edge_count)
	_edges_len.resize(edge_count)
	_edges_flags.resize(edge_count)
	_edges_street.resize(edge_count)
	_edges_way.resize(edge_count)
	for i: int in range(edge_count):
		var e: Array = raw_edges[i]
		_edges_u[i] = int(e[0])
		_edges_v[i] = int(e[1])
		_edges_len[i] = float(e[2])
		_edges_flags[i] = int(e[3])
		_edges_street[i] = int(e[4])
		_edges_way[i] = int(e[5])

	for d in data.get("destinations", []):
		if d is Dictionary:
			_destinations.append(d.duplicate(true))


func _load_legacy_network(data: Dictionary) -> void:
	var id_to_idx := {}
	var street_to_idx := {}
	var raw_nodes: Array = data.get("nodes", [])
	node_count = raw_nodes.size()
	_nodes_x.resize(node_count)
	_nodes_z.resize(node_count)
	for i: int in range(node_count):
		var n: Dictionary = raw_nodes[i]
		id_to_idx[str(n.id)] = i
		_nodes_x[i] = float(n.xz[0])
		_nodes_z[i] = float(n.xz[1])

	var raw_edges: Array = data.get("edges", [])
	var valid_edges: Array = []
	for e: Dictionary in raw_edges:
		var a := str(e.get("a", ""))
		var b := str(e.get("b", ""))
		if not id_to_idx.has(a) or not id_to_idx.has(b):
			continue
		var u: int = id_to_idx[a]
		var v: int = id_to_idx[b]
		if u == v:
			continue
		var s_name := str(e.get("name", "Unnamed street"))
		if not street_to_idx.has(s_name):
			street_to_idx[s_name] = _streets.size()
			_streets.append(s_name)
		var flags := 0
		var car_ok := bool(e.get("car", true))
		var foot_ok := bool(e.get("foot", true))
		if bool(e.get("forward", true)):
			if car_ok:
				flags |= FLAG_CAR_FWD
			if foot_ok:
				flags |= FLAG_FOOT_FWD
		if bool(e.get("backward", true)):
			if car_ok:
				flags |= FLAG_CAR_BWD
			if foot_ok:
				flags |= FLAG_FOOT_BWD
		if bool(e.get("freeway", false)):
			flags |= FLAG_FREEWAY
		var length := Vector2(_nodes_x[u], _nodes_z[u]).distance_to(Vector2(_nodes_x[v], _nodes_z[v]))
		valid_edges.append([u, v, length, flags, street_to_idx[s_name], int(e.get("way", 0))])

	edge_count = valid_edges.size()
	_edges_u.resize(edge_count)
	_edges_v.resize(edge_count)
	_edges_len.resize(edge_count)
	_edges_flags.resize(edge_count)
	_edges_street.resize(edge_count)
	_edges_way.resize(edge_count)
	for i: int in range(edge_count):
		var row: Array = valid_edges[i]
		_edges_u[i] = row[0]
		_edges_v[i] = row[1]
		_edges_len[i] = row[2]
		_edges_flags[i] = row[3]
		_edges_street[i] = row[4]
		_edges_way[i] = row[5]


func _build_indices() -> void:
	var temp_adj := []
	var temp_in := []
	temp_adj.resize(node_count)
	temp_in.resize(node_count)
	for i: int in range(node_count):
		temp_adj[i] = []
		temp_in[i] = []

	for e: int in range(edge_count):
		var u := _edges_u[e]
		var v := _edges_v[e]
		var flags := _edges_flags[e]
		if (flags & (FLAG_CAR_FWD | FLAG_FOOT_FWD)) != 0:
			temp_adj[u].append([e, v, true])
			temp_in[v].append([e, u, true])
		if (flags & (FLAG_CAR_BWD | FLAG_FOOT_BWD)) != 0:
			temp_adj[v].append([e, u, false])
			temp_in[u].append([e, v, false])

	_adj = temp_adj
	_adj_in = temp_in
	for i: int in range(node_count):
		var cell := Vector2i(floori(_nodes_x[i] / GRID_CELL_M), floori(_nodes_z[i] / GRID_CELL_M))
		if not _grid.has(cell):
			_grid[cell] = PackedInt32Array()
		var arr: PackedInt32Array = _grid[cell]
		arr.append(i)
		_grid[cell] = arr
	for e: int in range(edge_count):
		var u := _edges_u[e]
		var v := _edges_v[e]
		var mx := (_nodes_x[u] + _nodes_x[v]) * 0.5
		var mz := (_nodes_z[u] + _nodes_z[v]) * 0.5
		var cell := Vector2i(floori(mx / GRID_CELL_M), floori(mz / GRID_CELL_M))
		if not _edge_grid.has(cell):
			_edge_grid[cell] = PackedInt32Array()
		var earr: PackedInt32Array = _edge_grid[cell]
		earr.append(e)
		_edge_grid[cell] = earr


func nearby_edges(center_xz: Vector2, radius_m: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not loaded:
		return out
	var r_cells := ceili(radius_m / GRID_CELL_M)
	var center := Vector2i(floori(center_xz.x / GRID_CELL_M), floori(center_xz.y / GRID_CELL_M))
	for gx: int in range(center.x - r_cells, center.x + r_cells + 1):
		for gz: int in range(center.y - r_cells, center.y + r_cells + 1):
			var cell := Vector2i(gx, gz)
			if _edge_grid.has(cell):
				out.append_array(_edge_grid[cell])
	return out


func verify_generation(expected_manifest_sha256: String, expected_generation_hash: String = "") -> bool:
	# An unverifiable graph (legacy load, missing hash, or missing expectation) is never trusted.
	if not loaded or generation_hash.is_empty() or expected_manifest_sha256.is_empty():
		return false
	if scene_manifest_sha256 != expected_manifest_sha256:
		return false
	if not expected_generation_hash.is_empty():
		if expected_generation_hash.begins_with("free_drive_"):
			if scene_generation != expected_generation_hash:
				return false
		elif generation_hash != expected_generation_hash:
			return false
	return true
func get_destinations() -> Array[Dictionary]:
	return _destinations


func get_node_xz(idx: int) -> Vector2:
	return Vector2(_nodes_x[idx], _nodes_z[idx])


func get_street_name(edge_idx: int) -> String:
	var s_idx := _edges_street[edge_idx]
	if s_idx >= 0 and s_idx < _streets.size():
		return _streets[s_idx]
	return "Unnamed street"


func close_edge(edge_idx: int) -> void:
	_closed_edges[edge_idx] = true


func close_way(way_id: int) -> void:
	_closed_ways[way_id] = true


func close_street(street_name: String) -> void:
	_closed_streets[street_name] = true


func reopen_street(street_name: String) -> void:
	_closed_streets.erase(street_name)


func reopen_all() -> void:
	_closed_edges.clear()
	_closed_ways.clear()
	_closed_streets.clear()


func has_closures() -> bool:
	return not _closed_edges.is_empty() or not _closed_ways.is_empty() or not _closed_streets.is_empty()


func is_edge_closed_snapshot(edge_idx: int, closed_edges: Dictionary, closed_ways: Dictionary, closed_streets: Dictionary) -> bool:
	if closed_edges.has(edge_idx):
		return true
	if not closed_ways.is_empty() and closed_ways.has(_edges_way[edge_idx]):
		return true
	if not closed_streets.is_empty():
		var s_name := get_street_name(edge_idx)
		if closed_streets.has(s_name):
			return true
	return false


func is_edge_closed(edge_idx: int) -> bool:
	return is_edge_closed_snapshot(edge_idx, _closed_edges, _closed_ways, _closed_streets)


func _mode_allows(flags: int, is_forward: bool, mode: String, avoid_freeways: bool) -> bool:
	if avoid_freeways and (flags & FLAG_FREEWAY) != 0:
		return false
	if mode == "foot":
		return (flags & (FLAG_FOOT_FWD if is_forward else FLAG_FOOT_BWD)) != 0
	return (flags & (FLAG_CAR_FWD if is_forward else FLAG_CAR_BWD)) != 0


func nearest_node(pos_xz: Vector2, max_dist_m: float = DEFAULT_MAX_SNAP_M, mode: String = "car",
		avoid_freeways: bool = false, closed_edges: Dictionary = {}, closed_ways: Dictionary = {},
		closed_streets: Dictionary = {}, incoming: bool = false) -> int:
	if not loaded:
		return -1
	var best_idx := -1
	var best_d2 := max_dist_m * max_dist_m
	var radius_cells := ceili(max_dist_m / GRID_CELL_M)
	var center := Vector2i(floori(pos_xz.x / GRID_CELL_M), floori(pos_xz.y / GRID_CELL_M))
	for gx: int in range(center.x - radius_cells, center.x + radius_cells + 1):
		for gz: int in range(center.y - radius_cells, center.y + radius_cells + 1):
			var cell := Vector2i(gx, gz)
			if not _grid.has(cell):
				continue
			var list: PackedInt32Array = _grid[cell]
			for idx: int in list:
				var dx := _nodes_x[idx] - pos_xz.x
				var dz := _nodes_z[idx] - pos_xz.y
				var d2 := dx * dx + dz * dz
				if d2 >= best_d2:
					continue
				if _node_has_usable_edge(idx, mode, avoid_freeways, closed_edges, closed_ways, closed_streets, incoming):
					best_d2 = d2
					best_idx = idx
	return best_idx


func _node_has_usable_edge(idx: int, mode: String, avoid_freeways: bool,
		closed_edges: Dictionary, closed_ways: Dictionary, closed_streets: Dictionary,
		incoming: bool = false) -> bool:
	var steps: Array = _adj_in[idx] if incoming else _adj[idx]
	for step: Array in steps:
		var e_idx: int = step[0]
		var is_fwd: bool = step[2]
		if _mode_allows(_edges_flags[e_idx], is_fwd, mode, avoid_freeways):
			if not is_edge_closed_snapshot(e_idx, closed_edges, closed_ways, closed_streets):
				return true
	return false


func _merged_closures(base: Dictionary, extra: Variant) -> Dictionary:
	var merged := base.duplicate()
	if extra is Dictionary:
		for key: Variant in (extra as Dictionary).keys():
			merged[key] = true
	return merged


func _resolve_closures(options: Dictionary, closed_edges: Dictionary, closed_ways: Dictionary,
		closed_streets: Dictionary) -> Array:
	# Router closures stay in force; per-call options can only add closures.
	return [
		_merged_closures(closed_edges, options.get("closed_edges")),
		_merged_closures(closed_ways, options.get("closed_ways")),
		_merged_closures(closed_streets, options.get("closed_streets")),
	]


func compute_route(from_xz: Vector2, to_xz: Vector2, options: Dictionary = {}) -> Dictionary:
	var closures := _resolve_closures(options, _closed_edges, _closed_ways, _closed_streets)
	return _compute_route_snapshot(from_xz, to_xz, options, closures[0], closures[1], closures[2])


func request_route(from_xz: Vector2, to_xz: Vector2, options: Dictionary = {}) -> int:
	if _task_id != -1 and not WorkerThreadPool.is_task_completed(_task_id):
		WorkerThreadPool.wait_for_task_completion(_task_id)
	_async_request_id += 1
	var req_id := _async_request_id
	var opts := options.duplicate(true)
	var closures := _resolve_closures(opts, _closed_edges, _closed_ways, _closed_streets)
	var closed_edges: Dictionary = closures[0]
	var closed_ways: Dictionary = closures[1]
	var closed_streets: Dictionary = closures[2]
	_mutex.lock()
	_async_done = false
	_async_result = {}
	_mutex.unlock()
	_task_id = WorkerThreadPool.add_task(func() -> void:
		var res := _compute_route_snapshot(from_xz, to_xz, opts, closed_edges, closed_ways, closed_streets)
		res["request_id"] = req_id
		_mutex.lock()
		_async_result = res
		_async_done = true
		_mutex.unlock()
	)
	return req_id


func poll_async_route() -> Dictionary:
	_mutex.lock()
	var done := _async_done
	var res := _async_result
	if done:
		_async_done = false
	_mutex.unlock()
	if done and _task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	return res if done else {}


func _compute_route_snapshot(from_xz: Vector2, to_xz: Vector2, options: Dictionary,
		closed_edges: Dictionary, closed_ways: Dictionary, closed_streets: Dictionary) -> Dictionary:
	if not loaded:
		return {"ok": false, "reason": "unloaded", "message": "Road graph not loaded."}
	var mode: String = str(options.get("mode", "car"))
	var avoid_freeways: bool = bool(options.get("avoid_freeways", false))
	var max_snap_m: float = float(options.get("max_snap_m", DEFAULT_MAX_SNAP_M))
	var has_closures := not closed_edges.is_empty() or not closed_ways.is_empty() or not closed_streets.is_empty()

	# A start needs a usable outgoing arc; a destination needs a usable incoming arc, so one-way
	# dead ends can be destinations even though they can never be a start.
	var start_node := nearest_node(from_xz, max_snap_m, mode, avoid_freeways, closed_edges, closed_ways, closed_streets)
	if start_node < 0:
		if has_closures and nearest_node(from_xz, max_snap_m, mode, avoid_freeways) >= 0:
			return {"ok": false, "reason": "closed", "message": "Every drivable road near the start is closed."}
		return {"ok": false, "reason": "no_start_road", "message": "No drivable road near start."}
	var goal_node := nearest_node(to_xz, max_snap_m, mode, avoid_freeways, closed_edges, closed_ways, closed_streets, true)
	if goal_node < 0:
		if has_closures and nearest_node(to_xz, max_snap_m, mode, avoid_freeways, {}, {}, {}, true) >= 0:
			return {"ok": false, "reason": "closed", "message": "Every road to the destination is closed."}
		return {"ok": false, "reason": "disconnected", "message": "Destination is unreachable by " + ("foot" if mode == "foot" else "vehicle") + "."}

	if start_node == goal_node:
		var pt := get_node_xz(start_node)
		var pts := PackedVector2Array([pt])
		return {
			"ok": true,
			"mode": mode,
			"nodes": PackedInt32Array([start_node]),
			"edges": PackedInt32Array(),
			"points": pts,
			"total_m": 0.0,
			"turns": [{"kind": "arrive", "street": "", "distance_m": 0.0, "instruction": "Arrive at destination", "point": pt}],
			"cursor": 0,
			"destination_xz": to_xz,
			"destination_name": str(options.get("destination_name", "Destination")),
		}

	var g_score := PackedFloat32Array()
	g_score.resize(node_count)
	g_score.fill(INF)
	var parent_node := PackedInt32Array()
	parent_node.resize(node_count)
	parent_node.fill(-1)
	var parent_edge := PackedInt32Array()
	parent_edge.resize(node_count)
	parent_edge.fill(-1)
	var closed := PackedByteArray()
	closed.resize(node_count)

	g_score[start_node] = 0.0
	var gx := _nodes_x[goal_node]
	var gz := _nodes_z[goal_node]

	# Min-heap of [f_score, node_idx]
	var heap: Array = [[Vector2(_nodes_x[start_node], _nodes_z[start_node]).distance_to(Vector2(gx, gz)), start_node]]
	var found := false

	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var u: int = top[1]
		if u == goal_node:
			found = true
			break
		if closed[u] != 0:
			continue
		closed[u] = 1
		var g_u := g_score[u]
		var adj_u: Array = _adj[u]
		for step: Array in adj_u:
			var e_idx: int = step[0]
			var v: int = step[1]
			if closed[v] != 0:
				continue
			var is_fwd: bool = step[2]
			if not _mode_allows(_edges_flags[e_idx], is_fwd, mode, avoid_freeways):
				continue
			if is_edge_closed_snapshot(e_idx, closed_edges, closed_ways, closed_streets):
				continue
			var tentative_g := g_u + _edges_len[e_idx]
			if tentative_g < g_score[v]:
				g_score[v] = tentative_g
				parent_node[v] = u
				parent_edge[v] = e_idx
				var h := Vector2(_nodes_x[v], _nodes_z[v]).distance_to(Vector2(gx, gz))
				_heap_push(heap, [tentative_g + h, v])

	if not found:
		var reason := "closed" if (not closed_edges.is_empty() or not closed_ways.is_empty() or not closed_streets.is_empty()) else "disconnected"
		return {"ok": false, "reason": reason, "message": "No valid route to destination."}

	# Reconstruct path
	var rev_nodes := PackedInt32Array()
	var rev_edges := PackedInt32Array()
	var cur := goal_node
	while cur != -1:
		rev_nodes.append(cur)
		var pe := parent_edge[cur]
		if pe != -1:
			rev_edges.append(pe)
		cur = parent_node[cur]

	var n_len := rev_nodes.size()
	var node_path := PackedInt32Array()
	node_path.resize(n_len)
	var points := PackedVector2Array()
	points.resize(n_len)
	for i: int in range(n_len):
		var ni := rev_nodes[n_len - 1 - i]
		node_path[i] = ni
		points[i] = Vector2(_nodes_x[ni], _nodes_z[ni])

	var e_len := rev_edges.size()
	var edge_path := PackedInt32Array()
	edge_path.resize(e_len)
	var total_m := 0.0
	for i: int in range(e_len):
		var ei := rev_edges[e_len - 1 - i]
		edge_path[i] = ei
		total_m += _edges_len[ei]

	var dest_name := str(options.get("destination_name", "Destination"))
	var turns := _build_turns(points, edge_path, dest_name)

	return {
		"ok": true,
		"mode": mode,
		"avoid_freeways": avoid_freeways,
		"nodes": node_path,
		"edges": edge_path,
		"points": points,
		"total_m": total_m,
		"turns": turns,
		"cursor": 0,
		"destination_xz": to_xz,
		"destination_name": dest_name,
	}


func _build_turns(points: PackedVector2Array, edge_path: PackedInt32Array, dest_name: String) -> Array[Dictionary]:
	var turns: Array[Dictionary] = []
	if edge_path.is_empty():
		return turns
	var seg_dist := 0.0
	var prev_street := get_street_name(edge_path[0])
	var prev_dir := (points[1] - points[0]).normalized()
	for i: int in range(edge_path.size()):
		seg_dist += _edges_len[edge_path[i]]
		if i + 1 < edge_path.size():
			var next_street := get_street_name(edge_path[i + 1])
			var next_dir := (points[i + 2] - points[i + 1]).normalized()
			var dot := clampf(prev_dir.dot(next_dir), -1.0, 1.0)
			var angle_deg := rad_to_deg(acos(dot))
			var cross_y := prev_dir.x * next_dir.y - prev_dir.y * next_dir.x
			if next_street != prev_street or angle_deg >= 42.0:
				var kind := "straight"
				var verb := "Continue onto"
				if angle_deg >= 135.0:
					kind = "uturn"
					verb = "U-turn onto"
				elif angle_deg >= 58.0:
					kind = "right" if cross_y > 0.0 else "left"
					verb = "Turn right onto" if cross_y > 0.0 else "Turn left onto"
				elif angle_deg >= 25.0:
					kind = "slight_right" if cross_y > 0.0 else "slight_left"
					verb = "Bear right onto" if cross_y > 0.0 else "Bear left onto"
				turns.append({
					"kind": kind,
					"street": next_street,
					"edge_index": i + 1,
					"distance_along_m": seg_dist,
					"instruction": "%s %s" % [verb, next_street],
					"point": points[i + 1],
				})
			prev_street = next_street
			if next_dir.length_squared() > 0.001:
				prev_dir = next_dir
	turns.append({
		"kind": "arrive",
		"street": dest_name,
		"edge_index": edge_path.size(),
		"distance_along_m": seg_dist,
		"instruction": "Arrive at %s" % dest_name,
		"point": points[points.size() - 1],
	})
	return turns


func evaluate_progress(route: Dictionary, player_xz: Vector2,
		off_route_threshold_m: float = DEFAULT_OFF_ROUTE_M,
		arrival_radius_m: float = DEFAULT_ARRIVAL_M) -> Dictionary:
	if not bool(route.get("ok", false)):
		return {"valid": false}
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	var edges: PackedInt32Array = route.get("edges", PackedInt32Array())
	if points.size() < 2 or edges.is_empty():
		var goal: Vector2 = route.get("destination_xz", player_xz)
		var d := player_xz.distance_to(goal)
		return {
			"valid": true,
			"arrived": d <= arrival_radius_m,
			"off_route": false,
			"ahead_closed": false,
			"remaining_m": d,
			"next_turn": {"kind": "arrive", "instruction": "Arrive at " + str(route.get("destination_name", "Destination")), "distance_m": d},
		}

	var cursor := clampi(int(route.get("cursor", 0)), 0, edges.size() - 1)
	var search_start := maxi(0, cursor - 2)
	var search_end := mini(edges.size() - 1, cursor + 16)
	var best_seg := cursor
	var best_dist := INF
	var best_proj := points[cursor]

	for i: int in range(search_start, search_end + 1):
		var a := points[i]
		var b := points[i + 1]
		var proj := Geometry2D.get_closest_point_to_segment(player_xz, a, b)
		var d := player_xz.distance_to(proj)
		if d < best_dist:
			best_dist = d
			best_seg = i
			best_proj = proj

	# If player jumped far ahead/elsewhere on route, do a full scan once
	if best_dist > off_route_threshold_m:
		for i: int in range(edges.size()):
			var proj := Geometry2D.get_closest_point_to_segment(player_xz, points[i], points[i + 1])
			var d := player_xz.distance_to(proj)
			if d < best_dist:
				best_dist = d
				best_seg = i
				best_proj = proj

	route["cursor"] = best_seg

	var ahead_closed := false
	for i: int in range(best_seg, edges.size()):
		if is_edge_closed(edges[i]):
			ahead_closed = true
			break

	var along_from_start := 0.0
	for i: int in range(best_seg):
		along_from_start += _edges_len[edges[i]]
	along_from_start += points[best_seg].distance_to(best_proj)

	var remaining_m := maxf(0.0, float(route.get("total_m", 0.0)) - along_from_start)
	var arrived := remaining_m <= arrival_radius_m or player_xz.distance_to(points[points.size() - 1]) <= arrival_radius_m

	var turns: Array = route.get("turns", [])
	var next_turn := {"kind": "arrive", "instruction": "Arrive at destination", "distance_m": remaining_m}
	for t: Dictionary in turns:
		if int(t.get("edge_index", 0)) > best_seg or t.get("kind") == "arrive":
			var dist_to_turn := maxf(0.0, float(t.get("distance_along_m", remaining_m)) - along_from_start)
			next_turn = {
				"kind": t.get("kind", "straight"),
				"street": t.get("street", ""),
				"instruction": t.get("instruction", ""),
				"distance_m": dist_to_turn,
			}
			break

	return {
		"valid": true,
		"arrived": arrived,
		"off_route": best_dist > off_route_threshold_m,
		"distance_from_route_m": best_dist,
		"ahead_closed": ahead_closed,
		"remaining_m": remaining_m,
		"next_turn": next_turn,
		"closest_point": best_proj,
	}


static func format_distance(meters: float) -> String:
	if meters >= 402.336: # >= 0.25 miles
		return "%.1f mi" % (meters / 1609.344)
	if meters >= 100.0:
		return "%d m" % (roundi(meters / 10.0) * 10)
	return "%d m" % roundi(meters)


func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if heap[p][0] <= heap[i][0]:
			break
		var tmp = heap[p]
		heap[p] = heap[i]
		heap[i] = tmp
		i = p


func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var n := heap.size()
		var i := 0
		while true:
			var l := i * 2 + 1
			var r := l + 1
			var smallest := i
			if l < n and heap[l][0] < heap[smallest][0]:
				smallest = l
			if r < n and heap[r][0] < heap[smallest][0]:
				smallest = r
			if smallest == i:
				break
			var tmp = heap[i]
			heap[i] = heap[smallest]
			heap[smallest] = tmp
			i = smallest
	return top
