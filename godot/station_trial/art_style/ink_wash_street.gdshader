shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform sampler2D source_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 pigment : source_color = vec4(0.46, 0.42, 0.43, 1.0);
uniform vec4 original_tint : source_color = vec4(1.0);
uniform float texture_weight = 0.15;
varying vec3 site;

void vertex() {
	site = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 sample_color = texture(source_map, UV).rgb;
	float value = dot(sample_color, vec3(0.299, 0.587, 0.114));
	float wash = sin(site.x * 1.09 + site.z * 1.71) * sin(site.y * 1.07 + site.z * 2.69);
	float grain = fract(sin(dot(floor(site.xz*62.0), vec2(127.1,311.7))) * 43758.5453) - 0.5;
	float fade = 1.0 - smoothstep(0.035, 0.085, length(fwidth(site)));
	vec3 painted = pigment.rgb * (1.0 + wash*0.035 + grain*0.075*fade +
		(clamp(value,0.18,0.82)-0.5)*texture_weight);
	float wash_enabled = 1.0 - smoothstep(45.0,74.0,distance(site.xz,vec2(-491.0,-236.0)));
	ALBEDO = mix(sample_color*original_tint.rgb,painted,wash_enabled);
	EMISSION = painted*0.035*wash_enabled;
	ROUGHNESS = 0.94;
}
