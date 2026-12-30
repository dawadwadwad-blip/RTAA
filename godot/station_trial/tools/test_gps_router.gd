extends SceneTree
## Deterministic fixture-only regression tests for GPSRouter hardening.
## Every case uses a small synthetic compact graph: no real map data is needed.
## Run: godot --headless --path godot/station_trial --script res://tools/test_gps_router.gd

const GPS_ROUTER := preload("res://gps_router.gd")
const GPS_NAVIGATOR := preload("res://gps_navigator.gd")

const CAR_FWD := 1
const CAR_BWD := 2
const FOOT_FWD := 4
const FOOT_BWD := 8
const CAR_BOTH := 3


class FakeDriver extends Node:
	var on_foot := false
	var body := Node3D.new()
	var walker := Node3D.new()
	var network: Variant = null

	func _init() -> void:
		body.name = "Body"
		walker.name = "Walker"
		add_child(body)
		add_child(walker)

	func heading() -> Vector3:
		return Vector3(0.0, 0.0, -1.0)


var _failures: PackedStringArray = []
var _passed := 0
var _project_files: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)
		push_error("FAIL: " + label)


func _graph(nodes: Array, edges: Array, streets: Array = [], manifest_sha: String = "manifest-a",
		generation: String = "generation-a", scene_gen: String = "") -> Dictionary:
	var street_list: Array = streets if not streets.is_empty() else ["Main Street"]
	return {
		"schema": "rva-gps-graph/1",
		"scene_manifest_sha256": manifest_sha,
		"scene_generation": scene_gen,
		"generation_hash": generation,
		"streets": street_list,
		"nodes": nodes,
		"edges": edges,
		"destinations": [],
	}


func _detour_graph() -> Dictionary:
	# 0 -Main St- 1 -Main St- 2  with 0 -Detour Ave- 3 -Detour Ave- 2 (both two-way).
	return _graph(
		[[0.0, 0.0], [50.0, 0.0], [100.0, 0.0], [50.0, 60.0]],
		[
			[0, 1, 50.0, CAR_BOTH, 0, 20],
			[1, 2, 50.0, CAR_BOTH, 0, 20],
			[0, 3, 78.11, CAR_BOTH, 1, 21],
			[3, 2, 78.11, CAR_BOTH, 1, 21],
		],
		["Main Street", "Detour Avenue"])


func _wait_route(router, max_polls: int = 6000) -> Dictionary:
	var res := {}
	for _i: int in range(max_polls):
		res = router.poll_async_route()
		if not res.is_empty():
			break
		OS.delay_msec(1)
	return res


func _run() -> void:
	_test_destination_snaps_to_one_way_sink()
	_test_start_snap_requires_outgoing_arc()
	_test_foot_mode_destination_snap()
	_test_per_call_closures_merge_sync()
	_test_async_request_honors_call_closures()
	_test_closure_blocked_snap_reports_closed()
	_test_generation_verification_and_reload()
	_test_scene_generation_verification()
	_test_malformed_compact_graphs_rejected()
	_test_strict_legacy_network()
	_test_navigator_gate_and_fallback()
	for path: String in _project_files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	print("GPS_ROUTER_FIXTURE_SUMMARY passed=%d failed=%d" % [_passed, _failures.size()])
	if not _failures.is_empty():
		for failure: String in _failures:
			print("  FAILED: ", failure)
		quit(1)
		return
	quit(0)


func _test_destination_snaps_to_one_way_sink() -> void:
	var r := GPS_ROUTER.new()
	var data := _graph([[0.0, 0.0], [150.0, 0.0]], [[0, 1, 150.0, CAR_FWD, 0, 100]])
	_assert(r.load_from_dictionary(data), "Sink snap: load 150 m one-way fixture")
	_assert(r.nearest_node(Vector2(150.0, 0.0), 120.0, "car", false, {}, {}, {}, true) == 1,
		"Destination snap: one-way sink node is accepted through its incoming arc")
	_assert(r.nearest_node(Vector2(150.0, 0.0), 120.0, "car") == -1,
		"Start snap: one-way sink node is rejected when no other node is in range")
	var route := r.compute_route(Vector2(0.0, 0.0), Vector2(150.0, 0.0), {"mode": "car"})
	_assert(bool(route.get("ok", false)), "One-way sink destination: route succeeds")
	_assert(is_equal_approx(float(route.get("total_m", 0.0)), 150.0), "One-way sink destination: full 150 m route")
	var pts: PackedVector2Array = route.get("points", PackedVector2Array())
	_assert(pts.size() == 2 and pts[pts.size() - 1].is_equal_approx(Vector2(150.0, 0.0)),
		"One-way sink destination: route ends at the destination node")
	var progress := r.evaluate_progress(route, Vector2(150.0, 0.0))
	_assert(bool(progress.get("arrived", false)), "One-way sink destination: arrival registered at destination")
	var near_route := r.compute_route(Vector2(0.0, 0.0), Vector2(145.0, 0.0), {"mode": "car"})
	_assert(bool(near_route.get("ok", false)) and is_equal_approx(float(near_route.get("total_m", 0.0)), 150.0),
		"One-way sink destination: point 5 m before the sink still maps to the sink node")


