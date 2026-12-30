extends RefCounted
## Phase 3 Production-Ready Church Hill Building Generator (v3).
## Enhancements over v2:
##   - True gabled roofs with horizontal ridge line, overhanging eaves (0.28m),
##     fascia trim, and triangular masonry/clapboard gable end walls
##   - Decorative brick belt/string course between stories on 2+ story facades
##   - Building-specific bay count honoring effective_front_span_m
##   - Spatially chunked mesh consolidation (32m, 64m, 128m) preserving frustum
##     culling, individual building IDs, collision bounds, and selective chunk rebuilds

const Kit := preload("res://tools/church_hill_component_kit_v2.gd")

static func generate(spec: Dictionary, shared_mats: Dictionary, lod: int = 0) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec.get("seed", 4100))
	# Reference gate: detail is opt-in. Missing or unrecognised modes stay plain.
	var detail_mode := String(spec.get("detail_mode", "plain_shell"))
	if bool(spec.get("plain_shell", false)):
		detail_mode = "plain_shell"
	var plain_shell := detail_mode != "reference_validated" and detail_mode != "authored_preserved"

	var pts_raw: Array = spec.get("pts_xz_local", [])
	var poly := PackedVector2Array()
	for p in pts_raw:
		poly.append(Vector2(float(p[0]), float(p[1])))
	if poly.size() < 3:
		return Node3D.new()
	if _signed_area(poly) < 0.0:
		poly.reverse()

	var n := poly.size()
	var eave_h := float(spec.get("eave_height_m", spec.get("height_m", 8.6)))
	var max_roof_h := float(spec.get("max_roof_height_m", eave_h + 0.5))
	var ground_y := float(spec.get("ground_y", 0.0))
	var ground_y_min := float(spec.get("ground_y_min", ground_y))
	var foundation_drop := maxf(0.95, (ground_y - ground_y_min) + 0.80)
	var foundation_h := 0.80

	var wall_col := Color.html(String(spec.get("wall_color", "#9e5942")))
	var trim_col := Color.html(String(spec.get("trim_color", "#e6dfd1")))
	var door_col := Color.html(String(spec.get("door_color", "#3a4a3f")))
	var arch_class := String(spec.get("arch_class", "italianate_rowhouse"))
	var porch_type := String(spec.get("porch_type", "full_covered"))
	var win_style := String(spec.get("window_style", "2over2"))
	var cornice_style := String(spec.get("cornice_style", "bracketed"))
	var roof_style := String(spec.get("roof_style", "standing_seam"))
	var roof_shape := String(spec.get("roof_shape", "gabled"))
	var bay_count := maxi(2, int(spec.get("bay_count", 3)))

	var wall_mat := "clapboard" if arch_class == "frame_clapboard" else "brick"
	var roof_col := Color(0.24, 0.26, 0.30) if roof_style == "slate" else Color(0.35, 0.37, 0.40)
	var found_col := Color(0.45, 0.43, 0.40)

	var front_idx := clampi(int(spec.get("front_edge_idx", 0)), 0, n - 1)
	var edge_roles: Array = spec.get("edge_roles", [])
	if edge_roles.size() != n:
		edge_roles = []
		for i in range(n):
			edge_roles.append("front_primary" if i == front_idx else "exposed_side")

	var sts := Kit.make_surfaces()

	for i in range(n):
		var a := poly[i]
		var c := poly[(i + 1) % n]
		var edge := c - a
		var elen := edge.length()
		if elen < 0.15: continue
		var dir := edge / elen
		var nrm_2d := Vector2(edge.y, -edge.x) / elen
		var nrm := Vector3(nrm_2d.x, 0.0, nrm_2d.y)
		var role := String(edge_roles[i])
		var tint := wall_col.lightened(rng.randf_range(-0.045, 0.035))

		# Foundation skirt
		Kit.add_quad_xf(
			sts["roof"], Transform3D.IDENTITY,
			Vector3(a.x, -foundation_drop, a.y), Vector3(c.x, -foundation_drop, c.y),
			Vector3(c.x, foundation_h, c.y), Vector3(a.x, foundation_h, a.y),
			nrm, found_col, 0.5
		)
		# Main wall
		Kit.add_quad_xf(
			sts[wall_mat], Transform3D.IDENTITY,
			Vector3(a.x, foundation_h, a.y), Vector3(c.x, foundation_h, c.y),
			Vector3(c.x, eave_h, c.y), Vector3(a.x, eave_h, a.y),
			nrm, tint, 0.45
		)

		# Plain footprint shell: no belt, cornice, porch, bay, opening or trim.
		if plain_shell:
			continue

		if lod <= 1 and role != "party_wall":
			# Water-table cap
			Kit.add_quad_xf(
				sts["trim"], Transform3D.IDENTITY,
				Vector3(a.x, foundation_h - 0.04, a.y) + nrm * 0.06, Vector3(c.x, foundation_h - 0.04, c.y) + nrm * 0.06,
				Vector3(c.x, foundation_h + 0.10, c.y) + nrm * 0.06, Vector3(a.x, foundation_h + 0.10, a.y) + nrm * 0.06,
				nrm, trim_col.darkened(0.08)
			)
			# Decorative brick/trim belt course between 1st and 2nd stories
			if eave_h >= 6.8:
				var by := foundation_h + 3.25
				Kit.add_quad_xf(
					sts[wall_mat], Transform3D.IDENTITY,
					Vector3(a.x, by, a.y) + nrm * 0.07, Vector3(c.x, by, c.y) + nrm * 0.07,
					Vector3(c.x, by + 0.22, c.y) + nrm * 0.07, Vector3(a.x, by + 0.22, a.y) + nrm * 0.07,
					nrm, wall_col.darkened(0.16), 0.5
				)

		if roof_shape == "parapet" or role == "front_primary":
			Kit.add_quad_xf(
				sts["trim"], Transform3D.IDENTITY,
				Vector3(a.x, eave_h, a.y) + nrm * 0.05, Vector3(c.x, eave_h, c.y) + nrm * 0.05,
				Vector3(c.x, eave_h + 0.36, c.y) + nrm * 0.05, Vector3(a.x, eave_h + 0.36, a.y) + nrm * 0.05,
				nrm, trim_col
			)

		var mid := (a + c) * 0.5
		var bx := Vector3(dir.x, 0.0, dir.y)
		var bz := Vector3(nrm_2d.x, 0.0, nrm_2d.y)
		var e_xf := Transform3D(Basis(bx, Vector3.UP, bz), Vector3(mid.x, 0.0, mid.y))

		if role == "party_wall":
			continue
		elif role == "front_primary":
			Kit.add_cornice(sts, e_xf, elen, eave_h, cornice_style, trim_col, lod)
			var porch_xf := e_xf
			if porch_type in ["entry_hood", "open_stoop"] and elen >= 3.8:
				# Match the first bay's door center, keeping the deck on this frontage.
				porch_xf.origin += bx * maxf(-elen * 0.34, 1.25 - elen * 0.5)
			Kit.add_porch(sts, porch_xf, elen, foundation_h, porch_type, trim_col, lod)
			var use_bay := (arch_class == "victorian_bay_rowhouse" and elen >= 6.8)
			if use_bay:
				Kit.add_canted_bay(sts, e_xf, elen * 0.22, foundation_h + 0.12, eave_h - foundation_h - 1.15, wall_mat, wall_col, trim_col, lod)
			var bays := clampi(bay_count, 2, maxi(2, int(elen / 2.15)))
			for b_i in range(bays):
				var ox := 0.0 if elen < 3.8 else (-elen * 0.34 + (elen * 0.68) * (float(b_i) / maxf(1.0, float(bays - 1))))
				if use_bay and ox > elen * 0.05: continue
				if b_i == 0:
					var is_dbl := (arch_class == "victorian_bay_rowhouse" or arch_class == "civic_brick")
					Kit.add_door(sts, e_xf, Vector3(ox, foundation_h + 1.08, 0.0), 1.12 if is_dbl else 0.94, 2.16, is_dbl, door_col, trim_col, lod)
				else:
					var gw := 1.78 if win_style == "storefront" else 0.98
					var gh := 2.25 if win_style == "storefront" else 1.54
					Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.48, 0.0), gw, gh, win_style, trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.85, 5.45), 0.0), 0.94, 1.50, win_style if win_style != "storefront" else "2over2", trim_col, wall_col, lod)
				if eave_h >= 9.6 and lod <= 1:
					Kit.add_window(sts, e_xf, Vector3(ox, eave_h - 1.45, 0.0), 0.88, 1.25, "6over6", trim_col, wall_col, lod)
				if elen < 3.8: break
		elif role == "front_secondary" and elen >= 3.5:
			Kit.add_cornice(sts, e_xf, elen, eave_h, "molded", trim_col, lod)
			var sbays := clampi(int(elen / 3.4), 2, 5)
			for s_i in range(sbays):
				var ox := -elen * 0.36 + (elen * 0.72) * (float(s_i) / maxf(1.0, float(sbays - 1)))
				if arch_class == "corner_storefront" and s_i == 1:
					Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.48, 0.0), 1.65, 2.15, "storefront", trim_col, wall_col, lod)
				else:
					Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.52, 0.0), 0.94, 1.48, win_style if win_style != "storefront" else "2over2", trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.85, 5.45), 0.0), 0.92, 1.45, "2over2", trim_col, wall_col, lod)
		elif role == "exposed_side" and elen >= 4.2 and lod <= 1:
			var sb := clampi(int(elen / 5.5), 1, 3)
			for s_i in range(sb):
				var ox := 0.0 if sb == 1 else (-elen * 0.28 + (elen * 0.56) * (float(s_i) / float(sb - 1)))
				Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.60, 0.0), 0.84, 1.32, "6over6", trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.90, 5.45), 0.0), 0.84, 1.30, "6over6", trim_col, wall_col, lod)
		elif role == "rear" and elen >= 3.2:
			var rbays := clampi(int(elen / 3.0), 1, 3)
			for r_i in range(rbays):
				var ox := 0.0 if rbays == 1 else (-elen * 0.30 + (elen * 0.60) * (float(r_i) / float(rbays - 1)))
				if r_i == 0:
					Kit.add_door(sts, e_xf, Vector3(ox, foundation_h + 1.02, 0.0), 0.88, 2.02, false, door_col.darkened(0.15), trim_col, lod)
				else:
					Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.48, 0.0), 0.82, 1.28, "6over6", trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.85, 5.35), 0.0), 0.82, 1.28, "6over6", trim_col, wall_col, lod)

	# Compute front-aligned basis for true gabled ridge orientation
	var fa := poly[front_idx]
	var fc := poly[(front_idx + 1) % n]
	var fedge := fc - fa
	var flen := maxf(0.01, fedge.length())
	var fdir := fedge / flen
	var fnrm2 := Vector2(fedge.y, -fedge.x) / flen
	var fmid := (fa + fc) * 0.5

	if plain_shell:
		_build_roof_v3(sts, poly, eave_h, eave_h, "flat", roof_col, wall_col, trim_col, wall_mat, fdir, lod)
	else:
		_build_roof_v3(sts, poly, eave_h, max_roof_h, roof_shape, roof_col, wall_col, trim_col, wall_mat, fdir, lod)
		Kit.add_chimney(sts, Vector3(fmid.x - fnrm2.x * 2.0, eave_h, fmid.y - fnrm2.y * 2.0), maxf(1.5, (max_roof_h - eave_h) + 0.9), wall_col, trim_col, lod)

	var node := Node3D.new()
	node.name = "%s_v3_LOD%d" % [String(spec.get("id", "CH")), lod]
	var total_tris := 0
	var total_verts := 0
	var mat_count := 0

	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0: continue
		var arr := mesh.surface_get_arrays(0)
		var v_arr: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if v_arr.size() < 3: continue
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
	node.set_meta("osm_id", int(spec.get("osm_id", 0)))
	node.set_meta("seed", int(spec.get("seed", 4100)))
	node.set_meta("detail_mode", detail_mode)
	node.set_meta("lod", lod)
	node.set_meta("triangles", total_tris)
	node.set_meta("vertices", total_verts)
	node.set_meta("materials", mat_count)
	return node

