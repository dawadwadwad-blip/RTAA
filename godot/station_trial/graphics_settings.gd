extends RefCounted
const HitchProbe := preload("res://tools/hitch_probe.gd")
## Story-independent graphics settings manager for RVA: The Pilot.
## Exposes only settings that demonstrably work in Godot 4.7.2 GL Compatibility:
## - 3D render scale (Viewport.scaling_3d_scale; 2D HUD/UI stay native)
## - Sun shadows (DirectionalLight3D enable, split mode, max distance, atlas size)
## - Distant decorative detail (Viewport.mesh_lod_threshold + non-essential prop visibility_range_end)
## - Foliage draw distance (trees/street maples/canopy visibility_range_end)
## - Traffic density (ambient_traffic.gd set_density)
##
## Guarantees:
## - Zero story, campaign, or animation dependencies.
## - Never removes or modifies road, terrain, building, or any CollisionShape3D/StaticBody3D.
## - Stores original authored visibility ranges once so switching presets is lossless and reversible.
## - Applies live at runtime with no city rebake required.

const DEFAULT_CONFIG_PATH := "user://graphics_settings.cfg"
const SECTION := "graphics"
const FORMAT_VERSION := 1

const PRESET_LOW := &"low"
const PRESET_BALANCED := &"balanced"
const PRESET_HIGH := &"high"
const PRESET_CUSTOM := &"custom"

const RECOMMENDED_ARC_140V_PRESET := PRESET_BALANCED

const SHADOW_OFF := &"off"
const SHADOW_NEAR := &"near"
const SHADOW_FULL := &"full"

const DETAIL_LOW := &"low"
const DETAIL_MEDIUM := &"medium"
const DETAIL_HIGH := &"high"

const FOLIAGE_LOW := &"low"
const FOLIAGE_MEDIUM := &"medium"
const FOLIAGE_HIGH := &"high"

const RENDER_SCALE_MIN := 0.50
const RENDER_SCALE_MAX := 1.00
const RENDER_SCALE_OPTIONS := [0.60, 0.75, 0.85, 0.90, 1.00]
const TRAFFIC_DENSITY_OPTIONS := [0.0, 0.25, 0.40, 0.60, 0.75, 1.00]

const PRESETS := {
	PRESET_LOW: {
		"label": "Low",
		"render_scale": 0.75,
		"shadows": SHADOW_OFF,
		"distant_detail": DETAIL_LOW,
		"foliage_density": FOLIAGE_LOW,
		"traffic_density": 0.40,
	},
	PRESET_BALANCED: {
		"label": "Balanced",
		"render_scale": 0.85,
		"shadows": SHADOW_NEAR,
		"distant_detail": DETAIL_MEDIUM,
		"foliage_density": FOLIAGE_MEDIUM,
		"traffic_density": 0.75,
	},
	PRESET_HIGH: {
		"label": "High",
		"render_scale": 1.00,
		"shadows": SHADOW_FULL,
		"distant_detail": DETAIL_HIGH,
		"foliage_density": FOLIAGE_HIGH,
		"traffic_density": 1.00,
	},
}

const SHADOW_MODES := {
	SHADOW_OFF: {
		"label": "Off",
		"enabled": false,
		"mode": DirectionalLight3D.SHADOW_ORTHOGONAL,
		"max_distance": 40.0,
		"atlas_size": 1024,
	},
	SHADOW_NEAR: {
		"label": "Near",
		"enabled": true,
		"mode": DirectionalLight3D.SHADOW_ORTHOGONAL,
		"max_distance": 52.0,
		"atlas_size": 1024,
	},
	SHADOW_FULL: {
		"label": "Full",
		"enabled": true,
		"mode": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"max_distance": 85.0,
		"atlas_size": 2048,
	},
}

const DETAIL_MODES := {
	DETAIL_LOW: {
		"label": "Low",
		"mesh_lod_threshold": 3.5,
		"range_multiplier": 0.55,
		"max_prop_range": 95.0,
	},
	DETAIL_MEDIUM: {
		"label": "Medium",
		"mesh_lod_threshold": 2.5,
		"range_multiplier": 1.00,
		"max_prop_range": 170.0,
	},
	DETAIL_HIGH: {
		"label": "High",
		"mesh_lod_threshold": 1.0,
		"range_multiplier": 1.00,
		"max_prop_range": 0.0, # 0 = keep authored range unchanged
	},
}

