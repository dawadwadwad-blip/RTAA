extends SceneTree
## City streaming hitch audit harness (rendered; one route per process).
##
## Plays matched cold + warm traversals with production movement code:
##   drive_city        production truck physics + pure-pursuit inputs (30 mph cap)
##                     along the ch_sb_broad_wb waypoint loop
##                     (Church Hill -> Shockoe Bottom -> Downtown).
##   walk_church_hill  production on-foot controller out and back along nb_n21
##                     (Church Hill; 640 m round trip).
##   kayak_belle_isle  production kayak travel from the Mayo dock to Belle Isle
##                     following the verified verify_belle_paddle goal chain.
##
## Each pass records frame times, engine monitors, streamer attaches (split into
## instantiate / add_child / cell_ready listeners), visual jobs, photo swaps,
## callback timings, interior stale-frame evidence and memory. Probe output comes
## from res://tools/hitch_probe.gd.
##
## Env:
##   RVA_AUDIT_ROUTE       route id (default drive_city)
##   RVA_AUDIT_TAG         output label prefix (default audit)
##   RVA_AUDIT_OUT         output dir (default res://outputs/streaming_audit)
##   RVA_AUDIT_PASSES      comma list (default cold,warm)
##   RVA_AUDIT_RESOLUTION  WxH (default 1280x720)
##   RVA_AUDIT_MAX_FPS     default 60
##   RVA_AUDIT_DRIVE_SPEED default 13.4 m/s
##   RVA_AUDIT_MAX_FRAMES  optional override for the pass frame cap

const SCENE_PATH := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const CONFIG_PATH := "res://data/richmond_expanded_traffic.json"
const HitchProbe := preload("res://tools/hitch_probe.gd")
const KAYAK_GOALS := [Vector2(-1012, 21), Vector2(-1082, 18), Vector2(-1098, -23), Vector2(-1165, -74),
	Vector2(-1410, -128), Vector2(-1810, -148), Vector2(-2280, -162), Vector2(-2549, -164), Vector2(-2550, -94)]


class Pilot extends Node:
	var host

	func _physics_process(delta: float) -> void:
		if host != null:
			host.pilot_tick(delta)


class FrameProbe extends Node:
	var process_at := 0
	var process_count := 0
	var physics_at := 0
	var physics_count := 0

	func _process(_delta: float) -> void:
		process_at = Time.get_ticks_usec()
		process_count += 1

	func _physics_process(_delta: float) -> void:
		physics_at = Time.get_ticks_usec()
		physics_count += 1


var tag := "audit"
var route_id := "drive_city"
var out_dir := "res://outputs/streaming_audit"
var passes_to_run: PackedStringArray = PackedStringArray(["cold", "warm"])
var resolution := Vector2i(1280, 720)
var max_fps := 60
var drive_speed_cap := 13.4
var max_frames_override := 0
var route: Dictionary = {}
var world: Node
var driver: Node
var stream: Node
var river: Node
var pilot: Pilot
var head_probe: FrameProbe
var tail_probe: FrameProbe
var _last_phys_count := 0
var _session_ready := false
var _probe_frame_id := 0
var _startup_frames: Array = []
var _startup_notes: Dictionary = {}
var _startup_events: Array = []
var _startup_elapsed_ms := 0.0
var _startup_stats: Dictionary = {}
var _startup_begin_usec := 0


func _initialize() -> void:
	run.call_deferred()


func _env(key: String, fallback: String) -> String:
	var value := OS.get_environment(key)
	return fallback if value.is_empty() else value


func _on_session_ready() -> void:
	_session_ready = true


