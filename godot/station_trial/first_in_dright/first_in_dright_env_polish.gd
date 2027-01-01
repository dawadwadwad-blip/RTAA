extends RefCounted
## Late-PS2 / early-PS3 environment, lighting, surface detail and launch-event
## staging for the standalone "First in Dright" mission.
##
## Replaces the bare placeholder boxes with cohesive procedural materials,
## architectural obstacle replacements matching RULES.OBSTACLES bounds, the
## copied launch-event prop scenes wired to the Gothic Earl's Mustard brand
## kit SVGs, and rolling Virginia horizon hills with stylized tree clusters.

const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")
const MESH_BATCH := preload("res://first_in_dright/first_in_dright_mesh_batch.gd")

const PROP_DIR := "res://first_in_dright/assets/launch_event/props/"
const BRAND_DIR := "res://first_in_dright/assets/brand/"

const ARCH_SCENE := PROP_DIR + "ceremony_arch.tscn"
const BOTTLE_SCENE := PROP_DIR + "ceremonial_mustard_bottle.tscn"
const PODIUM_SCENE := PROP_DIR + "press_podium.tscn"
const SOLAR_STAND_SCENE := PROP_DIR + "solar_demo_stand.tscn"
const BARRIER_SCENE := PROP_DIR + "spectator_barrier.tscn"
const BANNER_SCENE := PROP_DIR + "sponsor_banner.tscn"
const CHAIR_SCENE := PROP_DIR + "folding_chair.tscn"
const CAMERA_SCENE := PROP_DIR + "portable_camera.tscn"


static func build(environment_root: Node3D, sponsor: String, title: String) -> void:
	_setup_lighting_and_sky(environment_root)

	var ground_group := Node3D.new()
	ground_group.name = "StaticGroundAndRunway"
	environment_root.add_child(ground_group)
	_build_ground_and_surfaces(ground_group)
	MESH_BATCH.merge_by_material(ground_group, "MergedGround", -1.0, true, false)
	_reparent_children_and_free(ground_group, environment_root)

	var arch_group := Node3D.new()
	arch_group.name = "StartArchAndStaging"
	environment_root.add_child(arch_group)
	_build_start_arch_and_staging(arch_group, sponsor, title)

	_build_obstacles(environment_root, sponsor)

	var horizon_group := Node3D.new()
	horizon_group.name = "StaticHorizon"
	environment_root.add_child(horizon_group)
	_build_horizon_and_trees(horizon_group)
	MESH_BATCH.merge_by_material(horizon_group, "MergedHorizon", -1.0, false, false)
	_reparent_children_and_free(horizon_group, environment_root)


static func _reparent_children_and_free(source: Node3D, target: Node3D) -> void:
	for child in source.get_children():
		source.remove_child(child)
		target.add_child(child)
	source.free()


static func _setup_lighting_and_sky(root: Node3D) -> void:
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	# Late-afternoon Virginia golden-hour sky with warm horizon haze.
	sky_mat.sky_top_color = Color(0.18, 0.40, 0.72)
	sky_mat.sky_horizon_color = Color(0.84, 0.80, 0.70)
	sky_mat.ground_horizon_color = Color(0.68, 0.70, 0.60)
	sky_mat.ground_bottom_color = Color(0.20, 0.28, 0.18)
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.08
	sky.sky_material = sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.04
	env.tonemap_white = 1.15
	# Subtle warm atmospheric distance fog gives huge late-PS2/PS3 depth.
	env.fog_enabled = true
	env.fog_light_color = Color(0.82, 0.81, 0.74)
	env.fog_light_energy = 0.85
	env.fog_sun_scatter = 0.25
	env.fog_density = 0.0028
	env.fog_sky_affect = 0.18

	world_env.environment = env
	root.add_child(world_env)

	# Warm golden-hour key sun.
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-34.0, -38.0, 0.0)
	sun.light_color = Color(1.0, 0.92, 0.76)
	sun.light_energy = 1.28
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.72
	sun.directional_shadow_max_distance = 190.0
	root.add_child(sun)

	# Soft cool bounce fill light (no shadows) to separate shadowed hulls.
	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-22.0, 145.0, 0.0)
	fill.light_color = Color(0.72, 0.84, 1.0)
	fill.light_energy = 0.28
	fill.shadow_enabled = false
	root.add_child(fill)


