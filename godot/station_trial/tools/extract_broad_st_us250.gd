extends SceneTree

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const SNAPSHOT_DIR := BASE_DIR + "/outputs/rva_gis_metro_expansion"
const ROUTE_PATH := BASE_DIR + "/data/broad_st_us250_route.json"
const TARGET_ROADS_PATH := BASE_DIR + "/data/target_area_roads.json"

const BROAD_IDS := [
	# East approach & I-95 bridge
	1092586470, 44703334, 44703328, 307770892, 253279191, 253279194,
	120374942, 693428838, 102209662, 253279195, 102209704, 572934556,
	# Broad St Hill climbing past VCU Health (MCV Campus)
	572934555, 120374943, 371244306, 653848524, 572933866, 1090745157,
	623848474, 371244307, 120374945, 433030378, 572980133, 623848479,
	679178194, 693393606, 1392322295, 692841255, 1392322294, 679178192,
	692841257, 692873423, 692873600,
	# West past VCU Health / Downtown into Jackson Ward
	120374944, 1213778797, 751220465, 270511646, 692891950, 692891921,
	692873509, 692891949, 692841324, 692873507, 692841325, 6041044,
	692873597, 708552388, 708552397, 697573573, 697573572, 751220464,
	751220462, 751220460
]

func _init() -> void:
	var ok := _run()
	quit(0 if ok else 1)

func _read_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		printerr("FAILED to open: ", path)
		return null
	var txt := f.get_as_text()
	f.close()
	var json := JSON.new()
	var err := json.parse(txt)
	if err != OK:
		printerr("JSON parse error in ", path, ": ", json.get_error_message())
		return null
	return json.data

func _write_json(path: String, data: Variant) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("FAILED to write: ", path)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true

func _sample_heightmap(hm_bytes: PackedByteArray, w: int, h: int, bounds: Array, origin: Array, z_offset: float, z_scale: float, local_x: float, local_z: float) -> float:
	# Local Godot X = E - origin_e, Z = -(N - origin_n)  =>  E = origin_e + local_x, N = origin_n - local_z
	var min_e := float(bounds[0])
	var min_n := float(bounds[1])
	var max_e := float(bounds[2])
	var max_n := float(bounds[3])
	var e := float(origin[0]) + local_x
	var n := float(origin[1]) - local_z
	var u := clampf((e - min_e) / (max_e - min_e), 0.0, 1.0)
	var v := clampf((max_n - n) / (max_n - min_n), 0.0, 1.0) # north_to_south
	var fx := u * float(w - 1)
	var fy := v * float(h - 1)
	var x0 := int(floor(fx))
	var y0 := int(floor(fy))
	var x1 := mini(x0 + 1, w - 1)
	var y1 := mini(y0 + 1, h - 1)
	var tx := fx - float(x0)
	var ty := fy - float(y0)
	var h00 := _read_u16(hm_bytes, (y0 * w + x0) * 2)
	var h10 := _read_u16(hm_bytes, (y0 * w + x1) * 2)
	var h01 := _read_u16(hm_bytes, (y1 * w + x0) * 2)
	var h11 := _read_u16(hm_bytes, (y1 * w + x1) * 2)
	var h0 := lerpf(h00, h10, tx)
	var h1 := lerpf(h01, h11, tx)
	var code := lerpf(h0, h1, ty)
	return z_offset + code * z_scale

func _read_u16(bytes: PackedByteArray, idx: int) -> float:
	if idx + 1 >= bytes.size():
		return 0.0
	return float(bytes[idx] | (bytes[idx + 1] << 8))

func _parse_lanes(tags: Dictionary) -> int:
	if tags.has("lanes"):
		var s := str(tags["lanes"]).strip_edges()
		if s.is_valid_int():
			return maxi(1, int(s))
	var hw := str(tags.get("highway", ""))
	var oneway := str(tags.get("oneway", "")) == "yes"
	if hw == "primary" or hw == "primary_link":
		return 3 if oneway else 4
	if hw == "secondary" or hw == "secondary_link":
		return 2 if oneway else 4
	return 2