const FOLIAGE_MODES := {
	FOLIAGE_LOW: {
		"label": "Low (95 m)",
		"max_range": 95.0,
		"margin": 10.0,
	},
	FOLIAGE_MEDIUM: {
		"label": "Medium (160 m)",
		"max_range": 160.0,
		"margin": 12.0,
	},
	FOLIAGE_HIGH: {
		"label": "High (Full)",
		"max_range": 0.0, # 0 = keep authored range unchanged
		"margin": 0.0,
	},
}

# Metadata keys used to preserve exact authored visibility ranges across live toggles.
const META_ORIG_VIS_END := &"_gfx_orig_vis_end"
const META_ORIG_VIS_MARGIN := &"_gfx_orig_vis_margin"

const FOLIAGE_PATTERNS := [
	"streetmaple", "maple", "canopy", "crown", "foliage", "shrub", "bush",
	"hedge", "tree", "oak", "elm", "pine", "branch", "leaf", "leaves", "fern",
]

const DECORATIVE_PATTERNS := [
	"streetdetail", "bench", "bollard", "trash", "planter", "hydrant",
	"meter", "lamphead", "lamp", "lightpost", "signpost", "streetsign",
	"awning", "fence", "railing", "pole", "cone", "barrel", "mailbox",
]

const ESSENTIAL_PROTECTED_PATTERNS := [
	"road", "street", "terrain", "ground", "sidewalk", "curb", "bridge",
	"viaduct", "ramp", "deck", "building", "facade", "wall", "roof", "floor",
	"slab", "foundation", "stair", "step", "collision", "collider", "truck",
	"suav", "gladys", "wilson", "ren", "marlowe", "traffic", "pedestrian",
]

signal changed(snapshot: Dictionary)

var config_path: String = DEFAULT_CONFIG_PATH
var preset: StringName = PRESET_HIGH
var render_scale: float = 1.00
var shadows: StringName = SHADOW_FULL
var distant_detail: StringName = DETAIL_HIGH
var foliage_density: StringName = FOLIAGE_HIGH
var traffic_density: float = 1.00
var has_saved_config: bool = false
var _laptop_pixel_budget_active: bool = false
var _last_root: Node = null
var _hooked_stream: Node = null
var _stream_callable: Callable = Callable()


static func defaults(laptop_mode: bool = false) -> Dictionary:
	## Retains exact existing runtime defaults until owner review.
	if laptop_mode:
		return {
			"preset": PRESET_CUSTOM,
			"render_scale": 1.00,
			"shadows": SHADOW_NEAR,
			"distant_detail": DETAIL_MEDIUM,
			"foliage_density": FOLIAGE_MEDIUM,
			"traffic_density": 1.00,
		}
	return {
		"preset": PRESET_HIGH,
		"render_scale": 1.00,
		"shadows": SHADOW_FULL,
		"distant_detail": DETAIL_HIGH,
		"foliage_density": FOLIAGE_HIGH,
		"traffic_density": 1.00,
	}


static func intel_arc_140v_preset() -> StringName:
	return RECOMMENDED_ARC_140V_PRESET


static func preset_names() -> Array[StringName]:
	return [PRESET_LOW, PRESET_BALANCED, PRESET_HIGH]


static func preset_label(preset_id: StringName) -> String:
	if PRESETS.has(preset_id):
		return String(PRESETS[preset_id].label)
	return "Custom"


static func cmdline_preset_override() -> StringName:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--gfx-preset="):
			var raw := StringName(arg.trim_prefix("--gfx-preset=").strip_edges().to_lower())
			if PRESETS.has(raw):
				return raw
	var env_preset := OS.get_environment("RVA_GFX_PRESET").strip_edges().to_lower()
	if not env_preset.is_empty():
		var env_id := StringName(env_preset)
		if PRESETS.has(env_id):
			return env_id
	return &""


static func detect_preset(values: Dictionary) -> StringName:
	var rs := float(values.get("render_scale", 1.0))
	var sh := StringName(values.get("shadows", SHADOW_FULL))
	var dd := StringName(values.get("distant_detail", DETAIL_HIGH))
	var fl := StringName(values.get("foliage_density", FOLIAGE_HIGH))
	var tr := float(values.get("traffic_density", 1.0))
	for pid: StringName in preset_names():
		var p: Dictionary = PRESETS[pid]
		if is_equal_approx(rs, float(p.render_scale)) \
				and sh == p.shadows \
				and dd == p.distant_detail \
				and fl == p.foliage_density \
				and is_equal_approx(tr, float(p.traffic_density)):
			return pid
	return PRESET_CUSTOM


