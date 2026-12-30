extends RefCounted
## Reviewed three-bay rowhouse. The fixed footprint sets the span, detected
## upper windows set floor elevations, and the porch depth is an estimate.
var materials := {}
var boxes := {}
var layer: Node3D
var window_material := StandardMaterial3D.new()
var window_uv: Array
var window_surface := SurfaceTool.new()
var wall_frame := Transform3D.IDENTITY

func finish(key: String, color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.86
	materials[key] = mat

func block(key: String, x: float, y: float, z: float, w: float, h: float, d: float) -> void:
	if not boxes.has(key):
		boxes[key] = []
	boxes[key].append(wall_frame * Transform3D(Basis.IDENTITY.scaled(Vector3(w,h,d)),Vector3(x,y,z)))

func sash(x: float, y: float, w: float, h: float) -> void:
	block("reveal",x,y,0.085,w+0.16,h+0.13,0.08)
	block("offwhite",x,y,0.135,w+0.07,h+0.08,0.065)
	block("glass",x,y,0.174,w-0.10,h-0.10,0.035)
	# Reuse a clean window crop for the pane. Trim and sill have actual depth.
	var corners := [Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)]
	for i in [0,1,2,0,2,3]:
		var uv: Vector2 = corners[i]
		window_surface.set_normal(wall_frame.basis.z)
		window_surface.set_uv(Vector2(lerpf(window_uv[0],window_uv[2],uv.x),lerpf(window_uv[1],window_uv[3],uv.y)))
		window_surface.add_vertex(wall_frame * Vector3(x+(uv.x-0.5)*w,y+(0.5-uv.y)*h,0.20))
	block("stone",x,y+h/2+0.10,0.115,w+0.26,0.15,0.15)
	block("stone",x,y-h/2-0.05,0.165,w+0.12,0.09,0.20)

func portico(x: float, floor_y: float, canopy: float, width: float) -> void:
	var depth := 1.15
	block("stone",x,floor_y/2,depth/2,width,floor_y,depth)
	block("stone",x,floor_y-0.04,depth/2,width+0.12,0.12,depth+0.12)
	var count := ceili(floor_y/0.185)
	for i in range(count):
		var h := floor_y*(count-i-0.5)/count
		block("stone",x,h/2,depth+0.145+i*0.29,width*0.83,h,0.295)
	# Sloping iron handrails follow the same rise and run as the steps.
	for side in [-1,1]:
		var rail_x: float = x+side*width*0.39
		var foot := Vector3(rail_x,0.85,depth+count*0.29)
		var head := Vector3(rail_x,floor_y+0.85,depth)
		var axis := (foot-head).normalized()
		var orientation := Basis(Vector3.RIGHT,axis.cross(Vector3.RIGHT),axis)
		boxes.get_or_add("iron",[]).append(wall_frame*Transform3D(orientation.scaled_local(Vector3(0.045,0.05,foot.distance_to(head))),(head+foot)/2))
		for i in range(0,count+1,2):
			var at := head.lerp(foot,float(i)/count)
			block("iron",rail_x,at.y-0.42,at.z,0.032,0.84,0.032)
	for side in [-1,1]:
		var column_x: float = x+side*(width/2-0.18)
		block("offwhite",column_x,(floor_y+canopy)/2,depth-0.13,0.16,canopy-floor_y,0.16)
		for end_y in [floor_y+0.12,canopy-0.12]:
			block("offwhite",column_x,end_y,depth-0.13,0.25,0.23,0.25)
	block("offwhite",x,canopy+0.12,depth/2,width+0.15,0.32,depth+0.20)
	block("stone",x,canopy+0.34,depth/2,width+0.36,0.13,depth+0.38)
	block("reveal",x,floor_y+1.22,0.12,1.03,2.46,0.10)
	block("door",x,floor_y+1.06,0.18,0.88,2.08,0.09)
	block("glass",x,floor_y+2.26,0.19,0.82,0.23,0.08)
	for side in [-1,1]:
		block("offwhite",x+side*0.51,floor_y+1.24,0.19,0.09,2.48,0.10)

