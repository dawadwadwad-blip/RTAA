extends "res://tools/richmond_street_details.gd"
## Original kit geometry only. See docs/Broad_Terrace.md for reference mapping.
const CELL := "buildings_rva_church_hill_ep000_nm001.scn"
const PRIOR := ["facade_751156502.scn", "facade_751156426.scn"]
# Street-facing edge endpoints in local XZ, grade, shell ridge, and roof treatment.
const HOUSES := [
	[2601, Vector2(323.2379,72.4812), Vector2(318.6617,68.8657), 50.57, 59.993, true],
	[2603, Vector2(328.8199,76.8778), Vector2(323.2379,72.4812), 50.58, 60.065, false],
	[2605, Vector2(333.8731,80.8609), Vector2(328.8199,76.8778), 50.535, 60.029, false],
	[2607, Vector2(338.3455,84.3849), Vector2(333.8731,80.8609), 50.525, 60.128, true],
]
const BRICK := "broad_bay_brick"
const COPPER := "turret_copper"
const EDGE := "turret_copper_edge"
const SLATE := "turret_slate"

static func install(stream: Node) -> void:
	var apply := func(path: String, layer: Node3D):
		if path.get_file() in PRIOR:
			layer.visible = false
		elif path.get_file() == CELL and not layer.has_node("BroadTerrace"):
			var row := new().build_row()
			layer.add_child(row)
			row.global_transform = Transform3D.IDENTITY
	stream.cell_ready.connect(apply)
	for path: String in stream.loaded_paths():
		apply.call(path, stream.resident_layer(path))

func build_row() -> Node3D:
	root = Node3D.new()
	root.name = "BroadTerrace"
	for house in HOUSES:
		_front(house)
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	return root

func _front(house: Array) -> void:
	var a: Vector2 = house[1]
	var b: Vector2 = house[2]
	var right := Vector3(b.x-a.x,0,b.y-a.y).normalized()
	var normal := right.cross(Vector3.UP)
	var center := (a+b)*0.5
	frame = Transform3D(Basis(right,Vector3.UP,normal), Vector3(center.x,house[3],center.y))
	var width := a.distance_to(b)
	var height := float(house[4])-float(house[3])
	var spire: bool = house[5]
	var span := width-2.76
	var bay_x := 1.22
	var door_x := -width*0.5+1.24
	var depth := 0.86
	var eave := 8.03
	box(BRICK,Vector3(0,height*0.5-0.36,0.001),Vector3(width,height+0.72,0.056))
	box("deep_red_brick",Vector3(0,0.2,0.05),Vector3(width,1.04,0.10))
	# The three faces have their own window planes and sill returns.
	var bay := {
		"center":0.5+bay_x/width,"width":span/width,"depth_m":depth,
		"bottom":0.0,"eave":eave/height,"front_width_fraction":0.40,
		"front_eave_offset_m":0.12,"window_sill":5.33/height,"window_height":1.92/height,
		"cornice":"#687d70","front_sash_fraction":0.63,
		"lower_window":[1.65/height,2.26/height],"both_returns":true
	}
	if spire:
		bay.historic_turret = {"shoulder_m":0.57,"spire_m":1.67}
	else:
		bay.hood_rise_m = 1.25
	storefront_bay(width,0,height,BRICK,bay)
	if not spire:
		_mansard(width,bay_x,span,depth,eave,height)
	# A plinth follows the full bay width. Keep leaves and parked vehicles out of the profile.
	_block(Vector3(bay_x,1.65,depth*0.41),Vector3(span*0.76,3.68,depth*0.87))
	for sign_x: float in [-1.0,1.0]:
		pane(door_x+sign_x*0.412,5.34,1.92,0.69,"turret_stone",false,false,false,"sash_reflection_low",-0.035,true)
	box("turret_stone",Vector3(door_x,7.39,0.10),Vector3(1.92,0.15,0.19))
	box("turret_stone",Vector3(door_x,5.26,0.13),Vector3(1.94,0.13,0.22))
	_entry(door_x,1.04 if house[0] == 2601 else 0.99)
	if house[0] == 2601:
		# Finish the exposed corner without inferring windows behind the tree.
		box(BRICK,Vector3(width*0.5,4.19,-1.95),Vector3(0.085,8.56,4.0))
		box(COPPER,Vector3(width*0.5,8.11,-1.95),Vector3(0.26,0.28,4.08))
		box(EDGE,Vector3(width*0.5,8.28,-1.95),Vector3(0.34,0.085,4.14))
		box(SLATE,Vector3(width*0.5,8.89,-1.95),Vector3(0.08,1.16,4.02))

