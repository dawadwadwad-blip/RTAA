@tool
extends Node3D
## Radius-based scene loading. The index stores paths, so packing the world
## scene does not load the terrain textures, building meshes or road paths.
##
## Streaming policy:
## - Cells are requested and attached in priority order: collision-bearing
##   kinds (terrain, street, viaducts, buildings, landmark) first, then
##   route/support data, then decorative kinds (facade, dressing,
##   streetscape). Within a tier, nearer cells win.
## - At most `async_attach_per_frame` cells attach per frame, and attaching
##   stops early once `attach_budget_ms` of main-thread time was spent, so a
##   slow terrain cell cannot chain into a second hitch in the same frame.
## - Unload uses hysteresis (`unload_margin_m` band plus a minimum resident
##   age on the gradual cull path) so oscillating across a chunk boundary or
##   turning around there does not thrash load/unload cycles.
## - `load_now_critical(at)` synchronously attaches only the collision tier
##   near `at` (spawn/teleport landings) and leaves the rest to the threaded
##   queue. `load_now(at)` keeps the historical attach-everything behavior
##   for editor/tool callers that probe `resident_layer()` right away.
## - With `batch_static_geometry`, each attached cell's static opaque
##   geometry is merged per material group after cell_ready handlers run
##   (see tools/static_batching.gd). Draw calls drop; pixels do not change.

const StaticBatching = preload("res://tools/static_batching.gd")
const BATCH_KINDS: Array[String] = ["facade", "street", "dressing", "streetscape", "corner", "viaducts", "landmark"]
const BATCH_SUBTREES: Array[String] = ["PhotoReconstruction", "BroadTerrace", "JeffersonAvenue", "JeffersonCrest", "LibbyHill"]

signal cell_ready(path: String, layer: Node3D)
signal cell_attached(path: String, kind: String, elapsed_us: int)
signal cell_requested(path: String, kind: String)
signal cell_detached(path: String, kind: String)

@export_range(1, 3) var async_attach_per_frame := 1
@export var landmark_load_margin_m := 60.0
## Main-thread milliseconds one _process tick may spend attaching cells
## before the remainder waits for the next frame.
@export var attach_budget_ms := 10.0
## Radius around a load_now_critical focus for synchronous collision attach.
@export var critical_radius_m := 160.0
## Seconds a gradually-culled cell must stay resident before it can be
## removed on the hysteresis path (load_now still culls immediately).
@export var min_resident_seconds := 1.0
## Merge static opaque geometry per attached cell by material group.
## Off by default; FreeDrive enables it (RVA_BATCH=0 disables). Runs after
## cell_ready handlers so their runtime additions/dressing are included.
## Buildings cells are limited to runtime-added prop subtrees; terrain and
## the authored building cell are never batched.
@export var batch_static_geometry := false
## Also batch pilot-block facade textures through the offline atlas
## (tools/atlas_pilot_build.gd). No-op when res://atlas_pilot/manifest.json
## is absent. FreeDrive enables via RVA_ATLAS (default on when present).
@export var atlas_batching := false

@export var cells: Array[Dictionary] = []:
	set(value):
		cells = value
		_kind_of.clear()
		for entry: Dictionary in cells:
			_kind_of[entry.path] = entry.kind
@export var preview_focus := Vector3.ZERO
@export var load_radius_m := 385.0
@export var unload_margin_m := 120.0

var _resident: Dictionary = {}
var _pending: Dictionary = {}
## Finished threaded loads waiting for dependencies to attach. Holding the
## asset avoids dropping and re-requesting a cell whose support is not
## resident at the moment its load completes.
var _ready_assets: Dictionary = {}
var _failed: Dictionary = {}
var _focus := Vector3.ZERO
var _timer := 0.0
var _support := {}
var _settled_at := Vector2.INF
var _resident_since: Dictionary = {}
var _kind_of: Dictionary = {}
var _attach_counts: Dictionary = {}
var _cull_counts: Dictionary = {}
var _request_counts: Dictionary = {}
var _pending_max := 0
var _attach_ms_max := 0.0

# Preserve original cell IDs in dependencies, editor tools and callbacks.
# Redirect only the actual file reads for this free-drive world.
var _baked := {}
const MANIFEST := "res://assets/rva_gis/hill_cache/manifest.json"
const TERRAIN_MANIFEST := "res://assets/rva_gis/terrain_cache/manifest.json"
const MAX_PENDING := 6
const CRITICAL_PENDING_CAP := 8

