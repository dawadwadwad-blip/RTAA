extends "res://james_river.gd"

# North channel, x = -1450 to -400, at 50 m intervals.
const NORTH = [-206,-204,-200,-246,-214,-184,-148,-108,-38,-4,16,40,82,120,158,194,230,272,302,338,374,412]
const SOUTH = [420,414,180,130,138,136,128,126,132,146,166,192,224,256,288,536,576,614,670,696,732,772]
const DOCKS = [Vector3(-1000,.85,15),Vector3(-1000,.85,128)]
var obstacles: Array[Vector3] = []
var elapsed := 0.0
var marker: Label3D
var marker_want := false
var marker_alpha := 0.0
var guiding := false
var boat_vel := Vector2.ZERO
var water_mat: ShaderMaterial
var launch_yaw := 0.0
var return_pos := Vector3.INF
var return_yaw := 0.0
var boat_shake := 0.0
var _splashes: Array[Dictionary] = []
var _splash_mesh: SphereMesh
var _splash_timer := 0.0

func _ready() -> void:
	set_physics_process(false)
	set_process_unhandled_key_input(false)
	cam.free()
	hud.free()
	rng.seed = 1409
	build_rig()
	ren.hide()
	boat.hide()
	pack.reparent(get_parent().walker,false)
	channel()
	for i in DOCKS.size(): dock(i)
	bridge(Vector3(-1038,9,-35),Vector3(-1092,9,137),8,16)
	bridge(Vector3(-1120,9,225),Vector3(-1196,10,466),11,16)
	# Short vegetated bars and the longer split in the channel above Mayo.
	for j in 10:
		islet(-1310+j*23,-54+j*10,13)
	islet(-939,114,10)
	islet(-843,167,8)
	islet(-1274,92,7)
	for j in 82:
		var x := rng.randf_range(-1370,-1100)
		var z := rng.randf_range(bank(NORTH,x)+16,bank(SOUTH,x)-16)
		if absf(z-(-54+(x+1310)*.435))<20: continue
		rock(x,z,rng.randf_range(.65,2.6))
	for j in 88:
		var x := rng.randf_range(-1070,-755)
		if absf(x+1000)>9:
			tree(Vector3(x,7,bank(SOUTH,x)+rng.randf_range(12,37)))
	horizon()
	_mayo_walks()
	_south_bank()
	_batch_static_pieces()
	marker = Label3D.new()
	add_child(marker)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = DOCKS[0]+Vector3.UP*4
	marker.modulate.a = 0.0
	marker.outline_modulate.a = 0.0
	marker.hide()

func step_marker_fade(delta: float) -> void:
	if marker == null:
		return
	var target := 1.0 if marker_want else 0.0
	var rate := 8.5 if marker_want else 6.0
	marker_alpha = lerpf(marker_alpha, target, 1.0 - exp(-rate * delta))
	if marker_alpha <= 0.008 and not marker_want:
		marker_alpha = 0.0
		marker.hide()
	else:
		marker.show()
		var c := marker.modulate
		c.a = marker_alpha
		marker.modulate = c
		var oc := marker.outline_modulate
		oc.a = marker_alpha
		marker.outline_modulate = oc

func bank(edge: Array,x: float) -> float:
	var u := clampf((x+1450)/50,0,edge.size()-.001-1)
	return lerpf(edge[int(u)],edge[int(u)+1],u-int(u))

func level(x: float) -> float:
	return .85+2.65*smoothstep(1090,1440,-x)

func channel() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var other := [420,414,418,422,432,452,452,454,456,460,466,480,486,492,510,536,576,614,670,696,732,772]
	for x in range(-1780,-250,5):
		for edge in [0,1,2,2,1,3]:
			var u: float = x+5*(edge%2)
			var bank_v := 0.0 if edge<2 else 1.0
			var z := bank(NORTH,u)-7 if edge<2 else bank(other,u)+7
			surface.set_uv(Vector2(u * 0.01, bank_v))
			surface.add_vertex(Vector3(u,level(u),z+maxf(0,u+400)*.72))
	var water := MeshInstance3D.new()
	water.mesh = surface.commit()
	add_child(water)
	water_mat = ShaderMaterial.new()
	water_mat.shader = Shader.new()
	water_mat.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec3 boat_pos = vec3(-1000.0, 0.0, 15.0);
uniform vec2 boat_dir = vec2(0.0, 1.0);
uniform float boat_speed = 0.0;
varying vec3 p;
varying float v_fast;
varying float v_bank;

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

float wave_h(float x, float z, float t, float fast) {
	float s1 = sin(x * 0.28 + z * 0.14 - t * (1.8 + fast * 1.4));
	float s2 = cos(x * 0.52 - z * 0.31 - t * (2.5 + fast * 1.9));
	float s3 = sin(x * 1.15 + z * 0.88 - t * (3.6 + fast * 2.2));
	return (s1 * 0.14 + s2 * 0.08 + s3 * 0.04) * (0.28 + fast * 1.35);
}

