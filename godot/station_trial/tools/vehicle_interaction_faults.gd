extends "res://free_drive.gd"
## Test-only fault injection for verify_vehicle_interaction_negative.gd.
## Each fault breaks one interaction rule; the normal gate must reject it.

var fault := ""


func interact_with_truck() -> bool:
	match fault:
		"moving_exit":
			# Break the stop-before-exit rule.
			if not on_foot:
				speed = 0.0
			return super.interact_with_truck()
		"blocked_exit":
			# Force an exit even when both doors are obstructed, but only when stopped.
			var handled := super.interact_with_truck()
			if not handled and not on_foot and absf(speed) <= 0.1 and body.is_on_floor():
				on_foot = true
				return true
			return handled
		"remote_entry":
			# Force entry from any distance while on foot.
			var handled := super.interact_with_truck()
			if not handled and on_foot:
				seat_driver()
				return true
			return handled
		"reject_entry":
			# Never allow a valid door entry.
			if on_foot:
				show_interaction("Move beside a clear truck door.")
				return false
			return super.interact_with_truck()
		"double_toggle":
			# Simulate duplicate handler invocation on one input.
			var first := super.interact_with_truck()
			if first:
				super.interact_with_truck()
			return first
		"no_passenger_fallback":
			# Only consider the driver door, never the alternate door.
			if not on_foot and absf(speed) <= 0.1 and body.is_on_floor() and not door_position(1.0).is_finite():
				show_interaction("Both truck exits are blocked.")
				return false
			return super.interact_with_truck()
	return super.interact_with_truck()


func show_interaction(message: String) -> void:
	if fault == "missing_feedback":
		return
	super.show_interaction(message)
