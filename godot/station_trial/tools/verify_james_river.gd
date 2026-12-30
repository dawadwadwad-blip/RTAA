extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func press(game: Node) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_K
	key.pressed = true
	game._unhandled_key_input(key)

func run() -> void:
	var game = load("res://james_river.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	press(game)
	for j in 100: game._physics_process(1./60)
	assert(game.afloat)
	for target in [2,1,0,1]:
		for j in 12000:
			var diff: Vector3 = game.landing(target)+Vector3.LEFT*4-game.boat.position
			if diff.length()<1.4: break
			var angle := atan2(diff.x,diff.z)
			var turn := wrapf(angle-game.yaw,-PI,PI)
			game.advance(1./60,1 if absf(turn)<.5 else 0,clampf(turn*4,-1,1))
		assert(game.nearby()==target)
		press(game)
		assert(not game.afloat and game.stop==target and game.pack.visible)
		press(game)
		for j in 100: game._physics_process(1./60)
		print("Landing ",target+1," passed")
	if DisplayServer.get_name()!="headless":
		for j in 90: game.advance(1./60,1,0)
		game.view()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../../outputs/river.png"))
		game.land(1)
		game.view()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../../outputs/landing.png"))
	quit()
