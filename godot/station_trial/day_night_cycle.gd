extends Node
const HitchProbe := preload("res://tools/hitch_probe.gd")
## Optional, mission-independent day-night cycle for The Pilot.
## Default state leaves the authored daytime visual baseline untouched until enabled.

signal state_changed(enabled: bool, time_hours: float, phase: String)

const SETTINGS_PATH := "user://day_night_settings.cfg"
const VERSION := 1

const PRESET_HOURS := {
	"morning": 7.5,
	"afternoon": 13.5,
	"sunset": 18.75,
	"night": 22.5,
}

## Fixed budget of pooled shadow-free OmniLight3D nodes for nearby street lamps.
## Keeps GL Compatibility draw and per-fragment light costs bounded on Intel Arc 140V.
const MAX_ACTIVE_LAMP_LIGHTS := 12
const LAMP_POOL_RADIUS_M := 140.0
const LAMP_POOL_UPDATE_SEC := 0.25
const LAMP_POOL_MOVE_M := 4.0
const LAMP_OMNI_RANGE_M := 26.0
const LAMP_OMNI_ATTENUATION := 1.15
const LAMP_OMNI_ENERGY := 3.6
const LAMP_GLOW_MAX_ENERGY := 4.2
const LAMP_HYSTERESIS_M := 22.0
const LAMP_FADE_SEC := 0.45

const BASELINE_SUN_ROT := Vector3(-44.0, 24.0, 0.0)
const BASELINE_SUN_COLOR := Color("faf5ef")
const BASELINE_SUN_ENERGY := 0.87
const BASELINE_EXPOSURE := 0.78
const BASELINE_AMBIENT_COLOR := Color("d3dae3")
const BASELINE_AMBIENT_SKY := 0.18
const BASELINE_AMBIENT_ENERGY := 0.80
const BASELINE_BG_ENERGY := 0.85
const BASELINE_FOG_COLOR := Color("cdd8d8")
const BASELINE_FOG_DENSITY := 0.0017
const BASELINE_SKY_HORIZON := Color(0.72, 0.79, 0.83)
const BASELINE_SKY_ZENITH := Color(0.18, 0.37, 0.61)
const BASELINE_SKY_GROUND := Color(0.34, 0.32, 0.28)
const BASELINE_CLOUD_BRIGHTNESS := 0.87

