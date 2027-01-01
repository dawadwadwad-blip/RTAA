extends SceneTree

## Headless verification for the Dright eccentric inventor NPC.
## Checks GL Compatibility renderer, scale, ground contact, Wilson-compatible
## rig hierarchy, animation playback, poly budget, and standalone dialogue preview.
##
## Run:
##   godot --headless --fixed-fps 60 --path godot/gameplay_core --script res://art/dright_inventor_npc/tool_verify_dright_inventor_npc.gd

const NPC_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc.tscn"
const PREVIEW_SCENE := "res://art/dright_inventor_npc/dright_inventor_npc_dialogue_preview.tscn"

const REQUIRED_JOINTS := [
	"Pelvis",
	"Pelvis/Shirt",
	"Pelvis/Shirt/Head",
	"Pelvis/Shirt/SleeveR",
	"Pelvis/Shirt/SleeveR/ForearmR",
	"Pelvis/Shirt/SleeveL",
	"Pelvis/Shirt/SleeveL/ForearmL",
	"Pelvis/ThighR",
	"Pelvis/ThighR/ShinR",
	"Pelvis/ThighR/ShinR/ShoeR",
	"Pelvis/ThighL",
	"Pelvis/ThighL/ShinL",
	"Pelvis/ThighL/ShinL/ShoeL",
]

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("PASS: " + msg)


func _run() -> void:
	# 1. GL Compatibility renderer check
	var renderer := String(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	check(renderer == "gl_compatibility", "Renderer is gl_compatibility (got: %s)" % renderer)

	# 2. Load character scene
	var packed: PackedScene = load(NPC_SCENE)
	check(packed != null, "NPC scene loads cleanly")
	if packed == null:
		quit(1)
		return
	var npc: Node3D = packed.instantiate()
	root.add_child(npc)
	await process_frame

	# 3. Wilson-compatible rig hierarchy
	for path in REQUIRED_JOINTS:
		check(npc.get_node_or_null(path) != null, "Joint exists: " + path)
	check(npc.get_node_or_null("Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker") != null, "Prop node PrototypeClicker exists")

	# 4. Poly budget & materials check
	var tri_count := 0
	var mesh_count := 0
	var bad_mats := 0
	var inv := npc.global_transform.affine_inverse()
	var min_y := INF
	var max_y := -INF

	for mi in npc.find_children("*", "MeshInstance3D", true, false):
		var m_inst: MeshInstance3D = mi
		mesh_count += 1
		if m_inst.material_override == null and (m_inst.mesh == null or m_inst.mesh.surface_get_material(0) == null):
			bad_mats += 1
		if m_inst.mesh != null:
			for s in m_inst.mesh.get_surface_count():
				var arrays := m_inst.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var raw_idx = arrays[Mesh.ARRAY_INDEX]
				tri_count += (raw_idx.size() / 3) if raw_idx != null and raw_idx.size() > 0 else (verts.size() / 3)
			var box: AABB = (inv * m_inst.global_transform) * m_inst.get_aabb()
			min_y = minf(min_y, box.position.y)
			max_y = maxf(max_y, box.position.y + box.size.y)

	var height := max_y - min_y
	check(mesh_count == 14, "Mesh count matches Wilson 1-mesh-per-joint topology (%d == 14)" % mesh_count)
	check(bad_mats == 0, "All meshes have assigned materials (missing: %d)" % bad_mats)
	check(tri_count >= 10112 and tri_count <= 15168, "Triangle budget within +/-20%% of Wilson (12640): %d tris" % tri_count)
	check(absf(min_y) < 0.01, "Feet grounded at y=0 (min_y=%.4fm)" % min_y)
	check(height >= 1.70 and height <= 1.90, "Human NPC height scale valid (%.3fm)" % height)

	# 5. Animation playback integrity
	var ap: AnimationPlayer = npc.get_node_or_null("AnimationPlayer")
	check(ap != null, "AnimationPlayer exists")
	if ap != null:
		for anim_name in ["Idle", "Present", "Talk"]:
			check(ap.has_animation(anim_name), "Has animation: " + anim_name)
			if ap.has_animation(anim_name):
				ap.play(anim_name)
				var arm_r: Node3D = npc.get_node("Pelvis/Shirt/SleeveR")
				ap.seek(0.0, true)
				var rot0 := arm_r.rotation
				ap.seek(0.55, true)
				var rot1 := arm_r.rotation
				check(rot0.is_finite() and rot1.is_finite(), anim_name + " rotation is finite")
				check(rot0.distance_to(rot1) > 0.01, anim_name + " animates right arm")
		ap.play("Present")
		ap.seek(0.55, true)
		var arm_present: Node3D = npc.get_node("Pelvis/Shirt/SleeveR")
		var arm_dir: Vector3 = (-arm_present.global_transform.basis.y).normalized()
		check(arm_dir.y > 0.05, "Present pose raises right arm enthusiastically (dir.y=%.2f, euler=%s)" % [arm_dir.y, str(arm_present.rotation_degrees)])

	npc.queue_free()
	await process_frame

	# 6. Standalone dialogue preview scene check
	var prev_packed: PackedScene = load(PREVIEW_SCENE)
	check(prev_packed != null, "Dialogue preview scene loads cleanly")
	if prev_packed != null:
		var preview: Node = prev_packed.instantiate()
		root.add_child(preview)
		await process_frame
		await process_frame
		check(preview.get_node_or_null("DrightInventorRig") != null, "Preview instantiates NPC")
		check(preview.get_node_or_null("PreviewCamera") != null, "Preview creates camera")
		check(preview.get_node_or_null("DialogueUI") != null, "Preview creates dialogue UI")
		preview.call("set_pose", "Present")
		preview.call("next_line")
		check(int(preview.get("line_index")) == 1, "Preview cycles dialogue line")
		preview.queue_free()

	print("Verification summary: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
