extends Node3D
## Upper Libby Hill. All coordinates refer to the existing pilot, in metres.
const HitchProbe := preload("res://tools/hitch_probe.gd")
const OFFICE := AABB(Vector3(299.9,42,386), Vector3(9.9,11.45,14))
const CREAM := "e4d6ac"
const TRIM := "fff0ca"
const PANEL := "576e80"
const ROOF := "455768"
const IRON := "233335"
const BASE := "884c3c"
const WOOD := "966d51"
var batches := {}
var frame := Transform3D.IDENTITY
var _with_visual := true
var _with_collision := true
static var _materials := {}
static var _prop_parts := {}
static var _box_cache := {}

static func install(stream: Node) -> void:
	var apply := func(path: String, layer: Node3D):
		var probe_started := Time.get_ticks_usec()
		if path.get_file() == "terrain_756_630.scn":
			var ground := layer.get_node_or_null("Ground") as MeshInstance3D
			if ground and not ground.has_node("UpperWalk"):
				_lawn(ground)
		if path.get_file() == "buildings_rva_church_hill_ep000_nm001.scn" and not layer.has_node("LibbyHill"):
			var park := new()
			park.name = "LibbyHill"
			layer.add_child(park)
			park.global_transform = Transform3D.IDENTITY
			var substart := Time.get_ticks_usec()
			var cleared := _clear_shell(layer)
			substart = HitchProbe.mark("cb.libby_clear_shell", substart)
			if cleared:
				# The porch and office collision blocks must exist on attach; the
				# decorative boxes and roof panels are visual-only.
				park._office(false,true)
				substart = HitchProbe.mark("cb.libby_office_collision", substart)
				stream.queue_visual(park, park._office.bind(true,false))
			park._queue_grove(stream)
			var vista := new()
			vista.name = "TobaccoRow"
			park.add_child(vista)
			preload("res://tools/libby_vista.gd").build(vista, stream)
			substart = HitchProbe.mark("cb.libby_vista_build", substart)
			vista._queue_finish(stream)
			park._queue_finish(stream)
		HitchProbe.mark("cb.libby_hill", probe_started)
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path, stream.resident_layer(path))

static func _local_bounds(xf: Transform3D) -> AABB:
	var inv := xf.affine_inverse()
	var bounds := AABB(inv * OFFICE.position, Vector3.ZERO)
	for i in 8:
		var corner := OFFICE.position + Vector3(
			OFFICE.size.x if i & 1 else 0.0,
			OFFICE.size.y if i & 2 else 0.0,
			OFFICE.size.z if i & 4 else 0.0)
		bounds = bounds.expand(inv * corner)
	return bounds


# Work on instance copies only. Abort on a changed cook instead of cutting a different building.
static func _clear_shell(layer: Node3D) -> bool:
	var house := layer.get_node_or_null("rva_church_hill_ep000_nm001/rva_church_hill_ep000_nm001") as MeshInstance3D
	if not house:
		return false
	var shape := house.get_node("StaticBody3D").get_child(0) as CollisionShape3D
	var old_shape := shape.shape as ConcavePolygonShape3D
	var shape_xf := shape.global_transform
	var shape_bounds := _local_bounds(shape_xf)
	var faces := old_shape.get_faces()
	var keep := PackedVector3Array()
	keep.resize(faces.size())
	var kept := 0
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		if shape_bounds.has_point(a) and shape_bounds.has_point(b) and shape_bounds.has_point(c) \
				and _inside(shape_xf, a, b, c):
			continue
		keep[kept] = a
		keep[kept+1] = b
		keep[kept+2] = c
		kept += 3
	keep.resize(kept)
	if faces.size() - keep.size() != 78 * 3:
		push_warning("Libby Hill office footprint changed")
		return false
	var copy := ArrayMesh.new()
	var removed := 0
	var mesh_xf := house.global_transform
	var mesh_bounds := _local_bounds(mesh_xf)
	for s in house.mesh.get_surface_count():
		var arrays := house.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		# Test each vertex once; indexed shells repeat most vertices across faces.
		var clipped := PackedByteArray()
		clipped.resize(verts.size())
		for v in verts.size():
			var point := verts[v]
			if mesh_bounds.has_point(point) and OFFICE.has_point(mesh_xf * point):
				clipped[v] = 1
		var out := PackedInt32Array()
		out.resize(idx.size())
		var written := 0
		var surface_removed := 0
		for i in range(0,idx.size(),3):
			var ia := idx[i]
			var ib := idx[i+1]
			var ic := idx[i+2]
			if clipped[ia] != 0 and clipped[ib] != 0 and clipped[ic] != 0:
				surface_removed += 1
				continue
			out[written] = ia
			out[written+1] = ib
			out[written+2] = ic
			written += 3
		removed += surface_removed
		out.resize(written)
		arrays[Mesh.ARRAY_INDEX] = out
		copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		copy.surface_set_material(s,house.mesh.surface_get_material(s))
	if removed != 78:
		push_warning("Libby Hill visual count %d" % removed)
		return false
	house.mesh = copy
	# Rebuild the trimesh once instead of duplicating and then overwriting its faces.
	var collision := ConcavePolygonShape3D.new()
	collision.backface_collision = old_shape.backface_collision
	collision.set_faces(keep)
	shape.shape = collision
	return true

