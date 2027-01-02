extends "res://tools/jefferson_crest.gd"
## Jefferson Avenue, Marshall to 25th. See docs/Jefferson_Avenue.md.
## OSM way, grade, eave above grade, finish, street edge index, clockwise outline.
const SITES := [
	[746447866,36.41,4.20,"brick:#b3a991",1,[Vector2(74.64,-332.3),Vector2(69.85,-336.01),Vector2(64.2,-335.43),Vector2(57.08,-326.43),Vector2(65.02,-320.15)]], # 0 / 2107
	[746447862,36.08,7.02,"paint:#99aaa5",2,[Vector2(74.64,-332.3),Vector2(78.87,-328.7),Vector2(88.9,-340.44),Vector2(84.37,-343.79)]], # 1 / 2109
	[746447608,36.60,7.99,"paint:#526875",1,[Vector2(111.3,-349.69),Vector2(110.47,-350.51),Vector2(104.44,-350.18),Vector2(100.87,-345.04),Vector2(112.51,-335.76),Vector2(116.48,-340.57),Vector2(109,-347.01)]], # 2 / 2113
	[746447863,37.13,7.25,"paint:#495763",3,[Vector2(116.48,-340.57),Vector2(122.61,-347.67),Vector2(121.9,-348.28),Vector2(122.65,-349.15),Vector2(119.57,-351.8),Vector2(117.01,-348.82),Vector2(114.11,-351.33),Vector2(112.35,-349.29),Vector2(111.55,-349.98),Vector2(111.3,-349.69),Vector2(109,-347.01)]], # 3 / 2115
	[746447614,37.54,9.81,"paint:#d3b982",1,[Vector2(150.34,-331.19),Vector2(150.08,-349.16),Vector2(142.63,-349.05),Vector2(142.79,-338.2),Vector2(144.47,-338.22),Vector2(144.66,-331.21)]], # 4 / 2201
	[746447855,37.59,10.04,"paint:#374259",1,[Vector2(156.78,-325.04),Vector2(156.24,-346.35),Vector2(151.73,-346.21),Vector2(152.34,-324.98)]], # 5 / 2203
	[746447856,37.60,10.03,"paint:#455166",1,[Vector2(162.07,-325.17),Vector2(161.54,-346.48),Vector2(156.24,-346.35),Vector2(156.78,-325.04)]], # 6 / 2205
	[746447591,37.73,6.87,"paint:#827f71",1,[Vector2(170.09,-338.51),Vector2(169.68,-351.44),Vector2(162.75,-351.23),Vector2(163.22,-336.15),Vector2(167.15,-336.27),Vector2(167.09,-338.42)]], # 7 / 2207
	[1247680169,38.22,7.27,"brick:#a26346",1,[Vector2(189.6,-348.82),Vector2(181.74,-355.66),Vector2(179.16,-355.56),Vector2(179.74,-338.16)]], # 8 / ?
	[753714070,38.41,3.40,"paint:#be6845",3,[Vector2(189.55,-383.06),Vector2(184.55,-390.81),Vector2(179.29,-387.44),Vector2(184.29,-379.68)]], # 9 / ?
	[746447609,38.72,7.85,"brick:#97624c",0,[Vector2(194.33,-344.66),Vector2(189.6,-348.82),Vector2(179.74,-338.16),Vector2(176.84,-335.03),Vector2(179.58,-332.43),Vector2(177.92,-330.6),Vector2(180.37,-328.42)]], # 10 / 2225
	[753713908,38.56,3.40,"paint:#be6845",2,[Vector2(188.71,-392.99),Vector2(185.18,-391.06),Vector2(189.6,-383.81),Vector2(195.64,-387.5),Vector2(192.97,-391.87),Vector2(190.37,-390.29)]], # 11 / 2202
	[753714204,38.94,6.85,"paint:#c4cabc",3,[Vector2(214.46,-384.61),Vector2(212.84,-400.1),Vector2(206.65,-399.46),Vector2(208.27,-383.96)]], # 12 / 2208
	[753714205,39.08,6.95,"paint:#9eaeba",2,[Vector2(220.13,-400.65),Vector2(214.04,-400.08),Vector2(215.49,-384.58),Vector2(221.57,-385.14)]], # 13 / 2210
	[753714042,39.33,6.96,"paint:#d8c4ac",4,[Vector2(231.46,-401.31),Vector2(223.75,-400.9),Vector2(223.99,-396.43),Vector2(222.13,-396.33),Vector2(222.68,-386.05),Vector2(235.32,-386.72),Vector2(234.77,-397.09),Vector2(231.7,-396.93)]], # 14 / 2214
	[753714048,39.62,6.86,"paint:#8ea49e",1,[Vector2(242.92,-390.28),Vector2(243.1,-386.25),Vector2(249.49,-386.64),Vector2(248.28,-404.22),Vector2(242.32,-404.17),Vector2(242.35,-403.53),Vector2(236.92,-403.38),Vector2(237.38,-390.08)]], # 15 / 2218
	[753714008,39.99,7.00,"paint:#c6c6b3",3,[Vector2(263.3,-386.23),Vector2(262.49,-402.48),Vector2(250.2,-401.92),Vector2(250.95,-385.59)]], # 16 / 2220
	[753714265,40.34,6.84,"paint:#8897a2",5,[Vector2(268.61,-386.35),Vector2(268.47,-389.88),Vector2(275.47,-398.17),Vector2(270.12,-402.79),Vector2(264.05,-402.47),Vector2(265.06,-386.22)]], # 17 / 2224
	[746447842,40.62,7.12,"brick:#ac8163",0,[Vector2(283.77,-350.63),Vector2(275.3,-357.33),Vector2(264.99,-344.3),Vector2(273.46,-337.59)]], # 18 / 511
	[746447573,40.73,7.26,"brick:#a95843",3,[Vector2(308.29,-361.97),Vector2(304.78,-357.57),Vector2(300.03,-361.36),Vector2(296.71,-357.19),Vector2(291.9,-361.03),Vector2(288.44,-356.68),Vector2(283.61,-360.54),Vector2(280.3,-356.38),Vector2(288.53,-349.83),Vector2(291.6,-353.68),Vector2(296.35,-349.88),Vector2(299.84,-354.27),Vector2(304.66,-350.42),Vector2(308.07,-354.7),Vector2(313.14,-350.66),Vector2(316.77,-355.21)]], # 19 / 2301
	[753714260,40.53,5.00,"brick:#8b4433",0,[Vector2(313.5,-386.86),Vector2(327.51,-387.39),Vector2(328.41,-388.63),Vector2(329.34,-389.94),Vector2(310.89,-404.87),Vector2(303.31,-395.19),Vector2(308.12,-391.25)]], # 20 / 2306
	[746447572,40.88,7.30,"brick:#9f4c3d",1,[Vector2(338.43,-363.58),Vector2(335.03,-359.48),Vector2(330.18,-363.2),Vector2(326.37,-358.25),Vector2(334.7,-351.83),Vector2(337.8,-355.85),Vector2(343.02,-351.82),Vector2(346.99,-356.97)]], # 21 / 2311
	[753714332,40.67,7.08,"paint:#c1b493",2,[Vector2(359.41,-404.96),Vector2(353.62,-409.35),Vector2(347.33,-401.05),Vector2(353.12,-396.66)]], # 22 / 2304
	[746447845,41.16,7.42,"paint:#90a7ae",1,[Vector2(363.63,-346.04),Vector2(351.72,-354.98),Vector2(348.81,-351.11),Vector2(360.72,-342.16)]], # 23 / 520
	[746447770,41.22,7.14,"paint:#ccc4a6",3,[Vector2(357.86,-354.93),Vector2(364.02,-350.02),Vector2(368,-354.78),Vector2(359.29,-361.7),Vector2(356.51,-358.3),Vector2(358.96,-356.4)]], # 24 / 522
	[753714316,40.85,7.20,"paint:#abc0b9",3,[Vector2(362.43,-389.16),Vector2(377.01,-407.93),Vector2(371.95,-411.85),Vector2(357.37,-393.09)]], # 25 / 2306
	[753714093,41.19,4.95,"brick:#424e5a",9,[Vector2(402.27,-394.45),Vector2(407.42,-396.36),Vector2(409.16,-398.01),Vector2(403.64,-402.49),Vector2(410.88,-411.41),Vector2(403.09,-417.78),Vector2(397.62,-410.56),Vector2(400.67,-408.08),Vector2(392.98,-398.61),Vector2(394.48,-393.92)]], # 26 / 2314
	[753715330,41.67,5.10,"brick:#96705a",1,[Vector2(457.01,-366.43),Vector2(452.72,-370.05),Vector2(440.18,-369.44),Vector2(420.06,-344.09),Vector2(431.38,-334.34)]], # 27 / 2405
	[753713980,41.54,7.95,"brick:#b78867",0,[Vector2(432.06,-393.45),Vector2(448.07,-394.14),Vector2(451.59,-397.26),Vector2(451.32,-398.8),Vector2(454.68,-402.91),Vector2(444.2,-411.41),Vector2(443.17,-410.14),Vector2(441.27,-409.58),Vector2(440.2,-407.89),Vector2(439.91,-406.05),Vector2(437.29,-402.64),Vector2(436.3,-402.7),Vector2(434.72,-400.78),Vector2(434.55,-399.12),Vector2(431.95,-395.84)]], # 28 / 2402
	[753715356,42.00,4.00,"brick:#8b654e",1,[Vector2(463.58,-355.35),Vector2(467.92,-360.48),Vector2(463.49,-364.23),Vector2(459.15,-359.1)]], # 29 / ?
	[15080694,41.83,8.35,"brick:#947862",3,[Vector2(444.91,-411.79),Vector2(456.61,-402.43),Vector2(451.91,-396.61),Vector2(454.51,-394.53),Vector2(502.35,-397.72),Vector2(502.25,-399.32),Vector2(502.62,-401.07),Vector2(503.06,-402.54),Vector2(504.5,-403.6),Vector2(464.74,-435.98)]], # 30 / 2416
]
const INK := "dark_store_glass"
const GREEN := "paint:#517334"
const SHOPS := [0,9,10,11,20,26,27,28,30]
const CELL_NAME := "buildings_rva_church_hill_ep000_np000.scn"

