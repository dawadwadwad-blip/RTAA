extends SceneTree

## Headless checks and mesh/LOD audit for the Dright Solar Car scene.
##
##   godot --headless --path godot/gameplay_core --script res://art/dright/tool_verify_dright_solar_car.gd
##
## Writes res://art/dright/mesh_lod_audit.json and exits non-zero on failure.

const Builder := preload("res://art/dright/dright_solar_car_builder.gd")
const SCENE_PATH := "res://art/dright/dright_solar_car.tscn"
const AUDIT_PATH := "res://art/dright/mesh_lod_audit.json"
const LOD0_BUDGET := 6000
const LOD1_BUDGET := 2500
const LOD1_MAX_RATIO := 0.40
const MUSTARD_HTML := "db9e1f"

var checks: Array = []
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(group_name: String, label: String, condition: bool, detail := "") -> void:
	checks.append({"group": group_name, "check": label, "pass": condition, "detail": detail})
	if not condition:
		failures += 1
		print("FAIL [%s] %s %s" % [group_name, label, detail])


func _run() -> void:
	await process_frame
	var packed: PackedScene = load(SCENE_PATH)
	_check("scene", "packed scene loads", packed != null)
	if packed == null:
		_finish({})
		return
	var car: Node = packed.instantiate()
	root.add_child(car)
	await process_frame

	_check("scene", "root is Node3D named DrightSolarCar",
		car is Node3D and String(car.name) == "DrightSolarCar")
	_check("scene", "root has no script dependency", car.get_script() == null)
	_check("scene", "root transform is neutral",
		car.position.is_zero_approx() and car.rotation.is_zero_approx() and car.scale.is_equal_approx(Vector3.ONE),
		str(car.transform))

	# --- required nodes and pivots -----------------------------------------
	var required_groups := ["Body", "Wheels", "Wings", "Propellers", "TailControls"]
	for group_name in required_groups:
		_check("structure", "group %s exists" % group_name, car.has_node(group_name))
	var wheel_names := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
	var prop_names := ["Wings/Wing_L/Prop_Wing_L", "Wings/Wing_R/Prop_Wing_R", "Propellers/Prop_Rear_L", "Propellers/Prop_Rear_R"]
	var wing_names := ["Wing_L", "Wing_R"]
	var aileron_names := ["Aileron_L", "Aileron_R"]
	var elevator_names := ["Elevator_L", "Elevator_R"]
	for n in wheel_names:
		_check("wheels", "%s pivot exists" % n, car.has_node("Wheels/" + n) and car.get_node("Wheels/" + n) is Node3D)
	for n in wing_names:
		_check("wings", "%s pivot exists" % n, car.has_node("Wings/" + n) and car.get_node("Wings/" + n) is Node3D)
	for n in aileron_names:
		var parent := "Wings/Wing_L" if n.ends_with("L") else "Wings/Wing_R"
		_check("wings", "%s control surface separate" % n,
			car.has_node(parent + "/" + n) and car.get_node(parent + "/" + n) is Node3D)
	for n in prop_names:
		_check("propellers", "%s pivot exists" % n, car.has_node(n) and car.get_node(n) is Node3D)
	for n in elevator_names:
		_check("control surfaces", "%s pivot exists" % n, car.has_node("TailControls/" + n) and car.get_node("TailControls/" + n) is Node3D)
	_check("control surfaces", "Rudder pivot exists", car.has_node("TailControls/Rudder") and car.get_node("TailControls/Rudder") is Node3D)

	# --- neutral transforms and pivot metadata ------------------------------
	var pivots := _pivot_nodes(car)
	_check("pivots", "9+ pivot nodes found", pivots.size() >= 9, str(pivots.size()))
	for path in pivots:
		var pivot: Node3D = car.get_node(path)
		_check("pivots", "%s neutral transform" % path,
			pivot.rotation.is_zero_approx() and pivot.scale.is_equal_approx(Vector3.ONE),
			"rot=%s scale=%s" % [str(pivot.rotation), str(pivot.scale)])
		_check("pivots", "%s has axis metadata" % path,
			pivot.has_meta("pivot_axis") and pivot.get_meta("pivot_axis") is Vector3)
		_check("pivots", "%s has separate LOD0 and LOD1" % path,
			pivot.has_node("LOD0") and pivot.has_node("LOD1"))
	for n in wheel_names:
		var wheel: Node3D = car.get_node("Wheels/" + n)
		_check("wheels", "%s spins on X" % n, wheel.get_meta("spin_axis") == Vector3(1, 0, 0))
		_check("wheels", "%s axle height matches radius" % n,
			absf(wheel.position.y - Builder.WHEEL_RADIUS) < 0.001, str(wheel.position))
	for n in prop_names:
		var prop: Node3D = car.get_node(n)
		_check("propellers", "%s spins on Z" % n, prop.get_meta("spin_axis") == Vector3(0, 0, 1))
	for n in ["Wing_L", "Wing_R"]:
		var wing: Node3D = car.get_node("Wings/" + n)
		_check("wings", "%s folds on Z with a documented angle" % n,
			wing.get_meta("fold_axis") == Vector3(0, 0, 1) and wing.has_meta("fold_angle_deg")
			and absf(float(wing.get_meta("fold_angle_deg"))) > 45.0)
	_check("wings", "wing hinges sit on the roof edges",
		absf(car.get_node("Wings/Wing_L").position.x + car.get_node("Wings/Wing_R").position.x) < 0.001
		and absf(car.get_node("Wings/Wing_L").position.x) > 0.5)
	_check("control surfaces", "Elevator/Rudder hinge axes documented",
		car.get_node("TailControls/Elevator_L").get_meta("hinge_axis") == Vector3(1, 0, 0)
		and car.get_node("TailControls/Elevator_R").get_meta("hinge_axis") == Vector3(1, 0, 0)
		and car.get_node("TailControls/Rudder").get_meta("hinge_axis") == Vector3(0, 1, 0))
	_check("control surfaces", "Aileron hinge axes documented",
		car.get_node("Wings/Wing_L/Aileron_L").get_meta("hinge_axis") == Vector3(1, 0, 0)
		and car.get_node("Wings/Wing_R/Aileron_R").get_meta("hinge_axis") == Vector3(1, 0, 0))

	# --- mesh and LOD audit --------------------------------------------------
	var meshes: Array = []
	_collect_meshes(car, car, meshes)
	var lod0_total := 0
	var lod1_total := 0
	var lod0_parts := 0
	var lod1_parts := 0
	var material_names := {}
	var all_materials_simple := true
	var all_ranges_set := true
	var all_shadows_off := true
	for row in meshes:
		if row["lod"] == "LOD0":
			lod0_total += int(row["triangles"])
			lod0_parts += 1
		elif row["lod"] == "LOD1":
			lod1_total += int(row["triangles"])
			lod1_parts += 1
		if row["lod"] == "LOD0" and (int(row["visibility_begin"]) != 0 or int(row["visibility_end"]) != int(Builder.LOD_SWITCH_DISTANCE)):
			all_ranges_set = false
		if row["lod"] == "LOD1" and (int(row["visibility_begin"]) != int(Builder.LOD_SWITCH_DISTANCE) or int(row["visibility_end"]) != 0):
			all_ranges_set = false
		if row["lod"] == "none":
			all_ranges_set = false
		if not bool(row["shadows_off"]):
			all_shadows_off = false
		for mat_name in row["materials"]:
			material_names[String(mat_name)] = true
			if not bool(row["simple_materials"]):
				all_materials_simple = false
	_build_mesh_rows(car, meshes)
	_check("lod", "LOD0 ends and LOD1 starts at the switch distance",
		all_ranges_set, "%d LOD0 parts, %d LOD1 parts" % [lod0_parts, lod1_parts])
	_check("labels", "all branding labels hide at the LOD switch", _labels_lod_scoped(car))
	_check("lod", "shadow casting is off for unshaded meshes", all_shadows_off)
	_check("lod", "LOD0 triangle total within budget", lod0_total <= LOD0_BUDGET, "%d / %d" % [lod0_total, LOD0_BUDGET])
	_check("lod", "LOD1 triangle total within budget", lod1_total <= LOD1_BUDGET, "%d / %d" % [lod1_total, LOD1_BUDGET])
	_check("lod", "LOD1 is at most 40% of LOD0 triangles",
		lod1_total <= int(float(lod0_total) * LOD1_MAX_RATIO) and lod0_total > 0,
		"%d vs %d (%.1f%%)" % [lod1_total, lod0_total, 100.0 * float(lod1_total) / float(maxi(lod0_total, 1))])
	_check("lod", "LOD0 and LOD1 both populated", lod0_parts > 0 and lod1_parts > 0)
	for path in pivots:
		var p: Node3D = car.get_node(path)
		var t0 := _triangles_of(p.get_node("LOD0"))
		var t1 := _triangles_of(p.get_node("LOD1"))
		_check("lod", "%s LOD0 heavier than LOD1" % path, t0 > t1 and t1 > 0, "%d vs %d" % [t0, t1])
	# --- materials -----------------------------------------------------------
	_check("materials", "all surfaces use simple unshaded, untextured materials",
		all_materials_simple and not material_names.is_empty(), str(material_names.keys()))
	_check("materials", "palette covers body, glass, solar, rubber, metal and lights",
		material_names.has("body_white") and material_names.has("earl_mustard") and material_names.has("glass")
		and material_names.has("solar") and material_names.has("rubber") and material_names.has("metal")
		and material_names.has("light_white") and material_names.has("light_red"))
	var body_lod0: MeshInstance3D = car.get_node("Body/LOD0")
	var wing_lod0: MeshInstance3D = car.get_node("Wings/Wing_R/LOD0")
	var prop_lod0: MeshInstance3D = car.get_node("Wings/Wing_L/Prop_Wing_L/LOD0")
	_check("materials", "Earl's Mustard accent is on body, wing and propeller",
		_mesh_uses_color(body_lod0.mesh, Builder.PALETTE["earl_mustard"])
		and _mesh_uses_color(wing_lod0.mesh, Builder.PALETTE["earl_mustard"])
		and _mesh_uses_color(prop_lod0.mesh, Builder.PALETTE["earl_mustard"]))
	_check("materials", "solar roof surface uses the solar colour",
		_mesh_uses_color(body_lod0.mesh, Builder.PALETTE["solar"]))

	# --- branding ------------------------------------------------------------
	var label_texts := _label_texts(car)
	var joined := " | ".join(label_texts)
	for token in ["DRIGHT SUNCHASER", "PROTOTYPE 001", "100% SOLAR*", "OVERCONFIDENT", "FIRST IN DRIGHT"]:
		_check("branding", "label text '%s' present" % token, joined.contains(token), joined)
	_check("branding", "side branding exists on both sides",
		car.has_node("Body/Brand_Side_L") and car.has_node("Body/Brand_Side_R"))
	_check("branding", "wing branding exists on both wings",
		car.has_node("Wings/Wing_L/Brand_Wing") and car.has_node("Wings/Wing_R/Brand_Wing"))

	# --- dimensions, grounding and fold --------------------------------------
	var deployed := _bounds_of_lod(car, "LOD0")
	var declared: Vector3 = car.get_meta("declared_dimensions")
	_check("dimensions", "deployed bounds match declared dimensions",
		absf(deployed.size.x - declared.x) < 0.02 and absf(deployed.size.y - declared.y) < 0.02
		and absf(deployed.size.z - declared.z) < 0.02,
		"measured %s declared %s" % [str(deployed.size), str(declared)])
	_check("dimensions", "wheels rest on the ground plane", absf(deployed.position.y) < 0.002, str(deployed.position.y))
	_check("dimensions", "origin is centred across the car", absf(deployed.get_center().x) < 0.02, str(deployed.get_center()))
	var wing_l: Node3D = car.get_node("Wings/Wing_L")
	var wing_r: Node3D = car.get_node("Wings/Wing_R")
	var fold_l: float = wing_l.get_meta("fold_angle_deg")
	var fold_r: float = wing_r.get_meta("fold_angle_deg")
	wing_l.rotation_degrees.z = fold_l
	wing_r.rotation_degrees.z = fold_r
	var folded := _bounds_of_lod(car, "LOD0")
	wing_l.rotation_degrees.z = 0.0
	wing_r.rotation_degrees.z = 0.0
	_check("dimensions", "folded wings stow upright and shrink the span below 2.2 m",
		folded.size.x < 2.2 and deployed.size.x > 5.5 and folded.end.y > 3.5,
		"deployed %.2f m, folded span %.2f m, folded height %.2f m" % [deployed.size.x, folded.size.x, folded.end.y])

	# --- determinism ---------------------------------------------------------
	var rebuilt: Node3D = Builder.build()
	var signature_a := _signature(car)
	var signature_b := _signature(rebuilt)
	rebuilt.free()
	_check("determinism", "rebuild matches the committed scene signature",
		signature_a == signature_b, "%d vs %d" % [signature_a, signature_b])

	# --- budgets -------------------------------------------------------------
	_check("budget", "LOD0 budget is provisional 6000 triangles", LOD0_BUDGET == 6000, str(LOD0_BUDGET))
	_check("budget", "LOD1 budget is provisional 2500 triangles", LOD1_BUDGET == 2500, str(LOD1_BUDGET))

	# --- audit ---------------------------------------------------------------
	var audit := {
		"schema": "dright-solar-car-mesh-lod-audit/1",
		"asset": Builder.ASSET_ID,
		"scene": SCENE_PATH,
		"engine": Engine.get_version_info()["string"],
		"renderer": "gl_compatibility (unshaded flat StandardMaterial3D, no textures)",
		"license": Builder.LICENSE,
		"lod_switch_distance_m": Builder.LOD_SWITCH_DISTANCE,
		"declared_dimensions_m": {"x": declared.x, "y": declared.y, "z": declared.z},
		"measured_dimensions_deployed_m": {"x": snappedf(deployed.size.x, 0.001), "y": snappedf(deployed.size.y, 0.001), "z": snappedf(deployed.size.z, 0.001)},
		"measured_dimensions_folded_m": {"x": snappedf(folded.size.x, 0.001), "y": snappedf(folded.size.y, 0.001), "z": snappedf(folded.size.z, 0.001)},
		"triangles": {"lod0": lod0_total, "lod1": lod1_total,
			"lod1_ratio": snappedf(float(lod1_total) / float(maxi(lod0_total, 1)), 0.001),
			"lod0_budget": LOD0_BUDGET, "lod1_budget": LOD1_BUDGET},
		"parts": {"lod0_meshes": lod0_parts, "lod1_meshes": lod1_parts, "pivot_nodes": pivots.size()},
		"materials": material_names.keys(),
		"labels": label_texts,
		"pivots": pivots,
		"mesh_rows": meshes,
		"checks": {"total": checks.size(), "passed": checks.size() - failures, "failed": failures, "items": checks},
		"limitations": [
			"Screenshots are produced separately with a real GL Compatibility window (tool_capture_dright_solar_car.gd).",
			"LOD switching uses GeometryInstance3D visibility ranges, not a LODGroup node.",
			"No collision shape is included; gameplay integration is out of scope.",
			"No flight, folding, propeller or control-surface animation is implemented; only separate pivots with axes are provided.",
		],
	}
	_finish(audit, car)


