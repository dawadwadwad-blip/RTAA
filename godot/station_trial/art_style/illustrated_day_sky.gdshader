shader_type sky;

uniform vec4 overhead : source_color = vec4(0.32, 0.58, 0.77, 1.0);
uniform vec4 horizon : source_color = vec4(0.81, 0.83, 0.79, 1.0);
uniform vec4 cloud_light : source_color = vec4(1.0, 0.92, 0.77, 1.0);
uniform vec4 cloud_shade : source_color = vec4(0.78, 0.79, 0.77, 1.0);
uniform float cloud_opacity = 1.0;

float hash_cell(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float cloud_cut(vec2 point, vec2 size) {
	vec2 edge = abs(point) / size;
	return max(max(edge.x, edge.y), (edge.x + edge.y) * 0.67);
}

void sky() {
	float altitude = max(0.0, EYEDIR.y);
	vec3 blue = mix(horizon.rgb, overhead.rgb, smoothstep(0.0, 0.66, altitude));
	// Small groups of paper-cut shapes with a level underside.
	vec2 cloud_grid = vec2(atan(EYEDIR.x, EYEDIR.z) * (14.0 / TAU), altitude * 12.0);
	cloud_grid.x += 0.41 * floor(cloud_grid.y);
	vec2 cell = floor(cloud_grid);
	float seed = hash_cell(vec2(mod(cell.x, 14.0), cell.y));
	vec2 p = fract(cloud_grid) - vec2(0.51, 0.38 + 0.36 * seed);
	float breadth = 0.24 + 0.17 * seed;
	float shape = cloud_cut(p, vec2(breadth, 0.043));
	shape = min(shape, cloud_cut(p - vec2(-0.08, 0.065), vec2(breadth * 0.55, 0.077)));
	shape = min(shape, cloud_cut(p - vec2(0.075, 0.038), vec2(breadth * 0.61, 0.080)));
	float edge = (1.0 - smoothstep(0.92, 1.06, shape)) * step(0.36, seed);
	edge *= smoothstep(0.025, 0.065, altitude) * (1.0 - smoothstep(0.60, 0.87, altitude));
	vec3 paper = mix(cloud_shade.rgb, cloud_light.rgb, smoothstep(-0.017, 0.022, p.y));
	COLOR = mix(blue, paper, edge*cloud_opacity);
}
