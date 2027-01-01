extends SceneTree

## Regenerates the standalone Dright Solar Car scene.
##
##   godot --headless --path godot/gameplay_core --script res://art/dright/tool_build_dright_solar_car.gd
##
## Writes res://art/dright/dright_solar_car.tscn. The scene is saved as plain
## data (meshes, materials, labels) with no script dependency, so any scene can
## instance it directly.

const Builder := preload("res://art/dright/dright_solar_car_builder.gd")
const SCENE_PATH := "res://art/dright/dright_solar_car.tscn"


func _initialize() -> void:
	var root := Builder.build()
	_own(root, root)
	var packed := PackedScene.new()
	var pack_error := packed.pack(root)
	if pack_error != OK:
		push_error("Pack failed: %s" % error_string(pack_error))
		quit(1)
		return
	var save_error := ResourceSaver.save(packed, SCENE_PATH)
	if save_error != OK:
		push_error("Save failed: %s" % error_string(save_error))
		quit(1)
		return
	print("Saved " + SCENE_PATH)
	quit(0)


func _own(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		_own(child, root)
