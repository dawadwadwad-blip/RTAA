extends Node3D
## SUAV, the Pilot's small cab-over. Dimensions are metres, nose is local +Z.
## Batch the painted parts into one mesh per moving assembly.

const GOLD := "e7a332"
const EDGE := "ffc359"
const CREAM := "f4ebd2"
const INK := "203743"
const RUBBER := "20232a"
const STEEL := "91999a"
const DARK := "454e53"
const RED := "ae2420"
const RADIUS := .327
const REN := preload("res://assets/ren/ren.glb")

var pivots: Array[Node3D] = []
var wheels: Array[MeshInstance3D] = []
var driver: Node3D
var front_badge: Label3D
var tailgate: Label3D
var named := false
var stop_lens := StandardMaterial3D.new()
var reverse_lens := StandardMaterial3D.new()
var headlight_lens := StandardMaterial3D.new()
var headlight_beam: SpotLight3D
var headlight_intensity := 0.0
var paint := StandardMaterial3D.new()
var batch := SurfaceTool.new()
var cube := BoxMesh.new()
var rounded := BoxMesh.new()


func _ready() -> void:
	paint.vertex_color_use_as_albedo = true
	paint.roughness = .55
	rounded.subdivide_width = 2
	rounded.subdivide_height = 2
	rounded.subdivide_depth = 2
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cab()
	_bed()
	_running_gear()
	_finish(self, "Coachwork")
	_wheels()
	_seat()


func _finish(parent: Node3D, title: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = title
	batch.set_material(paint)
	batch.index()
	part.mesh = batch.commit()
	parent.add_child(part)
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	return part


func _shape(mesh: PrimitiveMesh, color: String, pos: Vector3, size: Vector3, angles: Vector3, bevel := 0.0) -> void:
	var a := mesh.get_mesh_arrays()
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var basis := Basis.from_euler(angles)
	var inner := size * .5 - Vector3.ONE * bevel
	var tint := Color(color)
	for i: int in a[Mesh.ARRAY_INDEX]:
		var p := points[i] * size
		var normal := normals[i]
		if bevel > 0:
			var edge := points[i].sign() * inner
			var outward := (points[i].abs() * 2.0 - Vector3.ONE / 3.0).max(Vector3.ZERO)
			normal = (outward * points[i].sign()).normalized()
			p = edge + normal * bevel
		batch.set_normal(basis * normal)
		batch.set_color(tint)
		batch.add_vertex(pos + basis * p)


func _box(color: String, x: float, y: float, z: float, w: float, h: float, d: float, radius := 0.0, tilt := 0.0) -> void:
	_shape(rounded if radius > 0 else cube, color, Vector3(x,y,z), Vector3(w,h,d), Vector3(tilt,0,0), radius)


func _disc(color: String, pos: Vector3, radius: float, width: float, axis := Vector3(0,0,PI/2)) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 24
	mesh.height = width
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	_shape(mesh,color,pos,Vector3.ONE,axis)


func _letter(text: String, at: Vector3, yaw: float, height: float, color: String) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = height / 48.0
	label.modulate = Color(color)
	label.outline_size = 0
	label.position = at
	label.rotation.y = yaw
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)
	return label


func _pane(pos: Vector3, size: Vector3, mat: StandardMaterial3D, tilt := 0.0) -> void:
	var part := MeshInstance3D.new()
	part.mesh = cube
	part.scale = size
	part.position = pos
	part.rotation.x = tilt
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)