func _test_start_snap_requires_outgoing_arc() -> void:
	var r := GPS_ROUTER.new()
	var data := _graph(
		[[0.0, 0.0], [150.0, 0.0], [200.0, 0.0], [300.0, 0.0]],
		[[0, 1, 150.0, CAR_FWD, 0, 100], [2, 3, 100.0, CAR_BOTH, 0, 101]])
	_assert(r.load_from_dictionary(data), "Start snap: load fixture")
	_assert(r.nearest_node(Vector2(150.0, 0.0), 120.0, "car") == 2,
		"Start snap: one-way sink is skipped in favour of a road with an outgoing arc")
	var route := r.compute_route(Vector2(150.0, 0.0), Vector2(300.0, 0.0), {"mode": "car"})
	_assert(bool(route.get("ok", false)), "Start snap: route works from a position beside a one-way sink")
	var isolated := GPS_ROUTER.new()
	_assert(isolated.load_from_dictionary(_graph([[0.0, 0.0], [150.0, 0.0]], [[0, 1, 150.0, CAR_FWD, 0, 100]])),
		"Start snap: load single one-way fixture")
	var blocked := isolated.compute_route(Vector2(150.0, 0.0), Vector2(0.0, 0.0), {"mode": "car"})
	_assert(not bool(blocked.get("ok", false)) and str(blocked.get("reason", "")) == "no_start_road",
		"Start snap: sink with no alternative road in range returns no_start_road")


func _test_foot_mode_destination_snap() -> void:
	var r := GPS_ROUTER.new()
	var data := _graph(
		[[0.0, 0.0], [30.0, 0.0], [180.0, 0.0]],
		[
			[0, 1, 30.0, CAR_FWD | CAR_BWD | FOOT_FWD | FOOT_BWD, 0, 100],
			[1, 2, 150.0, FOOT_FWD, 1, 200],
		],
		["Main Street", "Park Path"])
	_assert(r.load_from_dictionary(data), "Foot destination: load fixture")
	var car_route := r.compute_route(Vector2(0.0, 0.0), Vector2(180.0, 0.0), {"mode": "car"})
	_assert(not bool(car_route.get("ok", false)) and str(car_route.get("reason", "")) == "disconnected",
		"Foot destination: car route cannot reach the end of a foot-only path")
	var foot_route := r.compute_route(Vector2(0.0, 0.0), Vector2(180.0, 0.0), {"mode": "foot"})
	_assert(bool(foot_route.get("ok", false)) and is_equal_approx(float(foot_route.get("total_m", 0.0)), 180.0),
		"Foot destination: foot route reaches the foot-only sink node")


func _test_per_call_closures_merge_sync() -> void:
	var r := GPS_ROUTER.new()
	_assert(r.load_from_dictionary(_detour_graph()), "Closures: load detour fixture")
	var call_only := r.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car", "closed_edges": {0: true}})
	var call_edges: PackedInt32Array = call_only.get("edges", PackedInt32Array())
	_assert(bool(call_only.get("ok", false)) and not (0 in call_edges) and 2 in call_edges and 3 in call_edges,
		"Closures: per-call closed_edges is applied when the router has no closures")
	r.close_edge(0)
	var merged := r.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car", "closed_edges": {1: true}})
	var merged_edges: PackedInt32Array = merged.get("edges", PackedInt32Array())
	_assert(bool(merged.get("ok", false)) and not (0 in merged_edges) and not (1 in merged_edges),
		"Closures: per-call closed_edges adds to router closures instead of replacing them")
	r.close_street("Detour Avenue")
	var both_closed := r.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0),
		{"mode": "car", "closed_streets": {"Main Street": true}})
	_assert(not bool(both_closed.get("ok", false)) and str(both_closed.get("reason", "")) == "closed",
		"Closures: router street closure plus per-call street closure closes every route")
	var fresh := GPS_ROUTER.new()
	_assert(fresh.load_from_dictionary(_detour_graph()), "Closures: reload detour fixture")
	var street_only := fresh.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0),
		{"mode": "car", "closed_streets": {"Main Street": true}})
	var street_edges: PackedInt32Array = street_only.get("edges", PackedInt32Array())
	_assert(bool(street_only.get("ok", false)) and 2 in street_edges and 3 in street_edges,
		"Closures: per-call closed_streets forces the Detour Avenue route")


