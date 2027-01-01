extends Node3D
## Procedural US 250 / Broad Street corridor connecting Shockoe Bottom -> I-95 bridge ->
## Broad Street Hill -> VCU Health (MCV Campus) -> Downtown Richmond -> Jackson Ward.
## Grounded on data/broad_st_us250_route.json (schema rva-broad-st-us250/2, 54 ways).
## v4 adds GRTC Pulse BRT station canopies & street furniture (kiosks, bins, bike racks),
## bus-lane diamonds, mast-arm traffic signals with green street-name blades, pedestrian
## Walk/Don't-Walk heads, painted directional lane arrows, stop bars, bollards, and street trees.

const ROUTE := "res://data/broad_st_us250_route.json"
const WALK_LAYER := 1
const SUBDIV_LEN := 4.5
const PIER_SPACING := 20.0
const LAMP_SPACING := 32.0
const POST_SPACING := 2.5
const TREE_SPACING := 38.0
const SIGNAL_MIN_DIST := 85.0
const STATION_MIN_DIST := 290.0

var _grain: Texture2D
var _asphalt_shader := Shader.new()
var _concrete_shader := Shader.new()

var _mat_asphalt: Material
var _mat_pulse_red: Material
var _mat_pulse_accent: Material
var _mat_sidewalk: Material
var _mat_curb: Material
var _mat_concrete: Material
var _mat_girder_steel: Material
var _mat_rail_dark: Material
var _mat_lamp_glow: Material
var _mat_yellow: Material
var _mat_white: Material
var _mat_signal_red: Material
var _mat_signal_amber: Material
var _mat_signal_green: Material
var _mat_glass_canopy: Material
var _mat_tree_trunk: Material
var _mat_tree_leaf: Material
var _mat_tree_leaf_alt: Material
var _mat_bench_wood: Material
var _mat_street_green: Material
var _mat_walk_white: Material
var _mat_walk_orange: Material
var _mat_mulch: Material

var _st_asphalt: SurfaceTool
var _st_pulse: SurfaceTool
var _st_sidewalk: SurfaceTool
var _st_curb: SurfaceTool
var _st_girder: SurfaceTool
var _st_white: SurfaceTool
var _st_yellow: SurfaceTool
var _st_rail: SurfaceTool

var _groups := {}
var _walk_faces := PackedVector3Array()
var _collision_faces := PackedVector3Array()
var _guardrail_segments: Array[Dictionary] = []
const GUARDRAIL_LAYER := 32

var _placed_signals: Array[Vector2] = []
var _placed_stations: Array[Vector2] = []
var _station_coords: Array[String] = []

var _stat_ways := 0
var _stat_bridges := 0
var _stat_segs := 0
var _stat_piers := 0
var _stat_abutments := 0
var _stat_lamps := 0
var _stat_crosswalks := 0
var _stat_pulse_segs := 0
var _stat_signals := 0
var _stat_stations := 0
var _stat_trees := 0
var _stat_bollards := 0
var _stat_walk_sigs := 0
var _stat_blades := 0
var _stat_arrows := 0
var _stat_furniture := 0


func _ready() -> void:
	var path := ROUTE
	if not FileAccess.file_exists(path):
		push_error("BroadStUS250Bridge: missing route file: %s" % path)
		return
	var raw := FileAccess.get_file_as_string(path)
	if raw.begins_with("\ufeff"):
		raw = raw.substr(1)
	raw = raw.strip_edges()
	var data = JSON.parse_string(raw)
	if not (data is Dictionary and data.has("ways")):
		push_error("BroadStUS250Bridge: failed to parse route JSON")
		return

	_init_materials()
	_init_surfaces()

	for w in data["ways"]:
		if not (w is Dictionary):
			continue
		_build_way(w)

	_commit_surfaces()
	_flush_multimeshes()
	_commit_collision()

	print("BROAD_ST_US250_BUILT ways=%d bridges=%d segs=%d piers=%d abutments=%d lamps=%d crosswalks=%d pulse_segs=%d signals=%d blades=%d walk_sigs=%d arrows=%d stations=%d furn=%d trees=%d bollards=%d" % [
		_stat_ways, _stat_bridges, _stat_segs, _stat_piers, _stat_abutments,
		_stat_lamps, _stat_crosswalks, _stat_pulse_segs,
		_stat_signals, _stat_blades, _stat_walk_sigs, _stat_arrows, _stat_stations, _stat_furniture, _stat_trees, _stat_bollards
	])
	if not _station_coords.is_empty():
		print("BROAD_ST_PULSE_STATIONS %s" % ", ".join(_station_coords))


func _init_materials() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.28
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var img := noise.get_seamless_image(256, 256)
	img.generate_mipmaps()
	_grain = ImageTexture.create_from_image(img)

	_asphalt_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 base_color : source_color;
