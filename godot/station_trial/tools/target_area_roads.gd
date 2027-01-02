extends Node3D
## Metro extensions share road support with the original streamed Free Drive streets.
const NETWORK := preload("res://tools/metro_network.gd")
var street_cells := {}

var _grain: Texture2D
var _asphalt_shader := Shader.new()
var _mat_asphalt: Material
var _mat_sidewalk: Material
var _mat_concrete: Material
var _mat_yellow: Material
var _mat_white: Material

var _st_asphalt: SurfaceTool
var _st_sidewalk: SurfaceTool
var _st_bridge: SurfaceTool
var _st_yellow: SurfaceTool
var _st_white: SurfaceTool

var _pier_xforms: Array[Transform3D] = []
var _walk_faces := PackedVector3Array()
var _collision_faces := PackedVector3Array()

var _stat_ways := 0
var _stat_segs := 0
var _stat_bridges := 0
var _stat_piers := 0


func _ready() -> void:
	NETWORK.load_network()
	_init_materials()
	_st_asphalt = _new_st()
	_st_sidewalk = _new_st()
	_st_bridge = _new_st()
	_st_yellow = _new_st()
	_st_white = _new_st()

	# Ways already built by the streamed street cook must not be built twice:
	# two road meshes at slightly different heights make lips and bumps.
	var cooked := {}
	var owner_node := get_parent()
	if owner_node != null and owner_node.has_meta("cooked_street_ways"):
		for way_id in owner_node.get_meta("cooked_street_ways"):
			cooked[int(way_id)] = true
	for w in NETWORK.ways:
		_index_street(w)
		# Infill contains only missing segments, including clipped way ends.
		if not w.get("infill",false) and (NETWORK.by_id.has(int(w.id)) or cooked.has(int(w.id))):
			continue
		_build_way(w)

	_mount(_st_asphalt, _mat_asphalt, "TargetRoadsAsphalt")
	_mount(_st_sidewalk, _mat_sidewalk, "TargetRoadsSidewalks")
	_mount(_st_bridge, _mat_concrete, "TargetRoadsBridges")
	_mount(_st_yellow, _mat_yellow, "TargetRoadsYellow")
	_mount(_st_white, _mat_white, "TargetRoadsWhite")
	_flush_piers()
	_commit_collision()

	print("TARGET_AREA_ROADS_BUILT ways=%d segs=%d bridges=%d piers=%d" % [
		_stat_ways, _stat_segs, _stat_bridges, _stat_piers
	])


