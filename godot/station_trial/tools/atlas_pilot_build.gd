extends SceneTree
## Offline texture-atlas builder for ONE dense Church Hill block.
##
## Collects albedo textures used by opaque, UV-mapped facade surfaces in
## the pilot block (shared normal/roughness maps are single shared files
## and are deliberately not packed), shelf-packs them at native resolution
## with mipmap-safe padding and edge-replicated bleed, and writes:
##   <out>/atlas.png      packed atlas (base level; runtime regenerates mips)
##   <out>/manifest.json  {atlas_size, padding, textures: {path: [x,y,w,h]}}
## Default out dir: res://atlas_pilot (worktree-local, gitignored).
## Env overrides: RVA_ATLAS_OUT, RVA_ATLAS_PADDING (default 16).
##
## Run: godot --headless --path godot/station_trial --script res://tools/atlas_pilot_build.gd

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const BLOCK := Rect2(200, 20, 260, 190)

var padding := 16
var out_dir := ""


func _initialize() -> void:
	run.call_deferred()


func _pow2_ceil(v: int) -> int:
	var p := 1
	while p < v:
		p *= 2
	return p


func run() -> void:
	out_dir = OS.get_environment("RVA_ATLAS_OUT")
	if out_dir.is_empty():
		out_dir = "res://atlas_pilot"
	var pad_env := OS.get_environment("RVA_ATLAS_PADDING")
	if pad_env.is_valid_int():
		padding = maxi(0, pad_env.to_int())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	# Read the cooked cell index without instantiating the world.
	var state := (load(SCENE) as PackedScene).get_state()
	var cells: Array = []
	for i: int in range(state.get_node_count()):
		if state.get_node_name(i) == &"GISLayers":
			for j: int in state.get_node_property_count(i):
				if state.get_node_property_name(i, j) == &"cells":
					cells = state.get_node_property_value(i, j)

	var textures := {}  # resource_path -> Image
	var source_bytes := 0
	var surface_count := 0
	for entry: Dictionary in cells:
		if String(entry.kind) != "facade":
			continue
		var bounds: Rect2 = entry.bounds
		if not bounds.intersects(BLOCK):
			continue
		var scene := ResourceLoader.load(String(entry.path), "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if scene == null:
			continue
		var node := scene.instantiate()
		for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			for s: int in range(mi.mesh.get_surface_count()):
				var m: Material = mi.material_override if mi.material_override != null else mi.mesh.surface_get_material(s)
				if not (m is StandardMaterial3D):
					continue
				var sm := m as StandardMaterial3D
				if sm.albedo_texture == null or sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				var arrays: Array = mi.mesh.surface_get_arrays(s)
				if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_TEX_UV2] != null:
					continue
				surface_count += 1
				var tp: String = sm.albedo_texture.resource_path
				if not textures.has(tp):
					var img := sm.albedo_texture.get_image()
					if img != null:
						textures[tp] = img
						source_bytes += img.get_data().size()
		node.free()
	if textures.is_empty():
		push_error("Atlas pilot: no compatible textures found in block")
		quit(1)
		return

	# Shelf-pack sorted by height desc at native resolution.
	var items: Array = []
	var total_area := 0
	for tp: String in textures:
		var img: Image = textures[tp]
		items.append({"path": tp, "w": img.get_width(), "h": img.get_height(), "image": img})
		total_area += (img.get_width() + padding * 2) * (img.get_height() + padding * 2)
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.h) > int(b.h))
	var target_w := _pow2_ceil(int(ceil(sqrt(float(total_area) * 1.15))))
	var rects := {}
	var x := padding
	var y := padding
	var row_h := 0
	var max_x := 0
	for item: Dictionary in items:
		var w: int = item.w
		var h: int = item.h
		if x + w + padding > target_w and x > padding:
			x = padding
			y += row_h + padding
			row_h = 0
		rects[item.path] = [x, y, w, h]
		x += w + padding
		max_x = maxi(max_x, x)
		row_h = maxi(row_h, h)
	var atlas_w := _pow2_ceil(max_x + padding)
	var atlas_h := _pow2_ceil(y + row_h + padding)

	var atlas := Image.create_empty(atlas_w, atlas_h, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for item: Dictionary in items:
		var r: Array = rects[item.path]
		var img: Image = (item.image as Image).duplicate() as Image
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		atlas.blit_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(int(r[0]), int(r[1])))
		_bleed_edges(atlas, Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])))

	var atlas_path := out_dir.path_join("atlas.png")
	var err := atlas.save_png(ProjectSettings.globalize_path(atlas_path))
	if err != OK:
		push_error("Atlas save failed: " + str(err))
		quit(1)
		return
	var manifest := {
		"atlas": "atlas.png",
		"atlas_size": [atlas_w, atlas_h],
		"padding": padding,
		"block": [BLOCK.position.x, BLOCK.position.y, BLOCK.size.x, BLOCK.size.y],
		"textures": rects,
		"stats": {
			"unique_textures": rects.size(),
			"compatible_surfaces": surface_count,
			"source_texel_bytes": source_bytes,
			"source_vram_bytes": int(float(source_bytes) * 1.3333),
			"atlas_texel_bytes": atlas_w * atlas_h * 4,
			"atlas_vram_bytes": int(float(atlas_w * atlas_h * 4) * 1.3333),
			"atlas_png_bytes": FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(atlas_path)).size(),
		},
	}
	var mf := FileAccess.open(out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if mf == null:
		push_error("Manifest write failed")
		quit(1)
		return
	mf.store_string(JSON.stringify(manifest, "  ", false) + "\n")
	mf.close()
	print("ATLAS pilot: ", JSON.stringify(manifest.stats), " size=", atlas_w, "x", atlas_h)
	quit(0)


## Replicate edge texels into the padding gutter so mip filtering never
## bleeds neighbouring atlas entries (mipmap-safe padding).
func _bleed_edges(atlas: Image, rect: Rect2i) -> void:
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x - 1
	var y1 := rect.end.y - 1
	for d: int in range(1, padding + 1):
		# left/right columns
		if x0 - d >= 0:
			for yy: int in range(y0, y1 + 1):
				atlas.set_pixel(x0 - d, yy, atlas.get_pixel(x0, yy))
		if x1 + d < atlas.get_width():
			for yy: int in range(y0, y1 + 1):
				atlas.set_pixel(x1 + d, yy, atlas.get_pixel(x1, yy))
		if y0 - d >= 0:
			for xx: int in range(x0, x1 + 1):
				atlas.set_pixel(xx, y0 - d, atlas.get_pixel(xx, y0))
		if y1 + d < atlas.get_height():
			for xx: int in range(x0, x1 + 1):
				atlas.set_pixel(xx, y1 + d, atlas.get_pixel(xx, y1))
		# corners from the already-bleed edge lines
		if x0 - d >= 0 and y0 - d >= 0:
			atlas.set_pixel(x0 - d, y0 - d, atlas.get_pixel(x0, y0))
		if x1 + d < atlas.get_width() and y0 - d >= 0:
			atlas.set_pixel(x1 + d, y0 - d, atlas.get_pixel(x1, y0))
		if x0 - d >= 0 and y1 + d < atlas.get_height():
			atlas.set_pixel(x0 - d, y1 + d, atlas.get_pixel(x0, y1))
		if x1 + d < atlas.get_width() and y1 + d < atlas.get_height():
			atlas.set_pixel(x1 + d, y1 + d, atlas.get_pixel(x1, y1))