static func _build_ground_and_surfaces(root: Node3D) -> void:
	# Mowed Virginia airfield turf with subtle alternating strips.
	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_texture = _make_grass_texture()
	grass_mat.roughness = 0.96
	grass_mat.uv1_scale = Vector3(18.0, 26.0, 1.0)
	_add_box_mat(root, "TestField", Vector3(0.0, -0.5, 145.0), Vector3(440.0, 1.0, 560.0), grass_mat, false)

	# Weathered asphalt start pad & launch apron.
	var asphalt_mat := StandardMaterial3D.new()
	asphalt_mat.albedo_texture = _make_asphalt_texture()
	asphalt_mat.roughness = 0.86
	asphalt_mat.uv1_scale = Vector3(2.0, 6.0, 1.0)
	_add_box_mat(root, "StartPad", Vector3(0.0, -0.04, 12.0), Vector3(20.0, 0.08, 60.0), asphalt_mat, false)

	# Painted white edge lines & starting grid box on the apron.
	var line_mat := _mat(Color(0.92, 0.90, 0.84), 0.72)
	for side in [-1.0, 1.0]:
		_add_box_mat(root, "ApronEdgeLine", Vector3(float(side) * 8.4, 0.015, 12.0), Vector3(0.32, 0.02, 56.0), line_mat, false)
	_add_box_mat(root, "StartLine", Vector3(0.0, 0.018, 2.6), Vector3(9.6, 0.02, 0.55), _mat(Color(0.94, 0.74, 0.14), 0.65), false)
	_add_box_mat(root, "CenterlineStripe", Vector3(0.0, 0.016, 15.0), Vector3(0.28, 0.02, 24.0), line_mat, false)

	# Ribbed safety-orange launch ramp with chevron deck & mustard rails.
	var ramp_angle := atan(RULES.RAMP_SLOPE)
	var ramp_length := sqrt(pow(RULES.RAMP_END_Z - RULES.RAMP_START_Z, 2.0) + pow(RULES.RAMP_HEIGHT, 2.0))
	var ramp_mat := StandardMaterial3D.new()
	ramp_mat.albedo_texture = _make_ramp_texture()
	ramp_mat.roughness = 0.68
	ramp_mat.metallic = 0.22
	ramp_mat.uv1_scale = Vector3(1.0, 4.0, 1.0)
	var ramp := _add_box_mat(root, "LaunchRamp",
		Vector3(0.0, RULES.RAMP_HEIGHT * 0.5 - 0.28, (RULES.RAMP_START_Z + RULES.RAMP_END_Z) * 0.5),
		Vector3(RULES.RAMP_WIDTH, 0.6, ramp_length), ramp_mat, true)
	ramp.rotation.x = -ramp_angle

	# Dark steel support trusses beneath the launch ramp so it feels engineered.
	var steel_mat := _mat(Color(0.18, 0.20, 0.23), 0.55, 0.0, 0.55)
	for tz in [38.0, 46.0, 54.0, 59.0]:
		var t_ramp: float = clampf((float(tz) - RULES.RAMP_START_Z) / (RULES.RAMP_END_Z - RULES.RAMP_START_Z), 0.0, 1.0)
		var h: float = t_ramp * RULES.RAMP_HEIGHT - 0.35
		if h > 0.6:
			for sx in [-4.0, 4.0]:
				_add_box_mat(root, "RampSupport", Vector3(sx, h * 0.5, tz), Vector3(0.55, h, 0.55), steel_mat, true)
			_add_box_mat(root, "RampCrossBrace", Vector3(0.0, h * 0.5, tz), Vector3(8.0, 0.32, 0.32), steel_mat, false)

	var rail_mat := _mat(Color(0.92, 0.72, 0.12), 0.48, 0.0, 0.35)
	for side in [-1.0, 1.0]:
		var rail := _add_box_mat(root, "RampRail",
			Vector3(float(side) * (RULES.RAMP_WIDTH * 0.5 - 0.18), RULES.RAMP_HEIGHT * 0.5 + 0.06,
				(RULES.RAMP_START_Z + RULES.RAMP_END_Z) * 0.5),
			Vector3(0.36, 0.42, ramp_length), rail_mat, true)
		rail.rotation.x = -ramp_angle
	_add_box_mat(root, "RampBaseStripe", Vector3(0.0, 0.08, RULES.RAMP_START_Z - 0.5),
		Vector3(RULES.RAMP_WIDTH, 0.12, 0.9), rail_mat, false)

	# Weathered Earl's Mustard yellow landing runway with subtle tire skid marks.
	var runway_mat := StandardMaterial3D.new()
	runway_mat.albedo_texture = _make_runway_texture()
	runway_mat.roughness = 0.72
	runway_mat.uv1_scale = Vector3(1.0, 6.0, 1.0)
	_add_box_mat(root, "YellowRunway",
		Vector3(0.0, 0.06, (RULES.RUNWAY_Z_START + RULES.RUNWAY_Z_END) * 0.5),
		Vector3(RULES.RUNWAY_HALF_WIDTH * 2.0, 0.12, RULES.RUNWAY_Z_END - RULES.RUNWAY_Z_START),
		runway_mat, false)

	# Subtle dark border curbs + painted runway centerline dashes & threshold bars.
	var ink_mat := _mat(Color(0.16, 0.15, 0.10), 0.88)
	var dash_z := RULES.RUNWAY_Z_START + 8.0
	while dash_z <= RULES.RUNWAY_Z_END - 8.0:
		_add_box_mat(root, "RunwayDash", Vector3(0.0, 0.13, dash_z),
			Vector3(0.55, 0.03, 4.8), ink_mat, false)
		dash_z += 10.0
	for end_z in [RULES.RUNWAY_Z_START + 3.0, RULES.RUNWAY_Z_END - 3.0]:
		for bar in range(-2, 3):
			_add_box_mat(root, "ThresholdBar",
				Vector3(float(bar) * 4.0, 0.13, end_z), Vector3(2.2, 0.03, 3.0), ink_mat, false)
	for side in [-1.0, 1.0]:
		_add_box_mat(root, "RunwayEdgeTrim",
			Vector3(float(side) * (RULES.RUNWAY_HALF_WIDTH - 0.35), 0.125, (RULES.RUNWAY_Z_START + RULES.RUNWAY_Z_END) * 0.5),
			Vector3(0.55, 0.03, RULES.RUNWAY_Z_END - RULES.RUNWAY_Z_START), ink_mat, false)

	# Raised runway edge marker lights on dark stalks.
	var light_mat := _mat(Color(1.0, 0.92, 0.42), 0.35, 1.15)
	for side in [-1.0, 1.0]:
		var light_z := RULES.RUNWAY_Z_START
		while light_z <= RULES.RUNWAY_Z_END:
			var x := float(side) * (RULES.RUNWAY_HALF_WIDTH + 1.0)
			_add_box_mat(root, "RunwayLightPost", Vector3(x, 0.38, light_z), Vector3(0.14, 0.76, 0.14), steel_mat, false)
			_add_box_mat(root, "RunwayEdgeLight", Vector3(x, 0.82, light_z), Vector3(0.46, 0.42, 0.46), light_mat, false)
			light_z += 20.0

	# Approach windsock pole near runway threshold (outside collision envelope).
	var pole_x := -17.5
	var pole_z := RULES.RUNWAY_Z_START - 6.0
	_add_box_mat(root, "WindsockPole", Vector3(pole_x, 3.2, pole_z), Vector3(0.18, 6.4, 0.18), steel_mat, false)
	var orange_mat := _mat(Color(0.92, 0.36, 0.10), 0.65)
	var white_mat := _mat(Color(0.95, 0.94, 0.90), 0.68)
	for i in range(4):
		var c_mat := orange_mat if i % 2 == 0 else white_mat
		var cyl := MeshInstance3D.new()
		cyl.name = "WindsockSeg_%d" % i
		var cm := CylinderMesh.new()
		cm.top_radius = 0.28 - float(i) * 0.045
		cm.bottom_radius = 0.32 - float(i) * 0.045
		cm.height = 0.65
		cm.radial_segments = 10
		cyl.mesh = cm
		cyl.material_override = c_mat
		cyl.position = Vector3(pole_x + 0.55 + float(i) * 0.62, 6.1, pole_z)
		cyl.rotation_degrees = Vector3(0.0, 0.0, -90.0)
		root.add_child(cyl)


