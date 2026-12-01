extends Node3D

## Standalone showcase for a family of procedural assets.
##
## No Blender, no rendering dependency: the scene lays every asset in the
## requested family out in a fixed grid under a fixed camera so the same scene
## can be captured when a renderer is available. In headless runs the suite
## instantiates it and checks that every asset loads; visual quality is
## explicitly unverified (see docs/Art_Asset_Factory.md).

const Factory := preload("res://art/rva_asset_factory.gd")

@export_enum("all", "vehicle", "character", "prop", "civic", "vegetation",
	"skeleton", "pedestrian", "material") var family := "all"
@export var spacing := 2.6

var built: Array = []


func _ready() -> void:
	build_now()


## Builds the showcase on demand so headless checks can inspect it without
## waiting for a frame. Safe to call twice; the second call does nothing.
func build_now() -> void:
	if not built.is_empty():
		return
	_build_camera()
	_populate()


func _populate() -> void:
	var ids: Array = []
	for entry in Factory.catalog():
		if family == "all" or String(entry["family"]) == family:
			ids.append(String(entry["id"]))
	var columns := 5
	var index := 0
	for id in ids:
		var asset: Node3D = Factory.build(String(id))
		var row := int(index / columns)
		var column := index % columns
		asset.position = Vector3(float(column) * spacing, 0.0, float(row) * spacing)
		add_child(asset)
		built.append(String(id))
		index += 1
	var rows := int(ceil(float(ids.size()) / float(columns)))


func _build_camera() -> void:
	var camera := Camera3D.new()
	camera.name = "ShowcaseCamera"
	add_child(camera)
	camera.position = Vector3(spacing * 2.0, spacing * 2.4, spacing * 3.6)
	camera.look_at_from_position(camera.position, Vector3(spacing * 2.0, 0.8, spacing))
	camera.current = true


func asset_ids() -> Array:
	return built
