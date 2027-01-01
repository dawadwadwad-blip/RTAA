extends SceneTree
const Network := preload("res://tools/metro_network.gd")
var tracks := {}

func point(id: int, index: int) -> Vector2:
	var p: Array = tracks[id][index]
	return Vector2(p[0],p[2])

func _initialize() -> void:
	var gps := preload("res://gps_router.gd").new()
	if not gps.load_default_graph():
		quit(2)
		return
	Network.load_network()
	for w in Network.ways:
		tracks[int(w.id)] = w.pts
	var failures := 0
	for spec in [[-64024,18,561373262,2,-65000],[294874987,17,-64026,40,-65001],
			[-64062,24,294874987,16,-65002],[294874987,16,-64064,19,-65003],
			[-64036,36,502782285,2,-65100],[502782285,2,-64038,38,-65101],
			[-64078,7,502782285,2,-65102],[502782285,2,-64080,10,-65103],
			[123061030,28,-64036,44,-64125],[-64034,31,253547090,10,-64127],
			[123061030,28,-64082,42,-64129],[-64079,36,253547090,51,-64134]]:
		var a := point(spec[0],spec[1])
		var b := point(spec[2],spec[3])
		var nav := gps.compute_route(a,b)
		var used := []
		for e in nav.get("edges",[]):
			var way: int = gps._edges_way[e]
			if used.is_empty() or used.back()!=way:
				used.append(way)
		print("Route ",spec[4]," ",nav.ok," ",used)
		if not nav.ok or not used.has(spec[4]):
			failures += 1
	var edges := 0
	for i in gps.edge_count:
		var id: int = gps._edges_way[i]
		if id in [-65000,-65001,-65002,-65003,-65100,-65101,-65102,-65103,-64125,-64127,-64129,-64134]:
			edges += 1
			if gps._edges_flags[i] != 17: failures += 1
		elif id in [-65004,-65104] and gps._edges_flags[i] != 3:
			failures += 1
	print("Ramp edges ",edges," graph ",gps.generation_hash," failures ",failures)
	quit(1 if failures or edges == 0 else 0)
