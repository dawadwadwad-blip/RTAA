float print_hash(vec2 p) {
	vec3 cell = fract(vec3(p.xyx) * 0.1031);
	cell += dot(cell,cell.yzx+33.33);
	return fract((cell.x+cell.y)*cell.z);
}

float print_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 across = fract(p);
	across *= across*(3.0-2.0*across);
	return mix(mix(print_hash(cell),print_hash(cell+vec2(1.0,0.0)),across.x),
		mix(print_hash(cell+vec2(0.0,1.0)),print_hash(cell+vec2(1.0)),across.x),across.y);
}

float print_mottle(vec2 p) {
	return print_noise(p)*0.68+print_noise(p*2.87+7.0)*0.32;
}
