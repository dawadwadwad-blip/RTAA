extends Node3D
## Standalone asset. The current pilot ends north of the OSM 266890330 loop.
## Local +Z follows 29th toward the overlook. Placement needs a future grade check.
const CENTER_XZ := Vector2(322.67,527.35)
const SOUTH := Vector2(-0.619,0.7854)
const Plant := preload("res://tools/libby_planting.gd")
const Kit := preload("res://tools/richmond_street_details.gd")
const BED := [Vector2(-4.65,-5.75),Vector2(4.65,-5.75),Vector2(5.3,-5.10),
	Vector2(5.3,5.1),Vector2(4.65,5.75),Vector2(-4.65,5.75),Vector2(-5.3,5.1),Vector2(-5.3,-5.1)]

func _ready() -> void:
	var kit := Kit.new()
	kit.root = Node3D.new()
	kit.root.name = "PlantingIsland"
	add_child(kit.root)
	_setts()
	_curb(kit)
	_garden(kit)
	_edge(kit)
	_arrow(kit)
	for key: String in kit.boxes:
		kit.bake_boxes(key,kit.boxes[key])
	kit.bake_triangles(kit.triangles,false)

func _setts() -> void:
	var paving := CylinderMesh.new()
	paving.top_radius = 14.3
	paving.bottom_radius = 14.3
	paving.height = 0.15
	paving.radial_segments = 96
	var surface := MeshInstance3D.new()
	surface.mesh = paving
	surface.position.y = -0.075
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
varying vec2 p;
void vertex() { p = VERTEX.xz; }
void fragment() {
	vec2 cell = p/vec2(0.225,0.123);
	cell.x += 0.5*mod(floor(cell.y),2.0);
	vec2 border = min(fract(cell),1.0-fract(cell));
	float width = max(0.02,fwidth(cell.y));
	float stone = smoothstep(0.01,0.04+width,min(border.x*1.8,border.y));
	float tone = fract(sin(dot(floor(cell),vec2(43.21,67.13)))*231.43);
	vec3 rock = mix(vec3(.127,.116,.105),vec3(.24,.23,.215),tone);
	ALBEDO = mix(mix(vec3(.062,.055,.05),rock,stone),vec3(.163,.154,.144),smoothstep(.22,.7,width));
	ROUGHNESS = .94;
}
"""
	mat.shader = shader
	surface.material_override = mat
	add_child(surface)
	var road := CylinderShape3D.new()
	road.radius = paving.top_radius
	road.height = paving.height
	_collision(road,surface.position,2)

func _collision(shape: Shape3D, pos: Vector3, mask: int) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = mask
	body.position = pos
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

func _curb(kit) -> void:
	var hull := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for i in BED.size():
		var a: Vector2 = BED[i]
		var b: Vector2 = BED[(i+1)%BED.size()]
		var p := Vector3(a.x,0.127,a.y)
		var q := Vector3(b.x,0.127,b.y)
		points.append(p+Vector3.UP*0.04)
		points.append(p-Vector3.UP*0.15)
		kit.face([Vector3.UP*0.127,p,q],"paint:#47362b")
		var pieces := ceili(p.distance_to(q)/1.3)
		for j in pieces:
			var u := p.lerp(q,float(j)/pieces)
			var v := p.lerp(q,float(j+1)/pieces)
			kit.frame = Transform3D(Basis.looking_at(v-u),(v+u)/2-Vector3.UP*0.05)
			kit.box("coping",Vector3.ZERO,Vector3(0.22,0.198,u.distance_to(v)-0.012))
			kit.frame = Transform3D.IDENTITY
	hull.points = points
	_collision(hull,Vector3.ZERO,1)

func _garden(kit) -> void:
	for line in [[-3.6,-2.9,0.86],[-2.4,-2.5,0.93],[2.24,-2.76,1.15],[3.14,-1.8,0.85],
			[-3.4,2.7,0.87],[-2.06,3.55,1.06],[0.46,2.4,1.12],[2.5,3.32,0.77],
			[-1.6,0.26,0.79],[1.58,0.17,0.91]]:
		var r: float = line[2]
		var base := Vector3(line[0],0.23,line[1])
		Plant.mound(kit,base,Vector3(r,r*0.74,r*0.96),"paint:#3c5c36")
		Plant.mound(kit,base+Vector3(0.45,0,0.29),Vector3(r*0.69,r*0.48,r*0.69),"paint:#708349")
	for i in 21:
		var a := TAU*i/21
		var foot := Vector3(4.34*cos(a),0.14,4.6*sin(a))
		for j in 11:
			var v := Vector3(cos(j*2.4),0,sin(j*2.4))
			var cross := v.cross(Vector3.UP)*0.06
			var tip := foot+v*0.36+Vector3.UP*(0.28+0.17*sin(j*1.5))
			kit.face([foot-cross,tip,foot+cross],"paint:#98934d")
			if i%4==1 and j%2==0:
				Plant.mound(kit,tip,Vector3(0.089,0.135,0.089),"paint:#8274a5")
	# Single young central tree visible above the perimeter shrubs.
	kit.detail_rod(Vector3.ZERO,Vector3(0,2.85,0),"wood_joint",0.093)
	for i in 6:
		var end := Vector3(0.76*cos(i*2.4),2.35+0.21*i,0.79*sin(i*2.4))
		kit.detail_rod(Vector3(0,1.3+i*0.14,0),end,"wood_joint",0.052)
		Plant.mound(kit,end,Vector3(0.78,0.96,0.76),"paint:#506a37")

func _arrow(kit) -> void:
	kit.frame = Transform3D(Basis(Vector3.UP,PI),Vector3(-1.85,1.29,-4.85))
	kit.box("iron",Vector3(0,-0.53,0),Vector3(0.05,1.42,0.05))
	kit.box("iron",Vector3.ZERO,Vector3(1.27,0.55,0.048))
	kit.box("paint:#f3bf30",Vector3(0,0,0.029),Vector3(1.23,0.51,0.02))
	kit.box("iron",Vector3(-0.13,0,0.048),Vector3(0.77,0.115,0.01))
	kit.face([Vector3(0.16,-0.21,0.055),Vector3(0.52,0,0.055),Vector3(0.16,0.21,0.055)],"iron")
	kit.frame = Transform3D.IDENTITY

# Leave openings toward 29th, Libby Terrace and the pedestrian approach.
func _edge(kit) -> void:
	for arc in [[20,159],[201,247],[293,337]]:
		for deg in range(arc[0],arc[1],4):
			var a := deg_to_rad(deg)
			var b := deg_to_rad(mini(deg+4,arc[1]))
			var p := Vector3(cos(a),0,sin(a))*14.14
			var q := Vector3(cos(b),0,sin(b))*14.14
			var basis := Basis.looking_at(q-p)
			kit.frame = Transform3D(basis,(p+q)/2+Vector3.UP*0.055)
			kit.box("coping",Vector3.ZERO,Vector3(0.24,0.18,p.distance_to(q)-0.005))
			kit.frame = Transform3D.IDENTITY
			var support := ConvexPolygonShape3D.new()
			var hull := PackedVector3Array()
			for foot: Vector3 in [p*0.993,q*0.993,p*1.108,q*1.108]:
				hull.append(foot-Vector3.UP*0.1)
				hull.append(foot+Vector3.UP*0.116)
			support.points = hull
			_collision(support,Vector3.ZERO,1)
			var u := p*1.108+Vector3.UP*0.116
			var v := q*1.108+Vector3.UP*0.116
			kit.face([p+Vector3.UP*0.116,u,v],"stone")
			kit.face([p+Vector3.UP*0.116,q+Vector3.UP*0.116,v],"stone")
			kit.face([u,v,u-Vector3.UP*0.23],"coping")
			kit.face([v,v-Vector3.UP*0.23,u-Vector3.UP*0.23],"coping")
	var light := preload("res://assets/church_hill_autumn_kit/lantern_iron.tscn").instantiate()
	light.position = Vector3(9.32,0.116,11.41)
	add_child(light)
	for deg in [37,42,47,52,57,137,142,147]:
		var angle := deg_to_rad(deg)
		var at := Vector3(cos(angle),0,sin(angle))*15.1
		Plant.mound(kit,at+Vector3.UP*0.21,Vector3(0.7,0.61,0.64),"paint:#4b6233")
		for j in 7:
			var top := at+Vector3(cos(j*2.4)*0.42,0.77+0.13*cos(j),sin(j*2.4)*0.4)
			Plant.mound(kit,top,Vector3(0.095,0.073,0.095),"paint:#e0b239")