static func attach(stream: Node) -> void:
	var apply := func(path: String,layer: Node3D):
		var probe_started := Time.get_ticks_usec()
		if path.get_file() in ["terrain_630_252.scn","terrain_756_252.scn","terrain_882_252.scn"]:
			var yards_started := Time.get_ticks_usec()
			_yards(layer)
			HitchProbe.mark("cb.jefferson_avenue_yards", yards_started)
		if path.get_file()!=CELL_NAME or layer.has_node("JeffersonAvenue"): return
		var avenue := Node3D.new()
		avenue.name = "JeffersonAvenue"
		layer.add_child(avenue)
		avenue.global_transform = Transform3D.IDENTITY
		probe_started = HitchProbe.mark("cb.jefferson_avenue_setup", probe_started)
		_fit_shops(layer,stream,avenue)
		probe_started = HitchProbe.mark("cb.jefferson_avenue_fit_shops", probe_started)
		_trees(avenue)
		probe_started = HitchProbe.mark("cb.jefferson_avenue_trees", probe_started)
		for span in [[0,9],[9,18],[18,27],[27,31]]:
			avenue.add_child(new().build_block(span[0],span[1],stream),true)
		HitchProbe.mark("cb.jefferson_avenue_blocks", probe_started)
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path,stream.resident_layer(path))

# Keep every footprint. Only lower the oversized proxy roofs inside these lots.
static func _fit_shops(layer: Node3D, stage: Node = null, owner: Node = null) -> void:
	var roofs := []
	for i in [0,9,11,20,26]:
		var lot: Array = SITES[i]
		var loop := PackedVector2Array(lot[5])
		var bounds := Rect2(loop[0],Vector2.ZERO)
		for p in loop: bounds = bounds.expand(p)
		var outline := Geometry2D.offset_polygon(loop,0.035)
		if not outline.is_empty(): roofs.append([bounds.grow(0.04),outline[0],lot[1]+lot[2]-0.06])
	var mesh_node := layer.get_node_or_null("rva_church_hill_ep000_np000/rva_church_hill_ep000_np000") as MeshInstance3D
	if mesh_node==null:
		push_warning("Jefferson Avenue building mesh not found")
		return
	# Collision is fitted on attach; the matching visual roof cut is staged.
	for node in mesh_node.find_children("*","CollisionShape3D",true,false):
		if node.shape is ConcavePolygonShape3D:
			var old_shape := node.shape as ConcavePolygonShape3D
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = old_shape.backface_collision
			var points := old_shape.get_faces()
			_lower(points,node.global_transform,roofs)
			shape.set_faces(points)
			node.shape = shape
	if stage == null or owner == null:
		_lower_shops_mesh(mesh_node,roofs)
	else:
		stage.queue_visual(owner, _lower_shops_mesh.bind(mesh_node,roofs))

static func _lower_shops_mesh(mesh_node: MeshInstance3D, roofs: Array) -> void:
	if not is_instance_valid(mesh_node):
		return
	var copy := ArrayMesh.new()
	var source_copy := mesh_node.mesh
	for s in source_copy.get_surface_count():
		var arrays := source_copy.surface_get_arrays(s)
		_lower(arrays[Mesh.ARRAY_VERTEX],mesh_node.global_transform,roofs)
		copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		copy.surface_set_material(s,source_copy.surface_get_material(s))
	var source_surfaces: Variant = source_copy.get("_surfaces")
	var generated: Variant = copy.get("_surfaces")
	if source_surfaces is Array and generated is Array:
		var src: Array = source_surfaces
		var gen: Array = generated
		for s in mini(src.size(), gen.size()):
			var entry: Dictionary = src[s]
			var table: Array = entry.get("lods", [])
			if not table.is_empty():
				var target: Dictionary = gen[s]
				target["lods"] = table
		copy.set("_surfaces", gen)
	mesh_node.mesh = copy

static func _lower(points: PackedVector3Array,xf: Transform3D,roofs: Array) -> void:
	var inv := xf.affine_inverse()
	for i in points.size():
		var p := xf*points[i]
		if p.z > -319 or p.z < -419 or p.x < 56 or p.x > 412: continue
		for roof in roofs:
			if p.y <= roof[2]: continue
			var q := Vector2(p.x,p.z)
			if roof[0].has_point(q) and Geometry2D.is_point_in_polygon(q,roof[1]):
				p.y = roof[2]
				points[i] = inv*p
				break