func _test_async_request_honors_call_closures() -> void:
	var r := GPS_ROUTER.new()
	_assert(r.load_from_dictionary(_detour_graph()), "Async closures: load detour fixture")
	var req := r.request_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car", "closed_edges": {0: true}})
	var res := _wait_route(r)
	var edges: PackedInt32Array = res.get("edges", PackedInt32Array())
	_assert(int(res.get("request_id", -1)) == req and bool(res.get("ok", false)) and edges == PackedInt32Array([2, 3]),
		"Async closures: per-call closed_edges is honoured by the worker-thread route")
	var req2 := r.request_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0),
		{"mode": "car", "closed_streets": {"Main Street": true, "Detour Avenue": true}})
	var res2 := _wait_route(r)
	_assert(int(res2.get("request_id", -1)) == req2 and not bool(res2.get("ok", false))
		and str(res2.get("reason", "")) == "closed",
		"Async closures: per-call street closures block the worker-thread route")
	r.close_edge(0)
	var req3 := r.request_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"})
	var res3 := _wait_route(r)
	_assert(int(res3.get("request_id", -1)) == req3 and bool(res3.get("ok", false))
		and not (0 in res3.get("edges", PackedInt32Array())),
		"Async closures: router-level closure snapshot is excluded by the worker-thread route")


func _test_closure_blocked_snap_reports_closed() -> void:
	var start_closed := GPS_ROUTER.new()
	var one_edge := _graph([[0.0, 0.0], [60.0, 0.0]], [[0, 1, 60.0, CAR_BOTH, 0, 10]])
	_assert(start_closed.load_from_dictionary(one_edge), "Closed snap: load single-edge fixture")
	start_closed.close_edge(0)
	var res := start_closed.compute_route(Vector2(0.0, 0.0), Vector2(60.0, 0.0), {"mode": "car"})
	_assert(not bool(res.get("ok", false)) and str(res.get("reason", "")) == "closed",
		"Closed snap: closure at the start reports closed, not no_start_road")

	var goal_closed := GPS_ROUTER.new()
	var goal_fixture := _graph(
		[[0.0, 0.0], [10.0, 0.0], [500.0, 0.0]],
		[[0, 1, 10.0, CAR_BOTH, 0, 10], [1, 2, 490.0, CAR_FWD, 1, 11]],
		["Main Street", "Long One Way"])
	_assert(goal_closed.load_from_dictionary(goal_fixture), "Closed snap: load goal fixture")
	var res_goal := goal_closed.compute_route(Vector2(0.0, 0.0), Vector2(500.0, 0.0),
		{"mode": "car", "closed_edges": {1: true}})
	_assert(not bool(res_goal.get("ok", false)) and str(res_goal.get("reason", "")) == "closed",
		"Closed snap: closure at the destination reports closed, not disconnected")

	var open_goal := goal_closed.compute_route(Vector2(0.0, 0.0), Vector2(500.0, 0.0), {"mode": "car"})
	_assert(bool(open_goal.get("ok", false)) and is_equal_approx(float(open_goal.get("total_m", 0.0)), 500.0),
		"Closed snap: the same destination routes when the long one-way edge is open")