func to_dict() -> Dictionary:
	return {
		"preset": preset,
		"render_scale": render_scale,
		"shadows": shadows,
		"distant_detail": distant_detail,
		"foliage_density": foliage_density,
		"traffic_density": traffic_density,
	}


func load_from_dict(values: Dictionary) -> void:
	render_scale = clampf(float(values.get("render_scale", render_scale)), RENDER_SCALE_MIN, RENDER_SCALE_MAX)
	var sh := StringName(String(values.get("shadows", String(shadows))).to_lower())
	shadows = sh if SHADOW_MODES.has(sh) else SHADOW_FULL
	var dd := StringName(String(values.get("distant_detail", String(distant_detail))).to_lower())
	distant_detail = dd if DETAIL_MODES.has(dd) else DETAIL_HIGH
	var fl := StringName(String(values.get("foliage_density", String(foliage_density))).to_lower())
	foliage_density = fl if FOLIAGE_MODES.has(fl) else FOLIAGE_HIGH
	traffic_density = clampf(float(values.get("traffic_density", traffic_density)), 0.0, 1.0)
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func apply_preset(preset_id: StringName) -> bool:
	if not PRESETS.has(preset_id):
		return false
	_laptop_pixel_budget_active = false
	var p: Dictionary = PRESETS[preset_id]
	render_scale = float(p.render_scale)
	shadows = p.shadows
	distant_detail = p.distant_detail
	foliage_density = p.foliage_density
	traffic_density = float(p.traffic_density)
	preset = preset_id
	changed.emit(to_dict())
	return true


func set_render_scale(value: float) -> void:
	_laptop_pixel_budget_active = false
	render_scale = clampf(snappedf(value, 0.05), RENDER_SCALE_MIN, RENDER_SCALE_MAX)
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func set_shadows(mode_id: StringName) -> void:
	if not SHADOW_MODES.has(mode_id):
		return
	shadows = mode_id
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func set_distant_detail(mode_id: StringName) -> void:
	if not DETAIL_MODES.has(mode_id):
		return
	distant_detail = mode_id
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func set_foliage_density(mode_id: StringName) -> void:
	if not FOLIAGE_MODES.has(mode_id):
		return
	foliage_density = mode_id
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func set_traffic_density(value: float) -> void:
	traffic_density = clampf(snappedf(value, 0.05), 0.0, 1.0)
	preset = detect_preset(to_dict())
	changed.emit(to_dict())


func load_from_disk(laptop_mode: bool = false) -> Dictionary:
	var base := defaults(laptop_mode)
	has_saved_config = false
	_laptop_pixel_budget_active = laptop_mode
	var override_preset := cmdline_preset_override()
	if not override_preset.is_empty():
		apply_preset(override_preset)
		return to_dict()
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(config_path) and cfg.load(config_path) == OK:
		has_saved_config = true
		_laptop_pixel_budget_active = false
		var saved := {
			"render_scale": cfg.get_value(SECTION, "render_scale", base.render_scale),
			"shadows": cfg.get_value(SECTION, "shadows", String(base.shadows)),
			"distant_detail": cfg.get_value(SECTION, "distant_detail", String(base.distant_detail)),
			"foliage_density": cfg.get_value(SECTION, "foliage_density", String(base.foliage_density)),
			"traffic_density": cfg.get_value(SECTION, "traffic_density", base.traffic_density),
		}
		load_from_dict(saved)
	elif OS.get_environment("RVA_ALPHA_DEFAULT") == "balanced" and not laptop_mode:
		apply_preset(PRESET_BALANCED)
	else:
		load_from_dict(base)
	return to_dict()


func save_to_disk() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "version", FORMAT_VERSION)
	cfg.set_value(SECTION, "preset", String(preset))
	cfg.set_value(SECTION, "render_scale", render_scale)
	cfg.set_value(SECTION, "shadows", String(shadows))
	cfg.set_value(SECTION, "distant_detail", String(distant_detail))
	cfg.set_value(SECTION, "foliage_density", String(foliage_density))
	cfg.set_value(SECTION, "traffic_density", traffic_density)
	var err := cfg.save(config_path)
	if err == OK:
		has_saved_config = true
	return err


