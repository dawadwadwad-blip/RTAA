extends Node3D
## Representative Church Hill comparison block for the art-style gauntlet.
##
## The geometry mirrors the architectural families already authored in the playable
## slice so the comparison exercises the real stylization questions: a painted
## low commercial frontage with a roll-up shutter, a tall brick school block, a
## three-bay portico house, a corner storefront and a narrow side-street rowhouse.
## Nothing here replaces the world scene; it is a fixed test rig.

const PALETTE := {
	"masonry_red": Color(0.44, 0.24, 0.20),
	"masonry_pale": Color(0.86, 0.83, 0.76),
	"masonry_ochre": Color(0.72, 0.55, 0.34),
	"slate": Color(0.25, 0.27, 0.31),
	"trim": Color(0.92, 0.89, 0.80),
	"sash": Color(0.16, 0.17, 0.19),
	"foliage": Color(0.30, 0.38, 0.24),
	"foliage_2": Color(0.26, 0.38, 0.36),
	"asphalt": Color(0.33, 0.33, 0.35),
	"pavement": Color(0.48, 0.31, 0.28),
	"truck_teal": Color(0.22, 0.44, 0.46),
	"truck_cream": Color(0.90, 0.87, 0.78),
	"civic_red": Color(0.72, 0.18, 0.20),
}

var stylized_textures := {}   # material key -> ImageTexture for variant D
var generated_sources := {}   # material key -> Image (source "photographic" texture)
var _wall_textures := {}      # material key -> source Image used on a building body


func build() -> Array[Camera3D]:
	_build_ground()
	_build_school(Vector3(-9.0, 0.0, -12.5))
	_build_painted_shop(Vector3(4.5, 0.0, -12.0))
	_build_portico_house(Vector3(15.0, 0.0, -13.0))
	_build_corner_store(Vector3(-14.0, 0.0, 12.0))
	_build_side_rowhouse(Vector3(2.0, 0.0, 12.0))
	_build_street_furniture()
	_build_gladys(Vector3(-4.0, 0.0, 1.2))
	_build_figure(Vector3(2.5, 0.0, 4.0))
	_build_lighting()
	return _build_cameras()


func _entry_material(key: String, color: Color, texture: Image = null, roughness := 0.92) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = 0.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if texture != null:
		material.albedo_texture = ImageTexture.create_from_image(texture)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.set_meta("style_key", key)
	return material


func _box(parent: Node3D, title: String, size: Vector3, at: Vector3, material: Material, outline := true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = title
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	if not outline:
		instance.set_meta("no_outline", true)
	parent.add_child(instance)
	return instance


func _build_ground() -> void:
	var road_material := _entry_material("road", PALETTE.asphalt, _asphalt_texture())
	_box(self, "EastGraceRoad", Vector3(180.0, 0.2, 12.0), Vector3(0.0, -0.1, 0.0), road_material, false)
	var walk_material := _entry_material("sidewalk", PALETTE.pavement, _brick_texture(PALETTE.pavement))
	_box(self, "NorthSidewalk", Vector3(180.0, 0.16, 2.6), Vector3(0.0, 0.06, -5.9), walk_material, false)
	_box(self, "SouthSidewalk", Vector3(180.0, 0.16, 2.6), Vector3(0.0, 0.06, 6.0), walk_material, false)
	var kerb := _entry_material("kerb", PALETTE.trim)
	for side: float in [-1.0, 1.0]:
		_box(self, "Kerb", Vector3(180.0, 0.22, 0.24), Vector3(0.0, 0.11, 4.7 * side), kerb, false)


func _building_shell(origin: Vector3, width: float, depth: float, height: float, wall_key: String, wall_color: Color, wall_texture: Image) -> Node3D:
	var shell := Node3D.new()
	shell.name = "Building"
	shell.position = origin
	add_child(shell)
	var wall_material := _entry_material(wall_key, wall_color, wall_texture)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, height, depth)
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.material_override = wall_material
	body.position = Vector3(0.0, height * 0.5, 0.0)
	shell.add_child(body)
	body.set_meta("style_texture_key", wall_key)
	_wall_textures[wall_key] = wall_texture
	return shell