func _test_generation_verification_and_reload() -> void:
	var r := GPS_ROUTER.new()
	var g1 := _graph([[0.0, 0.0], [50.0, 0.0]], [[0, 1, 50.0, CAR_BOTH, 0, 10]], ["Main Street"], "manifest-a", "gen-a")
	_assert(r.load_from_dictionary(g1), "Generation: load graph generation A")
	_assert(r.verify_generation("manifest-a"), "Generation: matching manifest verifies")
	_assert(r.verify_generation("manifest-a", "gen-a"), "Generation: matching manifest and generation hash verify")
	_assert(not r.verify_generation("manifest-b"), "Generation: stale manifest is rejected")
	_assert(not r.verify_generation("manifest-a", "gen-b"), "Generation: stale generation hash is rejected")
	_assert(not r.verify_generation(""), "Generation: missing expected manifest is rejected")
	var no_hash := _graph([[0.0, 0.0], [50.0, 0.0]], [[0, 1, 50.0, CAR_BOTH, 0, 10]], ["Main Street"], "manifest-a", "")
	var r_nohash := GPS_ROUTER.new()
	_assert(r_nohash.load_from_dictionary(no_hash) and not r_nohash.verify_generation("manifest-a"),
		"Generation: graph without generation_hash is rejected")
	var legacy := GPS_ROUTER.new()
	var legacy_data := {
		"nodes": [{"id": "0", "xz": [0.0, 0.0]}, {"id": "1", "xz": [50.0, 0.0]}],
		"edges": [{"a": "0", "b": "1", "name": "Main Street", "way": 10, "forward": true, "backward": true}],
	}
	_assert(legacy.load_from_dictionary(legacy_data), "Generation: legacy scene network loads")
	_assert(not legacy.verify_generation("manifest-a"), "Generation: legacy scene network is never reported as verified")
	r.close_edge(0)
	_assert(r.has_closures(), "Reload: closure registered before reload")
	var g2 := _graph([[0.0, 0.0], [50.0, 0.0]], [[0, 1, 50.0, CAR_BOTH, 0, 11]], ["Main Street"], "manifest-b", "gen-b")
	_assert(r.load_from_dictionary(g2), "Reload: load graph generation B")
	_assert(not r.has_closures(), "Reload: closures are cleared when a new graph is loaded")
	_assert(r.verify_generation("manifest-b", "gen-b") and not r.verify_generation("manifest-a", "gen-a"),
		"Reload: new generation verifies and the previous generation is rejected")


func _test_scene_generation_verification() -> void:
	var g := _graph([[0.0, 0.0], [50.0, 0.0]], [[0, 1, 50.0, CAR_BOTH, 0, 10]], ["Main Street"], "manifest-a", "gen-a")
	var r_missing := GPS_ROUTER.new()
	_assert(r_missing.load_from_dictionary(g) and not r_missing.verify_generation("manifest-a", "free_drive_0123456789abcdef"),
		"Scene generation: graph without scene_generation is rejected for a generation token")
	var sg_data: Dictionary = g.duplicate(true)
	sg_data["scene_generation"] = "free_drive_0123456789abcdef"
	var r_sg := GPS_ROUTER.new()
	_assert(r_sg.load_from_dictionary(sg_data), "Scene generation: load graph with scene generation")
	_assert(r_sg.verify_generation("manifest-a", "free_drive_0123456789abcdef"), "Scene generation: matching scene generation verifies")
	_assert(not r_sg.verify_generation("manifest-a", "free_drive_ffffffffffffffff"), "Scene generation: stale scene generation is rejected")
	_assert(not r_sg.verify_generation("manifest-b", "free_drive_0123456789abcdef"),
		"Scene generation: matching generation with stale manifest is rejected")
	_assert(not r_sg.verify_generation("manifest-a", "gen-b"), "Scene generation: wrong generation hash token is rejected")
	_assert(r_sg.verify_generation("manifest-a", "gen-a"), "Scene generation: matching generation hash token still verifies")


func _compact_gen_graph(scene_gen: String, manifest: String = "manifest-a") -> Dictionary:
	var g := _graph(
		[[0.0, 0.0], [100.0, 0.0], [100.0, 100.0], [0.0, 100.0]],
		[
			[0, 1, 100.0, CAR_FWD, 0, 1],
			[1, 2, 100.0, CAR_BOTH, 1, 2],
			[2, 3, 100.0, CAR_BOTH, 2, 3],
			[3, 0, 100.0, CAR_BOTH, 3, 4],
		],
		["OneWay East", "South St", "Return West", "North St"],
		manifest, "gen-a", scene_gen)
	g["destinations"] = [{"id": "east", "name": "East End", "neighborhood": "Test", "xz": [100.0, 0.0]}]
	return g


