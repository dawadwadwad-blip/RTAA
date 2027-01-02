extends Node
## Streamable runtime mount for the approved Richmond street-signage kit.
## Loads the corrected pilot corridor and verified expansion chunks around
## the player, using baked live-verified ground heights. One kit node (two
## batched meshes) per resident chunk; night emissive follows DayNightCycle.

const KIT_SCRIPT := preload("res://assets/richmond_street_signage/richmond_street_signage_kit.gd")
const DAY_NIGHT := preload("res://day_night_cycle.gd")
const KIT_DIR := "res://assets/richmond_street_signage/"
const PILOT_PATH := KIT_DIR + "pilot_placements_corrected.json"
const EXPANSION_INDEX := KIT_DIR + "expansion/index.json"
const PILOT_BOUNDS := [-690.0, -180.0, 100.0, 190.0]
const LOAD_RADIUS_M := 430.0
const UNLOAD_RADIUS_M := 560.0
const MOVE_CHECK_M := 4.0

var enabled := true
var driver: Node
var stream: Node
var day_night: Node
var registry: Array[Dictionary] = []
var loaded: Dictionary = {}
var last_focus := Vector3(INF, INF, INF)
var _night_applied := -1.0
var _check_elapsed := 0.0
var _build_events: Array[Dictionary] = []
var _unload_events: Array[Dictionary] = []
var shared_hw_mat: StandardMaterial3D
var shared_face_mat: StandardMaterial3D


func setup(p_driver: Node, p_stream: Node, p_day_night: Node) -> void:
	driver = p_driver
	stream = p_stream
	day_night = p_day_night
	enabled = OS.get_environment("RVA_SIGNAGE_ENABLED") != "0"
	_load_registry()
	set_process(enabled)
	if enabled:
		_update_chunks(true)


func _load_registry() -> void:
	registry.clear()
	if ResourceLoader.exists(PILOT_PATH) or FileAccess.file_exists(PILOT_PATH):
		registry.append({"id": "pilot_corridor", "path": PILOT_PATH, "bounds": PILOT_BOUNDS})
	if FileAccess.file_exists(EXPANSION_INDEX):
		var idx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXPANSION_INDEX))
		for c: Dictionary in idx.get("chunks", []):
			var b: Array = c.bounds_xz
			registry.append({
				"id": "chunk_%d_%d" % [int(c.chunk[0]), int(c.chunk[1])],
				"path": KIT_DIR + "expansion/" + str(c.file),
				"bounds": [float(b[0]), float(b[1]), float(b[2]), float(b[3])],
			})


func _focus_xz() -> Vector3:
	if driver != null:
		if bool(driver.get("on_foot")) and driver.get("walker") != null:
			return (driver.walker as Node3D).global_position
		if driver.get("body") != null:
			return (driver.body as Node3D).global_position
	return Vector3.ZERO


func _rect_distance_xz(x: float, z: float, bounds: Array) -> float:
	var dx := maxf(maxf(float(bounds[0]) - x, 0.0), x - float(bounds[2]))
	var dz := maxf(maxf(float(bounds[1]) - z, 0.0), z - float(bounds[3]))
	return sqrt(dx * dx + dz * dz)


func _process(delta: float) -> void:
	if not enabled:
		return
	_check_elapsed += delta
	var focus := _focus_xz()
	if _check_elapsed >= 0.2 or focus.distance_to(last_focus) >= MOVE_CHECK_M:
		_check_elapsed = 0.0
		_update_chunks(false)
	_apply_night()


func _apply_night() -> void:
	var night := 0.0
	if day_night != null and bool(day_night.get("enabled")):
		night = DAY_NIGHT.darkness_factor(float(day_night.get("time_of_day")))
	if absf(night - _night_applied) < 0.002:
		return
	_night_applied = night
	for id: String in loaded:
		var kit: Node = loaded[id].node
		if kit.has_method("set_night_factor"):
			kit.set_night_factor(night)


func _update_chunks(force: bool) -> void:
	var focus := _focus_xz()
	if not force and focus.distance_to(last_focus) < 0.01 and not loaded.is_empty():
		return
	last_focus = focus
	for id: String in loaded.keys():
		var bounds: Array = loaded[id].entry.bounds
		if _rect_distance_xz(focus.x, focus.z, bounds) > UNLOAD_RADIUS_M:
			var node: Node = loaded[id].node
			if is_instance_valid(node):
				node.queue_free()
			loaded.erase(id)
			_unload_events.append({"id": id, "focus": [snappedf(focus.x, 0.1), snappedf(focus.z, 0.1)]})
	for entry: Dictionary in registry:
		if loaded.has(entry.id):
			continue
		var dist := _rect_distance_xz(focus.x, focus.z, entry.bounds)
		if dist <= LOAD_RADIUS_M:
			_build_chunk(entry, dist)
	if force:
		_apply_night()