## Cyclic keyframes across [0.0, 24.0) for smooth coherent transitions.
const KEYFRAMES := [
	{
		"hour": 0.0,
		"sun_rot": Vector3(-36.0, -140.0, 0.0),
		"sun_color": Color("8aa8dc"),
		"sun_energy": 0.58,
		"sky_horizon": Color("35486e"),
		"sky_zenith": Color("13203d"),
		"sky_ground": Color("192030"),
		"glow_color": Color("92b0e0"),
		"glow_strength": 0.18,
		"cloud_brightness": 0.24,
		"star_strength": 0.95,
		"ambient_color": Color("58709e"),
		"ambient_sky": 0.28,
		"ambient_energy": 0.72,
		"bg_energy": 0.70,
		"fog_color": Color("2a3a58"),
		"fog_density": 0.0019,
		"exposure": 0.98,
	},
	{
		"hour": 5.25,
		"sun_rot": Vector3(-16.0, -108.0, 0.0),
		"sun_color": Color("9b8db0"),
		"sun_energy": 0.28,
		"sky_horizon": Color("473e5c"),
		"sky_zenith": Color("121d38"),
		"sky_ground": Color("171820"),
		"glow_color": Color("e5966a"),
		"glow_strength": 0.28,
		"cloud_brightness": 0.22,
		"star_strength": 0.35,
		"ambient_color": Color("46506e"),
		"ambient_sky": 0.16,
		"ambient_energy": 0.42,
		"bg_energy": 0.48,
		"fog_color": Color("3c3f55"),
		"fog_density": 0.0023,
		"exposure": 0.82,
	},
	{
		"hour": 7.5, # Morning
		"sun_rot": Vector3(-22.0, -76.0, 0.0),
		"sun_color": Color("ffdcb3"),
		"sun_energy": 0.92,
		"sky_horizon": Color("d8c8bc"),
		"sky_zenith": Color("3e6c9d"),
		"sky_ground": Color("4c4940"),
		"glow_color": Color("ffbe86"),
		"glow_strength": 0.45,
		"cloud_brightness": 0.78,
		"star_strength": 0.0,
		"ambient_color": Color("c4cddc"),
		"ambient_sky": 0.20,
		"ambient_energy": 0.68,
		"bg_energy": 0.80,
		"fog_color": Color("d2cdc7"),
		"fog_density": 0.0022,
		"exposure": 0.78,
	},
	{
		"hour": 13.5, # Afternoon
		"sun_rot": Vector3(-44.0, 24.0, 0.0),
		"sun_color": Color("faf5ef"),
		"sun_energy": 0.87,
		"sky_horizon": Color(0.72, 0.79, 0.83),
		"sky_zenith": Color(0.18, 0.37, 0.61),
		"sky_ground": Color(0.34, 0.32, 0.28),
		"glow_color": Color("fff1d8"),
		"glow_strength": 0.08,
		"cloud_brightness": 0.87,
		"star_strength": 0.0,
		"ambient_color": Color("d3dae3"),
		"ambient_sky": 0.18,
		"ambient_energy": 0.80,
		"bg_energy": 0.85,
		"fog_color": Color("cdd8d8"),
		"fog_density": 0.0017,
		"exposure": 0.78,
	},
	{
		"hour": 17.5,
		"sun_rot": Vector3(-25.0, 74.0, 0.0),
		"sun_color": Color("ffd7ab"),
		"sun_energy": 0.96,
		"sky_horizon": Color("d8b99e"),
		"sky_zenith": Color("315887"),
		"sky_ground": Color("473f36"),
		"glow_color": Color("ffaa66"),
		"glow_strength": 0.55,
		"cloud_brightness": 0.80,
		"star_strength": 0.0,
		"ambient_color": Color("cabfd0"),
		"ambient_sky": 0.20,
		"ambient_energy": 0.66,
		"bg_energy": 0.76,
		"fog_color": Color("cebda9"),
		"fog_density": 0.0020,
		"exposure": 0.77,
	},
	{
		"hour": 18.75, # Sunset
		"sun_rot": Vector3(-11.0, 96.0, 0.0),
		"sun_color": Color("ff9a60"),
		"sun_energy": 0.82,
		"sky_horizon": Color("e6885d"),
		"sky_zenith": Color("324678"),
		"sky_ground": Color("3c2d2c"),
		"glow_color": Color("ff8244"),
		"glow_strength": 0.95,
		"cloud_brightness": 0.62,
		"star_strength": 0.06,
		"ambient_color": Color("b28e9e"),
		"ambient_sky": 0.22,
		"ambient_energy": 0.62,
		"bg_energy": 0.72,
		"fog_color": Color("be7e6c"),
		"fog_density": 0.0023,
		"exposure": 0.84,
	},
	{
		"hour": 20.25,
		"sun_rot": Vector3(-28.0, 128.0, 0.0),
		"sun_color": Color("90a8dc"),
		"sun_energy": 0.60,
		"sky_horizon": Color("3b4d78"),
		"sky_zenith": Color("182648"),
		"sky_ground": Color("1d2436"),
		"glow_color": Color("a0b4e2"),
		"glow_strength": 0.22,
		"cloud_brightness": 0.28,
		"star_strength": 0.78,
		"ambient_color": Color("6076a6"),
		"ambient_sky": 0.28,
		"ambient_energy": 0.72,
		"bg_energy": 0.72,
		"fog_color": Color("304060"),
		"fog_density": 0.0020,
		"exposure": 0.96,
	},
	{
		"hour": 22.5, # Night
		"sun_rot": Vector3(-36.0, -140.0, 0.0),
		"sun_color": Color("8aa8dc"),
		"sun_energy": 0.58,
		"sky_horizon": Color("35486e"),
		"sky_zenith": Color("13203d"),
		"sky_ground": Color("192030"),
		"glow_color": Color("92b0e0"),
		"glow_strength": 0.18,
		"cloud_brightness": 0.24,
		"star_strength": 0.95,
		"ambient_color": Color("58709e"),
		"ambient_sky": 0.28,
		"ambient_energy": 0.72,
		"bg_energy": 0.70,
		"fog_color": Color("2a3a58"),
		"fog_density": 0.0019,
		"exposure": 0.98,
	},
]

