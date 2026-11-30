extends SceneTree
## Bake only optional visual resources. Reuse the established streetscape meshes.
const DETAILS := preload("res://tools/richmond_street_details.gd")
const OPENINGS := preload("res://tools/facade_openings.gd")
const ROOFS := preload("res://tools/visual_roofs.gd")
const SHORT_ROOFS := preload("res://tools/short_roofs.gd")
const PHOTO_CUTOUT := preload("res://tools/facade_opaque_cutout.gd")
const DIRECTORY := "res://assets/church_hill_facades/"
var output: Node3D

func _initialize() -> void:
	bake.call_deferred()

func own_all(node: Node, owner_node: Node) -> void:
	for child in node.get_children():
		child.owner = owner_node
		own_all(child, owner_node)

func flat(value: Array) -> Vector3:
	return Vector3(value[0], 0, value[1])

func wall_details(wall: Dictionary, chunks: Dictionary, variant: String) -> RefCounted:
	var at := (flat(wall.a_xz) + flat(wall.b_xz)) * 0.5
	var key := Vector3i(floori(at.x / 126), floori(at.z / 126), ["Fallback", "OriginalHeight", "Hybrid"].find(variant))
	if not chunks.has(key):
		var chunk := Node3D.new()
		chunk.name = "Chunk_%d_%d" % [key.x, key.y]
		chunk.position = Vector3((key.x + 0.5) * 126, 0, (key.y + 0.5) * 126)
		output.get_node(variant).add_child(chunk)
		var details := DETAILS.new()
		details.root = chunk
		chunks[key] = details
	var details: RefCounted = chunks[key]
	var normal := flat(wall.outward_xz)
	details.frame = Transform3D(Basis(Vector3.UP.cross(normal), Vector3.UP, normal), at - details.root.position)
	return details

func bake_procedural_wall(building: Dictionary, wall: Dictionary, details: RefCounted, roof: float) -> void:
	var base := maxf(wall.base_m[0], wall.base_m[1])
	var bottom := minf(wall.base_m[0], wall.base_m[1]) - 0.10
	var use: String = building.tags.get("building", "")
	var fabric: String = building.tags.get("building:material", "")
	if fabric in ["wood", "vinyl", "timber"]:
		details.clapboard(wall.length_m, base, bottom, roof, false, false)
	elif use in ["retail", "commercial"] and wall.length_m > 9:
		details.storefront(wall.length_m, base, bottom, roof, "cream_store", false, {})
	else:
		details.row_house(wall.length_m, base, bottom, roof, false)

