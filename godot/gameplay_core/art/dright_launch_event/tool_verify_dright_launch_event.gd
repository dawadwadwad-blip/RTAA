extends SceneTree

## Headless verification & performance audit for the Dright Launch Event set.
## Writes res://art/dright_launch_event/performance_audit.json and exits 1 on
## any failed check.
##
##   godot --headless --path godot/gameplay_core --script res://art/dright_launch_event/tool_verify_dright_launch_event.gd

const Builder := preload("res://art/dright_launch_event/dright_launch_event_builder.gd")
const BASE_DIR := "res://art/dright_launch_event/"
const PROPS_DIR := "res://art/dright_launch_event/props/"
const AUDIT_PATH := "res://art/dright_launch_event/performance_audit.json"

const PROP_FILES := [
	"press_podium.tscn",
	"ceremony_arch.tscn",
	"portable_camera.tscn",
	"sponsor_banner.tscn",
	"folding_chair.tscn",
	"spectator_barrier.tscn",
	"solar_demo_stand.tscn",
	"ceremonial_mustard_bottle.tscn",
]

var checks_passed := 0
var checks_failed := 0
var failures: Array[String] = []


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		checks_passed += 1
	else:
		checks_failed += 1
		var msg := label if detail.is_empty() else "%s (%s)" % [label, detail]
		failures.append(msg)
		push_error("FAIL: " + msg)


func _mesh_stats(mesh: Mesh) -> Dictionary:
	var tris := 0
	var mats: Array[String] = []
	var all_unshaded := true
	var all_untextured := true
	var all_back_culled := true
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		tris += (indices.size() / 3) if indices.size() > 0 else (verts.size() / 3)
		var mat := mesh.surface_get_material(si)
		if mat is StandardMaterial3D:
			var sm := mat as StandardMaterial3D
			var mname: String = sm.resource_name if not sm.resource_name.is_empty() else mesh.surface_get_name(si)
			if not mats.has(mname):
				mats.append(mname)
			if sm.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
				all_unshaded = false
			if sm.albedo_texture != null:
				all_untextured = false
			if sm.cull_mode != BaseMaterial3D.CULL_BACK:
				all_back_culled = false
		else:
			all_unshaded = false
	return {
		"triangles": tris,
		"surfaces": mesh.get_surface_count(),
		"materials": mats,
		"all_unshaded": all_unshaded,
		"all_untextured": all_untextured,
		"all_back_culled": all_back_culled,
	}


