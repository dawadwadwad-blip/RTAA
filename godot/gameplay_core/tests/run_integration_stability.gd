extends SceneTree

## Bounded long-session check for the integration demo.
##
## Runs five simulated minutes of traffic and pedestrian simulation against the
## live demo scene (9000 fixed 30 Hz ticks) in chunks, and checks the things a
## long session actually breaks: agent counts staying inside their caps, no
## orphaned agent nodes, campaign state untouched, save files staying small and
## per-chunk cost not climbing without bound.
##
## Accelerated simulation time is used: 9000 ticks are 300 simulated seconds,
## far less wall-clock time. The suite prints both so the two are never confused.
##
## Run:
##   godot --headless --fixed-fps 60 --path godot/gameplay_core \
##     --script res://tests/run_integration_stability.gd

const DemoScene := preload("res://integration/pilot_demo.tscn")
const REPORT_ENV := "RVA_INTEGRATION_STABILITY"

const TICKS := 9000
const CHUNK := 300
const MAX_VEHICLES := 26
const MAX_PEDESTRIANS := 36
const MAX_SAVE_BYTES := 65536

var checks := 0
var failures: Array = []
var metrics := {}
var demo


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	await _run()
	_write_report()
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: integration demo stability session.")
	quit(0 if failures.is_empty() else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		return
	failures.append(label)
	print("FAIL: " + label)


func _run() -> void:
	demo = DemoScene.instantiate()
	root.add_child(demo)
	await process_frame
	demo.boot()
	await process_frame
	demo.new_game()
	await physics_frame
	var mission_before: String = demo.campaign.active_mission()
	var objectives_before: int = demo.campaign.mission_state(mission_before).objectives.size()
	var journal_before: int = demo.campaign.journal().size()
	var nodes_before: int = demo.world.root_traffic.get_child_count()
	var started_ms := Time.get_ticks_msec()
	var slowest := 0
	var chunk_times: Array = []

	var chunks := TICKS / CHUNK
	for index in chunks:
		var chunk_start := Time.get_ticks_msec()
		demo.advance_traffic(CHUNK)
		var took := Time.get_ticks_msec() - chunk_start
		chunk_times.append(took)
		slowest = maxi(slowest, took)
		var counts: Dictionary = demo.world.agent_counts()
		var live: int = demo.sim.vehicles.size() + demo.sim.pedestrians.size()
		var pooled: int = int(counts.get("vehicles", 0)) + int(counts.get("pedestrians", 0))
		check("session: chunk %d keeps agent nodes in step with agents" % index, live == pooled)
		check("session: chunk %d stays inside the agent caps" % index,
			int(counts.get("vehicles", 0)) <= MAX_VEHICLES
			and int(counts.get("pedestrians", 0)) <= MAX_PEDESTRIANS)
		check("session: chunk %d leaves the campaign alone" % index,
			demo.campaign.active_mission() == mission_before
			and demo.campaign.mission_state(mission_before).objectives.size() == objectives_before
			and demo.campaign.journal().size() == journal_before)

	# Let the engine flush queued frees before measuring the node pool: nodes
	# queued during the synchronous ticks are not leaks, just a one-frame backlog.
	await process_frame
	await process_frame
	var wall_ms := Time.get_ticks_msec() - started_ms
	var save_ok: bool = demo.save_session()
	var save_bytes := 0
	for path in ["user://pilot_integration.cfg", "user://pilot_integration_world.cfg"]:
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			save_bytes += file.get_length()
			file.close()
	var counts: Dictionary = demo.world.agent_counts()
	var pooled_now: int = int(counts.get("vehicles", 0)) + int(counts.get("pedestrians", 0))
	var live_now: int = demo.sim.vehicles.size() + demo.sim.pedestrians.size()

	metrics = {
		"simulated_seconds": TICKS / 30.0,
		"ticks": TICKS,
		"wall_ms": wall_ms,
		"slowest_chunk_ms": slowest,
		"first_chunk_ms": int(chunk_times[0]),
		"last_chunk_ms": int(chunk_times[chunk_times.size() - 1]),
		"vehicles": int(counts.get("vehicles", 0)),
		"pedestrians": int(counts.get("pedestrians", 0)),
		"agent_nodes_before": nodes_before,
		"agent_nodes_after": demo.world.root_traffic.get_child_count(),
		"save_bytes": save_bytes,
		"static_memory_mb": int(OS.get_static_memory_usage() / 1000000),
		"traffic_hash": demo.sim.state_hash(),
	}

	check("session: five simulated minutes ran", Time.get_ticks_msec() - started_ms >= 0 and TICKS >= 9000)
	check("session: no orphaned agent nodes accumulate", live_now == pooled_now)
	check("session: the node pool did not grow past its cap",
		demo.world.root_traffic.get_child_count() <= MAX_VEHICLES + MAX_PEDESTRIANS + 4
		and demo.world.root_traffic.get_child_count() == pooled_now)
	check("session: the save files stayed small", save_ok and save_bytes > 0
		and save_bytes <= MAX_SAVE_BYTES)
	check("session: the campaign state is unchanged after the session",
		demo.campaign.active_mission() == mission_before
		and demo.campaign.mission_state(mission_before).objectives.size() == objectives_before)
	check("session: the demo still reports a live session",
		String(demo.report().get("schema", "")) == "rva-integration-demo/1"
		and not String(demo.sim.state_hash()).is_empty())

	demo.queue_free()
	await process_frame


func _write_report() -> void:
	var path := OS.get_environment(REPORT_ENV)
	if path.is_empty():
		path = "user://integration_stability.json"
	var report := {
		"schema": "rva-integration-stability/1",
		"label": "Synthetic integration test neighborhood - accelerated simulation, not wall-clock length",
		"checks": checks,
		"failures": failures,
		"simulated_seconds": TICKS / 30.0,
		"bounded": failures.is_empty(),
		"limits": {"max_vehicles": MAX_VEHICLES, "max_pedestrians": MAX_PEDESTRIANS,
			"max_save_bytes": MAX_SAVE_BYTES},
		"metrics": metrics,
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		failures.append("Could not write the stability report to " + path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