## Tall brick school block with two window rows and a heavy cornice.
func _build_school(origin: Vector3) -> void:
	var brick := _brick_texture(PALETTE.masonry_red)
	var shell := _building_shell(origin, 11.0, 9.0, 12.0, "school_brick", PALETTE.masonry_red, brick)
	shell.rotation_degrees.y = 180.0
	var trim := _entry_material("trim", PALETTE.trim)
	var sash := _entry_material("sash", PALETTE.sash, null, 0.55)
	# Street-facing front wall at -Z of the shell.
	var front := -4.5
	for row: float in [3.0, 6.6, 10.2]:
		for column: int in range(5):
			var x := -4.0 + column * 2.0
			_box(shell, "SashTrim", Vector3(1.5, 2.24, 0.08), Vector3(x, row, front - 0.04), trim, false)
			_box(shell, "Sash", Vector3(1.25, 2.0, 0.1), Vector3(x, row, front - 0.12), sash, false)
			_box(shell, "SashGlass", Vector3(1.02, 1.78, 0.06), Vector3(x, row, front - 0.19), sash, false)
	_box(shell, "SchoolCornice", Vector3(11.6, 0.5, 9.3), Vector3(0.0, 11.9, -0.1), trim)
	_box(shell, "SchoolDoor", Vector3(1.8, 2.6, 0.12), Vector3(0.0, 1.3, front - 0.05), sash, false)
	_box(shell, "SchoolStoop", Vector3(3.4, 0.35, 1.4), Vector3(0.0, 0.18, front - 0.8), trim)


## 202 North 21st Street cue: low pale painted wall with a roll-up shutter.
func _build_painted_shop(origin: Vector3) -> void:
	var siding := _siding_texture(PALETTE.masonry_pale)
	var shell := _building_shell(origin, 6.6, 8.0, 4.4, "painted_shop", PALETTE.masonry_pale, siding)
	shell.rotation_degrees.y = 180.0
	var front := -4.0
	var trim := _entry_material("trim_shop", PALETTE.trim)
	var shutter := _entry_material("shutter", Color(0.62, 0.60, 0.56), _shutter_texture(), 0.8)
	_box(shell, "PaintedWall", Vector3(6.6, 4.4, 0.12), Vector3(0.0, 2.2, front - 0.02), trim, false)
	_box(shell, "RollUpShutter", Vector3(2.9, 2.3, 0.1), Vector3(-1.3, 1.16, front - 0.1), shutter, false)
	_box(shell, "ShutterHead", Vector3(3.15, 0.22, 0.16), Vector3(-1.3, 2.42, front - 0.12), trim)
	_box(shell, "ShopDoor", Vector3(1.0, 2.2, 0.1), Vector3(1.9, 1.1, front - 0.1), trim, false)
	_box(shell, "ShopParapet", Vector3(6.8, 0.6, 8.1), Vector3(0.0, 4.5, 0.0), trim)
	_box(shell, "ShopSign", Vector3(4.2, 0.55, 0.08), Vector3(0.0, 3.3, front - 0.14), _entry_material("sign", PALETTE.civic_red), false)


## Three-bay portico house: siding, porch roof, two columns, steps, iron rail.
func _build_portico_house(origin: Vector3) -> void:
	var siding := _siding_texture(PALETTE.masonry_ochre)
	var shell := _building_shell(origin, 8.0, 9.5, 8.6, "portico_siding", PALETTE.masonry_ochre, siding)
	shell.rotation_degrees.y = 180.0
	var front := -4.75
	var trim := _entry_material("trim_house", PALETTE.trim)
	var sash := _entry_material("sash_house", PALETTE.sash, null, 0.55)
	for row: float in [4.6, 7.1]:
		for x: float in [-2.4, 0.0, 2.4]:
			_box(shell, "HouseSashTrim", Vector3(1.22, 1.9, 0.08), Vector3(x, row, front - 0.04), trim, false)
			_box(shell, "HouseSash", Vector3(1.0, 1.7, 0.1), Vector3(x, row, front - 0.12), sash, false)
	_box(shell, "HouseDoor", Vector3(1.1, 2.3, 0.1), Vector3(0.0, 1.35, front - 0.06), sash, false)
	_box(shell, "PorchDeck", Vector3(8.0, 0.3, 2.4), Vector3(0.0, 0.15, front - 1.2), trim)
	_box(shell, "PorchRoof", Vector3(8.2, 0.28, 2.7), Vector3(0.0, 3.1, front - 1.25), trim)
	for x: float in [-3.2, 3.2]:
		var column := CylinderMesh.new()
		column.top_radius = 0.13
		column.bottom_radius = 0.15
		column.height = 2.8
		var instance := MeshInstance3D.new()
		instance.name = "PorchColumn"
		instance.mesh = column
		instance.material_override = trim
		instance.position = Vector3(x, 1.7, front - 2.2)
		shell.add_child(instance)
	for step: int in range(3):
		_box(shell, "Step", Vector3(1.6, 0.18, 0.4), Vector3(0.0, 0.09 + step * 0.18, front - 2.6 + step * 0.4), trim)
	_box(shell, "Cornice", Vector3(8.4, 0.45, 9.8), Vector3(0.0, 8.7, 0.0), trim)
	var iron := _entry_material("iron", Color(0.10, 0.10, 0.11), null, 0.5)
	for x: float in [-2.6, 2.6]:
		_box(shell, "PorchRail", Vector3(0.08, 0.9, 2.2), Vector3(x, 0.75, front - 1.2), iron, false)