# Dimensions are visual estimates from the reviewed street panoramas.
# Work in the frontage frame: +x right, +y up, -z towards the rear.
func chimney(x: float, height: float, setback: float, rise: float) -> void:
	var width := 0.40
	var length := 0.80
	block("stack_brick",x,height+rise/2,-setback,width,rise,length)
	block("stack_brick",x,height+rise-0.10,-setback,width+0.08,0.12,length+0.08)
	block("coping",x,height+rise,-setback,width+0.12,0.09,length+0.12)
	block("flue",x,height+rise+0.048,-setback,width*0.65,0.016,length*0.74)

func roof_silhouette(building: Dictionary, span: float, height: float, profile: Dictionary) -> void:
	var depth := 0.0
	for point: Array in building.footprint_xz.coordinates[0]:
		var world := Vector3(point[0],wall_frame.origin.y,point[1])
		depth = maxf(depth,-(wall_frame.affine_inverse()*world).z)
	if depth < 5:
		return
	# Narrow raised masonry along the side returns leaves the cornice visible.
	for side in [-1,1]:
		if side == -1 and not profile.is_empty():
			continue
		var x: float = side*(span/2-0.13)
		if not profile.is_empty():
			var infill: float = maxf(0.0,profile.rises_m[0]-0.10)
			if infill > 0:
				block("stack_brick",x,height-infill/2,-depth/2,0.26,infill,depth)
		block("stack_brick",x,height+0.12,-depth/2,0.26,0.24,depth)
		block("coping",x,height+0.25,-depth/2,0.29,0.05,depth)
		var front_run := 0.62*depth
		block("stack_brick",x,height+0.34,-front_run/2,0.25,0.20,front_run)
		block("coping",x,height+0.45,-front_run/2,0.29,0.055,front_run)
	if profile.is_empty():
		chimney(-span/2+0.22,height,depth*0.22,1.22)
		chimney(-span/2+0.22,height,depth*0.64,0.86)
	else:
		var limits: Array = [0.0]+profile.breaks+[1.0]
		var deck: float = height-profile.rises_m[0]+0.10
		var chimney_segments: Array = profile.get("chimney_segments", [1,3])
		for i in range(profile.rises_m.size()):
			var run_length: float = (limits[i+1]-limits[i])*depth
			var z: float = -(limits[i+1]+limits[i])*depth*0.5
			var rise: float = profile.rises_m[i]
			var thickness := 0.48 if i in chimney_segments else 0.25
			var x := -span*0.5+thickness*0.5
			block("stack_brick",x,deck+rise/2,z,thickness,rise,run_length)
			block("coping",x,deck+rise,z,thickness+0.05,0.07,run_length)
			if i in chimney_segments:
				block("flue",x,deck+rise+0.04,z,thickness*0.60,0.025,run_length*0.76)
	chimney(span/2-0.24,height,depth*0.40,0.82)

