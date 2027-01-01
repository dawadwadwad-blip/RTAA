extends RefCounted
## Lightweight runtime geometry batcher for First in Dright.
##
## Merges static MeshInstance3D subtrees by (material, shadow_casting, vis_range)
## using SurfaceTool into compact ArrayMeshes, and batches repeated props into
## MultiMeshInstance3D nodes so GL Compatibility draw calls stay low without
## changing silhouettes, textures, decals, lighting or gameplay pivots.


## Merges all visible MeshInstance3D descendants of `target_root` into one
## MeshInstance3D per unique (material, cast_shadow, visibility_range_end).
## Non-MeshInstance3D nodes (Label3D, pivots, lights, scripts) are untouched.
static func merge_by_material(target_root: Node3D, name_prefix: String,
		force_vis_end := -1.0, preserve_shadows := true,
		single_multi_surface := false) -> int:
	if target_root == null:
		return 0
	var collected: Array[MeshInstance3D] = []
	_collect_meshes(target_root, collected)
	if collected.is_empty():
		return 0

	var root_inv := target_root.global_transform.affine_inverse() if target_root.is_inside_tree() else Transform3D.IDENTITY
	var buckets := {}
	var order: Array = []

	for mi in collected:
		if mi.mesh == null:
			continue
		var local_xf := _relative_transform(target_root, mi, root_inv)
		var shadow_mode := int(mi.cast_shadow) if preserve_shadows else int(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		var vis_end := force_vis_end if force_vis_end >= 0.0 else mi.visibility_range_end
		var vis_begin := mi.visibility_range_begin

		for s_idx in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.material_override
			if mat == null:
				mat = mi.get_surface_override_material(s_idx)
			if mat == null:
				mat = mi.mesh.surface_get_material(s_idx)
			var mat_id := mat.get_instance_id() if mat != null else 0
			var key := "%d|%d|%.1f|%.1f" % [mat_id, shadow_mode, vis_begin, vis_end]
			if not buckets.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				buckets[key] = {
					"st": st,
					"mat": mat,
					"shadow": shadow_mode,
					"vis_begin": vis_begin,
					"vis_end": vis_end,
					"count": 0,
				}
				order.append(key)
			var b: Dictionary = buckets[key]
			(b.st as SurfaceTool).append_from(mi.mesh, s_idx, local_xf)
			b.count = int(b.count) + 1

	# Remove old micro-meshes before attaching merged meshes.
	var old_parents: Array[Node] = []
	for mi in collected:
		var p := mi.get_parent()
		if p != null:
			old_parents.append(p)
			p.remove_child(mi)
			mi.queue_free()

	var created := 0
	if single_multi_surface:
		# Pack all buckets that share the same shadow/vis settings into one
		# multi-surface ArrayMesh to minimize scene nodes inside pivots.
		var groups := {}
		var g_order: Array = []
		for key in order:
			var b: Dictionary = buckets[key]
			var g_key := "%d|%.1f|%.1f" % [int(b.shadow), float(b.vis_begin), float(b.vis_end)]
			if not groups.has(g_key):
				groups[g_key] = {
					"mesh": ArrayMesh.new(),
					"shadow": int(b.shadow),
					"vis_begin": float(b.vis_begin),
					"vis_end": float(b.vis_end),
				}
				g_order.append(g_key)
			var g: Dictionary = groups[g_key]
			var st: SurfaceTool = b.st
			var am: ArrayMesh = st.commit()
			if am != null and am.get_surface_count() > 0:
				var arrays := am.surface_get_arrays(0)
				var dst: ArrayMesh = g.mesh
				dst.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				if b.mat != null:
					dst.surface_set_material(dst.get_surface_count() - 1, b.mat)
		for gi in range(g_order.size()):
			var g: Dictionary = groups[g_order[gi]]
			var dst: ArrayMesh = g.mesh
			if dst.get_surface_count() == 0:
				continue
			var out_mi := MeshInstance3D.new()
			out_mi.name = "%s_%d" % [name_prefix, gi]
			out_mi.mesh = dst
			out_mi.cast_shadow = int(g.shadow) as GeometryInstance3D.ShadowCastingSetting
			out_mi.visibility_range_begin = float(g.vis_begin)
			out_mi.visibility_range_end = float(g.vis_end)
			target_root.add_child(out_mi)
			created += 1
	else:
		for i in range(order.size()):
			var b: Dictionary = buckets[order[i]]
			var st: SurfaceTool = b.st
			var merged: ArrayMesh = st.commit()
			if merged == null or merged.get_surface_count() == 0:
				continue
			var out_mi := MeshInstance3D.new()
			out_mi.name = "%s_%d" % [name_prefix, i]
			out_mi.mesh = merged
			if b.mat != null:
				out_mi.material_override = b.mat
			out_mi.cast_shadow = int(b.shadow) as GeometryInstance3D.ShadowCastingSetting
			out_mi.visibility_range_begin = float(b.vis_begin)
			out_mi.visibility_range_end = float(b.vis_end)
			target_root.add_child(out_mi)
			created += 1

	# Clean up any empty intermediate Node3D holders left behind.
	for p in old_parents:
		if is_instance_valid(p) and p != target_root and p is Node3D and p.get_child_count() == 0:
			var gp := p.get_parent()
			if gp != null:
				gp.remove_child(p)
				p.queue_free()

	return created


## Batches repeated instances of a self-contained prop PackedScene into
## MultiMeshInstance3D nodes (one per surface of the prop's LOD1/LOD0 mesh).
static func batch_prop_scene(parent: Node3D, scene_path: String, group_name: String,
		transforms: Array[Transform3D], vis_end := 160.0, use_lod1 := false,
		cast_shadow := false) -> Node3D:
	if transforms.is_empty() or not ResourceLoader.exists(scene_path):
		return null
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return null
	var template := packed.instantiate() as Node3D
	if template == null:
		return null

	var mesh_nodes: Array[MeshInstance3D] = []
	_collect_prop_lod_meshes(template, mesh_nodes, use_lod1)
	if mesh_nodes.is_empty():
		template.free()
		return null

	var holder := Node3D.new()
	holder.name = group_name
	parent.add_child(holder)

	for mi in mesh_nodes:
		if mi.mesh == null:
			continue
		var rel_xf := _relative_transform(template, mi, Transform3D.IDENTITY)
		for s_idx in range(mi.mesh.get_surface_count()):
			var surf_mesh := ArrayMesh.new()
			var arrays := mi.mesh.surface_get_arrays(s_idx)
			surf_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mat: Material = mi.material_override
			if mat == null:
				mat = mi.get_surface_override_material(s_idx)
			if mat == null:
				mat = mi.mesh.surface_get_material(s_idx)
			if mat != null:
				surf_mesh.surface_set_material(0, mat)

			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = surf_mesh
			mm.instance_count = transforms.size()
			for i in range(transforms.size()):
				mm.set_instance_transform(i, transforms[i] * rel_xf)

			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_S%d" % [mi.name, s_idx]
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = vis_end
			holder.add_child(mmi)

	template.free()
	return holder


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	for c in node.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if mi.visible and not mi.has_meta("no_batch"):
				out.append(mi)
		if c.get_child_count() > 0:
			_collect_meshes(c, out)


static func _collect_prop_lod_meshes(node: Node, out: Array[MeshInstance3D], want_lod1: bool) -> void:
	var target_name := "LOD1" if want_lod1 else "LOD0"
	var fallback_name := "LOD0" if want_lod1 else "LOD1"
	var found: Array[MeshInstance3D] = []
	_find_by_name(node, target_name, found)
	if found.is_empty():
		_find_by_name(node, fallback_name, found)
	if found.is_empty():
		_collect_meshes(node, found)
	for mi in found:
		out.append(mi)


static func _find_by_name(node: Node, target: String, out: Array[MeshInstance3D]) -> void:
	for c in node.get_children():
		if c is MeshInstance3D and String(c.name) == target and (c as MeshInstance3D).mesh != null:
			out.append(c as MeshInstance3D)
		if c.get_child_count() > 0:
			_find_by_name(c, target, out)


static func _relative_transform(ancestor: Node3D, node: Node3D, ancestor_inv: Transform3D) -> Transform3D:
	if ancestor.is_inside_tree() and node.is_inside_tree():
		return ancestor_inv * node.global_transform
	var xf := node.transform
	var cur := node.get_parent()
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
