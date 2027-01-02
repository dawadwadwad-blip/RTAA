extends Node3D
## Reusable batched low-poly kit for Richmond street signage (art/richmond-street-signage).
## Uses only 2 shared materials across all assemblies:
##   1. Shared hardware trim sheet (atlas_sign_hardware.png)
##   2. Shared crisp sign-face atlas (atlas_sign_faces.png + retroreflective night emissive mask)
## Total batched draw calls = 2 (regardless of intersection count).

const BASE_DIR := "res://assets/richmond_street_signage/"
const FACE_TEX_PATH := BASE_DIR + "textures/atlas_sign_faces.png"
const EMISSIVE_TEX_PATH := BASE_DIR + "textures/atlas_sign_faces_emissive.png"
const HW_TEX_PATH := BASE_DIR + "textures/atlas_sign_hardware.png"
const UV_MAP_PATH := BASE_DIR + "atlas_uv_map.json"
const PLACEMENTS_PATH := BASE_DIR + "pilot_placements.json"

var hw_mat: StandardMaterial3D
var face_mat: StandardMaterial3D
var uv_map := {}
var hw_mesh_node: MeshInstance3D
var face_mesh_node: MeshInstance3D
var stats := {}

var _hw_st := SurfaceTool.new()
var _face_st := SurfaceTool.new()
var _hw_tris := 0
var _face_tris := 0


func build_from_json(placements_path: String = PLACEMENTS_PATH, height_fn: Callable = Callable()) -> Dictionary:
	var uf := FileAccess.open(UV_MAP_PATH, FileAccess.READ)
	if uf == null:
		push_error("Missing UV map: " + UV_MAP_PATH)
		return {}
	uv_map = JSON.parse_string(uf.get_as_text())
	uf.close()

	var pf := FileAccess.open(placements_path, FileAccess.READ)
	if pf == null:
		push_error("Missing placements: " + placements_path)
		return {}
	var data: Dictionary = JSON.parse_string(pf.get_as_text())
	pf.close()

	_setup_materials()
	_hw_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_face_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_hw_tris = 0
	_face_tris = 0

	var street_list: Array = data.get("street_assemblies", [])
	var ow_list: Array = data.get("one_way_signs", [])
	var hist_list: Array = data.get("historic_signs", [])
	var fw_list: Array = data.get("freeway_signs", [])

	for s: Dictionary in street_list:
		var px := float(s.pos_xz[0])
		var pz := float(s.pos_xz[1])
		var py := _sample_y(height_fn, px, pz)
		_add_street_assembly(Vector3(px, py, pz), s)

	for ow: Dictionary in ow_list:
		var px := float(ow.pos_xz[0])
		var pz := float(ow.pos_xz[1])
		var py := _sample_y(height_fn, px, pz)
		_add_one_way_sign(Vector3(px, py, pz), ow)

	for h: Dictionary in hist_list:
		var px := float(h.pos_xz[0])
		var pz := float(h.pos_xz[1])
		var py := _sample_y(height_fn, px, pz)
		_add_historic_sign(Vector3(px, py, pz), h)

	for fw: Dictionary in fw_list:
		var px := float(fw.pos_xz[0])
		var pz := float(fw.pos_xz[1])
		var py := _sample_y(height_fn, px, pz)
		_add_freeway_sign(Vector3(px, py, pz), fw)

	_hw_st.generate_normals()
	_face_st.generate_normals()

	hw_mesh_node = MeshInstance3D.new()
	hw_mesh_node.name = "RichmondSignageHardwareBatch"
	hw_mesh_node.mesh = _hw_st.commit()
	hw_mesh_node.material_override = hw_mat
	hw_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(hw_mesh_node)

	face_mesh_node = MeshInstance3D.new()
	face_mesh_node.name = "RichmondSignageFacesBatch"
	face_mesh_node.mesh = _face_st.commit()
	face_mesh_node.material_override = face_mat
	face_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(face_mesh_node)

	var total_assemblies := street_list.size() + ow_list.size() + hist_list.size() + fw_list.size()
	var unbatched_est := street_list.size() * 6 + ow_list.size() * 3 + hist_list.size() * 5 + fw_list.size() * 6
	stats = {
		"street_assemblies": street_list.size(),
		"one_way_signs": ow_list.size(),
		"historic_signs": hist_list.size(),
		"freeway_signs": fw_list.size(),
		"total_assemblies": total_assemblies,
		"batched_draw_calls": 2,
		"unbatched_draw_call_estimate": unbatched_est,
		"draw_call_reduction_pct": snappedf((1.0 - 2.0 / maxf(1.0, float(unbatched_est))) * 100.0, 0.1),
		"hardware_triangles": _hw_tris,
		"face_triangles": _face_tris,
		"total_triangles": _hw_tris + _face_tris,
		"min_road_clearance_m": data.get("summary", {}).get("min_road_clearance_m", 0.0),
		"skipped_uncertain": data.get("summary", {}).get("skipped_uncertain", 0),
	}
	return stats


