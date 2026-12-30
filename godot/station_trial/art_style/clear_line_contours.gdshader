shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 pen : source_color = vec4(0.14,0.105,0.18,1.0);
uniform float ink_weight : hint_range(0.0,1.0) = 0.72;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.0,1.0);
}

float view_depth(vec2 uv, mat4 inverse_projection) {
	float z = texture(scene_depth,uv).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		z = z*2.0-1.0;
	#endif
	vec4 point = inverse_projection*vec4(uv*2.0-1.0,z,1.0);
	return -point.z/point.w;
}

void fragment() {
	vec2 pixel = 1.0/VIEWPORT_SIZE;
	vec2 x = vec2(pixel.x,0.0);
	vec2 y = vec2(0.0,pixel.y);
	float c = view_depth(SCREEN_UV,INV_PROJECTION_MATRIX);
	float a = view_depth(SCREEN_UV-x,INV_PROJECTION_MATRIX);
	float b = view_depth(SCREEN_UV+x,INV_PROJECTION_MATRIX);
	float d = view_depth(SCREEN_UV-y,INV_PROJECTION_MATRIX);
	float e = view_depth(SCREEN_UV+y,INV_PROJECTION_MATRIX);
	float near_surface = min(c,min(min(a,b),min(d,e)));
	// A centered difference rejects straight, sloping planes and marks a break in depth.
	float curvature = max(abs(a+b-2.0*c),abs(d+e-2.0*c))/max(1.0,near_surface);
	float ink = smoothstep(0.012,0.041,curvature);
	ALBEDO = pen.rgb;
	ALPHA = ink*(1.0-smoothstep(40.0,91.0,near_surface))*ink_weight;
}
