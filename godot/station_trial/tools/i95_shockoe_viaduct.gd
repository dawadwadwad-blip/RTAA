extends Node3D
## Shared I-95 and Downtown Expressway mainlines, viaducts and interchange ramps.
## Free Drive uses continuous freeway decks and retains the original Bellwood rail trestle.
const NETWORK := preload("res://tools/metro_network.gd")
const HitchProbe := preload("res://tools/hitch_probe.gd")
var _road_cells := {}
var _protect_cells := {}

const ROUTE := "res://data/i95_corridor_extended_route.json"

const WALK_LAYER := 1
const SUBDIV_LEN := 4.0
const PIER_SPACING := 28.0
const JOINT_SPACING := 28.0
const POLE_SPACING := 42.0
const DIAPHRAGM_SPACING := 7.0

var _grain: Texture2D
var _asphalt_shader := Shader.new()
var _concrete_shader := Shader.new()
var _steel_shader := Shader.new()

var _mat_asphalt: Material
var _mat_concrete: Material
var _mat_concrete_dark: Material
var _mat_barrier: Material
var _mat_girder_steel: Material
var _mat_galv_steel: Material
var _mat_bearing: Material
var _mat_joint: Material
var _mat_yellow: Material
var _mat_white: Material
var _mat_light_glow: Material

var _groups := {}
var _building_ring := false
var _ring_walls := PackedVector3Array()
var _collision_faces := PackedVector3Array()
var _guardrail_segments: Array[Dictionary] = []
const GUARDRAIL_LAYER := 32

# SurfaceTool accumulators for smooth curved highway geometry
var _st_asphalt: SurfaceTool
var _st_concrete_deck: SurfaceTool
var _st_girder_steel: SurfaceTool
var _st_barrier: SurfaceTool
var _st_white: SurfaceTool
var _st_yellow: SurfaceTool
var _st_joint: SurfaceTool
var _st_railing: SurfaceTool

var _stat_ways := 0
var _stat_segs := 0
var _stat_piers := 0
var _stat_poles := 0
var _stat_gantries := 0
var _stat_diaphragms := 0
var _stat_abutments := 0
var _stat_drains := 0


func _ready() -> void:
	var _probe_t := Time.get_ticks_usec()
	var _probe_begin := _probe_t
	var path := ROUTE
	if not FileAccess.file_exists(path):
		push_error("I95ShockoeViaduct: missing route file: %s" % path)
		return
	var raw := FileAccess.get_file_as_string(path)
	if raw.begins_with("\ufeff"):
		raw = raw.substr(1)
	raw = raw.strip_edges()
	var data = JSON.parse_string(raw)
	if not (data is Dictionary and data.has("ways")):
		push_error("I95ShockoeViaduct: failed to parse route JSON")
		return

	_init_materials()
	NETWORK.load_network()
	var ways: Array = data["ways"]
	var existing := {}
	for way in ways:
		existing[int(way.osm_id)] = true
	for way in NETWORK.ways:
		_index_road(way)
		if way.get("freeway",false) and not existing.has(int(way.id)):
			ways.append({"osm_id":way.id,"highway":way.hw,"lanes":way.ln,"bridge":way.br})

	for w in ways:
		if not (w is Dictionary):
			continue
		_build_way(w)
	_probe_t = HitchProbe.mark("i95.build_ways", _probe_t)

	# The preview contains solid end faces across both carriageways. Retire
	# only its three highway meshes and bodies in this scene on every stream-in.
	var stream := get_parent().get_node_or_null("GISLayers")
	if stream != null:
		stream.cell_ready.connect(_replace_preview)
		for layer_path in stream.loaded_paths():
			_replace_preview(layer_path,stream.resident_layer(layer_path))
	_probe_t = HitchProbe.mark("i95.initial_preview_replace", _probe_t)
	_build_gantries()
	_probe_t = HitchProbe.mark("i95.build_gantries", _probe_t)
	for key in _tiles:
		_select_tile(key)
		_commit_surfaces()
	_tiles.clear()
	_flush_multimeshes()
	_probe_t = HitchProbe.mark("i95.commit_surfaces", _probe_t)
	_commit_collision()
	HitchProbe.mark("i95.commit_collision", _probe_t)
	HitchProbe.note("i95.ready_total", Time.get_ticks_usec() - _probe_begin)


	print("I95_VIADUCT_BUILT ways=%d segs=%d piers=%d poles=%d gantries=%d diaphragms=%d abutments=%d drains=%d" % [
		_stat_ways, _stat_segs, _stat_piers, _stat_poles, _stat_gantries, _stat_diaphragms, _stat_abutments, _stat_drains
	])


func _init_materials() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.24
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var img := noise.get_seamless_image(256, 256)
	img.generate_mipmaps()
	_grain = ImageTexture.create_from_image(img)

	# Asphalt shader with UV lane wear (darker rubber tire tracks, lighter aggregate shoulders)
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
	float coarse = texture(grain, wpos.xz * 0.055).r;
	float fine = texture(grain, wpos.xz * 0.72).r;
	float patch_n = texture(grain, wpos.xz * 0.016).r;
	float edge_dist = abs(luv.x - 0.5) * 2.0;
	float shoulder = smoothstep(0.76, 0.90, edge_dist);
	float tire = pow(sin(luv.x * 3.14159265 * 6.0), 2.0) * (1.0 - shoulder);
	vec3 col = base_color.rgb;
	col *= (0.86 + coarse * 0.18 + (fine - 0.5) * 0.18);
	col = mix(col, col * 1.18, shoulder * 0.55);
	col *= (1.0 - tire * 0.11);
	col *= (0.92 + patch_n * 0.14);
	ALBEDO = col;
	ROUGHNESS = clamp(0.84 - tire * 0.12 + (0.5 - fine) * 0.14, 0.55, 0.97);
	METALLIC = 0.0;
}
"""
	# Weathered concrete shader with vertical rain/rust streaking
	_concrete_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color;
uniform float stain_amt;
varying vec3 wpos;
varying vec3 wnorm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec2 uv = abs(wnorm.y) > 0.65 ? wpos.xz : vec2(wpos.x + wpos.z, wpos.y);
	float broad = texture(grain, uv * 0.036).r;
	float fine = texture(grain, uv * 0.64).r;
	float streak = texture(grain, vec2(uv.x * 0.22, uv.y * 0.025)).r;
	float dirt = smoothstep(0.32, 0.78, streak) * (1.0 - abs(wnorm.y));
	vec3 col = tint.rgb * (0.85 + broad * 0.18 + (fine - 0.5) * 0.20);
	col = mix(col, tint.rgb * vec3(0.62, 0.59, 0.54), dirt * stain_amt);
	ALBEDO = col;
	ROUGHNESS = clamp(0.88 + (0.5 - fine) * 0.12, 0.68, 0.98);
	METALLIC = 0.0;
}
"""
	# Painted highway bridge steel plate-girder shader (Richmond slate-green/grey with subtle rust patina)
	_steel_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 paint : source_color;
