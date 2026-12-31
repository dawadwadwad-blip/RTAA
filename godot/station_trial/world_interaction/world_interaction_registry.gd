extends Node
## Single registry and event hub for world interactables.
## Missions subscribe once to interaction_event. The registry never interprets
## payloads, dialogue, rewards or campaign rules.

signal interactable_registered(interactable_id: StringName, interactable: Node)
signal interactable_unregistered(interactable_id: StringName)
signal interaction_event(event: Dictionary)

const GROUP := &"world_interaction_registry"

var _entries: Dictionary = {}
var _warned_duplicates: Dictionary = {}


func _enter_tree() -> void:
	add_to_group(GROUP)


func _exit_tree() -> void:
	clear()


func register_interactable(interactable: Node) -> bool:
	if not is_instance_valid(interactable) or not interactable.has_method("is_world_interactable"):
		return false
	if not interactable.is_inside_tree():
		return false
	var id: StringName = interactable.interaction_id
	if id == &"":
		push_warning("World interactable has no interaction_id: " + str(interactable.get_path()))
		return false
	if _entries.has(id):
		var current: Variant = _entries[id]
		if current == interactable:
			return true
		if not is_instance_valid(current) or not (current as Node).is_inside_tree():
			_entries.erase(id)
			interactable_unregistered.emit(id)
		else:
			var key := int(interactable.get_instance_id())
			if not _warned_duplicates.has(key):
				_warned_duplicates[key] = id
				push_warning("Duplicate world interaction id '%s' rejected for %s; keeping %s" % [
					id, interactable.name, (current as Node).name])
			return false
	_entries[id] = interactable
	interactable_registered.emit(id, interactable)
	return true


func unregister_interactable(interactable: Node) -> void:
	if not is_instance_valid(interactable) or not interactable.has_method("is_world_interactable"):
		return
	var id: StringName = interactable.interaction_id
	if not _entries.has(id):
		return
	if _entries[id] != interactable:
		return
	_entries.erase(id)
	interactable_unregistered.emit(id)


func unregister_id(id: StringName) -> void:
	if not _entries.has(id):
		return
	_entries.erase(id)
	interactable_unregistered.emit(id)


func register_subtree(root: Node) -> int:
	if root == null or not is_instance_valid(root):
		return 0
	var nodes: Array[Node] = []
	if root.has_method("is_world_interactable"):
		nodes.append(root)
	for child: Node in root.find_children("*", "", true, false):
		if child.has_method("is_world_interactable"):
			nodes.append(child)
	var newly := 0
	for node: Node in nodes:
		var id: StringName = node.interaction_id
		var is_new: bool = not _entries.has(id) or _entries.get(id) != node
		if register_interactable(node) and is_new:
			newly += 1
	return newly


func unregister_subtree(root: Node) -> int:
	if root == null or not is_instance_valid(root):
		return 0
	var removed := 0
	for id: StringName in _entries.keys():
		var entry: Variant = _entries[id]
		if not is_instance_valid(entry):
			_entries.erase(id)
			interactable_unregistered.emit(id)
			removed += 1
			continue
		var node := entry as Node
		if node == root or root.is_ancestor_of(node):
			_entries.erase(id)
			interactable_unregistered.emit(id)
			removed += 1
	return removed


func get_interactable(id: StringName) -> Node:
	if not _entries.has(id):
		return null
	var entry: Variant = _entries[id]
	if not is_instance_valid(entry) or not (entry as Node).is_inside_tree():
		_entries.erase(id)
		interactable_unregistered.emit(id)
		return null
	return entry as Node


func has_interactable(id: StringName) -> bool:
	return get_interactable(id) != null


func get_interactables() -> Array:
	prune_invalid()
	var result: Array = []
	for entry: Variant in _entries.values():
		result.append(entry)
	return result


func count() -> int:
	prune_invalid()
	return _entries.size()


func prune_invalid() -> int:
	var removed := 0
	for id: StringName in _entries.keys():
		var entry: Variant = _entries[id]
		if not is_instance_valid(entry) or not (entry as Node).is_inside_tree():
			_entries.erase(id)
			interactable_unregistered.emit(id)
			removed += 1
	return removed


func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	for entry: Variant in get_interactables():
		if is_instance_valid(entry) and entry.has_method("advance_cooldowns"):
			entry.advance_cooldowns(delta)


func publish(event: Dictionary) -> void:
	interaction_event.emit(event)


func clear() -> void:
	for id: StringName in _entries.keys():
		_entries.erase(id)
		interactable_unregistered.emit(id)
	_entries.clear()
	_warned_duplicates.clear()
