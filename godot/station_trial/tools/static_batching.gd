extends RefCounted
## Per-chunk static geometry batching.
##
## Merges MeshInstance3D descendants of one streamed cell layer into one
## MeshInstance3D per group of surfaces that share an interchangeable
## StandardMaterial3D (identical values for every material property,
## textures compared by resource path), the same shadow-casting mode and
## the same vertex attribute layout. Only opaque StandardMaterial3D
## surfaces on instances without visibility ranges, skinning or blend
## shapes are candidates. Collision shapes are never touched: they live
## on separate CollisionObject3D subtrees and keep their nodes, so physics
## and node-name lookups outside the merged MeshInstances are preserved.
##
## Vertices are baked into layer-local space, so the merged instance is
## pixel-identical to the originals (same triangles, same material) while
## costing one draw call per material group instead of one per surface.

const BATCHED_NAME := "BatchedStatic"
## Surfaces/layers above these vertex counts are left unbatched: merging
## them costs more attach time than the draw calls saved are worth.
const MAX_SURFACE_VERTS := 60000
const MAX_LAYER_VERTS := 220000


static func _material_key(material: Material, cache: Dictionary, exclude_albedo := false) -> String:
	var cache_id := material.get_instance_id()
	var cache_key := cache_id if not exclude_albedo else -cache_id - 1
	if cache.has(cache_key):
		return String(cache[cache_key])
	var result := ""
	if material is StandardMaterial3D:
		var sm := material as StandardMaterial3D
		if sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			var parts: Array[String] = []
			for prop: Dictionary in sm.get_property_list():
				var pname: String = prop.name
				if pname in ["resource_name", "resource_path", "resource_local_to_scene"]:
					continue
				if exclude_albedo and pname == "albedo_texture":
					continue
				var value: Variant = sm.get(pname)
				if value is Texture2D:
					parts.append(pname + "=" + (value as Texture2D).resource_path)
				elif value is Array:
					parts.append(pname + "=" + str(value.size()))
				else:
					parts.append(pname + "=" + str(value))
			result = "|".join(parts)
	cache[cache_key] = result
	return result


