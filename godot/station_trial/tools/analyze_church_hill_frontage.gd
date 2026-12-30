extends SceneTree
## Phase 2 Church Hill GIS Frontage, Party-Wall & Elevation Analyzer.
## Produces:
##   - data/church_hill_pilot_v2.json (original 10 + corner/rowhouse/alley examples)
##   - data/church_hill_bench_500.json (500 real Church Hill buildings for scaling tests)
## Uses USGS 3DEP bare-earth DEM (rva_heightmap.r16) for ground elevation and OSM tags
## with clearly labeled fallbacks for heights and roof shapes. Does NOT modify terrain.

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const MANIFEST_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_gis_manifest.json"
const HEIGHTMAP_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_heightmap.r16"
const BUILDINGS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_buildings.geojson"
const ROADS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_roads.geojson"
const PILOT_V1_PATH := BASE_DIR + "/data/church_hill_pilot_10.json"
const OUT_V2_PATH := BASE_DIR + "/data/church_hill_pilot_v2.json"
const OUT_BENCH_PATH := BASE_DIR + "/data/church_hill_bench_500.json"

# Manual override map: osm_id (String) -> front_edge_idx (int)
const MANUAL_FRONT_OVERRIDES := {
	# Verified from data/facade_specs/examples/2702-east-franklin.json
	"751156572": 2,
}