func _test_malformed_compact_graphs_rejected() -> void:
	var base := _detour_graph()
	var ok := GPS_ROUTER.new()
	_assert(ok.load_from_dictionary(base), "Compact validation: base fixture loads")
	_assert(bool(ok.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"}).get("ok", false)),
		"Compact validation: base fixture routes before rejection checks")
	_assert(not ok.load_from_dictionary({}), "Compact validation: empty dictionary is rejected")
	_assert(not ok.loaded and ok.node_count == 0 and ok.edge_count == 0 and ok._streets.is_empty(),
		"Compact validation: rejected load clears counts and streets")
	_assert(not ok.verify_generation("manifest-a") and ok.generation_hash.is_empty(),
		"Compact validation: rejected load clears generation data")
	_assert(str(ok.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"}).get("reason", "")) == "unloaded",
		"Compact validation: rejected load cannot route")

	var freeway_foot := GPS_ROUTER.FLAG_FREEWAY | CAR_BOTH | FOOT_FWD
	var mutators := [
		["nodes not array", func(d: Dictionary) -> void: d["nodes"] = {}],
		["edges not array", func(d: Dictionary) -> void: d["edges"] = "x"],
		["streets not array", func(d: Dictionary) -> void: d["streets"] = 5],
		["destinations not array", func(d: Dictionary) -> void: d["destinations"] = {}],
		["empty nodes", func(d: Dictionary) -> void: d["nodes"] = []],
		["empty edges", func(d: Dictionary) -> void: d["edges"] = []],
		["node not array", func(d: Dictionary) -> void: d["nodes"][0] = 5.0],
		["node too short", func(d: Dictionary) -> void: d["nodes"][0] = [0.0]],
		["node string coord", func(d: Dictionary) -> void: d["nodes"][0] = ["0", 0.0]],
		["node NaN coord", func(d: Dictionary) -> void: d["nodes"][0] = [NAN, 0.0]],
		["node INF coord", func(d: Dictionary) -> void: d["nodes"][0] = [0.0, INF]],
		["edge not array", func(d: Dictionary) -> void: d["edges"][0] = {"u": 0}],
		["edge too short", func(d: Dictionary) -> void: d["edges"][0] = [0, 1, 50.0, CAR_BOTH, 0]],
		["edge string length", func(d: Dictionary) -> void: d["edges"][0][2] = "50"],
		["edge NaN length", func(d: Dictionary) -> void: d["edges"][0][2] = NAN],
		["edge negative length", func(d: Dictionary) -> void: d["edges"][0][2] = -1.0],
		["edge u out of range", func(d: Dictionary) -> void: d["edges"][0][0] = 4],
		["edge v out of range", func(d: Dictionary) -> void: d["edges"][0][1] = 99],
		["edge negative u", func(d: Dictionary) -> void: d["edges"][0][0] = -1],
		["edge self loop", func(d: Dictionary) -> void: d["edges"][0][1] = 0],
		["edge fractional u", func(d: Dictionary) -> void: d["edges"][0][0] = 0.5],
		["edge zero flags", func(d: Dictionary) -> void: d["edges"][0][3] = 0],
		["edge unknown flag bit", func(d: Dictionary) -> void: d["edges"][0][3] = CAR_BOTH | 32],
		["edge negative flags", func(d: Dictionary) -> void: d["edges"][0][3] = -1],
		["freeway with foot access", func(d: Dictionary) -> void: d["edges"][0][3] = freeway_foot],
		["street index out of range", func(d: Dictionary) -> void: d["edges"][0][4] = 2],
		["street index negative", func(d: Dictionary) -> void: d["edges"][0][4] = -1],
		["fractional flags", func(d: Dictionary) -> void: d["edges"][0][3] = 1.5],
	]
	for case: Array in mutators:
		var data: Dictionary = base.duplicate(true)
		(case[1] as Callable).call(data)
		var router := GPS_ROUTER.new()
		var accepted := router.load_from_dictionary(data)
		_assert(not accepted and not router.loaded, "Compact validation: rejects " + str(case[0]))


func _test_strict_legacy_network() -> void:
	var base := {
		"nodes": [{"id": "0", "xz": [0.0, 0.0]}, {"id": "1", "xz": [100.0, 0.0]}, {"id": "2", "xz": [100.0, 100.0]}, {"id": "3", "xz": [0.0, 100.0]}],
		"edges": [
			{"a": "0", "b": "1", "name": "OneWay East", "way": 1, "forward": true, "backward": false},
			{"a": "1", "b": "2", "name": "South St", "way": 2, "forward": true, "backward": true},
			{"a": "2", "b": "3", "name": "Return West", "way": 3, "forward": true, "backward": true},
			{"a": "3", "b": "0", "name": "North St", "way": 4, "forward": true, "backward": true},
		],
	}
	var r := GPS_ROUTER.new()
	_assert(r.load_from_dictionary(base), "Legacy validation: explicit-flag network loads")
	_assert(is_equal_approx(float(r.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"}).get("total_m", 0.0)), 100.0),
		"Legacy validation: forward route follows the one-way edge")
	_assert(is_equal_approx(float(r.compute_route(Vector2(100.0, 0.0), Vector2(0.0, 0.0), {"mode": "car"}).get("total_m", 0.0)), 300.0),
		"Legacy validation: reverse route detours around the one-way edge")

	var mutators := [
		["nodes not array", func(d: Dictionary) -> void: d["nodes"] = {}],
		["edges not array", func(d: Dictionary) -> void: d["edges"] = "x"],
		["node not dictionary", func(d: Dictionary) -> void: d["nodes"][0] = [0.0, 0.0]],
		["node missing xz", func(d: Dictionary) -> void: d["nodes"][0].erase("xz")],
		["node bad xz", func(d: Dictionary) -> void: d["nodes"][0]["xz"] = ["0", 0.0]],
		["node duplicate id", func(d: Dictionary) -> void: d["nodes"][1]["id"] = "0"],
		["edge not dictionary", func(d: Dictionary) -> void: d["edges"][0] = ["0", "1"]],
		["edge dangling a", func(d: Dictionary) -> void: d["edges"][0]["a"] = "missing"],
		["edge dangling b", func(d: Dictionary) -> void: d["edges"][0]["b"] = "missing"],
		["edge self loop", func(d: Dictionary) -> void: d["edges"][1]["b"] = "1"],
		["edge without forward", func(d: Dictionary) -> void: d["edges"][0].erase("forward")],
		["edge without backward", func(d: Dictionary) -> void: d["edges"][0].erase("backward")],
		["edge non-bool forward", func(d: Dictionary) -> void: d["edges"][0]["forward"] = "true"],
		["edge non-bool backward", func(d: Dictionary) -> void: d["edges"][0]["backward"] = 1],
		["edge non-bool car", func(d: Dictionary) -> void: d["edges"][0]["car"] = "yes"],
		["edge non-bool foot", func(d: Dictionary) -> void: d["edges"][0]["foot"] = 1],
		["edge non-bool freeway", func(d: Dictionary) -> void: d["edges"][0]["freeway"] = "no"],
		["edge non-numeric way", func(d: Dictionary) -> void: d["edges"][0]["way"] = "one"],
	]
	for case: Array in mutators:
		var data: Dictionary = base.duplicate(true)
		(case[1] as Callable).call(data)
		var router := GPS_ROUTER.new()
		_assert(not router.load_from_dictionary(data) and not router.loaded,
			"Legacy validation: rejects " + str(case[0]))

	var no_access: Dictionary = base.duplicate(true)
	for e: Dictionary in no_access["edges"]:
		e["car"] = false
		e["foot"] = false
	var r_no_access := GPS_ROUTER.new()
	_assert(not r_no_access.load_from_dictionary(no_access), "Legacy validation: network with only zero-access edges is rejected")

	var freeway_net := {
		"nodes": [{"id": "0", "xz": [0.0, 0.0]}, {"id": "1", "xz": [200.0, 0.0]}],
		"edges": [{"a": "0", "b": "1", "name": "Bridge Freeway", "way": 9, "forward": true, "backward": true,
			"car": true, "foot": true, "freeway": true}],
	}
	var r_fw := GPS_ROUTER.new()
	_assert(r_fw.load_from_dictionary(freeway_net), "Legacy validation: freeway-only network loads")
	_assert(bool(r_fw.compute_route(Vector2(0.0, 0.0), Vector2(200.0, 0.0), {"mode": "car"}).get("ok", false)),
		"Legacy validation: car can use the freeway edge")
	_assert(not bool(r_fw.compute_route(Vector2(0.0, 0.0), Vector2(200.0, 0.0), {"mode": "foot"}).get("ok", false)),
		"Legacy validation: freeway edge never carries foot access")


func _write_user_text(name: String, text: String) -> String:
	var path := "user://" + name
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	_project_files.append(path)
	return path


func _write_user_json(name: String, data: Dictionary) -> String:
	return _write_user_text(name, JSON.stringify(data))


func _make_nav(manifest: String, generation: String, network: Variant, graph_path: String) -> Dictionary:
	var world := Node.new()
	root.add_child(world)
	if not manifest.is_empty():
		world.set_meta("source_manifest_sha256", manifest)
	if not generation.is_empty():
		world.set_meta("free_drive_generation", generation)
	var driver := FakeDriver.new()
	world.add_child(driver)
	if network != null:
		driver.network = network
	var nav = GPS_NAVIGATOR.new()
	world.add_child(nav)
	nav.setup(driver, null, graph_path)
	return {"world": world, "driver": driver, "nav": nav}


func _wait_nav_route(nav, max_polls: int = 4000) -> Dictionary:
	for _i: int in range(max_polls):
		nav.step(0.0)
		if int(nav._pending_req_id) == -1 and not nav.active_route.is_empty():
			break
		OS.delay_msec(1)
	return nav.active_route


func _test_navigator_gate_and_fallback() -> void:
	var manifest := "manifest-a"
	var generation := "free_drive_aaaaaaaaaaaaaaaa"
	var legacy := {
		"nodes": [{"id": "0", "xz": [0.0, 0.0]}, {"id": "1", "xz": [100.0, 0.0]}, {"id": "2", "xz": [100.0, 100.0]},
			{"id": "3", "xz": [0.0, 100.0]}, {"id": "4", "xz": [250.0, 250.0]}],
		"edges": [
			{"a": "0", "b": "1", "name": "OneWay East", "way": 1, "forward": true, "backward": false},
			{"a": "1", "b": "2", "name": "South St", "way": 2, "forward": true, "backward": true},
			{"a": "2", "b": "3", "name": "Return West", "way": 3, "forward": true, "backward": true},
			{"a": "3", "b": "0", "name": "North St", "way": 4, "forward": true, "backward": true},
		],
	}
	var good_path := _write_user_json("gps_test_good.json", _compact_gen_graph(generation, manifest))
	var stale_path := _write_user_json("gps_test_stale.json", _compact_gen_graph("free_drive_0000000000000000", manifest))
	var corrupt_path := _write_user_text("gps_test_corrupt.json", "{ not a graph")
	var missing_path := "user://gps_test_missing_file.json"

	# 1. Verified compact graph: navigation uses it, not the fallback network.
	var a := _make_nav(manifest, generation, legacy, good_path)
	var nav_a = a["nav"]
	_assert(nav_a.generation_verified and nav_a.navigation_available and not nav_a.fallback_active,
		"Navigator: matching manifest + scene generation enables the compact graph")
	_assert(nav_a.router.node_count == 4 and nav_a.router.scene_generation == generation,
		"Navigator: verified compact graph is the active router")
	_assert(bool(nav_a.set_destination_by_id("east")), "Navigator: verified graph exposes its built-in destinations")
	_wait_nav_route(nav_a)
	_assert(bool(nav_a.active_route.get("ok", false)) and is_equal_approx(float(nav_a.active_route.get("total_m", 0.0)), 100.0),
		"Navigator: verified graph routes to the built-in destination")
	(a["world"] as Node).queue_free()

	# 2. Stale graph (old map generation) + valid scene network: fallback enforces one-way rules.
	var b := _make_nav(manifest, generation, legacy, stale_path)
	var nav_b = b["nav"]
	_assert(not nav_b.generation_verified and nav_b.fallback_active and nav_b.navigation_available,
		"Navigator: stale scene generation is rejected and the validated scene network is the fallback")
	_assert(nav_b.router.node_count == 5 and nav_b.router.generation_hash.is_empty(),
		"Navigator: stale compact graph is not the active router")
	_assert(nav_b.get_destinations().is_empty() and not bool(nav_b.set_destination_by_id("east")),
		"Navigator: fallback network has no built-in destinations")
	var fb_fwd: Dictionary = nav_b.router.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"})
	var fb_rev: Dictionary = nav_b.router.compute_route(Vector2(100.0, 0.0), Vector2(0.0, 0.0), {"mode": "car"})
	_assert(bool(fb_fwd.get("ok", false)) and is_equal_approx(float(fb_fwd.get("total_m", 0.0)), 100.0)
		and bool(fb_rev.get("ok", false)) and is_equal_approx(float(fb_rev.get("total_m", 0.0)), 300.0),
		"Navigator: fallback network enforces the one-way edge in both directions")
	nav_b.set_custom_destination(Vector2(100.0, 0.0), "East End")
	_wait_nav_route(nav_b)
	_assert(bool(nav_b.active_route.get("ok", false)) and is_equal_approx(float(nav_b.active_route.get("total_m", 0.0)), 100.0),
		"Navigator: custom destination routes on the fallback network")
	(b["world"] as Node).queue_free()

	# 3. Manifest matches but the graph was built for another map generation.
	var c := _make_nav(manifest, "free_drive_bbbbbbbbbbbbbbbb", legacy, stale_path)
	_assert(not c["nav"].generation_verified and c["nav"].fallback_active,
		"Navigator: different scene generation rejects the graph even when the manifest matches")
	(c["world"] as Node).queue_free()

	# 4. A scene without free_drive_generation metadata cannot verify a compact graph.
	var d := _make_nav(manifest, "", legacy, good_path)
	_assert(not d["nav"].generation_verified and d["nav"].fallback_active,
		"Navigator: scene without free_drive_generation metadata rejects the compact graph")
	(d["world"] as Node).queue_free()
	var d2 := _make_nav(manifest, "", null, good_path)
	_assert(not d2["nav"].navigation_available and not d2["nav"].router.loaded,
		"Navigator: unverifiable graph without fallback network disables navigation")
	(d2["world"] as Node).queue_free()

	# 5. Missing or corrupt graph file falls back to the validated scene network.
	var e := _make_nav(manifest, generation, legacy, missing_path)
	_assert(not e["nav"].generation_verified and e["nav"].fallback_active and e["nav"].navigation_available,
		"Navigator: missing graph file falls back to the validated scene network")
	(e["world"] as Node).queue_free()
	var f := _make_nav(manifest, generation, legacy, corrupt_path)
	_assert(not f["nav"].generation_verified and f["nav"].fallback_active and f["nav"].navigation_available,
		"Navigator: corrupt graph file falls back to the validated scene network")
	(f["world"] as Node).queue_free()

	# 6. Missing, stale or corrupt graph and no safe fallback: navigation is disabled.
	var legacy_no_backward: Dictionary = legacy.duplicate(true)
	(legacy_no_backward["edges"][0] as Dictionary).erase("backward")
	var legacy_no_forward: Dictionary = legacy.duplicate(true)
	(legacy_no_forward["edges"][0] as Dictionary).erase("forward")
	var disabled_cases := [
		["missing graph", missing_path, null],
		["corrupt graph", corrupt_path, null],
		["stale graph with legacy edge missing backward flag", stale_path, legacy_no_backward],
		["stale graph with legacy edge missing forward flag", stale_path, legacy_no_forward],
		["stale graph with empty legacy network", stale_path, {}],
	]
	for case: Array in disabled_cases:
		var w := _make_nav(manifest, generation, case[2], str(case[1]))
		var nav = w["nav"]
		var disabled_ok: bool = ((not nav.navigation_available) and (not nav.fallback_active) and (not nav.generation_verified)
			and (not nav.router.loaded) and nav.get_destinations().is_empty() and (not bool(nav.set_destination_by_id("east"))))
		_assert(disabled_ok, "Navigator disabled: " + str(case[0]) + " leaves no active graph")
		nav.set_destination({"id": "pinned", "name": "Pinned", "xz": [100.0, 0.0]})
		nav.step(0.0)
		_assert(nav.active_destination.is_empty() and nav.active_route.is_empty() and int(nav._pending_req_id) == -1
			and nav.last_error == GPS_NAVIGATOR.NAV_DISABLED_MESSAGE,
			"Navigator disabled: " + str(case[0]) + " refuses set_destination with the disabled message")
		var unloaded: Dictionary = nav.router.compute_route(Vector2(0.0, 0.0), Vector2(100.0, 0.0), {"mode": "car"})
		_assert(not bool(unloaded.get("ok", false)) and str(unloaded.get("reason", "")) == "unloaded",
			"Navigator disabled: " + str(case[0]) + " router cannot compute a route")
		(w["world"] as Node).queue_free()
