extends SceneTree
## Use a rendering driver. Headless MultiMesh readback returns dummy transforms.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	await world.get_node("FreeDrive").session_ready
	for label in ["I95BreakableGuardrails", "BroadBridgeBreakableGuardrails"]:
		var rails := world.find_child(label, true, false)
		if not rails or not check_segment(rails, 3 if label.begins_with("I95") else 2):
			push_error("Guardrail visibility failed for " + label)
			quit(1)
			return
	quit()

func check_segment(rails: Node, expected: int) -> bool:
	var bodies := rails.find_children("*", "StaticBody3D", false, false)
	var batches := rails.find_children("*", "MultiMeshInstance3D", false, false)
	if bodies.is_empty() or batches.is_empty() or batches.size() >= bodies.size():
		return false
	var visual := bodies[bodies.size() >> 1].get_node("Visual") as Node3D
	var original: Array[PackedFloat32Array] = []
	for node in batches:
		original.append(node.multimesh.buffer)
	visual.hide()
	var changed := 0
	for node in batches:
		var mm: MultiMesh = node.multimesh
		for slot in mm.instance_count:
			var pose := mm.get_instance_transform(slot)
			if pose.basis.x.is_zero_approx():
				if pose.origin.distance_to(visual.position + visual.get_parent_node_3d().position) > 2.0:
					return false
				changed += 1
	visual.show()
	for k in batches.size():
		if original[k] != batches[k].multimesh.buffer:
			return false
	print(rails.name, " sections=", bodies.size(), " batches=", batches.size(), " hidden pieces=", changed)
	return changed == expected