func set_night_factor(night: float) -> void:
	if face_mat == null:
		return
	var n := clampf(night, 0.0, 1.0)
	# Retroreflective ASTM Type IV sheen: subtle in daylight, crisp and readable at night
	face_mat.emission_energy_multiplier = lerpf(0.05, 1.15, n)


func _sample_y(height_fn: Callable, x: float, z: float) -> float:
	if height_fn.is_valid():
		return float(height_fn.call(x, z))
	return 0.0


func _load_image_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null and not img.is_empty():
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)
	push_error("Failed to load texture: " + path)
	return null


func _setup_materials() -> void:
	hw_mat = StandardMaterial3D.new()
	hw_mat.albedo_texture = _load_image_tex(HW_TEX_PATH)
	hw_mat.roughness = 0.48
	hw_mat.metallic = 0.62
	hw_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	face_mat = StandardMaterial3D.new()
	face_mat.albedo_texture = _load_image_tex(FACE_TEX_PATH)
	face_mat.roughness = 0.28
	face_mat.metallic = 0.08
	face_mat.emission_enabled = true
	face_mat.emission_texture = _load_image_tex(EMISSIVE_TEX_PATH)
	face_mat.emission_energy_multiplier = 0.05
	face_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


# Hardware trim band UVs (0=galvanized, 1=aluminum, 2=cast iron, 3=brass/gold)
func _band_v(band: int) -> Vector2:
	var v0 := float(band) * 0.25 + 0.02
	var v1 := float(band + 1) * 0.25 - 0.02
	return Vector2(v0, v1)