func _cab() -> void:
	_box(GOLD,0,.946,1.01,1.63,.56,1.59,.085)
	_box(GOLD,0,.638,1.635,1.59,.28,.32,.055)
	_box(CREAM,0,1.875,.87,1.648,.115,1.385,.055)
	_box(CREAM,0,1.919,.88,1.51,.082,1.18,.04)
	_box(INK,0,1.813,.86,1.595,.037,1.324,.018)
	_box(GOLD,0,1.286,.258,1.59,.25,.098,.042)
	_box(RUBBER,0,1.4,.25,1.405,.047,.067,.02)
	_box(DARK,0,1.165,1.51,1.53,.16,.42,.045)
	_box(RUBBER,0,1.219,1.714,1.532,.056,.065,.025)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color("53839955")
	glass.roughness = .22
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pane(Vector3(0,1.515,1.616),Vector3(1.49,.627,.009),glass,-.355)
	_pane(Vector3(0,1.61,.255),Vector3(1.414,.408,.01),glass)
	# Windscreen wipers, grille, slim bumper and recessed lamps.
	for x: float in [-.42,.23]:
		_shape(cube,RUBBER,Vector3(x,1.29,1.717),Vector3(.525,.019,.019),Vector3(0,0,.095))
		_shape(cube,DARK,Vector3(x+.105,1.26,1.735),Vector3(.29,.017,.02),Vector3(0,0,-.19))
	_box(INK,0,.883,1.8,1.543,.287,.05,.024)
	for i in 4:
		_box(DARK,0,.798+i*.054,1.831,.81,.018,.02)
	_box(STEEL,0,.889,1.85,.155,.076,.022,.01)
	_box(INK,0,.889,1.863,.125,.049,.012)
	_box(DARK,0,.526,1.803,1.687,.211,.147,.052)
	_box(RUBBER,0,.531,1.875,1.07,.133,.021)
	_box(CREAM,0,.537,1.894,.44,.129,.018)
	_letter("PILOT  01",Vector3(0,.54,1.906),0,.059,INK)
	front_badge = _letter("Pilot",Vector3(-.53,1.122,1.81),0,.073,INK)
	for s: float in [-1,1]:
		_box(CREAM,s*.749,1.521,1.608,.079,.705,.09,.036,-.355)
		_box(CREAM,s*.744,1.515,.307,.125,.654,.181,.049)
		_box(RUBBER,s*.766,1.527,.435,.058,.592,.055)
		_box(INK,s*.792,1.214,.984,.047,.049,1.396)
		_pane(Vector3(s*.77,1.516,.961),Vector3(.009,.566,1.065),glass)
		var vent := MeshInstance3D.new()
		var triangle := SurfaceTool.new()
		triangle.begin(Mesh.PRIMITIVE_TRIANGLES)
		for point in [Vector3(.77*s,1.23,1.47),Vector3(.77*s,1.803,1.47),Vector3(.77*s,1.23,1.685)]:
			triangle.add_vertex(point)
		triangle.generate_normals()
		vent.mesh = triangle.commit()
		vent.material_override = glass
		vent.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(vent)
		_box(RUBBER,s*.771,1.52,1.47,.036,.579,.036)
		_box(INK,s*.812,.944,.92,.021,.47,1.195,.01)
		_box(GOLD,s*.824,.947,.92,.022,.452,1.175,.01)
		_box(INK,s*.84,1.077,.922,.011,.078,1.166)
		_box(CREAM,s*.84,1.139,.922,.011,.024,1.166)
		_box(DARK,s*.85,1.077,.485,.035,.046,.17,.015)
		_letter("RVA    /    01",Vector3(s*.84,.9,.91),s*PI/2,.082,INK)
		_box(DARK,s*.863,1.309,1.457,.343,.041,.045,.016)
		_box(RUBBER,s*.983,1.427,1.45,.13,.237,.094,.041)
		_box(STEEL,s*.983,1.427,1.4,.105,.199,.012)
		_box(CREAM,s*.563,.893,1.836,.236,.178,.043,.02)
		_box("ff831e",s*.732,.894,1.82,.08,.163,.052,.02)
		_pane(Vector3(s*.563,.893,1.859),Vector3(.21,.152,.012),headlight_lens)
		_box(INK,s*.398,1.24,.575,.531,.55,.151,.069,-.12)
		_box(DARK,s*.398,1.565,.532,.305,.192,.128,.055)
		_box(INK,s*.398,.978,.825,.54,.123,.577,.05)
	_setup_headlights()
	var rim := TorusMesh.new()
	rim.inner_radius = .157
	rim.outer_radius = .184
	_shape(rim,RUBBER,Vector3(.39,1.282,1.207),Vector3.ONE,Vector3(1.05,0,0))
	_box(DARK,.39,1.282,1.207,.34,.054,.054,.021)


