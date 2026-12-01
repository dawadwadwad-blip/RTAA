class_name RvaArtStyle
extends Node
## Reversible stylized presentation for RVA. Applies shared screen-print materials
## over an existing subtree without touching geometry, collision or gameplay.
##
## Every change is recorded, so `revert()` restores the exact original materials.
## Variant A is a no-op that leaves the shipped presentation in place.

const SURFACE_SHADER := preload("res://art_style/stylized_surface.gdshader")
const OUTLINE_SHADER := preload("res://art_style/stylized_outline.gdshader")
const PROFILES_PATH := "res://art_style/profiles.json"
const VARIANTS := ["A", "B", "C", "D"]

var profiles: Dictionary = {}
var variant := "A"
var palette := "default"
var outline_material: ShaderMaterial
var applied_count := 0
var outlined_count := 0
var skipped_count := 0

var _root: Node
var _saved := []          # [{mesh: MeshInstance3D, surfaces: [Material...]}]
var _materials := {}      # original material -> stylized ShaderMaterial, shared


func _ready() -> void:
	if profiles.is_empty():
		load_profiles()


func load_profiles(path := PROFILES_PATH) -> bool:
	if not FileAccess.file_exists(path):
		push_error("Missing art style profiles: " + path)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (parsed.get("variants") is Dictionary):
		push_error("Invalid art style profiles: " + path)
		return false
	profiles = parsed
	outline_material = ShaderMaterial.new()
	outline_material.shader = OUTLINE_SHADER
	return true


func variant_count() -> int:
	return VARIANTS.size()


func cycle_palette() -> String:
	var names: Array = (profiles.get("palettes", {}) as Dictionary).keys()
	if names.is_empty():
		return palette
	var index := names.find(palette)
	palette = names[(index + 1) % names.size()]
	return palette


## Uniforms for one variant, optionally overridden by a palette profile.
func uniforms_for(selected := variant, selected_palette := palette) -> Dictionary:
	var result := {}
	var entry: Dictionary = (profiles.get("variants", {}) as Dictionary).get(selected, {})
	result.merge(entry.get("uniforms", {}), true)
	var pal: Dictionary = (profiles.get("palettes", {}) as Dictionary).get(selected_palette, {})
	result.merge(pal.get("uniforms", {}), true)
	return result


func variant_entry(selected := variant) -> Dictionary:
	return (profiles.get("variants", {}) as Dictionary).get(selected, {})


## Applies a variant over `root`. Variant A reverts and returns 0.
func apply(root: Node, selected := variant, selected_palette := palette) -> int:
	revert()
	variant = selected
	palette = selected_palette
	_root = root
	applied_count = 0
	outlined_count = 0
	skipped_count = 0
	var entry := variant_entry()
	if not entry.get("enabled", false):
		return 0
	var wanted := uniforms_for()
	var outline_on: bool = entry.get("outline", false)
	var outline_scale := 1.0
	var pal: Dictionary = (profiles.get("palettes", {}) as Dictionary).get(palette, {})
	outline_scale = float((pal.get("restraint", {}) as Dictionary).get("outline_scale", 1.0))
	if outline_material != null:
		outline_material.set_shader_parameter("width", float(entry.get("outline_width", 0.02)) * outline_scale)
		outline_material.set_shader_parameter("color", Color(0.13, 0.11, 0.13))
	if root != null:
		_apply_branch(root, wanted, outline_on)
	return applied_count


func _apply_branch(node: Node, wanted: Dictionary, outline_on: bool) -> void:
	if node is MeshInstance3D:
		_apply_mesh(node as MeshInstance3D, wanted, outline_on)
	for child: Node in node.get_children():
		_apply_branch(child, wanted, outline_on)