func photo_surface(photo: Dictionary, hybrid := false, comparison_only := false) -> void:
	var wall: Dictionary = photo.wall
	var a := flat(wall.a_xz)
	var b := flat(wall.b_xz)
	var normal := flat(wall.outward_xz)
	var center := (a+b)*0.5
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(DIRECTORY + photo.texture)
	material.roughness = 1
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.5
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(material)
	var breaks: Array = [photo.s_clip[0], photo.s_clip[1]]
	for point: Array in wall.ground_profile:
		if point[0] > photo.s_clip[0] and point[0] < photo.s_clip[1]:
			breaks.append(point[0])
	breaks.sort()
	for index in range(breaks.size()-1):
		var vertices := []
		var uvs := []
		for s: float in [breaks[index], breaks[index+1]]:
			var position := a.lerp(b,s) + normal*0.052 - center
			var ground: float = lerpf(wall.base_m[0],wall.base_m[1],s)
			for pair in range(wall.ground_profile.size()-1):
				var left: Array = wall.ground_profile[pair]
				var right: Array = wall.ground_profile[pair+1]
				if s >= left[0] and s <= right[0]:
					ground = lerpf(left[1],right[1],inverse_lerp(left[0],right[0],s))
					break
			var bottom := maxf(ground+0.005,photo.photo_base_m)
			var top: float = photo.photo_base_m+photo.photo_height_m if hybrid else minf(wall.roof_m,photo.photo_base_m+photo.photo_height_m)
			for y: float in [bottom,top]:
				vertices.append(position+Vector3.UP*y)
				uvs.append(Vector2(lerpf(photo.u_at_a,photo.u_at_b,s),1-(y-photo.photo_base_m)/photo.photo_height_m))
		for v: int in [0,2,3,0,3,1]:
			tool.set_normal(normal)
			tool.set_uv(uvs[v])
			tool.add_vertex(vertices[v])
	var mesh := MeshInstance3D.new()
	mesh.name = photo.wall_id.validate_node_name()
	mesh.position = center
	mesh.mesh = tool.commit()
	var cutout := PHOTO_CUTOUT.bake(mesh.mesh, material)
	if cutout != null and cutout.get_surface_count() == 1:
		mesh.mesh = cutout
	mesh.visibility_range_end = 240
	mesh.set_meta("building_id",photo.building_id)
	mesh.set_meta("source_wall_id",photo.wall_id)
	mesh.set_meta("photo_verified_pixels_only",true)
	var variant := "Hybrid" if hybrid else "PhotoTrial" if comparison_only else "Photographic"
	output.get_node(variant).add_child(mesh)
	if hybrid:
		mesh.position += normal*0.004
		mesh.set_meta("visual_height_estimate_only",true)
		var trim := StandardMaterial3D.new()
		trim.albedo_color = Color("ddd8cc")
		trim.roughness = 0.9
		var basis := Basis((b-a).normalized(),Vector3.UP,normal)
		for feature: Dictionary in photo.features:
			var box: Array = feature.uv_box
			var x0: float = (box[0]-photo.u_at_a)/(photo.u_at_b-photo.u_at_a)
			var x1: float = (box[2]-photo.u_at_a)/(photo.u_at_b-photo.u_at_a)
			var y0: float = photo.photo_base_m+(1-box[3])*photo.photo_height_m
			var y1: float = photo.photo_base_m+(1-box[1])*photo.photo_height_m
			var left := a.lerp(b,x0)
			var right := a.lerp(b,x1)
			for edge in range(4):
				var frame := MeshInstance3D.new()
				var cube := BoxMesh.new()
				var horizontal := edge < 2
				cube.size = Vector3(left.distance_to(right) if horizontal else 0.055,0.055 if horizontal else y1-y0,0.08)
				frame.mesh = cube
				frame.material_override = trim
				frame.basis = basis
				frame.position = ((left+right)*0.5 if horizontal else left if edge==2 else right) + normal*0.09
				frame.position.y = (y0 if edge==0 else y1) if horizontal else (y0+y1)*0.5
				frame.visibility_range_end = 65
				frame.set_meta("inferred_template_depth",true)
				output.get_node("Hybrid").add_child(frame)

func hybrid_shell(photo: Dictionary, building: Dictionary) -> void:
	var top: float = photo.photo_base_m+photo.photo_height_m
	if photo.has("side_profile"):
		top -= float(photo.side_profile.rises_m[0])-0.10
	if top <= building.roof_m:
		return
	var builder := DETAILS.new()
	var node := Node3D.new()
	node.name = "EstimatedHeight_"+building.id.validate_node_name()
	output.get_node("Hybrid").add_child(node)
	builder.root = node
	for wall: Dictionary in building.walls:
		if wall.ring != 0:
			continue
		var normal := flat(wall.outward_xz)
		var center := (flat(wall.a_xz)+flat(wall.b_xz))*0.5
		builder.frame = Transform3D(Basis(Vector3.UP.cross(normal),Vector3.UP,normal),center)
		builder.skin(wall.length_m,building.roof_m,top,"red_brick")
	for finish: String in builder.boxes:
		builder.bake_boxes(finish,builder.boxes[finish])
	for wall: Dictionary in building.walls:
		if wall.ring != 0:
			continue
		var upper: Dictionary = wall.duplicate(true)
		upper.base_m = [building.roof_m,building.roof_m]
		upper.roof_m = top
		informed_color(upper,photo.color,node,photo.get("inferred_fill_texture",""),photo.get("fill_tile_size_m",1.0))
	var coords: Array = building.footprint_xz.coordinates[0]
	var points := PackedVector2Array()
	for index in range(coords.size()-1):
		points.append(Vector2(coords[index][0],coords[index][1]))
	var indices := Geometry2D.triangulate_polygon(points)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("464b50")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(material)
	for index in indices:
		surface.set_normal(Vector3.UP)
		surface.add_vertex(Vector3(points[index].x,top,points[index].y))
	var roof := MeshInstance3D.new()
	roof.mesh = surface.commit()
	node.add_child(roof)
	node.set_meta("height_estimate_m",photo.photo_height_m)
	node.set_meta("collision_unchanged",true)