const LAMP_NAME_TOKENS := ["lamp_globe", "lamp_glow", "light_head", "pulse_pylon_top", "pulse_pylon", "lantern", "streetlight"]

var enabled := false
var paused := true
var time_of_day := 13.5
var day_length_seconds := 600.0
var speed_multiplier := 1.0
var settings_path := SETTINGS_PATH

var _driver: Node = null
var _env: Environment = null
var _sun: DirectionalLight3D = null
var _stream: Node = null
var _vehicle: Node = null
var _sky_mat: ShaderMaterial = null

# Cell path -> Array of Dictionary {"node": MeshInstance3D, "pos": Vector3, "material": StandardMaterial3D, "base_emission_enabled": bool, "base_emission_energy": float}
var _cell_lamps: Dictionary = {}
# Material instance_id -> {"mat": StandardMaterial3D, "base_enabled": bool, "base_energy": float}
var _tracked_mats: Dictionary = {}
var _lamp_pool: Array[OmniLight3D] = []
var _pool_owner_keys: Array[String] = []
var _pool_lamp_keys: Array[String] = []
var _pool_weights: Array[float] = []
var _pool_targets: Array[float] = []
var _last_pool_pos := Vector3.INF
var _pool_timer := 0.0
var _last_darkness := -1.0


static func wrap_time(hours: float) -> float:
	if not is_finite(hours):
		return 13.5
	var wrapped := fposmod(hours, 24.0)
	if wrapped >= 24.0 or wrapped < 0.0:
		wrapped = 0.0
	return wrapped


static func phase_name(hours: float) -> String:
	var h := wrap_time(hours)
	if h >= 5.5 and h < 11.0:
		return "morning"
	if h >= 11.0 and h < 17.5:
		return "afternoon"
	if h >= 17.5 and h < 20.0:
		return "sunset"
	return "night"


static func format_clock(hours: float) -> String:
	var h := wrap_time(hours)
	var total_minutes := int(round(h * 60.0)) % 1440
	var hh := int(total_minutes / 60)
	var mm := total_minutes % 60
	return "%02d:%02d" % [hh, mm]


static func darkness_factor(hours: float) -> float:
	var h := wrap_time(hours)
	if h >= 7.5 and h <= 17.5:
		return 0.0
	if h > 17.5 and h < 20.0:
		return smoothstep(17.5, 20.0, h)
	if h >= 20.0 or h <= 5.25:
		return 1.0
	# Dawn ramp 5.25 -> 7.5
	return 1.0 - smoothstep(5.25, 7.5, h)


static func sample_state(hours: float) -> Dictionary:
	var h := wrap_time(hours)
	var count := KEYFRAMES.size()
	var a: Dictionary = KEYFRAMES[count - 1]
	var b: Dictionary = KEYFRAMES[0]
	var span: float = (float(b.hour) + 24.0) - float(a.hour)
	var dist: float = (h + 24.0 - float(a.hour)) if h < float(b.hour) else (h - float(a.hour))
	for i in range(count - 1):
		var ka: Dictionary = KEYFRAMES[i]
		var kb: Dictionary = KEYFRAMES[i + 1]
		if h >= ka.hour and h <= kb.hour:
			a = ka
			b = kb
			span = kb.hour - ka.hour
			dist = h - ka.hour
			break
	var t := 0.0 if span <= 0.0001 else clampf(dist / span, 0.0, 1.0)
	# Smooth Hermite ease for gentle transitions between time anchors.
	var s := t * t * (3.0 - 2.0 * t)
	var out := {
		"hour": h,
		"phase": phase_name(h),
		"darkness": darkness_factor(h),
		"sun_rot": (a.sun_rot as Vector3).lerp(b.sun_rot as Vector3, s),
		"sun_color": (a.sun_color as Color).lerp(b.sun_color as Color, s),
		"sun_energy": lerpf(a.sun_energy, b.sun_energy, s),
		"sky_horizon": (a.sky_horizon as Color).lerp(b.sky_horizon as Color, s),
		"sky_zenith": (a.sky_zenith as Color).lerp(b.sky_zenith as Color, s),
		"sky_ground": (a.sky_ground as Color).lerp(b.sky_ground as Color, s),
		"glow_color": (a.glow_color as Color).lerp(b.glow_color as Color, s),
		"glow_strength": lerpf(a.glow_strength, b.glow_strength, s),
		"cloud_brightness": lerpf(a.cloud_brightness, b.cloud_brightness, s),
		"star_strength": lerpf(a.star_strength, b.star_strength, s),
		"ambient_color": (a.ambient_color as Color).lerp(b.ambient_color as Color, s),
		"ambient_sky": lerpf(a.ambient_sky, b.ambient_sky, s),
		"ambient_energy": lerpf(a.ambient_energy, b.ambient_energy, s),
		"bg_energy": lerpf(a.bg_energy, b.bg_energy, s),
		"fog_color": (a.fog_color as Color).lerp(b.fog_color as Color, s),
		"fog_density": lerpf(a.fog_density, b.fog_density, s),
		"exposure": lerpf(a.exposure, b.exposure, s),
	}
	return out