func _ready() -> void:
	if not Engine.is_editor_hint() and get_parent().has_node("FreeDrive"):
		_baked = _validated_cache()
		if OS.get_environment("RVA_SKIP_TERRAIN_CACHE") != "1":
			_baked.merge(_validated_cache(TERRAIN_MANIFEST))
	_kind_of.clear()
	for entry: Dictionary in cells:
		_kind_of[entry.path] = entry.kind
	load_now(preview_focus)


func _validated_cache(manifest := MANIFEST) -> Dictionary:
	if not FileAccess.file_exists(manifest):
		return {}
	if manifest == MANIFEST and OS.get_environment("RVA_SKIP_HILL_CACHE") == "1":
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	if not data is Dictionary or not data.get("sources") is Dictionary or not data.get("cells") is Dictionary:
		return {}
	for source in data.sources:
		if not FileAccess.file_exists(source) or FileAccess.get_md5(source) != data.sources[source]:
			return {}
	for target in data.cells.values():
		if not FileAccess.file_exists(target):
			return {}
	return data.cells


func _source(path: String) -> String:
	return _baked.get(path, path)


func set_focus(at: Vector3) -> void:
	_focus = at


func loaded_paths() -> Array:
	return _resident.keys()


func resident_layer(path: String) -> Node3D:
	var layer: Variant = _resident.get(path)
	return layer if layer is Node3D else null


func pending_count() -> int:
	return _pending.size() + _ready_assets.size()


## True while any wanted cell is still pending or queued for a later scan.
## Benchmarks and tests poll this instead of guessing settle times.
func is_streaming() -> bool:
	if not _pending.is_empty() or not _ready_assets.is_empty() or not _batch_queue.is_empty():
		return true
	var support := _support_paths()
	for entry: Dictionary in cells:
		var path: String = entry.path
		if _failed.has(path) or _resident.has(path):
			continue
		if _wanted(entry, support) and _has_support(entry):
			return true
	return false


func metrics() -> Dictionary:
	return {
		"resident": _resident.size(),
		"resident_by_kind": _counts_by_kind(_resident.keys()),
		"pending": _pending.size() + _ready_assets.size(),
		"pending_max": _pending_max,
		"failed": _failed.size(),
		"attach_counts_by_kind": _attach_counts.duplicate(),
		"cull_counts_by_kind": _cull_counts.duplicate(),
		"request_counts_by_kind": _request_counts.duplicate(),
		"attach_ms_max": snappedf(_attach_ms_max, 0.001),
		"attach_per_frame_limit": async_attach_per_frame,
		"attach_budget_ms": attach_budget_ms,
		"critical_radius_m": critical_radius_m,
	}


func _counts_by_kind(paths: Array) -> Dictionary:
	var counts := {}
	for path: String in paths:
		var kind: String = _kind_of.get(path, "")
		counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


# ---------------------------------------------------------------------------
# Priority policy (static so tests can exercise it without a world)

## Collision-bearing kinds form tier 0. Decorative kinds come last. Unknown
## kinds sit in the middle so new content still streams before decoration.
static func priority_tier(kind: String) -> int:
	match kind:
		"terrain", "street", "viaducts", "buildings", "building", "landmark", "corner":
			return 0
		"paths":
			return 1
		"facade", "dressing", "streetscape":
			return 2
	return 1


static func collision_critical(kind: String) -> bool:
	return priority_tier(kind) == 0


func _entry_less(a: Dictionary, b: Dictionary) -> bool:
	var tier_a := priority_tier(a.kind)
	var tier_b := priority_tier(b.kind)
	if tier_a != tier_b:
		return tier_a < tier_b
	var dist_a := _distance(a)
	var dist_b := _distance(b)
	if not is_equal_approx(dist_a, dist_b):
		return dist_a < dist_b
	return String(a.path) < String(b.path)


func _sorted_by_priority(entries: Array) -> Array:
	var sorted := entries.duplicate()
	sorted.sort_custom(_entry_less)
	return sorted


func _wanted_entries(support: Dictionary) -> Array:
	var wanted: Array = []
	for entry: Dictionary in cells:
		var path: String = entry.path
		if _resident.has(path) or _pending.has(path) or _ready_assets.has(path) or _failed.has(path):
			continue
		if _wanted(entry, support) and _has_support(entry):
			wanted.append(entry)
	return _sorted_by_priority(wanted)


func _note_request(path: String, kind: String) -> void:
	_request_counts[kind] = int(_request_counts.get(kind, 0)) + 1
	cell_requested.emit(path, kind)


