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
	# Fall back to the scene graph whenever a new street cook supersedes this one.
	var path := ProjectSettings.globalize_path("res://../../data/ring_gps.json").simplify_path()
	if FileAccess.file_exists(path) and FileAccess.file_exists(GRAPH_PATH):
		var base = JSON.parse_string(FileAccess.get_file_as_string(GRAPH_PATH))
		var extended = JSON.parse_string(FileAccess.get_file_as_string(path))
		if base is Dictionary and extended is Dictionary and extended.has("base_hash") and extended.base_hash == base.get("generation_hash") and load_from_dictionary(extended):
			return true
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
	node_count = 0
	edge_count = 0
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

	var ok := false
	if data.get("schema") == "rva-gps-graph/1":
		ok = _load_compact(data)
	elif data.has("nodes") and data.has("edges"):
		ok = _load_legacy_network(data)
	if not ok:
		# A rejected graph must leave no partial state behind.
		node_count = 0
		edge_count = 0
		_streets = PackedStringArray()
		_nodes_x = PackedFloat32Array()
		_nodes_z = PackedFloat32Array()
		_edges_u = PackedInt32Array()
		_edges_v = PackedInt32Array()
		_edges_len = PackedFloat32Array()
		_edges_flags = PackedInt32Array()
		_edges_street = PackedInt32Array()
		_edges_way = PackedInt64Array()
		scene_manifest_sha256 = ""
		scene_generation = ""
		generation_hash = ""
		return false

	_build_indices()
	loaded = node_count > 0 and edge_count > 0
	return loaded


func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


func _load_compact(data: Dictionary) -> bool:
	# Validate the whole graph before changing state. A malformed or truncated graph
	# must never load partially and route with guessed flags.
	var streets_raw: Variant = data.get("streets", [])
	var raw_nodes: Variant = data.get("nodes", null)
	var raw_edges: Variant = data.get("edges", null)
	var raw_dests: Variant = data.get("destinations", [])
	if not streets_raw is Array or not raw_nodes is Array or not raw_edges is Array or not raw_dests is Array:
		return false
	var street_list: Array = streets_raw
	var node_list: Array = raw_nodes
	var edge_list: Array = raw_edges
	var n_count := node_list.size()
	var e_count := edge_list.size()
	var street_count := street_list.size()
	if n_count == 0 or e_count == 0:
		return false

	var new_x := PackedFloat32Array()
	new_x.resize(n_count)
	var new_z := PackedFloat32Array()
	new_z.resize(n_count)
	for i: int in range(n_count):
		var pt: Variant = node_list[i]
		if not pt is Array or (pt as Array).size() < 2:
			return false
		var node_pt: Array = pt
		if not _is_number(node_pt[0]) or not _is_number(node_pt[1]):
			return false
		var fx := float(node_pt[0])
		var fz := float(node_pt[1])
		if not is_finite(fx) or not is_finite(fz):
			return false
		new_x[i] = fx
		new_z[i] = fz

	var new_u := PackedInt32Array()
	new_u.resize(e_count)
	var new_v := PackedInt32Array()
	new_v.resize(e_count)
	var new_len := PackedFloat32Array()
	new_len.resize(e_count)
	var new_flags := PackedInt32Array()
	new_flags.resize(e_count)
	var new_street := PackedInt32Array()
	new_street.resize(e_count)
	var new_way := PackedInt64Array()
	new_way.resize(e_count)
	for i: int in range(e_count):
		var e: Variant = edge_list[i]
		if not e is Array or (e as Array).size() < 6:
			return false
		var edge: Array = e
		for k: int in range(6):
			if not _is_number(edge[k]):
				return false
		var u := int(edge[0])
		var v := int(edge[1])
		var flags := int(edge[3])
		var s_idx := int(edge[4])
		var way_id := int(edge[5])
		if float(edge[0]) != float(u) or float(edge[1]) != float(v):
			return false
		if float(edge[3]) != float(flags) or float(edge[4]) != float(s_idx) or float(edge[5]) != float(way_id):
			return false
		if u < 0 or v < 0 or u >= n_count or v >= n_count or u == v:
			return false
		var length := float(edge[2])
		if not is_finite(length) or length < 0.0:
			return false
		if flags <= 0 or (flags & ~31) != 0:
			return false
		# Freeways never carry foot access.
		if (flags & FLAG_FREEWAY) != 0 and (flags & (FLAG_FOOT_FWD | FLAG_FOOT_BWD)) != 0:
			return false
		if s_idx < 0 or s_idx >= street_count:
			return false
		new_u[i] = u
		new_v[i] = v
		new_len[i] = length
		new_flags[i] = flags
		new_street[i] = s_idx
		new_way[i] = way_id

	scene_manifest_sha256 = str(data.get("scene_manifest_sha256", ""))
	scene_generation = str(data.get("scene_generation", ""))
	generation_hash = str(data.get("generation_hash", ""))
	for s: Variant in street_list:
		_streets.append(str(s))
	node_count = n_count
	_nodes_x = new_x
	_nodes_z = new_z
	edge_count = e_count
	_edges_u = new_u
	_edges_v = new_v
	_edges_len = new_len
	_edges_flags = new_flags
	_edges_street = new_street
	_edges_way = new_way
	for d: Variant in (raw_dests as Array):
		if d is Dictionary:
			_destinations.append((d as Dictionary).duplicate(true))
	return true


