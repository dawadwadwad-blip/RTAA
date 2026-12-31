extends Node3D
## Minimal streamed chunk fixture for world interaction regression tests.

@export var marker := "A"

var invocations := 0
var last_action: StringName = &""
var gate: Node3D


func _ready() -> void:
	gate = get_node("ChunkGate") as Node3D
	gate.add_action(&"primary", {"verb": "Open", "payload": {"chunk": marker}})
	gate.set_invoke(Callable(self, "_invoke"))


func _invoke(_target: Node, action_id: StringName, _context: Dictionary) -> bool:
	invocations += 1
	last_action = action_id
	return true