func _sync_load_entry(entry: Dictionary) -> bool:
	var path: String = entry.path
	_note_request(path, entry.kind)
	var asset: PackedScene
	if _ready_assets.has(path):
		asset = _ready_assets[path].asset as PackedScene
		_ready_assets.erase(path)
	elif _pending.has(path):
		asset = ResourceLoader.load_threaded_get(_source(path)) as PackedScene
		_pending.erase(path)
	else:
		asset = ResourceLoader.load(_source(path), "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_add(path, asset, entry.kind)
	return _resident.has(path)


## Synchronous passes over wanted cells in priority order. A cell is only
## loaded once its dependencies are resident; later passes pick up cells
## unlocked by earlier attaches. Returns cells still waiting on support
## (or filtered out when `critical_only`).
func _sync_wanted_passes(support: Dictionary, critical_only: bool) -> Array:
	var remaining: Array = []
	for entry: Dictionary in cells:
		var path: String = entry.path
		if _resident.has(path) or _failed.has(path):
			continue
		if _wanted(entry, support):
			remaining.append(entry)
	remaining = _sorted_by_priority(remaining)
	var deferred: Array = []
	for _pass: int in range(remaining.size() + 1):
		var progress := false
		var still: Array = []
		for entry: Dictionary in remaining:
			var path: String = entry.path
			if _resident.has(path) or _failed.has(path):
				progress = true
				continue
			if critical_only and not (collision_critical(entry.kind) and _distance(entry) <= critical_radius_m):
				still.append(entry)
				continue
			if not _has_support(entry):
				still.append(entry)
				continue
			_sync_load_entry(entry)
			progress = true
		remaining = still
		if remaining.is_empty() or not progress:
			break
	for entry: Dictionary in remaining:
		if not _resident.has(entry.path) and not _failed.has(entry.path):
			deferred.append(entry)
	return deferred


func load_now(at: Vector3) -> void:
	_focus = at
	_settled_at = Vector2.INF
	var support := _support_paths()
	_support = support
	_cull(support)
	# Collision tier first so an interrupted synchronous load (or a caller
	# that only waits a couple of frames) still leaves drivable ground.
	_sync_wanted_passes(support, false)


## Synchronous collision-first load for spawn/teleport landings: attach the
## collision tier near `at` now, queue everything else on worker threads.
## Headless falls back to load_now because threaded loads are unreliable
## with the dummy renderer (see _process).
func load_now_critical(at: Vector3) -> void:
	_focus = at
	_settled_at = Vector2.INF
	var support := _support_paths()
	_support = support
	_cull(support)
	if DisplayServer.get_name() == "headless":
		_sync_wanted_passes(support, false)
		return
	# Dependencies outside the critical radius still gate attach; those
	# fall through to the threaded queue below.
	var deferred := _sync_wanted_passes(support, true)
	_request_entries(_sorted_by_priority(deferred), CRITICAL_PENDING_CAP)


func _request_entries(queue: Array, pending_cap: int) -> void:
	var terrain_pending := false
	for pending: Dictionary in _pending.values():
		if pending.kind == "terrain":
			terrain_pending = true
	for entry: Dictionary in queue:
		# Only in-flight loads count against the cap: held assets waiting on
		# dependencies must never starve those dependencies of a request.
		if _pending.size() >= pending_cap:
			break
		if _failed.has(entry.path) or _resident.has(entry.path) or _pending.has(entry.path) or _ready_assets.has(entry.path):
			continue
		if entry.kind == "terrain":
			if terrain_pending:
				continue
			terrain_pending = true
		var path: String = entry.path
		_note_request(path, entry.kind)
		var err := ResourceLoader.load_threaded_request(_source(path), "PackedScene", false, ResourceLoader.CACHE_MODE_IGNORE)
		if err == OK:
			_pending[path] = entry
			_pending_max = maxi(_pending_max, _pending.size() + _ready_assets.size())
		else:
			_add(path, null)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if DisplayServer.get_name() == "headless":
		# The dummy renderer cannot reliably initialize materials from threaded scene loads.
		_timer -= delta
		if _timer <= 0.0:
			_timer = 0.12
			load_now(_focus)
		return
	_timer -= delta
	var scan_due := _timer <= 0.0
	if not scan_due and _pending.is_empty() and _ready_assets.is_empty() and _batch_queue.is_empty():
		return
	# A worker may take many frames. Reuse the dependency set until the
	# next spatial scan, and check the live position before attaching.
	if scan_due:
		_timer = 0.16
		if _pending.is_empty() and _ready_assets.is_empty() and _batch_queue.is_empty() and _settled_at == Vector2(_focus.x, _focus.z):
			return
		_support = _support_paths()
		_prune_ready(_support)
	var support := _support
	var added := _attach_ready(support)
	_drain_batch_queue()
	if not scan_due:
		return
	# Avoid detaching an entire block on a frame that just attached one,
	# but always top up threaded requests so the queue never starves.
	var removed := false
	if added == 0:
		removed = _cull(support, 1, true)
	var queue := _wanted_entries(support)
	_request_entries(queue, MAX_PENDING)
	if not removed and queue.is_empty() and _pending.is_empty() and _ready_assets.is_empty():
		_settled_at = Vector2(_focus.x, _focus.z)
	else:
		_settled_at = Vector2.INF


## Drop held assets whose cell left the hysteresis band entirely; the cell
## will be re-requested if the focus returns.
func _prune_ready(support: Dictionary) -> void:
	for path: String in _ready_assets.keys():
		var entry: Dictionary = _ready_assets[path].entry
		if not _wanted(entry, support) and _distance(entry) > load_radius_m + unload_margin_m:
			_ready_assets.erase(path)


## Harvest finished threaded loads into _ready_assets, then attach held
## cells in priority order, bounded by count and by main-thread time.
## Cells whose dependencies are not resident yet stay held (not dropped).
## Returns cells attached this tick.
func _attach_ready(support: Dictionary) -> int:
	for path: String in _pending.keys():
		var status := ResourceLoader.load_threaded_get_status(_source(path))
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var entry: Dictionary = _pending[path]
		_pending.erase(path)
		if status != ResourceLoader.THREAD_LOAD_LOADED:
			_add(path, null)
			continue
		var asset := ResourceLoader.load_threaded_get(_source(path)) as PackedScene
		if asset == null:
			_add(path, null)
			continue
		_ready_assets[path] = {"entry": entry, "asset": asset}
	var added := 0
	var spent_us := 0
	var held_entries: Array = []
	for held: Dictionary in _ready_assets.values():
		held_entries.append(held.entry)
	for entry: Dictionary in _sorted_by_priority(held_entries):
		var path: String = entry.path
		if not _ready_assets.has(path):
			continue
		if not ((_wanted(entry, support) or _distance(entry) <= load_radius_m + unload_margin_m) and _has_support(entry)):
			continue
		var asset: PackedScene = _ready_assets[path].asset as PackedScene
		_ready_assets.erase(path)
		var before := Time.get_ticks_usec()
		_add(path, asset, entry.kind)
		spent_us += Time.get_ticks_usec() - before
		added += 1
		# Keep the default to one main-thread attachment per frame, and stop
		# early after a slow attach even when the count limit allows more.
		if added >= async_attach_per_frame or float(spent_us) / 1000.0 >= attach_budget_ms:
			break
	return added


func _distance(entry: Dictionary) -> float:
	var bounds: Rect2 = entry.bounds
	var p := Vector2(_focus.x, _focus.z)
	var nearest := p.clamp(bounds.position, bounds.end)
	return p.distance_to(nearest)


func _wanted(entry: Dictionary, support: Dictionary) -> bool:
	var radius := load_radius_m + _margin(entry)
	return support.has(entry.path) or _distance(entry) <= radius


func _margin(entry: Dictionary) -> float:
	if entry.kind == "terrain":
		return 150.0
	if entry.kind == "landmark":
		return landmark_load_margin_m
	return 0.0


func _support_paths() -> Dictionary:
	var paths := {}
	for entry: Dictionary in cells:
		var margin := unload_margin_m if _resident.has(entry.path) else 0.0
		if entry.kind == "landmark":
			margin += landmark_load_margin_m
		if _distance(entry) <= load_radius_m + margin:
			for path: String in _dependencies(entry):
				paths[path] = true
	return paths


func _has_support(entry: Dictionary) -> bool:
	for path: String in _dependencies(entry):
		if not _resident.has(path):
			return false
	return true


static func _dependencies(entry: Dictionary) -> Variant:
	return entry.get("dependencies", entry.get("terrain_dependencies", []))


## Cull cells outside the hysteresis band, farthest first. When
## `respect_min_age` is set (gradual streaming path), cells younger than
## `min_resident_seconds` are kept so boundary oscillation cannot thrash.
func _cull(support: Dictionary, max_remove := -1, respect_min_age := false) -> bool:
	var candidates: Array = []
	for entry: Dictionary in cells:
		if (_resident.has(entry.path) and not _wanted(entry, support)
				and _distance(entry) > load_radius_m + unload_margin_m):
			if respect_min_age:
				var since: int = _resident_since.get(entry.path, 0)
				if since > 0 and float(Time.get_ticks_msec() - since) / 1000.0 < min_resident_seconds:
					continue
			candidates.append(entry)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _distance(a) > _distance(b))
	var removed := 0
	for entry: Dictionary in candidates:
		var path: String = entry.path
		var layer: Node = _resident[path]
		var kind: String = entry.kind
		remove_child(layer)
		layer.queue_free()
		_resident.erase(path)
		_resident_since.erase(path)
		_batch_queued.erase(path)
		_batch_queue.erase(path)
		_cull_counts[kind] = int(_cull_counts.get(kind, 0)) + 1
		cell_detached.emit(path, kind)
		removed += 1
		if max_remove > 0 and removed >= max_remove:
			return true
	return removed > 0


