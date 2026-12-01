shader_type spatial;
// Optional inverted-hull outline used as a next_pass on selected assets only.
// Selective use keeps the extra geometry pass off distant and unimportant meshes.

render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

uniform float width = 0.02;
uniform vec4 color : source_color = vec4(0.13, 0.11, 0.13, 1.0);

void vertex() {
	// VERTEX and NORMAL are in model space here, so the hull follows the mesh scale.
	VERTEX += NORMAL * width;
}

void fragment() {
	ALBEDO = color.rgb;
}
