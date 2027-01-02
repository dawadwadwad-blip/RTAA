extends Node3D

const HitchProbe := preload("res://tools/hitch_probe.gd")
const DATA_PATH := "res://data/vcu_health_campus_buildings.json"

var _built := false

func _ready() -> void:
	if _built:
		return
	_built = true
	var probe_started := Time.get_ticks_usec()
	_build_campus()
	HitchProbe.mark("vcu.campus_ready", probe_started)

func _build_campus() -> void:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		printerr("VCU_HEALTH_CAMPUS missing data: ", DATA_PATH)
		return
	var text := f.get_as_text()
	f.close()

	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		printerr("VCU_HEALTH_CAMPUS invalid JSON: ", DATA_PATH)
		return

	var payload: Dictionary = json.data
	var buildings: Array = payload.get("buildings", [])
	if buildings.is_empty():
		printerr("VCU_HEALTH_CAMPUS empty buildings list")
		return

	# Colors matched to real VCU Health / MCV Campus reference photos
	var mats := {
		"glass_tower": _make_mat(Color(0.46, 0.59, 0.66), 0.28, 0.42),
		"critical_care_buff": _make_mat(Color(0.76, 0.61, 0.45), 0.78, 0.04),
		"critical_care_crown": _make_mat(Color(0.50, 0.65, 0.71), 0.20, 0.55),
		"main_hospital_buff": _make_mat(Color(0.67, 0.52, 0.37), 0.80, 0.04),
		"north_hospital_white": _make_mat(Color(0.85, 0.84, 0.80), 0.76, 0.04),
		"west_hospital_brick": _make_mat(Color(0.44, 0.31, 0.24), 0.86, 0.02),
		"copper_patina": _make_mat(Color(0.28, 0.54, 0.49), 0.45, 0.38),
		"clinical_limestone": _make_mat(Color(0.80, 0.75, 0.66), 0.78, 0.04),
		"brick_historic": _make_mat(Color(0.62, 0.35, 0.25), 0.86, 0.02),
		"parking": _make_mat(Color(0.74, 0.73, 0.70), 0.88, 0.02),
		"campus_support": _make_mat(Color(0.72, 0.66, 0.58), 0.82, 0.03),
		"podium": _make_mat(Color(0.54, 0.44, 0.36), 0.84, 0.04),
		"limestone_trim": _make_mat(Color(0.86, 0.83, 0.77), 0.76, 0.04),
		"window_band": _make_mat(Color(0.11, 0.14, 0.18), 0.20, 0.55),
		"window_glow": _make_emissive_mat(Color(0.76, 0.82, 0.86), Color(0.20, 0.25, 0.30), 0.45, 0.25),
		"roof": _make_mat(Color(0.42, 0.42, 0.43), 0.90, 0.02),
		"parapet": _make_mat(Color(0.74, 0.70, 0.64), 0.82, 0.04),
		"penthouse": _make_mat(Color(0.82, 0.80, 0.76), 0.78, 0.06),
		"skybridge_glass": _make_transparent_mat(Color(0.36, 0.58, 0.68, 0.72), 0.18, 0.5),
		"skybridge_frame": _make_mat(Color(0.30, 0.32, 0.34), 0.55, 0.45),
		"helipad_pad": _make_mat(Color(0.28, 0.30, 0.32), 0.88, 0.05),
		"helipad_mark": _make_emissive_mat(Color(0.95, 0.82, 0.18), Color(0.95, 0.78, 0.12), 0.6, 0.4),
		"beacon_red": _make_emissive_mat(Color(0.95, 0.18, 0.14), Color(0.95, 0.14, 0.10), 2.5, 0.3),
	}

	preload("res://tools/downtown_materials.gd").campus(mats)
	var sts := {}
	for key in [
		"glass_tower", "critical_care_buff", "critical_care_crown",
		"main_hospital_buff", "north_hospital_white", "west_hospital_brick",
		"copper_patina", "clinical_limestone", "brick_historic", "parking",
		"campus_support", "podium", "limestone_trim", "window_band",
		"window_glow", "roof", "parapet", "penthouse",
		"skybridge_glass", "skybridge_frame", "helipad_pad", "helipad_mark"
	]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		sts[key] = st

	const Civic = preload("res://tools/civic_landmarks.gd")
	var by_name: Dictionary = {}
	var built_count := 0
	var skybridge_count := 0
	var helipad_count := 0
	var penthouses := 0
	var beacon_positions: Array = []
	var broad := preload("res://tools/broad_civic_fronts.gd").new()

	for b_var in buildings:
		if not (b_var is Dictionary):
			continue
		var b: Dictionary = b_var
		var raw_pts: Array = b.get("pts", [])
		if raw_pts.size() < 3:
			continue

		var poly := PackedVector2Array()
		for p in raw_pts:
			poly.append(Vector2(float(p[0]), float(p[1])))
		if _signed_area_2d(poly) < 0.0:
			poly.reverse()

		var b_name := String(b.get("name", ""))
		var cat := String(b.get("cat", "campus_support"))
		var y_min := float(b.get("y_min", 40.0))
		var y_avg := float(b.get("y_avg", y_min))
		var h := float(b.get("h", 16.0))
		var area := float(b.get("area", 100.0))
		var cx := float(b.get("cx", 0.0))
		var cz := float(b.get("cz", 0.0))

		var survey_id := int(b.id)
		if survey_id == 113029212:
			if has_node("../GISLayers"): Civic.connect_henry(get_node("../GISLayers"),b)
			add_child(preload("res://tools/patrick_henry.gd").new().build(b))
			built_count += 1
			continue
		if survey_id == 224530980:
			add_child(preload("res://tools/egyptian_building.gd").new().build(b))
			built_count += 1
			continue
		if survey_id == 224530979:
			if has_node("../GISLayers"): Civic.connect_monumental(get_node("../GISLayers"),b)
			var monumental := preload("res://interiors/monumental_church/monumental_church_streamer.gd").new()
			monumental.name = "MonumentalChurchStreamer_224530979"
			add_child(monumental)
			built_count += 1
			continue
		if survey_id == 224601769:
			var wickham := preload("res://interiors/wickham_house/wickham_house_streamer.gd").new()
			wickham.name = "WickhamHouseStreamer_224601769"
			add_child(wickham)
			built_count += 1
			continue
		if survey_id == 783435525:
			if b_name != "":
				by_name[b_name] = b
			add_child(preload("res://tools/vcu_adult_outpatient_pavilion.gd").new().build(b))
			built_count += 1
			continue
		if survey_id in [224510149, 224510150]:
			if b_name != "":
				by_name[b_name] = b
			if survey_id == 224510149:
				add_child(preload("res://tools/vcu_childrens_campus.gd").new().build())
			built_count += 1
			continue
		if survey_id in [224601746, 224601747, 224510152]:
			if b_name != "":
				by_name[b_name] = b
			if survey_id == 224601746:
				add_child(preload("res://tools/vcu_main_hospital_campus.gd").new().build())
			built_count += 1
			continue
		if survey_id in [751167421,751167422]:
			broad.shelter(b)
			built_count += 1
			continue
		var detailed := broad.frontage(b)
		if b_name != "":
			by_name[b_name] = b
		if b_name in [Civic.CAP, Civic.OLD, Civic.CITY]:
			built_count += 1
			continue

		# Landmark-specific facade material overrides matching reference photos
		var mat_key := cat
		var is_critical_care := (b_name == "Critical Care Hospital")
		var is_main_hospital := (b_name == "Main Hospital")
		var is_north_hospital := (b_name == "North Hospital")
		var is_west_hospital := (b_name == "West Hospital")
		var is_massey := (b_name == "Massey Cancer Center")
		var is_hunton := (b_name == "Hunton Student Center")

		if is_critical_care:
			mat_key = "critical_care_buff"
		elif is_main_hospital:
			mat_key = "main_hospital_buff"
		elif is_north_hospital:
			mat_key = "north_hospital_white"
		elif is_west_hospital or is_hunton:
			mat_key = "west_hospital_brick"
		elif is_massey:
			mat_key = "critical_care_buff"
		elif not sts.has(mat_key):
			mat_key = "campus_support"

		# Skirt 2.5m below y_min so hillside buildings never float
		var base_y := y_min - 2.5
		var top_y := y_avg + h

		var wall_st: SurfaceTool = sts[mat_key]
		var podium_st: SurfaceTool = sts["podium"]
		var trim_st: SurfaceTool = sts["limestone_trim"]
		var band_st: SurfaceTool = sts["window_band"]
		var glow_st: SurfaceTool = sts["window_glow"]
		var roof_st: SurfaceTool = sts["roof"]
		var parapet_st: SurfaceTool = sts["parapet"]

		var podium_h := 0.0
		if is_critical_care:
			podium_h = 12.0
		elif (mat_key == "glass_tower" or mat_key == "clinical_limestone" or is_main_hospital) and h >= 22.0:
			podium_h = minf(8.5, h * 0.20)
		var podium_top := y_avg + podium_h

		# Critical Care Hospital has a distinctive 3-story blue-teal reflective glass crown
		var crown_start_y := top_y - 10.5 if is_critical_care else 1e9

		var n := poly.size()
		for i in range(n):
			var a := poly[i]
			var c := poly[(i + 1) % n]
			var edge := c - a
			var edge_len := edge.length()
			if edge_len < 0.1:
				continue
			var nrm_2d := Vector2(edge.y, -edge.x) / edge_len
			var nrm := Vector3(nrm_2d.x, 0.0, nrm_2d.y)

			if podium_h > 0.0:
				_add_quad(podium_st, Vector3(a.x, base_y, a.y), Vector3(c.x, base_y, c.y), Vector3(c.x, podium_top, c.y), Vector3(a.x, podium_top, a.y), nrm)
				if is_critical_care and top_y > crown_start_y:
					_add_quad(wall_st, Vector3(a.x, podium_top, a.y), Vector3(c.x, podium_top, c.y), Vector3(c.x, crown_start_y, c.y), Vector3(a.x, crown_start_y, a.y), nrm)
					_add_quad(sts["critical_care_crown"], Vector3(a.x, crown_start_y, a.y), Vector3(c.x, crown_start_y, c.y), Vector3(c.x, top_y, c.y), Vector3(a.x, top_y, a.y), nrm)
				else:
					_add_quad(wall_st, Vector3(a.x, podium_top, a.y), Vector3(c.x, podium_top, c.y), Vector3(c.x, top_y, c.y), Vector3(a.x, top_y, a.y), nrm)
			else:
				_add_quad(wall_st, Vector3(a.x, base_y, a.y), Vector3(c.x, base_y, c.y), Vector3(c.x, top_y, c.y), Vector3(a.x, top_y, a.y), nrm)

			# The custom panels take the place of the placeholder ribbons on these faces.
			var custom_wall := (survey_id == 113038406 and edge_len > 70) or detailed or is_west_hospital or b_name=="White House of the Confederacy" or (is_critical_care and edge_len>52 and nrm.x<0) or (b_name=="Gateway Building" and edge_len>50 and nrm.z>0)
			# Horizontal window ribbon bands
			var out_off := nrm * 0.10
			var floor_step := 3.9 if is_north_hospital else (4.0 if (is_critical_care or is_main_hospital or cat == "glass_tower") else (3.6 if cat == "parking" else 3.8))
			var band_h := 1.45 if is_north_hospital else (1.90 if cat == "glass_tower" else (1.55 if cat == "parking" else 1.30))
			var band_y := y_avg + 4.0
			var band_idx := 0
			while band_y + band_h < top_y - 1.2:
				if edge_len >= 2.2 and not custom_wall:
					var pa := Vector3(a.x, band_y, a.y) + out_off
					var pc := Vector3(c.x, band_y, c.y) + out_off
					var pcu := Vector3(c.x, band_y + band_h, c.y) + out_off
					var pau := Vector3(a.x, band_y + band_h, a.y) + out_off
					var use_glow := (is_critical_care and band_y >= crown_start_y) or (cat == "glass_tower" and (band_idx % 3 == 0))
					var strip := glow_st if use_glow else band_st
					# Local UVs anchor the mullions to each elevation, including diagonal walls.
					var panes := maxf(1,roundf(edge_len/1.72))
					strip.set_normal(nrm)
					for unit: Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.ZERO,Vector2.ONE,Vector2.DOWN]:
						strip.set_uv(Vector2(unit.x*panes,unit.y))
						strip.add_vertex(pa.lerp(pc,unit.x).lerp(pau.lerp(pcu,unit.x),unit.y))
					if band_idx<4 and edge_len>4:
						var lip := nrm*0.13
						_add_quad(trim_st,pa+lip-Vector3.UP*0.13,pc+lip-Vector3.UP*0.13,pc+lip,pa+lip,nrm)
						_add_quad(trim_st,pa,pc,pc+lip,pa+lip,Vector3.UP)
				band_y += floor_step
				band_idx += 1

			# Parapet rim around roof edge (limestone trim for West Hospital / Hunton)
			var par_h := 1.15 if h >= 20.0 else 0.80
			var p_st := trim_st if (is_west_hospital or is_hunton) else parapet_st
			_add_quad(p_st, Vector3(a.x, top_y, a.y) + nrm * 0.08, Vector3(c.x, top_y, c.y) + nrm * 0.08, Vector3(c.x, top_y + par_h, c.y) + nrm * 0.08, Vector3(a.x, top_y + par_h, a.y) + nrm * 0.08, nrm)

		# Roof triangulation
		var tris := Geometry2D.triangulate_polygon(poly)
		if tris.size() >= 3:
			for t in range(0, tris.size(), 3):
				var p0 := poly[tris[t]]
				var p1 := poly[tris[t + 1]]
				var p2 := poly[tris[t + 2]]
				var v0 := Vector3(p0.x, top_y, p0.y)
				var v1 := Vector3(p1.x, top_y, p1.y)
				var v2 := Vector3(p2.x, top_y, p2.y)
				var cross := (v1 - v0).cross(v2 - v0)
				roof_st.set_normal(Vector3.UP)
				if cross.y >= 0.0:
					roof_st.add_vertex(v0)
					roof_st.add_vertex(v1)
					roof_st.add_vertex(v2)
				else:
					roof_st.add_vertex(v0)
					roof_st.add_vertex(v2)
					roof_st.add_vertex(v1)

		# The rotated West crown is part of the detailed street elevations.
		if is_west_hospital:
			beacon_positions.append(Vector3(-783.9,top_y+17.5,-897.45))

		# Mechanical penthouse on taller/larger campus buildings
		if area > 800.0 and h >= 22.0 and not is_west_hospital:
			var pen_w := clampf(sqrt(area) * 0.28, 7.0, 22.0)
			var pen_d := clampf(sqrt(area) * 0.22, 6.0, 16.0)
			var pen_h := clampf(h * 0.11, 3.6, 7.5)
			_add_box(sts["penthouse"], Vector3(cx, top_y + pen_h * 0.5, cz), Vector3(pen_w, pen_h, pen_d))
			penthouses += 1

		# Helipad on Critical Care Hospital & Main Hospital
		if is_critical_care or is_main_hospital:
			var pad_pos := Vector3(cx, top_y + 0.35, cz)
			_add_helipad(sts["helipad_pad"], sts["helipad_mark"], pad_pos, 9.5)
			beacon_positions.append(Vector3(cx + 8.0, top_y + 1.2, cz + 8.0))
			beacon_positions.append(Vector3(cx - 8.0, top_y + 1.2, cz - 8.0))
			helipad_count += 1

		if h >= 50.0 and not is_west_hospital:
			beacon_positions.append(Vector3(cx, top_y + 7.2, cz))

		built_count += 1

	# Elevated enclosed glass pedestrian skybridges linking external VCU Health buildings.
	# Internal connectors for Main/Gateway/Critical Care and Children's Tower/Pavilion
	# are built directly inside their unified campus modules to prevent duplicates.
	var skybridge_pairs := [
		["Gateway Building", "Nelson Clinic", 16.0],
		["Main Hospital", "West Hospital", 22.0],
		["Main Hospital", "James W. and Frances G. McGlothlin Medical Education Center", 18.0],
		["Ambulatory Care Center", "Robert Blackwell Smith Building", 14.0],
		["Gateway Building", "Sanger Hall", 18.0],
	]

	for pair in skybridge_pairs:
		var n1 := String(pair[0])
		var n2 := String(pair[1])
		var elev := float(pair[2])
		if by_name.has(n1) and by_name.has(n2):
			var b1: Dictionary = by_name[n1]
			var b2: Dictionary = by_name[n2]
			var p1 := Vector3(float(b1["cx"]), float(b1["y_avg"]) + elev, float(b1["cz"]))
			var p2 := Vector3(float(b2["cx"]), float(b2["y_avg"]) + elev, float(b2["cz"]))
			_add_skybridge(sts["skybridge_glass"], sts["skybridge_frame"], p1, p2, 4.4, 3.8)
			skybridge_count += 1

	if by_name.has_all(["West Hospital","Gateway Building","Critical Care Hospital"]):
		add_child(preload("res://tools/vcu_arrivals.gd").new().build(by_name))
	add_child(broad.finish())
	add_child(Civic.new().build(by_name))
	if has_node("../GISLayers") and by_name.has(Civic.CAP):
		Civic.connect_square(get_node("../GISLayers"),by_name[Civic.CAP])
		add_child(preload("res://tools/capitol_passage.gd").new())

	var draw_meshes := 0
	for key in sts.keys():
		var st: SurfaceTool = sts[key]
		st.generate_normals()
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "VCU_" + key
		mi.mesh = mesh
		mi.material_override = mats[key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key != "skybridge_glass" and key != "window_band" and key != "window_glow" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		draw_meshes += 1

	if beacon_positions.size() > 0:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var sph := SphereMesh.new()
		sph.radius = 0.55
		sph.height = 1.1
		sph.radial_segments = 8
		sph.rings = 4
		mm.mesh = sph
		mm.instance_count = beacon_positions.size()
		for i in range(beacon_positions.size()):
			var xf := Transform3D(Basis.IDENTITY, beacon_positions[i])
			mm.set_instance_transform(i, xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "VCU_Beacons"
		mmi.multimesh = mm
		mmi.material_override = mats["beacon_red"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

	print("VCU_HEALTH_CAMPUS_BUILT buildings=%d skybridges=%d helipads=%d penthouses=%d beacons=%d meshes=%d" % [
		built_count, skybridge_count, helipad_count, penthouses, beacon_positions.size(), draw_meshes
	])

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3) -> void:
	st.set_normal(nrm)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.set_normal(nrm)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)

func _add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p100 := center + Vector3(h.x, -h.y, -h.z)
	var p101 := center + Vector3(h.x, -h.y, h.z)
	var p001 := center + Vector3(-h.x, -h.y, h.z)
	var p010 := center + Vector3(-h.x, h.y, -h.z)
	var p110 := center + Vector3(h.x, h.y, -h.z)
	var p111 := center + Vector3(h.x, h.y, h.z)
	var p011 := center + Vector3(-h.x, h.y, h.z)
	_add_quad(st, p010, p110, p111, p011, Vector3.UP)
	_add_quad(st, p001, p101, p111, p011, Vector3.BACK)
	_add_quad(st, p100, p000, p010, p110, Vector3.FORWARD)
	_add_quad(st, p101, p100, p110, p111, Vector3.RIGHT)
	_add_quad(st, p000, p001, p011, p010, Vector3.LEFT)

func _add_pyramid(st: SurfaceTool, base_center: Vector3, half_w: float, height: float) -> void:
	var p0 := base_center + Vector3(-half_w, 0.0, -half_w)
	var p1 := base_center + Vector3(half_w, 0.0, -half_w)
	var p2 := base_center + Vector3(half_w, 0.0, half_w)
	var p3 := base_center + Vector3(-half_w, 0.0, half_w)
	var apex := base_center + Vector3(0.0, height, 0.0)
	var tris := [[p0, p1, apex], [p1, p2, apex], [p2, p3, apex], [p3, p0, apex]]
	for tri in tris:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var n := (b - a).cross(c - a).normalized()
		st.set_normal(n)
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)

