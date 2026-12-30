extends SceneTree

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const MANIFEST_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_gis_manifest.json"
const HEIGHTMAP_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_heightmap.r16"
const BUILDINGS_PATH := BASE_DIR + "/outputs/rva_gis_metro_expansion/rva_buildings.geojson"
const OUT_PATH := BASE_DIR + "/data/church_hill_pilot_10.json"

# Known Church Hill St. John's Historic District anchor buildings (26th-29th E Broad/Grace/Franklin)
const TARGET_SPECS := [
	{"label": "2702 E Franklin St", "osm_id": 751156572, "arch_class": "victorian_bay_rowhouse", "porch": "full_covered", "win": "2over2", "cornice": "bracketed", "roof": "standing_seam", "wall": "#9e5942", "trim": "#e6dfd1", "door": "#3a4a3f", "bays": 2},
	{"label": "2700 E Grace St Area Rowhouse", "target_xz": [195.0, 125.0], "arch_class": "italianate_rowhouse", "porch": "full_covered", "win": "2over2", "cornice": "bracketed", "roof": "standing_seam", "wall": "#a8644c", "trim": "#ede7da", "door": "#2c343d", "bays": 3},
	{"label": "2600 E Grace St Portico", "target_xz": [160.0, 95.0], "arch_class": "greek_revival_rowhouse", "porch": "spindle_screen", "win": "6over6", "cornice": "molded", "roof": "standing_seam", "wall": "#934e3b", "trim": "#efeae0", "door": "#4c2c24", "bays": 3},
	{"label": "2716 E Grace St", "target_xz": [245.0, 165.0], "arch_class": "victorian_bay_rowhouse", "porch": "full_covered", "win": "arched", "cornice": "bracketed", "roof": "slate", "wall": "#8e4f3c", "trim": "#e5decf", "door": "#35403a", "bays": 2},
	{"label": "2804 E Franklin Hipped Hood", "target_xz": [310.0, 340.0], "arch_class": "italianate_rowhouse", "porch": "hipped_hood", "win": "2over2", "cornice": "bracketed", "roof": "standing_seam", "wall": "#a4604a", "trim": "#e7e1d4", "door": "#4a382c", "bays": 2},
	{"label": "2808 E Franklin Spindle Porch", "target_xz": [330.0, 355.0], "arch_class": "victorian_bay_rowhouse", "porch": "spindle_screen", "win": "2over2", "cornice": "bracketed", "roof": "slate", "wall": "#7d4536", "trim": "#dfd7c5", "door": "#2e3d36", "bays": 3},
	{"label": "Church Hill Clapboard Cottage", "target_xz": [110.0, -40.0], "arch_class": "frame_clapboard", "porch": "full_covered", "win": "6over6", "cornice": "molded", "roof": "standing_seam", "wall": "#7b8f8c", "trim": "#f0ece2", "door": "#6e3a2d", "bays": 3},
	{"label": "Church Hill Corner Storefront", "target_xz": [40.0, -110.0], "arch_class": "corner_storefront", "porch": "none", "win": "storefront", "cornice": "bracketed", "roof": "parapet", "wall": "#b36b4e", "trim": "#e8e2d6", "door": "#2c2e32", "bays": 4},
	{"label": "Church Hill Greek Revival Townhouse", "target_xz": [220.0, 15.0], "arch_class": "greek_revival_rowhouse", "porch": "hipped_hood", "win": "6over6", "cornice": "molded", "roof": "parapet", "wall": "#9b5640", "trim": "#ebe5d8", "door": "#2f3842", "bays": 3},
	{"label": "Church Hill Civic Brick Hall", "target_xz": [85.0, -175.0], "arch_class": "civic_brick", "porch": "full_covered", "win": "arched", "cornice": "molded", "roof": "slate", "wall": "#8a4836", "trim": "#e2dacb", "door": "#3b2c22", "bays": 5},
]