func run() -> void:
	tag = _env("RVA_AUDIT_TAG", "audit")
	route_id = _env("RVA_AUDIT_ROUTE", "drive_city")
	out_dir = _env("RVA_AUDIT_OUT", "res://outputs/streaming_audit")
	var passes_text := _env("RVA_AUDIT_PASSES", "cold,warm")
	passes_to_run = PackedStringArray()
	for entry in passes_text.split(","):
		var name := entry.strip_edges()
		if not name.is_empty():
			passes_to_run.append(name)
	var res_text := _env("RVA_AUDIT_RESOLUTION", "1280x720")
	var res_parts := res_text.split("x")
	if res_parts.size() == 2 and res_parts[0].is_valid_int() and res_parts[1].is_valid_int():
		resolution = Vector2i(int(res_parts[0]), int(res_parts[1]))
	var fps_text := _env("RVA_AUDIT_MAX_FPS", "60")
	if fps_text.is_valid_int():
		max_fps = maxi(20, int(fps_text))
	var speed_text := _env("RVA_AUDIT_DRIVE_SPEED", "13.4")
	if speed_text.is_valid_float():
		drive_speed_cap = clampf(speed_text.to_float(), 5.0, 22.0)
	var max_text := _env("RVA_AUDIT_MAX_FRAMES", "0")
	if max_text.is_valid_int():
		max_frames_override = maxi(0, int(max_text))

	OS.set_environment("RVA_TRAFFIC_TRIAL", "0")
	Engine.max_fps = max_fps
	root.size = resolution
	DisplayServer.window_set_size(resolution)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	route = _build_route(route_id)
	if route.is_empty():
		printerr("AUDIT unknown route: ", route_id)
		quit(2)
		return

	HitchProbe.start()
	head_probe = FrameProbe.new()
	head_probe.name = "AuditFrameHead"
	root.add_child(head_probe)
	pilot = Pilot.new()
	pilot.name = "AuditPilot"
	pilot.host = self
	root.add_child(pilot)

	_startup_begin_usec = Time.get_ticks_usec()
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		printerr("AUDIT missing world scene ", SCENE_PATH)
		quit(2)
		return
	world = packed.instantiate()
	driver = world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	if driver == null or stream == null:
		printerr("AUDIT world is missing FreeDrive/GISLayers")
		quit(2)
		return
	driver.connect("session_ready", Callable(self, "_on_session_ready"))
	var last := Time.get_ticks_usec()
	root.add_child(world)
	tail_probe = FrameProbe.new()
	tail_probe.name = "AuditFrameTail"
	root.add_child(tail_probe)
	river = driver.get("river")
	var guard := 0
	while (not _session_ready or bool(driver.get("session_locked"))) and guard < 9000:
		await process_frame
		var now := Time.get_ticks_usec()
		_startup_frames.append(float(now - last) / 1000.0)
		last = now
		guard += 1
	for _i in range(40):
		await process_frame
		var now := Time.get_ticks_usec()
		_startup_frames.append(float(now - last) / 1000.0)
		last = now
	_startup_elapsed_ms = float(Time.get_ticks_usec() - _startup_begin_usec) / 1000.0
	_startup_notes = HitchProbe.notes.duplicate(true)
	_startup_events = HitchProbe.events.duplicate(true)
	_startup_stats = _stats(_startup_frames)
	print("AUDIT startup tag=%s route=%s ready=%s locked=%s elapsed_ms=%.1f frames=%d max_ms=%.1f" % [
		tag, route_id, str(_session_ready), str(bool(driver.get("session_locked"))),
		_startup_elapsed_ms, _startup_frames.size(), float(_startup_stats.get("max_ms", 0.0))])
	if not _session_ready or bool(driver.get("session_locked")):
		printerr("AUDIT startup did not finish; aborting")
		quit(3)
		return

	var report := {
		"schema": "rva-streaming-hitch-audit/1",
		"tag": tag,
		"route": route_id,
		"mode": route.mode,
		"districts": route.districts,
		"description": route.description,
		"timestamp_utc": Time.get_datetime_string_from_system(true),
		"godot": str(Engine.get_version_info().get("string", "")),
		"adapter": RenderingServer.get_video_adapter_name(),
		"rendering_method": str(RenderingServer.get_current_rendering_method()),
		"resolution": "%dx%d" % [resolution.x, resolution.y],
		"max_fps": max_fps,
		"traffic": "disabled (RVA_TRAFFIC_TRIAL=0)",
		"drive_speed_cap_mps": drive_speed_cap,
		"route_length_m": snappedf(float(route.length), 0.1),
		"startup": _startup_summary(),
		"passes": {},
	}
	var pass_events := {}
	for pass_name in passes_to_run:
		var pass_result: Dictionary = await _run_pass(pass_name)
		report["passes"][pass_name] = pass_result["report"]
		pass_events[pass_name] = pass_result["events"]
		var stats: Dictionary = pass_result["report"].stats
		print("AUDIT pass tag=%s route=%s pass=%s done=%s frames=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f >100=%d >250=%d attaches=%d reloads=%d" % [
			tag, route_id, pass_name, str(pass_result["report"].completed), int(stats.frames),
			float(stats.p50_ms), float(stats.p95_ms), float(stats.p99_ms), float(stats.max_ms),
			int(stats.over_100), int(stats.over_250), int(pass_result["report"].attaches), int(pass_result["report"].reloads)])

	var base := "%s_%s" % [tag, route_id]
	var json_path := "%s/%s.json" % [out_dir, base]
	var events_path := "%s/%s_probe_events.json" % [out_dir, base]
	report["probe_events_file"] = "%s_probe_events.json" % base
	_write_text(json_path, JSON.stringify(report, "  "))
	_write_text(events_path, JSON.stringify({"route": route_id, "tag": tag,
		"startup_events": _startup_events, "passes": pass_events}))
	print("AUDIT wrote ", ProjectSettings.globalize_path(json_path))
	quit(0)


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("AUDIT cannot write ", path)
		return
	file.store_string(text)
	file.close()


func _startup_summary() -> Dictionary:
	var milestones: Array = []
	for ev in _startup_events:
		if ev.get("kind", "") == "milestone":
			milestones.append(ev)
	var attachments: Array = []
	var attach_kinds := {}
	var visuals: Array = []
	for ev in _startup_events:
		var kind := String(ev.get("kind", ""))
		if kind == "attach":
			attachments.append(ev)
			var k := String(ev.get("kind", ""))
			attach_kinds[k] = int(attach_kinds.get(k, 0)) + 1
		elif kind == "visual_job":
			visuals.append(ev)
	attachments.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("total_ms", 0.0)) > float(b.get("total_ms", 0.0)))
	visuals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("ms", 0.0)) > float(b.get("ms", 0.0)))
	return {
		"ready_elapsed_ms": snappedf(_startup_elapsed_ms, 0.1),
		"frames": _startup_stats,
		"milestones": milestones,
		"notes": _notes_sorted(_startup_notes),
		"attaches_by_kind": attach_kinds,
		"slowest_attaches": attachments.slice(0, 12),
		"slowest_visual_jobs": visuals.slice(0, 10),
		"events_count": _startup_events.size(),
	}


