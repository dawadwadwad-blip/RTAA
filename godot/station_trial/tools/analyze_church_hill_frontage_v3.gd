extends SceneTree
## Phase 3 Church Hill Frontage Refinement, Confidence Audit & Contiguous Pilot Extractor.
## Fixes notch-edge misclassifications (like CH-04 2.95m jog) through a generalizable
## algorithm WITHOUT per-building hardcoded overrides:
##   - Minimum plausible facade width penalty (< 4.2m)
##   - Contiguous collinear edge span calculation (dot >= 0.978)
##   - Relative edge width bonus vs. building perimeter
##   - Road classification, street alignment, outward normal, address matching
##   - Party-wall detection (gap <= 1.35m, opposite normals)
##   - Corner secondary frontages
## Also matches nearby Mapillary CC BY-SA 4.0 pano metadata IDs/bearings to buildings.

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const MANIFEST_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_gis_manifest.json"
const HEIGHTMAP_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_heightmap.r16"
const BUILDINGS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_buildings.geojson"
const ROADS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_roads.geojson"
const MAPILLARY_PATH := BASE_DIR + "/outputs/whole-neighborhood-facades/mapillary-cache/metadata.json"
const PILOT_V1_PATH := BASE_DIR + "/data/church_hill_pilot_10.json"

const OUT_PILOT_V3 := BASE_DIR + "/data/church_hill_pilot_v3.json"
const OUT_AUDIT_V3 := BASE_DIR + "/data/church_hill_frontage_audit_v3.json"

const CH_MIN_X := -200.0
const CH_MAX_X := 650.0
const CH_MIN_Z := -450.0
const CH_MAX_Z := 550.0

# Contiguous real neighborhood pilot window around St. John's Historic District
const PILOT_MIN_X := 40.0
const PILOT_MAX_X := 340.0
const PILOT_MIN_Z := 40.0
const PILOT_MAX_Z := 380.0

