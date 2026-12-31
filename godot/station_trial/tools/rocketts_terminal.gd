extends Node3D
## Downriver scenery. Coordinates use the same metre grid as the metro roads.
const CARGO = ["a44330","c18131","21656c","913326","284868","b4ae89"]
var ship := Node3D.new()
var time := 0.0
var batches := {}
var water_mat: ShaderMaterial

func _ready() -> void:
	name = "RockettsTerminal"
	_horizon()
	_forest()
	_channel()
	_quay()
	_flush(self)
	add_child(ship)
	_freighter()
	_flush(ship)
	_process(0.0)

func _process(delta: float) -> void:
	time += delta
	if water_mat != null:
		preload("res://james_water_shader.gd").sync_clock(water_mat, time)
		preload("res://james_water_shader.gd").sync_day_night(water_mat, self)
	# A continuous racetrack with semicircular turning basins at both ends.
	var s := fmod(330.0 + time*5.2, 1340.0+TAU*40)
	var turn := PI*40
	var angle := 0.0
	var z := 1940.0
	if s < 670:
		z -= s
	elif s < 670+turn:
		angle = (s-670)/40
		z = 1270-40*sin(angle)
	elif s < 1340+turn:
		angle = PI
		z = 1270+s-670-turn
	else:
		angle = PI+(s-1340-turn)/40
		z -= 40*sin(angle)
	ship.position = Vector3(330+40*cos(angle),.72+.09*sin(time*1.8),z)
	ship.rotation = Vector3(.006*sin(time),angle,.009*cos(time*1.4))

func _box(color: String, p: Vector3, size: Vector3, rot := Basis.IDENTITY) -> void:
	if not batches.has(color):
		batches[color] = []
	batches[color].append(Transform3D(rot.scaled_local(size),p))

func _beam(color: String, a: Vector3, b: Vector3, w: float) -> void:
	_box(color,(a+b)/2,Vector3(w,w,a.distance_to(b)),Basis.looking_at(b-a))

