extends SceneTree
const Games := preload("res://suav_games.gd")
const Opening := preload("res://pilot_opening.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var games := Games.new()
	games.path = "user://suav_test_%s.cfg" % Time.get_ticks_usec()
	root.add_child(games)
	for stage in ["meet","battery","inspected","cables","started","chosen","loaded","delivered"]:
		check("Su-Aive" in Opening.porch_line(stage), stage)
	var downhill := Vector3(0,1,0.12).normalized()
	check(games.coast_speed(8,downhill,Vector3.BACK,0.1) > 8, "downhill")
	check(games.coast_speed(8,downhill,Vector3.FORWARD,0.1) < 8, "uphill")
	games.toggle(Games.Mode.ROLL, 5, Vector3.ZERO)
	check(games.mode == Games.Mode.IDLE, "moving start")
	games.toggle(Games.Mode.ROLL, 0, Vector3.ZERO)
	games.tick(0.1,Vector3.ZERO,8,0,false,false,false)
	games.tick(0.1,Vector3.ONE,8,0,false,false,true)
	check(games.mode == Games.Mode.IDLE and games.best(Games.Mode.ROLL) == 0, "crash")
	for distance in [190,201,180,200]:
		games.toggle(Games.Mode.COFFEE,0,Vector3.ZERO)
		for i in range(distance+1):
			games.tick(0.1,Vector3.BACK*i,10,0,false,false,false)
		games.tick(0.1,Vector3.BACK*distance,0,0,true,false,false)
		check(games.mode == Games.Mode.IDLE, "finish")
		if distance == 201:
			check(games.result == "Missed the stop", "overshoot")
		else:
			check("pts" in games.result and games.cup == 100, "delivery")
		if distance == 190:
			check("NEW BEST" in games.result, "record")
	var saved := ConfigFile.new()
	check(saved.load(games.path)==OK and saved.get_value("best","coffee_points")==1320, "record persistence")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(games.path))
	games.toggle(Games.Mode.COFFEE,0,Vector3.ZERO)
	for i in range(45):
		games.tick(0.1,Vector3.BACK*i*2,20,1,false,true,false)
	check(games.cup==0 and games.result=="Empty cup","spill")
	print("SUAV games and Wilma: ", failures, " failures")
	quit(1 if failures else 0)
