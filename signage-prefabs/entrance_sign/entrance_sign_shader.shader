shader_type spatial;

uniform sampler2D albedo_texture;
uniform vec3 albedo_color = vec3(1.0, 1.0, 1.0);

void vertex() {
}
void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb * albedo_color;
}