func _build_route(id: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if not (parsed is Dictionary):
		return {}
	var by_id := {}
	for entry in parsed.get("routes", []):
		by_id[String(entry.get("id", ""))] = entry
	match id:
		"drive_city":
			if not by_id.has("ch_sb_broad_wb"):
				return {}
			var pts := _route_points(by_id["ch_sb_broad_wb"])
			var curve := _curve(pts)
			return {
				"id": id, "mode": "drive", "curve": curve, "length": curve.get_baked_length(),
				"districts": ["church_hill", "shockoe_bottom", "downtown"],
				"description": "Production truck physics with pure-pursuit steering along the ch_sb_broad_wb traffic waypoints (Church Hill over the hill into Shockoe Bottom, through Downtown and back), throttle capped at %.1f m/s." % drive_speed_cap,
			}
		"walk_church_hill":
			if not by_id.has("nb_n21"):
				return {}
			var fwd := _route_points(by_id["nb_n21"])
			var back := fwd.duplicate()
			back.reverse()
			var legs: Array = [_curve(fwd), _curve(back)]
			var lengths: Array = []
			var total := 0.0
			for c: Curve3D in legs:
				var leg_len := c.get_baked_length()
				lengths.append(leg_len)
				total += leg_len
			return {
				"id": id, "mode": "walk", "legs": legs, "leg_lengths": lengths, "length": total,
				"districts": ["church_hill"],
				"description": "Production on-foot controller (Wilson) walking out and back along North 21st Street (nb_n21 traffic waypoints), 640 m round trip through Church Hill's streamed blocks.",
			}
		"kayak_belle_isle":
			return {
				"id": id, "mode": "kayak", "goals": KAYAK_GOALS,
				"length": 1600.0,
				"districts": ["shockoe_bottom", "downtown", "belle_isle"],
				"description": "Production kayak travel (james_open_world.travel) paddling from the Mayo dock (x=-1000) downstream past the Downtown/Shockoe riverfront to the Belle Isle beach landing (x=-2550), following the verify_belle_paddle goal chain.",
			}
	return {}


func _route_points(entry: Dictionary) -> Array:
	var pts: Array = []
	for wp in entry.get("waypoints_xz", []):
		if wp is Array and wp.size() >= 2:
			pts.append(Vector2(float(wp[0]), float(wp[1])))
	return pts


func _curve(pts: Array) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for p: Vector2 in pts:
		curve.add_point(Vector3(p.x, 0.0, p.y))
	return curve


# ---------------------------------------------------------------------------
# Pass orchestration

func _release_inputs() -> void:
	for action in ["gas", "brake", "left", "right"]:
		Input.action_release(action)


func _run_pass(pass_name: String) -> Dictionary:
	_release_inputs()
	pilot.host = self
	pilot_active = false
	pilot_finished = false
	pilot_reason = ""
	HitchProbe.reset_counters()
	_prepare_pilot_state()

	var setup_begin := Time.get_ticks_usec()
	var start_focus := _start_focus()
	driver.survey_stream.set_focus(start_focus)
	var load_begin := Time.get_ticks_usec()
	driver.survey_stream.load_now(start_focus)
	await physics_frame
	await physics_frame
	_place_traveller()
	var load_now_ms := float(Time.get_ticks_usec() - load_begin) / 1000.0

	var setup_records: Array = []
	var setup_last := Time.get_ticks_usec()
	_last_phys_count = head_probe.physics_count
	var streak := 0
	var guard := 0
	while guard < 7200:
		_probe_frame_id += 1
		HitchProbe.begin_frame(_probe_frame_id)
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := float(now - setup_last) / 1000.0
		setup_last = now
		setup_records.append(_sample_frame(setup_records.size(), _probe_frame_id, ms))
		guard += 1
		if not bool(stream.is_streaming()) and int(stream.pending_visual_jobs()) == 0 and _traveller_ready():
			streak += 1
			if streak >= 12:
				break
		else:
			streak = 0
	var setup_settled := streak >= 12
	var setup_elapsed_ms := float(Time.get_ticks_usec() - setup_begin) / 1000.0
	var setup_notes: Dictionary = HitchProbe.notes.duplicate(true)
	var setup_events: Array = HitchProbe.events.duplicate(true)
	var setup_frame_notes: Dictionary = HitchProbe.frame_notes.duplicate(true)
	var setup_values: Array = []
	for rec in setup_records:
		setup_values.append(float(rec.ms))
	var setup_stats := _stats(setup_values)
	var setup_spikes := _collect_spikes(setup_records, setup_events, setup_frame_notes, 50.0)

	HitchProbe.reset_counters()
	var pass_begin := Time.get_ticks_usec()
	var pass_last := pass_begin
	var max_frames := _max_frames()
	if max_frames_override > 0:
		max_frames = max_frames_override
	var frames: Array = []
	var globals: Array = []
	var mem_start := float(OS.get_static_memory_usage()) / 1048576.0
	var mem_peak := mem_start
	var tex_start := _tex_mb()
	var tex_peak := tex_start
	var video_peak := _video_mb()
	var proc_peak := 0.0
	var phys_peak := 0.0
	var rest_peak := 0.0
	pilot_active = true
	for index in range(max_frames):
		_probe_frame_id += 1
		HitchProbe.begin_frame(_probe_frame_id)
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := float(now - pass_last) / 1000.0
		pass_last = now
		var rec := _sample_frame(index, _probe_frame_id, ms)
		frames.append(rec)
		globals.append(_probe_frame_id)
		if float(rec.mem) > mem_peak:
			mem_peak = float(rec.mem)
		if float(rec.tex) > tex_peak:
			tex_peak = float(rec.tex)
		if float(rec.video) > video_peak:
			video_peak = float(rec.video)
		if float(rec.node_ms) > proc_peak:
			proc_peak = float(rec.node_ms)
		if float(rec.physcb_ms) > phys_peak:
			phys_peak = float(rec.physcb_ms)
		if float(rec.rest_ms) > rest_peak:
			rest_peak = float(rec.rest_ms)
		if pilot_finished:
			break
	if not pilot_finished:
		pilot_reason = "timeout"
	_release_inputs()
	pilot_active = false
	var pass_elapsed_ms := float(Time.get_ticks_usec() - pass_begin) / 1000.0
	var mem_end := float(OS.get_static_memory_usage()) / 1048576.0
	var pass_notes: Dictionary = HitchProbe.notes.duplicate(true)
	var pass_event_list: Array = HitchProbe.events.duplicate(true)
	var pass_frame_notes: Dictionary = HitchProbe.frame_notes.duplicate(true)

	var values: Array = []
	var tex_deltas: Array = []
	var prev_tex := tex_start
	for rec in frames:
		values.append(float(rec.ms))
		var delta := float(rec.tex) - prev_tex
		prev_tex = float(rec.tex)
		tex_deltas.append({"i": int(rec.i), "frame_ms": float(rec.ms), "delta_mb": snappedf(delta, 0.01)})
	tex_deltas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.delta_mb) > float(b.delta_mb))
	var stats := _stats(values)

	# Attach / visual / photo accounting for this pass.
	var events_by_frame := {}
	for ev in pass_event_list:
		var fid := int(ev.get("frame", -1))
		if not events_by_frame.has(fid):
			events_by_frame[fid] = []
		events_by_frame[fid].append(ev)
	var attach_by_kind := {}
	var attach_paths := {}
	var reloads := 0
	var near_attaches := 0
	var attach_ms_total := 0.0
	var attach_ms_max := 0.0
	var listeners_ms_total := 0.0
	var visual_jobs := 0
	var visual_jobs_ms := 0.0
	var visual_jobs_max := 0.0
	var visual_by_owner := {}
	var photo_swaps := 0
	var photo_swap_ms_max := 0.0
	var river_built := 0
	for ev in pass_event_list:
		match String(ev.get("kind", "")):
			"attach":
				var k := String(ev.get("kind", ""))
				attach_by_kind[k] = int(attach_by_kind.get(k, 0)) + 1
				var path := String(ev.get("path", ""))
				var seen := int(attach_paths.get(path, 0)) + 1
				attach_paths[path] = seen
				if seen > 1:
					reloads += 1
				if float(ev.get("dist_m", -1.0)) >= 0.0 and float(ev.get("dist_m", 9999.0)) <= 60.0:
					near_attaches += 1
				var total_ms := float(ev.get("total_ms", 0.0))
				attach_ms_total += total_ms
				attach_ms_max = maxf(attach_ms_max, total_ms)
				listeners_ms_total += float(ev.get("listeners_ms", 0.0))
			"visual_job":
				visual_jobs += 1
				var jms := float(ev.get("ms", 0.0))
				visual_jobs_ms += jms
				visual_jobs_max = maxf(visual_jobs_max, jms)
				var key := "%s.%s" % [String(ev.get("owner", "?")), String(ev.get("method", ""))]
				visual_by_owner[key] = int(visual_by_owner.get(key, 0)) + 1
			"photo_active":
				photo_swaps += 1
				photo_swap_ms_max = maxf(photo_swap_ms_max, float(ev.get("swap_ms", 0.0)))
			"river_garden_built":
				river_built += 1

	var csv_name := "%s_%s_%s.csv" % [tag, route_id, pass_name]
	_write_csv("%s/%s" % [out_dir, csv_name], frames, pass_frame_notes, events_by_frame, tex_start)

	var spikes := _collect_spikes(frames, pass_event_list, pass_frame_notes, 50.0)
	var setup_report := {
		"settled": setup_settled,
		"elapsed_ms": snappedf(setup_elapsed_ms, 0.1),
		"load_now_ms": snappedf(load_now_ms, 0.1),
		"frames": setup_stats,
		"notes": _notes_sorted(setup_notes),
		"spikes": setup_spikes,
		"attaches_by_kind": _count_events(setup_events, "attach", "kind"),
		"visual_jobs": _count_events(setup_events, "visual_job", ""),
		"photo_swaps": _count_events(setup_events, "photo_active", ""),
		"river_garden_built": _count_events(setup_events, "river_garden_built", ""),
		"events_count": setup_events.size(),
	}

	var hazards := {}
	match String(route.mode):
		"drive":
			hazards = {"assists": drive_assists, "stuck": drive_stuck, "wall_contact_ticks": drive_walls,
				"air_ticks": drive_air, "missing_ground_checks": drive_missing_ground, "road_ray_misses": drive_road_ray_misses, "fell_ticks": drive_falls,
				"ticks": drive_ticks, "on_floor_at_end": bool(driver.body.is_on_floor()),
				"max_lateral_gap_m": snappedf(drive_max_gap, 0.01)}
		"walk":
			hazards = {"assists": walk_assists, "stuck": walk_stuck, "wall_contact_ticks": walk_walls,
				"air_ticks": walk_air, "ground_ticks": walk_ground, "falls": int(driver.walker.get("fall_through_count")) - walk_falls_start,
				"ticks": walk_ticks, "still_on_foot": bool(driver.get("on_foot")),
				"min_ground_clearance_m": snappedf(walk_min_clearance, 0.01)}
		"kayak":
			hazards = {"assists": 0, "stuck": kayak_stale, "not_afloat_ticks": kayak_not_afloat,
				"invalid_position_ticks": kayak_invalid, "ticks": kayak_ticks,
				"still_afloat": bool(river.afloat), "final_x": snappedf(float(river.boat.position.x), 0.1)}
	var pass_report := {
		"pass": pass_name,
		"completed": pilot_reason == "complete",
		"finish_reason": pilot_reason,
		"duration_s": snappedf(pass_elapsed_ms / 1000.0, 0.01),
		"simulated_seconds": snappedf(float(pilot_ticks) / 60.0, 0.01),
		"distance_m": snappedf(pilot_distance(), 0.1),
		"stats": stats,
		"attaches": attach_paths.size(),
		"attaches_by_kind": attach_by_kind,
		"reloads": reloads,
		"near_attaches_60m": near_attaches,
		"attach_ms_total": snappedf(attach_ms_total, 0.1),
		"attach_ms_max": snappedf(attach_ms_max, 0.01),
		"listeners_ms_total": snappedf(listeners_ms_total, 0.1),
		"visual_jobs": visual_jobs,
		"visual_jobs_ms": snappedf(visual_jobs_ms, 0.1),
		"visual_jobs_max_ms": snappedf(visual_jobs_max, 0.01),
		"visual_jobs_by_owner": visual_by_owner,
		"photo_swaps": photo_swaps,
		"photo_swap_ms_max": snappedf(photo_swap_ms_max, 0.01),
		"river_garden_built": river_built,
		"hazards": hazards,
		"missing_ground_examples": drive_missing_examples if String(route.mode) == "drive" else [],
		"memory": {
			"static_start_mb": snappedf(mem_start, 0.1),
			"static_peak_mb": snappedf(mem_peak, 0.1),
			"static_end_mb": snappedf(mem_end, 0.1),
			"tex_start_mb": snappedf(tex_start, 0.1),
			"tex_peak_mb": snappedf(tex_peak, 0.1),
			"video_peak_mb": snappedf(video_peak, 0.1),
			"node_process_peak_ms": snappedf(proc_peak, 0.01),
			"physics_callbacks_peak_ms": snappedf(phys_peak, 0.01),
			"render_rest_peak_ms": snappedf(rest_peak, 0.01),
			"max_tex_delta_mb": float(tex_deltas[0].delta_mb) if not tex_deltas.is_empty() else 0.0,
		},
		"top_texture_deltas": tex_deltas.slice(0, 6),
		"notes": _notes_sorted(pass_notes),
		"events_by_kind": _count_kinds(pass_event_list),
		"spikes": spikes,
		"setup": setup_report,
		"csv": csv_name,
	}
	return {"report": pass_report, "events": {"setup": setup_events, "pass": pass_event_list}}