func _add_box(xf: Transform3D, size: Vector3, band: int) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var bv := _band_v(band)
	var faces := [
		[Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
	]
	for q: Array in faces:
		var p0: Vector3 = xf * (q[0] as Vector3)
		var p1: Vector3 = xf * (q[1] as Vector3)
		var p2: Vector3 = xf * (q[2] as Vector3)
		var p3: Vector3 = xf * (q[3] as Vector3)
		_hw_st.set_uv(Vector2(0.02, bv.y)); _hw_st.add_vertex(p0)
		_hw_st.set_uv(Vector2(0.98, bv.y)); _hw_st.add_vertex(p1)
		_hw_st.set_uv(Vector2(0.98, bv.x)); _hw_st.add_vertex(p2)
		_hw_st.set_uv(Vector2(0.02, bv.y)); _hw_st.add_vertex(p0)
		_hw_st.set_uv(Vector2(0.98, bv.x)); _hw_st.add_vertex(p2)
		_hw_st.set_uv(Vector2(0.02, bv.x)); _hw_st.add_vertex(p3)
		_hw_tris += 2


func _add_sign_quad(xf: Transform3D, width: float, height: float, atlas_key: String, double_sided := true) -> void:
	if not uv_map.has(atlas_key):
		return
	var r: Dictionary = uv_map[atlas_key]
	var u0 := float(r.u0)
	var v0 := float(r.v0)
	var u1 := float(r.u1)
	var v1 := float(r.v1)
	var hw := width * 0.5
	var hh := height * 0.5
	var z_off := 0.016

	# Front (+Z)
	var a := xf * Vector3(-hw, -hh, z_off)
	var b := xf * Vector3(hw, -hh, z_off)
	var c := xf * Vector3(hw, hh, z_off)
	var d := xf * Vector3(-hw, hh, z_off)
	_face_st.set_uv(Vector2(u0, v1)); _face_st.add_vertex(a)
	_face_st.set_uv(Vector2(u1, v1)); _face_st.add_vertex(b)
	_face_st.set_uv(Vector2(u1, v0)); _face_st.add_vertex(c)
	_face_st.set_uv(Vector2(u0, v1)); _face_st.add_vertex(a)
	_face_st.set_uv(Vector2(u1, v0)); _face_st.add_vertex(c)
	_face_st.set_uv(Vector2(u0, v0)); _face_st.add_vertex(d)
	_face_tris += 2

	if double_sided:
		# Back (-Z) flipped horizontally so text reads properly left-to-right!
		var ba := xf * Vector3(hw, -hh, -z_off)
		var bb := xf * Vector3(-hw, -hh, -z_off)
		var bc := xf * Vector3(-hw, hh, -z_off)
		var bd := xf * Vector3(hw, hh, -z_off)
		_face_st.set_uv(Vector2(u0, v1)); _face_st.add_vertex(ba)
		_face_st.set_uv(Vector2(u1, v1)); _face_st.add_vertex(bb)
		_face_st.set_uv(Vector2(u1, v0)); _face_st.add_vertex(bc)
		_face_st.set_uv(Vector2(u0, v1)); _face_st.add_vertex(ba)
		_face_st.set_uv(Vector2(u1, v0)); _face_st.add_vertex(bc)
		_face_st.set_uv(Vector2(u0, v0)); _face_st.add_vertex(bd)
		_face_tris += 2


func _add_street_assembly(base: Vector3, s: Dictionary) -> void:
	var is_historic := str(s.get("style", "")) == "historic_cast_iron"
	var post_band := 2 if is_historic else 0
	var post_h := 3.15
	# Base collar / plinth
	_add_box(Transform3D(Basis.IDENTITY, base + Vector3(0, 0.16, 0)), Vector3(0.22, 0.32, 0.22), post_band)
	# Vertical pole
	_add_box(Transform3D(Basis.IDENTITY, base + Vector3(0, post_h * 0.5, 0)), Vector3(0.08, post_h, 0.08), post_band)
	# Finial cap
	_add_box(Transform3D(Basis.IDENTITY, base + Vector3(0, post_h + 0.08, 0)), Vector3(0.14, 0.14, 0.14), 3 if is_historic else 1)

	var blades: Array = s.get("blades", [])
	for i in range(blades.size()):
		var bl: Dictionary = blades[i]
		var dx := float(bl.dir_xz[0])
		var dz := float(bl.dir_xz[1])
		var yaw := atan2(-dz, dx)
		var blade_y := 2.72 + float(i) * 0.28
		var xf := Transform3D(Basis(Vector3.UP, yaw), base + Vector3(0, blade_y, 0))
		# Extruded aluminum backing plate + clamp bracket
		_add_box(xf, Vector3(0.98, 0.24, 0.024), 1)
		_add_box(xf, Vector3(0.12, 0.08, 0.12), 1)
		_add_sign_quad(xf, 0.96, 0.23, str(bl.atlas_key), true)


func _add_one_way_sign(base: Vector3, ow: Dictionary) -> void:
	var post_h := 2.55
	var dx := float(ow.traffic_dir_xz[0])
	var dz := float(ow.traffic_dir_xz[1])
	var yaw := atan2(-dz, dx)
	var xf := Transform3D(Basis(Vector3.UP, yaw), base + Vector3(0, 2.28, 0))
	# Galvanized U-channel post
	_add_box(Transform3D(Basis(Vector3.UP, yaw), base + Vector3(0, post_h * 0.5, 0)), Vector3(0.07, post_h, 0.05), 0)
	# Backing plate
	_add_box(xf, Vector3(0.96, 0.34, 0.024), 1)
	_add_sign_quad(xf, 0.94, 0.32, str(ow.get("atlas_key", "ONE_WAY_RIGHT")), true)


func _add_historic_sign(base: Vector3, h: Dictionary) -> void:
	var yaw := deg_to_rad(float(h.get("yaw_deg", 0.0)))
	var b := Basis(Vector3.UP, yaw)
	var t := str(h.get("type", "totem"))
	if t == "totem":
		# Stepped cast-iron plinth + body + brass cap
		_add_box(Transform3D(b, base + Vector3(0, 0.18, 0)), Vector3(0.96, 0.36, 0.32), 2)
		_add_box(Transform3D(b, base + Vector3(0, 1.32, 0)), Vector3(0.84, 2.04, 0.22), 2)
		_add_box(Transform3D(b, base + Vector3(0, 2.38, 0)), Vector3(0.92, 0.10, 0.28), 3)
		_add_box(Transform3D(b, base + Vector3(0, 2.48, 0)), Vector3(0.62, 0.12, 0.22), 2)
		var face_xf := Transform3D(b, base + Vector3(0, 1.48, 0))
		_add_box(face_xf, Vector3(0.76, 0.62, 0.24), 3)
		_add_sign_quad(face_xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.112)), 0.72, 0.58, str(h.atlas_key), false)
		_add_sign_quad(face_xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 0.112)), 0.72, 0.58, str(h.atlas_key), false)
	else:
		# Fluted cast-iron lamp-style post with scroll arm + hanging double-sided blade
		_add_box(Transform3D(b, base + Vector3(0, 0.24, 0)), Vector3(0.28, 0.48, 0.28), 2)
		_add_box(Transform3D(b, base + Vector3(0, 1.85, 0)), Vector3(0.11, 3.20, 0.11), 2)
		_add_box(Transform3D(b, base + Vector3(0, 3.52, 0)), Vector3(0.18, 0.22, 0.18), 3)
		# Horizontal bracket arm
		var arm_xf := Transform3D(b, base + b * Vector3(0.68, 3.05, 0))
		_add_box(arm_xf, Vector3(1.28, 0.08, 0.08), 2)
		# Hanging blade + gold trim frame
		var bl_xf := Transform3D(b, base + b * Vector3(0.74, 2.66, 0))
		_add_box(bl_xf, Vector3(1.16, 0.38, 0.036), 3)
		_add_sign_quad(bl_xf, 1.12, 0.34, str(h.atlas_key), true)