func build_block(first: int,last: int,stage: Node = null) -> Node3D:
	root = Node3D.new()
	root.name = "Block%d" % first
	if first==0:
		_build_porches(stage)
	if first==9:
		_build_court(stage)
	for i in range(first,last):
		if i in [4,5,6,7,9,11]: continue
		var lot: Array = SITES[i]
		var grade: float = lot[1]
		var h: float = lot[2]
		var finish: String = lot[3]
		var loop := PackedVector2Array(lot[5])
		if i>=27: _shell(loop,grade,h)
		for j in loop.size():
			var a := loop[j]
			var b := loop[(j+1)%loop.size()]
			var normal := Vector2(a.y-b.y,b.x-a.x).normalized()
			var front: bool = j==lot[4]
			if i in [19,21]: front = j < (7 if i==19 else 3) or j==loop.size()-1
			if i==3: front = j in [3,5]
			if i==8: front = j==0
			if i<27 and not front and normal.y*signf(-356-a.x*0.058-a.y)<-0.6: continue
			var w := _wall(a,b,grade,h,finish)
			if front and i in SHOPS:
				_store(i,w,h)
			elif front and w>3.0 and i!=29:
				_home(i,w,h,finish)
			else:
				_side(i,w,h,finish,normal)
	_queue_finish_bakes(stage, root)
	if first==27:
		if stage == null:
			_set_visual_range(root)
		else:
			stage.queue_visual(root, _set_visual_range.bind(root))
	return root

func _set_visual_range(node: Node3D) -> void:
	for child in node.get_children():
		if child is MeshInstance3D: child.visibility_range_end = 350

func _shell(loop: PackedVector2Array,grade: float,h: float) -> void:
	frame = Transform3D.IDENTITY
	var top := grade+h
	var indices := Geometry2D.triangulate_polygon(loop)
	for j in range(0,indices.size(),3):
		var tri := []
		for k in 3:
			var p := loop[indices[j+k]]
			tri.append(Vector3(p.x,top-0.02,p.y))
		face(tri,SLATE)
	var body := StaticBody3D.new()
	var shape := CollisionPolygon3D.new()
	shape.polygon = loop
	shape.depth = h+1.45
	shape.rotation.x = PI/2
	shape.position.y = top-shape.depth/2
	body.add_child(shape)
	root.add_child(body)

func _side(i: int,w: float,h: float,finish: String,normal: Vector2) -> void:
	band(w,h-0.09,"coping" if i in SHOPS else WHITE,0.18,0.15)
	band(w,0.12,STONE,0.51,0.12)
	if w<3.3 or i==29: return
	var count := maxi(1,int(w/3.65))
	for j in count:
		var x := w*((j+0.5)/count-0.5)
		if i in [0,9,11,20,26,28,30] and (normal.y>0.1 or absf(normal.x)>0.7):
			_glass(x,w/count-0.54,0.56,2.48,"iron")
		elif w>6.2 and i not in [0,1,9,11]:
			_sash(x,1.02,1.66,0.87,false,false)
		if h>6 and (w>5 or i in [28,30]):
			_sash(x,h-2.71,1.85,0.91,false,false)
	if finish.begins_with("paint:") and w>4:
		for j in int(h/0.19):
			band(w,0.34+j*0.19,"wood_joint",0.014,0.053)

func _home(i: int,w: float,h: float,finish: String) -> void:
	var deck := 0.59 if i in [19,21] else 0.78
	var level := (h-deck-0.38)/2
	var duplex := i in [14,16]
	var bay := i in [15,17]
	var count := 6 if duplex else (2 if w<5.1 else 3)
	var door := count-1 if i in [2,4,7,12,15,17,19,23] else 0
	if finish.begins_with("paint:"):
		for j in int((h-deck)/0.17):
			band(w,deck+j*0.17,"wood_joint",0.018,0.055)
	band(w,deck*0.5-0.25,RED,deck+0.5,0.11)
	band(w,deck,STONE,0.13,0.16)
	_cornice(w,h)
	for j in count:
		var x := w*((j+0.5)/count-0.5)
		var entrance := j==door or (duplex and j==count-1)
		if bay and not entrance: continue
		for floor_index in 2:
			var y := deck+level*floor_index
			if entrance and floor_index==0:
				pane(x,y,level-0.33,1.04,WHITE,true,false,false,"street_green")
				box(INK,Vector3(x,y+level-0.56,0.21),Vector3(0.92,0.27,0.04))
				for dx in [-0.225,0.225]:
					box("glass",Vector3(x+dx,y+1.49,0.218),Vector3(0.36,0.88,0.04))
			else:
				_sash(x,y+0.51,level-1.01,minf(1.03,w/count-0.41),i in [4,7,8],false)
		if entrance:
			if i in [19,21,14,3]:
				_veranda(i,x-1.02,x+1.02,deck,level-0.15,x,1.22)
				trimmed_pediment(x,2.31,deck+level+0.15,0.54,1.48,finish,WHITE)
			elif i!=16:
				_veranda(i,0.16 if bay else -w/2,w/2,deck,level,x,1.74)
	if i==16:
		for side: float in [-1,1]:
			_veranda(i,minf(0,side*w/2),maxf(0,side*w/2),deck,level,side*w*0.41,1.7)
	if bay: _facet(w,h,deck,level,finish)
	if i in [4,5,6,7,12,13,14,15,16,17]:
		for j in int(w/0.72):
			box(WHITE,Vector3(-w/2+0.31+j*0.72,h-0.36,0.19),Vector3(0.13,0.45,0.34))
	if i in [4,7,12,14,16,18,22]:
		box(RED,Vector3(w/2-0.53,h+0.51,-3.2),Vector3(0.62,1.22,0.83))
		box(STONE,Vector3(w/2-0.53,h+1.1,-3.2),Vector3(0.71,0.14,0.93))

func _facet(w: float,h: float,deck: float,level: float,finish: String) -> void:
	var saved := frame
	var left := -w/2+0.08
	var span := w*0.58
	var rim := [Vector3(left,0,0),Vector3(left+span*0.25,0,1.08),
		Vector3(left+span*0.75,0,1.08),Vector3(left+span,0,0)]
	for j in 3:
		var axis: Vector3 = (rim[j+1]-rim[j]).normalized()
		frame = saved*Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),(rim[j]+rim[j+1])/2)
		var length: float = rim[j].distance_to(rim[j+1])
		skin(length,-0.61,h,finish)
		_cornice(length,h)
		for k in 2: _sash(0,deck+k*level+0.44,level-0.95,minf(length-0.31,0.94),false,false)
	frame = saved
	var up := Vector3.UP*h
	face([rim[0]+up,rim[1]+up,rim[2]+up],SLATE)
	face([rim[0]+up,rim[2]+up,rim[3]+up],SLATE)

func _glass(x: float,w: float,y: float,h: float,trim: String) -> void:
	box(trim,Vector3(x,y+h/2,0.12),Vector3(w+0.16,h+0.16,0.18))
	box("sash_reflection_low",Vector3(x,y+h/2,0.23),Vector3(w,h,0.08))
	var n := maxi(1,roundi(w/1.12))
	for j in range(1,n):
		box(trim,Vector3(x-w/2+j*w/n,y+h/2,0.29),Vector3(0.059,h,0.06))
	box(trim,Vector3(x,y+h-0.48,0.29),Vector3(w,0.08,0.07))
	box("coping",Vector3(x,y-0.07,0.19),Vector3(w+0.24,0.14,0.33))