// Dual-phase flow-advected river surface height (prevents repetitive sliding stripes).
float flow_height(vec2 xz, float t, float fast, float detail) {
	float spd = 0.72 + fast * 1.45;
	float p0 = fract(t * 0.14);
	float p1 = fract(t * 0.14 + 0.5);
	float w = abs(p0 - 0.5) * 2.0;
	vec2 flow_dir = vec2(-spd, -spd * 0.18);
	vec2 q0 = (xz + flow_dir * (p0 * 7.5)) * vec2(0.18, 0.30);
	vec2 q1 = (xz + flow_dir * (p1 * 7.5) + vec2(37.2, 19.8)) * vec2(0.18, 0.30);
	float broad = mix(fbm(q0), fbm(q1), w);
	// Fine wind-driven capillary ripples.
	vec2 c0 = xz * 0.82 + vec2(-t * (0.55 + fast * 0.65), t * 0.22);
	vec2 c1 = xz * 1.35 + vec2(-t * (0.38 + fast * 0.50), -t * 0.31);
	float fine = (vnoise(c0) * 0.6 + vnoise(c1) * 0.4) * detail;
	return (broad * 0.72 + fine * 0.28) * (0.35 + fast * 0.65);
}

void vertex(){
	float fast = smoothstep(1080., 1220., -VERTEX.x);
	VERTEX.y += wave_h(VERTEX.x, VERTEX.z, TIME, fast);
	p = VERTEX;
	v_fast = fast;
	v_bank = UV.y;
}

