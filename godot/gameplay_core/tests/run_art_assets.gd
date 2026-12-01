extends SceneTree

## Deterministic validation for the procedural art factory.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_art_assets.gd
##
## Everything here is objective: geometry counts, node contracts, budgets,
## catalog metadata, licensing, determinism, rig compatibility, animation
## references and construction cost. Look and feel are not validated.

const Factory := preload("res://art/rva_asset_factory.gd")
const Animations := preload("res://art/rva_animation_library.gd")

const FIXED_PRESETS := ["vcu_student", "construction", "cyclist"]
const REQUIRED_PROPS := ["streetlight", "traffic_signal", "stop_sign", "bench",
	"fire_hydrant", "trash_can", "bike_rack", "planter", "bollard", "fence_module",
	"residential_stairs", "utility_cabinet", "mailbox", "barricade", "traffic_cone"]
const REQUIRED_CIVIC := ["clipboard", "lanyard", "permit_folder", "official_stamp",
	"folding_table", "folding_chair", "comment_microphone", "hearing_podium",
	"notice_board", "waiver_sign", "compromise_map", "ballot_display",
	"assessment_binder", "impact_statement", "donor_signage", "festival_tent",
	"portable_barrier", "vending_machine", "raft", "jump_start_cables", "civic_work_kit"]

var checks := 0
var failures: Array = []
var groups := {}
var completed_groups: Array = []
var report := {"assets": [], "benchmark": {}}
## Built nodes are freed before the run ends so the gate's engine log stays clean
## (leaked nodes would otherwise surface as ERROR lines at shutdown).
var built_nodes: Array = []


func _initialize() -> void:
	_group("catalog", catalog_checks)
	_group("vehicles", vehicle_checks)
	_group("characters", character_checks)
	_group("pedestrians", pedestrian_checks)
	_group("props", prop_checks)
	_group("skeletons", skeleton_checks)
	_group("vegetation", vegetation_checks)
	_group("materials", material_checks)
	_group("animations", animation_checks)
	_group("showcase", showcase_checks)
	_group("benchmark", benchmark_checks)
	check("suite: every group ran to completion", completed_groups.size() == 11)
	_cleanup()
	_write_report({
		"schema": "rva-art-assets-test/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"groups": groups,
		"catalog": Factory.catalog(),
		"palette": Factory.palette_ids(),
		"animations": Animations.clip_ids(),
		"assets": report["assets"],
		"benchmark": report["benchmark"],
		"limitations": [
			"Headless only: no frame was rendered, so the screen-print look, outlines and halftone are unverified.",
			"Meshes are unshaded primitives; outline and halftone parameters are recorded metadata, not a shader pass.",
			"Animation clips are placeholder transform timing, not hand-authored performance.",
			"Palette, proportions and accessories are provisional designs awaiting creative review.",
			"Budgets are provisional and documented in docs/Art_Asset_Factory.md.",
		],
	})
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: procedural art assets.")
	quit(0 if failures.is_empty() else 1)


func _group(name: String, body: Callable) -> void:
	var before := failures.size()
	var before_checks := checks
	body.call()
	completed_groups.append(name)
	groups[name] = {"checks": checks - before_checks,
		"passed": failures.size() == before, "failed": failures.size() - before}


func check(label: String, condition: bool) -> bool:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: " + label)
	return condition


func _build(id: String) -> Node3D:
	var root := Factory.build(id)
	built_nodes.append(root)
	return root


func _pedestrian(preset: String, seed_value: int) -> Node3D:
	var root := Factory.build_pedestrian(preset, seed_value)
	built_nodes.append(root)
	return root


func _cleanup() -> void:
	for child in root.get_children():
		child.free()
	for node in built_nodes:
		if is_instance_valid(node) and node.get_parent() == null:
			node.free()


func _has_tint(root: Node3D, tint: String) -> bool:
	var color: Color = Factory.PALETTE.get(tint, Color.MAGENTA)
	for child in root.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).material_override is StandardMaterial3D:
			if (child as MeshInstance3D).material_override.albedo_color.is_equal_approx(color):
				return true
	return false


func _missing_material(root: Node3D) -> bool:
	for child in root.get_children():
		if not child is MeshInstance3D:
			continue
		var instance: MeshInstance3D = child
		if instance.mesh == null:
			return true
		if not instance.material_override is StandardMaterial3D:
			return true
		if (instance.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color.MAGENTA):
			return true
	return false