func _store(i: int,w: float,h: float) -> void:
	var trim := WHITE if i in [0,9,26,27] else "iron"
	var bays := 12 if i==30 else maxi(2,roundi(w/3.65))
	var pitch := (w-0.52)/bays
	var door := bays-1 if i==26 else floori(bays/2.0)
	band(w,0.06,"coping",0.34,0.19)
	band(w,h-0.04,"roof",0.18,0.31)
	band(w,h-0.26,STONE,0.12,0.17)
	for j in bays:
		var x := (j-(bays-1)*0.5)*pitch
		var entry := j==door or (i==30 and j%3==1)
		var sill := 0.18 if entry or i==26 else 0.64
		_glass(x,pitch-0.47,sill,3.12-sill,GREEN if entry and i==20 else trim)
		if entry:
			box(trim,Vector3(x,1.54,0.33),Vector3(0.084,2.81,0.09))
			box("coping",Vector3(x+0.12,1.18,0.42),Vector3(0.04,0.47,0.08))
			box(STONE,Vector3(x,-0.02,0.45),Vector3(pitch-0.24,0.33,0.87))
		if i==26:
			for k in 3:
				box(WHITE,Vector3(x,0.84+0.58*k,0.32),Vector3(pitch-0.47,0.065,0.08))
			if j==0: box(WHITE,Vector3(x,0.66,0.34),Vector3(pitch-0.45,1.01,0.07))
		if h>6.3:
			for dx: float in [-0.61,0.61]:
				_sash(x+dx,h-2.94,1.99,0.93,false,false)
			box("industrial_stone",Vector3(x,3.81,0.32),Vector3(pitch-0.08,0.19,0.67))
			box("iron",Vector3(x,4.58,0.51),Vector3(pitch-0.21,0.06,0.06))
			for k in int((pitch-0.17)/0.15):
				box("iron",Vector3(x-pitch/2+0.17+k*0.15,4.21,0.51),Vector3(0.031,0.75,0.035))
		if i in [20,28,30]:
			var awning := "street_green" if i==20 else ("paint:#784836" if i==30 and j%3==1 else "roof")
			box(awning,Vector3(x,3.32,0.61),Vector3(pitch-0.11,0.17,1.21))
			box(awning,Vector3(x,3.22,1.19),Vector3(pitch-0.12,0.25,0.09))
			for side: float in [-1,1]:
				var dx := x+side*(pitch/2-0.23)
				detail_rod(Vector3(dx,3.74,0.07),Vector3(dx,3.38,1.17),"iron",0.047)
	if i==20:
		box("iron",Vector3(0,4.11,0.24),Vector3(5.63,1.14,0.31))
		for y in [3.63,4.59]: box(GREEN,Vector3(0,y,0.41),Vector3(5.53,0.072,0.06))
		lettering("UNION MARKET",4.1,64,0.0095,0.45,Color("f7edce"))
		for x in [-4.77,4.81]: _patio(x,2.82,true)
	elif i==26:
		lettering("PIZZA  BONES",3.84,64,0.0082,0.15,Color("fcdfaa"))
		for x in [-2.26,2.26]: _patio(x,2.75,false)
	elif i==30:
		for j in range(0,bays+1,3):
			box("industrial_stone",Vector3((j-bays/2.0)*pitch,h/2,0.1),Vector3(0.32,h,0.36))
		band(w,h-0.52,"coping",0.12,0.3)

func _patio(x: float,z: float,shade: bool, finish := "paint:#956342") -> void:
	for k in 6:
		box(finish,Vector3(x,0.82,z-0.4+k*0.16),Vector3(1.92,0.08,0.148))
	for side: float in [-1,1]:
		box(finish,Vector3(x,0.48,z+side*0.78),Vector3(1.92,0.09,0.34))
		for dx in [-0.67,0.67]:
			detail_rod(Vector3(x+dx,0.78,z+0.21*side),Vector3(x+dx,-0.25,z+side*0.91),"iron",0.089)
	if shade:
		var fabric := BERRY if finish == BERRY else "street_green"
		box("iron",Vector3(x,1.8,z),Vector3(0.061,2.26,0.061))
		for k in 8:
			var a := TAU*k/8
			var b := TAU*(k+1)/8
			var p := Vector3(x,2.37,z)
			var u := p+Vector3(cos(a),0,sin(a))*1.54
			var v := p+Vector3(cos(b),0,sin(b))*1.54
			if finish == BERRY:
				_cloth(u,v,p+Vector3.UP*0.54,fabric)
			else:
				face([u,v,p+Vector3.UP*0.54],fabric)
			detail_rod(u,v,fabric,0.095)