func _add_freeway_sign(base: Vector3, fw: Dictionary) -> void:
	var yaw := deg_to_rad(float(fw.get("yaw_deg", 0.0)))
	var b := Basis(Vector3.UP, yaw)
	var clr := float(fw.get("clearance_height_m", 5.8))
	if str(fw.get("type", "")) == "overhead_gantry":
		var span := float(fw.get("span_m", 15.0))
		var post_h := clr + 1.85
		# Twin galvanized breakaway truss legs
		for sx in [-span * 0.5, span * 0.5]:
			_add_box(Transform3D(b, base + b * Vector3(sx, post_h * 0.5, 0)), Vector3(0.44, post_h, 0.44), 0)
			_add_box(Transform3D(b, base + b * Vector3(sx, 0.35, 0)), Vector3(0.72, 0.70, 0.72), 0)
		# Horizontal twin truss chords
		_add_box(Transform3D(b, base + Vector3(0, clr + 0.55, 0)), Vector3(span + 0.6, 0.24, 0.24), 0)
		_add_box(Transform3D(b, base + Vector3(0, clr + 1.65, 0)), Vector3(span + 0.6, 0.24, 0.24), 0)
		# Main highway directional panel
		var panel_xf := Transform3D(b, base + b * Vector3(0, clr + 1.1, 0.22))
		_add_box(panel_xf, Vector3(5.6, 3.0, 0.09), 1)
		_add_sign_quad(panel_xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.042)), 5.45, 2.88, str(fw.atlas_key), true)
	else:
		# Roadside breakaway dual I-beam assembly
		var p_h := clr + 1.4
		for sx in [-1.45, 1.45]:
			_add_box(Transform3D(b, base + b * Vector3(sx, p_h * 0.5, 0)), Vector3(0.18, p_h, 0.22), 0)
		var panel_xf := Transform3D(b, base + b * Vector3(0, clr + 0.25, 0.14))
		_add_box(panel_xf, Vector3(4.2, 2.24, 0.07), 1)
		_add_sign_quad(panel_xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.032)), 4.1, 2.15, str(fw.atlas_key), true)