func setup(driver: Node, env: Environment, sun: DirectionalLight3D, stream: Node = null, vehicle: Node = null) -> void:
	name = "DayNightCycle"
	_driver = driver
	_env = env
	_sun = sun
	_stream = stream
	_vehicle = vehicle
	if _env != null and _env.sky != null and _env.sky.sky_material is ShaderMaterial:
		_sky_mat = _env.sky.sky_material as ShaderMaterial
	_create_lamp_pool()
	if _stream != null:
		if _stream.has_signal("cell_ready") and not _stream.cell_ready.is_connected(_on_cell_ready):
			_stream.cell_ready.connect(_on_cell_ready)
		if _stream.has_method("loaded_paths") and _stream.has_method("resident_layer"):
			for path: String in _stream.loaded_paths():
				var layer: Node = _stream.resident_layer(path)
				if layer != null:
					_on_cell_ready(path, layer)
	# Index static authored fixtures attached to the world scene (siblings of FreeDrive).
	if _driver != null:
		var fixture_root := _driver.get_parent() if (_driver.get_parent() != null and _driver.get_parent() != get_tree().root) else _driver
		_register_static_fixtures(fixture_root)
	if FileAccess.file_exists(settings_path):
		load_settings(settings_path)
	_apply_cli_overrides()
	if enabled:
		apply()


func _apply_cli_overrides() -> void:
	var env_enabled := OS.get_environment("RVA_DAY_NIGHT_ENABLED")
	var env_time := OS.get_environment("RVA_TIME_OF_DAY")
	if env_enabled == "1":
		enabled = true
	if not env_time.is_empty():
		var lowered := env_time.to_lower()
		if PRESET_HOURS.has(lowered):
			set_time(float(PRESET_HOURS[lowered]), true)
		elif env_time.is_valid_float():
			set_time(env_time.to_float(), true)


func _create_lamp_pool() -> void:
	if not _lamp_pool.is_empty():
		return
	for i in range(MAX_ACTIVE_LAMP_LIGHTS):
		var light := OmniLight3D.new()
		light.name = "PooledLampLight_%d" % i
		light.light_color = Color("ffcf8a")
		light.light_energy = 0.0
		light.omni_range = LAMP_OMNI_RANGE_M
		light.omni_attenuation = LAMP_OMNI_ATTENUATION
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_lamp_pool.append(light)
		_pool_owner_keys.append("")
		_pool_lamp_keys.append("")
		_pool_weights.append(0.0)
		_pool_targets.append(0.0)


func _process(delta: float) -> void:
	if not enabled:
		return
	if not paused and speed_multiplier != 0.0 and day_length_seconds > 0.0:
		var hours_per_sec := (24.0 / day_length_seconds) * speed_multiplier
		time_of_day = wrap_time(time_of_day + delta * hours_per_sec)
		apply()
	_pool_timer -= delta
	if _pool_timer <= 0.0:
		_pool_timer = LAMP_POOL_UPDATE_SEC
		_update_lamp_pool(false, false)
	_tick_lamp_fades(delta)


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_restore_baseline()
	else:
		apply()
	state_changed.emit(enabled, time_of_day, phase_name(time_of_day))


func set_time(hours: float, auto_enable := false) -> void:
	if auto_enable:
		enabled = true
	time_of_day = wrap_time(hours)
	if enabled:
		apply()
	state_changed.emit(enabled, time_of_day, phase_name(time_of_day))


func set_preset(preset: String) -> bool:
	var key := preset.to_lower()
	if key == "baseline":
		reset_to_baseline()
		return true
	if not PRESET_HOURS.has(key):
		return false
	set_time(float(PRESET_HOURS[key]), true)
	return true