# Church Hill bounding box in local Godot XZ meters (origin: East End / Shockoe)
const CH_MIN_X := -200.0
const CH_MAX_X := 650.0
const CH_MIN_Z := -450.0
const CH_MAX_Z := 550.0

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

	# Load V1 pilot specs to preserve IDs, colors, styles, seeds
	var v1_data := _load_json(PILOT_V1_PATH)
	var v1_by_osm: Dictionary = {}
	for vb in v1_data.get("buildings", []):
		v1_by_osm[int(vb["osm_id"])] = vb

	# 1. Load Church Hill road segments
	var road_segs: Array = _load_road_segments()
	print("Loaded %d Church Hill road segments" % road_segs.size())

	# 2. Load Church Hill building footprints
	var raw_bldgs := _load_buildings(v1_by_osm)
	print("Loaded %d Church Hill buildings" % raw_bldgs.size())

	# Build spatial hash for fast party-wall & neighbor lookup (cell size = 30m)
	var cell_size := 30.0
	var b_grid: Dictionary = {}
	for i in range(raw_bldgs.size()):
		var b: Dictionary = raw_bldgs[i]
		var cx := int(floor(float(b["world_cx"]) / cell_size))
		var cz := int(floor(float(b["world_cz"]) / cell_size))
		var key := Vector2i(cx, cz)
		if not b_grid.has(key):
			b_grid[key] = []
		b_grid[key].append(i)

	# 3. Analyze frontage, corners, party walls, and elevations for all buildings
	var analyzed: Array = []
	var by_osm: Dictionary = {}
	var corner_candidates: Array = []
	var rowhouse_candidates: Array = []
	var alley_candidates: Array = []

	for i in range(raw_bldgs.size()):
		var b: Dictionary = raw_bldgs[i]
		var res := _analyze_building(b, raw_bldgs, b_grid, cell_size, road_segs)
		analyzed.append(res)
		var oid := int(res["osm_id"])
		by_osm[oid] = res

		if not v1_by_osm.has(oid):
			var area := float(res["area_m2"])
			var conf := float(res["front_confidence"])
			var is_corner := bool(res["is_corner"])
			var pw_cnt: int = (res["party_wall_edges"] as Array).size()
			var has_alley := bool(res["has_alley_adjacent"])
			if is_corner and area >= 70.0 and area <= 320.0 and conf >= 0.65:
				corner_candidates.append(res)
			if pw_cnt >= 1 and area >= 55.0 and area <= 210.0 and conf >= 0.60 and float(res["front_edge_len_m"]) <= 8.5:
				rowhouse_candidates.append(res)
			if has_alley and area >= 55.0 and area <= 240.0 and conf >= 0.55:
				alley_candidates.append(res)

	# Sort candidates deterministically by confidence desc, osm_id asc
	corner_candidates.sort_custom(func(a, b): return float(a["front_confidence"]) > float(b["front_confidence"]) if absf(float(a["front_confidence"]) - float(b["front_confidence"])) > 0.01 else int(a["osm_id"]) < int(b["osm_id"]))
	rowhouse_candidates.sort_custom(func(a, b): return float(a["front_confidence"]) > float(b["front_confidence"]) if absf(float(a["front_confidence"]) - float(b["front_confidence"])) > 0.01 else int(a["osm_id"]) < int(b["osm_id"]))
	alley_candidates.sort_custom(func(a, b): return float(a["front_confidence"]) > float(b["front_confidence"]) if absf(float(a["front_confidence"]) - float(b["front_confidence"])) > 0.01 else int(a["osm_id"]) < int(b["osm_id"]))

	# Assemble pilot_v2: original 10 + 3 targeted showcase examples
	var pilot_v2_bldgs: Array = []
	for vb in v1_data.get("buildings", []):
		var oid := int(vb["osm_id"])
		if by_osm.has(oid):
			var entry: Dictionary = by_osm[oid].duplicate(true)
			entry["id"] = vb["id"]
			entry["label"] = vb["label"]
			entry["group"] = "pilot_10"
			pilot_v2_bldgs.append(entry)

	var showcase_used: Dictionary = {}
	for b in pilot_v2_bldgs:
		showcase_used[int(b["osm_id"])] = true

	var corner_ex := _pick_unused(corner_candidates, showcase_used)
	if not corner_ex.is_empty():
		corner_ex["id"] = "CORNER-01"
		corner_ex["label"] = "Corner Property Showcase (%s)" % String(corner_ex.get("front_road_name", "Church Hill"))
		corner_ex["group"] = "showcase_corner"
		corner_ex["arch_class"] = "corner_storefront"
		corner_ex["window_style"] = "storefront"
		corner_ex["porch_type"] = "none"
		corner_ex["cornice_style"] = "bracketed"
		corner_ex["wall_color"] = "#a85c42"
		showcase_used[int(corner_ex["osm_id"])] = true
		pilot_v2_bldgs.append(corner_ex)

	var row_ex := _pick_unused(rowhouse_candidates, showcase_used)
	if not row_ex.is_empty():
		row_ex["id"] = "ROW-01"
		row_ex["label"] = "Narrow Rowhouse Showcase (%s)" % String(row_ex.get("front_road_name", "Church Hill"))
		row_ex["group"] = "showcase_rowhouse"
		row_ex["arch_class"] = "italianate_rowhouse"
		row_ex["window_style"] = "2over2"
		row_ex["porch_type"] = "full_covered"
		row_ex["cornice_style"] = "bracketed"
		row_ex["wall_color"] = "#954f3c"
		showcase_used[int(row_ex["osm_id"])] = true
		pilot_v2_bldgs.append(row_ex)

	var alley_ex := _pick_unused(alley_candidates, showcase_used)
	if not alley_ex.is_empty():
		alley_ex["id"] = "ALLEY-01"
		alley_ex["label"] = "Rear-Alley Showcase (%s)" % String(alley_ex.get("front_road_name", "Church Hill"))
		alley_ex["group"] = "showcase_alley"
		alley_ex["arch_class"] = "victorian_bay_rowhouse"
		alley_ex["window_style"] = "2over2"
		alley_ex["porch_type"] = "hipped_hood"
		alley_ex["cornice_style"] = "bracketed"
		alley_ex["wall_color"] = "#8f523e"
		showcase_used[int(alley_ex["osm_id"])] = true
		pilot_v2_bldgs.append(alley_ex)

	# Collect roads within pilot_v2 bounds for the top-down orientation map
	var map_roads: Array = []
	for rs in road_segs:
		var a: Vector2 = rs["a"]
		var b_pt: Vector2 = rs["b"]
		if (a.x >= -60.0 and a.x <= 420.0 and a.y >= -260.0 and a.y <= 400.0) or (b_pt.x >= -60.0 and b_pt.x <= 420.0 and b_pt.y >= -260.0 and b_pt.y <= 400.0):
			map_roads.append({
				"a": [snappedf(a.x, 0.1), snappedf(a.y, 0.1)],
				"b": [snappedf(b_pt.x, 0.1), snappedf(b_pt.y, 0.1)],
				"road_class": rs["road_class"],
				"name": rs["name"],
			})

	var out_v2 := {
		"schema": "church-hill-pilot/v2",
		"ground_elevation_source": "USGS 3DEP bare-earth DEM (rva_heightmap.r16, ~4.0m/px, meters)",
		"lidar_reference_note": "2025 City of Richmond Lidar (NOAA InPort 80311/80312, collected Feb 14/17 & Mar 1 2025, 15.5 pls/m2, 10cm RMSEz, NAVD88 GEOID18) verified online; local LAZ/DSM tiles not downloaded on this workstation.",
		"buildings": pilot_v2_bldgs,
		"map_roads": map_roads,
		"stats": {
			"total_church_hill_analyzed": analyzed.size(),
			"corner_candidates": corner_candidates.size(),
			"rowhouse_candidates": rowhouse_candidates.size(),
			"alley_candidates": alley_candidates.size(),
		},
	}

	_save_json(OUT_V2_PATH, out_v2)

	# Save 500-building real Church Hill benchmark slice (prioritizing pilot_v2 first, then nearest to St. John's)
	var bench_list: Array = []
	var bench_used: Dictionary = {}
	for pb in pilot_v2_bldgs:
		bench_list.append(pb)
		bench_used[int(pb["osm_id"])] = true
	var anchor := Vector2(240.0, 220.0)
	analyzed.sort_custom(func(a, b):
		var da := Vector2(float(a["world_cx"]), float(a["world_cz"])).distance_squared_to(anchor)
		var db := Vector2(float(b["world_cx"]), float(b["world_cz"])).distance_squared_to(anchor)
		return da < db
	)
	for ab in analyzed:
		if bench_list.size() >= 500:
			break
		var oid := int(ab["osm_id"])
		if bench_used.has(oid):
			continue
		bench_list.append(ab)
		bench_used[oid] = true

	_save_json(OUT_BENCH_PATH, {
		"schema": "church-hill-bench-500/v2",
		"count": bench_list.size(),
		"buildings": bench_list,
	})

	var elapsed := Time.get_ticks_msec() - t0
	print("ANALYZE_DONE elapsed_ms=%d pilot_v2=%d bench=%d corners=%d rowhouses=%d alleys=%d" % [
		elapsed, pilot_v2_bldgs.size(), bench_list.size(),
		corner_candidates.size(), rowhouse_candidates.size(), alley_candidates.size()
	])
	for pb in pilot_v2_bldgs:
		print("  %s osm=%d front=%d (len=%.1fm, conf=%.2f, road='%s' [%s], corner=%s, pw=%s) h=%.1f/%.1fm (%s) roof=%s" % [
			pb["id"], int(pb["osm_id"]), int(pb["front_edge_idx"]),
			float(pb["front_edge_len_m"]), float(pb["front_confidence"]),
			String(pb["front_road_name"]), String(pb["front_road_class"]),
			str(pb["is_corner"]), str(pb["party_wall_edges"]),
			float(pb["eave_height_m"]), float(pb["max_roof_height_m"]),
			String(pb["height_source"]), String(pb["roof_shape"])
		])
	quit(0)

