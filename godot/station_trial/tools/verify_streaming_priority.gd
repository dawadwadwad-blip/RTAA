extends SceneTree
## Streaming policy regression test (headless, synthetic cells).
##
## Covers: collision kinds outrank decorative kinds regardless of distance,
## dependency unlocking during synchronous loads, requested/attached/
## detached signals, and unload hysteresis (margin band + minimum resident
## age on the gradual cull path). Rendered-mode behavior (threaded queue,
## per-frame attach budget, collision-first teleport) is covered by
## tools/benchmark_streaming.py scenarios.
##
## Run: godot --headless --path godot/station_trial --script res://tools/verify_streaming_priority.gd

const STREAM = preload("res://tools/gis_pilot_stream.gd")
const TEST_DIR := "user://stream_test"

var failures: Array[String] = []
var attached_order: Array[String] = []
var detached_paths: Array[String] = []
var _finished := false


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(45.0).timeout
	if not _finished:
		push_error("FAIL: streaming priority test hung before completion")
		quit(1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures.append(label)
		push_error("FAIL: " + label)


func _make_cell_scene(file_name: String, with_body: bool) -> String:
	var dir := ProjectSettings.globalize_path(TEST_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var root := Node3D.new()
	root.name = "CellRoot"
	if with_body:
		var body := StaticBody3D.new()
		body.name = "Body"
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(4, 1, 4)
		shape.shape = box
		root.add_child(body)
		body.add_child(shape)
		shape.owner = root
		body.owner = root
	var mesh := MeshInstance3D.new()
	mesh.name = "Visual"
	var prism := BoxMesh.new()
	prism.size = Vector3(4, 1, 4)
	mesh.mesh = prism
	root.add_child(mesh)
	mesh.owner = root
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		failures.append("pack failed for " + file_name)
		return ""
	var path := TEST_DIR.path_join(file_name)
	err = ResourceSaver.save(packed, path)
	if err != OK:
		failures.append("save failed for " + file_name)
	return path


func run() -> void:
	# Static priority policy.
	_check(STREAM.priority_tier("terrain") == 0, "terrain is collision tier 0")
	_check(STREAM.priority_tier("street") == 0, "street is collision tier 0")
	_check(STREAM.priority_tier("buildings") == 0, "buildings is collision tier 0")
	_check(STREAM.priority_tier("viaducts") == 0, "viaducts is collision tier 0")
	_check(STREAM.priority_tier("paths") == 1, "paths is support tier 1")
	_check(STREAM.priority_tier("facade") == 2, "facade is decorative tier 2")
	_check(STREAM.priority_tier("dressing") == 2, "dressing is decorative tier 2")
	_check(STREAM.priority_tier("streetscape") == 2, "streetscape is decorative tier 2")
	_check(STREAM.collision_critical("terrain") and STREAM.collision_critical("street"),
		"terrain/street are collision critical")
	_check(not STREAM.collision_critical("facade"), "facade is not collision critical")

	var terrain_path := _make_cell_scene("terrain.scn", true)
	var street_path := _make_cell_scene("street.scn", true)
	var building_path := _make_cell_scene("buildings.scn", true)
	var decor_path := _make_cell_scene("facade.scn", false)
	_check(not terrain_path.is_empty() and not decor_path.is_empty(), "synthetic cells written")

	var streamer: Node3D = STREAM.new()
	root.add_child(streamer)
	streamer.set_process(false)
	streamer.load_radius_m = 1000.0
	streamer.unload_margin_m = 120.0
	streamer.min_resident_seconds = 60.0
	# Deliberately hostile order: decorative cell nearest and first, street
	# listed before the terrain it depends on.
	var cell_list: Array[Dictionary] = [
		{"path": decor_path, "kind": "facade", "bounds": Rect2(-5, -5, 10, 10)},
		{"path": street_path, "kind": "street", "bounds": Rect2(600, 0, 100, 100),
			"dependencies": [terrain_path]},
		{"path": building_path, "kind": "buildings", "bounds": Rect2(700, 0, 50, 50)},
		{"path": terrain_path, "kind": "terrain", "bounds": Rect2(500, 0, 100, 100)},
	]
	streamer.cells = cell_list
	streamer.cell_attached.connect(func(path: String, _kind: String, _us: int) -> void:
		attached_order.append(path))
	streamer.cell_detached.connect(func(path: String, _kind: String) -> void:
		detached_paths.append(path))

	# Priority sort: terrain (far) before facade (near).
	var sorted: Array = streamer._sorted_by_priority(streamer.cells.duplicate())
	_check(sorted[0].path == terrain_path, "priority sort puts terrain first")
	_check(sorted[sorted.size() - 1].path == decor_path, "priority sort puts facade last")

	streamer.load_now(Vector3.ZERO)
	_check(streamer.loaded_paths().size() == 4,
		"load_now attaches all 4 cells (got %d)" % streamer.loaded_paths().size())
	_check(attached_order.find(terrain_path) >= 0 and attached_order.find(decor_path) >= 0
		and attached_order.find(terrain_path) < attached_order.find(decor_path),
		"collision terrain attaches before nearer decorative facade")
	_check(attached_order.find(terrain_path) < attached_order.find(street_path),
		"street attaches only after its terrain dependency")
	_check(attached_order.find(building_path) < attached_order.find(decor_path),
		"buildings attach before decorative facade")
	var metrics: Dictionary = streamer.metrics()
	_check(int(metrics.attach_counts_by_kind.get("terrain", 0)) == 1, "metrics count the terrain attach")
	_check(int(metrics.resident_by_kind.get("facade", 0)) == 1, "metrics report resident facade")

	# Headless critical load falls back to a full synchronous load.
	streamer.load_now_critical(Vector3.ZERO)
	_check(streamer.loaded_paths().size() == 4, "headless load_now_critical keeps all cells resident")

	# Hysteresis band: facade 1050 m from focus is outside the 1000 m load
	# radius but inside the 120 m unload margin, so it must survive.
	streamer.set_focus(Vector3(1055, 0, 0))
	var support: Dictionary = streamer._support_paths()
	var removed_in_band: bool = streamer._cull(support, -1, false)
	_check(not removed_in_band and streamer.resident_layer(decor_path) != null,
		"cell inside unload margin band is kept")

	# Minimum-age hysteresis: far focus but freshly attached cells survive
	# the gradual cull path.
	streamer.set_focus(Vector3(100000, 0, 0))
	support = streamer._support_paths() as Dictionary
	removed_in_band = streamer._cull(support, 1, true)
	_check(not removed_in_band and streamer.loaded_paths().size() == 4,
		"gradual cull respects minimum resident age")

	# Once old, the same far cells cull (farthest first, with signals).
	for path: String in streamer._resident_since.keys():
		streamer._resident_since[path] = Time.get_ticks_msec() - 3600_000
	var removed: bool = streamer._cull(support, -1, true)
	_check(removed and streamer.loaded_paths().size() == 0, "old far cells cull completely")
	_check(detached_paths.size() == 4, "cell_detached emitted per cull (got %d)" % detached_paths.size())
	_check(int(streamer.metrics().cull_counts_by_kind.get("terrain", 0)) == 1,
		"metrics count the terrain cull")

	# Staged visual jobs outlive a fast teleport/viewpoint jump only as stale
	# queue entries: the owner layer was detached and freed. They must be
	# dropped without invoking the bound callable (regression: freed objects
	# compare equal to null, so a `owner != null` guard skipped validation
	# and called into freed nodes).
	var stale_job_ran := [false]
	var stale_owner := Node3D.new()
	streamer._visual_jobs.append({"owner": stale_owner, "job": func() -> void: stale_job_ran[0] = true})
	stale_owner.free()
	var detached_job_ran := [false]
	var detached_owner := Node3D.new()
	streamer._visual_jobs.append({"owner": detached_owner, "job": func() -> void: detached_job_ran[0] = true})
	var live_job_ran := [false]
	var live_owner := Node3D.new()
	streamer.add_child(live_owner)
	streamer._visual_jobs.append({"owner": live_owner, "job": func() -> void: live_job_ran[0] = true})
	streamer._run_visual_jobs(10.0)
	_check(not stale_job_ran[0], "stale visual job with freed owner is skipped")
	_check(not detached_job_ran[0], "stale visual job with off-tree owner is skipped")
	_check(live_job_ran[0], "live visual job still runs")
	_check(streamer.pending_visual_jobs() == 0, "stale visual jobs drain from the queue")
	live_owner.free()
	detached_owner.free()

	streamer.free()
	_finished = true
	if failures.is_empty():
		print("PASS: streaming priority, dependency and hysteresis policy")
		quit(0)
	else:
		push_error("Streaming priority test failures: " + str(failures))
		quit(1)