## Corner storefront with a glazed front band and a painted signboard.
func _build_corner_store(origin: Vector3) -> void:
	var brick := _brick_texture(PALETTE.masonry_ochre)
	var shell := _building_shell(origin, 12.0, 8.0, 7.2, "corner_brick", PALETTE.masonry_ochre, brick)
	shell.rotation_degrees.y = 180.0
	var front := 4.0
	var trim := _entry_material("trim_store", PALETTE.trim)
	var glass := _entry_material("store_glass", Color(0.34, 0.42, 0.44), null, 0.25)
	_box(shell, "StoreBand", Vector3(12.0, 3.2, 0.12), Vector3(0.0, 1.7, front + 0.02), trim, false)
	for x: float in [-3.8, -1.2, 1.4, 4.0]:
		_box(shell, "StoreWindow", Vector3(2.1, 2.2, 0.08), Vector3(x, 1.75, front + 0.12), glass, false)
	_box(shell, "StoreSign", Vector3(9.6, 0.9, 0.14), Vector3(0.0, 3.85, front + 0.16), _entry_material("store_sign", PALETTE.civic_red), false)
	for row: float in [5.6]:
		for column: int in range(4):
			_box(shell, "StoreUpperSash", Vector3(1.1, 1.5, 0.08), Vector3(-4.2 + column * 2.8, row, front + 0.04), _entry_material("sash_store", PALETTE.sash, null, 0.55), false)
	_box(shell, "StoreCornice", Vector3(12.4, 0.5, 8.3), Vector3(0.0, 7.1, 0.0), trim)
	_box(shell, "StoreAwning", Vector3(4.4, 0.16, 1.3), Vector3(-2.4, 3.0, front + 0.75), _entry_material("awning", PALETTE.foliage))


## Narrow side-street rowhouse closes the composition.
func _build_side_rowhouse(origin: Vector3) -> void:
	var siding := _siding_texture(Color(0.66, 0.60, 0.52))
	var shell := _building_shell(origin, 6.0, 8.0, 7.4, "row_siding", Color(0.66, 0.60, 0.52), siding)
	var front := -4.0
	var trim := _entry_material("trim_row", PALETTE.trim)
	var sash := _entry_material("sash_row", PALETTE.sash, null, 0.55)
	for row: float in [2.2, 4.9]:
		for x: float in [-1.6, 1.6]:
			_box(shell, "RowSashTrim", Vector3(1.2, 1.8, 0.08), Vector3(x, row, front - 0.04), trim, false)
			_box(shell, "RowSash", Vector3(1.0, 1.6, 0.1), Vector3(x, row, front - 0.12), sash, false)
	_box(shell, "RowCornice", Vector3(6.3, 0.4, 8.2), Vector3(0.0, 7.3, 0.0), trim)


