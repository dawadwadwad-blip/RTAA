extends Node3D
## Walkable art study around the existing 18th and Franklin scene cells.

const CONTEXT := preload("res://art_style/ink_wash_street.gdshader")
const LEAF_WASH := preload("res://art_style/ink_wash_foliage.gdshader")
const CLEAR_FILL := preload("res://art_style/clear_line_fill.gdshader")
const CANOPY := preload("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn")
const Prius := preload("res://art_style/prius_2004.gd")
const CENTER := Vector2(-491.0,-236.0)
const STUDY_BOUNDS := Rect2(-535.0,-284.0,91.0,94.0)

var active := true
var clear_line := false
var grungy := false
var cartoon := false
var changes: Array[Dictionary] = []
var accents: Array[Dictionary] = []
var kinds: Dictionary = {}
var palette: Dictionary = {}
var car: Node3D
var leaf_mesh: SphereMesh
var leaves: Array[ShaderMaterial] = []
var trunk_mesh: ArrayMesh


func configure(stream: Node, graphic := false, weathered := false, cartoon_style := false) -> void:
	clear_line = graphic
	grungy = weathered
	cartoon = cartoon_style
	for cell: Dictionary in stream.cells:
		if STUDY_BOUNDS.intersects(cell.bounds):
			kinds[cell.path] = cell.kind
	car = make_prius() if cartoon else make_sedan()
	leaf_mesh = SphereMesh.new()
	leaf_mesh.radial_segments = 20
	leaf_mesh.rings = 10
	leaf_mesh.radius = 1.0
	leaf_mesh.height = 2.0
	var shades := ["b07852","ba854b","a57468","d09758"] if clear_line else [
		"ab8154","a26847","9a8861","bc9261"]
	if cartoon:
		shades = ["bf8244","ad6a4c","b76758","d29b5b"]
	for shade in shades:
		var leaf := ShaderMaterial.new()
		if clear_line:
			leaf.shader = CLEAR_FILL
			leaf.set_shader_parameter("pigment",Color(shade))
			leaf.set_shader_parameter("foliage",true)
			leaf.set_shader_parameter("cartoon_amount",0.78 if cartoon else 0.0)
		else:
			leaf.shader = LEAF_WASH
			leaf.set_shader_parameter("leaf_ink",Color(shade))
		leaves.append(leaf)
	stream.cell_ready.connect(style_cell)
	for path: String in stream.loaded_paths():
		style_cell(path,stream.resident_layer(path))


