extends Node3D
# Local x limits every 50 m south, derived from the pilot's 2 m DEM.
const WEST = [-356,-268,-190,-104,0,114,166,198,224,238,250,260,260,262,264,264,268,256,250,246,248,246,242]
const EAST = [120,158,206,250,286,324,328,348,368,390,410,416,412,412,414,416,414,412,412,404,400,400,396]
const STOPS = [1000,1350,1750]
const REN = preload("res://assets/ren/ren.glb")
var rng := RandomNumberGenerator.new()
var cam := Camera3D.new()
var hud := Label.new()
var boat := Node3D.new()
var paddle := Node3D.new()
var ren := REN.instantiate() as Node3D
var pack := Node3D.new()
var stop := 1
var afloat := false
var inflation := 0.0
var speed := 0.0
var stroke := 0.0
var yaw := 0.0
var materials := {}
var preview_vel := Vector2.ZERO
var preview_time := 0.0
var preview_water_mat: ShaderMaterial

func shore(side: Array, z: float) -> float:
	var u := clampf((z-800)/50,0,side.size()-1.001)
	return lerpf(side[int(u)],side[int(u)+1],u-int(u))

func landing(i: int) -> Vector3:
	return Vector3(shore(EAST,STOPS[i])-13,0,STOPS[i])

func piece(parent: Node3D, at: Vector3, size: Vector3, color: String, roundness := 0) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	if roundness:
		var ball := SphereMesh.new()
		ball.radial_segments = roundness
		ball.rings = 5
		obj.mesh = ball
	else:
		obj.mesh = BoxMesh.new()
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color)
		materials[color] = mat
	obj.material_override = materials[color]
	parent.add_child(obj)
	obj.position = at
	obj.scale = size
	return obj

func landscape() -> void:
	var water := piece(self,Vector3(0,-1,1350),Vector3(1600,2,2200),"357675")
	preview_water_mat = ShaderMaterial.new()
	preview_water_mat.shader = Shader.new()
	preview_water_mat.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec3 boat_pos = vec3(300.0, 0.0, 1350.0);
uniform vec2 boat_dir = vec2(0.0, 1.0);
uniform float boat_speed = 0.0;
varying vec3 p;

