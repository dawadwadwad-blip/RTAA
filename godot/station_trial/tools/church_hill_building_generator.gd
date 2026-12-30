extends RefCounted
## Parameterized deterministic Church Hill building generator.
## Accepts GIS footprint polygon, height, architectural classification, facade parameters,
## seed, and LOD level (0, 1, 2). Outputs a batched Node3D with exact triangle/material stats.

const Kit := preload("res://tools/church_hill_component_kit.gd")

static func generate(spec: Dictionary, shared_mats: Dictionary, lod: int = 0) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec.get("seed", 4100))

	var pts_raw: Array = spec.get("pts_xz_local", [])
	var poly := PackedVector2Array()
	for p in pts_raw:
		poly.append(Vector2(float(p[0]), float(p[1])))
	if poly.size() < 3:
		return Node3D.new()
	if _signed_area(poly) < 0.0:
		poly.reverse()

	var height_m := float(spec.get("height_m", 8.4))
	var wall_col := Color.html(String(spec.get("wall_color", "#9e5942")))
	var trim_col := Color.html(String(spec.get("trim_color", "#e6dfd1")))
	var door_col := Color.html(String(spec.get("door_color", "#3a4a3f")))
	var arch_class := String(spec.get("arch_class", "italianate_rowhouse"))
	var porch_type := String(spec.get("porch_type", "full_covered"))
	var win_style := String(spec.get("window_style", "2over2"))
	var cornice_style := String(spec.get("cornice_style", "bracketed"))
	var roof_style := String(spec.get("roof_style", "standing_seam"))
	var bay_count := maxi(2, int(spec.get("bay_count", 3)))

	var wall_mat := "clapboard" if arch_class == "frame_clapboard" else "brick"
	var roof_col := Color(0.28, 0.30, 0.33) if roof_style == "slate" else (Color(0.36, 0.38, 0.40) if roof_style == "standing_seam" else Color(0.42, 0.40, 0.38))

	var sts := Kit.make_surfaces()
	var n := poly.size()
	var best_edge_idx := 0
	var best_edge_len := 0.0

	# Extrude footprint walls (18: wall_brick_bond or 19: wall_clapboard_siding)
	for i in range(n):
		var a := poly[i]
		var c := poly[(i + 1) % n]
		var edge := c - a
		var elen := edge.length()
		if elen < 0.15:
			continue
		if elen > best_edge_len:
			best_edge_len = elen
			best_edge_idx = i
		var nrm_2d := Vector2(edge.y, -edge.x) / elen
		var nrm := Vector3(nrm_2d.x, 0.0, nrm_2d.y)
		# Slight deterministic color variation across faces
		var tint := wall_col.lightened(rng.randf_range(-0.025, 0.025))
		Kit.add_quad_xf(
			sts[wall_mat], Transform3D.IDENTITY,
			Vector3(a.x, -0.4, a.y), Vector3(c.x, -0.4, c.y),
			Vector3(c.x, height_m, c.y), Vector3(a.x, height_m, a.y),
			nrm, tint, 0.35
		)
		# Parapet lip
		Kit.add_quad_xf(
			sts["trim"], Transform3D.IDENTITY,
			Vector3(a.x, height_m, a.y) + nrm * 0.05, Vector3(c.x, height_m, c.y) + nrm * 0.05,
			Vector3(c.x, height_m + 0.32, c.y) + nrm * 0.05, Vector3(a.x, height_m + 0.32, a.y) + nrm * 0.05,
			nrm, trim_col
		)

	# Roof triangulation
	var tris := Geometry2D.triangulate_polygon(poly)
	for t in range(0, tris.size(), 3):
		var v0 := Vector3(poly[tris[t]].x, height_m, poly[tris[t]].y)
		var v1 := Vector3(poly[tris[t + 1]].x, height_m, poly[tris[t + 1]].y)
		var v2 := Vector3(poly[tris[t + 2]].x, height_m, poly[tris[t + 2]].y)
		var cr := (v1 - v0).cross(v2 - v0)
		var rst: SurfaceTool = sts["roof"]
		rst.set_color(roof_col)
		rst.set_normal(Vector3.UP)
		rst.set_uv(Vector2(v0.x, v0.z) * 0.25)
		rst.add_vertex(v0)
		rst.set_color(roof_col)
		rst.set_normal(Vector3.UP)
		if cr.y >= 0.0:
			rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)
			rst.set_color(roof_col); rst.set_normal(Vector3.UP); rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
		else:
			rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
			rst.set_color(roof_col); rst.set_normal(Vector3.UP); rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)

	# Dress primary street-facing facade
	var fa := poly[best_edge_idx]
	var fc := poly[(best_edge_idx + 1) % n]
	var fedge := fc - fa
	var flen := fedge.length()
	var fdir := fedge / flen
	var fnrm2 := Vector2(fedge.y, -fedge.x) / flen
	var fmid := (fa + fc) * 0.5
	var basis_x := Vector3(fdir.x, 0.0, fdir.y)
	var basis_z := Vector3(fnrm2.x, 0.0, fnrm2.y)
	var f_xf := Transform3D(Basis(basis_x, Vector3.UP, basis_z), Vector3(fmid.x, 0.0, fmid.y))

	# Cornice on primary facade
	Kit.add_cornice(sts, f_xf, flen, height_m, cornice_style, trim_col, lod)

	# Porch on primary facade
	Kit.add_porch(sts, f_xf, flen, 0.78, porch_type, trim_col, lod)

	# Optional 2-story canted bay on wide Victorian bay rowhouses
	var use_bay := (arch_class == "victorian_bay_rowhouse" and flen >= 6.8)
	if use_bay:
		Kit.add_canted_bay(sts, f_xf, flen * 0.22, 0.85, height_m - 1.5, wall_mat, wall_col, trim_col, lod)

	# Ground-floor entry door + upper/lower windows
	var bays := clampi(bay_count, 2, maxi(2, int(flen / 2.2)))
	var door_bay := 0 if bays >= 2 else 0
	for b in range(bays):
		var bx := -flen * 0.36 + (flen * 0.72) * (float(b) / maxf(1.0, float(bays - 1)))
		if use_bay and bx > flen * 0.05:
			continue
		if b == door_bay:
			var is_dbl := (arch_class == "victorian_bay_rowhouse" or arch_class == "civic_brick")
			Kit.add_door(sts, f_xf, Vector3(bx, 1.85, 0.0), 1.15 if is_dbl else 0.96, 2.15, is_dbl, door_col, trim_col, lod)
		else:
			var gw := 1.85 if win_style == "storefront" else 1.00
			var gh := 2.35 if win_style == "storefront" else 1.55
			Kit.add_window(sts, f_xf, Vector3(bx, 2.25, 0.0), gw, gh, win_style, trim_col, wall_col, lod)

		# Upper floor window
		Kit.add_window(sts, f_xf, Vector3(bx, minf(height_m - 1.9, 5.45), 0.0), 0.96, 1.52, win_style if win_style != "storefront" else "2over2", trim_col, wall_col, lod)

	# Rooftop chimney
	Kit.add_chimney(sts, Vector3(fmid.x - basis_z.x * 2.2, height_m, fmid.y - basis_z.z * 2.2), 1.65, wall_col, trim_col, lod)

	# Assemble Node3D with one MeshInstance3D per non-empty material surface
	var node := Node3D.new()
	node.name = "%s_LOD%d" % [String(spec.get("id", "CH")), lod]
	var total_tris := 0
	var total_verts := 0
	var mat_count := 0

	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var arr := mesh.surface_get_arrays(0)
		var v_arr: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if v_arr.size() < 3:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Surf_" + k
		mi.mesh = mesh
		mi.material_override = shared_mats[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod <= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
		total_verts += v_arr.size()
		total_tris += int(v_arr.size() / 3)
		mat_count += 1

	node.set_meta("id", spec.get("id", ""))
	node.set_meta("seed", int(spec.get("seed", 4100)))
	node.set_meta("lod", lod)
	node.set_meta("triangles", total_tris)
	node.set_meta("vertices", total_verts)
	node.set_meta("materials", mat_count)
	return node

static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5
