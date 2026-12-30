shader_type spatial;
render_mode cull_back, diffuse_burley, specular_disabled;

uniform float relief_strength : hint_range(0.0, 1.0) = 1.0;
uniform float pigment_wash : hint_range(0.0, 1.0) = 0.0;

varying vec3 site;
varying vec3 face_normal;
varying float hatch;
varying float cross_hatch;

void vertex() {
	site = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float noise_cell(vec2 p) {
	return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453);
}

// Both the drawn mortar and the relief use the same metric, staggered courses.
float unit_edge(vec2 p, vec2 size, bool siding) {
	float row = floor(p.y / size.y);
	p.x += mod(row,2.0) * size.x * 0.5;
	vec2 cell = fract(p / size);
	vec2 to_edge = min(cell, 1.0 - cell) * size;
	return siding ? to_edge.y : min(to_edge.x,to_edge.y);
}

vec3 relief_normal(vec3 position, vec3 normal, float height) {
	vec3 dx = dFdx(position);
	vec3 dy = dFdy(position);
	vec3 a = cross(dy, normal);
	vec3 b = cross(normal, dx);
	float det = dot(dx,a);
	vec3 slope = sign(det) * (a*dFdx(height) + b*dFdy(height));
	return normalize(max(abs(det),0.000001)*normal - slope);
}

float pencil(vec2 p, float spacing) {
	float jitter = sin(p.y*13.0)*0.002 + sin(p.x*37.0 + p.y*19.0)*0.0012;
	float s = p.x + p.y*0.63 + jitter;
	float width = min(fwidth(s), spacing*0.5);
	float ink = abs(fract(s/spacing+0.5)-0.5)*spacing;
	return (1.0-smoothstep(0.0018,0.0018+width,ink)) *
		(1.0-smoothstep(spacing*0.26,spacing*0.62,width));
}

void fragment() {
	vec2 p = vec2(dot(site.xz,vec2(-face_normal.z,face_normal.x)),site.y);
	if (abs(face_normal.y) > 0.66) {
		p = site.xz;
	}
	float line_width = max(fwidth(p.x),fwidth(p.y));
	float detail = 1.0-smoothstep(0.018,0.075,line_width);
	float mode = UV.x;
	bool painted = mode > 4.5;
	vec3 body = COLOR.rgb;
	if (OUTPUT_IS_SRGB) {
		body = mix(12.92*body,1.055*pow(body,vec3(1.0/2.4))-0.055,
			step(vec3(0.0031308),body));
	}
	float stain = sin(p.x*1.3 + p.y*0.7) * sin(p.y*1.9 - p.x*0.19);
	float paper = noise_cell(floor(p*155.0)) - 0.5;
	if (mode > 0.5 && !painted) {
		bool siding = mode > 2.5;
		bool blocks = mode > 1.5 && !siding;
		vec2 size = blocks ? vec2(0.405,0.203) : vec2(0.214,0.074);
		if (siding) {
			size = vec2(0.8,0.146);
		}
		float row = floor(p.y/size.y);
		vec2 cell = vec2(floor(p.x/size.x+mod(row,2.0)*0.5),row);
		float unit = noise_cell(cell);
		float edge = unit_edge(p,size,siding) + sin(p.x*83.0+p.y*38.0)*0.0013;
		float face = smoothstep(0.0025,0.0095,edge);
		float brushed = sin(p.x*38.0+p.y*85.0) * sin(p.x*47.0-p.y*28.0);
		float up = face*(blocks ? 0.009 : 0.006) + brushed*face*0.0008;
		if (detail > 0.01) {
			NORMAL = relief_normal(VERTEX,normalize(NORMAL),up*detail*relief_strength);
		}
		vec3 mortar = mix(body,vec3(0.43,0.36,0.30),0.36) * 0.81;
		vec3 unit_colour = body*(0.92 + unit*0.15 + brushed*0.028);
		float broken_lines = smoothstep(-0.38,0.4,stain+0.28*unit);
		float wash_detail = mix(1.0,0.18 + broken_lines*0.53,pigment_wash);
		body = mix(body,mix(mortar,unit_colour,face),detail*wash_detail);
	}
	float texture_weight = painted ? 0.18 : 1.0;
	body *= 1.0 + texture_weight * (stain*mix(0.055,0.108,pigment_wash) + paper*mix(0.11,0.055,pigment_wash)*detail);
	hatch = painted ? 0.0 : pencil(p,0.066);
	cross_hatch = painted ? 0.0 : pencil(vec2(-p.x,p.y+0.017),0.098);
	float ink_patch = smoothstep(0.05,0.65,stain + 0.12*sin(p.y*4.2-p.x*0.8));
	body *= 1.0 - ink_patch * (0.16*hatch + 0.07*cross_hatch);
	body = mix(body,vec3(dot(body,vec3(0.30,0.59,0.11))),mix(0.15,0.27,pigment_wash));
	ALBEDO = body;
	EMISSION = body * (0.23 - 0.032*hatch);
	ROUGHNESS = 1.0;
}

void light() {
	float angle = clamp(dot(normalize(NORMAL),normalize(LIGHT)),0.0,1.0);
	float value = mix(0.75,angle,0.55);
	float shadow = clamp(1.0 - ATTENUATION*angle,0.0,1.0);
	float ink = smoothstep(0.28,0.85,shadow) * hatch * 0.36 +
		smoothstep(0.65,0.99,shadow) * cross_hatch * 0.20;
	vec3 tint = mix(vec3(0.76,0.75,0.87),vec3(1.0,0.97,0.86),angle);
	DIFFUSE_LIGHT += ALBEDO * tint * LIGHT_COLOR * (0.24+value*ATTENUATION) * (1.0-ink) / PI;
}