func advance_hours(delta_hours: float) -> void:
	set_time(time_of_day + delta_hours, enabled)


func reset_to_baseline() -> void:
	enabled = false
	paused = true
	time_of_day = 13.5
	speed_multiplier = 1.0
	_restore_baseline()
	state_changed.emit(enabled, time_of_day, phase_name(time_of_day))


func _restore_baseline() -> void:
	if _sun != null:
		_sun.rotation_degrees = BASELINE_SUN_ROT
		_sun.light_color = BASELINE_SUN_COLOR
		_sun.light_energy = BASELINE_SUN_ENERGY
	if _env != null:
		_env.tonemap_exposure = BASELINE_EXPOSURE
		_env.ambient_light_color = BASELINE_AMBIENT_COLOR
		_env.ambient_light_sky_contribution = BASELINE_AMBIENT_SKY
		_env.ambient_light_energy = BASELINE_AMBIENT_ENERGY
		_env.background_energy_multiplier = BASELINE_BG_ENERGY
		_env.fog_light_color = BASELINE_FOG_COLOR
		_env.fog_density = BASELINE_FOG_DENSITY
	if _sky_mat != null:
		_sky_mat.set_shader_parameter("horizon_color", BASELINE_SKY_HORIZON)
		_sky_mat.set_shader_parameter("zenith_color", BASELINE_SKY_ZENITH)
		_sky_mat.set_shader_parameter("ground_color", BASELINE_SKY_GROUND)
		_sky_mat.set_shader_parameter("cloud_brightness", BASELINE_CLOUD_BRIGHTNESS)
		_sky_mat.set_shader_parameter("sun_glow_strength", 0.0)
		_sky_mat.set_shader_parameter("star_strength", 0.0)
	_apply_darkness_effects(0.0, true)


func apply() -> void:
	if not enabled:
		return
	var st := sample_state(time_of_day)
	if _sun != null:
		_sun.rotation_degrees = st.sun_rot
		_sun.light_color = st.sun_color
		_sun.light_energy = st.sun_energy
	if _env != null:
		_env.tonemap_exposure = st.exposure
		_env.ambient_light_color = st.ambient_color
		_env.ambient_light_sky_contribution = st.ambient_sky
		_env.ambient_light_energy = st.ambient_energy
		_env.background_energy_multiplier = st.bg_energy
		_env.fog_light_color = st.fog_color
		_env.fog_density = st.fog_density
	if _sky_mat != null:
		var sun_dir := Vector3.BACK.rotated(Vector3.RIGHT, deg_to_rad(-st.sun_rot.x)).rotated(Vector3.UP, deg_to_rad(st.sun_rot.y))
		if _sun != null:
			sun_dir = -_sun.global_transform.basis.z if _sun.is_inside_tree() else sun_dir
		_sky_mat.set_shader_parameter("horizon_color", st.sky_horizon)
		_sky_mat.set_shader_parameter("zenith_color", st.sky_zenith)
		_sky_mat.set_shader_parameter("ground_color", st.sky_ground)
		_sky_mat.set_shader_parameter("sun_glow_color", st.glow_color)
		_sky_mat.set_shader_parameter("sun_glow_strength", st.glow_strength)
		_sky_mat.set_shader_parameter("sun_dir", -sun_dir.normalized())
		_sky_mat.set_shader_parameter("cloud_brightness", st.cloud_brightness)
		_sky_mat.set_shader_parameter("star_strength", st.star_strength)
	_apply_darkness_effects(st.darkness, false)


func _apply_darkness_effects(darkness: float, restore_baseline: bool) -> void:
	if _vehicle != null and _vehicle.has_method("set_headlight_intensity"):
		_vehicle.set_headlight_intensity(0.0 if restore_baseline else darkness)
	if _driver != null and _driver.get("environmental_ambience") != null:
		var amb = _driver.environmental_ambience
		if amb.has_method("set_night_factor"):
			amb.set_night_factor(0.0 if restore_baseline else darkness, restore_baseline)
	if absf(darkness - _last_darkness) > 0.005 or restore_baseline:
		_last_darkness = darkness
		for mat_id in _tracked_mats.keys():
			var rec: Dictionary = _tracked_mats[mat_id]
			var mat := rec.mat as StandardMaterial3D
			if mat == null or not is_instance_valid(mat):
				_tracked_mats.erase(mat_id)
				continue
			if restore_baseline or darkness <= 0.01:
				mat.emission_enabled = rec.base_enabled
				mat.emission_energy_multiplier = rec.base_energy
			else:
				mat.emission_enabled = true
				mat.emission_energy_multiplier = lerpf(rec.base_energy, maxf(rec.base_energy, LAMP_GLOW_MAX_ENERGY), darkness)
	_update_lamp_pool(true, restore_baseline)


