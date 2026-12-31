extends SceneTree
## Audit actual 3D mesh faces, normals, vertical thickness, and nearby nodes
## around the South 9th, South 10th, and South Sheppard crossings.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

var world: Node3D
var stream: Node
var out_path: String = ""

var sites := [
	{"id": "s9th", "center": Vector3(-1512.0, 27.1, -552.0), "radius": 38.0},
	{"id": "s10th", "center": Vector3(-1411.0, 25.7, -470.0), "radius": 38.0},
	{"id": "ssheppard", "center": Vector3(-5126.5, 63.0, -2185.0), "radius": 30.0},
]


func _initialize() -> void:
	out_path = OS.get_environment("AUDIT_OUT")
	if out_path.is_empty():
		out_path = "res://outputs/crossing_structure_audit.json"
	run.call_deferred()


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func _collect_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.visible:
			out.append(mi)
	for child in node.get_children():
		_collect_meshes(child, out)


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	var driver := world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 180.0
		stream.unload_margin_m = 30.0

	var report := {"sites": []}
	for site: Dictionary in sites:
		var center: Vector3 = site.center
		var radius: float = site.radius
		if stream != null:
			stream.load_now(center)
		await ticks(6)

		var meshes: Array = []
		_collect_meshes(world, meshes)
		var hits := {}
		var cx := center.x
		var cz := center.z
		for mi: MeshInstance3D in meshes:
			var aabb := mi.global_transform * mi.get_aabb()
			var rect := Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z)
			var probe_rect := Rect2(cx - radius, cz - radius, radius * 2.0, radius * 2.0)
			if not rect.intersects(probe_rect):
				continue
			var m := mi.mesh
			var up_faces := 0
			var down_faces := 0
			var vert_faces := 0
			var slope_faces := 0
			var min_y := 99999.0
			var max_y := -99999.0
			var xf := mi.global_transform
			var mat_names := []
			for s in m.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat != null:
					var mn := mat.resource_name if not mat.resource_name.is_empty() else mat.get_class()
					if not mat_names.has(mn):
						mat_names.append(mn)
				var arr := m.surface_get_arrays(s)
				if arr.is_empty():
					continue
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				var tri_count := idxs.size() / 3 if not idxs.is_empty() else verts.size() / 3
				for t in tri_count:
					var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
					var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
					var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
					var v0 := xf * verts[i0]
					var v1 := xf * verts[i1]
					var v2 := xf * verts[i2]
					var tc := (v0 + v1 + v2) / 3.0
					if absf(tc.x - cx) > radius or absf(tc.z - cz) > radius:
						continue
					var n := (v1 - v0).cross(v2 - v0).normalized()
					if n.is_zero_approx():
						continue
					if n.y > 0.85:
						up_faces += 1
					elif n.y < -0.5:
						down_faces += 1
					elif absf(n.y) < 0.25:
						vert_faces += 1
					else:
						slope_faces += 1
					min_y = minf(min_y, minf(v0.y, minf(v1.y, v2.y)))
					max_y = maxf(max_y, maxf(v0.y, maxf(v1.y, v2.y)))
			var total := up_faces + down_faces + vert_faces + slope_faces
			if total == 0:
				continue
			var key := str(mi.get_path())
			# shorten path
			var p := key.replace("/root/RichmondFreeDrive/", "")
			hits[p] = {
				"up": up_faces,
				"down": down_faces,
				"vert": vert_faces,
				"slope": slope_faces,
				"total": total,
				"min_y": snappedf(min_y, 0.01),
				"max_y": snappedf(max_y, 0.01),
				"mats": mat_names,
			}
		print("SITE ", site.id, " mesh_count=", hits.size())
		for k in hits.keys():
			print("  ", k, " => ", hits[k])
		report.sites.append({"id": site.id, "center": [cx, center.y, cz], "radius": radius, "meshes": hits})

	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("AUDIT_DONE ", out_path)
	quit()