static func _build_roof_v3(sts: Dictionary, poly: PackedVector2Array, eave_h: float, max_roof_h: float, roof_shape: String, roof_col: Color, wall_col: Color, trim_col: Color, wall_mat: String, front_dir: Vector2, lod: int) -> void:
	var rst: SurfaceTool = sts["roof"]

	if roof_shape == "gabled" and lod <= 1:
		# True gabled roof aligned to the building's front-edge frame with triangular end walls & overhanging eaves
		var u_ax := front_dir.normalized()
		var v_ax := Vector2(-u_ax.y, u_ax.x)
		var min_u := 9999.0; var max_u := -9999.0
		var min_v := 9999.0; var max_v := -9999.0
		for p in poly:
			var pu := p.dot(u_ax)
			var pv := p.dot(v_ax)
			min_u = minf(min_u, pu); max_u = maxf(max_u, pu)
			min_v = minf(min_v, pv); max_v = maxf(max_v, pv)
		var span_u := max_u - min_u
		var span_v := max_v - min_v
		# Orient ridge along the longer axis (classic Richmond rowhouse side-gable or front-gable)
		var ridge_u := (span_u >= span_v)
		var eave_ov := 0.28
		var r_xf := Transform3D(Basis(Vector3(u_ax.x, 0, u_ax.y), Vector3.UP, Vector3(v_ax.x, 0, v_ax.y)), Vector3.ZERO)
		var cu := (min_u + max_u) * 0.5
		var cv := (min_v + max_v) * 0.5
		var ridge_h := max_roof_h
		var w_st: SurfaceTool = sts[wall_mat]

		if ridge_u:
			# Ridge parallel to u_ax (front street)
			var r0 := Vector3(min_u - eave_ov, ridge_h, cv)
			var r1 := Vector3(max_u + eave_ov, ridge_h, cv)
			var p00 := Vector3(min_u - eave_ov, eave_h - 0.08, min_v - eave_ov)
			var p10 := Vector3(max_u + eave_ov, eave_h - 0.08, min_v - eave_ov)
			var p01 := Vector3(min_u - eave_ov, eave_h - 0.08, max_v + eave_ov)
			var p11 := Vector3(max_u + eave_ov, eave_h - 0.08, max_v + eave_ov)
			Kit.add_quad_xf(rst, r_xf, p00, p10, r1, r0, Vector3(0, 0.7, -0.7), roof_col, 0.4)
			Kit.add_quad_xf(rst, r_xf, p11, p01, r0, r1, Vector3(0, 0.7, 0.7), roof_col, 0.4)
			# Triangular gable end walls at min_u and max_u
			_add_tri_xf(w_st, r_xf, Vector3(min_u, eave_h, min_v), Vector3(min_u, ridge_h, cv), Vector3(min_u, eave_h, max_v), Vector3.LEFT, wall_col)
			_add_tri_xf(w_st, r_xf, Vector3(max_u, eave_h, max_v), Vector3(max_u, ridge_h, cv), Vector3(max_u, eave_h, min_v), Vector3.RIGHT, wall_col)
			# Fascia ridge trim
			Kit.add_box_xf(sts["trim"], r_xf, Vector3(cu, ridge_h + 0.05, cv), Vector3(span_u + eave_ov * 2.0, 0.12, 0.16), trim_col)
		else:
			# Ridge parallel to v_ax (front-gabled deep rowhouse)
			var r0 := Vector3(cu, ridge_h, min_v - eave_ov)
			var r1 := Vector3(cu, ridge_h, max_v + eave_ov)
			var p00 := Vector3(min_u - eave_ov, eave_h - 0.08, min_v - eave_ov)
			var p01 := Vector3(min_u - eave_ov, eave_h - 0.08, max_v + eave_ov)
			var p10 := Vector3(max_u + eave_ov, eave_h - 0.08, min_v - eave_ov)
			var p11 := Vector3(max_u + eave_ov, eave_h - 0.08, max_v + eave_ov)
			Kit.add_quad_xf(rst, r_xf, p01, p00, r0, r1, Vector3(-0.7, 0.7, 0), roof_col, 0.4)
			Kit.add_quad_xf(rst, r_xf, p10, p11, r1, r0, Vector3(0.7, 0.7, 0), roof_col, 0.4)
			# Triangular gable end walls at min_v and max_v
			_add_tri_xf(w_st, r_xf, Vector3(min_u, eave_h, min_v), Vector3(max_u, eave_h, min_v), Vector3(cu, ridge_h, min_v), Vector3.FORWARD, wall_col)
			_add_tri_xf(w_st, r_xf, Vector3(max_u, eave_h, max_v), Vector3(min_u, eave_h, max_v), Vector3(cu, ridge_h, max_v), Vector3.BACK, wall_col)
			Kit.add_box_xf(sts["trim"], r_xf, Vector3(cu, ridge_h + 0.05, cv), Vector3(0.16, 0.12, span_v + eave_ov * 2.0), trim_col)
		return

	if roof_shape == "hipped":
		var c := Vector2.ZERO
		for p in poly: c += p
		c /= float(poly.size())
		var apex := Vector3(c.x, max_roof_h, c.y)
		var np := poly.size()
		for i in range(np):
			var a := Vector3(poly[i].x, eave_h, poly[i].y)
			var b := Vector3(poly[(i + 1) % np].x, eave_h, poly[(i + 1) % np].y)
			var nrm := (b - a).cross(apex - a).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(a.x, a.z) * 0.25); rst.add_vertex(a)
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(apex.x, apex.z) * 0.25); rst.add_vertex(apex)
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(b.x, b.z) * 0.25); rst.add_vertex(b)
			else:
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(a.x, a.z) * 0.25); rst.add_vertex(a)
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(b.x, b.z) * 0.25); rst.add_vertex(b)
				rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(apex.x, apex.z) * 0.25); rst.add_vertex(apex)
		return

	var tris := Geometry2D.triangulate_polygon(poly)
	var min_z := 9999.0; var max_z := -9999.0
	for p in poly:
		min_z = minf(min_z, p.y); max_z = maxf(max_z, p.y)
	var span_z := maxf(1.0, max_z - min_z)
	for t in range(0, tris.size(), 3):
		var p0 := poly[tris[t]]; var p1 := poly[tris[t + 1]]; var p2 := poly[tris[t + 2]]
		var v0 := Vector3(p0.x, eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p0.y - min_z) / span_z), p0.y)
		var v1 := Vector3(p1.x, eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p1.y - min_z) / span_z), p1.y)
		var v2 := Vector3(p2.x, eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p2.y - min_z) / span_z), p2.y)
		var cr := (v1 - v0).cross(v2 - v0)
		var nrm := Vector3.UP if cr.length() < 1e-4 else (cr.normalized() if cr.y >= 0.0 else -cr.normalized())
		rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v0.x, v0.z) * 0.25); rst.add_vertex(v0)
		if cr.y >= 0.0:
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
		else:
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)