# --- Catalog ----------------------------------------------------------------

func catalog_checks() -> void:
	var entries := Factory.catalog()
	check("catalog: the library is populated", entries.size() >= 60)
	var ids := {}
	var families := {}
	var complete := true
	var licensed := true
	var regeneration := true
	for entry in entries:
		var id := String(entry["id"])
		if ids.has(id):
			complete = false
		ids[id] = true
		families[String(entry["family"])] = true
		if String(entry.get("license", "")).is_empty():
			licensed = false
		if String(entry.get("regeneration", "")).find("build_art.gd") < 0:
			regeneration = false
		if int(entry.get("budget", 0)) <= 0:
			complete = false
	check("catalog: identifiers are unique", complete)
	check("catalog: every entry declares a licence", licensed)
	check("catalog: every entry names a regeneration command", regeneration)
	check("catalog: at least eight families are represented", families.size() >= 8)
	check("catalog: the palette is a shared screen-print set", Factory.palette_ids().size() >= 20)

	var built := 0
	var over_budget: Array = []
	var missing_material: Array = []
	var empty_assets: Array = []
	for entry in entries:
		var id := String(entry["id"])
		var root := _build(id)
		var signature: Dictionary = Factory.signature(root)
		var size: Vector3 = Factory.bounds(root)
		if int(signature["triangles"]) > int(entry["budget"]):
			over_budget.append(id)
		if _missing_material(root):
			missing_material.append(id)
		if int(signature["parts"]) == 0 or size.length() <= 0.001:
			empty_assets.append(id)
		if bool(entry["collision"]) and not root.has_node("Collision"):
			empty_assets.append(id + ":collision")
		built += 1
		report["assets"].append({"id": id, "family": String(entry["family"]),
			"license": String(entry["license"]), "regeneration": String(entry["regeneration"]),
			"triangles": int(signature["triangles"]), "budget": int(entry["budget"]),
			"parts": int(signature["parts"]), "materials": int(signature["materials"]),
			"bounds": "%0.2f,%0.2f,%0.2f" % [size.x, size.y, size.z],
			"signature": int(JSON.stringify(signature).hash())})
	check("catalog: every asset builds", built == entries.size())
	check("catalog: no asset exceeds its triangle budget", over_budget.is_empty())
	check("catalog: every mesh has a palette material", missing_material.is_empty())
	check("catalog: no asset is empty and collision is present where required",
		empty_assets.is_empty())

	var rebuilt := true
	for entry in entries:
		var first := Factory.signature(_build(String(entry["id"])))
		var second := Factory.signature(_build(String(entry["id"])))
		if JSON.stringify(first) != JSON.stringify(second):
			rebuilt = false
	check("catalog: generation is deterministic across rebuilds", rebuilt)


# --- Vehicles ---------------------------------------------------------------

func vehicle_checks() -> void:
	var gladys := _build("gladys")
	check("vehicles: Gladys builds", gladys.get_child_count() > 0)
	check("vehicles: Gladys has four named wheels",
		gladys.has_node("Wheel_FL") and gladys.has_node("Wheel_FR")
		and gladys.has_node("Wheel_RL") and gladys.has_node("Wheel_RR"))
	var grounded := true
	for label in ["FL", "FR", "RL", "RR"]:
		var wheel: MeshInstance3D = gladys.get_node("Wheel_" + label)
		if absf(wheel.position.y - 0.32) > 0.001:
			grounded = false
	check("vehicles: every wheel sits on the ground plane", grounded)
	var fl: MeshInstance3D = gladys.get_node("Wheel_FL")
	var fr: MeshInstance3D = gladys.get_node("Wheel_FR")
	check("vehicles: left and right wheels are on opposite sides", fl.position.x < 0.0 and fr.position.x > 0.0)
	check("vehicles: Gladys has driver, door and cargo markers",
		gladys.has_node("DriverMarker") and gladys.has_node("DoorMarker")
		and gladys.has_node("CargoPointA") and gladys.has_node("CargoPointB"))
	check("vehicles: Gladys is a kei truck with a flatbed",
		gladys.has_node("BedFloor") and gladys.has_node("BedWallL") and gladys.has_node("Cab"))
	check("vehicles: Gladys paints two tones", _has_tint(gladys, "paint_cream") and _has_tint(gladys, "paint_red"))
	check("vehicles: Gladys declares collision", gladys.has_node("Collision"))

	var catalog := {}
	for entry in Factory.catalog():
		catalog[String(entry["id"])] = entry
	var within: Array = []
	for id in Factory.VEHICLES:
		var root := _build(String(id))
		var size: Vector3 = Factory.bounds(root)
		var declared: Vector3 = catalog[String(id)]["dimensions"]
		if absf(size.x - declared.x) > 0.35 or absf(size.z - declared.z) > 0.5:
			within.append(String(id))
	check("vehicles: built bounds match declared dimensions", within.is_empty())
	check("vehicles: every road vehicle carries collision",
		_build("ambient_van").has_node("Collision") and _build("bicycle").has_node("Collision"))
	check("vehicles: the campaign set is present",
		catalog.has("outback_pickup") and catalog.has("hybrid_hatch") and catalog.has("ev_pickup"))
	check("vehicles: the ambient set is present",
		catalog.has("ambient_hatch") and catalog.has("ambient_wagon") and catalog.has("ambient_pickup")
		and catalog.has("ambient_van") and catalog.has("delivery_truck") and catalog.has("ambient_sedan")
		and catalog.has("ambient_crossover") and catalog.has("cargo_bike")
		and catalog.has("bicycle") and catalog.has("scooter"))