# A thin finish on the existing surveyed ground. Preserve the road surface and crossings.
static func _yards(layer: Node3D) -> void:
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if not ground or ground.has_node("JeffersonYards"): return
	var shader := preload("res://art_style/jefferson_yards.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var surface := MeshInstance3D.new()
	surface.mesh = ground.mesh
	surface.name = "JeffersonYards"
	surface.material_override = mat
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.add_child(surface)

static func _trees(avenue: Node3D) -> void:
	var trees := []
	for p in [[52,35.67,-341],[79,35.74,-346],[99,36.16,-347],[163.6,37.61,-353.46],
			[176,37.91,-347],[201,38.46,-380],[239,39.32,-383],[272,40.06,-383],
			[299,40.35,-362],[333,40.33,-387],[351,40.7,-362],[387,40.83,-392],
			[437,41.34,-367],[471,41.9,-371]]:
		var scale_m := 1.17 if p[0]==163.6 else 0.76+0.07*(trees.size()%4)
		trees.append({"position":p,"scale":[scale_m,scale_m,scale_m]})
	var canopy := new().bake_franklin_trees({"trees":trees,"mapillary_images":[]})
	canopy.name = "JeffersonMaples"
	for m in canopy.find_children("*","GeometryInstance3D",true,false):
		m.visibility_range_end = 170.0 if m is MeshInstance3D else 360.0
	avenue.add_child(canopy)




# Park View, 2202 Jefferson. Mapillary 2808239112677667 and 1205427074047635.
const CLAY_WALL := "paint:#be6845"
const TILE := "paint:#a3432c"
const CEDAR := "paint:#886249"
const BERRY := "paint:#963948"
const LINEN := "paint:#e2d9c6"

# Build the court first, while the geometry buffers are empty. One solid
# vertex-colour mesh keeps cloth and stucco free of the street kit brick map.
func _build_court(stage: Node = null) -> void:
	for i in [9,11]:
		var lot: Array = SITES[i]
		var loop := PackedVector2Array(lot[5])
		for j in loop.size():
			var width := _wall(loop[j],loop[(j+1)%loop.size()],lot[1],lot[2],CLAY_WALL)
			if j==lot[4]: _park_view(i,width,lot[2])
	_bake_landmark("ParkViewCourt", stage)

func _bake_landmark(label: String, stage: Node = null) -> void:
	var box_copy := {}
	for finish: String in boxes:
		box_copy[finish] = (boxes[finish] as Array).duplicate()
	var tri_copy := {}
	for finish: String in triangles:
		tri_copy[finish] = (triangles[finish] as Array).duplicate()
	var flat_copy := {}
	for finish: String in flat_triangles:
		flat_copy[finish] = (flat_triangles[finish] as Array).duplicate()
	boxes.clear()
	triangles.clear()
	flat_triangles.clear()
	if stage == null:
		_bake_landmark_arrays(label, box_copy, tri_copy, flat_copy)
		return
	root.set_meta("_staged_builder", self)
	# Large porch/court batches are split across FIFO jobs in the same vertex
	# order, so no single frame pays the whole SurfaceTool build.
	var state := {"label": label, "cube": BoxMesh.new().get_mesh_arrays(), "tool": null}
	stage.queue_visual(root, _bake_landmark_begin.bind(state))
	for finish: String in box_copy:
		var poses: Array = box_copy[finish]
		var start := 0
		while start < poses.size():
			var slice: Array = poses.slice(start, mini(start + 96, poses.size()))
			stage.queue_visual(root, _bake_landmark_boxes.bind(state, finish, slice))
			start += 96
	for group: Dictionary in [tri_copy, flat_copy]:
		for finish: String in group:
			var points: Array = group[finish]
			var start := 0
			while start < points.size():
				var slice: Array = points.slice(start, mini(start + 1800, points.size()))
				stage.queue_visual(root, _bake_landmark_points.bind(state, finish, slice))
				start += 1800
	stage.queue_visual(root, _bake_landmark_end.bind(state))


func _bake_landmark_begin(state: Dictionary) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	state["tool"] = tool


func _bake_landmark_boxes(state: Dictionary, finish: String, poses: Array) -> void:
	var tool: SurfaceTool = state["tool"]
	var cube: Array = state["cube"]
	tool.set_color(material(finish).albedo_color)
	for pose: Transform3D in poses:
		for k in cube[Mesh.ARRAY_INDEX]:
			tool.add_vertex(pose * cube[Mesh.ARRAY_VERTEX][k])


func _bake_landmark_points(state: Dictionary, finish: String, points: Array) -> void:
	var tool: SurfaceTool = state["tool"]
	tool.set_color(material(finish).albedo_color)
	for point: Vector3 in points:
		tool.add_vertex(point)


func _bake_landmark_end(state: Dictionary) -> void:
	var tool: SurfaceTool = state["tool"]
	state["tool"] = null
	tool.generate_normals()
	tool.index()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.86
	tool.set_material(mat)
	var node := MeshInstance3D.new()
	node.name = state["label"]
	node.mesh = tool.commit()
	node.visibility_range_end = 245
	own(node)

func _bake_landmark_arrays(label: String, box_copy: Dictionary, tri_copy: Dictionary, flat_copy: Dictionary) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var cube := BoxMesh.new().get_mesh_arrays()
	for finish in box_copy:
		tool.set_color(material(finish).albedo_color)
		for pose: Transform3D in box_copy[finish]:
			for k in cube[Mesh.ARRAY_INDEX]:
				tool.add_vertex(pose * cube[Mesh.ARRAY_VERTEX][k])
	for group in [tri_copy, flat_copy]:
		for finish in group:
			tool.set_color(material(finish).albedo_color)
			for point in group[finish]: tool.add_vertex(point)
	tool.generate_normals()
	tool.index()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.86
	tool.set_material(mat)
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = tool.commit()
	node.visibility_range_end = 245
	own(node)

func _park_view(i: int, w: float, h: float) -> void:
	var left := i == 9
	var tower := 1.82 if left else -1.86
	var rise := 1.32 if left else 0.02
	var half := 1.04 if left else 1.59
	var eave := h + rise
	var peak := eave + half * 0.46
	var cornice := Vector3(tower, eave, 0.28)
	var tip := Vector3(tower, peak, 0.28)
	box(CLAY_WALL, Vector3(tower,eave/2,-1.17),Vector3(half*2,eave,2.89))
	for z in [0.28,-2.62]:
		var p := Vector3(tower,eave,z)
		face([p-Vector3.RIGHT*half,p+Vector3.RIGHT*half,Vector3(tower,peak,z)],CLAY_WALL)
	for side: float in [-1,1]:
		var edge := cornice + Vector3.RIGHT * side * (half+0.09)
		var back := Vector3.FORWARD*2.98
		face([edge,tip,tip+back],TILE)
		face([edge,tip+back,edge+back],TILE)
		for k in 16:
			var offset := back*k/16.0
			detail_rod(edge+offset,tip+offset,TILE if k%3 else "terracotta_panel",0.122)
		var end := w*side/2.0
		var start := tower+side*half
		if absf(end-start)<0.1: continue
		box(WHITE,Vector3((start+end)*0.5,h-0.39,0.17),Vector3(absf(end-start),0.11,0.19))
		var count := ceili(absf(end-start)/0.16)
		for k in count:
			var x := lerpf(start,end,(k+0.5)/count)
			detail_rod(Vector3(x,h+0.07,-0.68),Vector3(x,h-0.29,0.23),TILE if k%3 else "terracotta_panel",0.174)
	if left:
		box("wood",Vector3(-0.83,3.06,0.12),Vector3(3.12,0.085,0.22))
		_arch_light(tower,3.53,0.68,0.31)
		var front := frame
		frame = front.translated_local(Vector3(tower+half,0,-1.18)).rotated_local(Vector3.UP,PI/2)
		_arch_light(0,3.76,0.46,0.028)
		frame = front
		box(WHITE,Vector3(-2.58,1.14,0.082),Vector3(0.71,2.28,0.09))
		box("glass",Vector3(-2.25,1.71,0.133),Vector3(0.14,0.88,0.04))
		_arch_light(tower,1.09,0.87,0.31)
		# Service hatch with a projecting counter and short fabric hood.
		box("dark_store_glass",Vector3(-0.85,1.62,0.09),Vector3(2.36,1.17,0.12))
		for x in [-1.77,-0.61]:
			box("sash_glass",Vector3(x,1.62,0.156),Vector3(0.47,1.08,0.021))
		for x in [-1.82,-0.88,0.08]:
			detail_rod(Vector3(x,0.74,0.06),Vector3(x,0.98,0.45),"iron",0.05)
		for x in [-2.04,0.32]:
			_court_pot(Vector3(x,0,0.57))
		var prev := Vector3(-2.85,2.49,0.48)
		for j in range(1,19):
			var point := Vector3(-2.85+j*0.312,2.49-0.34*absf(sin(PI*j/9)),0.48)
			detail_rod(prev,point,"iron",0.015)
			detail_rod(point,point-Vector3.UP*0.1,"iron",0.025)
			box("lamp_glass",point-Vector3.UP*0.13,Vector3(0.048,0.076,0.048))
			prev = point
		for j in 5:
			box(WHITE,Vector3(-2.03+j*0.59,1.62,0.17),Vector3(0.056,1.18,0.07))
		box("wood",Vector3(-0.85,1.03,0.29),Vector3(2.58,0.1,0.6))
		quad(Vector3(-2.23,2.24,0.7),Vector3(0.53,2.24,0.7),Vector3(-2.23,2.55,0.03),Vector3(0.53,2.55,0.03),BERRY)
		box(BERRY,Vector3(-0.85,2.18,0.68),Vector3(2.78,0.15,0.08))
		_court()
	else:
		box("glass",Vector3(0.94,2.06,0.105),Vector3(0.92,0.54,0.08))
		for j in 6:
			box(WHITE,Vector3(0.48+j*0.184,2.06,0.17),Vector3(0.03,0.56,0.04))
		box(WHITE,Vector3(0.94,2.06,0.17),Vector3(0.94,0.031,0.04))
		box("iron",Vector3(1.67,1.12,0.17),Vector3(0.044,0.21,0.07))
		box(WHITE,Vector3(2.03,1.2,0.09),Vector3(1.12,2.41,0.1))
		box("wood",Vector3(tower,0.75,0.39),Vector3(1.22,0.085,0.23))
		box("glass",Vector3(tower,1.51,0.32),Vector3(1.06,1.44,0.07))
		for j in 4:
			box(WHITE,Vector3(tower-0.54+j*0.36,1.51,0.38),Vector3(0.052,1.51,0.06))
		for j in 5:
			box(WHITE,Vector3(tower,0.79+j*0.36,0.38),Vector3(1.11,0.052,0.06))

func _arch_light(x: float, base: float, width: float, z: float) -> void:
	var r := width/2
	var mid := Vector3(x,base+width*1.13,z)
	box("dark_store_glass",mid-Vector3.UP*width*0.565,Vector3(width,width*1.13,0.045))
	box(WHITE,Vector3(x,base-0.02,z+0.055),Vector3(width+0.12,0.066,0.146))
	for k in 12:
		var a := PI*k/12
		var b := PI*(k+1)/12
		var p := mid+Vector3(cos(a),sin(a),0)*r
		var q := mid+Vector3(cos(b),sin(b),0)*r
		face([mid,p,q],"dark_store_glass")
		detail_rod(p,q,WHITE,0.066)
		if k in [2,4,6,8,10]:
			detail_rod(mid+Vector3.BACK*0.04,p+Vector3.BACK*0.04,WHITE,0.024)
	for j in 4:
		var dx := (j/1.5-1)*r
		detail_rod(Vector3(x+dx,base,z+0.04),mid+Vector3(dx,0,0.04),WHITE,0.035)
	for j in 4:
		box(WHITE,Vector3(x,base+j*width*1.13/3,z+0.04),Vector3(width+0.07,0.044,0.07))

func _court() -> void:
	# Table elevations follow the sampled grade, which drops west of the hatch.
	var wall := frame
	frame = wall.translated_local(Vector3(-1.64,-0.12,3.04))
	var peak := Vector3(0,3.32,0)
	var corners := [Vector3(-2.24,2.42,-1.92),Vector3(2.24,2.42,-1.92),
		Vector3(2.24,2.42,1.92),Vector3(-2.24,2.42,1.92)]
	for j in 4:
		var p: Vector3 = corners[j]
		var q: Vector3 = corners[(j+1)%4]
		_cloth(p,q,peak,LINEN)
		detail_rod(p,peak,LINEN,0.043)
		detail_rod(p,Vector3(p.x,-0.23,p.z),"aluminum",0.046)
		for k in 8:
			var a := p.lerp(q,k/8.0)
			var b := p.lerp(q,(k+1)/8.0)
			for segment in 5:
				var u := segment/5.0
				var v := (segment+1)/5.0
				var c := a.lerp(b,u)
				var d := a.lerp(b,v)
				var e := c-Vector3.UP*(0.126+0.088*sin(PI*u))
				var f := d-Vector3.UP*(0.126+0.088*sin(PI*v))
				_cloth(c,d,e,LINEN)
				_cloth(e,d,f,LINEN)
	for z in [-0.94,0.94]:
		_patio(-0.28,z,false,BERRY)
	frame = wall.translated_local(Vector3(-5.54,-0.17,1.65))
	_patio(0,0,true,BERRY)
	frame = wall.translated_local(Vector3(6.32,0.14,3.81))
	_patio(0,0,false,CEDAR)
	for x in [-1.53,1.53]:
		for z in [-1.24,1.24]:
			box("iron",Vector3(x,1.1,z),Vector3(0.13,2.72,0.13))
			detail_rod(Vector3(x,1.87,z),Vector3(x*0.64,2.37,z),"iron",0.1)
		box("iron",Vector3(x,2.44,0),Vector3(0.15,0.17,2.98))
	for z in [-1.24,1.24]:
		box("iron",Vector3(0,2.43,z),Vector3(3.46,0.18,0.14))
	# Street fence and planters in survey coordinates, clear of the public walk.
	frame = Transform3D.IDENTITY
	var start := Vector3(191.7,38.43,-377.3)
	var end := Vector3(202.5,38.67,-378)
	for j in 7:
		var a := start.lerp(end,j/6.0)
		box(CEDAR,a+Vector3.UP*0.43,Vector3(0.13,1.31,0.13))
		if j==6: break
		var b := start.lerp(end,(j+1)/6.0)
		for k in 4:
			var at := (a+b)/2+Vector3.UP*(0.23+k*0.23)
			var span := b-a
			var basis := Basis.looking_at(span.normalized(),Vector3.UP)
			frame = Transform3D(basis,at)
			box(CEDAR if (j+k)%3 else "pole",Vector3.ZERO,Vector3(0.072,0.158,span.length()))
			frame = Transform3D.IDENTITY
	# Weathered high-back bench by the open gate.
	frame.origin = Vector3(190.73,38.39,-377.46)
	for dx in [-0.83,0.83]:
		box("pole",Vector3(dx,0.43,0),Vector3(0.085,1.26,0.088))
		box("pole",Vector3(dx,0.17,-0.45),Vector3(0.085,0.68,0.088))
	for y in [0.71,0.94]:
		box("roof_trim",Vector3(0,y,0),Vector3(1.81,0.18,0.067))
	box("pole",Vector3(0,0.47,-0.21),Vector3(1.81,0.09,0.53))
	frame = Transform3D.IDENTITY
	_court_details()
	frame.origin = Vector3(199.1,38.65,-381.3)
	_patio(0,0,true,BERRY)
	frame = wall


# Give each side its own normal instead of averaging the opposite faces.
func _cloth(a: Vector3,b: Vector3,c: Vector3,finish: String) -> void:
	if not flat_triangles.has(finish): flat_triangles[finish] = []
	for point: Vector3 in [a,b,c,a,c,b]:
		flat_triangles[finish].append(frame*point)

func _court_details() -> void:
	# Low galvanized stock tanks, the barrel between them and the leaning board.
	_tub(Vector3(186.26,38.25,-375.79),0.80)
	_tub(Vector3(189.05,38.33,-376.41),0.71)
	_tub(Vector3(191.81,38.51,-382.05),0.46)
	var barrel := Vector3(187.95,38.29,-376.05)
	_ring(barrel,0.68,0.33,0.33,"roof_trim")
	for y in [0.12,0.54,0.68]:
		_ring(barrel+Vector3.UP*y,0.044,0.347,0.347,CEDAR)
	frame = Transform3D(Basis(Vector3.RIGHT,-0.26),Vector3(187.09,38.78,-375.45))
	box(BERRY,Vector3.ZERO,Vector3(1.05,1.02,0.079))
	lettering("Alamo",0.20,68,0.0047,0.052,Color("f5d3aa"))
	lettering("BBQ",-0.16,70,0.0049,0.052,Color("f5d3aa"))
	for child in root.get_children():
		if child is Label3D: child.visibility_range_end = 37
	for side: float in [-1,1]:
		box(CEDAR,Vector3(side*0.53,0,0),Vector3(0.056,1.16,0.094))
		detail_rod(Vector3(0.49*side,0.47,0),Vector3(0.49*side,-0.37,-0.54),CEDAR,0.047)
	frame = Transform3D.IDENTITY
	# Festoon line between the two slender poles in the east yard.
	var a := Vector3(196.64,41.43,-380.91)
	var b := Vector3(201.71,41.57,-382.04)
	for p: Vector3 in [a,b]:
		detail_rod(p-Vector3.UP*3.16,p,"aluminum",0.047)
	var prev := a
	for j in range(1,13):
		var t := j/12.0
		var p := a.lerp(b,t)-Vector3.UP*0.38*sin(PI*t)
		detail_rod(prev,p,"iron",0.019)
		box("lamp_glass",p-Vector3.UP*0.064,Vector3(0.061,0.087,0.061))
		prev = p

func _ring(p: Vector3,height: float,rx: float,rz: float,finish: String) -> void:
	for i in 16:
		var a := TAU*i/16
		var b := TAU*(i+1)/16
		var u := p+Vector3(cos(a)*rx,0,sin(a)*rz)
		var v := p+Vector3(cos(b)*rx,0,sin(b)*rz)
		var top := Vector3.UP*height
		quad(v,u,v+top,u+top,finish)
		face([p+top,u+top,v+top],finish)

func _tub(p: Vector3,r: float) -> void:
	_ring(p,0.51,r,0.32,"aluminum")
	for y in [0.12,0.33,0.51]:
		_ring(p+Vector3.UP*y,0.033,r+0.019,0.342,WHITE)
	for j in 5:
		var stem := p+Vector3((j-2)*r*0.32,0.54,0.076*sin(4.0*j))
		for k in 24:
			var a := k*2.4+j
			var length := 0.23+0.42*absf(sin(k*37.0+j))
			var tip := stem+Vector3(cos(a)*0.23,length,sin(a)*0.21)
			var mid := stem.lerp(tip,0.68)
			var side := Vector3(-sin(a),0,cos(a))*0.058
			var green := "paint:#738036" if (j+k)%3 else "paint:#466038"
			_cloth(stem,mid-side,mid+side,green)
			_cloth(tip,mid-side,mid+side,green)


func _court_pot(p: Vector3) -> void:
	_ring(p-Vector3.UP*0.12,0.42,0.25,0.25,"pole")
	_ring(p+Vector3.UP*0.27,0.059,0.28,0.28,CEDAR)
	detail_rod(p,p+Vector3.UP*0.88,CEDAR,0.046)
	for k in 32:
		var a := k*2.4
		var leaf := p+Vector3(cos(a)*0.19,0.85+sin(3.4*k)*0.18,sin(a)*0.19)
		box("paint:#738036" if k%3 else "paint:#466038",leaf,Vector3(0.112,0.16,0.14),a)


# 2201 through 2207 Jefferson. September 2024 Mapillary views in Jefferson_Avenue.md.
const IVORY := "paint:#a7a097"
const BASEMENT := "paint:#75483e"
const SHADE := "paint:#807567"
const OXBLOOD := "paint:#73362d"
const SEAM := "paint:#41383a"

func _build_porches(stage: Node = null) -> void:
	for i in [4,5,6,7]:
		var lot: Array = SITES[i]
		var loop := PackedVector2Array(lot[5])
		var h: float = lot[2]
		var finish: String = lot[3]
		for j in loop.size():
			var a := loop[j]
			var b := loop[(j+1)%loop.size()]
			if j != 1 and not (i in [4,7] and j in [0,2]): continue
			var w := _wall(a,b,lot[1],h,finish)
			_clapboard(w,h,finish)
			if j!=1: continue
			if i==4:
				_corner_bay(w,h,finish)
			else:
				_row_front(i,w,h)
	_picketwork()
	# Low planting in front of the long porch, clear of both paths.
	for j in 12:
		var p := Vector3(153.84+j*0.498,37.63,-349.1+sin(4.0*j)*0.19)
		_row_shrub(p,0.53+0.11*sin(3.6*j))
	_bake_landmark("JeffersonPorches", stage)

func _clapboard(w: float,h: float,finish: String) -> void:
	band(w,0.05,BASEMENT,0.94,0.16)
	# The lip casts a fine shadow without a high-contrast painted stripe.
	for j in int((h-0.54)/0.163):
		band(w,0.55+j*0.163,finish,0.017,0.074)
	for side: float in [-1,1]:
		box(finish,Vector3(side*(w/2-0.061),h/2,0.071),Vector3(0.125,h,0.061))

func _row_sash(x: float,sill: float,w: float,h: float,accent: bool) -> void:
	var y := sill+h/2
	box("iron",Vector3(x,y,0.079),Vector3(w+0.14,h+0.16,0.066))
	for j in 2:
		box("paint:#516372" if j else "paint:#394952",
			Vector3(x,sill+(0.25+0.5*j)*h,0.116-j*0.018),Vector3(w,h*0.5,0.039))
	for side: float in [-1,1]:
		box(IVORY,Vector3(x+side*(w/2+0.05),y,0.14),Vector3(0.113,h+0.18,0.14))
	box(IVORY,Vector3(x,y,0.155),Vector3(w,0.054,0.057))
	box(IVORY,Vector3(x,sill-0.055,0.154),Vector3(w+0.3,0.111,0.24))
	box(IVORY,Vector3(x,sill+h+0.067,0.139),Vector3(w+0.23,0.134,0.16))
	if accent:
		box(OXBLOOD,Vector3(x,sill+h+0.128,0.22),Vector3(w+0.25,0.043,0.065))
		box(IVORY,Vector3(x,sill+h+0.186,0.134),Vector3(w+0.35,0.078,0.25))

func _corner_bay(w: float,h: float,finish: String) -> void:
	var wall := frame
	# Both angled returns and the centre face have independent jambs.
	var profile := [Vector3(-0.46,0,0),Vector3(0.66,0,1.16),
		Vector3(2.49,0,1.16),Vector3(w/2-0.09,0,0)]
	for k in 3:
		var a: Vector3 = profile[k]
		var b: Vector3 = profile[k+1]
		var axis := (b-a).normalized()
		var width := a.distance_to(b)
		frame = wall*Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),(a+b)/2)
		skin(width+0.025,-0.53,h,finish)
		_clapboard(width,h,finish)
		for y in [1.12,5.37]:
			_row_sash(0,y,1.02 if k==1 else 0.91,2.56,false)
		band(width+0.09,4.11,IVORY,0.13,0.27)
		_panel_crown(width,h,2,false)
		var up := Vector3.UP*h
		frame = wall
		face([up,a+up,b+up],SEAM)
	var left := -w*0.5
	var door := (left-0.46)/2
	frame = wall.translated_local(Vector3(door,0,0))
	_panel_crown(-0.46-left,h,3,false)
	_row_sash(0,5.37,1.05,2.56,false)
	_entry(0,0.71,true)
	_porch(-1.64,1.64,0.71,3.97,1.93,0,1,false)
	for side: float in [-1,1]:
		var x := side*1.51
		box(SEAM,Vector3(x,1.64,1.02),Vector3(0.084,0.081,1.87))
		for j in 13:
			box(IVORY,Vector3(x,1.21,0.19+j*0.135),Vector3(0.048,0.84,0.052))
		box(SEAM,Vector3(side*1.04,1.64,1.93),Vector3(0.94,0.081,0.085))
		for j in 6:
			box(IVORY,Vector3(side*(0.67+0.14*j),1.21,1.93),Vector3(0.046,0.86,0.052))
	frame = wall

