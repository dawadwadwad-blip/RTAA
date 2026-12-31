shader_type sky;
uniform sampler2D clouds : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 horizon_color : source_color = vec3(0.72, 0.79, 0.83);
uniform vec3 zenith_color : source_color = vec3(0.18, 0.37, 0.61);
uniform vec3 ground_color : source_color = vec3(0.34, 0.32, 0.28);
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.88, 0.66);
uniform vec3 sun_dir = vec3(-0.292, 0.695, 0.657);
uniform float sun_glow_strength : hint_range(0.0, 2.0) = 0.0;
uniform float cloud_brightness : hint_range(0.0, 2.0) = 0.87;
uniform float star_strength : hint_range(0.0, 1.0) = 0.0;

float _star_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void sky() {
	// Retain the local HDR cloud shapes, lifting the dark side of the panorama.
	vec3 hdr = texture(clouds, SKY_COORDS).rgb;
	float height = smoothstep(-0.04, 0.52, EYEDIR.y);
	vec3 air = mix(horizon_color, zenith_color, height);
	vec3 sky_color = air + cloud_brightness * hdr / (hdr + vec3(1.25));
	if (sun_glow_strength > 0.001) {
		float sdot = max(dot(normalize(EYEDIR), normalize(sun_dir)), 0.0);
		float halo = pow(sdot, 10.0) * 0.42 + pow(sdot, 96.0) * 1.15;
		float horizon_band = exp(-abs(EYEDIR.y) * 6.5) * smoothstep(-0.15, 0.45, sdot);
		sky_color += sun_glow_color * (halo + horizon_band * 0.35) * sun_glow_strength;
	}
	if (star_strength > 0.001 && EYEDIR.y > 0.04) {
		vec2 cell = floor(SKY_COORDS * vec2(320.0, 160.0));
		float h = _star_hash(cell);
		float star = step(0.9965, h) * smoothstep(0.04, 0.35, EYEDIR.y);
		float twinkle = 0.72 + 0.28 * fract(h * 97.3);
		sky_color += vec3(0.86, 0.91, 1.0) * star * twinkle * star_strength;
	}
	COLOR = mix(ground_color, sky_color, smoothstep(-0.09, 0.0, EYEDIR.y));
}
