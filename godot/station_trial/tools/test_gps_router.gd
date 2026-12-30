extends SceneTree
## Deterministic fixture-only regression tests for GPSRouter hardening.
## Every case uses a small synthetic compact graph: no real map data is needed.
## Run: godot --headless --path godot/station_trial --script res://tools/test_gps_router.gd

const GPS_ROUTER := preload("res://gps_router.gd")

const CAR_FWD := 1
const CAR_BWD := 2
const FOOT_FWD := 4
const FOOT_BWD := 8
const CAR_BOTH := 3

var _failures: PackedStringArray = []
var _passed := 0


func _initialize() -> void:
	_run.call_deferred()


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)
		push_error("FAIL: " + label)


func _graph(nodes: Array, edges: Array, streets: Array = [], manifest_sha: String = "manifest-a",
		generation: String = "generation-a") -> Dictionary:
	var street_list: Array = streets if not streets.is_empty() else ["Main Street"]
	return {
		"schema": "rva-gps-graph/1",
		"scene_manifest_sha256": manifest_sha,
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

	var sg_data: Dictionary = g1.duplicate(true)
	sg_data["scene_generation"] = "free_drive_0123456789abcdef"
	var r_sg = GPS_ROUTER.new()
	_assert(r_sg.load_from_dictionary(sg_data), "Generation: load graph with scene generation")
	_assert(r_sg.verify_generation("manifest-a", "free_drive_0123456789abcdef"), "Generation: matching scene generation verifies")
	_assert(not r_sg.verify_generation("manifest-a", "free_drive_ffffffffffffffff"), "Generation: stale scene generation is rejected")
	r.close_edge(0)
	_assert(r.has_closures(), "Reload: closure registered before reload")
	var g2 := _graph([[0.0, 0.0], [50.0, 0.0]], [[0, 1, 50.0, CAR_BOTH, 0, 11]], ["Main Street"], "manifest-b", "gen-b")
	_assert(r.load_from_dictionary(g2), "Reload: load graph generation B")
	_assert(not r.has_closures(), "Reload: closures are cleared when a new graph is loaded")
	_assert(r.verify_generation("manifest-b", "gen-b") and not r.verify_generation("manifest-a", "gen-a"),
		"Reload: new generation verifies and the previous generation is rejected")
