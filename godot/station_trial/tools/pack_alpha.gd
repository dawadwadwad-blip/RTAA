extends SceneTree

func _initialize():
	var pack := PCKPacker.new()
	var out := OS.get_environment("ALPHA_OUT")
	if out.is_empty() or pack.pck_start(out.path_join("The-Pilot-Alpha.pck")) != OK:
		quit(1)
		return
	var paths := FileAccess.get_file_as_string(out.path_join("contents.txt")).split("\n",false)
	for path in paths:
		var name := "res://"+path.strip_edges()
		if pack.add_file(name,name) != OK:
			printerr("Packing failed ",name)
			quit(1)
			return
	print("Packing ",paths.size()," files")
	quit(pack.flush())
