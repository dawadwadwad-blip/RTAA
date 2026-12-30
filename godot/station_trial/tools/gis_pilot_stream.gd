@tool
extends Node3D
## Radius-based scene loading. The index stores paths, so packing the world
## scene does not load the terrain textures, building meshes or road paths.

signal cell_ready(path: String, layer: Node3D)
signal cell_removed(path: String, layer: Node3D)
signal cell_attached(path: String, kind: String, elapsed_us: int)

@export_range(1, 3) var async_attach_per_frame := 1
@export var landmark_load_margin_m := 60.0

@export var cells: Array[Dictionary] = []
@export var preview_focus := Vector3.ZERO
@export var load_radius_m := 385.0
@export var unload_margin_m := 120.0

var _resident: Dictionary = {}
var _pending: Dictionary = {}
var _failed: Dictionary = {}
var _focus := Vector3.ZERO
var _timer := 0.0
var _support := {}
var _settled_at := Vector2.INF


# Preserve original cell IDs in dependencies, editor tools and callbacks.
# Redirect only the actual file reads for this free-drive world.
var _baked := {}
const MANIFEST := "res://assets/rva_gis/hill_cache/manifest.json"
const TERRAIN_MANIFEST := "res://assets/rva_gis/terrain_cache/manifest.json"

func _ready() -> void:
	if not Engine.is_editor_hint() and get_parent().has_node("FreeDrive"):
		_baked = _validated_cache()
		if OS.get_environment("RVA_SKIP_TERRAIN_CACHE") != "1":
			_baked.merge(_validated_cache(TERRAIN_MANIFEST))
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
	return _pending.size()


func load_now(at: Vector3) -> void:
	_focus = at
	_settled_at = Vector2.INF
	var support := _support_paths()
	_support = support
	_cull(support)
	for entry: Dictionary in cells:
		var path: String = entry.path
		if _wanted(entry, support) and _has_support(entry) and not _resident.has(path) and not _failed.has(path):
			var asset: PackedScene
			if _pending.has(path):
				asset = ResourceLoader.load_threaded_get(_source(path))
				_pending.erase(path)
			else:
				asset = ResourceLoader.load(_source(path), "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
			_add(path, asset, entry.kind)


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
	if _pending.is_empty() and _timer > delta:
		_timer -= delta
		return
	# A worker may take many frames. Reuse the dependency set until the
	# next spatial scan, and check the live position before attaching.
	if _timer <= delta:
		if _pending.is_empty() and _settled_at == Vector2(_focus.x, _focus.z):
			_timer = 0.16
			return
		_support = _support_paths()
	var support := _support
	var added := 0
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
		if (_wanted(entry, support) or _distance(entry) <= load_radius_m + unload_margin_m) and _has_support(entry):
			_add(path, asset, entry.kind)
			added += 1
			# Keep the default to one main-thread attachment per frame.
			if added >= async_attach_per_frame:
				break
	_timer -= delta
	if _timer > 0:
		return
	_timer = 0.16
	# Avoid detaching an entire block on a frame that just attached one.
	if added > 0:
		_timer = 0.0
		return
	var removed := _cull(support, 1)
	var queue: Array[Dictionary] = []
	for entry: Dictionary in cells:
		if _wanted(entry, support) and _has_support(entry) and not (
				_resident.has(entry.path) or _pending.has(entry.path) or _failed.has(entry.path)):
			queue.append(entry)
	if not removed and queue.is_empty() and _pending.is_empty():
		_settled_at = Vector2(_focus.x, _focus.z)
	else:
		_settled_at = Vector2.INF
	queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _distance(a) < _distance(b))
	# Terrain loads prepare large collision resources. Starting three together
	# can stall physics even when we only attach one scene per frame.
	var terrain_pending := false
	for pending: Dictionary in _pending.values():
		if pending.kind == "terrain":
			terrain_pending = true
	for entry: Dictionary in queue:
		if _pending.size() >= 3:
			break
		if entry.kind == "terrain":
			if terrain_pending:
				continue
			terrain_pending = true
		var path: String = entry.path
		var err := ResourceLoader.load_threaded_request(_source(path), "PackedScene", false, ResourceLoader.CACHE_MODE_IGNORE)
		if err == OK:
			_pending[path] = entry
		else:
			_add(path, null)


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


func _cull(support: Dictionary, max_remove := -1) -> bool:
	var removed := 0
	for entry: Dictionary in cells:
		if (_resident.has(entry.path) and not _wanted(entry, support)
				and _distance(entry) > load_radius_m + unload_margin_m):
			var layer: Node = _resident[entry.path]
			cell_removed.emit(entry.path, layer as Node3D)
			remove_child(layer)
			layer.queue_free()
			_resident.erase(entry.path)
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
	cell_ready.emit(path, layer)
	cell_attached.emit(path, kind, Time.get_ticks_usec() - start)
