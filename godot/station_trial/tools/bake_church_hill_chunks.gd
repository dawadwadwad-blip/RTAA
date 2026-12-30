extends SceneTree
## Phase 4 Offline Baker: Pre-bakes 64m Church Hill spatial chunks (LOD0/LOD1/LOD2)
## plus decoupled footprint-only StaticBody3D collision shapes and a chunk manifest.
## Keeps richmond_free_drive.tscn untouched; ready for drop-in integration.

const KitV2 := preload("res://tools/church_hill_component_kit_v2.gd")
const GenV3 := preload("res://tools/church_hill_building_generator_v3.gd")

const CHUNK_SIZE_M := 64.0
var OUT_ASSET_DIR := "res://assets/church_hill_pilot_chunks"

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var v3_path := repo_root.path_join("data/church_hill_pilot_v3.json")
	var reviewed := OS.get_cmdline_user_args().has("--camera-review")
	if OS.get_cmdline_user_args().has("--all-sites"):
		if reviewed:
			quit(1); return
		v3_path = repo_root.path_join("outputs/church-hill-all/bake.json")
		OUT_ASSET_DIR = "res://assets/church_hill_site_chunks"
	if reviewed:
		OUT_ASSET_DIR = "res://assets/church_hill_review_chunks"
	var abs_out_dir := ProjectSettings.globalize_path(OUT_ASSET_DIR)
	DirAccess.make_dir_recursive_absolute(abs_out_dir)

	var f := FileAccess.open(v3_path, FileAccess.READ)
	if f == null:
		push_error("Cannot open: " + v3_path)
		quit(1); return
	var v3_data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var bldgs: Array = v3_data.get("buildings", [])
	if reviewed:
		var edits: Variant = JSON.parse_string(FileAccess.get_file_as_string(repo_root.path_join("data/church_hill_camera_edits.json")))
		if not edits is Dictionary or edits.is_empty():
			push_error("Missing camera edits")
			quit(1); return
		var applied := 0
		for b in bldgs:
			if not edits.has(b.id): continue
			var edit: Dictionary = edits[b.id]
			if int(edit.osm_id) != int(b.osm_id):
				push_error("Stale camera edit " + str(b.id))
				quit(1); return
			for field in edit.changes:
				if field not in ["arch_class", "porch_type", "wall_color", "trim_color", "door_color", "bay_count", "cornice_style", "window_style"]:
					push_error("Unexpected facade field " + str(field))
					quit(1); return
				b[field] = edit.changes[field]
			applied += 1
		if applied != edits.size():
			push_error("Unmatched camera edits")
			quit(1); return
		print("CAMERA_EDITS ", applied)
	_apply_reference_decisions(bldgs, repo_root, OS.get_cmdline_user_args())
	var mats := KitV2.create_shared_materials()

	# Bucket buildings into 64m spatial chunks
	var buckets: Dictionary = {}
	for b in bldgs:
		var key := Vector2i(int(floor(float(b["world_cx"]) / CHUNK_SIZE_M)), int(floor(float(b["world_cz"]) / CHUNK_SIZE_M)))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(b)

	var keys: Array = buckets.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i): return a.x < b.x if a.x != b.x else a.y < b.y)

	var chunk_records: Array = []
	var total_bytes := 0
	var total_tris := [0, 0, 0]

	# Build decoupled footprint collision scene
	var col_root := StaticBody3D.new()
	col_root.name = "ChurchHillPilotCollisions"
	var col_count := 0

	for key in keys:
		var list: Array = buckets[key]
		var rec := {
			"chunk_key": [key.x, key.y],
			"chunk_name": "ch_chunk_%d_%d" % [key.x, key.y],
			"world_origin": [float(key.x) * CHUNK_SIZE_M, 0.0, float(key.y) * CHUNK_SIZE_M],
			"building_count": list.size(),
			"building_ids": [],
			"osm_ids": [],
			"lods": {},
		}
		for b in list:
			rec["building_ids"].append(String(b["id"]))
			rec["osm_ids"].append(int(b["osm_id"]))
			var col_shape := _make_collision_box(b)
			if col_shape != null:
				col_root.add_child(col_shape)
				col_shape.owner = col_root
				col_count += 1

		# Bake LOD0, LOD1, LOD2 chunk scenes
		for lod in [0, 1, 2]:
			var bnodes: Array = []
			for b in list:
				var bn := GenV3.generate(b, mats, lod)
				bn.position = Vector3(float(b["world_cx"]), float(b["ground_y"]), float(b["world_cz"]))
				bnodes.append(bn)
			var batch_root := GenV3.consolidate_spatial_chunks(bnodes, mats, CHUNK_SIZE_M)
			for bn in bnodes: bn.free()
			var chunk_node: Node3D = batch_root.get_child(0)
			batch_root.remove_child(chunk_node)
			batch_root.free()

			# Ensure owner is set on every MeshInstance3D so PackedScene preserves them
			for ch in chunk_node.get_children():
				ch.owner = chunk_node

			var ps := PackedScene.new()
			var err := ps.pack(chunk_node)
			var res_path := "%s/%s_lod%d.scn" % [OUT_ASSET_DIR, rec["chunk_name"], lod]
			if err == OK:
				ResourceSaver.save(ps, res_path)
			var abs_path := ProjectSettings.globalize_path(res_path)
			var fsize := FileAccess.get_size(abs_path) if FileAccess.file_exists(res_path) else 0
			total_bytes += fsize
			var ctris := int(chunk_node.get_meta("triangles", 0))
			total_tris[lod] += ctris
			rec["lods"]["lod%d" % lod] = {
				"path": res_path,
				"triangles": ctris,
				"bytes": fsize,
			}
			chunk_node.free()
		chunk_records.append(rec)

	# Save decoupled collision scene
	var col_path := OUT_ASSET_DIR + "/collision_footprints.scn"
	var cps := PackedScene.new()
	if cps.pack(col_root) == OK:
		ResourceSaver.save(cps, col_path)
	var col_bytes := FileAccess.get_size(ProjectSettings.globalize_path(col_path)) if FileAccess.file_exists(col_path) else 0
	total_bytes += col_bytes
	col_root.free()

	var elapsed_ms := Time.get_ticks_msec() - t0
	var manifest := {
		"schema": "church-hill-chunks/v4",
		"chunk_size_m": CHUNK_SIZE_M,
		"chunk_count": chunk_records.size(),
		"building_count": bldgs.size(),
		"collision_path": col_path,
		"collision_shapes": col_count,
		"collision_bytes": col_bytes,
		"total_baked_bytes": total_bytes,
		"total_baked_mb": snappedf(float(total_bytes) / (1024.0 * 1024.0), 0.02),
		"total_triangles": {"lod0": total_tris[0], "lod1": total_tris[1], "lod2": total_tris[2]},
		"bake_time_ms": elapsed_ms,
		"chunks": chunk_records,
	}
	var mf := FileAccess.open(abs_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify(manifest, "  "))
	mf.close()

	print("BAKE_DONE chunks=%d buildings=%d cols=%d lod0_tris=%d lod1_tris=%d lod2_tris=%d size=%.2fMB bake_ms=%d" % [
		chunk_records.size(), bldgs.size(), col_count,
		total_tris[0], total_tris[1], total_tris[2],
		float(total_bytes) / (1024.0 * 1024.0), elapsed_ms
	])
	quit(0)