static func _inside(t: Transform3D, a: Vector3,b: Vector3,c: Vector3) -> bool:
	return OFFICE.has_point(t*a) and OFFICE.has_point(t*b) and OFFICE.has_point(t*c)

# Batch the small pieces into one surface per finish.
func _batch(color: String) -> SurfaceTool:
	if not batches.has(color):
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		batches[color] = builder
	return batches[color]

static func _tint_material(color: String) -> StandardMaterial3D:
	if not _materials.has(color):
		var mat := StandardMaterial3D.new()
		# Same result as a white albedo multiplied by an sRGB vertex tint.
		mat.albedo_color = Color(color)
		mat.roughness = 0.81
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials[color] = mat
	return _materials[color]


## Hand each tinted batch to the streamer as its own visual job, avoiding the
## large SurfaceTool merge that used to stall the frame.
func _queue_finish(stream: Node) -> void:
	# Props and signs are queued before this call and add their colours when
	# they run, so dispatch the per-colour commits once those jobs are done.
	stream.queue_visual(self, _dispatch_finish.bind(stream))


func _dispatch_finish(stream: Node) -> void:
	for color: String in batches.keys():
		stream.queue_visual(self, _finish_color.bind(color))


func _finish_color(color: String) -> void:
	if not batches.has(color):
		return
	var tool: SurfaceTool = batches[color]
	batches.erase(color)
	# Roof panels are hand-built triangles. Index them before committing.
	if color == PANEL:
		tool.index()
	var mesh: ArrayMesh = tool.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, _tint_material(color))
	var node := MeshInstance3D.new()
	node.name = "Tint_" + color
	node.mesh = mesh
	add_child(node)


func _finish() -> void:
	for color: String in batches.keys():
		_finish_color(color)

func _box(p: Vector3, size: Vector3, color: String, basis := Basis.IDENTITY, solid := false) -> void:
	var xf := frame * Transform3D(basis,p)
	if _with_visual:
		var mesh: BoxMesh = _box_cache.get(size)
		if mesh == null:
			mesh = BoxMesh.new()
			mesh.size = size
			_box_cache[size] = mesh
		_batch(color).append_from(mesh,0,xf)
	if solid and _with_collision:
		_block(xf,size)

func _block(xf: Transform3D,size: Vector3) -> void:
	if not _with_collision:
		return
	var body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	body.add_child(hit)
	body.transform = xf
	add_child(body)

func _bar(a: Vector3,b: Vector3,w: float,color: String) -> void:
	var dir := (b-a).normalized()
	var up := Vector3.UP if absf(dir.y)<0.999 else Vector3.RIGHT
	_box((a+b)*0.5,Vector3(w,w,a.distance_to(b)),color,Basis.looking_at(dir,up))