var hm_bytes: PackedByteArray
var hm_w := 0
var hm_h := 0
var hm_min_e := 0.0
var hm_max_n := 0.0
var hm_dx := 1.0
var hm_dy := 1.0
var z_offset := 0.0
var z_scale := 1.0
var origin_e := 0.0
var origin_n := 0.0

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var manifest := _load_json(MANIFEST_PATH)
	var origin: Array = manifest.get("origin_grid_m_en", [286036.805939, 4156591.390745])
	origin_e = float(origin[0])
	origin_n = float(origin[1])

	var hm_info: Dictionary = manifest.get("heightmap", {})
	var hm_bounds: Array = hm_info.get("bounds_en_m", [])
	var hm_size: Array = hm_info.get("size_px", [])
	var hm_px: Array = hm_info.get("pixel_size_en_m", [])
	z_offset = float(hm_info.get("z_offset_m", 0.0))
	z_scale = float(hm_info.get("z_scale_per_code_m", 1.0))
	hm_bytes = FileAccess.get_file_as_bytes(HEIGHTMAP_PATH)
	hm_w = int(hm_size[0])
	hm_h = int(hm_size[1])
	hm_min_e = float(hm_bounds[0])
	hm_max_n = float(hm_bounds[3])
	hm_dx = float(hm_px[0])
	hm_dy = float(hm_px[1])

	var v1_data := _load_json(PILOT_V1_PATH)
	var v1_by_osm: Dictionary = {}
	for vb in v1_data.get("buildings", []):
		v1_by_osm[int(vb["osm_id"])] = vb

	var road_segs := _load_road_segments()
	var raw_bldgs := _load_buildings(v1_by_osm)
	var pano_pts := _load_mapillary_index()
	print("Loaded %d roads, %d buildings, %d local Mapillary panos" % [road_segs.size(), raw_bldgs.size(), pano_pts.size()])

	# Spatial hash for party-wall neighbor lookup
	var cell_size := 30.0
	var b_grid: Dictionary = {}
	for i in range(raw_bldgs.size()):
		var b: Dictionary = raw_bldgs[i]
		var key := Vector2i(int(floor(float(b["world_cx"]) / cell_size)), int(floor(float(b["world_cz"]) / cell_size)))
		if not b_grid.has(key):
			b_grid[key] = []
		b_grid[key].append(i)

	var analyzed: Array = []
	var by_osm: Dictionary = {}
	var conf_high := 0
	var conf_med := 0
	var conf_low := 0
	var low_conf_list: Array = []
	var osm_height_count := 0
	var corner_count := 0
	var party_bldg_count := 0

	for i in range(raw_bldgs.size()):
		var res := _analyze_building_v3(raw_bldgs[i], raw_bldgs, b_grid, cell_size, road_segs, pano_pts)
		analyzed.append(res)
		by_osm[int(res["osm_id"])] = res

		var c := float(res["front_confidence"])
		if c >= 0.80: conf_high += 1
		elif c >= 0.55: conf_med += 1
		else:
			conf_low += 1
			low_conf_list.append({
				"id": res["id"],
				"osm_id": int(res["osm_id"]),
				"confidence": c,
				"front_edge_idx": int(res["front_edge_idx"]),
				"front_edge_len_m": float(res["front_edge_len_m"]),
				"effective_span_m": float(res["effective_front_span_m"]),
				"road_name": res["front_road_name"],
				"road_class": res["front_road_class"],
				"reason": res["ambiguity_reason"],
			})
		if String(res["height_source"]) in ["osm_height_tag", "osm_levels_estimate"]:
			osm_height_count += 1
		if bool(res["is_corner"]):
			corner_count += 1
		if (res["party_wall_edges"] as Array).size() > 0:
			party_bldg_count += 1

	# Report CH-04 & CH-01 specifically to verify generalizable fix
	for vb in v1_data.get("buildings", []):
		var oid := int(vb["osm_id"])
		if by_osm.has(oid):
			var r: Dictionary = by_osm[oid]
			print("  PILOT %s osm=%d front=%d len=%.2fm eff_span=%.2fm conf=%.2f road='%s' [%s] corner=%s pw=%s roof=%s" % [
				vb["id"], oid, int(r["front_edge_idx"]),
				float(r["front_edge_len_m"]), float(r["effective_front_span_m"]),
				float(r["front_confidence"]), String(r["front_road_name"]),
				String(r["front_road_class"]), str(r["is_corner"]),
				str(r["party_wall_edges"]), String(r["roof_shape"])
			])

	# Build contiguous real Church Hill neighborhood pilot (~150-190 buildings)
	var pilot_bldgs: Array = []
	var pilot_used: Dictionary = {}
	# Always include original 10 first with their V1 IDs/labels
	for vb in v1_data.get("buildings", []):
		var oid := int(vb["osm_id"])
		if by_osm.has(oid):
			var entry: Dictionary = by_osm[oid].duplicate(true)
			entry["id"] = vb["id"]
			entry["label"] = vb["label"]
			entry["is_pilot_10"] = true
			pilot_bldgs.append(entry)
			pilot_used[oid] = true

	# Add contiguous real Church Hill buildings inside the pilot window up to 180 total
	var contiguous: Array = []
	for ab in analyzed:
		var oid := int(ab["osm_id"])
		if pilot_used.has(oid): continue
		var cx := float(ab["world_cx"])
		var cz := float(ab["world_cz"])
		if cx >= PILOT_MIN_X and cx <= PILOT_MAX_X and cz >= PILOT_MIN_Z and cz <= PILOT_MAX_Z:
			contiguous.append(ab)
	contiguous.sort_custom(func(a, b):
		var da := Vector2(float(a["world_cx"]) - 220.0, float(a["world_cz"]) - 240.0).length_squared()
		var db := Vector2(float(b["world_cx"]) - 220.0, float(b["world_cz"]) - 240.0).length_squared()
		return da < db
	)
	for cb in contiguous:
		if pilot_bldgs.size() >= 180: break
		pilot_bldgs.append(cb)
		pilot_used[int(cb["osm_id"])] = true

	# Also collect up to 6 low-confidence examples from all 975 for visual inspection
	low_conf_list.sort_custom(func(a, b): return float(a["confidence"]) < float(b["confidence"]))
	var low_conf_sample: Array = []
	for lc in low_conf_list:
		if low_conf_sample.size() >= 6: break
		var oid := int(lc["osm_id"])
		if by_osm.has(oid):
			low_conf_sample.append(by_osm[oid])

	# Collect pilot road segments for real street/sidewalk geometry
	var pilot_roads: Array = []
	for rs in road_segs:
		var a: Vector2 = rs["a"]
		var b_pt: Vector2 = rs["b"]
		if (a.x >= PILOT_MIN_X - 90.0 and a.x <= PILOT_MAX_X + 90.0 and a.y >= PILOT_MIN_Z - 90.0 and a.y <= PILOT_MAX_Z + 90.0) or \
		   (b_pt.x >= PILOT_MIN_X - 90.0 and b_pt.x <= PILOT_MAX_X + 90.0 and b_pt.y >= PILOT_MIN_Z - 90.0 and b_pt.y <= PILOT_MAX_Z + 90.0):
			pilot_roads.append({
				"a": [snappedf(a.x, 0.1), snappedf(a.y, 0.1)],
				"b": [snappedf(b_pt.x, 0.1), snappedf(b_pt.y, 0.1)],
				"road_class": rs["road_class"],
				"name": rs["name"],
			})

	var audit := {
		"schema": "church-hill-frontage-audit/v3",
		"total_buildings_analyzed": analyzed.size(),
		"confidence_distribution": {
			"high_ge_080": conf_high,
			"medium_055_079": conf_med,
			"low_lt_055": conf_low,
		},
		"corner_buildings": corner_count,
		"buildings_with_party_walls": party_bldg_count,
		"osm_measured_height_count": osm_height_count,
		"lidar_clip_status": "not_downloaded_offline_runner",
		"lidar_verified_metadata": {
			"point_cloud_url": "https://www.fisheries.noaa.gov/inport/item/80312",
			"dem_url": "https://www.fisheries.noaa.gov/inport/item/80311",
			"acquisition_dates": ["2025-02-14", "2025-02-17", "2025-03-01"],
			"pulse_density_pls_m2": 15.5,
			"vertical_accuracy_cm_rmsez": 10.0,
			"vertical_datum": "NAVD88 (GEOID18)",
		},
		"ground_elevation_source": "USGS 3DEP bare-earth DEM (rva_heightmap.r16, ~4.0m/px, meters)",
		"flagged_low_confidence_count": low_conf_list.size(),
		"flagged_low_confidence": low_conf_list.slice(0, 40),
	}
	_save_json(OUT_AUDIT_V3, audit)

	_save_json(OUT_PILOT_V3, {
		"schema": "church-hill-pilot/v3",
		"building_count": pilot_bldgs.size(),
		"road_segment_count": pilot_roads.size(),
		"buildings": pilot_bldgs,
		"low_confidence_sample": low_conf_sample,
		"roads": pilot_roads,
	})

	print("PHASE3_ANALYZE_DONE ms=%d total=%d pilot=%d roads=%d conf_high=%d conf_med=%d conf_low=%d osm_h=%d" % [
		Time.get_ticks_msec() - t0, analyzed.size(), pilot_bldgs.size(), pilot_roads.size(),
		conf_high, conf_med, conf_low, osm_height_count
	])
	quit(0)