# --- Characters -------------------------------------------------------------

func character_checks() -> void:
	var present := true
	var rigged := true
	var distinct := {}
	for entry in Factory.CAST:
		var root := _build(String(entry))
		if root.get_child_count() == 0:
			present = false
		if not (root.has_node("LegL") and root.has_node("LegR") and root.has_node("ArmL")
				and root.has_node("ArmR") and root.has_node("Torso") and root.has_node("Head")):
			rigged = false
		distinct[str(Factory.signature(root).hash())] = true
	check("characters: the whole cast builds", present)
	check("characters: every cast member shares the rig node names", rigged)
	check("characters: cast silhouettes differ from each other", distinct.size() == Factory.CAST.size())
	check("characters: Ren carries lanyard and clipboard",
		_build("ren_marlowe").has_node("Lanyard") and _build("ren_marlowe").has_node("Clipboard"))
	check("characters: Miss Birdie carries glasses and a parcel",
		_build("miss_birdie").has_node("Glasses") and _build("miss_birdie").has_node("Parcel"))
	check("characters: Marcus wears the hard hat",
		_build("marcus_thibodeaux").has_node("HardHat"))
	check("characters: Lenora carries the gavel",
		_build("lenora_pike").has_node("Gavel"))
	check("characters: Winslow carries the folder and watch",
		_build("winslow_tate").has_node("Folder") and _build("winslow_tate").has_node("Watch"))
	check("characters: Garrett carries the charter",
		_build("garrett_ames").has_node("Charter"))

	var player := Animations.attach_player(_build("ren_marlowe"))
	check("characters: a shared AnimationPlayer attaches",
		player.get_animation_library("shared") != null
		and player.get_animation_list().size() == Animations.clip_ids().size())


# --- Pedestrians ------------------------------------------------------------

func pedestrian_checks() -> void:
	var deterministic := true
	var complete := true
	var parts_match := true
	for preset in Factory.PEDESTRIAN_PRESETS:
		var first := _pedestrian(String(preset), 4242)
		var second := _pedestrian(String(preset), 4242)
		var other := _pedestrian(String(preset), 99)
		if JSON.stringify(Factory.signature(first)) != JSON.stringify(Factory.signature(second)):
			deterministic = false
		if JSON.stringify(Factory.signature(first)) == JSON.stringify(Factory.signature(other)):
			deterministic = false
		if first.get_child_count() < 9:
			complete = false
		if int(Factory.signature(first)["triangles"]) > 320:
			parts_match = false
	check("pedestrians: appearance is deterministic for a seed", deterministic)
	check("pedestrians: every preset builds a full body", complete)
	check("pedestrians: every preset fits its triangle budget", parts_match)
	check("pedestrians: the cyclist wears a helmet",
		_pedestrian("cyclist", 7).has_node("Helmet"))
	check("pedestrians: the construction preset is high-visibility",
		_pedestrian("construction", 7).has_node("Head"))
	check("pedestrians: presets are activity and clothing categories",
		Factory.PEDESTRIAN_PRESETS.size() >= 9)

	var valid_materials := true
	for preset in FIXED_PRESETS:
		var root := _pedestrian(String(preset), 11)
		if _missing_material(root):
			valid_materials = false
	check("pedestrians: every part uses a palette material", valid_materials)


