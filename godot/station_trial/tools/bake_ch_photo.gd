extends SceneTree
## Bake from the resolved Free Drive cells (including their active hill cache and
## landmark corrections), never from a preview grid. Input cells stay untouched.
const WORLD := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const OUT := "res://assets/ch_photo/"
const ExteriorGate = preload("res://tools/ch_exterior_gate.gd")
const GEN := "res://tools/ch_reconstruct.gd"
const Site := preload("res://tools/north22_studio.gd")
var repo := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
var data := {}
var specs := {}
var manifest := {"cells":{}, "chunks":{}, "sites":{}, "omitted":[], "sources":{}}
var previous := {}
var rebuilt := 0
var errors := 0
var scan := OS.get_cmdline_user_args().has("--scan")

func _initialize():
	run.call_deferred()

func read_json(path:String):
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func run():
	var begin := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for src in ["outputs/church-hill-all/bake.json","data/church_hill_pilot_v3.json"]:
		if not FileAccess.file_exists(repo.path_join(src)):continue
		for b in read_json(repo.path_join(src)).buildings:
			data[b.id]=b
	if scan:
		for id in OS.get_cmdline_user_args().slice(1):specs[id]={}
	else:
		var dir := repo.path_join("data/ch_reconstruction")
		for name in DirAccess.get_files_at(dir):
			if not name.ends_with(".json"):continue
			var records=read_json(dir.path_join(name))
			if not records is Dictionary:
				push_error("Expected object in "+name);quit(1);return
			for id in records:
				if not id.begins_with("CH-"):continue
				if specs.has(id):
					push_error("Duplicate "+id);quit(1);return
				specs[id]=records[id]
				if records[id].has("b"):data[id]=records[id].b
		var infill=repo.path_join("data/ch_26_massing.json")
		if FileAccess.file_exists(infill):
			var rows=read_json(infill)
			for id in rows:
				assert(not specs.has(id))
				specs[id]=rows[id]
				data[id]=rows[id].b
	if not scan:
		var profiles=read_json(repo.path_join("data/east_roof_profiles.json"))
		for id in profiles:
			if not specs.has(id):
				push_error("Unknown roof site "+id);quit(1);return
			specs[id].east_profile=profiles[id]
	if specs.is_empty():
		push_error("No reconstruction specs");quit(1);return
	if not scan:
		manifest.exterior_review={}
		var tones=read_json(repo.path_join("data/east_roof_tints.json"))
		for id in specs:
			if not data.has(id) or data[id].id!=id:
				push_error("Missing or mismatched footprint "+id);quit(1);return
			var ok=ExteriorGate.verified(data[id],specs[id])
			manifest.exterior_review[id]="verified_exterior" if ok else "shell_only"
			if not ok:specs[id]=ExteriorGate.shell(data[id],specs[id])
			elif tones.has(id) and not specs[id].has("roof_tint"):
				# Preserve the two street-photo red roofs, even in deep aerial shade.
				if id not in ["CH-746447674","CH-746447821"]:
					specs[id].roof_tint=tones[id].tint
		var builder=load(GEN)
		if not builder or not builder.can_instantiate():
			push_error("Cannot load "+GEN);quit(1);return
	OS.set_environment("RVA_FACADE_MODE","procedural")
	if FileAccess.file_exists(OUT+"manifest.json"):previous=read_json(OUT+"manifest.json")
	var world=load(WORLD).instantiate()
	var driver=world.get_node("FreeDrive")
	driver.set_meta("base_map_only",true)
	driver.network.spawn_xz=[55.89,154.46]
	driver.network.spawn_direction_xz=[0.78,0.63]
	driver.campaign_path="user://ch_bake_unused.json"
	root.add_child(world)
	await driver.session_ready
	var stream=world.get_node("GISLayers")
	stream.load_now(Vector3(120,32,95))
	var remaining := specs.keys()
	for entry in stream.cells:
		if entry.kind!="buildings":continue
		var candidates := {}
		for id in remaining:
			if not data.has(id):continue
			var b:Dictionary=data[id]
			if not entry.bounds.grow(0.5).has_point(Vector2(b.world_cx,b.world_cz)):continue
			var ring:=PackedVector2Array()
			for p in b.pts_xz_local:ring.append(Vector2(b.world_cx+p[0],b.world_cz+p[1]))
			var area:=0.0
			for j in ring.size():area+=ring[j].cross(ring[(j+1)%ring.size()])
			b.area_m2=absf(area)*0.5
			var bounds:=Rect2(ring[0],Vector2.ZERO)
			for p in ring:bounds=bounds.expand(p)
			# Separate GIS porch extrusions are solid. Clip their triangles along
			# with the house only where a photographed porch replaces them.
			var porch:=PackedVector2Array()
			for xy in specs[id].get("porch_shell",[]):
				porch.append(Vector2(xy[0],xy[1]))
				bounds=bounds.expand(porch[-1])
			candidates[id]={"porch":porch,"polygon":ring,"bounds":bounds.grow(0.36),"hits":0,"roof":0,"total":0}
		if candidates.is_empty():continue
		if not stream.resident_layer(entry.path):
			var center:Vector2=entry.bounds.get_center()
			stream.load_now(Vector3(center.x,0,center.y))
		var layer=stream.resident_layer(entry.path)
		if not layer:continue
		var tile:String=entry.path.get_file().get_basename().trim_prefix("buildings_")
		var node=layer.get_node_or_null(tile+"/"+tile)
		if not node or not node.mesh:continue
		var ids:=bake_cell(layer,node,candidates,entry.path)
		if not scan and manifest.cells.has(entry.path):
			var resolved:String=stream._source(entry.path)
			manifest.cells[entry.path].resolved=resolved
			manifest.sources[resolved]=FileAccess.get_md5(resolved)
		for id in ids:remaining.erase(id)
	if not scan:
		var additions:={}
		for id in remaining.duplicate():
			if not specs[id].get("extension",false):continue
			var b=data[id]
			var key="street26_%d_%d"%[floori(b.world_cx/64),floori(b.world_cz/64)]
			if not additions.has(key):additions[key]=[]
			additions[key].append(id)
			remaining.erase(id)
		manifest.extension=[]
		for key in additions:
			var record=bake_chunk(key,additions[key])
			if record.is_empty():
				errors+=1
				continue
			manifest.chunks[key]=record
			manifest.extension.append(record.path)
			for id in additions[key]:manifest.sites[id]={"path":record.path,"additional":true}
	manifest.omitted=remaining
	print("UNREGISTERED ",remaining)
	if not scan and not errors and remaining.is_empty() and not manifest.cells.is_empty():
		for path in [WORLD,"res://free_drive.gd","res://tools/gis_pilot_stream.gd","res://assets/rva_gis/hill_cache/manifest.json"]:
			if FileAccess.file_exists(path):manifest.sources[path]=FileAccess.get_md5(path)
		var f:=FileAccess.open(OUT+"manifest.json",FileAccess.WRITE)
		f.store_string(JSON.stringify(manifest,"  "));f.close()
		print("BAKED ",manifest.sites.size()," buildings, ",manifest.chunks.size()," chunks, ",rebuilt," rebuilt, ",Time.get_ticks_msec()-begin," ms")
	world.queue_free()
	await process_frame
	quit(1 if errors or not remaining.is_empty() else 0)