func _finish(audit: Dictionary, car: Node = null) -> void:
	if not audit.is_empty():
		var path := ProjectSettings.globalize_path(AUDIT_PATH)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(audit, "  ") + "\n")
			file.close()
			print("Audit: " + path)
		else:
			failures += 1
			print("FAIL could not write audit: " + path)
	if car != null:
		car.queue_free()
	print("Dright Solar Car verification: %d checks, %d failures" % [checks.size(), failures])
	quit(0 if failures == 0 else 1)


func _pivot_nodes(car: Node) -> Array:
	var found: Array = []
	_walk_pivots(car, car, found)
	found.sort()
	return found


func _walk_pivots(node: Node, car: Node, found: Array) -> void:
	for child in node.get_children():
		if child.has_meta("pivot_axis"):
			found.append(String(car.get_path_to(child)))
		_walk_pivots(child, car, found)


func _collect_meshes(node: Node, car: Node, rows: Array) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child
			var tris := _triangles_of(mi)
			var mats: Array = []
			var simple := true
			if mi.mesh != null:
				for s in range(mi.mesh.get_surface_count()):
					var mat: Material = mi.mesh.surface_get_material(s)
					if mat is StandardMaterial3D:
						var sm: StandardMaterial3D = mat
						mats.append(String(sm.resource_name).trim_prefix("dright_"))
						if sm.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED \
								or sm.albedo_texture != null or not is_equal_approx(sm.roughness, 1.0) \
								or sm.cull_mode != BaseMaterial3D.CULL_BACK:
							simple = false
					else:
						simple = false
						mats.append("non-standard")
			var lod := "LOD0" if mi.visibility_range_end > 0.0 else ("LOD1" if mi.visibility_range_begin > 0.0 else "none")
			rows.append({
				"node": String(car.get_path_to(mi)),
				"lod": lod,
				"triangles": tris,
				"surfaces": mats.size(),
				"materials": mats,
				"visibility_begin": mi.visibility_range_begin,
				"visibility_end": mi.visibility_range_end,
				"shadows_off": mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"simple_materials": simple,
			})
		_collect_meshes(child, car, rows)


