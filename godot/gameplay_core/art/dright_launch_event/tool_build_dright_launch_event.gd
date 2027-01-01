extends SceneTree

## Regenerates the standalone modular props, the assembled MultiMesh-batched
## launch event set, and the standalone preview scene.
##
##   godot --headless --path godot/gameplay_core --script res://art/dright_launch_event/tool_build_dright_launch_event.gd

const Builder := preload("res://art/dright_launch_event/dright_launch_event_builder.gd")
const BASE_DIR := "res://art/dright_launch_event/"
const PROPS_DIR := "res://art/dright_launch_event/props/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PROPS_DIR))
	var mats := Builder.create_shared_materials()

	var prop_defs := [
		["press_podium.tscn", Builder.build_press_podium(mats)],
		["ceremony_arch.tscn", Builder.build_ceremony_arch(mats)],
		["portable_camera.tscn", Builder.build_portable_camera(mats)],
		["sponsor_banner.tscn", Builder.build_sponsor_banner(mats)],
		["folding_chair.tscn", Builder.build_folding_chair(mats)],
		["spectator_barrier.tscn", Builder.build_spectator_barrier(mats)],
		["solar_demo_stand.tscn", Builder.build_solar_demo_stand(mats)],
		["ceremonial_mustard_bottle.tscn", Builder.build_ceremonial_mustard_bottle(mats)],
	]

	for entry in prop_defs:
		if not _save_scene(entry[1], PROPS_DIR + String(entry[0])):
			quit(1)
			return

	if not _save_scene(Builder.build_event_set(), BASE_DIR + "dright_launch_event_set.tscn"):
		quit(1)
		return

	if not _save_scene(Builder.build_preview_scene(), BASE_DIR + "dright_launch_event_preview.tscn"):
		quit(1)
		return

	print("Built %d modular props, event set, and preview scene." % prop_defs.size())
	quit(0)


func _save_scene(root_node: Node, path: String) -> bool:
	_own(root_node, root_node)
	var packed := PackedScene.new()
	var pack_err := packed.pack(root_node)
	if pack_err != OK:
		push_error("Pack failed for %s: %s" % [path, error_string(pack_err)])
		root_node.free()
		return false
	var save_err := ResourceSaver.save(packed, path)
	root_node.free()
	if save_err != OK:
		push_error("Save failed for %s: %s" % [path, error_string(save_err)])
		return false
	print("Saved " + path)
	return true


func _own(node: Node, root_node: Node) -> void:
	for child in node.get_children():
		child.owner = root_node
		_own(child, root_node)