func _panel_crown(w: float,h: float,n: int,ornate: bool) -> void:
	band(w,h-0.47,IVORY,0.89,0.22)
	band(w+0.12,h,IVORY,0.125,0.43)
	band(w+0.06,h-0.16,IVORY,0.1,0.34)
	band(w,h-0.86,IVORY,0.081,0.305)
	if ornate:
		for y in [h-0.25,h-0.41,h-0.73]:
			band(w,y,OXBLOOD,0.051,0.232)
	for k in n:
		var x := w*((k+0.5)/n-0.5)
		box(IVORY,Vector3(x-w/n/2+0.05,h-0.5,0.158),Vector3(0.11,0.68,0.162))
		if ornate:
			var p := Vector3(x,h-0.574,0.246)
			for side: float in [-1,1]:
				for rise: float in [-1,1]:
					detail_rod(p+Vector3.RIGHT*side*w/n*0.33,p+Vector3.UP*rise*0.101,OXBLOOD,0.031)

func _row_front(i: int,w: float,h: float) -> void:
	var pair := i!=7
	var deck := 0.76
	var level := (h-deck-0.83)*0.5
	var entry := 2 if i==5 else 0
	_panel_crown(w,h,5 if pair else 6,pair)
	for j in 3:
		var x := w*((j+0.5)/3-0.5)
		_row_sash(x,deck+level+0.44,0.88,level*0.61,pair)
		if j==entry:
			_entry(x,deck,false)
		else:
			_row_sash(x,deck+0.36,0.88,level*0.63,false)
	_porch(-w/2,w/2,deck,deck+maxf(2.97,level*0.89),1.76,w*((entry+0.5)/3-0.5),3,pair)