func _panel(a: Vector3,b: Vector3,c: Vector3) -> void:
	if not _with_visual:
		return
	var tool := _batch(PANEL)
	var normal := (b-a).cross(c-a).normalized()
	tool.set_normal(frame.basis*(normal if normal.y>0 else -normal))
	for pt: Vector3 in ([a,c,b] if normal.y>0 else [a,b,c]):
		tool.set_uv(Vector2.ZERO)
		tool.add_vertex(frame*pt)

func _office(with_visual := true, with_collision := true) -> void:
	_with_visual = with_visual
	_with_collision = with_collision
	frame = Transform3D(Basis(Vector3.UP,0.26),Vector3(304.8,46.93,391))
	_box(Vector3(0,-2,0),Vector3(7.74,4,8.4),BASE,Basis.IDENTITY,true)
	_box(Vector3(0,1.76,0),Vector3(7.74,3.52,8.4),CREAM,Basis.IDENTITY,true)
	for i in 27:
		_box(Vector3(0,0.1+0.126*i,0),Vector3(7.77,0.022,8.43),"c4b692")
	for x: float in [-3.85,3.85]:
		for z: float in [-4.17,4.17]:
			_box(Vector3(x,1.7,z),Vector3(0.16,3.5,0.16),ROOF)
	for z: float in [-2.12,1.52]:
		_box(Vector3(3.91,1.94,z),Vector3(0.11,2.23,1.24),ROOF)
		_box(Vector3(3.98,1.94,z),Vector3(0.05,2.04,1.03),TRIM)
		for y: float in [1.46,2.43]:
			_box(Vector3(4.016,y,z),Vector3(0.03,0.9,0.9),"354d59")
			_box(Vector3(4.04,y,z),Vector3(0.04,0.9,0.04),CREAM)
		_box(Vector3(4.01,0.84,z),Vector3(0.26,0.09,1.34),ROOF)
	_box(Vector3(0.18,1.22,4.24),Vector3(1.22,2.44,0.09),ROOF)
	_box(Vector3(0.18,1.17,4.3),Vector3(1,2.34,0.06),WOOD)
	_box(Vector3(0.18,1.61,4.35),Vector3(0.77,1,0.06),IRON)
	_box(Vector3(1.82,1.84,4.24),Vector3(1.42,1.24,0.12),ROOF)
	_box(Vector3(1.82,1.84,4.32),Vector3(1.24,1.06,0.05),"354d59")
	_box(Vector3(1.82,1.84,4.36),Vector3(0.06,1.06,0.05),TRIM)
	_box(Vector3(0,3.5,0),Vector3(8.6,0.22,9.3),ROOF)
	for sign_z: float in [-1,1]:
		var peak := Vector3(0,5.18,sign_z*0.65)
		_panel(Vector3(-4.3,3.6,4.65*sign_z),Vector3(4.3,3.6,4.65*sign_z),peak)
		var edge := Vector3(4.3*sign_z,3.6,4.65)
		_panel(edge,edge*Vector3(1,1,-1),Vector3(0,5.18,-0.65))
		_panel(edge,Vector3(0,5.18,0.65),Vector3(0,5.18,-0.65))
		for i in range(-10,11):
			var z := i*0.44
			_bar(Vector3(4.3*sign_z,3.63,z),Vector3(4.3*sign_z*maxf(0,absf(z)-0.65)/4,5.21-1.58*maxf(0,absf(z)-0.65)/4,z),0.036,ROOF)
	_porch()
	frame = Transform3D.IDENTITY
	_with_visual = true
	_with_collision = true