func informed_color(wall: Dictionary, color: Array, parent: Node3D, texture: String = "", tile_size: float = 1.0) -> void:
	var a := flat(wall.a_xz)
	var b := flat(wall.b_xz)
	var normal := flat(wall.outward_xz)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color[0],color[1],color[2])
	if not texture.is_empty():
		mat.albedo_texture = load(DIRECTORY+texture)
		mat.albedo_color = Color.WHITE
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(mat)
	var vertices := [a+Vector3.UP*wall.base_m[0],b+Vector3.UP*wall.base_m[1],b+Vector3.UP*wall.roof_m,a+Vector3.UP*wall.roof_m]
	for index: int in [0,1,2,0,2,3]:
		surface.set_normal(normal)
		surface.set_uv(Vector2(0 if index in [0,3] else wall.length_m,vertices[index].y)/tile_size)
		surface.add_vertex(vertices[index]+normal*0.047)
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	mesh.set_meta("inferred_photo_color",true)
	parent.add_child(mesh)

func mesh_bounds(node: Node3D, parent_transform: Transform3D, points: Array) -> void:
	var transform := parent_transform*node.transform
	if node is MeshInstance3D and node.mesh != null:
		var box: AABB = node.get_aabb()
		for i in range(8):
			var at := transform*box.get_endpoint(i)
			points.append(Vector2(at.x,at.z))
	for child in node.get_children():
		if child is Node3D:
			mesh_bounds(child,transform,points)

func frontage_surfaces() -> bool:
	var path := DIRECTORY + "frontages.json"
	if not FileAccess.file_exists(path):
		return true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or parsed.get("schema", "") != "rva-world-frontages/1":
		push_error("Invalid shared frontage manifest")
		return false
	var data: Dictionary = parsed
	# Keep infill in the optional hybrid art. Original roads, curbs, collision
	# and procedural comparison remain the controls for the same cameras.
	var groups := {}
	for id: String in data.parts:
		for finish: String in data.parts[id]:
			for face: Array in data.parts[id][finish]:
				var centroid := Vector3.ZERO
				for index: int in face:
					var vertex: Array = data.vertices[index]
					centroid += Vector3(vertex[0],vertex[1],vertex[2]) / face.size()
				var key := "%s_%d_%d" % [finish,floori(centroid.x/126),floori(centroid.z/126)]
				if not groups.has(key):
					var tool := SurfaceTool.new()
					tool.begin(Mesh.PRIMITIVE_TRIANGLES)
					var material: StandardMaterial3D = (preload("res://assets/shockoe_materials/red_paving.tres") if finish == "brick" else preload("res://assets/shockoe_materials/sidewalk_concrete.tres")).duplicate()
					material.cull_mode = BaseMaterial3D.CULL_DISABLED
					tool.set_material(material)
					groups[key] = tool
				var surface: SurfaceTool = groups[key]
				for triangle in range(1,face.size()-1):
					var positions: Array[Vector3] = []
					for index: int in [face[0],face[triangle],face[triangle+1]]:
						var vertex: Array = data.vertices[index]
						positions.append(Vector3(vertex[0],vertex[1],vertex[2]))
					var normal := (positions[1]-positions[0]).cross(positions[2]-positions[0]).normalized()
					for position: Vector3 in positions:
						var uv := Vector2(position.x,position.z) if absf(normal.y)>0.5 else Vector2(position.x if absf(normal.z)>absf(normal.x) else position.z,-position.y)
						surface.set_uv(uv/4.0)
						surface.add_vertex(position)
	for key: String in groups:
		var tool: SurfaceTool = groups[key]
		tool.generate_normals()
		tool.generate_tangents()
		var mesh := MeshInstance3D.new()
		mesh.name = "SharedFrontage_"+key
		mesh.mesh = tool.commit()
		mesh.visibility_range_end = 220
		mesh.set_meta("placement_status","inferred_visual_infill")
		mesh.set_meta("no_collision_changes",true)
		output.get_node("Hybrid").add_child(mesh)
	return true