func _build_street_furniture() -> void:
	var trunk := _entry_material("trunk", Color(0.28, 0.22, 0.18), null, 0.95)
	var leaf_a := _entry_material("leaf", PALETTE.foliage, null, 0.95)
	var leaf_b := _entry_material("leaf_2", PALETTE.foliage_2, null, 0.95)
	for spot: Vector3 in [Vector3(-6.5, 0.0, -6.4), Vector3(11.5, 0.0, -6.4), Vector3(-19.0, 0.0, 6.4)]:
		_tree(spot, trunk, leaf_a, leaf_b)
	var pole := _entry_material("pole", Color(0.36, 0.34, 0.31), null, 0.7)
	for x: float in [-11.0, 7.0]:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.09
		cylinder.bottom_radius = 0.11
		cylinder.height = 7.0
		var instance := MeshInstance3D.new()
		instance.name = "UtilityPole"
		instance.mesh = cylinder
		instance.material_override = pole
		instance.position = Vector3(x, 3.5, 6.5)
		add_child(instance)
		_box(self, "Crossarm", Vector3(1.6, 0.09, 0.09), Vector3(x, 6.4, 6.5), pole, false)
	var sign_faces := _entry_material("sign_face", Color(0.14, 0.38, 0.30))
	for x: float in [-3.0, 14.0]:
		_box(self, "StreetSign", Vector3(1.5, 0.34, 0.05), Vector3(x, 3.1, 6.6), sign_faces, false)
		var post := CylinderMesh.new()
		post.top_radius = 0.045
		post.bottom_radius = 0.045
		post.height = 3.2
		var instance := MeshInstance3D.new()
		instance.name = "SignPost"
		instance.mesh = post
		instance.material_override = pole
		instance.position = Vector3(x, 1.6, 6.6)
		add_child(instance)
	var fence := _entry_material("fence", Color(0.22, 0.22, 0.20), null, 0.8)
	for index: int in range(7):
		_box(self, "FenceRail", Vector3(0.07, 1.1, 0.07), Vector3(5.0 + index * 0.9, 0.55, 8.6), fence, false)


func _tree(spot: Vector3, trunk: Material, leaf_a: Material, leaf_b: Material) -> void:
	var holder := Node3D.new()
	holder.name = "StreetTree"
	holder.position = spot
	add_child(holder)
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.16
	cylinder.bottom_radius = 0.26
	cylinder.height = 2.4
	var stem := MeshInstance3D.new()
	stem.mesh = cylinder
	stem.material_override = trunk
	stem.position = Vector3(0.0, 1.2, 0.0)
	holder.add_child(stem)
	for index: int in range(3):
		var crown := SphereMesh.new()
		crown.radius = 1.45 - index * 0.18
		crown.height = crown.radius * 1.7
		crown.radial_segments = 7
		crown.rings = 4
		var instance := MeshInstance3D.new()
		instance.name = "Canopy"
		instance.mesh = crown
		instance.material_override = leaf_a if index % 2 == 0 else leaf_b
		instance.position = Vector3(0.4 * (index - 1), 3.1 + index * 0.5, 0.3 * index)
		holder.add_child(instance)


## Gladys: a kei truck with a two-tone paint scheme and a distinct silhouette.
func _build_gladys(origin: Vector3) -> void:
	var truck := Node3D.new()
	truck.name = "Gladys"
	truck.position = origin
	add_child(truck)
	var teal := _entry_material("gladys_teal", PALETTE.truck_teal, null, 0.6)
	var cream := _entry_material("gladys_cream", PALETTE.truck_cream, null, 0.7)
	var tyre := _entry_material("tyre", Color(0.09, 0.09, 0.10), null, 0.85)
	var glass := _entry_material("gladys_glass", Color(0.30, 0.40, 0.42), null, 0.3)
	_box(truck, "Cab", Vector3(1.55, 1.25, 2.3), Vector3(0.0, 1.15, -1.35), teal)
	_box(truck, "CabRoof", Vector3(1.6, 0.5, 1.5), Vector3(0.0, 1.95, -1.5), cream)
	_box(truck, "Windscreen", Vector3(1.42, 0.55, 0.1), Vector3(0.0, 1.75, -0.72), glass, false)
	_box(truck, "Bed", Vector3(1.55, 0.55, 2.1), Vector3(0.0, 0.85, 0.25), cream)
	_box(truck, "BedWall", Vector3(1.62, 0.5, 0.12), Vector3(0.0, 1.15, 1.28), teal)
	_box(truck, "Chassis", Vector3(1.35, 0.3, 4.4), Vector3(0.0, 0.5, -0.15), tyre, false)
	for x: float in [-0.82, 0.82]:
		for z: float in [-1.35, 1.1]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.36
			wheel.bottom_radius = 0.36
			wheel.height = 0.24
			var instance := MeshInstance3D.new()
			instance.name = "Wheel"
			instance.mesh = wheel
			instance.material_override = tyre
			instance.position = Vector3(x, 0.4, z)
			instance.rotation = Vector3(0.0, 0.0, PI * 0.5)
			truck.add_child(instance)
	_box(truck, "LampBar", Vector3(1.2, 0.12, 0.1), Vector3(0.0, 1.0, -2.52), cream, false)