void fragment(){
	float x = p.x, z = p.z;
	float fast = v_fast;
	float d = distance(p, CAMERA_POSITION_WORLD);
	float bank_edge = min(v_bank, 1.0 - v_bank) * 2.0;
	float shallow = 1.0 - smoothstep(0.0, 0.26, bank_edge);
	float deep_t = smoothstep(0.02, 0.62, bank_edge);
	float detail = 1.0 - smoothstep(30.0, 175.0, d);

	// Surface normal from organic dual-phase fBM + capillary ripples.
	float eps = mix(0.28, 0.75, smoothstep(25.0, 160.0, d));
	float h0 = flow_height(p.xz, TIME, fast, detail);
	float hx = flow_height(p.xz + vec2(eps, 0.0), TIME, fast, detail);
	float hz = flow_height(p.xz + vec2(0.0, eps), TIME, fast, detail);
	float bump = (0.95 + fast * 0.85) * (0.55 + detail * 0.65);
	vec3 n = normalize(vec3((h0 - hx) * bump / eps, 1.0, (h0 - hz) * bump / eps));

	// Physical water Fresnel (F0 = 0.02 for freshwater).
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - p);
	float ndv = clamp(dot(n, v_dir), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Natural sunlight specular reflection (tight diamond glints + soft warm sheen).
	vec3 sun_dir = normalize(vec3(0.46, 0.72, 0.52));
	vec3 half_v = normalize(sun_dir + v_dir);
	float ndh = max(dot(n, half_v), 0.0);
	float shade = smoothstep(6., 10., abs(x + 1048. + 0.315 * z));
	float spec_tight = pow(ndh, 300.0) * 1.65;
	float spec_broad = pow(ndh, 34.0) * 0.22;
	float glint = (spec_tight + spec_broad) * (1.0 - smoothstep(60.0, 260.0, d)) * mix(0.18, 1.0, shade);

	// Clear freshwater palette: translucent aquamarine shallows -> crisp teal -> deep sapphire-blue.
	vec3 shoal_col = vec3(0.14, 0.50, 0.49);
	vec3 mid_col = vec3(0.055, 0.31, 0.38);
	vec3 deep_col = vec3(0.022, 0.14, 0.24);
	float boil = fbm(p.xz * 0.09 + vec2(-TIME * 0.09, TIME * 0.02));
	vec3 water_col = mix(shoal_col, mid_col, smoothstep(0.0, 0.42, deep_t));
	water_col = mix(water_col, deep_col, smoothstep(0.35, 1.0, deep_t));
	water_col *= 0.90 + 0.20 * boil;

	// Crisp organic sunlit caustics visible through the clear shallow & mid-shallow water.
	float caust_a = vnoise(p.xz * 0.62 + n.xz * 0.95 + vec2(-TIME * 0.26, TIME * 0.11));
	float caust_b = vnoise(p.xz * 0.88 - n.xz * 0.75 + vec2(-TIME * 0.19, -TIME * 0.14));
	float caust = pow(clamp(1.0 - abs(caust_a - caust_b) * 2.1, 0.0, 1.0), 3.2);
	float caust_mask = (0.35 + 0.65 * shallow) * (1.0 - smoothstep(18.0, 88.0, d)) * shade;
	water_col += vec3(0.22, 0.38, 0.38) * caust * 0.52 * caust_mask;

	// Clear sky + subtle wooded bank reflection along grazing angles.
	vec3 refl_dir = reflect(-v_dir, n);
	float sky_t = clamp(refl_dir.y, 0.0, 1.0);
	vec3 horizon_col = vec3(0.72, 0.82, 0.88);
	vec3 zenith_col = vec3(0.28, 0.52, 0.78);
	vec3 sky_col = mix(horizon_col, zenith_col, pow(sky_t, 0.55));
	float tree_refl = smoothstep(0.24, 0.02, bank_edge) * (1.0 - smoothstep(0.12, 0.50, sky_t));
	vec3 env_col = mix(sky_col, vec3(0.10, 0.16, 0.11), tree_refl * 0.42);
	env_col *= mix(0.48, 1.0, shade);

	vec3 col = mix(water_col, env_col, clamp(fresnel * 0.82, 0.0, 0.82));
	col += vec3(1.0, 0.97, 0.89) * glint;

	// Organic noise-broken lacy whitewater foam (rapids, shoreline surf, and kayak V-wake).
	float foam_noise = fbm(p.xz * 0.42 + vec2(-TIME * (0.35 + fast * 0.85), TIME * 0.08));
	float rapid_foam = fast * smoothstep(0.56, 0.82, foam_noise * 0.78 + h0 * 0.45);
	float shore_foam = smoothstep(0.09, 0.008, bank_edge) * smoothstep(0.48, 0.78, foam_noise + 0.12 * sin(TIME * 1.1 + x * 0.3));

	vec2 rel = p.xz - boat_pos.xz;
	vec2 dir = normalize(boat_dir + vec2(0.0001, 0.0));
	vec2 side_v = vec2(-dir.y, dir.x);
	float along = dot(rel, dir);
	float across = abs(dot(rel, side_v));
	float wake = 0.0;
	if (boat_speed > 0.35 && along < -0.5 && along > -22.0) {
		float dist_back = -along;
		float spread = 0.55 + dist_back * 0.34;
		float arm = exp(-pow((across - spread) / (0.30 + dist_back * 0.09), 2.0));
		float stern = exp(-pow(across / (0.58 + dist_back * 0.14), 2.0)) * exp(-dist_back * 0.28);
		float ripple = 0.55 + 0.45 * foam_noise;
		wake = clamp((arm * 0.82 + stern * 0.68) * ripple * exp(-dist_back * 0.085) * smoothstep(0.35, 2.8, boat_speed), 0.0, 1.0);
	}

	float foam = clamp(rapid_foam * 0.88 + shore_foam * 0.48 + wake * 0.88, 0.0, 1.0);
	vec3 foam_col = mix(vec3(0.68, 0.76, 0.80), vec3(0.94, 0.98, 1.0), shade);
	ALBEDO = mix(col, foam_col, foam) * mix(0.62, 1.05, shade);
	// Clear transparency along banks and shallows, deepening naturally in the center channel.
	float base_alpha = mix(0.48, 0.86, deep_t);
	ALPHA = clamp(max(base_alpha + fresnel * 0.22, foam * 0.96), 0.46, 0.97);
}"""
	water.material_override = water_mat

func solid(obj: MeshInstance3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 8
	add_child(body)
	body.transform = Transform3D(obj.basis.orthonormalized(),obj.position)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = obj.scale
	body.add_child(shape)

func dock(i: int) -> void:
	var sign_z := -1 if i==0 else 1
	var tip: Vector3 = DOCKS[i]
	var base := Vector3(tip.x,8.67 if i==0 else 8.45,tip.z+sign_z*24)
	solid(piece(self,base+Vector3(0,-.13,sign_z*5.22),Vector3(3.6,.26,11.8),"986744"))
	var end := tip+Vector3(0,.42,sign_z*3)
	var ramp := piece(self,(base+end)*.5-Vector3.UP*.13,Vector3(3.6,.26,end.distance_to(base)+.06),"986744")
	ramp.rotation.x = -sign_z*atan2(base.y-end.y,21)
	solid(ramp)
	solid(piece(self,tip+Vector3(0,.27,sign_z*1.4),Vector3(4,.3,3.6),"b48051"))
	for s in [-1,1]:
		for j in 9:
			var pos := end.lerp(base,j/8.)+Vector3(s*1.69,0,0)
			piece(self,pos,Vector3(.14,2.15,.14),"564335")
		var rail := piece(self,ramp.position+Vector3(s*1.69,1.16,0),Vector3(.15,.13,ramp.scale.z),"684637")
		rail.rotation.x = ramp.rotation.x
		solid(rail)
	piece(self,tip+Vector3(1.8,2,0),Vector3(.1,4,.1),"59382a")
	piece(self,tip+Vector3(2.5,3.6,0),Vector3(1.5,.78,.08),"ff7018")

func bridge(a: Vector3,b: Vector3,count: int,width: float) -> void:
	var length := a.distance_to(b)
	var axis := (b-a).normalized()
	var right := Vector3(axis.z,0,-axis.x).normalized()
	var angle := atan2(axis.x,axis.z)
	var deck := piece(self,(a+b)*.5-Vector3.UP*.57,Vector3(width,1.14,length),"928575")
	deck.rotation.y = angle
	deck.rotation.x = -asin(axis.y)
	solid(deck)
	for s in [-1,1]:

		piece(self,(a+b)*.5+right*s*(width/2-.6)-Vector3.UP*1.23,Vector3(.62,.6,length),"564737").rotation = deck.rotation
	for j in range(1,count):
		var at := a.lerp(b,float(j)/count)
		piece(self,at-Vector3.UP*5.7,Vector3(width-1,9,2.7),"8e8172").rotation.y = angle
		piece(self,at-Vector3.UP*1.65,Vector3(width,1.2,4),"ae9e89").rotation.y = angle
		for k in range(-6,7,2):
			var p := at+right*k
			obstacles.append(Vector3(p.x,p.z,2.2))

func tree(at: Vector3) -> void:
	var h := rng.randf_range(4,11)
	piece(self,at+Vector3.UP*(h*.19),Vector3(.37,h*.82,.38),"604735")
	for j in 3:
		var crown := at+Vector3(rng.randf_range(-2,2),h*.65+j*.52,rng.randf_range(-2,2))
		piece(self,crown,Vector3(5,h*.61,5),["485d2e","718333","9e992e","c9892c","567339"][rng.randi_range(0,4)],8)

func rock(x: float,z: float,r: float) -> void:
	var pos := Vector3(x,level(x),z)
	var stone := piece(self,pos,Vector3(r*2,r*.88,r*1.6),["70685e","8a847a","9c886e"][rng.randi_range(0,2)],7)
	stone.rotation = Vector3(.18,rng.randf_range(-1,1),.14)
	obstacles.append(Vector3(x,z,r))
	piece(self,pos+Vector3(r*.75,.05,0),Vector3(r*2,.14,r*1.6),"ceded5",9)

func islet(x: float,z: float,r: float) -> void:
	var at := Vector3(x,level(x),z)
	piece(self,at,Vector3(r*2,4,r*2),"887646",14)
	obstacles.append(Vector3(x,z,r))
	for j in 12:
		var a := j*TAU/12
		rock(x+cos(a)*r,z+sin(a)*r,rng.randf_range(.65,1.6))
		tree(at+Vector3(cos(a)*r*.64,1.45,sin(a)*r*.64))

func horizon() -> void:
	# Distant silhouettes outside the western edge of the detailed pilot.
	for j in 50:
		var at := Vector3(-1500-j*6,0,-470+j*19)
		piece(self,at,Vector3(230,rng.randf_range(27,58),85),"405936",10)
	for j in 13:
		var at := Vector3(-1460-j*33,0,-285+rng.randf_range(-55,30))
		var h := rng.randf_range(45,105)
		if j==4 or j==6: h = 130
		var tint: String = ["95543e","4a7083","bea684","664841"][j%4]
		piece(self,at+Vector3.UP*h*.5,Vector3(32,h,39),tint)
		for k in range(24,int(h),4):
			piece(self,at+Vector3.UP*k,Vector3(32.2,2.3,39.2),"344c58")
		for k in range(-15,16,5):
			piece(self,at+Vector3(k,h*.5,19.65),Vector3(1.1,h,.65),tint)
		piece(self,at+Vector3.UP*(h+2),Vector3(25,6,30),"887d71")
	for j in 130:
		var x := rng.randf_range(-1350,-600)
		if absf(x+1000)<15 or absf(x+1040)<13: continue
		var z := bank(NORTH,x)
		var pos := Vector3(x,level(x)+.5,z+3)
		piece(self,pos,Vector3(14,4,10),"636339",9)
		tree(pos)
	for j in 110:
		var x := rng.randf_range(-1250,-1090)
		var z := -13+(x+1200)*.35+rng.randf_range(-6,23)
		tree(Vector3(x,4.2,z))
	for j in 48:
		var x := rng.randf_range(-1350,-1080)
		var z := rng.randf_range(42,118)
		rock(x,z,rng.randf_range(1.1,3.2))

func landing(i: int) -> Vector3:
	return DOCKS[i]

func nearby() -> int:
	for i in DOCKS.size():
		if boat.position.distance_to(DOCKS[i])<6: return i
	return -1

func shore_info(pos: Vector3) -> Dictionary:
	if pos.x < -1370.0 or pos.x > -540.0:
		return {"valid": false}
	var z_n := bank(NORTH, pos.x)
	var z_s := bank(SOUTH, pos.x)
	var water_y := level(pos.x)
	var d_n := absf(pos.z - z_n)
	var d_s := absf(pos.z - z_s)
	var inside_water := pos.z >= z_n and pos.z <= z_s
	if not inside_water and minf(d_n, d_s) > 18.0:
		return {"valid": false}
	if absf(pos.y - water_y) > 12.0:
		return {"valid": false}
	var is_north := d_n <= d_s
	var bank_z := z_n if is_north else z_s
	var water_z := clampf(z_n + 10.5 if is_north else z_s - 10.5, z_n + 10.0, z_s - 10.0)
	var land_z := z_n - 2.0 if is_north else z_s + 2.0
	return {
		"valid": true,
		"is_north": is_north,
		"launch_pos": Vector3(pos.x, water_y, water_z),
		"launch_yaw": 0.0 if is_north else PI,
		"land_pos": Vector3(pos.x, maxf(pos.y, water_y + 0.5), land_z if inside_water else pos.z),
		"land_yaw": PI if is_north else 0.0,
		"bank_dist": absf(pos.z - bank_z),
	}


func near_any_shore(pos: Vector3) -> bool:
	if nearby() >= 0:
		return true
	var z_n := bank(NORTH, pos.x)
	var z_s := bank(SOUTH, pos.x)
	return pos.z <= z_n + 18.0 or pos.z >= z_s - 18.0


func _ground_land_pos(d: Node, target: Vector3, is_north := true) -> Vector3:
	var inland_z := -1.0 if is_north else 1.0
	var water_y := level(target.x)
	if d.get_world_3d() != null:
		var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
		for step_m: float in [0.0, 2.5, 5.0]:
			var probe := target + Vector3(0.0, 0.0, inland_z * step_m)
			var ray := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 10.0, probe - Vector3.UP * 6.0, d.WALK_MASK)
			var hit: Dictionary = space.intersect_ray(ray)
			if not hit.is_empty() and hit.normal.y >= 0.72 and hit.position.y >= water_y + 0.15:
				return hit.position + Vector3.UP * 0.06
	return Vector3(target.x, water_y + 0.55, target.z)


func leave_water(d: Node, i: int, custom_pos := Vector3.INF, custom_yaw := 0.0, is_north := true) -> void:
	afloat = false
	inflation = 0
	speed = 0
	boat_vel = Vector2.ZERO
	if water_mat != null:
		water_mat.set_shader_parameter("boat_speed", 0.0)
	boat.hide()
	ren.hide()
	pack.show()
	if custom_pos.is_finite():
		d.walk_yaw = custom_yaw
		d.walker.step_out(_ground_land_pos(d, custom_pos, is_north), d.walk_yaw)
	else:
		d.walk_yaw = PI if i==0 else 0.0
		d.walker.step_out(DOCKS[i]+Vector3(0,.47,-1 if i==0 else 1),d.walk_yaw)
	d.walker.animation.get_parent().show()
	d.camera.fov = 67.0
	d.survey_stream.set_focus(d.walker.position)
	d.update_walk_camera()
	d.update_hud()

func travel(d: Node,dt: float) -> bool:
	var pressed := Input.is_action_just_pressed("kayak")
	if not afloat and inflation==0:
		var near := -1
		for i in DOCKS.size():
			if d.walker.position.distance_to(DOCKS[i])<4: near = i
		var shore := {} if near >= 0 else shore_info(d.walker.position)
		if near < 0 and not shore.get("valid", false):
			if pressed: guiding = not guiding
			marker_want = guiding or d.walker.position.distance_to(DOCKS[0])<120
			if marker_want:
				var dist: float = d.walker.position.distance_to(DOCKS[0])
				marker.position = DOCKS[0] + Vector3.UP * 4.0
				marker.pixel_size = clampf(dist*.0008,.006,.8)
				marker.text = "JAMES RIVER  •  %d m  (K to toggle)" % dist
			return false
		guiding = false
		var launch_at: Vector3 = (DOCKS[near] + Vector3(0, 0, 3 if near == 0 else -3)) if near >= 0 else shore.launch_pos
		marker_want = true
		marker.position = launch_at + Vector3.UP * 2.2
		marker.pixel_size = 0.008
		marker.text = "◆  K  LAUNCH KAYAK"
		d.show_interaction("K  Unpack kayak from satchel · James River")
		if not pressed: return false
		marker_want = false
		inflation = .01
		if near >= 0:
			stop = near
			boat.position = launch_at
			launch_yaw = 0 if stop==0 else PI
			return_pos = Vector3.INF
			return_yaw = PI if stop==0 else 0.0
		else:
			stop = 0 if shore.is_north else 1
			boat.position = shore.launch_pos
			launch_yaw = float(shore.launch_yaw)
			return_pos = shore.land_pos
			return_yaw = float(shore.land_yaw)
		yaw = launch_yaw
		boat.rotation.y = yaw
		boat.scale = Vector3.ONE*.05
		pack.show()
		boat.show()
	if Input.is_action_just_pressed("retry"):
		leave_water(d, stop, return_pos, return_yaw, stop == 0)
		return true
	if not afloat:
		inflation = minf(1,inflation+dt*.7)
		boat.scale = Vector3.ONE*maxf(.05,smoothstep(0,1,inflation))
		d.status.text = "Inflating kayak…"
		if inflation<1: return true
		var pos := boat.position
		super.launch()
		boat.position = pos
		yaw = launch_yaw
		ren.show()
		d.walker.animation.get_parent().hide()
	elif pressed and near_any_shore(boat.position):
		var dock_i := nearby()
		if dock_i >= 0:
			leave_water(d, dock_i)
		else:
			var out := shore_info(boat.position)
			leave_water(d, stop, out.get("land_pos", return_pos), float(out.get("land_yaw", return_yaw)), bool(out.get("is_north", stop == 0)))
		return true
	advance(dt,Input.get_axis("brake","gas"),Input.get_axis("right","left"))
	d.walker.position = boat.position
	d.survey_stream.set_focus(boat.position)
	d.camera.position = boat.position-boat.basis.z*4.8+Vector3.UP*2.48
	if boat_shake > 0.001:
		var mag := boat_shake * boat_shake * 0.34
		d.camera.position += Vector3(sin(elapsed * 55.0) * mag, cos(elapsed * 69.0) * mag * 0.7, sin(elapsed * 43.0) * mag * 0.45)
		boat_shake = maxf(0.0, boat_shake - dt * 2.2)
	d.camera.look_at(boat.position+Vector3.UP*.58+boat.basis.z*1.2)
	d.location_label.text = "JAMES RIVER   /   MAYO ISLAND"
	d.speedometer.text = "Kayak  ·  %.1f m/s" % absf(speed)
	d.controls.text = "W / S  Paddle    A / D  Steer    K  Land on shore    R  Return to launch"
	var dock_near := nearby() >= 0
	var shore_near := near_any_shore(boat.position)
	d.status.text = "K  Land at dock" if dock_near else ("K  Land here (shore)" if shore_near else ("Rapids" if boat.position.x < -1100 else "East · downstream    West · upstream"))
	if boat.position.x<=-1369 or boat.position.x>=-541: d.status.text = "End of river route · Turn around"
	return true

func wave_height(x: float, z: float, t: float, fast: float) -> float:
	var s1 := sin(x * 0.28 + z * 0.14 - t * (1.8 + fast * 1.4))
	var s2 := cos(x * 0.52 - z * 0.31 - t * (2.5 + fast * 1.9))
	var s3 := sin(x * 1.15 + z * 0.88 - t * (3.6 + fast * 2.2))
	return (s1 * 0.14 + s2 * 0.08 + s3 * 0.04) * (0.28 + fast * 1.35)


func river_flow(x: float, z: float) -> Vector2:
	# Smooth channel centerline tangent from bank derivatives.
	var z_prev := (bank(NORTH, x - 20.0) + bank(SOUTH, x - 20.0)) * 0.5
	var z_next := (bank(NORTH, x + 20.0) + bank(SOUTH, x + 20.0)) * 0.5
	var tangent := Vector2(40.0, z_next - z_prev).normalized()
	# Faster flow in the center chute, slower boundary layer along the banks.
	var z_n := bank(NORTH, x)
	var z_s := bank(SOUTH, x)
	var width := maxf(z_s - z_n, 20.0)
	var bank_frac := clampf(minf(z - z_n, z_s - z) / (width * 0.5), 0.0, 1.0)
	var profile := 0.35 + 0.65 * sqrt(bank_frac)
	var fast := smoothstep(1080.0, 1220.0, -x)
	var base_spd := (0.85 + fast * 1.95) * profile
	var flow := tangent * base_spd
	# Add upstream deflection and downstream eddy slack water around rocks, piers, and islets.
	var normal := Vector2(-tangent.y, tangent.x)
	for bar: Vector3 in obstacles:
		var rel := Vector2(x - bar.x, z - bar.y)
		var r := maxf(bar.z, 1.0)
		var max_range := r * 4.5 + 8.0
		if absf(rel.x) > max_range or absf(rel.y) > max_range:
			continue
		var dist_sq := rel.length_squared()
		if dist_sq < 0.01 or dist_sq > max_range * max_range:
			continue
		var along := rel.dot(tangent)
		var across := rel.dot(normal)
		if along > 0.0 and along < r * 3.8 + 6.0 and absf(across) < r * 1.65 + 2.0:
			# Downstream eddy slows and gently reverses the center wake.
			var wake_t := (1.0 - along / (r * 3.8 + 6.0)) * (1.0 - absf(across) / (r * 1.65 + 2.0))
			flow -= tangent * (base_spd * 0.88 * wake_t)
		elif along <= 0.0 and along > -(r * 2.4 + 4.0) and absf(across) < r * 2.2 + 3.0:
			# Upstream bow deflection guides floating craft smoothly around obstacles.
			var push_t := (1.0 - (-along) / (r * 2.4 + 4.0)) * (1.0 - absf(across) / (r * 2.2 + 3.0))
			var sign_side := 1.0 if across >= 0.0 else -1.0
			flow += normal * (sign_side * base_spd * 0.55 * push_t)
	return flow


func advance(dt: float,thrust: float,steer: float) -> void:
	elapsed += dt
	var fwd := Vector2(sin(yaw), cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var p := boat.position
	var fast := smoothstep(1080.0, 1220.0, -p.x)
	var flow := river_flow(p.x, p.z)
	# Weathercocking: sideways current slightly nudges yaw toward downstream.
	var rel_water := boat_vel - flow
	var fwd_rel := rel_water.dot(fwd)
	var lat_rel := rel_water.dot(right)
	var turn_authority := clampf(0.45 + absf(fwd_rel) * 0.14, 0.45, 1.35)
	yaw += (steer * 1.72 * turn_authority - clampf(lat_rel, -2.0, 2.0) * 0.14 * fast) * dt
	fwd = Vector2(sin(yaw), cos(yaw))
	right = Vector2(cos(yaw), -sin(yaw))
	rel_water = boat_vel - flow
	fwd_rel = rel_water.dot(fwd)
	lat_rel = rel_water.dot(right)
	# Paddle stroke surge + anisotropic keel drag (glides forward, resists sliding sideways).
	var stroke_pulse := 1.0 + 0.18 * sin(stroke * 2.0) * absf(thrust)
	var thrust_accel := thrust * (7.2 if thrust > 0.0 else 4.4) * stroke_pulse
	var drag_fwd := fwd_rel * (1.05 + 0.08 * absf(fwd_rel))
	var drag_lat := lat_rel * (4.4 + 0.35 * absf(lat_rel))
	boat_vel += (fwd * (thrust_accel - drag_fwd) - right * drag_lat) * dt
	speed = boat_vel.dot(fwd)
	p.x += boat_vel.x * dt
	p.z += boat_vel.y * dt
	# Glancing hydrodynamic deflection off rocks, islets, and bridge piers.
	for bar: Vector3 in obstacles:
		var offset := Vector2(p.x - bar.x, p.z - bar.y)
		var min_d := bar.z + 1.38
		var d_sq := offset.length_squared()
		if d_sq < min_d * min_d:
			var n := offset / maxf(sqrt(d_sq), 0.001)
			p.x = bar.x + n.x * min_d
			p.z = bar.y + n.y * min_d
			var vn := boat_vel.dot(n)
			if vn < 0.0:
				boat_vel -= 1.35 * vn * n
				if vn < -0.25:
					boat_shake = maxf(boat_shake, clampf(-vn / 5.5, 0.12, 0.42))
					for s_i in range(3):
						var s_off := Vector3(n.x * -0.9 + randf_range(-0.4, 0.4), 0.12, n.y * -0.9 + randf_range(-0.4, 0.4))
						var s_vel := Vector3(n.x * randf_range(0.8, 2.2), randf_range(1.2, 2.4), n.y * randf_range(0.8, 2.2))
						_spawn_splash(p + s_off, s_vel, randf_range(0.55, 0.85), randf_range(0.35, 0.55))
	_splash_timer = maxf(0.0, _splash_timer - dt)
	if absf(thrust) > 0.1 and absf(speed) > 0.8 and _splash_timer <= 0.0:
		_splash_timer = 0.11
		var side_sign := -1.0 if sin(stroke) < 0.0 else 1.0
		var bow_off := Vector3(fwd.x * 0.7 + right.x * side_sign * 0.65, 0.08, fwd.y * 0.7 + right.y * side_sign * 0.65)
		var spray_vel := Vector3(-fwd.x * 0.8 + right.x * side_sign * 0.9, randf_range(0.7, 1.3), -fwd.y * 0.8 + right.y * side_sign * 0.9)
		_spawn_splash(p + bow_off, spray_vel, randf_range(0.42, 0.62), randf_range(0.32, 0.48))
	_step_splashes(dt)
	p.x = clampf(p.x, -1370.0, -540.0)
	var z_min := bank(NORTH, p.x) + 10.0
	var z_max := bank(SOUTH, p.x) - 10.0
	if p.z < z_min:
		p.z = z_min
		boat_vel.y = maxf(boat_vel.y, 0.0)
	elif p.z > z_max:
		p.z = z_max
		boat_vel.y = minf(boat_vel.y, 0.0)
	if absf(p.x + 1000.0) < 4.0:
		p.z = clampf(p.z, 17.4, 125.6)
	# Match boat elevation, pitch, and roll to local wave height & slope.
	var eps := 1.2
	var h_c := wave_height(p.x, p.z, elapsed, fast)
	var h_fwd := wave_height(p.x + fwd.x * eps, p.z + fwd.y * eps, elapsed, fast)
	var h_right := wave_height(p.x + right.x * eps, p.z + right.y * eps, elapsed, fast)
	var pitch := -atan2(h_fwd - h_c, eps) * 0.75
	var roll := atan2(h_right - h_c, eps) * 0.75 + 0.04 * sin(stroke) * absf(thrust) - steer * clampf(absf(speed) / 5.0, 0.0, 1.0) * 0.075
	p.y = level(p.x) + h_c
	boat.position = p
	boat.rotation = Vector3(pitch, yaw, roll)
	if water_mat != null:
		water_mat.set_shader_parameter("boat_pos", p)
		water_mat.set_shader_parameter("boat_dir", fwd)
		water_mat.set_shader_parameter("boat_speed", boat_vel.length())
	animate_stroke(dt, thrust)

func _spawn_splash(at: Vector3, vel: Vector3, start_scale: float, life: float) -> void:
	if _splashes.size() >= 24:
		return
	if _splash_mesh == null:
		_splash_mesh = SphereMesh.new()
		_splash_mesh.radius = 0.22
		_splash_mesh.height = 0.44
		_splash_mesh.radial_segments = 6
		_splash_mesh.rings = 4
	var node := MeshInstance3D.new()
	node.mesh = _splash_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.86, 0.96, 0.99, 0.65)
	node.material_override = mat
	node.position = at
	node.scale = Vector3.ONE * start_scale
	add_child(node)
	_splashes.append({"node": node, "mat": mat, "vel": vel, "life": life, "max_life": life, "start_scale": start_scale})

func _step_splashes(dt: float) -> void:
	for i: int in range(_splashes.size() - 1, -1, -1):
		var sp: Dictionary = _splashes[i]
		var life := float(sp["life"]) - dt
		var node := sp["node"] as MeshInstance3D
		if life <= 0.0 or node == null:
			if node != null:
				node.queue_free()
			_splashes.remove_at(i)
			continue
		var t := 1.0 - life / float(sp["max_life"])
		var vel: Vector3 = sp["vel"]
		vel.y -= 5.8 * dt
		node.position += vel * dt
		node.scale = Vector3.ONE * lerpf(float(sp["start_scale"]), float(sp["start_scale"]) * 1.9, t)
		var mat := sp["mat"] as StandardMaterial3D
		var c := mat.albedo_color
		c.a = 0.65 * (1.0 - t)
		mat.albedo_color = c
		sp["vel"] = vel
		sp["life"] = life

# Only direct, static piece() meshes. Boat, player, water shader and collision stay separate.
func _batch_static_pieces() -> void:
	var groups := {}
	for part in get_children():
		if not part is MeshInstance3D or not part.material_override is StandardMaterial3D:
			continue
		var shape := 0
		if part.mesh is SphereMesh:
			shape = part.mesh.radial_segments
		elif not part.mesh is BoxMesh:
			continue
		var key := Vector3i(floori(part.position.x/128),shape,floori(part.position.z/128))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(part)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	for key: Vector3i in groups:
		var parts: Array = groups[key]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = parts[0].mesh
		batch.instance_count = parts.size()
		for i in parts.size():
			var item: MeshInstance3D = parts[i]
			batch.set_instance_transform(i,item.transform)
			batch.set_instance_color(i,item.material_override.albedo_color)
			item.free()
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		group.material_override = paint
		add_child(group)

# RichmondVA Mapillary 2993061970849957 and 2067913133625072.
func _parapet(a: Vector3,b: Vector3,axes: Basis) -> void:
	var length := a.distance_to(b)
	var bays := roundi(length/4.6)
	var pitch := length/bays/5.
	for height: float in [.13,.94]:
		piece(self,(a+b)*.5+Vector3.UP*height,Vector3(.39,.19,length),"b4a18b").basis = axes.scaled_local(Vector3(.39,.19,length))
	for i in bays+1:
		var pos := a.lerp(b,float(i)/bays)
		piece(self,pos+Vector3.UP*.57,Vector3.ONE,"ae9a84").basis = axes.scaled_local(Vector3(.5,1.14,.39))
		if i == bays: break
		for j in 5:
			var center := pos+axes.z*pitch*(j+.5)+Vector3.UP*.535
			for side: float in [-1.,1.]:
				var diagonal := axes*Basis(Vector3.RIGHT,side*atan2(.67,pitch))
				piece(self,center,Vector3.ONE,"a7947e").basis = diagonal.scaled_local(Vector3(.23,.135,Vector2(pitch,.67).length()))

# Southern span looking downstream. Distant masses only, outside the boat channel.
func _south_bank() -> void:
	for j in 36:
		var x := -1065.+j*5.8
		var z := bank(SOUTH,x)+14.
		tree(Vector3(x,4.1,z))
		piece(self,Vector3(x,2.8,z),Vector3(16,6,16),"526034",9)
	# Silo group, high elevator and lower outboard bins in 2067913133625072.
	var base := Vector3(-874,0,521)
	for j in 9:
		var h := 33. if j<6 else 20.
		var pos := base+Vector3(j*5.2,0,j*2.)
		piece(self,pos+Vector3.UP*h*.5,Vector3(5.4,h,11),"938b80")
		piece(self,pos+Vector3(-2.4,h*.5,-5.5),Vector3(.5,h,.5),"675e54")
	for j in [0,5]:
		var top := base+Vector3(j*5.2,0,j*2.)
		piece(self,top+Vector3.UP*22,Vector3(6,44,12),"77695d")
	piece(self,base+Vector3(13,40,5),Vector3(29,2.5,3),"504942").rotation.y = -.367

# Use the same controls as TargetRoadsBridges. The original river deck
# supplies the dock connection and its independent collision underneath.
func _mayo_walks() -> void:
	const Network := preload("res://tools/metro_network.gd")
	Network.load_network()
	for way in Network.ways:
		if not way.br or way.name != "Mayo Bridge": continue
		for i in range(1,way.pts.size()):
			var u: Array = way.pts[i-1]
			var v: Array = way.pts[i]
			var a := Vector3(u[0],u[1],u[2])
			var b := Vector3(v[0],v[1],v[2])
			var axis := (b-a).normalized()
			var right := Vector3(axis.z,0,-axis.x).normalized()
			var axes := Basis(right,axis.cross(right),axis)
			var length := a.distance_to(b)
			for s: float in [-1.,1.]:
				var shift := right*s*8.16+Vector3.UP*.14
				var walk := piece(self,(a+b)/2+right*s*7.57-Vector3.UP*.06,Vector3.ONE,"b5a394")
				walk.basis = axes.scaled_local(Vector3(1.64,.4,length+.15))
				_parapet(a+shift,b+shift,axes)
				var count := maxi(1,roundi(length/22.))
				for j in count:
					var foot := a.lerp(b,(j+.5)/count)+shift
					piece(self,foot+Vector3.UP*2,Vector3(.24,4,.24),"988775")
					for k in 3:
						var w := .86-.16*k
						piece(self,foot+Vector3.UP*(.65+k*.3),Vector3.ONE,"ab9983").basis = axes.scaled_local(Vector3(w,.32,w))
					piece(self,foot-right*s*.75+Vector3.UP*4,Vector3.ONE,"67655f").basis = axes.scaled_local(Vector3(1.5,.08,.08))
					piece(self,foot-right*s*1.5+Vector3.UP*3.9,Vector3(.55,.24,.34),"ded5bb",8)
