extends "res://tools/verify_free_drive.gd"
## Use isolated APPDATA. Start both games through the playable input path.
const Games := preload("res://suav_games.gd")

func tap_game(code: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)
		await ticks(2)

func verify() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	await ticks(15)
	var games: Games = driver.games
	var snapshot: Dictionary = driver.campaign.data.duplicate(true)
	await tap_game(KEY_G)
	if games.mode != Games.Mode.ROLL:
		fail("Hill Roll did not start")
		return
	Input.action_press("gas")
	await ticks(115)
	Input.action_release("gas")
	print("Hill Roll: ", games.metres, " m, speed ", driver.speed, " ", games.result)
	if not games.launched or games.metres < 1 or driver.speed > 9:
		fail("Auto coast failed")
		return
	Input.action_press("brake")
	for i in range(90):
		await ticks(1)
		if games.mode == Games.Mode.IDLE:
			break
	Input.action_release("brake")
	await ticks(8)
	if games.best(Games.Mode.ROLL) < 1:
		fail("Hill Roll score missing: " + games.result)
		return
	await tap_game(KEY_B)
	Input.action_press("gas")
	await ticks(50)
	Input.action_release("gas")
	if games.mode != Games.Mode.COFFEE or games.metres < 0.5:
		fail("Coffee run did not start: " + games.result)
		return
	await tap_game(KEY_B)
	if games.mode != Games.Mode.IDLE or driver.campaign.data != snapshot:
		fail("Cancel or campaign isolation failed")
		return
	print("PASS: G launch, automatic coasting, brake, record, B drive and cancel, campaign unchanged")
	quit(0)