static func _build_start_arch_and_staging(root: Node3D, sponsor: String, title: String) -> void:
	# Wide Gothic Earl's Mustard steel truss arch over the start pad (high & wide
	# so the chase camera passes underneath cleanly with zero clipping).
	var brass_mat := _mat(Color(0.83, 0.63, 0.09), 0.38, 0.0, 0.45)
	var burgundy_mat := _mat(Color(0.46, 0.06, 0.12), 0.48)
	var dark_mat := _mat(Color(0.14, 0.14, 0.16), 0.58, 0.0, 0.4)

	for side in [-1.0, 1.0]:
		var px := float(side) * 8.8
		_add_box_mat(root, "StartArchPost", Vector3(px, 4.9, 22.0), Vector3(0.65, 9.8, 0.65), brass_mat, true)
		_add_box_mat(root, "StartArchBase", Vector3(px, 0.45, 22.0), Vector3(1.4, 0.9, 1.4), dark_mat, true)
		_add_box_mat(root, "StartArchCollar", Vector3(px, 9.3, 22.0), Vector3(0.92, 0.45, 0.92), burgundy_mat, false)
	_add_box_mat(root, "StartArchBeam", Vector3(0.0, 9.9, 22.0), Vector3(19.0, 0.65, 0.72), dark_mat, true)
	_add_box_mat(root, "StartArchHeader", Vector3(0.0, 11.15, 22.0), Vector3(14.8, 2.2, 0.28), burgundy_mat, true)
	_add_box_mat(root, "StartArchFrameTop", Vector3(0.0, 12.28, 22.0), Vector3(15.2, 0.22, 0.36), brass_mat, false)
	_add_box_mat(root, "StartArchFrameBot", Vector3(0.0, 10.02, 22.0), Vector3(15.2, 0.22, 0.36), brass_mat, false)

	# Gothic Earl's Mustard event-banner SVG facing the player on start pad.
	var banner_tex := _load_tex(BRAND_DIR + "event-banner.svg")
	if banner_tex != null:
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_texture = banner_tex
		b_mat.roughness = 0.55
		var quad := MeshInstance3D.new()
		quad.name = "StartArchBannerGraphic"
		var qm := QuadMesh.new()
		qm.size = Vector2(12.2, 2.0)
		quad.mesh = qm
		quad.material_override = b_mat
		quad.position = Vector3(0.0, 11.15, 21.82)
		quad.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		root.add_child(quad)
	else:
		_add_label(root, "SponsorBanner", sponsor.to_upper(), Vector3(0.0, 11.4, 21.8), Color(0.95, 0.80, 0.22), PI, 0.011)

	_add_label(root, "CourseSign", "%s · TEST COURSE" % title.to_upper(), Vector3(0.0, 9.88, 21.6),
		Color(0.96, 0.94, 0.88), PI, 0.0055)

	# Merge the steel truss arch into one MeshInstance3D per material before
	# adding the instanced/batched launch-event props.
	MESH_BATCH.merge_by_material(root, "MergedStartArch", -1.0, true, false)

	# Instance the hero Launch-Event props (Gothic Earl's Mustard SVGs) with LOD culling.
	_place_prop(root, ARCH_SCENE, "LaunchEventArchLeft", Vector3(-16.5, 0.0, 14.0), 65.0, 1.0, 190.0)
	_place_prop(root, PODIUM_SCENE, "PressPodium_R", Vector3(12.2, 0.0, 10.0), -110.0, 1.05, 130.0)
	_place_prop(root, SOLAR_STAND_SCENE, "SolarDemoStand_L", Vector3(-12.6, 0.0, 7.5), 115.0, 1.05, 130.0)

	# Batch repeated Launch-Event decorations into MultiMeshInstance3D groups.
	MESH_BATCH.batch_prop_scene(root, BOTTLE_SCENE, "BatchedMustardBottles", [
		_xf(Vector3(-11.4, 0.0, 19.5), -20.0, 1.15),
		_xf(Vector3(11.4, 0.0, 19.5), 20.0, 1.15),
	], 190.0, false, false)

	MESH_BATCH.batch_prop_scene(root, BANNER_SCENE, "BatchedSponsorBanners", [
		_xf(Vector3(-11.2, 0.0, 2.0), 90.0, 1.0),
		_xf(Vector3(11.2, 0.0, 2.0), -90.0, 1.0),
		_xf(Vector3(-11.2, 0.0, 14.0), 90.0, 1.0),
		_xf(Vector3(11.2, 0.0, 14.0), -90.0, 1.0),
		_xf(Vector3(24.0, 0.0, 90.0), -90.0, 1.2),
		_xf(Vector3(24.0, 0.0, 106.0), -90.0, 1.2),
	], 190.0, true, false)

	var barrier_xfs: Array[Transform3D] = []
	for bz in [4.0, 9.0, 14.0, 24.0, 29.0]:
		barrier_xfs.append(_xf(Vector3(-10.2, 0.0, bz), 90.0, 1.0))
		barrier_xfs.append(_xf(Vector3(10.2, 0.0, bz), -90.0, 1.0))
	MESH_BATCH.batch_prop_scene(root, BARRIER_SCENE, "BatchedBarriers", barrier_xfs, 130.0, true, false)

	var chair_xfs: Array[Transform3D] = []
	for cz in [6.0, 8.2, 10.4, 12.6]:
		chair_xfs.append(_xf(Vector3(14.8, 0.0, cz), -90.0, 1.0))
	MESH_BATCH.batch_prop_scene(root, CHAIR_SCENE, "BatchedChairs", chair_xfs, 100.0, true, false)

	MESH_BATCH.batch_prop_scene(root, CAMERA_SCENE, "BatchedCameras", [
		_xf(Vector3(13.2, 0.0, 4.5), -135.0, 1.05),
		_xf(Vector3(-13.2, 0.0, 16.5), 135.0, 1.05),
	], 110.0, true, false)


