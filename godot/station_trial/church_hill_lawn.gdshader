shader_type spatial;
#include "res://art_style/survey_finish.gdshaderinc"

uniform sampler2D aerial : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 lawn_xz;
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 source = survey_finish(texture(aerial, UV).rgb, world_xz);
	vec2 edge = min(world_xz - lawn_xz.xy, lawn_xz.zw - world_xz);
	float mask = smoothstep(0.0, 5.0, min(edge.x, edge.y));
	float luminance = dot(source, vec3(0.2126, 0.7152, 0.0722));
	float pale = smoothstep(0.18, 0.76, luminance);
	vec3 toned = mix(source, source * vec3(0.78, 0.84, 0.66), pale);
	ALBEDO = mix(source, toned, mask);
	ROUGHNESS = 0.96;
}