func _max_frames() -> int:
	match String(route.mode):
		"drive":
			return 24000
		"walk":
			return 15000
		"kayak":
			return 30000
	return 18000


# ---------------------------------------------------------------------------
# Placement and readiness

func _start_focus() -> Vector3:
	match String(route.mode):
		"drive":
			var p: Vector3 = (route.curve as Curve3D).sample_baked(0.0)
			return Vector3(p.x, 0.0, p.z)
		"walk":
			var p: Vector3 = (route.legs[0] as Curve3D).sample_baked(0.0)
			return Vector3(p.x, 0.0, p.z)
		"kayak":
			return Vector3(-1000.0, 0.85, 18.0)
	return Vector3.ZERO


func _place_traveller() -> void:
	match String(route.mode):
		"drive":
			var curve: Curve3D = route.curve
			var p := curve.sample_baked(0.0)
			var dir := curve.sample_baked(3.0) - p
			var y: float = driver.road_height(Vector3(p.x, 100.0, p.z))
			if not is_finite(y):
				y = 20.0
			driver.speed = 0.0
			driver.yaw = atan2(dir.x, dir.z)
			driver.bounce_velocity = Vector3.ZERO
			driver.boundary_message = ""
			driver.body.position = Vector3(p.x, y + 0.06, p.z)
			driver.body.rotation = Vector3(0.0, float(driver.yaw), 0.0)
			driver.body.velocity = Vector3.ZERO
			driver.body.reset_physics_interpolation()
			driver.update_drive_camera(1.0)
		"walk":
			var curve: Curve3D = route.legs[0]
			var p := curve.sample_baked(0.0)
			var dir := curve.sample_baked(3.0) - p
			var y: float = driver.road_height(Vector3(p.x, 100.0, p.z))
			if not is_finite(y):
				y = 20.0
			var face := atan2(dir.x, dir.z)
			driver.on_foot = true
			driver.walk_yaw = face
			driver.walker.step_out(Vector3(p.x, y + 0.08, p.z), face)
			driver.update_walk_camera()
		"kayak":
			var start := Vector3(-1000.0, 0.85, 18.0)
			driver.on_foot = true
			driver.walk_yaw = 0.0
			driver.walker.step_out(start + Vector3.UP * 0.3, 0.0)
			river.stop = 0
			river.launch()
			river.afloat = true
			river.inflation = 0.0
			river.beached = false
			river.boat_vel = Vector2.ZERO
			river.yaw = 0.0
			river.boat.scale = Vector3.ONE
			river.boat.position = start
			river.boat.rotation = Vector3.ZERO
			river.ren.show()
			river.boat.show()
			driver.walker.animation.get_parent().hide()
			driver.camera.position = start + Vector3.UP * 2.5 + Vector3.BACK * 4.6
			driver.survey_stream.set_focus(start)