static func _build_obstacles(root: Node3D, sponsor: String) -> void:
	for obstacle: Dictionary in RULES.OBSTACLES:
		var id := String(obstacle.id)
		var center: Vector3 = obstacle.center
		var half: Vector3 = obstacle.half
		var holder := Node3D.new()
		holder.name = "Obstacle_" + id
		holder.position = center
		root.add_child(holder)

		match id:
			"press_stand":
				_build_press_stand(holder, half, sponsor)
			"workshop":
				_build_workshop(holder, half)
			"radio_mast":
				_build_radio_mast(holder, half)
			"barn":
				_build_barn(holder, half)
			_:
				_add_box_mat(holder, "Body", Vector3.ZERO, half * 2.0, _mat(Color(0.5, 0.5, 0.5), 0.85), true)
		MESH_BATCH.merge_by_material(holder, "Merged_" + id, -1.0, true, false)


## Covered Earl's Mustard media grandstand matching half = (7, 3.5, 6).
static func _build_press_stand(parent: Node3D, half: Vector3, sponsor: String) -> void:
	var timber := _mat(Color(0.36, 0.25, 0.16), 0.82)
	var steel := _mat(Color(0.18, 0.20, 0.23), 0.52, 0.0, 0.55)
	var roof_mat := _mat(Color(0.46, 0.06, 0.12), 0.58) # Gothic burgundy canopy
	var deck_mat := _mat(Color(0.76, 0.72, 0.64), 0.78)
	var mustard := _mat(Color(0.84, 0.63, 0.09), 0.45)

	# Concrete/timber riser base
	_add_box_mat(parent, "Base", Vector3(0.0, -half.y + 1.1, 0.0), Vector3(half.x * 2.0, 2.2, half.z * 2.0), timber, true)
	# Tiered viewing deck & back wall
	_add_box_mat(parent, "Deck", Vector3(0.0, -half.y + 2.35, 0.0), Vector3(half.x * 2.0 + 0.2, 0.35, half.z * 2.0 + 0.2), deck_mat, true)
	_add_box_mat(parent, "BackWall", Vector3(half.x - 0.35, 0.7, 0.0), Vector3(0.7, half.y * 1.4, half.z * 2.0), timber, true)
	# Side windscreens
	for sz in [-1.0, 1.0]:
		_add_box_mat(parent, "SideWall", Vector3(1.2, 0.7, float(sz) * (half.z - 0.35)), Vector3(half.x * 1.5, half.y * 1.3, 0.5), timber, true)
	# Support columns & overhanging roof canopy
	for cx in [-half.x + 0.45, half.x - 0.45]:
		for cz in [-half.z + 0.45, 0.0, half.z - 0.45]:
			_add_box_mat(parent, "Column", Vector3(cx, 0.6, cz), Vector3(0.38, half.y * 1.7, 0.38), steel, true)
	_add_box_mat(parent, "Roof", Vector3(0.0, half.y - 0.25, 0.0), Vector3(half.x * 2.0 + 0.8, 0.5, half.z * 2.0 + 0.8), roof_mat, true)
	_add_box_mat(parent, "RoofTrim", Vector3(-half.x - 0.35, half.y - 0.25, 0.0), Vector3(0.18, 0.58, half.z * 2.0 + 0.9), mustard, false)
	# Front railing facing the runway
	_add_box_mat(parent, "Rail", Vector3(-half.x + 0.15, -0.35, 0.0), Vector3(0.16, 0.16, half.z * 1.95), mustard, false)

	var banner_tex := _load_tex(BRAND_DIR + "event-banner.svg")
	if banner_tex != null:
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_texture = banner_tex
		b_mat.roughness = 0.55
		var q := MeshInstance3D.new()
		q.name = "PressBannerGraphic"
		var qm := QuadMesh.new()
		qm.size = Vector2(half.z * 1.85, 2.05)
		q.mesh = qm
		q.material_override = b_mat
		q.position = Vector3(-half.x - 0.06, -half.y + 1.25, 0.0)
		q.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		parent.add_child(q)
	else:
		_add_label(parent, "PressBanner", sponsor.to_upper(), Vector3(-half.x - 0.1, 2.0, 0.0), Color(0.95, 0.80, 0.22), -PI * 0.5, 0.009)
	_add_label(parent, "PressLabel", "PRESS STAND", Vector3(-half.x - 0.15, half.y - 0.2, 0.0), Color(0.98, 0.96, 0.90), -PI * 0.5, 0.0065)


