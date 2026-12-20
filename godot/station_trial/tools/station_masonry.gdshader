shader_type spatial;

// Project in the station's own axes. Filter the bond at subpixel scales
// so a shallow view of the brick courses doesn't produce diagonal bands.
uniform vec4 body : source_color;
uniform vec4 joint : source_color;
uniform vec2 course;
uniform float gap;
uniform bool roof;
varying vec3 point;
varying vec3 axis;

float variation(vec2 id) {
	vec3 p = fract(id.xyx * vec3(.1031, .1030, .0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	point = VERTEX;
	axis = abs(NORMAL);
}

void fragment() {
	vec2 plane = axis.x > axis.z ? point.zy : point.xy;
	if (axis.y > max(axis.x,axis.z)) plane = point.xz;
	if (roof && axis.y > .12) {
		plane = axis.x > axis.z ? point.zy : point.xy;
		plane.y /= max(.36,length(axis.xz));
	}
	vec2 cell = plane / course;
	vec2 span = max(fwidth(cell), vec2(.001));
	vec2 id = vec2(cell.x + .5 * mod(floor(cell.y), 2.),cell.y);
	vec2 dist = .5 - abs(fract(id) - .5);
	vec2 half_joint = vec2(gap * .5) / course;
	vec2 edge = smoothstep(half_joint - span*.5,half_joint + span*.5,dist);
	edge = mix(edge,1.-half_joint*2.,smoothstep(vec2(.42),vec2(1.),span));
	float fade = 1.-smoothstep(.44,1.35,span.y);
	float tint = 1. + .16*(variation(floor(id))-.5)*fade;
	float noise = variation(floor(plane*46.))-.5;
	tint += .06*noise*(1.-smoothstep(.01,.04,length(fwidth(plane))));
	ALBEDO = mix(joint.rgb,body.rgb*tint,edge.x*edge.y);
	ROUGHNESS = .89;
}