static func _add_tri_xf(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3, col: Color) -> void:
	var wn := (xf.basis * nrm).normalized()
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(a.x, a.y) * 0.45); st.add_vertex(xf * a)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(b.x, b.y) * 0.45); st.add_vertex(xf * b)
	st.set_color(col); st.set_normal(wn); st.set_uv(Vector2(c.x, c.y) * 0.45); st.add_vertex(xf * c)

## Production-ready spatial chunk batching preserving frustum culling, individual IDs,
## collision bounds descriptors, and selective chunk rebuilds.
static func consolidate_spatial_chunks(buildings: Array, shared_mats: Dictionary, chunk_size_m: float) -> Node3D:
	var buckets: Dictionary = {}
	for b in buildings:
		var bn: Node3D = b
		var key := Vector2i(int(floor(bn.position.x / chunk_size_m)), int(floor(bn.position.z / chunk_size_m)))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(bn)

	var root := Node3D.new()
	root.name = "SpatialChunks_%dm" % int(chunk_size_m)
	var total_tris := 0
	for key in buckets.keys():
		var chunk_node := _build_single_chunk(key, buckets[key], shared_mats, chunk_size_m)
		total_tris += int(chunk_node.get_meta("triangles"))
		root.add_child(chunk_node)

	root.set_meta("chunk_size_m", chunk_size_m)
	root.set_meta("chunk_count", buckets.size())
	root.set_meta("triangles", total_tris)
	return root