## Virginia corrugated hangar/workshop matching half = (8, 5, 8).
static func _build_workshop(parent: Node3D, half: Vector3) -> void:
	var siding := _mat(Color(0.68, 0.65, 0.58), 0.78)
	var trim := _mat(Color(0.28, 0.24, 0.20), 0.76)
	var roof := _mat(Color(0.32, 0.36, 0.40), 0.52, 0.0, 0.55)
	var door := _mat(Color(0.22, 0.25, 0.28), 0.60, 0.0, 0.40)
	var win := _mat(Color(0.92, 0.86, 0.64), 0.25, 0.35)

	_add_box_mat(parent, "Walls", Vector3(0.0, -0.5, 0.0), Vector3(half.x * 2.0, half.y * 2.0 - 1.0, half.z * 2.0), siding, true)
	_add_box_mat(parent, "Foundation", Vector3(0.0, -half.y + 0.4, 0.0), Vector3(half.x * 2.0 + 0.3, 0.8, half.z * 2.0 + 0.3), trim, false)
	# Pitched metal roof overhang
	for side in [-1.0, 1.0]:
		var slope := _add_box_mat(parent, "RoofSlope", Vector3(float(side) * (half.x * 0.52), half.y - 0.25, 0.0),
			Vector3(half.x * 1.18, 0.38, half.z * 2.0 + 1.0), roof, true)
		slope.rotation_degrees = Vector3(0.0, 0.0, float(side) * -14.0)
	# Roll-up hangar bay door facing the runway (+X side)
	_add_box_mat(parent, "BayDoor", Vector3(half.x + 0.06, -1.35, 0.0), Vector3(0.22, 5.2, 7.6), door, false)
	_add_box_mat(parent, "DoorFrame", Vector3(half.x + 0.08, 1.35, 0.0), Vector3(0.28, 0.35, 8.2), trim, false)
	# Warm clerestory windows along the east facade
	for wz in [-4.5, -1.5, 1.5, 4.5]:
		_add_box_mat(parent, "Window", Vector3(half.x + 0.08, 2.75, wz), Vector3(0.14, 1.1, 1.8), win, false)