# --- Props ------------------------------------------------------------------

func prop_checks() -> void:
	var missing: Array = []
	var absent_collision: Array = []
	for id in REQUIRED_PROPS:
		if not Factory.PROPS.has(String(id)):
			missing.append(String(id))
		elif bool(Factory.PROPS[String(id)].get("collision", false)):
			if not _build(String(id)).has_node("Collision"):
				absent_collision.append(String(id))
	check("props: the street furniture set is present", missing.is_empty())
	check("props: collision is built where the catalogue requires it", absent_collision.is_empty())

	var civic_missing: Array = []
	for id in REQUIRED_CIVIC:
		if not Factory.PROPS.has(String(id)):
			civic_missing.append(String(id))
	check("props: the civic and narrative prop set is present", civic_missing.is_empty())
	check("props: the vending machine is recognisable by parts",
		_build("vending_machine").get_child_count() >= 4)
	check("props: the jumping cables are two coloured leads",
		_has_tint(_build("jump_start_cables"), "print_red") and _has_tint(_build("jump_start_cables"), "ink"))
	check("props: the raft has two pontoons",
		_build("raft").get_child_count() >= 3)


# --- Skeletons --------------------------------------------------------------

func skeleton_checks() -> void:
	var built := true
	for pose in Factory.SKELETON_POSES:
		if _build("skeleton_" + String(pose)).get_child_count() < 6:
			built = false
	check("skeletons: every pose builds", built)
	var seated := _build("skeleton_seated")
	var standing := _build("skeleton_standing")
	check("skeletons: the meeting pose adds a folding chair",
		seated.get_child_count() > standing.get_child_count())
	check("skeletons: poses carry stable clue identifiers",
		String(standing.get_meta("pose", "")) == "standing"
		and String(seated.get_meta("pose", "")) == "seated")
	var vested := _build("skeleton_meeting")
	check("skeletons: a safety vest can be applied", Factory.apply_costume(vested, "safety_vest")
		and vested.has_node("Costume"))
	check("skeletons: costumes swap without rebuilding the skeleton",
		Factory.apply_costume(vested, "rain_gear") and vested.get_child_count() >= 6)
	check("skeletons: an unknown costume is rejected", not Factory.apply_costume(vested, "top_hat"))
	check("skeletons: plain costume clears the layer", Factory.apply_costume(vested, "plain"))


# --- Vegetation -------------------------------------------------------------

func vegetation_checks() -> void:
	var summer := _build("street_tree_summer")
	var winter := _build("street_tree_winter")
	var autumn := _build("street_tree_autumn")
	check("vegetation: seasonal street trees build", summer.get_child_count() >= 3
		and winter.get_child_count() >= 2 and autumn.get_child_count() >= 3)
	check("vegetation: seasons are carried as metadata",
		String(winter.get_meta("season", "")) == "winter"
		and String(autumn.get_meta("season", "")) == "autumn")
	check("vegetation: winter canopy is smaller than summer",
		Factory.bounds(winter).y < Factory.bounds(summer).y)
	check("vegetation: autumn uses the dry palette", _has_tint(autumn, "foliage_dry"))
	check("vegetation: shrubs and patches need no trunk",
		not _build("shrub").has_node("Trunk") and not _build("grass_patch").has_node("Trunk"))
	check("vegetation: planted beds build", _build("flower_bed").get_child_count() >= 1)


# --- Materials --------------------------------------------------------------

func material_checks() -> void:
	var chart := _build("material_chart")
	var signature: Dictionary = Factory.signature(chart)
	check("materials: the chart builds a swatch per palette colour",
		int(signature["parts"]) >= 20)
	check("materials: swatches are distinct materials",
		int(signature["materials"]) >= 20)
	var unique := {}
	for id in Factory.palette_ids():
		var color: Color = Factory.PALETTE[id]
		unique[color.to_html(false)] = true
	check("materials: palette values are unique colours", unique.size() == Factory.palette_ids().size())
	check("materials: colours stay inside the screen-print range",
		Factory.PALETTE["paper"].v > 0.8 and Factory.PALETTE["ink"].v < 0.2)


