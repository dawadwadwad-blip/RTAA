shader_type spatial;
// Shared stylized architectural surface for the Aggressive Altruism art direction.
// One shader covers every building, prop, character and vehicle so the whole city
// shares parameters instead of compiling a custom shader per asset.
// Compatibility renderer: no screen-space effects, no compute, no depth prepass.

render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 1.0;

// Lighting bands. bands = 1 is flat, 2-3 is the illustrated look, >=8 is smooth.
uniform float bands : hint_range(1.0, 8.0) = 3.0;
uniform float band_softness : hint_range(0.0, 0.5) = 0.0;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.42;
uniform vec4 shadow_tint : source_color = vec4(0.55, 0.55, 0.72, 1.0);
uniform vec4 light_tint : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform float light_energy : hint_range(0.0, 4.0) = 1.0;

// Screen-print treatment applied to the albedo only, never to the whole frame.
uniform float posterize : hint_range(0.0, 32.0) = 0.0;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform float halftone_px : hint_range(2.0, 32.0) = 0.0;
uniform float halftone_depth : hint_range(0.0, 0.6) = 0.0;
uniform float grain : hint_range(0.0, 0.25) = 0.0;
uniform vec4 paper_tint : source_color = vec4(0.97, 0.94, 0.87, 1.0);
uniform float paper_mix : hint_range(0.0, 1.0) = 0.0;

// Facade linework sampled from the stylized texture, faded at grazing angles.
uniform float line_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 line_color : source_color = vec4(0.12, 0.10, 0.12, 1.0);

// Holds shadowed faces at a readable ink value instead of crushing to black.
uniform float ambient_lift : hint_range(0.0, 0.6) = 0.0;

// 1.0 discards the diffuse response and returns the illustrated albedo directly.
uniform float flat_value : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_normal;

void vertex() {
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

float bayer2(vec2 a) {
	a = floor(a);
	return fract(dot(a, vec2(0.5, a.y * 0.75)));
}

void fragment() {
	vec2 uv = UV * tex_scale;
	vec3 albedo = texture(albedo_tex, uv).rgb * tint.rgb;

	// Weighted luminance in gamma space reads closer to printed value than linear.
	float luma = dot(albedo, vec3(0.299, 0.587, 0.114));
	albedo = mix(vec3(luma), albedo, saturation);

	if (posterize > 0.5) {
		albedo = floor(albedo * posterize + 0.5) / posterize;
	}

	if (halftone_px > 0.5 && halftone_depth > 0.001) {
		vec2 dots = floor(SCREEN_UV * VIEWPORT_SIZE / halftone_px);
		float mask = bayer2(dots);
		// Ink spreads into the darker tonal steps only.
		float ink = (1.0 - luma) * halftone_depth;
		albedo *= 1.0 - clamp(ink * (1.0 - mask) * 1.6, 0.0, 0.85);
	}

	if (grain > 0.001) {
		// Two-pixel blocks keep the speckle printed rather than like sensor noise.
		vec2 screen = floor(SCREEN_UV * VIEWPORT_SIZE * 0.5);
		float noise = fract(sin(dot(screen, vec2(12.9898, 78.233))) * 43758.5453);
		albedo *= 1.0 - (noise - 0.5) * grain;
	}

	albedo = mix(albedo, paper_tint.rgb * albedo, paper_mix);

	ALBEDO = albedo;
	EMISSION = albedo * ambient_lift;
	ROUGHNESS = mix(0.95, 0.7, flat_value);
	METALLIC = 0.0;
	SPECULAR = mix(0.04, 0.0, flat_value);
}

void light() {
	float ndl = clamp(dot(normalize(NORMAL), normalize(LIGHT)), 0.0, 1.0);
	float flat_pass = step(0.5, flat_value);

	float band = ndl;
	if (bands > 1.5) {
		float steps = floor(bands + 0.5);
		float quantized = floor(ndl * steps + 0.5) / steps;
		if (band_softness > 0.001) {
			float lower = max(0.0, quantized - 1.0 / steps);
			float edge = smoothstep(lower, lower + band_softness, ndl);
			quantized = mix(lower, quantized, edge);
		}
		band = quantized;
	}

	// A flat value pass holds the printed ink at one step instead of a ramp.
	band = mix(band, 1.0, flat_pass);
	vec3 ramp = mix(mix(shadow_tint.rgb, vec3(1.0), band), light_tint.rgb, band);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ramp * ATTENUATION * light_energy * max(band, mix(shade_floor, 1.0, flat_pass)) / PI;
}
