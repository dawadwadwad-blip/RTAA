extends Node3D
## Standalone demo and test scene for the First in Dright session adapter.
##
## Run directly:
##   godot --path godot/station_trial res://first_in_dright/tests/dright_adapter_test_scene.tscn
##
## It shows a small mock campaign world (one generic camera and a marker box),
## a mock campaign host and the adapter. It has no city geometry and no save.
## Keys: Enter enters the mission when inactive; P pauses/resumes; Escape
## cancels the mission; Q quits when inactive. Inside the mission, Enter,
## Space and R stay with the mission scene.

const ADAPTER := preload("res://first_in_dright/dright_mission_session.gd")
const MOCK := preload("res://first_in_dright/tests/mock_campaign.gd")

var mock_campaign: Node
var adapter: Node
var base_camera: Camera3D
var base_world: Node3D
var mock_suav: MeshInstance3D
var hint_layer: CanvasLayer
var hint_label: Label


func _ready() -> void:
	_build_mock_world()
	mock_campaign = MOCK.new()
	mock_campaign.name = "MockCampaign"
	add_child(mock_campaign)
	mock_campaign.active_camera = base_camera
	adapter = ADAPTER.new()
	adapter.name = "DrightMissionSession"
	add_child(adapter)
	if not adapter.configure(mock_campaign):
		push_error("Dright adapter configuration failed: " + adapter.last_error)
	_build_hint()


func _build_mock_world() -> void:
	base_world = Node3D.new()
	base_world.name = "MockCampaignWorld"
	add_child(base_world)
	base_camera = Camera3D.new()
	base_camera.name = "MockCampaignCamera"
	base_camera.position = Vector3(7.0, 5.0, 9.0)
	base_world.add_child(base_camera)
	base_camera.look_at(Vector3.ZERO, Vector3.UP)
	base_camera.current = true

	var ground := MeshInstance3D.new()
	ground.name = "MockGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(24.0, 24.0)
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.5, 0.0)
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.42, 0.5, 0.4)
	ground.material_override = ground_material
	base_world.add_child(ground)

	mock_suav = MeshInstance3D.new()
	mock_suav.name = "MockSuav"
	var box := BoxMesh.new()
	box.size = Vector3(2.0, 1.2, 4.0)
	mock_suav.mesh = box
	mock_suav.position = Vector3(0.0, 0.2, 0.0)
	var suav_material := StandardMaterial3D.new()
	suav_material.albedo_color = Color(0.72, 0.74, 0.78)
	mock_suav.material_override = suav_material
	base_world.add_child(mock_suav)


func _build_hint() -> void:
	hint_layer = CanvasLayer.new()
	hint_layer.name = "MockCampaignHud"
	add_child(hint_layer)
	hint_label = Label.new()
	hint_label.name = "Hint"
	hint_label.position = Vector2(20.0, 18.0)
	hint_label.add_theme_font_size_override("font_size", 16)
	hint_label.add_theme_color_override("font_color", Color(0.96, 0.95, 0.88))
	hint_label.add_theme_color_override("font_outline_color", Color(0.05, 0.07, 0.1))
	hint_label.add_theme_constant_override("outline_size", 6)
	hint_layer.add_child(hint_label)


func _process(_delta: float) -> void:
	if hint_label == null or adapter == null:
		return
	hint_label.visible = not adapter.is_active()
	if mock_suav != null:
		mock_suav.visible = mock_campaign.get_active_vehicle() == "suav"
	if not hint_label.visible:
		return
	var text := "MOCK CAMPAIGN  ·  vehicle: %s  ·  Enter: enter First in Dright  ·  Q: quit" % str(mock_campaign.get_active_vehicle())
	if not adapter.last_result.is_empty():
		text += "\nLast PR outcome: %s (attempts %d, retries %d)" % [
			String(adapter.last_result.get("outcome", "")),
			int(adapter.last_result.get("attempts", 0)),
			int(adapter.last_result.get("retries", 0))]
	hint_label.text = text


func enter_mission() -> bool:
	return adapter.enter()


func begin_mission() -> bool:
	return adapter.begin()


func retry_mission() -> bool:
	return adapter.retry()


func pause_mission() -> bool:
	return adapter.pause()


func resume_mission() -> bool:
	return adapter.resume()


func cancel_mission() -> bool:
	return adapter.cancel()


func finish_mission() -> bool:
	return adapter.finish()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: Key = event.keycode
	if key == KEY_ENTER and not adapter.is_active():
		enter_mission()
		get_viewport().set_input_as_handled()
	elif key == KEY_Q and not adapter.is_active():
		get_tree().quit()