func _flush(parent: Node3D) -> void:
	for color in batches:
		var mesh := BoxMesh.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color)
		mesh.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = batches[color].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i,batches[color][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		parent.add_child(node)
	batches.clear()

func _horizon() -> void:
	var heights := FileAccess.get_file_as_bytes("res://../../data/ring_horizon.bin").to_float32_array()
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	const WIDTH := 651
	for i in heights.size():
		@warning_ignore("integer_division")
		vertices.append(Vector3(-8400+20*(i%WIDTH),heights[i],-7200+20*(i/WIDTH)))
		if i>=WIDTH and i%WIDTH:
			indices.append_array(PackedInt32Array([i-WIDTH-1,i-WIDTH,i,i-WIDTH-1,i,i-1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
varying vec3 p;
void vertex(){p=VERTEX;}
void fragment(){
	float n=sin(p.x*.067+cos(p.z*.04))*cos(p.z*.042+sin(p.x*.031));
	ALBEDO=mix(vec3(.16,.225,.14),vec3(.28,.31,.215),.5+.35*n);
	if(p.y < 0. || (p.x < -3400. && p.y<19. && abs(p.z)<500.)) ALBEDO=vec3(.05,.116,.124);
}"""
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _forest() -> void:
	var trees := FileAccess.get_file_as_bytes("res://../../data/ring_trees.bin").to_float32_array()
	var crown := SphereMesh.new()
	crown.radial_segments = 7
	crown.rings = 4
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	crown.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = crown
	mm.instance_count = trees.size() >> 2
	for i in mm.instance_count:
		var j := i*4
		var h := trees[j+3]
		var p := Vector3(trees[j],trees[j+1]+h*.43,trees[j+2])
		mm.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3(1.16,1.19,1.12)*h),p))
		mm.set_instance_color(i,Color("1c392b").lerp(Color("657039"),fmod(i*.618,1.)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)

func _channel() -> void:
	var surface := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(166,3160)
	plane.subdivide_width = 16
	plane.subdivide_depth = 64
	surface.position = Vector3(330,.64,2570)
	surface.mesh = plane
	water_mat = preload("res://james_water_shader.gd").create_material({
		"is_tidal": true,
		"flow_scale": 0.42,
		"wave_scale": 0.25,
		"foam_scale": 0.18,
		"skip_quarry_cutout": true,
		"default_current": Vector2(0.0, 0.72),
		"boat_pos": Vector3(330.0, 0.0, -9999.0),
	})
	surface.material_override = water_mat
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)
	for x in [252,410]:
		_box("aaa797",Vector3(x,1.1,1580),Vector3(11,3,39))
		for z in [1572.4,1587.6]:
			for dz in [-3,3]:
				_box("afa998",Vector3(x,19.8,z+dz),Vector3(3.9,37,2.7))
			_box("d2cbbb",Vector3(x,39.75,z),Vector3(6,3.6,11.4))
			for side in [-1,1]:
				# Haunched concrete webs flare over the two channel piers.
				_beam("bab7aa",Vector3(x,37.8,z),Vector3(x+side*42,40.4,z),2.5)
				for k in 14:
					var depth := 1.5+4.2*pow(1.-k/14.,2.)
					_box("aaa89e",Vector3(x+side*(1.5+3*k),42.45-depth/2,z),Vector3(3.02,depth,9.1))
		for z in [1520,1640]:
			_box("244337",Vector3(x,1.8,z),Vector3(2,3,2))
			_box("cf3323" if x>330 else "219453",Vector3(x,4,z),Vector3(1.6,2,1.6))

func _quay() -> void:
	_box("797a70",Vector3(452,2,1300),Vector3(110,6,320))
	for z in range(1150,1460,12):
		_box("292d2c",Vector3(396.7,2.7,z),Vector3(1.6,5,2))
		_box("ce9235",Vector3(399,5.5,z),Vector3(1,1,1))
	for row in 7:
		for col in 19:
			var count := 1+(row*17+col*7)%3
			for layer in count:
				_box(CARGO[(col+row*3+layer*5)%6],Vector3(425+row*8,6.3+layer*2.61,1170+col*14),Vector3(4.8,2.55,12))
	for z in [1210,1340,1410]:
		for dz in [-6,6]:
			for x in [403,418]:
				_beam("bd5326",Vector3(x,5,z+dz),Vector3(410,34,z+dz),1.7)
			_box("bf5024",Vector3(398,27,z+dz),Vector3(69,2,1.3))
			_beam("5b5248",Vector3(365,28,z+dz),Vector3(411,44,z+dz),.32)
			_beam("5b5248",Vector3(431,28,z+dz),Vector3(411,44,z+dz),.32)
			_box("d36729",Vector3(411,38,z+dz),Vector3(2,14,1.5))
			_box("383934",Vector3(387,21,z+dz),Vector3(.15,12,.15))
		_box("dc7829",Vector3(387,15,z),Vector3(3,1,13))
		_box("c15322",Vector3(411,44,z),Vector3(2,2,14))
		_box("e4d5ae",Vector3(422,29,z),Vector3(8,4,14))
		_box("243d43",Vector3(417.9,29,z),Vector3(.3,2,13))

func _freighter() -> void:
	# Stepped waterline, tapered bow and stern, with the wheelhouse aft.
	for i in range(-44,43):
		var width := 17.0 - 15.0*pow(clampf((-i-26.)/18.,0,1),1.6) - maxf(i-36.,0)*.65
		_box("862f20",Vector3(0,.1,i),Vector3(width-.4,1.6,1.04))
		_box("17344e",Vector3(0,3,i),Vector3(width,4.3,1.04))
		_box("d8c99e",Vector3(0,5.2,i),Vector3(width,.22,1.04))
	for row in 6:
		for col in 6:
			for layer in (2 if col<5 else 1):
				_box(CARGO[(row+col*2+layer)%6],Vector3(-6.25+row*2.5,6.6+layer*2.68,-27+col*9),Vector3(2.4,2.6,8.8))
	_box("e4dfcf",Vector3(0,9,31),Vector3(12,8,11))
	for h in [8,11,14]:
		_box("efe8d7",Vector3(0,h,31),Vector3(15,.42,12))
		_box("223743",Vector3(0,h-.9,31),Vector3(12.3,1.1,11.2))
	_box("a44227",Vector3(4,13,39),Vector3(3,9,3))
	_box("242e32",Vector3(4,17,39),Vector3(3.2,2,3.2))
	_box("ece9da",Vector3(0,17,30),Vector3(.45,8,.45))
	_box("ece9da",Vector3(0,20,30),Vector3(5,.3,.45))
	for side in [-1,1]:
		_beam("94c2bf",Vector3(side*7,.11,40),Vector3(side*16,.08,89),.33)
		_beam("bed4cb",Vector3(side*5,.15,-37),Vector3(side*11,.09,-15),.45)
