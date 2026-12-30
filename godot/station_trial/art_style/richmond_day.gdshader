shader_type sky;
uniform sampler2D clouds : source_color, filter_linear_mipmap, repeat_enable;

void sky() {
	// Retain the local HDR cloud shapes, lifting the dark side of the panorama.
	vec3 hdr = texture(clouds, SKY_COORDS).rgb;
	float height = smoothstep(-0.04, 0.52, EYEDIR.y);
	vec3 air = mix(vec3(0.72, 0.79, 0.83), vec3(0.18, 0.37, 0.61), height);
	vec3 sky_color = air + 0.87 * hdr / (hdr + vec3(1.25));
	COLOR = mix(vec3(0.34, 0.32, 0.28), sky_color, smoothstep(-0.09, 0.0, EYEDIR.y));
}
