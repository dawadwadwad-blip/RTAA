extends SceneTree
## Verification suite for RTAA GPS navigation.
## Clearly separates FIXTURE TESTS (synthetic graphs) from ACTUAL MAP TESTS
## (real rva_gps_graph.json + live richmond_free_drive.tscn scene).

const GPS_ROUTER := preload("res://gps_router.gd")
const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

func _scene_path() -> String:
	var override := OS.get_environment("RVA_FREE_DRIVE_TEST_SCENE")
	return override if not override.is_empty() else SCENE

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


func _run() -> void:
	print("=== [1/2] FIXTURE TESTS (Synthetic Graphs) ===")
	_run_fixture_tests()

	print("=== [2/2] ACTUAL MAP TESTS (Expanded Richmond Graph & Live Scene) ===")
	await _run_actual_map_tests()

	print("GPS_VERIFY_SUMMARY passed=%d failed=%d" % [_passed, _failures.size()])
	if not _failures.is_empty():
		for f: String in _failures:
			print("  FAILED: ", f)
		quit(1)
		return
	quit(0)


func _run_fixture_tests() -> void:
	# Fixture 1: One-way street + detour loop
	var oneway_fixture := {
		"nodes": [
			{"id": "0", "xz": [0.0, 0.0]},
			{"id": "1", "xz": [100.0, 0.0]},
			{"id": "2", "xz": [100.0, 100.0]},
			{"id": "3", "xz": [0.0, 100.0]},
		],
		"edges": [
			{"a": "0", "b": "1", "name": "OneWay East", "way": 1, "forward": true, "backward": false},
			{"a": "1", "b": "2", "name": "South St", "way": 2, "forward": true, "backward": true},
			{"a": "2", "b": "3", "name": "Return West", "way": 3, "forward": true, "backward": true},
			{"a": "3", "b": "0", "name": "North St", "way": 4, "forward": true, "backward": true},
		],
	}
	var r := GPS_ROUTER.new()
	_assert(r.load_from_dictionary(oneway_fixture), "Fixture: load one-way graph")
	var fwd := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "car"})
	_assert(bool(fwd.get("ok", false)) and is_equal_approx(float(fwd.get("total_m", 0.0)), 100.0),
		"Fixture: one-way forward route takes direct 100m edge")
	var rev := r.compute_route(Vector2(100, 0), Vector2(0, 0), {"mode": "car"})
	_assert(bool(rev.get("ok", false)) and is_equal_approx(float(rev.get("total_m", 0.0)), 300.0),
		"Fixture: one-way reverse route detours 300m around loop")

	# Fixture 2: Vehicle vs foot restrictions & freeway avoidance
	var restrict_fixture := {
		"nodes": [
			{"id": "A", "xz": [0.0, 0.0]},
			{"id": "B", "xz": [100.0, 0.0]},
			{"id": "C", "xz": [0.0, 80.0]},
			{"id": "D", "xz": [100.0, 80.0]},
		],
		"edges": [
			{"a": "A", "b": "B", "name": "Footpath", "way": 10, "forward": true, "backward": true, "car": false, "foot": true},
			{"a": "A", "b": "C", "name": "Side St", "way": 11, "forward": true, "backward": true, "car": true, "foot": true},
			{"a": "C", "b": "D", "name": "Expressway", "way": 12, "forward": true, "backward": true, "car": true, "foot": false, "freeway": true},
			{"a": "D", "b": "B", "name": "Ramp St", "way": 13, "forward": true, "backward": true, "car": true, "foot": true},
		],
	}
	_assert(r.load_from_dictionary(restrict_fixture), "Fixture: load restriction graph")
	var car_route := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "car"})
	_assert(bool(car_route.get("ok", false)) and float(car_route.get("total_m", 0.0)) > 200.0,
		"Fixture: car avoids footway and takes 260m road")
	var foot_route := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "foot"})
	_assert(bool(foot_route.get("ok", false)) and is_equal_approx(float(foot_route.get("total_m", 0.0)), 100.0),
		"Fixture: foot uses 100m footpath")
	var no_fw := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "car", "avoid_freeways": true})
	_assert(not bool(no_fw.get("ok", false)),
		"Fixture: avoid_freeways blocks route when only freeway connects")

	# Fixture 3: Closed street rerouting & deviation detection
	var detour_fixture := {
		"nodes": [
			{"id": "0", "xz": [0.0, 0.0]},
			{"id": "1", "xz": [50.0, 0.0]},
			{"id": "2", "xz": [100.0, 0.0]},
			{"id": "3", "xz": [50.0, 60.0]},
		],
		"edges": [
			{"a": "0", "b": "1", "name": "Main St", "way": 20, "forward": true, "backward": true},
			{"a": "1", "b": "2", "name": "Main St", "way": 20, "forward": true, "backward": true},
			{"a": "0", "b": "3", "name": "Detour Ave", "way": 21, "forward": true, "backward": true},
			{"a": "3", "b": "2", "name": "Detour Ave", "way": 21, "forward": true, "backward": true},
		],
	}
	_assert(r.load_from_dictionary(detour_fixture), "Fixture: load detour graph")
	var base := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "car"})
	_assert(bool(base.get("ok", false)) and is_equal_approx(float(base.get("total_m", 0.0)), 100.0),
		"Fixture: initial route uses 100m Main St")
	r.close_edge(0)
	var prog_closed := r.evaluate_progress(base, Vector2(0, 0))
	_assert(bool(prog_closed.get("ahead_closed", false)),
		"Fixture: evaluate_progress detects closed street ahead")
	var rerouted := r.compute_route(Vector2(0, 0), Vector2(100, 0), {"mode": "car"})
	_assert(bool(rerouted.get("ok", false)) and float(rerouted.get("total_m", 0.0)) > 140.0,
		"Fixture: reroutes via Detour Ave when Main St is closed")
	var prog_off := r.evaluate_progress(rerouted, Vector2(0, -50.0))
	_assert(bool(prog_off.get("off_route", false)),
		"Fixture: evaluate_progress detects off-route deviation (>28m)")

	# Fixture 4: Disconnected destination
	var disc_fixture := {
		"nodes": [
			{"id": "0", "xz": [0.0, 0.0]},
			{"id": "1", "xz": [50.0, 0.0]},
			{"id": "2", "xz": [500.0, 500.0]},
		],
		"edges": [
			{"a": "0", "b": "1", "name": "Local St", "way": 30, "forward": true, "backward": true},
		],
	}
	_assert(r.load_from_dictionary(disc_fixture), "Fixture: load disconnected graph")
	var disc := r.compute_route(Vector2(0, 0), Vector2(500, 500), {"mode": "car"})
	_assert(not bool(disc.get("ok", false)) and str(disc.get("reason", "")) == "disconnected",
		"Fixture: disconnected destination returns disconnected error")

	# Regression 5: One-way sink node must not be chosen as car start node when a valid road is nearby
	var sink_fixture := {
		"nodes": [
			{"id": "0", "xz": [0.0, 0.0]},
			{"id": "1", "xz": [20.0, 0.0]},
			{"id": "2", "xz": [25.0, 10.0]},
			{"id": "3", "xz": [100.0, 10.0]},
		],
		"edges": [
			{"a": "0", "b": "1", "name": "OneWay Sink", "way": 40, "forward": true, "backward": false},
			{"a": "2", "b": "3", "name": "Through St", "way": 41, "forward": true, "backward": true},
		],
	}
	_assert(r.load_from_dictionary(sink_fixture), "Regression: load sink-node fixture")
	var from_sink := r.compute_route(Vector2(20.0, 0.0), Vector2(100.0, 10.0), {"mode": "car"})
	_assert(bool(from_sink.get("ok", false)), "Regression: start near one-way sink snaps to nearby outgoing road")


