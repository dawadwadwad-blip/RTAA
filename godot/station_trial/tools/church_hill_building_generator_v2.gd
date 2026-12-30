extends RefCounted
## Phase 2 Parameterized Deterministic Church Hill Building Generator (v2).
## Supports:
##   - Explicit street-aware front_edge_idx & secondary_front_edge_indices
##   - Context-sensitive side/rear dressing:
##       front_primary:   full porch/stoop/door/transom/windows/cornice/bay
##       front_secondary: corner secondary street facade (cornice + upper/lower windows)
##       exposed_side:    restrained side windows (no porches)
##       party_wall:      blank masonry/clapboard wall (zero windows/trim)
##       rear:            simpler windows + rear service door
##   - Sloped masonry foundation skirt seating buildings to ground_y_min
##   - Varied roof shapes (parapet, shed, gabled, hipped) + chimney
##   - Optional consolidated district batch helper for draw-call reduction tests

const Kit := preload("res://tools/church_hill_component_kit_v2.gd")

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

	var n := poly.size()
	var eave_h := float(spec.get("eave_height_m", spec.get("height_m", 8.6)))
	var max_roof_h := float(spec.get("max_roof_height_m", eave_h + 0.5))
	var ground_y := float(spec.get("ground_y", 0.0))
	var ground_y_min := float(spec.get("ground_y_min", ground_y))
	var foundation_drop := maxf(0.85, (ground_y - ground_y_min) + 0.70)
	var foundation_h := 0.78

	var wall_col := Color.html(String(spec.get("wall_color", "#9e5942")))
	var trim_col := Color.html(String(spec.get("trim_color", "#e6dfd1")))
	var door_col := Color.html(String(spec.get("door_color", "#3a4a3f")))
	var arch_class := String(spec.get("arch_class", "italianate_rowhouse"))
	var porch_type := String(spec.get("porch_type", "full_covered"))
	var win_style := String(spec.get("window_style", "2over2"))
	var cornice_style := String(spec.get("cornice_style", "bracketed"))
	var roof_style := String(spec.get("roof_style", "standing_seam"))
	var roof_shape := String(spec.get("roof_shape", "parapet"))
	var bay_count := maxi(2, int(spec.get("bay_count", 3)))

	var wall_mat := "clapboard" if arch_class == "frame_clapboard" else "brick"
	var roof_col := Color(0.24, 0.26, 0.30) if roof_style == "slate" else Color(0.35, 0.37, 0.40)
	var found_col := Color(0.46, 0.44, 0.41)

	# Explicit edge roles from Phase 2 analyzer (or safe fallback)
	var front_idx := clampi(int(spec.get("front_edge_idx", 0)), 0, n - 1)
	var edge_roles: Array = spec.get("edge_roles", [])
	if edge_roles.size() != n:
		edge_roles = []
		for i in range(n):
			edge_roles.append("front_primary" if i == front_idx else "exposed_side")

	var sts := Kit.make_surfaces()

	# Extrude footprint walls + foundation plinth + context-sensitive dressing per edge
	for i in range(n):
		var a := poly[i]
		var c := poly[(i + 1) % n]
		var edge := c - a
		var elen := edge.length()
		if elen < 0.15:
			continue
		var dir := edge / elen
		var nrm_2d := Vector2(edge.y, -edge.x) / elen
		var nrm := Vector3(nrm_2d.x, 0.0, nrm_2d.y)
		var role := String(edge_roles[i])

		# Subtle deterministic masonry/siding variation per wall face
		var tint := wall_col.lightened(rng.randf_range(-0.045, 0.035))

		# Foundation skirt (down below lowest corner so building sits cleanly on sloped sidewalk)
		Kit.add_quad_xf(
			sts["roof"], Transform3D.IDENTITY,
			Vector3(a.x, -foundation_drop, a.y), Vector3(c.x, -foundation_drop, c.y),
			Vector3(c.x, foundation_h, c.y), Vector3(a.x, foundation_h, a.y),
			nrm, found_col, 0.5
		)
		# Main wall above foundation up to eave_h
		Kit.add_quad_xf(
			sts[wall_mat], Transform3D.IDENTITY,
			Vector3(a.x, foundation_h, a.y), Vector3(c.x, foundation_h, c.y),
			Vector3(c.x, eave_h, c.y), Vector3(a.x, eave_h, a.y),
			nrm, tint, 0.45
		)

		# Water-table cap strip on non-party walls
		if lod <= 1 and role != "party_wall":
			Kit.add_quad_xf(
				sts["trim"], Transform3D.IDENTITY,
				Vector3(a.x, foundation_h - 0.04, a.y) + nrm * 0.05, Vector3(c.x, foundation_h - 0.04, c.y) + nrm * 0.05,
				Vector3(c.x, foundation_h + 0.09, c.y) + nrm * 0.05, Vector3(a.x, foundation_h + 0.09, a.y) + nrm * 0.05,
				nrm, trim_col.darkened(0.08)
			)

		# Parapet lip for flat/parapet or shed roofs
		if roof_shape == "parapet" or role == "front_primary":
			Kit.add_quad_xf(
				sts["trim"], Transform3D.IDENTITY,
				Vector3(a.x, eave_h, a.y) + nrm * 0.05, Vector3(c.x, eave_h, c.y) + nrm * 0.05,
				Vector3(c.x, eave_h + 0.36, c.y) + nrm * 0.05, Vector3(a.x, eave_h + 0.36, a.y) + nrm * 0.05,
				nrm, trim_col
			)

		# Per-edge transform for dressing
		var mid := (a + c) * 0.5
		var bx := Vector3(dir.x, 0.0, dir.y)
		var bz := Vector3(nrm_2d.x, 0.0, nrm_2d.y)
		var e_xf := Transform3D(Basis(bx, Vector3.UP, bz), Vector3(mid.x, 0.0, mid.y))

		if role == "party_wall":
			# Blank shared party wall: intentionally zero windows, zero trim protrusions
			continue
		elif role == "front_primary":
			Kit.add_cornice(sts, e_xf, elen, eave_h, cornice_style, trim_col, lod)
			Kit.add_porch(sts, e_xf, elen, foundation_h, porch_type, trim_col, lod)
			var use_bay := (arch_class == "victorian_bay_rowhouse" and elen >= 6.8)
			if use_bay:
				Kit.add_canted_bay(sts, e_xf, elen * 0.22, foundation_h + 0.12, eave_h - foundation_h - 1.15, wall_mat, wall_col, trim_col, lod)
			var bays := clampi(bay_count, 2, maxi(2, int(elen / 2.15)))
			for b_i in range(bays):
				var ox := -elen * 0.34 + (elen * 0.68) * (float(b_i) / maxf(1.0, float(bays - 1)))
				if elen < 3.8:
					ox = 0.0
					b_i = 0
				if use_bay and ox > elen * 0.05:
					continue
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
				if elen < 3.8:
					break
		elif role == "front_secondary" and elen >= 3.5:
			# Corner property secondary street-facing facade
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
			# Restrained historic side windows (sparingly placed)
			var sb := clampi(int(elen / 5.5), 1, 3)
			for s_i in range(sb):
				var ox := 0.0 if sb == 1 else (-elen * 0.28 + (elen * 0.56) * (float(s_i) / float(sb - 1)))
				Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.60, 0.0), 0.84, 1.32, "6over6", trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.90, 5.45), 0.0), 0.84, 1.30, "6over6", trim_col, wall_col, lod)
		elif role == "rear" and elen >= 3.2:
			# Simpler rear service door + upper/lower windows
			var rbays := clampi(int(elen / 3.0), 1, 3)
			for r_i in range(rbays):
				var ox := 0.0 if rbays == 1 else (-elen * 0.30 + (elen * 0.60) * (float(r_i) / float(rbays - 1)))
				if r_i == 0:
					Kit.add_door(sts, e_xf, Vector3(ox, foundation_h + 1.02, 0.0), 0.88, 2.02, false, door_col.darkened(0.15), trim_col, lod)
				else:
					Kit.add_window(sts, e_xf, Vector3(ox, foundation_h + 1.48, 0.0), 0.82, 1.28, "6over6", trim_col, wall_col, lod)
				if eave_h >= 6.8:
					Kit.add_window(sts, e_xf, Vector3(ox, minf(eave_h - 1.85, 5.35), 0.0), 0.82, 1.28, "6over6", trim_col, wall_col, lod)

	# Roof geometry supporting varied shapes
	_build_roof(sts, poly, eave_h, max_roof_h, roof_shape, roof_col, wall_col, wall_mat, lod)

	# Chimney anchored near front corner
	var fa := poly[front_idx]
	var fc := poly[(front_idx + 1) % n]
	var fedge := fc - fa
	var flen := maxf(0.01, fedge.length())
	var fnrm2 := Vector2(fedge.y, -fedge.x) / flen
	var fmid := (fa + fc) * 0.5
	Kit.add_chimney(sts, Vector3(fmid.x - fnrm2.x * 2.0, eave_h, fmid.y - fnrm2.y * 2.0), maxf(1.5, (max_roof_h - eave_h) + 0.9), wall_col, trim_col, lod)

	# Assemble Node3D with one MeshInstance3D per non-empty material surface
	var node := Node3D.new()
	node.name = "%s_v2_LOD%d" % [String(spec.get("id", "CH")), lod]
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
	node.set_meta("front_edge_idx", front_idx)
	node.set_meta("front_confidence", float(spec.get("front_confidence", 0.0)))
	return node