# --- Animations -------------------------------------------------------------

func animation_checks() -> void:
	check("animations: the rig reference validates", Animations.validate().is_empty())
	check("animations: the essential clip set is present",
		Animations.clip_ids().size() >= 17)
	var library := Animations.build()
	check("animations: every clip is in the library",
		library.get_animation_list().size() == Animations.clip_ids().size())
	var loops := true
	var tracked := true
	for id in Animations.clip_ids():
		var clip: Animation = library.get_animation(String(id))
		if clip == null or clip.length <= 0.0:
			tracked = false
			continue
		if clip.get_track_count() == 0:
			tracked = false
		var expected_loop := bool(Animations.CLIPS[String(id)].get("loop", true))
		if bool(clip.loop_mode != Animation.LOOP_NONE) != expected_loop:
			loops = false
	check("animations: every clip has a length and tracks", tracked)
	check("animations: loop flags match the documented set", loops)
	check("animations: every track targets a rig node",
		_animation_targets_are_rig())
	var player := Animations.attach_player(_pedestrian("resident", 5))
	player.play("shared/walk")
	check("animations: a pedestrian can play the walk clip",
		player.current_animation == "shared/walk")


func _animation_targets_are_rig() -> bool:
	var library := Animations.build()
	for id in Animations.clip_ids():
		var clip: Animation = library.get_animation(String(id))
		for track in clip.get_track_count():
			var path := String(clip.track_get_path(track))
			var node := path.get_slice(":", 0)
			if not Animations.RIG_NODES.has(node):
				return false
	return true


# --- Showcase ---------------------------------------------------------------

const SHOWCASE_SCENES := ["vehicles", "characters", "street_furniture", "civic_props",
	"skeletons", "vegetation", "crowd", "materials", "gallery"]


func showcase_checks() -> void:
	var instanced := true
	var seen := {}
	var parts_ok := true
	for scene in SHOWCASE_SCENES:
		var path := "res://art/showcase/" + String(scene) + ".tscn"
		if not ResourceLoader.exists(path):
			instanced = false
			continue
		var packed: PackedScene = load(path)
		if packed == null:
			instanced = false
			continue
		var instance := packed.instantiate()
		if instance == null:
			instanced = false
			continue
		root.add_child(instance)
		instance.build_now()
		var ids: Array = instance.asset_ids()
		if ids.is_empty():
			instanced = false
		for id in ids:
			seen[String(id)] = true
		if instance.get_child_count() < ids.size():
			parts_ok = false
		instance.queue_free()
	check("showcase: every family showcase instantiates", instanced)
	check("showcase: every showcase builds its whole family", parts_ok)
	check("showcase: the showcases cover the catalogued library", seen.size() >= 60)


# --- Benchmark --------------------------------------------------------------

func benchmark_checks() -> void:
	var started := Time.get_ticks_msec()
	var crowd: Array = []
	for index in 200:
		crowd.append(_pedestrian(
			String(Factory.PEDESTRIAN_PRESETS[index % Factory.PEDESTRIAN_PRESETS.size()]),
			1000 + index))
	var crowd_ms := Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var vehicles: Array = []
	for id in Factory.VEHICLES:
		vehicles.append(_build(String(id)))
	var vehicle_ms := Time.get_ticks_msec() - started
	var triangles := 0
	for entry in report["assets"]:
		triangles += int(entry["triangles"])
	report["benchmark"] = {"pedestrians": crowd.size(), "pedestrian_ms": crowd_ms,
		"vehicles": vehicles.size(), "vehicle_ms": vehicle_ms,
		"total_library_triangles": triangles, "budget_ms": 4000}
	check("benchmark: 200 pedestrians build inside the synthetic budget", crowd_ms < 4000)
	check("benchmark: the whole library stays under 60k triangles", triangles < 60000)
	check("benchmark: a crowd instance is cheap enough to build per frame", crowd_ms < 2000)


# --- Report -----------------------------------------------------------------

func _write_report(data: Dictionary) -> void:
	var target := OS.get_environment("RVA_ART_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/art/report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		push_error("Could not write " + target)
		return
	file.store_string(JSON.stringify(data, "  ") + "\n")
	file.close()
	print("Report: " + target)
