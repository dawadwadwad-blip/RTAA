extends SceneTree
## An isolated, playable start beside the reviewed Church Hill house.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world: Node3D = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node("FreeDrive")
	await driver.session_ready
	var apartment := "apartment-roof" in OS.get_cmdline_user_args()
	var at := Vector3(-89.21,0,-243.49) if apartment else Vector3(18.401377,0,-57.777889)
	driver.network.spawn_xz = [at.x,at.z]
	driver.network.spawn_direction_xz = [0.624,-0.781] if apartment else [0.628157,-0.778087]
	await driver.reset_spawn()
	if not driver.initialized or not is_finite(driver.road_height(at)):
		push_error("The facade demonstration requires the existing supported Church Hill street.")
		quit(1)
		return
	driver.facades.set_mode(2)
	driver.facades.set_focus(driver.body.position)
	driver.show_save_message("Facade research · F6 compares A/B/C/D · E to walk and right-drag to look")
	DisplayServer.window_set_title("RVA | Church Hill Facade Research")
	print("PASS: Playable facade start on the existing Church Hill road. Isolated comparison profile.")
	if OS.get_environment("RVA_FACADE_SHOWCASE_TEST") == "1":
		for i in range(30):
			await physics_frame
		if driver.body.position.distance_to(at+Vector3.UP*driver.road_height(at))>2:
			push_error("The showcase did not stay supported at its start.")
			quit(1)
			return
		quit()