static func _build_roof(sts: Dictionary, poly: PackedVector2Array, eave_h: float, max_roof_h: float, roof_shape: String, roof_col: Color, _wall_col: Color, _wall_mat: String, lod: int) -> void:
	var rst: SurfaceTool = sts["roof"]
	if roof_shape == "hipped" or (roof_shape == "gabled" and lod <= 1):
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= float(poly.size())
		var apex := Vector3(c.x, max_roof_h, c.y)
		var n := poly.size()
		for i in range(n):
			var a := Vector3(poly[i].x, eave_h, poly[i].y)
			var b := Vector3(poly[(i + 1) % n].x, eave_h, poly[(i + 1) % n].y)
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

	# Triangulated flat / sloped shed roof
	var tris := Geometry2D.triangulate_polygon(poly)
	var min_z := 9999.0
	var max_z := -9999.0
	for p in poly:
		min_z = minf(min_z, p.y)
		max_z = maxf(max_z, p.y)
	var span_z := maxf(1.0, max_z - min_z)
	for t in range(0, tris.size(), 3):
		var p0 := poly[tris[t]]
		var p1 := poly[tris[t + 1]]
		var p2 := poly[tris[t + 2]]
		var y0 := eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p0.y - min_z) / span_z)
		var y1 := eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p1.y - min_z) / span_z)
		var y2 := eave_h if roof_shape != "shed" else lerpf(eave_h, max_roof_h, (p2.y - min_z) / span_z)
		var v0 := Vector3(p0.x, y0, p0.y)
		var v1 := Vector3(p1.x, y1, p1.y)
		var v2 := Vector3(p2.x, y2, p2.y)
		var cr := (v1 - v0).cross(v2 - v0)
		var nrm := Vector3.UP if cr.length() < 1e-4 else (cr.normalized() if cr.y >= 0.0 else -cr.normalized())
		rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v0.x, v0.z) * 0.25); rst.add_vertex(v0)
		if cr.y >= 0.0:
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
		else:
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v2.x, v2.z) * 0.25); rst.add_vertex(v2)
			rst.set_color(roof_col); rst.set_normal(nrm); rst.set_uv(Vector2(v1.x, v1.z) * 0.25); rst.add_vertex(v1)