func reset_to_defaults(laptop_mode: bool = false, remove_file: bool = true) -> void:
	var base := defaults(laptop_mode)
	_laptop_pixel_budget_active = laptop_mode
	load_from_dict(base)
	if remove_file and FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
		has_saved_config = false


func effective_render_scale(window_size: Vector2i, shadows_on: bool) -> float:
	var scale_factor := clampf(render_scale, RENDER_SCALE_MIN, RENDER_SCALE_MAX)
	if _laptop_pixel_budget_active:
		var pixels := maxi(1, window_size.x * window_size.y)
		var budget := 1600.0 * 900.0 if shadows_on else 1280.0 * 720.0
		scale_factor = minf(scale_factor, sqrt(budget / float(pixels)))
	return maxf(0.25, scale_factor)


func apply_to_scene(driver: Node, viewport: Viewport = null, window: Window = null, respect_traffic_env: bool = false) -> void:
	if driver == null:
		return
	var vp := viewport if viewport != null else driver.get_viewport()
	var win := window if window != null else driver.get_window()
	var shadow_cfg: Dictionary = SHADOW_MODES[shadows]
	var detail_cfg: Dictionary = DETAIL_MODES[distant_detail]

	# 1. Sun shadows (DirectionalLight3D + atlas size)
	var sun_node: DirectionalLight3D = driver.get("sun") as DirectionalLight3D
	var shadows_on := bool(shadow_cfg.enabled)
	if sun_node != null:
		sun_node.shadow_enabled = shadows_on
		sun_node.directional_shadow_mode = int(shadow_cfg.mode)
		sun_node.directional_shadow_max_distance = float(shadow_cfg.max_distance)
	if DisplayServer.get_name() != "headless":
		RenderingServer.directional_shadow_atlas_set_size(int(shadow_cfg.atlas_size), false)

	# 2. 3D render scale & mesh LOD threshold
	if vp != null:
		var wsize := win.size if win != null else Vector2i(1280, 720)
		vp.scaling_3d_scale = effective_render_scale(wsize, shadows_on)
		vp.mesh_lod_threshold = float(detail_cfg.mesh_lod_threshold)

	# 3. Collision-safe distant detail & foliage ranges
	var root_branch: Node = driver.get_parent() if driver.get_parent() != null else driver
	_last_root = root_branch
	var stream: Node = driver.get("survey_stream") as Node
	if stream != null and stream.has_signal("cell_ready") and _hooked_stream != stream:
		if _hooked_stream != null and _stream_callable.is_valid() and _hooked_stream.is_connected("cell_ready", _stream_callable):
			_hooked_stream.disconnect("cell_ready", _stream_callable)
		_stream_callable = Callable(self, "_on_cell_ready")
		stream.connect("cell_ready", _stream_callable)
		_hooked_stream = stream
	apply_to_branch(root_branch)

	# 4. Traffic density
	var env_density := OS.get_environment("RVA_TRAFFIC_DENSITY")
	if respect_traffic_env and not env_density.is_empty() and env_density.is_valid_float():
		return
	var traffic_node: Node = driver.get("traffic") as Node
	if traffic_node != null and traffic_node.has_method("set_density"):
		traffic_node.set_density(traffic_density)


func _on_cell_ready(_path: String, branch: Node) -> void:
	if branch != null:
		var probe_started := Time.get_ticks_usec()
		apply_to_branch(branch)
		HitchProbe.mark("cb.graphics_apply_to_branch", probe_started)


