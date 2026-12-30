extends SceneTree

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const MANIFEST_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_gis_manifest.json"
const HEIGHTMAP_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_heightmap.r16"
const BUILDINGS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_buildings.geojson"
const OUT_PATH := BASE_DIR + "/data/vcu_health_campus_buildings.json"

# VCU Health / MCV Campus bounding box in Godot local XZ (east, south)
# Covers Broad St Hill through 10th-14th St, Marshall, Leigh, Clay, and East Broad
const BBOX_MIN_X := -1280.0
const BBOX_MAX_X := -640.0
const BBOX_MIN_Z := -1280.0
const BBOX_MAX_Z := -740.0

const NAME_KEYWORDS := [
	"vcu", "mcv", "hospital", "health", "medical", "critical care",
	"gateway", "children", "nelson", "sanger", "west hospital",
	"main hospital", "ambulatory", "massey", "biomedical", "kontos",
	"pauley", "hume-lee", "mccall", "molecular", "hunton", "cabell",
	"north hospital", "adult outpatient", "chom", "chov"
]

func _init() -> void:
	var manifest := _load_json(MANIFEST_PATH)
	if manifest.is_empty():
		printerr("FAILED to load manifest: ", MANIFEST_PATH)
		quit(1)
		return

	var origin: Array = manifest.get("origin_grid_m_en", [286036.805939, 4156591.390745])
	var origin_e := float(origin[0])
	var origin_n := float(origin[1])

	var hm_info: Dictionary = manifest.get("heightmap", {})
	var hm_bounds: Array = hm_info.get("bounds_en_m", [])
	var hm_size: Array = hm_info.get("size_px", [])
	var hm_px: Array = hm_info.get("pixel_size_en_m", [])
	var z_offset := float(hm_info.get("z_offset_m", 0.0))
	var z_scale := float(hm_info.get("z_scale_per_code_m", 1.0))

	var hm_bytes := FileAccess.get_file_as_bytes(HEIGHTMAP_PATH)
	var hm_w := int(hm_size[0])
	var hm_h := int(hm_size[1])
	var hm_min_e := float(hm_bounds[0])
	var hm_max_n := float(hm_bounds[3])
	var hm_dx := float(hm_px[0])
	var hm_dy := float(hm_px[1])
	if hm_bytes.size() < hm_w * hm_h * 2:
		printerr("Heightmap too small: ", hm_bytes.size())
		quit(1)
		return

	var f := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	if f == null:
		printerr("FAILED to open buildings: ", BUILDINGS_PATH)
		quit(1)
		return
	var raw_text := f.get_as_text()
	f.close()

	var json := JSON.new()
	var err := json.parse(raw_text)
	if err != OK:
		printerr("JSON parse error: ", json.get_error_message())
		quit(1)
		return

	var fc: Dictionary = json.data
	var features: Array = fc.get("features", [])
	print("LOADED_BUILDINGS total=", features.size())

	var out_buildings: Array = []
	var named_list: Array = []
	var seen_ids: Dictionary = {}

	for feat_var in features:
		if not (feat_var is Dictionary):
			continue
		var feat: Dictionary = feat_var
		var geom: Dictionary = feat.get("geometry", {})
		var gtype := String(geom.get("type", ""))
		if gtype != "Polygon" and gtype != "MultiPolygon":
			continue

		var props: Dictionary = feat.get("properties", {})
		var osm_id := int(props.get("osm_id", 0))
		if osm_id != 0 and seen_ids.has(osm_id):
			continue
		var tags: Dictionary = props.get("tags", {})
		var name_str := String(tags.get("name", ""))
		var bldg_type := String(tags.get("building", "yes"))
		var operator_str := String(tags.get("operator", ""))
		var amenity_str := String(tags.get("amenity", ""))
		var haystack := (name_str + " " + operator_str + " " + amenity_str).to_lower()

		var kw_match := false
		for kw in NAME_KEYWORDS:
			if haystack.find(kw) != -1:
				kw_match = true
				break

		var rings: Array = []
		if gtype == "Polygon":
			var coords: Array = geom.get("coordinates", [])
			if coords.size() > 0:
				rings.append(coords[0])
		elif gtype == "MultiPolygon":
			var polys: Array = geom.get("coordinates", [])
			for poly in polys:
				if poly is Array and poly.size() > 0:
					rings.append(poly[0])

		for r_idx in range(rings.size()):
			var ring: Array = rings[r_idx]
			if ring.size() < 4:
				continue

			var pts_xz: Array = []
			var min_x := 1e9
			var max_x := -1e9
			var min_z := 1e9
			var max_z := -1e9
			var sum_x := 0.0
			var sum_z := 0.0
			var count := ring.size()
			# Drop closing duplicate vertex if present
			var first_p: Array = ring[0]
			var last_p: Array = ring[count - 1]
			if absf(float(first_p[0]) - float(last_p[0])) < 1e-9 and absf(float(first_p[1]) - float(last_p[1])) < 1e-9:
				count -= 1
			if count < 3:
				continue

			for i in range(count):
				var p: Array = ring[i]
				var en := _wgs84_to_utm18n(float(p[0]), float(p[1]))
				var lx := en.x - origin_e
				var lz := -(en.y - origin_n)
				pts_xz.append([snappedf(lx, 0.01), snappedf(lz, 0.01)])
				if lx < min_x: min_x = lx
				if lx > max_x: max_x = lx
				if lz < min_z: min_z = lz
				if lz > max_z: max_z = lz
				sum_x += lx
				sum_z += lz

			var cx := sum_x / float(count)
			var cz := sum_z / float(count)

			var in_bbox := (cx >= BBOX_MIN_X and cx <= BBOX_MAX_X and cz >= BBOX_MIN_Z and cz <= BBOX_MAX_Z)
			# Also allow keyword matches slightly outside core bbox (within VCU Health district)
			var in_extended := (cx >= -1450.0 and cx <= -580.0 and cz >= -1400.0 and cz <= -650.0)
			if not in_bbox and not (kw_match and in_extended):
				continue

			var area := _poly_area(pts_xz)
			if area < 35.0:
				continue

			# Sample heightmap at vertices and centroid
			var min_y := 1e9
			var max_y := -1e9
			var sum_y := 0.0
			var n_samp := 0
			var cy := _sample_hm(cx, cz, origin_e, origin_n, hm_min_e, hm_max_n, hm_dx, hm_dy, hm_w, hm_h, hm_bytes, z_offset, z_scale)
			min_y = minf(min_y, cy)
			max_y = maxf(max_y, cy)
			sum_y += cy
			n_samp += 1

			for pt in pts_xz:
				var sy := _sample_hm(float(pt[0]), float(pt[1]), origin_e, origin_n, hm_min_e, hm_max_n, hm_dx, hm_dy, hm_w, hm_h, hm_bytes, z_offset, z_scale)
				min_y = minf(min_y, sy)
				max_y = maxf(max_y, sy)
				sum_y += sy
				n_samp += 1

			var levels := _parse_levels(tags)
			var height_m := _compute_height(tags, bldg_type, levels, area, haystack)
			var style_cat := _classify_style(bldg_type, name_str, haystack, height_m)

			var entry := {
				"id": osm_id,
				"name": name_str,
				"type": bldg_type,
				"cat": style_cat,
				"levels": levels,
				"h": snappedf(height_m, 0.1),
				"area": snappedf(area, 0.1),
				"cx": snappedf(cx, 0.1),
				"cz": snappedf(cz, 0.1),
				"y_min": snappedf(min_y, 0.01),
				"y_avg": snappedf(sum_y / float(n_samp), 0.01),
				"y_max": snappedf(max_y, 0.01),
				"pts": pts_xz
			}
			out_buildings.append(entry)
			if osm_id != 0:
				seen_ids[osm_id] = true
			if name_str != "":
				named_list.append("%s (cat=%s, h=%.1fm, area=%.0f, pos=[%.0f,%.0f])" % [name_str, style_cat, height_m, area, cx, cz])

	var payload := {
		"schema": "rva-vcu-health-campus/1",
		"count": out_buildings.size(),
		"bbox_xz": [BBOX_MIN_X, BBOX_MIN_Z, BBOX_MAX_X, BBOX_MAX_Z],
		"buildings": out_buildings
	}

	var out_f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if out_f == null:
		printerr("FAILED to write: ", OUT_PATH)
		quit(1)
		return
	out_f.store_string(JSON.stringify(payload, "", true))
	out_f.close()

	print("WROTE_VCU_HEALTH path=", OUT_PATH, " count=", out_buildings.size(), " named=", named_list.size())
	for n in named_list:
		print("  LANDMARK: ", n)
	quit(0)

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var j := JSON.new()
	if j.parse(text) != OK:
		return {}
	return j.data if j.data is Dictionary else {}