func _load_shared_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null and not img.is_empty():
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)
	push_error("Richmond signage: failed to load texture " + path)
	return null


func _ensure_shared_materials() -> void:
	if shared_face_mat != null:
		return
	# Same approved two-material setup as the kit, shared across all chunks so
	# chunk streaming does not duplicate the 2K atlases or materials.
	shared_hw_mat = StandardMaterial3D.new()
	shared_hw_mat.albedo_texture = _load_shared_tex("res://assets/richmond_street_signage/textures/atlas_sign_hardware.png")
	shared_hw_mat.roughness = 0.48
	shared_hw_mat.metallic = 0.62
	shared_hw_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	shared_face_mat = StandardMaterial3D.new()
	shared_face_mat.albedo_texture = _load_shared_tex("res://assets/richmond_street_signage/textures/atlas_sign_faces.png")
	shared_face_mat.roughness = 0.28
	shared_face_mat.metallic = 0.08
	shared_face_mat.emission_enabled = true
	shared_face_mat.emission_texture = _load_shared_tex("res://assets/richmond_street_signage/textures/atlas_sign_faces_emissive.png")
	shared_face_mat.emission_energy_multiplier = 0.05
	shared_face_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# Approved kit quads use CCW winding; Godot's GL Compatibility renderer culls
	# them as back faces. Disable culling on the shared face material so the
	# existing double-sided face quads render correctly (no redesign, 2 draws).
	shared_face_mat.cull_mode = BaseMaterial3D.CULL_DISABLED


func _build_chunk(entry: Dictionary, dist: float) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.path))
	if data.is_empty():
		push_error("Richmond signage: could not read " + str(entry.path))
		return
	var heights := {}
	for group: String in ["street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"]:
		for item: Dictionary in data.get(group, []):
			if item.has("ground_y"):
				var key := Vector2i(int(round(float(item.pos_xz[0]) * 100.0)), int(round(float(item.pos_xz[1]) * 100.0)))
				heights[key] = float(item.ground_y)
	var height_fn := func(x: float, z: float) -> float:
		var key := Vector2i(int(round(x * 100.0)), int(round(z * 100.0)))
		return float(heights.get(key, 0.0))
	var kit: Node = KIT_SCRIPT.new()
	kit.name = "Signage_" + str(entry.id)
	add_child(kit)
	var stats: Dictionary = kit.build_from_json(entry.path, height_fn)
	_ensure_shared_materials()
	if kit.hw_mesh_node != null:
		kit.hw_mesh_node.material_override = shared_hw_mat
	if kit.face_mesh_node != null:
		kit.face_mesh_node.material_override = shared_face_mat
	kit.hw_mat = shared_hw_mat
	kit.face_mat = shared_face_mat
	loaded[entry.id] = {"entry": entry, "node": kit, "stats": stats}
	_build_events.append({
		"id": entry.id, "assemblies": int(stats.get("total_assemblies", 0)),
		"triangles": int(stats.get("total_triangles", 0)),
		"focus": [snappedf(last_focus.x, 0.1), snappedf(last_focus.z, 0.1)],
	})
	kit.set_night_factor(maxf(0.0, _night_applied))


func set_signage_visible(show: bool) -> void:
	for id: String in loaded:
		var kit: Node = loaded[id].node
		if is_instance_valid(kit):
			(kit as Node3D).visible = show


func force_load_all() -> void:
	for entry: Dictionary in registry:
		if not loaded.has(entry.id):
			_build_chunk(entry, 0.0)


func debug_state() -> Dictionary:
	var ids: Array = loaded.keys()
	ids.sort()
	var assemblies := 0
	var triangles := 0
	for id: String in loaded:
		assemblies += int(loaded[id].stats.get("total_assemblies", 0))
		triangles += int(loaded[id].stats.get("total_triangles", 0))
	return {
		"enabled": enabled,
		"loaded_chunks": ids,
		"loaded_chunk_count": ids.size(),
		"loaded_assemblies": assemblies,
		"loaded_triangles": triangles,
		"expected_draw_calls": ids.size() * 2,
		"night_factor": _night_applied,
		"builds": _build_events.duplicate(true),
		"unload_events": _unload_events.duplicate(true),
	}