## Consolidates a list of generated building Node3Ds into one MeshInstance3D per shared material.
## Reduces district draw calls from O(buildings * 7) down to <= 8 total!
static func consolidate_batch(buildings: Array, shared_mats: Dictionary, batch_name: String = "ConsolidatedBatch") -> Node3D:
	var sts := Kit.make_surfaces()
	var total_tris := 0
	var total_verts := 0
	for b in buildings:
		var bn: Node3D = b
		var xf := bn.transform
		for ch in bn.get_children():
			if not (ch is MeshInstance3D): continue
			var mi: MeshInstance3D = ch
			var key := mi.name.replace("Surf_", "")
			if not sts.has(key): continue
			var arr := mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nrms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var has_cols := cols.size() == verts.size()
			var has_uvs := uvs.size() == verts.size()
			var has_nrms := nrms.size() == verts.size()
			var st: SurfaceTool = sts[key]
			for i in range(verts.size()):
				st.set_color(cols[i] if has_cols else Color.WHITE)
				st.set_normal((xf.basis * (nrms[i] if has_nrms else Vector3.UP)).normalized())
				st.set_uv(uvs[i] if has_uvs else Vector2.ZERO)
				st.add_vertex(xf * verts[i])
			total_verts += verts.size()
			total_tris += int(verts.size() / 3)
	var out := Node3D.new()
	out.name = batch_name
	var mat_count := 0
	for k in sts.keys():
		var st: SurfaceTool = sts[k]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0: continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + k
		mi.mesh = mesh
		mi.material_override = shared_mats[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if k in ["brick", "clapboard", "roof"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.add_child(mi)
		mat_count += 1
	out.set_meta("triangles", total_tris)
	out.set_meta("vertices", total_verts)
	out.set_meta("materials", mat_count)
	return out

static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5
