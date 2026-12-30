shader_type spatial;
uniform vec4 tint : source_color;
uniform bool divided = false;
uniform float reflection = 0.35;
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
	float sky = smoothstep(-0.08,0.6,ray.y);
	float angle = pow(1.0-abs(dot(VIEW,NORMAL)),3.0);
	float brightness = 0.52 + sky*0.55 + angle*0.24;
	vec3 glass = tint.rgb*brightness;
	glass += reflection * vec3(0.07,0.12,0.16) * (0.12+sky+angle);
	if (divided) {
		vec2 dist = 0.5-abs(fract(UV)-0.5);
		vec2 aa = max(fwidth(UV),vec2(0.002));
		float shade = fract(sin(dot(vec2(floor(UV.x),floor(world_pos.y/3.8)),vec2(12.3,43.1)))*357.21);
		glass *= 0.76+0.52*shade;
		glass += (OUTPUT_IS_SRGB ? vec3(0.036,0.056,0.067) : vec3(0.011,0.015,0.018));
		glass *= 0.65+0.35*smoothstep(0.0,0.13,dist.y);
		float bar = (1.0-smoothstep(0.02,0.02+aa.x,dist.x))*(1.0-smoothstep(0.08,0.5,aa.x));
		glass = mix(glass,(OUTPUT_IS_SRGB ? vec3(0.37,0.38,0.39) : vec3(0.12,0.13,0.14)),bar);
	}
	ALBEDO = glass;
	METALLIC = 0.26;
	ROUGHNESS = 0.23;
}
