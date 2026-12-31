extends RefCounted
## Tobacco Row sightline from the upper park. See docs/Libby_Vista.md.
const STACK := Vector2(130.45,469.06)
const TANK := Vector2(128.59,453.22)
const STEEL := "373337"
const BRICK := "884937"
const TRIM := "bda792"

static func build(park, stage: Node = null) -> void:
	# Collision stays synchronous with the cell attach; the skyline geometry is staged.
	park._block(Transform3D(Basis.IDENTITY,Vector3(STACK.x,25,STACK.y)),Vector3(4.3,14,4.3))
	var rim := PackedVector2Array([Vector2(156.5,411.3),Vector2(146.7,424.4),Vector2(191.4,460.7),
		Vector2(202.0,447.8),Vector2(182.6,431.7),Vector2(182,430),Vector2(180.6,428.3),
		Vector2(178.2,426.8),Vector2(175.9,427)])
	var hull := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for v in rim:
		points.append(Vector3(v.x,18,v.y))
		points.append(Vector3(v.x,38.7,v.y))
	hull.points = points
	var body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	hit.shape = hull
	body.add_child(hit)
	park.add_child(body)
	# Roof panels are small; keep them with the collision hull so the rim is
	# closed from the first rendered frame.
	var indices := Geometry2D.triangulate_polygon(rim)
	for i in range(0,indices.size(),3):
		var a := rim[indices[i]]
		var b := rim[indices[i+1]]
		var c := rim[indices[i+2]]
		park._panel(Vector3(a.x,38.7,a.y),Vector3(b.x,38.7,b.y),Vector3(c.x,38.7,c.y))
	var edges := [[91.36,483.72,105.84,466.13],[103.77,464.44,132.22,429.89],
		[132.22,429.89,80.09,387.34],[79.0,388.68,66.45,378.43]]
	if stage == null:
		_stack(park)
		_water_tower(park)
		for edge in edges:
			_front(park,Vector2(edge[0],edge[1]),Vector2(edge[2],edge[3]),41.45,5)
		for i in rim.size():
			_front(park,rim[i],rim[(i+1)%rim.size()],38.7,4)
		return
	stage.queue_visual(park, _stack.bind(park))
	stage.queue_visual(park, _water_tower.bind(park))
	# Visible returns of the existing 2600 E Cary cooked shell.
	for edge in edges:
		var a := Vector2(edge[0],edge[1])
		var b := Vector2(edge[2],edge[3])
		stage.queue_visual(park, _front.bind(park,a,b,41.45,5))
	# The narrow Main Street block is missing in this cell. Keep the original corner cut.
	for i in rim.size():
		stage.queue_visual(park, _front.bind(park,rim[i],rim[(i+1)%rim.size()],38.7,4))

static func _front(park,a: Vector2,b: Vector2,top: float,rows: int) -> void:
	var along := Vector3(b.x-a.x,0,b.y-a.y).normalized()
	var center := (a+b)/2
	var w := a.distance_to(b)
	park.frame = Transform3D(Basis(along,Vector3.UP,along.cross(Vector3.UP)),Vector3(center.x,top,center.y))
	park._box(Vector3(0,-12,0),Vector3(w+0.04,24,0.24),BRICK)
	park._box(Vector3(0,0.1,0),Vector3(w+0.22,0.32,0.45),TRIM)
	park._box(Vector3(0,-0.53,0.12),Vector3(w,0.22,0.14),"61362e")
	park._box(Vector3(0,-rows*3.34-2.35,0.12),Vector3(w,4.2,0.2),"a89683")
	var bays := floori(w/3.54)
	for i in bays:
		var x := w*((i+0.5)/bays-0.5)
		var glass := "485669" if i%3==1 else "39414c"
		for j in rows:
			var y := -2.35-j*3.34
			park._box(Vector3(x,y,0.17),Vector3(1.44,1.86,0.12),glass)
			park._box(Vector3(x,y-0.96,0.24),Vector3(1.63,0.15,0.22),TRIM)
			park._box(Vector3(x,y+0.15,0.24),Vector3(1.45,0.067,0.063),"95877c")
		if i%3==0:
			park._box(Vector3(x-w/bays*0.47,-8.7,0.19),Vector3(0.39,17.3,0.32),"773e32")
	park.frame = Transform3D.IDENTITY

static func _round(park,axis: Vector2,low: float,high: float,r0: float,r1: float,tint: String) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 28
	mesh.rings = 0
	mesh.bottom_radius = r0
	mesh.top_radius = r1
	mesh.height = high-low
	var center := Vector3(axis.x,(low+high)*0.5,axis.y)
	park._batch(tint).append_from(mesh,0,Transform3D(Basis.IDENTITY,center))

static func _stack(park) -> void:
	_round(park,STACK,18,82.46,3.12,1.68,"824335")
	_round(park,STACK,81.73,82.65,1.82,1.82,"583634")
	_round(park,STACK,82.65,82.69,1.48,1.48,"271f23")
	for i in 10:
		var y := 32.0+i*4.85
		var r := 3.17-0.0223*(y-18)
		_round(park,STACK,y,y+0.12,r,r,STEEL)
	var label := Label3D.new()
	label.text = "L\nU\nC\nK\nY\n\nS\nT\nR\nI\nK\nE"
	label.outline_size = 0
	label.modulate = Color("e3ceb0")
	label.font_size = 64
	label.pixel_size = 0.021
	label.position = Vector3(STACK.x+2.06,68.6,STACK.y-0.26)
	label.rotation = Vector3(-0.023,1.7,0)
	label.double_sided = false
	park.add_child(label)

static func _water_tower(park) -> void:
	_round(park,TANK,50.35,52.96,0.88,3.48,"463332")
	_round(park,TANK,52.96,58.28,3.48,3.48,"8c5942")
	_round(park,TANK,58.28,60.98,3.91,0.12,STEEL)
	for y: float in [52.94,54.55,56.23,58.16]:
		_round(park,TANK,y,y+0.14,3.55,3.55,STEEL)
	for i in 4:
		var a := Vector3.RIGHT.rotated(Vector3.UP,i*PI/2+0.41)
		var b := a.rotated(Vector3.UP,PI/2)
		var base := Vector3(TANK.x,0,TANK.y)
		park._bar(base+a*4.42+Vector3.UP*19,base+a*3.36+Vector3.UP*53,0.37,STEEL)
		for j in 3:
			var y := 20.0+j*10.3
			var r := 4.39-j*0.32
			var low := base+Vector3.UP*y
			var high := low+Vector3.UP*10.3
			park._bar(low+a*r,low+b*r,0.18,STEEL)
			park._bar(low+a*r,high+b*(r-0.32),0.11,STEEL)
			park._bar(low+b*r,high+a*(r-0.32),0.11,STEEL)