func bake(photo: Dictionary, building: Dictionary, parent: Node3D) -> bool:
	var review: Dictionary = photo.quality.get("visual_review",{})
	# Only a source-bound review establishes this architectural family.
	if review.get("model_family","") != "three_bay_portico":
		return false
	var rows := []
	for feature: Dictionary in photo.features:
		var uv: Array = feature.uv_box
		var y: float = (1.0-(uv[1]+uv[3])*0.5)*photo.photo_height_m
		if rows.all(func(old: float) -> bool: return absf(old-y)>0.7):
			rows.append(y)
	if rows.size()!=3:
		return false
	rows.sort()
	var wall: Dictionary = photo.wall
	var a := Vector3(wall.a_xz[0],photo.photo_base_m,wall.a_xz[1])
	var b := Vector3(wall.b_xz[0],photo.photo_base_m,wall.b_xz[1])
	var t := (b-a).normalized()
	if photo.u_at_b < photo.u_at_a:
		t = -t
	var normal := Vector3(wall.outward_xz[0],0,wall.outward_xz[1])
	# Extend across adjoining collinear OSM edges in this footprint only.
	for edge: Dictionary in building.walls:
		var n := Vector3(edge.outward_xz[0],0,edge.outward_xz[1])
		if edge.shared or n.dot(normal)<0.998:
			continue
		var start := Vector3(edge.a_xz[0],a.y,edge.a_xz[1])
		var end := Vector3(edge.b_xz[0],a.y,edge.b_xz[1])
		if end.distance_to(a)<0.02:
			a=start
		elif start.distance_to(b)<0.02:
			b=end
	wall_frame = Transform3D(Basis(t,Vector3.UP,normal),(a+b)/2)
	window_material.albedo_texture = load("res://assets/church_hill_facades/"+photo.texture)
	window_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	window_material.roughness = 0.85
	window_uv = photo.features.front().uv_box
	window_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	window_surface.set_material(window_material)
	var span := a.distance_to(b)
	var height: float = photo.photo_height_m
	layer = Node3D.new()
	layer.name = "InferredPorticoHouse"
	layer.set_meta("building_id",photo.building_id)
	layer.set_meta("inferred_dimensions",true)
	parent.add_child(layer)
	finish("brick",Color("bba6a0"))
	var brick: StandardMaterial3D = materials.brick
	brick.albedo_texture = load("res://assets/church_hill_facades/"+photo.inferred_fill_texture)
	brick.uv1_triplanar = true
	brick.uv1_world_triplanar = true
	brick.uv1_scale = Vector3.ONE/photo.fill_tile_size_m
	finish("stack_brick",Color("ad8579"))
	var stack: StandardMaterial3D = materials.stack_brick
	stack.albedo_texture = brick.albedo_texture
	stack.uv1_triplanar = true
	stack.uv1_world_triplanar = true
	stack.uv1_scale = brick.uv1_scale
	finish("coping",Color("947c70"))
	finish("flue",Color("38302c"))
	finish("offwhite",Color("c9c1b6"))
	finish("stone",Color("a59d94"))
	finish("glass",Color("626f76"))
	finish("iron",Color("42413b"))
	finish("door",Color("303233"))
	finish("reveal",Color("5c4e46"))
	block("brick",0,height/2,0.062,span,height,0.046)
	var window_w: float = clampf(photo.features.front().width_m_estimate,0.94,1.30)
	for floor_index in range(3):
		for bay in [-1,0,1]:
			if floor_index==0 and bay==-1:
				continue
			sash(bay*span/3.0,rows[floor_index],window_w,clampf(photo.features.front().height_m_estimate,1.5,1.90))
	var door_floor := clampf(rows[0]-2.3,0.35,1.60)
	portico(-span/3,door_floor,rows[0]+1.57,span*0.31)
	for bay in [0,1]:
		sash(bay*span/3.0,0.82,window_w*0.84,0.85)
	for i in range(3):
		block("offwhite",0,height-0.40+i*0.13,0.13+i*0.055,span+0.09+i*0.10,0.14,0.22+i*0.10)
	var profile: Dictionary = photo.get("side_profile",{})
	roof_silhouette(building,span,height,profile)
	# The source photograph shows one vertically aligned pair on the left return.
	for edge: Dictionary in building.walls:
		var start := Vector3(edge.a_xz[0],a.y,edge.a_xz[1])
		var end := Vector3(edge.b_xz[0],a.y,edge.b_xz[1])
		if end.distance_to(a)<0.03 and start.distance_to(end)>3 and not edge.shared:
			var side_t := (end-start).normalized()
			wall_frame = Transform3D(Basis(side_t,Vector3.UP,side_t.cross(Vector3.UP)),end-side_t*2.8)
			if profile.is_empty():
				for y: float in [rows[1],rows[2]]:
					sash(0,y,window_w*0.86,1.75)
			else:
				wall_frame.origin = end
				var length := start.distance_to(end)
				var deck: float = height-profile.rises_m[0]+0.10
				block("stack_brick",-length/2,deck/2,0.055,length,deck,0.025)
				for opening: Dictionary in profile.windows:
					sash(-opening.depth_fraction*start.distance_to(end),opening.height_m,opening.width_m,opening.size_y_m)
	var panes := MeshInstance3D.new()
	panes.mesh = window_surface.commit()
	layer.add_child(panes)
	for key in boxes:
		var transforms: Array = boxes[key]
		var mesh := BoxMesh.new()
		mesh.material = materials[key]
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(materials[key])
		for transform: Transform3D in transforms:
			mesh.size = transform.basis.get_scale().abs()
			surface.append_from(mesh,0,transform.orthonormalized())
		var instance := MeshInstance3D.new()
		instance.mesh = surface.commit()
		layer.add_child(instance)
	return true