## One low-poly pedestrian for silhouette and scale checks.
func _build_figure(origin: Vector3) -> void:
	var figure := Node3D.new()
	figure.name = "Pedestrian"
	figure.position = origin
	add_child(figure)
	var coat := _entry_material("coat", Color(0.52, 0.24, 0.22), null, 0.9)
	var trousers := _entry_material("trousers", Color(0.20, 0.22, 0.26), null, 0.9)
	var skin := _entry_material("skin", Color(0.62, 0.44, 0.34), null, 0.85)
	var torso := CapsuleMesh.new()
	torso.radius = 0.26
	torso.height = 0.95
	var body := MeshInstance3D.new()
	body.mesh = torso
	body.material_override = coat
	body.position = Vector3(0.0, 1.05, 0.0)
	figure.add_child(body)
	for x: float in [-0.13, 0.13]:
		_box(figure, "Leg", Vector3(0.19, 0.75, 0.21), Vector3(x, 0.4, 0.0), trousers)
	var head := SphereMesh.new()
	head.radius = 0.16
	head.height = 0.34
	head.radial_segments = 8
	head.rings = 4
	var skull := MeshInstance3D.new()
	skull.mesh = head
	skull.material_override = skin
	skull.position = Vector3(0.0, 1.72, 0.0)
	figure.add_child(skull)
	_box(figure, "Lanyard", Vector3(0.2, 0.35, 0.05), Vector3(0.0, 1.2, -0.24), _entry_material("lanyard", PALETTE.civic_red), false)


func _build_lighting() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-42.0, -38.0, 0.0)
	sun.light_energy = 1.15
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation_degrees = Vector3(-18.0, 142.0, 0.0)
	fill.light_energy = 0.28
	fill.light_color = Color(0.72, 0.76, 0.95)
	add_child(fill)
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.74, 0.80, 0.84)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.62, 0.66, 0.74)
	settings.ambient_light_energy = 0.55
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.tonemap_exposure = 0.95
	environment.environment = settings
	add_child(environment)


## Two fixed viewpoints used for every variant: a walking glance and a driving lane.
func _build_cameras() -> Array[Camera3D]:
	var cameras: Array[Camera3D] = []
	var walking := Camera3D.new()
	walking.name = "WalkView"
	walking.position = Vector3(4.0, 1.7, 4.0)
	walking.fov = 72.0
	walking.far = 400.0
	add_child(walking)
	walking.look_at(Vector3(-5.0, 4.4, -9.0))
	cameras.append(walking)

	var driving := Camera3D.new()
	driving.name = "DriveView"
	driving.position = Vector3(26.0, 2.5, 1.6)
	driving.fov = 66.0
	driving.far = 400.0
	add_child(driving)
	driving.look_at(Vector3(-10.0, 4.6, -10.0))
	cameras.append(driving)
	return cameras


# --- Generated textures -------------------------------------------------------
# Cheap, deterministic wall patterns stand in for the accepted photographic
# facades. The stylized copies are the input variant D uses instead.

func _brick_texture(base: Color) -> Image:
	var size := 96
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	var mortar := base.lerp(Color(0.88, 0.86, 0.80), 0.45)
	for y: int in range(size):
		var course := int(floor(y / 6.0))
		var offset := 0 if course % 2 == 0 else 8
		for x: int in range(size):
			var mortar_line := y % 6 == 0 or (x + offset) % 16 == 0
			var jitter := float(((x * 7 + y * 13 + course * 5) % 9)) / 9.0 - 0.5
			var tint := 1.0 + jitter * 0.10
			image.set_pixel(x, y, mortar if mortar_line else Color(base.r * tint, base.g * tint, base.b * tint))
	_store_source("brick_" + base.to_html(false), image)
	return image


func _siding_texture(base: Color) -> Image:
	var size := 96
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y: int in range(size):
		var shadow := 0.90 if y % 8 == 0 else 1.0
		var jitter := float((y * 17) % 7) / 7.0 * 0.05 + 0.975
		for x: int in range(size):
			image.set_pixel(x, y, Color(base.r * shadow * jitter, base.g * shadow * jitter, base.b * shadow * jitter))
	_store_source("siding_" + base.to_html(false), image)
	return image