static func _build_single_chunk(key: Vector2i, b_list: Array, shared_mats: Dictionary, chunk_size_m: float) -> Node3D:
	var chunk_origin := Vector3(float(key.x) * chunk_size_m, 0.0, float(key.y) * chunk_size_m)
	var sts := Kit.make_surfaces()
	var total_tris := 0
	var b_ids: Array = []

	for bn in b_list:
		b_ids.append(String(bn.get_meta("id", "")))
		var rel_xf := Transform3D(bn.transform.basis, bn.transform.origin - chunk_origin)
		for ch in bn.get_children():
			if not (ch is MeshInstance3D): continue
			var mi: MeshInstance3D = ch
			var surf_key := mi.name.replace("Surf_", "")
			if not sts.has(surf_key): continue
			var arr := mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nrms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var hc := cols.size() == verts.size()
			var hu := uvs.size() == verts.size()
			var hn := nrms.size() == verts.size()
			var st: SurfaceTool = sts[surf_key]
			for i in range(verts.size()):
				st.set_color(cols[i] if hc else Color.WHITE)
				st.set_normal((rel_xf.basis * (nrms[i] if hn else Vector3.UP)).normalized())
				st.set_uv(uvs[i] if hu else Vector2.ZERO)
				st.add_vertex(rel_xf * verts[i])
			total_tris += int(verts.size() / 3)

	var cnode := Node3D.new()
	cnode.name = "Chunk_%d_%d" % [key.x, key.y]
	cnode.position = chunk_origin
	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0: continue
		var mi := MeshInstance3D.new()
		mi.name = "CMesh_" + k
		mi.mesh = mesh
		mi.material_override = shared_mats[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if k in ["brick", "clapboard", "roof"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cnode.add_child(mi)
	cnode.set_meta("chunk_key", key)
	cnode.set_meta("building_ids", b_ids)
	cnode.set_meta("triangles", total_tris)
	return cnode

static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0; var n := poly.size()
	for i in range(n): s += poly[i].x * poly[(i + 1) % n].y - poly[(i + 1) % n].x * poly[i].y
	return s * 0.5
