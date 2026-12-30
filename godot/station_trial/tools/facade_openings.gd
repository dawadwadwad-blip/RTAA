extends RefCounted
## Inferred wall treatments from reviewed Mapillary crops.
const PROFILE_PATH := "res://tools/facade_opening_profiles.json"

static func validate(profiles: Dictionary, buildings: Array) -> bool:
	var walls := {}
	for building: Dictionary in buildings:
		for wall: Dictionary in building.walls:
			if not wall.shared:
				walls[wall.id] = wall
	for id: String in profiles:
		var profile: Dictionary = profiles[id]
		if not walls.has(id) or profile.get("family", "") not in ["metal_upper", "siding"] or profile.get("source_ids", []).is_empty():
			push_error("Invalid facade opening profile for " + id)
			return false
		var wall: Dictionary = walls[id]
		var tangent := Vector2(wall.b_xz[0]-wall.a_xz[0],wall.b_xz[1]-wall.a_xz[1]).normalized()
		var right := Vector2(wall.outward_xz[1],-wall.outward_xz[0])
		if tangent.dot(right) < 0.99:
			push_error("Opening profile axis disagrees with mapped vertex order " + id)
			return false
		var interval: Array = profile.get("visible_interval_from_a_m", [0.0, wall.length_m])
		if interval.size() != 2 or interval[0] < 0 or interval[1] > wall.length_m + 0.001 or interval[1] <= interval[0]:
			push_error("Invalid visible wall interval " + id)
			return false
		var height: float = wall.roof_m - maxf(wall.base_m[0], wall.base_m[1])
		if profile.family == "metal_upper":
			height = minf(2.4, height * 0.18)
		var occupied: Array[Rect2] = []
		for item: Dictionary in profile.openings:
			var size := Vector2(item.size_m[0], item.size_m[1])
			var y: float = item.row_fraction * height
			if minf(size.x, size.y) <= 0.14 or absf(item.x_m) + size.x * 0.5 > wall.length_m * 0.5 or y - size.y * 0.5 < 0 or y + size.y * 0.5 > height:
				push_error("Opening falls outside mapped wall " + id)
				return false
			var aperture := Rect2(Vector2(item.x_m, y) - size * 0.5, size)
			for earlier: Rect2 in occupied:
				if earlier.intersects(aperture):
					push_error("Overlapping openings on " + id)
					return false
			occupied.append(aperture)
	return true

static func panel(parent: Node3D, center: Vector3, size: Vector3, material: StandardMaterial3D) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.position = center
	parent.add_child(instance)

