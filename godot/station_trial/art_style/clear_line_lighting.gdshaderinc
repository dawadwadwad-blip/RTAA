uniform float cartoon_amount : hint_range(0.0,1.0) = 0.0;

vec3 cel_palette(vec3 fill) {
	float grey = dot(fill,vec3(0.299,0.587,0.114));
	return clamp(fill+(fill-grey)*0.21*cartoon_amount,vec3(0.0),vec3(1.0));
}

vec3 cel_shade(vec3 fill) {
	return fill*mix(vec3(0.68,0.68,0.77),vec3(0.58,0.56,0.72),cartoon_amount);
}

vec3 cel_highlight(vec3 fill, float facing, float attenuation) {
	float lower = mix(0.32,0.40,cartoon_amount);
	float upper = mix(0.55,0.48,cartoon_amount);
	float cast = smoothstep(lower,upper,attenuation);
	vec3 light_ink = mix(vec3(0.34,0.29,0.23),vec3(0.44,0.41,0.34),cartoon_amount);
	return fill*light_ink*cast*mix(0.58,1.0,facing);
}