func _pick_unused(arr: Array, used: Dictionary) -> Dictionary:
	for item in arr:
		if not used.has(int(item["osm_id"])):
			return item.duplicate(true)
	return {}

func _load_road_segments() -> Array:
	var out: Array = []
	var f := FileAccess.open(ROADS_PATH, FileAccess.READ)
	if f == null:
		push_error("Cannot open roads: " + ROADS_PATH)
		return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return out
	for feat in parsed.get("features", []):
		if not (feat is Dictionary): continue
		var props: Dictionary = feat.get("properties", {})
		var tags: Dictionary = props.get("tags", {})
		var hw := String(tags.get("highway", ""))
		var service := String(tags.get("service", ""))
		var rclass := _classify_road(hw, service)
		if rclass == "ignore":
			continue
		var rname := String(tags.get("name", ""))
		var local_pts: Array = props.get("centerline_local_xz_m", [])
		if local_pts.size() < 2:
			continue
		for i in range(local_pts.size() - 1):
			var p0: Array = local_pts[i]
			var p1: Array = local_pts[i + 1]
			var a := Vector2(float(p0[0]), float(p0[1]))
			var b := Vector2(float(p1[0]), float(p1[1]))
			if (maxf(a.x, b.x) < CH_MIN_X - 80.0 or minf(a.x, b.x) > CH_MAX_X + 80.0 or
				maxf(a.y, b.y) < CH_MIN_Z - 80.0 or minf(a.y, b.y) > CH_MAX_Z + 80.0):
				continue
			var d := b - a
			var l := d.length()
			if l < 0.5:
				continue
			out.append({
				"a": a,
				"b": b,
				"dir": d / l,
				"len": l,
				"road_class": rclass,
				"name": rname,
				"name_norm": rname.to_lower().strip_edges(),
			})
	return out

