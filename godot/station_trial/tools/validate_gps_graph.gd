extends SceneTree
## Validates rva_gps_graph.json against actual cooked road & collision geometry
## in richmond_free_drive.tscn, flagging unsupported, disconnected, or misflagged edges.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const GPS_ROUTER := preload("res://gps_router.gd")
const REPORT_PATH := "res://../../reports/gps_graph_validation.json"


func _initialize() -> void:
	_validate.call_deferred()


func _validate() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	for _i: int in range(10):
		await physics_frame

	var driver := world.get_node("FreeDrive")
	var stream := world.get_node("GISLayers")
	var router = driver.gps.router

	# Preload all street/terrain cells in GISLayers without culling
	stream.load_radius_m = 10000.0
	stream.load_now(Vector3.ZERO)
	await physics_frame
	await physics_frame

	var space = driver.body.get_world_3d().direct_space_state
	var mask: int = driver.SUPPORT_MASK

	var unsupported_edges: Array = []
	var bad_access_edges: Array = []
	var supported_count := 0

	for e_idx: int in range(router.edge_count):
		var u: int = router._edges_u[e_idx]
		var v: int = router._edges_v[e_idx]
		var flags: int = router._edges_flags[e_idx]
		var p1 := Vector2(router._nodes_x[u], router._nodes_z[u])
		var p2 := Vector2(router._nodes_x[v], router._nodes_z[v])
		var mid := (p1 + p2) * 0.5

		# Check accessibility consistency
		var is_fw := (flags & GPS_ROUTER.FLAG_FREEWAY) != 0
		var has_foot := (flags & (GPS_ROUTER.FLAG_FOOT_FWD | GPS_ROUTER.FLAG_FOOT_BWD)) != 0
		if is_fw and has_foot:
			bad_access_edges.append({"edge": e_idx, "way": router._edges_way[e_idx], "street": router.get_street_name(e_idx), "reason": "freeway_allows_foot"})
		if flags == 0:
			bad_access_edges.append({"edge": e_idx, "way": router._edges_way[e_idx], "street": router.get_street_name(e_idx), "reason": "no_access_flags"})

		# Raycast against cooked collision geometry at midpoint
		var ray := PhysicsRayQueryParameters3D.create(Vector3(mid.x, 140.0, mid.y), Vector3(mid.x, -40.0, mid.y), mask)
		var hit: Dictionary = space.intersect_ray(ray)
		if hit.is_empty():
			unsupported_edges.append({
				"edge": e_idx,
				"way": router._edges_way[e_idx],
				"street": router.get_street_name(e_idx),
				"mid_xz": [snappedf(mid.x, 0.1), snappedf(mid.y, 0.1)],
			})
		else:
			supported_count += 1

	# Check car connectivity (reachability from Main Street Station)
	var spawn_arr: Array = driver.network.spawn_xz
	var start_node: int = router.nearest_node(Vector2(float(spawn_arr[0]), float(spawn_arr[1])), 120.0, "car")
	var fwd_reach := _bfs(router, start_node, true, "car")
	var bwd_reach := _bfs(router, start_node, false, "car")
	var disconnected_nodes := 0
	var dead_end_in := 0
	var dead_end_out := 0
	var isolated := 0
	for i: int in range(router.node_count):
		var f_ok := fwd_reach.has(i)
		var b_ok := bwd_reach.has(i)
		if not f_ok or not b_ok:
			disconnected_nodes += 1
			if not f_ok and not b_ok:
				isolated += 1
			elif not f_ok:
				dead_end_in += 1
			else:
				dead_end_out += 1

	var report := {
		"scene_manifest_sha256": world.get_meta("source_manifest_sha256", ""),
		"node_count": router.node_count,
		"edge_count": router.edge_count,
		"supported_edges": supported_count,
		"unsupported_edges_count": unsupported_edges.size(),
		"unsupported_edges_sample": unsupported_edges.slice(0, 25),
		"bad_access_edges_count": bad_access_edges.size(),
		"bad_access_edges_sample": bad_access_edges.slice(0, 25),
		"disconnected_car_nodes": disconnected_nodes,
		"isolated_car_nodes": isolated,
		"oneway_entry_only_nodes": dead_end_in,
		"oneway_exit_only_nodes": dead_end_out,
	}
	var out_path := ProjectSettings.globalize_path(REPORT_PATH).simplify_path()
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()

	print("GPS_GRAPH_VALIDATION nodes=%d edges=%d supported=%d unsupported=%d bad_access=%d disconnected_car_nodes=%d (isolated=%d entry_only=%d exit_only=%d)" % [
		router.node_count, router.edge_count, supported_count,
		unsupported_edges.size(), bad_access_edges.size(), disconnected_nodes,
		isolated, dead_end_in, dead_end_out
	])
	world.queue_free()
	quit(0)


func _bfs(router, start: int, forward: bool, mode: String) -> Dictionary:
	var seen := {}
	if start < 0:
		return seen
	# Build directed adjacency for forward or reverse BFS
	var adj := []
	adj.resize(router.node_count)
	for i: int in range(router.node_count):
		adj[i] = []
	for e: int in range(router.edge_count):
		var u: int = router._edges_u[e]
		var v: int = router._edges_v[e]
		var flags: int = router._edges_flags[e]
		var car_f := (flags & GPS_ROUTER.FLAG_CAR_FWD) != 0
		var car_b := (flags & GPS_ROUTER.FLAG_CAR_BWD) != 0
		if mode == "car":
			if car_f:
				if forward:
					adj[u].append(v)
				else:
					adj[v].append(u)
			if car_b:
				if forward:
					adj[v].append(u)
				else:
					adj[u].append(v)
	var q: Array[int] = [start]
	seen[start] = true
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for nxt: int in adj[cur]:
			if not seen.has(nxt):
				seen[nxt] = true
				q.append(nxt)
	return seen