func _traveller_ready() -> bool:
	match String(route.mode):
		"drive":
			return bool(driver.body.is_on_floor())
		"walk":
			return bool(driver.walker.is_on_floor())
	return true


func _prepare_pilot_state() -> void:
	pilot_ticks = 0
	drive_curve = route.get("curve", null)
	drive_length = float(route.get("length", 0.0)) if String(route.mode) == "drive" else 0.0
	drive_distance = 0.0
	drive_check = 0.0
	drive_ticks = 0
	drive_stuck = 0
	drive_assists = 0
	drive_walls = 0
	drive_air = 0
	drive_missing_ground = 0
	drive_road_ray_misses = 0
	drive_falls = 0
	drive_last_check_progress = 0.0
	drive_max_gap = 0.0
	drive_missing_examples = []
	walk_leg = 0
	walk_curve_distance = 0.0
	walk_leg_progress = 0.0
	walk_check = 0.0
	walk_ticks = 0
	walk_ground = 0
	walk_air = 0
	walk_walls = 0
	walk_stuck = 0
	walk_assists = 0
	walk_min_clearance = 999.0
	walk_falls_start = int(driver.walker.get("fall_through_count"))
	kayak_goal = 0
	kayak_distance = 0.0
	kayak_best = INF
	kayak_stale = 0
	kayak_ticks = 0
	kayak_not_afloat = 0
	kayak_invalid = 0
	kayak_last_pos = Vector2(-1000.0, 18.0)


func _traveller_pos() -> Vector3:
	match String(route.mode):
		"drive":
			return driver.body.position
		"walk":
			return driver.walker.position
		"kayak":
			return river.boat.position
	return Vector3.ZERO


func _has_ground_support(body: CharacterBody3D) -> bool:
	var space := body.get_world_3d().direct_space_state
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(body.position + Vector3.UP * 1.5, body.position - Vector3.UP * 3.0, 1 | 2 | 8 | 16, [body.get_rid()])
	return not space.intersect_ray(query).is_empty()


func pilot_distance() -> float:
	match String(route.mode):
		"drive":
			return minf(drive_distance, drive_length)
		"walk":
			return walk_curve_distance + walk_leg_progress
		"kayak":
			return kayak_distance
	return 0.0


func _finish_pass(reason: String) -> void:
	pilot_finished = true
	pilot_reason = reason
	_release_inputs()


# ---------------------------------------------------------------------------
# Pilot state and per-physics-tick control (production inputs)

