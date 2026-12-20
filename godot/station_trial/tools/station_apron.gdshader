shader_type spatial;
render_mode cull_disabled;
uniform bool walk;
varying vec2 site;
void vertex() {
	site = VERTEX.xz;
}
void fragment() {
	float edge = max(max(-6.0-site.x, site.x-44.),max(site.y-14.5,-22.-site.y));
	if (edge>0.) discard;
	vec2 tile = site / vec2(.235,.116);
	tile.x += .5*mod(floor(tile.y),2.);
	vec2 d = abs(fract(tile)-.5);
	float detail = 1.-smoothstep(.2,.95,length(fwidth(site)/vec2(.235,.116)));
	float joint = smoothstep(.41,.49,max(d.x,d.y));
	float tone = fract(sin(dot(floor(tile),vec2(12.9898,78.233)))*43758.5453);
	vec3 brick = vec3(.38,.235,.185)*(1.+detail*((tone-.5)*.22-joint*.24));
	float bed = smoothstep(33.1,33.6,site.x)*(1.-smoothstep(5.4,5.65,site.y));
	float patch = sin(site.x*2.1+sin(site.y))*cos(site.y*2.3);
	ALBEDO = mix(brick,vec3(.23,.27,.14)*(1.+.12*patch),walk ? 0.0 : bed);
	ROUGHNESS = .94;
}
