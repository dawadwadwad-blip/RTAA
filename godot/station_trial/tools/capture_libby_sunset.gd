extends SceneTree
## Reproduce the two photo compositions with a camera-only sunset.
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var destination := OS.get_environment("RVA_COMPARE_OUT")
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("RVA_COMPARE_CONFIG")))
	var world := (load(config.scene) as PackedScene).instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for layer in world.find_children("*","CanvasLayer",true,false):
		layer.hide()
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.far = 1500
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type sky;
float random_cell(vec2 p){
	vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise_at(vec2 p){
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(random_cell(i),random_cell(i+vec2(1,0)),f.x),
		mix(random_cell(i+vec2(0,1)),random_cell(i+vec2(1)),f.x),f.y);
}
void sky(){
	float h = max(EYEDIR.y,0.0);
	float d = length(EYEDIR-normalize(vec3(-1.0,.037,-.127)));
	vec2 wind = vec2(EYEDIR.z*9.0,EYEDIR.y*48.0);
	float wisps = noise_at(wind)*.6 + noise_at(wind*2.15)*.27 + noise_at(wind*4.4)*.13;
	vec3 haze = mix(vec3(.87,.405,.284),vec3(.52,.47,.505),smoothstep(0.,.18,h));
	vec3 dusk = mix(haze,vec3(.16,.219,.322),smoothstep(.085,.48,h));
	dusk = mix(dusk,vec3(.335,.293,.378),smoothstep(.44,.8,wisps)*.55*smoothstep(.01,.12,h));
	dusk += vec3(.65,.41,.143)*exp(-12.*d) + vec3(3.,2.,1.6)*(1.-smoothstep(.009,.014,d));
	COLOR = mix(vec3(.27,.265,.315),dusk,smoothstep(-.018,.008,EYEDIR.y));
}
"""
	sky.shader = shader
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c7c5dd")
	env.ambient_light_energy = 0.69
	env.fog_enabled = true
	env.fog_density = 0.00115
	env.fog_light_color = Color("c29b98")
	env.fog_sky_affect = 0.0
	cam.environment = env
	driver.sun.global_basis = Basis.looking_at(Vector3(1,-0.16,0.127).normalized(),Vector3.UP)
	driver.sun.light_color = Color("ffad73")
	driver.sun.light_energy = 1.04
	for shot in config.points:
		var pos := Vector3(shot.position[0],shot.position[1],shot.position[2])
		var aim := Vector3(shot.target[0],shot.target[1],shot.target[2])
		world.get_node("GISLayers").load_now(pos)
		driver.facades.set_focus(pos)
		# Extra headroom for the cap and a clear sky margin.
		if shot.name == "West":
			aim.y += 7.6
			aim.z += 5.2
		cam.fov = shot.fov
		cam.look_at_from_position(pos,aim)
		for i in 24:
			await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(destination.path_join(shot.name+"Sunset.png")) != OK:
			quit(2)
			return
	quit()
