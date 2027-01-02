extends RefCounted
## Opt-in main-thread hitch probe for the city streaming audit.
##
## Dormant unless tools/audit_city_streaming.gd calls `start()`. Production runs
## pay one static bool check per call site. When active, `note()` accumulates
## labelled timings (total/count/max and per-frame buckets) and `event()` stores
## structured rows (cell attach split, visual job, photo swap, river garden...).

static var enabled := false
static var frame := -1
static var origin_usec := 0
static var notes: Dictionary = {}
static var frame_notes: Dictionary = {}
static var events: Array[Dictionary] = []


static func start() -> void:
	enabled = true
	origin_usec = Time.get_ticks_usec()
	frame = -1
	notes.clear()
	frame_notes.clear()
	events.clear()


static func stop() -> void:
	enabled = false


static func reset_counters() -> void:
	notes.clear()
	events.clear()
	frame_notes.clear()
	frame = -1


static func begin_frame(index: int) -> void:
	frame = index


## Record the time since `started_usec` under `label` and return a fresh stamp.
static func mark(label: String, started_usec: int) -> int:
	if not enabled:
		return 0
	var now := Time.get_ticks_usec()
	note(label, now - started_usec)
	return now


static func note(label: String, usec: int) -> void:
	if not enabled:
		return
	var ms := maxf(0.0, float(usec) * 0.001)
	var rec: Dictionary = notes.get(label, {"n": 0, "total_ms": 0.0, "max_ms": 0.0})
	rec["n"] = int(rec["n"]) + 1
	rec["total_ms"] = float(rec["total_ms"]) + ms
	if ms > float(rec["max_ms"]):
		rec["max_ms"] = ms
	notes[label] = rec
	if frame >= 0:
		var bucket: Dictionary = frame_notes.get(frame, {})
		bucket[label] = float(bucket.get(label, 0.0)) + ms
		frame_notes[frame] = bucket


static func event(kind: String, data: Dictionary) -> void:
	if not enabled:
		return
	var row := data.duplicate()
	row["kind"] = kind
	row["frame"] = frame
	row["t_ms"] = snappedf(float(Time.get_ticks_usec() - origin_usec) * 0.001, 0.01)
	events.append(row)


static func milestone(label: String) -> void:
	event("milestone", {"label": label})


static func summary() -> Dictionary:
	return {"notes": notes, "events": events}