func _porch() -> void:
	var center := Vector3(0,0,6.21)
	var apex := center+Vector3.UP*4.84
	_bar(apex,apex+Vector3.UP*0.42,0.1,TRIM)
	for i in 8:
		var a := Vector3.RIGHT.rotated(Vector3.UP,(i-0.5)*PI/4)
		var b := Vector3.RIGHT.rotated(Vector3.UP,(i+0.5)*PI/4)
		var p := center+a*2.12
		var q := center+b*2.12
		var u := center+a*2.54+Vector3.UP*3.26
		var v := center+b*2.54+Vector3.UP*3.26
		_panel(u,v,apex)
		_bar(u,v,0.18,ROOF)
		_bar(u,apex,0.05,ROOF)
		_box(p-Vector3.UP*1.98,Vector3(0.24,4,0.24),BASE)
		_box(p+Vector3.UP*1.65,Vector3(0.14,3.3,0.14),TRIM,Basis.IDENTITY,true)
		for y: float in [0.18,1,3.08]:
			_box(p+Vector3.UP*y,Vector3(0.21,0.14,0.21),CREAM)
		if i in [0,2]:
			continue
		for y: float in [0.14,1]:
			_bar(p+Vector3.UP*y,q+Vector3.UP*y,0.11,TRIM)
		_bar(p+Vector3.UP*0.14,q+Vector3.UP,0.08,CREAM)
		_bar(q+Vector3.UP*0.14,p+Vector3.UP,0.08,CREAM)
		_block(frame*Transform3D(Basis.looking_at(q-p),(p+q)*0.5+Vector3.UP*0.5),Vector3(0.11,1,p.distance_to(q)))
	_box(center-Vector3.UP*0.13,Vector3(4.02,0.26,1.67),WOOD,Basis.IDENTITY,true)
	for side: float in [-1,1]:
		for j in 12:
			var depth := 1.17/12
			var offset := (j+0.5)*depth
			_box(center+Vector3(0,-0.13,side*(0.835+offset)),Vector3(4.02-2*offset,0.26,depth),WOOD)
		_block(frame*Transform3D(Basis.IDENTITY,center+Vector3(0,-0.13,side*1.42)),Vector3(3,0.26,1.17))
	for x: float in [2.22,4.65]:
		_box(Vector3(x,-1.04,6.82),Vector3(0.23,1.9,0.23),BASE)
		_box(Vector3(x,0.52,7),Vector3(0.15,1.05,0.15),TRIM)
	for y: float in [0.16,0.99]:
		_bar(Vector3(2.22,y,7),Vector3(4.65,y,7),0.1,TRIM)
	for x: float in [2.22,3.43]:
		_bar(Vector3(x,0.16,7),Vector3(x+1.215,0.99,7),0.075,CREAM)
		_bar(Vector3(x,0.99,7),Vector3(x+1.215,0.16,7),0.075,CREAM)
	_block(frame*Transform3D(Basis.IDENTITY,Vector3(3.43,0.5,7)),Vector3(2.55,1,0.12))
	_box(Vector3(3.4,-0.15,6.21),Vector3(2.84,0.3,1.67),WOOD,Basis.IDENTITY,true)
	_box(Vector3(4.36,-0.45,0.78),Vector3(0.96,0.43,9.24),BASE,Basis(Vector3.RIGHT,-0.05),true)
	for x: float in [3.96,4.81]:
		for i in 7:
			var foot := Vector3(x,-0.46+i*0.076,-3.8+i*1.52)
			_bar(foot,foot+Vector3.UP*0.88,0.043,IRON)
		for h: float in [0.42,0.88]:
			_bar(Vector3(x,h-0.46,-3.8),Vector3(x,h,5.36),0.048,IRON)

static func _prop_collision_xf(scene: PackedScene, pos: Vector3, yaw: float, factor: float) -> Array:
	var xf := Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*factor),pos)
	if scene.resource_path.ends_with("lantern_iron.tscn"):
		return [xf.translated(Vector3.UP*1.5), Vector3(0.24,3,0.24)]
	if scene.resource_path.ends_with("bench_slatted.tscn"):
		return [xf.translated(Vector3.UP*0.42), Vector3(1.84,0.84,0.55)]
	return [xf.translated(Vector3.UP*1.7), Vector3(0.36,3.4,0.36)]


func _prop_block(scene: PackedScene, pos: Vector3, yaw: float, factor: float) -> void:
	var hit := _prop_collision_xf(scene,pos,yaw,factor)
	_block(hit[0],hit[1])