func _analyze_building_v3(b: Dictionary, all_bldgs: Array, b_grid: Dictionary, cell_size: float, road_segs: Array, pano_pts: Array) -> Dictionary:
	var poly: PackedVector2Array = b["poly_world"]
	var n := poly.size()
	var cx := float(b["world_cx"])
	var cz := float(b["world_cz"])
	var addr_st := String(b["addr_street_norm"])

	# Neighbor edges for party-wall detection
	var gcx := int(floor(cx / cell_size))
	var gcz := int(floor(cz / cell_size))
	var neighbor_edges: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(gcx + dx, gcz + dz)
			if not b_grid.has(key): continue
			for nidx in b_grid[key]:
				var nb: Dictionary = all_bldgs[nidx]
				if int(nb["osm_id"]) == int(b["osm_id"]): continue
				var npoly: PackedVector2Array = nb["poly_world"]
				for k in range(npoly.size()):
					var na := npoly[k]
					var nc := npoly[(k + 1) % npoly.size()]
					var ne := nc - na
					var nl := ne.length()
					if nl < 1.2: continue
					neighbor_edges.append({"a": na, "b": nc, "nrm": Vector2(ne.y, -ne.x) / nl})

	# Compute raw edge normals, lengths, and max building edge length
	var edge_len: Array[float] = []
	var edge_nrm: Array[Vector2] = []
	var edge_dir: Array[Vector2] = []
	var edge_mid: Array[Vector2] = []
	var max_elen := 0.1
	for i in range(n):
		var a := poly[i]
		var c := poly[(i + 1) % n]
		var e := c - a
		var l := e.length()
		edge_len.append(l)
		max_elen = maxf(max_elen, l)
		if l > 0.05:
			edge_dir.append(e / l)
			edge_nrm.append(Vector2(e.y, -e.x) / l)
		else:
			edge_dir.append(Vector2.RIGHT)
			edge_nrm.append(Vector2.DOWN)
		edge_mid.append((a + c) * 0.5)

	# Contiguous collinear edge span (merges segmented front walls whose normals agree within ~12 deg)
	var eff_span: Array[float] = []
	for i in range(n):
		var total_s := edge_len[i]
		var ni := edge_nrm[i]
		var prev := (i - 1 + n) % n
		if prev != i and ni.dot(edge_nrm[prev]) >= 0.978:
			total_s += edge_len[prev]
		var nxt := (i + 1) % n
		if nxt != i and nxt != prev and ni.dot(edge_nrm[nxt]) >= 0.978:
			total_s += edge_len[nxt]
		eff_span.append(total_s)

	var local_roads: Array = []
	var b_center := Vector2(cx, cz)
	for rs in road_segs:
		if _dist_point_to_seg(b_center, rs["a"], rs["b"]) <= 58.0:
			local_roads.append(rs)

	var edge_scores: Array = []
	var party_edges: Array = []
	var has_alley := false

	for i in range(n):
		var elen := edge_len[i]
		var span := eff_span[i]
		var mid := edge_mid[i]
		var edir := edge_dir[i]
		var nrm := edge_nrm[i]
		if elen < 0.4:
			edge_scores.append({"idx": i, "score": -999.0, "is_party": false, "road_class": "none", "road_name": "", "dist": 999.0, "len": elen, "span": span, "nrm": nrm, "align": 0.0})
			continue

		var is_party := false
		for ne in neighbor_edges:
			if nrm.dot(ne["nrm"]) > -0.88: continue
			if _dist_point_to_seg(mid, ne["a"], ne["b"]) <= 1.35:
				is_party = true
				break
		if is_party:
			party_edges.append(i)

		var best_score := -100.0
		var best_rclass := "none"
		var best_rname := ""
		var best_dist := 999.0
		var best_align := 0.0

		for rs in local_roads:
			var dist := _dist_point_to_seg(mid, rs["a"], rs["b"])
			if dist > 45.0: continue
			var rclass := String(rs["road_class"])
			if rclass == "alley" and dist <= 22.0:
				has_alley = true
			var align := absf(edir.dot(rs["dir"]))
			var to_road := _closest_point_on_seg(mid, rs["a"], rs["b"]) - mid
			if to_road.length() < 0.1: continue
			var faces_road := nrm.dot(to_road.normalized())
			if faces_road < 0.25: continue

			var cls_weight := 0.0
			match rclass:
				"primary_street": cls_weight = 1.25
				"secondary_street": cls_weight = 1.15
				"residential_street": cls_weight = 1.05
				"service": cls_weight = 0.20
				"alley": cls_weight = -0.40

			var dist_score := clampf(1.0 - dist / 38.0, 0.0, 1.0)
			var addr_bonus := 0.0
			if addr_st != "" and String(rs["name_norm"]) != "":
				if String(rs["name_norm"]).find(addr_st) >= 0 or addr_st.find(String(rs["name_norm"])) >= 0:
					addr_bonus = 0.65

			# Generalizable width & notch-edge penalty:
			#   - Penalizes short projecting notch/jog edges (< 4.2m) unless collinearly backed
			#   - Uses effective collinear span for relative width credit
			var width_penalty := 0.0
			if span < 2.8:
				width_penalty = -1.25
			elif span < 4.2:
				width_penalty = -0.75 * ((4.2 - span) / 1.4)
			elif elen < 3.6 and span >= 4.2:
				# Segmented piece of a real facade: slight preference for the wider sibling
				width_penalty = -0.22
			var rel_width_bonus := clampf((span / max_elen) * 0.35, 0.0, 0.35)

			var sc := cls_weight * 0.45 + dist_score * 0.85 + align * 0.45 + faces_road * 0.35 + addr_bonus + width_penalty + rel_width_bonus
			if is_party:
				sc -= 2.0

			if sc > best_score:
				best_score = sc
				best_rclass = rclass
				best_rname = String(rs["name"])
				best_dist = dist
				best_align = align

		edge_scores.append({
			"idx": i, "score": best_score, "is_party": is_party,
			"road_class": best_rclass, "road_name": best_rname,
			"dist": best_dist, "len": elen, "span": span, "nrm": nrm, "align": best_align,
		})

	var front_idx := 0
	var best_s := -9999.0
	for es in edge_scores:
		if float(es["score"]) > best_s:
			best_s = float(es["score"])
			front_idx = int(es["idx"])

	var f_es: Dictionary = edge_scores[front_idx]
	var f_nrm: Vector2 = f_es["nrm"]
	var confidence := clampf((float(f_es["score"]) + 0.15) / 2.25, 0.12, 0.96)
	var reason := "clear_street_front"
	if float(f_es["score"]) < -50.0:
		confidence = 0.18
		reason = "no_adjacent_road_within_45m"
	elif String(f_es["road_class"]) in ["alley", "service"]:
		confidence = minf(confidence, 0.48)
		reason = "alley_or_service_only"
	elif float(f_es["span"]) < 4.2:
		confidence = minf(confidence, 0.52)
		reason = "narrow_front_edge_lt_4_2m"
	elif float(f_es["dist"]) > 28.0:
		confidence = minf(confidence, 0.54)
		reason = "deep_setback_gt_28m"
	elif bool(f_es["is_party"]):
		confidence = minf(confidence, 0.35)
		reason = "party_wall_fallback"

	# Corner secondary frontages
	var secondary: Array = []
	var f_rname := String(f_es["road_name"])
	for es in edge_scores:
		var ei := int(es["idx"])
		if ei == front_idx or bool(es["is_party"]): continue
		if String(es["road_class"]) in ["primary_street", "secondary_street", "residential_street"]:
			var diff_street := (String(es["road_name"]) != f_rname) or (absf(f_nrm.dot(es["nrm"])) < 0.45)
			if diff_street and float(es["dist"]) <= 22.0 and float(es["span"]) >= 4.0 and float(es["align"]) >= 0.65:
				secondary.append(ei)

	var edge_roles: Array = []
	for es in edge_scores:
		var ei := int(es["idx"])
		if ei == front_idx:
			edge_roles.append("front_primary")
		elif secondary.has(ei):
			edge_roles.append("front_secondary")
		elif bool(es["is_party"]):
			edge_roles.append("party_wall")
		elif f_nrm.dot(es["nrm"]) < -0.55 or (String(es["road_class"]) == "alley" and float(es["dist"]) <= 22.0):
			edge_roles.append("rear")
		else:
			edge_roles.append("exposed_side")

	# Nearest local Mapillary CC BY-SA 4.0 pano reference (metadata only)
	var ref_pano_id := ""
	var ref_pano_dist := 999.0
	var ref_pano_compass := 0.0
	var f_mid_w := edge_mid[front_idx]
	for pp in pano_pts:
		var d := f_mid_w.distance_to(pp["pos"])
		if d < ref_pano_dist and d <= 45.0:
			ref_pano_dist = d
			ref_pano_id = String(pp["id"])
			ref_pano_compass = float(pp["compass"])

	var res := b.duplicate(true)
	res.erase("poly_world")
	res["front_edge_idx"] = front_idx
	res["front_edge_len_m"] = snappedf(float(f_es["len"]), 0.01)
	res["effective_front_span_m"] = snappedf(float(f_es["span"]), 0.01)
	res["front_normal"] = [snappedf(f_nrm.x, 0.001), snappedf(f_nrm.y, 0.001)]
	res["front_confidence"] = snappedf(confidence, 0.01)
	res["ambiguity_reason"] = reason
	res["front_road_name"] = f_rname
	res["front_road_class"] = String(f_es["road_class"])
	res["front_dist_m"] = snappedf(float(f_es["dist"]), 0.1)
	res["secondary_front_edge_indices"] = secondary
	res["is_corner"] = secondary.size() > 0
	res["party_wall_edges"] = party_edges
	res["has_alley_adjacent"] = has_alley
	res["edge_roles"] = edge_roles
	res["bay_count"] = clampi(int(round(float(f_es["span"]) / 2.65)), 2, 5)
	res["ref_mapillary_pano_id"] = ref_pano_id
	res["ref_mapillary_dist_m"] = snappedf(ref_pano_dist, 0.1) if ref_pano_id != "" else -1.0
	res["ref_mapillary_compass_deg"] = snappedf(ref_pano_compass, 0.1)
	return res