float hash21(vec2 q) {
	q = fract(q * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float vnoise(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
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

float flow_height(vec2 xz, float t, float detail) {
	float p0 = fract(t * 0.14);
	float p1 = fract(t * 0.14 + 0.5);
	float w = abs(p0 - 0.5) * 2.0;
	vec2 q0 = (xz + vec2(0.0, -p0 * 7.5)) * vec2(0.30, 0.18);
	vec2 q1 = (xz + vec2(19.8, -p1 * 7.5 + 37.2)) * vec2(0.30, 0.18);
	float broad = mix(fbm(q0), fbm(q1), w);
	float fine = (vnoise(xz * 0.82 + vec2(t * 0.22, -t * 0.55)) * 0.6 + vnoise(xz * 1.35 + vec2(-t * 0.31, -t * 0.38)) * 0.4) * detail;
	return (broad * 0.72 + fine * 0.28) * 0.38;
}

void vertex(){p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
	float d = distance(p, CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(30.0, 175.0, d);
	float eps = mix(0.28, 0.75, smoothstep(25.0, 160.0, d));
	float h0 = flow_height(p.xz, TIME, detail);
	float hx = flow_height(p.xz + vec2(eps, 0.0), TIME, detail);
	float hz = flow_height(p.xz + vec2(0.0, eps), TIME, detail);
	vec3 n = normalize(vec3((h0 - hx) * (0.9 + detail * 0.7) / eps, 1.0, (h0 - hz) * (0.9 + detail * 0.7) / eps));
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - p);
	float ndv = clamp(dot(n, v_dir), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	vec3 sun_dir = normalize(vec3(0.46, 0.72, 0.52));
	float ndh = max(dot(n, normalize(sun_dir + v_dir)), 0.0);
	float glint = (pow(ndh, 300.0) * 1.6 + pow(ndh, 34.0) * 0.22) * (1.0 - smoothstep(60.0, 260.0, d));
	vec3 water_col = mix(vec3(0.055, 0.31, 0.38), vec3(0.022, 0.14, 0.24), smoothstep(4.0, 55.0, d));
	float caust = pow(clamp(1.0 - abs(vnoise(p.xz * 0.62 + n.xz * 0.95 + vec2(TIME * 0.11, -TIME * 0.26)) - vnoise(p.xz * 0.88 - n.xz * 0.75 + vec2(-TIME * 0.14, -TIME * 0.19))) * 2.1, 0.0, 1.0), 3.2);
	water_col += vec3(0.22, 0.38, 0.38) * caust * 0.42 * (1.0 - smoothstep(16.0, 80.0, d));
	vec3 refl_dir = reflect(-v_dir, n);
	vec3 sky_col = mix(vec3(0.72, 0.82, 0.88), vec3(0.28, 0.52, 0.78), pow(clamp(refl_dir.y, 0.0, 1.0), 0.55));
	vec3 col = mix(water_col, sky_col, clamp(fresnel * 0.82, 0.0, 0.82)) + vec3(1.0, 0.97, 0.89) * glint;
	float foam_noise = fbm(p.xz * 0.42 + vec2(TIME * 0.08, -TIME * 0.38));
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
		wake = clamp((arm * 0.82 + stern * 0.68) * (0.55 + 0.45 * foam_noise) * exp(-dist_back * 0.085) * smoothstep(0.35, 2.8, boat_speed), 0.0, 1.0);
	}
	ALBEDO = mix(col, vec3(0.94, 0.98, 1.0), wake * 0.88);
	ALPHA = clamp(max(0.68 + fresnel * 0.22, wake * 0.96), 0.62, 0.97);
}"""
	water.material_override = preview_water_mat
	for side in [-1,1]:
		var edge: Array = WEST if side<0 else EAST
		for z in range(400,2300,5):
			var x := shore(edge,z)
			var dx := shore(edge,z+5)-x
			var bank := Node3D.new()
			add_child(bank)
			bank.position = Vector3(x+dx*.5,0,z+2.5)
			bank.rotation.y = atan2(dx,5)
			piece(bank,Vector3(4*side,-.6,0),Vector3(8,2.4,10),"ad996b")
			piece(self,Vector3(x+side*160,0,z),Vector3(310,2.6,12),"73794c")
			for k in 2:
				var shrub := Vector3(x+side*rng.randf_range(6,12),2,z+k*2)
				piece(self,shrub,Vector3(9,rng.randf_range(3,8),9),["425e38","677939"][k],8)
			for j in 3:
				var h := rng.randf_range(6,18)
				var base := Vector3(x+side*rng.randf_range(10,46),1,z+rng.randf_range(-4,4))
				piece(self,base+Vector3.UP*h*.26,Vector3(.6,h*.54,.6),"584738")
				piece(self,base+Vector3.UP*h*.69,Vector3(9,h*.84,10),["476843","668046","839448","395e47","b18339"][rng.randi_range(0,4)],7)
			piece(bank,Vector3(0,.12,0),Vector3(2,1.3,3),"817c69",7)
	for i in STOPS.size():
		var dock := landing(i)
		for j in 44:
			piece(self,dock+Vector3(j*.4,.31,0),Vector3(.388,.18,3.2),"a8774c" if j%2 else "c19060")
		for s in [-1,1]:
			piece(self,dock+Vector3(.2,.35,s*1.45),Vector3(.21,2,.21),"574533")
			piece(self,dock+Vector3(.2,1.32,s*1.45),Vector3(.24,.22,.24),"fff1ba")
		piece(self,dock+Vector3(5,3,1.5),Vector3(.12,6,.12),"493829")
		piece(self,dock+Vector3(4,5.4,1.5),Vector3(2,1,.09),"ff7526")
		var sign := Label3D.new()
		sign.text = "◆  LANDING  %d" % (i+1)
		sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign.pixel_size = .006
		sign.visibility_range_begin = 10
		sign.no_depth_test = true
		sign.visibility_range_end = 120
		add_child(sign)
		sign.position = dock+Vector3(0,3,0)

func _ready() -> void:
	rng.seed = 721
	var sky := Environment.new()
	sky.background_mode = Environment.BG_SKY
	sky.sky = Sky.new()
	sky.sky.sky_material = ProceduralSkyMaterial.new()
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("e2eeff")
	sky.ambient_light_energy = .48
	sky.fog_enabled = true
	sky.fog_density = .0035
	sky.fog_light_color = Color("c2d9de")
	var world := WorldEnvironment.new()
	world.environment = sky
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_energy = .78
	sun.rotation_degrees = Vector3(-48,-38,0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 65
	add_child(sun)
	landscape()
	build_rig()
	add_child(cam)
	cam.fov = 62
	add_child(hud)
	hud.position = Vector2(24,20)
	hud.add_theme_font_size_override("font_size",20)
	hud.add_theme_constant_override("outline_size",7)
	hud.add_theme_color_override("font_outline_color",Color("132b35"))
	land(1)
	view()

func build_rig() -> void:
	add_child(boat)
	add_child(ren)
	ren.find_child("Clipboard",true,false).hide()
	ren.add_child(pack)
	# Leather satchel worn at Wilson's right hip, carrying all equipment including the folded kayak.
	piece(pack,Vector3(.25,.91,-.02),Vector3(.14,.28,.34),"6b3e23",14) # main leather body
	piece(pack,Vector3(.295,.99,-.02),Vector3(.06,.14,.33),"4f2c17",12) # overlapping flap
	piece(pack,Vector3(.33,.94,-.02),Vector3(.025,.055,.065),"cfa04c",12) # brass buckle clasp
	piece(pack,Vector3(.25,.89,.165),Vector3(.10,.15,.06),"5c341c",12) # front utility pouch
	for z_off: float in [.115, -.115]:
		var strap := MeshInstance3D.new()
		var smesh := BoxMesh.new()
		smesh.size = Vector3(.055,.58,.025)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color("4a2a16")
		smat.roughness = 0.72
		smesh.material = smat
		strap.mesh = smesh
		strap.position = Vector3(.04,1.21,z_off)
		strap.rotation.z = .62
		pack.add_child(strap)
	piece(boat,Vector3(0,.09,0),Vector3(.89,.24,3.22),"233940",20)
	for s in [-1,1]:
		piece(boat,Vector3(.39*s,.18,0),Vector3(.32,.36,3.54),"ff731c",24)
		piece(boat,Vector3(0,.24,s*1.38),Vector3(.83,.42,1.17),"ff942e",18)
		piece(boat,Vector3(0,.42,s*1.45),Vector3(.44,.11,.65),"21434a",14)
		piece(boat,Vector3(.39*s,.35,0),Vector3(.06,.04,1.14),"ffdc85",12)
	piece(boat,Vector3(0,.37,-.49),Vector3(.59,.48,.16),"25323a",14)
	boat.add_child(paddle)
	paddle.position = Vector3(0,.70,.23)
	piece(paddle,Vector3.ZERO,Vector3(2.36,.039,.039),"273139")
	for s in [-1,1]:
		piece(paddle,Vector3(s*1.05,0,0),Vector3(.52,.21,.055),"ffcc50",16)

func land(i: int) -> void:
	stop = i
	afloat = false
	inflation = 0
	speed = 0
	preview_vel = Vector2.ZERO
	if preview_water_mat != null:
		preview_water_mat.set_shader_parameter("boat_speed", 0.0)
	boat.hide()
	pack.show()
	if ren.get_parent()!=self: ren.reparent(self)
	ren.position = landing(i)+Vector3(1,.4,0)
	ren.rotation.y = -PI/2
	for suffix in ["L","R"]:
		for part in ["Thigh","Shin","Sleeve","Forearm"]:
			ren.find_child(part+suffix,true,false).rotation = Vector3.ZERO

func launch() -> void:
	afloat = true
	boat.position = landing(stop)+Vector3.LEFT*3
	yaw = -PI*.35
	boat.rotation.y = yaw
	boat.show()
	pack.show()
	ren.reparent(boat)
	ren.position = Vector3(0,-.57,-.24)
	ren.rotation.y = 0
	for suffix in ["L","R"]:
		ren.find_child("Thigh"+suffix,true,false).rotation.x = -1.72
		ren.find_child("Shin"+suffix,true,false).rotation.x = .48
		ren.find_child("Forearm"+suffix,true,false).rotation.x = -.95

func nearby() -> int:
	for i in STOPS.size():
		if boat.position.distance_to(landing(i)) < 6:
			return i
	return -1

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo(): return
	if event.keycode == KEY_R: land(stop)
	if event.keycode == KEY_K:
		if afloat and nearby()>=0: land(nearby())
		elif not afloat and inflation==0:
			inflation = .01
			boat.position = landing(stop)+Vector3.LEFT*3
			boat.rotation.y = -PI*.35
			boat.scale = Vector3.ONE*.05
			boat.show()
			pack.show()

func advance(dt: float, thrust: float, steer: float) -> void:
	preview_time += dt
	var fwd := Vector2(sin(yaw), cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var p := boat.position
	var x_w := shore(WEST, p.z)
	var x_e := shore(EAST, p.z)
	var width := maxf(x_e - x_w, 20.0)
	var bank_frac := clampf(minf(p.x - x_w, x_e - p.x) / (width * 0.5), 0.0, 1.0)
	var profile := 0.35 + 0.65 * sqrt(bank_frac)
	var tangent := Vector2((shore(WEST, p.z + 5) - shore(WEST, p.z - 5) + shore(EAST, p.z + 5) - shore(EAST, p.z - 5)) / 20.0, 1.0).normalized()
	var flow := tangent * (0.90 * profile)
	var rel_water := preview_vel - flow
	var fwd_rel := rel_water.dot(fwd)
	var lat_rel := rel_water.dot(right)
	var turn_auth := clampf(0.45 + absf(fwd_rel) * 0.14, 0.45, 1.35)
	yaw += steer * 1.7 * turn_auth * dt
	fwd = Vector2(sin(yaw), cos(yaw))
	right = Vector2(cos(yaw), -sin(yaw))
	rel_water = preview_vel - flow
	fwd_rel = rel_water.dot(fwd)
	lat_rel = rel_water.dot(right)
	var stroke_pulse := 1.0 + 0.18 * sin(stroke * 2.0) * absf(thrust)
	var thrust_accel := thrust * (7.0 if thrust > 0.0 else 4.2) * stroke_pulse
	var drag_fwd := fwd_rel * (1.05 + 0.08 * absf(fwd_rel))
	var drag_lat := lat_rel * (4.4 + 0.35 * absf(lat_rel))
	preview_vel += (fwd * (thrust_accel - drag_fwd) - right * drag_lat) * dt
	speed = preview_vel.dot(fwd)
	p.x += preview_vel.x * dt
	p.z += preview_vel.y * dt
	p.z = clampf(p.z, 900, 1800)
	p.x = clampf(p.x, shore(WEST, p.z) + 7, shore(EAST, p.z) - 5)
	for i in STOPS.size():
		var dock := landing(i)
		if absf(p.z - dock.z) < 3.65 and p.x > dock.x - 2:
			if boat.position.x <= dock.x - 2:
				p.x = dock.x - 2
				preview_vel.x = minf(preview_vel.x, 0.0)
			else:
				p.z = dock.z + signf(boat.position.z - dock.z) * 3.65
				preview_vel.y = 0.0
	p.y = 0.04 * sin(preview_time * 2.1 + p.z * 0.25)
	boat.position = p
	boat.rotation = Vector3(0.025 * cos(preview_time * 2.1 + p.z * 0.25), yaw, 0.035 * sin(stroke) * absf(thrust) - steer * clampf(absf(speed) / 5.0, 0.0, 1.0) * 0.065)
	if preview_water_mat != null:
		preview_water_mat.set_shader_parameter("boat_pos", p)
		preview_water_mat.set_shader_parameter("boat_dir", fwd)
		preview_water_mat.set_shader_parameter("boat_speed", preview_vel.length())
	animate_stroke(dt, thrust)

func animate_stroke(dt: float, thrust: float) -> void:
	stroke += dt*4.4*thrust
	var tilt := sin(stroke)*absf(thrust)
	paddle.rotation.z = tilt*.61
	paddle.rotation.y = cos(stroke)*thrust*.18
	for suffix in ["L","R"]:
		var s := 1 if suffix=="L" else -1
		ren.find_child("Sleeve"+suffix,true,false).rotation = Vector3(-1.03-s*tilt*.47,0,s*.09)

func _physics_process(dt: float) -> void:
	if afloat:
		advance(dt,float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S)),float(Input.is_key_pressed(KEY_A))-float(Input.is_key_pressed(KEY_D)))
	elif inflation>0:
		inflation = minf(1,inflation+dt*.65)
		boat.scale = Vector3.ONE*maxf(.05,smoothstep(0,1,inflation))
		if inflation>=1: launch()
	view()

func view() -> void:
	var title := "JAMES RIVER    /    "
	if afloat:
		cam.position = boat.position-boat.basis.z*4.6+Vector3.UP*2.54
		cam.look_at(boat.position+Vector3.UP*.55+boat.basis.z*1.3)
		var prompt := "K  Land and pack" if nearby()>=0 else "Look for orange flags"
		var heading := "Across river" if absf(cos(yaw)) < .28 else ("Heading upstream" if cos(yaw)<0 else "Heading downstream")
		if boat.position.z<=901 or boat.position.z>=1799: prompt = "End of preview  ·  Turn around"
		hud.text = title+heading+"\nW / S  Paddle / reverse    A / D  Steer    R  Return\n"+prompt
	else:
		cam.position = landing(stop)+Vector3(4,2.7,2.4)
		cam.look_at(landing(stop)+Vector3(-1,1,0))
		hud.text = title+"Landing %d\n" % (stop+1)+("Inflating…" if inflation>0 else "K  Unpack inflatable kayak")