static func _scene_parts(scene: PackedScene) -> Array:
	var key := scene.resource_path
	if not _prop_parts.has(key):
		var item := scene.instantiate() as Node3D
		var tools := {}
		for part: MeshInstance3D in item.find_children("*","MeshInstance3D",true,false):
			var local := part.transform
			var parent := part.get_parent() as Node3D
			while parent != item:
				local = parent.transform * local
				parent = parent.get_parent() as Node3D
			var mat := part.get_active_material(0)
			var color := IRON
			if mat is StandardMaterial3D:
				color = mat.albedo_color.to_html(false)
			elif mat is ShaderMaterial:
				color = "506938" if "ochre" in mat.resource_path else "30482d"
			if not tools.has(color):
				var builder := SurfaceTool.new()
				builder.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[color] = builder
			tools[color].append_from(part.mesh,0,local)
		item.free()
		# Bake the kit's part hierarchy once per colour; each placed prop then
		# appends three merged meshes instead of replaying ~200 child parts.
		var parts := []
		for color: String in tools:
			parts.append([tools[color].commit(),color])
		_prop_parts[key] = parts
	return _prop_parts[key]


func _prop_visual(scene: PackedScene, pos: Vector3, yaw: float, factor: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*factor),pos)
	for part: Array in _scene_parts(scene):
		_batch(part[1]).append_from(part[0],0,xf)


func _prop(scene: PackedScene, pos: Vector3, yaw: float, factor: float) -> void:
	_prop_visual(scene,pos,yaw,factor)
	_prop_block(scene,pos,yaw,factor)


func _grove_props() -> Array:
	const TREE := preload("res://assets/church_hill_autumn_kit/tree_street_mature_ochre.tscn")
	const BENCH := preload("res://assets/church_hill_autumn_kit/bench_slatted.tscn")
	const LAMP := preload("res://assets/church_hill_autumn_kit/lantern_iron.tscn")
	return [
		[TREE,Vector3(302,45.314,378),2,1.35],
		[TREE,Vector3(295,41.95,386),1,1.6],
		[TREE,Vector3(305,42.35,405),3,1.24],
		[TREE,Vector3(301,42.182,407),1,1.48],
		[TREE,Vector3(296,39.662,416),2,1.32],
		[TREE,Vector3(316,44.017,416),4,1.46],
		[TREE,Vector3(315,44.47,439),3,1.3],
		[TREE,Vector3(305,43.307,450),5,1.55],
		[TREE,Vector3(298,43.475,469),4,1.43],
		[TREE,Vector3(291,42.044,480),3,1.7],
		[TREE,Vector3(331,46.35,401),1,1.48],
		[TREE,Vector3(339,46.295,412),3,1.41],
		[TREE,Vector3(340,46.014,428),4,1.2],
		[TREE,Vector3(337,45.816,444),1,1.3],
		[TREE,Vector3(327,45.279,458),3,1.43],
		[TREE,Vector3(322,45.117,476),4,1.35],
		[TREE,Vector3(343,46.2,471),1,1.57],
		[TREE,Vector3(288,38.01,420),3,1.32],
		[TREE,Vector3(278,37.99,450),0,1.27],
		# Leave both sightlines open above the turn in the cobbled path.
		[TREE,Vector3(282,36.54,415),0,1.61],
		[TREE,Vector3(277,35.70,421),3,1.36],
		[TREE,Vector3(263,33.27,430),2,1.19],
		[TREE,Vector3(251,30.9,425),4,1.28],
		[TREE,Vector3(247,30.15,431),5,1.06],
		[TREE,Vector3(257,32.14,457),2,1.44],
		[TREE,Vector3(255,32.93,467),4,1.08],
		[TREE,Vector3(250,30.88,479),1,1.67],
		[TREE,Vector3(244,28.55,484),3,1.47],
		[TREE,Vector3(245,29.21,496),2,1.82],
		[TREE,Vector3(241,31.05,455),3,1.6],
		[TREE,Vector3(244,31.52,461),5,1.52],
		[TREE,Vector3(268,34.9,460),4,1.03],
		[TREE,Vector3(278,39.814,471),2,1.53],
		[TREE,Vector3(266,34.257,478),2,1.31],
		[TREE,Vector3(285,40.757,490),3,1.2],
		[TREE,Vector3(309,44.664,484),3,1.6],
		[TREE,Vector3(323,46.36,393),5,1.27],
		[BENCH,Vector3(331,45.513,441),-1.11,1],
		[BENCH,Vector3(320,45.205,459),-1.02,1],
		[BENCH,Vector3(336,46.048,418),-1.95,1],
		[LAMP,Vector3(321,45.157,434),0,1],
		[LAMP,Vector3(281,37.64,431),0,1],
		[LAMP,Vector3(298,44.588,477),0,1],
		[LAMP,Vector3(315,45.637,408),0,1],
		[LAMP,Vector3(311,46.638,383),0,1],
	]