func _load_mapillary_index() -> Array:
	var out: Array = []
	var f := FileAccess.open(MAPILLARY_PATH, FileAccess.READ)
	if f == null: return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY: return out
	for p in parsed.get("panos", []):
		if not (p is Dictionary): continue
		var g: Dictionary = p.get("computed_geometry", p.get("geometry", {}))
		var c: Array = g.get("coordinates", [])
		if c.size() < 2: continue
		var en := _wgs84_to_utm18n(float(c[0]), float(c[1]))
		var lx := en.x - origin_e
		var lz := -(en.y - origin_n)
		if lx < CH_MIN_X - 40.0 or lx > CH_MAX_X + 40.0 or lz < CH_MIN_Z - 40.0 or lz > CH_MAX_Z + 40.0:
			continue
		out.append({
			"id": String(p.get("id", "")),
			"pos": Vector2(lx, lz),
			"compass": float(p.get("computed_compass_angle", p.get("compass_angle", 0.0))),
		})
	return out

func _load_road_segments() -> Array:
	var out: Array = []
	var f := FileAccess.open(ROADS_PATH, FileAccess.READ)
	if f == null: return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY: return out
	for feat in parsed.get("features", []):
		if not (feat is Dictionary): continue
		var props: Dictionary = feat.get("properties", {})
		var tags: Dictionary = props.get("tags", {})
		var rclass := _classify_road(String(tags.get("highway", "")), String(tags.get("service", "")))
		if rclass == "ignore": continue
		var rname := String(tags.get("name", ""))
		var pts: Array = props.get("centerline_local_xz_m", [])
		for i in range(pts.size() - 1):
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			if maxf(a.x, b.x) < CH_MIN_X - 80.0 or minf(a.x, b.x) > CH_MAX_X + 80.0 or maxf(a.y, b.y) < CH_MIN_Z - 80.0 or minf(a.y, b.y) > CH_MAX_Z + 80.0:
				continue
			var d := b - a
			var l := d.length()
			if l < 0.5: continue
			out.append({"a": a, "b": b, "dir": d / l, "road_class": rclass, "name": rname, "name_norm": rname.to_lower().strip_edges()})
	return out