static func finish(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.86
	return material

static func bake(building: Dictionary, parent: Node3D, profiles: Dictionary) -> void:
	for wall: Dictionary in building.walls:
		if profiles.has(wall.id):
			var profile: Dictionary = profiles[wall.id]
			bake_wall(wall, parent, profile)
			if profile.has("corner_treatment"):
				bake_corner_return(building, parent, profile)

static func wall_frame(wall: Dictionary, parent: Node3D) -> Node3D:
	var normal := Vector3(wall.outward_xz[0], 0, wall.outward_xz[1])
	var base := maxf(wall.base_m[0], wall.base_m[1])
	var frame := Node3D.new()
	frame.transform = Transform3D(
		Basis(Vector3.UP.cross(normal), Vector3.UP, normal),
		Vector3((wall.a_xz[0] + wall.b_xz[0]) / 2.0, base, (wall.a_xz[1] + wall.b_xz[1]) / 2.0)
	)
	parent.add_child(frame)
	return frame

static func bake_wall(wall: Dictionary, parent: Node3D, profile: Dictionary) -> void:
	var base := maxf(wall.base_m[0],wall.base_m[1])
	var height: float = wall.roof_m - base
	var width: float = wall.length_m
	var frame := wall_frame(wall, parent)
	frame.set_meta("opening_profile", {"wall_id": wall.id, "source_ids": profile.source_ids, "dimension_status": profile.dimension_status})
	match profile.family:
		"metal_upper":
			if profile.has("corner_treatment"):
				corner_masonry(frame,wall,base,4.14,true)
				metal_upper(frame,width,height,profile.openings,2.65,0.38,0.86)
			else:
				metal_upper(frame,width,height,profile.openings)
		"siding":
			siding_wall(frame, width, height, base, wall.ground_profile, profile)
	merge_panels(frame)

static func merge_panels(frame: Node3D) -> void:
	var surfaces := {}
	for child: MeshInstance3D in frame.get_children():
		var material: Material = child.mesh.surface_get_material(0)
		if not surfaces.has(material):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surface.set_material(material)
			surfaces[material] = surface
		var surface: SurfaceTool = surfaces[material]
		surface.append_from(child.mesh, 0, child.transform)
		child.free()
	for surface: SurfaceTool in surfaces.values():
		var instance := MeshInstance3D.new()
		instance.mesh = surface.commit()
		frame.add_child(instance)

static func opening(frame: Node3D, center: Vector3, size: Vector2, trim: StandardMaterial3D, glass: StandardMaterial3D, sash: bool = false) -> void:
	# Four frame members leave a real reveal visible at oblique angles.
	var border := 0.07
	for sign_x: float in [-1.0, 1.0]:
		panel(frame, center + Vector3(sign_x * (size.x-border) * 0.5, 0, 0.04),
			Vector3(border, size.y, 0.15), trim)
	for sign_y: float in [-1.0, 1.0]:
		panel(frame, center + Vector3(0, sign_y * (size.y-border) * 0.5, 0.04),
			Vector3(size.x-2*border, border, 0.15), trim)
	panel(frame, center, Vector3(size.x - 0.12, size.y - 0.12, 0.025), glass)
	if sash:
		panel(frame, center + Vector3(0, 0, 0.03), Vector3(size.x - 0.12, 0.055, 0.035), trim)
	panel(frame, center + Vector3(0, -size.y * 0.5, 0.06), Vector3(size.x + 0.12, 0.08, 0.19), trim)

static func metal_upper(frame: Node3D, width: float, height: float, openings: Array,
		override_height := 0.0, extrusion := 0.18, projection := -0.04) -> void:
	var metal := finish(Color("4c4e4a"))
	var seam := finish(Color("40423f"))
	var trim := finish(Color("b4b1a7"))
	var glass := finish(Color("414745"))
	var band_height := override_height if override_height > 0 else minf(2.4,height * 0.18)
	var band_center := height - band_height * 0.5
	panel(frame, Vector3(0, band_center, extrusion), Vector3(width + projection, band_height, 0.12), metal)
	for index: int in range(1, floori(width / 0.43)):
		panel(frame, Vector3(-width * 0.5 + index * 0.43, band_center, extrusion + 0.07), Vector3(0.025, band_height, 0.025), seam)
	# Only the left portion is visible in the cached crops.
	for item: Dictionary in openings:
		opening(frame, Vector3(item.x_m, height - band_height * (1.0 - item.row_fraction), extrusion + 0.10),
			Vector2(item.size_m[0], item.size_m[1]), trim, glass, true)

static func bake_corner_return(building: Dictionary, parent: Node3D, profile: Dictionary) -> void:
	var corner: Dictionary = profile.corner_treatment
	for wall: Dictionary in building.walls:
		if wall.shared or wall.id not in [corner.frontage,corner.return]:
			continue
		var broad: bool = wall.id == corner.frontage
		var frame := wall_frame(wall,parent)
		var base := maxf(wall.base_m[0],wall.base_m[1])
		var height: float = wall.roof_m-base
		var width: float = wall.length_m
		var pitch := 3.7 if broad else 4.1
		var count := maxi(2,roundi(width/pitch))
		var openings := []
		for index in range(count):
			var x := corner_bay_center(width,index,count,broad)
			openings.append({"x_m":x,"row_fraction":0.48,"size_m":[1.13,1.67]})
		corner_masonry(frame,wall,base,pitch,false,broad)
		metal_upper(frame,width,height,openings,2.65,0.38,0.86)
		if broad:
			# Shallow raised separators indicate the repeated frontage units
			# over the single mapped shell. Their exact stations are inferred.
			var coping := finish(Color("4c4e4a"))
			for index in range(4,count,4):
				var x := width*(float(index)/count-0.5)
				panel(frame,Vector3(x,height-0.96,0.46),Vector3(0.57,2.47,0.28),coping)
		frame.set_meta("opening_profile", {"wall_id":wall.id,"source_ids":profile.source_ids,
			"dimension_status":"inferred corner treatment"})
		merge_panels(frame)

static func corner_bay_center(width: float, index: int, count: int, grouped: bool) -> float:
	var x := width*((index+0.52)/count-0.5)
	if grouped:
		x += (float(index % 4)-1.5) * -0.29
	return x

static func corner_masonry(frame: Node3D, wall: Dictionary, base: float, pitch: float,
		twenty_first: bool, broad := false) -> void:
	var width: float = wall.length_m
	var top: float = wall.roof_m-base-2.65
	var brick := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
	brick.albedo_color = Color("b67b69")
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(brick)
	for i in range(wall.ground_profile.size()-1):
		var samples: Array = [wall.ground_profile[i],wall.ground_profile[i+1]]
		var positions := []
		for sample: Array in samples:
			var along: float = (sample[0]-0.5)*width
			if is_zero_approx(sample[0]) and (broad or twenty_first):
				along -= 0.38
			if is_equal_approx(sample[0],1.0) and not broad:
				along += 0.38
			positions.append(Vector3(along,sample[1]-base-0.02,0.345))
			positions.append(Vector3(along,top+0.03,0.345))
		for j in [0,1,3,0,3,2]:
			var point: Vector3 = positions[j]
			surface.set_normal(Vector3.BACK)
			surface.set_uv(Vector2(point.x, -(point.y+base))/2.1)
			surface.add_vertex(point)
	surface.generate_tangents()
	var masonry := MeshInstance3D.new()
	masonry.mesh = surface.commit()
	frame.add_child(masonry)
	var trim := finish(Color("b9ac9c"))
	var glass := finish(Color("3d4c51"))
	var count := maxi(2,roundi(width/pitch))
	for index in range(count):
		var x := corner_bay_center(width,index,count,broad)
		for row in range(3):
			if row == 2 and ((broad and index == 0) or (twenty_first and index == count-1)):
				continue
			opening(frame,Vector3(x,top-1.77-row*3.22,0.375),Vector2(1.12,1.82),trim,glass,true)
	if twenty_first or broad:
		var x := width*0.5-width/count*0.52
		if broad:
			x = -x
		var entry := minf(3.9,width/count*1.18)
		panel(frame,Vector3(x,1.55,0.387),Vector3(entry,2.54,0.10),glass)
		for offset in [-0.5,-0.17,0.17,0.5]:
			panel(frame,Vector3(x+entry*offset,1.55,0.46),Vector3(0.10,2.63,0.12),trim)
		panel(frame,Vector3(x,2.89,0.45),Vector3(entry+0.21,0.18,0.17),trim)

static func siding_wall(frame: Node3D, width: float, height: float, base: float, ground: Array, profile: Dictionary) -> void:
	var siding := blue_siding()
	var trim := finish(Color("c9c9c2"))
	var glass := finish(Color("242b32"))
	# Face projects beyond the generic fallback trim so the two layouts do not overlap.
	var foundation: float = profile.get("foundation", {}).get("height_m", 0.0)
	if foundation > 0:
		var masonry := finish(Color("613f38"))
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(masonry)
		for index in range(ground.size()-1):
			var a := Vector2((ground[index][0]-0.5)*width,ground[index][1]-base)
			var b := Vector2((ground[index+1][0]-0.5)*width,ground[index+1][1]-base)
			for corner: Vector2 in [a,a+Vector2(0,foundation),b+Vector2(0,foundation),
						a,b+Vector2(0,foundation),b]:
				surface.set_normal(Vector3.BACK)
				surface.add_vertex(Vector3(corner.x,corner.y,0.273))
		var strip := MeshInstance3D.new()
		strip.mesh = surface.commit()
		frame.add_child(strip)
	panel(frame, Vector3(0, height * 0.5, 0.18), Vector3(width - 0.04, height, 0.18), siding)
	siding_courses(frame,width-.04,base,foundation,height,.276)
	if profile.get("roof_treatment", "") == "visible_level_cornice":
		# Continue the plain cap to the shell corners. Imagery supports its type,
		# while the concealed return and end of its run are inferred.
		panel(frame, Vector3(0, height - 0.09, 0.26), Vector3(width, 0.18, 0.26), trim)
		panel(frame, Vector3(-width * 0.5 + 0.065, height * 0.5, 0.29),
			Vector3(0.13, height - 0.18, 0.045), trim)
	panel(frame, Vector3(profile.get("downspout_x_m", -0.045 * width), height * 0.5, 0.31), Vector3(0.07, height, 0.07), trim)
	for item: Dictionary in profile.openings:
		opening(frame, Vector3(item.x_m, item.row_fraction * height, 0.32),
			Vector2(item.size_m[0], item.size_m[1]), trim, glass, item.size_m[1] > 1.0)
static func blue_siding() -> StandardMaterial3D:
	return finish(Color("505a74"))


static func grade_skin(frame: Node3D, wall: Dictionary, material: StandardMaterial3D,
		depth: float, repeat_m: float) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	var base: float = frame.position.y
	for index in range(wall.ground_profile.size()-1):
		var a: Array = wall.ground_profile[index]
		var b: Array = wall.ground_profile[index+1]
		var positions := []
		for sample: Array in [a,b]:
			var x: float = (sample[0]-0.5)*wall.length_m
			positions.append(Vector3(x,sample[1]-base-0.025,depth))
			positions.append(Vector3(x,wall.roof_m-base,depth))
		for vertex: int in [0,1,3,0,3,2]:
			var p: Vector3 = positions[vertex]
			surface.set_normal(Vector3.BACK)
			surface.set_uv(Vector2(p.x,-(p.y+base))/repeat_m)
			surface.add_vertex(p)
	surface.generate_tangents()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	frame.add_child(mesh)


static func painted_block() -> StandardMaterial3D:
	# Procedural two-course repeat. Texture coordinates passed to grade_skin are metric.
	var image := Image.create_empty(64,64,false,Image.FORMAT_RGB8)
	for row in range(64):
		var stagger := 16 if row >= 32 else 0
		for col in range(64):
			var joint := row % 32 == 0 or (col+stagger) % 64 == 0
			image.set_pixel(col,row,Color("aeaba0") if joint else Color("c0bdb0"))
	image.generate_mipmaps()
	var material := finish(Color("b6b5ad"))
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material


static func siding_courses(frame: Node3D, width: float, base: float, lower: float, upper: float, depth: float) -> void:
	var seam := finish(Color("475169"))
	var spacing := 0.19
	for station in range(ceili((base+lower)/spacing),floori((base+upper)/spacing)):
		var y: float = station*spacing-base
		panel(frame,Vector3(0,y,depth),Vector3(width,0.012,0.014),seam)


static func commercial_grid(frame: Node3D, wall: Dictionary, depth: float) -> void:
	var brick := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
	brick.albedo_color = Color("bd847c")
	grade_skin(frame,wall,brick,depth*0.30,2.10)
	var trim := finish(Color("cdc7b7"))
	var glass := finish(Color("29363c"))
	glass.roughness = 0.46
	var mullion := finish(Color("515456"))
	var width: float = wall.length_m
	var height: float = wall.roof_m-frame.position.y
	var bays := maxi(2,roundi(width/4.25))
	var pitch := width/bays
	var stories := clampi(floori((height-0.12)/2.85),1,2)
	var step := minf((height-0.26)/stories,3.5)
	var bottom := height-step*stories-0.13
	var pier_width := .28
	var aperture_limit := 1.97
	if wall.has("visual_grid_rows"):
		# Both reviewed sides use one absolute floor datum. The row count
		# comes from the source reading and the spacing fits the measured roof.
		stories = wall.visual_grid_rows
		bottom = wall.grid_base_m-frame.position.y+.52
		step = (height-bottom-.25)/stories
		pier_width = .39
		aperture_limit = 2.30
	for story in range(stories):
		var y := bottom+step*(story+0.56)
		var aperture_h := minf(aperture_limit,step*0.63)
		for bay in range(bays):
			var x := -width*0.5+pitch*(bay+0.5)
			var opening_width := maxf(.40,pitch-0.62)
			panel(frame,Vector3(x,y,depth*.47),Vector3(opening_width,aperture_h,depth*.14),glass)
			for mullion_x in [-opening_width/3,0.0,opening_width/3]:
				panel(frame,Vector3(x+mullion_x,y,depth*.60),Vector3(.035,aperture_h,depth*.18),mullion)
			panel(frame,Vector3(x,y+aperture_h*.25,depth*.60),Vector3(opening_width,.03,depth*.18),mullion)
			panel(frame,Vector3(x,y-aperture_h*.5-.08,depth*.67),Vector3(opening_width+.12,.16,depth*.37),trim)
		panel(frame,Vector3(0,bottom+step*story+.05,depth*.61),Vector3(width,.17,depth*.38),trim)
	if wall.get("short_base_glazing",false):
		for bay in range(bays):
			var fraction := (bay+.5)/bays
			var x := width*(fraction-.5)
			var grade: float = frame.position.y
			for sample in range(wall.ground_profile.size()-1):
				var left: Array = wall.ground_profile[sample]
				var right: Array = wall.ground_profile[sample+1]
				if left[0]<=fraction and fraction<=right[0]:
					grade = lerpf(left[1],right[1],inverse_lerp(left[0],right[0],fraction))
					break
			var y := bottom-.22
			if y-.27 < grade-frame.position.y+.06:
				continue
			panel(frame,Vector3(x,y,depth*.48),Vector3(pitch*.73,.49,depth*.14),glass)
			panel(frame,Vector3(x,y,depth*.61),Vector3(.046,.49,depth*.18),mullion)
	for bay in range(bays+1):
		var half_pier := pier_width*.5
		var x := clampf(-width*.5+pitch*bay,-width*.5+half_pier,width*.5-half_pier)
		panel(frame,Vector3(x,(height+bottom)*.5,depth*.63),
			Vector3(pier_width,height-bottom,depth*.45),trim)
	panel(frame,Vector3(0,height-.13,depth*.68),Vector3(width,.19,depth*.37),trim)


static func roll_up_front(frame: Node3D, wall: Dictionary, depth: float) -> void:
	# Visible opening type. The width, height and placement follow the local shell.
	var base := maxf(wall.base_m[0],wall.base_m[1])
	var width := clampf(wall.length_m*.29,2.7,3.5)
	var bottom := -INF
	for sample: Array in wall.ground_profile:
		if absf((sample[0]-.5)*wall.length_m)<width*.65:
			bottom = maxf(bottom,sample[1]-base)
	if not is_finite(bottom):
		bottom = minf(wall.base_m[0],wall.base_m[1])-base
	var height := minf(2.72,wall.roof_m-base-bottom-.45)
	if height<2.0:
		return
	var reveal := finish(Color("514b45"))
	var shutter := finish(Color("8b8781"))
	var sill := finish(Color("b5b1a1"))
	panel(frame,Vector3(0,bottom+height*.5,depth*.56),Vector3(width+.20,height+.13,depth*.34),reveal)
	panel(frame,Vector3(0,bottom+height*.5-.035,depth*.74),Vector3(width,height-.07,depth*.22),shutter)
	for slat in range(1,floori(height/.14)):
		panel(frame,Vector3(0,bottom+slat*.14,depth*.87),Vector3(width,.012,depth*.07),reveal)
	panel(frame,Vector3(0,bottom+height+.035,depth*.68),Vector3(width+.26,.13,depth*.39),sill)


static func bake_finish(wall: Dictionary, parent: Node3D, decision: Dictionary) -> void:
	var depth: float = decision.projection_budget_m
	if depth < .018:
		return
	var frame := wall_frame(wall,parent)
	frame.set_meta("reviewed_finish",{"wall_id":wall.id,"style":decision.style,"source_ids":decision.source_ids,
		"basis":decision.basis,"projection_budget_m":depth})
	match decision.style:
		"commercial_grid":
			commercial_grid(frame,wall,depth)
		"painted_block":
			grade_skin(frame,wall,painted_block(),depth*.35,.40)
			if decision.get("dark_coping", false):
				panel(frame, Vector3(0, wall.roof_m - frame.position.y - .065, depth * .54),
					Vector3(wall.length_m, .13, depth * .60), finish(Color("706968")))
			if wall.get("reviewed_shutter",false):
				roll_up_front(frame,wall,depth)
		"siding_return":
			grade_skin(frame,wall,blue_siding(),depth*.38,1.0)
			siding_courses(frame,wall.length_m,frame.position.y,.02,wall.roof_m-frame.position.y,depth*.38+.008)
			if not wall.get("uncapped_siding",false):
				panel(frame,Vector3(0,wall.roof_m-frame.position.y-.08,depth*.62),
					Vector3(wall.length_m,.15,depth*.52),finish(Color("aaa9a4")))
		"plain_brick":
			var material := preload("res://assets/shockoe_materials/warehouse_brick.tres").duplicate() as StandardMaterial3D
			material.albedo_color = Color("c49b85")
			grade_skin(frame,wall,material,depth*.38,2.10)
			if not wall.get("uncapped_brick", false):
				panel(frame,Vector3(0,wall.roof_m-frame.position.y-.095,depth*.54),
					Vector3(wall.length_m,.14,depth*.60),finish(Color("aa9b8a")))
	merge_panels(frame)