func _queue_grove(stream: Node) -> void:
	for prop: Array in _grove_props():
		_prop_block(prop[0],prop[1],prop[2],prop[3])
		stream.queue_visual(self, _prop_visual.bind(prop[0],prop[1],prop[2],prop[3]))
	stream.queue_visual(self, _sign.bind())


func _grove() -> void:
	for prop: Array in _grove_props():
		_prop(prop[0],prop[1],prop[2],prop[3])
	_sign()


func _sign() -> void:
	frame = Transform3D(Basis(Vector3.UP,0.91),Vector3(312,46.82,376))
	for x: float in [-0.94,0.94]:
		_box(Vector3(x,0.74,0),Vector3(0.13,2.22,0.13),IRON)
	_box(Vector3(0,1.07,0),Vector3(1.84,1.1,0.12),CREAM)
	_box(Vector3(0,1.66,0),Vector3(2,0.1,0.2),IRON)
	var label := Label3D.new()
	label.text = "LIBBY HILL\nP A R K"
	label.font_size = 56
	label.pixel_size = 0.005
	label.outline_size = 0
	label.modulate = Color(IRON)
	label.transform = frame * Transform3D(Basis.IDENTITY,Vector3(0,1.07,0.067))
	add_child(label)

# The vector mask follows OSM ways in world XZ. Share the resident ground's
# vertices so the surface follows the actual playable slopes without new physics.
static func _lawn(ground: MeshInstance3D) -> void:
	var mask := Image.new()
	if mask.load_svg_from_string(PATHS) != OK:
		return
	mask.generate_mipmaps()
	var material := ShaderMaterial.new()
	var shader := preload("res://art_style/upper_walk.gdshader")
	material.shader = shader
	material.set_shader_parameter("paths",ImageTexture.create_from_image(mask))
	var noise := FastNoiseLite.new()
	noise.frequency = 0.066
	var grain := noise.get_seamless_image(256,256)
	grain.generate_mipmaps()
	material.set_shader_parameter("grain",ImageTexture.create_from_image(grain))
	var lawn := MeshInstance3D.new()
	lawn.name = "UpperWalk"
	lawn.mesh = ground.mesh
	lawn.material_override = material
	lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.add_child(lawn)

