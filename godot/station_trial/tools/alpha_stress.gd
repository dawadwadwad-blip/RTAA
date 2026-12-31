extends "res://tools/verify_street_completion.gd"
## Isolated version of the full validator's unmodified 60 mph stress run.
func run() -> void:
	inputs = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_INPUTS))
	world = load(SCENE).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	stream = world.get_node("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(14)
	if not driver.initialized:
		quit(1)
		return
	var result := await drive_route("high_speed_stress", inputs.routes.shockoe_bottom.out,
		{"full_throttle":true, "lookahead":9.0, "max_ticks":36000})
	print("ALPHA_STRESS ",JSON.stringify(result))
	quit(int(not result.completed or result.fall_events or result.road_support_failures or result.terrain_missing_ticks or result.below_terrain_ticks or result.road_center_missing_ticks or result.max_speed_mps<24))