## Open steel lattice radio mast matching half = (2, 16, 2).
static func _build_radio_mast(parent: Node3D, half: Vector3) -> void:
	var red_steel := _mat(Color(0.76, 0.20, 0.16), 0.52, 0.0, 0.50)
	var white_steel := _mat(Color(0.92, 0.90, 0.86), 0.55, 0.0, 0.45)
	var shed_mat := _mat(Color(0.62, 0.60, 0.56), 0.82)
	var beacon_mat := _mat(Color(1.0, 0.20, 0.12), 0.25, 2.2)

	# Utility shack at the base
	_add_box_mat(parent, "BaseShed", Vector3(0.0, -half.y + 1.4, 0.0), Vector3(half.x * 1.9, 2.8, half.z * 1.9), shed_mat, true)
	# 4 corner legs rising full height
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_mat(parent, "Leg", Vector3(float(sx) * 1.25, 0.0, float(sz) * 1.25), Vector3(0.32, half.y * 2.0, 0.32), red_steel, true)
	# Alternating aviation red/white horizontal bracing tiers
	var tiers := 7
	for t in range(tiers):
		var ty := -half.y + 4.0 + float(t) * ((half.y * 2.0 - 5.0) / float(tiers - 1))
		var t_mat := white_steel if t % 2 == 0 else red_steel
		_add_box_mat(parent, "RingX1", Vector3(0.0, ty, 1.25), Vector3(2.6, 0.24, 0.24), t_mat, false)
		_add_box_mat(parent, "RingX2", Vector3(0.0, ty, -1.25), Vector3(2.6, 0.24, 0.24), t_mat, false)
		_add_box_mat(parent, "RingZ1", Vector3(1.25, ty, 0.0), Vector3(0.24, 0.24, 2.6), t_mat, false)
		_add_box_mat(parent, "RingZ2", Vector3(-1.25, ty, 0.0), Vector3(0.24, 0.24, 2.6), t_mat, false)
	# Top antenna whip & aviation beacon
	_add_box_mat(parent, "Whip", Vector3(0.0, half.y + 1.2, 0.0), Vector3(0.18, 2.4, 0.18), white_steel, false)
	_add_box_mat(parent, "MastBeacon", Vector3(0.0, half.y + 2.6, 0.0), Vector3(0.95, 0.95, 0.95), beacon_mat, false)