func save_chunks() -> Array:
	var cells := []
	DirAccess.make_dir_recursive_absolute(DIRECTORY+"chunks")
	for variant in output.get_children():
		var groups := {}
		for child in variant.get_children():
			var points := []
			mesh_bounds(child,Transform3D.IDENTITY,points)
			if points.is_empty():
				continue
			var bounds := Rect2(points[0],Vector2.ZERO)
			for point: Vector2 in points:
				bounds = bounds.expand(point)
			var key := Vector2i(floori(bounds.get_center().x/126),floori(bounds.get_center().y/126))
			if not groups.has(key):
				var group := Node3D.new()
				group.name = "%s_%d_%d" % [variant.name,key.x,key.y]
				groups[key] = {"root":group,"bounds":bounds}
			else:
				groups[key].bounds = groups[key].bounds.merge(bounds)
			variant.remove_child(child)
			groups[key].root.add_child(child)
		for group: Dictionary in groups.values():
			own_all(group.root,group.root)
			var scene := PackedScene.new()
			var path: String = DIRECTORY+"chunks/"+group.root.name+".scn"
			if scene.pack(group.root) != OK or ResourceSaver.save(scene,path) != OK:
				push_error("Could not bake facade chunk")
				return []
			cells.append({"path":path,"kind":"facade","variant":str(variant.name),"bounds":group.bounds,"dependencies":[]})
			group.root.free()
	return cells