func _add_skybridge(glass_st: SurfaceTool, frame_st: SurfaceTool, p1: Vector3, p2: Vector3, width: float, height: float) -> void:
	var dir := p2 - p1
	var len_val := dir.length()
	if len_val < 2.0:
		return
	var fwd := dir / len_val
	var right := fwd.cross(Vector3.UP).normalized() * (width * 0.5)
	var up := Vector3.UP * (height * 0.5)

	_add_beam_quads(frame_st, p1 - up, p2 - up, right, Vector3.UP * 0.45)
	_add_beam_quads(frame_st, p1 + up, p2 + up, right, Vector3.UP * 0.45)

	var side_n := right.normalized()
	_add_quad(glass_st, p1 + right - up, p2 + right - up, p2 + right + up, p1 + right + up, side_n)
	_add_quad(glass_st, p2 - right - up, p1 - right - up, p1 - right + up, p2 - right + up, -side_n)

	var steps := maxi(2, int(len_val / 6.0))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var c := p1.lerp(p2, t)
		_add_box(frame_st, c + right, Vector3(0.35, height + 0.5, 0.35))
		_add_box(frame_st, c - right, Vector3(0.35, height + 0.5, 0.35))

func _add_beam_quads(st: SurfaceTool, a: Vector3, b: Vector3, half_r: Vector3, half_u: Vector3) -> void:
	var r := half_r
	var u := half_u
	_add_quad(st, a - r + u, b - r + u, b + r + u, a + r + u, Vector3.UP)
	_add_quad(st, a + r - u, b + r - u, b - r - u, a - r - u, Vector3.DOWN)
	_add_quad(st, a + r - u, b + r - u, b + r + u, a + r + u, r.normalized())
	_add_quad(st, b - r - u, a - r - u, a - r + u, b - r + u, -r.normalized())

