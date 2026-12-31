extends "res://tools/verify_street_completion.gd"
## Replay every full edge whose lane envelope intersects a runtime clearance tile.
const CUT := preload("res://tools/freeway_clearance.gd")
func run():
	inputs=JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_INPUTS))
	world=load(SCENE).instantiate()
	root.add_child(world)
	driver=world.get_node("FreeDrive")
	stream=world.get_node("GISLayers")
	space=world.get_world_3d().direct_space_state
	await ticks(14)
	driver.set_physics_process(false)
	stream.set_process(false)
	stream.load_radius_m=150.
	stream.unload_margin_m=25.
	var tiles=[]
	for entry in stream.cells:
		if CUT._terrain_paths.has(entry.path):tiles.append(entry.bounds)
	var edges=[]
	for e in inputs.edges:
		var box:=Rect2(Vector2(e.a[0],e.a[1]),Vector2.ZERO).expand(Vector2(e.b[0],e.b[1])).grow(e.width_m*0.5+4)
		for tile in tiles:
			if tile.intersects(box):
				edges.append(e)
				break
	print("Corridor ",tiles.size()," tiles ",edges.size()," edges")
	if edges.is_empty():
		quit(2)
		return
	inputs.edges=edges
	var result=await check_streets()
	print("CORRIDOR ",JSON.stringify(result))
	quit(int(result.floating_road+result.buried_road+result.missing_road_collision+result.road_without_terrain+result.road_step>0))