varying vec3 wpos;
varying vec2 luv;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	luv = UV;
}
void fragment() {
	float c = texture(grain, wpos.xz * 0.06).r;
	float f = texture(grain, wpos.xz * 0.72).r;
	float tire = pow(sin(luv.x * 3.14159265 * 4.0), 2.0);
	ALBEDO = base_color.rgb * (0.87 + c * 0.16 + (f - 0.5) * 0.16) * (1.0 - tire * 0.08);
	ROUGHNESS = clamp(0.86 - tire * 0.10 + (0.5 - f) * 0.12, 0.58, 0.96);
	METALLIC = 0.0;
}
"""
	_concrete_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color;
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float b = texture(grain, wpos.xz * 0.05 + vec2(wpos.y * 0.04)).r;
	float f = texture(grain, wpos.xz * 0.65).r;
	ALBEDO = tint.rgb * (0.88 + b * 0.16 + (f - 0.5) * 0.18);
	ROUGHNESS = 0.90;
	METALLIC = 0.0;
}
"""

	var ma := ShaderMaterial.new()
	ma.shader = _asphalt_shader
	ma.set_shader_parameter("grain", _grain)
	ma.set_shader_parameter("base_color", Color("393a3d"))
	_mat_asphalt = ma

	# GRTC Pulse red-terracotta transit bus-lane paint
	var mp := ShaderMaterial.new()
	mp.shader = _asphalt_shader
	mp.set_shader_parameter("grain", _grain)
	mp.set_shader_parameter("base_color", Color("8f3a34"))
	_mat_pulse_red = mp

	_mat_pulse_accent = _make_std("b3382f", 0.48, 0.15)
	_mat_sidewalk = _make_concrete("9d9a92")
	_mat_curb = _make_concrete("b0aca2")
	_mat_concrete = _make_concrete("86837b")

	_mat_girder_steel = _make_std("4f595b", 0.52, 0.55)
	_mat_rail_dark = _make_std("262a2c", 0.44, 0.65)
	_mat_lamp_glow = _make_emissive("fff0c8", "ffdda0", 1.9)
	_mat_yellow = _make_std("dda826", 0.72, 0.0)
	_mat_white = _make_std("e2e2dc", 0.74, 0.0)

	_mat_signal_red = _make_emissive("ff3b30", "ff3b30", 2.6)
	_mat_signal_amber = _make_emissive("ffaa20", "ff9914", 0.65)
	_mat_signal_green = _make_emissive("2cd46c", "20c860", 2.2)

	var mgl := StandardMaterial3D.new()
	mgl.albedo_color = Color(0.58, 0.72, 0.78, 0.46)
	mgl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mgl.roughness = 0.18
	mgl.metallic = 0.25
	_mat_glass_canopy = mgl

	_mat_tree_trunk = _make_std("523d2c", 0.92, 0.0)
	_mat_tree_leaf = _make_std("446238", 0.88, 0.0)
	_mat_tree_leaf_alt = _make_std("517342", 0.86, 0.0)
	_mat_bench_wood = _make_std("6e4d30", 0.78, 0.0)
	_mat_street_green = _make_std("1d5e3a", 0.45, 0.12)
	_mat_walk_white = _make_emissive("f4f6f8", "d8e8f8", 1.6)
	_mat_walk_orange = _make_emissive("ff6e28", "ff5e14", 1.7)
	_mat_mulch = _make_std("382b20", 0.96, 0.0)