func _classify_road(hw: String, service: String) -> String:
	match hw:
		"primary", "primary_link", "trunk", "trunk_link": return "primary_street"
		"secondary", "secondary_link", "tertiary", "tertiary_link": return "secondary_street"
		"residential", "unclassified", "living_street": return "residential_street"
		"service": return "alley" if (service == "alley" or service == "") else "service"
		_: return "ignore"

func _load_buildings(v1_by_osm: Dictionary) -> Array:
	var out: Array = []
	var f := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	if f == null: return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY: return out

	var palette := [
		{"cls": "italianate_rowhouse", "porch": "full_covered", "win": "arched", "cornice": "bracketed", "wall": "#a25d45", "trim": "#e9e2d5", "door": "#323c36"},
		{"cls": "victorian_bay_rowhouse", "porch": "spindle_screen", "win": "2over2", "cornice": "bracketed", "wall": "#8e4f3c", "trim": "#e4dccb", "door": "#2f3942"},
		{"cls": "greek_revival_rowhouse", "porch": "hipped_hood", "win": "6over6", "cornice": "molded", "wall": "#9b5640", "trim": "#ede7da", "door": "#4c2c24"},
		{"cls": "frame_clapboard", "porch": "full_covered", "win": "6over6", "cornice": "molded", "wall": "#7b8f8c", "trim": "#f0ece2", "door": "#6e3a2d"},
		{"cls": "corner_storefront", "porch": "none", "win": "storefront", "cornice": "bracketed", "wall": "#b36b4e", "trim": "#e8e2d6", "door": "#2c2e32"},
	]

	for fv in parsed.get("features", []):
		if not (fv is Dictionary): continue
		var geom: Dictionary = fv.get("geometry", {})
		if String(geom.get("type", "")) != "Polygon": continue
		var coords: Array = geom.get("coordinates", [])
		if coords.is_empty(): continue
		var ring: Array = coords[0]
		if ring.size() < 4: continue
		var props: Dictionary = fv.get("properties", {})
		var osm_id := int(props.get("osm_id", 0))
		var is_v1 := v1_by_osm.has(osm_id)
		var count := ring.size()
		if absf(float(ring[0][0]) - float(ring[count - 1][0])) < 1e-9 and absf(float(ring[0][1]) - float(ring[count - 1][1])) < 1e-9:
			count -= 1
		if count < 3: continue

		var tmp := []
		var sx := 0.0; var sz := 0.0
		for i in range(count):
			var en := _wgs84_to_utm18n(float(ring[i][0]), float(ring[i][1]))
			var lx := en.x - origin_e
			var lz := -(en.y - origin_n)
			tmp.append(Vector2(lx, lz))
			sx += lx; sz += lz
		var cx := sx / float(count)
		var cz := sz / float(count)
		if not is_v1 and (cx < CH_MIN_X or cx > CH_MAX_X or cz < CH_MIN_Z or cz > CH_MAX_Z):
			continue

		var poly := PackedVector2Array()
		for v in tmp: poly.append(v - Vector2(cx, cz))
		if _signed_area(poly) < 0.0: poly.reverse()
		var area := absf(_signed_area(poly))
		if not is_v1 and (area < 35.0 or area > 1400.0): continue

		var pts_local := []; var pts_world := []
		var poly_w := PackedVector2Array()
		var g_min := 9999.0; var g_max := -9999.0
		for v in poly:
			var wp := v + Vector2(cx, cz)
			pts_local.append([snappedf(v.x, 0.01), snappedf(v.y, 0.01)])
			pts_world.append([snappedf(wp.x, 0.01), snappedf(wp.y, 0.01)])
			poly_w.append(wp)
			var gy := _sample_heightmap(origin_e + wp.x, origin_n - wp.y)
			g_min = minf(g_min, gy); g_max = maxf(g_max, gy)
		var g_c := _sample_heightmap(origin_e + cx, origin_n - cz)

		var tags: Dictionary = props.get("tags", {})
		var h_info := _derive_height_and_roof(tags, area, osm_id)
		var st: Dictionary
		var bseed := 4100 + (absi(osm_id) % 9973)
		if is_v1:
			var vb: Dictionary = v1_by_osm[osm_id]
			st = {"cls": vb["arch_class"], "porch": vb["porch_type"], "win": vb["window_style"], "cornice": vb["cornice_style"], "wall": vb["wall_color"], "trim": vb["trim_color"], "door": vb["door_color"]}
			bseed = int(vb["seed"])
		else:
			st = palette[absi(osm_id) % palette.size()]

		out.append({
			"id": "CH-%d" % osm_id,
			"osm_id": osm_id,
			"label": ("%s %s" % [String(tags.get("addr:housenumber", "")), String(tags.get("addr:street", ""))]).strip_edges(),
			"world_cx": snappedf(cx, 0.01),
			"world_cz": snappedf(cz, 0.01),
			"area_m2": snappedf(area, 0.1),
			"pts_xz_local": pts_local,
			"pts_xz_world": pts_world,
			"poly_world": poly_w,
			"ground_y": snappedf(g_c, 0.02),
			"ground_y_min": snappedf(g_min, 0.02),
			"ground_y_max": snappedf(g_max, 0.02),
			"eave_height_m": h_info["eave_m"],
			"max_roof_height_m": h_info["max_m"],
			"height_m": h_info["eave_m"],
			"height_source": h_info["source"],
			"roof_shape": h_info["roof_shape"],
			"roof_style": h_info["roof_style"],
			"vertical_datum": "USGS_3DEP_meters_no_shift",
			"addr_street_norm": String(tags.get("addr:street", "")).to_lower().strip_edges(),
			"arch_class": st["cls"],
			"porch_type": st["porch"],
			"window_style": st["win"],
			"cornice_style": st["cornice"],
			"wall_color": st["wall"],
			"trim_color": st["trim"],
			"door_color": st["door"],
			"seed": bseed,
		})
	return out