static func _attribute_mask(arrays: Array) -> int:
	var mask := 0
	for index: int in [Mesh.ARRAY_COLOR, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		if arrays[index] != null:
			mask |= 1 << index
	return mask


static func _surface_candidate(mi: MeshInstance3D, surface: int, key_cache: Dictionary, atlas: Dictionary = {}) -> Dictionary:
	if mi.mesh == null:
		return {}
	if mi.mesh.has_method("get_blend_shape_count") and int(mi.mesh.get_blend_shape_count()) > 0:
		return {}
	if mi.mesh.has_method("surface_get_array_len") and int(mi.mesh.surface_get_array_len(surface)) > MAX_SURFACE_VERTS:
		return {}
	var material: Material = mi.material_override
	if material == null:
		material = mi.mesh.surface_get_material(surface)
	if material == null:
		return {}
	var arrays: Array = mi.mesh.surface_get_arrays(surface)
	if arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_BONES] != null or arrays[Mesh.ARRAY_WEIGHTS] != null:
		return {}
	var atlas_rect := Rect2i()
	var key := ""
	if not atlas.is_empty() and material is StandardMaterial3D:
		var sm := material as StandardMaterial3D
		var rects: Dictionary = atlas.get("rects", {})
		if sm.albedo_texture != null and rects.has(sm.albedo_texture.resource_path) \
				and arrays[Mesh.ARRAY_TEX_UV] != null and arrays[Mesh.ARRAY_TEX_UV2] == null:
			atlas_rect = rects[sm.albedo_texture.resource_path] as Rect2i
			key = _material_key(material, key_cache, true) + "|ATLAS"
	if key.is_empty():
		key = _material_key(material, key_cache)
	if key.is_empty():
		return {}
	var cand := {"material": material, "key": key, "mask": _attribute_mask(arrays), "arrays": arrays, "vcount": (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()}
	if atlas_rect.size.x > 0:
		cand["atlas_rect"] = atlas_rect
	return cand


static func _collect_candidates(layer: Node3D, subtree_names: Array) -> Array:
	var roots: Array[Node] = []
	if subtree_names.is_empty():
		roots.append(layer)
	else:
		for sub_name: String in subtree_names:
			for found: Node in layer.find_children(sub_name, "", true, false):
				roots.append(found)
	var candidates: Array = []
	for root_node: Node in roots:
		for mi: MeshInstance3D in root_node.find_children("*", "MeshInstance3D", true, false):
			if String(mi.name).begins_with(BATCHED_NAME):
				continue
			if mi.skeleton != NodePath(""):
				continue
			candidates.append(mi)
	return candidates


## Representative material for a merged group: clones atlas candidates and
## swaps their albedo to the shared atlas texture (all other parameters,
## including shared normal/roughness maps, stay identical by group key).
static func _group_material(cand: Dictionary, atlas: Dictionary) -> Material:
	var material: Material = cand.material
	if cand.has("atlas_rect") and not atlas.is_empty():
		var clone := material.duplicate() as StandardMaterial3D
		if clone != null:
			clone.albedo_texture = atlas.get("texture") as Texture2D
			return clone
	return material


static func _group_key(mi: MeshInstance3D, cand: Dictionary) -> String:
	return "%s|shadow=%d|mask=%d|vis=%.3f/%.3f fade=%d gi=%d" % [
		cand.key, mi.cast_shadow, int(cand.mask),
		mi.visibility_range_begin, mi.visibility_range_end,
		mi.visibility_range_fade_mode, mi.gi_mode]


## Batch one streamed layer. Returns stats:
## {instances_before, instances_after, surfaces_merged, groups}
static func batch_layer(layer: Node3D, subtree_names: Array = [], deadline_ms := 0.0, atlas: Dictionary = {}) -> Dictionary:
	var stats := {"instances_before": 0, "instances_after": 0, "surfaces_merged": 0, "groups": 0, "complete": true, "skipped": false}
	if layer == null or not layer.is_inside_tree():
		return stats
	var _t0 := Time.get_ticks_usec()
	# Candidate surface data is fetched once per instance and persisted on
	# the layer by instance id (never node refs, which slices may free), so
	# time-sliced passes resume without refetching arrays.
	var state: Dictionary = layer.get_meta("rva_batch_state", {}) if layer.has_meta("rva_batch_state") else {}
	var cand_map: Dictionary = state.get("cand", {})
	var key_cache: Dictionary = state.get("keys", {})
	var candidates := _collect_candidates(layer, subtree_names)
	stats.instances_before = candidates.size()
	if candidates.size() < 2:
		stats.instances_after = candidates.size()
		if layer.has_meta("rva_batch_state"):
			layer.remove_meta("rva_batch_state")
		return stats
	var layer_inverse := layer.global_transform.affine_inverse()
	var fetched_this_call := 0
	for mi: MeshInstance3D in candidates:
		var iid := mi.get_instance_id()
		if cand_map.has(iid):
			continue
		if deadline_ms > 0.0 and fetched_this_call > 0 and float(Time.get_ticks_usec() - _t0) / 1000.0 > deadline_ms:
			layer.set_meta("rva_batch_state", {"cand": cand_map, "keys": key_cache})
			stats.instances_after = candidates.size()
			stats.complete = false
			return stats
		fetched_this_call += 1
		if mi.mesh == null:
			cand_map[iid] = []
			continue
		var per_surface: Array = []
		for surface: int in range(mi.mesh.get_surface_count()):
			per_surface.append(_surface_candidate(mi, surface, key_cache, atlas))
		cand_map[iid] = per_surface
	if OS.get_environment("RVA_BATCH_DEBUG") == "1":
		print("BATCHDBG ", layer.name, " collect+candidates ms=", float(Time.get_ticks_usec() - _t0) / 1000.0, " n=", candidates.size())

	# Group surfaces by (material key, shadow mode, attribute mask,
	# visibility settings, GI mode). An instance is eligible only when
	# every one of its surfaces sits in a group of at least two; iterate
	# to a fixpoint because dropping instances can shrink groups below two.
	var eligible: Array = candidates.duplicate()
	for _round: int in range(6):
		var groups := {}
		for mi: MeshInstance3D in eligible:
			if not is_instance_valid(mi):
				continue
			var per_surface: Array = cand_map.get(mi.get_instance_id(), [])
			for cand: Dictionary in per_surface:
				if cand.is_empty():
					continue
				var gkey := _group_key(mi, cand)
				groups[gkey] = int(groups.get(gkey, 0)) + 1
		var next: Array = []
		for mi: MeshInstance3D in eligible:
			var per_surface: Array = cand_map.get(mi.get_instance_id(), [])
			var ok := is_instance_valid(mi) and not per_surface.is_empty()
			for cand: Dictionary in per_surface:
				if cand.is_empty() or int(groups.get(_group_key(mi, cand), 0)) < 2:
					ok = false
					break
			if ok:
				next.append(mi)
		if next.size() == eligible.size():
			eligible = next
			break
		eligible = next
	if eligible.is_empty():
		stats.instances_after = candidates.size()
		return stats
	if OS.get_environment("RVA_BATCH_DEBUG") == "1":
		print("BATCHDBG ", layer.name, " eligibility ms=", float(Time.get_ticks_usec() - _t0) / 1000.0, " eligible=", eligible.size())

	# Skip layers whose eligible geometry is too large to merge profitably.
	var total_verts := 0
	for mi: MeshInstance3D in eligible:
		for cand: Dictionary in cand_map.get(mi.get_instance_id(), []):
			total_verts += int(cand.get("vcount", 0))
	if total_verts > MAX_LAYER_VERTS:
		stats.skipped = true
		stats.instances_after = candidates.size()
		if layer.has_meta("rva_batch_state"):
			layer.remove_meta("rva_batch_state")
		return stats

	# Accumulate eligible instances atomically (every surface of an
	# instance lands before the deadline check), so a time-sliced pass
	# stops between instances and frees exactly the processed ones.
	var final_groups := {}
	var processed: Array = []
	var complete := true
	for mi: MeshInstance3D in eligible:
		if deadline_ms > 0.0 and not processed.is_empty() and float(Time.get_ticks_usec() - _t0) / 1000.0 > deadline_ms:
			complete = false
			break
		var rel := layer_inverse * mi.global_transform
		var per_surface: Array = cand_map.get(mi.get_instance_id(), [])
		for surface: int in range(per_surface.size()):
			var cand: Dictionary = per_surface[surface]
			var gkey := _group_key(mi, cand)
			if not final_groups.has(gkey):
				final_groups[gkey] = {
					"material": _group_material(cand, atlas),
					"cast_shadow": mi.cast_shadow,
					"mask": cand.mask,
					"verts": [],
					"normals": [],
					"colors": [],
					"tangents": [],
					"uvs": [],
					"uv2s": [],
					"indices": [],
					"margin": 0.0,
					"vis_begin": mi.visibility_range_begin,
					"vis_end": mi.visibility_range_end,
					"vis_fade": mi.visibility_range_fade_mode,
					"gi_mode": mi.gi_mode,
				}
			var group: Dictionary = final_groups[gkey]
			group.margin = maxf(float(group.margin), mi.extra_cull_margin)
			var gv: Array = group.verts
			var gn: Array = group.normals
			var gc: Array = group.colors
			var gt: Array = group.tangents
			var gu: Array = group.uvs
			var gu2: Array = group.uv2s
			var gi: Array = group.indices
			var arrays: Array = cand.arrays
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var offset: int = gv.size()
			for v: Vector3 in verts:
				gv.append(rel * v)
			if arrays[Mesh.ARRAY_NORMAL] != null:
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				for n: Vector3 in normals:
					var t: Vector3 = rel.basis * n
					gn.append(t.normalized() if t.length_squared() > 0.0 else n)
			if arrays[Mesh.ARRAY_COLOR] != null:
				gc.append_array(arrays[Mesh.ARRAY_COLOR])
			if arrays[Mesh.ARRAY_TANGENT] != null:
				var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
				for i: int in range(0, tangents.size(), 4):
					var tv := Vector3(tangents[i], tangents[i + 1], tangents[i + 2])
					var tt: Vector3 = rel.basis * tv
					var ln := tt.length()
					if ln > 0.0:
						tt /= ln
					gt.append_array([tt.x, tt.y, tt.z, tangents[i + 3]])
			if arrays[Mesh.ARRAY_TEX_UV] != null:
				if cand.has("atlas_rect"):
					var a_rect: Rect2i = cand.atlas_rect as Rect2i
					var a_size: Vector2 = atlas.get("size", Vector2.ONE) as Vector2
					var uvs_src: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
					for uv: Vector2 in uvs_src:
						gu.append((Vector2(a_rect.position) + uv * Vector2(a_rect.size)) / a_size)
				else:
					gu.append_array(arrays[Mesh.ARRAY_TEX_UV])
			if arrays[Mesh.ARRAY_TEX_UV2] != null:
				gu2.append_array(arrays[Mesh.ARRAY_TEX_UV2])
			if arrays[Mesh.ARRAY_INDEX] != null:
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				for idx: int in indices:
					gi.append(offset + idx)
			else:
				for i: int in range(verts.size()):
					gi.append(offset + i)
		processed.append(mi)
	final_groups = _drop_small_groups(final_groups, processed)

	var created := 0
	var merged_surfaces := 0
	for gkey: String in final_groups:
		var group: Dictionary = final_groups[gkey]
		if int((group.verts as Array).size()) == 0:
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(group.verts)
		if not (group.normals as Array).is_empty():
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(group.normals)
		if not (group.colors as Array).is_empty():
			arrays[Mesh.ARRAY_COLOR] = PackedColorArray(group.colors)
		if not (group.tangents as Array).is_empty():
			arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array(group.tangents)
		if not (group.uvs as Array).is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(group.uvs)
		if not (group.uv2s as Array).is_empty():
			arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array(group.uv2s)
		var mesh := ArrayMesh.new()
		if not (group.indices as Array).is_empty():
			arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(group.indices)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mesh.get_surface_count() == 0:
			push_warning("Static batching: merged surface failed for %s" % layer.name)
			continue
		var mi := MeshInstance3D.new()
		mi.name = BATCHED_NAME if created == 0 else "%s_%d" % [BATCHED_NAME, created]
		mi.mesh = mesh
		mi.material_override = group.material
		mi.cast_shadow = group.cast_shadow as GeometryInstance3D.ShadowCastingSetting
		mi.visibility_range_begin = float(group.vis_begin)
		mi.visibility_range_end = float(group.vis_end)
		mi.visibility_range_fade_mode = group.vis_fade as GeometryInstance3D.VisibilityRangeFadeMode
		mi.gi_mode = group.gi_mode as GeometryInstance3D.GIMode
		mi.extra_cull_margin = float(group.margin)
		layer.add_child(mi)
		created += 1
		merged_surfaces += 1
	if created == 0:
		stats.instances_after = candidates.size()
		stats.complete = complete
		if complete and layer.has_meta("rva_batch_state"):
			layer.remove_meta("rva_batch_state")
		return stats
	for mi: MeshInstance3D in processed:
		var parent := mi.get_parent()
		if parent != null:
			parent.remove_child(mi)
		mi.free()
	stats.instances_after = candidates.size() - processed.size() + created
	stats.surfaces_merged = merged_surfaces
	stats.groups = created
	stats.complete = complete
	if complete and layer.has_meta("rva_batch_state"):
		layer.remove_meta("rva_batch_state")
	if OS.get_environment("RVA_BATCH_DEBUG") == "1":
		print("BATCHDBG ", layer.name, " total ms=", float(Time.get_ticks_usec() - _t0) / 1000.0, " stats=", str(stats))
	return stats


static func _drop_small_groups(groups: Dictionary, eligible: Array) -> Dictionary:
	# Groups were built from eligible instances whose every surface was in a
	# group of >= 2 among eligible instances, so no group can be a singleton
	# here; keep the guard for safety against future eligibility changes.
	var kept := {}
	for gkey: String in groups:
		var group: Dictionary = groups[gkey]
		if (group.verts as Array).size() > 0:
			kept[gkey] = group
	if kept.is_empty() and not eligible.is_empty():
		push_warning("Static batching: all merged groups empty")
	return kept