func _make_std(hex: String, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = rough
	m.metallic = metal
	return m


func _make_emissive(albedo_hex: String, em_hex: String, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(albedo_hex)
	m.emission_enabled = true
	m.emission = Color(em_hex)
	m.emission_energy_multiplier = energy
	return m


func _make_concrete(hex: String) -> Material:
	var m := ShaderMaterial.new()
	m.shader = _concrete_shader
	m.set_shader_parameter("grain", _grain)
	m.set_shader_parameter("tint", Color(hex))
	return m


func _init_surfaces() -> void:
	_st_asphalt = _new_st()
	_st_pulse = _new_st()
	_st_sidewalk = _new_st()
	_st_curb = _new_st()
	_st_girder = _new_st()
	_st_white = _new_st()
	_st_yellow = _new_st()
	_st_rail = _new_st()


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _road_width(lanes: int) -> float:
	if lanes <= 2:
		return 7.6
	if lanes == 3:
		return 10.6
	return 14.0


func _eval_deck_y(osm_id: int, t: float, ground_y: float) -> float:
	var y := ground_y + 0.22
	match osm_id:
		# East approach climbing from Shockoe Bottom up to US 250 bridge east abutment
		44703334:
			if t < 0.72:
				y = ground_y + 0.22
			else:
				var u := (t - 0.72) / 0.28
				y = maxf(ground_y + 0.22, lerpf(17.5, 25.8, smoothstep(0.0, 1.0, u)))
		# Main US 250 / Broad St bridge over I-95 (~6.6m clearance above I-95 at 18.2-19.4)
		44703328:
			y = lerpf(25.8, 26.0, t)
		307770892:
			y = lerpf(26.0, 26.2, t)
		253279191:
			y = lerpf(26.2, 26.4, t)
		253279194:
			y = lerpf(26.4, 26.2, t)
		# West of main I-95 bridge, climbing Broad St Hill WB & EB
		120374942:
			y = maxf(lerpf(26.4, 26.6, t), ground_y + 0.24)
		102209662:
			y = maxf(lerpf(26.6, 27.6, t), ground_y + 0.24)
		102209704:
			# WB bridge span over SB I-95 ramp cut
			y = maxf(lerpf(27.6, 29.4, t), ground_y + 1.2)
		572934556:
			# EB bridge span over SB I-95 ramp cut
			y = maxf(lerpf(29.4, 27.4, t), ground_y + 1.2)
		253279195:
			y = maxf(lerpf(27.4, 26.6, t), ground_y + 0.24)
		693428838:
			y = maxf(lerpf(26.6, 26.4, t), ground_y + 0.24)
		_:
			y = ground_y + 0.24
	return maxf(y, ground_y + 0.22)


func _far_from(pt: Vector2, existing: Array[Vector2], min_dist: float) -> bool:
	var md2 := min_dist * min_dist
	for e in existing:
		if pt.distance_squared_to(e) < md2:
			return false
	return true


# Both directions use separate centerlines here. The inside edge is a
# shared road seam, never a sidewalk. Leave the outer edge open at ramps.
const DIVIDED_BROAD := [
	253279191,120374942,102209662,102209704,572934555,120374943,653848524,1090745157,
	371244307,572933866,371244306,572934556,253279195,693428838,253279194
]
const RAMP_OPENINGS := [307770892,253279191,693428838,653848524]

func _build_way(w: Dictionary) -> void:
	var osm_id: int = int(w.get("osm_id", 0))
	var lanes: int = int(w.get("lanes", 2))
	var is_bridge: bool = bool(w.get("bridge", false))
	var is_oneway: bool = str(w.get("oneway", "")) == "yes"
	const Network := preload("res://tools/metro_network.gd")
	Network.load_network()
	var raw_pts: Array = Network.terrain.get(osm_id, w.get("points_xyz", []))
	if raw_pts.size() < 2:
		return

	var pts: Array[Vector3] = []
	for p in raw_pts:
		if p is Array and p.size() >= 3:
			pts.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	if pts.size() < 2:
		return

	var cum: Array[float] = [0.0]
	var total_len := 0.0
	for i in range(1, pts.size()):
		total_len += Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
		cum.append(total_len)
	if total_len < 0.5:
		return

	var samples: Array[Dictionary] = []
	var num_steps := maxi(int(ceil(total_len / SUBDIV_LEN)), 3)
	for s in range(num_steps + 1):
		var target_d := total_len * float(s) / float(num_steps)
		var idx := 0
		while idx < cum.size() - 2 and cum[idx + 1] < target_d:
			idx += 1
		var span_len := maxf(cum[idx + 1] - cum[idx], 0.0001)
		var u := clampf((target_d - cum[idx]) / span_len, 0.0, 1.0)
		var pg := pts[idx].lerp(pts[idx + 1], u)
		var t := target_d / total_len
		var dy := _eval_deck_y(osm_id, t, pg.y)
		dy = Network.elevation(osm_id, pg, dy)
		samples.append({"pos": Vector3(pg.x, dy, pg.z), "ground_y": pg.y, "dist": target_d})

	# At the transition to four undivided lanes the two ways share a
	# map node. Center each pair in its own half of the incoming deck.
	if osm_id in [253279191,253279194]:
		var westbound := osm_id == 253279191
		var shift := Vector3(22.056,0,-26.754).normalized() * (3.5 if westbound else -3.5)
		for sample in samples:
			var fraction: float = sample.dist / total_len
			sample.pos += shift * (1.0 - fraction if westbound else fraction)

	var rw := _road_width(lanes)
	var half_rw := rw * 0.5
	var curb_w := 0.28
	var curb_h := 0.18
	var sw_w := 2.4
	var total_half_w := half_rw + curb_w + sw_w
	var girder_depth := 1.25

	var next_pier_d := PIER_SPACING * 0.45
	var next_lamp_d := LAMP_SPACING * 0.4
	var next_post_d := POST_SPACING
	var next_tree_d := TREE_SPACING * 0.55
	var next_diamond_d := 14.0

	_stat_ways += 1
	if is_bridge:
		_stat_bridges += 1

	var divided := osm_id in DIVIDED_BROAD
	var edge_sides := [-1.0, 1.0]
	if divided:
		edge_sides.erase(-1.0)
	if osm_id in RAMP_OPENINGS:
		edge_sides.erase(1.0)
	var add_crosswalk := not divided and (not is_bridge) and total_len >= 18.0 and samples.size() >= 3
	var station_placed_here := false

	for i in range(samples.size() - 1):
		var a: Vector3 = samples[i]["pos"]
		var b: Vector3 = samples[i + 1]["pos"]
		var ga: float = samples[i]["ground_y"]
		var gb: float = samples[i + 1]["ground_y"]
		var da: float = samples[i]["dist"]
		var db: float = samples[i + 1]["dist"]
		var mid := (a + b) * 0.5
		var mid_xz := Vector2(mid.x, mid.z)
		var g_mid := (ga + gb) * 0.5

		var dir_xz := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if dir_xz.length_squared() < 0.0001:
			continue
		dir_xz = dir_xz.normalized()
		if i == 0:
			a -= dir_xz * (1.8 if Network.degree.get(Vector2(a.x, a.z), 0) == 1 else 0.25)
		if i == samples.size() - 2:
			b += dir_xz * (1.8 if Network.degree.get(Vector2(b.x, b.z), 0) == 1 else 0.25)
		var right := Vector3(-dir_xz.z, 0.0, dir_xz.x)
		var basis := Basis(right, Vector3.UP, -dir_xz).orthonormalized()

		# Asphalt roadway + collision
		var a_l := a - Network.offset(samples, i, half_rw)
		var a_r := a + Network.offset(samples, i, half_rw)
		var b_l := b - Network.offset(samples, i+1, half_rw)
		var b_r := b + Network.offset(samples, i+1, half_rw)
		# Carry the same plane across lane offsets and overlapping end caps.
		if osm_id in Network.BROAD_SPANS:
			if osm_id != 371244307 or a_l.y < 34.1:
				a_l.y = Network.broad_height(Vector2(a_l.x, a_l.z))
			if osm_id != 371244307 or a_r.y < 34.1:
				a_r.y = Network.broad_height(Vector2(a_r.x, a_r.z))
			if osm_id != 371244307 or b_l.y < 34.1:
				b_l.y = Network.broad_height(Vector2(b_l.x, b_l.z))
			if osm_id != 371244307 or b_r.y < 34.1:
				b_r.y = Network.broad_height(Vector2(b_r.x, b_r.z))
		_add_uv_quad(_st_asphalt, a_l, b_l, b_r, a_r, Vector3.UP,
			Vector2(0.0, da * 0.08), Vector2(0.0, db * 0.08),
			Vector2(1.0, db * 0.08), Vector2(1.0, da * 0.08))
		_collision_faces.append(a_l)
		_collision_faces.append(b_r)
		_collision_faces.append(a_r)
		_collision_faces.append(a_l)
		_collision_faces.append(b_l)
		_collision_faces.append(b_r)

		# The westbound sidewalk starts on the ramp if extended to the
		# start of this way. Wait until its full width clears both lanes.
		var open_edges := edge_sides
		if osm_id == 120374942 and da < 17.0:
			open_edges = []
		# The raised sidewalk crossed the incoming lanes at Madison and
		# Foushee. Taper the deck edge into the lower cooked cross streets.
		if (osm_id in [697573572, 692873597] and da < 5.0) or (
				osm_id in [751220462, 708552397] and total_len - db < 5.0):
			open_edges = []
			var drop := 0.55 if osm_id in [692873597, 708552397] else 0.35
			var apron := right * 5.0 + Vector3.DOWN * drop
			_add_uv_quad(_st_asphalt, a_r, b_r, b_r + apron, a_r + apron, Vector3.UP,
				Vector2(1.0, da * 0.08), Vector2(1.0, db * 0.08),
				Vector2(1.6, db * 0.08), Vector2(1.6, da * 0.08))
			_collision_faces.append_array(PackedVector3Array([
				a_r, b_r, b_r + apron, a_r, b_r + apron, a_r + apron]))
		# Raised curbs and sidewalks
		for side: float in open_edges:
			var out := right * side
			var ca_in := a + out * half_rw
			var cb_in := b + out * half_rw
			var ca_out := ca_in + out * curb_w
			var cb_out := cb_in + out * curb_w
			var lift := Vector3(0.0, curb_h, 0.0)
			if side > 0.0:
				_add_quad(_st_curb, ca_in + lift, ca_out + lift, cb_out + lift, cb_in + lift, Vector3.UP)
				_add_quad(_st_curb, cb_in, ca_in, ca_in + lift, cb_in + lift, -out)
			else:
				_add_quad(_st_curb, ca_out + lift, ca_in + lift, cb_in + lift, cb_out + lift, Vector3.UP)
				_add_quad(_st_curb, ca_in, cb_in, cb_in + lift, ca_in + lift, -out)

			var sa_in := ca_out + lift
			var sb_in := cb_out + lift
			var sa_out := sa_in + out * sw_w
			var sb_out := sb_in + out * sw_w
			if side > 0.0:
				_add_quad(_st_sidewalk, sa_in, sa_out, sb_out, sb_in, Vector3.UP)
			else:
				_add_quad(_st_sidewalk, sa_out, sa_in, sb_in, sb_out, Vector3.UP)

			_walk_faces.append(sa_in)
			_walk_faces.append(sb_out)
			_walk_faces.append(sa_out)
			_walk_faces.append(sa_in)
			_walk_faces.append(sb_in)
			_walk_faces.append(sb_out)

			# Bridge pedestrian protective steel railings on elevated spans
			if is_bridge or (mid.y - g_mid) > 1.8:
				var ra := sa_out - out * 0.12
				var rb := sb_out - out * 0.12
				_guardrail_segments.append({"a": ra, "b": rb, "width": 0.24, "height": 1.28})

		# GRTC Pulse BRT red-painted transit lane accent on divided one-way Broad St through VCU Health / Downtown / Jackson Ward
		var sy := Vector3(0.0, 0.032, 0.0)
		var is_pulse_zone := is_oneway and lanes >= 2 and (not is_bridge) and mid.x < -840.0
		if is_pulse_zone:
			var bus_w := minf(3.0, rw * 0.42)
			var bus_center := -half_rw + bus_w * 0.5 + 0.18
			var pa_l := a + right * (bus_center - bus_w * 0.5) + Vector3(0.0, 0.02, 0.0)
			var pa_r := a + right * (bus_center + bus_w * 0.5) + Vector3(0.0, 0.02, 0.0)
			var pb_l := b + right * (bus_center - bus_w * 0.5) + Vector3(0.0, 0.02, 0.0)
			var pb_r := b + right * (bus_center + bus_w * 0.5) + Vector3(0.0, 0.02, 0.0)
			_add_uv_quad(_st_pulse, pa_l, pa_r, pb_r, pb_l, Vector3.UP,
				Vector2(0.0, da * 0.08), Vector2(1.0, da * 0.08),
				Vector2(1.0, db * 0.08), Vector2(0.0, db * 0.08))
			_add_stripe(_st_white, a + right * (bus_center + bus_w * 0.5 + 0.08) + sy,
				b + right * (bus_center + bus_w * 0.5 + 0.08) + sy, right, 0.15)
			_stat_pulse_segs += 1

			# Painted white transit-lane diamond outline every ~22m
			if db >= next_diamond_d:
				next_diamond_d += 22.0
				var dc := mid + right * bus_center + Vector3(0.0, 0.036, 0.0)
				_add_bus_diamond(dc, dir_xz, right, bus_w * 0.34, 2.2)

			# Place a GRTC Pulse station platform along curb-side of the Pulse lane
			if (not station_placed_here) and total_len >= 42.0 and i == int(samples.size() * 0.5) and mid.x < -860.0 and _far_from(mid_xz, _placed_stations, STATION_MIN_DIST):
				_queue_pulse_station(mid, dir_xz, right, basis, half_rw, curb_w, curb_h)
				_placed_stations.append(mid_xz)
				_station_coords.append("[%.0f,%.1f,%.0f]" % [mid.x, mid.y, mid.z])
				station_placed_here = true

		# Lane markings: yellow centerline on 4-lane two-way or left edge on one-way, white dashed lanes
		if lanes >= 4 and not is_oneway:
			_add_stripe(_st_yellow, a - right * 0.14 + sy, b - right * 0.14 + sy, right, 0.13)
			_add_stripe(_st_yellow, a + right * 0.14 + sy, b + right * 0.14 + sy, right, 0.13)
		else:
			_add_stripe(_st_yellow, a - right * (half_rw - 0.35) + sy, b - right * (half_rw - 0.35) + sy, right, 0.14)
		if osm_id not in RAMP_OPENINGS:
			_add_stripe(_st_white, a + right * (half_rw - 0.35) + sy, b + right * (half_rw - 0.35) + sy, right, 0.14)

		if lanes >= 2 and int(floor(da / 8.5)) % 2 == 0:
			var span := (rw - 0.8) / float(lanes)
			for ln in range(1, lanes):
				var lx := -(half_rw - 0.4) + span * float(ln)
				if lanes >= 4 and (not is_oneway) and absf(lx) < 0.4:
					continue
				_add_stripe(_st_white, a + right * lx + sy, b + right * lx + sy, right, 0.12)

		# Pedestrian zebra crosswalk + white stop bar + corner bollards + mast-arm traffic signals
		if add_crosswalk and i == 1:
			var cw_len := 2.6
			var cw_a := a + dir_xz * 0.6 + Vector3(0.0, 0.036, 0.0)
			var cw_b := cw_a + dir_xz * cw_len
			var num_bars := maxi(int(floor(rw / 1.25)), 4)
			var bar_step := (rw - 0.8) / float(num_bars)
			for bi in range(num_bars):
				var bx := -(half_rw - 0.4) + bar_step * (float(bi) + 0.5)
				_add_stripe(_st_white, cw_a + right * bx, cw_b + right * bx, right, 0.48)
			# Transverse white stop bar upstream of the crosswalk
			var sb_pos := a + dir_xz * 0.15 + Vector3(0.0, 0.035, 0.0)
			_add_quad(_st_white,
				sb_pos - right * (half_rw - 0.3), sb_pos + right * (half_rw - 0.3),
				sb_pos + dir_xz * 0.52 + right * (half_rw - 0.3), sb_pos + dir_xz * 0.52 - right * (half_rw - 0.3),
				Vector3.UP)
			_stat_crosswalks += 1

			# Corner safety bollards flanking the crosswalk curb
			for side: float in open_edges:
				var bp: Vector3 = a + dir_xz * 1.4 + right * (side * (half_rw + curb_w + 0.32)) + Vector3(0.0, curb_h, 0.0)
				_push_box("bollard", Transform3D(basis * Basis.from_scale(Vector3(0.16, 0.92, 0.16)), bp + Vector3(0.0, 0.46, 0.0)), _mat_rail_dark)
				_stat_bollards += 1

			# Painted directional straight arrow upstream of crosswalk on non-Pulse travel lane
			if lanes >= 2:
				var arr_lane_x := (half_rw * 0.48) if is_pulse_zone else (-half_rw * 0.45)
				var arr_c := a + dir_xz * 5.8 + right * arr_lane_x + Vector3(0.0, 0.036, 0.0)
				_add_lane_arrow(arr_c, dir_xz, right)
				_stat_arrows += 1

			# Mast-arm traffic signal + green Richmond street-name blade + Walk/Don't-Walk heads
			if mid.x < -640.0 and _far_from(mid_xz, _placed_signals, SIGNAL_MIN_DIST):
				_queue_signal_mast_arm(a + dir_xz * 2.1, dir_xz, right, basis, rw, half_rw, curb_w, curb_h)
				_placed_signals.append(mid_xz)

		# Steel girder soffit + concrete piers / abutments where elevated over I-95 or ramp cut
		var clearance := mid.y - g_mid
		if is_bridge or clearance > 1.8:
			var drop := Vector3(0.0, girder_depth, 0.0)
			var a_ol := a - right * total_half_w
			var a_or := a + right * total_half_w
			var b_ol := b - right * total_half_w
			var b_or := b + right * total_half_w
			_add_quad(_st_girder, a_ol, b_ol, b_ol - drop, a_ol - drop, -right)
			_add_quad(_st_girder, b_or, a_or, a_or - drop, b_or - drop, right)
			_add_quad(_st_girder, a_ol - drop, b_ol - drop, b_or - drop, a_or - drop, Vector3.DOWN)

			if db >= next_post_d:
				next_post_d += POST_SPACING
				for side: float in open_edges:
					var pp: Vector3 = mid + right * (side * (total_half_w - 0.12)) + Vector3(0.0, curb_h + 0.62, 0.0)
					_push_box("rail_post", Transform3D(basis * Basis.from_scale(Vector3(0.08, 1.25, 0.08)), pp), _mat_rail_dark)

			# The procedural spacing can place an entire support across I-95.
			# Keep the highway and both ramps clear under these spans.
			if db >= next_pier_d and not (mid.x > -680 and mid.x < -550):
				next_pier_d += PIER_SPACING
				if clearance >= 2.8:
					_queue_pier(mid, basis, right, total_half_w * 2.0, girder_depth, g_mid)
				else:
					var ab_h := maxf(clearance + 1.5, 1.8)
					var ab_p := Vector3(mid.x, g_mid + clearance * 0.5 - 0.75, mid.z)
					_push_box("abutment", Transform3D(basis * Basis.from_scale(Vector3(total_half_w * 2.0 + 0.6, ab_h, 2.4)), ab_p), _mat_concrete)
					_stat_abutments += 1

		# Historic Richmond dark-bronze streetlamps along Broad St bridge, VCU Health & Jackson Ward
		if db >= next_lamp_d:
			next_lamp_d += LAMP_SPACING
			for side: float in open_edges:
				var lp: Vector3 = mid + right * (side * (total_half_w - 0.55)) + Vector3(0.0, curb_h, 0.0)
				_push_box("lamp_pole", Transform3D(basis * Basis.from_scale(Vector3(0.14, 5.4, 0.14)), lp + Vector3(0.0, 2.7, 0.0)), _mat_rail_dark)
				_push_box("lamp_globe", Transform3D(basis * Basis.from_scale(Vector3(0.38, 0.44, 0.38)), lp + Vector3(0.0, 5.6, 0.0)), _mat_lamp_glow)
				_stat_lamps += 1

		# Urban street trees along outer right sidewalk on non-bridge segments (away from Pulse stations)
		if (not is_bridge) and clearance <= 1.2 and db >= next_tree_d:
			next_tree_d += TREE_SPACING
			if _far_from(mid_xz, _placed_stations, 16.0):
				var tp: Vector3 = mid + right * (total_half_w - 0.9) + Vector3(0.0, curb_h, 0.0)
				_queue_street_tree(tp, basis, (_stat_trees % 2 == 0))

		_stat_segs += 1


func _add_bus_diamond(center: Vector3, fwd: Vector3, right: Vector3, hw: float, hl: float) -> void:
	var stroke := 0.14
	var p_n := center + fwd * hl
	var p_s := center - fwd * hl
	var p_e := center + right * hw
	var p_w := center - right * hw
	_add_stripe(_st_white, p_n, p_e, (p_e - p_n).cross(Vector3.UP).normalized(), stroke)
	_add_stripe(_st_white, p_e, p_s, (p_s - p_e).cross(Vector3.UP).normalized(), stroke)
	_add_stripe(_st_white, p_s, p_w, (p_w - p_s).cross(Vector3.UP).normalized(), stroke)
	_add_stripe(_st_white, p_w, p_n, (p_n - p_w).cross(Vector3.UP).normalized(), stroke)


func _add_lane_arrow(center: Vector3, fwd: Vector3, right: Vector3) -> void:
	_add_stripe(_st_white, center - fwd * 1.4, center + fwd * 0.6, right, 0.28)
	var tip := center + fwd * 1.65
	var bl := center + fwd * 0.45 - right * 0.58
	var br := center + fwd * 0.45 + right * 0.58
	_st_white.set_normal(Vector3.UP); _st_white.add_vertex(bl)
	_st_white.set_normal(Vector3.UP); _st_white.add_vertex(br)
	_st_white.set_normal(Vector3.UP); _st_white.add_vertex(tip)


func _queue_signal_mast_arm(anchor: Vector3, _dir_xz: Vector3, right: Vector3, basis: Basis, rw: float, half_rw: float, curb_w: float, curb_h: float) -> void:
	var pole_base: Vector3 = anchor + right * (half_rw + curb_w + 0.55) + Vector3(0.0, curb_h, 0.0)
	var pole_h := 6.8
	# Vertical pole
	_push_box("sig_pole", Transform3D(basis * Basis.from_scale(Vector3(0.24, pole_h, 0.24)), pole_base + Vector3(0.0, pole_h * 0.5, 0.0)), _mat_rail_dark)
	_push_box("sig_base", Transform3D(basis * Basis.from_scale(Vector3(0.46, 0.36, 0.46)), pole_base + Vector3(0.0, 0.18, 0.0)), _mat_concrete)

	# Horizontal cantilever mast arm reaching across the roadway
	var arm_len := rw + 0.3
	var arm_y := pole_h - 0.55
	var arm_center := pole_base - right * (arm_len * 0.5 - 0.1) + Vector3(0.0, arm_y, 0.0)
	_push_box("sig_arm", Transform3D(basis * Basis.from_scale(Vector3(arm_len, 0.18, 0.18)), arm_center), _mat_rail_dark)

	# Green Richmond street-name blade mounted near pole on the mast arm
	var blade_p := pole_base - right * 1.45 + Vector3(0.0, arm_y + 0.34, 0.0)
	_push_box("sig_blade", Transform3D(basis * Basis.from_scale(Vector3(2.1, 0.42, 0.08)), blade_p), _mat_street_green)
	_push_box("sig_blade_border", Transform3D(basis * Basis.from_scale(Vector3(2.16, 0.48, 0.05)), blade_p), _mat_white)
	_stat_blades += 1

	# 2 hanging signal heads over travel lanes
	var head_offsets := [rw * 0.32, rw * 0.72]
	var show_green := (_stat_signals % 2 == 0)
	for off: float in head_offsets:
		var hc := pole_base - right * off + Vector3(0.0, arm_y - 0.58, 0.0)
		_push_box("sig_head", Transform3D(basis * Basis.from_scale(Vector3(0.38, 1.05, 0.32)), hc), _mat_rail_dark)
		# Lenses facing both along-corridor directions via slight depth overshoot
		var lens_mat_top: Material = _mat_signal_red if (not show_green) else _mat_rail_dark
		var lens_mat_mid: Material = _mat_signal_amber if false else _mat_rail_dark
		var lens_mat_bot: Material = _mat_signal_green if show_green else _mat_rail_dark
		_push_box("sig_lens_r", Transform3D(basis * Basis.from_scale(Vector3(0.22, 0.22, 0.36)), hc + Vector3(0.0, 0.30, 0.0)), lens_mat_top)
		_push_box("sig_lens_a", Transform3D(basis * Basis.from_scale(Vector3(0.22, 0.22, 0.36)), hc), lens_mat_mid)
		_push_box("sig_lens_g", Transform3D(basis * Basis.from_scale(Vector3(0.22, 0.22, 0.36)), hc - Vector3(0.0, 0.30, 0.0)), lens_mat_bot)

	# Pedestrian Walk/Don't-Walk signal heads on main pole and opposite crosswalk post
	var ped_y := 2.75
	var walk_mat: Material = _mat_walk_white if show_green else _mat_walk_orange
	_push_box("walk_box", Transform3D(basis * Basis.from_scale(Vector3(0.36, 0.36, 0.24)), pole_base - right * 0.22 + Vector3(0.0, ped_y, 0.0)), _mat_rail_dark)
	_push_box("walk_face", Transform3D(basis * Basis.from_scale(Vector3(0.40, 0.22, 0.14)), pole_base - right * 0.22 + Vector3(0.0, ped_y, 0.0)), walk_mat)
	var opp_base: Vector3 = anchor - right * (half_rw + curb_w + 0.55) + Vector3(0.0, curb_h, 0.0)
	_push_box("walk_post", Transform3D(basis * Basis.from_scale(Vector3(0.14, 3.1, 0.14)), opp_base + Vector3(0.0, 1.55, 0.0)), _mat_rail_dark)
	_push_box("walk_box", Transform3D(basis * Basis.from_scale(Vector3(0.36, 0.36, 0.24)), opp_base + right * 0.22 + Vector3(0.0, ped_y, 0.0)), _mat_rail_dark)
	_push_box("walk_face", Transform3D(basis * Basis.from_scale(Vector3(0.40, 0.22, 0.14)), opp_base + right * 0.22 + Vector3(0.0, ped_y, 0.0)), walk_mat)
	_stat_walk_sigs += 2

	_stat_signals += 1


func _queue_pulse_station(mid: Vector3, dir_xz: Vector3, right: Vector3, basis: Basis, half_rw: float, curb_w: float, curb_h: float) -> void:
	# Sleek GRTC Pulse curb-side station platform on the left (bus-lane) side
	var plat_len := 18.0
	var plat_w := 2.6
	var plat_h := 0.34
	var plat_center: Vector3 = mid - right * (half_rw + curb_w + plat_w * 0.5 + 0.05) + Vector3(0.0, curb_h, 0.0)

	# Raised platform deck
	_push_box("pulse_plat", Transform3D(basis * Basis.from_scale(Vector3(plat_w, plat_h, plat_len)), plat_center + Vector3(0.0, plat_h * 0.5, 0.0)), _mat_curb)
	# Pulse-red tactile safety strip along curb edge
	_push_box("pulse_edge", Transform3D(basis * Basis.from_scale(Vector3(0.32, plat_h + 0.03, plat_len)), plat_center + right * (plat_w * 0.5 - 0.16) + Vector3(0.0, plat_h * 0.5, 0.0)), _mat_pulse_accent)

	# Steel canopy columns (3 pairs along platform length)
	var roof_y := plat_h + 3.25
	for zoff: float in [-plat_len * 0.34, 0.0, plat_len * 0.34]:
		var col_p := plat_center + dir_xz * zoff - right * (plat_w * 0.28) + Vector3(0.0, plat_h + 1.62, 0.0)
		_push_box("pulse_col", Transform3D(basis * Basis.from_scale(Vector3(0.22, 3.25, 0.22)), col_p), _mat_rail_dark)

	# Tinted glass canopy roof + Pulse-red fascia band
	_push_box("pulse_roof", Transform3D(basis * Basis.from_scale(Vector3(plat_w + 0.6, 0.12, plat_len * 0.84)), plat_center + Vector3(0.0, roof_y, 0.0)), _mat_glass_canopy)
	_push_box("pulse_fascia", Transform3D(basis * Basis.from_scale(Vector3(plat_w + 0.68, 0.26, plat_len * 0.86)), plat_center + Vector3(0.0, roof_y + 0.14, 0.0)), _mat_pulse_accent)

	# Wooden bench + glowing station pylon
	_push_box("pulse_bench", Transform3D(basis * Basis.from_scale(Vector3(0.62, 0.46, 3.4)), plat_center - right * 0.35 + Vector3(0.0, plat_h + 0.23, 0.0)), _mat_bench_wood)
	var pylon_p := plat_center + dir_xz * (plat_len * 0.46) + Vector3(0.0, plat_h + 1.55, 0.0)
	_push_box("pulse_pylon", Transform3D(basis * Basis.from_scale(Vector3(0.42, 3.1, 0.18)), pylon_p), _mat_pulse_accent)
	_push_box("pulse_pylon_top", Transform3D(basis * Basis.from_scale(Vector3(0.46, 0.48, 0.22)), pylon_p + Vector3(0.0, 1.32, 0.0)), _mat_lamp_glow)

	# Station street furniture: trash receptacle, fare kiosk, and dual-hoop bike rack
	var bin_p := plat_center + dir_xz * (plat_len * 0.28) - right * 0.48 + Vector3(0.0, plat_h + 0.48, 0.0)
	_push_box("furn_bin", Transform3D(basis * Basis.from_scale(Vector3(0.52, 0.96, 0.52)), bin_p), _mat_rail_dark)
	var kiosk_p := plat_center - dir_xz * (plat_len * 0.38) - right * 0.25 + Vector3(0.0, plat_h + 0.92, 0.0)
	_push_box("furn_kiosk", Transform3D(basis * Basis.from_scale(Vector3(0.58, 1.84, 0.88)), kiosk_p), _mat_rail_dark)
	_push_box("furn_kiosk_screen", Transform3D(basis * Basis.from_scale(Vector3(0.62, 0.72, 0.62)), kiosk_p + Vector3(0.0, 0.22, 0.0)), _mat_walk_white)
	for roff: float in [-plat_len * 0.58, -plat_len * 0.66]:
		var rp := plat_center + dir_xz * roff - right * 0.2 + Vector3(0.0, plat_h + 0.42, 0.0)
		_push_box("furn_rack", Transform3D(basis * Basis.from_scale(Vector3(0.75, 0.84, 0.08)), rp), _mat_rail_dark)
	_stat_furniture += 4

	_stat_stations += 1


func _queue_street_tree(base_pt: Vector3, basis: Basis, alt_leaf: bool) -> void:
	# Concrete tree grate/pit curb
	_push_box("tree_pit", Transform3D(basis * Basis.from_scale(Vector3(1.42, 0.08, 1.42)), base_pt + Vector3(0.0, 0.04, 0.0)), _mat_concrete)
	_push_box("tree_mulch", Transform3D(basis * Basis.from_scale(Vector3(1.12, 0.10, 1.12)), base_pt + Vector3(0.0, 0.05, 0.0)), _mat_mulch)
	# Keep the planted pits and roadway geometry. Use Richmond's street maple
	# along the civic and hospital frontages only, from City Hall to West Hospital.
	var offset := Vector2(base_pt.x+988.0,base_pt.z+1002.0)
	var along := Vector2(0.785,0.62).normalized()
	var station := offset.dot(along)
	if station>=-71.0 and station<=269.0 and absf(offset.cross(along))<45.0:
		var maple := preload("res://assets/shockoe_props/maple-detailed.glb").instantiate() as Node3D
		maple.position = base_pt
		maple.rotation.y = _stat_trees*2.37
		var radius_scale := 0.51 if alt_leaf else 0.46
		maple.scale = Vector3(radius_scale,0.65 if alt_leaf else 0.69,radius_scale)
		for part in maple.find_children("*","MeshInstance3D",true,false):
			part.visibility_range_end = 380.0
		add_child(maple)
		_stat_trees += 1
		return
	# Trunk
	_push_box("tree_trunk", Transform3D(basis * Basis.from_scale(Vector3(0.28, 3.2, 0.28)), base_pt + Vector3(0.0, 1.6, 0.0)), _mat_tree_trunk)
	# Layered urban canopy
	var mat: Material = _mat_tree_leaf_alt if alt_leaf else _mat_tree_leaf
	_push_box("tree_canopy_a" if not alt_leaf else "tree_canopy_b",
		Transform3D(basis * Basis.from_scale(Vector3(2.8, 1.9, 2.8)), base_pt + Vector3(0.0, 3.9, 0.0)), mat)
	_push_box("tree_canopy_a" if not alt_leaf else "tree_canopy_b",
		Transform3D(basis * Basis.from_scale(Vector3(1.9, 1.4, 1.9)), base_pt + Vector3(0.0, 5.1, 0.0)), mat)
	_stat_trees += 1


func _queue_pier(deck_pt: Vector3, basis: Basis, right: Vector3, full_w: float, girder_depth: float, ground_y: float) -> void:
	var cap_top := deck_pt.y - girder_depth + 0.05
	var cap_h := 1.0
	_push_box("pier_cap", Transform3D(basis * Basis.from_scale(Vector3(full_w * 0.88, cap_h, 1.4)), Vector3(deck_pt.x, cap_top - cap_h * 0.5, deck_pt.z)), _mat_concrete)
	var col_top := cap_top - cap_h + 0.1
	var col_bot := ground_y - 1.5
	var col_h := maxf(col_top - col_bot, 1.0)
	var col_mid := (col_top + col_bot) * 0.5
	var off := full_w * 0.28
	for side: float in [-1.0, 1.0]:
		var cp: Vector3 = Vector3(deck_pt.x, col_mid, deck_pt.z) + right * (side * off)
		_push_box("pier_col", Transform3D(basis * Basis.from_scale(Vector3(1.05, col_h, 1.05)), cp), _mat_concrete)
		_push_box("pier_foot", Transform3D(basis * Basis.from_scale(Vector3(2.1, 1.0, 2.1)), Vector3(cp.x, ground_y - 0.1, cp.z)), _mat_concrete)
	_stat_piers += 1


func _add_stripe(st: SurfaceTool, a: Vector3, b: Vector3, right: Vector3, w: float) -> void:
	var hw := w * 0.5
	_add_quad(st, a - right * hw, a + right * hw, b + right * hw, b - right * hw, Vector3.UP)


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	# Godot uses clockwise fronts. Keep the painted face and underside
	# visible from their respective driving levels.
	if (b-a).cross(c-a).dot(n) > 0:
		var tmp := b
		b = d
		d = tmp
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(b)
	st.set_normal(n); st.add_vertex(c)
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(c)
	st.set_normal(n); st.add_vertex(d)


func _add_uv_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2) -> void:
	st.set_normal(n); st.set_uv(uva); st.add_vertex(a)
	st.set_normal(n); st.set_uv(uvb); st.add_vertex(b)
	st.set_normal(n); st.set_uv(uvc); st.add_vertex(c)
	st.set_normal(n); st.set_uv(uva); st.add_vertex(a)
	st.set_normal(n); st.set_uv(uvc); st.add_vertex(c)
	st.set_normal(n); st.set_uv(uvd); st.add_vertex(d)


func _push_box(key: String, xform: Transform3D, mat: Material) -> void:
	if not _groups.has(key):
		_groups[key] = {"mat": mat, "xforms": []}
	_groups[key]["xforms"].append(xform)


func _commit_surfaces() -> void:
	_mount(_st_asphalt, _mat_asphalt, "BroadAsphalt")
	_mount(_st_pulse, _mat_pulse_red, "BroadPulseBusLane")
	_mount(_st_sidewalk, _mat_sidewalk, "BroadSidewalks")
	_mount(_st_curb, _mat_curb, "BroadCurbs")
	_mount(_st_girder, _mat_girder_steel, "BroadBridgeGirders")
	_mount(_st_rail, _mat_rail_dark, "BroadBridgeRailings")
	_mount(_st_white, _mat_white, "BroadMarkingsWhite")
	_mount(_st_yellow, _mat_yellow, "BroadMarkingsYellow")


func _mount(st: SurfaceTool, mat: Material, nm: String) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


func _flush_multimeshes() -> void:
	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	for key in _groups.keys():
		var g: Dictionary = _groups[key]
		var xforms: Array = g["xforms"]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = unit_box
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + key
		mmi.multimesh = mm
		mmi.material_override = g["mat"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mmi)


func _commit_collision() -> void:
	_mount_faces(_walk_faces, WALK_LAYER)
	_mount_faces(_collision_faces, 16)
	if not _guardrail_segments.is_empty():
		var gr_root := Node3D.new()
		gr_root.name = "BroadBridgeBreakableGuardrails"
		add_child(gr_root)
		var batches := preload("res://tools/guardrail_batches.gd").new()
		for seg: Dictionary in _guardrail_segments:
			var a: Vector3 = seg["a"]
			var b: Vector3 = seg["b"]
			var span := b - a
			var length := span.length()
			if length < 0.2:
				continue
			var dir := span / length
			var up := Vector3.UP
			var side_v := dir.cross(up).normalized()
			if side_v.is_zero_approx():
				continue
			var g_body := StaticBody3D.new()
			g_body.collision_layer = GUARDRAIL_LAYER
			g_body.collision_mask = 0
			g_body.add_to_group(&"breakable_guardrail")
			g_body.set_meta(&"hits_left", 3)
			g_body.set_meta(&"broken", false)
			g_body.set_meta(&"last_hit_ms", 0)
			g_body.set_meta(&"debris_color", Color("262a2c"))
			var g_h := float(seg["height"])
			var g_w := float(seg["width"])
			var g_mid := (a + b) * 0.5 + Vector3.UP * (g_h * 0.5)
			g_body.transform = Transform3D(Basis(side_v, up, dir), g_mid)
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(g_w, 0.35), g_h, length)
			var g_cs := CollisionShape3D.new()
			g_cs.shape = box
			g_body.add_child(g_cs)
			var vis := Node3D.new()
			vis.name = "Visual"
			for h_bar: float in [0.65, 1.25]:
				batches.piece(vis, g_body.transform, _mat_rail_dark, Vector3(0.10, 0.08, length), h_bar - g_h * 0.5)
			g_body.add_child(vis)
			gr_root.add_child(g_body)
		batches.mount(gr_root)


func _mount_faces(faces: PackedVector3Array, layer: int) -> void:
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "BroadStUS250Collision"
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
