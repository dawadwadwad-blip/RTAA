extends SceneTree
## Fast off-map checks for the Pilot truck. The vehicle interaction suite covers road physics.

func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	var truck := preload("res://gladys.gd").new()
	root.add_child(truck)
	var ok := truck.wheels.size() == 4 and truck.pivots.size() == 2
	ok = ok and truck.driver.visible and truck.front_badge.text == "Pilot"
	truck.set_named(true)
	ok = ok and truck.front_badge.text == "Gladys" and truck.tailgate.text.replace(" ", "") == "GLADYS"
	truck.set_named(false)
	ok = ok and truck.tailgate.text.replace(" ", "") == "PILOT"
	truck.update_motion(truck.RADIUS, 1.0, true, false)
	for wheel in truck.wheels:
		ok = ok and is_equal_approx(wheel.rotation.x, 1.0)
	for pivot in truck.pivots:
		ok = ok and pivot.rotation.y < 0.0
	ok = ok and truck.stop_lens.emission_enabled and not truck.reverse_lens.emission_enabled
	truck.update_motion(-truck.RADIUS, 0.0, false, true)
	ok = ok and not truck.stop_lens.emission_enabled and truck.reverse_lens.emission_enabled
	for wheel in truck.wheels:
		ok = ok and is_zero_approx(wheel.rotation.x)
	truck.set_occupied(false)
	ok = ok and not truck.driver.visible and not truck.reverse_lens.emission_enabled
	truck.set_occupied(true)
	ok = ok and truck.driver.visible
	if not ok:
		push_error("Gladys appearance or motion check failed")
		quit(1)
		return
	print("PASS Gladys badges, steering, wheel travel, brake and reverse lamps, driver visibility")
	quit()
