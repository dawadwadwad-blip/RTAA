extends Node3D
## Cooked Richmond Free Drive overlay. GIS provides the centerline and grade.
## Details are modeled interpretations of 3614ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Å“3618 and 3647, not survey data.
const WALK_LAYER := 1
const SIDEWALK_LAYER := 8
const PATH_WIDTH := 2.4
const STAIR_WIDTH := 2.5
const MAX_RISER_M := 0.175
const SURFACE_OFFSET_M := 0.16
const STAIR_LIFT_M := 0.62
const UP := Vector3.UP
const ROUTE := "../../data/jefferson_park_stairs_route.json"
var grain: Texture2D
var stone_shader := Shader.new()
var _mat_concrete_a: Material
var _mat_concrete_b: Material
var _mat_nosing: Material
var _mat_sidewalk: Material
var _mat_iron_black: Material
var masonry: Material
var cap: Material
var green: Material
var glass: Material
var seam: Material
var bark: Material
var groups := {}

func _ready() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join(ROUTE).simplify_path()
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.source_manifest_sha256 != get_parent().get_meta("source_manifest_sha256"):
		push_error("Jefferson Park requires the matching cooked route and manifest")
		return
	_materials()
	_build_slice(data)
	_winter_edge()
	_flush()
	var stream = get_parent().get_node("GISLayers")
	stream.cell_ready.connect(_dress)
	for key in stream.loaded_paths():
		_dress(key,stream.resident_layer(key))

func _materials() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.33
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var img := noise.get_seamless_image(512,512)
	img.generate_mipmaps()
	grain = ImageTexture.create_from_image(img)
	stone_shader.code = """
shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color;
uniform float grit;
uniform float metal;
varying vec3 pos;
varying vec3 axis;
void vertex(){
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	axis = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment(){
	vec2 p = abs(axis.y) > 0.65 ? pos.xz : vec2(pos.x+pos.z, pos.y);
	float large = texture(grain,p*0.046).r;
	float aggregate = texture(grain,p*0.72).r;
	float dirt = texture(grain,p*0.012).r;
	float fleck = smoothstep(0.65,0.91,aggregate);
	float patina = smoothstep(0.27,0.65,large*0.55+dirt*0.45);
	ALBEDO = tint.rgb * (0.88+patina*0.12+grit*0.29*(aggregate-0.47)) + vec3(0.029*fleck*grit);
	ROUGHNESS = 0.89 - metal*0.52;
	METALLIC = metal;
}
"""
	_mat_concrete_a = _finish("635f58")
	_mat_concrete_b = _finish("595750")
	_mat_nosing = _finish("767068",1.35)
	_mat_sidewalk = _finish("605b52")
	masonry = _finish("6a5849",1.28)
	cap = _finish("827566",1.18)
	_mat_iron_black = _finish("242628",0.16,0.55)
	seam = _finish("302d27",0.4)
	green = _finish("125649",0.12,0.28)
	bark = _finish("413932",0.46)
	glass = StandardMaterial3D.new()
	glass.albedo_color = Color("c3d3ce")
	glass.roughness = 0.32

func _finish(tint: String, grit := 1.0, metal := 0.0) -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = stone_shader
	mat.set_shader_parameter("grain",grain)
	mat.set_shader_parameter("tint",Color(tint))
	mat.set_shader_parameter("grit",grit)
	mat.set_shader_parameter("metal",metal)
	return mat