func _entry(x: float,y: float,pale: bool) -> void:
	var w := 1.42 if pale else 1.04
	var door := IVORY if pale else "paint:#50332e"
	box("iron",Vector3(x,y+1.41,0.09),Vector3(w,2.81,0.095))
	for side: float in [-1,1]:
		var dx := x+side*w/4
		box(door,Vector3(dx,y+1.16,0.138),Vector3(w/2-0.019,2.32,0.083))
		box(IVORY,Vector3(x+side*(w/2+0.054),y+1.41,0.151),Vector3(0.103,2.83,0.158))
		for row in 2:
			var py := y+(0.39 if row==0 else 1.52)
			var ph := 0.52 if row==0 else 1.32
			box(SHADE if pale else "glass",Vector3(dx,py,0.183),Vector3(w*0.32,ph,0.025))
			if pale: box(IVORY,Vector3(dx,py,0.202),Vector3(w*0.32-0.055,ph-0.054,0.025))
	box(IVORY,Vector3(x,y+2.36,0.149),Vector3(w,0.076,0.12))
	box(IVORY,Vector3(x,y+2.81,0.149),Vector3(w+0.27,0.13,0.18))
	box("iron",Vector3(x+0.094,y+1.12,0.222),Vector3(0.071,0.19,0.07))
	if pale:
		box(SEAM,Vector3(x+1.06,y+1.46,0.184),Vector3(0.39,0.215,0.2))
		box("iron",Vector3(x+1.06,y+2.01,0.2),Vector3(0.2,0.32,0.23))
		box("lamp_glass",Vector3(x+1.06,y+2,0.268),Vector3(0.154,0.22,0.153))

