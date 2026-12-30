extends SceneTree
## In-engine gate for the Church Hill autumn kit: real AABBs, ground contact,
## metre dimensions, porch tiling, canopy clearance and the review placement.
## Writes a JSON report to RVA_AUTUMN_REPORT and exits non-zero on a failure.

const KIT := "res://assets/church_hill_autumn_kit/"
const EPSILON := 0.002

var checks: Array = []
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(name: String, ok: bool, detail: String) -> void:
	checks.append({"check": name, "ok": ok, "detail": detail})
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + name + ": " + detail)


func measure(scene_name: String) -> Dictionary:
	var packed: PackedScene = load(KIT + scene_name) as PackedScene
	if packed == null:
		return {}
	var node: Node3D = packed.instantiate() as Node3D
	root.add_child(node)
	var result := {"node": node, "bounds": bounds_of(node), "groups": {}}
	for child in node.get_children():
		if child is Node3D and child.get_child_count() > 0:
			result.groups[child.name] = bounds_of(child)
	return result


func bounds_of(node: Node) -> AABB:
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	var found := false
	for entry in node.find_children("*", "MeshInstance3D", true, false):
		var item := entry as MeshInstance3D
		if item.mesh == null:
			continue
		var local := item.get_aabb()
		for index in range(8):
			var point := local.position + Vector3(
				local.size.x * float(index & 1), local.size.y * float((index >> 1) & 1),
				local.size.z * float((index >> 2) & 1))
			var placed := item.global_transform * point
			low = low.min(placed)
			high = high.max(placed)
		found = true
	return AABB(low, high - low) if found else AABB()


func near(value: float, expected: float, tolerance: float) -> bool:
	return absf(value - expected) <= tolerance


func pose_margin(camera: Camera3D, box: AABB) -> float:
	## Smallest normalised margin of an AABB's corners: 1 at the centre, 0 at the edge.
	var size := camera.get_viewport().get_visible_rect().size
	var best := 1.0
	for index in range(8):
		var point := box.position + Vector3(box.size.x * float(index & 1),
			box.size.y * float((index >> 1) & 1), box.size.z * float((index >> 2) & 1))
		if camera.is_position_behind(point):
			return -1.0
		var screen := camera.unproject_position(point)
		var margin := minf(minf(screen.x, size.x - screen.x), minf(screen.y, size.y - screen.y))
		best = minf(best, margin / (size.y * 0.5))
	return best


func report_size(label: String, box: AABB, expected: Vector3, tolerance: float) -> void:
	var actual := box.size
	check(label + "-size", near(actual.x, expected.x, tolerance) and near(actual.y, expected.y, tolerance)
		and near(actual.z, expected.z, tolerance),
		"expected %s m, measured %s m" % [expected, actual])


func group_box(scene: Dictionary, group: String) -> AABB:
	if not scene.has("groups") or not scene.groups.has(group):
		check("group-" + group, false, "missing group " + group)
		return AABB()
	return scene.groups[group]