func _register_static_fixtures(root: Node) -> void:
	for child in root.get_children():
		if child == self or child == _vehicle or child == _stream:
			continue
		if child.name in ["Truck", "Wilson", "HUD", "DayNightCycle", "DevTimeControl", "DevTeleport"]:
			continue
		if child is Node3D:
			var key := "static:" + str(child.name)
			_scan_cell_lamps(key, child)


func _on_cell_ready(path: String, layer: Node) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	var probe_started := Time.get_ticks_usec()
	register_cell(path, layer)
	HitchProbe.mark("cb.day_night_register_cell", probe_started)


func register_cell(path: String, layer: Node) -> int:
	if layer == null or not is_instance_valid(layer):
		return 0
	var count := _scan_cell_lamps(path, layer)
	var cb := Callable(self, "_on_cell_exiting").bind(path)
	if not layer.tree_exiting.is_connected(cb):
		layer.tree_exiting.connect(cb)
	return count


func _is_lamp_node_name(node_name: String) -> bool:
	var lower := node_name.to_lower()
	for tok in LAMP_NAME_TOKENS:
		if lower.contains(tok):
			return true
	return false


func _track_lamp_material(mat: StandardMaterial3D) -> void:
	if mat == null:
		return
	var mat_id := mat.get_instance_id()
	if not _tracked_mats.has(mat_id):
		_tracked_mats[mat_id] = {
			"mat": mat,
			"base_enabled": mat.emission_enabled,
			"base_energy": mat.emission_energy_multiplier,
		}


func _scan_cell_lamps(cell_key: String, layer: Node) -> int:
	var entries: Array[Dictionary] = []
	for mesh_inst in layer.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_inst as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if not _is_lamp_node_name(mi.name):
			continue
		_track_lamp_material(_find_lamp_material(mi))
		entries.append({
			"node": mi,
			"cell": cell_key,
			"pos": mi.global_position if mi.is_inside_tree() else mi.position,
			"dynamic": true,
		})
	for mm_node in layer.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := mm_node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		if not _is_lamp_node_name(mmi.name):
			continue
		_track_lamp_material(_find_multimesh_material(mmi))
		var base_xf: Transform3D = mmi.global_transform if mmi.is_inside_tree() else mmi.transform
		var count := mmi.multimesh.instance_count
		for i in range(count):
			var inst_xf := mmi.multimesh.get_instance_transform(i)
			entries.append({
				"node": mmi,
				"cell": cell_key,
				"pos": (base_xf * inst_xf).origin,
				"dynamic": false,
			})
	if entries.is_empty():
		_cell_lamps.erase(cell_key)
		return 0
	_cell_lamps[cell_key] = entries
	_last_pool_pos = Vector3.INF
	return entries.size()


func _find_lamp_material(mi: MeshInstance3D) -> StandardMaterial3D:
	if mi.material_override is StandardMaterial3D:
		return mi.material_override as StandardMaterial3D
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var m := mi.get_active_material(0)
		if m is StandardMaterial3D:
			return m as StandardMaterial3D
	return null


func _find_multimesh_material(mmi: MultiMeshInstance3D) -> StandardMaterial3D:
	if mmi.material_override is StandardMaterial3D:
		return mmi.material_override as StandardMaterial3D
	if mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.multimesh.mesh.get_surface_count() > 0:
		var m := mmi.multimesh.mesh.surface_get_material(0)
		if m is StandardMaterial3D:
			return m as StandardMaterial3D
	return null


func _on_cell_exiting(cell_key: String) -> void:
	unregister_cell(cell_key)


func _clear_pool_slot(i: int) -> void:
	_pool_owner_keys[i] = ""
	_pool_lamp_keys[i] = ""
	_pool_weights[i] = 0.0
	_pool_targets[i] = 0.0
	_lamp_pool[i].visible = false
	_lamp_pool[i].light_energy = 0.0