func bake() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY+"manifest.json"))
	if not parsed is Dictionary:
		push_error("A valid facade quality manifest is required before baking.")
		quit(1)
		return
	var data: Dictionary = parsed
	var profiles: Variant = JSON.parse_string(FileAccess.get_file_as_string(OPENINGS.PROFILE_PATH))
	if not profiles is Dictionary or not OPENINGS.validate(profiles, data.buildings):
		push_error("A valid opening profile file is required before baking.")
		quit(1)
		return
	var finishes := {}
	if FileAccess.file_exists(DIRECTORY+"finishes.json"):
		var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY+"finishes.json"))
		if not catalog is Dictionary or catalog.get("schema","") != "rva-church-hill-finishes/1":
			push_error("Invalid facade finish catalog")
			quit(1)
			return
		finishes = catalog.decisions
	var visual_roofs := {}
	var sampled_roofs := {}
	var raised_fronts := {}
	var short_shells := {}
	if FileAccess.file_exists(DIRECTORY+"visual_roofs.json"):
		var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY+"visual_roofs.json"))
		if not catalog is Dictionary or catalog.get("schema","")!="rva-church-hill-visual-roofs/1" or not catalog.get("visual_only",false):
			push_error("Invalid visual roof catalog")
			quit(1)
			return
		var mapped := {}
		for building: Dictionary in data.buildings:
			mapped[building.id] = building
		for addition: Dictionary in catalog.additions:
			if (not mapped.has(addition.building_id) or not addition.building_id in catalog.scope or
					visual_roofs.has(addition.building_id) or not ROOFS.valid(addition,mapped[addition.building_id])):
				push_error("Visual roof no longer matches its base shell")
				quit(1)
				return
			for wall_id: String in addition.front_wall_ids:
				if finishes.get(wall_id,{}).get("style","")!="commercial_grid":
					push_error("Raised roof requires two matching reviewed frontages")
					quit(1)
					return
				raised_fronts[wall_id] = addition
			visual_roofs[addition.building_id] = addition
		for record: Dictionary in catalog.get("replacements",[]):
			var id: String = record.building_id
			if not mapped.has(id) or id not in catalog.scope or visual_roofs.has(id) or short_shells.has(id):
				push_error("Invalid or duplicate short roof decision")
				quit(1)
				return
			var target := SHORT_ROOFS.prepare(record,mapped[id])
			if target.is_empty():
				push_error("Short roof no longer matches its mapped outline")
				quit(1)
				return
			short_shells[id] = target
		for record: Dictionary in catalog.get("raised_roofs", []):
			var id: String = record.building_id
			if not mapped.has(id) or not id in catalog.scope or visual_roofs.has(id) or short_shells.has(id) or sampled_roofs.has(id):
				push_error("Invalid or duplicate sampled roof decision")
				quit(1)
				return
			if record.has("continued_brick_wall_id") and finishes.get(record.continued_brick_wall_id, {}).get("style") != "plain_brick":
				push_error("Sampled roof must continue its reviewed brick wall")
				quit(1)
				return
			sampled_roofs[id] = record
	var shell_bake := SHORT_ROOFS.bake(short_shells.values())
	if shell_bake.has("error"):
		push_error(shell_bake.error)
		quit(1)
		return
	output = Node3D.new()
	output.name = "ChurchHillFacades"
	for name: String in ["Photographic","PhotoTrial","Fallback","Hybrid","OpenFACADES","OriginalHeight"]:
		var child := Node3D.new()
		child.name = name
		output.add_child(child)
	var photographed := {}
	var photo_buildings := {}
	for photo: Dictionary in data.photographic_walls:
		if sampled_roofs.has(photo.building_id):
			push_error("Sampled roof needs reviewed photo projections before using those walls")
			quit(1)
			return
		if short_shells.has(photo.building_id):
			push_error("Reviewed short shell needs a new projection for photographic walls")
			quit(1)
			return
		var comparison_only: bool = finishes.get(photo.wall_id,{}).get("style","")=="commercial_grid"
		photo_surface(photo,false,comparison_only)
		informed_color(photo.wall,photo.color,output.get_node("PhotoTrial" if comparison_only else "Photographic"),photo.get("inferred_fill_texture",""),photo.get("fill_tile_size_m",1.0))
		photographed[photo.wall_id] = photo
		photo_buildings[photo.building_id] = photo
		if not comparison_only and photo.get("hybrid_height_m") != null:
			for building: Dictionary in data.buildings:
				if building.id == photo.building_id:
					if not preload("res://tools/facade_portico.gd").new().bake(photo,building,output.get_node("Hybrid")):
						photo_surface(photo,true)
					hybrid_shell(photo,building)
	# Existing batcher groups reusable boxes by material in each 126 m visual chunk.
	var chunks := {}
	var wall_count := 0
	var upper_plateaus := 0
	var blue_roofs := 0
	var segmented_roofs := 0
	for building: Dictionary in data.buildings:
		if sampled_roofs.has(building.id) and not ROOFS.bake_sampled_raise(sampled_roofs[building.id], building, output.get_node("Hybrid")):
			output.free()
			push_error("Sampled roof failed the mapped footprint or triangle checks")
			quit(1)
			return
		if visual_roofs.has(building.id):
			ROOFS.bake(visual_roofs[building.id],output.get_node("Hybrid"))
		var short: Dictionary = short_shells.get(building.id,{})
		var split: bool = not short.is_empty() and short.record.has("high_roof_m")
		var blue: bool = not short.is_empty() and short.record.has("blue_surfaces")
		if not short.is_empty() and short.record.has("segmented_roof"):
			if not ROOFS.bake_sampled_raise(short.record, building, output.get_node("Hybrid")):
				output.free()
				push_error("Measured roof sections failed their footprint or triangle checks")
				quit(1)
				return
			segmented_roofs += 1
		if blue:
			var front: Dictionary = building.walls[0]
			if not profiles.has(front.id) or not ROOFS.bake_blue_front(front,profiles[front.id],short.record,output.get_node("Hybrid")):
				output.free()
				push_error("Invalid measured blue-house frontage")
				quit(1)
				return
			ROOFS.bake_blue_sections(short.record,output.get_node("Hybrid"))
			blue_roofs += 1
		elif split:
			if not ROOFS.bake_upper_plateau(short.record,output.get_node("Hybrid")):
				output.free()
				push_error("Invalid reviewed upper plateau")
				quit(1)
				return
			upper_plateaus += 1
			var revised := building.duplicate(true)
			for facade: Dictionary in revised.walls:
				facade.roof_m = short.record.high_roof_m if facade.edge in short.record.high_front_edges else short.record.roof_m
			OPENINGS.bake(revised,output.get_node("Hybrid"),profiles)
		elif short.is_empty():
			OPENINGS.bake(building, output.get_node("Hybrid"), profiles)
		if building.id in data.baseline_authored_ids:
			continue
		for wall: Dictionary in building.walls:
			if wall.shared or wall.ring != 0:
				continue
			var sampled_front: bool = sampled_roofs.has(building.id) and sampled_roofs[building.id].support.has("flat_m") \
				and wall.street_facing and wall.length_m >= 3.0
			if sampled_front:
				ROOFS.bake_sampled_front(wall, sampled_roofs[building.id], output.get_node("Hybrid"))
			if wall.id in sampled_roofs.get(building.id, {}).get("masonry_base_wall_ids", []):
				var masonry_frame := OPENINGS.wall_frame(wall, output.get_node("Hybrid"))
				OPENINGS.grade_skin(masonry_frame, wall, ROOFS.sampled_masonry(), .025, 2.1)
			if blue:
				var plinth := wall.duplicate()
				plinth.roof_m = short.record.roof_m
				if finishes.has(wall.id):
					plinth.uncapped_siding = true
					OPENINGS.bake_finish(plinth,output.get_node("Hybrid"),finishes[wall.id])
				else:
					var blue_frame := OPENINGS.wall_frame(plinth,output.get_node("Hybrid"))
					OPENINGS.grade_skin(blue_frame,plinth,OPENINGS.blue_siding(),.022,1.0)
			elif not short.is_empty():
				if finishes.has(wall.id):
					var lowered := wall.duplicate()
					var front_roofs: Dictionary = short.record.get("frontage_roofs_m", {})
					lowered.roof_m = short.record.high_roof_m if split and wall.edge in short.record.high_front_edges else front_roofs.get(wall.id, short.record.roof_m)
					lowered.reviewed_shutter = short.record.get("shutter_wall_id") == wall.id
					OPENINGS.bake_finish(lowered,output.get_node("Hybrid"),finishes[wall.id])
					OPENINGS.bake_finish(wall,output.get_node("OriginalHeight"),finishes[wall.id])
					wall_count += 1
					continue
				# Only the original-height modes keep the unreviewed templates.
			if not blue and finishes.has(wall.id):
				var decision: Dictionary = finishes[wall.id]
				var style: String = decision.style
				if sampled_roofs.get(building.id, {}).get("continued_brick_wall_id") == wall.id:
					var continued := wall.duplicate()
					continued.uncapped_brick = true
					OPENINGS.bake_finish(continued, output.get_node("Hybrid"), decision)
					OPENINGS.bake_finish(wall, output.get_node("OriginalHeight"), decision)
					wall_count += 1
					continue
				var hybrid_only := style in ["commercial_grid","siding_return"]
				var adjusted := wall.duplicate()
				if raised_fronts.has(wall.id):
					var roof: Dictionary = raised_fronts[wall.id]
					adjusted.roof_m = roof.roof_m
					adjusted.grid_base_m = roof.grid_base_m
					adjusted.visual_grid_rows = roof.visual_grid_rows
					adjusted.short_base_glazing = roof.short_base_glazing
				var finish_variant := "OriginalHeight" if sampled_front else ("Hybrid" if hybrid_only else "Fallback")
				OPENINGS.bake_finish(adjusted,output.get_node(finish_variant),decision)
				if not hybrid_only:
					wall_count += 1
					continue
			if not photo_buildings.has(building.id) and (not wall.street_facing or wall.length_m < 3):
				continue
			var use_original_height: bool = not short.is_empty() or sampled_front
			var fallback := "OriginalHeight" if use_original_height else "Fallback"
			var details := wall_details(wall, chunks, fallback)
			if photo_buildings.has(building.id):
				# No invented windows behind masked photographic windows. Keep a
				# simple matching masonry substrate for missing regions.
				var bottom := minf(wall.base_m[0], wall.base_m[1]) - 0.10
				details.skin(wall.length_m,bottom,wall.roof_m,"red_brick")
				if not photographed.has(wall.id):
					var info: Dictionary = photo_buildings[building.id]
					var comparison_only: bool = finishes.get(wall.id,{}).get("style","")=="commercial_grid"
					informed_color(wall,info.color,output.get_node("PhotoTrial" if comparison_only else "Photographic"),info.get("inferred_fill_texture",""),info.get("fill_tile_size_m",1.0))
			else:
				bake_procedural_wall(building, wall, details, wall.roof_m)
				var heights: Dictionary = short.get("record", {}).get("frontage_roofs_m", {})
				if heights.has(wall.id):
					bake_procedural_wall(building, wall, wall_details(wall, chunks, "Hybrid"), heights[wall.id])
			wall_count += 1
	for details: RefCounted in chunks.values():
		for finish: String in details.boxes:
			details.bake_boxes(finish,details.boxes[finish])
		for mesh in details.root.get_children():
			mesh.visibility_range_end = 220
	for attribute: Dictionary in data.get("openfacades_attributes",[]):
		if attribute.status != "inferred":
			continue
		for building: Dictionary in data.buildings:
			if building.id != attribute.building_id or building.id in data.baseline_authored_ids:
				continue
			for wall: Dictionary in building.walls:
				if wall.street_facing and not wall.shared and wall.length_m >= 3:
					informed_color(wall,attribute.color,output.get_node("OpenFACADES"))
	# Optional photo-informed frames are supplied only with explicit inferred metadata.
	# A deliberately empty Hybrid node is retained when no reliable features exist.
	output.set_meta("photographic_walls",data.photographic_walls.size())
	output.set_meta("fallback_walls",wall_count)
	output.set_meta("reviewed_finish_walls",finishes.size())
	output.set_meta("reviewed_visual_roofs",visual_roofs.size())
	output.set_meta("sampled_raised_roofs", sampled_roofs.size() + segmented_roofs)
	output.set_meta("reviewed_upper_plateaus",upper_plateaus)
	output.set_meta("reviewed_blue_roofs",blue_roofs)
	output.set_meta("short_roof_meshes",shell_bake.meshes)
	output.set_meta("short_roof_reports",shell_bake.reports)
	output.set_meta("collision_objects_added",0)
	var probes := []
	for photo: Dictionary in data.photographic_walls:
		var wall: Dictionary = photo.wall
		var point := (flat(wall.a_xz)+flat(wall.b_xz))*0.5
		point.y = minf(wall.roof_m-1.0,(wall.base_m[0]+wall.base_m[1])*0.5+4.0)
		probes.append({"point":point,"normal":flat(wall.outward_xz),"wall_id":wall.id})
	output.set_meta("wall_geometry_probes",probes)
	if not frontage_surfaces():
		output.free()
		quit(1)
		return
	var cells := save_chunks()
	output.set_meta("facade_chunks",cells)
	var index := []
	for entry: Dictionary in cells:
		index.append({"path":entry.path,"variant":entry.variant,"bounds_xz":[entry.bounds.position.x,entry.bounds.position.y,entry.bounds.size.x,entry.bounds.size.y]})
	var index_file := FileAccess.open(DIRECTORY+"index.json",FileAccess.WRITE)
	index_file.store_string(JSON.stringify({"schema":"rva-facade-chunks/1","chunks":index,"shell_meshes":shell_bake.meshes},"  "))
	index_file.close()
	own_all(output,output)
	var scene := PackedScene.new()
	if scene.pack(output) != OK or ResourceSaver.save(scene,DIRECTORY+"facades.tscn") != OK:
		push_error("Could not bake optional facade layer")
		quit(1)
		return
	print("PASS: Baked ",data.photographic_walls.size()," photographic walls and ",wall_count," procedural substrates in ",chunks.size()," visual chunks. No collisions added.")
	output.free()
	quit()
