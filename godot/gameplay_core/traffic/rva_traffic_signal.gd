class_name RVATrafficSignal
extends RefCounted

## Deterministic two-axis fixed-time signal. Axis 0 serves east-west approaches,
## axis 1 serves north-south. Each half-cycle is green -> amber -> all-red, so no
## two conflicting approaches are green together and there is always a clearance
## interval. Pedestrians walk parallel to the green axis (the simplification the
## simulation documents): turning traffic is not separately protected.
##
## state_for(heading_radians, time_seconds) returns "green", "amber" or
## "red" for an approach heading. walk_for() is true only during that green.

const AXIS_EW := 0
const AXIS_NS := 1

var id := ""
var green := 8.0
var amber := 2.5
var all_red := 1.5
var offset := 0.0


func _init(spec: Dictionary = {}) -> void:
	id = String(spec.get("id", ""))
	green = maxf(0.5, float(spec.get("green", 8.0)))
	amber = maxf(0.0, float(spec.get("amber", 2.5)))
	all_red = maxf(0.0, float(spec.get("all_red", 1.5)))
	offset = float(spec.get("offset", 0.0))


func half_cycle() -> float:
	return green + amber + all_red


func cycle() -> float:
	return half_cycle() * 2.0


static func axis_for(heading: float) -> int:
	var degrees := fposmod(rad_to_deg(heading), 180.0)
	return AXIS_EW if degrees < 45.0 or degrees >= 135.0 else AXIS_NS


## {"axis": green axis, "state": "green"|"amber"|"all_red"}
func phase_at(time: float) -> Dictionary:
	var local := fposmod(time + offset, cycle())
	var half := local >= half_cycle()
	var within := local - half_cycle() if half else local
	var green_axis := AXIS_NS if half else AXIS_EW
	var state := "green"
	if within >= green + amber:
		state = "all_red"
	elif within >= green:
		state = "amber"
	return {"axis": green_axis, "state": state, "within": within}


func state_for(heading: float, time: float) -> String:
	var phase := phase_at(time)
	if String(phase.state) != "green":
		return "red"
	return "green" if int(phase.axis) == axis_for(heading) else "red"


## Walk is permitted alongside the moving axis: pedestrians cross the street
## perpendicular to their walking direction.
func walk_for(heading: float, time: float) -> bool:
	return state_for(heading, time) == "green"


func snapshot(time: float) -> Dictionary:
	var phase := phase_at(time)
	return {"id": id, "time": time, "axis": int(phase.axis), "state": String(phase.state),
		"cycle": cycle()}