func unregister_cell(cell_key: String) -> int:
	if not _cell_lamps.has(cell_key):
		return 0
	var removed: int = (_cell_lamps[cell_key] as Array).size()
	_cell_lamps.erase(cell_key)
	for i in range(_lamp_pool.size()):
		if _pool_owner_keys[i] == cell_key:
			_clear_pool_slot(i)
	_last_pool_pos = Vector3.INF
	return removed


func cleanup_stale_cells() -> int:
	var removed_entries := 0
	var dead_keys: Array[String] = []
	for key in _cell_lamps.keys():
		var kept: Array[Dictionary] = []
		for rec: Dictionary in _cell_lamps[key]:
			var n: Variant = rec.get("node")
			if n != null and is_instance_valid(n):
				kept.append(rec)
			else:
				removed_entries += 1
		if kept.is_empty():
			dead_keys.append(key)
		else:
			_cell_lamps[key] = kept
	for key in dead_keys:
		_cell_lamps.erase(key)
		for i in range(_lamp_pool.size()):
			if _pool_owner_keys[i] == key:
				_clear_pool_slot(i)
	var dead_mats: Array = []
	for mat_id in _tracked_mats.keys():
		var mat: Variant = _tracked_mats[mat_id].get("mat")
		if mat == null or not is_instance_valid(mat):
			dead_mats.append(mat_id)
	for mat_id in dead_mats:
		_tracked_mats.erase(mat_id)
	return removed_entries


func _tick_lamp_fades(delta: float) -> void:
	if _lamp_pool.is_empty():
		return
	var darkness := darkness_factor(time_of_day) if enabled else 0.0
	var step := 1.0 if LAMP_FADE_SEC <= 0.001 else (maxf(delta, 0.0) / LAMP_FADE_SEC)
	for i in range(_lamp_pool.size()):
		var w := move_toward(_pool_weights[i], _pool_targets[i], step)
		_pool_weights[i] = w
		var light := _lamp_pool[i]
		if w <= 0.005 or darkness <= 0.05:
			light.visible = false
			light.light_energy = 0.0
			if _pool_targets[i] <= 0.0:
				_pool_owner_keys[i] = ""
				_pool_lamp_keys[i] = ""
		else:
			light.light_energy = LAMP_OMNI_ENERGY * darkness * w
			light.visible = true