func _add(path: String, asset: PackedScene, kind := "") -> void:
	if asset == null and _baked.erase(path):
		# A broken optional file must never leave a hole in the city.
		push_warning("Reverting to the original source cell for " + path)
		asset = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if asset == null:
		_failed[path] = true
		push_error("Could not stream GIS layer " + path)
		return
	var start := Time.get_ticks_usec()
	var layer := asset.instantiate()
	add_child(layer)
	_resident[path] = layer
	_resident_since[path] = Time.get_ticks_msec()
	if kind.is_empty():
		kind = _kind_of.get(path, "")
	_attach_counts[kind] = int(_attach_counts.get(kind, 0)) + 1
	cell_ready.emit(path, layer)
	if batch_static_geometry and layer is Node3D:
		_enqueue_batch(path)
	var elapsed := Time.get_ticks_usec() - start
	_attach_ms_max = maxf(_attach_ms_max, float(elapsed) / 1000.0)
	cell_attached.emit(path, kind, elapsed)


var _batch_queue: Array[String] = []
var _batch_queued: Dictionary = {}


func _enqueue_batch(path: String) -> void:
	if not _batch_queued.has(path):
		_batch_queued[path] = true
		_batch_queue.append(path)


var _atlas: Dictionary = {}
var _atlas_tried := false