var pilot_active := false
var pilot_finished := false
var pilot_reason := ""
var pilot_ticks := 0
# drive
var drive_curve: Curve3D
var drive_length := 0.0
var drive_distance := 0.0
var drive_check := 0.0
var drive_ticks := 0
var drive_stuck := 0
var drive_assists := 0
var drive_walls := 0
var drive_air := 0
var drive_missing_ground := 0
var drive_road_ray_misses := 0
var drive_falls := 0
var drive_last_check_progress := 0.0
var drive_max_gap := 0.0
var drive_missing_examples: Array = []
# walk
var walk_leg := 0
var walk_curve_distance := 0.0
var walk_leg_progress := 0.0
var walk_check := 0.0
var walk_ticks := 0
var walk_ground := 0
var walk_air := 0
var walk_walls := 0
var walk_stuck := 0
var walk_assists := 0
var walk_min_clearance := 999.0
var walk_falls_start := 0
# kayak
var kayak_goal := 0
var kayak_distance := 0.0
var kayak_best := INF
var kayak_stale := 0
var kayak_ticks := 0
var kayak_not_afloat := 0
var kayak_invalid := 0
var kayak_last_pos := Vector2.ZERO


func pilot_tick(delta: float) -> void:
	if not pilot_active or pilot_finished:
		return
	pilot_ticks += 1
	match String(route.mode):
		"drive":
			_tick_drive(delta)
		"walk":
			_tick_walk(delta)
		"kayak":
			_tick_kayak(delta)


func _tick_drive(_delta: float) -> void:
	var body: CharacterBody3D = driver.body
	var curve := drive_curve
	drive_ticks += 1
	var at := Vector3(body.position.x, 0.0, body.position.z)
	var progress := curve.get_closest_offset(at)
	var limit_dist := progress
	var gap := curve.sample_baked(limit_dist).distance_to(at)
	if gap > drive_max_gap:
		drive_max_gap = gap
	if gap < 8.0 and limit_dist > drive_distance:
		drive_distance = minf(limit_dist, drive_length)
	if drive_ticks % 6 == 0:
		var road_y: float = driver.road_height(body.position)
		if not is_finite(road_y):
			drive_road_ray_misses += 1
		if not _has_ground_support(body):
			drive_missing_ground += 1
			if drive_missing_examples.size() < 8:
				drive_missing_examples.append({"tick": drive_ticks, "pos": [snappedf(body.position.x, 0.1), snappedf(body.position.y, 0.1), snappedf(body.position.z, 0.1)],
					"gap_m": snappedf(gap, 0.01), "on_floor": body.is_on_floor(), "dist_m": snappedf(drive_distance, 0.1)})
		if not body.position.is_finite() or body.position.y < -10.0:
			drive_falls += 1
	if not body.is_on_floor():
		drive_air += 1
	for j in body.get_slide_collision_count():
		var hit := body.get_slide_collision(j)
		if absf(hit.get_normal().y) < 0.45:
			drive_walls += 1
	if drive_distance >= drive_length - 2.0:
		_finish_pass("complete")
		return
	if drive_ticks % 150 == 0:
		if drive_distance - drive_last_check_progress < 1.5:
			# Progress stalled (traffic is disabled, so this indicates a blocked
			# lane or controller snag). Nudge the truck back onto the waypoints
			# and count it as an assist.
			drive_stuck += 1
			drive_assists += 1
			var p := curve.sample_baked(minf(drive_distance + 2.0, drive_length - 0.5))
			var ahead_p := curve.sample_baked(minf(drive_distance + 5.0, drive_length - 0.5))
			var dir := ahead_p - p
			var y: float = driver.road_height(Vector3(p.x, 100.0, p.z))
			if is_finite(y):
				driver.yaw = atan2(dir.x, dir.z)
				body.position = Vector3(p.x, y + 0.06, p.z)
				body.rotation = Vector3(0.0, float(driver.yaw), 0.0)
				body.velocity = Vector3.ZERO
				driver.speed = 0.0
				driver.bounce_velocity = Vector3.ZERO
				body.reset_physics_interpolation()
			if drive_assists > 14:
				_finish_pass("stuck")
				return
		drive_last_check_progress = drive_distance
	var speed := absf(float(driver.speed))
	var best := curve.sample_baked(minf(drive_distance + 0.5, drive_length))
	var from := Vector3(best.x, 0.0, best.z)
	var ahead := clampf(speed * 0.55, 3.5, 10.0)
	var vector := curve.sample_baked(minf(drive_distance + ahead, drive_length)) - from
	var error := wrapf(atan2(vector.x, vector.z) - float(driver.yaw), -PI, PI)
	var steer := clampf(-atan(2.0 * float(driver.WHEELBASE) * sin(error) / maxf(vector.length(), 0.2)) / 0.46, -1.0, 1.0)
	for action in ["gas", "brake", "left", "right"]:
		Input.action_release(action)
	Input.action_press("right" if steer > 0.0 else "left", absf(steer))
	var speed_limit := drive_speed_cap
	for distance in range(0, 44, 4):
		var near := curve.sample_baked(minf(drive_distance + distance, drive_length))
		var mid := curve.sample_baked(minf(drive_distance + distance + 5, drive_length))
		var far := curve.sample_baked(minf(drive_distance + distance + 10, drive_length))
		var v1 := mid - near
		var v2 := far - mid
		if v1.length() > 0.1 and v2.length() > 0.1 and v1.angle_to(v2) > 0.16:
			speed_limit = minf(speed_limit, sqrt(9.0 + 10.0 * float(distance)))
	if speed < speed_limit:
		Input.action_press("gas")
	elif speed > speed_limit + 0.5:
		Input.action_press("brake", 0.7)


