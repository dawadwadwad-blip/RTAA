extends SceneTree

const BASE_DIR := "C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain"
const META_PATH := BASE_DIR + "/outputs/whole-neighborhood-facades/mapillary-cache/metadata.json"
const OUT_PATH := BASE_DIR + "/data/vcu_health_mapillary_index.json"

const ORIGIN_E := 286036.805939
const ORIGIN_N := 4156591.390745

# Core VCU Health / MCV Campus + Broad St Hill bounding box
const MIN_X := -1280.0
const MAX_X := -580.0
const MIN_Z := -1280.0
const MAX_Z := -740.0

func _init() -> void:
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		printerr("MISSING: ", META_PATH)
		quit(1)
		return
	var text := f.get_as_text()
	f.close()

	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		printerr("INVALID JSON")
		quit(1)
		return

	var data: Dictionary = j.data
	var panos: Array = data.get("panos", [])
	print("MAPILLARY_CACHE total_panos=", panos.size(), " bbox_wsen=", data.get("bbox_wsen", []))

	var hits: Array = []
	for p_var in panos:
		if not (p_var is Dictionary):
			continue
		var p: Dictionary = p_var
		var geom: Dictionary = p.get("computed_geometry", p.get("geometry", {}))
		var coords: Array = geom.get("coordinates", [])
		if coords.size() < 2:
			continue
		var lon := float(coords[0])
		var lat := float(coords[1])
		var en := _wgs84_to_utm18n(lon, lat)
		var lx := en.x - ORIGIN_E
		var lz := -(en.y - ORIGIN_N)
		if lx >= MIN_X and lx <= MAX_X and lz >= MIN_Z and lz <= MAX_Z:
			hits.append({
				"id": str(p.get("id", "")),
				"x": snappedf(lx, 0.1),
				"z": snappedf(lz, 0.1),
				"lon": snappedf(lon, 0.000001),
				"lat": snappedf(lat, 0.000001),
				"compass": snappedf(float(p.get("computed_compass_angle", p.get("compass_angle", 0.0))), 0.1),
				"captured_at": p.get("captured_at", 0),
				"is_pano": bool(p.get("is_pano", false)),
			})

	var payload := {
		"schema": "rva-vcu-health-mapillary-index/1",
		"source": "outputs/whole-neighborhood-facades/mapillary-cache/metadata.json",
		"count": hits.size(),
		"bbox_xz": [MIN_X, MIN_Z, MAX_X, MAX_Z],
		"panos": hits
	}
	var out_f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	out_f.store_string(JSON.stringify(payload, "", true))
	out_f.close()
	print("VCU_MAPILLARY_HITS count=", hits.size(), " saved=", OUT_PATH)
	for i in range(mini(5, hits.size())):
		print("  SAMPLE: ", hits[i])
	quit(0)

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