uniform float rust_amt;
uniform float metal;
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float broad = texture(grain, wpos.xy * 0.06 + wpos.zy * 0.06).r;
	float rust_n = texture(grain, wpos.xz * 0.18 + vec2(wpos.y * 0.35)).r;
	float rust = smoothstep(0.64, 0.88, rust_n) * rust_amt;
	vec3 rust_col = vec3(0.36, 0.22, 0.14);
	vec3 col = mix(paint.rgb * (0.88 + broad * 0.18), rust_col, rust);
	ALBEDO = col;
	ROUGHNESS = mix(0.50, 0.86, rust);
	METALLIC = mix(metal, 0.15, rust);
}
"""

	var ma := ShaderMaterial.new()
	ma.shader = _asphalt_shader
	ma.set_shader_parameter("grain", _grain)
	ma.set_shader_parameter("base_color", Color("363739"))
	_mat_asphalt = ma

	_mat_concrete = _make_concrete("8c8981", 0.52)
	_mat_concrete_dark = _make_concrete("6c6a63", 0.64)
	_mat_barrier = _make_concrete("9d9990", 0.42)

	var mgs := ShaderMaterial.new()
	mgs.shader = _steel_shader
	mgs.set_shader_parameter("grain", _grain)
	mgs.set_shader_parameter("paint", Color("505b5d"))
	mgs.set_shader_parameter("rust_amt", 0.38)
	mgs.set_shader_parameter("metal", 0.52)
	_mat_girder_steel = mgs

	var mgalv := ShaderMaterial.new()
	mgalv.shader = _steel_shader
	mgalv.set_shader_parameter("grain", _grain)
	mgalv.set_shader_parameter("paint", Color("7a8086"))
	mgalv.set_shader_parameter("rust_amt", 0.08)
	mgalv.set_shader_parameter("metal", 0.72)
	_mat_galv_steel = mgalv

	var mb := StandardMaterial3D.new()
	mb.albedo_color = Color("232426")
	mb.roughness = 0.78
	_mat_bearing = mb

	var mj := StandardMaterial3D.new()
	mj.albedo_color = Color("26282a")
	mj.roughness = 0.55
	mj.metallic = 0.45
	_mat_joint = mj

	var my := StandardMaterial3D.new()
	my.albedo_color = Color("dea926")
	my.roughness = 0.70
	_mat_yellow = my

	var mw := StandardMaterial3D.new()
	mw.albedo_color = Color("e0e0da")
	mw.roughness = 0.72
	_mat_white = mw

	var ml := StandardMaterial3D.new()
	ml.albedo_color = Color("fff0c4")
	ml.emission_enabled = true
	ml.emission = Color("ffd98c")
	ml.emission_energy_multiplier = 2.0
	_mat_light_glow = ml


func _make_concrete(hex: String, stain: float) -> Material:
	var m := ShaderMaterial.new()
	m.shader = _concrete_shader
	m.set_shader_parameter("grain", _grain)
	m.set_shader_parameter("tint", Color(hex))
	m.set_shader_parameter("stain_amt", stain)
	return m


# Batch by world cell so the renderer can reject distant highway
# sections. Keep the original continuous collision mesh and way order.
var _tiles := {}
var _active_tile := Vector2i.MAX

func _select_tile(key: Vector2i) -> void:
	if key == _active_tile:
		return
	_active_tile = key
	if not _tiles.has(key):
		_init_surfaces()
		_tiles[key] = [_st_asphalt, _st_concrete_deck, _st_girder_steel, _st_barrier,
			_st_white, _st_yellow, _st_joint, _st_railing]
		return
	var batch: Array = _tiles[key]
	_st_asphalt = batch[0]
	_st_concrete_deck = batch[1]
	_st_girder_steel = batch[2]
	_st_barrier = batch[3]
	_st_white = batch[4]
	_st_yellow = batch[5]
	_st_joint = batch[6]
	_st_railing = batch[7]


func _init_surfaces() -> void:
	_st_asphalt = _new_st()
	_st_concrete_deck = _new_st()
	_st_girder_steel = _new_st()
	_st_barrier = _new_st()
	_st_white = _new_st()
	_st_yellow = _new_st()
	_st_joint = _new_st()
	_st_railing = _new_st()


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _deck_width(highway: String, lanes: int) -> float:
	if highway == "motorway_link" or lanes <= 1:
		return 5.4
	if lanes == 2:
		return 8.6
	if lanes == 3:
		return 11.5
	return 14.8


func _eval_deck_y(osm_id: int, t: float, ground_y: float) -> float:
	var y := 26.0
	match osm_id:
		37961319:
			y = lerpf(25.0, 24.5, t)
		38232901:
			y = lerpf(26.6, 26.2, t)
		38232907:
			y = lerpf(26.4, 20.8, t)
		38232908:
			y = lerpf(26.74, 25.6, t)
		38232909:
			var base := lerpf(26.2, 25.0, t)
			var dip := exp(-pow((t - 0.45) / 0.22, 2.0)) * 6.0
			y = base - dip
		38232910:
			y = lerpf(26.74, 26.4, t)
		45088311:
			if t < 0.72:
				y = lerpf(26.6, 26.861, t / 0.72)
			else:
				var u := (t - 0.72) / 0.28
				y = lerpf(26.861, 16.78, smoothstep(0.0, 1.0, u))
		90276665:
			y = 26.4
		175298361:
			y = lerpf(22.8, 26.4, t)
		175298408:
			y = lerpf(26.5, 13.65, smoothstep(0.0, 1.0, t))
		175298409:
			y = lerpf(25.6, 25.0, t)
		175298414:
			var base2 := lerpf(20.8, 26.5, t)
			var dip2 := exp(-pow((t - 0.42) / 0.22, 2.0)) * 3.8
			y = base2 - dip2
		601107594:
			y = lerpf(26.2, 26.6, t)
		601107595:
			y = lerpf(25.8, 26.2, t)
		601107596:
			y = lerpf(26.1, 25.7, t)
		601107597:
			y = lerpf(26.4, 26.1, t)
		601107599:
			y = lerpf(19.09, 26.74, smoothstep(0.0, 1.0, t))
		# VA-195 / Downtown Expressway extension west towards I-195
		175298360:
			y = lerpf(24.5, 24.3, t)
		700380143:
			y = lerpf(24.3, 24.0, t)
		175298357:
			y = lerpf(24.0, 23.6, t)
		693428824:
			y = lerpf(22.4, 22.8, t)
		175298390:
			y = lerpf(22.0, 22.8, t)
		38335389:
			y = lerpf(24.3, 24.2, t)
		38335392:
			y = lerpf(24.2, 25.4, t)
		38335390:
			y = lerpf(25.4, 25.2, t)
		# Downtown I-95 corridor north towards the I-95 / I-64 branch
		1539455044:
			y = lerpf(16.78, 19.35, smoothstep(0.0, 1.0, t))
		1539455043:
			y = lerpf(13.65, 19.35, smoothstep(0.0, 1.0, t))
		601103323:
			y = lerpf(19.35, 19.4, t)
		38232904:
			y = lerpf(19.4, 19.8, t)
		45087731:
			# I-64 East branch diverging off NB I-95
			y = lerpf(19.4, 19.6, t)
		102209643:
			y = lerpf(19.5, 18.8, t)
		601107601:
			y = lerpf(18.8, 18.2, t)
		601107600:
			y = lerpf(18.2, 18.6, t)
		601107603:
			y = lerpf(18.6, 19.09, smoothstep(0.0, 1.0, t))
		45087735:
			y = maxf(lerpf(19.0, 20.4, t), ground_y + 1.4)
		_:
			# On-grade / embankment downtown ramps and connectors
			y = ground_y + 0.35
	return maxf(y, ground_y + 0.25)


# Plan the side furniture against the other drivable surfaces, including ramps
# that split gradually from a parallel lane. Keep supports off the street below.
func _index_road(way: Dictionary) -> void:
	var width := _deck_width(way.hw,int(way.ln)) if way.get("freeway",false) else 8.0
	if int(way.id) == 307770892:
		width = 14.0
	for i in range(1,way.pts.size()):
		var p: Array = way.pts[i-1]
		var q: Array = way.pts[i]
		var a := Vector3(p[0],p[1],p[2])
		var b := Vector3(q[0],q[1],q[2])
		var lo := Vector3i(((a.min(b)-Vector3.ONE*12)/32).floor())
		var hi := Vector3i(((a.max(b)+Vector3.ONE*12)/32).floor())
		for x in range(lo.x,hi.x+1):
			for z in range(lo.z,hi.z+1):
				var key := Vector2i(x,z)
				if not _road_cells.has(key):
					_road_cells[key] = []
				_road_cells[key].append([int(way.id),a,b,width*.5])


func _occupied(p: Vector3, own: int, support := false, lamp := false) -> bool:
	var key := Vector2i(floori(p.x/32),floori(p.z/32))
	for segment in _road_cells.get(key,[]):
		if segment[0] == own:
			continue
		var a: Vector3 = segment[1]
		var b: Vector3 = segment[2]
		var ab := Vector2(b.x-a.x,b.z-a.z)
		var t := clampf(Vector2(p.x-a.x,p.z-a.z).dot(ab)/maxf(.00001,ab.length_squared()),0,1)
		var near := a.lerp(b,t)
		var gap := p.y-near.y
		if lamp and (gap < -14 or gap > 2.5):
			continue
		if not lamp and ((support and gap < 1.5) or (not support and absf(gap) > 2.5)):
			continue
		if Vector2(p.x-near.x,p.z-near.z).length() < float(segment[3])+(5.0 if support or lamp else 1.5):
			return true
	return false


# Preserve open bays at cross streets, including both sides of the median.
# Other modest fills tie into the terrain mesh, with retained outside edges.
const SOUTH_SPANS := [-4730., -4415., -4251., -4135., -4068., -3594., -3435., -3075., -3010.,
	-2617., -2420., -2230., -1844., -1384., -1270., -1110., -820.]

func _south_span(x: float) -> bool:
	# West 29th, New Kent, Stonewall, West 27th and Springhill cross in close succession.
	if x > -3940.0 and x < -3535.0:
		return true
	for center: float in SOUTH_SPANS:
		if absf(x-center) < 26.0:
			return true
	return false


func _build_way(w: Dictionary) -> void:
	var osm_id: int = int(w.get("osm_id", 0))
	var highway: String = str(w.get("highway", "motorway"))
	var lanes: int = int(w.get("lanes", 2))
	var raw_pts: Array = NETWORK.terrain.get(osm_id, w.get("points_xyz", []))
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
	var ring := osm_id <= -64000
	_building_ring = ring
	var num_steps := maxi(int(ceil(total_len / (8.0 if ring and highway == "motorway" else SUBDIV_LEN))), 4)
	for s in range(num_steps + 1):
		var target_d := total_len * float(s) / float(num_steps)
		var idx := 0
		while idx < cum.size() - 2 and cum[idx + 1] < target_d:
			idx += 1
		var span_len := maxf(cum[idx + 1] - cum[idx], 0.0001)
		var local_u := clampf((target_d - cum[idx]) / span_len, 0.0, 1.0)
		var p_ground := pts[idx].lerp(pts[idx + 1], local_u)
		var t := target_d / total_len
		var deck_y := _eval_deck_y(osm_id, t, p_ground.y)
		deck_y = NETWORK.elevation(osm_id, p_ground, deck_y)
		samples.append({
			"pos": Vector3(p_ground.x, deck_y, p_ground.z),
			"ground_y": p_ground.y,
			"dist": target_d
		})

	var width := _deck_width(highway, lanes)
	var half_w := width * 0.5
	var is_mainline := highway == "motorway"
	var slab_t := 0.28
	var girder_depth := 1.48 if is_mainline else 1.12
	var barrier_w := 0.46
	var barrier_h := 1.02
	var rail_h := 0.62

	var girder_count := maxi(2, int(round(width / 2.6)))
	var girder_offsets: Array[float] = []
	var g_span := maxf(width - 1.4, 2.4)
	for gi in range(girder_count):
		var f := float(gi) / float(maxi(girder_count - 1, 1))
		girder_offsets.append(-g_span * 0.5 + g_span * f)

	var next_pier_d := PIER_SPACING * 0.5
	var next_joint_d := JOINT_SPACING
	var next_pole_d := POLE_SPACING * 0.4
	var next_diaph_d := DIAPHRAGM_SPACING

	_stat_ways += 1

	for i in range(samples.size() - 1):
		var a: Vector3 = samples[i]["pos"]
		var b: Vector3 = samples[i + 1]["pos"]
		var ga: float = samples[i]["ground_y"]
		var gb: float = samples[i + 1]["ground_y"]
		var da: float = samples[i]["dist"]
		var db: float = samples[i + 1]["dist"]
		var mid := (a + b) * 0.5
		_select_tile(Vector2i(floori(mid.x / 420.0), floori(mid.z / 420.0)))


		var dir_xz := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if dir_xz.length_squared() < 0.0001:
			continue
		dir_xz = dir_xz.normalized()
		if i == 0:
			a -= dir_xz * NETWORK.extension(a)
		if i == samples.size() - 2:
			b += dir_xz * NETWORK.extension(b)
		var right := Vector3(-dir_xz.z, 0.0, dir_xz.x)
		var basis := Basis(right, Vector3.UP, -dir_xz).orthonormalized()

		# Fan out into the fourth lane. Use the same taper for both wheel
		# contact and pavement, with the barrier following the outer edge.
		var wa := width * .5
		var wb := wa
		if osm_id == 253279190:
			wa += 1.2 * smoothstep(total_len-28.0, total_len-9.0, da)
			wb += 1.2 * smoothstep(total_len-28.0, total_len-9.0, db)
			half_w = (wa + wb) * .5
		var a_l := a - NETWORK.offset(samples, i, wa)
		var a_r := a + NETWORK.offset(samples, i, wa)
		var b_l := b - NETWORK.offset(samples, i+1, wb)
		var b_r := b + NETWORK.offset(samples, i+1, wb)
		# Carry the same plane across lane offsets and overlapping end caps.
		if osm_id == 45087735 or (osm_id == 601103321 and total_len - da < 24.0):
			a_l.y = NETWORK.broad_height(Vector2(a_l.x, a_l.z))
			a_r.y = NETWORK.broad_height(Vector2(a_r.x, a_r.z))
			b_l.y = NETWORK.broad_height(Vector2(b_l.x, b_l.z))
			b_r.y = NETWORK.broad_height(Vector2(b_r.x, b_r.z))
		_add_uv_quad(_st_asphalt, a_l, b_l, b_r, a_r, Vector3.UP,
			Vector2(0.0, da * 0.08), Vector2(0.0, db * 0.08),
			Vector2(1.0, db * 0.08), Vector2(1.0, da * 0.08))
		_collision_faces.append(a_l)
		_collision_faces.append(b_r)
		_collision_faces.append(a_r)
		_collision_faces.append(a_l)
		_collision_faces.append(b_l)
		_collision_faces.append(b_r)
		var bank := ring and not bool(w.get("bridge",false))
		var height := mid.y-(ga+gb)*.5
		var elevated := bool(w.get("bridge",false)) or height > 2.0
		if bank:
			elevated = height > 6.5 or (osm_id == -65000 and mid.x > -3940.0)
			if is_mainline:
				elevated = height > 10.5 or _south_span(mid.x)
		if bank and not elevated:
			# Retained approach fill meets the survey, including the median side.
			var da_fill := Vector3.DOWN * maxf(0.6, a.y-ga+1.2)
			var db_fill := Vector3.DOWN * maxf(0.6, b.y-gb+1.2)
			_add_quad(_st_concrete_deck,a_l,b_l,b_l+db_fill,a_l+da_fill,-right)
			_add_quad(_st_concrete_deck,b_r,a_r,a_r+da_fill,b_r+db_fill,right)
		if elevated:
			# Overhanging concrete bridge deck slab (drip edges + soffit between steel girders)
			var over_w := half_w + barrier_w + 0.14
			var a_ol := a - right * over_w
			var a_or := a + right * over_w
			var b_ol := b - right * over_w
			var b_or := b + right * over_w
			var drop := Vector3(0.0, slab_t, 0.0)
			_add_quad(_st_concrete_deck, a_ol, b_ol, b_ol - drop, a_ol - drop, -right)
			_add_quad(_st_concrete_deck, b_or, a_or, a_or - drop, b_or - drop, right)
			_add_quad(_st_concrete_deck, a_ol - drop, b_ol - drop, b_or - drop, a_or - drop, Vector3.DOWN)

			# Steel plate I-girders underneath the deck slab
			var g_top_y := slab_t
			var g_bot_y := girder_depth
			for g_off in girder_offsets:
				var ga_p := a + right * g_off
				var gb_p := b + right * g_off
				_add_i_girder_seg(ga_p, gb_p, right, g_top_y, g_bot_y)

			# Transverse steel cross-bracing diaphragms between adjacent girders
			if db >= next_diaph_d:
				next_diaph_d += DIAPHRAGM_SPACING
				var d_y := mid.y - (g_top_y + g_bot_y) * 0.5
				var d_h := maxf((g_bot_y - g_top_y) - 0.24, 0.5)
				for gi in range(girder_offsets.size() - 1):
					var gx := (girder_offsets[gi] + girder_offsets[gi + 1]) * 0.5
					var g_dist := absf(girder_offsets[gi + 1] - girder_offsets[gi])
					var dp := Vector3(mid.x, d_y, mid.z) + right * gx
					_push_box("diaphragm", Transform3D(basis * Basis.from_scale(Vector3(g_dist - 0.14, d_h * 0.22, 0.12)), dp + Vector3(0.0, d_h * 0.3, 0.0)), _mat_girder_steel)
					_push_box("diaphragm", Transform3D(basis * Basis.from_scale(Vector3(g_dist - 0.14, d_h * 0.22, 0.12)), dp - Vector3(0.0, d_h * 0.3, 0.0)), _mat_girder_steel)
					# West approach, RichmondVA Mapillary 568450722395715.
					# Crossed steel between the existing upper and lower ties.
					if absf(mid.x+743)<21 and absf(mid.z+333)<22:
						var span := g_dist-.16
						var rise := d_h*.60
						for sign_y: float in [-1.,1.]:
							var angle := sign_y*atan2(rise,span)
							var bar := basis*Basis(Vector3.BACK,angle)*Basis.from_scale(Vector3(Vector2(span,rise).length(),.083,.085))
							_push_box("diaphragm",Transform3D(bar,dp),_mat_girder_steel)
					_stat_diaphragms += 1

		var stripe_y := Vector3.UP * 0.035
		var edge_off := maxf(half_w - 0.42, 0.55)
		for side: float in [-1.0,1.0]:
			var offset := right * side * half_w
			# Leave the side facing through traffic open at the Broad merge.
			if osm_id == 601103321 and total_len - da < 26.0 and side < 0.0:
				continue
			# Leave room to swing through the low-speed ramp terminals.
			if osm_id in [-65000,-65002,-65100,-65102] and total_len-da < 13.0:
				continue
			if osm_id in [-65001,-65003,-65101,-65103] and da < 13.0:
				continue
			if _occupied(mid+offset,osm_id):
				continue
			var total_rail_h := barrier_h + (rail_h if elevated else 0.0)
			if ring:
				# Continuous parapets use one two-sided collision mesh on the perimeter.
				var u := a_r if side > 0 else a_l
				var v := b_r if side > 0 else b_l
				var screen := bank and side > 0 and highway == "motorway" and not elevated
				if screen:
					total_rail_h = 3.6
					var shift := right * 0.29
					var low := Vector3.UP * 0.94 + shift
					var high := Vector3.UP * total_rail_h + shift
					_add_quad(_st_concrete_deck,u+low,v+low,v+high,u+high,-right)
					_add_quad(_st_concrete_deck,v+low,u+low,u+high,v+high,right)
					_push_box("screen_post",Transform3D(basis.scaled_local(Vector3(.22,2.76,.24)),u+shift+Vector3.UP*2.3),_mat_concrete_dark)
				var rise := Vector3.UP * total_rail_h
				_ring_walls.append_array(PackedVector3Array([u,v,v+rise,u,v+rise,u+rise]))
				_add_jersey_barrier(u,v,right*side,barrier_w,barrier_h)
				_add_safety_rail(u,v,right,barrier_h,rail_h)
				var mark := right*side*edge_off+stripe_y
				_add_stripe(_st_yellow if side < 0 else _st_white,a+mark,b+mark,right,.17)
				continue
			_guardrail_segments.append({
				"a": a + offset + right * side * barrier_w * 0.5,
				"b": b + offset + right * side * barrier_w * 0.5,
				"width": barrier_w,
				"height": total_rail_h,
				"barrier_h": barrier_h,
				"rail_h": rail_h if elevated else 0.0,
			})
			var stripe := right*side*edge_off+stripe_y
			_add_stripe(_st_yellow if side < 0 else _st_white,a+stripe,b+stripe,right,.17)
		if lanes >= 2 and int(floor(da / 9.0)) % 2 == 0:
			var lane_span := (edge_off * 2.0) / float(lanes)
			for ln in range(1, lanes):
				var lx := -edge_off + lane_span * float(ln)
				_add_stripe(_st_white, a + right * lx + stripe_y, b + right * lx + stripe_y, right, 0.14)

		# Steel finger-joint expansion strips (clean single quad)
		if elevated and db >= next_joint_d:
			next_joint_d = db + JOINT_SPACING
			var j_l1 := mid - right * half_w - dir_xz * 0.20 + Vector3(0.0, 0.04, 0.0)
			var j_r1 := mid + right * half_w - dir_xz * 0.20 + Vector3(0.0, 0.04, 0.0)
			var j_r2 := mid + right * half_w + dir_xz * 0.20 + Vector3(0.0, 0.04, 0.0)
			var j_l2 := mid - right * half_w + dir_xz * 0.20 + Vector3(0.0, 0.04, 0.0)
			_add_quad(_st_joint, j_l1, j_r1, j_r2, j_l2, Vector3.UP)

		# Multi-column reinforced concrete piers + bearing pads + drainage downspouts
		if elevated and db >= next_pier_d and not _occupied(mid,osm_id,true):
			next_pier_d = db + (46.0 if ring else PIER_SPACING)
			var g_mid := (ga + gb) * 0.5
			var clearance := (mid.y - girder_depth) - g_mid
			if ring and absf(mid.x-331)<105 and absf(mid.z-1580)<35:
				continue # Navigation span.
			if _blocks_station_approach(mid, right, width, is_mainline):
				pass # Keep the following bays at their original stations.
			elif clearance >= 2.2:
				_queue_pier(mid, basis, right, width, girder_depth, g_mid, is_mainline, girder_offsets)
			elif clearance >= 0.4:
				_queue_abutment(mid, basis, width, girder_depth, g_mid)

		# Galvanized curved-davit cobra-head highway light poles
		if db >= next_pole_d:
			next_pole_d += POLE_SPACING
			var side_sign := 1.0 if (_stat_poles % 2 == 0 or not is_mainline) else -1.0
			var pole_base := mid + right * (side_sign * (half_w + barrier_w * 0.52)) + Vector3(0.0, barrier_h - 0.05, 0.0)
			if not _occupied(pole_base,osm_id,false,true):
				_queue_light_pole(pole_base, -right * side_sign, dir_xz)

		_stat_segs += 1


func _add_i_girder_seg(a: Vector3, b: Vector3, right: Vector3, top_d: float, bot_d: float) -> void:
	var web_hw := 0.09
	var flg_hw := 0.24
	var flg_t := 0.14
	var a_tl := a - right * web_hw - Vector3(0.0, top_d, 0.0)
	var a_tr := a + right * web_hw - Vector3(0.0, top_d, 0.0)
	var b_tl := b - right * web_hw - Vector3(0.0, top_d, 0.0)
	var b_tr := b + right * web_hw - Vector3(0.0, top_d, 0.0)

	var a_bl := a - right * web_hw - Vector3(0.0, bot_d - flg_t, 0.0)
	var a_br := a + right * web_hw - Vector3(0.0, bot_d - flg_t, 0.0)
	var b_bl := b - right * web_hw - Vector3(0.0, bot_d - flg_t, 0.0)
	var b_br := b + right * web_hw - Vector3(0.0, bot_d - flg_t, 0.0)

	# Web sides
	_add_quad(_st_girder_steel, a_tl, b_tl, b_bl, a_bl, -right)
	_add_quad(_st_girder_steel, b_tr, a_tr, a_br, b_br, right)

	# Bottom flange
	var af_l := a - right * flg_hw - Vector3(0.0, bot_d, 0.0)
	var af_r := a + right * flg_hw - Vector3(0.0, bot_d, 0.0)
	var bf_l := b - right * flg_hw - Vector3(0.0, bot_d, 0.0)
	var bf_r := b + right * flg_hw - Vector3(0.0, bot_d, 0.0)
	var af_lt := af_l + Vector3(0.0, flg_t, 0.0)
	var af_rt := af_r + Vector3(0.0, flg_t, 0.0)
	var bf_lt := bf_l + Vector3(0.0, flg_t, 0.0)
	var bf_rt := bf_r + Vector3(0.0, flg_t, 0.0)
	_add_quad(_st_girder_steel, af_l, bf_l, bf_r, af_r, Vector3.DOWN)
	_add_quad(_st_girder_steel, af_lt, bf_lt, bf_l, af_l, -right)
	_add_quad(_st_girder_steel, bf_rt, af_rt, af_r, bf_r, right)


func _add_jersey_barrier(a_in: Vector3, b_in: Vector3, out_dir: Vector3, w: float, h: float) -> void:
	# F-shape sloped inner profile: wide base toe -> battered knee -> vertical upper parapet
	var a0 := a_in
	var b0 := b_in
	var a1 := a_in + out_dir * 0.14 + Vector3(0.0, 0.26, 0.0)
	var b1 := b_in + out_dir * 0.14 + Vector3(0.0, 0.26, 0.0)
	var a2 := a_in + out_dir * 0.22 + Vector3(0.0, h, 0.0)
	var b2 := b_in + out_dir * 0.22 + Vector3(0.0, h, 0.0)
	var a3 := a_in + out_dir * w + Vector3(0.0, h, 0.0)
	var b3 := b_in + out_dir * w + Vector3(0.0, h, 0.0)
	var a4 := a_in + out_dir * w
	var b4 := b_in + out_dir * w

	_add_quad(_st_barrier, b0, a0, a1, b1, (-out_dir + Vector3.UP * 0.55).normalized())
	_add_quad(_st_barrier, b1, a1, a2, b2, (-out_dir + Vector3.UP * 0.12).normalized())
	_add_quad(_st_barrier, a2, a3, b3, b2, Vector3.UP)
	_add_quad(_st_barrier, a4, b4, b3, a3, out_dir)


func _add_safety_rail(a: Vector3, b: Vector3, right: Vector3, base_h: float, rail_h: float) -> void:
	var r_off := Vector3(0.0, base_h + rail_h, 0.0)
	var m_off := Vector3(0.0, base_h + rail_h * 0.52, 0.0)
	_add_stripe(_st_railing, a + r_off, b + r_off, right, 0.07)
	_add_stripe(_st_railing, a + m_off, b + m_off, right, 0.05)


func _add_stripe(st: SurfaceTool, a: Vector3, b: Vector3, right: Vector3, w: float) -> void:
	var hw := w * 0.5
	_add_quad(st, a - right * hw, b - right * hw, b + right * hw, a + right * hw, Vector3.UP)


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)

	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(c)
	st.set_normal(n)
	st.add_vertex(d)


func _add_uv_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2) -> void:
	st.set_normal(n)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(uvc)
	st.add_vertex(c)

	st.set_normal(n)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(uvc)
	st.add_vertex(c)
	st.set_normal(n)
	st.set_uv(uvd)
	st.add_vertex(d)


# The cooked East Main road is absent from the metro occupancy index.
# Mapillary 568450722395715 shows the open span across both lanes.
func _blocks_station_approach(mid: Vector3, right: Vector3, width: float, mainline: bool) -> bool:
	var axis := Vector3(47.4, 0, 38).normalized()
	var delta := mid - Vector3(-746, 0, -334.8)
	var across := Vector3(-axis.z, 0, axis.x)
	var reach := width * 0.28 if mainline and width >= 9.0 else 0.0
	return absf(delta.dot(axis) - 14.0) < 30.0 and absf(delta.dot(across)) < 8.5 + reach * absf(right.dot(across))

func _queue_pier(deck_pt: Vector3, basis: Basis, right: Vector3, deck_w: float, girder_depth: float,
		ground_y: float, is_mainline: bool, girder_offsets: Array[float]) -> void:
	var cap_top_y := deck_pt.y - girder_depth - 0.16
	var cap_h := 1.18
	var cap_len := maxf(deck_w * 0.90, 4.6)
	var cap_thick := 1.55
	var cap_center := Vector3(deck_pt.x, cap_top_y - cap_h * 0.5, deck_pt.z)
	_push_box("pier_cap", Transform3D(basis * Basis.from_scale(Vector3(cap_len, cap_h, cap_thick)), cap_center), _mat_concrete)

	# Elastomeric bearing pads beneath every steel girder line
	for g_off in girder_offsets:
		var bp := Vector3(deck_pt.x, cap_top_y + 0.09, deck_pt.z) + right * g_off
		_push_box("bearing_pad", Transform3D(basis * Basis.from_scale(Vector3(0.62, 0.18, 0.72)), bp), _mat_bearing)

	var col_top_y := cap_top_y - cap_h + 0.12
	var col_bot_y := ground_y - 1.5
	var col_h := maxf(col_top_y - col_bot_y, 1.0)
	var col_mid_y := (col_top_y + col_bot_y) * 0.5
	var diameter := clampf(col_h*.062,.62,2.6) if _building_ring else .62

	if is_mainline and deck_w >= 9.0:
		var offset := deck_w * 0.28
		for side: float in [-1.0, 1.0]:
			var cx: Vector3 = Vector3(deck_pt.x, col_mid_y, deck_pt.z) + right * (side * offset)
			_push_cyl("pier_col_cyl", Transform3D(basis * Basis.from_scale(Vector3(diameter, col_h, diameter)), cx), _mat_concrete_dark)
			var ft := Vector3(cx.x, ground_y - 0.15, cx.z)
			_push_box("pier_foot", Transform3D(basis * Basis.from_scale(Vector3(2.3, 1.15, 2.3)), ft), _mat_concrete)
		# Concrete crash wall tying the twin columns together at grade level
		var cw_h := minf(2.4, col_h * 0.35)
		var cw := Vector3(deck_pt.x, ground_y + cw_h * 0.5 - 0.2, deck_pt.z)
		_push_box("pier_crash_wall", Transform3D(basis * Basis.from_scale(Vector3(offset * 2.0 + 0.6, cw_h, 0.72)), cw), _mat_concrete)
		# Drainage scupper downspout along right column
		var dp := Vector3(deck_pt.x, col_mid_y + 0.2, deck_pt.z) + right * (offset + 0.74)
		_push_box("drain_pipe", Transform3D(basis * Basis.from_scale(Vector3(0.16, col_h + 0.8, 0.16)), dp), _mat_galv_steel)
		_stat_drains += 1
	else:
		var cx := Vector3(deck_pt.x, col_mid_y, deck_pt.z)
		_push_cyl("pier_col_cyl", Transform3D(basis * Basis.from_scale(Vector3(maxf(.68,diameter), col_h, maxf(.68,diameter))), cx), _mat_concrete_dark)
		var ft := Vector3(cx.x, ground_y - 0.15, cx.z)
		_push_box("pier_foot", Transform3D(basis * Basis.from_scale(Vector3(2.4, 1.15, 2.4)), ft), _mat_concrete)
		var dp := Vector3(deck_pt.x, col_mid_y + 0.2, deck_pt.z) + right * 0.78
		_push_box("drain_pipe", Transform3D(basis * Basis.from_scale(Vector3(0.14, col_h + 0.6, 0.14)), dp), _mat_galv_steel)
		_stat_drains += 1

	_stat_piers += 1


func _queue_abutment(deck_pt: Vector3, basis: Basis, deck_w: float, girder_depth: float, ground_y: float) -> void:
	var ab_top := deck_pt.y - 0.2
	var ab_bot := ground_y - 1.5
	var ab_h := maxf(ab_top - ab_bot, 1.2)
	var ab_center := Vector3(deck_pt.x, (ab_top + ab_bot) * 0.5, deck_pt.z)
	_push_box("abutment_wall", Transform3D(basis * Basis.from_scale(Vector3(deck_w + 1.8, ab_h, 3.2)), ab_center), _mat_concrete_dark)
	_stat_abutments += 1


func _queue_light_pole(base: Vector3, inward: Vector3, fwd: Vector3) -> void:
	var h := 9.6
	var in_n := inward.normalized()
	var basis := Basis(in_n, Vector3.UP, fwd.normalized()).orthonormalized()
	# Vertical mast
	_push_cyl("light_pole_cyl", Transform3D(basis * Basis.from_scale(Vector3(0.11, h, 0.11)), base + Vector3(0.0, h * 0.5, 0.0)), _mat_galv_steel)
	# Swept davit arm (two angled segments for cobra-head curve)
	var arm1_b := basis * Basis(Vector3.FORWARD, -0.35)
	_push_box("light_arm", Transform3D(arm1_b * Basis.from_scale(Vector3(1.5, 0.11, 0.11)), base + Vector3(0.0, h - 0.1, 0.0) + in_n * 0.68), _mat_galv_steel)
	_push_box("light_arm", Transform3D(basis * Basis.from_scale(Vector3(1.4, 0.09, 0.09)), base + Vector3(0.0, h + 0.12, 0.0) + in_n * 1.98), _mat_galv_steel)
	# Cobra-head luminaire housing + warm sodium/LED glow
	_push_box("light_housing", Transform3D(basis * Basis.from_scale(Vector3(0.68, 0.16, 0.36)), base + Vector3(0.0, h + 0.10, 0.0) + in_n * 2.65), _mat_galv_steel)
	_push_box("light_head", Transform3D(basis * Basis.from_scale(Vector3(0.54, 0.06, 0.28)), base + Vector3(0.0, h + 0.01, 0.0) + in_n * 2.65), _mat_light_glow)
	_stat_poles += 1


func _build_gantries() -> void:
	_building_ring = false
	# Lane-aligned advance signs, positioned from the fitted road rather than the DEM.
	# Each split has its own through panel and an amber exit tab on the right.
	for spec in [[-64024,.16,["I-64 WEST","POWHITE","W 30TH ST","RIVERSIDE"]],
			[-64062,.27,["I-64 EAST","I-95","RIVERSIDE","DRIVE"]],
			[31839711,.07,["I-95 SOUTH","DOWNTOWN","I-64 EAST","STONY RUN"]],
			[38232904,.39,["I-95 NORTH","I-64 WEST","I-64 EAST","STONY RUN"]],
			[-64049,.85,["I-64 WEST","I-95 NORTH","I-95 SOUTH","DOWNTOWN"]],
			[1042229492,.55,["I-64 NORTH","I-95","POWHITE SOUTH","SOUTHSIDE"]],
			[-64033,.79,["I-64 NORTH","I-95","VA 195 EAST","DOWNTOWN"]],
			[-64036,.68,["I-64 NORTH","I-95","GROVE AVE","LOCAL"]],
			[-64077,.88,["POWHITE SOUTH","VA 195","GROVE AVE","LOCAL"]],
			[-64079,.78,["POWHITE SOUTH","SOUTHSIDE","VA 195 EAST","DOWNTOWN"]],
			[-64014,.05,["I-64 WEST","POWHITE","I-95 NORTH","DOWNTOWN"]],
			[-64069,.82,["I-64 EAST","STONY RUN","I-95 NORTH","DOWNTOWN"]],
			[601107592,.02,["I-64 EAST","VETERANS BR","I-64 WEST","POWHITE"]],
			[-64054,.65,["I-64 EAST","VETERANS","MEMORIAL","BRIDGE"]],
			[45103262,.77,["I-64 WEST","POWHITE","VA 195","AHEAD"]],
			[175298361,0.52,["I-95 NORTH","LEFT LANE","I-95 SOUTH","RIGHT LANE"]],
			[601107595,0.84,["I-95 NORTH","WASHINGTON","VA 195 WEST","DOWNTOWN EXPY"]],
			[693393547,0.48,["VA 195 WEST","TOLL","TO I-195"]],
			[693393550,0.4,["VA 195 EAST","DOWNTOWN","TO I-95"]]]:
		var pts: Array = NETWORK.by_id.get(spec[0],[])
		if pts.size()<2:
			continue
		var i := int((pts.size()-1)*float(spec[1]))
		var a := Vector3(pts[i][0],pts[i][1],pts[i][2])
		var b := Vector3(pts[i+1][0],pts[i+1][1],pts[i+1][2])
		var axis := Vector3(b.x-a.x,0,b.z-a.z).normalized()
		var frame := Basis.looking_at(axis,Vector3.UP)
		var split := int(spec[0]) in [-64024,-64062,31839711,38232904,-64049,1042229492,-64033,-64036,-64077,-64079,-64014,-64069,601107592]
		var side := frame.x * (4.46 if spec[0] in [175298361,693393547,693393550] else 5.91)
		var span := 11.9 if split else 9.5
		_push_box("guide_post",Transform3D(frame.scaled_local(Vector3(.22,8,.22)),a+side+Vector3.UP*4),_mat_galv_steel)
		_push_box("guide_arm",Transform3D(frame.scaled_local(Vector3(span,.24,.24)),a+side-frame.x*(span*.5-.1)+Vector3.UP*7.8),_mat_galv_steel)
		var center := a + Vector3.UP*6.6
		if split:
			_mount_sign_panel(center-frame.x*2.85,frame,Vector2(5.4,2.7),[spec[2][0],spec[2][1],"^ THROUGH"])
			_mount_sign_panel(center+frame.x*2.85,frame,Vector2(5.4,2.7),[spec[2][2],spec[2][3],"EXIT >"])
		else:
			_mount_sign_panel(center,frame,Vector2(5.4,2.7),spec[2])

	var specs := [
		{
			"pos": Vector3(-738.0, 26.6, -110.0), "span": 35.0, "yaw": 0.04,
			"left_lines": ["EXIT 74A", "DOWNTOWN EXPY", "VA 195 WEST", "V"],
			"right_lines": ["I-95 NORTH", "WASHINGTON", "NEXT EXIT", "V"],
		},
		{
			"pos": Vector3(-708.0, 17.8, -465.0), "span": 29.0, "yaw": 0.22,
			"left_lines": ["EXIT 74B", "FRANKLIN ST", "15TH ST", "V"],
			"right_lines": ["I-95 SOUTH", "PETERSBURG", "KEEP LEFT", "V"],
		},
		{
			"pos": Vector3(-1145.0, 24.2, -315.0), "span": 26.0, "yaw": -0.58,
			"left_lines": ["VA 195 WEST", "TO I-195", "DOWNTOWN EXPY", "V"],
			"right_lines": ["DOWNTOWN", "RICHMOND", "STAY LEFT", "V"],
		},
		{
			"pos": Vector3(-560.0, 19.3, -695.0), "span": 34.0, "yaw": 0.62,
			"left_lines": ["I-95 NORTH", "WASHINGTON", "LEFT 2 LANES", "V"],
			"right_lines": ["I-64 EAST", "NORFOLK", "RIGHT 2 LANES", "V"],
		},
	]
	for sp in specs:
		var center: Vector3 = sp["pos"]
		var span: float = sp["span"]
		var yaw: float = sp["yaw"]
		var basis := Basis(Vector3.UP, yaw)
		var right := basis.x
		var leg_h := 9.2
		var truss_h := 1.45
		var beam_y := center.y + leg_h - 0.6

		for side: float in [-1.0, 1.0]:
			var lp: Vector3 = center + right * (side * span * 0.5) + Vector3(0.0, leg_h * 0.5 - 1.4, 0.0)
			_push_box("gantry_leg", Transform3D(basis * Basis.from_scale(Vector3(0.48, leg_h + 1.4, 0.48)), lp), _mat_galv_steel)
			var f_pos := Vector3(lp.x, center.y - 1.2, lp.z)
			_push_box("gantry_foot", Transform3D(basis * Basis.from_scale(Vector3(1.1, 1.2, 1.1)), f_pos), _mat_concrete)

		# Open steel box truss (top & bottom chords + vertical web struts)
		var bp := Vector3(center.x, beam_y, center.z)
		_push_box("gantry_chord", Transform3D(basis * Basis.from_scale(Vector3(span + 0.8, 0.22, 0.22)), bp + Vector3(0.0, truss_h * 0.5, 0.35)), _mat_galv_steel)
		_push_box("gantry_chord", Transform3D(basis * Basis.from_scale(Vector3(span + 0.8, 0.22, 0.22)), bp + Vector3(0.0, truss_h * 0.5, -0.35)), _mat_galv_steel)
		_push_box("gantry_chord", Transform3D(basis * Basis.from_scale(Vector3(span + 0.8, 0.22, 0.22)), bp - Vector3(0.0, truss_h * 0.5, -0.35)), _mat_galv_steel)
		_push_box("gantry_chord", Transform3D(basis * Basis.from_scale(Vector3(span + 0.8, 0.22, 0.22)), bp - Vector3(0.0, truss_h * 0.5, 0.35)), _mat_galv_steel)

		var bays := maxi(int(round(span / 3.2)), 6)
		for bi in range(bays + 1):
			var bx := -span * 0.5 + span * float(bi) / float(bays)
			var sp_v := bp + right * bx
			_push_box("gantry_strut", Transform3D(basis * Basis.from_scale(Vector3(0.12, truss_h, 0.12)), sp_v + basis.z * 0.35), _mat_galv_steel)
			_push_box("gantry_strut", Transform3D(basis * Basis.from_scale(Vector3(0.12, truss_h, 0.12)), sp_v - basis.z * 0.35), _mat_galv_steel)

		# Retroreflective green highway guide sign panels with generated legible lettering
		var sign_l_pos := bp - right * (span * 0.21) + basis.z * 0.65
		var sign_r_pos := bp + right * (span * 0.21) + basis.z * 0.65
		_mount_sign_panel(sign_l_pos, basis, Vector2(span * 0.35, 2.75), sp["left_lines"])
		_mount_sign_panel(sign_r_pos, basis, Vector2(span * 0.33, 2.55), sp["right_lines"])

		_stat_gantries += 1


func _mount_sign_panel(pos: Vector3, basis: Basis, sz: Vector2, lines: Array) -> void:
	var mat_front := StandardMaterial3D.new()
	mat_front.albedo_texture = _make_sign_texture(lines)
	mat_front.roughness = 0.36
	mat_front.metallic = 0.08
	mat_front.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# A box atlas displays only a fragment of the sign on each face.
	_push_box("panel_back", Transform3D(basis.scaled_local(Vector3(sz.x,sz.y,.14)),pos-basis.z*.09),_mat_galv_steel)
	var mesh := QuadMesh.new()
	mesh.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat_front
	mi.transform = Transform3D(basis, pos)
	add_child(mi)


func _make_sign_texture(lines: Array) -> ImageTexture:
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := Color("125838")
	var white := Color("f2f4ef")
	img.fill(bg)

	# White highway retroreflective border
	var b := 10
	for x in range(w):
		for y in range(b):
			img.set_pixel(x, y, white)
			img.set_pixel(x, h - 1 - y, white)
	for y in range(h):
		for x in range(b):
			img.set_pixel(x, y, white)
			img.set_pixel(w - 1 - x, y, white)

	var line_count := maxi(lines.size(), 1)
	var step_y := int((h - 48) / float(line_count))
	for li in range(lines.size()):
		var txt := str(lines[li]).to_upper()
		var scale_px := 5 if li == 0 else 4
		var text_w := txt.length() * 6 * scale_px
		var sx := maxi(24, int((w - text_w) * 0.5))
		var sy := 28 + li * step_y
		var exit_tab := txt == "EXIT >"
		if exit_tab:
			img.fill_rect(Rect2i(b,sy-12,w-2*b,h-sy+12-b),Color("ffca43"))
		_draw_bitmap_text(img, txt, sx, sy, scale_px, Color("142026") if exit_tab else white)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _draw_bitmap_text(img: Image, text: String, sx: int, sy: int, scale_px: int, color: Color) -> void:
	const FONT := {
		"^": ["00100","01110","11111","00100","00100","00100","00100"],
		">": ["00100","00010","00001","11111","00001","00010","00100"],
		"A": ["01110","10001","10001","11111","10001","10001","10001"],
		"B": ["11110","10001","10001","11110","10001","10001","11110"],
		"C": ["01111","10000","10000","10000","10000","10000","01111"],
		"D": ["11110","10001","10001","10001","10001","10001","11110"],
		"E": ["11111","10000","10000","11110","10000","10000","11111"],
		"F": ["11111","10000","10000","11110","10000","10000","10000"],
		"G": ["01111","10000","10000","10111","10001","10001","01110"],
		"H": ["10001","10001","10001","11111","10001","10001","10001"],
		"I": ["11111","00100","00100","00100","00100","00100","11111"],
		"K": ["10001","10010","10100","11000","10100","10010","10001"],
		"L": ["10000","10000","10000","10000","10000","10000","11111"],
		"M": ["10001","11011","10101","10001","10001","10001","10001"],
		"N": ["10001","11001","10101","10011","10001","10001","10001"],
		"O": ["01110","10001","10001","10001","10001","10001","01110"],
		"P": ["11110","10001","10001","11110","10000","10000","10000"],
		"R": ["11110","10001","10001","11110","10100","10010","10001"],
		"S": ["01111","10000","10000","01110","00001","00001","11110"],
		"T": ["11111","00100","00100","00100","00100","00100","00100"],
		"U": ["10001","10001","10001","10001","10001","10001","01110"],
		"V": ["00100","00100","00100","10101","01110","00100","00000"],
		"W": ["10001","10001","10001","10001","10101","11011","10001"],
		"X": ["10001","10001","01010","00100","01010","10001","10001"],
		"Y": ["10001","10001","01010","00100","00100","00100","00100"],
		"0": ["01110","10011","10101","10101","11001","10001","01110"],
		"1": ["00100","01100","00100","00100","00100","00100","01110"],
		"4": ["00010","00110","01010","10010","11111","00010","00010"],
		"2": ["01110","10001","00001","00110","01000","10000","11111"],
		"5": ["11111","10000","11110","00001","00001","10001","01110"],
		"6": ["01110","10000","11110","10001","10001","10001","01110"],
		"7": ["11111","00001","00010","00100","01000","01000","01000"],
		"9": ["01110","10001","10001","01111","00001","00010","01100"],
		"-": ["00000","00000","00000","11111","00000","00000","00000"],
		" ": ["00000","00000","00000","00000","00000","00000","00000"],
	}
	var cx := sx
	var img_w := img.get_width()
	var img_h := img.get_height()
	for i in range(text.length()):
		var ch := text.substr(i, 1)
		if FONT.has(ch):
			var rows: Array = FONT[ch]
			for ry in range(rows.size()):
				var row_str: String = rows[ry]
				for rx in range(row_str.length()):
					if row_str.substr(rx, 1) == "1":
						for py in range(scale_px):
							for px in range(scale_px):
								var ix := cx + rx * scale_px + px
								var iy := sy + ry * scale_px + py
								if ix >= 0 and ix < img_w and iy >= 0 and iy < img_h:
									img.set_pixel(ix, iy, color)
		cx += 6 * scale_px


func _push_box(key: String, xform: Transform3D, mat: Material) -> void:
	if key == "diaphragm" or _building_ring:
		key += "_%d_%d" % [_active_tile.x, _active_tile.y]
	if not _groups.has(key):
		_groups[key] = {"mat": mat, "shape": "box", "xforms": []}
	_groups[key]["xforms"].append(xform)


func _push_cyl(key: String, xform: Transform3D, mat: Material) -> void:
	if not _groups.has(key):
		_groups[key] = {"mat": mat, "shape": "cyl", "xforms": []}
	_groups[key]["xforms"].append(xform)


func _commit_surfaces() -> void:
	_mount_surface(_st_asphalt, _mat_asphalt, "DecksAsphalt")
	_mount_surface(_st_concrete_deck, _mat_concrete, "DeckSlabsConcrete")
	_mount_surface(_st_girder_steel, _mat_girder_steel, "SteelPlateGirders")
	_mount_surface(_st_barrier, _mat_barrier, "JerseyBarriersConcrete")
	_mount_surface(_st_railing, _mat_galv_steel, "SafetyRailingsSteel")
	_mount_surface(_st_white, _mat_white, "MarkingsWhite")
	_mount_surface(_st_yellow, _mat_yellow, "MarkingsYellow")
	_mount_surface(_st_joint, _mat_joint, "ExpansionJoints")


func _mount_surface(st: SurfaceTool, mat: Material, node_name: String) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = node_name
	if node_name == "DeckSlabsConcrete":
		mi.set_meta(&"deck_slab", true)
	mi.mesh = mesh
	mi.material_override = mat
	if node_name in ["MarkingsWhite", "MarkingsYellow", "ExpansionJoints", "SafetyRailingsSteel"]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 620.0
		mi.visibility_range_end_margin = 25.0
	add_child(mi)


func _flush_multimeshes() -> void:
	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE

	var unit_cyl := CylinderMesh.new()
	unit_cyl.top_radius = 0.5
	unit_cyl.bottom_radius = 0.55
	unit_cyl.height = 1.0
	unit_cyl.radial_segments = 12

	for key in _groups.keys():
		var g: Dictionary = _groups[key]
		var xforms: Array = g["xforms"]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = unit_cyl if str(g["shape"]) == "cyl" else unit_box
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + key
		mmi.multimesh = mm
		mmi.material_override = g["mat"]
		if key.begins_with("diaphragm_"):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 480.0
			mmi.visibility_range_end_margin = 20.0
		add_child(mmi)


func _commit_collision() -> void:
	if _collision_faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "I95DeckCollision"
	body.collision_layer = 16
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_collision_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	if not _ring_walls.is_empty():
		var walls := StaticBody3D.new()
		walls.name = "RingParapets"
		walls.collision_layer = GUARDRAIL_LAYER
		walls.collision_mask = 0
		var barrier := ConcavePolygonShape3D.new()
		barrier.backface_collision = true
		barrier.set_faces(_ring_walls)
		var collision := CollisionShape3D.new()
		collision.shape = barrier
		walls.add_child(collision)
		add_child(walls)
	if not _guardrail_segments.is_empty():
		var gr_root := Node3D.new()
		gr_root.name = "I95BreakableGuardrails"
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
			g_body.set_meta(&"debris_color", Color("9d9990"))
			var g_h := float(seg["height"])
			var g_w := float(seg["width"])
			var b_h := float(seg.get("barrier_h", g_h))
			var r_h := float(seg.get("rail_h", 0.0))
			var g_mid := (a + b) * 0.5 + Vector3.UP * (g_h * 0.5)
			g_body.transform = Transform3D(Basis(side_v, up, dir), g_mid)
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(g_w, 0.35), g_h, length)
			var g_cs := CollisionShape3D.new()
			g_cs.shape = box
			g_body.add_child(g_cs)
			var vis := Node3D.new()
			vis.name = "Visual"
			batches.piece(vis, g_body.transform, _mat_barrier, Vector3(g_w, b_h, length), (b_h - g_h) * 0.5)
			if r_h > 0.01:
				for frac: float in [0.52, 1.0]:
					batches.piece(vis, g_body.transform, _mat_galv_steel, Vector3(0.08, 0.07, length), b_h + r_h * frac - g_h * 0.5)
			g_body.add_child(vis)
			gr_root.add_child(g_body)
		batches.mount(gr_root)


func _replace_preview(path: String, layer: Node3D) -> void:
	if path.get_file() in ["terrain_252_0.scn", "terrain_252_126.scn"]:
		if not layer.get_meta("freeway_cut_applied", false):
			_fit_freeway_cut(layer)
		return
	if path.contains("terrain_") and layer.has_node("Ground"):
		var ground := layer.get_node("Ground") as MeshInstance3D
		var bounds := ground.global_transform * ground.get_aabb()
		var tile := Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)
		if tile.intersects(SOUTH_CUT) or tile.intersects(WEST_CUT) or tile.intersects(GROVE_CUT) or tile.intersects(NORTH_CUT) or tile.intersects(EAST_CUT):
			_fit_freeway_cut(layer)
		return
	if path.get_file() != "station_viaducts.scn":
		return
	for node in layer.get_children():
		if not str(node.name).begins_with("I95_"):
			continue
		if node is StaticBody3D:
			node.collision_layer = 0
			node.collision_mask = 0
		elif node is MeshInstance3D:
			node.visible = false


# The two-metre terrain survey includes the Broad St bridge as solid earth,
# and a steep bank across the northbound merge. Refit only the terrain strip
# under these decks. The original baked terrain and other scenes stay intact.
## Ground-level street segments whose terrain must not be cut by the freeway fit.
## Each segment is [a: Vector2(x,z), b: Vector2(x,z), radius_m].
# Keep the two runtime freeway cuts identical to the baked terrain, even
# when the optional terrain cache is absent or invalidated.
const GROVE_CUT := Rect2(-5700,-3570,160,700)
const WEST_CUT := Rect2(-5570,-2580,1360,785)
const EAST_CUT := Rect2(-1240,-2130,940,1210)
const NORTH_CUT := Rect2(-2880,-3900,320,770)
const SOUTH_CUT := Rect2(-5220,410,5080,1470)
const CUT_BOUNDS := Rect2(-730, -757, 95, 287)
const GUARD_PATH := "res://data/i95_ground_streets.json"

func index_ground_protection(segments: Array) -> void:
	for segment in segments:
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		var reach := float(segment[2])
		var x0 := floori((minf(a.x,b.x)-reach)/32.0)
		var x1 := floori((maxf(a.x,b.x)+reach)/32.0)
		var z0 := floori((minf(a.y,b.y)-reach)/32.0)
		var z1 := floori((maxf(a.y,b.y)+reach)/32.0)
		for x in range(x0,x1+1):
			for z in range(z0,z1+1):
				var key := Vector2i(x,z)
				if not _protect_cells.has(key):
					_protect_cells[key] = []
				_protect_cells[key].append(segment)


func _fit_freeway_cut(layer: Node3D) -> void:
	if layer.get_meta("freeway_cut_applied", false):
		return
	if _protect_cells.is_empty() and FileAccess.file_exists(GUARD_PATH):
		var segments := []
		for row in JSON.parse_string(FileAccess.get_file_as_string(GUARD_PATH)):
			segments.append([Vector2(row[0], row[1]), Vector2(row[2], row[3]), row[4]])
		index_ground_protection(segments)
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	var body := layer.get_node_or_null("TerrainCollision") as StaticBody3D
	if ground == null or body == null or body.get_child_count() == 0:
		return
	var _probe_t := Time.get_ticks_usec()
	# Most terrain tiles that touch a cut rectangle contain no indexed freeway
	# road bucket at all. Reject them from the tile bounds and bucket coverage
	# before scanning every vertex (the old loop cost 15-100 ms for no change).
	var tile_box: AABB = ground.global_transform * ground.get_aabb()
	var tile_rect := Rect2(tile_box.position.x, tile_box.position.z, tile_box.size.x, tile_box.size.z)
	if not (tile_rect.intersects(SOUTH_CUT, true) or tile_rect.intersects(WEST_CUT, true)
			or tile_rect.intersects(GROVE_CUT, true) or tile_rect.intersects(NORTH_CUT, true)
			or tile_rect.intersects(EAST_CUT, true) or tile_rect.intersects(Rect2(-683, -757, 48, 46), true)
			or tile_rect.intersects(Rect2(-730, -552, 68, 82), true)):
		return
	var has_road_bucket := false
	for bx in range(floori(tile_rect.position.x / 32.0), floori(tile_rect.end.x / 32.0) + 1):
		for bz in range(floori(tile_rect.position.y / 32.0), floori(tile_rect.end.y / 32.0) + 1):
			if _road_cells.has(Vector2i(bx, bz)):
				has_road_bucket = true
				break
		if has_road_bucket:
			break
	if not has_road_bucket:
		if HitchProbe.enabled:
			HitchProbe.note("i95.fit_unchanged", 1)
		return
	var shape := body.get_child(0) as CollisionShape3D
	var mesh := ground.mesh
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var xf := ground.global_transform
	var identity_xf := xf.is_equal_approx(Transform3D.IDENTITY)
	var inverse_xf := xf.affine_inverse()
	var changed := 0
	for i in vertices.size():
		var p := vertices[i] if identity_xf else xf * vertices[i]
		var at := Vector2(p.x,p.z)
		var broad := Rect2(-683,-757,48,46).has_point(at)
		var south := SOUTH_CUT.has_point(at) or WEST_CUT.has_point(at) or GROVE_CUT.has_point(at) or NORTH_CUT.has_point(at) or EAST_CUT.has_point(at)
		if not south and not broad and not Rect2(-730,-552,68,82).has_point(at):
			continue
		var key := Vector2i(floori(p.x/32),floori(p.z/32))
		if not _road_cells.has(key):
			continue
		var on_street := false
		for segment in _protect_cells.get(key,[]):
			var sa: Vector2 = segment[0]
			var sb: Vector2 = segment[1]
			var sab := sb-sa
			var st := clampf((at-sa).dot(sab)/maxf(.00001,sab.length_squared()),0,1)
			if at.distance_to(sa+sab*st) <= float(segment[2]):
				on_street = true
				break
		if on_street:
			continue
		var ceiling := INF
		var fill := p.y
		var mainline := false
		for segment in _road_cells.get(key,[]):
			if south:
				if segment[0] > -64000 and segment[0] not in [31839711,601102866,601102862,601102863,45103253,45103262,45103264,38335240,38335244,1042229492,1494289339,123061026,123061030,253547090,90276740,90276702,600023669,601107592,1539455038,1539455039,1539455040,1539455041,102209726,500733483,500733484]:
					continue
			elif segment[0] not in [572934557,1539455043,1539455044,601107603,601103323,601107599,175298408,45088311]:
				continue
			var a: Vector3 = segment[1]
			var b: Vector3 = segment[2]
			var ab := Vector2(b.x-a.x,b.z-a.z)
			var t := clampf(Vector2(p.x-a.x,p.z-a.z).dot(ab)/maxf(.00001,ab.length_squared()),0,1)
			var near := a.lerp(b,t)
			var lateral := at.distance_to(Vector2(near.x,near.z))
			var edge := float(segment[3])+1.6
			if lateral <= edge+3.0:
				# Taper low fills only under the two through carriageways.
				# A lower ramp or connector always takes priority.
				var id := int(segment[0])
				if (id >= -64028 and id <= -64015) or (id >= -64071 and id <= -64061):
					if near.y-p.y < 10.5 and near.x < -150 and near.x > -5200:
						mainline = true
						fill = maxf(fill,near.y-.36-maxf(lateral-edge+1.0,0.0)*2.5)
				ceiling = minf(ceiling,near.y-.28+maxf(0,lateral-edge)*2.0)
		if not mainline or _south_span(at.x):
			fill = p.y
		var target := minf(ceiling,fill)
		if absf(target-p.y) > .001:
			p.y = target
			vertices[i] = p if identity_xf else inverse_xf * p
			changed += 1
	_probe_t = HitchProbe.mark("i95.fit_verts", _probe_t)
	if HitchProbe.enabled:
		HitchProbe.note("i95.fit_changed" if changed > 0 else "i95.fit_unchanged", 1)
	if changed == 0:
		return
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var updated := ArrayMesh.new()
	updated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	updated.surface_set_material(0,mesh.surface_get_material(0))
	ground.mesh = updated
	_probe_t = HitchProbe.mark("i95.fit_mesh", _probe_t)
	shape.shape = updated.create_trimesh_shape()
	HitchProbe.mark("i95.fit_shape", _probe_t)