func _wgs84_to_utm18n(lon_deg: float, lat_deg: float) -> Vector2:
	var a := 6378137.0
	var f := 1.0 / 298.257222101
	var e2 := 2.0 * f - f * f
	var ep2 := e2 / (1.0 - e2)
	var k0 := 0.9996
	var lon0 := deg_to_rad(-75.0)
	var phi := deg_to_rad(lat_deg)
	var lam := deg_to_rad(lon_deg)
	var sin_p := sin(phi)
	var cos_p := cos(phi)
	var tan_p := tan(phi)
	var N_val := a / sqrt(1.0 - e2 * sin_p * sin_p)
	var T := tan_p * tan_p
	var C := ep2 * cos_p * cos_p
	var A := cos_p * (lam - lon0)
	var M := a * (
		(1.0 - e2 / 4.0 - 3.0 * e2 * e2 / 64.0 - 5.0 * e2 * e2 * e2 / 256.0) * phi
		- (3.0 * e2 / 8.0 + 3.0 * e2 * e2 / 32.0 + 45.0 * e2 * e2 * e2 / 1024.0) * sin(2.0 * phi)
		+ (15.0 * e2 * e2 / 256.0 + 45.0 * e2 * e2 * e2 / 1024.0) * sin(4.0 * phi)
		- (35.0 * e2 * e2 * e2 / 3072.0) * sin(6.0 * phi)
	)
	var A2 := A * A
	var A3 := A2 * A
	var A4 := A2 * A2
	var A5 := A4 * A
	var A6 := A4 * A2
	var east := 500000.0 + k0 * N_val * (
		A + (1.0 - T + C) * A3 / 6.0
		+ (5.0 - 18.0 * T + T * T + 72.0 * C - 58.0 * ep2) * A5 / 120.0
	)
	var north := k0 * (
		M + N_val * tan_p * (
			A2 / 2.0
			+ (5.0 - T + 9.0 * C + 4.0 * C * C) * A4 / 24.0
			+ (61.0 - 58.0 * T + T * T + 600.0 * C - 330.0 * ep2) * A6 / 720.0
		)
	)
	return Vector2(east, north)

