extends "res://tools/richmond_street_details.gd"
## Grace crossing. Ordered wall endpoints from the GIS profiles, local XZ.
## Reference log and estimates in docs/North_27_Grace.md.
const RED := "deep_red_brick"
const WHITE := "trim"
const STONE := "stone"
const HOUSES := [
	[2620,51.13,60.832,Vector2(314.769,189.258),Vector2(320.738,194.064),
		Vector2(329.115,183.664),Vector2(326.819,181.817),Vector2(332.2,175.137)],
	[2700,50.90,60.481,Vector2(336.987,205.619),Vector2(343.577,211.074),
		Vector2(353.598,185.548)],
	[2701,50.37,60.211,Vector2(320.881,236.996),Vector2(315.472,232.749),
		Vector2(307.599,242.795),Vector2(309.29,244.127),Vector2(303.163,251.942)],
	[2617,50.79,60.761,Vector2(301.864,215.82),Vector2(296.689,211.778),
		Vector2(291.286,229.273)]
]

func build() -> Node3D:
	root = Node3D.new()
	root.name = "GraceCrossing"
	# Grey shingle courses visible in 1129902732341270.
	material("cone_shingle_clay").albedo_color = Color("746f68")
	material("cone_shingle_joint").albedo_color = Color("454644")
	material("cone_shingle_faded").albedo_color = Color("898379")
	material("cone_shingle_warm").albedo_color = Color("79766f")
	for lot in HOUSES:
		var number: int = lot[0]
		var grade: float = lot[1]
		var h: float = lot[2]-grade
		var finish := "broad_bay_brick" if number == 2700 else RED
		var w := _wall(lot[3],lot[4],grade,h,finish)
		_frontage(number,w,h,finish)
		if number == 2700: _corner_garden(w,h,finish)
		# Follow the actual rear setbacks without adding speculative openings.
		var right := number in [2620,2701]
		var last: Vector2 = lot[4] if right else lot[3]
		for j in range(5,lot.size()):
			var end: Vector2 = lot[j]
			var length := _wall(last if right else end,end if right else last,grade,h,finish)
			if j == 5:
				_return_wall(number,length,h,finish)
			last = end
	for key: String in boxes:
		bake_boxes(key,boxes[key])
	bake_triangles(triangles,false)
	bake_triangles(flat_triangles,true)
	return root

func _wall(a: Vector2,b: Vector2,grade: float,h: float,finish: String) -> float:
	var axis := Vector3(b.x-a.x,0,b.y-a.y).normalized()
	var center := (a+b)*0.5
	frame = Transform3D(Basis(axis,Vector3.UP,axis.cross(Vector3.UP)),Vector3(center.x,grade,center.y))
	var width := a.distance_to(b)
	skin(width,-1.46,h,finish)
	return width

func _return_wall(number: int,w: float,h: float,finish: String) -> void:
	if number == 2620:
		for y in [1.73,5.82]:
			_sash(-w*0.23,y,2.24,0.88,true,false)
		for i in 2:
			box(finish,Vector3(0,h+0.13+i*0.25,0),Vector3(w*(0.84-i*0.39),0.27,0.33))
	elif number == 2700:
		# Short continuation of the slate roof behind the turret.
		box("turret_slate",Vector3(w/2-3.55,h-0.81,0.06),Vector3(7.1,1.64,0.065))
	elif number == 2701:
		for x: float in [-w*0.24,w*0.18]:
			box(finish,Vector3(x,h+0.42,-0.33),Vector3(0.91,0.92,0.76))
			box("coping",Vector3(x,h+0.88,-0.33),Vector3(1.02,0.15,0.88))

func _sash(x: float,y: float,height: float,width: float,arched: bool,shutters: bool) -> void:
	pane(x,y,height,width,WHITE,false,arched,shutters,"sash_reflection_low",-0.02,true)
	box(STONE,Vector3(x,y-0.07,0.12),Vector3(width+0.21,0.12,0.21))
	if arched:
		for j in 8:
			var a := PI*j/8.0
			var b := PI*(j+1)/8.0
			var pivot := Vector3(x,y+height,0.19)
			bar(pivot+Vector3(cos(a)*width*0.68,sin(a)*0.29,0),
				pivot+Vector3(cos(b)*width*0.68,sin(b)*0.29,0),STONE,0.135,0.21)
	else:
		box(STONE,Vector3(x,y+height+0.09,0.12),Vector3(width+0.24,0.16,0.21))