func _derive_height_and_roof(tags: Dictionary, area: float, osm_id: int) -> Dictionary:
	var raw_h := String(tags.get("height", "")).replace("m", "").strip_edges()
	var raw_lvl := String(tags.get("building:levels", "")).strip_edges()
	var raw_roof := String(tags.get("roof:shape", "")).to_lower().strip_edges()
	var eave_m := 0.0
	var src := ""
	if raw_h.is_valid_float() and float(raw_h) > 2.5 and float(raw_h) < 90.0:
		eave_m = float(raw_h); src = "osm_height_tag"
	elif raw_lvl.is_valid_float() and float(raw_lvl) >= 1.0 and float(raw_lvl) <= 30.0:
		eave_m = 3.2 + (float(raw_lvl) - 1.0) * 3.1; src = "osm_levels_estimate"
	else:
		var bt := String(tags.get("building", "")).to_lower()
		if bt in ["garage", "shed", "outbuilding"]:
			eave_m = 3.4; src = "fallback_outbuilding"
		elif area > 220.0:
			eave_m = 9.8; src = "fallback_civic_2_5_story"
		else:
			var r := absi(osm_id) % 10
			eave_m = 7.4 if r < 3 else (8.6 if r < 7 else 10.6)
			src = "fallback_church_hill_rowhouse"

	var roof_shape := "gabled"
	if raw_roof in ["gabled", "gable", "gambrel"]: roof_shape = "gabled"
	elif raw_roof in ["hipped", "hip", "pyramidal"]: roof_shape = "hipped"
	elif raw_roof in ["skillion", "shed"]: roof_shape = "shed"
	elif raw_roof == "flat": roof_shape = "parapet"
	else:
		var rr := absi(osm_id * 7) % 10
		roof_shape = "parapet" if rr < 3 else ("gabled" if rr < 7 else ("hipped" if rr < 9 else "shed"))

	var ridge_add := 0.36 if roof_shape == "parapet" else (0.95 if roof_shape == "shed" else (2.35 if roof_shape == "gabled" else 1.85))
	return {"eave_m": snappedf(eave_m, 0.1), "max_m": snappedf(eave_m + ridge_add, 0.1), "source": src, "roof_shape": roof_shape, "roof_style": "slate" if absi(osm_id) % 3 == 0 else "standing_seam"}

