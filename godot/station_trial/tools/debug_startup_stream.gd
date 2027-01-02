extends SceneTree

const SESSION := "res://pilot_start.tscn"

func _initialize() -> void:
	run.call_deferred()

func ticks(n: int) -> void:
	for i in range(n):
		await physics_frame

func wanted_debug(stream: Node) -> String:
	var support: Dictionary = stream._support_paths()
	var resident: Dictionary = stream._resident
	var pending: Dictionary = stream._pending
	var ready: Dictionary = stream._ready_assets
	var failed: Dictionary = stream._failed
	var items: Array = []
	for entry: Dictionary in stream.cells:
		var path: String = entry.path
		if resident.has(path) or pending.has(path) or ready.has(path) or failed.has(path):
			continue
		if stream._wanted(entry, support) and stream._has_support(entry):
			items.append("%s:%s:d=%.1f" % [entry.kind, path.get_file(), stream._distance(entry)])
	return "wanted=%d [%s] support=%d focus=%s settled=%s" % [items.size(), ", ".join(items.slice(0, 8)), support.size(), stream._focus, stream._settled_at]

func run() -> void:
	OS.set_environment("RVA_TRAFFIC_TRIAL", "1")
	OS.set_environment("RVA_TRAFFIC_CONFIG", "res://data/richmond_expanded_traffic.json")
	var session: Node = (load(SESSION) as PackedScene).instantiate()
	root.add_child(session)
	await ticks(4)
	session.new_game()
	var waited := 0
	while session.mode != "playing" and waited < 100000:
		await process_frame
		waited += 1
	var driver: Node = session.world.get_node("FreeDrive")
	var stream: Node = session.world.get_node("GISLayers")
	print("READY mode=", session.mode, " deferred=", driver.deferred_ready, " walker=", driver.walker.global_position, " closed_at=", driver._startup_stream_closed_at, " focus=", stream._focus, " stream=", stream.is_streaming(), " ", wanted_debug(stream))
	var frame := 0
	while frame < 120:
		await process_frame
		frame += 1
		if frame <= 12 or stream.is_streaming() and frame % 3 == 1:
			print("FRAME ", frame, " mode=", session.mode, " locked=", driver.session_locked, " screen=", session.startup_screen.visible, " a=", session.startup_screen.root.modulate.a, " walker=", driver.walker.global_position, " stream=", stream.is_streaming(), " pend=", stream._pending.size(), " ready=", stream._ready_assets.size(), " vis=", stream._visual_jobs.size(), " res=", stream._resident.size(), " ", wanted_debug(stream))
	quit(0)
