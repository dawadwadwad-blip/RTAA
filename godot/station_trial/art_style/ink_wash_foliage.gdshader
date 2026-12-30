shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform vec4 leaf_ink : source_color = vec4(0.48,0.36,0.23,1.0);
varying vec3 branch_space;

void vertex() {
	vec3 p = VERTEX;
	float shape = sin(p.x*7.3+p.z*2.7) * sin(p.y*5.1-p.z*8.6);
	VERTEX *= 1.0 + 0.13*shape;
	branch_space = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec3 p = branch_space*3.2;
	float wash = sin(p.x*1.4+p.z*0.7) * sin(p.y*0.7+p.z*1.3);
	float dry_brush = sin(p.x*4.7+p.y*5.3) * sin(p.z*4.2-p.y*5.7);
	float distance_fade = 1.0 - smoothstep(0.11,0.27,length(fwidth(p)));
	vec3 tint = leaf_ink.rgb * (0.94 + 0.15*smoothstep(-0.3,0.24,wash) + 0.07*dry_brush*distance_fade);
	ALBEDO = tint;
	EMISSION = tint*0.14;
	ROUGHNESS = 1.0;
}
