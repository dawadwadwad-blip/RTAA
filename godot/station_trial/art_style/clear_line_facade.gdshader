shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

#include "res://art_style/printed_grime.gdshaderinc"
#include "res://art_style/clear_line_lighting.gdshaderinc"

uniform float grime_amount : hint_range(0.0, 1.0) = 0.0;
uniform bool subtle_weathering = false;

varying vec3 site;
varying vec3 plane_normal;

void vertex() {
	site = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	plane_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 fill = COLOR.rgb;
	if (OUTPUT_IS_SRGB) {
		fill = mix(12.92*fill,1.055*pow(fill,vec3(1.0/2.4))-0.055,
			step(vec3(0.0031308),fill));
	}
	vec2 wall = vec2(dot(site.xz,vec2(-plane_normal.z,plane_normal.x)),site.y);
	float mode = UV.x;
	if (mode > 0.5 && mode < 3.5 && abs(plane_normal.y) < 0.55) {
		vec2 pitch = mode > 2.5 ? vec2(0.99,0.146) :
			(mode > 1.5 ? vec2(0.405,0.203) : vec2(0.214,0.074));
		float row = floor(wall.y/pitch.y);
		vec2 cell = vec2(wall.x / pitch.x + mod(row,2.0)*0.5,wall.y / pitch.y);
		vec2 within = fract(cell);
		float vertical = min(within.x,1.0-within.x)*pitch.x;
		float horizontal = min(within.y,1.0-within.y)*pitch.y;
		float width = max(fwidth(wall.x),fwidth(wall.y));
		float group = sin(floor(cell.x*0.37)*1.73+floor(row/3.0)*2.23);
		float joint = 1.0 - smoothstep(0.0025,0.0035+width,
			mode > 2.5 ? horizontal : min(vertical,horizontal));
		float draw = smoothstep(0.47,0.65,group) * (1.0-smoothstep(0.011,0.032,width));
		float joint_depth = subtle_weathering ? 0.43 : 0.58;
		fill = mix(fill,fill*vec3(0.61,0.63,0.72),joint*draw*joint_depth);
		if (subtle_weathering && grime_amount > 0.0) {
			// Surface variation follows the individual masonry units.
			float close = 1.0-smoothstep(0.014,0.035,width);
			float unit_tone = print_hash(floor(cell))-0.5;
			float grain = print_noise(wall*42.0)-0.5;
			fill *= 1.0+(unit_tone*0.10+grain*0.035)*close*grime_amount;
			float above_grade = UV.y*16.0;
			float footing = 1.0-smoothstep(0.12,0.86,above_grade+print_noise(wall*5.0)*0.16);
			fill = mix(fill,fill*vec3(0.80,0.79,0.77),footing*grime_amount*0.56);
		}
	}
	if (mode > 3.5 && mode < 4.5) {
		// Poured concrete has fine aggregate and a little dirt at grade.
		vec2 surface = abs(plane_normal.y) < 0.55 ? wall : site.xz;
		float aggregate = print_noise(surface*58.0)-0.5;
		float tone = print_noise(surface*7.0)-0.5;
		float foot = 1.0-smoothstep(0.06,0.67,UV.y*16.0);
		fill *= 1.0+0.047*aggregate+0.030*tone-0.075*foot;
	}
	if (grime_amount > 0.0 && !subtle_weathering && mode > 0.5 && mode < 3.5 && abs(plane_normal.y) < 0.55) {
		float above_grade = UV.y * 16.0;
		float mottling = print_mottle(wall*1.4);
		float streak = print_mottle(wall*vec2(4.8,0.31));
		float rising_damp = 1.0-smoothstep(0.12,1.03,above_grade+mottling*0.45);
		float run = smoothstep(0.61,0.76,streak)*smoothstep(0.42,0.67,mottling);
		float dirt = clamp(rising_damp*0.64+run*0.49+smoothstep(0.62,0.77,mottling)*0.26,0.0,0.84);
		fill = mix(fill,fill*vec3(0.50,0.53,0.61),dirt*grime_amount);
		float close = 1.0-smoothstep(0.017,0.046,max(fwidth(wall.x),fwidth(wall.y)));
		float nick = smoothstep(0.71,0.84,print_noise(wall*35.0))*smoothstep(0.41,0.68,mottling);
		fill = mix(fill,vec3(0.75,0.60,0.47),nick*close*grime_amount*0.35);
	}
	if (grime_amount > 0.0 && mode < 0.5) {
		float light_paint = smoothstep(0.47,0.69,dot(fill,vec3(0.30,0.59,0.11)));
		float chip = smoothstep(0.64,0.76,print_mottle(wall*20.0+site.xz*2.0));
		float close = 1.0-smoothstep(0.009,0.032,max(fwidth(wall.x),fwidth(wall.y)));
		float chip_depth = subtle_weathering ? 0.18 : 0.50;
		fill = mix(fill,fill*vec3(0.61,0.57,0.56),light_paint*chip*close*grime_amount*chip_depth);
	}
	ALBEDO = cel_palette(fill);
	// The two printed colors are deliberate. Cast shadows add a flat cooler shape.
	EMISSION = cel_shade(ALBEDO);
	ROUGHNESS = 1.0;
}

void light() {
	float facing = smoothstep(0.26,0.31,dot(normalize(NORMAL),normalize(LIGHT)));
	DIFFUSE_LIGHT += cel_highlight(ALBEDO,facing,ATTENUATION);
}