## Stylized Virginia red gambrel-roof barn matching half = (9, 5, 13).
static func _build_barn(parent: Node3D, half: Vector3) -> void:
	var barn_red := _mat(Color(0.58, 0.15, 0.12), 0.84)
	var cream := _mat(Color(0.95, 0.92, 0.84), 0.72)
	var roof_tin := _mat(Color(0.36, 0.39, 0.42), 0.48, 0.0, 0.58)

	# Main barn body
	_add_box_mat(parent, "MainWalls", Vector3(0.0, -0.8, 0.0), Vector3(half.x * 2.0, half.y * 2.0 - 1.6, half.z * 2.0), barn_red, true)
	# Pitched standing-seam tin roof
	for side in [-1.0, 1.0]:
		var slope := _add_box_mat(parent, "RoofSlope", Vector3(float(side) * (half.x * 0.52), half.y - 0.35, 0.0),
			Vector3(half.x * 1.18, 0.38, half.z * 2.0 + 0.9), roof_tin, true)
		slope.rotation_degrees = Vector3(0.0, 0.0, float(side) * -20.0)
	# Cream corner trim posts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_mat(parent, "CornerTrim", Vector3(float(sx) * (half.x - 0.05), -0.8, float(sz) * (half.z - 0.05)),
				Vector3(0.45, half.y * 2.0 - 1.5, 0.45), cream, false)
	# Front sliding barn door & hayloft shutter facing runway (-X side)
	_add_box_mat(parent, "BarnDoor", Vector3(-half.x - 0.06, -2.0, 0.0), Vector3(0.22, 5.2, 6.2), barn_red, false)
	_add_box_mat(parent, "BarnDoorFrame", Vector3(-half.x - 0.08, 0.65, 0.0), Vector3(0.26, 0.36, 6.8), cream, false)
	_add_box_mat(parent, "DoorCross1", Vector3(-half.x - 0.14, -2.0, 0.0), Vector3(0.12, 0.28, 6.6), cream, false)
	_add_box_mat(parent, "HayloftShutter", Vector3(-half.x - 0.08, 2.5, 0.0), Vector3(0.22, 1.8, 2.6), cream, false)


## Layered rolling Virginia hills + stylized low-poly deciduous tree clusters.
static func _build_horizon_and_trees(root: Node3D) -> void:
	var hill_near := _mat(Color(0.30, 0.42, 0.26), 0.96)
	var hill_far := _mat(Color(0.38, 0.48, 0.42), 0.98)

	# Distant rolling hills encircling the airfield cleanly beyond course bounds.
	var hill_defs := [
		Vector3(-120.0, 8.0, 320.0), Vector3(10.0, 12.0, 365.0), Vector3(135.0, 9.0, 315.0),
		Vector3(-175.0, 10.0, 180.0), Vector3(185.0, 11.0, 175.0),
		Vector3(-165.0, 9.0, 40.0), Vector3(170.0, 10.0, 45.0),
		Vector3(-60.0, 9.0, -95.0), Vector3(85.0, 11.0, -90.0),
	]
	for i in range(hill_defs.size()):
		var h_mesh := SphereMesh.new()
		h_mesh.radius = 62.0 + float(i % 3) * 18.0
		h_mesh.height = 44.0 + float(i % 2) * 14.0
		h_mesh.radial_segments = 14
		h_mesh.rings = 6
		var h := MeshInstance3D.new()
		h.name = "BackdropHill_%d" % i
		h.mesh = h_mesh
		h.material_override = hill_far if i % 2 == 0 else hill_near
		h.position = hill_defs[i] - Vector3(0.0, 16.0, 0.0)
		h.scale = Vector3(1.5, 0.65, 1.0)
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(h)

	# Stylized low-poly deciduous tree line framing the airfield edges.
	var trunk_mat := _mat(Color(0.30, 0.21, 0.14), 0.92)
	var leaf_a := _mat(Color(0.24, 0.42, 0.20), 0.92)
	var leaf_b := _mat(Color(0.32, 0.49, 0.22), 0.92)
	var tree_spots: Array[Vector3] = []
	for tz in [12.0, 42.0, 74.0, 118.0, 172.0, 224.0, 272.0]:
		tree_spots.append(Vector3(-66.0 - fmod(tz * 1.3, 18.0), 0.0, tz))
		tree_spots.append(Vector3(68.0 + fmod(tz * 1.7, 16.0), 0.0, tz + 8.0))
	for tx in [-42.0, -18.0, 16.0, 44.0]:
		tree_spots.append(Vector3(tx, 0.0, 286.0))
	for i in range(tree_spots.size()):
		var at := tree_spots[i]
		var scale_f := 0.85 + float(i % 4) * 0.18
		var t_trunk := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.28 * scale_f
		cm.bottom_radius = 0.42 * scale_f
		cm.height = 3.8 * scale_f
		cm.radial_segments = 7
		t_trunk.mesh = cm
		t_trunk.material_override = trunk_mat
		t_trunk.position = at + Vector3(0.0, 1.9 * scale_f, 0.0)
		t_trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(t_trunk)

		var crown := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 2.8 * scale_f
		sm.height = 4.6 * scale_f
		sm.radial_segments = 9
		sm.rings = 5
		crown.mesh = sm
		crown.material_override = leaf_a if i % 2 == 0 else leaf_b
		crown.position = at + Vector3(0.0, 4.9 * scale_f, 0.0)
		crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(crown)


