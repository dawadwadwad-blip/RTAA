extends SceneTree

## Wraps the Wilson-pipeline dright_inventor_npc.glb into dright_inventor_npc.tscn
## and writes rig_audit.json.
##
## Run:
##   godot --headless --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_build_dright_inventor_npc.gd

const GLB_RES := "res://art/dright_inventor_npc/dright_inventor_npc.glb"
const OUT_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const AUDIT_JSON := "res://art/dright_inventor_npc/rig_audit.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_glb := ProjectSettings.globalize_path(GLB_RES)
	var err := doc.append_from_file(abs_glb, state)
	if err != OK:
		push_error("Failed loading GLB: " + abs_glb + " -> " + error_string(err))
		quit(1)
		return

	var imported: Node3D = doc.generate_scene(state) as Node3D
	var inner: Node3D = imported.get_node_or_null("DrightInventorRig") as Node3D
	var npc: Node3D = imported
	if inner != null:
		inner.owner = null
		imported.remove_child(inner)
		var ap_node := imported.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap_node != null and ap_node.get_parent() == imported:
			ap_node.owner = null
			imported.remove_child(ap_node)
			inner.add_child(ap_node)
			for anim_name in ap_node.get_animation_list():
				var anim := ap_node.get_animation(anim_name)
				for ti in anim.get_track_count():
					var p := String(anim.track_get_path(ti))
					if p.begins_with("DrightInventorRig/"):
						anim.track_set_path(ti, NodePath(p.substr("DrightInventorRig/".length())))
		imported.queue_free()
		npc = inner
	npc.name = "DrightInventorRig"
	npc.set_meta("character_id", "dright_inventor_npc")
	npc.set_meta("character_version", "v4_wilson_pipeline_glb")
	npc.set_meta("rig_convention", "wilson_compatible_v1")
	npc.set_meta("forward_axis", "+Z")
	npc.set_meta("source_glb", GLB_RES)
	var ap: AnimationPlayer = npc.find_child("AnimationPlayer", true, false)
	if ap != null and ap.has_animation("Idle"):
		ap.autoplay = "Idle"
	root.add_child(npc)
	_set_owner_recursive(npc, npc)

	await process_frame
	var audit := _audit_tree(npc, ap)

	var packed := PackedScene.new()
	err = packed.pack(npc)
	if err != OK:
		push_error("Failed packing scene: " + error_string(err))
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT_SCENE)
	if err != OK:
		push_error("Failed saving scene: " + error_string(err))
		quit(1)
		return

	var f := FileAccess.open(AUDIT_JSON, FileAccess.WRITE)
	f.store_string(JSON.stringify(audit, "\t"))
	f.close()

	print("Built %s from GLB (%d meshes, %d tris, %d verts, height=%.3fm, min_y=%.4fm)" % [
		OUT_SCENE, audit["mesh_count"], audit["triangle_count"], audit["vertex_count"],
		audit["bounds_height_m"], audit["bounds_min_y_m"]
	])
	quit(0)


func _set_owner_recursive(node: Node, owner_node: Node) -> void:
	for c in node.get_children():
		c.owner = owner_node
		_set_owner_recursive(c, owner_node)


func _audit_tree(npc: Node3D, ap: AnimationPlayer) -> Dictionary:
	var inv := npc.global_transform.affine_inverse()
	var min_p := Vector3(INF, INF, INF)
	var max_p := Vector3(-INF, -INF, -INF)
	var tris := 0
	var verts := 0
	var meshes := 0
	var joints: Array[String] = []

	for n in npc.find_children("*", "Node3D", true, false):
		if not (n is MeshInstance3D):
			joints.append(String(npc.get_path_to(n)))
		else:
			var mi: MeshInstance3D = n
			meshes += 1
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					var raw_idx = arr[Mesh.ARRAY_INDEX]
					verts += v.size()
					tris += (raw_idx.size() / 3) if raw_idx != null and raw_idx.size() > 0 else (v.size() / 3)
				var box: AABB = (inv * mi.global_transform) * mi.get_aabb()
				min_p = min_p.min(box.position)
				max_p = max_p.max(box.position + box.size)

	var anims: Array[String] = []
	if ap != null:
		for a in ap.get_animation_list():
			anims.append(String(a))

	return {
		"character_id": "dright_inventor_npc",
		"pipeline": "wilson_turnaround_projection_glb",
		"rig_convention": "wilson_compatible_v1",
		"renderer": String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")),
		"mesh_count": meshes,
		"triangle_count": tris,
		"vertex_count": verts,
		"bounds_min_y_m": snappedf(min_p.y, 0.0001),
		"bounds_max_y_m": snappedf(max_p.y, 0.0001),
		"bounds_height_m": snappedf(max_p.y - min_p.y, 0.001),
		"bounds_width_m": snappedf(max_p.x - min_p.x, 0.001),
		"bounds_depth_m": snappedf(max_p.z - min_p.z, 0.001),
		"joints": joints,
		"animations": anims,
	}
