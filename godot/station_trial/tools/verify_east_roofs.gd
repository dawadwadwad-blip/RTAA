extends SceneTree
const BASE = "res://assets/ch_photo/"
func read(path):
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _initialize():
	var profiles=read("res://../../data/east_roof_profiles.json")
	var manifest=read(BASE+"manifest.json")
	var sites={}
	for path in ["outputs/church-hill-all/bake.json","data/church_hill_pilot_v3.json"]:
		for b in read("res://../../"+path).buildings:sites[b.id]=b
	for name in DirAccess.get_files_at(ProjectSettings.globalize_path("res://").path_join("../../data/ch_reconstruction").simplify_path()):
		if name.ends_with(".json"):
			var records=read("res://../../data/ch_reconstruction/"+name)
			for id in records:
				if records[id].has("b"): sites[id]=records[id].b
	var count=0
	var failures=0
	var triangles=0
	for key in manifest.chunks:
		var rec=manifest.chunks[key]
		var targets=rec.ids.filter(func(id):return profiles.has(id))
		if targets.is_empty():continue
		var chunk=load(rec.path).instantiate()
		var hulls={}
		for col in chunk.get_node("Footprints").get_children():
			var vertices={}
			for p in col.shape.points:vertices[(p+col.position)]=true
			hulls[col]=vertices
		var meshes=[]
		for level in 3:
			var vertices={}
			for mi in chunk.get_node("LOD%d"%level).get_children():
				if mi is MeshInstance3D:
					for p in mi.mesh.get_faces():vertices[(mi.transform*p)]=true
			meshes.append(vertices)
		for id in targets:
			var b=sites[id]
			var local=Vector3(b.world_cx,b.ground_y,b.world_cz)-chunk.position
			if manifest.exterior_review[id]!="verified_exterior":failures+=1
			for row in profiles[id].faces:
				triangles+=1
				var points=[]
				for p in row:
					var pt=(Vector3(p[0],p[1],p[2])+local)
					points.append(pt)
					for mesh in meshes:
						if not mesh.has(pt):
							var dist=INF
							for v in mesh:dist=minf(dist,v.distance_to(pt))
							if dist<=.0001:continue
							print("Missing visual ",id," ",pt," dist=",dist)
							failures+=1
				var found=false
				for hull in hulls.values():
					if points.all(func(pt):return hull.keys().any(func(q):return q.distance_to(pt)<=.0001)):
						found=true
						break
				if not found:
					print("Missing hull ",id," ",points)
					failures+=1
			count+=1
		chunk.free()
	print("East roofs ",count," expected ",profiles.size()," faces ",triangles," errors ",failures)
	quit(1 if failures or count!=profiles.size() else 0)
