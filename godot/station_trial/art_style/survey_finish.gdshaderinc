 // Continuous across survey tiles. Fade fine grain before it aliases in motion.
vec3 survey_finish(vec3 source, vec2 xz) {
	float value = dot(source, vec3(0.299, 0.587, 0.114));
	float planted = smoothstep(0.015, 0.10, source.g - max(source.r, source.b));
	vec3 base = mix(vec3(0.51, 0.46, 0.405), vec3(0.33, 0.40, 0.215), planted);
	vec2 cell = floor(xz * 18.0);
	vec3 p = fract(vec3(cell.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	float grain = fract((p.x + p.y) * p.z) - 0.5;
	float fade = 1.0 - smoothstep(0.018, 0.075, length(fwidth(xz)));
	return mix(source, base * (0.62 + 0.72 * value), 0.56) + 0.085 * grain * fade;
}