func _init() -> void:
	var manifest := _load_json(MANIFEST_PATH)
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

	var f := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	if f == null:
		printerr("MISSING: ", BUILDINGS_PATH)
		quit(1)
		return
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK:
		printerr("PARSE ERROR")
		quit(1)
		return
	f.close()

	var features: Array = j.data.get("features", [])
	# Pre-filter Church Hill candidates (X in [-100, 500], Z in [-320, 420])
	var candidates: Array = []
	var by_id: Dictionary = {}

	for fv in features:
		if not (fv is Dictionary): continue
		var geom: Dictionary = fv.get("geometry", {})
		if String(geom.get("type", "")) != "Polygon": continue
		var coords: Array = geom.get("coordinates", [])
		if coords.is_empty(): continue
		var ring: Array = coords[0]
		if ring.size() < 4: continue

		var count := ring.size()
		var p0: Array = ring[0]
		var pl: Array = ring[count - 1]
		if absf(float(p0[0]) - float(pl[0])) < 1e-9 and absf(float(p0[1]) - float(pl[1])) < 1e-9:
			count -= 1
		if count < 3: continue

		var props: Dictionary = fv.get("properties", {})
		var osm_id := int(props.get("osm_id", 0))
		var tags: Dictionary = props.get("tags", {})

		var pts_xz: Array = []
		var sx := 0.0
		var sz := 0.0
		for i in range(count):
			var en := _wgs84_to_utm18n(float(ring[i][0]), float(ring[i][1]))
			var lx := en.x - origin_e
			var lz := -(en.y - origin_n)
			pts_xz.append([snappedf(lx, 0.01), snappedf(lz, 0.01)])
			sx += lx
			sz += lz
		var cx := sx / float(count)
		var cz := sz / float(count)

		if cx < -120.0 or cx > 540.0 or cz < -380.0 or cz > 460.0:
			if osm_id != 751156572:
				continue

		var area := _poly_area(pts_xz)
		if area < 55.0 or area > 1200.0:
			continue

		var levels := int(String(tags.get("building:levels", "0")).to_float())
		if levels <= 0:
			levels = 2
		var height_m := float(levels) * 3.6 + 1.2
		var cy := _sample_hm(cx, cz, origin_e, origin_n, hm_min_e, hm_max_n, hm_dx, hm_dy, hm_w, hm_h, hm_bytes, z_offset, z_scale)

		var rec := {
			"osm_id": osm_id,
			"cx": snappedf(cx, 0.01),
			"cz": snappedf(cz, 0.01),
			"ground_y": snappedf(cy, 0.01),
			"area_m2": snappedf(area, 0.1),
			"levels": levels,
			"height_m": snappedf(height_m, 0.1),
			"pts_xz": pts_xz,
			"addr": String(tags.get("addr:housenumber", "")) + " " + String(tags.get("addr:street", ""))
		}
		candidates.append(rec)
		if osm_id != 0:
			by_id[osm_id] = rec

	var used_ids: Dictionary = {}
	var selected: Array = []
	for idx in range(TARGET_SPECS.size()):
		var spec: Dictionary = TARGET_SPECS[idx]
		var chosen: Dictionary = {}
		if spec.has("osm_id") and by_id.has(int(spec["osm_id"])):
			chosen = by_id[int(spec["osm_id"])]
		else:
			var txz: Array = spec.get("target_xz", [150.0, 0.0])
			var target := Vector2(float(txz[0]), float(txz[1]))
			var best_d := 1e9
			for c in candidates:
				if used_ids.has(int(c["osm_id"])):
					continue
				var d := Vector2(float(c["cx"]), float(c["cz"])).distance_to(target)
				if d < best_d:
					best_d = d
					chosen = c
		if chosen.is_empty():
			continue
		used_ids[int(chosen["osm_id"])] = true

		# Normalize local pts centered at (0, 0) for showcase placement AND keep real world XZ
		var local_pts: Array = []
		for p in chosen["pts_xz"]:
			local_pts.append([snappedf(float(p[0]) - float(chosen["cx"]), 0.01), snappedf(float(p[1]) - float(chosen["cz"]), 0.01)])

		selected.append({
			"id": "CH-%02d" % (idx + 1),
			"seed": 4100 + idx * 137,
			"label": spec["label"],
			"osm_id": chosen["osm_id"],
			"world_cx": chosen["cx"],
			"world_cz": chosen["cz"],
			"ground_y": chosen["ground_y"],
			"area_m2": chosen["area_m2"],
			"levels": chosen["levels"],
			"height_m": chosen["height_m"],
			"arch_class": spec["arch_class"],
			"porch_type": spec["porch"],
			"window_style": spec["win"],
			"cornice_style": spec["cornice"],
			"roof_style": spec["roof"],
			"wall_color": spec["wall"],
			"trim_color": spec["trim"],
			"door_color": spec["door"],
			"bay_count": spec["bays"],
			"pts_xz_world": chosen["pts_xz"],
			"pts_xz_local": local_pts
		})

	var out_data := {
		"schema": "rva-church-hill-pilot/1",
		"neighborhood": "Church Hill",
		"source_gis": "outputs/rva_gis_metro_expansion/rva_buildings.geojson",
		"count": selected.size(),
		"buildings": selected
	}
	var out_f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	out_f.store_string(JSON.stringify(out_data, "  ", true))
	out_f.close()
	print("WROTE_PILOT_10 count=", selected.size(), " path=", OUT_PATH)
	for s in selected:
		print("  ", s["id"], " ", s["label"], " osm=", s["osm_id"], " class=", s["arch_class"], " h=", s["height_m"], "m area=", s["area_m2"], "m2")
	quit(0)

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK: return {}
	f.close()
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
	var code := bytes.decode_u16((py * w + px) * 2)
	return z_off + float(code) * z_scale

func _poly_area(pts: Array) -> float:
	var s := 0.0
	var n := pts.size()
	for i in range(n):
		var a: Array = pts[i]
		var b: Array = pts[(i + 1) % n]
		s += float(a[0]) * float(b[1]) - float(b[0]) * float(a[1])
	return absf(s) * 0.5