func _update_lamp_pool(force: bool, instant_fade := false) -> void:
	if _lamp_pool.is_empty():
		return
	var darkness := darkness_factor(time_of_day) if enabled else 0.0
	if darkness <= 0.05 or _cell_lamps.is_empty():
		for i in range(_lamp_pool.size()):
			if instant_fade:
				_clear_pool_slot(i)
			else:
				_pool_targets[i] = 0.0
		if not instant_fade:
			_tick_lamp_fades(0.0)
		return
	var focus := Vector3.ZERO
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		focus = vp.get_camera_3d().global_position
	elif _driver != null and "body" in _driver and _driver.body != null:
		focus = _driver.body.global_position
	if not force and focus.distance_to(_last_pool_pos) < LAMP_POOL_MOVE_M:
		return
	_last_pool_pos = focus
	cleanup_stale_cells()

	# Build map of currently bound, active-target lamps for hysteresis bonus.
	var currently_held: Dictionary = {}
	for i in range(_pool_lamp_keys.size()):
		if not _pool_lamp_keys[i].is_empty() and _pool_targets[i] > 0.5:
			currently_held[_pool_lamp_keys[i]] = i

	var max_dist_sq := LAMP_POOL_RADIUS_M * LAMP_POOL_RADIUS_M
	var candidates: Array[Dictionary] = []
	for key in _cell_lamps.keys():
		var arr: Array = _cell_lamps[key]
		for idx in range(arr.size()):
			var rec: Dictionary = arr[idx]
			var p: Vector3 = rec.pos
			if bool(rec.get("dynamic", true)):
				var n := rec.get("node") as Node3D
				if n != null and is_instance_valid(n) and n.is_inside_tree():
					p = n.global_position
			var dsq := focus.distance_squared_to(p)
			if dsq <= max_dist_sq:
				var lamp_key := "%s|%d" % [key, idx]
				var dist := sqrt(dsq)
				var prio := dist - (LAMP_HYSTERESIS_M if currently_held.has(lamp_key) else 0.0)
				candidates.append({"key": lamp_key, "pos": p, "dist": dist, "prio": prio, "cell": key})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.prio < b.prio)

	var desired_limit := mini(_lamp_pool.size(), candidates.size())
	var desired_by_key: Dictionary = {}
	var desired_list: Array[Dictionary] = []
	for k in range(desired_limit):
		var c: Dictionary = candidates[k]
		desired_by_key[c.key] = c
		desired_list.append(c)

	# Keep existing matching slots stable; fade out evicted slots before reusing them.
	for i in range(_lamp_pool.size()):
		var held_key := _pool_lamp_keys[i]
		if held_key.is_empty():
			continue
		if desired_by_key.has(held_key):
			var c: Dictionary = desired_by_key[held_key]
			_lamp_pool[i].global_position = c.pos
			_pool_owner_keys[i] = c.cell
			_pool_targets[i] = 1.0
			if instant_fade:
				_pool_weights[i] = 1.0
		else:
			if instant_fade:
				_clear_pool_slot(i)
			else:
				_pool_targets[i] = 0.0

	# Assign newly desired lamps only into free slots (no mid-bright teleporting).
	var already_bound: Dictionary = {}
	for i in range(_pool_lamp_keys.size()):
		if not _pool_lamp_keys[i].is_empty():
			already_bound[_pool_lamp_keys[i]] = true
	for c in desired_list:
		if already_bound.has(c.key):
			continue
		var free_slot := -1
		for i in range(_lamp_pool.size()):
			if _pool_lamp_keys[i].is_empty() or (_pool_targets[i] <= 0.0 and _pool_weights[i] <= 0.01):
				free_slot = i
				break
		if free_slot == -1:
			break
		_pool_lamp_keys[free_slot] = c.key
		_pool_owner_keys[free_slot] = c.cell
		_lamp_pool[free_slot].global_position = c.pos
		_pool_targets[free_slot] = 1.0
		_pool_weights[free_slot] = 1.0 if instant_fade else 0.0
		already_bound[c.key] = true

	_tick_lamp_fades(LAMP_FADE_SEC if instant_fade else 0.0)


func pool_lamp_keys() -> Array[String]:
	var out: Array[String] = []
	for k in _pool_lamp_keys:
		if not k.is_empty():
			out.append(k)
	return out


func tracked_cell_count() -> int:
	return _cell_lamps.size()


func tracked_lamp_count() -> int:
	var total := 0
	for key in _cell_lamps.keys():
		total += (_cell_lamps[key] as Array).size()
	return total


func active_pool_light_count() -> int:
	var active := 0
	for light in _lamp_pool:
		if is_instance_valid(light) and light.visible and light.light_energy > 0.01:
			active += 1
	return active


func save_state() -> Dictionary:
	return {
		"version": VERSION,
		"enabled": enabled,
		"paused": paused,
		"time_of_day": wrap_time(time_of_day),
		"day_length_seconds": maxf(10.0, day_length_seconds),
		"speed_multiplier": speed_multiplier,
	}


func load_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	if int(state.get("version", -1)) != VERSION:
		return false
	var t: Variant = state.get("time_of_day")
	var en: Variant = state.get("enabled")
	var pa: Variant = state.get("paused")
	var dl: Variant = state.get("day_length_seconds")
	var sp: Variant = state.get("speed_multiplier")
	if not (en is bool and pa is bool and (t is float or t is int) and (dl is float or dl is int) and (sp is float or sp is int)):
		return false
	if float(dl) < 10.0 or not is_finite(float(t)) or not is_finite(float(sp)):
		return false
	enabled = en
	paused = pa
	time_of_day = wrap_time(float(t))
	day_length_seconds = float(dl)
	speed_multiplier = float(sp)
	if enabled:
		apply()
	else:
		_restore_baseline()
	state_changed.emit(enabled, time_of_day, phase_name(time_of_day))
	return true


func save_settings(path: String = settings_path) -> int:
	var cfg := ConfigFile.new()
	cfg.set_value("day_night", "state", save_state())
	return cfg.save(path)


func load_settings(path: String = settings_path) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return false
	if not cfg.has_section_key("day_night", "state"):
		return false
	return load_state(cfg.get_value("day_night", "state"))