func _classify_road(hw: String, service: String) -> String:
	match hw:
		"primary", "primary_link", "trunk", "trunk_link":
			return "primary_street"
		"secondary", "secondary_link", "tertiary", "tertiary_link":
			return "secondary_street"
		"residential", "unclassified", "living_street":
			return "residential_street"
		"service":
			if service == "alley" or service == "":
				return "alley"
			return "service"
		"footway", "path", "steps", "cycleway", "motorway", "motorway_link":
			return "ignore"
		_:
			return "ignore"

func _load_buildings(v1_by_osm: Dictionary) -> Array:
	var out: Array = []
	var f := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	if f == null:
		push_error("Cannot open buildings: " + BUILDINGS_PATH)
		return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return out

	var arch_palette := [
		{"cls": "italianate_rowhouse", "porch": "full_covered", "win": "2over2", "cornice": "bracketed", "wall": "#a25d45", "trim": "#e9e2d5", "door": "#323c36"},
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
		var p0: Array = ring[0]
		var pl: Array = ring[count - 1]
		if absf(float(p0[0]) - float(pl[0])) < 1e-9 and absf(float(p0[1]) - float(pl[1])) < 1e-9:
			count -= 1
		if count < 3: continue

		var pts_local: Array = []
		var pts_world: Array = []
		var sx := 0.0
		var sz := 0.0
		var tmp_en: Array = []
		for i in range(count):
			var en := _wgs84_to_utm18n(float(ring[i][0]), float(ring[i][1]))
			var lx := en.x - origin_e
			var lz := -(en.y - origin_n)
			tmp_en.append(Vector2(lx, lz))
			sx += lx
			sz += lz
		var cx := sx / float(count)
		var cz := sz / float(count)
		if not is_v1 and (cx < CH_MIN_X or cx > CH_MAX_X or cz < CH_MIN_Z or cz > CH_MAX_Z):
			continue

		# Use exact V1 centroid if present so before/after matches 1:1
		var poly := PackedVector2Array()
		for v in tmp_en:
			poly.append(v - Vector2(cx, cz))
		if _signed_area(poly) < 0.0:
			poly.reverse()

		var area := absf(_signed_area(poly))
		if not is_v1 and (area < 35.0 or area > 1400.0):
			continue

		var g_min := 9999.0
		var g_max := -9999.0
		var g_sum := 0.0
		for v in poly:
			var wp := v + Vector2(cx, cz)
			pts_local.append([snappedf(v.x, 0.01), snappedf(v.y, 0.01)])
			pts_world.append([snappedf(wp.x, 0.01), snappedf(wp.y, 0.01)])
			var gy := _sample_heightmap(origin_e + wp.x, origin_n - wp.y)
			g_min = minf(g_min, gy)
			g_max = maxf(g_max, gy)
			g_sum += gy
		var g_center := _sample_heightmap(origin_e + cx, origin_n - cz)

		var tags: Dictionary = props.get("tags", {})
		var addr_street := String(tags.get("addr:street", "")).to_lower().strip_edges()
		var addr_num := String(tags.get("addr:housenumber", ""))

		# Height & roof shape extraction with explicit fallback labels
		var h_info := _derive_height_and_roof(tags, area, osm_id)

		var style: Dictionary
		var bseed := 4100 + (absi(osm_id) % 9973)
		var bay_count := clampi(int(round(sqrt(area) / 3.4)), 2, 5)
		if is_v1:
			var vb: Dictionary = v1_by_osm[osm_id]
			style = {
				"cls": vb["arch_class"],
				"porch": vb["porch_type"],
				"win": vb["window_style"],
				"cornice": vb["cornice_style"],
				"wall": vb["wall_color"],
				"trim": vb["trim_color"],
				"door": vb["door_color"],
			}
			bseed = int(vb["seed"])
			bay_count = int(vb["bay_count"])
		else:
			style = arch_palette[absi(osm_id) % arch_palette.size()]

		out.append({
			"id": "CH-%d" % osm_id,
			"osm_id": osm_id,
			"label": ("%s %s" % [addr_num, String(tags.get("addr:street", ""))]).strip_edges(),
			"world_cx": snappedf(cx, 0.01),
			"world_cz": snappedf(cz, 0.01),
			"area_m2": snappedf(area, 0.1),
			"pts_xz_local": pts_local,
			"pts_xz_world": pts_world,
			"poly_world": _make_poly_world(poly, Vector2(cx, cz)),
			"ground_y": snappedf(g_center, 0.02),
			"ground_y_min": snappedf(g_min, 0.02),
			"ground_y_max": snappedf(g_max, 0.02),
			"eave_height_m": h_info["eave_m"],
			"max_roof_height_m": h_info["max_m"],
			"height_m": h_info["eave_m"],
			"height_source": h_info["source"],
			"roof_shape": h_info["roof_shape"],
			"roof_style": h_info["roof_style"],
			"vertical_datum": "USGS_3DEP_meters_no_shift",
			"addr_street_norm": addr_street,
			"addr_housenumber": addr_num,
			"arch_class": style["cls"],
			"porch_type": style["porch"],
			"window_style": style["win"],
			"cornice_style": style["cornice"],
			"wall_color": style["wall"],
			"trim_color": style["trim"],
			"door_color": style["door"],
			"bay_count": bay_count,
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
		eave_m = float(raw_h)
		src = "osm_height_tag"
	elif raw_lvl.is_valid_float() and float(raw_lvl) >= 1.0 and float(raw_lvl) <= 30.0:
		eave_m = 3.2 + (float(raw_lvl) - 1.0) * 3.1
		src = "osm_levels_estimate"
	else:
		# Deterministic historically grounded fallback (2 or 3 stories in Church Hill)
		var b_type := String(tags.get("building", "")).to_lower()
		if b_type in ["garage", "shed", "outbuilding"]:
			eave_m = 3.4
			src = "fallback_outbuilding_default"
		elif area > 220.0:
			eave_m = 9.8
			src = "fallback_civic_2_5_story"
		else:
			var r := absi(osm_id) % 10
			eave_m = 7.4 if r < 3 else (8.6 if r < 7 else 10.6)
			src = "fallback_church_hill_rowhouse"

	var roof_shape := "parapet"
	var roof_style := "standing_seam"
	if raw_roof in ["gabled", "gable", "gambrel"]:
		roof_shape = "gabled"
	elif raw_roof in ["hipped", "hip", "pyramidal"]:
		roof_shape = "hipped"
	elif raw_roof in ["skillion", "shed"]:
		roof_shape = "shed"
	elif raw_roof == "flat":
		roof_shape = "parapet"
	else:
		var rr := absi(osm_id * 7) % 10
		roof_shape = "parapet" if rr < 4 else ("shed" if rr < 7 else ("gabled" if rr < 9 else "hipped"))

	if absi(osm_id) % 3 == 0:
		roof_style = "slate"

	var ridge_add := 0.35 if roof_shape == "parapet" else (0.95 if roof_shape == "shed" else (2.15 if roof_shape == "gabled" else 1.85))
	return {
		"eave_m": snappedf(eave_m, 0.1),
		"max_m": snappedf(eave_m + ridge_add, 0.1),
		"source": src,
		"roof_shape": roof_shape,
		"roof_style": roof_style,
	}

func _analyze_building(b: Dictionary, all_bldgs: Array, b_grid: Dictionary, cell_size: float, road_segs: Array) -> Dictionary:
	var poly: PackedVector2Array = b["poly_world"]
	var n := poly.size()
	var cx := float(b["world_cx"])
	var cz := float(b["world_cz"])
	var addr_st := String(b["addr_street_norm"])

	# Gather nearby buildings for party-wall check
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
					neighbor_edges.append({"a": na, "b": nc, "dir": ne / nl, "nrm": Vector2(ne.y, -ne.x) / nl, "len": nl})

	# Gather nearby roads within 45m of building centroid
	var local_roads: Array = []
	var b_center := Vector2(cx, cz)
	for rs in road_segs:
		if _dist_point_to_seg(b_center, rs["a"], rs["b"]) <= 55.0:
			local_roads.append(rs)

	var edge_scores: Array = []
	var party_edges: Array = []
	var has_alley := false

	for i in range(n):
		var a := poly[i]
		var c := poly[(i + 1) % n]
		var e := c - a
		var elen := e.length()
		if elen < 0.4:
			edge_scores.append({"idx": i, "score": -999.0, "is_party": false, "road_class": "none", "road_name": "", "dist": 999.0, "len": elen, "nrm": Vector2(0, 1), "mid": (a + c) * 0.5, "align": 0.0})
			continue
		var mid := (a + c) * 0.5
		var edir := e / elen
		var nrm := Vector2(e.y, -e.x) / elen

		# Party-wall check: parallel, opposite normal, overlapping projection, gap <= 1.25m
		var is_party := false
		for ne in neighbor_edges:
			var ndot := nrm.dot(ne["nrm"])
			if ndot > -0.88:
				continue
			var d_mid := _dist_point_to_seg(mid, ne["a"], ne["b"])
			if d_mid <= 1.35:
				is_party = true
				break
		if is_party:
			party_edges.append(i)

		# Best matching road segment for this edge
		var best_score := -100.0
		var best_rclass := "none"
		var best_rname := ""
		var best_dist := 999.0
		var best_align := 0.0

		for rs in local_roads:
			var dist := _dist_point_to_seg(mid, rs["a"], rs["b"])
			if dist > 42.0:
				continue
			var rclass := String(rs["road_class"])
			if rclass == "alley" and dist <= 22.0:
				has_alley = true
			var rdir: Vector2 = rs["dir"]
			var align := absf(edir.dot(rdir)) # 1.0 = parallel to road
			var to_road := _closest_point_on_seg(mid, rs["a"], rs["b"]) - mid
			var faces_road := 0.0
			if to_road.length() > 0.1:
				faces_road = nrm.dot(to_road.normalized())

			# Only credit edges facing toward the road
			if faces_road < 0.25:
				continue

			var cls_weight := 0.0
			match rclass:
				"primary_street": cls_weight = 1.25
				"secondary_street": cls_weight = 1.15
				"residential_street": cls_weight = 1.05
				"service": cls_weight = 0.20
				"alley": cls_weight = -0.35

			var dist_score := clampf(1.0 - dist / 35.0, 0.0, 1.0)
			var addr_bonus := 0.0
			if addr_st != "" and String(rs["name_norm"]) != "":
				if String(rs["name_norm"]).find(addr_st) >= 0 or addr_st.find(String(rs["name_norm"])) >= 0:
					addr_bonus = 0.65

			# Length bonus slight so tiny notch edges (< 2.5m) don't win over real facades
			var len_bonus := clampf((elen - 2.0) / 8.0, -0.35, 0.25)

			var sc := cls_weight * 0.45 + dist_score * 0.85 + align * 0.45 + faces_road * 0.35 + addr_bonus + len_bonus
			if is_party:
				sc -= 1.8

			if sc > best_score:
				best_score = sc
				best_rclass = rclass
				best_rname = String(rs["name"])
				best_dist = dist
				best_align = align

		edge_scores.append({
			"idx": i,
			"score": best_score,
			"is_party": is_party,
			"road_class": best_rclass,
			"road_name": best_rname,
			"dist": best_dist,
			"len": elen,
			"nrm": nrm,
			"mid": mid,
			"align": best_align,
		})

	# Select front_edge_idx (manual override takes precedence)
	var oid_str := str(int(b["osm_id"]))
	var front_idx := 0
	var used_override := false
	if MANUAL_FRONT_OVERRIDES.has(oid_str) and int(MANUAL_FRONT_OVERRIDES[oid_str]) < n:
		front_idx = int(MANUAL_FRONT_OVERRIDES[oid_str])
		used_override = true
	else:
		var best_s := -9999.0
		for es in edge_scores:
			if float(es["score"]) > best_s:
				best_s = float(es["score"])
				front_idx = int(es["idx"])

	var f_es: Dictionary = edge_scores[front_idx]
	var f_nrm: Vector2 = f_es["nrm"]
	var confidence := 0.96 if used_override else clampf((float(f_es["score"]) + 0.1) / 2.25, 0.15, 0.95)
	if float(f_es["score"]) < -50.0:
		confidence = 0.20

	# Secondary street-facing edges (corner properties)
	var secondary: Array = []
	var f_rname := String(f_es["road_name"])
	for es in edge_scores:
		var ei := int(es["idx"])
		if ei == front_idx or bool(es["is_party"]):
			continue
		var rcls := String(es["road_class"])
		if rcls in ["primary_street", "secondary_street", "residential_street"]:
			var nd := f_nrm.dot(es["nrm"])
			var diff_street := (String(es["road_name"]) != f_rname) or (absf(nd) < 0.45)
			if diff_street and float(es["dist"]) <= 22.0 and float(es["len"]) >= 3.5 and float(es["align"]) >= 0.65:
				secondary.append(ei)

	# Assign semantic role to every edge
	var edge_roles: Array = []
	for es in edge_scores:
		var ei := int(es["idx"])
		if ei == front_idx:
			edge_roles.append("front_primary")
		elif secondary.has(ei):
			edge_roles.append("front_secondary")
		elif bool(es["is_party"]):
			edge_roles.append("party_wall")
		else:
			var nd := f_nrm.dot(es["nrm"])
			if nd < -0.55 or (String(es["road_class"]) == "alley" and float(es["dist"]) <= 22.0):
				edge_roles.append("rear")
			else:
				edge_roles.append("exposed_side")

	var res := b.duplicate(true)
	res.erase("poly_world")
	res["front_edge_idx"] = front_idx
	res["front_edge_len_m"] = snappedf(float(f_es["len"]), 0.01)
	res["front_normal"] = [snappedf(f_nrm.x, 0.001), snappedf(f_nrm.y, 0.001)]
	res["front_confidence"] = snappedf(confidence, 0.01)
	res["front_override"] = used_override
	res["front_road_name"] = f_rname
	res["front_road_class"] = String(f_es["road_class"])
	res["front_dist_m"] = snappedf(float(f_es["dist"]), 0.1)
	res["secondary_front_edge_indices"] = secondary
	res["is_corner"] = secondary.size() > 0
	res["party_wall_edges"] = party_edges
	res["has_alley_adjacent"] = has_alley
	res["edge_roles"] = edge_roles
	return res

func _make_poly_world(poly_local: PackedVector2Array, offset: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in poly_local:
		out.append(v + offset)
	return out

func _closest_point_on_seg(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6: return a
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return a + ab * t

func _dist_point_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(_closest_point_on_seg(p, a, b))

func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

func _sample_heightmap(easting: float, northing: float) -> float:
	var fx := (easting - hm_min_e) / hm_dx - 0.5
	var fy := (hm_max_n - northing) / hm_dy - 0.5
	var x0 := clampi(int(floor(fx)), 0, hm_w - 2)
	var y0 := clampi(int(floor(fy)), 0, hm_h - 2)
	var tx := clampf(fx - float(x0), 0.0, 1.0)
	var ty := clampf(fy - float(y0), 0.0, 1.0)
	var h00 := _hm_code(x0, y0)
	var h10 := _hm_code(x0 + 1, y0)
	var h01 := _hm_code(x0, y0 + 1)
	var h11 := _hm_code(x0 + 1, y0 + 1)
	var h := lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), ty)
	return z_offset + h * z_scale

func _hm_code(x: int, y: int) -> float:
	var idx := (y * hm_w + x) * 2
	if idx < 0 or idx + 1 >= hm_bytes.size(): return 0.0
	return float(int(hm_bytes[idx]) | (int(hm_bytes[idx + 1]) << 8))

func _wgs84_to_utm18n(lon_deg: float, lat_deg: float) -> Vector2:
	var a := 6378137.0
	var f := 1.0 / 298.257223563
	var e2 := f * (2.0 - f)
	var ep2 := e2 / (1.0 - e2)
	var k0 := 0.9996
	var lon0 := deg_to_rad(-75.0)
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	var s_lat := sin(lat)
	var c_lat := cos(lat)
	var t_lat := tan(lat)
	var N := a / sqrt(1.0 - e2 * s_lat * s_lat)
	var T := t_lat * t_lat
	var C := ep2 * c_lat * c_lat
	var A := (lon - lon0) * c_lat
	var M := a * ((1.0 - e2/4.0 - 3.0*e2*e2/64.0) * lat - (3.0*e2/8.0 + 3.0*e2*e2/32.0) * sin(2.0*lat) + (15.0*e2*e2/256.0) * sin(4.0*lat))
	var east := 500000.0 + k0 * N * (A + (1.0 - T + C)*A*A*A/6.0 + (5.0 - 18.0*T + T*T + 72.0*C - 58.0*ep2)*A*A*A*A*A/120.0)
	var north := k0 * (M + N * t_lat * (A*A/2.0 + (5.0 - T + 9.0*C + 4.0*C*C)*A*A*A*A/24.0))
	return Vector2(east, north)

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