func _closest_point_on_seg(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a; var l2 := ab.length_squared()
	return a if l2 < 1e-6 else a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0)

func _dist_point_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(_closest_point_on_seg(p, a, b))

func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0; var n := poly.size()
	for i in range(n): s += poly[i].x * poly[(i + 1) % n].y - poly[(i + 1) % n].x * poly[i].y
	return s * 0.5

func _sample_heightmap(easting: float, northing: float) -> float:
	var fx := (easting - hm_min_e) / hm_dx - 0.5
	var fy := (hm_max_n - northing) / hm_dy - 0.5
	var x0 := clampi(int(floor(fx)), 0, hm_w - 2)
	var y0 := clampi(int(floor(fy)), 0, hm_h - 2)
	var tx := clampf(fx - float(x0), 0.0, 1.0)
	var ty := clampf(fy - float(y0), 0.0, 1.0)
	var h00 := _hm_code(x0, y0); var h10 := _hm_code(x0 + 1, y0)
	var h01 := _hm_code(x0, y0 + 1); var h11 := _hm_code(x0 + 1, y0 + 1)
	return z_offset + lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), ty) * z_scale

func _hm_code(x: int, y: int) -> float:
	var idx := (y * hm_w + x) * 2
	return 0.0 if (idx < 0 or idx + 1 >= hm_bytes.size()) else float(int(hm_bytes[idx]) | (int(hm_bytes[idx + 1]) << 8))