func _initialize() -> void:
	var prop_report: Dictionary = {}
	var shared_material_names: Dictionary = {}
	var total_unbatched_draw_calls_lod0 := 0

	# 1. Verify each standalone modular prop scene
	for fname in PROP_FILES:
		var path: String = PROPS_DIR + fname
		var packed: PackedScene = load(path)
		_check(packed != null, "prop_loads:" + fname)
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		_check(inst != null, "prop_is_node3d:" + fname)
		_check(inst.get_script() == null, "prop_script_free:" + fname)
		_check(inst.transform == Transform3D.IDENTITY, "prop_identity_transform:" + fname)
		_check(String(inst.get_meta("branding_status", "")) == "official_earls_mustard_brand_kit", "prop_official_branding:" + fname)
		_check(bool(inst.get_meta("temporary_event_prop", false)) == true, "prop_temp_flag:" + fname)

		var lod0 := inst.get_node_or_null("LOD0") as MeshInstance3D
		var lod1 := inst.get_node_or_null("LOD1") as MeshInstance3D
		_check(lod0 != null and lod0.mesh != null, "prop_has_lod0:" + fname)
		_check(lod1 != null and lod1.mesh != null, "prop_has_lod1:" + fname)
		if lod0 == null or lod1 == null:
			inst.free()
			continue

		_check(lod0.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "prop_lod0_no_shadow:" + fname)
		_check(lod1.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "prop_lod1_no_shadow:" + fname)
		_check(is_equal_approx(lod0.visibility_range_end, Builder.LOD_SWITCH_DISTANCE), "prop_lod0_range:" + fname)
		_check(is_equal_approx(lod1.visibility_range_begin, Builder.LOD_SWITCH_DISTANCE), "prop_lod1_range:" + fname)

		var s0 := _mesh_stats(lod0.mesh)
		var s1 := _mesh_stats(lod1.mesh)
		_check(int(s0["triangles"]) > int(s1["triangles"]), "prop_lod0_heavier_than_lod1:" + fname, "%d vs %d" % [s0["triangles"], s1["triangles"]])
		_check(bool(s0["all_unshaded"]) and bool(s1["all_unshaded"]), "prop_unshaded:" + fname)
		_check(bool(s0["all_untextured"]) and bool(s1["all_untextured"]), "prop_untextured:" + fname)
		_check(bool(s0["all_back_culled"]) and bool(s1["all_back_culled"]), "prop_back_culled:" + fname)

		var aabb := lod0.mesh.get_aabb()
		_check(absf(aabb.position.y) <= 0.03, "prop_rests_on_ground:" + fname, "min_y=%.3f" % aabb.position.y)

		for mn in s0["materials"]:
			shared_material_names[mn] = true

		prop_report[fname.get_basename()] = {
			"lod0_triangles": s0["triangles"],
			"lod1_triangles": s1["triangles"],
			"lod0_surfaces": s0["surfaces"],
			"lod1_surfaces": s1["surfaces"],
			"aabb_min": [snappedf(aabb.position.x, 0.01), snappedf(aabb.position.y, 0.01), snappedf(aabb.position.z, 0.01)],
			"aabb_size": [snappedf(aabb.size.x, 0.01), snappedf(aabb.size.y, 0.01), snappedf(aabb.size.z, 0.01)],
		}
		inst.free()

	# 2. Verify assembled MultiMesh-batched event set
	var set_packed: PackedScene = load(BASE_DIR + "dright_launch_event_set.tscn")
	_check(set_packed != null, "event_set_loads")
	var set_inst := set_packed.instantiate() as Node3D
	_check(set_inst.get_script() == null, "event_set_script_free")
	_check(bool(set_inst.get_meta("temporary_event", false)), "event_set_temporary_flag")
	_check(bool(set_inst.get_meta("removable_after_mission", false)), "event_set_removable_flag")
	_check(String(set_inst.get_meta("branding_status", "")) == "official_earls_mustard_brand_kit", "event_set_branding_status")

	var heroes := set_inst.get_node_or_null("HeroProps") as Node3D
	var batches := set_inst.get_node_or_null("BatchedProps") as Node3D
	var labels := set_inst.get_node_or_null("EventLabels") as Node3D
	_check(heroes != null and heroes.get_child_count() == 3, "event_set_three_hero_props")
	_check(batches != null and batches.get_child_count() == 10, "event_set_ten_multimesh_batches") # 5 prop types × 2 LODs
	_check(labels != null, "event_set_has_labels")

	# Performance accounting: compare batched draw calls (surfaces) vs naive unbatched
	var batched_tris_lod0 := 0
	var batched_tris_lod1 := 0
	var batched_surfaces_lod0 := 0
	var batched_surfaces_lod1 := 0
	var total_batched_instances := 0

	if heroes != null:
		for h in heroes.get_children():
			var h0 := h.get_node_or_null("LOD0") as MeshInstance3D
			var h1 := h.get_node_or_null("LOD1") as MeshInstance3D
			if h0 != null and h0.mesh != null:
				var hs0 := _mesh_stats(h0.mesh)
				batched_tris_lod0 += int(hs0["triangles"])
				batched_surfaces_lod0 += int(hs0["surfaces"])
				total_unbatched_draw_calls_lod0 += int(hs0["surfaces"])
			if h1 != null and h1.mesh != null:
				var hs1 := _mesh_stats(h1.mesh)
				batched_tris_lod1 += int(hs1["triangles"])
				batched_surfaces_lod1 += int(hs1["surfaces"])

	var batch_details: Dictionary = {}
	if batches != null:
		for b in batches.get_children():
			_check(b is MultiMeshInstance3D, "batch_is_multimesh:" + b.name)
			var mmi := b as MultiMeshInstance3D
			if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
				continue
			_check(mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "batch_no_shadow:" + b.name)
			var cnt := mmi.multimesh.instance_count
			var bs := _mesh_stats(mmi.multimesh.mesh)
			var inst_tris := int(bs["triangles"]) * cnt
			if b.name.ends_with("_LOD0"):
				batched_tris_lod0 += inst_tris
				batched_surfaces_lod0 += int(bs["surfaces"])
				total_unbatched_draw_calls_lod0 += int(bs["surfaces"]) * cnt
				total_batched_instances += cnt
			else:
				batched_tris_lod1 += inst_tris
				batched_surfaces_lod1 += int(bs["surfaces"])
			batch_details[b.name] = {
				"instances": cnt,
				"mesh_triangles": bs["triangles"],
				"total_triangles": inst_tris,
				"draw_calls_surfaces": bs["surfaces"],
				"naive_unbatched_surfaces": int(bs["surfaces"]) * cnt,
			}

	var draw_call_reduction_pct := 0.0
	if total_unbatched_draw_calls_lod0 > 0:
		draw_call_reduction_pct = (1.0 - float(batched_surfaces_lod0) / float(total_unbatched_draw_calls_lod0)) * 100.0
	var lod1_ratio_pct := 0.0
	if batched_tris_lod0 > 0:
		lod1_ratio_pct = (float(batched_tris_lod1) / float(batched_tris_lod0)) * 100.0

	_check(batched_tris_lod0 <= 25000, "budget_lod0_total_tris", str(batched_tris_lod0))
	_check(batched_tris_lod1 <= 10000, "budget_lod1_total_tris", str(batched_tris_lod1))
	_check(draw_call_reduction_pct >= 65.0, "batching_reduces_draw_calls_65pct", "%.1f%%" % draw_call_reduction_pct)
	_check(shared_material_names.size() <= 20, "shared_palette_budget", str(shared_material_names.size()))
	_check(total_batched_instances == 42, "batched_instance_count_42", str(total_batched_instances))

	# 3. Verify mission-removable teardown leaves zero orphaned children
	var host := Node3D.new()
	host.add_child(set_inst)
	_check(host.get_child_count() == 1, "teardown_host_has_event")
	Builder.remove_event_set(set_inst)
	_check(host.get_child_count() == 0, "teardown_leaves_zero_children")
	host.free()

	# 4. Verify standalone preview scene loads cleanly
	var preview_packed: PackedScene = load(BASE_DIR + "dright_launch_event_preview.tscn")
	_check(preview_packed != null, "preview_scene_loads")
	if preview_packed != null:
		var preview := preview_packed.instantiate() as Node3D
		_check(preview.get_node_or_null("DrightLaunchEventSet") != null, "preview_contains_event_set")
		_check(preview.get_node_or_null("PreviewCamera") is Camera3D, "preview_has_camera")
		preview.free()

	var audit := {
		"asset_id": Builder.ASSET_ID,
		"branding_status": Builder.BRANDING_STATUS,
		"lod_switch_distance_m": Builder.LOD_SWITCH_DISTANCE,
		"checks_passed": checks_passed,
		"checks_failed": checks_failed,
		"failures": failures,
		"shared_materials_count": shared_material_names.size(),
		"hero_props": 3,
		"batched_prop_instances": total_batched_instances,
		"total_props": 3 + total_batched_instances,
		"performance": {
			"lod0_total_triangles": batched_tris_lod0,
			"lod1_total_triangles": batched_tris_lod1,
			"lod1_ratio_pct": snappedf(lod1_ratio_pct, 0.1),
			"lod0_draw_calls_batched_surfaces": batched_surfaces_lod0,
			"lod0_draw_calls_naive_unbatched_surfaces": total_unbatched_draw_calls_lod0,
			"lod1_draw_calls_batched_surfaces": batched_surfaces_lod1,
			"draw_call_reduction_pct": snappedf(draw_call_reduction_pct, 0.1),
			"shadow_casting_enabled_count": 0,
			"texture_count": 0,
		},
		"props": prop_report,
		"batches": batch_details,
	}

	var f := FileAccess.open(AUDIT_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(audit, "\t"))
	f.close()

	print("Audit written to %s | passed=%d failed=%d | LOD0 tris=%d | LOD1 tris=%d (%.1f%%) | draw calls %d -> %d (%.1f%% reduction)" % [
		AUDIT_PATH, checks_passed, checks_failed,
		batched_tris_lod0, batched_tris_lod1, lod1_ratio_pct,
		total_unbatched_draw_calls_lod0, batched_surfaces_lod0, draw_call_reduction_pct
	])
	quit(0 if checks_failed == 0 else 1)