const PATHS := """<svg xmlns="http://www.w3.org/2000/svg" width="1536" height="1536" viewBox="232 350 154 154">
<polygon fill="black" points="239,359 297,359 384,431 380,504 232,504 232,422"/>
<g fill="none" stroke-linecap="round" stroke-linejoin="round">

<polyline id="w266956768_lime" stroke="lime" stroke-width="5.85" points="313.63,521.79 310.82,517.27 309.25,515.05 307.68,512.82 302.83,505.53 301.23,497.97 301.41,490.82 304.25,478.72 308.1,468.44 314.5,457.14 322.35,445.53 327.25,437.06 328.49,430.65 328.91,426.7 329.43,422.08 327.1,414.86 319.81,404.65 317.1,398.13 316.86,393.83 317.0,388.11 319.3,382.8 322.13,379.14 327.79,371.77"/>
<polyline id="w266956768_red" stroke="red" stroke-width="5.4" points="313.63,521.79 310.82,517.27 309.25,515.05 307.68,512.82 302.83,505.53 301.23,497.97 301.41,490.82 304.25,478.72 308.1,468.44 314.5,457.14 322.35,445.53 327.25,437.06 328.49,430.65 328.91,426.7 329.43,422.08 327.1,414.86 319.81,404.65 317.1,398.13 316.86,393.83 317.0,388.11 319.3,382.8 322.13,379.14 327.79,371.77"/>
<polyline id="w266956769_blue" stroke="blue" stroke-width="3" points="251.76,458.6 258.77,455.21 266.87,445.24 269.18,440.14 271.27,432.88 272.67,420.97 271.63,408.73 269.19,397.54 267.73,390.72 267.36,383.93 268.29,379.34 270.84,375.61 275.23,374.37 277.92,374.98 280.65,375.6 284.67,378.14 288.48,383.92 295.27,396.38 299.39,403.3 304.03,409.57 310.66,416.52 317.34,421.85 322.72,424.43 325.36,425.39 328.91,426.7"/>
<polyline id="w266956770_blue" stroke="blue" stroke-width="1.2" points="328.49,430.65 324.08,430.07 316.54,428.28 302.09,427.24 292.39,427.58 284.63,430.23 280.18,434.54 277.04,438.63 272.65,446.48 266.76,452.81 258.77,455.21"/>
<polyline id="w266956771_lime" stroke="lime" stroke-width="1.95" points="324.08,430.07 311.06,433.4 297.95,437.89 289.84,442.54 285.05,446.69 281.52,454.06 279.77,461.28 278.79,466.36 278.47,474.89 280.2,481.83 286.41,497.63 293.2,514.66 299.29,525.68 300.66,525.61"/>
<polyline id="w1044800613_lime" stroke="lime" stroke-width="1.45" points="328.91,426.7 354.6,438.63"/>
<polyline id="w1044800614_lime" stroke="lime" stroke-width="1.4" points="357.03,436.87 358.07,436.85 359.06,437.14 359.92,437.72 360.56,438.54 360.93,439.49 360.98,440.56 360.7,441.58 360.11,442.48 359.28,443.13 358.28,443.51 357.21,443.56 356.16,443.25 355.26,442.64 354.61,441.78 354.25,440.75 354.25,439.66 354.6,438.63 355.21,437.8 356.05,437.19 357.03,436.87"/>
<polyline id="w1044800615_lime" stroke="lime" stroke-width="1.45" points="324.06,510.36 328.85,507.26 386.89,434.18"/>
<polyline id="w1044800617_lime" stroke="lime" stroke-width="1.4" points="299.98,388.08 299.57,383.65 298.68,381.02 297.53,379.82 282.42,367.85 278.18,366.79 274.74,366.83 272.11,367.58 266.96,369.34 262.44,374.54 255.87,385.48 245.9,399.98 239.88,408.09 236.93,411.79 231.34,417.08 226.51,420.74 221.92,423.69 218.44,425.25 224.25,430.56"/>
<polyline id="w1188199157_lime" stroke="lime" stroke-width="1.4" points="360.93,439.49 386.89,434.18"/>
<polyline id="w1188199158_lime" stroke="lime" stroke-width="1.4" points="357.21,443.56 338.44,472.68 331.07,486.45 326.85,497.09 324.33,504.0 323.76,507.37 324.06,510.36"/>
<polyline id="w1065578918_lime" stroke="lime" stroke-width="1.85" points="307.63,521.82 305.01,520.45 301.51,516.77 299.15,511.26 297.12,504.81 296.36,497.94 297.18,490.47 299.45,481.18 302.36,471.75 306.5,462.51 311.72,454.07 318.4,444.12 321.03,439.04 323.54,432.72 324.08,430.07 324.94,427.29 325.36,425.39 326.0,422.49 324.68,419.04 321.85,413.5 317.47,407.0 314.3,402.71 311.62,397.19 311.18,390.32 312.9,384.29 317.5,375.68"/>
<polyline id="w1065578919_lime" stroke="lime" stroke-width="1.6" points="312.6,369.69 317.93,363.88 321.83,359.28 325.89,362.64 331.34,367.15 329.06,372.79 323.88,380.57"/>
<polyline id="w1065578920_lime" stroke="lime" stroke-width="1.6" points="325.39,381.8 384.64,430.4 386.89,434.18"/>
<polyline id="w1065578921_lime" stroke="lime" stroke-width="1.6" points="325.39,381.8 323.88,380.57 322.13,379.14 317.5,375.68"/>
</g></svg>"""