func _apply_reference_decisions(bldgs: Array, repo_root: String, user_args: PackedStringArray) -> void:
	# The reference gate emits one decision per building. Authored camera edits
	# are preserved; every other building needs an explicit validated decision or
	# it falls back to a plain footprint shell. Missing decisions fail safe.
	var decisions_path := repo_root.path_join("outputs/facade-reference-validation/validation.json")
	for i in range(user_args.size()):
		if user_args[i] == "--reference-decisions" and i + 1 < user_args.size():
			decisions_path = user_args[i + 1]
		elif user_args[i].begins_with("--reference-decisions="):
			decisions_path = user_args[i].split("=", true, 1)[1]
	var authored: Dictionary = {}
	var edits_path := repo_root.path_join("data/church_hill_camera_edits.json")
	if FileAccess.file_exists(edits_path):
		var edits_value: Variant = JSON.parse_string(FileAccess.get_file_as_string(edits_path))
		if edits_value is Dictionary:
			authored = edits_value
	var decisions: Dictionary = {}
	if FileAccess.file_exists(decisions_path):
		var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(decisions_path))
		if document is Dictionary and document.get("decisions") is Dictionary:
			decisions = document["decisions"]
		else:
			push_warning("Reference validation report has no decisions map: " + decisions_path)
	else:
		push_warning("Reference validation decisions missing; non-authored buildings use plain footprint shells: " + decisions_path)
	var validated := 0
	var plain := 0
	var authored_count := 0
	for b in bldgs:
		var bid := String(b.get("id", ""))
		if authored.has(bid) or bool(b.get("authored", false)) or bool(b.get("protected", false)):
			b["detail_mode"] = "authored_preserved"
			b["plain_shell"] = false
			authored_count += 1
			continue
		var decision: Variant = decisions.get(bid)
		if decision is Dictionary and bool(decision.get("custom_details_allowed", false)):
			b["detail_mode"] = String(decision.get("detail_mode", "reference_validated"))
			b["plain_shell"] = false
			var roof_override: Variant = decision.get("roof_shape_override")
			if roof_override is String and roof_override != "":
				b["roof_shape"] = roof_override
				b["roof_style"] = "flat"
			validated += 1
		else:
			b["detail_mode"] = "plain_shell"
			b["plain_shell"] = true
			plain += 1
	print("REFERENCE_GATE validated=%d plain=%d authored=%d source=%s" % [validated, plain, authored_count, decisions_path])

func _make_collision_box(b: Dictionary) -> CollisionShape3D:
	var pts: Array = b.get("pts_xz_local", [])
	if pts.size() < 3: return null
	var min_x := 9999.0; var max_x := -9999.0
	var min_z := 9999.0; var max_z := -9999.0
	for p in pts:
		min_x = minf(min_x, float(p[0])); max_x = maxf(max_x, float(p[0]))
		min_z = minf(min_z, float(p[1])); max_z = maxf(max_z, float(p[1]))
	var sx := maxf(1.0, max_x - min_x)
	var sz := maxf(1.0, max_z - min_z)
	var h := float(b.get("eave_height_m", 8.6))
	var gy := float(b.get("ground_y", 0.0))

	var box := BoxShape3D.new()
	box.size = Vector3(sx, h + 1.0, sz)
	var cs := CollisionShape3D.new()
	cs.name = "Col_%d" % int(b.get("osm_id", 0))
	cs.shape = box
	cs.position = Vector3(float(b["world_cx"]) + (min_x + max_x) * 0.5, gy + h * 0.5 - 0.5, float(b["world_cz"]) + (min_z + max_z) * 0.5)
	return cs