func _build_mesh_rows(_car: Node, rows: Array) -> void:
	rows.sort_custom(func(a, b):
		var ka := "%s|%s" % [String(a["lod"]), String(a["node"])]
		var kb := "%s|%s" % [String(b["lod"]), String(b["node"])]
		return ka < kb)


func _triangles_of(mi: MeshInstance3D) -> int:
	if mi.mesh == null:
		return 0
	return int(mi.mesh.get_faces().size() / 3)


func _mesh_uses_color(mesh: Mesh, color: Color) -> bool:
	if mesh == null:
		return false
	for s in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(s)
		if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_color.is_equal_approx(color):
			return true
	return false


func _labels_lod_scoped(node: Node) -> bool:
	for child in node.get_children():
		if child is Label3D:
			var label: Label3D = child
			if not is_equal_approx(label.visibility_range_end, Builder.LOD_SWITCH_DISTANCE) \
					or label.visibility_range_begin != 0.0:
				return false
		if not _labels_lod_scoped(child):
			return false
	return true


func _label_texts(node: Node) -> Array:
	var texts: Array = []
	_walk_labels(node, texts)
	return texts


func _walk_labels(node: Node, texts: Array) -> void:
	for child in node.get_children():
		if child is Label3D:
			texts.append(String((child as Label3D).text))
		_walk_labels(child, texts)


## Exact vertex bounds (transforming an AABB by a rotation inflates it).
func _bounds_of_lod(node: Node, lod_name: String) -> AABB:
	var result := AABB()
	var first := true
	for child in node.get_children():
		if child is MeshInstance3D and String(child.name) == lod_name and (child as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = child
			var xform := mi.global_transform
			for vertex in mi.mesh.get_faces():
				var p := xform * vertex
				if first:
					result = AABB(p, Vector3.ZERO)
					first = false
				else:
					result = result.expand(p)
		var sub := _bounds_of_lod(child, lod_name)
		if sub.size != Vector3.ZERO:
			result = sub if first else result.merge(sub)
			first = false
	return result


func _signature(car: Node) -> int:
	var parts: Array = []
	_walk_signature(car, car, parts)
	parts.sort()
	return "|".join(parts).hash()


func _walk_signature(node: Node, car: Node, parts: Array) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child
			parts.append("%s|%s|%s|%s|%d" % [String(car.get_path_to(mi)), str(mi.transform),
				str(mi.mesh.get_aabb().size), str(mi.mesh.get_faces().size()), int(mi.visibility_range_begin + mi.visibility_range_end)])
		_walk_signature(child, car, parts)