func _bed() -> void:
	_box(GOLD,0,.72,-.84,1.637,.119,2.025,.029)
	_box("797a70",0,.78,-.84,1.548,.019,1.945)
	for i in range(-6,7):
		_box(STEEL,i*.113,.799,-.84,.04,.022,1.88,.009)
	_box(GOLD,0,.94,.121,1.625,.352,.062,.02)
	_box(GOLD,0,.944,-1.824,1.612,.351,.078,.029)
	_box(EDGE,0,1.122,-1.824,1.625,.035,.086,.013)
	_box(INK,0,.968,-1.867,1.49,.154,.012)
	tailgate = _letter("P  I  L  O  T",Vector3(0,.966,-1.876),PI,.098,CREAM)
	_box(DARK,0,.43,-1.814,1.639,.106,.14,.035)
	_box(INK,0,.585,-1.788,.509,.207,.084,.032)
	_box(CREAM,0,.585,-1.838,.435,.136,.02)
	_letter("PILOT  01",Vector3(0,.584,-1.852),PI,.059,INK)
	_box(INK,0,1.768,.123,1.535,.048,.05,.019)
	for i in range(-2,3):
		_box(DARK,i*.246,1.433,.125,.024,.647,.027)
	stop_lens.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stop_lens.albedo_color = Color(RED)
	stop_lens.emission = Color("ed0902")
	stop_lens.emission_energy_multiplier = .85
	reverse_lens.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	reverse_lens.albedo_color = Color("958f82")
	reverse_lens.emission = Color("fff5df")
	_pane(Vector3(0,1.774,.087),Vector3(.337,.047,.032),stop_lens)
	for s: float in [-1,1]:
		_box(INK,s*.744,1.421,.122,.047,.719,.051,.018)
		_box(GOLD,s*.792,.941,-.84,.068,.356,1.96,.024)
		_box(EDGE,s*.792,1.122,-.84,.081,.035,1.956,.013)
		_box("b97820",s*.828,.916,-.844,.012,.051,1.823)
		_box(CREAM,s*.828,1.043,-.844,.013,.026,1.823)
		for z: float in [-1.7,-.88,.016]:
			_box(DARK,s*.84,.764,z,.04,.086,.107,.014)
			_box(STEEL,s*.846,.766,z,.04,.029,.155)
		_box(DARK,s*.695,1.031,-1.883,.079,.177,.036,.016)
		_box(STEEL,s*.695,1.074,-1.91,.045,.088,.024)
		_box(DARK,s*.533,.763,-1.871,.192,.08,.047,.015)
		_box(STEEL,s*.533,.749,-1.899,.24,.036,.023)
		_box(RUBBER,s*.564,.592,-1.798,.415,.166,.102,.036)
		_pane(Vector3(s*.557,.592,-1.857),Vector3(.159,.118,.024),stop_lens)
		_pane(Vector3(s*.424,.592,-1.857),Vector3(.084,.118,.024),reverse_lens)
		_box("ee761a",s*.696,.592,-1.854,.1,.117,.025,.01)


func _running_gear() -> void:
	_box(RUBBER,0,.488,0,1.203,.241,3.433,.054)
	_box(DARK,0,.462,-.13,1.501,.367,.801,.047)
	_box(INK,0,.651,.543,1.583,.202,.62,.044)
	for z: float in [-1.205,1.232]:
		_disc(RUBBER,Vector3(0,RADIUS,z),.075,1.403)
		for s: float in [-1,1]:
			_box(RUBBER,s*.681,.323,z-.386,.235,.381,.034)
			for i in 14:
				var angle := (i+.5)*PI/14
				var center := Vector3(.731*s,RADIUS+.373*sin(angle),z+.373*cos(angle))
				_shape(cube,DARK,center,Vector3(.216,.041,.091),Vector3(-angle-PI/2,0,0))


