extends Node
const HitchProbe := preload("res://tools/hitch_probe.gd")
## Bridges a streamed chunk loader to the interaction registry.
## cell_ready rescans loaded layers, and cell_removed or tree_exiting removes
## their entries. Installing twice replaces the previous connections.

var stream: Node = null
var registry: Node = null

var _layers: Dictionary = {}


func _exit_tree() -> void:
	release()


func install(target_stream: Node, target_registry: Node) -> void:
	release()
	stream = target_stream
	registry = target_registry
	if stream == null or not is_instance_valid(stream):
		return
	if registry == null or not is_instance_valid(registry):
		return
	var ready_cb := Callable(self, "_on_cell_ready")
	if stream.has_signal("cell_ready") and not stream.cell_ready.is_connected(ready_cb):
		stream.cell_ready.connect(ready_cb)
	var removed_cb := Callable(self, "_on_cell_removed")
	if stream.has_signal("cell_removed") and not stream.cell_removed.is_connected(removed_cb):
		stream.cell_removed.connect(removed_cb)
	if stream.has_method("loaded_paths") and stream.has_method("resident_layer"):
		for path: Variant in stream.loaded_paths():
			_scan_layer(String(path), stream.resident_layer(String(path)))


func release() -> void:
	if stream != null and is_instance_valid(stream):
		var ready_cb := Callable(self, "_on_cell_ready")
		if stream.has_signal("cell_ready") and stream.cell_ready.is_connected(ready_cb):
			stream.cell_ready.disconnect(ready_cb)
		var removed_cb := Callable(self, "_on_cell_removed")
		if stream.has_signal("cell_removed") and stream.cell_removed.is_connected(removed_cb):
			stream.cell_removed.disconnect(removed_cb)
	for path: Variant in _layers.keys():
		_drop_record(path)
	_layers.clear()
	stream = null
	registry = null


func _on_cell_ready(path: String, layer: Node3D) -> void:
	var probe_started := Time.get_ticks_usec()
	_scan_layer(path, layer)
	HitchProbe.mark("cb.world_interaction_scan", probe_started)


func _on_cell_removed(path: String, layer: Node3D) -> void:
	_forget_path(path, layer)
	if registry != null and is_instance_valid(registry) and layer != null and is_instance_valid(layer):
		registry.unregister_subtree(layer)


func _scan_layer(path: String, layer: Node3D) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	if registry == null or not is_instance_valid(registry):
		return
	if _layers.has(path):
		var previous: Dictionary = _layers[path]
		if previous.get("layer") == layer:
			registry.register_subtree(layer)
			return
		_drop_record(path)
	registry.register_subtree(layer)
	var exit_cb := Callable(self, "_on_layer_exiting").bind(path, layer)
	if not layer.tree_exiting.is_connected(exit_cb):
		layer.tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)
	_layers[path] = {"layer": layer, "exit_cb": exit_cb}


func _on_layer_exiting(path: String, layer: Node3D) -> void:
	_forget_path(path, layer)
	if registry != null and is_instance_valid(registry) and layer != null and is_instance_valid(layer):
		registry.unregister_subtree(layer)


func _forget_path(path: String, layer: Node3D) -> void:
	if not _layers.has(path):
		return
	var record: Dictionary = _layers[path]
	if layer != null and is_instance_valid(layer) and record.get("layer") != layer:
		return
	_layers.erase(path)


func _drop_record(path: Variant) -> void:
	if not _layers.has(path):
		return
	var record: Dictionary = _layers[path]
	var layer: Variant = record.get("layer")
	var exit_cb: Callable = record.get("exit_cb", Callable())
	if is_instance_valid(layer) and exit_cb.is_valid() and (layer as Node).tree_exiting.is_connected(exit_cb):
		(layer as Node).tree_exiting.disconnect(exit_cb)
	_layers.erase(path)
