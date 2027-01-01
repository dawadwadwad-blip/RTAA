extends Node
## Minimal campaign stand-in for the First in Dright session adapter.
##
## It implements the campaign host contract from dright_mission_session.gd and
## records every change so tests can prove the adapter restores the campaign
## state. It has no save file and no city content.

var active_vehicle: Variant = "suav"
var input_enabled := true
var active_camera: Variant = null
var pr_reports: Array[Dictionary] = []
var report_count := 0
var vehicle_history: Array = []
var input_history: Array = []
var camera_history: Array = []
var received_input_events := 0


func get_active_vehicle() -> Variant:
	return active_vehicle


func set_active_vehicle(vehicle: Variant) -> void:
	active_vehicle = vehicle
	vehicle_history.append(vehicle)


func is_input_enabled() -> bool:
	return input_enabled


func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	input_history.append(enabled)


func get_active_camera() -> Variant:
	return active_camera


func set_active_camera(camera: Variant) -> void:
	active_camera = camera
	camera_history.append(camera)


func report_pr_outcome(report: Dictionary) -> void:
	report_count += 1
	pr_reports.append(report.duplicate(true))


func _unhandled_input(event: InputEvent) -> void:
	# Mirrors campaign gameplay input: ignored while the campaign is suspended.
	if not input_enabled:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		received_input_events += 1