func _add_helipad(pad_st: SurfaceTool, mark_st: SurfaceTool, center: Vector3, radius: float) -> void:
	var segs := 16
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := center + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := center + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		pad_st.set_normal(Vector3.UP)
		pad_st.add_vertex(center)
		pad_st.add_vertex(p1)
		pad_st.add_vertex(p0)

	var r_in := radius * 0.78
	var r_out := radius * 0.90
	var my := center.y + 0.06
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var i0 := Vector3(center.x + cos(a0) * r_in, my, center.z + sin(a0) * r_in)
		var i1 := Vector3(center.x + cos(a1) * r_in, my, center.z + sin(a1) * r_in)
		var o0 := Vector3(center.x + cos(a0) * r_out, my, center.z + sin(a0) * r_out)
		var o1 := Vector3(center.x + cos(a1) * r_out, my, center.z + sin(a1) * r_out)
		_add_quad(mark_st, i0, o0, o1, i1, Vector3.UP)

	_add_box(mark_st, Vector3(center.x - 2.4, my + 0.03, center.z), Vector3(1.1, 0.06, 6.2))
	_add_box(mark_st, Vector3(center.x + 2.4, my + 0.03, center.z), Vector3(1.1, 0.06, 6.2))
	_add_box(mark_st, Vector3(center.x, my + 0.03, center.z), Vector3(4.8, 0.06, 1.1))

func _signed_area_2d(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

func _make_mat(col: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = roughness
	m.metallic = metallic
	return m

func _make_emissive_mat(col: Color, emit_col: Color, emit_energy: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = emit_col
	m.emission_energy_multiplier = emit_energy
	m.roughness = roughness
	return m

func _make_transparent_mat(col: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = roughness
	m.metallic = metallic
	return m