func _shutter_texture() -> Image:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y: int in range(size):
		var groove := 0.82 if y % 4 == 0 else 1.0
		for x: int in range(size):
			var value := 0.62 * groove
			image.set_pixel(x, y, Color(value, value * 0.98, value * 0.94))
	_store_source("shutter", image)
	return image


func _asphalt_texture() -> Image:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y: int in range(size):
		for x: int in range(size):
			var noise := float((x * 31 + y * 17) % 11) / 11.0
			var value := 0.33 + noise * 0.05
			image.set_pixel(x, y, Color(value, value, value * 1.02))
	_store_source("asphalt", image)
	return image


func _store_source(key: String, image: Image) -> void:
	generated_sources[key] = image


## Quantized, lineworked copy of a wall texture. Architectural edges are drawn
## explicitly so the illustrated texture keeps window, cornice and course cues.
func stylize_texture(image: Image, quantized_inks: Array, ink: Color) -> Image:
	var size := image.get_width()
	var height := image.get_height()
	var result := Image.create(size, height, false, Image.FORMAT_RGB8)
	var luminance := PackedFloat32Array()
	luminance.resize(size * height)
	for y: int in range(height):
		for x: int in range(size):
			var source := image.get_pixel(x, y)
			var nearest := quantized_inks[0] as Color
			var best := INF
			for candidate: Color in quantized_inks:
				var distance := absf(candidate.r - source.r) + absf(candidate.g - source.g) + absf(candidate.b - source.b)
				if distance < best:
					best = distance
					nearest = candidate
			result.set_pixel(x, y, nearest)
			luminance[y * size + x] = nearest.get_luminance()
	# Sobel edge pass, then thicken into printed linework.
	for y: int in range(1, height - 1):
		for x: int in range(1, size - 1):
			var gx := (
				-luminance[(y - 1) * size + x - 1] + luminance[(y - 1) * size + x + 1]
				- 2.0 * luminance[y * size + x - 1] + 2.0 * luminance[y * size + x + 1]
				- luminance[(y + 1) * size + x - 1] + luminance[(y + 1) * size + x + 1])
			var gy := (
				-luminance[(y - 1) * size + x - 1] - 2.0 * luminance[(y - 1) * size + x] - luminance[(y - 1) * size + x + 1]
				+ luminance[(y + 1) * size + x - 1] + 2.0 * luminance[(y + 1) * size + x] + luminance[(y + 1) * size + x + 1])
			if sqrt(gx * gx + gy * gy) > 0.42:
				result.set_pixel(x, y, result.get_pixel(x, y).lerp(ink, 0.72))
	return result


func register_stylized(key: String, image: Image) -> void:
	stylized_textures[key] = ImageTexture.create_from_image(image)


## The building's own dominant colors lead its palette, so brick stays brick.
## Shared inks cover paper, trim and linework instead of recoloring the masonry.
func dominant_inks(image: Image, count: int) -> Array:
	var buckets := {}
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width()):
			var color := image.get_pixel(x, y)
			var key := int(color.r * 31.0) * 1024 + int(color.g * 31.0) * 32 + int(color.b * 31.0)
			buckets[key] = int(buckets.get(key, 0)) + 1
	var keys: Array = buckets.keys()
	keys.sort_custom(func(a: int, b: int) -> bool:
		if buckets[a] == buckets[b]:
			return a < b
		return buckets[a] > buckets[b])
	var inks := []
	for index: int in range(mini(count, keys.size())):
		var key: int = keys[index]
		inks.append(Color(float(key / 1024) / 31.0, float((key / 32) % 32) / 31.0, float(key % 32) / 31.0))
	return inks


## Builds a quantized, lineworked copy of every building wall texture and tags
## the meshes that variant D should swap to it. Sources stay untouched.
func stylize_all(ink: Color, trim: Color, paper: Color) -> int:
	var count := 0
	for key: String in _wall_textures.keys():
		var source := _wall_textures[key] as Image
		var inks := dominant_inks(source, 6)
		for shared: Color in [trim, paper, ink]:
			inks.append(shared)
		var stylized := stylize_texture(source, inks, ink)
		register_stylized(key, stylized)
		count += 1
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		var key := String(mesh_node.get_meta("style_texture_key", ""))
		if key.is_empty() or not stylized_textures.has(key):
			continue
		mesh_node.set_meta("stylized_albedo_texture", stylized_textures[key])
	return count
