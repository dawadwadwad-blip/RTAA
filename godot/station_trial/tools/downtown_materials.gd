extends RefCounted
## One set of offline materials per downtown assembly. Keys refer to the original
## StreetDetails finishes, so other neighbourhoods retain their own appearance.
const STONE := preload("res://tools/downtown_masonry.gdshader")
const GLASS := preload("res://tools/downtown_glazing.gdshader")
const CONCRETE := preload("res://assets/shockoe_materials/sidewalk_concrete.tres")
const BRICK := preload("res://assets/shockoe_materials/warehouse_brick.tres")

static func stone(color: String, module: Vector2, joint: float, spread: float, tooth: float, stagger := true, metal := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = STONE
	mat.set_shader_parameter("grain",CONCRETE.albedo_texture)
	mat.set_shader_parameter("finish",CONCRETE.roughness_texture)
	mat.set_shader_parameter("relief",CONCRETE.normal_texture)
	mat.set_shader_parameter("tint",Color(color))
	mat.set_shader_parameter("module_size",module)
	mat.set_shader_parameter("joint",joint)
	mat.set_shader_parameter("spread",spread)
	mat.set_shader_parameter("tooth",tooth)
	mat.set_shader_parameter("stagger",stagger)
	mat.set_shader_parameter("metal",metal)
	return mat

static func glass(color: String,reflection := 0.35,divided := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = GLASS
	mat.set_shader_parameter("tint",Color(color))
	mat.set_shader_parameter("reflection",reflection)
	mat.set_shader_parameter("divided",divided)
	return mat

static func copper() -> ShaderMaterial:
	return stone("315550",Vector2(0.51,1.58),0.009,0.21,0.76,false,true)

static func panels(color: String) -> ShaderMaterial:
	return stone(color,Vector2(2.42,1.18),0.009,0.095,0.41,false)

static func cut_stone(color: String) -> ShaderMaterial:
	return stone(color,Vector2(1.07,0.42),0.0,0.057,0.5)

static func brick(color: String) -> StandardMaterial3D:
	var mat := BRICK.duplicate() as StandardMaterial3D
	mat.albedo_color = Color(color)
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.53,0.72,0.53)
	mat.normal_scale = 0.61
	return mat

static func dress(parent: Node3D, originals: Dictionary, changes: Dictionary) -> void:
	var overrides := {}
	for key in changes:
		if originals.has(key):
			overrides[originals[key]] = changes[key]
	for child in parent.get_children():
		if child is MeshInstance3D and child.mesh.get_surface_count()>0:
			var old: Material = child.mesh.surface_get_material(0)
			if overrides.has(old): child.material_override = overrides[old]

static func campus(mats: Dictionary) -> void:
	for key in ["clinical_limestone","critical_care_buff","main_hospital_buff","north_hospital_white","parking","campus_support","podium","limestone_trim","parapet","penthouse"]:
		var tone: Color = mats[key].albedo_color.darkened(0.14)
		mats[key] = panels(tone.to_html(false))
	mats["brick_historic"] = brick("cfae9a")
	mats["west_hospital_brick"] = brick("bda18f")
	mats["glass_tower"] = glass("405c6a",0.52)
	mats["critical_care_crown"] = glass("396374",0.51)
	mats["copper_patina"] = copper()
	mats["window_band"] = glass("24353d",0.27,true)
	mats["window_glow"] = glass("496573",0.41,true)