func owner_of(a:Vector2,b:Vector2,c:Vector2,sites:Dictionary,margin:float)->String:
	var m:=(a+b+c)/3.0
	for id in sites:
		var s:Dictionary=sites[id]
		if not s.bounds.has_point(m):continue
		if not s.porch.is_empty() and Site.contains(m,s.porch,margin) and Site.contains(a,s.porch,margin) and Site.contains(b,s.porch,margin) and Site.contains(c,s.porch,margin):
			return id
		if Site.contains(m,s.polygon,margin) and Site.contains(a,s.polygon,margin) and Site.contains(b,s.polygon,margin) and Site.contains(c,s.polygon,margin):
			return id
	return ""

func clip(node:MeshInstance3D,sites:Dictionary,signs:=false)->ArrayMesh:
	var result:=ArrayMesh.new()
	for i in node.mesh.get_surface_count():
		var arrays:=node.mesh.surface_get_arrays(i)
		var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var indices:=PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX]!=null:indices=arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():indices=PackedInt32Array(range(vertices.size()))
		var flat:=PackedVector2Array()
		for point in vertices:
			var p:=node.global_transform*point
			flat.append(Vector2(p.x,p.z))
		var keep:=PackedInt32Array()
		for k in range(0,indices.size(),3):
			var a:=indices[k];var b:=indices[k+1];var c:=indices[k+2]
			var id:=owner_of(flat[a],flat[b],flat[c],sites,0.34 if signs else 0.20)
			if id.is_empty():
				keep.append(a);keep.append(b);keep.append(c)
			elif not signs:
				sites[id].hits+=1
				sites[id].roof+=absf((flat[b]-flat[a]).cross(flat[c]-flat[a]))*0.5
		if keep.is_empty():continue
		arrays[Mesh.ARRAY_INDEX]=keep
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		result.surface_set_material(result.get_surface_count()-1,node.mesh.surface_get_material(i))
	return result

