extends SceneTree

const GRAPH_PATH := "res://assets/rva_gis/pilot/rva_gps_graph.json"

func _init() -> void:
	var router = load("res://gps_router.gd").new()
	if not router.load_default_graph():
		push_error("Failed to load GPS graph")
		quit(1)
		return
	print("LOADED nodes=%d edges=%d streets=%d" % [router.node_count, router.edge_count, router._streets.size()])

	var districts := [
		["Church Hill", -260.0, 220.0, -400.0, 140.0],
		["Shockoe Bottom", -820.0, -260.0, -340.0, 200.0],
		["Downtown", -1420.0, -820.0, -450.0, 220.0],
	]
	for d in districts:
		var name_d: String = d[0]
		var x0: float = d[1]
		var x1: float = d[2]
		var z0: float = d[3]
		var z1: float = d[4]
		var street_edges := {}
		var oneway_streets := {}
		var twoway_streets := {}
		var node_cnt := 0
		for i in range(router.node_count):
			var nx: float = router._nodes_x[i]
			var nz: float = router._nodes_z[i]
			if nx < x0 or nx > x1 or nz < z0 or nz > z1:
				continue
			node_cnt += 1
			for adj_e in router._adj[i]:
				var ei: int = adj_e[0]
				var fl: int = router._edges_flags[ei]
				if (fl & 16) != 0 or (fl & 3) == 0:
					continue
				var sname: String = router._streets[router._edges_street[ei]]
				street_edges[sname] = int(street_edges.get(sname, 0)) + 1
				if (fl & 3) == 3:
					twoway_streets[sname] = int(twoway_streets.get(sname, 0)) + 1
				else:
					oneway_streets[sname] = int(oneway_streets.get(sname, 0)) + 1
		var keys := street_edges.keys()
		keys.sort_custom(func(a, b): return int(street_edges[a]) > int(street_edges[b]))
		print("\n=== %s (nodes=%d) ===" % [name_d, node_cnt])
		for k in keys.slice(0, 14):
			print("  %s: total=%d twoway=%d oneway=%d" % [k, street_edges[k], int(twoway_streets.get(k, 0)), int(oneway_streets.get(k, 0))])

	# Check named destinations
	print("\n=== DESTINATIONS ===")
	for dest in router._destinations:
		print("  ", dest)

	quit(0)