func _wheels() -> void:
	for s: float in [-1,1]:
		_disc(RUBBER,Vector3.ZERO,RADIUS,.184)
		_disc("303136",Vector3(.091*s,0,0),.289,.025)
		_disc(STEEL,Vector3(.103*s,0,0),.204,.024)
		_disc(CREAM,Vector3(.114*s,0,0),.174,.018)
		_disc(DARK,Vector3(.125*s,0,0),.065,.034)
		_disc(STEEL,Vector3(.144*s,0,0),.037,.013)
		for i in 8:
			var a := i*TAU/8
			_disc(DARK,Vector3(.125*s,.134*sin(a),.134*cos(a)),.027,.01)
			if i%2 == 0:
				_disc(INK,Vector3(.126*s,.082*sin(a),.082*cos(a)),.013,.019)
		for z: float in [-1.205,1.232]:
			var pivot := Node3D.new()
			add_child(pivot)
			pivot.position = Vector3(s*.701,RADIUS,z)
			if z > 0:
				pivots.append(pivot)
			var wheel: MeshInstance3D
			if z < 0:
				wheel = _finish(pivot,"Wheel")
			else:
				wheel = wheels.back().duplicate() as MeshInstance3D
				pivot.add_child(wheel)
			wheels.append(wheel)


func _seat() -> void:
	driver = REN.instantiate()
	add_child(driver)
	driver.position = Vector3(.39,.075,.813)
	driver.find_child("Clipboard",true,false).hide()
	for suffix in ["L","R"]:
		var thigh := driver.find_child("Thigh"+suffix,true,false) as Node3D
		thigh.rotation.x = -PI/2
		driver.find_child("Shin"+suffix,true,false).rotation.x = PI/2
		var arm := driver.find_child("Sleeve"+suffix,true,false) as Node3D
		arm.rotation_degrees = Vector3(-33,0,-20 if suffix=="L" else 20)
		driver.find_child("Forearm"+suffix,true,false).rotation_degrees.x = -74


func set_named(after_birdie: bool) -> void:
	if named == after_birdie:
		return
	named = after_birdie
	front_badge.text = "SUAV" if named else "Pilot"
	tailgate.text = "S  U  A  V" if named else "P  I  L  O  T"


func set_occupied(occupied: bool) -> void:
	driver.visible = occupied
	update_motion(0,0,false,false)


func update_motion(distance: float, steering: float, braking: bool, reversing: bool) -> void:
	for pivot in pivots:
		pivot.rotation.y = -.46 * steering
	for wheel in wheels:
		wheel.rotation.x = wrapf(wheel.rotation.x + distance/RADIUS,-PI,PI)
	if braking != stop_lens.emission_enabled:
		stop_lens.albedo_color = Color("ff2818") if braking else Color(RED)
		stop_lens.emission_enabled = braking
	if reversing != reverse_lens.emission_enabled:
		reverse_lens.albedo_color = Color.WHITE if reversing else Color("958f82")
		reverse_lens.emission_enabled = reversing


func _setup_headlights() -> void:
	headlight_lens.albedo_color = Color(CREAM)
	headlight_lens.roughness = 0.25
	headlight_lens.emission = Color("fff1cf")
	headlight_lens.emission_enabled = false
	headlight_lens.emission_energy_multiplier = 0.0
	if headlight_beam == null:
		headlight_beam = SpotLight3D.new()
		headlight_beam.name = "HeadlightBeam"
		# Nose is local +Z; SpotLight3D shines along local -Z.
		headlight_beam.position = Vector3(0.0, 0.90, 1.92)
		headlight_beam.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
		headlight_beam.light_color = Color("fff0cf")
		headlight_beam.light_energy = 0.0
		headlight_beam.spot_range = 48.0
		headlight_beam.spot_angle = 48.0
		headlight_beam.spot_attenuation = 1.05
		headlight_beam.shadow_enabled = false
		headlight_beam.visible = false
		add_child(headlight_beam)


func set_headlight_intensity(intensity: float) -> void:
	var clamped := clampf(intensity, 0.0, 1.0)
	headlight_intensity = clamped
	var active := clamped > 0.05
	headlight_lens.emission_enabled = active
	headlight_lens.emission_energy_multiplier = 3.6 * clamped if active else 0.0
	headlight_lens.albedo_color = Color("fff9e6") if active else Color(CREAM)
	if headlight_beam != null:
		headlight_beam.visible = active
		headlight_beam.light_energy = 5.0 * clamped if active else 0.0