func bake_cell(layer:Node3D,node:MeshInstance3D,sites:Dictionary,path:String)->Array:
	var shell:=clip(node,sites)
	var active:={}
	for id in sites:
		var s:Dictionary=sites[id]
		print("REGISTER ",id," ",s.hits," triangles, projected area ",snappedf(s.roof,0.01)," vs ",data[id].area_m2)
		if s.hits>=6 and s.roof>=0.80*data[id].area_m2:active[id]=s
	if active.is_empty() or scan:return active.keys()
	if active.size()!=sites.size():shell=clip(node,active)
	var wrapper:=Node3D.new()
	wrapper.name="PhotographicArchitecture"
	var cut:=MeshInstance3D.new()
	cut.name="Cut"
	cut.mesh=shell
	wrapper.add_child(cut);cut.owner=wrapper
	cut.set_meta("target",layer.get_path_to(node))
	var colliders:=node.find_children("*","CollisionShape3D",true,false)
	if colliders.size()!=1 or not colliders[0].shape is ConcavePolygonShape3D:
		push_error("Unexpected collision for "+path);errors+=1;wrapper.free();return []
	var src:CollisionShape3D=colliders[0]
	var old:ConcavePolygonShape3D=src.shape
	var shape:=ConcavePolygonShape3D.new()
	shape.backface_collision=old.backface_collision
	var faces:=old.get_faces()
	var keep:=PackedVector3Array()
	for i in range(0,faces.size(),3):
		var a:Vector3=src.global_transform*faces[i]
		var b:Vector3=src.global_transform*faces[i+1]
		var c:Vector3=src.global_transform*faces[i+2]
		var id:=owner_of(Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z),active,0.2)
		if id.is_empty():
			keep.append(faces[i]);keep.append(faces[i+1]);keep.append(faces[i+2])
		else:active[id].total+=1
	for id in active:
		if not active[id].total:
			push_error("No matching existing collision for "+id);errors+=1
	shape.set_faces(keep)
	cut.set_meta("collider",layer.get_path_to(src))
	cut.set_meta("shape",shape)
	cut.set_meta("source_vertices",node.mesh.surface_get_array_len(0))
	var signs:=node.get_parent().get_node_or_null(str(node.name)+"_signs") as MeshInstance3D
	if signs and signs.mesh:
		var filtered:=clip(signs,active,true)
		cut.set_meta("signs",layer.get_path_to(signs))
		cut.set_meta("sign_mesh",filtered)
	var site:=Site.new(active.values().map(func(s):return s.polygon))
	var details:=layer.get_node_or_null("ChurchHillArchitecture")
	if details:
		site.hide_facade_overlays("",details)
		for m in details.find_children("*","MultiMeshInstance3D",true,false):
			var replica:=MultiMeshInstance3D.new()
			replica.multimesh=m.multimesh
			replica.name=m.name
			replica.set_meta("target",layer.get_path_to(m))
			cut.add_child(replica);replica.owner=wrapper
	var buckets:={}
	for id in active:
		var b:Dictionary=data[id]
		var key:="%d_%d"%[floori(b.world_cx/64),floori(b.world_cz/64)]
		if not buckets.has(key):buckets[key]=[]
		buckets[key].append(id)
		manifest.sites[id]={"path":path,"cut_triangles":active[id].hits,"cut_collision_triangles":active[id].total,"projected_m2":active[id].roof,"footprint_m2":b.area_m2}
	var records:=[]
	for key in buckets:
		var chunk_id:String=path.get_file().get_basename()+"_"+key
		var record:=bake_chunk(chunk_id,buckets[key])
		if record.is_empty():errors+=1;continue
		manifest.chunks[chunk_id]=record
		records.append(record.path)
	var packed:=PackedScene.new()
	var revision:=JSON.stringify([path,FileAccess.get_md5(path),active.keys(),FileAccess.get_md5(get_script().resource_path),FileAccess.get_md5("res://assets/rva_gis/hill_cache/manifest.json")]).sha256_text().left(12)
	var dest:=OUT+path.get_file().get_basename()+"_cut_"+revision+".scn"
	if packed.pack(wrapper)!=OK or ResourceSaver.save(packed,dest,ResourceSaver.FLAG_COMPRESS)!=OK:
		push_error("Cannot save "+dest);errors+=1
	wrapper.free()
	manifest.sources[path]=FileAccess.get_md5(path)
	manifest.cells[path]={"cut":dest,"chunks":records}
	return active.keys()




