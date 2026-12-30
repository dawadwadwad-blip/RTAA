extends RefCounted
## Low afternoon sun and sky bounce. Keep the lightweight renderer available.
static func apply(env: Environment, sun: DirectionalLight3D, view: Viewport) -> void:
	sun.rotation_degrees = Vector3(-24, -34, 0)
	sun.light_color = Color("ffdfb7")
	sun.light_energy = 1.72
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.28
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 112.0
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.3
	sun.shadow_blur = 1.35
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_color = Color("bdd6f5")
	env.ambient_light_energy = 0.68
	env.tonemap_exposure = 0.73
	env.background_energy_multiplier = 0.72
	env.fog_density = 0.0021
	env.fog_light_color = Color("c2d1df")
	env.fog_sun_scatter = 0.18
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.99
	env.adjustment_contrast = 1.04
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssao_enabled = true
		env.ssao_radius = 1.75
		env.ssao_intensity = 2.4
		env.ssao_power = 1.5
		env.ssao_light_affect = 0.25
		env.glow_enabled = true
		env.glow_intensity = 0.26
		env.glow_hdr_threshold = 1.25
		env.glow_bloom = 0.0

static func dress_street(path: String, layer: Node) -> void:
	if not (path.get_file().begins_with("EastMain_") or layer.name.begins_with("east_main_detail_")):
		return
	var concrete := preload("res://assets/shockoe_materials/sidewalk_concrete.tres")
	for instance: MeshInstance3D in layer.find_children("*", "MeshInstance3D", true, false):
		if instance.mesh == null:
			continue
		for i in instance.mesh.get_surface_count():
			var original := instance.get_active_material(i)
			if original != null and original.resource_name in ["corridor_walk", "corridor_curb"]:
				instance.set_surface_override_material(i, concrete)
			elif original != null and original.resource_name in ["East Main leaf", "East Main leaf_light"]:
				var leaves := ShaderMaterial.new()
				leaves.shader = preload("res://art_style/street_foliage.gdshader")
				leaves.set_shader_parameter("tint", Color("79934a") if original.resource_name.ends_with("light") else Color("476937"))
				instance.set_surface_override_material(i, leaves)
			elif original is StandardMaterial3D and original.resource_name == "East Main glass":
				var pane := original.duplicate() as StandardMaterial3D
				pane.roughness = 0.18
				pane.metallic = 0.38
				pane.albedo_color = Color("294253")
				instance.set_surface_override_material(i, pane)