func _frontage(number: int,w: float,h: float,finish: String) -> void:
	var turret := number == 2700
	var door := -w*0.315 if number == 2701 else w*0.315
	var deck := 0.67 if number == 2620 else 0.88
	if turret:
		storefront_bay(w,0,h,finish,{
			"center":0.266,"width":0.46,"depth_m":1.04,"bottom":0.0,
			"eave":7.96/h,"front_width_fraction":0.40,"front_eave_offset_m":0.0,
			"window_sill":5.18/h,"window_height":2.03/h,"front_sash_fraction":0.66,
			"lower_window":[1.34/h,2.41/h],"both_returns":true,
			"cornice":"#b9ac99","cone_rise_m":2.87
		})
		for x in [1.36,2.28]:
			_sash(x,5.18,2.03,0.76,false,false)
		_sash(0.78,1.34,2.41,0.79,false,false)
		shingle_slope(Vector3(-w/2,7.94,0.38),Vector3(w/2,7.94,0.38),
			Vector3(-w/2,h+0.07,0.065),Vector3(w/2,h+0.07,0.065),true)
		band(w,7.96,STONE,0.18,0.41)
	else:
		for x: float in [-w*0.315,0.0,w*0.315]:
			_sash(x,5.40,2.27,1.02,number == 2620,number == 2617)
			if absf(x-door)>0.1:
				_sash(x,deck+0.25,2.68,1.04,false,false)
		for y in [h-0.65,h-0.26,h-0.08]:
			band(w,y,WHITE,0.14,0.51 if y>h-0.3 else 0.28)
		for i in 17:
			box(STONE,Vector3(w*(i-8)/17.0,h-0.43,0.19),Vector3(0.13,0.34,0.27))
	box(WHITE,Vector3(door,deck+1.56,0.09),Vector3(1.40,3.12,0.18))
	box("wood_joint",Vector3(door,deck+1.3,0.21),Vector3(1.19,2.60,0.09))
	box("dark_store_glass",Vector3(door,deck+2.86,0.21),Vector3(1.19,0.35,0.08))
	for side in [-0.27,0.27]:
		box("shutter",Vector3(door+side,deck+1.74,0.277),Vector3(0.44,1.36,0.04))
	var depth := 2.03 if turret else 1.69
	profile_porch(w,0,{
		"porch_span":[0.01,0.99],"porch_depth_m":depth,"porch_eave_m":4.15,
		"deck_rise_m":deck,"standing_seam_porch":true,"built_up_porch":true,
		"porch_posts":[0.04,0.08,0.59,0.63,0.92,0.96] if turret else [0.035,0.34,0.66,0.965],
		"turned_porch_posts":number == 2620,"entry_steps":door/w+0.5,"entry_width_m":1.65,
		"rail_span":[0.34,0.97] if door<0 else [0.03,0.65],"stair_rails":true
	})
	# One simple collider for the raised deck, independent of the posts.
	var body := StaticBody3D.new()
	body.transform = frame*Transform3D(Basis.IDENTITY,Vector3(0,deck/2-0.2,depth/2))
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(w*0.98,deck+0.4,depth)
	col.shape = shape
	body.add_child(col)
	own(body)

# Mapillary 1129902732341270 and 1288663488864019, mhpob, 2025-09-01.
# Keep the gate aligned with the right-hand entry and the stair approach clear.
func _corner_garden(w: float,h: float,brick: String) -> void:
	var left := -w*.5
	var gate := w*.315-1.08
	var depth := 4.57
	for side in [false,true]:
		var length := depth if side else gate-left
		var count := ceili(length/.156)
		for i in count+1:
			var at := length*i/count
			var x := left if side else left+at
			var z := at if side else depth
			var major := i%10 == 0 or i==count
			var gauge := .048 if major else .022
			box("iron",Vector3(x,.42,z),Vector3(gauge,1.06 if major else .98,gauge))
			if major: box("iron",Vector3(x,.97,z),Vector3(.081,.09,.081))
		for y in [.14,.74]:
			box("iron",Vector3(left if side else left+length/2,y,depth/2 if side else depth),
				Vector3(.04,.045,length) if side else Vector3(length,.045,.04))
	for i in 8:
		preload("res://tools/libby_planting.gd").mound(self,Vector3(left+.53+i*.61,.42,3.31+.22*sin(i)),
			Vector3(.64,.56+.15*cos(i*2.),.57),"paint:#486131" if i%3 else "paint:#73823d")
	box(brick,Vector3(w*.45,h+.22,-1.38),Vector3(.52,2.36,.74))
	box("coping",Vector3(w*.45,h+1.4,-1.38),Vector3(.61,.12,.82))
