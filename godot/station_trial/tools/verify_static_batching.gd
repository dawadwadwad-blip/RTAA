extends SceneTree
## Synthetic regression test for tools/static_batching.gd (headless).
## Covers: material-group merging with baked transforms, shadow-mode and
## transparency/visibility exclusions, subtree filtering, collision
## preservation, and idempotent re-runs.
## Run: godot --headless --path godot/station_trial --script res://tools/verify_static_batching.gd

const BATCHING = preload("res://tools/static_batching.gd")

var failures: Array[String] = []
var _finished := false


func _initialize() -> void:
	_watchdog()
	run.call_deferred()


func _watchdog() -> void:
	await create_timer(45.0).timeout
	if not _finished:
		push_error("FAIL: static batching test hung before completion")
		quit(1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures.append(label)
		push_error("FAIL: " + label)


func _box_instance(name: String, material: Material, at: Vector3, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	var box := BoxMesh.new()
	box.size = Vector3(2, 2, 2)
	mi.mesh = box
	mi.material_override = material
	mi.position = at
	mi.rotation.y = yaw
	return mi


func run() -> void:
	var mat_red := StandardMaterial3D.new()
	mat_red.albedo_color = Color(1, 0, 0)
	var mat_blue := StandardMaterial3D.new()
	mat_blue.albedo_color = Color(0, 0, 1)
	var mat_alpha := StandardMaterial3D.new()
	mat_alpha.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_alpha.albedo_color = Color(0, 1, 0, 0.5)

	var layer := Node3D.new()
	layer.name = "CellRoot"
	root.add_child(layer)
	var sub := Node3D.new()
	sub.name = "PhotoReconstruction"
	layer.add_child(sub)
	var a := _box_instance("A", mat_red, Vector3(0, 0, 0))
	var b := _box_instance("B", mat_red, Vector3(5, 0, 0), 0.5)
	sub.add_child(a)
	sub.add_child(b)
	var c := _box_instance("C", mat_blue, Vector3(0, 5, 0))
	layer.add_child(c)
	var d := _box_instance("D", mat_red, Vector3(-5, 0, 0))
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.add_child(d)
	var e := _box_instance("E", mat_alpha, Vector3(9, 0, 0))
	layer.add_child(e)
	var f := _box_instance("F", mat_red, Vector3(-9, 0, 0))
	f.visibility_range_end = 100.0
	layer.add_child(f)
	var body := StaticBody3D.new()
	body.name = "Collider"
	var shape := CollisionShape3D.new()
	var shape_box := BoxShape3D.new()
	shape_box.size = Vector3(2, 2, 2)
	shape.shape = shape_box
	body.add_child(shape)
	layer.add_child(body)

	await process_frame
	var stats: Dictionary = BATCHING.batch_layer(layer, ["PhotoReconstruction"])
	_check(int(stats.groups) == 1, "subtree batch creates exactly one group (got %s)" % str(stats))
	var batched: Array = layer.find_children("BatchedStatic", "MeshInstance3D", true, false)
	_check(batched.size() == 1, "one BatchedStatic instance after subtree batch")
	_check(sub.get_node_or_null("A") == null and sub.get_node_or_null("B") == null, "merged originals removed")
	_check(layer.get_node_or_null("C") != null, "other-material instance untouched by subtree filter")
	_check(layer.get_node_or_null("E") != null and layer.get_node_or_null("F") != null, "transparent/visibility instances untouched")
	if batched.size() == 1:
		var merged := batched[0] as MeshInstance3D
		_check(merged.material_override == mat_red, "merged instance keeps representative material")
		var arrays: Array = merged.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		_check(verts.size() == 48, "merged vertex count is A+B boxes (got %d)" % verts.size())
		var lo := verts[0].x
		var hi := verts[0].x
		for v: Vector3 in verts:
			lo = minf(lo, v.x)
			hi = maxf(hi, v.x)
		_check(lo < -0.9 and hi > 6.0, "transforms baked (x range %.2f..%.2f)" % [lo, hi])
	_check(layer.get_node_or_null("Collider") != null, "collision body preserved")

	# Idempotent: a second pass creates nothing new.
	var stats2: Dictionary = BATCHING.batch_layer(layer, ["PhotoReconstruction"])
	_check(int(stats2.groups) == 0, "second pass is a no-op")
	_check(layer.find_children("BatchedStatic", "MeshInstance3D", true, false).size() == 1, "still one batched instance")

	# Full-layer pass: remaining singletons (C blue, D red shadow-off) stay.
	BATCHING.batch_layer(layer)
	_check(layer.find_children("BatchedStatic", "MeshInstance3D", true, false).size() == 1,
		"full-layer pass adds no singleton groups")
	_check(layer.get_node_or_null("C") != null and layer.get_node_or_null("D") != null, "singletons preserved")

	# Time-sliced passes: tiny deadline reports incomplete, resume completes.
	var layer2 := Node3D.new()
	layer2.name = "SlicedRoot"
	root.add_child(layer2)
	for i: int in range(6):
		layer2.add_child(_box_instance("S%d" % i, mat_red, Vector3(float(i) * 4.0, 0, 0)))
	await process_frame
	var slice1: Dictionary = BATCHING.batch_layer(layer2, [], 0.001)
	_check(not bool(slice1.complete), "tiny deadline reports incomplete slice")
	var slice2: Dictionary = BATCHING.batch_layer(layer2, [], 0.0)
	_check(bool(slice2.complete), "resumed slice completes")
	_check(layer2.find_children("BatchedStatic*", "MeshInstance3D", true, false).size() >= 1,
		"sliced batching eventually merges")
	_check(layer2.find_children("S*", "MeshInstance3D", true, false).size() == 0,
		"sliced batching removes all merged originals")
	layer2.free()

	# Atlas batching: distinct albedo textures, identical other params.
	var layer3 := Node3D.new()
	layer3.name = "AtlasRoot"
	root.add_child(layer3)
	var atlas_img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	atlas_img.fill(Color(1, 1, 1))
	var atlas_tex := ImageTexture.create_from_image(atlas_img)
	var img_a := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	img_a.fill(Color(1, 0, 0))
	var tex_a := ImageTexture.create_from_image(img_a)
	tex_a.resource_path = "test/tex_a.png"
	var img_b := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	img_b.fill(Color(0, 1, 0))
	var tex_b := ImageTexture.create_from_image(img_b)
	tex_b.resource_path = "test/tex_b.png"
	var mat_a := StandardMaterial3D.new()
	mat_a.albedo_texture = tex_a
	mat_a.roughness = 0.8
	var mat_b := StandardMaterial3D.new()
	mat_b.albedo_texture = tex_b
	mat_b.roughness = 0.8
	layer3.add_child(_box_instance("G1", mat_a, Vector3(0, 0, 0)))
	layer3.add_child(_box_instance("G2", mat_b, Vector3(5, 0, 0)))
	await process_frame
	var atlas := {
		"texture": atlas_tex,
		"size": Vector2(64, 64),
		"rects": {"test/tex_a.png": Rect2i(0, 0, 32, 32), "test/tex_b.png": Rect2i(32, 0, 32, 32)},
	}
	var astats: Dictionary = BATCHING.batch_layer(layer3, [], 0.0, atlas)
	_check(int(astats.groups) == 1, "atlas surfaces merge into one group (got %s)" % str(astats))
	var glued: Array = layer3.find_children("BatchedStatic*", "MeshInstance3D", true, false)
	_check(glued.size() == 1, "one atlas BatchedStatic instance")
	if glued.size() == 1:
		var merged := glued[0] as MeshInstance3D
		var gm := merged.material_override as StandardMaterial3D
		_check(gm != null and gm.albedo_texture == atlas_tex, "merged material uses atlas texture")
		_check(gm != null and is_equal_approx(gm.roughness, 0.8), "merged material keeps representative params")
		var arrs: Array = merged.mesh.surface_get_arrays(0)
		var uvs: PackedVector2Array = arrs[Mesh.ARRAY_TEX_UV]
		var lo := 2.0
		var hi := -1.0
		for uv: Vector2 in uvs:
			lo = minf(lo, uv.x)
			hi = maxf(hi, uv.x)
		_check(lo < 0.01 and hi > 0.99, "UVs remapped across both atlas rects (%.3f..%.3f)" % [lo, hi])
	layer3.free()

	layer.free()
	_finished = true
	if failures.is_empty():
		print("PASS: static batching policy")
		quit(0)
	else:
		push_error("Static batching failures: " + str(failures))
		quit(1)