func bake_chunk(key:String,ids:Array)->Dictionary:
	ids.sort()
	var input:=[FileAccess.get_md5("res://tools/ch_exterior_gate.gd"),FileAccess.get_md5(GEN),FileAccess.get_md5("res://tools/ch_franklin05.gd"),FileAccess.get_md5("res://tools/ch_north25.gd"),FileAccess.get_md5("res://tools/ch_franklin03.gd"),FileAccess.get_md5("res://tools/ch_detail.gd"),FileAccess.get_md5(get_script().resource_path)]
	for id in ids:
		input.append([data[id],specs[id]])
		if specs[id].has("street_front"):input.append([FileAccess.get_md5("res://tools/ch_north26_front.gd"),FileAccess.get_md5("res://tools/north26_house.gd"),FileAccess.get_md5("res://tools/ch_north26_cottage.gd")])
		if specs[id].has("block12"):input.append([FileAccess.get_md5("res://tools/ch_north26_block12.gd"),FileAccess.get_md5("res://tools/ch_north26_cottage.gd")])
		if specs[id].has("cottage"):input.append(FileAccess.get_md5("res://tools/ch_north26_cottage.gd"))
		if specs[id].has("north26_house"):input.append(FileAccess.get_md5("res://tools/north26_house.gd"))
	var fingerprint:=JSON.stringify(input).sha256_text()
	var dest:=OUT+key+"_"+fingerprint.left(12)+".scn"
	var last:Dictionary=previous.get("chunks",{}).get(key,{})
	if last.get("hash")==fingerprint and FileAccess.file_exists(dest) and FileAccess.get_md5(dest)==last.get("md5"):return last
	var generator=load(GEN)
	var chunk:=Node3D.new()
	chunk.name=key
	var center:=Vector3.ZERO
	for id in ids:
		var b:Dictionary=data[id]
		center+=Vector3(b.world_cx,b.ground_y,b.world_cz)
	center/=ids.size()
	chunk.position=center
	var body:=StaticBody3D.new()
	body.name="Footprints"
	chunk.add_child(body);body.owner=chunk
	var tris:=[0,0,0]
	var draws:=[0,0,0]
	for lod in 3:
		var branch:=Node3D.new()
		branch.name="LOD%d"%lod
		branch.visible=lod==0
		chunk.add_child(branch);branch.owner=chunk
		var groups:={}
		for id in ids:
			var b:Dictionary=data[id]
			var local:=Vector3(b.world_cx,b.ground_y,b.world_cz)-center
			if lod==0:
				var polygon:=PackedVector2Array()
				for idx in b.pts_xz_local.size():
					# The raised gallery projects beyond the actual front wall.
					if specs[id].get("grace_gallery",false) and idx in [1,2,3,4]:continue
					var pt=b.pts_xz_local[idx]
					polygon.append(Vector2(pt[0],pt[1]))
				var top:=float(specs[id].get("eave",b.eave_height_m))
				var min_grade:=minf(float(b.get("ground_y_min",b.ground_y))-b.ground_y,float(specs[id].get("min_grade",0.0)))
				var bottom:=minf(-1.0,min_grade-0.8)
				var pieces:=Geometry2D.decompose_polygon_in_convex(polygon)
				if specs[id].has("roof_triangles"):
					pieces.clear()
					for face in specs[id].roof_triangles:
						var part:=PackedVector2Array()
						for pt in face:part.append(Vector2(pt[0],pt[1]))
						pieces.append(part)
				var roof_parts: Array = specs[id].east_profile.faces if specs[id].has("east_profile") else pieces
				if roof_parts.is_empty():errors+=1
				for piece in roof_parts:
					var shape:=ConvexPolygonShape3D.new()
					var points:=PackedVector3Array()
					for p in piece:
						if p is Array:
							points.append(Vector3(p[0],bottom,p[2]))
							points.append(Vector3(p[0],p[1],p[2]))
						else:
							points.append(Vector3(p.x,bottom,p.y));points.append(Vector3(p.x,top,p.y))
					shape.points=points
					var collider:=CollisionShape3D.new()
					collider.shape=shape
					collider.position=local
					body.add_child(collider);collider.owner=chunk
			var model:Node3D=generator.build(b,specs[id],lod)
			if not model or not model.get_child_count():
				push_error("Generator returned no geometry for "+id);chunk.free();return {}
			collect(model,Transform3D(Basis.IDENTITY,local),groups,branch,chunk)
			model.free()
		for mat in groups:
			var mi:=MeshInstance3D.new()
			groups[mat].index()
			mi.mesh=groups[mat].commit()
			mi.material_override=mat
			branch.add_child(mi);mi.owner=chunk
			tris[lod]+=mi.mesh.get_faces().size()/3
			draws[lod]+=1
		if not tris[lod]:chunk.free();return {}
	var scene:=PackedScene.new()
	if scene.pack(chunk)!=OK or ResourceSaver.save(scene,dest,ResourceSaver.FLAG_COMPRESS)!=OK:
		chunk.free();return {}
	chunk.free()
	rebuilt+=1
	return {"ids":ids,"path":dest,"hash":fingerprint,"md5":FileAccess.get_md5(dest),"triangles":tris,"surfaces":draws,"bytes":FileAccess.get_size(dest)}

func collect(node:Node3D,parent:Transform3D,groups:Dictionary,branch:Node3D,chunk:Node3D):
	var xf:=parent*node.transform
	if node is MeshInstance3D and node.mesh:
		for i in node.mesh.get_surface_count():
			var mat:Material=node.get_active_material(i)
			if not groups.has(mat):
				groups[mat]=SurfaceTool.new()
				groups[mat].begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[mat].append_from(node.mesh,i,xf)
	elif node is GeometryInstance3D:
		var clone:=node.duplicate()
		clone.transform=xf
		branch.add_child(clone);clone.owner=chunk
	for ch in node.get_children():
		if ch is Node3D:collect(ch,xf,groups,branch,chunk)

