shader_type spatial;

uniform sampler2D shop_interior : filter_linear, repeat_enable;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	vec3 normal = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), normal);
	// Look through an opening into a shallow virtual room. Adjacent panes share its background.
	float along = dot(world_position, right);
	float depth = max(-dot(ray, normal), 0.20);
	float yaw = atan(dot(ray, right) + 0.4 * sin(along * 0.21), depth);
	float pitch = atan(ray.y + (0.5 - UV.y) * 0.7, depth);
	vec2 panorama_uv = vec2(0.36 + yaw / TAU + along * 0.012, 0.5 - pitch / PI);
	vec3 interior = texture(shop_interior, panorama_uv).rgb;
	interior = interior / (vec3(0.7) + interior);
	float transmission = smoothstep(0.0, 0.65, depth);
	ALBEDO = vec3(0.075, 0.096, 0.099);
	EMISSION = interior * vec3(0.52, 0.48, 0.43) * transmission;
	METALLIC = 0.42;
	ROUGHNESS = 0.13;
}