func _mansard(width: float,x: float,span: float,depth: float,eave: float,ridge: float) -> void:
	var edge := span*0.5
	var run := [Vector3(-width/2,eave,0.20),Vector3(x-edge,eave,0.20),
		Vector3(x-span*0.2,eave+0.12,depth+0.16),Vector3(x+span*0.2,eave+0.12,depth+0.16),
		Vector3(x+edge,eave,0.20),Vector3(width/2,eave,0.20)]
	for i in 5:
		var a: Vector3 = run[i]
		var b: Vector3 = run[i+1]
		var c := Vector3(a.x,ridge+0.17,a.z*0.72)
		var d := Vector3(b.x,ridge+0.17,b.z*0.72)
		quad(a,b,c,d,SLATE)
		var up := Vector3.UP
		quad(a-up*0.10,b-up*0.10,a+up*0.24,b+up*0.24,COPPER)
		for y in [-0.09,0.08,0.22]:
			detail_rod(a+up*y,b+up*y,EDGE,0.065)
		detail_rod(c,d,EDGE,0.09)
		turret_crest(c,d)
		quad(c,d,Vector3(c.x,c.y,-0.25),Vector3(d.x,d.y,-0.25),SLATE)

func _block(point: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = frame * Transform3D(Basis.IDENTITY,point)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	own(body)

func _entry(x: float,deck: float) -> void:
	# Small raised portico with paired lights, spindle screen and slate hood.
	var up := Vector3.UP
	box("trim",Vector3(x,deck+1.41,0.09),Vector3(1.48,2.82,0.17))
	box("street_green",Vector3(x,deck+1.17,0.19),Vector3(1.16,2.34,0.09))
	box("dark_store_glass",Vector3(x,deck+2.56,0.19),Vector3(1.15,0.32,0.07))
	for side: float in [-1.0,1.0]:
		for y in [0.46,1.56]:
			box("shutter",Vector3(x+side*0.269,deck+y,0.246),Vector3(0.43,0.62 if y<1 else 1.24,0.04))
		var px := x+side*0.90
		box("wood",Vector3(px,deck+1.54,1.50),Vector3(0.136,3.08,0.136))
		for y in [0.13,0.35,2.66,2.93]:
			box("trim",Vector3(px,deck+y,1.50),Vector3(0.213,0.13,0.213))
		bar(Vector3(px,deck+2.42,1.5),Vector3(px-side*0.47,deck+2.93,1.5),"wood",0.095,0.105)
		var top := Vector3(px,deck+0.82,1.64)
		var foot := Vector3(px,0.90,2.72)
		detail_rod(top,foot,"iron",0.052)
		detail_rod(foot,foot-up*0.89,"iron",0.055)
		for j in 6:
			var t := float(j)/6.0
			var p := top.lerp(foot,t)
			detail_rod(p,p-up*0.84,"iron",0.021)
	_block(Vector3(x,deck*0.5-0.2,0.87),Vector3(2.08,deck+0.4,1.74))
	box("stone",Vector3(x,deck-0.14,0.87),Vector3(2.08,0.28,1.74))
	box("deep_red_brick",Vector3(x,deck*0.5-0.38,0.81),Vector3(1.96,deck+0.38,1.62))
	for j in 5:
		var rise := deck*(5-j)/5.0
		_block(Vector3(x,rise*0.5-0.22,1.845+0.225*j),Vector3(1.77,rise+0.44,0.23))
		box("coping",Vector3(x,rise*0.5-0.22,1.845+0.225*j),Vector3(1.77,rise+0.44,0.23))
		box("stone",Vector3(x,rise-0.024,1.86+0.225*j),Vector3(1.82,0.052,0.25))
	for i in 4:
		box("wood_joint",Vector3(x,deck+3.04-i*0.06,1.57),Vector3(1.42-i*0.15,0.043,0.11))
	for j in 12:
		box("wood",Vector3(x-0.79+j*0.144,deck+2.95,1.50),Vector3(0.047,0.29,0.07))
	for y in [2.82,3.09,3.22]:
		box("trim",Vector3(x,deck+y,0.88),Vector3(2.19,0.096,1.76))
	var y := deck+3.26
	var a := Vector3(x-1.09,y,1.77)
	var b := Vector3(x+1.09,y,1.77)
	var c := Vector3(x-0.78,y+0.49,1.25)
	var d := Vector3(x+0.78,y+0.49,1.25)
	quad(a,b,c,d,SLATE)
	quad(a,c,Vector3(a.x,y,0),Vector3(c.x,c.y,0),SLATE)
	quad(b,Vector3(b.x,y,0),d,Vector3(d.x,d.y,0),SLATE)
	box("roof",Vector3(x,y+0.49,0.64),Vector3(1.61,0.10,1.30))