func _tick_walk(_delta: float) -> void:
	var walker: CharacterBody3D = driver.walker
	var legs: Array = route.legs
	var lengths: Array = route.leg_lengths
	walk_ticks += 1
	if walker.is_on_floor():
		walk_ground += 1
	else:
		walk_air += 1
	for j in walker.get_slide_collision_count():
		if absf(walker.get_slide_collision(j).get_normal().y) < 0.45:
			walk_walls += 1
	if walk_ticks % 12 == 0 and walker.is_on_floor():
		var surface_y: float = driver.road_height(walker.position)
		if is_finite(surface_y):
			walk_min_clearance = minf(walk_min_clearance, absf(walker.position.y - surface_y))
	if walk_leg >= legs.size():
		_finish_pass("complete")
		return
	var curve: Curve3D = legs[walk_leg]
	var length := float(lengths[walk_leg])
	var at := Vector3(walker.position.x, 0.0, walker.position.z)
	var progress := curve.get_closest_offset(at)
	if progress >= length - 0.6:
		if walk_leg >= legs.size() - 1:
			_finish_pass("complete")
			return
		walk_curve_distance += length
		walk_leg += 1
		walk_check = 0.0
		curve = legs[walk_leg]
		length = float(lengths[walk_leg])
		progress = 0.0
	if progress > walk_leg_progress:
		walk_leg_progress = progress
	if walk_ticks % 180 == 0:
		if walk_leg_progress - walk_check < 0.8:
			walk_assists += 1
			# Re-seat on the waypoint line if blocked (no traffic is active).
			var p := curve.sample_baked(minf(walk_leg_progress + 1.0, length - 0.1))
			var ahead_p := curve.sample_baked(minf(walk_leg_progress + 4.0, length))
			var dir := ahead_p - p
			var face := atan2(dir.x, dir.z)
			var y: float = driver.road_height(Vector3(p.x, 100.0, p.z))
			if is_finite(y):
				driver.walk_yaw = face
				walker.step_out(Vector3(p.x, y + 0.06, p.z), face)
			if walk_assists > 10:
				_finish_pass("stuck")
				return
		walk_check = walk_leg_progress
	var look := minf(walk_leg_progress + 2.0, length)
	var target := curve.sample_baked(look)
	if look >= length - 0.01:
		target += (curve.sample_baked(length) - curve.sample_baked(length - 2.0)).normalized() * 1.5
	var dx := target.x - at.x
	var dz := target.z - at.z
	if dx * dx + dz * dz > 0.0001:
		driver.walk_yaw = atan2(dx, dz)
	Input.action_release("brake")
	Input.action_release("left")
	Input.action_release("right")
	Input.action_press("gas")


func _tick_kayak(_delta: float) -> void:
	var goals: Array = route.goals
	kayak_ticks += 1
	if not bool(river.afloat):
		kayak_not_afloat += 1
	var pos: Vector3 = river.boat.position
	if not pos.is_finite():
		kayak_invalid += 1
		_finish_pass("invalid")
		return
	if kayak_goal >= goals.size():
		_finish_pass("complete")
		return
	var p := Vector2(pos.x, pos.z)
	var goal: Vector2 = goals[kayak_goal]
	var diff := goal - p
	if diff.length() < 3.8:
		kayak_goal += 1
		kayak_best = INF
		kayak_stale = 0
		if kayak_goal >= goals.size():
			_finish_pass("complete")
			return
		goal = goals[kayak_goal]
		diff = goal - p
	kayak_distance += p.distance_to(kayak_last_pos)
	kayak_last_pos = p
	var heading: Vector2 = diff.normalized() * 4.8 - river.river_flow(p.x, p.y)
	var error := wrapf(atan2(heading.x, heading.y) - float(river.yaw), -PI, PI)
	var thrust := 1.0 if absf(error) < 1.0 else 0.25
	Input.action_release("brake")
	Input.action_release("left")
	Input.action_release("right")
	Input.action_press("gas", thrust)
	var steer := clampf(error * 2.35, -1.0, 1.0)
	if steer > 0.01:
		Input.action_press("left", steer)
	elif steer < -0.01:
		Input.action_press("right", -steer)
	if diff.length() < kayak_best - 0.1:
		kayak_best = diff.length()
		kayak_stale = 0
	else:
		kayak_stale += 1
	if kayak_stale > 600:
		_finish_pass("blocked")


# ---------------------------------------------------------------------------
# Sampling, statistics and output

func _tex_mb() -> float:
	return float(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)) / 1048576.0


func _video_mb() -> float:
	return float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0


func _sample_frame(index: int, frame_id: int, ms: float) -> Dictionary:
	var pos := _traveller_pos()
	var node_proc_ms := float(tail_probe.process_at - head_probe.process_at) / 1000.0
	var phys_cb_ms := float(tail_probe.physics_at - head_probe.physics_at) / 1000.0
	var ticks := head_probe.physics_count - _last_phys_count
	_last_phys_count = head_probe.physics_count
	var rest_ms := ms - node_proc_ms - phys_cb_ms
	return {
		"i": index, "fid": frame_id,
		"ms": snappedf(ms, 0.001),
		"x": snappedf(pos.x, 0.01), "z": snappedf(pos.z, 0.01),
		"dist": snappedf(pilot_distance(), 0.01),
		"mem": snappedf(float(OS.get_static_memory_usage()) / 1048576.0, 0.01),
		"tex": snappedf(_tex_mb(), 0.001),
		"video": snappedf(_video_mb(), 0.01),
		"draw": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"prim": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"node_ms": snappedf(node_proc_ms, 0.001),
		"physcb_ms": snappedf(phys_cb_ms, 0.001),
		"rest_ms": snappedf(rest_ms, 0.001),
		"ticks": ticks,
		"res": int(stream.loaded_paths().size()),
		"pend": int(stream.pending_count()),
		"vj": int(stream.pending_visual_jobs()),
	}


func _stats(values: Array) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	var n := sorted.size()
	if n == 0:
		return {"frames": 0, "avg_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0,
			"over_50": 0, "over_100": 0, "over_250": 0}
	var sum := 0.0
	var over_50 := 0
	var over_100 := 0
	var over_250 := 0
	for v in sorted:
		sum += float(v)
		if float(v) > 50.0:
			over_50 += 1
		if float(v) > 100.0:
			over_100 += 1
		if float(v) > 250.0:
			over_250 += 1
	return {
		"frames": n,
		"avg_ms": snappedf(sum / float(n), 0.01),
		"p50_ms": snappedf(_percentile(sorted, 0.50), 0.01),
		"p95_ms": snappedf(_percentile(sorted, 0.95), 0.01),
		"p99_ms": snappedf(_percentile(sorted, 0.99), 0.01),
		"max_ms": snappedf(float(sorted[n - 1]), 0.01),
		"over_50": over_50,
		"over_100": over_100,
		"over_250": over_250,
	}