func style_cell(path: String, layer: Node) -> void:
	var kind: String = kinds.get(path,"")
	if kind not in ["street","terrain","corner","buildings","dressing","facade"]:
		return
	changes = changes.filter(func(entry: Dictionary) -> bool: return is_instance_valid(entry.mesh))
	accents = accents.filter(func(entry: Dictionary) -> bool: return is_instance_valid(entry.original))
	for node in layer.find_children("*","MeshInstance3D",true,false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		if clear_line and kind == "facade" and mesh.name in ["glass","display_glass"]:
			# Photo storefronts can use a whole-mesh shader rather than a surface material.
			var glazing := finish(Color("587781"))
			changes.append({"mesh":mesh,"surface":-1,"ink":glazing,"original":mesh.material_override})
			if active:
				mesh.material_override = glazing
			continue
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as StandardMaterial3D
			if source == null or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			var color := surface_ink(kind,source.resource_name,mesh.name)
			if color.a == 0.0:
				continue
			var material := paint_for(source,color)
			changes.append({"mesh":mesh,"surface":surface,"ink":material,
				"original":mesh.get_surface_override_material(surface)})
			if active:
				mesh.set_surface_override_material(surface,material)
	if kind == "corner":
		var parked := layer.get_node_or_null("ParkedSedan") as Node3D
		if parked != null:
			var old := parked.get_node_or_null("east-main-sedan") as Node3D
			if old != null:
				var model := car.duplicate() as Node3D
				parked.add_child(model)
				swap_art(old,model)
				if cartoon:
					var collisions := parked.find_children("*","CollisionShape3D",false,false)
					var collider := collisions.front() as CollisionShape3D if not collisions.is_empty() else null
					var box := collider.shape as BoxShape3D if collider != null else null
					if box != null:
						var fitted := box.duplicate() as BoxShape3D
						fitted.size = Vector3(Prius.LENGTH,box.size.y,Prius.WIDTH)
						accents[-1].merge({"collider":collider,"old_shape":box,"fitted_shape":fitted})
						collider.shape = fitted if active else box
		for entry in layer.find_children("*","Node3D",true,false):
			var tree := entry as Node3D
			if tree.name != "StreetMaple" or tree.global_position.distance_to(Vector3(CENTER.x,9,CENTER.y)) > 74:
				continue
			var art := CANOPY.instantiate() as Node3D
			add_child(art)
			art.global_position = tree.global_position
			art.rotation.y = tree.global_rotation.y
			art.scale = Vector3.ONE*0.93
			batch_canopy(art.get_node("Canopy") as Node3D)
			batch_trunk(art.get_node("StreetTreeTrunk") as Node3D)
			swap_art(tree,art)


func batch_canopy(canopy: Node3D) -> void:
	var groups: Array[Array] = []
	for index in leaves.size():
		groups.append([])
	var clusters := canopy.find_children("*","MeshInstance3D",false,false)
	for index in clusters.size():
		var cluster := clusters[index] as MeshInstance3D
		groups[index % leaves.size()].append(cluster.transform)
		cluster.free()
	for index in groups.size():
		var transforms := groups[index]
		if transforms.is_empty():
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = leaf_mesh
		batch.instance_count = transforms.size()
		for item in transforms.size():
			batch.set_instance_transform(item,transforms[item])
		var layer := MultiMeshInstance3D.new()
		layer.multimesh = batch
		layer.material_override = leaves[index]
		canopy.add_child(layer)


func batch_trunk(trunk: Node3D) -> void:
	if trunk_mesh == null:
		var tool := SurfaceTool.new()
		var branches := trunk.find_children("*","MeshInstance3D",true,false)
		var reference := branches[0] as MeshInstance3D
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(reference.get_active_material(0))
		var to_trunk := trunk.global_transform.affine_inverse()
		for node in branches:
			var part := node as MeshInstance3D
			tool.append_from(part.mesh,0,to_trunk*part.global_transform)
		trunk_mesh = tool.commit()
	var batch := MeshInstance3D.new()
	batch.mesh = trunk_mesh
	batch.transform = trunk.transform
	trunk.get_parent().add_child(batch)
	trunk.free()


func swap_art(original: Node3D, replacement: Node3D) -> void:
	accents.append({"original":original,"replacement":replacement,"visible":original.visible})
	if replacement.get_parent() == self:
		original.tree_exited.connect(replacement.queue_free, CONNECT_ONE_SHOT)
	original.visible = not active
	replacement.visible = active


func show_wash(styled: bool) -> void:
	active = styled
	for entry in changes:
		if is_instance_valid(entry.mesh):
			var material: Material = entry.ink if styled else entry.original
			if entry.surface < 0:
				entry.mesh.material_override = material
			else:
				entry.mesh.set_surface_override_material(entry.surface,material)
	for entry in accents:
		if is_instance_valid(entry.original) and is_instance_valid(entry.replacement):
			entry.original.visible = not styled and entry.visible
			entry.replacement.visible = styled
			if entry.has("collider") and is_instance_valid(entry.collider):
				entry.collider.shape = entry.fitted_shape if styled else entry.old_shape


func surface_ink(kind: String, resource: String, title: String) -> Color:
	if kind == "terrain":
		return Color("c7b69f") if clear_line else Color("b2a18b")
	if kind == "street":
		match resource:
			"sidewalk_concrete", "corridor_walk", "corridor_curb", "corridor_curb_ramp":
				return Color("ceb9a5") if clear_line else Color("a18d7d")
			"asphalt", "corridor_asphalt":
				if grungy:
					return Color("77717a")
				return Color("888390") if clear_line else Color("665e62")
			"red_paving", "corridor_brick_walk", "granite_setts", "corridor_slab_joint":
				return Color("8f7469")
	if kind == "buildings":
		if resource.begins_with("M_Roof"):
			return Color("807077")
		if resource.begins_with("M_Facade"):
			return Color("bd9984") if resource.contains("Brick") else Color("c6ab94")
	if kind == "facade" and title == "stucco":
		return Color("dec9ab") if clear_line else Color("a38c7b")
	return Color.TRANSPARENT


func paint_for(source: StandardMaterial3D, color: Color) -> ShaderMaterial:
	var key := "%s/%s/%s" % [source.albedo_texture.get_instance_id() if source.albedo_texture else 0,
		color.to_html(), source.albedo_color.to_html()]
	if not palette.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = CLEAR_FILL if clear_line else CONTEXT
		if clear_line:
			mat.set_shader_parameter("street_blend",true)
			mat.set_shader_parameter("cartoon_amount",0.78 if cartoon else 0.0)
			if grungy:
				mat.set_shader_parameter("grime_amount",1.0)
		if source.albedo_texture != null:
			mat.set_shader_parameter("source_map",source.albedo_texture)
		mat.set_shader_parameter("pigment",color)
		mat.set_shader_parameter("original_tint",source.albedo_color)
		palette[key] = mat
	return palette[key]


func make_prius() -> Node3D:
	var model := Node3D.new()
	model.name = "ToyotaPrius2004"
	model.set_meta("wheelbase_m",Prius.WHEELBASE)
	add_child(model)
	model.hide()
	var paint := finish(Color("a0adae"),grungy) as ShaderMaterial
	paint.set_shader_parameter("prop_weathering",0.17)
	var glass := finish(Color("586b77")) as ShaderMaterial
	glass.set_shader_parameter("vehicle_glass",true)
	var trim := finish(Color("353642"))
	var chrome := finish(Color("b8b9b0"))
	Prius.build(model,{"paint":paint,"glass":glass,"trim":trim,"chrome":chrome,
		"headlights":finish(Color("aabac0")),"taillights":finish(Color("bd4e49")),
		"reflectors":finish(Color("bf8443")),"hub":finish(Color("62666b"))})
	for side: float in [-1.0,1.0]:
		lamp(model,Vector3(-.94,.881,side*.837),Vector3(.20,.110,.157),paint)
	var badge := Label3D.new()
	badge.text = "PRIUS"
	badge.font_size = 28
	badge.pixel_size = .0011
	badge.outline_size = 0
	badge.modulate = Color("ceccc1")
	badge.transform = Transform3D(Basis.looking_at(Vector3.LEFT),Vector3(Prius.LENGTH*.5+.011,.712,.43))
	model.add_child(badge)
	return model


func make_sedan() -> Node3D:
	var model := Node3D.new()
	add_child(model)
	model.name = "RoundedSedanTemplate"
	model.hide()
	var paint := finish(Color("4a9290") if cartoon else Color("77897a"),grungy)
	var roof := finish(Color("c1af81") if cartoon else Color("78877a"))
	var glass := finish(Color("4b6071") if cartoon else Color("526369"))
	var rubber := finish(Color("46404a"))
	var wheel_hub := finish(Color("a0a59c"))
	var lamps := finish(Color("d3bd86"))
	var rear := finish(Color("b96150"))
	loft(model,paint,[[-2.08,0.72,0.39,0.83],[-1.90,0.86,0.31,0.91],[-1.46,0.9,0.27,1.00],
		[-0.5,0.91,0.28,1.07],[0.65,0.90,0.29,1.08],[1.43,0.87,0.3,0.98],
		[1.84,0.83,0.32,0.94],[2.0,0.70,0.42,0.86]])
	loft(model,glass,[[-1.22,0.77,0.97,0.99],[-0.74,0.71,0.99,1.29],
		[-0.41,0.68,1.01,1.45],[0.43,0.68,1.02,1.44],[0.74,0.7,1.01,1.33],[1.2,0.77,1.00,1.02]])
	loft(model,roof,[[-0.58,0.64,1.33,1.42],[-0.38,0.68,1.38,1.46],
		[0.45,0.67,1.37,1.46],[0.66,0.62,1.31,1.41]])
	loft(model,rubber,[[-2.115,.67,.51,.63],[-2.045,.79,.499,.64],[-1.965,.85,.505,.64]])
	loft(model,rubber,[[1.88,.799,.50,.622],[2.008,.75,.512,.645],[2.052,.61,.53,.626]])
	for side: float in [-1.0,1.0]:
		for x: float in [-1.24,1.22]:
			wheel(model,Vector3(x,0.32,side*0.79),0.320,0.226,rubber)
			wheel(model,Vector3(x,0.32,side*0.909),0.182,0.026,wheel_hub)
			wheel(model,Vector3(x,0.32,side*0.925),0.062,0.023,rubber)
		lamp(model,Vector3(-2.025,0.69,side*0.56),Vector3(.12,.15,.39),lamps)
		lamp(model,Vector3(1.95,0.69,side*0.57),Vector3(.13,.16,.38),rear)
		lamp(model,Vector3(-0.63,1.13,side*.77),Vector3(.21,.11,.16),paint)
		lamp(model,Vector3(.04,.925,side*.706),Vector3(.16,.035,.024),wheel_hub)
	return model


func loft(parent: Node3D, material: Material, rings: Array) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	for row in range(rings.size()-1):
		for side in range(16):
			var a := profile_point(rings[row],side)
			var b := profile_point(rings[row],side+1)
			var c := profile_point(rings[row+1],side+1)
			var d := profile_point(rings[row+1],side)
			tool.add_triangle_fan(PackedVector3Array([a,b,c,d]))
	for index: int in [0,rings.size()-1]:
		var cap: Array = rings[index]
		var center := Vector3(cap[0],(cap[2]+cap[3])*0.5,0)
		for side in range(16):
			var a := profile_point(cap,side)
			var b := profile_point(cap,side+1)
			tool.add_triangle_fan(PackedVector3Array([center,b,a] if index == 0 else [center,a,b]))
	tool.index()
	tool.generate_normals()
	var art := MeshInstance3D.new()
	art.mesh = tool.commit()
	parent.add_child(art)


func profile_point(data: Array, side: int) -> Vector3:
	var phi := side*TAU/16.0
	var y: float = (data[2]+data[3])*0.5 + (data[3]-data[2])*0.5 * sin(phi)
	return Vector3(data[0],y,data[1]*signf(cos(phi))*pow(absf(cos(phi)),0.72))


func finish(tint: Color, dusty := false) -> Material:
	if clear_line:
		var graphic := ShaderMaterial.new()
		graphic.shader = CLEAR_FILL
		graphic.set_shader_parameter("pigment",tint)
		graphic.set_shader_parameter("dusty_prop",dusty)
		graphic.set_shader_parameter("cartoon_amount",0.78 if cartoon else 0.0)
		return graphic
	var result := StandardMaterial3D.new()
	result.albedo_color = tint
	result.roughness = 0.93
	result.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return result


func wheel(parent: Node3D, at: Vector3, radius: float, width: float, material: Material) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = width
	shape.radial_segments = 24
	shape.rings = 1
	shape.material = material
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.position = at
	node.rotation.x = PI/2.0
	parent.add_child(node)


func lamp(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> void:
	var shape := SphereMesh.new()
	shape.radial_segments = 12
	shape.rings = 5
	shape.material = material
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.position = at
	node.scale = size
	parent.add_child(node)