func apply_to_branch(branch: Node) -> int:
	if branch == null:
		return 0
	var adjusted := 0
	var detail_cfg: Dictionary = DETAIL_MODES[distant_detail]
	var foliage_cfg: Dictionary = FOLIAGE_MODES[foliage_density]
	var fol_max := float(foliage_cfg.max_range)
	var fol_margin := float(foliage_cfg.margin)
	var det_mult := float(detail_cfg.range_multiplier)
	var det_max := float(detail_cfg.max_prop_range)

	var stack: Array[Node] = [branch]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		# Never descend into physics/collision/character/vehicle subtrees.
		if node is CollisionShape3D or node is CollisionPolygon3D or node is CollisionObject3D:
			continue
		if node is GeometryInstance3D:
			var gi := node as GeometryInstance3D
			if _is_foliage_node(gi) and not _is_collision_or_structure(gi):
				_cache_original_range(gi)
				var orig_end := float(gi.get_meta(META_ORIG_VIS_END, 0.0))
				var orig_margin := float(gi.get_meta(META_ORIG_VIS_MARGIN, 0.0))
				if fol_max <= 0.0:
					gi.visibility_range_end = orig_end
					gi.visibility_range_end_margin = orig_margin
				elif orig_end <= 0.0 or orig_end > fol_max:
					gi.visibility_range_end = fol_max
					gi.visibility_range_end_margin = fol_margin
				else:
					gi.visibility_range_end = orig_end
					gi.visibility_range_end_margin = orig_margin
				adjusted += 1
			elif not _is_essential_or_collision(gi) and _is_decorative_detail_node(gi):
				_cache_original_range(gi)
				var orig_end := float(gi.get_meta(META_ORIG_VIS_END, 0.0))
				var orig_margin := float(gi.get_meta(META_ORIG_VIS_MARGIN, 0.0))
				if det_max <= 0.0:
					gi.visibility_range_end = orig_end
					gi.visibility_range_end_margin = orig_margin
				else:
					var target := orig_end * det_mult if orig_end > 0.0 else det_max
					if orig_end > 0.0:
						target = minf(orig_end, maxf(45.0, target))
					else:
						target = det_max
					gi.visibility_range_end = target
					gi.visibility_range_end_margin = minf(16.0, maxf(orig_margin, 8.0))
				adjusted += 1
		for child: Node in node.get_children():
			stack.append(child)
	return adjusted


static func _cache_original_range(gi: GeometryInstance3D) -> void:
	if not gi.has_meta(META_ORIG_VIS_END):
		gi.set_meta(META_ORIG_VIS_END, gi.visibility_range_end)
	if not gi.has_meta(META_ORIG_VIS_MARGIN):
		gi.set_meta(META_ORIG_VIS_MARGIN, gi.visibility_range_end_margin)


static func _node_name_lower(node: Node) -> String:
	return String(node.name).to_lower()


static func _is_collision_or_structure(node: Node) -> bool:
	if node is CollisionShape3D or node is CollisionPolygon3D or node is CollisionObject3D:
		return true
	var nm := _node_name_lower(node)
	for tok: String in ["road", "terrain", "ground", "sidewalk", "curb", "bridge",
			"viaduct", "ramp", "deck", "building", "facade", "wall", "roof", "floor",
			"slab", "foundation", "stair", "collision", "collider"]:
		if nm.contains(tok):
			return true
	return false


static func _is_essential_or_collision(node: Node) -> bool:
	if node is CollisionShape3D or node is CollisionPolygon3D or node is CollisionObject3D:
		return true
	var nm := _node_name_lower(node)
	for tok: String in ESSENTIAL_PROTECTED_PATTERNS:
		if nm.contains(tok):
			return true
	return false


static func _is_foliage_node(gi: GeometryInstance3D) -> bool:
	var nm := _node_name_lower(gi)
	for tok: String in FOLIAGE_PATTERNS:
		if nm.contains(tok):
			return true
	var p := gi.get_parent()
	if p != null and not (p is CollisionObject3D):
		var pnm := _node_name_lower(p)
		for tok: String in FOLIAGE_PATTERNS:
			if pnm.contains(tok):
				return true
	return false


static func _is_decorative_detail_node(gi: GeometryInstance3D) -> bool:
	var nm := _node_name_lower(gi)
	for tok: String in DECORATIVE_PATTERNS:
		if nm.contains(tok):
			return true
	# Also scale authored short-range decorative meshes (<= 240 m) that are not protected.
	var authored := float(gi.get_meta(META_ORIG_VIS_END, gi.visibility_range_end))
	return authored > 0.0 and authored <= 240.0


func describe_summary() -> String:
	var pct := roundi(render_scale * 100.0)
	var sh_label := String(SHADOW_MODES[shadows].label)
	var tr_pct := roundi(traffic_density * 100.0)
	return "%s · %d%% · Shadows %s · Traffic %d%%" % [
		preset_label(preset), pct, sh_label, tr_pct
	]
