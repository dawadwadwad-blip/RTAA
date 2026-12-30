shader_type spatial;
// Project in metres. Works on angled walls, faceted piers and unwrapped campus shells.
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D finish : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color;
uniform vec2 module_size = vec2(1.2,0.5);
uniform float joint = 0.012;
uniform float spread = 0.15;
uniform float tooth = 0.32;
uniform bool stagger = true;
uniform bool metal = false;
uniform float datum = 48.85;
varying vec3 pos;
varying flat vec3 axis;

float variation(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031,0.1030,0.0973));
	p += dot(p, p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}

void vertex() {
	pos = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	axis = MODEL_NORMAL_MATRIX*NORMAL;
}

void fragment() {
	vec3 n = normalize(axis);
	vec3 u = abs(n.y) > 0.93 ? vec3(1,0,0) : normalize(cross(vec3(0,1,0),n));
	vec3 v = normalize(cross(n,u));
	vec2 m = vec2(dot(pos,u), abs(n.y)<0.08 ? pos.y-datum : dot(pos,v));
	vec2 block = m/module_size;
	vec2 filter_size = max(fwidth(m),vec2(0.0005));
	if (stagger) { block.x += mod(floor(block.y),2.0)*0.5; }
	vec2 d = (0.5-abs(fract(block)-0.5))*module_size;
	vec2 fade = 1.0-smoothstep(vec2(0.02),module_size*0.85,filter_size);
	// Reduce contrast as the mortar narrows below a pixel.
	vec2 cut = (1.0-smoothstep(vec2(joint*0.55),vec2(joint)+0.65*filter_size,d))*fade;
	cut *= clamp(2.0*joint/filter_size,vec2(0.0),vec2(1.0));
	float seam = joint>0.0 ? max(cut.x,cut.y) : 0.0;
	float shade = variation(floor(block))-0.5;
	vec2 uv = m*vec2(0.33,-0.33);
	vec3 dust = texture(grain,uv).rgb;
	float grain_value = dot(dust,vec3(0.30,0.59,0.11));
	float mottling = clamp(0.83 + (grain_value-(OUTPUT_IS_SRGB ? 0.41 : 0.16))*0.88,0.69,1.2);
	float runoff = texture(grain,uv*vec2(2.53,0.38)).g;
	float tone = mix(1.0,mottling,tooth) * (1.0 + spread*(shade*fade.y + runoff-(OUTPUT_IS_SRGB ? 0.56 : 0.3)));
	vec2 bump = (texture(relief,uv).rg*2.0-1.0)*tooth;
	if (joint>0.0) {
		vec2 bevel = (1.0-smoothstep(vec2(joint),vec2(joint+0.035),d))*sign(fract(block)-0.5)*fade;
		bump += vec2(bevel.x,-bevel.y)*0.12;
	}
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*(u*bump.x-v*bump.y));
	ALBEDO = tint.rgb*tone*(1.0-0.32*seam);
	ROUGHNESS = clamp(texture(finish,uv).r*0.47+(metal?0.16:0.46),0.25,0.96);
	METALLIC = metal ? 0.38 : 0.0;
}
