extends RefCounted
## Shared crystal-clear turquoise James River water shader (Belle Isle visual standard).
## Tuned for Godot 4.7.2 GL Compatibility on Intel Arc 140V (no planar reflections or heavy sims).

const SOURCE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform float clock = 0.0;
uniform sampler2D river_scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D river_depth : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec3 boat_pos = vec3(-1000.0, 0.0, 15.0);
uniform vec2 boat_dir = vec2(0.0, 1.0);
uniform float boat_speed = 0.0;
uniform vec4 swimmer_a = vec4(0.0);
uniform vec4 swimmer_b = vec4(0.0);

// Reach tuning parameters so all streamed sections share one material/visual standard.
uniform float flow_scale = 1.0;
uniform float wave_scale = 1.0;
uniform float foam_scale = 1.0;
uniform float is_quarry = 0.0;
uniform float is_tidal = 0.0;
uniform float skip_quarry_cutout = 0.0;
uniform float light_scale = 1.0;
uniform float use_flow_attrs = 0.0;
uniform vec2 default_current = vec2(1.0, 0.0);

varying vec3 p;
varying float v_fast;
varying vec2 current;
varying vec2 swell_gradient;
varying float v_bank;
varying float v_east_t;
varying vec4 v_flow_attr;

float hash21(vec2 q) {
	q = fract(q * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float vnoise(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 q) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(q);
		q = rot * q * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

float wave_h(float x, float z, float t, float fast, float w_scale) {
	float s1 = sin(x * 0.28 + z * 0.14 - t * 2.18);
	float s2 = cos(x * 0.52 - z * 0.31 - t * 3.03);
	float s3 = sin(x * 1.15 + z * 0.88 - t * 4.57);
	return (s1 * 0.14 + s2 * 0.08 + s3 * 0.04) * (0.28 + fast * 1.35) * w_scale;
}

// Dual-phase flow-advected river surface height (prevents repetitive sliding stripes).
float flow_height(vec2 xz, float t, float fast, float detail, float f_scale) {
	float p0 = fract(t * 0.14 * max(f_scale, 0.12));
	float p1 = fract(t * 0.14 * max(f_scale, 0.12) + 0.5);
	float w = abs(p0 - 0.5) * 2.0;
	vec2 flow_dir = -current / 1.05;
	vec2 q0 = (xz + flow_dir * (p0 * 7.5)) * vec2(0.18, 0.30);
	vec2 q1 = (xz + flow_dir * (p1 * 7.5) + vec2(37.2, 19.8)) * vec2(0.18, 0.30);
	float broad = mix(fbm(q0), fbm(q1), w);
	// Fine wind-driven capillary ripples.
	vec2 c0 = xz * 0.82 + vec2(-t * (0.55 + fast * 0.65) * max(f_scale, 0.2), t * 0.22 * max(f_scale, 0.2));
	vec2 c1 = xz * 1.35 + vec2(-t * (0.38 + fast * 0.50) * max(f_scale, 0.2), -t * 0.31 * max(f_scale, 0.2));
	float fine = (vnoise(c0) * 0.6 + vnoise(c1) * 0.4) * detail;
	return (broad * 0.72 + fine * 0.28) * (0.35 + fast * 0.65);
}

void vertex() {
	vec3 world_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float fast_river = smoothstep(1080.0, 1220.0, -world_v.x) * (1.0 - 0.88 * smoothstep(1840.0, 2130.0, -world_v.x) * (1.0 - smoothstep(2590.0, 2810.0, -world_v.x)));
	float fast = fast_river * (1.0 - is_quarry) * (1.0 - is_tidal);
	vec4 f_attr = (use_flow_attrs > 0.5) ? COLOR : vec4(0.0, 0.0, 0.0, 0.5);
	// Smoothly converge east-bend parameters to Rocketts tidal channel at z=990 so there is zero step/seam.
	float east_t = (1.0 - is_quarry) * (1.0 - is_tidal) * smoothstep(660.0, 990.0, world_v.z) * smoothstep(-260.0, 220.0, world_v.x);
	float rapids_wave_mod = 1.0 + (f_attr.r * 0.42 + f_attr.g * 0.28 - f_attr.b * 0.45) * (1.0 - east_t) * use_flow_attrs;
	float w_scale = mix(wave_scale * rapids_wave_mod, 0.25, east_t);
	float wave = wave_h(world_v.x, world_v.z, clock, fast, w_scale);
	// Use the same gravity waves for hull pitch, water geometry, and highlights.
	swell_gradient = (vec2(wave_h(world_v.x + 0.1, world_v.z, clock, fast, w_scale),
		wave_h(world_v.x, world_v.z + 0.1, clock, fast, w_scale)) - wave) * 10.0;
	VERTEX.y += wave;
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_fast = fast;
	v_east_t = east_t;
	v_flow_attr = f_attr;
	current = (length(UV2) > 0.001) ? UV2 : default_current;
	v_bank = (is_quarry > 0.5) ? (0.5 - UV.x * 0.5) : ((is_tidal > 0.5) ? UV.x : UV.y);
}

float whisker_wave(vec2 point, vec4 animal) {
	vec2 offset = point - animal.xy;
	float strength = length(animal.zw);
	if (strength < 0.01 || dot(offset, offset) > 5.0) return 0.0;
	vec2 axis = animal.zw / strength;
	float back = 0.32 - dot(offset, axis);
	float lateral = dot(offset, vec2(-axis.y, axis.x));
	float radius = length(vec2(lateral, min(back, 0.0))) - 0.19 - max(back, 0.0) * 0.39;
	float crest = 1.0 - smoothstep(0.0, 0.055, abs(radius));
	float rings = pow(0.5 + 0.5 * cos(radius * 34.0 - clock * 4.8), 5.0);
	return strength * (crest * 1.09 + rings * 0.52 * smoothstep(0.0, 0.09, radius) * (1.0 - smoothstep(0.12, 0.65, radius))) * (1.0 - smoothstep(0.2, 1.85, back));
}

void fragment() {
	float x = p.x, z = p.z;
	// The enclosed quarry has a separate water table (y=15.08m) and clear submerged bowl.
	if (skip_quarry_cutout < 0.5 && is_quarry < 0.5 && x < -3020.0 && x > -3160.0 && z > 209.0 && z < 345.0) discard;
	float fast = v_fast;
	float d = distance(p, CAMERA_POSITION_WORLD);
	float bank_edge = min(fract(v_bank), 1.0 - fract(v_bank)) * 2.0;
	float shallow = 1.0 - smoothstep(0.0, 0.26, bank_edge);
	float deep_t = smoothstep(0.02, 0.62, bank_edge);
	if (is_quarry > 0.5) {
		float r_q = clamp(1.0 - bank_edge, 0.0, 1.0);
		shallow = smoothstep(0.42, 0.98, r_q);
		deep_t = 1.0 - smoothstep(0.18, 0.85, r_q);
	} else if (is_tidal > 0.5) {
		// Broad downtown channel: keep shallow band tight to the walls/banks.
		shallow = 1.0 - smoothstep(0.0, 0.14, bank_edge);
		deep_t = smoothstep(0.01, 0.45, bank_edge);
	}
	float detail = 1.0 - smoothstep(30.0, 175.0, d);

	// Surface normal from organic dual-phase fBM + capillary ripples.
	float f_scale = mix(flow_scale, 0.42, v_east_t);
	float fm_scale = mix(foam_scale, 0.18, v_east_t);
	float eps = mix(0.28, 0.75, smoothstep(25.0, 160.0, d));
	float h0 = flow_height(p.xz, clock, fast, detail, f_scale);
	float hx = flow_height(p.xz + vec2(eps, 0.0), clock, fast, detail, f_scale);
	float hz = flow_height(p.xz + vec2(0.0, eps), clock, fast, detail, f_scale);
	float bump = (0.95 + fast * 0.85) * (0.55 + detail * 0.65) * mix(0.55, 1.0, mix(wave_scale, 0.25, v_east_t));
	vec2 slope = (vec2(hx, hz) - h0) * bump / eps + swell_gradient;
	vec3 n = normalize(vec3(-slope.x, 1.0, -slope.y));

	// Physical water Fresnel (F0 = 0.02 for freshwater).
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - p);
	float ndv = clamp(dot(n, v_dir), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Natural sunlight specular reflection (tight diamond glints + soft warm sheen).
	vec3 sun_dir = normalize(vec3(0.46, 0.72, 0.52));
	vec3 half_v = normalize(sun_dir + v_dir);
	float ndh = max(dot(n, half_v), 0.0);
	float shade = 1.0;
	if (is_quarry < 0.5 && is_tidal < 0.5) {
		shade = smoothstep(6.0, 10.0, abs(x + 1048.0 + 0.315 * z));
		float lee = abs(x + 2488.0 + (z + 171.0) * 0.333 - 0.00049 * pow(max(0.0, -z - 200.0), 2.0));
		shade *= smoothstep(14.0, 19.0, lee);
	}
	float spec_tight = pow(ndh, 300.0) * 1.65;
	float spec_broad = pow(ndh, 34.0) * 0.22;
	float glint = (spec_tight * 0.55 + spec_broad * 0.65) * (1.0 - smoothstep(60.0, 260.0, d)) * mix(0.18, 1.0, shade);

	// Clear freshwater palette: translucent aquamarine shallows -> crisp turquoise -> deep teal-sapphire.
	vec3 shoal_col = vec3(0.18, 0.56, 0.52);
	vec3 mid_col = vec3(0.045, 0.37, 0.385);
	vec3 deep_col = vec3(0.042, 0.25, 0.305);
	float boil = fbm(p.xz * 0.09 + vec2(-clock * 0.09 * max(flow_scale, 0.2), clock * 0.02 * max(flow_scale, 0.2)));
	vec3 water_col = mix(shoal_col, mid_col, smoothstep(0.0, 0.42, deep_t));
	water_col = mix(water_col, deep_col, smoothstep(0.35, 1.0, deep_t));
	water_col *= 0.90 + 0.20 * boil;

	// Crisp organic sunlit caustics visible through clear shallow & mid-shallow water.
	float caust_a = vnoise(p.xz * 0.62 + n.xz * 0.95 + vec2(-clock * 0.26 * max(flow_scale, 0.25), clock * 0.11 * max(flow_scale, 0.25)));
	float caust_b = vnoise(p.xz * 0.88 - n.xz * 0.75 + vec2(-clock * 0.19 * max(flow_scale, 0.25), -clock * 0.14 * max(flow_scale, 0.25)));
	float caust = pow(clamp(1.0 - abs(caust_a - caust_b) * 2.1, 0.0, 1.0), 3.2);
	float caust_mask = (0.35 + 0.65 * shallow) * (1.0 - smoothstep(18.0, 88.0, d)) * shade;
	water_col += vec3(0.26, 0.34, 0.27) * caust * 0.32 * caust_mask;

	// Clear sky + subtle wooded bank reflection along grazing angles.
	vec3 refl_dir = reflect(-v_dir, n);
	float sky_t = clamp(refl_dir.y, 0.0, 1.0);
	vec3 horizon_col = vec3(0.72, 0.82, 0.88);
	vec3 zenith_col = vec3(0.28, 0.52, 0.78);
	vec3 sky_col = mix(horizon_col, zenith_col, pow(sky_t, 0.55));
	float tree_refl = (1.0 - smoothstep(0.02, 0.24, bank_edge)) * (1.0 - smoothstep(0.12, 0.50, sky_t));
	vec3 env_col = mix(sky_col, vec3(0.10, 0.16, 0.11), tree_refl * 0.42);
	env_col *= mix(0.48, 1.0, shade);

	// Broad ochre and willow canopy reflections broken into smaller strokes by the current.
	vec2 projected = p.xz + refl_dir.xz * 3.4 / max(0.32, sky_t);
	float leaves = vnoise(projected * 0.31 + n.xz * 1.8);
	float strokes = vnoise(p.xz * vec2(1.7, 5.6) + n.xz * 2.9 - vec2(clock * 0.66 * max(flow_scale, 0.15), clock * 0.17 * max(flow_scale, 0.15)));
	float edge = min(bank_edge, distance(p.xz, vec2(-939.0, 114.0)) * 0.035 - 0.27);
	if (is_quarry > 0.5) edge = bank_edge * 0.65;
	float canopy = (1.0 - smoothstep(0.16, 0.49, edge)) * (1.0 - smoothstep(0.35, 0.95, sky_t));
	float fleck = 0.53 * leaves + 0.28 * strokes + 0.19 * boil;
	float reflected = smoothstep(0.36, 0.56, canopy * 0.54 + fleck - 0.45) * shade * (1.0 - fast * 0.72);
	vec3 willow = mix(vec3(0.245, 0.39, 0.19), vec3(0.89, 0.815, 0.51), smoothstep(0.43, 0.77, fleck));
	vec3 col = mix(water_col, env_col, clamp(fresnel * 0.65 + 0.13 * smoothstep(0.46, 0.53, fleck), 0.0, 0.8));
	col = mix(col, willow, reflected * 0.73);
	float sun_dot = max(0.0, dot(refl_dir, normalize(vec3(0.73, 0.45, 0.42))));
	float flash = pow(sun_dot, 540.0) * smoothstep(0.21, 0.53, strokes) * shade;
	col += vec3(1.0, 0.93, 0.72) * (glint + flash * 2.35);

	// Organic noise-broken lacy whitewater foam (rapids, directional streaks, rock chutes, eddies, and kayak V-wake).
	float f_drop = v_flow_attr.r * use_flow_attrs * (1.0 - v_east_t);
	float f_chute = v_flow_attr.g * use_flow_attrs * (1.0 - v_east_t);
	float f_eddy = v_flow_attr.b * use_flow_attrs * (1.0 - v_east_t);
	float f_accel = mix(0.5, v_flow_attr.a, use_flow_attrs);
	float speed_mag = length(current);
	vec2 f_dir = (speed_mag > 0.01) ? (current / speed_mag) : vec2(1.0, 0.0);
	vec2 f_perp = vec2(-f_dir.y, f_dir.x);
	float phase = fract(clock * 0.38 * max(f_scale, 0.15) * (0.72 + 0.58 * f_accel));
	float phase_b = fract(phase + 0.5);
	vec2 drift = current * (0.42 / 0.38);
	float foam_noise = mix(fbm(p.xz * 0.42 - drift * phase), fbm(p.xz * 0.42 - drift * phase_b + 13.7), abs(phase * 2.0 - 1.0));
	// Flow-aligned elongated streaks rushing downstream through narrow chutes and drops.
	vec2 flow_uv = vec2(dot(p.xz, f_dir) * 0.22, dot(p.xz, f_perp) * 1.15);
	float adv_s = speed_mag * (0.55 + 0.85 * f_accel) * 0.95;
	float s_n0 = vnoise(flow_uv - vec2(adv_s * phase * 2.2, 0.0) + n.xz * 0.65);
	float s_n1 = vnoise(flow_uv - vec2(adv_s * phase_b * 2.2, 11.3) + n.xz * 0.65);
	float streak_noise = mix(s_n0, s_n1, abs(phase * 2.0 - 1.0));
	float steep_drop = smoothstep(0.14, 0.52, f_drop);
	float rapid_foam = fast * smoothstep(0.45, 1.80, speed_mag) * smoothstep(0.56, 0.82, foam_noise * 0.72 + h0 * 0.42 + streak_noise * 0.18) * mix(0.42, 1.0, max(steep_drop, f_chute)) * fm_scale;
	float drop_foam = steep_drop * smoothstep(0.42, 0.78, streak_noise * 0.72 + h0 * 0.42) * fm_scale * 0.78;
	float chute_foam = f_chute * smoothstep(0.38, 0.80, streak_noise * 0.62 + foam_noise * 0.48) * (0.48 + 0.52 * f_accel) * fm_scale * 0.72;
	float flow_streaks = fast * smoothstep(0.85, 1.85, speed_mag) * smoothstep(0.72, 0.94, streak_noise) * smoothstep(0.32, 0.75, f_accel) * fm_scale * (1.0 - v_east_t);
	// Sheltered leeward eddy pocket behind boulders with delicate swirling shear line.
	float eddy_ring = smoothstep(0.14, 0.34, f_eddy) * (1.0 - smoothstep(0.42, 0.76, f_eddy));
	float eddy_foam = eddy_ring * smoothstep(0.42, 0.74, foam_noise) * fm_scale * 0.44;
	float shore_foam = (1.0 - smoothstep(0.008, 0.09, bank_edge)) * smoothstep(0.48, 0.78, foam_noise + 0.12 * sin(clock * 1.1 + x * 0.3)) * fm_scale;

	vec2 rel = p.xz - boat_pos.xz;
	vec2 dir = normalize(boat_dir + vec2(0.0001, 0.0));
	vec2 side_v = vec2(-dir.y, dir.x);
	float along = dot(rel, dir);
	float across = abs(dot(rel, side_v));
	float wake = 0.0;
	if (boat_speed > 0.35 && along < -0.5 && along > -22.0) {
		float dist_back = -along;
		float spread = 0.55 + dist_back * 0.34;
		float arm = 1.0 - smoothstep(0.034, 0.11 + dist_back * 0.046, abs(across - spread + 0.11 * (strokes - 0.5)));
		float stern = exp(-pow(across / (0.58 + dist_back * 0.14), 2.0)) * exp(-dist_back * 0.28);
		float ripple = 0.73 + 0.65 * smoothstep(0.22, 0.54, strokes);
		wake = clamp((arm * 0.82 + stern * 0.68) * ripple * exp(-dist_back * 0.085) * smoothstep(0.35, 2.8, boat_speed), 0.0, 1.0);
	}

	float ripples = whisker_wave(p.xz, swimmer_a) + whisker_wave(p.xz, swimmer_b);
	float river_whitewater = (rapid_foam * 0.52 + drop_foam + chute_foam + flow_streaks * 0.48) * (1.0 - f_eddy * 0.68);
	float foam = clamp(river_whitewater + eddy_foam + shore_foam * 0.46 + wake * 1.15 + ripples * smoothstep(0.13, 0.39, strokes), 0.0, 0.94);
	// Slightly richer, calmer turquoise inside leeward rock eddies.
	water_col = mix(water_col, mid_col * 0.88, f_eddy * 0.32);
	vec3 foam_col = mix(vec3(0.68, 0.76, 0.80), vec3(0.94, 0.98, 1.0), shade);
	float far_water = smoothstep(18.0, 95.0, d);
	float visibility = (1.0 - smoothstep(0.06, 0.83, fresnel)) * (1.0 - smoothstep(32.0, 185.0, d));

	// Reconstruct opaque geometry in view space (reverse Z, including OpenGL).
	float depth = texture(river_depth, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 hit = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float path = clamp(length(hit.xyz / max(hit.w, 0.00001)) - length(VERTEX), 0.0, 24.0);
	float shallows = (1.0 - smoothstep(0.05, 0.35, path * max(0.1, ndv))) * fm_scale;
	foam = max(foam, shallows * smoothstep(0.41, 0.72, foam_noise) * (0.28 + 0.5 * fast));
	vec2 shift = (mat3(VIEW_MATRIX) * (n - vec3(0.0, 1.0, 0.0))).xy * 0.016 * visibility * smoothstep(0.0, 1.5, path);
	vec2 refracted_uv = clamp(SCREEN_UV + shift, vec2(0.001), vec2(0.999));
	// Reject silhouettes in front of the water, especially the hull.
	if (texture(river_depth, refracted_uv).r > FRAGCOORD.z) refracted_uv = SCREEN_UV;
	vec3 below = texture(river_scene, refracted_uv).rgb;
	vec3 absorb = (is_quarry > 0.5) ? vec3(0.155, 0.052, 0.038) : vec3(0.192, 0.067, 0.047);
	vec3 transmission = exp(-absorb * path);
	vec3 transmitted = mix(water_col, below, transmission) + 0.074 * caust * caust_mask * transmission;
	float reflection = clamp(0.08 + 0.76 * fresnel + 0.21 * reflected + 0.32 * far_water, 0.0, 0.93);
	vec3 clear = mix(transmitted, col, reflection) + vec3(1.0, 0.94, 0.76) * (glint * 0.48 + flash);
	vec3 day_tint = mix(vec3(0.55, 0.68, 0.92), vec3(1.0), clamp(light_scale, 0.0, 1.0));
	ALBEDO = mix(mix(col, clear, visibility), foam_col, foam) * mix(0.68, 1.04, shade) * clamp(light_scale, 0.08, 1.25) * day_tint;
	ALPHA = mix(0.88, 0.99, clamp(fresnel + foam, 0.0, 1.0)) * smoothstep(0.0, 0.095, path);
}
"""

static var _cached_shader: Shader = null

static func get_shader() -> Shader:
	if _cached_shader == null:
		_cached_shader = Shader.new()
		_cached_shader.code = SOURCE
	return _cached_shader

static func create_material(options := {}) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = get_shader()
	mat.set_shader_parameter("flow_scale", float(options.get("flow_scale", 1.0)))
	mat.set_shader_parameter("wave_scale", float(options.get("wave_scale", 1.0)))
	mat.set_shader_parameter("foam_scale", float(options.get("foam_scale", 1.0)))
	mat.set_shader_parameter("is_quarry", 1.0 if options.get("is_quarry", false) else 0.0)
	mat.set_shader_parameter("is_tidal", 1.0 if options.get("is_tidal", false) else 0.0)
	mat.set_shader_parameter("skip_quarry_cutout", 1.0 if options.get("skip_quarry_cutout", false) else 0.0)
	mat.set_shader_parameter("use_flow_attrs", 1.0 if options.get("use_flow_attrs", false) else 0.0)
	if options.has("default_current"):
		mat.set_shader_parameter("default_current", options["default_current"])
	if options.has("boat_pos"):
		mat.set_shader_parameter("boat_pos", options["boat_pos"])
	return mat

static func sync_clock(mat: ShaderMaterial, elapsed: float) -> void:
	if mat != null:
		mat.set_shader_parameter("clock", elapsed)

## DayNightCycle light_scale bridge. Disabled or missing DayNightCycle keeps
## the default daytime value (1.0), so the compiled daytime look is unchanged.
const DAY_NIGHT := preload("res://day_night_cycle.gd")
const DAY_LIGHT_SCALE := 1.0
const NIGHT_LIGHT_SCALE := 0.22

static func light_scale_for_darkness(darkness: float) -> float:
	return lerpf(DAY_LIGHT_SCALE, NIGHT_LIGHT_SCALE, clampf(darkness, 0.0, 1.0))

static func _day_night_for(host: Node) -> Node:
	if host == null:
		return null
	if host.has_meta("_james_day_night"):
		var cached: Variant = host.get_meta("_james_day_night")
		if cached != null and is_instance_valid(cached) and (cached as Node).is_inside_tree():
			return cached as Node
	if not host.is_inside_tree():
		return null
	var found := host.get_tree().root.find_child("DayNightCycle", true, false)
	if found != null:
		host.set_meta("_james_day_night", found)
	return found

static func day_night_darkness(host: Node) -> float:
	var day_night := _day_night_for(host)
	if day_night == null or not bool(day_night.get("enabled")):
		return 0.0
	return DAY_NIGHT.darkness_factor(float(day_night.get("time_of_day")))

static func sync_day_night(mat: ShaderMaterial, host: Node) -> void:
	if mat != null:
		mat.set_shader_parameter("light_scale", light_scale_for_darkness(day_night_darkness(host)))