func _apply_mesh(mesh_node: MeshInstance3D, wanted: Dictionary, outline_on: bool) -> void:
	var mesh := mesh_node.mesh
	if mesh == null or mesh_node.get_meta("art_style_exempt", false):
		skipped_count += 1
		return
	var saved := {"mesh": mesh_node, "surfaces": [], "override": null}
	var any := false
	for index: int in range(mesh.get_surface_count()):
		var original := mesh.surface_get_material(index)
		if original == null:
			original = mesh_node.material_override
		saved.surfaces.append(original)
		if original == null:
			continue
		# Transparent surfaces (glazing, decals) keep their own blend behavior.
		if original is StandardMaterial3D and (original as StandardMaterial3D).transparency != 0:
			skipped_count += 1
			continue
		mesh_node.set_surface_override_material(index, _stylize(original, wanted, mesh_node, index))
		any = true
	if any:
		# material_override outranks surface overrides, so it has to step aside.
		if mesh_node.material_override != null:
			saved.override = mesh_node.material_override
			mesh_node.material_override = null
		_saved.append(saved)
		applied_count += 1
		if outline_on and not mesh_node.get_meta("no_outline", false):
			_attach_outline(mesh_node, mesh)
	else:
		# Nothing changed for this mesh; drop the record so revert stays exact.
		if saved.surfaces.size() > 0:
			skipped_count += 1


func _stylize(original: Material, wanted: Dictionary, mesh_node: MeshInstance3D, surface: int) -> ShaderMaterial:
	var key := str(original.get_instance_id()) + "|" + variant + "|" + palette + "|" + str(mesh_node.get_meta("style_texture_key", ""))
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = SURFACE_SHADER
	var tint := Color.WHITE
	var texture: Texture2D = null
	if original is StandardMaterial3D:
		var standard := original as StandardMaterial3D
		tint = standard.albedo_color
		texture = standard.albedo_texture
	elif original is ShaderMaterial:
		var source := original as ShaderMaterial
		var color_param: Variant = _albedo_parameter(source, surface)
		if color_param is Color:
			tint = color_param
	if variant == "D":
		var stylized: Texture2D = null
		if mesh_node.has_meta("stylized_albedo_texture"):
			stylized = mesh_node.get_meta("stylized_albedo_texture") as Texture2D
		elif mesh_node.has_meta("stylized_albedo"):
			stylized = load(String(mesh_node.get_meta("stylized_albedo"))) as Texture2D
		if stylized != null:
			texture = stylized
	if texture != null:
		material.set_shader_parameter("albedo_tex", texture)
	material.set_shader_parameter("tint", tint)
	for name: String in wanted.keys():
		var value: Variant = wanted[name]
		if value is Array:
			material.set_shader_parameter(name, Color(value[0], value[1], value[2], value[3] if value.size() > 3 else 1.0))
		else:
			material.set_shader_parameter(name, float(value))
	_materials[key] = material
	return material


## Reads the most common albedo parameter name from a shared project material.
func _albedo_parameter(material: ShaderMaterial, surface: int) -> Variant:
	for name: String in ["albedo_color", "color", "tint", "ALBEDO"]:
		var value: Variant = material.get_shader_parameter(name)
		if value != null:
			return value
	return null


func _attach_outline(mesh_node: MeshInstance3D, mesh: Mesh) -> void:
	if outline_material == null:
		return
	for index: int in range(mesh.get_surface_count()):
		var current := mesh_node.get_surface_override_material(index)
		if current == null:
			continue
		current.next_pass = outline_material
	outlined_count += 1


## Restores every material and outline recorded by the last `apply()`.
func revert() -> void:
	for saved: Dictionary in _saved:
		var mesh_node: MeshInstance3D = saved.mesh
		if not is_instance_valid(mesh_node):
			continue
		for index: int in range((saved.surfaces as Array).size()):
			mesh_node.set_surface_override_material(index, saved.surfaces[index])
		if saved.override != null:
			mesh_node.material_override = saved.override
	_saved.clear()
	_materials.clear()
	applied_count = 0
	outlined_count = 0


func summary() -> Dictionary:
	return {
		"variant": variant,
		"palette": palette,
		"meshes_stylized": applied_count,
		"meshes_outlined": outlined_count,
		"surfaces_skipped": skipped_count,
		"outline_shared_material": outline_material != null,
	}