func _run() -> bool:
	var manifest = _read_json(SNAPSHOT_DIR + "/rva_gis_manifest.json")
	if manifest == null:
		return false
	var hm_info: Dictionary = manifest["heightmap"]
	var bounds: Array = hm_info["bounds_en_m"]
	var size_px: Array = hm_info["size_px"]
	var w := int(size_px[0])
	var h := int(size_px[1])
	var z_offset := float(hm_info["z_offset_m"])
	var z_scale := float(hm_info["z_scale_per_code_m"])
	var origin: Array = manifest["origin_grid_m_en"]

	var hm_file := FileAccess.open(SNAPSHOT_DIR + "/rva_heightmap.r16", FileAccess.READ)
	if hm_file == null:
		printerr("FAILED to open heightmap")
		return false
	var hm_bytes := hm_file.get_buffer(hm_file.get_length())
	hm_file.close()
	print("Loaded heightmap: %d bytes (%dx%d)" % [hm_bytes.size(), w, h])

	var existing_route = _read_json(ROUTE_PATH)
	if existing_route == null:
		return false
	var preserved_47969577 = null
	for ew in existing_route.get("ways", []):
		if int(ew.get("osm_id", -1)) == 47969577:
			preserved_47969577 = ew
			break

	var roads_geo = _read_json(SNAPSHOT_DIR + "/rva_roads.geojson")
	if roads_geo == null:
		return false

	var wanted := {}
	for id in BROAD_IDS:
		wanted[int(id)] = true

	var extracted_map := {}
	for feat in roads_geo.get("features", []):
		var props: Dictionary = feat.get("properties", {})
		var oid := int(props.get("osm_id", -1))
		if not wanted.has(oid):
			continue
		var xz_list: Array = props.get("centerline_local_xz_m", [])
		if xz_list.size() < 2:
			continue
		var tags: Dictionary = props.get("tags", {})
		var pts := []
		var min_y := 1e9
		var max_y := -1e9
		for xz in xz_list:
			var lx := float(xz[0])
			var lz := float(xz[1])
			var ly := _sample_heightmap(hm_bytes, w, h, bounds, origin, z_offset, z_scale, lx, lz)
			min_y = minf(min_y, ly)
			max_y = maxf(max_y, ly)
			pts.append([snappedf(lx, 0.001), snappedf(ly, 0.001), snappedf(lz, 0.001)])
		var bridge_val := str(tags.get("bridge", "")) == "yes"
		var layer_val := int(str(tags.get("layer", "0"))) if str(tags.get("layer", "0")).is_valid_int() else 0
		extracted_map[oid] = {
			"osm_id": oid,
			"highway": str(tags.get("highway", "primary")),
			"ref": str(tags.get("ref", "US 250")),
			"name": str(tags.get("name", "Broad Street")),
			"oneway": str(tags.get("oneway", "")),
			"bridge": bridge_val,
			"layer": layer_val,
			"lanes": _parse_lanes(tags),
			"min_ground_y": snappedf(min_y, 0.001),
			"max_ground_y": snappedf(max_y, 0.001),
			"points_xyz": pts
		}

	var ways := []
	var route_id_set := {}
	for id in BROAD_IDS:
		var oid := int(id)
		if extracted_map.has(oid):
			ways.append(extracted_map[oid])
			route_id_set[oid] = true
		else:
			print("WARN missing osm_id in geojson: ", oid)

	if preserved_47969577 != null and not route_id_set.has(47969577):
		ways.append(preserved_47969577)
		route_id_set[47969577] = true
		print("Preserved legacy osm_id 47969577")

	var out_route := {
		"schema": "rva-broad-st-us250/2",
		"way_count": ways.size(),
		"source_snapshot": "outputs/rva_gis_metro_expansion",
		"ways": ways
	}
	if not _write_json(ROUTE_PATH, out_route):
		return false
	print("WROTE_ROUTE path=%s ways=%d" % [ROUTE_PATH, ways.size()])

	# Deduplicate target_area_roads.json
	var target = _read_json(TARGET_ROADS_PATH)
	if target == null:
		return false
	var old_ways: Array = target.get("ways", [])
	var kept := []
	var removed := 0
	var bridge_count := 0
	var total_m := 0.0
	for tw in old_ways:
		var toid := int(tw.get("id", tw.get("osm_id", -1)))
		if route_id_set.has(toid):
			removed += 1
			continue
		kept.append(tw)
		if bool(tw.get("br", tw.get("bridge", false))):
			bridge_count += 1
		var tpts: Array = tw.get("pts", tw.get("points_xyz", []))
		for i in range(tpts.size() - 1):
			var a: Array = tpts[i]
			var b: Array = tpts[i + 1]
			var dx := float(b[0]) - float(a[0])
			var dz := float(b[2]) - float(a[2])
			total_m += sqrt(dx * dx + dz * dz)

	target["ways"] = kept
	target["way_count"] = kept.size()
	target["bridge_count"] = bridge_count
	target["total_km"] = snappedf(total_m / 1000.0, 0.01)
	if not _write_json(TARGET_ROADS_PATH, target):
		return false
	print("DEDUP_TARGET removed=%d kept=%d bridges=%d total_km=%.2f" % [removed, kept.size(), bridge_count, total_m / 1000.0])
	return true