func run() -> void:
	root.size = Vector2i(1600, 900)
	var bench := measure("bench_slatted.tscn")
	check("bench-loads", not bench.is_empty(), "bench_slatted.tscn instantiates")
	if not bench.is_empty():
		var box: AABB = bench.bounds
		check("bench-grade", absf(box.position.y) <= EPSILON, "feet on grade, min y %.4f m" % box.position.y)
		report_size("bench", box, Vector3(1.84, 0.92, 0.65), 0.03)
		check("bench-origin", absf(box.get_center().x) <= 0.01 and absf(box.get_center().z) <= 0.02,
			"footprint centred on the origin (%.3f, %.3f)" % [box.get_center().x, box.get_center().z])
		var seat := group_box(bench, "Seat")
		check("bench-seat-height", near(seat.end.y, 0.50, 0.01), "seat top %.3f m" % seat.end.y)
		var back := group_box(bench, "Back")
		check("bench-back-height", near(back.end.y, 0.92, 0.03), "back top %.3f m" % back.end.y)
		bench.node.free()

	var lantern := measure("lantern_iron.tscn")
	check("lantern-loads", not lantern.is_empty(), "lantern_iron.tscn instantiates")
	if not lantern.is_empty():
		var box: AABB = lantern.bounds
		check("lantern-grade", absf(box.position.y) <= EPSILON, "post on grade, min y %.4f m" % box.position.y)
		report_size("lantern", box, Vector3(0.55, 3.43, 0.55), 0.03)
		check("lantern-origin", absf(box.get_center().x) <= 0.01 and absf(box.get_center().z) <= 0.01,
			"post centred on the origin (%.3f, %.3f)" % [box.get_center().x, box.get_center().z])
		var head := group_box(lantern, "Head")
		check("lantern-head-clearance", head.position.y >= 2.30 and head.end.y <= 3.10,
			"lantern head spans %.2f to %.2f m" % [head.position.y, head.end.y])
		lantern.node.free()

	var trunk := measure("tree_street_mature_trunk.tscn")
	check("tree-trunk-loads", not trunk.is_empty(), "tree_street_mature_trunk.tscn instantiates")
	if not trunk.is_empty():
		var box: AABB = trunk.bounds
		check("tree-trunk-grade", absf(box.position.y) <= EPSILON, "trunk on grade, min y %.4f m" % box.position.y)
		var limb := group_box(trunk, "Limbs")
		check("tree-branching-start", limb.position.y >= 3.10,
			"the lowest limb leaves the trunk at %.2f m" % limb.position.y)
		check("tree-trunk-height", box.end.y >= 5.40, "limb tips reach %.2f m" % box.end.y)
		var core := group_box(trunk, "Trunk")
		check("tree-trunk-origin", absf(core.get_center().x) <= 0.05
			and absf(core.get_center().z) <= 0.05,
			"root flare and taper centred at (%.3f, %.3f) m" % [core.get_center().x,
				core.get_center().z])
		trunk.node.free()

	var variants := {}
	for variant in ["tree_street_mature_ochre.tscn", "tree_street_mature_amber.tscn"]:
		var tree := measure(variant)
		check(variant + "-loads", not tree.is_empty(), variant + " instantiates")
		if tree.is_empty():
			continue
		var box: AABB = tree.bounds
		var canopy := group_box(tree, "Canopy")
		check(variant + "-clearance", canopy.position.y >= 2.40,
			"foliage clears %.2f m above the street" % canopy.position.y)
		check(variant + "-height", box.end.y >= 7.60 and box.end.y <= 9.00,
			"tree reaches %.2f m" % box.end.y)
		check(variant + "-canopy-width", canopy.size.x >= 7.00 and canopy.size.x <= 10.60,
			"canopy spans %.2f m" % canopy.size.x)
		check(variant + "-ground", absf(box.position.y) <= EPSILON,
			"the shared trunk stands on grade, min y %.4f m" % box.position.y)
		var materials := {}
		for entry in tree.node.find_children("*", "MeshInstance3D", true, false):
			var item := entry as MeshInstance3D
			if item.material_override != null and item.material_override.resource_path.begins_with(
					KIT + "materials/leaf_"):
				materials[item.material_override.resource_path.get_file().get_basename()] = true
		variants[variant] = {"materials": materials, "width": canopy.size.x,
			"anchor": box.get_center()}
		tree.node.free()
	if variants.size() == 2:
		var ochre: Dictionary = variants["tree_street_mature_ochre.tscn"]
		var amber: Dictionary = variants["tree_street_mature_amber.tscn"]
		var ochre_names: Array = ochre.materials.keys()
		var amber_names: Array = amber.materials.keys()
		var differ: bool = (ochre_names.size() == 2 and "leaf_ochre" in ochre_names
			and "leaf_rust" in ochre_names and amber_names.size() == 2
			and "leaf_gold" in amber_names and "leaf_olive" in amber_names)
		check("tree-variants-differ", differ,
			"variant A uses %s, variant B uses %s" % [ochre_names, amber_names])
		check("tree-variants-aligned", absf(ochre.width - amber.width) <= 0.60,
			"canopy widths %.2f m and %.2f m" % [ochre.width, amber.width])

	var porch := measure("porch_rowhouse.tscn")
	check("porch-loads", not porch.is_empty(), "porch_rowhouse.tscn instantiates")
	if not porch.is_empty():
		var box: AABB = porch.bounds
		check("porch-grade", absf(box.position.y) <= EPSILON, "foundation on grade, min y %.4f m" % box.position.y)
		check("porch-module-width", near(box.size.x, 4.20, 0.02), "module is %.3f m wide" % box.size.x)
		check("porch-origin", absf(box.position.x) <= 0.005 and absf(box.end.x - 4.20) <= 0.005
			and absf(box.end.z - 0.96) <= 0.03,
			"front-left origin, span x %.3f to %.3f m, steps end at z %.3f m"
				% [box.position.x, box.end.x, box.end.z])
		var deck := group_box(porch, "Deck")
		check("porch-deck-height", near(deck.end.y, 0.50, 0.01), "deck top %.3f m" % deck.end.y)
		var roof := group_box(porch, "Roof")
		check("porch-headroom", roof.position.y - deck.end.y >= 2.40,
			"%.2f m of headroom above the deck" % (roof.position.y - deck.end.y))
		var steps := 0
		for entry in porch.node.find_children("Tread_*", "MeshInstance3D", true, false):
			steps += 1
		check("porch-steps", steps == 3, "%d brick steps" % steps)
		var rails := group_box(porch, "Rails")
		check("porch-rail-height", near(rails.end.y, 1.20, 0.02), "rail top %.3f m" % rails.end.y)
		porch.node.free()

	var figure := measure("scale_reference_person_1m8.tscn")
	check("figure-loads", not figure.is_empty(), "scale_reference_person_1m8.tscn instantiates")
	if not figure.is_empty():
		var box: AABB = figure.bounds
		check("figure-grade", absf(box.position.y) <= EPSILON, "boots on grade, min y %.4f m" % box.position.y)
		check("figure-height", near(box.end.y, 1.80, 0.01), "reference is %.3f m tall" % box.end.y)
		figure.node.free()

	var review_scene: PackedScene = load(KIT + "church_hill_autumn_review.tscn") as PackedScene
	check("review-loads", review_scene != null, "church_hill_autumn_review.tscn loads")
	if review_scene != null:
		var review: Node3D = review_scene.instantiate() as Node3D
		root.add_child(review)
		var kit_names := ["Bench", "Lantern", "PilotReference", "PorchWest", "PorchEast",
			"StreetTreeOchre", "StreetTreeAmber"]
		var placed := {}
		for name in kit_names:
			var item := review.get_node_or_null(name) as Node3D
			if item == null:
				check("review-" + name, false, "review scene is missing " + name)
				continue
			var box := bounds_of(item)
			placed[name] = box
			check("review-%s-grade" % name, absf(box.position.y) <= EPSILON,
				"%s feet at y %.4f m" % [name, box.position.y])
		check("review-kit-count", placed.size() == kit_names.size(),
			"%d of %d kit pieces placed" % [placed.size(), kit_names.size()])
		if placed.has("Bench") and placed.has("Lantern") and placed.has("PilotReference"):
			var bench_box: AABB = placed.Bench
			var lamp_box: AABB = placed.Lantern
			var pilot_box: AABB = placed.PilotReference
			check("review-sidewalk", bench_box.position.z >= -2.60 and lamp_box.end.z <= 0.90
				and pilot_box.position.z >= -2.60 and pilot_box.end.z <= 0.90,
				"bench, lantern and reference stand on the sidewalk")
			var spacing := Vector2(lamp_box.get_center().x - bench_box.get_center().x,
				lamp_box.get_center().z - bench_box.get_center().z).length()
			check("review-lantern-beside-bench", spacing >= 1.8 and spacing <= 2.8,
				"lantern stands %.2f m from the bench on plan" % spacing)
			check("review-bench-scale", pilot_box.end.y - pilot_box.position.y >= 1.78
				and bench_box.end.y <= (pilot_box.end.y - pilot_box.position.y) * 0.55,
				"bench back (%.2f m) sits below waist height on a %.2f m figure"
					% [bench_box.end.y, pilot_box.end.y - pilot_box.position.y])
		if placed.has("PorchWest") and placed.has("PorchEast"):
			var west: AABB = placed.PorchWest
			var east: AABB = placed.PorchEast
			check("review-porch-tiling", near(east.position.x, west.end.x, 0.02)
				and near(east.size.x, west.size.x, 0.005),
				"module walls abut at x %.3f m, both %.3f m wide" % [east.position.x, east.size.x])
			check("review-porch-steps-land", west.end.z >= -2.60 and east.end.z >= -2.60,
				"steps reach the sidewalk at z %.3f m" % maxf(west.end.z, east.end.z))
		if placed.has("StreetTreeOchre") and placed.has("StreetTreeAmber"):
			var ochre := review.get_node("StreetTreeOchre") as Node3D
			var amber := review.get_node("StreetTreeAmber") as Node3D
			check("review-trees-on-lawn", ochre.position.z <= -2.60 and amber.position.z <= -2.60,
				"both trunks stand behind the sidewalk at z %.2f and %.2f m" % [ochre.position.z,
					amber.position.z])
			check("review-trees-apart", placed.StreetTreeOchre.position.x - placed.StreetTreeAmber.end.x > 1.0,
				"the two autumn variants frame the row without touching")
		var camera := review.get_node_or_null("ReviewCamera") as Camera3D
		check("review-camera", camera != null and camera.fov >= 40.0,
			"review camera %.1f deg" % (camera.fov if camera != null else 0.0))
		var poses := {}
		var views_text := FileAccess.get_file_as_string(KIT + "review_views.json")
		if not views_text.is_empty():
			for entry in JSON.parse_string(views_text):
				poses[entry.name] = entry
		var probe := Camera3D.new()
		probe.near = 0.05
		probe.far = 4000.0
		review.add_child(probe)
		var framed := {"kit_street_front": ["StreetTreeOchre", "StreetTreeAmber"],
			"kit_street_three_quarter": ["Bench", "Lantern", "PilotReference", "PorchWest",
				"PorchEast", "StreetTreeOchre", "StreetTreeAmber"],
			"kit_porch_elevation": ["Bench", "PilotReference", "PorchWest", "PorchEast"],
			"kit_ground_contact": ["PilotReference"]}
		for view_name in framed:
			if not poses.has(view_name):
				check("frame-" + view_name, false, "missing pose " + view_name)
				continue
			var pose: Dictionary = poses[view_name]
			probe.fov = pose.fov
			probe.look_at_from_position(
				Vector3(pose.position[0], pose.position[1], pose.position[2]),
				Vector3(pose.target[0], pose.target[1], pose.target[2]), Vector3.UP)
			var worst := 1.0
			for piece in framed[view_name]:
				var item := review.get_node_or_null(piece) as Node3D
				if item != null:
					worst = minf(worst, pose_margin(probe, bounds_of(item)))
			check("frame-" + view_name, worst >= 0.02,
				"%s keeps its subject inside the frame (%.0f px margin)" % [view_name, worst * 450.0])
		probe.free()
		review.free()

	var scenes := {}
	for scene_name in ["bench_slatted.tscn", "lantern_iron.tscn", "tree_street_mature_trunk.tscn",
			"tree_street_mature_ochre.tscn", "tree_street_mature_amber.tscn", "porch_rowhouse.tscn",
			"scale_reference_person_1m8.tscn", "church_hill_autumn_review.tscn"]:
		var packed: PackedScene = load(KIT + scene_name) as PackedScene
		if packed == null:
			check("scene-measure-" + scene_name, false, "cannot load " + scene_name)
			continue
		var node: Node3D = packed.instantiate() as Node3D
		root.add_child(node)
		var box := bounds_of(node)
		node.free()
		scenes[scene_name] = {
			"size": [snappedf(box.size.x, 0.001), snappedf(box.size.y, 0.001),
				snappedf(box.size.z, 0.001)],
			"position": [snappedf(box.position.x, 0.001), snappedf(box.position.y, 0.001),
				snappedf(box.position.z, 0.001)]}
	check("scene-measures", scenes.size() == 8, "measured %d scenes for the manifest" % scenes.size())

	var report := {"schema": "rva-church-hill-autumn-kit/1",
		"kit": "res://assets/church_hill_autumn_kit",
		"checks": checks, "scenes": scenes,
		"summary": {"passed": checks.size() - failures, "failed": failures}}
	var path := OS.get_environment("RVA_AUTUMN_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			push_error("Cannot write " + path)
			quit(1)
			return
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("PASS: %d checks, %d failures" % [checks.size() - failures, failures])
	quit(1 if failures > 0 else 0)
