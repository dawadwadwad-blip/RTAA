shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 tint : source_color;
varying vec3 point;

// Continuous 3D noise keeps gaps aligned across faces and in shadow passes.
float foliage(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 seed = dot(cell, vec3(1.0, 37.0, 113.0)) + vec4(0., 37., 113., 150.);
	vec4 a = fract((seed * 0.1031));
	vec4 b = fract(((seed + 1.0) * 0.1031));
	a *= a + 33.33;
	b *= b + 33.33;
	vec4 v = mix(fract(a * (a+a)), fract(b * (b+b)), f.x);
	return mix(mix(v.x,v.y,f.y),mix(v.z,v.w,f.y),f.z);
}
void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	VERTEX += 0.27 * (vec3(foliage(point),foliage(point.yzx),foliage(point.zxy)) - 0.5);
}
void fragment() {
	vec3 p = point * vec3(1.,1.35,1.);
	float mass = foliage(p * 2.6);
	float cluster = foliage(p * 8.0);
	float leaf = foliage(p * 21.);
	float density = mass * 0.45 + cluster * 0.32 + leaf * 0.23;
	float near_weight = 1. - smoothstep(24., 82., length(VERTEX));
	if (density < 0.28 + near_weight * 0.155) { discard; }
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 up = mat3(VIEW_MATRIX) * vec3(0.,1.,0.);
	float light = clamp(dot(n,up)*0.45 + 0.5,0.,1.);
	NORMAL = normalize(n + up * 0.38 + (vec3(cluster,leaf,mass)-0.5)*near_weight);
	ALBEDO = tint * mix(vec3(0.22,0.32,0.28),vec3(1.14,1.12,0.77),light)
		* mix(0.6,1.6,smoothstep(0.37,0.8,density));
	ROUGHNESS = 0.87;
	SPECULAR = 0.16;
}