func _init_materials() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.25
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var img := noise.get_seamless_image(128, 128)
	img.generate_mipmaps()
	_grain = ImageTexture.create_from_image(img)

	_asphalt_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 base_color : source_color;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(grain, wpos.xz * 0.08).r;
	float f = texture(grain, wpos.xz * 0.65).r;
	ALBEDO = base_color.rgb * (0.86 + n * 0.18 + (f - 0.5) * 0.16);
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
}
"""
	var ma := ShaderMaterial.new()
	ma.shader = _asphalt_shader
	ma.set_shader_parameter("grain", _grain)
	ma.set_shader_parameter("base_color", Color("3b3c3f"))
	_mat_asphalt = ma

	var ms := StandardMaterial3D.new()
	ms.albedo_color = Color("99968e")
	ms.roughness = 0.90
	_mat_sidewalk = ms

	var mc := StandardMaterial3D.new()
	mc.albedo_color = Color("7f7d76")
	mc.roughness = 0.92
	_mat_concrete = mc

	var my := StandardMaterial3D.new()
	my.albedo_color = Color("d8a62a")
	my.roughness = 0.72
	_mat_yellow = my

	var mw := StandardMaterial3D.new()
	mw.albedo_color = Color("dfdfda")
	mw.roughness = 0.74
	_mat_white = mw


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _width_for(hw: String, lanes: int) -> float:
	match hw:
		"motorway":
			return maxf(float(lanes) * 3.6 + 1.6, 10.5)
		"trunk", "primary":
			return maxf(float(lanes) * 3.4, 9.6)
		"secondary":
			return maxf(float(lanes) * 3.2, 8.6)
		"tertiary":
			return 7.6
		"motorway_link", "primary_link", "tertiary_link":
			return 5.4
		_:
			return 6.8


func _build_way(w: Dictionary) -> void:
	var hw: String = str(w.get("hw", "residential"))
	var is_br: bool = bool(w.get("br", false))
	var lanes: int = int(w.get("ln", 2))
	var raw_pts: Array = w.get("pts", [])
	if raw_pts.size() < 2:
		return

	var rw := 3.8 if hw == "service" else _width_for(hw, lanes)
	var half_w := rw * 0.5
	var is_arterial := hw in ["motorway", "trunk", "primary", "secondary", "tertiary"]
	var has_sidewalk := hw in ["primary", "secondary", "tertiary", "residential"]
	var sw_w := 1.6
	

	var dist_acc := 0.0
	var next_pier_d := 22.0
	var built_any := false

	for i in range(raw_pts.size() - 1):
		var pa: Array = raw_pts[i]
		var pb: Array = raw_pts[i + 1]
		var ax := float(pa[0]); var ay := float(pa[1]); var az := float(pa[2])
		var bx := float(pb[0]); var by := float(pb[1]); var bz := float(pb[2])
		var mx := (ax + bx) * 0.5
		var mz := (az + bz) * 0.5

		var seg_d := Vector2(bx - ax, bz - az).length()
		if seg_d < 0.01:
			continue

		var dir := Vector3(bx - ax, 0.0, bz - az).normalized()
		var right := Vector3(-dir.z, 0.0, dir.x)
		var a := Vector3(ax, ay, az)
		var b := Vector3(bx, by, bz)

		# Fill the outside of bends and support both axles at terminal nodes.
		if i == 0:
			a -= dir * NETWORK.extension(a)
		if i == raw_pts.size() - 2:
			b += dir * NETWORK.extension(b)
		var start := right * half_w
		var end := start
		if i > 0:
			start = _join(raw_pts[i-1], pa, pb, half_w)
		if i + 2 < raw_pts.size():
			end = _join(pa, pb, raw_pts[i+2], half_w)
		var al := a - start
		var ar := a + start
		var bl := b - end
		var br := b + end

		_add_quad(_st_asphalt, al, ar, br, bl, Vector3.UP)
		_collision_faces.append(al); _collision_faces.append(br); _collision_faces.append(ar)
		_collision_faces.append(al); _collision_faces.append(bl); _collision_faces.append(br)

		# Sidewalks on urban streets outside base scene
		if has_sidewalk and not is_br:
			if int(w.id) == 6032732:
				# North 33rd, south of E Broad. Taper to existing junctions.
				var ha := 0.0 if i == 0 else 0.14
				var hb := 0.0 if i == raw_pts.size()-2 else 0.14
				_walk_strip(ar, br, start / half_w, end / half_w, ha, hb, sw_w)
				_walk_strip(bl, al, -end / half_w, -start / half_w, hb, ha, sw_w)
			else:
				var sw_lift := Vector3(0.0, 0.14, 0.0)
				_add_quad(_st_sidewalk, ar + sw_lift, ar + right * sw_w + sw_lift, br + right * sw_w + sw_lift, br + sw_lift, Vector3.UP)
				_add_quad(_st_sidewalk, al - right * sw_w + sw_lift, al + sw_lift, bl + sw_lift, bl - right * sw_w + sw_lift, Vector3.UP)

		# Markings on arterials & highways
		if is_arterial:
			var sy := Vector3(0.0, 0.035, 0.0)
			_add_stripe(_st_yellow, a + sy, b + sy, right, 0.16)
			_add_stripe(_st_white, a + right * (half_w - 0.35) + sy, b + right * (half_w - 0.35) + sy, right, 0.14)
			_add_stripe(_st_white, a - right * (half_w - 0.35) + sy, b - right * (half_w - 0.35) + sy, right, 0.14)

		# Bridge deck fascia + soffit + piers
		if is_br:
			var drop := Vector3(0.0, 1.35, 0.0)
			_add_quad(_st_bridge, al, bl, bl - drop, al - drop, -right)
			_add_quad(_st_bridge, br, ar, ar - drop, br - drop, right)
			_add_quad(_st_bridge, al - drop, bl - drop, br - drop, ar - drop, Vector3.DOWN)
			dist_acc += seg_d
			# Lee Bridge has paired piers flanking the suspended trail.
			if dist_acc >= next_pier_d and str(w.get("name","")) != "Robert E. Lee Memorial Bridge":
				next_pier_d += 28.0
				var gy := (ay + by) * 0.5
				if w.has("bed"):
					gy = (w.bed[i]+w.bed[i+1])*.5
					if mx < -400 or mx > -30:
						continue
				var top_y := (a.y + b.y) * 0.5 - 1.35
				var ph := maxf(top_y - (gy - 2.0), 1.0)
				var basis := Basis(right, Vector3.UP, -dir).orthonormalized()
				var pc := Vector3(mx, (top_y + gy - 2.0) * 0.5, mz)
				_pier_xforms.append(Transform3D(basis * Basis.from_scale(Vector3(maxf(rw * 0.72, 2.0), ph, 1.4)), pc))
				_stat_piers += 1

		_stat_segs += 1
		built_any = true

	if built_any:
		_stat_ways += 1
		if is_br:
			_stat_bridges += 1


# Use the road miter at each end so consecutive slabs share their edges.
# The sloped curb and verge share vertices with the actual contact triangles.
func _walk_strip(a: Vector3, b: Vector3, na: Vector3, nb: Vector3,
		ha: float, hb: float, width: float) -> void:
	var left := a
	var right := b
	for profile: Vector2 in [Vector2(0.32, 1.0), Vector2(width, 1.0), Vector2(width + 1.45, -3.2)]:
		var outer_a := a + na * profile.x + Vector3.UP * ha * profile.y
		var outer_b := b + nb * profile.x + Vector3.UP * hb * profile.y
		var normal := (outer_b - left).cross(outer_a - left).normalized()
		_add_quad(_st_sidewalk, left, outer_a, outer_b, right, normal)
		_walk_faces.append_array(PackedVector3Array([left, outer_b, outer_a, left, right, outer_b]))
		left = outer_a
		right = outer_b


func _add_stripe(st: SurfaceTool, a: Vector3, b: Vector3, right: Vector3, w: float) -> void:
	var hw := w * 0.5
	_add_quad(st, a - right * hw, a + right * hw, b + right * hw, b - right * hw, Vector3.UP)


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(c)
	st.set_normal(n); st.add_vertex(b)
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(d)
	st.set_normal(n); st.add_vertex(c)


func _mount(st: SurfaceTool, mat: Material, nm: String) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _flush_piers() -> void:
	if _pier_xforms.is_empty():
		return
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = _pier_xforms.size()
	for i in range(_pier_xforms.size()):
		mm.set_instance_transform(i, _pier_xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MM_TargetBridgePiers"
	mmi.multimesh = mm
	mmi.material_override = _mat_concrete
	add_child(mmi)


func _commit_collision() -> void:
	_mount_contacts(_collision_faces, 16, "TargetAreaRoadsCollision")
	_mount_contacts(_walk_faces, 8, "TargetWalkCollision")


func _mount_contacts(faces: PackedVector3Array, layer: int, label: String) -> void:
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = label
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


func _join(a: Array, b: Array, c: Array, radius: float) -> Vector3:
	var left := Vector3(a[2]-b[2], 0, b[0]-a[0]).normalized()
	var right := Vector3(b[2]-c[2], 0, c[0]-b[0]).normalized()
	var normal := (left+right).normalized()
	return normal * radius / maxf(0.55,normal.dot(right))


func _index_street(w: Dictionary) -> void:
	for i in range(1,w.pts.size()):
		var a := Vector3(w.pts[i-1][0],w.pts[i-1][1],w.pts[i-1][2])
		var b := Vector3(w.pts[i][0],w.pts[i][1],w.pts[i][2])
		var lo := Vector3i(((a.min(b)-Vector3.ONE*12)/64).floor())
		var hi := Vector3i(((a.max(b)+Vector3.ONE*12)/64).floor())
		for x in range(lo.x,hi.x+1):
			for z in range(lo.z,hi.z+1):
				var key := Vector2i(x,z)
				if not street_cells.has(key):
					street_cells[key] = []
				street_cells[key].append([a,b,w.name if w.name else "Richmond"])


func nearest_street(at: Vector3, distance: float, fallback: String) -> String:
	var key := Vector2i(floori(at.x/64),floori(at.z/64))
	var best := minf(distance,12.0)
	var label := fallback if distance < 12.0 else "Richmond"
	for edge in street_cells.get(key,[]):
		var gap := at.distance_to(Geometry3D.get_closest_point_to_segment(at,edge[0],edge[1]))
		if gap < best:
			best = gap
			label = edge[2]
	return label
