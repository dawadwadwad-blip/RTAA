shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

#include "res://art_style/printed_grime.gdshaderinc"
#include "res://art_style/clear_line_lighting.gdshaderinc"

uniform sampler2D source_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 pigment : source_color = vec4(0.49,0.45,0.45,1.0);
uniform vec4 original_tint : source_color = vec4(1.0);
uniform bool street_blend = false;
uniform bool foliage = false;
uniform bool dusty_prop = false;
uniform bool vehicle_glass = false;
uniform float prop_weathering : hint_range(0.0,1.0) = 1.0;
uniform float grime_amount : hint_range(0.0,1.0) = 0.0;
varying vec3 site;
varying float leaf_group;
varying vec3 plane_normal;
varying float model_height;

void vertex() {
	vec3 p = VERTEX;
	model_height = p.y;
	if (foliage) {
		float lobes = sin(p.x*7.3+p.z*2.7)*sin(p.y*5.1-p.z*8.6);
		VERTEX *= 1.0 + 0.10*lobes;
	}
	site = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	plane_normal = normalize(MODEL_NORMAL_MATRIX*NORMAL);
	leaf_group = sin(site.x*3.1+site.z*2.1)*sin(site.y*3.7-site.z*1.7);
}

void fragment() {
	vec3 fill = pigment.rgb;
	if (street_blend) {
		float blend = 1.0-smoothstep(45.0,74.0,distance(site.xz,vec2(-491.0,-236.0)));
		if (grime_amount > 0.0) {
			if (abs(plane_normal.y) > 0.62) {
				vec2 paper = site.xz;
				float patch = smoothstep(0.55,0.69,print_mottle(paper*1.86));
				vec2 cut = paper*1.37;
				cut.x += print_noise(paper*12.0)*0.10+paper.y*0.35;
				vec2 cell = floor(cut);
				float ink = abs(fract(cut.x+0.5)-0.5);
				float pixel = fwidth(cut.x);
				float crack = (1.0-smoothstep(0.008,0.012+pixel,ink))*step(0.72,print_hash(cell));
				crack *= smoothstep(0.09,0.23,fract(cut.y))*(1.0-smoothstep(0.63,0.91,fract(cut.y)));
				crack *= 1.0-smoothstep(0.028,0.083,pixel);
				fill = mix(fill,fill*vec3(0.57,0.58,0.65),(patch*0.20+crack*0.65)*grime_amount);
			} else {
				vec2 wall = vec2(dot(site.xz,vec2(-plane_normal.z,plane_normal.x)),site.y);
				float drip = smoothstep(0.66,0.79,print_mottle(wall*vec2(4.9,0.37)));
				float residue = smoothstep(0.59,0.74,print_mottle(wall*2.2));
				fill = mix(fill,fill*vec3(0.60,0.55,0.56),(drip*0.45+residue*0.20)*grime_amount);
			}
		}
		fill = mix(texture(source_map,UV).rgb*original_tint.rgb,fill,blend);
	}
	if (dusty_prop) {
		vec2 panel = site.xz+vec2(site.y*.65,-site.y*.63);
		float road_dust = 1.0-smoothstep(0.29,0.64,model_height+print_mottle(panel*9.0)*0.24);
		float chip = smoothstep(0.68,0.76,print_mottle(panel*38.0));
		fill = mix(fill,vec3(0.31,0.255,0.24),(road_dust*0.42+chip*0.21)*prop_weathering);
	}
	if (vehicle_glass) {
		float view_angle = abs(dot(normalize(VIEW),normalize(NORMAL)));
		float upper = smoothstep(1.11,1.31,model_height+(1.0-view_angle)*0.12);
		float sky = smoothstep(.44,.63,abs(plane_normal.y)+upper*.26);
		fill = mix(fill,vec3(.55,.66,.69),(upper*.24+sky*.34));
	}
	if (foliage) {
		fill *= mix(1.0,0.89,smoothstep(-0.28,-0.22,leaf_group));
	}
	ALBEDO = cel_palette(fill);
	EMISSION = cel_shade(ALBEDO);
	ROUGHNESS = 1.0;
}

void light() {
	float facing = smoothstep(0.3,0.34,dot(normalize(NORMAL),normalize(LIGHT)));
	DIFFUSE_LIGHT += cel_highlight(ALBEDO,facing,ATTENUATION);
}
