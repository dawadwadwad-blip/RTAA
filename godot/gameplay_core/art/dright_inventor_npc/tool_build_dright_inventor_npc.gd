extends SceneTree

## Builds and saves res://art/dright_inventor_npc/dright_inventor_npc.tscn
## and writes res://art/dright_inventor_npc/rig_audit.json.
##
## Run:
##   godot --headless --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_build_dright_inventor_npc.gd

const Builder := preload("res://art/dright_inventor_npc/dright_inventor_npc_builder.gd")
const OUT_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const OUT_AUDIT := "res://art/dright_inventor_npc/rig_audit.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var npc := Builder.build_character()
	_set_owner_recursive(npc, npc)

	var packed := PackedScene.new()
	var err := packed.pack(npc)
	if err != OK:
		push_error("Failed to pack NPC scene: " + error_string(err))
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT_SCENE)
	if err != OK:
		push_error("Failed to save NPC scene: " + error_string(err))
		quit(1)
		return

	root.add_child(npc)
	var stats := _audit_tree(npc)
	var file := FileAccess.open(OUT_AUDIT, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(stats, "\t"))
		file.close()

	print("Built %s (%d meshes, %d tris, %d verts, height=%.3fm, min_y=%.4fm)" % [
		OUT_SCENE,
		stats["mesh_count"],
		stats["triangle_count"],
		stats["vertex_count"],
		stats["bounds_height_m"],
		stats["bounds_min_y_m"],
	])
	npc.queue_free()
	quit(0)


func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


func _audit_tree(npc: Node3D) -> Dictionary:
	var joints: Array[String] = []
	var mesh_count := 0
	var tri_count := 0
	var vert_count := 0
	var min_y := INF
	var max_y := -INF
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var inv := npc.global_transform.affine_inverse()

	for child in npc.find_children("*", "Node3D", true, false):
		if not (child is MeshInstance3D):
			joints.append(String(npc.get_path_to(child)))

	for mi in npc.find_children("*", "MeshInstance3D", true, false):
		var m_inst: MeshInstance3D = mi
		mesh_count += 1
		var mesh: Mesh = m_inst.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var raw_idx = arrays[Mesh.ARRAY_INDEX]
			vert_count += verts.size()
			tri_count += (raw_idx.size() / 3) if raw_idx != null and raw_idx.size() > 0 else (verts.size() / 3)
		var local_box: AABB = (inv * m_inst.global_transform) * m_inst.get_aabb()
		min_x = minf(min_x, local_box.position.x)
		max_x = maxf(max_x, local_box.position.x + local_box.size.x)
		min_y = minf(min_y, local_box.position.y)
		max_y = maxf(max_y, local_box.position.y + local_box.size.y)
		min_z = minf(min_z, local_box.position.z)
		max_z = maxf(max_z, local_box.position.z + local_box.size.z)

	var anim_player: AnimationPlayer = npc.get_node_or_null("AnimationPlayer")
	var anims: Array[String] = []
	if anim_player != null:
		for a in anim_player.get_animation_list():
			anims.append(String(a))

	return {
		"character_id": "dright_inventor_npc",
		"rig_convention": "wilson_compatible_v1",
		"renderer": String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")),
		"joints": joints,
		"animations": anims,
		"mesh_count": mesh_count,
		"vertex_count": vert_count,
		"triangle_count": tri_count,
		"bounds_min_y_m": snappedf(min_y, 0.0001),
		"bounds_max_y_m": snappedf(max_y, 0.0001),
		"bounds_height_m": snappedf(max_y - min_y, 0.001),
		"bounds_width_m": snappedf(max_x - min_x, 0.001),
		"bounds_depth_m": snappedf(max_z - min_z, 0.001),
	}