func _dress(key: String, layer: Node3D) -> void:
	if not (key.ends_with("terrain_630_126.scn") or key.ends_with("terrain_504_126.scn")):
		return
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if not ground or ground.has_node("ParkGrass"):
		return
	# Reuse the resident surface exactly. The feathered pass only draws on
	# the park slope. No terrain collision, height data or source tile changes.
	var cover := MeshInstance3D.new()
	cover.name = "ParkGrass"
	var arrays := ground.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var local_indices := PackedInt32Array()
	for i in range(0,indices.size(),3):
		var v := ground.to_global(points[indices[i]])
		var xz := Vector2(v.x,v.z)
		if ((xz-Vector2(-80,-495))/Vector2(35,47)).length_squared() > 1.0 and ((xz-Vector2(-110,-474))/Vector2(43,25)).length_squared() > 1.0:
			continue
		local_indices.append(indices[i])
		local_indices.append(indices[i+1])
		local_indices.append(indices[i+2])
	if local_indices.is_empty():
		cover.free()
		return
	arrays[Mesh.ARRAY_INDEX] = local_indices
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	cover.mesh = patch
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type spatial;
render_mode depth_draw_never;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec2 p;
void vertex(){p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;}
void fragment(){
	float d=length((p-vec2(-80.,-495.))/vec2(31.,43.));
	float b=length((p-vec2(-110.,-474.))/vec2(39.,21.));
	float edge=min(d,b);
	if(edge>1.) discard;
	float a=texture(grain,p*0.013).r;
	float m=texture(grain,p*0.092).r;
	float n=texture(grain,p*0.73).r;
	float t=smoothstep(0.29,0.69,a*0.52+m*0.29+n*0.19);
	// Compatibility shades in sRGB. Match the surrounding sunlit lawn.
	vec3 lawn=mix(vec3(.52,.46,.32),vec3(.32,.43,.21),t)*(.69+m*.38+n*.24);
	ALBEDO=OUTPUT_IS_SRGB ? lawn : pow(lawn,vec3(2.2));
	ROUGHNESS=1.;
	ALPHA=1.-smoothstep(0.84,1.,edge);
}
"""
	mat.set_shader_parameter("grain",grain)
	cover.material_override = mat
	ground.add_child(cover)

# Shared batches retain round silhouettes without a separate draw per post or stone.
func _piece(mesh: Mesh, xform: Transform3D, mat: Material) -> void:
	if not groups.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		groups[mat] = st
	groups[mat].append_from(mesh,0,xform)

func _flush() -> void:
	for mat in groups:
		var node := MeshInstance3D.new()
		node.mesh = groups[mat].commit()
		node.material_override = mat
		node.visibility_range_end = 90.0 if mat == bark else 110.0
		if mat == bark:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	groups.clear()

func _box(p: Vector3, size: Vector3, mat: Material, basis := Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_piece(mesh,Transform3D(basis,p),mat)

func _pipe(a: Vector3, b: Vector3, r: float, mat: Material, end := -1.0, sides := 12) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = sides
	mesh.rings = 1
	mesh.height = a.distance_to(b)
	mesh.bottom_radius = r
	mesh.top_radius = r if end < 0 else end
	_piece(mesh,Transform3D(Basis(Quaternion(UP,a.direction_to(b))),(a+b)*0.5),mat)

func _solid(p: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = WALK_LAYER
	sb.collision_mask = 0
	sb.transform = Transform3D(basis,p)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	sb.add_child(col)
	add_child(sb)

func _rail(a: Vector3, b: Vector3) -> void:
	var axis := a.direction_to(b)
	var flat := axis.slide(UP).normalized()
	var count := maxi(2,ceili(a.distance_to(b)/1.95)+1)
	for i in count:
		var p := a.lerp(b,float(i)/(count-1))
		_pipe(p+UP*0.075,p+UP*0.99,0.025,_mat_iron_black)
		_pipe(p+UP*0.107,p+UP*0.144,0.061,_mat_iron_black,0.038)
		_pipe(p+UP*0.93,p+UP*1.025,0.04,_mat_iron_black)
		_pipe(p+UP*0.985-axis*0.065,p+UP*0.985+axis*0.065,0.038,_mat_iron_black)
	_pipe(a+UP*0.985,b+UP*0.985,0.03,_mat_iron_black)
	for sign_value in [-1.0,1.0]:
		var p := (a if sign_value < 0 else b)+UP*0.985
		var q: Vector3 = p+flat*(0.23*sign_value)
		_pipe(p,q,0.03,_mat_iron_black)
		for i in 5:
			var t := (i+1)*PI/10.0
			var tip: Vector3 = q+flat*(0.07*sign_value*sin(t))-UP*0.07*(1-cos(t))
			var prev: Vector3 = q+flat*(0.07*sign_value*sin(t-PI/10.0))-UP*0.07*(1-cos(t-PI/10.0))
			_pipe(prev,tip,0.031,_mat_iron_black)
		_pipe(q+flat*(0.07*sign_value)-UP*0.07,q+flat*(0.07*sign_value)-UP*0.135,0.03,_mat_iron_black,0.021)


func _vec3(arr: Array) -> Vector3:
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


func _slice_north_branch(pts: Array) -> Array:
	var out: Array = []
	var junc := Vector2(-82.71, -471.764)
	for p_var in pts:
		var p := _vec3(p_var)
		out.append(p)
		if Vector2(p.x, p.z).distance_to(junc) < 0.75:
			break
	if out.size() < 2:
		return [_vec3(pts[0]), Vector3(-82.71, 40.209, -471.764)]
	return out


func _build_slice(data: Dictionary) -> void:
	# Endpoint heights are shared by the slabs and flight ramps. Leave a level
	# turn at each change of bearing instead of stacking ramps across the treads.
	var ways: Array = data.ways
	var mid := _vec3(data.middle_landing_xyz)
	var street := _vec3(data.bottom_sidewalk_xyz)
	var upper := _vec3(data.upper_overlook_xyz)
	var lift := Vector3.UP * (STAIR_LIFT_M - SURFACE_OFFSET_M)
	var path := _slice_north_branch(ways[7].points_xyz)
	path.insert(4, Vector3(-82.0,42.59,-504.0))
	path[5] = Vector3(-85.55,41.99,-498.2)
	path.insert(6,Vector3(-84.6,41.71,-492.5))
	path[3].y += 0.10
	path[2].y += 0.12
	path[1] = upper.lerp(path[2], 0.61)
	path[1].y = upper.y
	_build_footway(365615594, path)
	_build_overlook_pad(upper, 3.8, SURFACE_OFFSET_M)

	_build_overlook_pad(path.back(), 1.5, SURFACE_OFFSET_M)
	# The cross slope rises into the outer tread at the first and last flights.
	# Keep the landing and sidewalk fixed and carry the clearance into the approaches.
	var extra := Vector3.UP * 0.48
	var knee := _vec3(ways[5].points_xyz[0])
	_build_overlook_pad(knee+extra, 1.05, STAIR_LIFT_M)
	_build_middle_landing_wall_and_lamp(mid)
	for i in [1,3,4,5]:
		var a := _vec3(ways[i].points_xyz[0])
		var b := _vec3(ways[i].points_xyz[1])
		var axis := (b-a).slide(Vector3.UP).normalized()
		if i == 5 or i == 1:
			a += extra
			b += extra
		if i == 4:
			b += extra
		if i == 3:
			b -= axis * 2.22
		if i == 4:
			a += axis * 2.22
			b -= axis * 1.04
		if i == 5:
			a += axis * 0.7
		_build_stair_flight(int(ways[i].osm_id), [a,b], STAIR_LIFT_M)
	var bend: Array = []
	for p in ways[2].points_xyz:
		bend.append(_vec3(p) + lift)
	bend[0] += extra
	var corner: Vector3 = bend[1]
	var enter := corner.move_toward(bend[0], 2.4)
	var leave := corner.move_toward(bend[2], 2.4)
	var curve := [bend[0], enter]
	for i in range(1, 6):
		var t := float(i) / 6.0
		curve.append(enter.bezier_interpolate(enter.lerp(corner,0.67),leave.lerp(corner,0.67),leave,t))
	curve.append_array([leave,bend[2]])
	_build_footway(365615589, curve)

	_build_footway(365615593, [_vec3(ways[6].points_xyz[0])+lift+extra,path.back()])
	_build_footway(365615587, [street - Vector3.UP*SURFACE_OFFSET_M, _vec3(ways[1].points_xyz[0])+lift+extra])


func _basis_along(a: Vector3, b: Vector3) -> Basis:
	var fwd := (b - a).normalized()
	if absf(fwd.dot(Vector3.UP)) > 0.99:
		return Basis.IDENTITY
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	return Basis(right, up, -fwd)


func _build_footway(wid: int, pts: Array) -> void:
	var grp := Node3D.new()
	grp.name = "Footway_" + str(wid)
	add_child(grp)
	var thickness := 1.65
	var width := 3.2 if wid == 365615587 else PATH_WIDTH
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i] + Vector3(0.0, SURFACE_OFFSET_M, 0.0)
		var b: Vector3 = pts[i + 1] + Vector3(0.0, SURFACE_OFFSET_M, 0.0)
		var seg := b - a
		var seg_len := seg.length()
		if seg_len < 0.05:
			continue
		var basis := _basis_along(a, b)
		if i > 0:
			var incoming := _basis_along(pts[i-1], pts[i])
			var fan := ImmediateMesh.new()
			fan.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat_sidewalk)
			for sign_value in [-1.0, 1.0]:
				var p := incoming.x * (width * 0.5 * float(sign_value))
				var q := basis.x * (width * 0.5 * float(sign_value))
				fan.surface_set_normal(Vector3.UP)
				fan.surface_add_vertex(a)
				fan.surface_add_vertex(a + (q if p.cross(q).y > 0 else p))
				fan.surface_add_vertex(a + (p if p.cross(q).y > 0 else q))
			fan.surface_end()
			var infill := MeshInstance3D.new()
			infill.mesh = fan
			grp.add_child(infill)
		# Shallow transverse joints keep the long poured sections legible.
		var panels := maxi(1, roundi(seg_len / 2.0))
		for n in range(1, panels):
			_box(a.lerp(b, float(n)/panels), Vector3(width-0.02, 0.005, 0.018), seam, basis)
		if wid == 365615594 and i in [4,5]:
			for side in [-1.0,1.0]:
				var edge: Vector3 = basis.x*side*1.18
				_rail(a+edge,b+edge)
				_box((a+b)*0.5+edge-UP*0.25,Vector3(0.14,0.76,seg_len),_mat_concrete_b,basis)
				_solid((a+b)*0.5+edge+UP*0.44,Vector3(0.09,0.9,seg_len),basis)
		if wid == 365615589:
			_box((a+b)*0.5+basis.x*1.18-UP*0.32,Vector3(0.15,0.79,seg_len+0.08),_mat_concrete_b,basis)
		var mid := (a + b) * 0.5 - basis.y * (thickness * 0.5)
		_walk_surface(grp,a,b,width)
		var slab := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = Vector3(width, thickness, seg_len + 0.12)
		slab.mesh = shape
		slab.material_override = _mat_sidewalk
		slab.transform = Transform3D(basis,mid)
		grp.add_child(slab)


func _build_stair_flight(wid: int, pts: Array, lift_m: float) -> void:
	var grp := Node3D.new()
	grp.name = "Stairs_" + str(wid)
	add_child(grp)
	var a: Vector3 = pts[0] + Vector3(0.0, lift_m, 0.0)
	var b: Vector3 = pts[pts.size() - 1] + Vector3(0.0, lift_m, 0.0)
	if a.y > b.y:
		var tmp := a
		a = b
		b = tmp

	var horiz := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var run_len := horiz.length()
	var rise := b.y - a.y
	if run_len < 0.2 or rise < 0.1:
		_build_footway(wid, pts)
		return

	var fwd_h := horiz.normalized()
	var right := fwd_h.cross(Vector3.UP).normalized()
	var h_basis := Basis(right, Vector3.UP, -fwd_h)

	var step_count := maxi(2, int(ceil(rise / MAX_RISER_M)))
	var riser := rise / float(step_count)
	var tread := run_len / float(step_count)

	var tread_mm := BoxMesh.new()
	tread_mm.size = Vector3(STAIR_WIDTH, riser + 2.35, tread + 0.06)
	var nose_mm := BoxMesh.new()
	nose_mm.size = Vector3(STAIR_WIDTH + 0.02, 0.032, 0.055)
	var even_count := (step_count + 1) / 2
	var odd_count := step_count / 2
	var even_mm := MultiMesh.new()
	even_mm.transform_format = MultiMesh.TRANSFORM_3D
	even_mm.mesh = tread_mm
	even_mm.instance_count = even_count
	var odd_mm := MultiMesh.new()
	odd_mm.transform_format = MultiMesh.TRANSFORM_3D
	odd_mm.mesh = tread_mm
	odd_mm.instance_count = odd_count
	var nose_mm_inst := MultiMesh.new()
	nose_mm_inst.transform_format = MultiMesh.TRANSFORM_3D
	nose_mm_inst.mesh = nose_mm
	nose_mm_inst.instance_count = step_count

	var e_idx := 0
	var o_idx := 0
	for i in range(step_count):
		var top_y := a.y + riser * float(i + 1)
		var center_xz := Vector3(a.x, 0.0, a.z) + fwd_h * (tread * (float(i) + 0.5))
		var pos := Vector3(center_xz.x, top_y - tread_mm.size.y * 0.5, center_xz.z)
		if i % 2 == 0:
			even_mm.set_instance_transform(e_idx, Transform3D(h_basis, pos))
			e_idx += 1
		else:
			odd_mm.set_instance_transform(o_idx, Transform3D(h_basis, pos))
			o_idx += 1
		nose_mm_inst.set_instance_transform(i, Transform3D(h_basis, Vector3(center_xz.x, top_y - 0.016, center_xz.z) - fwd_h * (tread * 0.5 - 0.01)))

	var even_mmi := MultiMeshInstance3D.new()
	even_mmi.name = "StepsEven"
	even_mmi.multimesh = even_mm
	even_mmi.material_override = _mat_concrete_a
	grp.add_child(even_mmi)

	if odd_count > 0:
		var odd_mmi := MultiMeshInstance3D.new()
		odd_mmi.name = "StepsOdd"
		odd_mmi.multimesh = odd_mm
		odd_mmi.material_override = _mat_concrete_b
		grp.add_child(odd_mmi)

	var nose_mmi := MultiMeshInstance3D.new()
	nose_mmi.name = "StepNosings"
	nose_mmi.multimesh = nose_mm_inst
	nose_mmi.material_override = _mat_nosing
	grp.add_child(nose_mmi)

	var slope_len := (b - a).length()
	var s_basis := _basis_along(a, b)
	for side in [-1.0, 1.0]:
		var c_mid := (a+b)*0.5 + right*(float(side)*(STAIR_WIDTH*0.5+0.08)) - UP*1.10
		_box(c_mid, Vector3(0.16,2.42,slope_len+0.34),_mat_concrete_b,s_basis)

	_walk_surface(grp, a, b, STAIR_WIDTH)



	for side in [-1.0,1.0]:
		var offset: Vector3 = right*side*1.31
		_rail(a+offset,b+offset)
		_solid((a+b)*0.5+offset+UP*0.42,Vector3(0.08,0.94,slope_len),s_basis)
	if wid == 365615588:
		_cedar(a,fwd_h,right,h_basis)


func _walk_surface(parent: Node3D, a: Vector3, b: Vector3, width: float) -> void:
	# Adjacent slopes share a height. Only collide with the top face, so
	# the capsule cannot catch the end of the next slab below its feet.
	var r := (b-a).cross(Vector3.UP).normalized() * (width * 0.5)
	var sh := ConcavePolygonShape3D.new()
	sh.set_faces(PackedVector3Array([a-r,b-r,b+r,a-r,b+r,a+r]))
	var body := StaticBody3D.new()
	body.collision_layer = WALK_LAYER | SIDEWALK_LAYER
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	col.shape = sh
	body.add_child(col)
	parent.add_child(body)


func _build_overlook_pad(pos: Vector3, radius: float, y_offset: float) -> void:
	var pad := MeshInstance3D.new()
	pad.name = "LandingPad_" + str(int(round(pos.x))) + "_" + str(int(round(pos.z)))
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius + 0.14
	cyl.height = 2.2
	cyl.radial_segments = 24
	pad.mesh = cyl
	pad.material_override = _mat_sidewalk
	pad.position = Vector3(pos.x, pos.y + y_offset - 1.1, pos.z)
	add_child(pad)

	var sb := StaticBody3D.new()
	sb.collision_layer = SIDEWALK_LAYER | WALK_LAYER
	sb.collision_mask = 0
	sb.position = pad.position + Vector3.UP*0.84
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius * 0.96
	sh.height = 0.52
	cs.shape = sh
	sb.add_child(cs)
	add_child(sb)



func _lamp(p: Vector3) -> void:
	# Turned base, fluted shaft, bell, frosted acorn and finial (3616).
	var profile := [[0.0,0.24],[0.07,0.24],[0.09,0.21],[0.16,0.20],[0.22,0.17],[0.31,0.135],[0.40,0.102],[0.43,0.115],[0.46,0.115],[0.49,0.076],[3.06,0.055],[3.09,0.088],[3.13,0.088],[3.24,0.14],[3.42,0.175],[3.46,0.19],[3.49,0.19],[3.51,0.16],[3.69,0.206],[3.82,0.214],[3.86,0.225],[3.89,0.206],[3.98,0.12],[4.01,0.048],[4.075,0.032],[4.105,0.002]]
	for i in range(1,profile.size()):
		var a: Array = profile[i-1]
		var b: Array = profile[i]
		_pipe(p+UP*a[0],p+UP*b[0],a[1],glass if i>=16 and i<=22 else green,b[1],32)
	for i in 16:
		var r := Vector3.RIGHT.rotated(UP,TAU*i/16)
		_pipe(p+r*0.074+UP*0.47,p+r*0.055+UP*3.06,0.008,green,0.005,6)
		_pipe(p+r*0.137+UP*3.24,p+r*0.175+UP*3.42,0.012,green,0.014,6)
		_pipe(p+r*0.177+UP*0.18,p+r*0.103+UP*0.40,0.016,green,0.009,6)
	_solid(p+UP*1.72,Vector3(0.29,3.44,0.29))

func _build_middle_landing_wall_and_lamp(center: Vector3) -> void:
	_build_overlook_pad(center,2.25,STAIR_LIFT_M)
	var p := center+UP*STAIR_LIFT_M
	# A staggered, open bond under a continuous ring of jointed coping.
	for row in 4:
		for i in 12:
			if row > 0 and row < 3 and (i+row)%3 == 1:
				continue
			var angle := deg_to_rad(236.0+float(i)*5.65+float(row%2)*2.3)
			var r := Vector3(cos(angle),0,sin(angle))
			var pos := p+r*(3.56-row*0.04)+UP*(0.105+row*0.207)
			_box(pos,Vector3(0.34,0.197,0.47),masonry if (i+row)%3 else cap,Basis.looking_at(r))
	for i in 12:
		var angle := deg_to_rad(236.0+i*5.65)
		var r := Vector3(cos(angle),0,sin(angle))
		_box(p+r*3.46+UP*0.883,Vector3(0.335,0.11,0.53),cap,Basis.looking_at(r))
	for i in 4:
		var angle := deg_to_rad(242.0+i*17.0)
		var r := Vector3(cos(angle),0,sin(angle))
		_solid(p+r*3.5+UP*0.42,Vector3(1.05,0.96,0.46),Basis.looking_at(r))
		_box(p+r*3.48-UP*1.15,Vector3(1.10,2.32,0.44),masonry,Basis.looking_at(r))
	_box(p+Vector3(0,-0.83,-2.12),Vector3(3.8,1.64,2.35),_mat_sidewalk)
	_solid(p+Vector3(0,-0.31,-2.12),Vector3(3.8,0.60,2.35))
	for z in [-1.58,0.0,1.58]:
		_box(p+Vector3(0,0.002,z),Vector3(3.05 if z else 4.41,0.006,0.018),seam)
	_box(p+UP*0.002,Vector3(0.018,0.007,4.45),seam)
	var lamp := p+Vector3(2.09,0.47,-3.13)
	_pipe(lamp-UP*0.85,lamp,0.43,_mat_concrete_b,0.36)
	_lamp(lamp)
	var drain := p+Vector3(1.43,0.01,-2.65)
	_box(drain,Vector3(0.52,0.04,0.48),_mat_iron_black)
	for i in 9:
		_box(drain+Vector3((i-4)*0.053,0.026,0),Vector3(0.023,0.015,0.41),masonry)
	# Low stepped cheek on the outside of the departing flight.
	var end := Vector3(-116.239,29.014,-470.152)
	var dir := (end-p).slide(UP).normalized()
	var lateral := -dir.cross(UP)
	for i in 13:
		var q := (p+dir*2.22).lerp(end,float(i)/13)+lateral*1.62
		_box(q-UP*0.54,Vector3(0.43,1.85,0.42),masonry,Basis.looking_at(dir))
		_box(q+UP*0.422,Vector3(0.48,0.095,0.417),cap,Basis.looking_at(dir))

func _cedar(a: Vector3, fwd: Vector3, right: Vector3, basis: Basis) -> void:
	for side in [-1.0,1.0]:
		for i in 5:
			var p: Vector3 = a+right*side*(1.93+1.08*i)
			var h := 1.7-i*0.29
			_solid(p+UP*(h*0.5-1.0),Vector3(1.08,h+2.0,0.48),basis)
			_box(p-UP*1.9,Vector3(1.08,3.7,0.45),masonry,basis)
			for row in range(8-i):
				var y := h-row*0.244
				_box(p+UP*(y-0.12)-fwd*0.019*row,Vector3(1.075,0.232,0.49),masonry if row%3 else cap,basis)
			_box(p+UP*(h+0.047),Vector3(1.081,0.094,0.53),cap,basis)
			if i >= 1:
				for j in 7:
					var base := p+UP*h+right*(j-3)*0.15
					_pipe(base,base+UP*0.82,0.013,_mat_iron_black,-1,6)
				_box(p+UP*(h+0.72),Vector3(1.09,0.033,0.035),_mat_iron_black,basis)
	# Broad concrete apron divided into poured panels at Cedar.
	var street := Vector3(-149.4,20.94,-484.2)
	var along := _basis_along(street,a)
	for i in [-1.0,1.0]:
		var width := 3.9 if i < 0 else 1.20
		var at: Vector3 = street.lerp(a,0.70)+along.x*i*(1.60+width*0.5)
		var size := Vector3(width,1.65,street.distance_to(a)*0.60)
		_box(at-along.y*0.83,size,_mat_sidewalk,along)
		_solid(at-along.y*0.83,size,along)
		for j in 3:
			_box(at+along.z*(j-1.0)*2.1,Vector3(width,0.008,0.018),seam,along)

	# The curb side tapers into the existing pedestrian pavement.
	var wedge := SurfaceTool.new()
	wedge.begin(Mesh.PRIMITIVE_TRIANGLES)
	var from := street+along.x*1.60
	var join := street.lerp(a,0.4)+along.x*1.60
	var edge := join+along.x*1.20
	for v in [from,join,edge, edge,join,from, from,edge,edge-UP*1.6, from,edge-UP*1.6,from-UP*1.6]:
		wedge.add_vertex(v)
	wedge.generate_normals()
	var fillet := MeshInstance3D.new()
	fillet.mesh = wedge.commit()
	fillet.material_override = _mat_sidewalk
	add_child(fillet)
	var curb_body := StaticBody3D.new()
	curb_body.collision_layer = WALK_LAYER
	var col := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(PackedVector3Array([from,join,edge]))
	col.shape = sh
	curb_body.add_child(col)
	add_child(curb_body)
	var post := street.lerp(a,0.48)-along.x*2.4
	_pipe(post-UP*0.2,post+UP*2.84,0.029,_mat_iron_black)
	_box(post+UP*2.50,Vector3(0.57,0.76,0.04),_mat_iron_black,basis)
	_box(post+UP*2.50-fwd*0.024,Vector3(0.53,0.72,0.02),glass,basis)
	for part in [["SPEED\nLIMIT",2.66,0.0031],["25",2.35,0.0062]]:
		var label := Label3D.new()
		label.text = part[0]
		label.pixel_size = part[2]
		label.font_size = 36
		label.outline_size = 0
		label.modulate = Color("15191b")
		label.transform = Transform3D(basis,post+UP*part[1]-fwd*0.038)
		add_child(label)

# Sparse winter framing at the breaks in the hillside. One bark batch,
# no individual branch colliders or alpha cards.
func _winter_edge() -> void:
	var locations := [Vector3(-89,39.89,-502), Vector3(-77,41.87,-498), Vector3(-90,39.70,-490), Vector3(-78,41.81,-481), Vector3(-89,38.77,-465), Vector3(-99,35.66,-480), Vector3(-104,30.95,-462), Vector3(-108,33.11,-476), Vector3(-116,25.70,-462), Vector3(-120,26.61,-468), Vector3(-124,25.81,-479), Vector3(-128,24.80,-475), Vector3(-132,24.60,-488), Vector3(-134,22.91,-479), Vector3(-136,22.51,-489), Vector3(-139,21.06,-478),]
	for i in locations.size():
		# Leave the inside of the lower switchback clear of the follow camera.
		if i == 10:
			continue
		var p: Vector3 = locations[i]
		var height := 5.9+1.55*cos(i*2.4)
		var axis := Vector3(sin(i)*0.14,1,cos(i*1.7)*0.13)
		var crown := p+axis*height
		_pipe(p,crown,0.135,bark,0.027,8)
		for j in 8:
			var base := p.lerp(crown,0.30+j*0.08)
			var side := Vector3.RIGHT.rotated(UP,i+j*2.4)
			var elbow := base+side*(1.4-j*0.09)+UP*(0.62+j*0.08)
			var tip := elbow+UP*1.45+side*0.58
			_pipe(base,elbow,0.055,bark,0.027,6)
			_pipe(elbow,tip,0.029,bark,0.006,6)
			for k in (1 if i in [2,4,6,8,10,12,15] else 3):
				var origin := elbow.lerp(tip,k*0.32)
				var fork := side.rotated(UP,(k-1)*1.33)
				_pipe(origin,origin+fork*0.87+UP*(0.62+0.31*k),0.016,bark,0.003,5)