func _sample_hm(lx: float, lz: float, origin_e: float, origin_n: float, min_e: float, max_n: float, dx: float, dy: float, w: int, h: int, bytes: PackedByteArray, z_off: float, z_scale: float) -> float:
	var e := origin_e + lx
	var n := origin_n - lz
	var px := clampi(int(round((e - min_e) / dx)), 0, w - 1)
	var py := clampi(int(round((max_n - n) / dy)), 0, h - 1)
	var idx := (py * w + px) * 2
	var code := bytes.decode_u16(idx)
	return z_off + float(code) * z_scale

func _poly_area(pts: Array) -> float:
	var s := 0.0
	var n := pts.size()
	for i in range(n):
		var a: Array = pts[i]
		var b: Array = pts[(i + 1) % n]
		s += float(a[0]) * float(b[1]) - float(b[0]) * float(a[1])
	return absf(s) * 0.5

func _parse_levels(tags: Dictionary) -> int:
	if tags.has("building:levels"):
		var s := String(tags["building:levels"]).strip_edges()
		var v := int(s.to_float())
		if v > 0:
			return v
	return 0

func _compute_height(tags: Dictionary, bldg_type: String, levels: int, area: float, haystack: String) -> float:
	if tags.has("height"):
		var h_str := String(tags["height"]).to_lower().replace("m", "").strip_edges()
		var hv := h_str.to_float()
		if hv > 2.5:
			return hv
	if levels > 0:
		var floor_h := 4.1 if (bldg_type == "hospital" or haystack.find("hospital") != -1 or haystack.find("critical") != -1) else 3.6
		return float(levels) * floor_h + 2.2
	# Sensible known VCU Health / MCV landmarks fallback by name
	if haystack.find("critical care") != -1: return 62.0
	if haystack.find("main hospital") != -1: return 54.0
	if haystack.find("adult outpatient") != -1: return 74.0
	if haystack.find("children") != -1 and haystack.find("tower") != -1: return 68.0
	if haystack.find("west hospital") != -1: return 66.0
	if haystack.find("gateway") != -1: return 38.0
	if haystack.find("nelson") != -1: return 46.0
	if haystack.find("sanger") != -1: return 36.0
	if haystack.find("massey") != -1: return 32.0
	if haystack.find("north hospital") != -1: return 34.0
	if haystack.find("biomedical") != -1 or haystack.find("kontos") != -1: return 34.0
	if bldg_type == "hospital": return clampf(sqrt(area) * 0.85, 22.0, 58.0)
	if bldg_type == "university": return clampf(sqrt(area) * 0.65, 16.0, 38.0)
	if bldg_type == "parking": return 18.0
	if bldg_type == "commercial" or bldg_type == "office": return clampf(sqrt(area) * 0.6, 14.0, 32.0)
	if area > 2200.0: return 28.0
	if area > 1000.0: return 20.0
	return 14.0

func _classify_style(bldg_type: String, name_str: String, haystack: String, height_m: float) -> String:
	if bldg_type == "parking" or haystack.find("deck") != -1 or haystack.find("garage") != -1:
		return "parking"
	if haystack.find("west hospital") != -1 or haystack.find("north hospital") != -1 or haystack.find("egyptian") != -1 or haystack.find("hunton") != -1 or haystack.find("cabell") != -1 or (height_m < 28.0 and bldg_type == "university"):
		return "brick_historic"
	if haystack.find("adult outpatient") != -1 or haystack.find("children") != -1 or haystack.find("critical care") != -1 or haystack.find("gateway") != -1 or haystack.find("massey") != -1 or haystack.find("biomedical") != -1 or haystack.find("kontos") != -1:
		return "glass_tower"
	if bldg_type == "hospital" or haystack.find("hospital") != -1 or haystack.find("medical") != -1 or haystack.find("nelson") != -1 or haystack.find("sanger") != -1 or height_m >= 36.0:
		return "clinical_limestone"
	if name_str != "" and (bldg_type == "university" or bldg_type == "civic"):
		return "brick_historic"
	return "campus_support"