static func _xf(pos: Vector3, yaw_deg: float, scale_f: float) -> Transform3D:
	var basis := Basis.from_euler(Vector3(0.0, deg_to_rad(yaw_deg), 0.0)).scaled(Vector3.ONE * scale_f)
	return Transform3D(basis, pos)


static func _place_prop(parent: Node3D, scene_path: String, node_name: String,
		pos: Vector3, yaw_deg: float, scale_f: float, vis_end := 190.0) -> void:
	if not ResourceLoader.exists(scene_path):
		return
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return
	inst.name = node_name
	inst.position = pos
	inst.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	inst.scale = Vector3.ONE * scale_f
	parent.add_child(inst)
	if vis_end > 0.0:
		_apply_vis_end(inst, vis_end)


static func _apply_vis_end(node: Node, vis_end: float) -> void:
	if node is GeometryInstance3D:
		var geom := node as GeometryInstance3D
		geom.visibility_range_end = vis_end
		geom.visibility_range_end_margin = minf(16.0, vis_end * 0.12)
		geom.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	for child in node.get_children():
		_apply_vis_end(child, vis_end)


static func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func _add_box_mat(parent: Node3D, label: String, center: Vector3, size: Vector3,
		mat: Material, cast_shadow: bool) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.name = label
	inst.mesh = mesh
	inst.position = center
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(inst)
	return inst


static func _add_label(parent: Node3D, label: String, text: String, at: Vector3, color: Color,
		yaw: float, pixel_size: float) -> Label3D:
	var node := Label3D.new()
	node.name = label
	node.text = text
	node.font_size = 96
	node.pixel_size = pixel_size
	node.modulate = color
	node.outline_size = 14
	node.outline_modulate = Color(0.10, 0.07, 0.02)
	node.position = at
	node.rotation.y = yaw
	parent.add_child(node)
	return node


static func _mat(color: Color, roughness := 0.85, emission := 0.0, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


# --- Procedural seamless surface textures (modest 128x128 budget) ---

static func _make_grass_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var a := Color(0.28, 0.44, 0.21)
	var b := Color(0.33, 0.49, 0.24)
	for y in range(size):
		var stripe := (y / 32) % 2 == 0
		for x in range(size):
			var n := float((x * 37 + y * 91 + (x ^ y) * 13) & 31) / 31.0 - 0.5
			var col := (a if stripe else b)
			col = Color(clampf(col.r + n * 0.05, 0.0, 1.0), clampf(col.g + n * 0.06, 0.0, 1.0), clampf(col.b + n * 0.04, 0.0, 1.0))
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_asphalt_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var base := Color(0.22, 0.23, 0.25)
	for y in range(size):
		for x in range(size):
			var n := float((x * 53 + y * 97 + (x * y) * 7) & 31) / 31.0 - 0.5
			var c := clampf(base.r + n * 0.075, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, c + 0.008, c + 0.018))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_ramp_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var orange := Color(0.84, 0.36, 0.08)
	var dark := Color(0.68, 0.26, 0.06)
	var chevron := Color(0.95, 0.78, 0.14)
	for y in range(size):
		for x in range(size):
			var dx := absi(x - size / 2)
			var band := (y + dx / 2) % 32
			var col := orange if (y % 8 < 4) else dark
			if band < 6 and dx < 54:
				col = chevron
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_runway_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var yellow := Color(0.88, 0.72, 0.14)
	for y in range(size):
		for x in range(size):
			var n := float((x * 41 + y * 83 + (x ^ y) * 19) & 31) / 31.0 - 0.5
			var col := Color(clampf(yellow.r + n * 0.06, 0.0, 1.0), clampf(yellow.g + n * 0.06, 0.0, 1.0), clampf(yellow.b + n * 0.04, 0.0, 1.0))
			# Subtle twin tire rubber touchdown streaks
			if (x > 36 and x < 48) or (x > 80 and x < 92):
				var streak := 0.12 + 0.06 * sin(float(y) * 0.18)
				col = col.lerp(Color(0.24, 0.22, 0.16), streak)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
