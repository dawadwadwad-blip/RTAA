shader_type spatial;
#include "res://art_style/survey_finish.gdshaderinc"

uniform sampler2D aerial : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 bank_origin;
uniform vec2 bank_along;
uniform vec4 bank_bounds;
uniform vec3 grass_light : source_color = vec3(0.39, 0.44, 0.23);
uniform vec3 grass_dark : source_color = vec3(0.27, 0.33, 0.19);
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 offset = world_xz - bank_origin;
	vec2 across = vec2(-bank_along.y, bank_along.x);
	vec2 local = vec2(dot(offset, bank_along), dot(offset, across));
	float near_edge = smoothstep(0.0, 1.8, min(local.x - bank_bounds.x, local.y - bank_bounds.y));
	float mask = near_edge * smoothstep(0.0, 6.0, min(bank_bounds.z - local.x, bank_bounds.w - local.y));
	float broad = 0.48 + 0.18 * sin(local.x * 0.38 + local.y * 0.17)
		+ 0.15 * sin(local.y * 0.70 - local.x * 0.11);
	float flecks = 0.045 * sin(local.x * 41.0 + local.y * 22.0) * sin(local.y * 26.0);
	ALBEDO = mix(survey_finish(texture(aerial, UV).rgb, world_xz), mix(grass_dark, grass_light, broad + flecks), mask);
	ROUGHNESS = 0.96;
}