func _wgs84_to_utm18n(lon_deg: float, lat_deg: float) -> Vector2:
	var a := 6378137.0; var f := 1.0 / 298.257223563
	var e2 := f * (2.0 - f); var ep2 := e2 / (1.0 - e2); var k0 := 0.9996
	var lat := deg_to_rad(lat_deg); var lon := deg_to_rad(lon_deg)
	var s_lat := sin(lat); var c_lat := cos(lat); var t_lat := tan(lat)
	var N := a / sqrt(1.0 - e2 * s_lat * s_lat); var T := t_lat * t_lat; var C := ep2 * c_lat * c_lat
	var A := (lon - deg_to_rad(-75.0)) * c_lat
	var M := a * ((1.0 - e2/4.0 - 3.0*e2*e2/64.0) * lat - (3.0*e2/8.0 + 3.0*e2*e2/32.0) * sin(2.0*lat) + (15.0*e2*e2/256.0) * sin(4.0*lat))
	return Vector2(500000.0 + k0 * N * (A + (1.0 - T + C)*A*A*A/6.0 + (5.0 - 18.0*T + T*T + 72.0*C - 58.0*ep2)*A*A*A*A*A/120.0), k0 * (M + N * t_lat * (A*A/2.0 + (5.0 - T + 9.0*C + 4.0*C*C)*A*A*A*A/24.0)))

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var p: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return p if typeof(p) == TYPE_DICTIONARY else {}

func _save_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()