## Load res://atlas_pilot/{manifest.json,atlas.png} once. Returns {} when
## the pilot atlas has not been built (tools/atlas_pilot_build.gd).
func _load_atlas() -> Dictionary:
	if _atlas_tried:
		return _atlas
	_atlas_tried = true
	var manifest_path := "res://atlas_pilot/manifest.json"
	if not FileAccess.file_exists(manifest_path):
		return _atlas
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not (data is Dictionary):
		return _atlas
	var png_path: String = (data as Dictionary).get("atlas", "atlas.png")
	var full_png := ProjectSettings.globalize_path("res://atlas_pilot/" + png_path.get_file())
	var image := Image.load_from_file(full_png)
	if image == null:
		push_warning("Atlas pilot: could not load " + full_png)
		return _atlas
	image.generate_mipmaps()
	var rects := {}
	var raw_rects: Dictionary = (data as Dictionary).get("textures", {})
	for tex_path: String in raw_rects:
		var r: Array = raw_rects[tex_path]
		rects[tex_path] = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
	var size_arr: Array = (data as Dictionary).get("atlas_size", [image.get_width(), image.get_height()])
	_atlas = {
		"texture": ImageTexture.create_from_image(image),
		"size": Vector2(float(size_arr[0]), float(size_arr[1])),
		"rects": rects,
	}
	return _atlas


func _apply_batching(kind: String, layer: Node3D, deadline_ms := 0.0) -> Dictionary:
	var stats: Dictionary = {}
	if BATCH_KINDS.has(kind):
		var atlas: Dictionary = _load_atlas() if (atlas_batching and kind == "facade") else {}
		stats = StaticBatching.batch_layer(layer, [], deadline_ms, atlas)
	elif kind == "buildings":
		stats = StaticBatching.batch_layer(layer, BATCH_SUBTREES, deadline_ms)
	if OS.get_environment("RVA_BATCH_DEBUG") == "1" and not stats.is_empty():
		print("BATCH kind=", kind, " layer=", layer.name, " stats=", str(stats))
	return stats


## Batch every currently resident layer. Used for cells attached before
## cell_ready installs were connected (preview focus at scene _ready).
## Work runs time-sliced from _process, never on the attach tick itself.
func batch_resident() -> void:
	if not batch_static_geometry:
		return
	for path: String in _resident.keys():
		_enqueue_batch(path)


func _drain_batch_queue() -> void:
	if _batch_queue.is_empty() or not _pending.is_empty():
		return
	var path: String = _batch_queue.pop_front()
	_batch_queued.erase(path)
	var layer: Node = _resident.get(path)
	if not (layer is Node3D):
		return
	var stats := _apply_batching(String(_kind_of.get(path, "")), layer, 10.0)
	if not bool(stats.get("complete", true)):
		_enqueue_batch(path)