func _porch(l: float,r: float,y: float,top: float,d: float,entry: float,n: int,red: bool) -> void:
	var mid := (l+r)/2
	var w := r-l
	box(BASEMENT,Vector3(mid,y/2-0.23,d/2),Vector3(w,y+0.45,d))
	box("roof_trim",Vector3(mid,y,d/2),Vector3(w+0.096,0.13,d+0.085))
	for j in 5:
		var h := y*(5-j)/5
		box("roof_trim",Vector3(entry,h/2-0.17,d+0.139+0.284*j),Vector3(1.25,h+0.34,0.298))
	# Standing seams follow the hip slopes down to the three fascia boards.
	var a := Vector3(l-0.095,top,d+0.17)
	var b := Vector3(r+0.095,top,d+0.17)
	var c := Vector3(l-0.095,top,0)
	var e := Vector3(r+0.095,top,0)
	var u := Vector3(l+0.97,top+0.61,0)
	var v := Vector3(r-0.97,top+0.61,0)
	for tri in [[a,b,u],[b,v,u],[a,c,u],[b,e,v]]:
		face(tri,SEAM)
	for j in 10:
		var t := j/9.0
		detail_rod(a.lerp(b,t),u.lerp(v,t),"iron",0.032)
	box(IVORY,Vector3(mid,top-0.077,d/2),Vector3(w+0.2,0.18,d+0.33))
	var pitch := (w-0.26)/n
	for j in range(n+1):
		var x := l+0.13+j*pitch
		for item in [[y,0.21,0.27],[y+0.21,0.155,top-y-0.51],[top-0.31,0.245,0.19]]:
			box(IVORY,Vector3(x,item[0]+item[2]/2,d),Vector3(item[1],item[2],item[1]))
		if red:
			for h in [y+1.32,top-0.72]:
				box(OXBLOOD,Vector3(x,h,d),Vector3(0.2,0.097,0.2))
		for side: float in [-1,1]:
			if (side<0 and j==0) or (side>0 and j==n): continue
			detail_rod(Vector3(x,top-0.91,d),Vector3(x+side*0.49,top-0.26,d),IVORY,0.077)
		if j==n: continue
		var center := x+pitch*0.5
		if red:
			box(OXBLOOD,Vector3(center,top-0.287,d),Vector3(pitch,0.26,0.098))
			box(IVORY,Vector3(center,top-0.433,d),Vector3(pitch,0.055,0.133))
			for k in 7:
				box(IVORY,Vector3(center+pitch*(k-3)/10,top-0.286,d+0.059),Vector3(0.036,0.234,0.062))
		else:
			for k in 14:
				box(IVORY,Vector3(x+pitch*k/14,top-0.19,d+0.065),Vector3(0.056,0.16,0.085))
		if absf(center-entry)<pitch*0.5: continue
		for h in [y+0.21,y+0.94]:
			box(IVORY if red else SEAM,Vector3(center,h,d),Vector3(pitch,0.072,0.113))
		var count := int(pitch/0.135)
		for k in range(1,count):
			box(IVORY,Vector3(x+pitch*k/count,y+0.57,d),Vector3(0.05,0.72,0.05))

func _picketwork() -> void:
	# The fence runs inside the walk. Interrupt both rails at each stair.
	var corners := [Vector3(142.13,37.57,-337),Vector3(141.93,37.43,-353.28),
		Vector3(147.79,37.49,-353.5),Vector3(149.13,37.54,-353.55),
		Vector3(151.76,37.55,-353.66),Vector3(153.15,37.57,-353.71),
		Vector3(160.02,37.65,-353.97),Vector3(161.46,37.68,-354.02),
		Vector3(167.51,37.78,-354.27)]
	for j in [0,1,3,5,7]:
		var start: Vector3 = corners[j]
		var end: Vector3 = corners[j+1]
		var axis := (end-start).normalized()
		var normal := axis.cross(Vector3.UP).normalized()
		var length := start.distance_to(end)
		frame = Transform3D(Basis(axis,normal.cross(axis),normal),start)
		for y in [0.19,0.86]:
			box(IVORY,Vector3(length/2,y,0),Vector3(length,0.066,0.067))
		var bays := ceili(length/2.25)
		var count := ceili(length/bays/0.152)
		for k in range(bays+1):
			var x := length*k/bays
			box(IVORY,Vector3(x,0.46,0),Vector3(0.125,1.51,0.125))
			box(IVORY,Vector3(x,1.22,0),Vector3(0.164,0.06,0.164))
			if k==bays: break
			for m in range(1,count):
				var p := Vector3(x+length*m/(count*bays),1.026,0)
				box(IVORY,p-Vector3.UP*0.49,Vector3(0.077,0.98,0.044))
				box(IVORY,p,Vector3(0.055,0.055,0.044),PI/4)
	frame = Transform3D.IDENTITY


func _row_shrub(p: Vector3,r: float) -> void:
	for j in 8:
		var a := j*TAU/8
		var b := (j+1)*TAU/8
		var u := Vector3(cos(a),0,sin(a))*r
		var v := Vector3(cos(b),0,sin(b))*r
		var m := p+u+Vector3.UP*r*(0.9+0.18*sin(3.0*j))
		var n := p+v+Vector3.UP*r*(0.9+0.18*sin(3.0*((j+1)%8)))
		var top := p+Vector3.UP*1.82*r
		var green := "paint:#41532d" if j%3 else "paint:#57653d"
		face([p+u*0.57,m,n],green)
		face([p+u*0.57,p+v*0.57,n],"paint:#364728")
		face([m,n,top],green)
