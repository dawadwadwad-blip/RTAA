shader_type spatial;
varying vec2 p;
uniform sampler2D paths : filter_linear_mipmap, repeat_disable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
void vertex(){
	p = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
	VERTEX.y += 0.035;
}
void fragment(){
	vec2 uv = (p-vec2(232.,350.))/154.;
	if (min(uv.x,uv.y)<0.0 || max(uv.x,uv.y)>1.0) discard;
	vec4 m = texture(paths,uv);
	if(m.a<0.5) discard;
	float n = texture(grain,p/42.).r;
	float grit = texture(grain,p/3.).r;
	vec3 lawn = mix(vec3(.039,.087,.024),vec3(.18,.215,.06),n);
	vec3 base = mix(lawn,vec3(.06,.058,.055),m.r);
	base = mix(base,vec3(.32,.282,.23),m.g);
	vec2 tile = fract(p*vec2(3.,5.));
	float joint = smoothstep(0.,.09,min(tile.x,tile.y));
	base = mix(base,vec3(.23,.159,.107)*(.54+joint*.6),m.b);
	ALBEDO = base*(.63+.34*n+.4*grit);
	ROUGHNESS = .96;
}