# Check the selected path against the cooked flags independently of router adjacency.
func _check_car_directions(route: Dictionary, edges: Array, label: String) -> int:
	var nodes: PackedInt32Array = route.get("nodes", PackedInt32Array())
	var path: PackedInt32Array = route.get("edges", PackedInt32Array())
	var one_way := 0
	var valid := not path.is_empty() and nodes.size() == path.size() + 1
	for i in path.size():
		if not valid or path[i] < 0 or path[i] >= edges.size():
			valid = false
			break
		var e: Array = edges[path[i]]
		var flags := int(e[3]) & 3
		var forward := nodes[i] == int(e[0]) and nodes[i+1] == int(e[1])
		var reverse := nodes[i] == int(e[1]) and nodes[i+1] == int(e[0])
		valid = (forward and (flags & 1) != 0) or (reverse and (flags & 2) != 0)
		if flags == 1 or flags == 2:
			one_way += 1
	_assert(valid, "Car directions: " + label)
	return one_way


func _run_actual_map_tests() -> void:
	var mem_before := OS.get_static_memory_usage()
	var t_load0 := Time.get_ticks_usec()
	var r := GPS_ROUTER.new()
	_assert(r.load_default_graph(), "Actual Map: load compact rva_gps_graph.json")
	var load_ms := float(Time.get_ticks_usec() - t_load0) / 1000.0
	var mem_delta_mb := float(OS.get_static_memory_usage() - mem_before) / (1024.0 * 1024.0)
	print("  Loaded compact graph: nodes=%d edges=%d load_ms=%.2f mem_delta_mb=%.2f" % [r.node_count, r.edge_count, load_ms, mem_delta_mb])
	_assert(not r.generation_hash.is_empty(), "Actual Map: generation_hash present in compact graph")
	_assert(not r.verify_generation("0000000000000000"), "Regression: stale manifest hash fails verification")

	var dests := {}
	for d: Dictionary in r.get_destinations():
		var xz: Array = d["xz"]
		dests[d["id"]] = Vector2(float(xz[0]), float(xz[1]))

	var pairs := [
		["shockoe_station", "church_hill_wilma", "Shockoe Bottom -> Church Hill (Wilma)"],
		["shockoe_station", "church_hill_n26", "Shockoe Bottom -> Church Hill (N 26th)"],
		["shockoe_station", "church_hill_n28", "Shockoe Bottom -> Church Hill (N 28th)"],
		["church_hill_n28", "downtown_broad", "Church Hill (N 28th) -> Downtown (Broad)"],
		["downtown_broad", "shockoe_bottom", "Downtown (Broad) -> Shockoe Bottom (Main)"],
		["shockoe_station", "broad_i95", "Shockoe Bottom -> Broad St / I-95"],
		["shockoe_station", "jefferson_park", "Shockoe Bottom -> Jefferson Park"],
		["shockoe_station", "libby_hill", "Shockoe Bottom -> Libby Hill"],
	]
	var cooked: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GPS_ROUTER.GRAPH_PATH))
	var overlay := ProjectSettings.globalize_path("res://../../data/ring_gps.json").simplify_path()
	if FileAccess.file_exists(overlay):
		var extended: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(overlay))
		_assert(extended.base_hash == cooked.generation_hash, "Overlay matches base graph")
		_assert(extended.scene_manifest_sha256 == cooked.scene_manifest_sha256, "Overlay matches scene")
		cooked = extended
	_assert(cooked.generation_hash == r.generation_hash and cooked.edges.size() == r.edge_count, "Independent graph matches routed edges")
	var one_way := 0
	for pair: Array in pairs:
		var res := r.compute_route(dests[pair[0]], dests[pair[1]], {"mode": "car", "destination_name": pair[2]})
		var ok := bool(res.get("ok", false))
		var dist_m := float(res.get("total_m", 0.0))
		var turns: Array = res.get("turns", [])
		print("  Route [%s]: ok=%s dist=%.1fm turns=%d" % [pair[2], str(ok), dist_m, turns.size()])
		_assert(ok and dist_m > 50.0 and not turns.is_empty(), "Actual Map: " + pair[2])

		one_way += _check_car_directions(res, cooked.edges, pair[2])

	# Avoid freeways test between Shockoe and Downtown
	var dt_no_fw := r.compute_route(dests["shockoe_station"], dests["downtown_broad"], {"mode": "car", "avoid_freeways": true})
	_assert(bool(dt_no_fw.get("ok", false)), "Actual Map: Shockoe -> Downtown with avoid_freeways=true")

	# Disconnected destination on actual map (Belle Isle Quarry Spring is off car road network)
	var belle := r.compute_route(dests["shockoe_station"], dests["belle_isle_quarry"], {"mode": "car"})
	_assert(not bool(belle.get("ok", false)), "Actual Map: Belle Isle Quarry unreachable by car")

	# Closed-street rerouting on actual map (Shockoe -> Downtown)
	var base_dt := r.compute_route(dests["shockoe_station"], dests["downtown_broad"], {"mode": "car"})
	var edges: PackedInt32Array = base_dt.get("edges", PackedInt32Array())
	_assert(edges.size() > 4, "Actual Map: Shockoe -> Downtown has multiple edges")
	var mid_edge := edges[edges.size() / 2]
	var closed_street := r.get_street_name(mid_edge)
	r.close_edge(mid_edge)
	var detour_dt := r.compute_route(dests["shockoe_station"], dests["downtown_broad"], {"mode": "car"})
	_assert(bool(detour_dt.get("ok", false)), "Actual Map: reroutes Shockoe -> Downtown around closed " + closed_street)
	_assert(not (mid_edge in detour_dt.get("edges", PackedInt32Array())),
		"Actual Map: rerouted path excludes closed edge")
	one_way += _check_car_directions(detour_dt, cooked.edges, "closure detour")
	one_way += _check_car_directions(dt_no_fw, cooked.edges, "avoid freeways")
	print("  Directed one-way traversals checked: ", one_way)
	_assert(one_way > 0, "Actual Map: routes exercised one-way streets")
	r.reopen_all()

	# Live scene integration test (off-thread WorkerThreadPool + HUD + PilotMap)
	var world := (load(_scene_path()) as PackedScene).instantiate()
	root.add_child(world)
	for _i: int in range(10):
		await physics_frame
	var driver := world.get_node("FreeDrive")
	_assert(driver.gps != null and driver.gps.router.loaded, "Live Scene: FreeDrive.gps initialized and loaded")
	_assert(driver.gps.generation_verified, "Live Scene: GPS graph generation_hash matches scene manifest")
	_assert(driver.gps.navigation_available and not driver.gps.fallback_active,
		"Live Scene: navigation runs on the verified compact graph, not the scene fallback network")
	_assert(not str(world.get_meta("free_drive_generation", "")).is_empty()
		and str(driver.gps.router.scene_generation) == str(world.get_meta("free_drive_generation", "")),
		"Live Scene: graph scene generation matches metadata/free_drive_generation")
	_assert(driver.gps.hud_plate != null and not driver.gps.hud_plate.visible, "Live Scene: GPS HUD plate hidden until destination set")

	# Benchmark idle frame time
	var idle_t0 := Time.get_ticks_usec()
	for _i: int in range(60):
		await process_frame
	var idle_frame_ms := float(Time.get_ticks_usec() - idle_t0) / 60000.0

	# Church Hill -> Downtown route + wrong turn + road closure + arrival + return trip
	var ch_xz: Vector2 = dests["church_hill_wilma"]
	var dt_xz: Vector2 = dests["downtown_broad"]
	driver.body.global_position = Vector3(ch_xz.x, driver.body.global_position.y, ch_xz.y)
	driver.gps.set_destination_by_id("downtown_broad")
	var waited := 0
	while not bool(driver.gps.active_route.get("ok", false)) and waited < 120:
		await process_frame
		waited += 1
	_assert(bool(driver.gps.active_route.get("ok", false)), "Roundtrip: Church Hill -> Downtown route computed")
	_assert(driver.gps.hud_plate.visible, "Live Scene: GPS HUD plate visible with active route")
	_assert(not driver.gps.turn_label.text.is_empty() and not driver.gps.distance_label.text.is_empty(),
		"Live Scene: turn and remaining distance labels populated")

	# Benchmark active GPS frame time
	var active_t0 := Time.get_ticks_usec()
	for _i: int in range(60):
		await process_frame
	var active_frame_ms := float(Time.get_ticks_usec() - active_t0) / 60000.0

	# Deliberate wrong turn (>35m off route) triggers recalculation
	var pts: PackedVector2Array = driver.gps.active_route.get("points", PackedVector2Array())
	var seg_dir := (pts[1] - pts[0]).normalized()
	var perp := Vector2(-seg_dir.y, seg_dir.x)
	var before_reroutes := int(driver.gps.reroute_count)
	driver.body.global_position = Vector3(pts[0].x + perp.x * 42.0, driver.body.global_position.y, pts[0].y + perp.y * 42.0)
	for _i: int in range(20):
		await process_frame
	_assert(int(driver.gps.reroute_count) > before_reroutes, "Roundtrip: wrong turn triggers off-route reroute")
	for _i: int in range(40):
		if int(driver.gps._pending_req_id) == -1:
			break
		await process_frame

	# Road closure ahead triggers recalculation
	before_reroutes = int(driver.gps.reroute_count)
	driver.gps._reroute_cooldown = 0.0
	var closed_name: String = driver.gps.close_street_ahead()
	_assert(not closed_name.is_empty(), "Roundtrip: closed street ahead (" + closed_name + ")")
	_assert(int(driver.gps.reroute_count) > before_reroutes, "Roundtrip: road closure triggers reroute")
	for _i: int in range(40):
		if int(driver.gps._pending_req_id) == -1:
			break
		await process_frame
	_assert(bool(driver.gps.active_route.get("ok", false)), "Roundtrip: detour route around closure succeeded")

	# Simulate driving along route to Downtown arrival
	driver.body.global_position = Vector3(dt_xz.x, driver.body.global_position.y, dt_xz.y)
	for _i: int in range(15):
		await process_frame
	_assert(driver.gps.active_destination.is_empty(), "Roundtrip: arrival at Downtown clears active route")

	# Return trip: Downtown -> Church Hill
	driver.gps.set_destination_by_id("church_hill_wilma")
	waited = 0
	while not bool(driver.gps.active_route.get("ok", false)) and waited < 120:
		await process_frame
		waited += 1
	_assert(bool(driver.gps.active_route.get("ok", false)), "Roundtrip: Downtown -> Church Hill return route computed")
	driver.body.global_position = Vector3(ch_xz.x, driver.body.global_position.y, ch_xz.y)
	for _i: int in range(15):
		await process_frame
	_assert(driver.gps.active_destination.is_empty(), "Roundtrip: arrival back in Church Hill clears active route")

	# Pedestrian (foot) mode test
	driver.on_foot = true
	driver.walker.global_position = Vector3(ch_xz.x, driver.walker.global_position.y, ch_xz.y)
	driver.gps.set_destination_by_id("jefferson_park")
	waited = 0
	while not bool(driver.gps.active_route.get("ok", false)) and waited < 120:
		await process_frame
		waited += 1
	_assert(bool(driver.gps.active_route.get("ok", false)) and str(driver.gps.active_route.get("mode", "")) == "foot",
		"Pedestrian: foot mode routes Church Hill -> Jefferson Park")
	driver.on_foot = false

	# Routing latency benchmark (20 sync queries across neighborhoods)
	var lat_samples: Array[float] = []
	var bench_pairs := [
		["shockoe_station", "downtown_broad"],
		["church_hill_n28", "downtown_broad"],
		["downtown_broad", "church_hill_n26"],
		["shockoe_bottom", "libby_hill"],
	]
	for _rep: int in range(5):
		for bp: Array in bench_pairs:
			var t0 := Time.get_ticks_usec()
			r.compute_route(dests[bp[0]], dests[bp[1]], {"mode": "car"})
			lat_samples.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	lat_samples.sort()
	var sum_ms := 0.0
	for v: float in lat_samples:
		sum_ms += v
	print("GPS_PERF load_ms=%.2f mem_mb=%.2f route_min_ms=%.2f route_mean_ms=%.2f route_max_ms=%.2f idle_frame_ms=%.3f active_frame_ms=%.3f" % [
		load_ms, mem_delta_mb, lat_samples[0], sum_ms / lat_samples.size(), lat_samples[-1], idle_frame_ms, active_frame_ms
	])

	if driver.tour != null and driver.tour.map != null:
		driver.tour.map.open()
		driver.tour.map.select("GPS")
		_assert(driver.tour.map.drawing.show_gps, "Live Scene: PilotMap GPS tab opens and activates")
		driver.tour.map.close()
	world.queue_free()
	await process_frame