func _percentile(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(ceil(p * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])


func _notes_sorted(notes: Dictionary) -> Array:
	var rows: Array = []
	for label in notes:
		var rec: Dictionary = notes[label]
		rows.append({"label": String(label), "n": int(rec.get("n", 0)),
			"total_ms": snappedf(float(rec.get("total_ms", 0.0)), 0.01),
			"max_ms": snappedf(float(rec.get("max_ms", 0.0)), 0.01)})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.total_ms) > float(b.total_ms))
	return rows


func _count_events(events: Array, kind: String, field: String) -> Variant:
	if field.is_empty():
		var n := 0
		for ev in events:
			if String(ev.get("kind", "")) == kind:
				n += 1
		return n
	var counts := {}
	for ev in events:
		if String(ev.get("kind", "")) == kind:
			var key := String(ev.get(field, ""))
			counts[key] = int(counts.get(key, 0)) + 1
	return counts


func _count_kinds(events: Array) -> Dictionary:
	var counts := {}
	for ev in events:
		var kind := String(ev.get("kind", ""))
		counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


func _classify_notes(d: Dictionary) -> Dictionary:
	var out := {"attach": 0.0, "visual": 0.0, "photo": 0.0, "callback": 0.0, "stream": 0.0, "river": 0.0, "other": 0.0}
	for label in d:
		var ms := float(d[label])
		var text := String(label)
		if text.begins_with("attach."):
			out.attach += ms
		elif text.begins_with("visual."):
			out.visual += ms
		elif text.begins_with("photo."):
			out.photo += ms
		elif text.begins_with("cb.") or text.begins_with("civic.") or text.begins_with("fc.") or text.begins_with("i95.fit"):
			out.callback += ms
		elif text.begins_with("stream."):
			out.stream += ms
		elif text.begins_with("river.") or text.begins_with("garden."):
			out.river += ms
		else:
			out.other += ms
	return out


func _collect_spikes(records: Array, events: Array, frame_notes: Dictionary, threshold: float) -> Array:
	var events_by_frame := {}
	for ev in events:
		var fid := int(ev.get("frame", -1))
		if fid < 0:
			continue
		if not events_by_frame.has(fid):
			events_by_frame[fid] = []
		events_by_frame[fid].append(ev)
	var spikes: Array = []
	for i in range(records.size()):
		var rec: Dictionary = records[i]
		var ms := float(rec.ms)
		if ms < threshold:
			continue
		var fid := int(rec.fid)
		var frame_events: Array = events_by_frame.get(fid, [])
		var notes: Array = []
		if frame_notes.has(fid):
			for label in frame_notes[fid]:
				var label_ms := float(frame_notes[fid][label])
				if label_ms >= 0.25:
					notes.append({"label": String(label), "ms": snappedf(label_ms, 0.01)})
			notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.ms) > float(b.ms))
		var compact_events: Array = []
		for ev in frame_events:
			var row := {"kind": String(ev.get("kind", ""))}
			for key in ["path", "file", "kind_name", "kind", "dist_m", "instantiate_ms", "add_ms", "listeners_ms", "total_ms", "owner", "method", "ms", "chunks", "swap_ms", "camera"]:
				if ev.has(key) and key != "kind":
					row[key] = ev[key]
			if String(ev.get("kind", "")) == "attach":
				row["kind"] = "attach"
				row["cell_kind"] = ev.get("kind", "")
				row["cell_file"] = ev.get("file", "")
			compact_events.append(row)
		spikes.append({"i": i, "fid": fid, "frame_ms": snappedf(ms, 0.01), "node_ms": rec.get("node_ms", 0.0),
			"physcb_ms": rec.get("physcb_ms", 0.0), "rest_ms": rec.get("rest_ms", 0.0), "ticks": rec.get("ticks", 0),
			"dist_m": rec.get("dist", 0.0), "notes": notes, "events": compact_events})
	return spikes


func _write_csv(path: String, frames: Array, frame_notes: Dictionary, events_by_frame: Dictionary, tex_start: float) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("AUDIT cannot write ", path)
		return
	file.store_line("i,frame_ms,dist_m,x,z,mem_mb,tex_mb,tex_delta_mb,video_mb,draw_calls,primitives,node_ms,physcb_ms,rest_ms,ticks,resident,pending,visual_jobs,attach_ms,visual_ms,photo_ms,callback_ms,stream_ms,river_ms,other_ms,events")
	var prev_tex := tex_start
	for rec in frames:
		var fid := int(rec.fid)
		var notes: Dictionary = frame_notes.get(fid, {})
		var cls := _classify_notes(notes)
		var ev_text := ""
		if events_by_frame.has(fid):
			var counts := {}
			for ev in events_by_frame[fid]:
				var kind := String(ev.get("kind", ""))
				if kind == "attach":
					kind = "attach:" + String(ev.get("kind", ""))
				counts[kind] = int(counts.get(kind, 0)) + 1
			var parts: Array = []
			for key in counts:
				parts.append("%s=%d" % [String(key), int(counts[key])])
			ev_text = ";".join(parts)
		var delta := float(rec.tex) - prev_tex
		prev_tex = float(rec.tex)
		file.store_line("%d,%.3f,%.2f,%.2f,%.2f,%.2f,%.3f,%.3f,%.2f,%d,%d,%.3f,%.3f,%.3f,%d,%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%s" % [
			int(rec.i), float(rec.ms), float(rec.dist), float(rec.x), float(rec.z), float(rec.mem), float(rec.tex), delta,
			float(rec.video), int(rec.draw), int(rec.prim), float(rec.node_ms), float(rec.physcb_ms), float(rec.rest_ms), int(rec.ticks),
			int(rec.res), int(rec.pend),
			int(rec.vj), cls.attach, cls.visual, cls.photo, cls.callback, cls.stream, cls.river, cls.other, ev_text])
	file.close()