func _load_legacy_network(data: Dictionary) -> bool:
	# The scene road network is the emergency fallback when the compact graph is stale,
	# missing or malformed. Accept it only when every edge has explicit boolean direction
	# flags: a missing flag must never default to a two-way street.
	var raw_nodes: Variant = data.get("nodes", null)
	var raw_edges: Variant = data.get("edges", null)
	if not raw_nodes is Array or not raw_edges is Array:
		return false
	var node_list: Array = raw_nodes
	var edge_list: Array = raw_edges
	if node_list.is_empty() or edge_list.is_empty():
		return false
	var id_to_idx := {}
	var new_x := PackedFloat32Array()
	new_x.resize(node_list.size())
	var new_z := PackedFloat32Array()
	new_z.resize(node_list.size())
	for i: int in range(node_list.size()):
		var n: Variant = node_list[i]
		if not n is Dictionary:
			return false
		var node: Dictionary = n
		if not node.has("id") or not node.has("xz"):
			return false
		var nid := str(node.get("id", ""))
		if nid.is_empty() or id_to_idx.has(nid):
			return false
		var xz: Variant = node.get("xz")
		if not xz is Array or (xz as Array).size() < 2:
			return false
		var xz_arr: Array = xz
		if not _is_number(xz_arr[0]) or not _is_number(xz_arr[1]):
			return false
		var fx := float(xz_arr[0])
		var fz := float(xz_arr[1])
		if not is_finite(fx) or not is_finite(fz):
			return false
		id_to_idx[nid] = i
		new_x[i] = fx
		new_z[i] = fz

	var street_to_idx := {}
	var new_streets := PackedStringArray()
	var rows: Array = []
	for e: Variant in edge_list:
		if not e is Dictionary:
			return false
		var ed: Dictionary = e
		var a := str(ed.get("a", ""))
		var b := str(ed.get("b", ""))
		if not id_to_idx.has(a) or not id_to_idx.has(b):
			return false
		if not ed.has("forward") or not ed.has("backward"):
			return false
		if typeof(ed.get("forward")) != TYPE_BOOL or typeof(ed.get("backward")) != TYPE_BOOL:
			return false
		if ed.has("car") and typeof(ed.get("car")) != TYPE_BOOL:
			return false
		if ed.has("foot") and typeof(ed.get("foot")) != TYPE_BOOL:
			return false
		if ed.has("freeway") and typeof(ed.get("freeway")) != TYPE_BOOL:
			return false
		var u: int = id_to_idx[a]
		var v: int = id_to_idx[b]
		if u == v:
			return false
		var way_raw: Variant = ed.get("way", 0)
		if not _is_number(way_raw):
			return false
		var s_name := str(ed.get("name", "Unnamed street")).strip_edges()
		if s_name.is_empty():
			s_name = "Unnamed street"
		if not street_to_idx.has(s_name):
			street_to_idx[s_name] = new_streets.size()
			new_streets.append(s_name)
		var is_freeway := bool(ed.get("freeway", false))
		var car_ok := bool(ed.get("car", true))
		var foot_ok := bool(ed.get("foot", true)) and not is_freeway
		var flags := 0
		if bool(ed.get("forward")):
			if car_ok:
				flags |= FLAG_CAR_FWD
			if foot_ok:
				flags |= FLAG_FOOT_FWD
		if bool(ed.get("backward")):
			if car_ok:
				flags |= FLAG_CAR_BWD
			if foot_ok:
				flags |= FLAG_FOOT_BWD
		if is_freeway:
			flags |= FLAG_FREEWAY
		if flags == 0:
			continue
		var length := Vector2(new_x[u], new_z[u]).distance_to(Vector2(new_x[v], new_z[v]))
		if length < 0.05:
			continue
		rows.append([u, v, length, flags, street_to_idx[s_name], int(way_raw)])
	if rows.is_empty():
		return false

	_streets = new_streets
	node_count = node_list.size()
	_nodes_x = new_x
	_nodes_z = new_z
	edge_count = rows.size()
	_edges_u.resize(edge_count)
	_edges_v.resize(edge_count)
	_edges_len.resize(edge_count)
	_edges_flags.resize(edge_count)
	_edges_street.resize(edge_count)
	_edges_way.resize(edge_count)
	for i: int in range(edge_count):
		var row: Array = rows[i]
		_edges_u[i] = row[0]
		_edges_v[i] = row[1]
		_edges_len[i] = row[2]
		_edges_flags[i] = row[3]
		_edges_street[i] = row[4]
		_edges_way[i] = row[5]
	return true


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
		# A token that names a Free Drive scene generation ("free_drive_<hex>") must match the
		# scene generation recorded in the graph. Any other token is compared with generation_hash.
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
